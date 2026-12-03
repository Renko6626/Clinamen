"""Run greedy evaluation from a checkpoint and report results in JSON and in the terminal.

    python -m stgtrain.eval_ckpt runs/<run>/checkpoints/best.pt
    python -m stgtrain.eval_ckpt <ckpt> --all-cards --ranks 2,3 --out all.json

    python -m stgtrain.eval_ckpt <ckpt> --motor off
    python -m stgtrain.eval_ckpt <ckpt> --motor "hold=3,7;delay=0,4"
    python -m stgtrain.eval_ckpt <ckpt> --motor "hold=2,6;delay=0,2;slow=1"

The checkpoint supplies the model, featurizer, reward, and frame skip. See the options below for evaluation overrides.
"""
from __future__ import annotations

import argparse
import json
import time
import tomllib
from pathlib import Path
from types import SimpleNamespace

import torch

from . import console
from .cards import EvalSpec, allowed_ranks, all_card_specs, configured_cards, load_splits, quick_eval_specs
from .checkpoint import load_checkpoint
from .config import DEFAULTS, deep_merge, from_dict
from .evaluate import evaluate, evaluation_measurement
from .ppo import Agent
from .train import build_components, pick_device


def parse_motor(spec: str) -> dict:
    """`--motor` → 配置覆盖。`train` = 不动；`off` = 关；`hold=a,b[;delay=c,d][;slow=0|1]` = 开并换参数
    （没写的区间取 0,0，没写 slow 取 0）。

    旧 checkpoint 的配置里没有 [motor]（from_dict 补的默认是关），所以给 J 补对照线也走这里。
    """
    if spec == "train":
        return {}
    if spec == "off":
        return {"motor": {"enabled": False}, "eval": {"motor": "train"}}
    got = {"hold": [0, 0], "delay": [0, 0], "slow": False}
    legacy_keys = set(got)
    seen_legacy = False
    for part in spec.split(";"):
        key, _, val = part.partition("=")
        key = key.strip()
        if key in legacy_keys:
            seen_legacy = True
        if key in ("intent_delay_p_one", "tap_duration_probs"):
            try:
                got[key] = (float(val) if key == "intent_delay_p_one" else
                            [float(v) for v in val.split(",")])
            except ValueError:
                raise SystemExit(f"Invalid --motor {key}={val!r}") from None
            continue
        if key == "slow":
            got["slow"] = val.strip() not in ("0", "false", "")
            continue
        if key not in legacy_keys:
            raise SystemExit(f"Unknown --motor key {key!r}. Use train, off, hold=a,b[;delay=c,d][;slow=0|1], or intent_delay_p_one=p[;tap_duration_probs=p1,p2,p3].")
        try:
            lo, hi = (int(v) for v in val.split(","))
        except ValueError:
            raise SystemExit(f"Use {key}=lo,hi for --motor. Received {val!r}.") from None
        got[key] = [lo, hi]
    if not seen_legacy:
        # Direction-intent overrides should leave checkpoint Shift settings alone.
        got = {k: v for k, v in got.items() if k not in legacy_keys}
    return {"motor": {"enabled": True, **got}, "eval": {"motor": "train"}}


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(prog="python -m stgtrain.eval_ckpt", description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("checkpoint")
    ap.add_argument("--device", default=None, choices=("auto", "cpu", "cuda"),
                    help="Override checkpoint eval.device (train resolves to auto)")
    ap.add_argument("--focus-cards", help="Comma-separated card IDs to highlight in the report")
    ap.add_argument("--precision", choices=("auto", "fp32", "bf16", "train"), help="Policy forward precision (auto uses native BF16 on CUDA)")
    ap.add_argument("--native-groups", action=argparse.BooleanOptionalAction, default=None,
                    help="Use one native VecEnv per evaluation batch")
    ap.add_argument("--batched", action=argparse.BooleanOptionalAction, default=None,
                    help="Run multiple card/rank groups together")
    ap.add_argument("--cpu-workers", type=int, default=None, help="Independent greedy CPU evaluation processes")
    ap.add_argument("--eval-config", type=Path,
                    help="Load only [eval] settings from a TOML template; CLI flags override them")
    ap.add_argument("--groups-per-batch", type=int, default=None)
    ap.add_argument("--pool-size", type=int, default=None, help="Continuous simulation slots (0 disables the pool)")
    ap.add_argument("--env-threads", type=int, default=None)
    ap.add_argument("--eval-torch-threads", dest="torch_threads", type=int, default=None)
    ap.add_argument("--log-progress", action=argparse.BooleanOptionalAction, default=None)
    ap.add_argument("--compact-finished", action=argparse.BooleanOptionalAction, default=None)
    ap.add_argument("--cards-dir", default=None, help="Override the scenario directory and clear source and tag filters")
    scenario_mode = ap.add_mutually_exclusive_group()
    scenario_mode.add_argument("--all-cards", action="store_true", help="Evaluate all scenarios, including training scenarios, in place of the eval split")
    scenario_mode.add_argument("--quick", action="store_true", help="Evaluate checkpoint eval.quick_cards only")
    scenario_mode.add_argument("--card-ids", help="Comma-separated enabled card IDs from the configured pool, independent of split")
    ap.add_argument("--ranks", default=None, help="Comma-separated ranks. Explicit cards require every requested rank; default: configured all_card_ranks or 2 for --all-cards/--card-ids, all split ranks otherwise")
    ap.add_argument("--episodes", type=int, default=None, help="Episodes per group. Defaults to eval.episodes or the split file")
    ap.add_argument("--eval-seed", type=int, default=None, help="Override the fixed evaluation environment and intent seed")
    ap.add_argument("--records", action="store_true", help="Save episode records for paired analysis")
    ap.add_argument("--splits", default=None, help="Override the evaluation split file (incompatible with --quick or --card-ids)")
    ap.add_argument("--intent", default=None,
                    help="Override the intent generator (e.g. follow_player_v1 for free avoidance with the agent as the target)")
    ap.add_argument("--motor", default="train",
                    help="Motor layer settings: train (checkpoint default), off, hold=a,b[;delay=c,d][;slow=0|1], or intent_delay_p_one=p[;tap_duration_probs=p1,p2,p3]")
    ap.add_argument("--hysteresis", type=float, default=0.0,
                    help="Minimum logit advantage over the previous action before switching (0 uses argmax)")
    ap.add_argument("--out", default=None, help="Output JSON file. Defaults to eval-<name>-<timestamp>.json next to the checkpoint")
    a = ap.parse_args(argv)

    if (a.quick or a.card_ids is not None) and a.splits:
        ap.error("--quick and --card-ids cannot be combined with --splits")
    if a.episodes is not None and a.episodes < 1:
        ap.error("--episodes must be positive")
    ranks = None
    if a.ranks is not None:
        try:
            ranks = [int(r) for r in a.ranks.split(",")]
        except ValueError:
            ap.error("--ranks must be a comma-separated list of integers in 0..4")
        if any(not 0 <= r <= 4 for r in ranks) or len(set(ranks)) != len(ranks):
            ap.error("--ranks must contain unique integers in 0..4")
    ck = load_checkpoint(a.checkpoint, map_location="cpu")
    over: dict = {}
    if a.eval_config:
        with a.eval_config.open("rb") as stream:
            settings = tomllib.load(stream)
        if not isinstance(settings.get("eval"), dict):
            ap.error("--eval-config requires a TOML file with an [eval] section")
        over["eval"] = settings["eval"]
    for key in ("precision", "native_groups", "batched", "cpu_workers", "groups_per_batch", "pool_size", "env_threads", "torch_threads", "log_progress", "compact_finished"):
        value = getattr(a, key)
        if value is not None:
            over.setdefault("eval", {})[key] = value
    if a.focus_cards is not None:
        over.setdefault("eval", {})["focus_cards"] = [cid.strip() for cid in a.focus_cards.split(",")] if a.focus_cards else []
    if a.cards_dir:
        over["env"] = {
            "cards_dir": a.cards_dir, "card_pool": "full",
            "card_filter": {k: [] for k in DEFAULTS["env"]["card_filter"]},
        }
    if a.splits:
        over.setdefault("env", {})["eval_splits"] = a.splits
        over.setdefault("eval", {})["all_card_ranks"] = []
    if a.eval_seed is not None:
        over.setdefault("eval", {})["seed"] = a.eval_seed
    if a.intent:
        over["eval"] = {**over.get("eval", {}), "intent": a.intent}
    over = deep_merge(over, parse_motor(a.motor))
    cfg = from_dict(deep_merge(ck["cfg"], over))
    requested = a.device or cfg["eval"].get("device", "train")
    device = pick_device("auto" if requested == "train" else requested)
    cfg["eval"]["device"] = "train"
    evaluation = cfg["eval"]
    if device.type == "cpu":
        if evaluation["cpu_workers"] > 1:
            # GPU checkpoint settings are likely too wide for independent CPU workers.
            if a.pool_size is None and (a.cpu_workers is not None or "pool_size" not in over.get("eval", {})):
                evaluation["pool_size"] = 0
            if a.groups_per_batch is None and (a.cpu_workers is not None or "groups_per_batch" not in over.get("eval", {})):
                evaluation["groups_per_batch"] = 0
        evaluation["torch_threads"] = evaluation["torch_threads"] or 1
        evaluation["env_threads"] = evaluation["env_threads"] or 1
        if evaluation["cpu_workers"] > 1 and evaluation["pool_size"]:
            ap.error("CPU workers and a nonzero --pool-size cannot be combined")
    elif evaluation["cpu_workers"] > 1:
        ap.error("--cpu-workers greater than 1 requires --device cpu")
    torch.set_num_threads(int(evaluation["torch_threads"] if device.type == "cpu" else cfg["run"]["torch_threads"]))
    cards = configured_cards(cfg["env"])
    n = a.episodes if a.episodes is not None else evaluation["episodes"]
    if a.card_ids is not None:
        ids = [cid.strip() for cid in a.card_ids.split(",")]
        if not all(ids) or len(set(ids)) != len(ids):
            ap.error("--card-ids must contain unique nonempty card IDs")
        missing = set(ids) - cards.keys()
        if missing:
            ap.error(f"Selected cards missing, disabled or filtered out: {sorted(missing)}")
        want = ranks or evaluation["all_card_ranks"] or [2]
        specs = [EvalSpec(cid, tuple(want if ranks is not None else allowed_ranks(cards[cid], want)), n)
                 for cid in ids]
        empty = [s.card for s in specs if not s.ranks]
        if empty:
            ap.error(f"No configured evaluation rank is supported for {empty}; select --ranks explicitly")
    elif a.all_cards or evaluation["all_card_ranks"]:
        want = (ranks if a.all_cards else None) or evaluation["all_card_ranks"] or [2]
        specs = all_card_specs(cards, want, n)
    else:
        specs = load_splits(cfg["env"]["eval_splits"], evaluation["episodes"])
        missing = {s.card for s in specs} - cards.keys()
        if missing:
            ap.error(f"Evaluation split contains missing, disabled or filtered cards: {sorted(missing)}")

    if a.quick:
        if not evaluation["quick_cards"]:
            ap.error("checkpoint does not configure eval.quick_cards")
        specs = quick_eval_specs(specs, evaluation["quick_cards"])
    if a.episodes is not None:
        specs = [EvalSpec(s.card, s.ranks, a.episodes) for s in specs]
    if ranks is not None and not a.all_cards and a.card_ids is None:
        specs = [EvalSpec(s.card, tuple(r for r in s.ranks if r in ranks), s.episodes)
                 for s in specs if any(r in ranks for r in s.ranks)]
    if not any(s.ranks for s in specs):
        ap.error("No eligible scenario and rank pairs")
    pairs = [(s.card, rank) for s in specs for rank in s.ranks]
    if len(set(pairs)) != len(pairs):
        ap.error("Evaluation split contains duplicate card/rank pairs")
    unsupported = [(cid, rank) for cid, rank in pairs if not allowed_ranks(cards[cid], [rank])]
    if unsupported:
        ap.error(f"Unsupported selected card/rank pairs: {unsupported}")
    if any(not s.ranks or s.episodes < 1 for s in specs):
        ap.error("Each selected card requires at least one rank and a positive episode count")
    selected_ids = {s.card for s in specs}
    selected = {cid: card for cid, card in cards.items() if cid in selected_ids}
    images, _starts, specs, featurizer, factory = build_components(
        cfg, device, for_evaluation=True, evaluation_specs=specs, evaluation_cards=selected)

    mode = "explicit card IDs" if a.card_ids is not None else ("quick cards" if a.quick else (
        "all cards" if a.all_cards or evaluation["all_card_ranks"] else f"split {cfg['env']['eval_splits']}"))
    print(f"[eval] Selection {mode} | Scenario groups {sum(len(s.ranks) for s in specs)}"
          + (f" | Hysteresis {a.hysteresis}" if a.hysteresis else "")
          + (f" | Intent {a.intent}" if a.intent else ""), flush=True)
    agent = Agent(factory()).to(device).eval()
    agent.load_state_dict(ck["state"]["agent"])
    agent.requires_grad_(False)
    t0 = time.perf_counter()
    res = evaluate(cfg, SimpleNamespace(agent_inference=agent), featurizer, images, specs, device, hysteresis=a.hysteresis,
                   include_records=a.records, card_sources=selected)
    elapsed = time.perf_counter() - t0
    res["runtime"] = evaluation_measurement(res, cfg, device, elapsed)
    res["checkpoint"] = {"path": str(a.checkpoint), "update": int(ck["update"]), "env_steps": int(ck["env_steps"]),
                         "hysteresis": a.hysteresis, "motor": dict(cfg["motor"]), "motor_arg": a.motor}
    res["checkpoint"]["eval_device"] = str(device)
    res["checkpoint"]["eval_seed"] = int(cfg["eval"]["seed"])
    res["checkpoint"]["eval_splits"] = cfg["env"]["eval_splits"]
    res["checkpoint"]["eval_config"] = dict(evaluation)
    res["checkpoint"]["eval_specs"] = [{"card": s.card, "ranks": list(s.ranks), "episodes": s.episodes} for s in specs]
    res["checkpoint"]["train_seed"] = int(cfg["run"]["seed"])
    perceiver = cfg["model"]["name"] == "set_attn_v4"
    res["checkpoint"]["density_enabled"] = False if perceiver else cfg["model"].get("density_enabled", True)
    res["checkpoint"]["arm"] = "perceiver" if perceiver else (
        "cnn" if res["checkpoint"]["density_enabled"] else "none")
    if cfg["featurize"]["name"] == "danger_topk_global":
        res["checkpoint"].update(density_enabled=False, arm="mq_global")
    print(console.eval_block(int(ck["update"]), res, False, elapsed), flush=True)

    ckp = Path(a.checkpoint)
    out = Path(a.out) if a.out else ckp.parent / f"eval-{ckp.stem}-{time.strftime('%Y%m%d-%H%M%S')}.json"
    out.write_text(json.dumps(res, indent=2, ensure_ascii=False), encoding="utf-8")
    print(f"[eval] Results saved to {out}", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
