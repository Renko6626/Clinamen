"""Pack the fixed killable Hard GRU run; only `stage` contacts Magnus.

Prepare with the project's Python environment, then stage with a Python that
has magnus-sdk==0.8.2 installed. Keep the private output directory for retries.
"""
from __future__ import annotations

import argparse
import base64
import contextlib
import fcntl
import json
import io
import logging
import os
from pathlib import Path
import re
import secrets
import shlex
import sys
import tarfile
import tempfile

ROOT = Path(__file__).resolve().parents[1]
CONFIG = "configs/exp-killable-hard-gru128.toml"
RUN_NAME = "killable-hard-gru128-u4000"
DEFAULT_DIRECTORY = ROOT / "runs/magnus-recovery"
SEED_PATH = "runs/recovery-seed"
INPUT_MANIFEST = ".recovery-input.json"
SEED_FILES = ("config.toml", "env.json", "metrics.jsonl", "perf.jsonl", "curriculum.jsonl")
SEED_DIRS = ("checkpoints", "eval", "plots", "tb")


def private_directory(path: Path) -> Path:
    path.mkdir(mode=0o700, parents=True, exist_ok=True)
    if path.is_symlink() or not path.is_dir() or path.stat().st_uid != os.getuid():
        raise ValueError("Output must be a private directory owned by this user")
    path.chmod(0o700)
    return path.resolve()


def private_write(path: Path, data: bytes) -> None:
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as f:
        temp = Path(f.name)
        try:
            f.write(data)
            f.flush()
            os.replace(temp, path)
        finally:
            temp.unlink(missing_ok=True)


def recovery_key(directory: Path) -> Path:
    key = directory / "recovery.key"
    if key.is_symlink():
        raise ValueError("Recovery key must not be a symlink")
    if not key.exists():
        private_write(key, base64.urlsafe_b64encode(secrets.token_bytes(32)))
    key.chmod(0o600)
    if not key.is_file() or not re.fullmatch(rb"[A-Za-z0-9_-]{43}=", key.read_bytes()):
        raise ValueError("Invalid recovery key")
    return key


def add_file(tf: tarfile.TarFile, path: Path, name: str, *, private: bool = False) -> None:
    if not path.is_file() or path.is_symlink():
        raise ValueError(f"Missing or non-regular input: {name}")
    info = tf.gettarinfo(str(path), arcname=name)
    if not info.isfile():
        raise ValueError(f"Expected regular file: {name}")
    info.uid = info.gid = 0
    info.uname = info.gname = ""
    info.mode = 0o600 if private else 0o644
    with path.open("rb") as f:
        tf.addfile(info, f)


def input_files(root: Path, config: str = CONFIG) -> list[Path]:
    # Use the same discovery/filtering logic as training, not a separate card list.
    sys.path.insert(0, str(root / "src"))
    from stgtrain.cards import configured_cards
    from stgtrain.config import load_config

    cfg = load_config(root / config)
    env = cfg["env"]
    paths = [root / config, *(root / "src/stgtrain").rglob("*.py")]
    paths.extend(root / "magnus" / name for name in (
        "bootstrap.sh", "train.sh", "lib.sh", "recover_train.py", "checkpoint_store.py",
        "wheels/SHA256SUMS", "preflight.py",
    ))
    paths.extend((root / "magnus/wheels").glob("*.whl"))
    paths.extend(root / env[field] for field in ("shot_profile", "eval_splits") if env[field])
    card_roots = env["cards_dir"]
    if isinstance(card_roots, list):
        card_roots = [str(root / path) for path in card_roots]
    else:
        card_roots = str(root / card_roots)
    resolved_env = dict(env, cards_dir=card_roots)
    cards = configured_cards(resolved_env)
    if not cards:
        raise ValueError("Configured card pool is empty")
    for card in cards.values():
        paths.extend(card.path.glob("*.ecl"))
        paths.append(card.path / "meta.toml")
    for path in paths:
        if not path.is_relative_to(root) or path.resolve() != path:
            raise ValueError("Inputs must be regular files inside this repository")
        if not path.is_file():
            raise ValueError(f"Missing input: {path.relative_to(root)}")
    return sorted(set(paths))


def add_seed(tf: tarfile.TarFile, seed: Path) -> None:
    if not (seed / "checkpoints/latest.pt").is_file():
        raise ValueError("Seed run lacks checkpoints/latest.pt")
    for name in SEED_FILES:
        item = seed / name
        if item.exists():
            add_file(tf, item, f"{SEED_PATH}/{name}")
    for name in SEED_DIRS:
        folder = seed / name
        if folder.is_symlink():
            raise ValueError("Seed run contains symlink")
        for item in sorted(folder.rglob("*")):
            if item.is_symlink():
                raise ValueError("Seed run contains symlink")
            if not item.is_dir():
                add_file(tf, item, f"{SEED_PATH}/{item.relative_to(seed)}")


