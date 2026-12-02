"""Paired near/far bullet intervention for MQ4 hold6 checkpoints (CPU FP32).

Run from repository root. Synthetic bullets are visible to the policy only;
world movement, but not bullet collisions, is simulated on an empty engine field.
"""
from __future__ import annotations

import argparse
import json
from dataclasses import replace
from pathlib import Path

import stg_rl
import torch

from stgtrain.checkpoint import load_checkpoint
from stgtrain.config import deep_merge, from_dict
from stgtrain.decision import run_window
from stgtrain.envwrap import EnvWrapper
from stgtrain.ppo import Agent
from stgtrain.registry import FEATURIZERS, MODELS, load_builtins

TARGET = (-120.0, 260.0)
POSITION = (120.0, 20.0)
VELOCITIES = {"leaving": (2.5, -2.5), "approaching": (-2.5, 2.5)}
CASES = [("empty", False, False)] + [
    (velocity, token, density)
    for velocity in VELOCITIES
    for token, density in ((True, False), (False, True), (True, True))
] + [("empty_repeat", False, False)]
DIRECTIONS = ("stay", "up", "up-right", "right", "down-right", "down", "down-left", "left", "up-left")


def action_name(action: int) -> str:
    return f"{DIRECTIONS[action // 2]}:{'slow' if action % 2 else 'fast'}"


def paired_features(obs, featurizer, frame: int, trajectory: str):
    """Each row uses the same underlying player state for its two feature sources."""
    bullets = torch.zeros_like(obs.bullets)
    mask = torch.zeros_like(obs.bullets_mask)
    for i, (kind, token, density) in enumerate(CASES):
        if not (token or density):
            continue
        vx, vy = VELOCITIES[kind]
        elapsed = frame if trajectory == "moving" else 0
        x, y = POSITION[0] + elapsed * vx, POSITION[1] + elapsed * vy
        bullets[i, 0] = torch.tensor((x, y, vx, vy, 4.0))
        # Once its centre leaves the visible playfield remove the injected bullet.
        mask[i, 0] = -192 <= x <= 192 and 0 <= y <= 448
    clean = replace(obs, bullets=bullets, bullets_mask=torch.zeros_like(mask),
                    enemies_mask=torch.zeros_like(obs.enemies_mask))
    empty = featurizer(clean)
    one = featurizer(replace(clean, bullets_mask=mask))
    token_rows = torch.tensor([token for _, token, _ in CASES])
    far_rows = torch.tensor([far for _, _, far in CASES])
    features = {**empty}
    far_keys = ("density",) if "density" in empty else ("global_bullets", "global_bullets_mask")
    for key in ("bullets", "bullets_mask", *far_keys):
        rows = far_rows if key in far_keys else token_rows
        features[key] = torch.where(rows.reshape((-1,) + (1,) * (empty[key].ndim - 1)), one[key], empty[key])
    return features, mask


def run_probe(cfg, images, featurizer, agent, *, frames: int, trajectory: str, always_zero: bool):
    n = len(CASES)
    # Each single-replica group gets the same engine seed and motor RNG stream.
    groups = [(images, stg_rl.Start("empty", 0, 2))] * n
    envw = EnvWrapper(cfg, {}, [], torch.device("cpu"), seed=12345, num_envs=1, groups=groups)
    obs = envw.reset()
    assert torch.all(obs.player_xy == obs.player_xy[0]) and torch.all(obs.target_xy == obs.target_xy[0])
    initial_player = obs.player_xy[0].tolist()
    initial_target = obs.target_xy[0].tolist()
    assert initial_target == list(TARGET)
    state = agent.model.initial_state(n, "cpu")
    global_input = "global_bullets" in agent.model.requires()
    far_label = "global_bullets" if global_input else "density"
    starts = torch.ones(n, dtype=torch.bool)
    reach = [None] * n
    in_radius = torch.zeros(n, dtype=torch.int64)
    tick = 0
    first = None
    trace = []
    alive = torch.ones(n, dtype=torch.bool)

    def on_tick(prev, nxt, info, active):
        nonlocal tick
        tick += 1
        # A terminal tick may have auto-reset; don't count its new player position.
        assert torch.equal(nxt.player_xy[0], nxt.player_xy[-1]), "paired empty position diverged"
        assert torch.equal(nxt.player_focus[0], nxt.player_focus[-1]), "paired empty focus diverged"
        distance = (nxt.player_xy - nxt.target_xy).norm(dim=-1)
        inside = (distance <= 24.0) & active & (info.done == 0)
        in_radius.add_(inside)
        for i in torch.where(inside)[0].tolist():
            if reach[i] is None:
                reach[i] = tick
        return torch.zeros(n)

    for frame in range(0, frames, 6):
        feats, mask = paired_features(obs, featurizer, frame, trajectory)
        if always_zero:
            state.zero_()
            starts.fill_(True)
        if frame == 0:
            # All inputs except the explicitly interchanged branches must be equal.
            for key, value in feats.items():
                if key not in ("bullets", "bullets_mask", "density", "global_bullets", "global_bullets_mask"):
                    assert torch.equal(value, value[:1].expand_as(value)), key
            expected = [int(t) for _, t, _ in CASES]
            assert feats["bullets_mask"].sum(dim=-1).tolist() == expected
            far_count = (feats["global_bullets_mask"].sum(-1) if global_input
                         else feats["density"][:, 0].sum(dim=(-2, -1)))
            assert far_count.tolist() == [int(far) for _, _, far in CASES]
        logits, _, state = agent._forward_step(feats, state, starts)
        starts.fill_(False)
        action = logits.argmax(dim=-1)
        assert action[0] == action[-1], "paired empty action diverged"
        if first is None:
            first = []
            for i in range(n):
                delta = logits[i] - logits[0]
                first.append({
                    "action": int(action[i]), "action_name": action_name(int(action[i])),
                    "stay_minus_move": float(logits[i, :2].max() - logits[i, 2:].max()),
                    "logits": logits[i].tolist(),
                    "delta_vs_empty": delta.tolist(), "delta_linf": float(delta.abs().max()),
                    "centered_delta_linf": float((delta - delta.mean()).abs().max()),
                    "token_count": int(feats["bullets_mask"][i].sum()),
                })
                if global_input:
                    first[-1]["global_token_count"] = int(feats["global_bullets_mask"][i].sum())
                else:
                    first[-1]["density_channel_sums"] = feats["density"][i].sum(dim=(-2, -1)).tolist()
        trace.append({"frame": frame, "distance": (obs.player_xy - obs.target_xy).norm(dim=-1).tolist(),
                      "action": action.tolist(), "visible_injected_bullets": mask.sum(dim=-1).tolist()})
        obs, done, _ = run_window(envw, obs, action, "hold6", active=alive, on_step=on_tick)
        alive &= done == 0
        if not alive.all():
            raise RuntimeError(f"unexpected terminal at frame {frame + 6}: {done.tolist()}")
    end = (obs.player_xy - obs.target_xy).norm(dim=-1).tolist()
    cases = []
    for i, (velocity, token, far) in enumerate(CASES):
        cases.append({"velocity": velocity, "token": token, far_label: far, "first": first[i],
                      "reach_frame": reach[i], "in_radius_pct": float(in_radius[i]) / frames * 100,
                      "end_distance": end[i], "end_player": obs.player_xy[i].tolist()})
    return {"trajectory": trajectory, "always_zero": always_zero, "initial_player": initial_player,
            "initial_target": initial_target, "cases": cases, "trace": trace, "paired_empty_verified_each_frame": True}


