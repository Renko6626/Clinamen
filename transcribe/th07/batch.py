"""Prepare local TH07 splits and worker inputs. Never launch a writer or reviewer."""
from __future__ import annotations

import json
import os
from collections import Counter
from pathlib import Path

from stgtranscribe import config, eligibility, thecl
from stgtranscribe.units import OPENING_BUFFER

from bonus import BOSSES as BONUS
from story import BOSSES as STORY
from waves import WAVES

WORK = config.WORK_DIR / "th07"
OUTPUT = WORK / "batch"
CLI = ["qodercn", "-p", "--model", "deepseek-flash", "--permission-mode", "auto",
       "--no-session-persistence", "-o", "json"]
# Main ownership is by creation instruction, not by the shared enemy sub.
REWARD = {1: {4}, 2: {3, 4, 5, 6}, 4: {7, 8, 9}}
# Last wave before each intermediate attack. Stage 3 has two distinct encounters.
MIDBOSS_AFTER = {1: (3, 3), 2: (2, 2), 3: (1, 3, 3), 4: (6,),
                 5: (4, 4), 6: (3, 3), 7: (4, 4, 4), 8: (4, 4, 4)}
FIXED_EMITTERS = {"th07_s7_w09", "th07_s8_w09", "th07_s8_w10"}
# Do not follow the two deferred spells through callbacks or through their controllers.
RESERVED = {"Sub49", "Sub51", "Sub132", "Sub133", "Sub135"}
PILOT = "th07_s1_w01"


def references():
    root = Path(__file__).resolve().parent
    engine = config.REPO_ROOT.parent / "stg-engine" / "docs"
    refs = {
        **{f"th07/{f}": root / f for f in ("README.md", "instructions.md", "semantics.md", "splitting.md")},
        "contracts/killable.md": root.parent / "contracts/killable.md",
        "validation.md": root.parent / "th18/validation.md",
        **{f"ecl-lang/{p.name}": p for p in sorted((engine / "ecl-lang").glob("[1-9]-*.md"))},
        **{name: engine / name for name in ("xform-ops.md", "easing-reference.md")},
        "touhou-bullets.ecl": engine.parent / "godot/ecl/game/touhou-bullets.ecl",
    }
    if "ecl-lang/7-reference.md" not in refs:
        raise FileNotFoundError(engine / "ecl-lang/7-reference.md")
    for path in refs.values():
        if not path.is_file():
            raise FileNotFoundError(path)
    return refs


def manifest(path, packets):
    return dict(writer=CLI, reviewer=CLI,
                references={k: os.path.relpath(v, path.parent) for k, v in references().items()},
                tasks=[dict(id=u, dir=os.path.relpath(d, path.parent)) for u, d in packets])


def lines(ecl, start, end):
    if not 1 <= start <= end <= len(ecl.lines):
        raise ValueError(f"{ecl.path}: invalid lines {start}..{end}")
    return "\n".join(f"{n:5d}  {ecl.lines[n-1]}" for n in range(start, end+1))


def timeline(stage, ecl, waves):
    """Classify each live creation exactly once, retaining track and file order."""
    groups = {w["id"]: [] for w in waves}
    bosses, controls, skipped = [], [], Counter()
    for track in ecl.timelines.values():
        stopped = False
        for i in track.instrs:
            if i.time < 0:
                stopped = True
            if stopped:
                skipped["负时间尾"] += 1
                continue
            if i.ranks != thecl.RANK_ALL:
                raise ValueError(f"{ecl.path}:{i.line} unexpected timeline difficulty {i.ranks}")
            if i.name not in ("enemy_create", "enemy_create_mirror"):
                if i.name not in ("boss_wait", "boss_interrupt", "msg_read", "msg_wait"):
                    raise ValueError(f"{ecl.path}:{i.line} unknown timeline op {i.name}")
                controls.append((track.name, i))
                continue
            sub = ecl.subs[thecl.unquote(i.args[0])]
            owners = [w for w in waves if any(a <= i.line <= b for a, b in w["spans"])]
            if any(j.name == "boss_set" for j in sub.instrs):
                bosses.append((track.name, i, sub))
            elif sub.name == "Sub1" or (stage == 6 and sub.name == "Sub17"):
                skipped["纯表现"] += 1
            elif stage == 1 and track.name == "Timeline0" and 600 <= i.time <= 1208 and sub.name == "Sub3":
                skipped[PILOT] += 1
            elif len(owners) == 1:
                w, = owners
                clock = i.time + w.get("offsets", {}).get(track.name, 0)
                groups[w["id"]].append((clock, track.name, i))
                continue
            else:
                raise ValueError(f"{ecl.path}:{i.line} creation has {len(owners)} wave owners")
            if owners:
                raise ValueError(f"{ecl.path}:{i.line} non-wave creation in {owners[0]['id']}")
    if len(bosses) != (3 if stage == 3 else 2) or not all(groups.values()):
        raise ValueError(f"{ecl.path}: check empty waves / Boss entrances")
    return groups, bosses, controls, skipped


