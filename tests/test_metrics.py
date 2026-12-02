import json
import math

import pytest

from stgtrain.metrics import MetricsLogger, read_jsonl, summarize_episodes, truncate_after


def test_logger_writes_jsonl_and_tensorboard(tmp_path):
    lg = MetricsLogger(tmp_path, tensorboard=True)
    lg.log(1, 128, {"ppo/pg_loss": 0.5, "ep/return": float("nan")})
    lg.log(2, 256, {"ppo/pg_loss": 0.25})
    lg.close()
    rows = read_jsonl(tmp_path / "metrics.jsonl")
    assert [r["update"] for r in rows] == [1, 2] and rows[1]["env_steps"] == 256
    assert rows[0]["ep/return"] is None and rows[0]["ppo/pg_loss"] == 0.5
    assert "wall" in rows[0]
    assert any((tmp_path / "tb").iterdir())


def test_summarize_episodes():
    recs = [{"env": 0, "done": 1, "return": 1.0, "frames": 100},
            {"env": 3, "done": 2, "return": 3.0, "frames": 300}]
    s = summarize_episodes(recs)
    assert s["ep/count"] == 2 and s["ep/done1"] == 0.5 and s["ep/done2"] == 0.5 and s["ep/done3"] == 0.0
    assert s["ep/return"] == pytest.approx(2.0) and s["ep/frames"] == pytest.approx(200.0)
    assert "ep/env" not in s
    assert summarize_episodes([]) == {}


def test_truncate_after(tmp_path):
    p = tmp_path / "m.jsonl"
    rows = [{"update": i, "env_steps": i} for i in range(1, 6)] + [{"wall": 0.0, "env_steps": 0}]
    p.write_text("\n".join(json.dumps(r) for r in rows) + "\n", encoding="utf-8")
    assert truncate_after(p, 3) == 2
    kept = read_jsonl(p)
    assert len(kept) == 4
    assert [r["update"] for r in kept if "update" in r] == [1, 2, 3]
    assert not (tmp_path / "m.jsonl.tmp").exists()
    assert truncate_after(tmp_path / "missing.jsonl", 3) == 0


def test_truncate_after_drops_half_written_last_line(tmp_path):
    p = tmp_path / "m.jsonl"
    lines = [json.dumps({"update": i, "env_steps": i}) for i in range(1, 4)]
    p.write_text("\n".join(lines) + '\n{"update": 4, "env_st', encoding="utf-8")
    assert truncate_after(p, 3) == 1
    kept = read_jsonl(p)
    assert [r["update"] for r in kept] == [1, 2, 3]


def test_summarize_episodes_pools_radius_split():
    recs = [{"env": 0, "done": 2, "dir_changes_in_r": 6, "secs_in_r": 1.0, "dir_changes_out_r": 1, "secs_out_r": 2.0},
            {"env": 1, "done": 2, "dir_changes_in_r": 0, "secs_in_r": 0.0, "dir_changes_out_r": 3, "secs_out_r": 2.0}]
    s = summarize_episodes(recs)
    assert s["ep/dir_changes_in_r_per_s"] == pytest.approx(6.0)
    assert s["ep/dir_changes_out_r_per_s"] == pytest.approx(1.0)


def test_window_diagnostics_pool_counts_in_training_and_grouped_eval():
    from types import SimpleNamespace
    from stgtrain.eval_report import completion_breakdown
    from stgtrain.metrics import WINDOW_COUNT_KEYS

    a = dict(zip(WINDOW_COUNT_KEYS, [1, 1, 1, 0, 0, 1, 0]), done=1, mv_segs=1, mv_le2=1, mv_le3=1)
    b = dict(zip(WINDOW_COUNT_KEYS, [9, 3, 1, 3, 2, 35, 12]), done=2, mv_segs=9, mv_le2=2, mv_le3=3)
    pooled = summarize_episodes([a, b])
    assert pooled['ep/decision_count'] == 10
    assert pooled['ep/tap_request_frac'] == 0.4
    assert pooled['ep/tap_phase0_same_dir_frac'] == 0.5
    assert pooled['ep/tap_phase1_same_dir_frac'] == pytest.approx(2 / 3)
    cards = {k: SimpleNamespace(meta={'source': 'th06', 'segment_kind': 'wave'}) for k in ['a', 'b']}
    rows = {'a': {'r2': {**a, 'episodes': 1, 'passed': 0}}, 'b': {'r2': {**b, 'episodes': 1, 'passed': 1}}}
    group = completion_breakdown(rows, cards, [])['by_source']['th06']['all']
    assert group['decision_count'] == 10 and group['tap_phase1_same_dir_frac'] == pytest.approx(2 / 3)
    assert group['window_override_frac'] == pytest.approx(1 / 3)
    assert group['mv_segs'] == 10 and group['seg_le2_frac'] == 0.3


def test_summarize_episodes_mixed_mode_frame_share_and_terms():
    recs = [
        {"env": 0, "done": 2, "mode": 0, "return": 12.0, "in_r_frac": 0.4, "edge_frac": 0.0,
         "dir_changes_per_s": 2.0, "key_presses_per_s": 2.5, "frames": 300,
         "term/follow_shaping": 0.5, "term/hold": 1.2},
        {"env": 1, "done": 1, "mode": 1, "return": -8.0, "in_r_frac": 0.8, "edge_frac": 0.1,
         "dir_changes_per_s": 1.5, "key_presses_per_s": 1.8, "frames": 100,
         "term/follow_shaping": 0.1, "term/hold": 0.8},
        {"env": 2, "done": 2, "mode": 2, "return": 10.0, "in_r_frac": 1.0, "edge_frac": 0.0,
         "dir_changes_per_s": 3.0, "key_presses_per_s": 3.5, "frames": 600,
         "term/follow_shaping": 0.0, "term/hold": 0.0},
    ]
    s = summarize_episodes(recs)
    assert s["ep/follow/frame_frac"] == pytest.approx(0.3)
    assert s["ep/anchor/frame_frac"] == pytest.approx(0.1)
    assert s["ep/free/frame_frac"] == pytest.approx(0.6)
    assert s["ep/follow/done2"] == 1.0 and s["ep/anchor/done2"] == 0.0 and s["ep/free/done2"] == 1.0
    assert s["ep/free/term/follow_shaping"] == 0.0 and s["ep/free/term/hold"] == 0.0
    assert s["ep/follow/term/hold"] == pytest.approx(1.2)

    # Single-mode batch in a mixed run still emits per-mode summary when mixed=True,
    # and missing optional keys in later rows do not raise KeyError.
    single_mode = [
        {"env": 0, "done": 2, "mode": 2, "frames": 200, "term/hold": 0.0},
        {"env": 1, "done": 1, "mode": 2, "frames": 300},
    ]
    sm = summarize_episodes(single_mode, mixed=True)
    assert sm["ep/free/count"] == 2.0 and sm["ep/free/frame_frac"] == pytest.approx(1.0)
    assert sm["ep/free/done2"] == 0.5 and "ep/free/term/hold" not in sm
    assert "ep/free/count" not in summarize_episodes(single_mode, mixed=False)
