"""原作转写卡自动验收四层（TH06 spec §8；现代作沿用 TH18 附录）。

    python -m stgtranscribe.validate <卡目录> [--json 输出文件] [--skip-rl]

退出码 0 = 全过；1 = 有错误；2 = 用法错误。由统一 runner 调用；也可独立检查单卡。
"""
from __future__ import annotations

import argparse
import json
import os
import random
import re
import subprocess
import sys
import tomllib
from dataclasses import asdict, dataclass, field
from pathlib import Path

from stgtrain.sources import ORIGINAL_SOURCES, time_limit_for

from . import config
from . import units as U
from . import shot_probe as probes

ALLOWED_TAGS = {"aimed", "random", "ring", "spiral", "wall", "curve", "split", "stream", "dense", "fast", "mixed", "laser"}
META_REQUIRED = {
    "title": str, "source": str, "origin": str, "source_ref": str, "ranks": list, "marks": list,
    "time_limit": int, "original_time_limit": int, "tags": list, "laser_approx": bool, "lower_half_blocked": bool,
}
PEAK_LIMIT = 1024
SEG_EARLIEST = U.OPENING_BUFFER
SEG_SLACK = 60
OPENING_FRAMES = 120
OPENING_EPISODES = 32
OPENING_MAX_DEATH_RATE = 0.10

_PEAK_RE = re.compile(r"^峰值：弹 (\d+)")
_DIAG_RE = re.compile(r"^诊断：(.*)$")
_SEG_RE = re.compile(r"^段结束：(.*)$")


@dataclass
class Report:
    card: str
    errors: list[str] = field(default_factory=list)
    warnings: list[str] = field(default_factory=list)
    runs: dict = field(default_factory=dict)
    opening_death_rate: dict = field(default_factory=dict)
    shot_probe: dict = field(default_factory=dict)

    @property
    def ok(self) -> bool:
        return not self.errors


# ── 第 3 层：静态 lint ────────────────────────────────────────────────────────

def lint(card: Path) -> tuple[list[str], dict]:
    errs: list[str] = []
    meta: dict = {}
    source = U.source_of(card.name)
    if source is None:
        errs.append(f"目录名 {card.name!r} 不合已注册作品的 <source>_s<关>_<w|mb|b><序号>")
    mp = card / "meta.toml"
    if not mp.exists():
        return errs + ["缺 meta.toml"], meta
    try:
        meta = tomllib.loads(mp.read_text(encoding="utf-8"))
    except tomllib.TOMLDecodeError as e:
        return errs + [f"meta.toml 解析失败：{e}"], {}
    for k, ty in META_REQUIRED.items():
        if k not in meta:
            errs.append(f"meta.toml 缺 {k}")
        elif not isinstance(meta[k], ty) or (ty is int and isinstance(meta[k], bool)):
            errs.append(f"meta.toml 的 {k} 应为 {ty.__name__}")
    if "verified" in meta and not isinstance(meta["verified"], bool):
        errs.append("meta.toml 的 verified 应为 bool")
    force_invulnerable = meta.get("force_enemy_invulnerable_by_default", False)
    if not isinstance(force_invulnerable, bool):
        errs.append("meta.toml 的 force_enemy_invulnerable_by_default 应为 bool")
    if meta.get("source") not in ORIGINAL_SOURCES:
        errs.append(f"meta.toml source 应为已注册原作：{', '.join(ORIGINAL_SOURCES)}")
    elif source is not None and meta["source"] != source:
        errs.append(f'meta.toml source 应为 "{source}"，与目录编号一致')
    r = meta.get("ranks")
    if isinstance(r, list) and not (len(r) == 2 and all(isinstance(x, int) for x in r) and 0 <= r[0] <= r[1] <= 4):
        errs.append("meta.toml ranks 应为 [lo, hi] 且 0 ≤ lo ≤ hi ≤ 4")
    elif source == "th07" and isinstance(r, list):
        if card.name.startswith(("th07_s7_", "th07_s8_")):
            if r != [4, 4]:
                errs.append("TH07 Extra / Phantasm 的 ranks 应为 [4, 4]")
        elif r[1] > 3:
            errs.append("TH07 正篇 ranks 仅限 0–3")
    if meta.get("marks") not in ([0], None):
        errs.append("meta.toml marks 应为 [0]")
    tl = meta.get("time_limit")
    max_time = time_limit_for(source) if source else None
    if max_time is not None and isinstance(tl, int) and not (0 < tl <= max_time):
        errs.append(f"time_limit {tl} 应在 (0, {max_time}]")
    if isinstance(meta.get("tags"), list) and (bad := set(meta["tags"]) - ALLOWED_TAGS):
        errs.append(f"tags 含未知标签 {sorted(bad)}")
    src = "\n".join(p.read_text(encoding="utf-8") for p in sorted(card.glob("*.ecl")))
    if not src:
        return errs + ["目录里没有 .ecl"], meta
    code = re.sub(r"//[^\n]*", "", src)
    if "phase_begin(" not in code and "spell_begin(" not in code:
        errs.append("没有 phase_begin / spell_begin（段必须以结束事件收尾）")
    if "$rank" in code:
        errs.append("用了 $rank；难度读 global(GVAR_RANK)")
    m = re.search(r"const\s+TIME_LIMIT\s*:\s*int\s*=\s*(\d+)", code)
    if not m:
        errs.append("没有 const TIME_LIMIT: int = …")
    elif isinstance(tl, int) and int(m.group(1)) != tl:
        errs.append(f"TIME_LIMIT {m.group(1)} 与 meta.toml time_limit {tl} 不一致")
    return errs, meta


