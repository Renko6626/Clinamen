"""Exercise the production shape of a new decision mode before training starts."""
from __future__ import annotations

import argparse
from collections import Counter
import gc
import json
import math
from pathlib import Path
import time
from types import SimpleNamespace

import stg_rl
import torch
from stgtrain.cards import EvalSpec, configured_cards, start_intent_mixes
from stgtrain.config import deep_merge, load_config
from stgtrain.envwrap import EnvWrapper
from stgtrain.episodes import EpisodeTracker
from stgtrain.evaluate import evaluate
from stgtrain.ppo import PPO
from stgtrain.reward import RewardFn
from stgtrain.train import build_components


def compare_global_readout(model, slots, device):
    """Exercise the training backend and its dense reference on identical bullet masks."""
    readout = model.global_readout
    if readout.encode_blocks is None:
        raise RuntimeError("Missing CUDA block prefix for the global GRU experiment")
    rng = torch.Generator(device=device).manual_seed(3026)
    x = torch.randn(4, slots, 5, device=device, generator=rng)
    mask = torch.zeros(4, slots, dtype=torch.bool, device=device)
    mask[1, -1] = True
    mask[2, ::43] = True
    mask[3] = True
    x.masked_fill_(~mask[..., None], float("nan"))
    ctx = torch.randn(4, model.ctx[0].out_features, device=device, generator=rng).bfloat16()
    mlp = model.global_bullets.phi
    # Reordered K cancels the common key bias; compare the prefix gradients.
    def evaluate_backend(training):
        readout.train(training)
        with torch.autocast("cuda", dtype=torch.bfloat16):
            y = readout(x, mask, ctx, prefix_mlp=mlp)
        grads = torch.autograd.grad(y.float().square().mean(), tuple(mlp.parameters()))
        return y.detach().float(), torch.cat([g.float().flatten() for g in grads])

    training = readout.training
    try:
        sparse, ds = evaluate_backend(True)
        dense, dd = evaluate_backend(False)
    finally:
        readout.train(training)
    def relative_error(a, b):
        return ((a-b).norm() / b.norm().clamp_min(1e-8)).item()
    stats = {"output_rel_l2": relative_error(sparse, dense), "prefix_grad_rel_l2": relative_error(ds, dd)}
    if not all(math.isfinite(value) for value in stats.values()) or not ds.count_nonzero():
        raise RuntimeError(f"Invalid sparse global readout output/gradient: {stats}")
    print("[preflight] sparse/dense BF16 global readout", json.dumps(stats), flush=True)
    return stats


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("config")
    parser.add_argument("report", type=Path)
    args = parser.parse_args()
    cfg = load_config(args.config)
    mode = cfg["control"]["mode"]
    if mode not in ("hold6", "intent4", "intent6"):
        raise ValueError(f"Unexpected preflight mode: {mode}")
    if not torch.cuda.is_available() or not all(
        cfg["ppo"][key] for key in ("compile", "cudagraphs", "rollout_cudagraphs")
    ):
        raise RuntimeError("Preflight requires the production CUDA graph configuration")

    device = torch.device("cuda")
    torch.set_num_threads(cfg["run"]["torch_threads"])
    torch.manual_seed(cfg["run"]["seed"])
    cards = configured_cards(cfg["env"])
    images, starts, _, feat, factory = build_components(cfg, device)
    ppo = PPO(cfg, factory, device)
    mixes = start_intent_mixes(cards, starts, cfg["intent"]["mix"],
                             cfg["intent"].get("card_mix_enabled", False))
    env = EnvWrapper(cfg, images, starts, device, seed=cfg["run"]["seed"], start_intent_mixes=mixes)
    if not env.supports_compact_ticks:
        raise RuntimeError("Production environment cannot provide native compact summaries")
    rf = RewardFn(cfg)
    tracker = EpisodeTracker(env.n, device, list(rf.terms), cfg["reward"]["hold_radius"],
                             cfg["reward"]["edge_margin"], env.frame_skip,
                             cfg["intent"]["interval"][1], window_diagnostics=True, control_mode=mode)
    obs = env.reset()
    report = {"mode": mode, "passed": False, "engine": stg_rl.build_info(),
              "num_envs": env.n, "num_steps": ppo.num_steps,
              "decision_ticks": ppo.decision_ticks, "iterations": []}
    if cfg["model"]["name"] == "set_attn_mq_global_gru" and cfg["model"].get("global_sparse_enabled", True):
        report["global_readout"] = compare_global_readout(
            ppo.agent.model, cfg["featurize"]["k_global_bullets"], device)

    def save():
        args.report.write_text(json.dumps(report, indent=2, allow_nan=False) + "\n")

    def require_graph(module, label):
        if not isinstance(getattr(module, "graph", None), torch.cuda.CUDAGraph):
            raise RuntimeError(f"Production {label} CUDA graph was not captured")

    save()
    # Four updates also exercise GAE after its warmup/capture. No checkpoint or
    # recovery callback is used; training starts with a fresh RNG/model process.
    for update in range(1, 5):
        tick = time.monotonic()
        obs, data, next_value = ppo.rollout(env, feat, rf, tracker, None, obs)
        stats = ppo.train_step(data, next_value, update, cfg["run"]["total_updates"])
        ticks = data["world_steps"]
        frames = int(ticks.sum().item()) * env.frame_skip
        decisions = ticks.numel()
        if decisions != env.n * ppo.num_steps or not bool(
            ((ticks >= 1) & (ticks <= ppo.decision_ticks)).all().item()
        ):
            raise RuntimeError("Invalid production decision window sizes")
        terminal_counts = Counter(data["dones"].cpu().flatten().tolist())
        finished = Counter(r["done"] for r in tracker.pop_finished())
        if any(terminal_counts[k] != finished[k] for k in (1, 2, 3)):
            raise RuntimeError("Terminal window count differs from tracker")
        finite = all(math.isfinite(float(v)) for k, v in stats.items() if k != "explained_variance")
        row = {"update": update, "seconds": time.monotonic() - tick,
               "decisions": decisions, "world_frames": frames, "terminal_codes": dict(finished),
               "finite": finite, "stats": {k: float(v) if math.isfinite(float(v)) else None
                                           for k, v in stats.items()}}
        report["iterations"].append(row)
        save()
        print("[preflight] production update", json.dumps(row), flush=True)
        if not finite:
            raise RuntimeError("Nonfinite production PPO statistic")
        del data, next_value, ticks

    graphs = ppo._rollout_fns
    if not graphs.compact_reward:
        raise RuntimeError("Production rollout did not enable compact native summaries")
    for label, module in (("policy", ppo.policy), ("update", ppo.update), ("GAE", ppo._gae),
                          ("feature", graphs._feat), ("boundary", graphs._reward_boundary),
                          ("interior", graphs._reward_interior)):
        require_graph(module, label)
    report["graphs_captured"] = True
    report["peak_reserved_GiB"] = torch.cuda.max_memory_reserved() / 2**30
    save()
    # Small real persistent-slot evaluation with more episodes than slots.
    policy = SimpleNamespace(agent_inference=ppo.agent_inference)
    del ppo, graphs, module, env, obs, tracker, rf
    gc.collect()
    torch.cuda.empty_cache()
    selected = [EvalSpec(cid, (2,), 4) for cid in cfg["eval"]["focus_cards"][:2]]
    if len(selected) != 2:
        raise RuntimeError("Expected two evaluation focus cards")
    evalcfg = deep_merge(cfg, {"eval": {"pool_size": 3, "episodes": 4, "cpu_workers": 1}})
    result = evaluate(evalcfg, policy, feat, images, selected, device,
                      include_records=True, card_sources=cards)
    records = result["records"]
    if len(records) != 8 or not all(r["done"] in (1, 2, 3) and r["steps"] == r["frames"]
                                    for r in records):
        raise RuntimeError("Production evaluation did not return all terminal records")
    report["eval_records"] = len(records)
    report["passed"] = True
    save()
    print(f"[preflight] {mode} production smoke PASS", flush=True)


if __name__ == "__main__":
    main()
