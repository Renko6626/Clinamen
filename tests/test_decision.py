import pytest
import stg_rl
import torch

from conftest import FIXTURES, small_cfg
from stgtrain.actions import NUM_ACTIONS, TAP_ACTIONS, TAP_MODES, INTENT_MODES
from stgtrain.cards import compile_cards, discover
from stgtrain.decision import run_window, track_active
from stgtrain.envwrap import DIR_HOLD_NEVER, EnvWrapper, RawObs, TickObs
from stgtrain.episodes import EpisodeTracker
from stgtrain.ppo import PPO, gae
from stgtrain.registry import FEATURIZERS, MODELS, load_builtins
from stgtrain.reward import RewardFn

load_builtins()
CPU = torch.device("cpu")


@pytest.mark.parametrize("mode, action", [("hold4", 7), ("tap4", 23), ("intent4", 23), ("intent6", 23)])
def test_window_early_terminal_freezes_new_episode(mode, action):
    cfg = small_cfg(env={"num_envs": 2, "mirror": False, "warmup_max": 0, "max_frames": 2},
                    intent={"name": "follow_player_v1"},
                    motor={"enabled": True, "hold": [2, 6], "delay": [0, 2], "slow": True})
    cfg["control"] = {"mode": mode}
    images = compile_cards(discover(FIXTURES / "cards"))
    env = EnvWrapper(cfg, images, [stg_rl.Start("example_ring", 0, 2)], CPU, seed=4)
    obs = env.reset()
    # Advance just the first row, so it terminates one tick before the other.
    kwargs = {"window_action": torch.zeros(2, dtype=torch.int64), "window_phase": 0} if mode in INTENT_MODES else {}
    obs, _ = env.step(torch.zeros(2, dtype=torch.int64), active=torch.tensor([True, False]), **kwargs)
    tracker = EpisodeTracker(2, CPU, [], 24, 16, 1, 300)
    snapshots = []

    def on_step(prev, nxt, info, active):
        total = torch.ones(2)
        tracker.push(track_active(tracker, prev, nxt, info, total, {}, active))
        snapshots.append((nxt, active.clone(), info.done.clone()))
        return total

    nxt, done, reward = run_window(env, obs, torch.full((2,), action), mode, gamma=0.5, on_step=on_step)
    assert done.tolist() == [3, 3]
    assert reward.tolist() == [1.0, 1.5]
    assert env.motor.age.tolist() == [2, 2]
    assert env.dir_hold.tolist() == [DIR_HOLD_NEVER] * 2
    assert env.slow_held.tolist() == [DIR_HOLD_NEVER] * 2
    assert env.prev_action.tolist() == [0, 0]
    for key, expected in vars(snapshots[0][0]).items():
        if expected is not None:
            torch.testing.assert_close(getattr(nxt, key)[0], expected[0], msg=key)
            torch.testing.assert_close(getattr(nxt, key)[1], getattr(snapshots[1][0], key)[1], msg=key)
    records = tracker.pop_finished()
    assert len(records) == 2
    assert [r["steps"] for r in records] == [1, 2]
    assert [r["return"] for r in records] == [1.0, 2.0]
    assert tracker.acc.count_nonzero().item() == 0


