"""固定评测集（spec §6 + 计划 Ruling 5）：每个 (卡, rank) 开一个 num_envs = episodes 的 VecEnv，
env 种子与意图种子固定、不镜像，每个 env 只取第一局 ⇒ 不同 checkpoint 之间可直接比较。"""
from __future__ import annotations

import copy
from contextlib import contextmanager
from types import SimpleNamespace

import statistics
import time

import stg_rl
import torch
from torch import Tensor
from torch.distributions import Categorical

from .cards import EvalSpec, configured_cards
from .actions import TAP_MODES, decision_frames
from .decision import run_window, track_active
from .eval_report import completion_breakdown
from .envwrap import EnvWrapper
from .episodes import EpisodeTracker
from .metrics import window_diagnostics
from .reward import RewardFn


def summarize_eval(records: list[dict]) -> dict[str, float]:
    n = len(records)
    if n == 0:
        return {"episodes": 0.0}

    def mean(k: str) -> float:
        return sum(float(r[k]) for r in records) / n

    def frac(code: int) -> float:
        return sum(1 for r in records if r["done"] == code) / n

    passed = sum(r["done"] == 2 for r in records)
    out = {
        "episodes": float(n), "passed": passed, "survival": passed / n, "death": frac(1), "timeout": frac(3),
        "frames_mean": mean("frames"), "return_mean": mean("return"), "in_r_frac": mean("in_r_frac"),
        "reach_frames_median": float(statistics.median(float(r["reach_frames"]) for r in records)),
        "shift_toggles_per_s": mean("shift_toggles_per_s"), "dir_changes_per_s": mean("dir_changes_per_s"),
        "edge_frac": mean("edge_frac"), "key_presses_per_s": mean("key_presses_per_s"),
        "graze_per_s": mean("graze_per_s"), "close4_frac": mean("close4_frac"), "close12_frac": mean("close12_frac"),
        "dir_changes_in_r_per_s": pooled_rate(records, "dir_changes_in_r", "secs_in_r"),
        "dir_changes_near_per_s": pooled_rate(records, "dir_changes_near", "secs_near"),
        "dir_changes_far_per_s": pooled_rate(records, "dir_changes_far", "secs_far"),
        "quick_frac": mean("quick_frac"), "quick3_frac": mean("quick3_frac"),
        "quick3_per_s": mean("quick3_per_s"),
        "dir_changes_out_r_per_s": pooled_rate(records, "dir_changes_out_r", "secs_out_r"),
    }
    if "mv_segs" in records[0]:
        # 人手指标（实验 N 起）：按总量合并 —— 单局移动段可能很少，逐局平均会被小分母带偏
        out["seg_le2_frac"] = pooled_rate(records, "mv_le2", "mv_segs")
        out["seg_le3_frac"] = pooled_rate(records, "mv_le3", "mv_segs")
        out["motor_override_frac"] = mean("motor_override_frac")
    out.update(window_diagnostics(records))
    return out


def pooled_rate(records: list[dict], count_key: str, secs_key: str) -> float:
    secs = sum(float(r[secs_key]) for r in records)
    return sum(float(r[count_key]) for r in records) / secs if secs > 0 else 0.0


def score(overall: dict) -> tuple[float, float]:
    return float(overall.get("survival", 0.0)), float(overall.get("in_r_frac", 0.0))


def hysteresis_action(logits: Tensor, prev: Tensor, tau: float) -> Tensor:
    """诊断用滞回：只有最优动作的 logit 比上一步动作高出 **超过** τ 才换，否则保持上一步。τ = 0 等价 argmax。"""
    best = logits.argmax(-1)
    keep = logits.max(-1).values - logits.gather(-1, prev.unsqueeze(-1)).squeeze(-1) <= tau
    return torch.where(keep & (tau > 0), prev, best)


def evaluation_precision(cfg: dict, device: torch.device) -> str:
    requested = cfg["eval"]["precision"]
    if requested == "auto":
        if device.type == "cuda":
            with torch.cuda.device(device):
                if torch.cuda.is_bf16_supported(including_emulation=False):
                    return "bf16"
        return "fp32"
    if requested == "train":
        return "bf16" if cfg["ppo"]["amp"] == "bf16" else "fp32"
    return requested


