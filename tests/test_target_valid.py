import pytest
import torch
import stg_rl

from conftest import FIXTURES, raw_obs, small_cfg
from stgtrain.cards import compile_cards, discover
from stgtrain.envwrap import EnvWrapper
from stgtrain.export_onnx import export_featurizer
from stgtrain.registry import FEATURIZERS, MODELS, load_builtins

load_builtins()


def test_null_command_and_anchor_at_player_are_distinct():
    obs = raw_obs(n=3, target=[(0., 384.), (0., 384.), (24., 300.)])
    obs.target_valid = torch.tensor([False, True, True])
    old = FEATURIZERS.get("danger_topk_v3")(small_cfg())
    cfg = small_cfg(featurize={"target_valid": True})
    new = FEATURIZERS.get("danger_topk_v3")(cfg)
    legacy, actual = old(obs)["cond"], new(obs)["cond"]
    assert old.spec()["cond"] == (4,) and new.spec()["cond"] == (5,)
    assert legacy[0].tolist() == legacy[1].tolist() == [0., 0., 0., 1.]
    assert actual[0].tolist() == [0., 0., 0., 0., 0.]
    assert torch.equal(actual[1:, :4], legacy[1:])
    assert actual[:, 4].tolist() == [0., 1., 1.]
    with pytest.raises(ValueError, match="target_valid"):
        export_featurizer(cfg)
    with pytest.raises(ValueError, match="target_valid"):
        small_cfg(featurize={"target_valid": "false"})


@pytest.mark.parametrize("intent_name,valid", [("follow_player_v1", False), ("fixed_point_v1", True),
                                              ("mixed_v1", None), ("boss_or_free_v1", False)])
def test_stacked_target_valid_follows_each_intent(intent_name, valid):
    images = compile_cards(discover(FIXTURES / "cards"))
    cfg = small_cfg(featurize={"target_valid": True}, intent={"name": intent_name, "pressure_on": 0},
                    env={"warmup_max": 0})
    groups = [(images, stg_rl.Start(card, 0, 2)) for card in images]
    env = EnvWrapper(cfg, {}, [], torch.device("cpu"), seed=3, num_envs=8, groups=groups)
    obs = env.reset()
    expected = (env.intent.mode != 2 if valid is None
                else torch.full((env.n,), valid, dtype=torch.bool))
    assert torch.equal(obs.target_valid, expected)


def test_valid_bit_keeps_seeded_cnn_gru_initialization_and_can_learn():
    cfg = small_cfg(featurize={"name": "danger_topk_v8", "k_lasers": 8},
                    model={"name": "set_attn_mq_gru", "gru_layer_norm": True, "readout_null": True})
    models = []
    for enabled in (False, True):
        cfg["featurize"]["target_valid"] = enabled
        features = FEATURIZERS.get("danger_topk_v8")(cfg)
        torch.manual_seed(1)
        models.append(MODELS.get("set_attn_mq_gru")(cfg, features.spec()))
    old, new = models
    assert old.state_dict().keys() == new.state_dict().keys()
    for name, before in old.state_dict().items():
        after = new.state_dict()[name]
        if name == "ctx.0.weight":
            assert after[:, -1].count_nonzero() == 0
            after = after[:, :-1]
        assert torch.equal(after, before), name
    sample = torch.ones(1, new.ctx[0].in_features)
    new.ctx(sample).sum().backward()
    torch.optim.SGD(new.parameters(), lr=0.01).step()
    assert new.ctx[0].weight[:, -1].count_nonzero() > 0
