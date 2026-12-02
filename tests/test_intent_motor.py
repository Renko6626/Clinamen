"""Direction intent shots and the independent legacy Shift gate."""
import pytest
import stg_rl
import torch

from conftest import FIXTURES, small_cfg
from stgtrain import actions
from stgtrain.cards import compile_cards, discover
from stgtrain.decision import run_window
from stgtrain.envwrap import DIR_HOLD_NEVER, EnvWrapper, IntentMotorLayer, MotorLayer
from stgtrain.registry import load_builtins

CPU = torch.device("cpu")


def cfg_for(mode):
    return small_cfg(control={"mode": mode}, model={"name": "set_attn_mq_gru"},
                     motor={"enabled": True, "slow": True, "hold": [2, 6], "delay": [0, 2]})


class Hand:
    def __init__(self, motor, mode):
        self.motor, self.mode = motor, mode
        self.prev = torch.zeros(motor.n, dtype=torch.int64)
        self.slow_held = torch.full_like(self.prev, DIR_HOLD_NEVER)

    def step(self, action, phase, active=None):
        action = torch.as_tensor(action).expand(self.motor.n)
        want = actions.window_request(self.mode, action, phase)
        kwargs = ({"window_action": action, "window_phase": phase}
                  if isinstance(self.motor, IntentMotorLayer) else {})
        out = self.motor.apply(want, self.prev, self.slow_held, self.slow_held, active, **kwargs)
        held = torch.where(out % 2 != self.prev % 2, 1, self.slow_held + 1)
        self.slow_held = held if active is None else torch.where(active, held, self.slow_held)
        self.prev = out
        return out

    def window(self, action, active=None):
        return torch.stack([self.step(action, phase, active) for phase in range(actions.decision_frames(self.mode))])


