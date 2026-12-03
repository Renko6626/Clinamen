import copy

import pytest

from stgtrain.config import DEFAULTS, deep_merge, dump_toml, from_dict, load_config, validate


def test_defaults_are_valid():
    validate(copy.deepcopy(DEFAULTS))


def test_deep_merge_keeps_unmentioned_keys():
    out = deep_merge(DEFAULTS, {"reward": {"terms": {"hold": 0.5}}})
    assert out["reward"]["terms"]["hold"] == 0.5
    assert out["reward"]["terms"]["death"] == DEFAULTS["reward"]["terms"]["death"]
    assert DEFAULTS["reward"]["terms"]["hold"] == 0.01, "不得改动 DEFAULTS 本身"


@pytest.mark.parametrize(
    "over, msg",
    [
        ({"env": {"nmu_envs": 4}}, "未知配置键"),
        ({"env": {"bullets_cap": 0}}, "bullets_cap"),
        ({"featurize": {"k_bullets": 2048}}, "k_bullets"),
        ({"intent": {"interval": [300, 120]}}, "interval"),
        ({"run": {"device": "gpu"}}, "device"),
        ({"env": {"num_envs": 6}, "ppo": {"num_steps": 5, "num_minibatches": 4}}, "num_minibatches"),
        ({"env": {"ranks": [5]}}, "ranks"),
        ({"eval": {"pool_size": -1}}, "pool_size"),
        ({"eval": {"pool_size": 1.5}}, "pool_size"),
        ({"eval": {"pool_size": True}}, "pool_size"),
        ({"motor": {"intent_delay_p_one": 1.5}}, "intent_delay_p_one"),
        ({"motor": {"intent_delay_p_one": float("nan")}}, "intent_delay_p_one"),
        ({"motor": {"tap_duration_probs": [0.2, 0.5, 0.2]}}, "tap_duration_probs"),
        ({"motor": {"tap_duration_probs": [0.5, -0.5, 1.0]}}, "tap_duration_probs"),
        ({"motor": {"tap_duration_probs": [float("inf"), 0.0, 0.0]}}, "tap_duration_probs"),
        ({"reward": {"mask_free_position_terms": 1}}, "mask_free_position_terms"),
    ],
)
def test_validate_rejects(over, msg):
    with pytest.raises(ValueError, match=msg):
        from_dict(over)


def test_toml_roundtrip(tmp_path):
    cfg = from_dict({"model": {"d": 32}, "env": {"ranks": [0, 4]}})
    p = tmp_path / "c.toml"
    dump_toml(cfg, p)
    assert load_config(p) == cfg


def test_load_config_overrides(tmp_path):
    p = tmp_path / "c.toml"
    p.write_text('[run]\nseed = 7\n', encoding="utf-8")
    cfg = load_config(p, overrides={"run": {"total_updates": 3}})
    assert cfg["run"]["seed"] == 7 and cfg["run"]["total_updates"] == 3


def test_multiple_card_roots_round_trip(tmp_path):
    cfg = from_dict({'env': {'cards_dir': ['cards', 'cards-synthetic']}})
    dump_toml(cfg, tmp_path / 'config.toml')
    env = load_config(tmp_path / 'config.toml')['env']
    assert env['cards_dir'] == 'cards'
    assert env['card_filter']['sources'] == ['th06', 'synthetic']
    assert env['card_filter']['exclude_synthetic_kinds'] == ['laser_specialist']


def test_source_selection_keeps_old_checkpoint_pool_and_explicit_new_selection():
    old = from_dict({'env': {'cards_dir': 'cards'}})['env']
    assert old['card_filter']['sources'] == ['th06']
    mixed = from_dict({'env': {'cards_dir': ['cards', 'cards-synthetic', 'cards-laser-specialist']}})['env']
    assert mixed['card_filter']['sources'] == ['th06', 'synthetic']
    assert mixed['card_filter']['exclude_synthetic_kinds'] == []
    new = from_dict({'env': {'cards_dir': 'cards', 'card_filter': {'sources': ['th18']}}})['env']
    assert new['card_filter']['sources'] == ['th18']


def test_intent6_mixed_u4000_config_loads():
    cfg = load_config("configs/exp-killable-hard-gru128-intent6-mixed-u4000.toml")
    assert cfg["run"]["total_updates"] == 4000
    assert cfg["control"]["mode"] == "intent6"
    assert cfg["intent"]["name"] == "mixed_v1"
    assert cfg["intent"]["interval"] == [360, 720]
    assert cfg["intent"]["mix"] == {"follow": 0.15, "anchor": 0.25, "free": 0.60}
    assert cfg["reward"]["mask_free_position_terms"] is True
    assert cfg["reward"]["terms"]["follow_shaping"] == 1.0
    assert cfg["reward"]["terms"]["hold"] == 0.01
    assert cfg["eval"]["intent"] == "follow_player_v1"


def test_hold6_q12_u4000_pair_configs_load():
    free = load_config("configs/exp-killable-hard-gru128-hold6-q12-free-u4000.toml")
    mixed = load_config("configs/exp-killable-hard-gru128-hold6-q12-mixed-u4000.toml")
    for cfg in (free, mixed):
        assert cfg["run"]["total_updates"] == 4000
        assert cfg["env"]["threads"] == 22
        assert cfg["control"]["mode"] == "hold6"
        assert cfg["reward"]["quick_frames"] == 12
        assert cfg["reward"]["terms"]["key_press"] == -0.003
        assert cfg["reward"]["terms"]["quick_change"] == -0.01
        assert cfg["ppo"]["num_steps"] == 10
        assert cfg["eval"]["intent"] == "follow_player_v1"
    assert free["intent"]["name"] == "follow_player_v1"
    assert free["reward"]["terms"]["follow_shaping"] == 0.0
    assert mixed["intent"]["name"] == "mixed_v1"
    assert mixed["intent"]["interval"] == [360, 720]
    assert mixed["reward"]["mask_free_position_terms"] is True


def test_pool_and_shooting_defaults_and_legacy_directory(tmp_path, monkeypatch):
    assert DEFAULTS['env']['card_pool'] == 'verified'
    assert DEFAULTS['env']['shooting_enabled'] is True
    assert from_dict({})['env']['card_filter']['sources'] == []
    monkeypatch.chdir(tmp_path)
    legacy = from_dict({'env': {'cards_dir': 'cards'}})['env']
    assert legacy['card_pool'] == 'full'
    explicit = from_dict({'env': {'cards_dir': 'cards', 'card_pool': 'verified', 'shooting_enabled': False}})['env']
    assert explicit['card_pool'] == 'verified'
    assert explicit['card_filter']['sources'] == []
    assert explicit['shooting_enabled'] is False


@pytest.mark.parametrize("field,value", [('card_pool', 'draft'), ('shooting_enabled', 1)])
def test_invalid_pool_and_shooting(field, value):
    with pytest.raises(ValueError, match=field):
        from_dict({'env': {field: value}})