def preserve_seed(tf: tarfile.TarFile, old: Path) -> None:
    """Regenerating code does not silently discard an explicitly supplied seed."""
    with tarfile.open(old, "r:gz") as previous:
        for member in previous:
            if member.name.startswith(SEED_PATH + "/"):
                relative = Path(member.name).relative_to(SEED_PATH)
                if (not member.isfile() or ".." in relative.parts
                        or (relative.parts[0] not in SEED_DIRS and str(relative) not in SEED_FILES)):
                    raise ValueError("Invalid old seed archive member")
                with previous.extractfile(member) as f:
                    tf.addfile(member, f)


def input_manifest(config: str, run_name: str, offline: bool) -> dict:
    path = Path(config)
    if path.is_absolute() or ".." in path.parts or not path.suffix == ".toml" or str(path) != config:
        raise ValueError("Config must be a repository-relative TOML path")
    if not re.fullmatch(r"[A-Za-z0-9_-]+", run_name):
        raise ValueError("Invalid run name")
    return {"config": config, "run_name": run_name, "offline": offline}


def read_manifest(tf: tarfile.TarFile) -> dict:
    if INPUT_MANIFEST not in tf.getnames():
        return input_manifest(CONFIG, RUN_NAME, False)
    with tf.extractfile(INPUT_MANIFEST) as f:
        data = json.load(f)
    return input_manifest(**data)


def add_offline_wheels(tf: tarfile.TarFile, source: Path) -> None:
    with tarfile.open(source, "r:gz") as previous:
        wheels = [m for m in previous if m.name.startswith("wheelhouse/")]
        if not wheels or any(not m.isfile() or Path(m.name).parent != Path("wheelhouse")
                             or not m.name.endswith(".whl") for m in wheels):
            raise ValueError("Offline source must contain regular wheelhouse/*.whl files")
        for m in wheels:
            with previous.extractfile(m) as f:
                tf.addfile(m, f)


def prepare(directory: Path, seed: Path | None = None, *, root: Path = ROOT,
            config: str = CONFIG, run_name: str = RUN_NAME,
            offline_from: Path | None = None) -> Path:
    directory = private_directory(directory)
    # Validate paths before reading configuration or creating an archive.
    input_manifest(config, run_name, offline_from is not None)
    paths = input_files(root) if config == CONFIG else input_files(root, config)
    archive = directory / "input.tar.gz"
    if archive.is_symlink():
        raise ValueError("Input archive must not be a symlink")
    if archive.exists() and not (directory / "recovery.key").is_file():
        raise ValueError("Existing input archive requires its original recovery.key")
    key = recovery_key(directory)
    if archive.exists():
        with tarfile.open(archive, "r:gz") as previous:
            with previous.extractfile(".recovery.key") as packed:
                if packed.read() != key.read_bytes():
                    raise ValueError("Existing input archive and recovery key differ")
            existing = read_manifest(previous)
            if (existing["config"], existing["run_name"]) != (config, run_name):
                raise ValueError("Existing input archive is for a different run")
            if existing["offline"] and offline_from is None:
                offline_from = archive
    manifest = input_manifest(config, run_name, offline_from is not None)
    with tempfile.NamedTemporaryFile(dir=directory, delete=False) as f:
        temp = Path(f.name)
        try:
            with tarfile.open(fileobj=f, mode="w:gz") as tf:
                for path in paths:
                    add_file(tf, path, str(path.relative_to(root)))
                add_file(tf, key, ".recovery.key", private=True)
                if config != CONFIG or run_name != RUN_NAME or offline_from is not None:
                    data = json.dumps(manifest).encode()
                    info = tarfile.TarInfo(INPUT_MANIFEST)
                    info.size = len(data)
                    info.mode = 0o600
                    tf.addfile(info, io.BytesIO(data))
                if offline_from is not None:
                    add_offline_wheels(tf, offline_from)
                if seed is not None:
                    add_seed(tf, seed.resolve())
                elif archive.is_file():
                    preserve_seed(tf, archive)
            f.flush()
            os.replace(temp, archive)
        finally:
            temp.unlink(missing_ok=True)
    # The old entry points at an earlier upload; require an explicit re-stage.
    (directory / "entry-command").unlink(missing_ok=True)
    return archive


