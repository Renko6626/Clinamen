"""Record actual sampled hold6 native calls, then replay without policy/decode work.

Record using an installed baseline wheel, replay the same tape in separate
processes for each wheel. Generate a reference with the old legacy layout and
--write-reference PATH for each arithmetic mode; --reference PATH --verify
checks every logical observation, including edge distance and active full rows.
Omit --verify for timing (only the last observation is checked against reference).
--profile additionally collects opt-in native timing (new wheel only).
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import pickle
import time
from collections import defaultdict
from pathlib import Path

import numpy as np
import stg_rl
import torch
from tensordict import TensorDict

from stgtrain.checkpoint import load_checkpoint
from stgtrain.config import load_config
from stgtrain.decision import run_window
from stgtrain.envwrap import EnvWrapper
from stgtrain.ppo import PPO
from stgtrain.train import build_components

ROOT = Path(__file__).resolve().parents[2]
DEFAULT_CONFIG = ROOT / "configs/exp-killable-hard-gru128-hold6-q12-mixed-null-targetvalid-ln-noquickshift-s20-lam95-u6000.toml"
DEFAULT_CKPT = ROOT / "runs/research/hold6-targetvalid-ln-s20-lam95-u6000/mixed-job/received/b3e7abfb9179194c/latest/checkpoints/u6000.pt"
DEFAULT_WEIGHTS = ROOT / "runs/research/perf-10hz-baseline/curriculum_weights.json"


def machine():
    cgroup = {}
    for line in Path("/proc/self/cgroup").read_text().splitlines():
        _, ctrl, path = line.split(":", 2)
        if "cpu" not in ctrl.split(",") and ctrl:
            continue
        for mount in ("/sys/fs/cgroup/cpu", "/sys/fs/cgroup"):
            for name in ("cpu.max", "cpu.cfs_quota_us", "cpu.cfs_period_us", "cpu.stat"):
                f = Path(mount) / path.lstrip("/") / name
                if f.is_file():
                    cgroup[str(f)] = f.read_text().strip()
    return {"affinity": sorted(os.sched_getaffinity(0)), "load": os.getloadavg(), "cgroup": cgroup,
            "wheel": stg_rl.__file__, "build_info": stg_rl.build_info()}


def digest(env, near=None, *, logical=True):
    b = {k: np.asarray(v) for k, v in env.buffers.items()}
    h = hashlib.sha256()
    def add(a):
        h.update(np.ascontiguousarray(a).view(np.uint8))
    for key in ("frame", "phase", "player", "bullets_total", "bullets_dropped",
                "events", "done", "ep_frames", "warmup_retries", "start_index"):
        add(b[key])
    if near is not None:
        add(near)
    else:
        for key in ("enemies", "lasers"):
            counts = b[key + "_count"]
            add(counts)
            add(b[key][np.arange(b[key].shape[1])[None, :] < counts[:, None]])
        for key in ("bullets", "items"):
            offsets = b[key + "_offsets"]
            add(offsets)
            rows = b[key][:offsets[-1]]
            if logical and key == "bullets" and rows.shape[1] == 30:
                # Canonical RL fields as six i32 little-endian values in the
                # compact row order. Legacy derived speed/angle/type/state and
                # unrelated flag bits are intentionally not consumed by PPO.
                compact = np.zeros((len(rows), 24), dtype=np.uint8)
                compact[:, :16] = rows[:, :16]
                compact[:, 16:20] = rows[:, 22:26]
                compact[:, 20] = rows[:, 26] & 1
                rows = compact
            elif logical and key == "bullets" and rows.shape[1] != 24:
                raise ValueError(f"unsupported bullet stride {rows.shape[1]}")
            add(rows)
    return h.hexdigest()


def make(args, config_path, *, record_policy=False):
    cfg = load_config(config_path, {
        "env": {"num_envs": args.num_envs, "threads": args.threads},
        "run": {"device": "cpu"},
        "ppo": {"amp": "off", "compile": False, "cudagraphs": False, "rollout_cudagraphs": False},
    })
    torch.manual_seed(int(cfg["run"]["seed"]))
    torch.set_num_threads(int(cfg["run"]["torch_threads"]))
    images, starts, _, feat, factory = build_components(cfg, torch.device("cpu"))
    seed = int(cfg["run"]["seed"])
    if record_policy:
        envw = EnvWrapper(cfg, images, starts, torch.device("cpu"), seed=seed)
        return cfg, envw, feat, factory
    e = cfg["env"]
    supports_compact = hasattr(stg_rl, "COMPACT_BULLET_STRIDE")
    if args.layout == "compact" and not supports_compact:
        raise ValueError("installed wheel does not support compact bullet rows")
    kwargs = {"compact_bullets": args.layout == "compact"} if supports_compact else {}
    # Deliberately construct the native environment directly so an EnvWrapper
    # default or decode path cannot silently switch the measured layout.
    buffers = stg_rl.alloc_buffers(args.num_envs, int(e["bullets_cap"]), backend="torch", pin=False, **kwargs)
    return stg_rl.VecEnv(
        args.num_envs, args.threads, images, starts, frame_skip=int(e["frame_skip"]),
        max_frames=int(e["max_frames"]), warmup_max=int(e["warmup_max"]), bullets_cap=int(e["bullets_cap"]),
        seed=seed, buffers=buffers, force_enemy_invulnerable=e.get("force_enemy_invulnerable"), **kwargs,
    )


def record(args):
    cfg, envw, feat, factory = make(args, args.config, record_policy=True)
    if cfg["control"]["mode"] != "hold6" or not envw.supports_compact_ticks:
        raise ValueError("record requires hold6 with native compact ticks")
    env = envw.env
    calls = []
    window = -1
    originals = {k: getattr(env, k) for k in ("step_masked", "step_masked_summary", "reset",
                                              "set_start_weights", "set_hit_radius_extra")}
    def hook(name):
        def wrapped(*values, **kw):
            out = originals[name](*values, **kw)
            inputs = values[:2] if name == "step_masked_summary" else values
            copied = tuple(np.asarray(v).copy() for v in inputs)
            row = {"name": name, "window": window, "args": copied, "kw": kw}
            if name in ("step_masked", "step_masked_summary", "reset"):
                near = np.asarray(values[2]) if name == "step_masked_summary" else None
                row["digest"] = digest(env, near)
            calls.append(row)
            return out
        return wrapped
    for name in originals:
        setattr(env, name, hook(name))
    weights = json.loads(Path(args.weights).read_text())
    envw.set_start_weights(weights)
    ppo = PPO(cfg, factory, torch.device("cpu"))
    ck = load_checkpoint(args.checkpoint, map_location=torch.device("cpu"))
    ppo.load_agent_state_dict(ck["state"]["agent"])
    obs = envw.reset()
    with torch.no_grad():
        st = ppo.agent_inference.model.initial_state(envw.n, torch.device("cpu"))
        done = torch.ones(envw.n, dtype=torch.bool)
        for window in range(args.pre_windows + args.windows):
            f = TensorDict(feat(obs), batch_size=[envw.n]).select(*ppo.feature_keys)
            action, _, _, _, st = ppo.agent_inference.get_action_and_value_step(f, st, done != 0)
            obs, done, _ = run_window(envw, obs, action, "hold6", gamma=float(cfg["ppo"]["gamma"]), compact=True)
            if (window + 1) % 10 == 0:
                print(f"record window {window + 1}: {int(envw.buf['bullets_offsets'][-1])} bullets", flush=True)
    with open(args.tape, "wb") as f:
        pickle.dump({"num_envs": args.num_envs, "pre_windows": args.pre_windows, "windows": args.windows,
                     "config": str(args.config), "checkpoint": str(args.checkpoint), "weights": str(args.weights),
                     "machine": machine(), "digest_kind": "logical", "calls": calls}, f)
    print(f"Recorded {len(calls)} calls in {args.tape}")


def replay(args):
    # Tape is a local artifact generated by record, never load untrusted pickles.
    with open(args.tape, "rb") as f:
        tape = pickle.load(f)
    args.num_envs = tape["num_envs"]
    env = make(args, tape["config"])
    stride = int(env.buffers["bullets"].shape[1])
    assert stride == (24 if args.layout == "compact" else 30)
    reference = None
    if args.reference is not None:
        ref = json.loads(args.reference.read_text())
        if ref["norm"] != args.norm or ref["num_envs"] != args.num_envs:
            raise ValueError("reference norm or batch size differs from replay")
        reference = ref["digests"]
    if args.reference is None and args.write_reference is None and (
        args.layout == "compact" or args.norm != "recorded"
    ):
        raise ValueError("compact or overridden norm requires --reference or --write-reference")
    reference_out = {}
    near = np.empty(args.num_envs, dtype=np.float32)
    sums = defaultdict(lambda: defaultdict(float))
    verify_count = 0
    recorded_match_count = 0
    start_machine = machine()
    window_times = defaultdict(lambda: defaultdict(float))
    last_digest = max(i for i, row in enumerate(tape["calls"]) if "digest" in row)
    for i, row in enumerate(tape["calls"]):
        name = row["name"]
        values = row["args"]
        kw = dict(row["kw"])
        if name == "step_masked_summary" and args.norm != "recorded":
            kw["fused_norm"] = args.norm == "fused"
        measured = row["window"] >= tape["pre_windows"]
        native = name in ("step_masked", "step_masked_summary")
        summary = name == "step_masked_summary"
        t0 = time.perf_counter()
        profile = None
        if args.profile and native:
            profile = env.step_masked_profiled(*values, near if summary else None, **kw)
        elif summary:
            env.step_masked_summary(*values, near, **kw)
        else:
            getattr(env, name)(*values, **kw)
        elapsed = time.perf_counter() - t0
        if "digest" in row:
            near_view = near if summary else None
            if args.write_reference is not None:
                # Validate original recorded bytes where their norm matches.
                # This closes the loop back to the policy capture even after
                # regenerating digests in the layout-independent RL format.
                if not summary or kw.get("fused_norm") == row["kw"].get("fused_norm"):
                    actual = digest(env, near_view, logical=tape.get("digest_kind") == "logical")
                    if actual != row["digest"]:
                        raise RuntimeError(f"recorded observation mismatch at call {i}")
                    recorded_match_count += 1
                reference_out[str(i)] = digest(env, near_view)
            if args.write_reference is None and (args.verify or i == last_digest):
                if reference is not None:
                    expected = reference[str(i)]
                    actual = digest(env, near_view)
                else:
                    expected = row["digest"]
                    actual = digest(env, near_view, logical=tape.get("digest_kind") == "logical")
                if actual != expected:
                    raise RuntimeError(f"observation mismatch at call {i}, window {row['window']}, {name}")
                verify_count += 1
        if measured:
            bucket = sums[name]
            bucket["wall_s"] += elapsed
            bucket["calls"] += 1
            window_times[row["window"]][name] += elapsed
            if native:
                bucket["active_frames"] += int(np.count_nonzero(values[1]))
                bucket["terminal"] += int(np.count_nonzero(env.buffers["done"]))
                bucket["bullets_total"] += int(np.sum(np.asarray(env.buffers["bullets_total"])))
                bucket["bullets_dropped"] += int(np.sum(np.asarray(env.buffers["bullets_dropped"])))
            if profile:
                for k, v in profile.items():
                    bucket[k] += v
    if args.write_reference is not None:
        args.write_reference.write_text(json.dumps({"norm": args.norm, "num_envs": args.num_envs,
                                                   "digests": reference_out}, indent=2) + "\n")
    result = {"machine_start": start_machine, "machine_end": machine(), "tape": str(args.tape),
              "threads": args.threads, "profiled": args.profile, "verify_count": verify_count,
              "recorded_match_count": recorded_match_count, "reference_count": len(reference_out),
              "layout": args.layout, "bullet_stride": stride, "norm": args.norm,
              "reference": str(args.reference) if args.reference is not None else None,
              "config": tape["config"], "checkpoint": tape["checkpoint"], "weights": tape["weights"],
              "record_machine": tape["machine"],
              "pre_windows": tape["pre_windows"], "windows": tape["windows"], "num_envs": args.num_envs,
              "totals": sums, "window_times": window_times}
    Path(args.out).write_text(json.dumps(result, indent=2) + "\n")
    print(json.dumps(sums, indent=2))


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("mode", choices=("record", "replay"))
    ap.add_argument("--config", type=Path, default=DEFAULT_CONFIG)
    ap.add_argument("--checkpoint", type=Path, default=DEFAULT_CKPT)
    ap.add_argument("--weights", type=Path, default=DEFAULT_WEIGHTS)
    ap.add_argument("--tape", required=True, type=Path)
    ap.add_argument("--out", type=Path)
    ap.add_argument("--num-envs", type=int, default=512)
    ap.add_argument("--threads", type=int, default=8)
    ap.add_argument("--pre-windows", type=int, default=40)
    ap.add_argument("--windows", type=int, default=20)
    ap.add_argument("--profile", action="store_true")
    ap.add_argument("--verify", action="store_true")
    ap.add_argument("--layout", choices=("legacy", "compact"), default="legacy")
    ap.add_argument("--norm", choices=("recorded", "fused", "separate"), default="recorded")
    ap.add_argument("--reference", type=Path)
    ap.add_argument("--write-reference", type=Path)
    args = ap.parse_args()
    if args.mode == "record":
        record(args)
    else:
        if args.out is None:
            ap.error("replay requires --out")
        if args.write_reference is not None and (args.layout != "legacy" or args.reference is not None):
            ap.error("--write-reference requires legacy layout and no --reference")
        replay(args)


if __name__ == "__main__":
    main()
