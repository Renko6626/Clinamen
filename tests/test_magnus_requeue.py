"""Exercise a hard-killed trainer and a fresh workspace with a disk-backed stand-in for Magnus."""
import json
import os
from pathlib import Path
import shutil
import signal
import subprocess
import sys

from cryptography.fernet import Fernet
import torch

from conftest import small_cfg
from stgtrain.checkpoint import load_checkpoint
from stgtrain.config import dump_toml

ROOT = Path(__file__).resolve().parents[1]


def test_hard_kill_requeue_and_local_copy(tmp_path):
    cloud = tmp_path / "fake-cloud"
    cloud.mkdir()
    logs = cloud / "logs"
    logs.touch()
    # The scheduler exposes the combined logs to each new attempt. The custody
    # server and input material live outside the directory destroyed below.
    (cloud / "magnus.py").write_text("""
from pathlib import Path
import shutil, uuid
ROOT = Path(__file__).parent
def get_job_logs(job_id, page=-1):
    return {"logs": (ROOT/'logs').read_text(), "page":0, "total_pages":1}
def custody_file(path, *, expire_minutes, max_downloads):
    assert max_downloads is None
    ticket = 'test-secret-' + uuid.uuid4().hex
    shutil.copyfile(path, ROOT/ticket)
    return ticket
def download_file(ticket, *, target_path, overwrite):
    shutil.copyfile(ROOT/ticket, target_path)
""")
    private = tmp_path / "private"
    private.mkdir()
    key = private / "recovery.key"
    key.write_bytes(Fernet.generate_key())
    cfg = small_cfg(run={"total_updates": 4, "ckpt_every": 2, "eval_every": 4},
                    curriculum={"enabled": True, "interval": 1}, eval={"max_frames": 32})
    # Same GRU class as the experiment, in a small CPU test.
    cfg["model"].update(name="set_attn_mq_gru", readout_queries=4)
    cfg["featurize"].update(name="danger_topk_v8", frame="static", k_lasers=8, k_enemies=24)
    dump_toml(cfg, private / "config.toml")
    env = dict(os.environ, MAGNUS_JOB_ID="same-job", CLINAMEN_RECOVERY_KEY_FILE=str(key),
               PYTHONPATH=os.pathsep.join((str(cloud), str(ROOT/"src"), os.environ.get("PYTHONPATH",""))))
    for var in ("CLINAMEN_RESUME_JOB", "CLINAMEN_SEED_RUN"):
        env.pop(var, None)
    cmd = [sys.executable, "-u", str(ROOT/"magnus/recover_train.py"), str(private/"config.toml"),
           "test", "--runs-dir", "run"]
    first = tmp_path/"first"
    first.mkdir()
    p = subprocess.Popen(cmd, cwd=first, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                         text=True, start_new_session=True)
    try:
        with logs.open("a") as sink:
            for line in p.stdout:
                sink.write(line)
                sink.flush()
                if line.startswith("[clinamen-checkpoint-v1] 2 "):
                    os.killpg(p.pid, signal.SIGKILL)
                    break
        assert p.wait(timeout=20) == -signal.SIGKILL, logs.read_text()[-900:]
    finally:
        if p.poll() is None:
            os.killpg(p.pid, signal.SIGKILL)
            p.wait()
    shutil.rmtree(first)
    receiver = [sys.executable, str(ROOT/"magnus/receive_checkpoints.py"), "same-job", "--directory", str(private)]
    subprocess.run(receiver, env=env, check=True, capture_output=True, timeout=60)
    latest = private/"received/same-job/latest/checkpoints/latest.pt"
    ck = load_checkpoint(latest)
    assert ck["update"] == 2
    assert ck["extra"]["curriculum"]["starts"]
    second = tmp_path/"second"
    second.mkdir()
    completed = subprocess.run(cmd, cwd=second, env=env, text=True, capture_output=True, timeout=90)
    assert completed.returncode == 0, completed.stderr
    assert "Restored u2" in completed.stdout and "Update range 3-4" in completed.stdout
    with logs.open("a") as sink:
        sink.write(completed.stdout)
    subprocess.run(receiver, env=env, check=True, capture_output=True, timeout=60)
    final = load_checkpoint(latest)
    assert final["update"] == 4 and final["env_steps"] == 2 * ck["env_steps"]
    for k, state in ck["state"]["optimizer"]["state"].items():
        assert torch.equal(final["state"]["optimizer"]["state"][k]["step"], 2 * state["step"])
    rows = [json.loads(s) for s in (latest.parents[1]/"metrics.jsonl").read_text().splitlines()]
    assert [r["update"] for r in rows if "ppo/pg_loss" in r] == [1,2,3,4]
    third = tmp_path/"third"
    third.mkdir()
    replay = subprocess.run(cmd, cwd=third, env=env, check=True, text=True, capture_output=True, timeout=60)
    assert "Final update already saved" in replay.stdout and "Update range" not in replay.stdout
