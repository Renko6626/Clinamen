"""Exercise orchestration with local executable workers; no model requests."""
import json
import shutil
import sys
import os
import signal
import subprocess
import time
from pathlib import Path

import pytest

from stgtranscribe import config, runner, worker


@pytest.fixture(autouse=True)
def isolated_locks(tmp_path, monkeypatch):
    monkeypatch.setattr(config, "WORK_DIR", tmp_path / "isolated-work")


def runner_command(*args):
    # Same CLI path with this test's isolated lock directory in child processes.
    setup = ("import sys; from pathlib import Path; from stgtranscribe import config, runner; "
             "config.WORK_DIR = Path(sys.argv.pop(1)); raise SystemExit(runner.main())")
    return [sys.executable, "-c", setup, str(config.WORK_DIR), *args]


def batch(tmp_path, sources=("th06",)):
    fake = tmp_path / "agent"
    fake.write_text(f'#!{sys.executable}\n' + '''
import json, pathlib, shutil, sys, time
p = pathlib.Path.cwd()
(p / 'received.txt').write_text(sys.stdin.read())
if p.name == 'review':
    task = p.parent
    mode = (task / 'mode').read_text() if (task / 'mode').exists() else ''
    if mode == 'no-review': sys.exit(0)
    if mode == 'review-timeout': time.sleep(10)
    if mode == 'review-edit':
        with (task / 'card' / task.name / 'main.ecl').open('a') as f: f.write('\\n// reviewer changed file')
    verdict = {'verdict': 'pass', 'findings': [], 'volleys': [
        {'frame': f, 'rank': 0, 'expected': '8 bullets from source line 3',
         'observed': '8 bullets', 'command': 'harness run card --at ' + str(f)}
        for f in (120,)]}
    if mode == 'no-anchors': verdict['volleys'] = []
    if mode == 'bad-anchor': verdict['volleys'][0]['observed'] = ''
    if mode == 'major': verdict['findings'] = [{'severity': 'major'}]
    (p / 'verdict.json').write_text(json.dumps(verdict))
else:
    mode = (p / 'mode').read_text() if (p / 'mode').exists() else ''
    if mode == 'fail': sys.exit(9)
    if mode == 'timeout': time.sleep(10)
    card = p / 'card' / p.name
    card.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(p / 'example.ecl', card / 'main.ecl')
    shutil.copyfile(p / 'example.toml', card / 'meta.toml')
    if mode == 'invalid': (card / 'main.ecl').write_text('invalid ecl')
    (p / 'report.md').write_text(
        'status: blocked\\nstatus: done' if mode in ('blocked', 'blocked-exit') else
        'heading\\nstatus: done' if mode == 'bad-report' else 'status: done\\nsource mapping explained')
    if mode in ('done-exit', 'blocked-exit'): sys.exit(9)
''')
    fake.chmod(0o755)
    tasks = []
    for source in sources:
        uid = f"{source}_s1_w01"
        task = tmp_path / uid
        task.mkdir()
        (task / "task.md").write_text("Test task; rank 0; use the supplied source.")
        (task / "source.txt").write_text("source excerpt\n")
        example = config.TH06_DIR / "examples/th06_s1_w01"
        shutil.copyfile(example / "main.ecl", task / "example.ecl")
        meta = (example / "meta.toml").read_text().replace('source = "th06"', f'source = "{source}"')
        meta = meta.replace("ranks = [0, 3]", "ranks = [0, 0]")
        (task / "example.toml").write_text(meta)
        tasks.append({"id": uid, "dir": uid})
    refs = tmp_path / "reference.md"
    refs.write_text("Actual reference contents")
    backend = [str(fake), "-"]
    manifest = tmp_path / "tasks.json"
    manifest.write_text(json.dumps({"writer": backend, "reviewer": backend,
                                    "references": {"reference.md": "reference.md"}, "tasks": tasks}))
    return manifest, [tmp_path / t["dir"] for t in tasks]


def result(task):
    return json.loads((task / "result.json").read_text())


