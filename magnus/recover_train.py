"""Magnus single-job entry: rebuild a run from its last published update."""
from __future__ import annotations

import argparse
import os
from pathlib import Path
import shutil

from checkpoint_store import publish, restore
from stgtrain.checkpoint import load_checkpoint
from stgtrain.config import from_dict
from stgtrain.train import main as train_main


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("config")
    parser.add_argument("name")
    parser.add_argument("--runs-dir", type=Path, required=True)
    parser.add_argument("--total-updates", type=int)
    parser.add_argument("--no-pack", action="store_true")  # train.sh handles final delivery
    args = parser.parse_args(argv)
    key = Path(os.environ["CLINAMEN_RECOVERY_KEY_FILE"]).read_bytes().strip()
    job = os.environ["MAGNUS_JOB_ID"]
    ttl = int(os.environ.get("CLINAMEN_CHECKPOINT_TTL_MINUTES", "1440"))
    if ttl <= 0:
        parser.error("checkpoint TTL must be positive")

    destination = args.runs_dir / "restored"
    update = restore(destination, job_id=job, key=key)
    source = job
    origin_job = os.environ.get("CLINAMEN_RESUME_JOB")
    if update is None and origin_job and origin_job != job:
        source = origin_job
        update = restore(destination, job_id=origin_job, key=key)
    if update is None and origin_job and not os.environ.get("CLINAMEN_SEED_RUN"):
        raise RuntimeError("Requested previous job has no published checkpoint")
    seed = os.environ.get("CLINAMEN_SEED_RUN")
    if update is None and seed:
        shutil.copytree(seed, destination)
        update = load_checkpoint(destination / "checkpoints/latest.pt")["update"]
        source = "local snapshot"

    if update is None:
        print("[recovery] No published update. Starting the configured run.", flush=True)
        arguments = [args.config, args.name, "--runs-dir", str(args.runs_dir)]
    else:
        ck = load_checkpoint(destination / "checkpoints/latest.pt")
        total = args.total_updates if args.total_updates is not None else from_dict(ck["cfg"])["run"]["total_updates"]
        del ck
        print(f"[recovery] Restored u{update} from {source}. Target u{total}.", flush=True)
        # A seed packed before the first evaluation may contain no files in these directories.
        for folder in ("eval", "plots"):
            (destination / folder).mkdir(exist_ok=True)
        if update == total:
            print("[recovery] Final update already saved. Returning the completed snapshot.", flush=True)
            return 0
        arguments = ["--resume", str(destination)]

    if args.total_updates is not None:
        arguments += ["--total-updates", str(args.total_updates)]

    def publish_checkpoint(run_dir, current):
        publish(run_dir, current, job_id=job, key=key, ttl_minutes=ttl)

    return train_main([*arguments, "--no-pack"], on_checkpoint=publish_checkpoint)


if __name__ == "__main__":
    raise SystemExit(main())
