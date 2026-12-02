"""Diagnostic evidence must match real inference and stable scene entities."""
import sys
from pathlib import Path

import numpy as np
import pytest
import torch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from inspect_mq_attention import ProbeFeaturizer, inspect_scene, scene_observation
from make_probe_scene import make_scene
from stgtrain.models.set_attn_mq import SetAttnMQ
from stgtrain.models.set_attn_mq_gru import SetAttnMQGRU
from conftest import small_cfg


def components(readout_null=False, recurrent=False):
    cfg = small_cfg(featurize={"name": "danger_topk_v8", "frame": "static", "dt": False,
                                "k_bullets": 2, "k_lasers": 8},
                    model={"name": "set_attn_mq_gru" if recurrent else "set_attn_mq",
                           "readout_queries": 4, "readout_null": readout_null})
    feat = ProbeFeaturizer(cfg)
    torch.manual_seed(11)
    model = (SetAttnMQGRU if recurrent else SetAttnMQ)(cfg, feat.spec())
    if readout_null:
        with torch.no_grad():  # Exercise learned, nonzero projected null keys.
            model.readout.null_key.normal_()
    return model, feat


@pytest.mark.parametrize("preset", ["approach", "empty", "competition"])
@pytest.mark.parametrize("readout_null,recurrent", [(False, False), (True, True)])
def test_observation_hooks_preserve_policy_and_reconstruct_real_attention(preset, readout_null, recurrent):
    model, feat = components(readout_null, recurrent)
    data, checks = inspect_scene(model, feat, make_scene(preset, frames=3))
    assert checks["hook_output_max_abs_error"] == 0
    assert max(checks["attention_reconstruction_max_abs_errors"].values()) < 2e-5
    w = data["readout.attention"]
    if readout_null:
        assert np.all(data["token_ids"][:, -1] == "@null")
        assert data["token_mask"][:, -1].all()
        np.testing.assert_allclose(w.sum(-1), 1, atol=1e-6)
        if preset == "empty":
            np.testing.assert_allclose(w[..., -1], 1)
            assert np.count_nonzero(w[..., :-1]) == 0
        else:
            assert np.all((w[..., -1] > 0) & (w[..., -1] < 1))
        assert "zero initial h" in checks["recurrent_state"]
        # Verify chronological hidden-state carry against the ordinary step path.
        obs, _ = scene_observation(make_scene(preset, frames=3), feat)
        feats = feat(obs)
        with torch.inference_mode():
            state = model.initial_state(1, "cpu")
            for t in range(3):
                logits, values, state = model({k: v[t:t+1] for k, v in feats.items()}, state)
                np.testing.assert_allclose(data["logits"][t], logits[0].numpy(), atol=2e-5)
                np.testing.assert_allclose(data["values"][t], values[0].numpy(), atol=2e-5)
    elif preset == "empty":
        assert np.count_nonzero(w) == 0
    else:
        np.testing.assert_allclose(w.sum(-1), 1, atol=1e-6)
        if preset == "approach":
            np.testing.assert_allclose(w[..., 0], 1)
    assert np.isfinite(data["readout.activation"]).all()
    assert not any(m._forward_hooks or m._forward_pre_hooks for m in model.modules())


def test_selected_ids_follow_topk_order_and_removal_updates_density():
    model, feat = components()
    scene = make_scene(frames=2, bullets=[("far", 0, 100, 0, 0, 4),
                                        ("moving", 0, 350, 0, -40, 4),
                                        ("still", 0, 330, 0, 0, 4)])
    data, _ = inspect_scene(model, feat, scene)
    assert data["token_ids"][:, :2].tolist() == [["moving", "still"], ["still", "moving"]]
    # Far bullet is absent from Top-K but still enters the full density branch.
    np.testing.assert_allclose(data["density"][:, 0].sum((1, 2)), 3)
    scene["frames"][1]["bullets"] = [scene["frames"][1]["bullets"][2]]
    removed, _ = inspect_scene(model, feat, scene)
    assert removed["token_ids"][1, 0] == "still"
    assert removed["token_ids"][1, 1] == ""
    np.testing.assert_allclose(removed["density"][:, 0].sum((1, 2)), [3, 1])


def test_reverse_preset_compares_same_positions_with_opposite_velocities():
    a = make_scene("approach", frames=5)
    b = make_scene("recede", frames=5)
    for f, g in zip(a["frames"], reversed(b["frames"])):
        x, y = f["bullets"][0], g["bullets"][0]
        assert (x["x"], x["y"]) == (y["x"], y["y"])
        assert x["vy"] == -y["vy"]
    _, feat = components()
    obs, _ = scene_observation(a, feat)
    torch.testing.assert_close(obs.player_xy, obs.target_xy)
