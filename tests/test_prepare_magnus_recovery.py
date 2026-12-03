import importlib.util
import os
from pathlib import Path
import shlex
import subprocess
import sys
import tarfile
import types

import pytest

SPEC = importlib.util.spec_from_file_location(
    "prepare_magnus_recovery", Path(__file__).resolve().parents[1] / "tools/prepare_magnus_recovery.py"
)
prep = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(prep)


def test_prepare_retry_keeps_key_and_seed(tmp_path, monkeypatch):
    root = tmp_path / "root"
    root.mkdir()
    source = root / "main.py"
    source.write_text("print(1)")
    monkeypatch.setattr(prep, "input_files", lambda root: [source])
    directory = tmp_path / "private"
    seed = tmp_path / "seed"
    (seed / "checkpoints").mkdir(parents=True)
    (seed / "checkpoints/latest.pt").write_bytes(b"checkpoint")
    (seed / ".env").write_text("unrelated credential")
    archive = prep.prepare(directory, seed, root=root)
    key = (directory / "recovery.key").read_bytes()
    source.write_text("print(2)")
    prep.prepare(directory, root=root)
    assert (directory / "recovery.key").read_bytes() == key
    assert directory.stat().st_mode & 0o777 == 0o700
    assert archive.stat().st_mode & 0o777 == 0o600
    assert (directory / "recovery.key").stat().st_mode & 0o777 == 0o600
    with tarfile.open(archive) as tf:
        assert set(tf.getnames()) == {"main.py", ".recovery.key", "runs/recovery-seed/checkpoints/latest.pt"}
        assert tf.extractfile(".recovery.key").read() == key
        assert tf.extractfile("main.py").read() == b"print(2)"
        assert tf.extractfile("runs/recovery-seed/checkpoints/latest.pt").read() == b"checkpoint"
    (directory / "recovery.key").unlink()
    with pytest.raises(ValueError, match="original recovery.key"):
        prep.prepare(directory, root=root)


def test_stage_generates_private_entry_without_emitting_ticket(tmp_path, monkeypatch, capsys):
    source = tmp_path / "code.py"
    source.write_text("pass")
    monkeypatch.setattr(prep, "input_files", lambda root: [source])
    directory = tmp_path / "private"
    archive = prep.prepare(directory, root=tmp_path)
    calls = []
    ticket = "sensitive mock ticket"

    def custody(path, **kwargs):
        calls.append((path, kwargs))
        print(ticket)  # SDK unexpectedly emits it
        return ticket

    monkeypatch.setitem(sys.modules, "magnus", types.SimpleNamespace(custody_file=custody))
    entry = prep.stage(directory, resume_job="abc123")
    assert calls == [(str(archive), {"expire_minutes": 1440, "max_downloads": None})]
    assert ticket not in capsys.readouterr().out
    assert entry.stat().st_mode & 0o777 == 0o600
    command = entry.read_text()
    script = shlex.split(command)[2]
    subprocess.run(["bash", "-n", "-c", script], check=True, capture_output=True)
    assert "mktemp -d ./clinamen-attempt." in script
    assert "CLINAMEN_RESUME_JOB=abc123" in script
    assert "CLINAMEN_RECOVERY_KEY_FILE" in script
    assert "CLINAMEN_SEED_RUN" not in script
    assert f"exec bash magnus/train.sh {prep.CONFIG} {prep.RUN_NAME}" in script

    def fail(*args, **kwargs):
        raise RuntimeError(ticket)

    monkeypatch.setitem(sys.modules, "magnus", types.SimpleNamespace(custody_file=fail))
    with pytest.raises(RuntimeError, match="upload failed") as exc:
        prep.stage(directory)
    assert ticket not in str(exc.value)


