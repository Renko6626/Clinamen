"""训练与评测的终端文本格式。原始指标见 metrics.jsonl 和 eval/*.json。"""
from __future__ import annotations

PROGRESS_EVERY_S = 30.0


def fmt_duration(s: float) -> str:
    s = int(round(s))
    h, rem = divmod(s, 3600)
    m, sec = divmod(rem, 60)
    return f"{h}:{m:02d}:{sec:02d}" if h else f"{m}:{sec:02d}"


def fmt_count(n: float) -> str:
    if n >= 1e9:
        return f"{n / 1e9:.2f}B"
    if n >= 1e6:
        return f"{n / 1e6:.1f}M"
    if n >= 1e3:
        return f"{n / 1e3:.1f}k"
    return f"{n:.0f}"


def _pct(v: float) -> str:
    return f"{v * 100:.0f}%"


def eta(done: int, remaining: int, elapsed: float) -> float | None:
    """按本次进程里已完成更新的平均耗时（含评测、存盘）外推剩余时间。"""
    return elapsed / done * remaining if done > 0 else None


class Throttle:
    """距上次放行满 interval 秒才放行；第一次必放行。"""

    def __init__(self, interval: float):
        self.interval, self.last = interval, None

    def ready(self, now: float) -> bool:
        if self.last is None or now - self.last >= self.interval:
            self.last = now
            return True
        return False


def banner(run_dir, device, n_cards: int, n_starts: int, eval_groups: int, cfg: dict, start: int) -> str:
    e, r, m = cfg["env"], cfg["run"], cfg["model"]
    total = int(r["total_updates"])
    mode = cfg.get("control", {}).get("mode", "frame")
    cadence = "" if mode == "frame" else f"15 Hz decisions ({mode}) | "
    lines = [
        f"[train] Started | Run directory {run_dir}",
        f"  Device {device} | Scenarios {n_cards} | Training starts {n_starts} | Eval groups {eval_groups} | Ranks {e['ranks']}",
        f"  Parallel environments {e['num_envs']} | Environment threads {e['threads']} | Frame skip {e['frame_skip']} | "
        f"{cadence}Model {m['name']} ({', '.join(f'{k}={v}' for k, v in m.items() if k != 'name')})",
        f"  Update range {start}-{total} | Eval interval {r['eval_every']} updates | Checkpoint interval {r['ckpt_every']} updates"
        + (f" | Time limit {r['max_minutes']} min" if float(r["max_minutes"]) > 0 else ""),
    ]
    return "\n".join(lines)


def progress_line(update: int, total: int, env_steps: int, elapsed: float, eta: float | None, scalars: dict) -> str:
    width = len(str(total))
    parts = [f"[train] Update {update:>{width}}/{total} ({update / total:.0%}) | Simulated frames {fmt_count(env_steps)}"]
    if "perf/sps" in scalars:
        parts.append(f"Throughput {fmt_count(scalars['perf/sps'])} frames/s")
    parts.append(f"Elapsed {fmt_duration(elapsed)}")
    if eta is not None:
        parts.append(f"ETA {fmt_duration(eta)}")
    if "ep/return" in scalars:
        parts += [f"Mean return {scalars['ep/return']:.2f}", f"Episode death rate {_pct(scalars['ep/done1'])}",
                  f"Time in target area {_pct(scalars['ep/in_r_frac'])}"]
    if "ppo/entropy_loss" in scalars:
        parts.append(f"Policy entropy {scalars['ppo/entropy_loss']:.2f}")
    if "ppo/explained_variance" in scalars:
        parts.append(f"Explained variance {scalars['ppo/explained_variance']:.2f}")
    return " | ".join(parts)


