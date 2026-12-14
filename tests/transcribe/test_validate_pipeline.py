"""验收器第 3 层 lint 负例、范例卡全层验收（需 release harness）、流水线状态机（假 worker）。"""
import json
import shutil
from pathlib import Path

import pytest

from stgtranscribe import config, pipeline, validate

EXAMPLES = config.TH06_DIR / "examples"
HAS_HARNESS = config.harness_bin().exists()


def make_card(tmp_path: Path, name="th06_s1_w01", **meta_over) -> Path:
    src = EXAMPLES / "th06_s1_w01"
    d = tmp_path / name
    shutil.copytree(src, d)
    if meta_over:
        text = (d / "meta.toml").read_text(encoding="utf-8")
        for k, v in meta_over.items():
            lines = [ln for ln in text.splitlines() if not ln.startswith(f"{k} ")]
            if v is not None:
                lines.append(f"{k} = {v}")
            text = "\n".join(lines) + "\n"
        (d / "meta.toml").write_text(text, encoding="utf-8")
    return d


def lint_errs(card):
    return validate.lint(card)[0]


def test_lint_example_clean(tmp_path):
    assert lint_errs(make_card(tmp_path)) == []


@pytest.mark.parametrize("over, needle", [
    ({"source": '"th19"'}, "source"),
    ({"ranks": "[0, 5]"}, "ranks"),
    ({"time_limit": "3500"}, "time_limit 3500"),
    ({"time_limit": "1300"}, "不一致"),
    ({"tags": '["weird"]'}, "未知标签"),
    ({"origin": None}, "缺 origin"),
    ({"laser_approx": '"no"'}, "laser_approx 应为 bool"),
])
def test_lint_meta_negatives(tmp_path, over, needle):
    assert any(needle in e for e in lint_errs(make_card(tmp_path, **over)))


@pytest.mark.parametrize("old, new, needle", [
    ("phase_begin(0, wave, TIME_LIMIT, 0);", "wave_now();", "phase_begin"),
    ("global(GVAR_RANK) == RANK_LUNATIC", "$rank == 3", "$rank"),
])
def test_lint_source_negatives(tmp_path, old, new, needle):
    d = make_card(tmp_path)
    p = d / "main.ecl"
    p.write_text(p.read_text(encoding="utf-8").replace(old, new), encoding="utf-8")
    assert any(needle in e for e in lint_errs(d))


def test_lint_dir_name(tmp_path):
    assert any("目录名" in e for e in lint_errs(make_card(tmp_path, name="orig_ring")))


@pytest.mark.parametrize("source", ["th14", "th15", "th16", "th17", "th18"])
@pytest.mark.parametrize("suffix", ["s1_w01", "s1_mb1", "s6_b12", "s7_b1"])
def test_lint_modern_ids(tmp_path, source, suffix):
    assert lint_errs(make_card(tmp_path, name=f"{source}_{suffix}", source=f'"{source}"')) == []


@pytest.mark.parametrize("stage, ranks, valid", [
    (1, "[0, 3]", True), (1, "[2, 3]", True), (6, "[0, 4]", False),
    (7, "[4, 4]", True), (8, "[4, 4]", True), (8, "[0, 3]", False),
])
def test_th07_story_and_bonus_ranks(tmp_path, stage, ranks, valid):
    card = make_card(tmp_path, name=f"th07_s{stage}_b1", source='"th07"', ranks=ranks)
    errors = lint_errs(card)
    if valid:
        assert not errors
    else:
        assert any("ranks" in e for e in errors)


@pytest.mark.parametrize("name, source", [
    ("th18_s1_w01", '"th06"'),
    ("th14_s1_w01", '"th15"'),
    ("th15_s1_w01", '"th16"'),
    ("th16_s1_w01", '"th18"'),
    ("th06_s1_w01", '"th18"'),
    ("th18_s1_w01", '"th19"'),
])
def test_lint_id_source_mismatch(tmp_path, name, source):
    assert any("source" in e for e in lint_errs(make_card(tmp_path, name=name, source=source)))


@pytest.mark.parametrize("name", ["th18_s0_w01", "th18_s8_w01", "th18_s1_x1", "th18_s1_w001", "th19_s1_b1"])
def test_lint_invalid_modern_id(tmp_path, name):
    assert any("目录名" in e for e in lint_errs(make_card(tmp_path, name=name, source='"th18"')))


@pytest.mark.parametrize("source, limit, valid", [
    ("th06", 3500, False), ("th07", 3500, True), ("th18", 3500, True),
    ("th14", 3500, True), ("th14", 65535, True), ("th14", 65536, False),
    ("th15", 3500, True), ("th15", 65535, True), ("th15", 65536, False),
    ("th16", 3500, True), ("th16", 65535, True), ("th16", 65536, False),
    ("th17", 65535, True), ("th17", 65536, False),
    ("th18", 65535, True), ("th18", 65536, False), ("th18", 0, False),
])
def test_time_limit_by_source(tmp_path, source, limit, valid):
    d = make_card(tmp_path, name=f"{source}_s1_w01", source=f'"{source}"', time_limit=str(limit))
    p = d / "main.ecl"
    p.write_text(p.read_text().replace("TIME_LIMIT: int = 1400", f"TIME_LIMIT: int = {limit}"))
    errors = lint_errs(d)
    if valid:
        assert errors == []
    else:
        assert any("time_limit" in e for e in errors)


