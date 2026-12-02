"""Dynamic evaluation slots preserve first-episode inputs and per-replica motor RNG."""
import pytest
import stg_rl
import torch

from conftest import FIXTURES, small_cfg
from stgtrain.cards import compile_cards, discover
from stgtrain.envwrap import EnvWrapper, MotorLayer
from stgtrain.registry import load_builtins


load_builtins()
CPU = torch.device("cpu")
MOTOR = {"enabled": True, "hold": [2, 6], "delay": [0, 2], "slow": True}


@pytest.mark.parametrize("eval_replicas", [None, 3])
def test_eval_pool_motor_draws_restart_at_replica_age(eval_replicas):
    cfg = small_cfg(motor=MOTOR)
    baseline = MotorLayer(cfg, 3, CPU, seed=11)
    pool = MotorLayer(cfg, 2, CPU, seed=11, eval_pool=True, eval_replicas=eval_replicas)
    pool.reset_eval_slots(torch.tensor([0, 1]), torch.tensor([2, 0]), torch.tensor([True, True]))
    # Asynchronous reset beyond a legacy draw block boundary.
    for t in range(80):
        expected = baseline._draws()
        actual = pool._draws()
        for x, y in zip(actual, expected):
            assert torch.equal(x, y[[2, 0]])
        baseline.t += 1
    pool.reset_eval_slots(torch.tensor([0]), torch.tensor([1]), torch.tensor([True]))
    fresh = MotorLayer(cfg, 3, CPU, seed=11)
    for _ in range(80):
        continued, restarted = baseline._draws(), fresh._draws()
        for x, y, z in zip(pool._draws(), continued, restarted):
            assert x.tolist() == [z[1].item(), y[0].item()]
        baseline.t += 1
        fresh.t += 1


def test_eval_pool_reuses_slots_without_changing_running_observations():
    cfg = small_cfg(intent={"name": "follow_player_v1"}, motor=MOTOR, featurize={"target_valid": True},
                    env={"mirror": False, "warmup_max": 0, "max_frames": 1000},
                    reward={"action_source": "request"})
    images = compile_cards(discover(FIXTURES / "cards"))
    starts = [stg_rl.Start("example_ring", 0, rank) for rank in (1, 3)]
    pool = EnvWrapper(cfg, images, starts, CPU, seed=4, num_envs=2, eval_pool=True, eval_replicas=3)
    refs = [EnvWrapper(cfg, {s.image: images[s.image]}, [s], CPU, seed=4, num_envs=3) for s in starts]
    ref0 = refs[0].reset()
    ref1 = refs[1].reset()
    obs = pool.reset_eval_slots([0, 1], [0, 0], [2, 0])
    assert not obs.target_valid.any()

    def assert_row(obs, ref, slot, replica):
        for name, value in vars(obs).items():
            if value is not None:
                torch.testing.assert_close(value[slot], getattr(ref, name)[replica], rtol=0, atol=0, msg=name)

    assert_row(obs, ref0, 0, 2)
    assert_row(obs, ref0, 1, 0)
    gen = torch.Generator().manual_seed(9)
    for _ in range(7):
        want = torch.randint(0, 18, (3,), generator=gen)
        ref0, _ = refs[0].step(want)
        obs, _ = pool.step(want[[2, 0]])
        assert_row(obs, ref0, 0, 2)
        assert_row(obs, ref0, 1, 0)
    old = obs
    obs = pool.reset_eval_slots([0], [1], [1])
    assert_row(obs, ref1, 0, 1)
    assert_row(obs, old, 1, 1)
    for _ in range(7):
        want0 = torch.randint(0, 18, (3,), generator=gen)
        want1 = torch.randint(0, 18, (3,), generator=gen)
        ref0, info0 = refs[0].step(want0)
        ref1, info1 = refs[1].step(want1)
        obs, info = pool.step(torch.stack([want1[1], want0[0]]))
        assert_row(obs, ref1, 0, 1)
        assert_row(obs, ref0, 1, 0)
        for name in ("buttons", "prev_buttons", "dir_hold", "overridden", "request_buttons",
                     "prev_request_buttons", "request_dir_hold"):
            assert getattr(info, name).tolist() == [getattr(info1, name)[1].item(), getattr(info0, name)[0].item()]
    old = obs
    obs = pool.reset_eval_slots([0], [-1], [0])
    assert_row(obs, old, 1, 1)
    for _ in range(3):
        want0 = torch.randint(0, 18, (3,), generator=gen)
        ref0, _ = refs[0].step(want0)
        obs, info = pool.step(torch.stack([torch.tensor(0), want0[0]]))
        assert_row(obs, ref0, 1, 0)
        assert info.done[0].item() == 0
        assert info.events[0].count_nonzero().item() == 0