# ── 第 1 层：编译 ────────────────────────────────────────────────────────────

def compile_card(card: Path) -> str | None:
    import stg_rl

    try:
        stg_rl.compile_dir(card)
    except stg_rl.CompileError as e:
        return f"编译失败：\n{e}"
    return None


# ── 第 2 层 + 第 4a 层：harness run ──────────────────────────────────────────

def harness_run(card: Path, rank: int, frames: int) -> dict:
    exe = config.harness_bin()
    p = subprocess.run([str(exe), "run", str(card), "--rank", str(rank), "--frames", str(frames)],
                       capture_output=True, text=True, timeout=600)
    out = p.stdout + p.stderr
    res: dict = {"exit": p.returncode, "peak_bullets": None, "diag": {}, "seg_end": None}
    for line in out.splitlines():
        if m := _PEAK_RE.match(line):
            res["peak_bullets"] = int(m.group(1))
        elif m := _DIAG_RE.match(line):
            for part in m.group(1).split("·"):
                k, _, v = part.strip().rpartition(" ")
                if v.isdigit():
                    res["diag"][k] = int(v)
        elif m := _SEG_RE.match(line):
            frames_seen = [int(x) for x in re.findall(r"@(\d+)", m.group(1))]
            res["seg_end"] = min(frames_seen) if frames_seen else None
    if p.returncode != 0:
        res["tail"] = out[-2000:]
    return res


def check_runs(report: Report, card: Path, meta: dict) -> None:
    lo, hi = meta["ranks"]
    tl = meta["time_limit"]
    for rank in range(lo, hi + 1):
        r = harness_run(card, rank, tl + 300)
        report.runs[rank] = r
        if r["exit"] != 0:
            report.errors.append(f"rank {rank}: harness run 退出码 {r['exit']}（fault 或编译错误）\n{r.get('tail', '')}")
            continue
        if r["peak_bullets"] is None:
            report.errors.append(f"rank {rank}: harness did not report bullet peak")
        needed = {"task_faults", "contract_viol", "pool_full", "hits_ovf", "events_ovf", "reqs_dropped"}
        if missing := needed - r["diag"].keys():
            report.errors.append(f"rank {rank}: harness missing diagnostics: {sorted(missing)}")
        for key in needed - {"pool_full", "contract_viol"}:
            if r["diag"].get(key, 0):
                report.errors.append(f"rank {rank}: {key} {r['diag'][key]}")
        if meta["source"] == "th06" and (pk := r["peak_bullets"]) is not None and pk > PEAK_LIMIT:
            report.errors.append(f"rank {rank}: 弹峰值 {pk} > {PEAK_LIMIT}")
        if r["diag"].get("pool_full", 0):
            report.errors.append(f"rank {rank}: pool_full {r['diag']['pool_full']}（池被打满，场上少了东西）")
        if r["diag"].get("contract_viol", 0):
            report.errors.append(f"rank {rank}: contract_viol {r['diag']['contract_viol']}（有调用被吞成 no-op）")
        seg = r["seg_end"]
        if seg is None:
            report.errors.append(f"rank {rank}: {tl + 300} 帧内没有段结束事件")
        elif not (SEG_EARLIEST <= seg <= tl + SEG_SLACK):
            report.errors.append(f"rank {rank}: 段结束帧 {seg} 不在 [{SEG_EARLIEST}, time_limit + {SEG_SLACK}]")


# ── 第 4b 层：开场安全（stg_rl 真 env）───────────────────────────────────────

def opening_death_rate(card: Path, rank: int, episodes: int = OPENING_EPISODES, seed: int = 1, *,
                       force_enemy_invulnerable: bool = False) -> float:
    """env 自带预热关掉，照卡池规则自己闭眼游走 120 帧（9 方向，每段 8–32 帧），统计死亡比例。"""
    rate, _ = _opening_trials(card, rank, episodes, seed, force_enemy_invulnerable, check_up=False)
    return rate


