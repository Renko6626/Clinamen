"""Deterministic game-input probes; source-based expectations are supplied by the task."""
from __future__ import annotations

from itertools import groupby
from pathlib import Path

import numpy as np

from . import config

MODES = ("no_shot", "immune", "live")
SEGMENTS = ("none", "phase_ended", "spell_captured", "spell_failed", "stage_cleared")
METRICS = {"shot_hits", "enemies_killed", "frame_shot_hits", "frame_enemies_killed",
           "enemies_count", "bullets_total", "lasers_count", "enemy_hp", "enemy_present",
           "segment_end", "done"}
OPERATORS = ("eq", "min", "max")


def inputs_from_buttons(buttons: list[int]) -> list[dict]:
    """Convert fixed recorded movement masks to run-length encoded probe inputs."""
    from stgagent import consts as C

    directions = {key: getattr(C, f"BTN_{key.upper()}")
                  for key in ("up", "down", "left", "right", "slow")}
    mask = sum(directions.values())
    inputs = []
    end = 0
    for bits, group in groupby(int(b) & mask for b in buttons):
        end += sum(1 for _ in group)
        inputs.append({"until": end, "directions": [k for k, bit in directions.items() if bits & bit]})
    return inputs


def _integer(value, name, low=0, high=None):
    if type(value) is not int or value < low or (high is not None and value > high):
        raise ValueError(f"shot_probe.{name}: invalid integer {value!r}")
    return value


def _settings(meta: dict, spec: dict | None) -> tuple[int, int, int, list, list]:
    if spec is None:
        spec = {}
    if not isinstance(spec, dict) or set(spec) - {"rank", "seed", "frames", "inputs", "assertions", "kind", "immune"}:
        raise ValueError("shot_probe: expected rank/seed/frames/inputs/assertions/kind/immune")
    if spec.get("kind") not in (None, "boss", "wave", "durability"):
        raise ValueError("shot_probe.kind: expected boss/wave/durability")
    if not isinstance(spec.get("immune", False), bool):
        raise ValueError("shot_probe.immune: expected bool")
    lo, hi = meta["ranks"]
    rank = _integer(spec.get("rank", hi), "rank", lo, hi)
    seed = _integer(spec.get("seed", 1), "seed", 0, 2**64 - 1)
    frames = _integer(spec.get("frames", meta["time_limit"] + 60), "frames", 1, 65595)
    inputs = spec.get("inputs", [])
    assertions = spec.get("assertions", [])
    if not isinstance(inputs, list) or not isinstance(assertions, list):
        raise ValueError("shot_probe: inputs and assertions must be lists")
    previous = 0
    for row in inputs:
        if not isinstance(row, dict) or set(row) - {"until", "directions", "fire"}:
            raise ValueError("shot_probe.inputs: expected until/directions/fire")
        previous = _integer(row.get("until"), "inputs.until", previous + 1, frames)
        directions = row.get("directions", [])
        if (not isinstance(directions, list) or any(not isinstance(d, str) or d not in
                ("up", "down", "left", "right", "slow") for d in directions)):
            raise ValueError("shot_probe.inputs.directions: invalid directions")
        if not isinstance(row.get("fire", True), bool):
            raise ValueError("shot_probe.inputs.fire: expected bool")
    for row in assertions:
        if not isinstance(row, dict) or set(row) - {"mode", "frame", "metric", "enemy_id", "eq", "min", "max", "source"}:
            raise ValueError("shot_probe.assertions: invalid anchor fields")
        if row.get("mode") not in MODES or row.get("metric") not in METRICS:
            raise ValueError("shot_probe.assertions: invalid mode or metric")
        _integer(row.get("frame"), "assertions.frame", 1, frames)
        if row["metric"] in ("enemy_hp", "enemy_present"):
            _integer(row.get("enemy_id"), "assertions.enemy_id", 0)
        if "source" in row and (not isinstance(row["source"], str) or not row["source"].strip()):
            raise ValueError("shot_probe.assertions.source: expected a nonempty source reference")
        if not any(op in row for op in OPERATORS):
            raise ValueError("shot_probe.assertions: missing eq/min/max")
        for op in OPERATORS:
            if op in row:
                _integer(row[op], f"assertions.{op}", -2**31)
    return rank, seed, frames, inputs, assertions


