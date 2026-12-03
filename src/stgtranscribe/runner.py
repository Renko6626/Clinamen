"""File-based transcription: official CLI → validation → independent CLI review."""
from __future__ import annotations

import argparse
from collections import Counter
from concurrent.futures import ThreadPoolExecutor, as_completed
from dataclasses import asdict
import fcntl
import json
import os
from pathlib import Path
import re
import signal
import shutil
import sys
from threading import Event
import tomllib

from . import collection, config, eligibility, validate, worker
from .worker import write_json


def load_manifest(path: Path, ids: set[str] | None) -> tuple[dict, list[dict]]:
    data = json.loads(path.read_text(encoding="utf-8"))
    tasks, known, directories = [], set(), set()
    for row in data["tasks"]:
        uid = row["id"]
        if not isinstance(uid, str) or not re.fullmatch(r"[a-zA-Z0-9_-]+", uid) or uid in known:
            raise ValueError(f"invalid or duplicate task id: {uid}")
        known.add(uid)
        cwd = Path(os.path.abspath(path.parent / row["dir"]))
        if cwd in directories:
            raise ValueError(f"task directory used twice: {cwd}")
        directories.add(cwd)
        if ids is not None and uid not in ids:
            continue
        task = {"id": uid, "dir": cwd}
        for role in ("writer", "reviewer"):
            command = row.get(role, data.get(role))
            if command is not None and (not isinstance(command, list) or not command
                                        or not all(isinstance(v, str) and v for v in command)):
                raise ValueError(f"{uid}: {role} must be an argv array")
            task[role] = command
        tasks.append(task)
    if ids is not None and ids - known:
        raise ValueError(f"unknown ids: {sorted(ids - known)}")
    if not tasks:
        raise ValueError("no tasks selected")
    refs = {}
    for name, value in data.get("references", {}).items():
        relative = Path(name)
        if relative.is_absolute() or ".." in relative.parts or not relative.parts:
            raise ValueError(f"reference name must be relative: {name}")
        source = path.parent / value
        if source.is_symlink():
            raise ValueError(f"symlinked reference: {value}")
        source = source.resolve()
        if source.suffix not in (".md", ".txt", ".ecl", ".toml", ".json") or not collection.regular(source):
            raise ValueError(f"reference must be an explicit ordinary text file: {value}")
        refs[name] = source
    return refs, tasks


def prompt_for(task: dict, role: str, refs: dict[str, Path]) -> str:
    contract = config.TRANSCRIBE_DIR / "contracts" / ("transcribe.md" if role == "writer" else "review.md")
    cwd, uid = task["dir"], task["id"]
    paths = [f"任务ID：{uid}", f"任务目录：{cwd}", f"任务说明（读一次）：{cwd / 'task.md'}",
             f"原文：{cwd / 'source.txt'}", f"目标卡：{cwd / 'card' / uid}",
             f"作者报告：{cwd / 'report.md'}", f"harness：{config.harness_bin()}",
             "参考文件（只读；按任务所列章节查阅）："]
    paths += [f"{name}：{path}" for name, path in refs.items()]
    if role == "reviewer":
        paths += [f"审核结果：{cwd / 'review/verdict.json'}", f"本次机器报告：{cwd / 'validate.json'}"]
    else:
        paths += [f"上轮反馈：{p}" for p in (cwd / "validate.json", cwd / "review/verdict.json") if p.is_file()]
    return contract.read_text(encoding="utf-8") + "\n\n" + "\n".join(paths) + "\n"


def review_passed(value: dict, ranks: list[int]) -> bool:
    if not isinstance(value, dict) or value.get("verdict") != "pass":
        return False
    findings, anchors = value.get("findings"), value.get("volleys")
    if not isinstance(findings, list) or any(not isinstance(f, dict) or f.get("severity") != "minor" for f in findings):
        return False
    return (isinstance(anchors, list) and len(anchors) >= 1 and all(
        isinstance(a, dict) and type(a.get("rank")) is int and type(a.get("frame")) is int
        and ranks[0] <= a["rank"] <= ranks[1] and a["frame"] >= 0
        and all(isinstance(a.get(k), str) and a[k].strip() for k in ("expected", "observed", "command"))
        for a in anchors))


