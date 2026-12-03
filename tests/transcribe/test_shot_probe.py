"""Generic authored fixture: no source-game material or network/model requests."""
from pathlib import Path

import pytest

from stgtranscribe import shot_probe, validate


def fixture_card(tmp_path: Path, hp=720, protected=False):
    card = tmp_path / "th06_s1_b1"
    card.mkdir()
    (card / "main.ecl").write_text(f"""
const TIME_LIMIT: int = 360;
async sub attack() {{ loop {{ wait(1); }} }}
async sub target() {{
    set_invuln({65535 if protected else 120});
    phase_begin(0, attack, TIME_LIMIT, 0);
    wait_spell();
    loop {{ wait(1); }}
}}
sub main() {{
    _ = spawn_enemy(0fx, 100fx, {hp}, 16, 16, 0, target);
    loop {{ wait(600); }}
}}
""")
    return card


def test_no_hits_fails_when_wave_expected(tmp_path):
    card = fixture_card(tmp_path, protected=True)
    info, errors = shot_probe.probe(card, {"ranks": [0, 0], "time_limit": 360},
                                   {"kind": "wave", "frames": 250})
    assert info["modes"]["no_shot"]["shot_hits"] == 0
    assert info["modes"]["live"]["shot_hits"] == 0
    assert any("expected real shot hits" in error for error in errors)


def test_source_anchors_and_immune_counterfactual(tmp_path):
    card = fixture_card(tmp_path)
    info, errors = shot_probe.probe(card, {"ranks": [0, 0], "time_limit": 360},
                                   {"frames": 200, "immune": True, "assertions": [
                                       {"mode": "no_shot", "frame": 150, "metric": "shot_hits", "eq": 0},
                                       {"mode": "live", "frame": 150, "metric": "shot_hits", "min": 1},
                                       {"mode": "immune", "frame": 150, "metric": "enemies_killed", "eq": 0},
                                   ]})
    assert not errors, info
    assert all(row["ok"] for row in info["assertions"])


def test_missing_harness_diagnostics_fails(monkeypatch, tmp_path):
    monkeypatch.setattr(validate, "harness_run", lambda *_: {
        "exit": 0, "peak_bullets": None, "diag": {}, "seg_end": 360})
    report = validate.Report(card=str(tmp_path))
    validate.check_runs(report, tmp_path, {"source": "th06", "ranks": [0, 0], "time_limit": 360})
    assert not report.ok
    assert any("missing diagnostics" in error for error in report.errors)
    assert any("bullet peak" in error for error in report.errors)


# Existing-card regressions use previously documented source-derived HP, timing
# and semantic anchors, rather than inferring expectations from output.
def anchor(mode, frame, metric, source, eq=None, *, minimum=None, enemy_id=None):
    row = dict(mode=mode, frame=frame, metric=metric, source=source)
    if eq is not None:
        row["eq"] = eq
    if minimum is not None:
        row["min"] = minimum
    if enemy_id is not None:
        row["enemy_id"] = enemy_id
    return row


BOSS_SOURCE = "NC Sub14 L376–379 / Sub35 L1033–1038; Sub27 L792–797; documented HP migration report"
WAVE_SOURCE = "st01.ecl.txt 1475–1510, 1238–1245, 778–785, 359–438, 843–927; TH18 validation.md 可击破道中试点"
DURABILITY_SOURCE = "st07bs.ecl.txt Boss9 L916–949 / BossCard9 L2147–2149, L2162; documented HP migration report"

