"""Durable single-run snapshots through Magnus File Custody and Job logs.

Import this module from the scripts directory; the installed `magnus` package
is the SDK, not this repository's directory.
"""
from __future__ import annotations

import contextlib
import hashlib
import json
import logging
import os
from pathlib import Path, PurePosixPath
import re
import shutil
import tarfile
import tempfile

from cryptography.fernet import Fernet


MARKER = "[clinamen-checkpoint-v1]"
# Only trainer-owned artifacts. Input packages, custody keys and job credentials
# must stay outside this set; no parent directory is included in a snapshot.
_RUN_FILES = {"config.toml", "env.json", "metrics.jsonl", "perf.jsonl", "curriculum.jsonl"}
_RUN_DIRS = {"checkpoints", "eval", "plots", "tb"}


class CheckpointStoreError(RuntimeError):
    pass


def _sdk():
    import magnus
    return magnus


@contextlib.contextmanager
def _quiet_sdk(message: str):
    # HTTP client logs and SDK exception messages can contain custody URLs.
    previous = logging.root.manager.disable
    logging.disable(logging.CRITICAL)
    try:
        yield
    except Exception:
        raise CheckpointStoreError(message) from None
    finally:
        logging.disable(previous)


def _validate_latest(run_dir: Path, update: int) -> None:
    from stgtrain.checkpoint import load_checkpoint

    latest = run_dir / "checkpoints" / "latest.pt"
    if not latest.is_file() or latest.is_symlink():
        raise CheckpointStoreError("Checkpoint snapshot has no regular checkpoints/latest.pt")
    try:
        ck = load_checkpoint(latest)
        matches = type(ck["update"]) is int and ck["update"] == update
    except Exception:
        raise CheckpointStoreError("Cannot load checkpoint snapshot") from None
    if not matches:
        raise CheckpointStoreError("Checkpoint update does not match snapshot ticket")