def test_th06_batch_does_not_select_th18(work):
    pipeline.record("th06_s1_w01", "pending")
    pipeline.record("th18_s1_w01", "pending")
    assert pipeline._select(1, {"pending"}, None) == ["th06_s1_w01"]
    assert "th18_s1_w01" not in pipeline.status_table(None)


@pytest.mark.parametrize("source, pool_full, contract_viol, expected_ok", [
    ("th06", 0, 0, False), ("th18", 0, 0, True), ("th18", 1, 0, False),
    ("th18", 0, 1, False), ("th16", 0, 0, True), ("th16", 1, 0, False),
    ("th15", 0, 0, True), ("th15", 1, 0, False), ("th15", 0, 1, False),
])
def test_peak_policy_keeps_pool_exhaustion_error(tmp_path, monkeypatch, source, pool_full, contract_viol, expected_ok):
    monkeypatch.setattr(validate, "harness_run", lambda *args: {
        "exit": 0, "peak_bullets": 1100, "diag": {"pool_full": pool_full, "contract_viol": contract_viol, "task_faults": 0,
                 "hits_ovf": 0, "events_ovf": 0, "reqs_dropped": 0}, "seg_end": 1403,
    })
    report = validate.Report(card=str(tmp_path))
    validate.check_runs(report, tmp_path, {"source": source, "ranks": [0, 0], "time_limit": 1400})
    assert report.ok == expected_ok
    if pool_full:
        assert any("pool_full" in e for e in report.errors)
    elif contract_viol:
        assert any("contract_viol" in e for e in report.errors)
    elif not expected_ok:
        assert any("弹峰值" in e for e in report.errors)


@pytest.mark.skipif(not HAS_HARNESS, reason="没有 stg-engine release harness")
@pytest.mark.parametrize("source", ["th14", "th15", "th16", "th17", "th18"])
def test_modern_cli_all_layers_with_native_bullets(tmp_path, source):
    """自写合成卡验证新词表、旧预算之外的运行和 JSON；不冒充原作转写。"""
    d = make_card(tmp_path, name=f"{source}_s1_w01", source=f'"{source}"', ranks="[0, 0]", time_limit="3500")
    shutil.copyfile(config.engine_dir() / "godot/ecl/game/touhou-bullets.ecl", d / "touhou-bullets.ecl")
    (d / "main.ecl").write_text("""
const TIME_LIMIT: int = 3500;
async sub attack() {
    wait(120);
    for wave in 0..55 {
        for i in 0..20 {
            _ = fire(TH18_RICE, 0, (i - 50) as fx, 32fx, 0fx, 90deg, none, none);
        }
        wait(1);
    }
    loop { wait(1); }
}
async sub director() {
    set_invuln(65535);
    set_enemy_flag(ENEMY_NO_BODY, 1);
    phase_begin(0, attack, TIME_LIMIT, 0);
    wait_spell();
    loop { wait(1); }
}
sub main() {
    _ = spawn_enemy(0fx, 0fx, 1000, 0, 0, 0, director);
    loop { wait(600); }
}
""", encoding="utf-8")
    output = tmp_path / "validate.json"
    assert validate.main([str(d), "--json", str(output)]) == 0
    report = json.loads(output.read_text())
    assert report["ok"], report
    assert report["runs"]["0"]["peak_bullets"] == 1100
    assert 3500 <= report["runs"]["0"]["seg_end"] <= 3560
    assert report["opening_death_rate"] == {"0": 0.0}


@pytest.mark.skipif(not HAS_HARNESS, reason="没有 stg-engine release harness")
@pytest.mark.parametrize("card", sorted(p.name for p in EXAMPLES.iterdir() if p.is_dir()))
def test_examples_pass_all_layers(card):
    rep = validate.validate(EXAMPLES / card)
    assert rep.ok, validate.render(rep)


@pytest.mark.skipif(not HAS_HARNESS, reason="没有 stg-engine release harness")
def test_opening_safety_catches_instant_death(tmp_path):
    d = make_card(tmp_path)
    p = d / "main.ecl"
    # 开场就在出生点周围铺满静止大玉
    killer = ("async sub carpet() { for i in 0..40 { _ = fire(48, 2, (i * 10 - 200) as fx, 384.0fx, 0fx, 0deg, none, none);"
              " _ = fire(48, 2, (i * 10 - 200) as fx, 376.0fx, 0fx, 0deg, none, none); } loop { wait(1); } }\n")
    text = p.read_text(encoding="utf-8").replace("async sub director() {", killer + "async sub director() {\n    spawn carpet();")
    p.write_text(text, encoding="utf-8")
    assert validate.opening_death_rate(d, 0, episodes=8) > 0.5