def entry_command(ticket: str, *, resume_job: str | None, has_seed: bool, ttl: int = 1440,
                  config: str = CONFIG, run_name: str = RUN_NAME, offline: bool = False) -> str:
    input_manifest(config, run_name, offline)
    download = f'''import contextlib, logging, os, sys
logging.disable(logging.CRITICAL)
try:
    with open(os.devnull, 'w') as quiet, contextlib.redirect_stdout(quiet), contextlib.redirect_stderr(quiet):
        from magnus.http_download import download_file
        download_file({ticket!r}, target_path=sys.argv[1])
except Exception:
    raise SystemExit('Recovery input download failed') from None
'''
    script = '''set -euo pipefail
umask 077
python -m pip install 'magnus-sdk==0.8.2'
archive=$(mktemp)
trap 'rm -f "$archive"' EXIT
python - "$archive" <<'CLINAMEN_DOWNLOAD_PY'
''' + download + '''CLINAMEN_DOWNLOAD_PY
# Unpack the whole input into a fresh directory on each attempt, including the exact wheel set.
workdir=$(mktemp -d ./clinamen-attempt.XXXXXXXX)
tar -xzf "$archive" -C "$workdir"
rm -f "$archive"
trap - EXIT
cd "$workdir"
chmod 600 .recovery.key
export PROBES=
export CLINAMEN_RECOVERY_KEY_FILE="$PWD/.recovery.key"
'''
    script += f"export CLINAMEN_CHECKPOINT_TTL_MINUTES={int(ttl)}\n"
    if resume_job:
        script += f"export CLINAMEN_RESUME_JOB={shlex.quote(resume_job)}\n"
    if has_seed:
        script += 'export CLINAMEN_SEED_RUN="$PWD/runs/recovery-seed"\n'
    if offline:
        script += 'export PIP_NO_INDEX=1 PIP_FIND_LINKS="$PWD/wheelhouse"\n'
    script += f"exec bash magnus/train.sh {shlex.quote(config)} {shlex.quote(run_name)}\n"
    return "bash -c " + shlex.quote(script) + "\n"


def stage(directory: Path, ttl: int = 1440, resume_job: str | None = None) -> Path:
    if ttl <= 0 or (resume_job and not re.fullmatch(r"[A-Za-z0-9_-]+", resume_job)):
        raise ValueError("Invalid TTL or resume job ID")
    directory = private_directory(directory)
    archive = directory / "input.tar.gz"
    if not archive.is_file() or archive.is_symlink():
        raise ValueError("Prepare input.tar.gz before staging")
    archive.chmod(0o600)
    with tarfile.open(archive, "r:gz") as tf:
        key = recovery_key(directory)
        with tf.extractfile(".recovery.key") as packed:
            if packed.read() != key.read_bytes():
                raise ValueError("Input archive and local recovery key differ")
        has_seed = f"{SEED_PATH}/checkpoints/latest.pt" in tf.getnames()
        manifest = read_manifest(tf)
    previous = logging.root.manager.disable
    logging.disable(logging.CRITICAL)
    try:
        with open(os.devnull, "w") as quiet, contextlib.redirect_stdout(quiet), contextlib.redirect_stderr(quiet):
            import magnus
            ticket = magnus.custody_file(str(archive), expire_minutes=ttl, max_downloads=None)
        if not isinstance(ticket, str) or not ticket.strip():
            raise ValueError("Missing ticket")
    except Exception:
        raise RuntimeError("Magnus input upload failed; check SDK installation and access") from None
    finally:
        logging.disable(previous)
    output = directory / "entry-command"
    private_write(output, entry_command(ticket, resume_job=resume_job, has_seed=has_seed, ttl=ttl, **manifest).encode())
    return output


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("command", choices=("prepare", "stage"), nargs="?", default="prepare")
    parser.add_argument("--directory", type=Path, default=DEFAULT_DIRECTORY)
    parser.add_argument("--config", default=CONFIG, help="Repository-relative TOML (prepare only)")
    parser.add_argument("--run-name", default=RUN_NAME, help="Training run name (prepare only)")
    parser.add_argument("--offline-from", type=Path, help="Reuse wheelhouse from an older input archive (prepare only)")
    parser.add_argument("--seed-run", type=Path, help="Optional local recovery seed (prepare only)")
    parser.add_argument("--ttl", type=int, default=1440, help="Input custody TTL in minutes (stage only)")
    parser.add_argument("--resume-job", help="Previous job to restore from (stage only)")
    args = parser.parse_args()
    try:
        directory = private_directory(args.directory)
        with (directory / ".prepare.lock").open("a") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            if args.command == "prepare":
                if args.resume_job or args.ttl != 1440:
                    parser.error("--resume-job and --ttl require stage")
                output = prepare(args.directory, args.seed_run, config=args.config, run_name=args.run_name,
                                 offline_from=args.offline_from)
            else:
                if args.seed_run or args.offline_from or args.config != CONFIG or args.run_name != RUN_NAME:
                    parser.error("--seed-run, --config, --run-name and --offline-from require prepare")
                output = stage(args.directory, args.ttl, args.resume_job)
    except (ValueError, RuntimeError, OSError, tarfile.TarError) as exc:
        parser.exit(1, f"{exc}\n")
    print(f"{args.command}: {output}")


if __name__ == "__main__":
    main()