def _opening_trials(card: Path, rank: int, episodes: int, seed: int, force_enemy_invulnerable: bool,
                    *, check_up: bool) -> tuple[float, int | None]:
    """保留随机样本的种子和分母。额外的直上轨单独记录首次死亡帧。"""
    import numpy as np
    import stg_rl
    from stgagent import consts as C

    dirs = [0, C.BTN_UP, C.BTN_UP | C.BTN_RIGHT, C.BTN_RIGHT, C.BTN_DOWN | C.BTN_RIGHT, C.BTN_DOWN,
            C.BTN_DOWN | C.BTN_LEFT, C.BTN_LEFT, C.BTN_UP | C.BTN_LEFT]
    img = stg_rl.compile_dir(card)
    options = {"force_enemy_invulnerable": True} if force_enemy_invulnerable else {}
    env = stg_rl.VecEnv(episodes + int(check_up), max(1, min(4, os.cpu_count() or 1)), {"card": img},
                        [stg_rl.Start(image="card", mark=0, rank=rank, weight=1.0)],
                        max_frames=OPENING_FRAMES + 60, warmup_max=0, seed=seed + rank, **options)
    buf = env.reset()
    rng = random.Random(seed * 7919 + rank)
    cur = [rng.choice(dirs) for _ in range(episodes)]
    left = [rng.randint(8, 32) for _ in range(episodes)]
    if check_up:
        cur.append(C.BTN_UP)
    up_death = None
    ended = [False] * episodes
    died = 0
    for frame in range(1, OPENING_FRAMES + 1):
        for i in range(episodes):
            if left[i] == 0:
                cur[i], left[i] = rng.choice(dirs), rng.randint(8, 32)
            left[i] -= 1
        env.step(np.array(cur, dtype=np.uint32))
        done = buf["done"]
        if check_up and up_death is None and int(done[episodes]) == 1:
            up_death = frame
        for i in range(episodes):
            if not ended[i] and int(done[i]) != 0:
                ended[i] = True
                died += int(done[i]) == 1
    return died / episodes, up_death


def check_opening(report: Report, card: Path, meta: dict) -> None:
    lo, hi = meta["ranks"]
    strict = meta.get("source") == "th07"
    limit = 0.0 if strict else OPENING_MAX_DEATH_RATE
    for rank in range(lo, hi + 1):
        rate, up_death = _opening_trials(
            card, rank, OPENING_EPISODES, 1, meta.get("force_enemy_invulnerable_by_default", False),
            check_up=strict,
        )
        report.opening_death_rate[rank] = rate
        if up_death is not None:
            report.errors.append(f"rank {rank}: 练习缓冲期持续向上，第 {up_death} 帧死亡")
        if rate > limit:
            report.errors.append(f"rank {rank}: 开场 {OPENING_FRAMES} 帧闭眼游走死亡率 {rate:.0%} > "
                                 f"{limit:.0%}（开场缓冲不够）")


def validate(card: Path, skip_rl: bool = False, *, shot_probe: dict | None = None) -> Report:
    report = Report(card=str(card))
    errs, meta = lint(card)
    report.errors += errs
    if (e := compile_card(card)) is not None:
        report.errors.append(e)
        return report
    if errs:
        return report
    if not config.harness_bin().exists():
        report.errors.append(f"找不到 release harness：{config.harness_bin()}")
        return report
    check_runs(report, card, meta)
    if not skip_rl and not report.errors:
        check_opening(report, card, meta)
        if not report.errors:
            try:
                report.shot_probe, errors = probes.probe(card, meta, shot_probe)
                report.errors.extend(errors)
            except (ValueError, OSError) as exc:
                report.errors.append(f"shot_probe: {exc}")
    return report


def render(report: Report) -> str:
    lines = [f"validate {report.card}: {'OK' if report.ok else 'FAIL'}"]
    for rank, r in sorted(report.runs.items()):
        lines.append(f"  rank {rank}: exit {r['exit']} · 弹峰值 {r['peak_bullets']} · 段结束 {r['seg_end']} · "
                     f"开场死亡率 {report.opening_death_rate.get(rank, '—')}")
    for mode, result in report.shot_probe.get("modes", {}).items():
        lines.append(f"  {mode}: {result['frames']}帧 · 命中 {result['shot_hits']} · 击破 {result['enemies_killed']} · "
                     f"段结束 {result['segment_end']}")
    lines += [f"  ⚠ {w}" for w in report.shot_probe.get("unproven", [])]
    lines += [f"  ✘ {e}" for e in report.errors]
    lines += [f"  ⚠ {w}" for w in report.warnings]
    return "\n".join(lines)


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(prog="python -m stgtranscribe.validate")
    ap.add_argument("card", type=Path)
    ap.add_argument("--json", type=Path)
    ap.add_argument("--skip-rl", action="store_true", help="跳过 RL 开场安全与实射探针")
    ap.add_argument("--probe", type=Path, help="JSON source-based shot probe assertions")
    a = ap.parse_args(argv)
    if not a.card.is_dir():
        print(f"不是目录：{a.card}", file=sys.stderr)
        return 2
    if a.skip_rl and a.probe:
        ap.error("--probe cannot be used with --skip-rl")
    try:
        spec = json.loads(a.probe.read_text(encoding="utf-8")) if a.probe else None
    except (OSError, ValueError) as exc:
        ap.error(str(exc))
    rep = validate(a.card, skip_rl=a.skip_rl, shot_probe=spec)
    print(render(rep))
    if a.json:
        a.json.write_text(json.dumps({**asdict(rep), "ok": rep.ok}, ensure_ascii=False, indent=2) + "\n",
                          encoding="utf-8")
    return 0 if rep.ok else 1


if __name__ == "__main__":
    sys.exit(main())
