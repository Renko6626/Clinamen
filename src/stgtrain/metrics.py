"""标量记录（spec §7.1）：metrics.jsonl 为权威，TensorBoard 为同名镜像。"""
from __future__ import annotations

import json
import math
import os
import time
from pathlib import Path


class MetricsLogger:
    def __init__(self, run_dir: Path, tensorboard: bool, purge_step: int | None = None):
        self.run_dir = Path(run_dir)
        self.path = self.run_dir / "metrics.jsonl"
        self._f = open(self.path, "a", encoding="utf-8")
        self._t0 = time.time()
        self.tb = None
        if tensorboard:
            from torch.utils.tensorboard import SummaryWriter

            self.tb = SummaryWriter(str(self.run_dir / "tb"), purge_step=purge_step)

    def log(self, update: int, env_steps: int, scalars: dict[str, float]) -> None:
        row: dict = {"update": int(update), "env_steps": int(env_steps), "wall": round(time.time() - self._t0, 3)}
        for k, v in scalars.items():
            v = float(v)
            row[k] = v if math.isfinite(v) else None
            if self.tb is not None and math.isfinite(v):
                self.tb.add_scalar(k, v, int(env_steps))
        self._f.write(json.dumps(row, ensure_ascii=False) + "\n")
        self._f.flush()

    def close(self) -> None:
        self._f.close()
        if self.tb is not None:
            self.tb.close()


def read_jsonl(path) -> list[dict]:
    with open(path, encoding="utf-8") as f:
        return [json.loads(line) for line in f if line.strip()]


def truncate_after(path, update: int) -> int:
    """续训前把 checkpoint 之后的残留行截掉：保留无 "update" 键或 update <= 给定值的行。
    返回被丢弃的行数；文件不存在返回 0。重写走临时文件 + os.replace，保证原子。
    硬杀可能留下半行 JSON：只容忍「最后一个非空行」解析失败并丢弃它，其余坏行照旧抛错。"""
    path = Path(path)
    if not path.exists():
        return 0
    lines = path.read_text(encoding="utf-8").splitlines()
    last = max((i for i, line in enumerate(lines) if line.strip()), default=-1)
    keep: list[dict] = []
    dropped = 0
    for i, line in enumerate(lines):
        if not line.strip():
            continue
        try:
            row = json.loads(line)
        except json.JSONDecodeError:
            if i == last:
                dropped += 1
                continue
            raise
        if "update" not in row or int(row["update"]) <= int(update):
            keep.append(row)
        else:
            dropped += 1
    if dropped:
        tmp = path.with_name(path.name + ".tmp")
        with open(tmp, "w", encoding="utf-8") as f:
            for r in keep:
                f.write(json.dumps(r, ensure_ascii=False) + "\n")
        os.replace(tmp, path)
    return dropped


MODE_NAMES = ("follow", "anchor", "free")   # 混合意图的档名（intent.MixedIntent.MODES）


WINDOW_COUNT_KEYS = ("decision_count", "tap_requests", "tap_phase0_same_dir", "tap_phase1_requests",
                     "tap_phase1_same_dir", "window_world_ticks", "window_override_ticks")
INTENT_COUNT_KEYS = ("mv_len1", "repeat_tap_starts", "repeat_tap_gap_frames")