def review_blocked(value) -> bool:
    return isinstance(value, dict) and (value.get("verdict") == "fail" or (
        isinstance(value.get("findings"), list) and any(isinstance(f, dict)
            and f.get("severity") in ("critical", "major") for f in value["findings"])))


def read_json(path: Path, default=None):
    if path.exists():
        if not collection.regular(path):
            raise ValueError(f"non-regular result file: {path}")
        return json.loads(path.read_text(encoding="utf-8"))
    return default


def author_status(cwd: Path) -> str | None:
    report = cwd / "report.md"
    if not report.exists():
        return None
    if not collection.regular(report):
        raise ValueError(f"invalid author report: {report}")
    line = report.read_text(encoding="utf-8").splitlines()
    if line and line[0] in ("status: done", "status: blocked"):
        return line[0].split(": ")[1]
    raise ValueError("first line of report.md must be status: done or status: blocked")



def prepared_inputs(cwd: Path) -> dict[str, bytes]:
    files = {}
    for name in ("task.md", "source.txt", "shot_probe.json"):
        path = cwd / name
        if name == "shot_probe.json" and not (path.exists() or path.is_symlink()):
            continue
        if not collection.regular(path) or not path.stat().st_size:
            raise ValueError(f"missing or non-regular input: {path}")
        files[name] = path.read_bytes()
    return files


def same_inputs(expected: dict[str, bytes], path: Path) -> bool:
    try:
        return expected == prepared_inputs(path)
    except (OSError, ValueError):
        return False


def check_workdir(cwd: Path, uid: str) -> None:
    root = config.CARDS_DIR.resolve()
    resolved = cwd.resolve()
    if resolved.is_relative_to(root) or root.is_relative_to(resolved):
        raise ValueError("task directory must not be the card library or its ancestor")
    for path in (cwd, cwd / "card", cwd / "card" / uid, cwd / "checks", cwd / "logs", cwd / "review"):
        if path.resolve() != path.absolute() or path.is_symlink():
            raise ValueError(f"symlinked work directory: {path}")
        if path.exists() and not path.is_dir():
            raise ValueError(f"invalid work directory: {path}")


def preflight_task(task: dict, step: str, *, dry_run: bool) -> None:
    eligibility.check_task(task["id"])
    cwd = task["dir"]
    check_workdir(cwd, task["id"])
    prepared_inputs(cwd)
    if dry_run:
        old = read_json(cwd / "result.json", {})
        if step in ("check", "review", "collect", "promote") and author_status(cwd) != "done":
            raise ValueError("first line of report.md must be status: done")
        if step in ("all", "write") and (step == "write" or author_status(cwd) is None or
                old.get("stage") == "writer" and old.get("status") in ("failed", "running", "cancelled")):
            if not task["writer"] or not shutil.which(task["writer"][0]):
                raise ValueError("writer: missing executable argv")
        if step == "review" or (step == "all" and old.get("review_passed") is not True):
            if not task["reviewer"] or not shutil.which(task["reviewer"][0]):
                raise ValueError("reviewer: missing executable argv")


def engine_context() -> dict:
    import stg_rl
    harness = config.harness_bin()
    return {"stg_rl": stg_rl.build_info(), "harness": str(harness),
            "harness_mtime_ns": harness.stat().st_mtime_ns if harness.is_file() else None}


def reference_state(refs: dict[str, Path], checks: Path) -> dict:
    state = {}
    for path in refs.values():
        if not collection.regular(path):
            raise ValueError(f"reference is no longer regular: {path}")
        info = path.lstat()
        state[str(path)] = (info.st_mode, info.st_ino, info.st_mtime_ns, path.read_bytes())
    if checks.exists():
        for path in (checks, *checks.rglob("*")):
            info = path.lstat()
            state[str(path)] = (info.st_mode, info.st_ino, info.st_size, info.st_mtime_ns)
    return state


def source_acceptance(report: dict, prepared: dict[str, bytes]) -> bool:
    return ("shot_probe.json" in prepared
            and report.get("shot_probe", {}).get("qualified") is True)


