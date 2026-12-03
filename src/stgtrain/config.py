"""配置：默认值 + TOML 读写 + 校验（spec §4 / §5）。reward 项名的合法性由 reward.RewardFn 校验。"""
from __future__ import annotations

import copy
import json
import math
import tomllib
from pathlib import Path

RECURRENT_MODELS = ("set_attn_mq_gru", "set_attn_mq_global_gru")

DEFAULTS: dict = {
    "run": {"seed": 1, "device": "auto", "total_updates": 2000, "ckpt_every": 50, "eval_every": 50,
            "torch_threads": 2, "max_minutes": 0.0, "lr_schedule_updates": 0},
    "env": {"cards_dir": "cards", "card_pool": "verified", "shooting_enabled": True, "card_filter": {"sources": [], "tags": [], "ids": [], "exclude_synthetic_kinds": []},
            "eval_splits": "eval/splits.toml", "shot_profile": "", "num_envs": 2048, "threads": 0,
            "frame_skip": 1, "max_frames": 3600, "warmup_max": 120, "bullets_cap": 1024, "ranks": [2],
            "mirror": True, "strict_ranks": False,
            # 判定点随机增大（实验 S）：每局每 env 抽 m ~ U[lo, hi] px 追加到自机中弹判定半径，对模型不可见；
            # 死亡由引擎按放大的判定真判（stg_rl ≥ 0.4.0 的 set_hit_radius_extra）。[0, 0] = 关。评测一律关。
            "hit_extra": [0.0, 0.0]},
    "control": {"mode": "frame"},
    "intent": {"name": "lower_half_uniform_v1", "margin": 16.0, "interval": [120, 300],
               "card_mix_enabled": False,
               "mix": {"follow": 0.6, "anchor": 0.3, "free": 0.1}},
    "curriculum": {"enabled": True, "interval": 20, "ema_decay": 0.98, "alpha": 1.0, "fail_floor": 0.05,
                   "fail_ceil": 0.95, "w_lo": 0.25, "w_hi": 4.0, "min_episodes": 30,
                   "laser_stratified": False},
    # 手部运动层（实验 N）：策略只说「想按哪个方向」，实际按出去的由 envwrap.MotorLayer 决定。
    # hold = 每段方向最短保持帧数的抽样区间（闭区间，换段时抽，对模型不可见）；delay = 变向生效延迟的抽样区间。
    "motor": {"enabled": False, "hold": [2, 6], "delay": [0, 0], "slow": False,
              "intent_delay_p_one": 0.5, "tap_duration_probs": [0.25, 0.5, 0.25]},   # slow：低速键也过运动层（N3）
    "featurize": {"name": "danger_topk_v3", "k_bullets": 64, "k_enemies": 8, "horizon": 60, "d_max": 128.0},
    "model": {"name": "set_attn_v1", "d": 64, "heads": 4, "trunk": 256},
    "reward": {"hold_radius": 24.0, "edge_margin": 16.0, "quick_frames": 3, "action_source": "executed",
               "mask_free_position_terms": False,
               "terms": {"death": 10.0, "follow_shaping": 1.0, "hold": 0.01, "segment_survived": 10.0,
                         "key_press": 0.0, "quick_change": 0.0, "shift_toggle": 0.0, "edge_hug": 0.0}},
    "ppo": {"num_steps": 64, "gamma": 0.995, "gae_lambda": 0.95, "num_minibatches": 8, "update_epochs": 4,
            "clip_coef": 0.2, "clip_vloss": True, "ent_coef": 0.01, "vf_coef": 0.5, "max_grad_norm": 0.5,
            "learning_rate": 3e-4, "anneal_lr": True, "norm_adv": True, "compile": True, "cudagraphs": True,
            # rollout_cudagraphs：把每步的特征化、reward + 逐局统计各录成一张 CUDA 图（rollout_graph.py），
            # 省掉逐个小核的启动开销；只在 CUDA 上生效。开着时特征化的子阶段计时（feat_*）不再单独出现。
            "rollout_cudagraphs": True,
            # amp："off" = fp32（矩阵乘走 TF32）；"bf16" = rollout 与更新的模型前向都包 bf16 autocast，
            # 参数、Adam 与损失仍是 fp32。评测直接调模型，照旧 fp32（与部署的 fp32 ONNX 一致）。
            "amp": "off"},
    # eval.intent 把**评测用的意图钉死**，与训练意图解耦：实验 I 用 mixed_v1 训练，评测仍走规范的
    # 跟点档，撑过率才跟 G0/H 同口径可比（锚点 / 自由档的数字用 eval_ckpt --intent 单独跑）。
    # eval.motor："train" = 评测沿用 [motor]（主判据，与训练同分布）；"off" = 评测关掉运动层。
    "eval": {"episodes": 32, "greedy": True, "seed": 12345, "intent": "lower_half_uniform_v1", "motor": "train",
             # batched：把局数相同的评测组并成一批同步推进（一次前向），墙钟从各组之和变成最慢一组；false = 逐组单跑
             "batched": True, "groups_per_batch": 0, "pool_size": 0, "precision": "auto", "all_card_ranks": [],
             "device": "train", "env_threads": 0, "torch_threads": 0, "native_groups": False,
             "cpu_workers": 1, "compact_finished": False, "log_progress": False, "quick_checkpoints": True, "quick_cards": [], "focus_cards": [], "full_every": 0},
    "log": {"tensorboard": True, "perf_sync_every": 20, "sample_hz": 1.0},
    "bench": {"seconds": 10.0, "num_envs": [512, 1024, 2048, 4096]},
}