def wave_packet(ecl, row, events):
    events.sort(key=lambda v: (v[0], v[1], v[2].line))
    first = events[0][0]
    roots = list(dict.fromkeys(thecl.unquote(i.args[0]) for _, _, i in events))
    summary = []
    for name in sorted({t for _, t, _ in events}):
        part = [(tm, i) for tm, t, i in events if t == name]
        summary.append(f"{name} 源 {part[0][1].time}–{part[-1][1].time}，"
                       f"波内 +{part[0][0]-first}…+{part[-1][0]-first}，{len(part)} 只")
    count = len(events)
    duration = events[-1][0] - first + row["tail"]
    schedule = ["主归属出生表。按波内时间、轨号、同轨原文次序排列。", "波内帧 / 轨名 / 轨内帧 / 源行 / 原指令"]
    for tm, name, i in events:
        schedule.append(f"+{tm-first}  {name}  {i.time}  L{i.line}  {ecl.lines[i.line-1].strip()}")
    entry = "；".join(summary)
    detail = (f"{entry}。共 {count} 个排程入口，末次出生 +{duration-row['tail']}，另留 {row['tail']} 帧尾部。"
              "这是独立练习预算，按实际尾弹复核。真实敌在缓冲后按表创建，只停被击破者的发射。")
    return roots, duration, entry, detail, "\n".join(schedule)


def boss_packet(row, bosses):
    uid = row["id"]
    index = -1 if "_b" in uid else (1 if uid in ("th07_s3_mb2", "th07_s3_mb3") else 0)
    track, create, body = bosses[index]
    roots = [f"Sub{n}" for n in row["roots"]]
    box = next(i for i in body.instrs if i.name == "enemy_set_hitbox")
    source = (f"本场本体的初始设置（仅作状态证据，不重演对话及前段）。\n"
              f"{track} 源 {create.time} L{create.line} → {body.name}，L{box.line} 初始框 "
              f"{', '.join(box.args)}，本段后续改写优先。")
    entry = " / ".join(roots)
    prelude = row.get("prelude", 0)
    variants = []
    for rank in range(row["ranks"][0], row["ranks"][1]+1):
        hp = row.get("rank_hp", {}).get(rank, row["hp"])
        frames = row.get("rank_frames", {}).get(rank, row["frames"])
        variants.append((rank, hp, frames))
    duration = prelude + max(f for _, _, f in variants)
    detail = f"攻击入口 {entry}。另计前奏 {prelude} 帧。"
    for r, hp, f in variants:
        if r > variants[0][0] and (hp, f) == variants[0][1:]:
            continue
        label = "默认" if r == variants[0][0] else f"r{r} "
        amount = f"显示可削 {hp}" if not row.get("kind") else "按耐久结算"
        detail += f"{label}原生时限 {f}，{amount}。"
    detail += "各档按自己的时钟结束，卡头采用最长预算。"
    return roots, duration, entry, detail, source


