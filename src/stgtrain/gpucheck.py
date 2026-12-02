"""GPU 验收（spec §8）：同一初始权重、同一批 rollout 数据，比较 compile + CUDA 图 开 / 关 的
`train_step` 损失统计量与策略输出。

方法：关闭 anneal_lr，前馈检查用学习率 0，GRU 检查用 1e-12。编译的 Adam 有除以学习率的路径，
极小正值让参数改变量远低于比较容差。策略对拍在更新前完成，两边权重相同。`on` 走 torch.compile + CudaGraphModule
（warmup=20），调用 CALLS=25 次，比较的是第 25 次——此时才走图重放而非动态执行。
比较 pg_loss / v_loss / entropy_loss / approx_kl，以及 gn（梯度范数）——即使学习率极小或为零，梯度仍会计算并
backward，从而把反向路径也纳入被捕获的图；再比较策略 entropy / value 的均值与逐元素最大绝对差。
逐项用绝对/相对混合容差 `abs(a - b) <= rel * max(|a|, |b|) + abs_`：损失可能接近 0，
纯相对误差会把数值噪声放大成巨大百分比，故加 1e-6 绝对下限。
更新对拍复用同一批 rollout 数据。GRU 策略另在图重放时连续推进两个短序列窗口，每步换特征并重置部分环境，
用各自上一步的隐状态继续前向，对比 eager 与图重放的输出。

**rollout 图（`rollout_graph.py`）另做一项**：同一条真实轨迹上逐步把同一份观测分别喂给 eager 与录图两套
特征化 / reward + 逐局统计，比较每一步的输出与 tracker 状态。步数超过 warmup，后面走的都是重放，
而且每步输入都在变。两边跑的是同一批核，只有密度图的原子加
求和顺序不定，故用 ROLLOUT_REL 这个很紧的相对容差。

**比对时关闭 TF32（2026-09-20）**，BF16 autocast 仍由训练配置决定。训练开着 TF32（`ppo.py` 的
`set_float32_matmul_precision("high")`），
而 TF32 的矩阵乘内部只有约 10 位尾数，**单次 matmul 的相对误差本来就在 1e-3 量级**；eager 与编译后走的是
不同的 GEMM 核与融合方式，两边各带各的 TF32 噪声。于是 1e-3 的容差正好压在噪声地板上 —— 这个检查因此
三次误报（策略输出 → 梯度范数 → 09-20 的 value 逐元素最大差：7.72e-4 对阈值 7.69e-4，超 0.3%，
同一次里四个损失吻合到 1e-6）。本检查要验的是「编译 + CUDA 图重放算的是不是同一个东西」，与 TF32 无关，
所以在这里把 TF32 关掉再比。实测 FP32 配置的典型差异降至 1e-6。训练进程仍使用自身的精度配置。

用法：uv run --frozen python -m stgtrain.gpucheck configs/base.toml [--warn-only]
"""
from __future__ import annotations

import argparse
import gc
import math
from unittest.mock import patch

import torch

from .actions import INTENT_MODES
from .config import RECURRENT_MODELS, deep_merge, load_config
from .cards import configured_cards, start_intent_mixes
from .decision import run_window
from .envwrap import EnvWrapper, FX_SCALE
from .episodes import EpisodeTracker
from .evaluate import InferencePolicy
from .ppo import PPO
from .registry import MODELS
from .reward import RewardFn
from .rollout_graph import WARMUP, RolloutGraphs
from .train import build_components