def _sample(buf, total, events, stg_rl) -> dict:
    values = dict(total)
    values.update(
        frame_shot_hits=int(events["shot_hits"]), frame_enemies_killed=int(events["enemies_killed"]),
        enemies_count=int(buf["enemies_count"][0]), bullets_total=int(buf["bullets_total"][0]),
        lasers_count=int(buf["lasers_count"][0]), segment_end=int(events["segment_end"]),
        done=int(buf["done"][0]),
    )
    # Enemy rows are packed; ids identify the same spawned instance while alive.
    values["enemy_hp"] = _enemy_hp(buf, stg_rl)
    return values


def _enemy_hp(buf, stg_rl) -> dict:
    offsets = stg_rl.OFFSETS["enemies"]
    return {
        str(int.from_bytes(e[offsets["id"][0]:offsets["id"][0] + 4], "little")):
        int.from_bytes(e[offsets["hp"][0]:offsets["hp"][0] + 4], "little", signed=True)
        for e in buf["enemies"][0, :int(buf["enemies_count"][0])]
    }


def _assert_anchor(anchor: dict, sample: dict | None) -> dict:
    metric = anchor["metric"]
    value = None
    if sample is not None:
        if metric == "enemy_hp":
            value = sample["enemy_hp"].get(str(anchor["enemy_id"]))
        elif metric == "enemy_present":
            value = None if sample["done"] else int(str(anchor["enemy_id"]) in sample["enemy_hp"])
        else:
            value = sample[metric]
    ok = value is not None and all(
        op not in anchor or (value == anchor[op] if op == "eq" else
                            value >= anchor[op] if op == "min" else value <= anchor[op])
        for op in OPERATORS)
    return {**anchor, "observed": value, "ok": ok}