@pytest.mark.skipif(not config.harness_bin().exists(), reason="requires release harness")
def test_two_sources_real_validation_and_one_gate_per_card(tmp_path, monkeypatch):
    manifest, tasks = batch(tmp_path, ("th06", "th18"))
    calls = []
    real = runner.validate.validate

    def count(card):
        calls.append(card)
        return real(card)

    monkeypatch.setattr(runner.validate, "validate", count)
    assert runner.main([str(manifest), "--jobs", "2"]) == 0
    assert len(calls) == 2
    for task in tasks:
        r = result(task)
        assert r["status"] == "reviewed"
        assert json.loads((task / "validate.json").read_text())["ok"]
        assert task.name in (task / "received.txt").read_text()
        assert str(tmp_path / "reference.md") in (task / "received.txt").read_text()
        assert not (task / "logs/writer/stdout.log").exists()
        assert (task / "logs/writer/result.json").exists()
        assert not (task / "logs/reviewer/stdout.log").exists()
        assert (task / "validated" / task.name / "main.ecl").exists()
    assert not (tmp_path / "logs").exists()


def test_failed_writer_cannot_consume_old_success(tmp_path):
    manifest, (task,) = batch(tmp_path)
    card = task / "card" / task.name
    card.mkdir(parents=True)
    (card / "main.ecl").write_text("old code")
    (task / "report.md").write_text("status: done\n")
    (task / "review").mkdir()
    (task / "review/verdict.json").write_text('{"verdict":"pass"}')
    (task / "mode").write_text("fail")
    assert runner.main([str(manifest), "--step", "write"]) == 1
    r = result(task)
    assert r["status"] == "failed" and "9" in r["error"]
    assert not (task / "validate.json").exists()
    assert (card / "main.ecl").read_text() == "old code"
    assert not (task / "report.md").exists()
    assert not r["machine_passed"] and not r["review_passed"]


@pytest.mark.skipif(not config.harness_bin().exists(), reason="requires release harness")
@pytest.mark.parametrize("mode", ["invalid", "major", "no-review", "no-anchors", "bad-anchor"])
def test_bad_card_or_review_never_passes(tmp_path, mode):
    manifest, (task,) = batch(tmp_path)
    (task / "mode").write_text(mode)
    assert runner.main([str(manifest)]) == 1
    assert result(task)["status"] == ("blocked" if mode == "major" else "failed")
    if mode == "invalid":
        assert not (task / "review/verdict.json").exists()
        assert runner.main([str(manifest), "--step", "write"]) == 0
        assert not json.loads((task / "validate.json").read_text())["ok"]


def test_write_only_parallel_failure_and_dry_run(tmp_path):
    manifest, tasks = batch(tmp_path, ("th06", "th18"))
    assert runner.main([str(manifest), "--dry-run"]) == 0
    assert not (tmp_path / "logs").exists()
    (tasks[0] / "mode").write_text("fail")
    assert runner.main([str(manifest), "--jobs", "2", "--step", "write"]) == 1
    assert [result(t)["status"] for t in tasks] == ["failed", "written"]


def test_worker_timeout_retains_logs(tmp_path):
    manifest, (task,) = batch(tmp_path)
    backend = json.loads(manifest.read_text())["writer"]
    (task / "mode").write_text("timeout")
    log = task / "timeout-log"
    assert worker.run_worker(task, "task", backend, log, 0.1) == 124
    assert (log / "prompt.txt").read_text() == "task"
    assert json.loads((log / "result.json").read_text())["returncode"] == 124


@pytest.mark.parametrize("sig", [signal.SIGINT, signal.SIGTERM])
def test_interrupt_stops_worker_and_does_not_start_queued_card(tmp_path, sig):
    manifest, tasks = batch(tmp_path, ("th06", "th18"))
    (tasks[0] / "mode").write_text("timeout")
    with (tmp_path / "runner.log").open("w") as log:
        process = subprocess.Popen(runner_command(str(manifest), "--jobs", "1", "--step", "write"), stdout=log, stderr=log)
        child_pid = None
        try:
            deadline = time.monotonic() + 10
            while time.monotonic() < deadline:
                invocations = list(tasks[0].glob("logs/writer/invocation.json"))
                if invocations:
                    child_pid = json.loads(invocations[0].read_text()).get("pid")
                    if child_pid:
                        break
                time.sleep(0.02)
            assert child_pid is not None
            contender_dir = tmp_path / "another-batch"
            contender_dir.mkdir()
            contender, (other_task,) = batch(contender_dir)
            duplicate = subprocess.run(runner_command(str(contender), "--step", "write"), capture_output=True, text=True, timeout=5)
            assert duplicate.returncode == 1 and "already running" in duplicate.stdout
            assert not (other_task / "received.txt").exists()
            process.send_signal(sig)
            assert process.wait(timeout=3) == 130
            with pytest.raises(ProcessLookupError):
                os.kill(child_pid, 0)
            assert not (tasks[1] / "received.txt").exists()
        finally:
            if process.poll() is None:
                process.kill()
                process.wait()
            if child_pid:
                try:
                    os.killpg(child_pid, signal.SIGKILL)
                except ProcessLookupError:
                    pass


