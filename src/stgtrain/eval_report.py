"""Episode-weighted completion tables shared by full, quick and standalone evaluations."""
from __future__ import annotations

import re

from .metrics import window_diagnostics


def segment_kind(card_id: str, meta: dict) -> str:
    kind = meta.get("segment_kind")
    if kind is not None:
        if kind == "survival":
            return "spell"
        return kind if kind in ("wave", "nonspell", "spell") else "other"

    # Older transcriptions predate segment_kind. Only interpret the original TH naming convention.
    match = re.fullmatch(r"(th\d+)_s\d+_(w|mb|b)\d+", card_id)
    if not match or match[1] != meta.get("source"):
        return "other"
    if match[2] == "w":
        return "wave"
    description = f"{meta.get('title', '')} {meta.get('origin', '')}"
    if re.search(r"非符|non[- ]?spell|通常攻[击撃]|通常弹幕", description, re.I):
        return "nonspell"
    if re.search(r"「|符|spell|bosscard", description, re.I):
        return "spell"
    if re.search(r"\bM?Boss\d+\b", description, re.I):
        return "nonspell"
    return "other"


def completion_breakdown(per_card: dict, card_sources: dict, focus_ids: list[str]) -> dict:
    overall, sources, segments, source_segments = {}, {}, {}, {}
    focus = {cid: {} for cid in focus_ids}
    for cid, per_rank in per_card.items():
        card = card_sources.get(cid)
        meta = card.meta if card is not None else {}
        source = meta.get("source") or "unknown"
        kind = segment_kind(cid, meta)
        rows = [overall, sources.setdefault(source, {}), segments.setdefault(kind, {}),
                source_segments.setdefault(source, {}).setdefault(kind, {})]
        if cid in focus:
            rows.append(focus[cid])
        for rank, stats in per_rank.items():
            for row in rows:
                for key in ("all", rank):
                    cell = row.setdefault(key, {"passed": 0, "episodes": 0})
                    cell["passed"] += stats["passed"]
                    cell["episodes"] += int(stats["episodes"])
                    cell["survival"] = cell["passed"] / cell["episodes"]
                    if "decision_count" in stats:
                        cell.update(window_diagnostics([cell, stats] if "decision_count" in cell else [stats]))
    return {"overall": overall, "by_source": sources, "by_segment": segments,
            "by_source_segment": source_segments, "focus_cards": focus}


def completion_scalars(report: dict, prefix: str) -> dict[str, float]:
    return {f"{prefix}/{group}/{name}/{column}/{key}": value
            for group in ("by_source", "by_segment", "focus_cards")
            for name, row in report[group].items() for column, cell in row.items()
            for key, value in {"survival": cell["survival"], **window_diagnostics([cell])}.items()}