def run_role(task: dict, role: str, refs: dict[str, Path], timeout: int, stop: Event) -> None:
    command = task[role]
    if not command or not shutil.which(command[0]):
        raise ValueError(f"{role}: missing executable argv")
    cwd = task["dir"]
    workdir = cwd if role == "writer" else cwd / "review"
    code = worker.run_worker(workdir, prompt_for(task, role, refs), command, cwd / "logs" / role, timeout, stop)
    if code:
        raise ValueError(f"{role} exited {code}")


def execute_locked(task: dict, refs: dict[str, Path], step: str, timeout: int, stop: Event) -> dict:
    cwd, uid = task["dir"], task["id"]
    result_path = cwd / "result.json"
    log = cwd / "logs"
    card = cwd / "card" / uid
    snapshot_dir = cwd / "validated"
    snapshot = snapshot_dir / uid
    outcome = {"id": uid, "status": "running", "step": step, "log": str(log),
               "stage": "input", "machine_passed": False, "review_passed": False}

    def save(status: str, stage: str, **values) -> None:
        outcome.update(status=status, stage=stage, **values)
        write_json(result_path, outcome)

    def invalidate() -> None:
        outcome.update(machine_passed=False, review_passed=False)
        save("running", outcome["stage"])
        if snapshot_dir.exists():
            shutil.rmtree(snapshot_dir)

    checked_workdir = False
    try:
        check_workdir(cwd, uid)
        checked_workdir = True
        old = read_json(result_path, {})
        if "writer_passed" in old:
            outcome["writer_passed"] = old["writer_passed"]
        elif old.get("stage") == "writer" and old.get("status") in ("failed", "running", "cancelled"):
            outcome["writer_passed"] = False
        eligibility.check_task(uid)
        prepared = prepared_inputs(cwd)
        if step != "write" and old.get("status") == "blocked":
            save("blocked", old.get("stage", "writer"), error="explicit --step write required")
            return outcome
        failed_writer = (old.get("writer_passed") is False or old.get("stage") == "writer"
                         and old.get("status") in ("running", "failed", "cancelled"))
        retry_writer = step == "all" and failed_writer
        if failed_writer and step not in ("all", "write"):
            save("failed", "writer", writer_passed=False, error="author session failed; rerun write")
            return outcome
        author = None
        if step != "write":
            try:
                author = author_status(cwd)
            except ValueError:
                if not retry_writer:
                    raise
        if step != "write" and author == "blocked":
            save("blocked", old.get("stage", "writer"), error="explicit --step write required")
            return outcome
        # Only explicit write restarts a completed author. Other stages never
        # silently regenerate an accepted working draft.
        if step == "write" or (step == "all" and (author is None or retry_writer)):
            save("running", "writer", writer_passed=False)
            invalidate()
            (cwd / "report.md").unlink(missing_ok=True)
            card.mkdir(parents=True, exist_ok=True)
            writer_error = None
            try:
                run_role(task, "writer", refs, timeout, stop)
            except Exception as exc:
                writer_error = exc
            try:
                prepared_unchanged = prepared == prepared_inputs(cwd)
            except (OSError, ValueError):
                prepared_unchanged = False
            if not prepared_unchanged:
                save("blocked", "writer", error="writer changed prepared inputs; restore/fix them before explicit --step write")
                return outcome
            author = author_status(cwd)
            if author == "blocked":
                save("blocked", "writer", error="author reported blocked")
                return outcome
            if writer_error:
                raise writer_error
            if author != "done":
                raise ValueError("author did not report status: done")
            collection.read_card(card, uid)
            if tomllib.loads((card / "meta.toml").read_text()).get("verified", False):
                raise ValueError("author must not mark card verified")
            save("written", "writer", writer_passed=True)
            worker.finish_log(log / "writer")
            old = {}
        elif author != "done":
            raise ValueError("first line of report.md must be status: done")
        else:
            outcome["writer_passed"] = True
        if step == "write":
            return outcome
        if stop.is_set():
            raise ValueError("interrupted")

        candidate = collection.read_card(card, uid)
        if any(content.strip() == prepared["source.txt"].strip()
               for name, content in candidate.items() if name.endswith(".ecl")):
            raise ValueError("work card contains the original source excerpt")
        meta = tomllib.loads(candidate["meta.toml"].decode())
        if meta.get("verified", False):
            raise ValueError("candidate must not mark itself verified")
        # Only the single retained accepted content may be reused. Result flags
        # are not evidence by themselves.
        machine_report = read_json(cwd / "validate.json", {})
        context = engine_context()
        current = (old.get("machine_passed") is True and snapshot.is_dir()
                   and candidate == collection.read_card(snapshot, uid)
                   and same_inputs(prepared, snapshot_dir)
                   and machine_report.get("ok") is True
                   and machine_report.get("engine_context") == context)
        if current:
            outcome["machine_passed"] = True
            outcome["review_passed"] = old.get("review_passed") is True and review_passed(
                read_json(cwd / "review/verdict.json"), meta["ranks"])
        if step in ("collect", "promote"):
            if not current or (step == "promote" and not outcome["review_passed"]):
                raise ValueError("current content has not passed the required acceptance; run check/review")
            if not source_acceptance(machine_report, prepared):
                raise ValueError("collect/promote require passing source-based shot_probe kind and assertions")
            status = collection.publish(uid, candidate, promote=step == "promote")
            save(status, step)
            return outcome
        if not current or step == "check":
            retain_review = current and outcome["review_passed"]
            save("running", "check")
            invalidate()
            kwargs = {"shot_probe": json.loads(prepared["shot_probe.json"])} if "shot_probe.json" in prepared else {}
            report = validate.validate(card, **kwargs)
            write_json(cwd / "validate.json", {**asdict(report), "ok": report.ok, "engine_context": context})
            if not report.ok:
                raise ValueError("machine validation failed; see validate.json")
            if candidate != collection.read_card(card, uid) or not same_inputs(prepared, cwd):
                raise ValueError("candidate changed during validation; revalidate")
            collection.write_files(snapshot_dir, prepared)
            collection.write_files(snapshot, candidate)
            save("reviewed" if retain_review else "validated", "check", machine_passed=True, review_passed=retain_review)
        else:
            save("reviewed" if outcome["review_passed"] else "validated", "check")
        if step == "check" or (step != "review" and outcome["review_passed"]):
            return outcome
        if stop.is_set():
            raise ValueError("interrupted")
        save("running", "reviewer", review_passed=False)
        protected = reference_state(refs, cwd / "checks")
        author_report = (cwd / "report.md").read_bytes()
        machine_report_bytes = (cwd / "validate.json").read_bytes()
        review = cwd / "review"
        if review.exists():
            if review.is_symlink() or not review.is_dir():
                raise ValueError("invalid review directory")
            shutil.rmtree(review)
        review.mkdir()
        review_error = None
        try:
            run_role(task, "reviewer", refs, timeout, stop)
        except Exception as exc:
            review_error = exc
        # The reviewer may exit unsuccessfully after touching the candidate.
        # In either case the previous acceptance must no longer be reusable.
        try:
            unchanged = (candidate == collection.read_card(card, uid)
                         and author_report == (cwd / "report.md").read_bytes()
                         and machine_report_bytes == (cwd / "validate.json").read_bytes()
                         and same_inputs(prepared, cwd)
                         and same_inputs(prepared, snapshot_dir)
                         and candidate == collection.read_card(snapshot, uid)
                         and protected == reference_state(refs, cwd / "checks"))
        except (OSError, ValueError):
            unchanged = False
        if not unchanged:
            invalidate()
            raise ValueError("reviewer changed protected files; revalidate and review")
        verdict = read_json(review / "verdict.json")
        if review_blocked(verdict):
            save("blocked", "reviewer", error="review rejected candidate; explicit --step write required")
            return outcome
        if review_error:
            raise review_error
        if not review_passed(verdict, meta["ranks"]):
            raise ValueError("review failed or incomplete; see review/verdict.json")
        save("reviewed", "reviewer", review_passed=True)
        worker.finish_log(log / "reviewer")
    except Exception as exc:
        outcome.update(status="cancelled" if stop.is_set() else "failed",
                       error=f"{type(exc).__name__}: {exc}")
        # A broken directory or permission error is one card's failure, not a
        # reason to cancel the other futures.
        try:
            if checked_workdir and cwd.is_dir():
                write_json(result_path, outcome)
        except OSError:
            pass
    return outcome