class InferencePolicy:
    """评测单独维护隐状态，混合精度只用于模型前向。"""

    def __init__(self, ppo, batch_size: int, device, precision: str = "fp32"):
        self.device_type = torch.device(device).type
        self.bf16 = precision == "bf16"
        self.ppo = ppo
        self.model = getattr(getattr(ppo, "agent_inference", None), "model", None)
        initial_state = getattr(self.model, "initial_state", None)
        self.state = initial_state(batch_size, device) if initial_state is not None else None

    @torch.no_grad()
    def act(self, feats, greedy: bool, prev_action: Tensor | None = None, hysteresis: float = 0.0) -> Tensor:
        with torch.autocast(self.device_type, dtype=torch.bfloat16, enabled=self.bf16):
            if self.state is not None:
                logits, _, self.state = self.model.forward_step(feats, self.state)
            elif self.model is not None:
                logits, _ = self.model(feats)
            else:
                return self.ppo.act(feats, greedy)
        logits = logits.float()
        if hysteresis > 0:
            return hysteresis_action(logits, prev_action.to(logits.device), hysteresis)
        return logits.argmax(-1) if greedy else Categorical(logits=logits).sample()

    def reset_done(self, done: Tensor) -> None:
        if self.state is not None:
            self.state = self.state.masked_fill((done != 0).unsqueeze(-1), 0.0)


def eval_cfg(cfg: dict) -> dict:
    """评测意图、预热及帧数上限可独立于训练配置；判定点随机增大一律关掉。"""
    name = cfg["eval"].get("intent") or cfg["intent"]["name"]
    motor_off = cfg["eval"].get("motor", "train") == "off" and cfg["motor"]["enabled"]
    hit_on = float(cfg.get("env", {}).get("hit_extra", [0.0, 0.0])[1]) > 0
    card_mix_on = cfg["intent"].get("card_mix_enabled", False)
    env_overrides = {k: cfg["eval"][k] for k in ("warmup_max", "max_frames") if cfg["eval"].get(k) is not None}
    env_threads = int(cfg["eval"].get("env_threads", 0))
    if env_threads:
        env_overrides["threads"] = env_threads
    if name == cfg["intent"]["name"] and not motor_off and not hit_on and not card_mix_on and not env_overrides:
        return cfg
    c = copy.deepcopy(cfg)
    c["intent"]["name"] = name
    c["intent"]["card_mix_enabled"] = False
    if motor_off:
        c["motor"]["enabled"] = False
    if hit_on:   # 评测量的永远是真实判定下的撑过率
        c["env"]["hit_extra"] = [0.0, 0.0]
    if env_overrides:
        c["env"].update(env_overrides)
    return c


def run_group(cfg: dict, ppo, featurizer, image, card: str, rank: int, episodes: int, device,
              hysteresis: float = 0.0) -> list[dict]:
    """逐组单跑：一张卡一个难度，`episodes` 个 env。`[eval].batched = false` 时走这条；也是批量路径的对照基准。"""
    return run_groups(cfg, ppo, featurizer, [(image, card, rank)], episodes, device, hysteresis)[0]


def evaluation_device(cfg: dict, device) -> torch.device:
    requested = cfg["eval"].get("device", "train")
    target = torch.device(device if requested == "train" else requested)
    if target.type == "cuda" and target.index is None:
        target = torch.device("cuda", torch.cuda.current_device())
    return target


def evaluation_measurement(result, cfg, device, elapsed_s):
    """Wall time for a real evaluation and the number of scored first-episode frames."""
    overall = result["overall"]
    frames = round(overall.get("frames_mean", 0.0) * overall["episodes"])
    target = evaluation_device(cfg, device)
    return {"elapsed_s": elapsed_s, "first_episode_frames": frames, "effective_fps": frames / elapsed_s,
            "device": str(target), "policy_precision": evaluation_precision(cfg, target),
            "pool_size": cfg["eval"]["pool_size"], "eval_seed": cfg["eval"]["seed"], "engine": stg_rl.build_info()}


