"""Make a local copy of the newest published checkpoint for one Magnus job."""
from __future__ import annotations

import argparse
import fcntl
import logging
from pathlib import Path
import re
import shutil
import tempfile
import time

from checkpoint_store import CheckpointStoreError, latest_ticket, restore


def receive(job: str, key: bytes, root: Path) -> int | None:
    """Keep latest pointing to a complete run; one receiver at a time per job."""
    with (root / ".lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        ticket = latest_ticket(job_id=job, key=key)
        if ticket is None:
            return None
        update, _, digest = ticket
        latest = root / "latest"
        old = latest.readlink() if latest.is_symlink() else None
        snapshot = root / f"u{update}-{digest[:12]}"
        if old == Path(snapshot.name) and (snapshot / "checkpoints/latest.pt").is_file():
            return update
        if not snapshot.exists():
            restore(snapshot, job_id=job, key=key, ticket=ticket)
        with tempfile.TemporaryDirectory(dir=root) as tmp:
            link = Path(tmp) / "latest"
            link.symlink_to(snapshot.name)
            link.replace(latest)
        if old and re.fullmatch(r"u\d+-[0-9a-f]{12}", str(old)) and old != Path(snapshot.name):
            shutil.rmtree(root / old, ignore_errors=True)
        print(f"[recovery] Saved u{update} in {latest}", flush=True)
        return update


def main():
    import magnus

    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("job_id")
    parser.add_argument("--directory", type=Path, default=Path("runs/magnus-recovery"))
    parser.add_argument("--watch", action="store_true", help="Poll once a minute through terminal status")
    args = parser.parse_args()
    if not re.fullmatch(r"[a-zA-Z0-9_-]+", args.job_id):
        parser.error("invalid job ID")
    key = (args.directory / "recovery.key").read_bytes().strip()
    root = args.directory / "received" / args.job_id
    root.mkdir(parents=True, exist_ok=True, mode=0o700)
    logging.disable(logging.CRITICAL)
    terminal_errors = 0
    while True:
        terminal = False
        try:
            # Read status first: on a terminal job all preceding checkpoint logs can be collected.
            state = magnus.get_job(args.job_id)["status"].lower() if args.watch else ""
            terminal = state in {"success", "failed", "terminated", "cancelled", "canceled", "timeout", "error"}
            update = receive(args.job_id, key, root)
        except (CheckpointStoreError, magnus.MagnusError) as exc:
            terminal_errors += int(terminal)
            if not args.watch or terminal_errors >= 3:
                raise SystemExit(f"Checkpoint retrieval failed ({type(exc).__name__})") from None
            print(f"[recovery] Retrieval failed ({type(exc).__name__}); retrying", flush=True)
        else:
            if not args.watch or terminal:
                if update is None:
                    print("[recovery] No published checkpoint")
                return
        time.sleep(60)


if __name__ == "__main__":
    main()