@pytest.mark.parametrize("mode", actions.INTENT_MODES)
def test_tap_duration_measured_from_onset_and_consecutive_taps(mode, monkeypatch):
    motor = IntentMotorLayer(cfg_for(mode), 6, CPU, seed=1)
    hand = Hand(motor, mode)
    # Cover all six (delay, length) combinations, including boundary collision.
    delays = torch.tensor([0, 0, 0, 1, 1, 1])
    lengths = torch.tensor([1, 2, 3, 1, 2, 3])
    monkeypatch.setattr(motor, "_intent_draws", lambda: (delays, lengths))
    width = actions.decision_frames(mode)
    first = hand.window(22) // 2  # right tap
    second, marker = [], []
    for phase in range(width):
        second.append(hand.step(22, phase) // 2)
        marker.append(motor.repeated_tap_start)
    second, marker = torch.stack(second), torch.stack(marker)
    for i, (delay, length) in enumerate(zip(delays, lengths)):
        assert first[:, i].tolist() == [0] * delay + [3] * length + [0] * (width - delay - length)
        assert second[:, i].tolist() == first[:, i].tolist()
        assert marker[:, i].tolist() == [False] * delay + [True] + [False] * (width - delay - 1)
        # The only pulse that reaches the boundary uses delay=1, hence a neutral
        # frame in the second window even if it would otherwise start immediately.
    if mode == "intent4":
        monkeypatch.setattr(motor, "_intent_draws", lambda: (torch.zeros_like(delays), lengths))
        assert (hand.step(22, 0) // 2)[-1] == 0
        assert not motor.repeated_tap_start[-1]
        assert (hand.step(22, 1) // 2)[-1] == 3
        assert motor.repeated_tap_start[-1]


@pytest.mark.parametrize("mode", actions.INTENT_MODES)
def test_hold_turn_stop_and_same_direction_hold_to_tap(mode, monkeypatch):
    motor = IntentMotorLayer(cfg_for(mode), 2, CPU, seed=1)
    hand = Hand(motor, mode)
    delays = torch.tensor([0, 1])
    monkeypatch.setattr(motor, "_intent_draws", lambda: (delays, torch.tensor([2, 2])))
    width = actions.decision_frames(mode)
    assert (hand.window(6) // 2).T.tolist() == [[3] * width, [0] + [3] * (width - 1)]
    assert (hand.window(6) // 2 == 3).all()
    assert (hand.window(14) // 2).T.tolist() == [[7] * width, [3] + [7] * (width - 1)]
    assert (hand.window(0) // 2).T.tolist() == [[0] * width, [7] + [0] * (width - 1)]
    hand.window(6)
    assert (hand.window(22) // 2).T.tolist() == [[3, 3] + [0] * (width - 2)] * 2


def test_intent_draws_and_shift_stream_reproducible_with_frozen_rows():
    cfg = cfg_for("intent4")
    motor = IntentMotorLayer(cfg, 4096, CPU, seed=5)
    delay, length = motor._intent_draws()
    assert abs(float(delay.float().mean()) - .5) < .04
    for value, p in enumerate((.25, .5, .25), 1):
        assert abs(float((length == value).float().mean()) - p) < .04
    cfg["env"]["max_frames"] = 128
    pool = IntentMotorLayer(cfg, 2, CPU, seed=5, eval_pool=True, eval_replicas=4)
    pool.reset_eval_slots(torch.tensor([0, 1]), torch.tensor([3, 1]), torch.tensor([True, True]))
    ref = IntentMotorLayer(cfg, 4, CPU, seed=5)
    legacy = MotorLayer(cfg, 4, CPU, seed=5)
    h, r, old = Hand(pool, "intent4"), Hand(ref, "intent4"), Hand(legacy, "tap4")
    active = torch.tensor([True, False])
    g = torch.Generator().manual_seed(0)
    for _ in range(10):
        action = torch.randint(0, actions.TAP_ACTIONS, (4,), generator=g)
        expected = r.window(action)
        assert torch.equal(expected % 2, old.window(action) % 2)
        got = h.window(action[[3, 1]], active)
        assert torch.equal(got[:, 0], expected[:, 3])
        assert not got[:, 1].any()
    assert pool.age.tolist() == [40, 0]
    pool.reset_eval_slots(torch.tensor([1]), torch.tensor([1]), torch.tensor([True]))
    fresh = Hand(IntentMotorLayer(cfg, 4, CPU, seed=5), "intent4")
    for _ in range(10):
        action = torch.randint(0, actions.TAP_ACTIONS, (4,), generator=g)
        expected = fresh.window(action)
        got = h.window(action[[3, 1]], ~active)
        assert torch.equal(got[:, 1], expected[:, 1])


@pytest.mark.parametrize("delay,length", [(0, 1), (1, 2), (0, 3)])
def test_intent_config_distribution_endpoints(delay, length):
    cfg = cfg_for("intent6")
    cfg["motor"]["intent_delay_p_one"] = float(delay)
    cfg["motor"]["tap_duration_probs"] = [float(k == length) for k in (1, 2, 3)]
    motor = IntentMotorLayer(cfg, 64, CPU, seed=3)
    got_delay, got_length = motor._intent_draws()
    assert (got_delay == delay).all()
    assert (got_length == length).all()


def test_compact_wrapper_cancels_pending_tap_on_midwindow_terminal():
    load_builtins()
    cfg = cfg_for("intent4")
    cfg["intent"]["name"] = "follow_player_v1"
    cfg["env"].update(mirror=False, warmup_max=0, max_frames=5)
    cfg["motor"].update(intent_delay_p_one=1., tap_duration_probs=[0., 0., 1.])
    images = compile_cards(discover(FIXTURES / "cards"))
    start = stg_rl.Start("example_calm")
    full = EnvWrapper(cfg, images, [start], CPU, seed=4)
    compact = EnvWrapper(cfg, images, [start], CPU, seed=4)
    obs_full, obs_compact = full.reset(), compact.reset()
    assert compact.supports_compact_ticks
    action = torch.full((full.n,), 22)
    for _ in range(2):
        obs_full, done_full, _ = run_window(full, obs_full, action, "intent4")
        obs_compact, done_compact, _ = run_window(compact, obs_compact, action, "intent4", compact=True)
        torch.testing.assert_close(done_full, done_compact)
        for name, value in vars(obs_full).items():
            if value is not None:
                torch.testing.assert_close(value, getattr(obs_compact, name), rtol=0, atol=0, msg=name)
    assert done_full.any()
    for wrapper in (full, compact):
        assert (wrapper.motor.tap_left == -1).all()
        assert not wrapper.motor.last_tap_direction.any()
        assert not wrapper.motor.repeat_pending.any()
    marks = []
    run_window(full, obs_full, action, "intent4", on_step=lambda p, n, i, a: marks.append(i.repeated_tap_start)
               or torch.zeros_like(action, dtype=torch.float32))
    assert not torch.stack(marks).any()