def completion_table(report: dict) -> str:
    names = ("Easy", "Normal", "Hard", "Lunatic", "Extra")
    ranks = [f"r{i}" for i in range(len(names)) if f"r{i}" in report["overall"]]
    cells = [["Completion rate", "All", *(names[int(r[1:])] for r in ranks)]]

    def append(name, row):
        values = []
        for column in ("all", *ranks):
            cell = row.get(column)
            values.append(f"{cell['survival']:.1%} {cell['passed']}/{cell['episodes']}" if cell else "-")
        cells.append([name, *values])

    append("Overall", report["overall"])
    for source, row in sorted(report["by_source"].items()):
        append(source.upper() if source.startswith("th") else source, row)
    for kind, label in (("wave", "Stage waves"), ("nonspell", "Nonspells"), ("spell", "Spells"), ("other", "Other")):
        if kind in report["by_segment"]:
            append(label, report["by_segment"][kind])
    for cid, row in report["focus_cards"].items():
        append(f"Focus {cid}", row)
    widths = [max(map(len, col)) for col in zip(*cells)]
    lines = []
    for label, *values in cells:
        numbers = "  ".join(value.rjust(width) for value, width in zip(values, widths[1:]))
        lines.append(f"  {label:<{widths[0]}}  {numbers}")
    return "\n".join(lines)


def eval_block(update: int, res: dict, is_best: bool, elapsed: float, *, label: str = "eval") -> str:
    o = res["overall"]
    head = f"[{label}] Update {update} | Episodes {int(o.get('episodes', 0))} | Elapsed {fmt_duration(elapsed)}"
    if is_best:
        head += " | Best checkpoint updated"
    summary = (f"  Completion rate {o['survival']:.1%} | Time in target area {o['in_r_frac']:.1%} | "
               f"Median frames to target {o['reach_frames_median']:.0f} | Direction changes {o['dir_changes_per_s']:.1f}/s"
               + (f" (inside {o['dir_changes_in_r_per_s']:.1f}, outside {o['dir_changes_out_r_per_s']:.1f})"
                  if "dir_changes_in_r_per_s" in o else "")
               + (f" | Key presses {o['key_presses_per_s']:.1f}/s" if "key_presses_per_s" in o else "")
               + f" | Slow-mode toggles {o['shift_toggles_per_s']:.1f}/s | Time near boundary {o['edge_frac']:.1%}"
               + (f"\n  Grazes {o['graze_per_s']:.2f}/s | Time within 4 px of projectile edge {o['close4_frac']:.1%}"
                  f" | Within 12 px {o['close12_frac']:.1%}"
                  if "graze_per_s" in o else "")
               + (f"\n  Movement segments <=2 frames {o['seg_le2_frac']:.1%} | <=3 frames {o['seg_le3_frac']:.1%}"
                  f" | Motor-layer override rate {o['motor_override_frac']:.1%}"
                  if "seg_le2_frac" in o else ""))
    if "completion" in res:
        return "\n".join([head, summary, completion_table(res["completion"])])
    rows = []
    names = [f"{card} {rank}" for card, per in res.get("cards", {}).items() for rank in per]
    w = max((len(n) for n in names), default=0)
    for card, per in res.get("cards", {}).items():
        for rank, v in per.items():
            rows.append(f"    {f'{card} {rank}':<{w}}   Completion rate {v['survival']:>4.0%} | "
                        f"Time in target area {v['in_r_frac']:>4.0%} | Mean survival {v['frames_mean']:5.0f} frames | "
                        f"Direction changes {v['dir_changes_per_s']:4.1f}/s | Slow-mode toggles {v['shift_toggles_per_s']:4.1f}/s")
    return "\n".join([head, summary, *rows])


def ckpt_line(update: int, names: list[str]) -> str:
    return f"[checkpoint] Update {update} | Saved {', '.join(names)}"


def finish_line(update: int, env_steps: int, elapsed: float, best: tuple | None, stopped_early: bool) -> str:
    b = f" | Best completion rate {best[0]:.1%} | Time in target area {best[1]:.1%}" if best is not None else ""
    how = "Stopped early" if stopped_early else "Finished"
    return f"[train] {how} | Update {update} | Simulated frames {fmt_count(env_steps)} | Elapsed {fmt_duration(elapsed)}{b}"