@pytest.mark.parametrize("change", ["duplicate", "unknown-id", "same-dir"])
def test_manifest_selection_rejects_ambiguous_tasks(tmp_path, change):
    manifest, _ = batch(tmp_path, ("th06", "th18"))
    data = json.loads(manifest.read_text())
    args = [str(manifest), "--dry-run"]
    if change == "duplicate": data["tasks"][1]["id"] = data["tasks"][0]["id"]
    elif change == "same-dir": data["tasks"][1]["dir"] = data["tasks"][0]["dir"]
    else: args += ["--ids", "missing"]
    manifest.write_text(json.dumps(data))
    with pytest.raises(SystemExit) as exc:
        runner.main(args)
    assert exc.value.code == 2


@pytest.fixture
def gate(monkeypatch):
    """Focus on orchestration without repeating the existing engine acceptance tests."""
    calls = []

    def validate(card, *, shot_probe=None):
        calls.append((card, shot_probe))
        report = runner.validate.Report(card=str(card))
        if shot_probe:
            report.shot_probe = {"kind": shot_probe.get("kind"), "qualified": bool(shot_probe.get("kind") and shot_probe.get("assertions")), "assertions": [
                {**anchor, "ok": True} for anchor in shot_probe.get("assertions", [])]}
        return report

    monkeypatch.setattr(runner.validate, "validate", validate)
    return calls


def test_review_timeout_only_resumes_review(tmp_path, gate):
    manifest, (task,) = batch(tmp_path)
    (task / "mode").write_text("review-timeout")
    assert runner.main([str(manifest), "--timeout", "1"]) == 1
    assert result(task)["machine_passed"] and not result(task)["review_passed"]
    assert (task / "logs/reviewer/stdout.log").exists()
    author = (task / "logs/writer/result.json").stat().st_mtime_ns
    (task / "mode").unlink()
    assert runner.main([str(manifest)]) == 0
    assert result(task)["status"] == "reviewed"
    assert len(gate) == 1
    assert (task / "logs/writer/result.json").stat().st_mtime_ns == author


@pytest.mark.parametrize("mode", ["blocked", "blocked-exit", "major"])
def test_blocked_requires_explicit_rework(tmp_path, gate, mode):
    manifest, (task,) = batch(tmp_path)
    (task / "mode").write_text(mode)
    assert runner.main([str(manifest)]) == 1
    assert result(task)["status"] == "blocked"
    writer = (task / "logs/writer/result.json").stat().st_mtime_ns
    (task / "mode").unlink()
    assert runner.main([str(manifest)]) == 1
    assert runner.main([str(manifest), "--step", "review"]) == 1
    assert (task / "logs/writer/result.json").stat().st_mtime_ns == writer
    assert runner.main([str(manifest), "--step", "write"]) == 0
    assert runner.main([str(manifest)]) == 0
    assert result(task)["status"] == "reviewed"


def test_review_requires_author_status_first_line(tmp_path, gate):
    manifest, (task,) = batch(tmp_path)
    (task / "mode").write_text("bad-report")
    assert runner.main([str(manifest), "--step", "write"]) == 1
    assert runner.main([str(manifest), "--step", "review"]) == 1
    assert not gate
    assert not (task / "review").exists()


def test_check_preserves_review_but_edit_invalidates_it(tmp_path, gate):
    manifest, (task,) = batch(tmp_path)
    assert runner.main([str(manifest)]) == 0
    review = task / "review/verdict.json"
    mtime = review.stat().st_mtime_ns
    assert runner.main([str(manifest), "--step", "check"]) == 0
    assert result(task)["review_passed"] and len(gate) == 2
    with (task / "card" / task.name / "main.ecl").open("a") as f:
        f.write("\n// operator edit")
    assert runner.main([str(manifest), "--step", "check"]) == 0
    assert not result(task)["review_passed"] and len(gate) == 3
    assert review.stat().st_mtime_ns == mtime
    assert runner.main([str(manifest), "--step", "review"]) == 0
    assert result(task)["review_passed"] and len(gate) == 3


def test_review_candidate_edit_invalidates_gate(tmp_path, gate):
    manifest, (task,) = batch(tmp_path)
    (task / "mode").write_text("review-edit")
    assert runner.main([str(manifest)]) == 1
    assert not result(task)["machine_passed"]
    assert not result(task)["review_passed"]
    assert not (task / "validated").exists()
    (task / "mode").unlink()
    assert runner.main([str(manifest)]) == 0
    assert len(gate) == 2