# 这些 section 的子键允许自由增删（模型/特征化器/意图/reward 项各有自己的参数）。
_FREE_SECTIONS = {("model",), ("featurize",), ("intent",), ("reward", "terms")}


def deep_merge(base: dict, over: dict) -> dict:
    out = copy.deepcopy(base)
    for k, v in over.items():
        if isinstance(v, dict) and isinstance(out.get(k), dict):
            out[k] = deep_merge(out[k], v)
        else:
            out[k] = copy.deepcopy(v)
    return out


def _check_keys(cfg: dict, ref: dict, path: tuple[str, ...] = ()) -> None:
    if path in _FREE_SECTIONS:
        return
    for k, v in cfg.items():
        if path == ("env",) and k == "force_enemy_invulnerable":
            continue  # Optional so an unset snapshot still uses each card's default.
        if path == ("eval",) and k in ("warmup_max", "max_frames"):
            continue  # Absent overrides inherit the training environment's frame limits.
        if k not in ref:
            raise ValueError(f"未知配置键 {'.'.join(path + (k,))}")
        if isinstance(v, dict) and isinstance(ref[k], dict):
            _check_keys(v, ref[k], path + (k,))


def validate(cfg: dict) -> None:
    _check_keys(cfg, DEFAULTS)
    run, env, ppo, feat, intent = cfg["run"], cfg["env"], cfg["ppo"], cfg["featurize"], cfg["intent"]
    horizon = run["lr_schedule_updates"]
    if type(horizon) is not int or (horizon != 0 and horizon < run["total_updates"]):
        raise ValueError("run.lr_schedule_updates must be 0 or at least run.total_updates")
    model = cfg["model"]["name"]
    recurrent = model in RECURRENT_MODELS
    if "global_sparse_enabled" in cfg["model"]:
        if model != "set_attn_mq_global_gru" or not isinstance(cfg["model"]["global_sparse_enabled"], bool):
            raise ValueError("model.global_sparse_enabled is a boolean option for set_attn_mq_global_gru")
    if "gru_layer_norm" in cfg["model"]:
        if not recurrent or not isinstance(cfg["model"]["gru_layer_norm"], bool):
            raise ValueError("model.gru_layer_norm 须为布尔值，仅适用于 GRU 模型")
    if "readout_null" in cfg["model"]:
        if (model not in ("set_attn_mq", *RECURRENT_MODELS)
                or not isinstance(cfg["model"]["readout_null"], bool)):
            raise ValueError("model.readout_null 须为布尔值，仅适用于近场 MQ readout 和 GRU 模型")
    if "density_enabled" in cfg["model"]:
        density_models = ("set_attn_v3", "set_attn_mq", "set_attn_mq_global", *RECURRENT_MODELS)
        if cfg["model"]["name"] not in density_models or not isinstance(cfg["model"]["density_enabled"], bool):
            raise ValueError(f"model.density_enabled 须为布尔值，支持的模型为 {density_models}")
    global_model = model in ("set_attn_mq_global", "set_attn_mq_global_gru")
    global_feat = feat["name"] == "danger_topk_global"
    if global_model != global_feat:
        raise ValueError("global MQ models require danger_topk_global, and vice versa")
    if global_feat:
        if env["bullets_cap"] != 1024 or feat.get("k_global_bullets", 1024) not in (512, 1024):
            raise ValueError("danger_topk_global requires bullets_cap=1024 and k_global_bullets=512/1024")
        if feat.get("frame", "target") != "static" or feat.get("dt", True) is not False:
            raise ValueError("danger_topk_global requires frame=static, dt=false")
        if cfg["model"].get("density_enabled", False):
            raise ValueError("set_attn_mq_global has no density branch")
    if run["device"] not in ("auto", "cuda", "cpu"):
        raise ValueError(f"run.device 须为 auto/cuda/cpu，得 {run['device']!r}")
    if env["num_envs"] < 1 or env["frame_skip"] < 1 or env["max_frames"] < 1:
        raise ValueError("env.num_envs / frame_skip / max_frames 须 ≥ 1")
    if not isinstance(env["shot_profile"], str):
        raise ValueError("env.shot_profile 须为 JSON 文件路径字符串（空字符串采用引擎默认射击）")
    if "force_enemy_invulnerable" in env and not isinstance(env["force_enemy_invulnerable"], bool):
        raise ValueError("env.force_enemy_invulnerable 须为布尔值")
    if env["card_pool"] not in ("verified", "full"):
        raise ValueError("env.card_pool 须为 verified/full")
    if not isinstance(env["shooting_enabled"], bool):
        raise ValueError("env.shooting_enabled 须为布尔值")
    for key, value in env["card_filter"].items():
        if not isinstance(value, list) or any(not isinstance(item, str) for item in value):
            raise ValueError(f"env.card_filter.{key} 须为字符串列表")
    if cfg["reward"]["action_source"] not in ("executed", "request"):
        raise ValueError("reward.action_source 须为 executed/request")
    if not isinstance(cfg["reward"]["mask_free_position_terms"], bool):
        raise ValueError("reward.mask_free_position_terms 须为布尔值")
    if cfg["reward"]["action_source"] == "request" and env["frame_skip"] != 1:
        raise ValueError("request 动作奖励目前要求 env.frame_skip=1")
    control = cfg["control"]["mode"]
    if control not in ("frame", "hold4", "hold6", "tap4", "intent4", "intent6"):
        raise ValueError("control.mode 须为 frame、hold4、hold6、tap4、intent4 或 intent6")
    if control != "frame" and env["frame_skip"] != 1:
        raise ValueError("决策窗口按世界帧执行，要求 env.frame_skip=1")
    if control != "frame" and not recurrent:
        raise ValueError("窗口实验使用 MQ GRU 模型")
    if not 1 <= env["bullets_cap"] <= 8192:
        raise ValueError(f"env.bullets_cap 须在 1..=8192，得 {env['bullets_cap']}")
    if not env["ranks"] or any(not 0 <= r <= 4 for r in env["ranks"]):
        raise ValueError(f"env.ranks 须非空且每项在 0..=4，得 {env['ranks']}")
    if not isinstance(env["strict_ranks"], bool):
        raise ValueError("env.strict_ranks 须为布尔值")
    evaluation = cfg["eval"]
    ranks = evaluation["all_card_ranks"]
    if not isinstance(ranks, list) or any(type(r) is not int or not 0 <= r <= 4 for r in ranks) or len(set(ranks)) != len(ranks):
        raise ValueError("eval.all_card_ranks 须为 0..=4 的不重复难度列表")
    if evaluation["device"] not in ("train", "cpu", "cuda"):
        raise ValueError("eval.device 须为 train、cpu 或 cuda")
    for key in ("native_groups", "compact_finished", "log_progress"):
        if not isinstance(evaluation[key], bool):
            raise ValueError(f"eval.{key} 须为布尔值")
    for key in ("quick_cards", "focus_cards"):
        ids = evaluation[key]
        if (not isinstance(ids, list) or any(not isinstance(cid, str) or not cid.strip() for cid in ids)
                or len(set(ids)) != len(ids)):
            raise ValueError(f"eval.{key} 须为不重复的卡号列表")
    if type(evaluation["quick_checkpoints"]) is not bool:
        raise ValueError("eval.quick_checkpoints must be true or false")
    if evaluation["precision"] not in ("auto", "fp32", "bf16", "train"):
        raise ValueError("eval.precision must be auto, fp32, bf16 or train")
    for key, lower in (("groups_per_batch", 0), ("pool_size", 0), ("env_threads", 0), ("torch_threads", 0), ("cpu_workers", 1),
                       ("full_every", 0), ("warmup_max", 0), ("max_frames", 1)):
        if key in evaluation and (type(evaluation[key]) is not int or evaluation[key] < lower):
            raise ValueError(f"eval.{key} 须为至少 {lower} 的整数")
    if not 1 <= feat["k_bullets"] <= env["bullets_cap"]:
        raise ValueError(f"featurize.k_bullets 须在 1..=bullets_cap({env['bullets_cap']})，得 {feat['k_bullets']}")
    if not isinstance(feat.get("target_valid", False), bool):
        raise ValueError("featurize.target_valid 须为布尔值")
    if not 1 <= feat["k_enemies"] <= 256:
        raise ValueError(f"featurize.k_enemies 须在 1..=256，得 {feat['k_enemies']}")
    cur = cfg["curriculum"]
    if not 0.0 < cur["ema_decay"] < 1.0:
        raise ValueError(f"curriculum.ema_decay 须在 (0,1)，得 {cur['ema_decay']}")
    if not 0.0 <= cur["fail_floor"] < cur["fail_ceil"] <= 1.0:
        raise ValueError("curriculum 须满足 0 <= fail_floor < fail_ceil <= 1")
    if not 0.0 < cur["w_lo"] <= 1.0 <= cur["w_hi"]:
        raise ValueError("curriculum 须满足 0 < w_lo <= 1 <= w_hi")
    if cur["interval"] < 1 or cur["min_episodes"] < 1 or cur["alpha"] <= 0:
        raise ValueError("curriculum.interval / min_episodes 须 ≥ 1，alpha 须 > 0")
    if not isinstance(cur.get("laser_stratified", False), bool):
        raise ValueError("curriculum.laser_stratified 须为布尔值")
    mot = cfg["motor"]
    for k in ("hold", "delay"):
        lo_hi = mot[k]
        if len(lo_hi) != 2 or not 0 <= lo_hi[0] <= lo_hi[1] <= 120:
            raise ValueError(f"motor.{k} 须为 [lo, hi] 且 0 <= lo <= hi <= 120，得 {lo_hi}")
    p_one = mot["intent_delay_p_one"]
    if type(p_one) not in (int, float) or not math.isfinite(p_one) or not 0 <= p_one <= 1:
        raise ValueError("motor.intent_delay_p_one 须为 0..=1 的有限数值")
    probs = mot["tap_duration_probs"]
    if (not isinstance(probs, list) or len(probs) != 3
            or any(type(p) not in (int, float) or not math.isfinite(p) or p < 0 for p in probs)
            or not math.isclose(sum(probs), 1.0, rel_tol=0.0, abs_tol=1e-9)):
        raise ValueError("motor.tap_duration_probs 须为三个有限非负概率，和为 1")
    if cfg["eval"]["motor"] not in ("train", "off"):
        raise ValueError(f"eval.motor 须为 train/off，得 {cfg['eval']['motor']!r}")
    mix = intent["mix"]
    if not isinstance(intent["card_mix_enabled"], bool):
        raise ValueError("intent.card_mix_enabled 须为布尔值")
    if intent["card_mix_enabled"] and intent["name"] != "mixed_v1":
        raise ValueError("intent.card_mix_enabled 需要 intent.name = mixed_v1")
    if any(v < 0 for v in mix.values()) or sum(mix.values()) <= 0:
        raise ValueError(f"intent.mix 须非负且和 > 0，得 {mix}")
    lo, hi = intent["interval"]
    if not 0 < lo <= hi:
        raise ValueError(f"intent.interval 须满足 0 < lo <= hi，得 {intent['interval']}")
    if (env["num_envs"] * ppo["num_steps"]) % ppo["num_minibatches"] != 0:
        raise ValueError("num_envs × ppo.num_steps 须能被 ppo.num_minibatches 整除（CUDA 图要求固定 minibatch 形状）")
    if recurrent and env["num_envs"] % ppo["num_minibatches"]:
        raise ValueError("GRU minibatch 由完整环境序列组成，env.num_envs 须能被 ppo.num_minibatches 整除")
    for k in ("total_updates", "ckpt_every", "eval_every", "torch_threads"):
        if run[k] < 1:
            raise ValueError(f"run.{k} 须 ≥ 1")
    if ppo["amp"] not in ("off", "bf16"):
        raise ValueError(f"ppo.amp 须为 \"off\" / \"bf16\"，得 {ppo['amp']!r}")
    hx = env["hit_extra"]
    if len(hx) != 2 or not (0.0 <= float(hx[0]) <= float(hx[1]) <= 64.0):
        raise ValueError(f"env.hit_extra 须为 [lo, hi] 且 0 ≤ lo ≤ hi ≤ 64，得 {hx}")
    if run["max_minutes"] < 0:
        raise ValueError("run.max_minutes 须 ≥ 0（0 = 不限时）")