@pytest.mark.skipif(not hasattr(stg_rl.VecEnv, "step_masked_summary"), reason="native summary unavailable")
@pytest.mark.parametrize("mode", ["hold4", "tap4", "intent4", "intent6"])
@pytest.mark.parametrize("grouped", [False, True])
def test_summary_window_matches_full_ticks(mode, grouped):
    cfg = small_cfg(env={"num_envs": 2, "mirror": not grouped, "warmup_max": 0, "max_frames": 29,
                         "hit_extra": [0.25, 0.75] if not grouped else [0.0, 0.0]},
                    intent={"name": "mixed_v1", "interval": [3, 9]},
                    motor={"enabled": True, "hold": [2, 6], "delay": [0, 2], "slow": True},
                    reward={"action_source": "request"})
    cfg["control"] = {"mode": mode}
    images = compile_cards(discover(FIXTURES / "cards"))
    starts = [stg_rl.Start("example_ring", 0, 2), stg_rl.Start("example_calm", 0, 2)]
    groups = [({s.image: images[s.image]}, s) for s in starts] if grouped else None
    envs = [EnvWrapper(cfg, images, starts, CPU, seed=4, groups=groups) for _ in range(2)]
    assert all(env.supports_compact_ticks for env in envs)
    observations = [env.reset() for env in envs]
    reward_fn = RewardFn(cfg)
    trackers = [EpisodeTracker(envs[0].n, CPU, list(reward_fn.terms), 24, 16, 1, 9,
                               window_diagnostics=True) for _ in envs]
    gen = torch.Generator().manual_seed(9)
    for window in range(20):
        snapshots = [[], []]
        action = torch.randint(0, TAP_ACTIONS if mode in TAP_MODES else NUM_ACTIONS,
                               (envs[0].n,), generator=gen)
        # A short initial window and uneven masks ensure terminals appear in different phases.
        active = torch.arange(envs[0].n) % 2 == 0 if window == 0 else None
        max_ticks = 2 if window == 0 else None
        results = []
        for i, env in enumerate(envs):
            def on_step(prev, cur, info, mask):
                total, raw = reward_fn(prev, cur, info)
                tracker = trackers[i]
                tracker.push(track_active(tracker, prev, cur, info, total, raw, mask))
                snapshots[i].append((cur, info, mask, total))
                return total

            results.append(run_window(env, observations[i], action, mode, compact=bool(i),
                                      gamma=0.97, active=active, max_ticks=max_ticks, on_step=on_step))
        for tick, ((full, fi, fm, fr), (fast, si, sm, sr)) in enumerate(zip(*snapshots)):
            assert isinstance(full, RawObs)
            assert isinstance(fast, RawObs if tick + 1 == len(snapshots[0]) else TickObs)
            torch.testing.assert_close(fm, sm)
            torch.testing.assert_close(fr, sr, atol=0, rtol=0)
            for key, value in vars(fi).items():
                if value is not None:
                    torch.testing.assert_close(getattr(si, key), value, atol=0, rtol=0, msg=key)
            if isinstance(fast, TickObs):
                near = ((full.bullets[..., :2] - full.player_xy[:, None, :]).norm(dim=-1)
                        - full.bullets[..., 4] - full.player_hit_r[:, None])
                near = near.masked_fill(~full.bullets_mask, float("inf")).min(dim=1).values
                torch.testing.assert_close(fast.near_edge[sm], near[sm], atol=5e-5, rtol=1e-6)
            for key, value in vars(full).items():
                if value is not None and hasattr(fast, key):
                    torch.testing.assert_close(getattr(fast, key), value, atol=0, rtol=0, msg=key)
        observations = [r[0] for r in results]
        torch.testing.assert_close(results[0][1], results[1][1])
        torch.testing.assert_close(results[0][2], results[1][2], atol=0, rtol=0)
        assert trackers[0].pop_finished() == trackers[1].pop_finished()


@pytest.mark.skipif(not hasattr(stg_rl.VecEnv, "step_masked_summary"), reason="native summary unavailable")
def test_summary_window_does_not_bypass_world_tracking_intent():
    cfg = small_cfg(intent={"name": "boss_or_free_v1"})
    cfg["control"] = {"mode": "hold4"}
    images = compile_cards(discover(FIXTURES / "cards"))
    env = EnvWrapper(cfg, images, [stg_rl.Start("example_ring", 0, 2)], CPU, seed=4)
    assert not env.supports_compact_ticks
    seen = []
    run_window(env, env.reset(), torch.zeros(env.n, dtype=torch.int64), "hold4",
               before_step=lambda obs, active: seen.append(obs), compact=True)
    assert len(seen) == 4 and all(isinstance(obs, RawObs) for obs in seen)


def test_summary_edge_norm_diagnostic_detects_wrong_rounding():
    from stgtrain.gpucheck import check_summary_edge_norm

    correct = check_summary_edge_norm(CPU, 256, fused_norm=True)
    wrong = check_summary_edge_norm(CPU, 256, fused_norm=False)
    assert [key for key, *_ in correct] == ["summary_edge_4px", "summary_edge_12px", "summary_edge_24px"]
    assert all(ok and diff == 0 for _, _, _, diff, ok in correct)
    assert all(not ok and diff == 1 for _, _, _, diff, ok in wrong)


def test_window_gae_truncated_bootstrap_uses_elapsed_ticks():
    gamma, lam = 0.9, 0.8
    reward = torch.tensor([[1., 1.]])
    value = torch.tensor([[2., 2.]])
    done = torch.tensor([[3, 0]])
    next_value = torch.tensor([9., 4.])
    discount = gamma ** torch.tensor([[2, 4]])
    adv, _ = gae(reward, value, done, next_value, gamma ** 4, lam ** 4, discount)
    torch.testing.assert_close(adv, torch.tensor([[1 + gamma ** 2 * 2 - 2, 1 + gamma ** 4 * 4 - 2]]))