def excerpt(ecl, stage, row, roots, lead):
    wave = "spans" in row
    # Summons/death chains belong to the wave. Boss triggers usually lead OUT of a card.
    seeds = roots + [f"Sub{x}" for x in row.get("extra", [])]
    missing = set(seeds).difference(ecl.subs)
    if missing:
        raise ValueError(f"{row['id']}: unknown entry {sorted(missing)}")
    names = thecl.closure(ecl, seeds, None if wave else {"call", "spawn"}, game=7)
    parts = [Path(ecl.path).name + " · TH07 v1.00b · zero318", lead]
    spells, special = [], set()
    for name in names:
        block = ecl.subs[name]
        if stage == 4 and name in RESERVED:
            raise ValueError(f"{row['id']}: deferred dependency {name}")
        for _, target, i in thecl.refs(block, game=7):
            if target not in ecl.subs:
                raise ValueError(f"{ecl.path}:{i.line} unresolved {target}")
        for i in block.instrs:
            if i.name == "spellcard_start":
                spells.append(int(i.args[1]))
            if i.name in ("ex_ins_call", "ex_ins_repeat") and int(i.args[0]) >= 0:
                special.add(int(i.args[0]))
        parts.append(f"攻击依赖 {name} L{block.start_line}–{block.end_line}\n"
                     + lines(ecl, block.start_line, block.end_line))
    if bool(spells) != row.get("spell", False) or special & {7, 8}:
        raise ValueError(f"{row['id']}: check spell ownership / excluded callbacks")
    for a, b in row.get("evidence", []):
        if stage == 4 and any(max(a, ecl.subs[k].start_line) <= min(b, ecl.subs[k].end_line) for k in RESERVED):
            raise ValueError(f"{row['id']}: evidence enters a deferred phase")
        if not any(ecl.subs[n].start_line <= a <= b <= ecl.subs[n].end_line for n in names):
            parts.append(f"边界证据 L{a}–{b}，不执行邻段的攻击\n" + lines(ecl, a, b))
    return "\n\n".join(parts) + "\n", spells, sorted(special)


def initial_probe(row, duration, kind, entry):
    """Source assertions to calibrate against one common surviving route after writing."""
    uid = row["id"]
    wave = "spans" in row
    rank = row["ranks"][0]
    if not wave:
        duration = row.get("prelude", 0) + row.get("rank_frames", {}).get(rank, row["frames"])
    frames = duration + OPENING_BUFFER + 3
    event = 1 if wave or not row["spell"] else (2 if kind == "durability" else 3)
    reason = f"ecldata{uid[6]}.ecl.txt {entry}；{duration} 帧源预算，另有 {OPENING_BUFFER} 帧缓冲及外壳启动偏移。"
    anchors = [dict(mode=m, metric="segment_end", frame=frames, eq=event, source=reason)
               for m in ("no_shot", "live")]
    inputs = [dict(until=frames, directions=[])]
    if kind == "boss":
        # A short burst tests real damage without assuming the unknown kill frame.
        start = OPENING_BUFFER + row.get("prelude", 0) + row["frames"] // 2
        inputs = [dict(until=start, directions=[], fire=False),
                  dict(until=start+32, directions=[]), dict(until=frames, directions=[], fire=False)]
        anchors.append(dict(mode="live", metric="shot_hits", frame=frames, min=1,
                            source=reason + " 仅在中段短促实射，验证本体受击而未击破。"))
    elif uid in FIXED_EMITTERS:
        anchors.append(dict(mode="live", metric="shot_hits", frame=frames, eq=0,
                            source=reason + " 本波所有发射体都关闭受击，不能要求击杀。"))
    elif wave:
        anchors.append(dict(mode="live", metric="enemies_killed", frame=frames, min=1,
                            source=reason + " 实射至少击破一只可受击的真实敌人。"))
    return dict(kind=kind, rank=rank, seed=1, inputs=inputs, assertions=anchors)


def packet_state(stage, uid):
    if (config.CARDS_DIR / "th07" / uid).exists():
        return "已收"
    dest = OUTPUT / f"stage{stage:02}" / uid
    if (dest / "result.json").exists():
        result = json.loads((dest / "result.json").read_text(encoding="utf-8"))
        if result.get("review_passed"):
            return "独审通过"
        if result.get("status") in ("blocked", "failed"):
            return "待处理"
        if result.get("machine_passed"):
            return "机验通过"
    return "已开工" if (dest / "card").exists() or (dest / "result.json").exists() else "可写"


