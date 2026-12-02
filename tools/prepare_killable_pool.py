"""Materialize validated HP migration drafts as a standalone training card pool."""
from collections import Counter
import json
from pathlib import Path
import shutil

from stgtrain.cards import allowed_ranks, compile_cards, configured_cards, discover


ROOT = Path(__file__).resolve().parents[1]
WORK = ROOT / "transcribe/work/hp-migration"
OUTPUT = ROOT / "runs/killable-drafts/cards"
SOURCES = ["th06", "th14", "th15", "th16", "th18"]
PILOT = "th18_s1_w02"


def main() -> None:
    original = configured_cards({
        "cards_dir": [ROOT / "cards", ROOT / "runs/modern-drafts/cards"],
        "card_filter": {"sources": SOURCES},
    })
    entries = json.loads((WORK / "tasks.json").read_text())["tasks"]
    tasks = {task["id"]: task for task in entries}
    if len(tasks) != len(entries) or set(tasks) | {PILOT} != set(original):
        raise ValueError(f"HP migration coverage mismatch: missing={set(original) - set(tasks) - {PILOT}}, extra={set(tasks) - set(original)}")

    drafts = {}
    for cid, original_card in original.items():
        if cid == PILOT:
            draft = original_card
        else:
            task = tasks[cid]
            folder = WORK / task["dir"]
            result = json.loads((folder / "result.json").read_text())
            if result.get("id") != cid or result.get("status") != "validated":
                raise ValueError(f"{cid}: not machine-validated")
            if (ROOT / task["pool_path"]).resolve() != original_card.path.resolve():
                raise ValueError(f"{cid}: current enabled card no longer matches migration source")
            draft = discover(folder / "card" / cid)[cid]
        for key in ("source", "ranks", "marks"):
            if draft.meta[key] != original_card.meta[key]:
                raise ValueError(f"{cid}: unexpected {key} change")
        lo, hi = draft.meta["ranks"]
        if not 0 <= lo <= hi <= 4 or draft.meta.get("force_enemy_invulnerable_by_default") is not True:
            raise ValueError(f"{cid}: unexpected migration metadata")
        drafts[cid] = draft

    # Compile the migration ECL with the same character shot table as the experiment.
    images = compile_cards(drafts, shot_profile=ROOT / "configs/shots/parallel.json")

    # Do not silently retain stale cards or overwrite symlinked card directories.
    if set(discover(OUTPUT, include_disabled=True)) - set(drafts):
        raise ValueError(f"Unexpected existing cards under {OUTPUT}")
    for cid, draft in drafts.items():
        dest = OUTPUT / draft.meta["source"] / cid
        if any(p.is_symlink() for p in (OUTPUT, dest.parent, dest)):
            raise ValueError(f"Refusing to write through a symlink: {dest}")
        dest.mkdir(parents=True, exist_ok=True)
        files = {p.name: p for p in draft.path.glob("*.ecl")}
        files["meta.toml"] = draft.path / "meta.toml"
        if set(p.name for p in dest.iterdir()) - set(files):
            raise ValueError(f"Unexpected existing files under {dest}")
        for name, src in files.items():
            target = dest / name
            if target.is_symlink():
                raise ValueError(f"Refusing to write through a symlink: {target}")
            if name == "meta.toml" and "segment_kind" not in draft.meta:
                # Wave IDs also cover the pilot and non-interactive stage decorations.
                kind = "wave" if cid.rsplit("_", 1)[-1].startswith("w") else tasks[cid]["kind"]
                if kind not in ("wave", "nonspell", "spell", "survival"):
                    raise ValueError(f"{cid}: unknown migration kind {kind!r}")
                target.write_text(f'segment_kind = "{kind}"\n' + src.read_text(encoding="utf-8"), encoding="utf-8")
            else:
                shutil.copyfile(src, target)

    cards = discover(OUTPUT)
    if set(cards) != set(original):
        raise ValueError("Materialized pool coverage mismatch")
    counts = Counter()
    for source in SOURCES:
        subset = [card for card in cards.values() if card.meta["source"] == source]
        ranks = Counter(rank for card in subset for rank in allowed_ranks(card, list(range(5))))
        counts.update(ranks)
        print(f"{source}: {len(subset)} cards, rank counts {[ranks[r] for r in range(5)]}, max time_limit {max(c.meta['time_limit'] for c in subset)}")
    print(f"Compiled {len(images)} cards, rank counts {[counts[r] for r in range(5)]}, max time_limit {max(c.meta['time_limit'] for c in cards.values())}")


if __name__ == "__main__":
    main()