@torch.inference_mode()
def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("checkpoint", type=Path)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--frames", type=int, default=294, help="Observation horizon in world frames (multiple of 6)")
    args = parser.parse_args()
    if args.frames <= 0 or args.frames % 6:
        parser.error("--frames must be a positive multiple of 6")
    torch.set_num_threads(4)
    ck = load_checkpoint(args.checkpoint, map_location="cpu")
    if ck["cfg"]["control"]["mode"] != "hold6":
        parser.error("checkpoint must use hold6")
    cfg = from_dict(deep_merge(ck["cfg"], {
        "run": {"device": "cpu", "torch_threads": 4},
        "ppo": {"num_minibatches": 1},
        "env": {"num_envs": len(CASES), "threads": 1, "mirror": False,
                "hit_extra": [0., 0.], "warmup_max": 0, "max_frames": args.frames + 6},
        "intent": {"name": "fixed_point_v1", "x": TARGET[0], "y": TARGET[1]},
    }))
    load_builtins()
    featurizer = FEATURIZERS.get(cfg["featurize"]["name"])(cfg)
    shot_profile = cfg["env"].get("shot_profile")
    options = {"shot_profile": stg_rl.load_shot_profile(shot_profile)} if shot_profile else {}
    images = {"empty": stg_rl.compile_sources([("empty.ecl", "sub main() { loop { wait(600); } }")], **options)}
    agent = Agent(MODELS.get(cfg["model"]["name"])(cfg, featurizer.spec())).eval()
    agent.load_state_dict(ck["state"]["agent"])
    results = [run_probe(cfg, images, featurizer, agent, frames=args.frames, trajectory=trajectory, always_zero=zero)
               for trajectory in ("static", "moving") for zero in (False, True)]
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(json.dumps({"checkpoint": str(args.checkpoint), "update": ck["update"],
        "frames": args.frames, "seed": 12345, "bullet_position": POSITION, "bullet_velocities": VELOCITIES,
        "note": "Screen-observation injection only; collisions are not simulated. Static holds the bullet at fixed world coordinates, moving advances and removes it on exit. All rows start h=0; always_zero additionally resets h before each decision. No engine enemies or bullets; enemy observations masked for all rows. Engine start and replicate IDs, and motor counter RNG IDs, shared across rows. Duplicate empty control is checked every world tick.",
        "results": results}, indent=2))
    for result in results:
        print(f"\n{result['trajectory']} / always_zero={result['always_zero']}")
        for row in result["cases"]:
            first = row["first"]
            far = row.get("global_bullets", row.get("density"))
            print(f"{row['velocity']:12s} T{int(row['token'])} far={int(far)}: "
                  f"{first['action_name']:14s} stay-move={first['stay_minus_move']:+.3f} "
                  f"Δ∞={first['delta_linf']:.3f} reach={row['reach_frame']} "
                  f"in-r={row['in_radius_pct']:.1f}% end={row['end_distance']:.1f}px")
    print(f"Saved {args.out}")


if __name__ == "__main__":
    main()