def test_entry_bootstraps_old_checkout_and_selects_seed(tmp_path, monkeypatch):
    root = tmp_path / "root"
    source = root / "magnus/train.sh"
    wheel = root / "magnus/wheels/new.whl"
    wheel.parent.mkdir(parents=True)
    wheel.write_bytes(b"new")
    source.write_text('''set -eu
[ -f magnus/wheels/new.whl ]
[ ! -e magnus/wheels/old.whl ]
[ -f "$CLINAMEN_RECOVERY_KEY_FILE" ]
[ -f "$CLINAMEN_SEED_RUN/checkpoints/latest.pt" ]
[ "$CLINAMEN_RESUME_JOB" = priorjob ]
printf '%s %s' "$1" "$2" > invocation.txt
''')
    seed = tmp_path / "seed"
    (seed / "checkpoints").mkdir(parents=True)
    (seed / "checkpoints/latest.pt").write_bytes(b"mock checkpoint")
    monkeypatch.setattr(prep, "input_files", lambda root: [source, wheel])
    archive = prep.prepare(tmp_path / "private", seed, root=root)

    # An empty, old checkout with only a stale wheel and a fake SDK, no cloud access.
    workspace = tmp_path / "checkout"
    old_wheel = workspace / "magnus/wheels/old.whl"
    old_wheel.parent.mkdir(parents=True)
    old_wheel.write_bytes(b"old")
    sdk = tmp_path / "sdk/magnus"
    sdk.mkdir(parents=True)
    (sdk / "__init__.py").write_text("")
    ticket = "mock download ticket"
    (sdk / "http_download.py").write_text(f'''
import shutil
def download_file(ticket, target_path):
    assert ticket == {ticket!r}
    shutil.copyfile({str(archive)!r}, target_path)
    print(ticket)
''')
    bin_dir = tmp_path / "bin"
    bin_dir.mkdir()
    wrapper = bin_dir / "python"
    wrapper.write_text(f'''#!/bin/bash
if [[ "$1" == -m && "$2" == pip ]]; then exit 0; fi
exec {shlex.quote(sys.executable)} "$@"
''')
    wrapper.chmod(0o700)
    env = dict(os.environ, PATH=f"{bin_dir}:{os.environ['PATH']}", PYTHONPATH=str(sdk.parent))
    command = prep.entry_command(ticket, resume_job="priorjob", has_seed=True)
    result = subprocess.run(shlex.split(command), cwd=workspace, env=env, check=True, capture_output=True)
    assert ticket.encode() not in result.stdout + result.stderr
    assert old_wheel.exists()
    workdir, = workspace.glob("clinamen-attempt.*")
    assert (workdir / "invocation.txt").read_text() == f"{prep.CONFIG} {prep.RUN_NAME}"
    assert (workdir / ".recovery.key").stat().st_mode & 0o777 == 0o600


def test_custom_offline_input_keeps_its_run_identity(tmp_path, monkeypatch):
    root = tmp_path / "root"
    root.mkdir()
    config = "configs/custom.toml"
    source = root / config
    source.parent.mkdir()
    source.write_text("[run]\ntotal_updates = 4000")
    monkeypatch.setattr(prep, "input_files", lambda root, config: [root / config])
    offline = tmp_path / "previous.tar.gz"
    wheel = tmp_path / "package.whl"
    wheel.write_bytes(b"wheel")
    with tarfile.open(offline, "w:gz") as tf:
        tf.add(wheel, arcname="wheelhouse/package.whl")
    directory = tmp_path / "custom"
    archive = prep.prepare(directory, root=root, config=config,
                           run_name="custom-tap4", offline_from=offline)
    prep.prepare(directory, root=root, config=config, run_name="custom-tap4")
    with tarfile.open(archive) as tf:
        assert tf.extractfile("wheelhouse/package.whl").read() == b"wheel"
        assert prep.read_manifest(tf) == dict(config=config, run_name="custom-tap4", offline=True)
    with pytest.raises(ValueError, match="different run"):
        prep.prepare(directory, root=root, config=config, run_name="custom-hold4")
    monkeypatch.setitem(sys.modules, "magnus", types.SimpleNamespace(custody_file=lambda *a, **k: "mock ticket"))
    script = shlex.split(prep.stage(directory).read_text())[2]
    assert 'export PIP_NO_INDEX=1 PIP_FIND_LINKS="$PWD/wheelhouse"' in script
    assert f"exec bash magnus/train.sh {config} custom-tap4" in script
    subprocess.run(["bash", "-n", "-c", script], check=True, capture_output=True)


@pytest.mark.parametrize("pool, expected", [("verified", {"accepted"}), ("full", {"accepted", "draft"})])
def test_prepare_packages_configured_pool(tmp_path, pool, expected):
    root = tmp_path / "root"
    config = root / "configs/example.toml"
    config.parent.mkdir(parents=True)
    config.write_text(f'[env]\ncard_pool = "{pool}"\ncards_dir = "cards"\n'
                      'eval_splits = "eval/splits.toml"\n')
    for name in ("bootstrap.sh", "train.sh", "lib.sh", "recover_train.py", "checkpoint_store.py",
                 "wheels/SHA256SUMS", "preflight.py"):
        path = root / "magnus" / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text("")
    (root / "eval").mkdir()
    (root / "eval/splits.toml").write_text("")
    for cid, verified, enabled in (("accepted", True, True), ("draft", False, True), ("paused", True, False)):
        card = root / "cards/th06" / cid
        card.mkdir(parents=True)
        (card / "main.ecl").write_text("")
        (card / "meta.toml").write_text(
            f'source = "th06"\nverified = {str(verified).lower()}\nenabled = {str(enabled).lower()}\n'
        )
    archive = prep.prepare(tmp_path / "private", root=root, config="configs/example.toml")
    with tarfile.open(archive) as tf:
        packed = [m for m in tf if m.name.startswith("cards/")]
        assert all(m.isfile() for m in packed)
        assert {m.name for m in packed} == {
            f"cards/th06/{cid}/{filename}" for cid in expected for filename in ("meta.toml", "main.ecl")
        }