def _digest(path: Path) -> str:
    with path.open("rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()


def _allowed(parts: tuple[str, ...], directory: bool) -> bool:
    if not parts:
        return False
    if parts[0] in _RUN_DIRS:
        return len(parts) > 1 or directory
    return len(parts) == 1 and not directory and parts[0] in _RUN_FILES


def _pack(run_dir: Path, archive: Path) -> None:
    def checked_info(info: tarfile.TarInfo) -> tarfile.TarInfo:
        if not (info.isdir() or info.isfile()):
            raise CheckpointStoreError("Run snapshot contains a link or special file")
        if not _allowed(PurePosixPath(info.name).parts, info.isdir()):
            raise CheckpointStoreError("Unexpected run snapshot member")
        return info

    with tarfile.open(archive, "w:gz") as tf:
        for name in sorted(_RUN_FILES | _RUN_DIRS):
            path = run_dir / name
            if path.exists() or path.is_symlink():
                tf.add(path, arcname=name, filter=checked_info)


def _extract(archive: Path, dest: Path) -> None:
    seen = set()
    try:
        with tarfile.open(archive, "r:gz") as tf:
            for info in tf:
                parts = PurePosixPath(info.name).parts
                if (not parts or ".." in parts or PurePosixPath(info.name).is_absolute()
                        or not (info.isdir() or info.isfile()) or not _allowed(parts, info.isdir())
                        or parts in seen):
                    raise CheckpointStoreError("Unsafe or duplicate member in checkpoint archive")
                seen.add(parts)
                target = dest.joinpath(*parts)
                if info.isdir():
                    target.mkdir(parents=True, exist_ok=True)
                else:
                    target.parent.mkdir(parents=True, exist_ok=True)
                    with tf.extractfile(info) as src, target.open("xb") as out:
                        shutil.copyfileobj(src, out)
    except CheckpointStoreError:
        raise
    except Exception:
        raise CheckpointStoreError("Cannot unpack checkpoint snapshot") from None


def publish(run_dir: Path, update: int, *, job_id: str, key: bytes, ttl_minutes: int) -> None:
    """Snapshot a quiescent run, upload it, then commit its encrypted ticket to stdout."""
    run_dir = Path(run_dir)
    if type(update) is not int or update < 0 or ttl_minutes <= 0 or not job_id:
        raise ValueError("Invalid checkpoint publication parameters")
    cipher = Fernet(key)
    _validate_latest(run_dir, update)

    with tempfile.TemporaryDirectory(prefix="clinamen-checkpoint-") as tmp:
        archive = Path(tmp) / "snapshot.tar.gz"
        _pack(run_dir, archive)
        digest = _digest(archive)
        with _quiet_sdk("Checkpoint custody upload failed"):
            secret = _sdk().custody_file(str(archive), expire_minutes=ttl_minutes, max_downloads=None)
        if not isinstance(secret, str) or not secret:
            raise CheckpointStoreError("Checkpoint custody returned no secret")
        ticket = cipher.encrypt(json.dumps({
            "job_id": job_id, "update": update, "secret": secret, "sha256": digest,
        }, separators=(",", ":")).encode()).decode("ascii")
        print(f"{MARKER} {update} {ticket}", flush=True)


def _logs(job_id: str) -> str:
    def fetch(page: int) -> tuple[int, int, str]:
        with _quiet_sdk("Cannot read checkpoint Job logs"):
            result = _sdk().get_job_logs(job_id, page=page)
        try:
            current, total, logs = result["page"], result["total_pages"], result["logs"]
            if total == 0 and current == -1 and logs == "":
                return 0, 0, ""
            if (type(current) is not int or type(total) is not int or total < 0 or
                    current < 0 or current >= max(total, 1) or not isinstance(logs, str)):
                raise ValueError
            return current, total, logs
        except Exception:
            raise CheckpointStoreError("Invalid checkpoint Job log page") from None

    last, total, logs = fetch(-1)
    if last != max(total - 1, 0):
        raise CheckpointStoreError("Latest Job log page is incomplete")
    pages = [logs]
    for page in range(last - 1, -1, -1):
        current, count, logs = fetch(page)
        if current != page or count < total:
            raise CheckpointStoreError("Job log pagination changed during checkpoint lookup")
        pages.append(logs)
    return "\n".join(reversed(pages))


def latest_ticket(*, job_id: str, key: bytes) -> tuple[int, str, str] | None:
    """Return (update, custody secret, archive digest) in memory; never log this tuple."""
    cipher = Fernet(key)
    for line in reversed(_logs(job_id).splitlines()):
        if MARKER not in line:
            continue
        try:
            _, _, content = line.partition(MARKER)
            update, token = content.split()
            update = int(update)
            ticket = json.loads(cipher.decrypt(token.encode("ascii")))
            if (ticket["job_id"] != job_id or type(ticket["update"]) is not int
                    or ticket["update"] != update or update < 0
                    or not isinstance(ticket["secret"], str) or not ticket["secret"]
                    or not re.fullmatch(r"[a-f0-9]{64}", ticket["sha256"])):
                raise ValueError
            return update, ticket["secret"], ticket["sha256"]
        except Exception:
            raise CheckpointStoreError("Latest checkpoint marker is malformed or cannot be authenticated") from None
    return None


def restore(destination: Path, *, job_id: str, key: bytes,
            ticket: tuple[int, str, str] | None = None) -> int | None:
    """Restore latest committed snapshot atomically into an absent/empty run directory.

    Return None only when the complete Job logs contain no checkpoint marker.
    Any unreadable marker or archive is an error, never a request to start over.
    """
    destination = Path(destination)
    if ticket is None:
        ticket = latest_ticket(job_id=job_id, key=key)
    if ticket is None:
        return None
    update, secret, digest = ticket
    if destination.is_symlink() or (
        destination.exists() and (not destination.is_dir() or any(destination.iterdir()))
    ):
        raise CheckpointStoreError("Checkpoint restore destination must be absent or empty")

    destination.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix=".clinamen-restore-", dir=destination.parent) as tmp:
        archive = Path(tmp) / "snapshot.tar.gz"
        with _quiet_sdk("Cannot download latest checkpoint snapshot"):
            _sdk().download_file(secret, target_path=str(archive), overwrite=False)
        if not archive.is_file() or _digest(archive) != digest:
            raise CheckpointStoreError("Checkpoint snapshot digest does not match ticket")
        staged = Path(tmp) / "run"
        staged.mkdir()
        _extract(archive, staged)
        _validate_latest(staged, update)
        # Same filesystem; rename either installs a complete directory or fails.
        os.replace(staged, destination)
    return update