REPRESENTATIVE_PROBES = [
    ("th06/th06_s1_b2", dict(
        kind="boss", assertions=[
            anchor("no_shot", 123, "enemy_hp", BOSS_SOURCE, 6750, enemy_id=65536),
            anchor("live", 123, "enemy_hp", BOSS_SOURCE, 6690, enemy_id=65536),
            anchor("no_shot", 623, "enemy_hp", BOSS_SOURCE, 6750, enemy_id=65536),
            anchor("no_shot", 623, "segment_end", BOSS_SOURCE, 0),
            anchor("live", 623, "frame_enemies_killed", BOSS_SOURCE, minimum=1),
            anchor("live", 623, "segment_end", BOSS_SOURCE, 2),
        ])),
    ("th18/th18_s1_w02", dict(
        kind="wave", rank=0, seed=49,
        inputs=[{"until": 360}] + [
            {"until": f, "directions": ["right" if (f - 360) // 80 % 2 else "left"]}
            for f in range(440, 1141, 80)
        ], assertions=[
            anchor("no_shot", 301, "enemy_hp", WAVE_SOURCE, 1000, enemy_id=65551),
            anchor("live", 301, "frame_enemies_killed", WAVE_SOURCE, minimum=1),
            anchor("live", 301, "enemy_present", WAVE_SOURCE, 0, enemy_id=65551),
            anchor("no_shot", 307, "bullets_total", WAVE_SOURCE, 3),
            anchor("live", 307, "bullets_total", WAVE_SOURCE, 0),
            anchor("live", 600, "enemy_present", WAVE_SOURCE, 1, enemy_id=131077),
            anchor("no_shot", 1083, "segment_end", WAVE_SOURCE, 1),
            anchor("live", 1083, "segment_end", WAVE_SOURCE, 1),
        ])),
    ("th14/th14_s7_b17", dict(
        kind="durability", assertions=[
            anchor("no_shot", 124, "enemy_hp", DURABILITY_SOURCE, 28000, enemy_id=65537),
            anchor("live", 124, "enemy_hp", DURABILITY_SOURCE, 27940, enemy_id=65537),
            anchor("live", 414, "shot_hits", DURABILITY_SOURCE, 80),
            anchor("live", 5047, "shot_hits", DURABILITY_SOURCE, 80),
            anchor("no_shot", 5047, "segment_end", DURABILITY_SOURCE, 2),
            anchor("live", 5047, "segment_end", DURABILITY_SOURCE, 2),
        ])),
]


def representative_spec(card, spec):
    """Reuse the historical fixed movement trace without copying it into the repo."""
    import json

    if "inputs" in spec:
        return spec
    source, uid = card.split("/")
    if uid == "th06_s1_b2":
        path = validate.config.WORK_DIR / "hp-migration" / uid / "checks/dual-mode.json"
        if not path.is_file():
            pytest.skip("local historical movement trace not available")
        pair = json.loads(path.read_text())["pairs"][0]
        buttons = [bits for bits, duration in pair["damage_enabled"]["input_rle"] for _ in range(duration)]
        return dict(spec, rank=pair["rank"], seed=pair["seed"],
                    inputs=shot_probe.inputs_from_buttons(buttons))
    trace_path = (validate.config.REPO_ROOT / "runs/research/2026-11-16-full-card-comparison/traces"
                  / source / (uid + ".json"))
    if not trace_path.is_file():
        pytest.skip("local historical movement trace not available")
    trace = json.loads(trace_path.read_text())
    return dict(spec, rank=trace["rank"], seed=trace["seed"],
                inputs=shot_probe.inputs_from_buttons(trace["buttons"]))


@pytest.mark.skipif(not validate.config.harness_bin().exists(), reason="requires local release harness and engine")
@pytest.mark.parametrize("card,spec", REPRESENTATIVE_PROBES, ids=["boss", "wave", "durability"])
def test_representative_probe_cli(tmp_path, card, spec):
    import json
    import subprocess
    import sys

    spec_path = tmp_path / "spec.json"
    spec_path.write_text(json.dumps(representative_spec(card, spec)))
    output = tmp_path / "validate.json"
    p = subprocess.run([sys.executable, "-m", "stgtranscribe.validate",
                        str(validate.config.CARDS_DIR / card), "--probe", str(spec_path),
                        "--json", str(output)], text=True, capture_output=True)
    assert p.returncode == 0, p.stdout + p.stderr
    report = json.loads(output.read_text())
    assert report["ok"] and report["shot_probe"]["qualified"]
    assert all(anchor["ok"] for anchor in report["shot_probe"]["assertions"])
