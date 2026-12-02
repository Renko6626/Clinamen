import hashlib
import io
import json
from pathlib import Path
import shutil
import sys
import tarfile

from cryptography.fernet import Fernet
import pytest
import torch

from stgtrain.actions import ACTION_TABLE_VERSION
from stgtrain.checkpoint import FORMAT

# The Magnus SDK occupies the 'magnus' module name in production.
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "magnus"))
try:
    import checkpoint_store as store
finally:
    sys.path.pop(0)


class Custody:
    def __init__(self):
        self.files = {}
        self.pages = [""]
        self.read_pages = []

    def custody_file(self, path, *, expire_minutes, max_downloads):
        assert expire_minutes == 360
        assert max_downloads is None
        secret = f"test-private-secret-{len(self.files)}"
        self.files[secret] = Path(path).read_bytes()
        return secret

    def download_file(self, secret, *, target_path, overwrite):
        assert not overwrite
        Path(target_path).write_bytes(self.files[secret])

    def get_job_logs(self, job_id, page):
        assert job_id == "job-a"
        self.read_pages.append(page)
        page = len(self.pages) - 1 if page == -1 else page
        return {"page": page, "total_pages": len(self.pages), "logs": self.pages[page]}


@pytest.fixture
def custody(monkeypatch):
    sdk = Custody()
    monkeypatch.setattr(store, "_sdk", lambda: sdk)
    return sdk


def write_run(run, update):
    (run / "checkpoints").mkdir(parents=True, exist_ok=True)
    ck = {
        "format": FORMAT, "action_table_version": ACTION_TABLE_VERSION,
        "update": update, "cfg": {}, "state": {"tensor": torch.tensor([update])},
    }
    torch.save(ck, run / "checkpoints/latest.pt")
    torch.save(ck, run / f"checkpoints/u{update}.pt")
    (run / "eval").mkdir(exist_ok=True)
    (run / "eval" / f"{update}.json").write_text("{}")
    (run / "metrics.jsonl").write_text(f'{{"update": {update}}}\n')
    (run / "config.toml").write_text("name = 'smoke'\n")
    (run / "env.json").write_text("{}")


def test_restore_after_workspace_loss_and_multiple_log_pages(tmp_path, custody, capsys):
    key = Fernet.generate_key()
    run = tmp_path / "original"
    write_run(run, 10)
    store.publish(run, 10, job_id="job-a", key=key, ttl_minutes=360)
    first = capsys.readouterr().out
    write_run(run, 20)
    (run / "checkpoint-key").write_bytes(key)
    (tmp_path / "parent-secret").write_bytes(key)
    store.publish(run, 20, job_id="job-a", key=key, ttl_minutes=360)
    latest = capsys.readouterr().out
    assert latest.startswith(f"{store.MARKER} 20 ")
    assert latest.count("\n") == 1
    assert key.decode() not in first + latest
    assert all(secret not in first + latest for secret in custody.files)
    custody.pages = [first, latest, "work was killed before next checkpoint"]
    shutil.rmtree(run)
    restored = tmp_path / "new-job" / "run"
    assert store.restore(restored, job_id="job-a", key=key) == 20
    assert custody.read_pages == [-1, 1, 0]
    assert (restored / "checkpoints/u10.pt").exists()
    assert (restored / "checkpoints/u20.pt").exists()
    assert (restored / "eval/20.json").exists()
    assert (restored / "metrics.jsonl").read_text() == '{"update": 20}\n'
    assert not (restored / "checkpoint-key").exists()
    # A local receiver can independently retrieve the same archive again,
    # without re-reading logs if it already has the authenticated ticket.
    ticket = store.latest_ticket(job_id="job-a", key=key)
    assert ticket[0] == 20
    pages_read = custody.read_pages.copy()
    assert store.restore(tmp_path / "local", job_id="job-a", key=key, ticket=ticket) == 20
    assert custody.read_pages == pages_read


def test_no_marker_vs_invalid_marker(tmp_path, custody):
    destination = tmp_path / "restore"
    key = Fernet.generate_key()
    assert store.restore(destination, job_id="job-a", key=key) is None
    custody.pages = [f"{store.MARKER} 2 invalid"]
    with pytest.raises(store.CheckpointStoreError, match="authenticated"):
        store.restore(destination, job_id="job-a", key=key)
    assert not destination.exists()


def test_corrupt_latest_no_silent_fallback(tmp_path, custody, capsys):
    key = Fernet.generate_key()
    run = tmp_path / "run"
    for update in (10, 20):
        write_run(run, update)
        store.publish(run, update, job_id="job-a", key=key, ttl_minutes=360)
        custody.pages.append(capsys.readouterr().out)
    custody.files["test-private-secret-1"] += b"damaged"
    with pytest.raises(store.CheckpointStoreError, match="digest"):
        store.restore(tmp_path / "restore", job_id="job-a", key=key)
    assert not (tmp_path / "restore").exists()
    with pytest.raises(store.CheckpointStoreError, match="authenticated"):
        store.restore(tmp_path / "restore", job_id="job-a", key=Fernet.generate_key())


def test_missing_download_secret_not_in_error(tmp_path, custody, capsys):
    key = Fernet.generate_key()
    run = tmp_path / "run"
    write_run(run, 10)
    store.publish(run, 10, job_id="job-a", key=key, ttl_minutes=360)
    custody.pages = [capsys.readouterr().out]
    custody.files.clear()
    with pytest.raises(store.CheckpointStoreError, match="Cannot download") as exc:
        store.restore(tmp_path / "restore", job_id="job-a", key=key)
    assert "test-private-secret" not in str(exc.value)
    assert exc.value.__suppress_context__
    assert not (tmp_path / "restore").exists()


def test_restore_rejects_escaping_archive(tmp_path, custody):
    key = Fernet.generate_key()
    cipher = Fernet(key)
    # An authenticated but malformed snapshot must still fail safe on extraction.
    archive = io.BytesIO()
    with tarfile.open(fileobj=archive, mode="w:gz") as tf:
        member = tarfile.TarInfo("../escaped")
        member.size = 1
        tf.addfile(member, io.BytesIO(b"x"))
    data = archive.getvalue()
    custody.files["secret"] = data
    ticket = cipher.encrypt(json.dumps({
        "job_id": "job-a", "secret": "secret", "update": 10,
        "sha256": hashlib.sha256(data).hexdigest(),
    }).encode()).decode()
    custody.pages = [f"{store.MARKER} 10 {ticket}"]
    with pytest.raises(store.CheckpointStoreError, match="Unsafe"):
        store.restore(tmp_path / "restored", job_id="job-a", key=key)
    assert not (tmp_path / "escaped").exists()
    assert not (tmp_path / "restored").exists()


def test_publish_update_mismatch(tmp_path, custody):
    run = tmp_path / "run"
    write_run(run, 10)
    with pytest.raises(store.CheckpointStoreError, match="does not match"):
        store.publish(run, 20, job_id="job-a", key=Fernet.generate_key(), ttl_minutes=360)
    assert not custody.files


def test_missing_log_page_refuses_fresh_start(tmp_path, custody, monkeypatch):
    custody.pages = ["", "", ""]
    original = custody.get_job_logs

    def fail(job_id, page):
        if page == 0:
            raise RuntimeError("network error")
        return original(job_id, page)

    monkeypatch.setattr(custody, "get_job_logs", fail)
    with pytest.raises(store.CheckpointStoreError, match="Cannot read"):
        store.restore(tmp_path / "restore", job_id="job-a", key=Fernet.generate_key())