def prepare_stage(stage):
    ecl = thecl.parse_file(WORK / "source-context" / f"ecldata{stage}.ecl.txt")
    prefix = f"th07_s{stage}_"
    waves = [r for r in WAVES if r["id"].startswith(prefix)]
    phases = [r for r in STORY + BONUS if r["id"].startswith(prefix)]
    groups, bosses, controls, skipped = timeline(stage, ecl, waves)

    def order(row):
        suffix = row["id"].removeprefix(prefix)
        if suffix.startswith("w"):
            return int(suffix[1:]), 0
        if suffix.startswith("mb"):
            n = int(suffix[2:])
            return MIDBOSS_AFTER[stage][n-1], n
        return 100, row.get("phase", int(suffix[1:])), row.get("slot", 0)

    head = [f"## {stage} 面 · ecldata{stage}.ecl.txt", "",
            f"[分面清单](stage{stage:02}/tasks.json) · [解码原文](../source-context/ecldata{stage}.ecl.txt)", "",
            "以下为各轨自身的源时钟。等待只冻结命中该指令的轨，下一列事件不代表全局绝对时刻。", ""]
    for track in ecl.timelines:
        cues = [(i.line, f"{i.time} {i.name}({', '.join(i.args)})") for t, i in controls if t == track]
        cues += [(i.line, f"{i.time} {b.name} 登场") for t, i, b in bosses if t == track]
        if cues:
            head.append(f"- {track}：" + " → ".join(f"{s} (L{n})" for n, s in sorted(cues)))
    head += ["", "| 单元 | 类型 | 出生区间或入口 / 源符 ID | 源预算 | 说明 |",
             "|---|---|---|---:|---|"]
    if stage == 1:
        head.append("| w01 | 已收 | Timeline0 600–1208 | 968 | 48 只，原包保留 |")
    summary, packets, ids = [], {}, []
    for row in sorted(waves + phases, key=order):
        uid = row["id"]
        suffix = uid.removeprefix(prefix)
        eligibility.check_task(uid)
        if uid in packets:
            raise ValueError(f"duplicate id: {uid}")
        wave = "spans" in row
        if wave:
            roots, duration, entry, detail, lead = wave_packet(ecl, row, groups[uid])
            label = "奖励波" if int(suffix[1:]) in REWARD.get(stage, ()) else "道中"
        else:
            roots, duration, entry, detail, lead = boss_packet(row, bosses)
            label = "耐久" if row.get("kind") else ("符卡" if row["spell"] else "非符")
        kind = "durability" if uid in FIXED_EMITTERS else row.get("kind", "wave" if wave else "boss")
        if uid in FIXED_EMITTERS:
            label = "定时道中"
            detail += "本波仅有关闭受击的发射体。用 phase_begin 正常到时结束，探针用 durability 验证定时和零命中。"
        source, spells, special = excerpt(ecl, stage, row, roots, lead)
        ids.extend(spells)
        if spells:
            entry += " / ID " + ",".join(map(str, spells))
        low, high = row["ranks"]
        if not (0 <= low <= high < 4 if stage < 7 else low == high == 4):
            raise ValueError(f"{uid}: rank mismatch")
        state = packet_state(stage, uid)
        summary.append((suffix, label, entry, duration, row["note"], state))
        refs = "、".join(map(str, special)) if special else "无"
        task = f"""# {uid} · TH07 v1.00b · {label}

{row['note']}

{detail}

- source="th07"，ranks=[{low}, {high}]，marks=[0]。original_time_limit={duration}，TIME_LIMIT 与 time_limit={duration+OPENING_BUFFER}，含一次 {OPENING_BUFFER} 帧练习缓冲。
- 原文见 source.txt。主入口 {entry}，边界证据仅供恢复初值和判定退出。硬编码编号：{refs}。按原文保留所有实际可达难度及调用参数。
- 范围、交接与例外见 th07/splitting.md；查 th07/instructions.md 的 zero318 指令表、th07/semantics.md 的运行规则及 th07/README.md 的 Rank 与硬编码表。受击遵循 contracts/killable.md 和本作伤害规则。目标语法按 ecl-lang/7-reference.md、xform-ops.md；validation.md 只查通用卡头与验证。
- shot_probe.json 是准备者的初始输入与源预期，成稿后由准备者校准同轨走位、启动偏移和机制锚点。写手不要为适配站桩输入改弹幕，也不要编辑探针。独审只按实际运行和源机制判定。
"""
        packets[uid] = (state, task, source, initial_probe(row, duration, kind, entry))
    if stage == 4:
        for name, what in [("b6", "合葬，60–63"), ("b7", "大合葬，64–67")]:
            summary.append((name, "符卡", what, "—", "全难度排除，不生成工作包", "搁置"))
    if stage == 6:
        before_b7 = next(n for n, item in enumerate(summary) if item[0] == "b7")
        summary.insert(before_b7, ("b6", "符卡", "Sub52 / ID 100–103", 3900, "华灵，原包保留", "已收"))
    for suffix, label, entry, duration, note, state in summary:
        link = suffix if state in ("已收", "搁置") else f"[{suffix}](stage{stage:02}/{prefix}{suffix}/task.md)"
        head.append(f"| {link} | {label} · {state} | {entry} | {duration} | {note} |")
    return packets, ids, "\n".join(head), (sum(map(len, groups.values())), len(bosses), skipped)


