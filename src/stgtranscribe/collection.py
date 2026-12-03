"""Read and publish exactly the accepted target card, without source excerpts."""
from __future__ import annotations

import os
from pathlib import Path
import re
import stat
import tempfile
import tomllib

from . import config, eligibility, units


def regular(path: Path) -> bool:
    return path.is_file() and not path.is_symlink() and path.resolve() == path.absolute()


def read_card(path: Path, uid: str) -> dict[str, bytes]:
    if path.is_symlink() or path.resolve() != path.absolute() or not path.is_dir():
        raise ValueError(f"not a regular card directory: {path}")
    files = {}
    for item in path.iterdir():
        if ((item.name != "meta.toml" and item.suffix != ".ecl")
                or item.name.startswith(".") or not regular(item) or not item.stat().st_size):
            raise ValueError(f"unexpected card entry: {item}")
        files[item.name] = item.read_bytes()
    for name in ("main.ecl", "meta.toml"):
        if not files.get(name):
            raise ValueError(f"missing or empty {path / name}")
    meta = tomllib.loads(files["meta.toml"].decode("utf-8"))
    if units.source_of(uid) is None or meta.get("source") != units.source_of(uid) or path.name != uid:
        raise ValueError("card ID and metadata source do not match")
    if meta.get("enabled", True) is not True:
        raise ValueError("card is disabled")
    if meta.get("force_enemy_invulnerable_by_default", False) is not False:
        raise ValueError("candidate must allow live shot damage")
    if type(meta.get("verified", False)) is not bool:
        raise ValueError("verified must be boolean")
    return files


def write_files(path: Path, files: dict[str, bytes]) -> None:
    path.mkdir()
    for name, content in files.items():
        (path / name).write_bytes(content)


def with_verified(files: dict[str, bytes], value: bool) -> dict[str, bytes]:
    """Only alter the root verified flag; retain byte identity of everything else."""
    text = files["meta.toml"].decode("utf-8")
    meta = tomllib.loads(text)
    if "verified" in meta:
        # Generated cards use the ordinary scalar metadata form. Reject unusual
        # encodings rather than risk altering a nested key or a quoted string.
        text, n = re.subn(r"(?m)^verified[ \t]*=[ \t]*(?:true|false)[ \t]*(?:#[^\n]*)?\n?", "", text, count=1)
        if n != 1 or "verified" in tomllib.loads(text):
            raise ValueError("unsupported verified metadata syntax")
    return {**files, "meta.toml": f"verified = {str(value).lower()}\n".encode() + text.encode()}


def publish(uid: str, candidate: dict[str, bytes], *, promote: bool,
            cards_dir: Path | None = None) -> str:
    """Caller holds the runner's per-card lock; candidate is the validated snapshot."""
    root = config.CARDS_DIR if cards_dir is None else cards_dir
    eligibility.check_task(uid, root)
    source = units.source_of(uid)
    if source is None:
        raise ValueError("unsupported card ID")
    if root.resolve() != root.absolute():
        raise ValueError("symlinked card library")
    root.mkdir(parents=True, exist_ok=True)
    folder = root / source
    if folder.resolve() != folder.absolute():
        raise ValueError("symlinked source directory")
    folder.mkdir(exist_ok=True)
    dest = folder / uid
    desired = with_verified(candidate, False)
    if dest.exists() or dest.is_symlink():
        present = read_card(dest, uid)
        if with_verified(present, False) != desired:
            raise ValueError(f"existing card differs; refusing overwrite: {dest}")
        if not promote or tomllib.loads(present["meta.toml"].decode()).get("verified", False) is True:
            return "promoted" if promote else "collected"
        # Only the metadata membership flag changes on promotion.
        text = with_verified(present, True)["meta.toml"]
        with tempfile.NamedTemporaryFile(dir=dest, prefix=".meta-", delete=False) as f:
            temp = Path(f.name)
            try:
                f.write(text)
                f.flush()
                temp.chmod(stat.S_IMODE((dest / "meta.toml").stat().st_mode))
                os.replace(temp, dest / "meta.toml")
            finally:
                temp.unlink(missing_ok=True)
        return "promoted"
    if promote:
        raise ValueError("collect this validated card before promotion")
    # Staging on the same filesystem makes publication atomic. A nonempty
    # existing directory cannot be replaced by rename, even by another process.
    with tempfile.TemporaryDirectory(prefix=".collect-", dir=root.parent) as temporary:
        staged = Path(temporary) / uid
        write_files(staged, desired)
        if dest.exists() or dest.is_symlink():
            raise ValueError(f"destination appeared: {dest}")
        staged.rename(dest)
    return "collected"