def from_dict(d: dict) -> dict:
    # 旧checkpoint保存的是当时的根目录名，转换为同一批卡的metadata选择。
    # 显式card_filter采用新规则；测试夹具、自定义目录保持原样。
    env = d.get("env", {})
    roots = env.get("cards_dir")
    roots = [roots] if isinstance(roots, str) else roots
    legacy = {"cards", "cards-synthetic", "cards-laser-specialist"}
    if ("card_filter" not in env and "card_pool" not in env and isinstance(roots, list) and roots
            and all(r in legacy for r in roots)):
        sources = (["th06"] if "cards" in roots else [])
        if any(r != "cards" for r in roots):
            sources.append("synthetic")
        filters = {"sources": sources}
        if "cards-synthetic" in roots and "cards-laser-specialist" not in roots:
            filters["exclude_synthetic_kinds"] = ["laser_specialist"]
        elif roots == ["cards-laser-specialist"]:
            filters["tags"] = ["specialist"]
        d = {**d, "env": {**env, "cards_dir": "cards", "card_filter": filters}}
    elif roots is not None:
        # 自定义目录沿用原有的不过滤行为。
        filters = {"sources": [], **env.get("card_filter", {})}
        d = {**d, "env": {**env, "card_filter": filters}}
    env = d.get("env", {})
    # 旧快照的显式目录可能不含 verified 标记，沿用目录全池语义。
    if "cards_dir" in env and "card_pool" not in env:
        d = {**d, "env": {**env, "card_pool": "full"}}
    cfg = deep_merge(DEFAULTS, d)
    validate(cfg)
    return cfg