@contextmanager
def evaluation_runtime(cfg: dict, ppo, device):
    source = torch.device(device)
    if source.type == "cuda" and source.index is None:
        source = torch.device("cuda", torch.cuda.current_device())
    target = evaluation_device(cfg, source)
    # 保留抽样评测所用的全局 RNG 状态，CPU 及评测所用 CUDA 设备均恢复。
    devices = [target.index] if target.type == "cuda" else []
    old_threads = torch.get_num_threads()
    eval_threads = int(cfg["eval"].get("torch_threads", 0))
    change_threads = target.type == "cpu" and eval_threads > 0 and eval_threads != old_threads
    modes = []
    try:
        if change_threads:
            torch.set_num_threads(eval_threads)
        with torch.random.fork_rng(devices=devices):
            seed = cfg["eval"].get("seed")
            if seed is not None:
                torch.default_generator.manual_seed(int(seed))
                if target.type == "cuda":
                    with torch.cuda.device(target):
                        torch.cuda.manual_seed(int(seed))
            model = getattr(getattr(ppo, "agent_inference", None), "model", None)
            if source != target:
                model = copy.deepcopy(model).to(target).requires_grad_(False)
                ppo = SimpleNamespace(agent_inference=SimpleNamespace(model=model))
            if isinstance(model, torch.nn.Module):
                modes = [(module, module.training) for module in model.modules()]
                model.eval()
            yield ppo, target
    finally:
        for module, training in modes:
            module.training = training
        if change_threads:
            torch.set_num_threads(old_threads)


def run_groups(cfg: dict, ppo, featurizer, groups: list[tuple], episodes: int, device,
               hysteresis: float = 0.0) -> list[list[dict]]:
    with evaluation_runtime(cfg, ppo, device) as (policy, target):
        return _run_groups(eval_cfg(cfg), policy, featurizer, groups, episodes, target, hysteresis)


def _select_obs(obs, slots: Tensor):
    return type(obs)(**{name: value.index_select(0, slots) if value is not None else None
                       for name, value in vars(obs).items()})


