import pytest
import torch
from tensordict import TensorDict

from stgtrain.registry import MODELS
from test_model_mq import build


def recurrent_model(gru_layer_norm=None, **settings):
    cfg, mq, frame = build(**settings)
    cfg["model"]["name"] = "set_attn_mq_gru"
    if gru_layer_norm is not None:
        cfg["model"]["gru_layer_norm"] = gru_layer_norm
    model = MODELS.get("set_attn_mq_gru")(cfg, mq.requires())
    frames = {key: torch.stack((value, value, value)) for key, value in frame.items()}
    frames["player"][1:] += 0.25
    return model, frames


@pytest.mark.parametrize("gru_layer_norm", [False, True])
@pytest.mark.parametrize("as_tensordict", [False, True])
def test_sequence_matches_steps_with_independent_episode_starts(as_tensordict, gru_layer_norm):
    model, frames = recurrent_model(gru_layer_norm=gru_layer_norm)
    state = model.initial_state(2, torch.device("cpu"))
    assert state.shape == (2, 128) and state.dtype == torch.float32
    assert torch.count_nonzero(state) == 0
    state = torch.randn_like(state)
    starts = torch.tensor([[True, False], [False, True], [False, False]])
    features = TensorDict(frames, batch_size=starts.shape) if as_tensordict else frames

    encoder_batches = []
    hook = model.trunk.register_forward_pre_hook(lambda _, args: encoder_batches.append(args[0].shape[0]))
    logits, values, final_state = model.forward_sequence(features, state, starts)
    hook.remove()
    assert encoder_batches == [6]
    assert logits.shape == (3, 2, 18) and values.shape == (3, 2)

    for t, reset in enumerate(starts):
        state = state.clone()
        state[reset] = 0
        step_logits, step_value, state = model.forward_step({k: v[t] for k, v in frames.items()}, state)
        torch.testing.assert_close(logits[t], step_logits)
        torch.testing.assert_close(values[t], step_value)
    torch.testing.assert_close(final_state, state)


@pytest.mark.parametrize("gru_layer_norm", [False, True])
@pytest.mark.parametrize("readout_null", [False, True])
def test_sequence_gradient_stops_at_episode_boundary(readout_null, gru_layer_norm):
    model, frames = recurrent_model(readout_null=readout_null, gru_layer_norm=gru_layer_norm)
    state = torch.randn(2, 128, requires_grad=True)
    starts = torch.tensor([[False, False], [True, False], [False, False]])
    with torch.autocast("cpu", dtype=torch.bfloat16):
        logits, values, final_state = model.forward_sequence(frames, state, starts)

    assert final_state.dtype == torch.float32
    (values[-1].float().sum() + logits[-1].float().logsumexp(-1).sum()).backward()
    assert torch.count_nonzero(state.grad[0]) == 0
    assert torch.count_nonzero(state.grad[1]) > 0
    assert model.gru.weight_hh.grad.abs().sum() > 0
    assert model.readout.seeds.grad.abs().sum() > 0
    if gru_layer_norm:
        for norm in (model.reset_norm, model.update_norm, model.candidate_norm):
            for param in norm.parameters():
                assert torch.isfinite(param.grad).all() and param.grad.abs().sum() > 0
    if readout_null:
        grad = model.readout.null_key.grad
        assert torch.isfinite(grad).all() and (grad.abs().sum(-1) > 0).all()


def test_state_is_required_to_use_recurrent_model():
    model, frames = recurrent_model()
    with pytest.raises(TypeError, match="state"):
        model({key: value[0] for key, value in frames.items()})


@pytest.mark.parametrize("tap_mode", ["tap4", "intent4", "intent6"])
def test_tap_head_preserves_initial_direction_and_speed_probabilities(tap_mode):
    cfg, mq, frame = build()
    models = []
    for mode in ("hold4", tap_mode):
        torch.manual_seed(21)
        cfg["control"] = {"mode": mode}
        models.append(MODELS.get("set_attn_mq_gru")(cfg, mq.requires()))
    state = models[0].initial_state(2, "cpu")
    hold, value, hidden = models[0](frame, state)
    tap, tap_value, tap_hidden = models[1](frame, state)
    probs = tap.softmax(-1)
    marginal = torch.cat([probs[:, :2], probs[:, 2:18] + probs[:, 18:]], dim=-1)
    torch.testing.assert_close(marginal, hold.softmax(-1))
    torch.testing.assert_close(tap_value, value)
    torch.testing.assert_close(tap_hidden, hidden)


def test_gru_layer_norm_equations_and_default_compatibility():
    default, _ = recurrent_model()
    disabled, _ = recurrent_model(gru_layer_norm=False)
    enabled, _ = recurrent_model(gru_layer_norm=True)
    disabled.load_state_dict(default.state_dict(), strict=True)
    for name, param in default.state_dict().items():
        torch.testing.assert_close(param, enabled.state_dict()[name])
    summary = torch.randn(2, default.gru.input_size)
    state = torch.randn(2, 128)
    torch.testing.assert_close(disabled._advance(disabled._input_gates(summary), state),
                               disabled.gru(summary, state))
    rx, zx, nx = enabled._input_gates(summary).chunk(3, -1)
    rh, zh, nh = torch.nn.functional.linear(state, enabled.gru.weight_hh,
                                            enabled.gru.bias_hh).chunk(3, -1)
    norms = (enabled.reset_norm, enabled.update_norm, enabled.candidate_norm)
    assert len({id(norm) for norm in norms}) == 3
    for norm in norms:
        torch.testing.assert_close(norm.weight, torch.ones(128))
        torch.testing.assert_close(norm.bias, torch.zeros(128))
    ln = lambda x: torch.nn.functional.layer_norm(x, (128,))
    reset = torch.sigmoid(ln(rx + rh))
    update = torch.sigmoid(ln(zx + zh))
    candidate = torch.tanh(ln(nx + reset * nh))
    torch.testing.assert_close(enabled._advance(enabled._input_gates(summary), state),
                               candidate + update * (state - candidate))