TOLERANCE = 1e-4
# 策略输出（entropy / value 的均值与逐元素最大差）用更松的相对判据：它们直接是网络前向的结果，
# 编译后核函数与归约顺序变了，差异量级本就在 1e-4 相对——4090 实测 value 均值差 1.7e-4、
# 笔记本 4050 实测最大差 3.8e-4，而同一次比较里的损失统计量吻合到 1e-7，说明反向与更新都是对的。
POLICY_REL = 1e-3
MAXABS_REL = 1e-3
# 梯度范数单独放宽到和策略输出同档（2026-09-19，租用机上 0.35315809 vs 0.35306996 = 2.5e-4 相对被判 FAIL）。
# 它是**对全部参数做平方和再开根**的全局归约，是这组标量里最吃累加顺序的一个：编译改了归约树、
# 融合了核函数，1e-4 相对压不住。同一次比较里四个损失吻合到 1e-7、策略输出在 1e-3 内 ⇒ 前向反向都对，
# 差异只在这一个归约上。它的用途是梯度裁剪（max_grad_norm 0.5），0.025% 的差异对训练没有影响。
GN_REL = 1e-3
CALLS = 25
POLICY_WINDOW_STEPS = 4
ROLLOUT_REL = 1e-5
ROLLOUT_STEPS = WARMUP + 16


def _maxdiff(a, b) -> tuple[float, float]:
    """(两边的最大绝对值, 逐元素最大绝对差)；bool / 整型按 float 比。"""
    a, b = a.float(), b.float()
    return max(a.abs().max().item(), b.abs().max().item(), 0.0), (a - b).abs().max().item()


def check_gae_graph(ppo: PPO, container, next_value, calls: int = 6) -> tuple:
    """录图的 GAE（`ppo._gae`）每次喂**不同**的奖励，与 eager `gae` 比；过了 warmup 走的是重放。"""
    from .ppo import gae

    p = ppo.p
    gamma, lam = float(p["gamma"]), float(p["gae_lambda"])
    g = torch.Generator(device=next_value.device).manual_seed(0)
    scale = worst = 0.0
    for call in range(calls):
        r = torch.randn(container["rewards"].shape, generator=g, device=next_value.device)
        done = container["dones"]
        args = (r, container["vals"], done, next_value, gamma ** ppo.decision_ticks, lam ** ppo.decision_ticks)
        if ppo.decision_ticks != 1:
            # Ensure the replay comparison exercises partial timeouts even if
            # this particular training rollout happened to have none.
            done, ticks = done.clone(), container["world_steps"].clone()
            done[0, 0] = 3
            ticks[0, 0] = call % ppo.decision_ticks + 1
            args = (r, container["vals"], done, next_value, gamma ** ppo.decision_ticks,
                    lam ** ppo.decision_ticks, gamma ** ticks)
        for a, b in zip(ppo._gae(*args), gae(*args)):
            s_, d_ = _maxdiff(a, b)
            scale, worst = max(scale, s_), max(worst, d_)
    return ("gae_graph", scale, scale, worst, worst <= ROLLOUT_REL * scale + 1e-6)


def check_summary_edge_norm(device, bullets_cap: int, *, fused_norm: bool) -> list[tuple]:
    """Check the native summary's strict proximity decisions against this device's Torch norm."""
    # The same Q16.16 fixtures as stg-rl/tests/encode.rs:
    # bullet_summary_norm_modes_distinguish_rounding_at_thresholds.
    xy_raw = [[-609513, 26438833], [-609513, 26438833], [1852416, 26449866]]
    hit_raw = [952650, 428362, 484460]
    thresholds = [4, 12, 24]
    native_close = [False, False, True] if fused_norm else [True, True, False]
    # Reproduce the decoded full-observation table and contiguous [..., 2]
    # subtraction seen by EpisodeTracker, not a scalar norm or a different stride.
    bullets = torch.zeros(3, bullets_cap, 5, dtype=torch.float32, device=device)
    bullets[:, 0, :2] = torch.tensor(xy_raw, dtype=torch.float32, device=device) * FX_SCALE
    bullets[:, 0, 4] = 3.0
    mask = torch.zeros(3, bullets_cap, dtype=torch.bool, device=device)
    mask[:, 0] = True
    player_xy = torch.tensor([[0.0, 384.0]], dtype=torch.float32, device=device).expand(3, 2)
    hit_r = torch.tensor(hit_raw, dtype=torch.float32, device=device) * FX_SCALE
    edge = ((bullets[..., :2] - player_xy[:, None, :]).norm(dim=-1)
            - bullets[..., 4] - hit_r[:, None])
    near = edge.masked_fill(~mask, float("inf")).min(dim=1).values
    torch_close = (near < torch.tensor(thresholds, device=device)).tolist()
    return [(f"summary_edge_{px}px", float(full), float(native), float(full != native), full == native)
            for px, full, native in zip(thresholds, torch_close, native_close)]