def load_config(path: str | Path, overrides: dict | None = None) -> dict:
    with open(path, "rb") as f:
        user = tomllib.load(f)
    if overrides:
        user = deep_merge(user, overrides)
    return from_dict(user)


def _toml_value(v) -> str:
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, (int, float)):
        return repr(v)
    if isinstance(v, str):
        return json.dumps(v, ensure_ascii=False)
    if isinstance(v, list):
        return "[" + ", ".join(_toml_value(x) for x in v) + "]"
    raise TypeError(f"dump_toml 不支持的值类型 {type(v).__name__}")


def _dump_table(d: dict, prefix: str, lines: list[str]) -> None:
    scalars = {k: v for k, v in d.items() if not isinstance(v, dict)}
    tables = {k: v for k, v in d.items() if isinstance(v, dict)}
    if prefix and scalars:
        lines.append(f"[{prefix}]")
    for k, v in scalars.items():
        lines.append(f"{k} = {_toml_value(v)}")
    if scalars:
        lines.append("")
    for k, v in tables.items():
        _dump_table(v, f"{prefix}.{k}" if prefix else k, lines)


def dump_toml(cfg: dict, path: str | Path) -> None:
    lines: list[str] = []
    _dump_table(cfg, "", lines)
    Path(path).write_text("\n".join(lines), encoding="utf-8")