def test_ppo_counts_decisions_and_world_ticks_separately():
    cfg = small_cfg(env={"num_envs": 2, "warmup_max": 0, "max_frames": 2},
                    ppo={"num_steps": 3})
    cfg["control"] = {"mode": "hold4"}
    images = compile_cards(discover(FIXTURES / "cards"))
    env = EnvWrapper(cfg, images, [stg_rl.Start("example_ring", 0, 2)], CPU, seed=4)
    feat = FEATURIZERS.get("danger_topk_v1")(cfg)
    ppo = PPO(cfg, lambda: MODELS.get("set_attn_v1")(cfg, feat.spec()), CPU)
    rf = RewardFn(cfg)
    tracker = EpisodeTracker(2, CPU, list(rf.terms), 24, 16, 1, 300)
    obs, data, next_value = ppo.rollout(env, feat, rf, tracker, None, env.reset())
    assert data.batch_size == torch.Size([3, 2])
    assert data["world_steps"].tolist() == [[2, 2]] * 3
    assert data["dones"].tolist() == [[3, 3]] * 3
    assert [row["steps"] for row in tracker.pop_finished()] == [2] * 6
    stats = ppo.train_step(data, next_value, iteration=1, num_iterations=1)
    assert torch.isfinite(torch.tensor(stats["v_loss"]))


@pytest.mark.parametrize("mode", ["tap4", "intent6"])
def test_tap_window_bench_and_graph_checks(tmp_path, mode):
    from stgtrain.bench import run_bench
    from stgtrain.gpucheck import check_gae_graph, check_rollout_graphs
    from stgtrain.train import build_components

    cfg = small_cfg(control={"mode": mode}, motor={"enabled": True}, env={"num_envs": 2, "warmup_max": 0, "max_frames": 2},
                    ppo={"num_steps": 3}, model={"name": "set_attn_mq_gru", "joint_sa_layers": 1},
                    featurize={"name": "danger_topk_v8", "k_lasers": 8, "frame": "static", "dt": False},
                    bench={"seconds": 0.03, "num_envs": [2]})
    images, starts, _, feat, factory = build_components(cfg, CPU)
    ppo = PPO(cfg, factory, CPU)
    env = EnvWrapper(cfg, images, starts, CPU, seed=4)
    rf = RewardFn(cfg)
    tracker = EpisodeTracker(env.n, CPU, list(rf.terms), 24, 16, 1, 300)
    _, data, next_value = ppo.rollout(env, feat, rf, tracker, None, env.reset())
    checks = check_rollout_graphs(cfg, images, starts, feat, ppo, CPU)
    assert all(good for *_, good in checks)
    if env.supports_compact_ticks:
        assert {f"summary_edge_{px}px" for px in (4, 12, 24)} <= {key for key, *_ in checks}
    assert check_gae_graph(ppo, data, next_value)[-1]
    out = run_bench(cfg, tmp_path)
    for row in out["results"]:
        # All episodes time out at two ticks; the remaining two are dormant.
        assert row["world_frames"] == row["steps"] * row["num_envs"] * 2


@pytest.mark.skipif(not hasattr(stg_rl.VecEnv, "step_masked_summary"), reason="native summary unavailable")
def test_intent6_mixed_masked_free_matches_full_ticks_and_zeros_free_terms():
    cfg = small_cfg(
        env={"num_envs": 6, "mirror": True, "warmup_max": 0, "max_frames": 23, "hit_extra": [0.0, 1.0]},
        control={"mode": "intent6"},
        model={"name": "set_attn_mq_gru", "joint_sa_layers": 1},
        featurize={"name": "danger_topk_v8", "k_lasers": 8, "frame": "static", "dt": False},
        intent={"name": "mixed_v1", "interval": [4, 10], "mix": {"follow": 0.2, "anchor": 0.3, "free": 0.5}},
        motor={"enabled": True, "hold": [2, 6], "delay": [0, 2], "slow": True},
        reward={"action_source": "request", "mask_free_position_terms": True,
                "terms": {"death": 10.0, "follow_shaping": 1.0, "hold": 0.01, "segment_survived": 10.0,
                          "key_press": -0.001, "quick_change": -0.003, "shift_toggle": -0.003, "edge_hug": -0.02}},
    )
    images = compile_cards(discover(FIXTURES / "cards"))
    starts = [stg_rl.Start("example_ring", 0, 2), stg_rl.Start("example_calm", 0, 2)]
    envs = [EnvWrapper(cfg, images, starts, CPU, seed=7) for _ in range(2)]
    assert all(env.supports_compact_ticks for env in envs)
    obs = [env.reset() for env in envs]
    rf = RewardFn(cfg)
    assert rf.supports_compact_ticks
    trackers = [EpisodeTracker(envs[0].n, CPU, list(rf.terms), 24, 16, 1, 10,
                               window_diagnostics=True, control_mode="intent6") for _ in envs]
    gen = torch.Generator().manual_seed(11)
    finished = []
    for _ in range(18):
        action = torch.randint(0, TAP_ACTIONS, (envs[0].n,), generator=gen)
        results = []
        for i, env in enumerate(envs):
            def on_step(prev, cur, info, mask):
                total, raw = rf(prev, cur, info)
                trackers[i].push(track_active(trackers[i], prev, cur, info, total, raw, mask))
                return total

            results.append(run_window(env, obs[i], action, "intent6", compact=bool(i), gamma=0.995, on_step=on_step))
        obs = [r[0] for r in results]
        torch.testing.assert_close(results[0][1], results[1][1])
        torch.testing.assert_close(results[0][2], results[1][2], atol=0, rtol=0)
        r0, r1 = trackers[0].pop_finished(), trackers[1].pop_finished()
        assert r0 == r1
        finished.extend(r0)
    free_recs = [r for r in finished if r["mode"] == 2]
    pos_recs = [r for r in finished if r["mode"] != 2]
    assert free_recs and pos_recs
    assert all(r["term/follow_shaping"] == 0.0 and r["term/hold"] == 0.0 for r in free_recs)
    assert any(r["term/follow_shaping"] != 0.0 or r["term/hold"] != 0.0 for r in pos_recs)