def probe(card: Path, meta: dict, spec: dict | None = None) -> tuple[dict, list[str]]:
    """Run a no-fire baseline and identical immune/live shot sequences.

    Only engine observations are asserted; task-provided anchors express source
    expectations. No source-specific assumptions are inferred from the card text.
    """
    import stg_rl
    from stgagent import consts as C

    rank, seed, frames, inputs, assertions = _settings(meta, spec)
    profile = config.REPO_ROOT / "configs/shots/parallel.json"
    image = stg_rl.compile_dir(card, shot_profile=stg_rl.load_shot_profile(profile))
    result = {"rank": rank, "seed": seed, "frames": frames, "inputs": inputs,
              "shot_profile": "configs/shots/parallel.json", "modes": {}, "assertions": []}
    errors = []
    kind = (spec or {}).get("kind")
    result["kind"] = kind
    modes = MODES if (spec or {}).get("immune") or any(a["mode"] == "immune" for a in assertions) else ("no_shot", "live")
    for mode in modes:
        wanted = {a["frame"] for a in assertions if a["mode"] == mode}
        env = stg_rl.VecEnv(1, 1, {"card": image}, [stg_rl.Start("card", 0, rank)],
                            max_frames=frames + 1, warmup_max=0, seed=seed,
                            force_enemy_invulnerable=mode == "immune", compact_bullets=True,
                            bullets_cap=stg_rl.CAPS["bullets_max"])
        buf = env.reset()
        total = {"shot_hits": 0, "enemies_killed": 0}
        snapshots = {}
        first_hit = first_kill = first_hit_kill = None
        damage_examples = []
        prev_hp = {}
        row_index = 0
        max_enemy_hp = 0
        for frame in range(1, frames + 1):
            while row_index < len(inputs) and frame > inputs[row_index]["until"]:
                row_index += 1
            row = inputs[row_index] if row_index < len(inputs) else {}
            buttons = C.BTN_SHOT if mode != "no_shot" and row.get("fire", True) else 0
            for direction in row.get("directions", []):
                buttons |= getattr(C, f"BTN_{direction.upper()}")
            env.step(np.array([buttons], dtype=np.uint32))
            events = dict(zip(stg_rl.EVENT_COLUMNS, buf["events"][0]))
            for key in total:
                total[key] += int(events[key])
            if first_hit is None and events["shot_hits"]:
                first_hit = frame
            if first_kill is None and events["enemies_killed"]:
                first_kill = frame
            if first_hit_kill is None and events["shot_hits"] and events["enemies_killed"]:
                first_hit_kill = frame
            done = int(buf["done"][0])
            if not done:
                hp = _enemy_hp(buf, stg_rl)
                if hp:
                    max_enemy_hp = max(max_enemy_hp, max(hp.values()))
                if events["shot_hits"] and len(damage_examples) < 8:
                    for enemy_id, after in hp.items():
                        before = prev_hp.get(enemy_id)
                        if before is not None and before > after:
                            damage_examples.append({"frame": frame, "enemy_id": enemy_id, "before": before, "after": after})
                            if len(damage_examples) == 8:
                                break
                prev_hp = hp
            if frame in wanted:
                # Terminal observations belong to the auto-reset next episode.
                # Only event counters are valid on a terminal frame.
                sample = _sample(buf, total, events, stg_rl)
                if done:
                    sample.update(enemies_count=None, bullets_total=None, lasers_count=None, enemy_hp={})
                snapshots[frame] = sample
            if done:
                break
        segment = int(events["segment_end"])
        result["modes"][mode] = {**total, "first_hit": first_hit, "first_kill": first_kill, "first_hit_kill": first_hit_kill,
                                 "damage_examples": damage_examples,
                                 "frames": frame, "done": done, "segment_end": SEGMENTS[segment], "max_enemy_hp": max_enemy_hp,
                                 "samples": snapshots}
    for anchor in assertions:
        mode = anchor["mode"]
        checked = _assert_anchor(anchor, result["modes"][mode]["samples"].get(anchor["frame"]))
        result["assertions"].append(checked)
        if not checked["ok"]:
            errors.append(f"shot_probe {mode} frame {anchor['frame']} {anchor['metric']}: "
                          f"observed {checked['observed']!r} does not meet task assertion")
    if result["modes"]["no_shot"]["shot_hits"]:
        errors.append("shot_probe no_shot produced shot hits")
    live = result["modes"]["live"]
    if kind in ("boss", "wave") and live["shot_hits"] == 0:
        errors.append(f"shot_probe {kind}: expected real shot hits but none observed")
    if kind == "wave" and live["first_hit_kill"] is None:
        errors.append("shot_probe wave: expected kill on a shot-hit frame but none observed")
    if kind == "boss" and not (live["damage_examples"] and
                               live["segment_end"] in ("spell_captured", "spell_failed", "phase_ended")):
        errors.append("shot_probe boss: expected HP decrease and segment exit during firing")
    if kind == "boss" and not any(a["mode"] == "live" and a["metric"] == "segment_end"
                                   and a.get("source") and a.get("eq") in (1, 2, 3) for a in assertions):
        errors.append("shot_probe boss: expected source-specified terminal event")
    if kind == "durability" and not (live["segment_end"] in ("phase_ended", "spell_captured", "spell_failed")
                                     and live["frames"] >= meta["time_limit"]):
        errors.append("shot_probe durability: expected timed segment exit")
    if kind == "wave" and live["segment_end"] == "none":
        errors.append("shot_probe wave: expected segment exit")
    if kind == "durability" and not any(a["mode"] == "live" and a["metric"] == "segment_end"
                                        and a.get("source") and a.get("eq") in (1, 2, 3) for a in assertions):
        errors.append("shot_probe durability: expected source-specified terminal event")
    if kind:
        if not {"no_shot", "live"}.issubset({a["mode"] for a in assertions if a.get("source")}):
            errors.append("shot_probe: classified task needs source anchors for no_shot AND live modes")
        if not any(a["mode"] == "live" and a["metric"] in
                   {"enemy_present", "enemy_hp", "bullets_total", "lasers_count",
                    "enemies_count", "segment_end"} and a.get("source") for a in assertions):
            errors.append("shot_probe: classified task needs a source mechanism anchor")
        if not all(a.get("source") for a in assertions):
            errors.append("shot_probe: classified task requires source references on all anchors")
    result["qualified"] = bool(kind) and not errors
    result["unproven"] = []
    if not assertions:
        result["unproven"].append("No source anchors: specific HP thresholds, firing ownership and timing not verified")
    if live["shot_hits"] == 0:
        result["unproven"].append("No shot hit: damage/kill behavior not exercised")
    if live["first_hit_kill"] is None:
        result["unproven"].append("No kill on a shot-hit frame: kill-triggered behavior not established")
    if live["segment_end"] == "none":
        result["unproven"].append("No observed segment exit")
    return result, errors