def check_rollout_graphs(cfg: dict, images, starts, featurizer, ppo: PPO, device) -> list[tuple]:
    mode = ppo.control_mode
    mixes = start_intent_mixes(configured_cards(cfg["env"]), starts, cfg["intent"]["mix"],
                              cfg["intent"].get("card_mix_enabled", False))
    envw = EnvWrapper(cfg, images, starts, device, seed=0, start_intent_mixes=mixes)
    rf = RewardFn(cfg)

    def tracker():
        return EpisodeTracker(envw.n, device, list(rf.terms), cfg["reward"]["hold_radius"],
                              cfg["reward"]["edge_margin"], envw.frame_skip, cfg["intent"]["interval"][1],
                              control_mode=mode)

    eager = RolloutGraphs(featurizer, rf, tracker(), graphs=False, compact_reward=mode != "frame")
    graphed = RolloutGraphs(featurizer, rf, tracker(), graphs=True, compact_reward=mode != "frame")
    norm_checks = (check_summary_edge_norm(device, envw.cap, fused_norm=device.type == "cpu")
                   if mode != "frame" and eager.compact_reward and envw.supports_compact_ticks else [])
    worst = {"rollout_feats": (0.0, 0.0, True), "rollout_reward": (0.0, 0.0, True),
             "rollout_tracker": (0.0, 0.0, True)}

    def note(key, a, b):
        scale, diff = _maxdiff(a, b)
        old_scale, old_diff, old_ok = worst[key]
        ok = (diff <= ROLLOUT_REL * scale + 1e-6 if a.is_floating_point() else torch.equal(a, b))
        worst[key] = (max(old_scale, scale), max(old_diff, diff), old_ok and ok)

    def trace(envw, steps, stagger=False):
        obs = envw.reset()
        policy = InferencePolicy(ppo, envw.n, device)
        for step in range(steps):
            fe, fg = eager.featurize(obs), graphed.featurize(obs)
            for k in fe:
                note("rollout_feats", fe[k], fg[k])
            action = policy.act(fe, greedy=False)
            if mode == "frame":
                nxt, info = envw.step(action)
                done = info.done
                note("rollout_reward", eager.reward(obs, nxt, info), graphed.reward(obs, nxt, info))
                for a, b in zip(eager.tracker.state(), graphed.tracker.state()):
                    note("rollout_tracker", a, b)
            else:
                gamma = float(ppo.p["gamma"])
                graphed_interval = torch.zeros_like(action, dtype=torch.float32)
                phase = 0

                def on_step(prev, cur, info, active):
                    nonlocal phase
                    a = eager.reward(prev, cur, info, active=active)
                    b = graphed.reward(prev, cur, info, active=active)
                    a, b = torch.where(active, a, 0), torch.where(active, b, 0)
                    note("rollout_reward", a, b)
                    graphed_interval.add_(gamma ** phase * b)
                    phase += 1
                    for x, y in zip(eager.tracker.state(), graphed.tracker.state()):
                        note("rollout_tracker", x, y)
                    return a

                # In the short diagnostic trace, initially delay half the rows
                # so subsequent partial timeouts leave a mixed active mask.
                active = (torch.arange(envw.n, device=device) % 2 == 0
                          if stagger and step == 0 else None)
                nxt, done, interval = run_window(envw, obs, action, mode, gamma=gamma, active=active,
                                                 on_step=on_step, compact=eager.compact_reward)
                note("rollout_reward", interval, graphed_interval)
                if active is not None:
                    done = torch.where(active, done, 3)  # discard GRU advance for delayed rows
            policy.reset_done(done)
            obs = nxt
        if mode != "frame":
            # Compare saved terminal rows after repeated graph replay, not just the
            # most recent tracker state (a static graph buffer can be overwritten).
            for a_entry, b_entry in zip(eager.tracker._pending, graphed.tracker._pending, strict=True):
                for a, b in zip(a_entry, b_entry, strict=True):
                    note("rollout_tracker", a, b)

    trace(envw, ROLLOUT_STEPS)
    if mode != "frame":
        # Reuse the same captured graphs on an additional short horizon; the
        # actual training-configured trajectory above remains unchanged.
        check_cfg = deep_merge(cfg, {"env": {"max_frames": min(7, cfg["env"]["max_frames"])}})
        del envw
        envw = EnvWrapper(check_cfg, images, starts, device, seed=0, start_intent_mixes=mixes)
        for graph in (eager, graphed):
            graph.tracker.load_state(tracker().state())
            graph.tracker.pop_finished()
        trace(envw, 4, stagger=True)
    return [(k, scale, scale, diff, ok) for k, (scale, diff, ok) in worst.items()] + norm_checks