def _run_groups(cfg: dict, ppo, featurizer, groups: list[tuple], episodes: int, device,
               hysteresis: float = 0.0) -> list[list[dict]]:
    """把若干 (image, card, rank) 组并成一批同步推进，返回每组的逐局记录（各 `episodes` 条，按 env 序）。

    逻辑复制编号固定每个首局的引擎种子和运动层随机流。保持动作相同时可以对拍环境轨迹。
    改变前向批量或设备可能改变浮点归约和贪心动作，进而改变后续轨迹。此路径按批内最长首局收尾。
    """
    mode = cfg.get("control", {}).get("mode", "frame")
    if mode in TAP_MODES and hysteresis > 0:
        raise ValueError(f"{mode} does not support action hysteresis")
    n_groups = len(groups)
    native_groups = bool(cfg["eval"].get("native_groups", False))
    if n_groups == 1 and not native_groups:
        image, card, rank = groups[0]
        envw = EnvWrapper(cfg, {card: image}, [stg_rl.Start(card, 0, rank)], device,
                          seed=int(cfg["eval"]["seed"]), num_envs=episodes, mirror=False)
    else:
        envw = EnvWrapper(cfg, {}, [], device, seed=int(cfg["eval"]["seed"]), num_envs=episodes, mirror=False,
                          groups=[({card: image}, stg_rl.Start(card, 0, rank)) for image, card, rank in groups],
                          native_groups=native_groups)
    n_total = episodes * n_groups
    reward_fn = RewardFn(cfg)
    tracker = EpisodeTracker(n_total, device, list(reward_fn.terms), cfg["reward"]["hold_radius"],
                             cfg["reward"]["edge_margin"], envw.frame_skip, cfg["intent"]["interval"][1],
                             control_mode=mode)
    greedy = bool(cfg["eval"]["greedy"])
    first: dict[int, dict] = {}
    obs = envw.reset()
    policy = InferencePolicy(ppo, n_total, device, evaluation_precision(cfg, device))
    compact = (cfg["eval"].get("compact_finished", False) and greedy
               and cfg["intent"]["name"] == "follow_player_v1")
    slots = list(range(n_total))
    active = None
    report_batch = cfg["eval"].get("log_progress", False) and cfg["eval"].get("cpu_workers", 1) == 1
    last_report = time.perf_counter()
    # 每个 env 的第一局最迟在 max_frames 帧内结束（预热发生在 step 内部，不占步数）
    ticks = decision_frames(mode)
    max_steps = int(cfg["env"]["max_frames"]) // (envw.frame_skip * ticks) + 2

    def on_step(prev, nxt, info, mask):
        total, raw = reward_fn(prev, nxt, info)
        if mode == "frame":
            tracker.update(prev, nxt, info, total, raw)
        else:
            tracker.push(track_active(tracker, prev, nxt, info, total, raw, mask))
        return total

    for step in range(max_steps):
        if active is None:
            action = policy.act(featurizer(obs), greedy, obs.prev_action, hysteresis)
        else:
            selected = _select_obs(obs, active)
            requested = policy.act(featurizer(selected), greedy, selected.prev_action, hysteresis)
            action = torch.zeros_like(obs.prev_action).index_copy_(0, active, requested)
        simulated = None
        if mode != "frame" and active is not None:
            simulated = torch.zeros_like(action, dtype=torch.bool).index_fill_(0, active, True)
        obs, done, _ = run_window(envw, obs, action, mode, active=simulated, on_step=on_step,
                                  compact=getattr(reward_fn, "supports_compact_ticks", False))
        policy.reset_done(done if active is None else done.index_select(0, active))
        if (step + 1) % (64 // ticks) == 0:
            for r in tracker.pop_finished():
                first.setdefault(r["env"], r)
            if len(first) == n_total:
                break
            if report_batch and time.perf_counter() - last_report >= 60:
                print(f"[eval] Batch step {step+1} | First episodes finished {len(first)}/{n_total}", flush=True)
                last_report = time.perf_counter()
            if compact:
                keep = [i for i, slot in enumerate(slots) if slot not in first]
                # 至少缩减当前推理批量的四分之一，免去小收益的逐帧 gather/scatter。
                if len(keep) * 4 <= len(slots) * 3:
                    slots = [slots[i] for i in keep]
                    active = torch.tensor(slots, dtype=torch.int64, device=device)
                    if policy.state is not None:
                        index = torch.tensor(keep, dtype=torch.int64, device=device)
                        policy.state = policy.state.index_select(0, index)
    for r in tracker.pop_finished():
        first.setdefault(r["env"], r)
    if len(first) != n_total:
        names = "、".join(f"{card} r{rank}" for _, card, rank in groups[:3])
        raise RuntimeError(f"评测（{names}{' …' if n_groups > 3 else ''}）只收到 {len(first)}/{n_total} 局")
    out = []
    for g in range(n_groups):          # env 编号改回组内编号，与逐组单跑的记录同形
        out.append([{**first[g * episodes + i], "env": i} for i in range(episodes)])
    return out


def evaluate(cfg: dict, ppo, featurizer, images: dict, specs: list[EvalSpec], device, hysteresis: float = 0.0,
             *, include_records: bool = False, card_sources=None) -> dict:
    with evaluation_runtime(cfg, ppo, device) as (policy, target):
        return _evaluate(eval_cfg(cfg), policy, featurizer, images, specs, target, hysteresis, include_records, card_sources)


def _evaluate(cfg, ppo, featurizer, images, specs, device, hysteresis, include_records, card_sources):
    groups = [(s.card, rank) for s in specs for rank in s.ranks]
    if len(set(groups)) != len(groups) or any(s.episodes < 1 for s in specs):
        raise ValueError("evaluation groups must be unique and have at least one episode")
    workers = cfg["eval"].get("cpu_workers", 1)
    pool_size = cfg["eval"].get("pool_size", 0)
    if workers > 1 and (device.type != "cpu" or pool_size):
        raise ValueError("parallel eval.cpu_workers requires CPU evaluation and pool_size=0")
    if pool_size:
        from .eval_pool import pool_records
        records = pool_records(cfg, ppo, featurizer, images, specs, device, hysteresis, card_sources)
    else:
        records = _batched_records(cfg, ppo, featurizer, images, specs, device, hysteresis, card_sources)
    if card_sources is None:
        card_sources = configured_cards(cfg["env"]) if cfg["env"].get("cards_dir") else {}
    return _summarize_records(cfg, specs, records, include_records, card_sources)


def _batched_records(cfg, ppo, featurizer, images, specs, device, hysteresis, card_sources):
    # 局数相同的组同步推进，按 groups_per_batch 限制同时存在的 VecEnv 数；0 表示不切批。
    batched = bool(cfg["eval"].get("batched", True))
    groups_per_batch = int(cfg["eval"].get("groups_per_batch", 0))
    if groups_per_batch < 0:
        raise ValueError("eval.groups_per_batch 必须非负")
    todo: dict[int, list[tuple]] = {}
    for spec in specs:
        for rank in spec.ranks:
            key = spec.episodes if batched else len(todo)
            todo.setdefault(key, []).append((spec, rank))
    records: dict[tuple[str, int], list[dict]] = {}
    log_progress = cfg["eval"].get("log_progress", False)
    total_groups = sum(map(len, todo.values()))
    started = last_report = time.perf_counter()
    completed_frames = 0
    batches = []
    parallel_cpu = device.type == "cpu" and cfg["eval"].get("cpu_workers", 1) > 1
    for items in todo.values():
        batch_size = groups_per_batch or (1 if parallel_cpu else len(items))
        batches.extend((start, items[start:start + batch_size]) for start in range(0, len(items), batch_size))
    if parallel_cpu and not cfg["eval"]["greedy"]:
        raise ValueError("并行 CPU 评测需要 greedy=true")
    if parallel_cpu and len(batches) > 1:
        from .cpu_eval import cpu_batch_results
        if card_sources is None:
            raise ValueError("并行 CPU 评测需要对应的卡片源目录")
        results = cpu_batch_results(cfg, ppo.agent_inference.model, featurizer, card_sources, hysteresis, batches)
    else:
        results = (_run_groups(cfg, ppo, featurizer, [(images[sp.card], sp.card, rk) for sp, rk in batch],
                               batch[0][0].episodes, device, hysteresis) for _, batch in batches)
    for (start, batch), got in zip(batches, results):
        for (sp, rk), recs in zip(batch, got):
            # MultiVecEnv 的 start 是批内组编号；还原到原局数桶中的编号。
            if start:
                for rec in recs:
                    rec["start"] += start
            records[(sp.card, rk)] = recs
        if log_progress:
            completed_frames += sum(r["frames"] for recs in got for r in recs)
            now = time.perf_counter()
            if len(records) < total_groups and now - last_report >= 60:
                elapsed = now - started
                print(f"[eval] Groups {len(records)}/{total_groups} | "
                      f"{completed_frames / elapsed:.0f} first-episode frames/s | Elapsed {elapsed:.0f}s",
                      flush=True)
                last_report = now
    return records


def summarize_eval_subset(cfg, specs, full_records, card_sources):
    """Build a quick report from the same measured first episodes as the full report."""
    groups = {(spec.card, rank): [] for spec in specs for rank in spec.ranks}
    for row in full_records:
        key = (row["card"], row["rank"])
        if key in groups:
            groups[key].append(row)
    for spec in specs:
        for rank in spec.ranks:
            if len(groups[spec.card, rank]) != spec.episodes:
                raise ValueError(f"Incomplete full evaluation for {spec.card} r{rank}")
    return _summarize_records(cfg, specs, groups, False, card_sources)


def _summarize_records(cfg, specs, records, include_records, card_sources):
    result: dict = {"cards": {}, "overall": {}, "by_rank": {}}
    everything: list[dict] = []
    by_rank: dict[int, list[dict]] = {}
    for spec in specs:
        per = result["cards"].setdefault(spec.card, {})
        for rank in spec.ranks:
            recs = records[(spec.card, rank)]
            per[f"r{rank}"] = summarize_eval(recs)
            everything.extend(recs)
            by_rank.setdefault(rank, []).extend(recs)
    result["completion"] = completion_breakdown(result["cards"], card_sources, cfg["eval"].get("focus_cards", []))
    result["overall"] = summarize_eval(everything)
    # 分档聚合：评测集加档之后 `overall` 换了口径，`by_rank.r2` 保持与历史实验同口径可比。
    result["by_rank"] = {f"r{r}": summarize_eval(recs) for r, recs in sorted(by_rank.items())}
    if include_records:
        result["records"] = [{**r, "card": spec.card, "rank": rank, "eval_seed": int(cfg["eval"]["seed"])}
                             for spec in specs for rank in spec.ranks for r in records[spec.card, rank]]
    return result