def test_eval_pool_motor_table_includes_partial_final_step_and_parked_slots():
    cfg = small_cfg(motor=MOTOR, env={"max_frames": 9, "frame_skip": 2})
    pool = MotorLayer(cfg, 2, CPU, seed=11, eval_pool=True, eval_replicas=3)
    baseline = MotorLayer(cfg, 3, CPU, seed=11)
    pool.reset_eval_slots(torch.tensor([0, 1]), torch.tensor([2, 0]), torch.tensor([True, False]))
    for _ in range(5):  # ceil(9/2); final step is partial
        for got, want in zip(pool._draws(), baseline._draws()):
            assert got[0].item() == want[2].item()
        baseline.t += 1
    assert pool.age.tolist() == [5, 0]
    pool.reset_eval_slots(torch.tensor([0]), torch.tensor([0]), torch.tensor([False]))
    for _ in range(20):
        pool._draws()
    assert pool.age.tolist() == [0, 0]


def test_eval_pool_redecode_preserves_rows_when_live_widths_shrink(tmp_path):
    # One slot supplies almost all enemies/lasers, the other runs independently
    # with a real enemy and live lasers. Replacing the dense slot shrinks both
    # decode buckets; all raw observations of the other slot remain identical.
    dense = tmp_path / "dense"
    dense.mkdir()
    spawn = "\n".join("_ = spawn_enemy(0.0fx, 100.0fx, 1000, 0, 0, 1, fire);" for _ in range(20))
    (dense / "main.ecl").write_text(
        "async sub fire() { set_invuln(65535); "
        "_ = laser(2, 0.0fx, 100.0fx, 0deg, 100.0fx, 8.0fx, 0, 200, 0); loop { wait(1); } } "
        "sub main() { " + spawn + " loop { wait(1); } }", encoding="utf-8")
    images = compile_cards(discover(tmp_path))
    images.update(compile_cards(discover(FIXTURES / "laser_cards")))
    images.update(compile_cards(discover(FIXTURES / "cards")))
    starts = [stg_rl.Start(name) for name in ("dense", "example_laser", "example_calm")]
    cfg = small_cfg(intent={"name": "follow_player_v1"}, env={"mirror": False, "warmup_max": 0})
    env = EnvWrapper(cfg, images, starts, CPU, seed=4, num_envs=2, eval_pool=True)
    obs = env.reset_eval_slots([0, 1], [0, 1], [0, 0])
    for _ in range(30):
        obs, _ = env.step(torch.zeros(2, dtype=torch.int64))
    assert env.buf["enemies_count"][0] > 16
    assert env.buf["lasers_count"][0] > 8
    assert obs.lasers_mask[1].any()
    old = obs
    obs = env.reset_eval_slots([0], [2], [0])
    assert env.buf["enemies_count"].max() <= 16
    assert env.buf["lasers_count"].max() <= 8
    for name, value in vars(obs).items():
        if value is not None:
            torch.testing.assert_close(value[1], getattr(old, name)[1], rtol=0, atol=0, msg=name)