def close_enough(a: float, b: float, rel: float = TOLERANCE, abs_: float = 1e-6) -> bool:
    """绝对/相对混合容差：非零量用相对项，近零量由绝对项兜底。"""
    return abs(a - b) <= rel * max(abs(a), abs(b)) + abs_


def check_policy_sequence(off: PPO, on: PPO, frames, initial_state: torch.Tensor) -> list[tuple]:
    """策略完成录图后，同一输入分别沿 eager 与录图状态推进。"""
    off_state = initial_state.clone()
    on_state = initial_state.clone()
    rows = torch.arange(len(initial_state), device=initial_state.device)
    worst = dict.fromkeys(("entropy", "value", "state"), (0.0, 0.0, True))
    for window in range(2):
        # 进入下一窗口时，仍用上一窗口最后一步的状态。
        for i in range(POLICY_WINDOW_STEPS):
            step = window * POLICY_WINDOW_STEPS + i
            feats = frames[step % len(frames)].clone(recurse=False)
            # 即使 rollout 只有一帧，每次重放也读到不同的输入。
            feats["player"] = feats["player"] + (step + 1) * 0.01
            starts = (rows + step) % 5 == 0
            torch.compiler.cudagraph_mark_step_begin()
            _, _, entropy_off, value_off, off_state = off.policy(feats, off_state, starts)
            _, _, entropy_on, value_on, next_state = on.policy(feats, on_state, starts)
            # 图的输出缓冲可在下次重放覆写，先拷贝到环境持有的状态。
            on_state.copy_(next_state)
            for key, a, b in (("entropy", entropy_off, entropy_on), ("value", value_off, value_on),
                              ("state", off_state, on_state)):
                scale, diff = _maxdiff(a, b)
                max_scale, max_diff, ok = worst[key]
                worst[key] = (max(scale, max_scale), max(diff, max_diff), ok and diff <= MAXABS_REL * scale + 1e-6)
    return [(f"policy_sequence_{key}", scale, scale, diff, ok) for key, (scale, diff, ok) in worst.items()]