def main():
    files, ready, spells, chapters = {}, [], [], []
    totals = Counter()
    for stage in range(1, 9):
        packets, ids, chapter, (spawns, bosses, skipped) = prepare_stage(stage)
        totals.update(道中=spawns, 首领=bosses)
        totals.update(skipped)
        chapters.append(chapter)
        spells.extend(ids)
        folder = OUTPUT / f"stage{stage:02}"
        current = []
        for uid, (state, task, source, probe) in packets.items():
            totals[state] += 1
            if state == "已收":
                continue
            dest = folder / uid
            current.append((uid, dest))
            # A rerun must not invalidate a writer, a manual calibration, or a verdict.
            if state != "可写":
                continue
            files[dest / "task.md"] = task
            files[dest / "source.txt"] = source
            if not (dest / "shot_probe.json").exists():
                files[dest / "shot_probe.json"] = probe
        files[folder / "tasks.json"] = manifest(folder / "tasks.json", current)
        ready.extend(current)
        print(f"stage {stage}: {spawns} wave spawns, {bosses} Boss entrances, "
              f"{len(ids)} spell IDs, {len(current)} in manifest / {len(packets)} candidates")
    if sorted(spells + list(range(60, 68)) + list(range(100, 104))) != list(range(141)):
        raise ValueError("check missing / duplicate spell declarations")
    if (totals["道中"], totals["首领"], totals["纯表现"], totals[PILOT], totals["负时间尾"]) != (2341, 17, 9, 48, 16):
        raise ValueError(f"unexpected timeline coverage: {totals}")
    files[OUTPUT / "tasks.json"] = manifest(OUTPUT / "tasks.json", ready)
    status = "，".join(f"{totals[s]} {s}" for s in ("可写", "已开工", "待处理", "机验通过", "独审通过") if totals[s])
    intro = (f"# TH07 v1.00b 普通流程切分\n\n{status}，"
             f"{2+totals['已收']} 已收，2 搁置。各面按普通流程列出，奖励波表示清位后尚可能出现的完整编队，"
             "不代表每局必经。各轨控制点见表前。[切分与取舍](../../../th07/splitting.md)。"
             "源预算不含练习缓冲。可写只表示输入已准备，不代表已转写或已验收。")
    if (OUTPUT / "review.md").is_file():
        intro += "\n\n[一面与四面三姐妹独审结论及复现](review.md)"
    files[OUTPUT / "split.md"] = "\n\n".join([intro, *chapters]) + "\n"
    for path, value in files.items():
        path.parent.mkdir(parents=True, exist_ok=True)
        text = value if isinstance(value, str) else json.dumps(value, ensure_ascii=False, indent=2) + "\n"
        if not path.exists() or path.read_text(encoding="utf-8") != text:
            path.write_text(text, encoding="utf-8")
    print(totals)


if __name__ == "__main__":
    main()