def window_diagnostics(records: list[dict]) -> dict[str, float]:
    """Pool counts before dividing, not the mean of per-episode fractions."""
    if not records or WINDOW_COUNT_KEYS[0] not in records[0]:
        return {}
    out = {k: sum(int(row[k]) for row in records) for k in WINDOW_COUNT_KEYS}
    for name, count, denom in (
        ("tap_request_frac", "tap_requests", "decision_count"),
        ("tap_phase0_same_dir_frac", "tap_phase0_same_dir", "tap_requests"),
        ("tap_phase1_same_dir_frac", "tap_phase1_same_dir", "tap_phase1_requests"),
        ("window_override_frac", "window_override_ticks", "window_world_ticks"),
    ):
        out[name] = out[count] / max(out[denom], 1)
    # Actual movement segment counts retain the existing completed, nonterminal
    # segment definition (separate from policy requests and motor overrides).
    if all("mv_segs" in row for row in records):
        out.update({k: sum(int(row[k]) for row in records) for k in ("mv_segs", "mv_le2", "mv_le3")})
        out["seg_le2_frac"] = out["mv_le2"] / max(out["mv_segs"], 1)
        out["seg_le3_frac"] = out["mv_le3"] / max(out["mv_segs"], 1)
    if all("mv_len1" in row for row in records):
        out.update({k: sum(int(row[k]) for row in records) for k in INTENT_COUNT_KEYS})
        segments = max(out["mv_segs"], 1)
        out["seg_len1_frac"] = out["mv_len1"] / segments
        out["seg_len2_frac"] = (out["mv_le2"] - out["mv_len1"]) / segments
        out["seg_len3_frac"] = (out["mv_le3"] - out["mv_le2"]) / segments
        out["repeat_tap_mean_gap_frames"] = out["repeat_tap_gap_frames"] / max(out["repeat_tap_starts"], 1)
    return out


def summarize_episodes(records: list[dict], prefix: str = "ep/", *, mixed: bool | None = None) -> dict[str, float]:
    if not records:
        return {}
    n = len(records)
    out: dict[str, float] = {f"{prefix}count": float(n)}
    for code in (1, 2, 3):
        out[f"{prefix}done{code}"] = sum(1 for r in records if r["done"] == code) / n
    for key in records[0]:
        if key in ("env", "done", "start", "mode") or not all(key in r for r in records):
            continue
        out[f"{prefix}{key}"] = sum(float(r[key]) for r in records) / n
    modes = {r["mode"] for r in records} if all("mode" in r for r in records) else set()
    show_modes = (bool(modes) if mixed else False) if mixed is not None else len(modes) > 1
    if show_modes:   # 混合意图：分档再汇总一份（跟点档之外，in_r_frac / reach_frames 是退化的）
        total_frames = sum(float(r["frames"]) for r in records) if all("frames" in r for r in records) else 0.0
        for m in sorted(modes):
            sub = [r for r in records if r["mode"] == m]
            out[f"{prefix}{MODE_NAMES[m]}/count"] = float(len(sub))
            if total_frames > 0.0:
                out[f"{prefix}{MODE_NAMES[m]}/frame_frac"] = sum(float(r["frames"]) for r in sub) / total_frames
            for k in ("return", "in_r_frac", "edge_frac", "dir_changes_per_s", "key_presses_per_s", "frames",
                      "term/follow_shaping", "term/hold"):
                if all(k in r for r in sub):
                    out[f"{prefix}{MODE_NAMES[m]}/{k}"] = sum(float(r[k]) for r in sub) / len(sub)
            out.update({f"{prefix}{MODE_NAMES[m]}/{k}": v for k, v in window_diagnostics(sub).items()})
            out[f"{prefix}{MODE_NAMES[m]}/done1"] = sum(1 for r in sub if r["done"] == 1) / len(sub)
            out[f"{prefix}{MODE_NAMES[m]}/done2"] = sum(1 for r in sub if r["done"] == 2) / len(sub)
    for side in ("in_r", "out_r", "near", "far"):  # 点内 / 点外方向变化率：按总时长合并，不对各局比率取平均
        c, s = f"dir_changes_{side}", f"secs_{side}"
        if all(c in r and s in r for r in records):
            secs = sum(float(r[s]) for r in records)
            out[f"{prefix}dir_changes_{side}_per_s"] = sum(float(r[c]) for r in records) / secs if secs > 0 else 0.0
    out.update({f"{prefix}{k}": v for k, v in window_diagnostics(records).items()})
    return out