@pytest.mark.parametrize("no_body", [False, True])
def test_th07_opening_checks_contact_on_straight_up_path(tmp_path, no_body):
    d = make_card(tmp_path, name="th07_s1_b1", source='"th07"')
    (d / "main.ecl").write_text(f"""
async sub target() {{
    set_hitbox(16fx);
    set_invuln(180);
    set_enemy_flag(ENEMY_NO_BODY, {int(no_body)});
    wait(180);
}}
sub main() {{
    _ = spawn_enemy(0fx, 64fx, 1000, 0, 0, 0, target);
    wait(180);
}}
""", encoding="utf-8")
    report = validate.Report(str(d))
    validate.check_opening(report, d, {"source": "th07", "ranks": [0, 0]})
    assert report.opening_death_rate[0] <= validate.OPENING_MAX_DEATH_RATE
    if no_body:
        assert report.ok
    else:
        assert any("持续向上" in error for error in report.errors)


# ── 流水线状态机（假 worker / 假 validator，不跑 dsh）───────────────────────────

@pytest.fixture
def work(tmp_path, monkeypatch):
    monkeypatch.setattr(config, "WORK_DIR", tmp_path / "work")
    monkeypatch.setattr(config, "CARDS_DIR", tmp_path / "cards")
    return tmp_path


def fake_unit(uid="th06_s1_w01"):
    d = pipeline.units_dir() / uid
    (d / "out").mkdir(parents=True)
    (d / "source.txt").write_text("x\n")
    (d / "unit.json").write_text("{}\n")
    pipeline.record(uid, "pending")
    return d


def test_select_sample_status(work):
    for i in range(1, 6):
        d = fake_unit(f"th06_s1_w0{i}")
        (d / "out" / "main.ecl").write_text("x")
        (d / "out" / "report.md").write_text("status: done")
        pipeline.record(f"th06_s1_w0{i}", "reviewed")
    pipeline.record("th06_s1_w05", "needs_human")
    fake_unit("th06_s2_w01")
    assert pipeline._select(1, {"reviewed"}, None) == [f"th06_s1_w0{i}" for i in range(1, 5)]
    chosen = pipeline.do_sample(1, 0.2)
    assert "th06_s1_w05" in chosen and len(chosen) == 3
    table = pipeline.status_table(1)
    assert "reviewed 4" in table and "needs_human" in table


def test_usage_rows_do_not_mask_unit_state(work):
    """用量行（state="usage"）与单元状态同写 state.jsonl：worker 秒失败时用量行会落在状态行之后，
    不能把真实状态盖掉（2026-09-25 余额耗尽时 37 个单元被显示成 usage）。"""
    pipeline.record("th06_s7_w01", "pending")
    pipeline.record("th06_s7_w01", "usage", kind="transcribe", steps=0)
    assert pipeline.states()["th06_s7_w01"]["state"] == "pending"


def test_verified_optional_boolean_and_killable_metadata(tmp_path):
    card = make_card(tmp_path, verified='true')
    path = card / 'main.ecl'
    path.write_text(path.read_text().replace('set_invuln(65535)', 'set_invuln(120)'))
    assert lint_errs(card) == []
    meta = card / 'meta.toml'
    meta.write_text(meta.read_text().replace('verified = true', 'verified = 1'))
    assert any('verified 应为 bool' in e for e in lint_errs(card))


def test_registry_and_dispatch_boundaries(tmp_path):
    from stgtrain.cards import Card
    from stgtrain.sources import ORIGINAL_SOURCES
    from stgtranscribe.eligibility import check_task
    from stgtranscribe.units import source_of

    for source in ORIGINAL_SOURCES:
        uid = f"{source}_s1_b1"
        assert source_of(uid) == source
        assert Card(uid, tmp_path, {"source": source}).data_kind == "original"
    assert "th17" in ORIGINAL_SOURCES
    check_task("th17_s1_b1", tmp_path)
    check_task("th07_s8_b1", tmp_path)
    check_task("th07_s6_b6", tmp_path)
    check_task("th07_s4_b5", tmp_path)
    for uid in ("th19_s1_b1", "th07_s9_b1", "th17_s8_b1", "th15_s7_w4", "th17_s1_b04",
                "th07_s4_b6", "th07_s4_b06", "th07_s4_b7", "th07_s4_b07",
                "th17_s6_b4", "th17_s6_b06", "th18_s7_mb2"):
        with pytest.raises(ValueError):
            check_task(uid, tmp_path)
    card = tmp_path / "th14/th14_s1_w01"
    card.mkdir(parents=True)
    (card / "meta.toml").write_text("enabled = false\n")
    for uid in (card.name, "th14_s1_w1"):
        with pytest.raises(ValueError):
            check_task(uid, tmp_path)