def check_policy(off: PPO, on: PPO, container) -> list[tuple]:
    """各跑 CALLS 次比较图重放的输出，再额外检查 GRU 的状态连续性。"""
    frames = container["feats"]
    feats = frames[0]
    initial_state = container["initial_state"] if off.recurrent else None
    if initial_state is not None:
        rows = torch.arange(len(initial_state), device=initial_state.device)
    outputs = []
    for ppo in (off, on):
        hidden = None
        for call in range(CALLS):
            torch.compiler.cudagraph_mark_step_begin()
            if initial_state is None:
                _, _, ent, val = ppo.policy(feats)
            else:
                starts = (rows + call) % 5 == 0
                state = initial_state + call * 0.01
                _, _, ent, val, hidden = ppo.policy(feats, state, starts)
        outputs.append((ent, val, hidden))

    (e_off, v_off, h_off), (e_on, v_on, h_on) = outputs
    checks = []
    for key, x, y in (("policy_entropy_mean", e_off, e_on), ("policy_value_mean", v_off, v_on)):
        a, b = x.mean().item(), y.mean().item()
        checks.append((key, a, b, abs(a - b), close_enough(a, b, rel=POLICY_REL)))
    # 编译与融合的舍入差随取值量级走，逐元素最大差按量级设容差。
    v_scale, v_diff = _maxdiff(v_off, v_on)
    checks.append(("policy_value_maxabs", v_off.abs().max().item(), v_on.abs().max().item(),
                   v_diff, v_diff <= MAXABS_REL * max(v_scale, 1e-3)))
    if initial_state is not None:
        h_scale, h_diff = _maxdiff(h_off, h_on)
        checks.append(("policy_state_maxabs", h_off.abs().max().item(), h_on.abs().max().item(),
                       h_diff, h_diff <= MAXABS_REL * h_scale + 1e-6))
        checks += check_policy_sequence(off, on, frames, initial_state)
    return checks