def test_collect_and_promote_exact_accepted_version(tmp_path, gate, monkeypatch):
    manifest, (task,) = batch(tmp_path)
    cards = tmp_path / "library"
    monkeypatch.setattr(config, "CARDS_DIR", cards)
    anchor = {"mode": "live", "frame": 120, "metric": "shot_hits", "min": 1}
    (task / "shot_probe.json").write_text(json.dumps({"kind": "wave", "assertions": [anchor]}))
    args = [str(manifest), "--ids", task.name]
    assert runner.main(args + ["--step", "write"]) == 0
    assert runner.main(args + ["--step", "collect"]) == 1
    assert runner.main(args + ["--step", "check"]) == 0
    assert runner.main(args + ["--step", "collect"]) == 0
    dest = cards / "th06" / task.name
    assert (dest / "meta.toml").read_text().startswith("verified = false\n")
    assert runner.main(args + ["--step", "collect"]) == 0
    assert runner.main(args + ["--step", "promote"]) == 1
    assert runner.main(args + ["--step", "review"]) == 0
    # The task's source acceptance is bound to the card, not just result.json.
    probe = task / "shot_probe.json"
    raw = probe.read_bytes()
    probe.unlink()
    assert runner.main(args + ["--step", "promote"]) == 1
    probe.write_bytes(raw)
    assert runner.main(args + ["--step", "review"]) == 0
    assert runner.main(args + ["--step", "promote"]) == 0
    assert (dest / "meta.toml").read_text().startswith("verified = true\n")
    assert runner.main(args + ["--step", "promote"]) == 0

    # A later candidate with different content cannot replace the accepted card.
    before = (dest / "main.ecl").read_bytes()
    with (task / "card" / task.name / "main.ecl").open("a") as f:
        f.write("\n// different accepted candidate")
    assert runner.main(args + ["--step", "check"]) == 0
    assert runner.main(args + ["--step", "collect"]) == 1
    assert (dest / "main.ecl").read_bytes() == before


@pytest.mark.parametrize("entry", ["source.txt", "softlink.ecl", "empty.ecl", ".hidden"])
def test_reject_unpublishable_card_files(tmp_path, gate, entry):
    manifest, (task,) = batch(tmp_path)
    assert runner.main([str(manifest), "--step", "write"]) == 0
    path = task / "card" / task.name / entry
    if entry == "source.txt":
        path.write_text("source excerpt")
    elif entry == "softlink.ecl":
        path.symlink_to(task / "example.ecl")
    elif entry == "empty.ecl":
        path.touch()
    else:
        path.mkdir()
    assert runner.main([str(manifest), "--step", "check"]) == 1
    assert not gate


def test_reference_must_be_file(tmp_path):
    manifest, _ = batch(tmp_path)
    data = json.loads(manifest.read_text())
    data["references"] = {"folder": str(tmp_path)}
    manifest.write_text(json.dumps(data))
    with pytest.raises(SystemExit):
        runner.main([str(manifest), "--dry-run"])


def test_missing_task_does_not_stop_other_task(tmp_path, gate):
    manifest, tasks = batch(tmp_path, ("th06", "th18"))
    (tasks[0] / "source.txt").unlink()
    assert runner.main([str(manifest), "--jobs", "2"]) == 1
    assert not (tasks[0] / "received.txt").exists()
    assert result(tasks[1])["status"] == "reviewed"



def test_nonzero_writer_done_cannot_bypass_author_failure(tmp_path, gate):
    manifest, (task,) = batch(tmp_path)
    (task / "mode").write_text("done-exit")
    assert runner.main([str(manifest)]) == 1
    assert not result(task)["writer_passed"]
    for step in ("check", "review", "collect", "promote", "review"):
        assert runner.main([str(manifest), "--step", step, "--ids", task.name]) == 1
        assert result(task)["stage"] == "writer" and not result(task)["writer_passed"]
    assert not gate
    (task / "mode").unlink()
    assert runner.main([str(manifest)]) == 0
    assert result(task)["review_passed"]


def test_explicit_review_rechecks_same_candidate(tmp_path, gate):
    manifest, (task,) = batch(tmp_path)
    assert runner.main([str(manifest)]) == 0
    (task / "mode").write_text("no-review")
    assert runner.main([str(manifest), "--step", "review"]) == 1
    assert result(task)["machine_passed"] and not result(task)["review_passed"]
    assert len(gate) == 1