def execute(task: dict, refs: dict[str, Path], step: str, timeout: int, stop: Event) -> dict:
    uid = task["id"]
    if stop.is_set():
        return {"id": uid, "status": "cancelled", "step": step}
    print(f"START {uid} {step}", flush=True)
    try:
        lock_dir = config.WORK_DIR / "locks"
        lock_dir.mkdir(parents=True, exist_ok=True)
        lock_id = re.sub(r"(?<=[wb])0+(?=\d+$)", "", uid)
        with (lock_dir / (lock_id + ".lock")).open("a") as lock:
            try:
                fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except BlockingIOError:
                raise ValueError("card is already running") from None
            outcome = execute_locked(task, refs, step, timeout, stop)
    except Exception as exc:
        outcome = {"id": uid, "status": "failed", "step": step, "error": f"{type(exc).__name__}: {exc}"}
    return outcome


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("manifest", type=Path)
    parser.add_argument("--ids", help="comma-separated task ids")
    parser.add_argument("--jobs", type=int, default=2)
    parser.add_argument("--timeout", type=int, default=3600)
    parser.add_argument("--step", choices=("all", "write", "check", "review", "collect", "promote"), default="all")
    parser.add_argument("--engine-dir", type=Path)
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args(argv)
    if args.jobs < 1 or args.timeout < 1:
        parser.error("jobs and timeout must be positive")
    if args.step in ("collect", "promote") and not args.ids:
        parser.error("collect/promote require explicit --ids")
    if args.engine_dir:
        os.environ["STG_ENGINE_DIR"] = str(args.engine_dir.resolve())
    try:
        refs, tasks = load_manifest(args.manifest.resolve(), set(args.ids.split(",")) if args.ids else None)
    except (OSError, ValueError, KeyError, TypeError) as exc:
        parser.error(str(exc))
    ready, rejected = [], []
    for task in tasks:
        try:
            preflight_task(task, args.step, dry_run=args.dry_run)
            ready.append(task)
        except (OSError, ValueError, TypeError, RuntimeError) as exc:
            outcome = {"id": task["id"], "status": "failed", "step": args.step,
                       "error": f"{type(exc).__name__}: {exc}"}
            rejected.append(outcome)
            print(f"REJECT {task['id']}: {outcome['error']}", flush=True)
    if args.dry_run:
        for task in ready:
            print(json.dumps({**task, "dir": str(task["dir"]), "step": args.step}, ensure_ascii=False))
        return int(bool(rejected))
    stop = Event()
    handlers = {sig: signal.signal(sig, lambda *_: stop.set()) for sig in (signal.SIGINT, signal.SIGTERM)}
    try:
        with ThreadPoolExecutor(max_workers=args.jobs) as pool:
            pending = [pool.submit(execute, task, refs, args.step, args.timeout, stop) for task in ready]
            results = list(rejected)
            for future in as_completed(pending):
                result = future.result()
                results.append(result)
                print(f"END {len(results)}/{len(tasks)} {result['id']} {result['status']} "
                      f"{result.get('error', '')}", flush=True)
    finally:
        for sig, handler in handlers.items():
            signal.signal(sig, handler)
    counts = Counter(r["status"] for r in results)
    stages = [("written", "writer_passed"), ("validated", "machine_passed"), ("reviewed", "review_passed")]
    print("Stages: " + " · ".join(f"{label} {sum(r.get(flag) is True for r in results)}"
                                  for label, flag in stages), flush=True)
    print("Results: " + " · ".join(f"{status} {count}" for status, count in sorted(counts.items())), flush=True)
    return 130 if stop.is_set() else int(any(r["status"] in ("failed", "blocked") for r in results))


if __name__ == "__main__":
    sys.exit(main())
