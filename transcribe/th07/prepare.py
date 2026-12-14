"""Decode the local TH07 v1.00b sample and index zero318 ECL in transcribe/work."""
from __future__ import annotations

import json
import re
import subprocess
from collections import Counter
from pathlib import Path

from stgtranscribe import config, thecl


def hardcoded_functions(path: Path) -> dict[int, dict]:
    functions = {}
    for row in json.loads(path.read_text(encoding="utf-8")):
        match = re.match(r"Enemy::hardcoded_func_(\d+)_", row["name"])
        if match:
            functions[int(match[1])] = {"addr": row["addr"], "name": row["name"]}
    return functions


def main() -> None:
    local = config.REPO_ROOT.parent / "renkolab/local"
    maps = config.REPO_ROOT.parent / "TouhouMaps"
    tools = local / "vendor/thtk/build"
    functions = hardcoded_functions(local / "vendor/th-re-data/data/th07.v1.00b/funcs.json")
    work = config.WORK_DIR / "th07"
    binary, mapped, raw = work / "data/ecl", work / "source-context", work / "source-raw"
    for folder in (binary, mapped, raw):
        folder.mkdir(parents=True, exist_ok=True)
    names = [f"ecldata{stage}.ecl" for stage in range(1, 9)]
    subprocess.run([tools / "thdat/thdat", "-C", binary, "-x7",
                    local / "th07.v1.00b/th07.dat", *names], check=True)
    profile = ["-m", maps / "common/th07.eclm", "-m", maps / "names/zero318/th07.eclm"]
    index = {}
    calls = []
    counts = {"sub": Counter(), "timeline": Counter()}
    for stage, name in enumerate(names, 1):
        for folder, options in ((mapped, profile), (raw, ["-r"])):
            subprocess.run([tools / "thecl/thecl", "-j", "-d7", *options, binary / name,
                            folder / f"{name}.txt"], check=True)
        source = thecl.parse_file(mapped / f"{name}.txt")
        numeric = thecl.parse_file(raw / f"{name}.txt")
        blocks = {}
        for block in (*source.subs.values(), *source.timelines.values()):
            ops = numeric.block(block.name).instrs
            blocks[block.name] = {
                "lines": [block.start_line, block.end_line],
                "refs": [
                    {"kind": kind, "target": target, "line": i.line}
                    for kind, target, i in thecl.refs(block, game=7)
                    if block.kind != "timeline" or i.time >= 0
                ],
            }
            if block.kind == "timeline":
                blocks[block.name]["stop_lines"] = [i.line for i in block.instrs if i.time < 0]
            for i, op in zip(block.instrs, ops, strict=True):
                if (i.line, i.time, i.ranks) != (op.line, op.time, op.ranks):
                    raise ValueError(f"{name}:{i.line}: raw and mapped instructions differ")
                # thecl decodes bytes following a negative time as a spurious creation.
                if block.kind == "timeline" and i.time < 0:
                    continue
                counts[block.kind][f"{op.name} {i.name}"] += 1
                if i.name in ("ex_ins_call", "ex_ins_repeat"):
                    number = int(i.args[0])
                    difficulty = {7: "Extra", 8: "Phantasm"}.get(stage, i.ranks)
                    calls.append({"file": name, "sub": block.name, "line": i.line,
                                  "time": i.time, "difficulty": difficulty, "op": i.name,
                                  "args": i.args, "target": functions[number] if number >= 0 else None})
        index[name] = blocks
    for filename, data in (("index", index), ("opcodes", counts), ("special-functions", calls)):
        (mapped / f"{filename}.json").write_text(
            json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"{len(index)} files, {sum(map(len, index.values()))} blocks, {len(calls)} EX commands")


if __name__ == "__main__":
    main()