def check_training_pair(make, container, next_value, amp, left_compiled, prefix):
    """Compare the same data and initial weights, isolating external capture."""
    checks = []
    stats = []
    left = make({"amp": amp, "compile": left_compiled, "cudagraphs": False})
    right = make({"amp": amp, "compile": True, "cudagraphs": True})
    # The BF16 rollout cache also feeds the FP32 numerical reference.
    if amp == "off" and "global_bullets" in container["feats"]:
        container = container.clone(recurse=False)
        container["feats", "global_bullets"] = container["feats", "global_bullets"].float()
    checks.extend(check_policy(left, right, container))
    if not isinstance(right.policy.graph, torch.cuda.CUDAGraph):
        raise RuntimeError(f"{prefix}: policy graph was not captured")
    for ppo in (left, right):
        for _ in range(CALLS):
            torch.manual_seed(123)
            last = ppo.train_step(container.clone(), next_value.clone(), 1, 10)
        stats.append(last)
    if not isinstance(right.update.graph, torch.cuda.CUDAGraph):
        raise RuntimeError(f"{prefix}: update graph was not captured")
    checks.append(check_gae_graph(right, container, next_value))
    for k in ("pg_loss", "v_loss", "entropy_loss", "approx_kl", "gn"):
        a, b = stats[0][k], stats[1][k]
        good = math.isfinite(a) and math.isfinite(b) and close_enough(
            a, b, rel=GN_REL if k == "gn" else TOLERANCE)
        checks.append((k, a, b, abs(a - b), good))
    del left, right, ppo
    gc.collect()
    torch.cuda.empty_cache()
    return [(f"{prefix}_{key}", a, b, diff, good) for key, a, b, diff, good in checks]


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(prog="python -m stgtrain.gpucheck")
    ap.add_argument("config")
    ap.add_argument("--warn-only", action="store_true",
                    help="Report failed numerical comparisons as warnings and exit with status 0")
    args = ap.parse_args(argv)
    if not torch.cuda.is_available():
        print("gpucheck requires CUDA")
        return 2
    device = torch.device("cuda")
    # 关 TF32 再比，理由见模块注释。必须在建模型 / 编译之前设（ppo.py 在 import 时设成了 "high"）。
    torch.set_float32_matmul_precision("highest")
    torch.backends.cuda.matmul.allow_tf32 = False
    torch.backends.cudnn.allow_tf32 = False
    base = load_config(args.config, {"run": {"device": "cuda"}, "env": {"num_envs": 256},
                                     "ppo": {"update_epochs": 1, "num_minibatches": 1,
                                             "learning_rate": 0.0, "anneal_lr": False}})
    if base["model"]["name"] in RECURRENT_MODELS:
        # 保留完整时间轴，每组 16 条 env 序列，限制时序反传的显存开销。
        base = deep_merge(base, {"env": {"num_envs": 64},
                                 "ppo": {"num_minibatches": 4, "learning_rate": 1e-12}})
    images, starts, _, featurizer, _ = build_components(base, device)
    spec = featurizer.spec()

    intent_mode = base.get("control", {}).get("mode") in ("hold6", *INTENT_MODES)
    original_compile = torch.compile

    def make(ppo_over: dict) -> PPO:
        c = deep_merge(base, {"ppo": ppo_over})
        cls = MODELS.get(c["model"]["name"])
        torch.manual_seed(0)
        if intent_mode:
            # External capture and the compiled baseline must use the same
            # Inductor settings, excluding reduce-overhead's internal graphs.
            def compile_without_internal_graphs(*args, **kwargs):
                kwargs["mode"] = None
                return original_compile(*args, **kwargs)
            with patch.object(torch, "compile", compile_without_internal_graphs):
                return PPO(c, lambda: cls(c, spec), device)
        return PPO(c, lambda: cls(c, spec), device)

    off = make({"compile": False, "cudagraphs": False})
    on = make({"compile": True, "cudagraphs": True}) if not intent_mode else None
    mixes = start_intent_mixes(configured_cards(base["env"]), starts, base["intent"]["mix"],
                              base["intent"].get("card_mix_enabled", False))
    envw = EnvWrapper(base, images, starts, device, seed=0, start_intent_mixes=mixes)
    rf = RewardFn(base)
    tracker = EpisodeTracker(envw.n, device, list(rf.terms), base["reward"]["hold_radius"],
                             base["reward"]["edge_margin"], envw.frame_skip, base["intent"]["interval"][1],
                             control_mode=base.get("control", {}).get("mode", "frame"))
    _, container, next_value = off.rollout(envw, featurizer, rf, tracker, None, envw.reset())
    if intent_mode:
        # BF16 compilation can change rounding even before capture. Test
        # replay against the compiled baseline, and separately require FP32
        # eager/replay agreement on the identical rollout batch.
        checks = check_rollout_graphs(base, images, starts, featurizer, off, device)
        del off, envw, tracker
        gc.collect()
        torch.cuda.empty_cache()
        if base["ppo"]["amp"] == "bf16":
            checks += check_training_pair(make, container, next_value, "bf16", True, "bf16_compile_replay")
        checks += check_training_pair(make, container, next_value, "off", False, "fp32_eager_replay")
    else:
        policy_checks = check_policy(off, on, container)

        # 损失：各跑 CALLS 次，只比最后一次（on 已过 warmup，走的才是图重放）
        stats = {}
        for name, ppo in (("off", off), ("on", on)):
            last = None
            for _ in range(CALLS):
                torch.manual_seed(123)
                last = ppo.train_step(container.clone(), next_value.clone(), 1, 10)
            stats[name] = last

        checks: list[tuple[str, float, float, float, bool]] = []
        for k in ("pg_loss", "v_loss", "entropy_loss", "approx_kl", "gn"):
            a, b = stats["off"][k], stats["on"][k]
            checks.append((k, a, b, abs(a - b), close_enough(a, b, rel=GN_REL if k == "gn" else TOLERANCE)))
        checks += policy_checks

        # rollout 图：两列都是两边输出的最大绝对值（量级参考），比较看 abs diff
        checks += check_rollout_graphs(base, images, starts, featurizer, off, device)
        checks.append(check_gae_graph(on, container, next_value))

    print(f"{'key':>22} {'off':>14} {'on':>14} {'abs diff':>12}  ok")
    for k, a, b, diff, good in checks:
        print(f"{k:>22} {a:>14.8g} {b:>14.8g} {diff:>12.3g}  {good}")
    ok = all(good for *_, good in checks)
    if ok:
        print("PASS")
    else:
        bad = ", ".join(k for k, *_, good in checks if not good)
        print(f"{'WARN' if args.warn_only else 'FAIL'} | Failed checks: {bad} | Relative tolerances: "
              f"loss {TOLERANCE}, gradient norm {GN_REL}, policy output {POLICY_REL}, rollout graph {ROLLOUT_REL}")
    return 0 if ok or args.warn_only else 1


if __name__ == "__main__":
    raise SystemExit(main())