@pytest.mark.skipif(not hasattr(stg_rl.VecEnv, "step_masked_summary"), reason="native summary unavailable")
def test_hold6_18_actions_quick_frames_12_and_compact_parity():
    from stgtrain.gpucheck import check_rollout_graphs
    from stgtrain.train import build_components

    cfg = small_cfg(
        env={"num_envs": 2, "mirror": False, "warmup_max": 0, "max_frames": 60},
        control={"mode": "hold6"},
        model={"name": "set_attn_mq_gru", "joint_sa_layers": 1},
        featurize={"name": "danger_topk_v8", "k_lasers": 8, "frame": "static", "dt": False},
        intent={"name": "follow_player_v1"},
        motor={"enabled": True, "hold": [2, 6], "delay": [0, 2], "slow": True},
        reward={"action_source": "request", "quick_frames": 12,
                "terms": {"death": 10.0, "follow_shaping": 0.0, "hold": 0.0, "segment_survived": 10.0,
                          "key_press": -0.003, "quick_change": -0.01, "shift_toggle": -0.003, "quick_shift": -0.02, "edge_hug": -0.02}},
        ppo={"num_steps": 3},
    )
    images, starts, _, feat, factory = build_components(cfg, CPU)
    model = factory()
    assert model.actor.out_features == NUM_ACTIONS
    env = EnvWrapper(cfg, images, [stg_rl.Start("example_calm", 0, 2)], CPU, seed=3)
    assert env.supports_compact_ticks
    obs = env.reset()
    rf = RewardFn(cfg)
    # Sequence of 6-frame windows:
    # W0: Left+Shift(15) -> initial start after NEVER hold: 0 quick_change / quick_shift
    # W1: Right(6) -> prev Left held 6 <= 12: 1 quick_change
    # W2: Right(6) -> same dir (held 6..11): 0 quick_change
    # W3: Left+Shift(15) -> prev Right held 12 <= 12: 1 quick_change / quick_shift
    # W4: Left+Shift(15) -> same dir (held 6..11): 0
    # W5: Left+Shift(15) -> same dir (held 12..17): 0
    # W6: Idle(0)  -> prev Left held 18 > 12: 0 quick_change!
    qc_per_window, qs_per_window = [], []
    for act_id in (15, 6, 6, 15, 15, 15, 0):
        hits, shift_hits = [], []
        def on_step(prev, cur, info, mask):
            total, raw = rf(prev, cur, info)
            hits.append(int(raw["quick_change"][0].item()))
            shift_hits.append(int(raw["quick_shift"][0].item()))
            return total
        obs, _, _ = run_window(env, obs, torch.full((2,), act_id, dtype=torch.int64), "hold6",
                               compact=True, gamma=0.995, on_step=on_step)
        qc_per_window.append(sum(hits))
        qs_per_window.append(sum(shift_hits))
    assert qc_per_window == [0, 1, 0, 1, 0, 0, 0]
    assert qs_per_window == [0, 1, 0, 1, 0, 0, 0]

    ppo = PPO(cfg, factory, CPU)
    checks = check_rollout_graphs(cfg, images, starts, feat, ppo, CPU)
    assert all(good for *_, good in checks)
