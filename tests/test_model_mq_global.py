"""MQ4近场与全局逐弹读取的真实特征、模型和PPO接入。"""
from dataclasses import replace

import pytest
import torch

from conftest import FIXTURES, small_cfg
from stgtrain.config import load_config
from stgtrain.registry import FEATURIZERS, MODELS, load_builtins
from test_model_v2 import busy_obs

load_builtins()


def build(k=1024):
    torch.set_num_threads(2)
    cfg = small_cfg(
        env={"bullets_cap": 1024},
        featurize={"name": "danger_topk_global", "frame": "static", "dt": False,
                   "k_bullets": 64, "k_lasers": 8, "k_global_bullets": k},
        model={"name": "set_attn_mq_global", "d": 64, "heads": 4, "trunk": 256,
               "joint_sa_layers": 1, "readout_queries": 4, "readout_sa_layers": 1,
               "global_input_d": 16, "global_queries": 32, "fusion_layers": 2},
    )
    feat = FEATURIZERS.get(cfg["featurize"]["name"])(cfg)
    torch.manual_seed(4)
    net = MODELS.get(cfg["model"]["name"])(cfg, feat.spec())
    return cfg, feat, net


def observation():
    obs = busy_obs(n=2)
    obs.bullets = torch.nn.functional.pad(obs.bullets, (0, 0, 0, 1024 - obs.bullets.shape[1]))
    obs.bullets_mask = torch.nn.functional.pad(obs.bullets_mask, (0, 1024 - obs.bullets_mask.shape[1]))
    obs.laser_start_len = torch.full_like(obs.lasers_mask, 400, dtype=torch.float32)
    return obs


def test_full_architecture_parameters_and_training_templates():
    _, feat, net = build()
    assert sum(p.numel() for p in net.parameters()) == 960291
    assert net.trunk[0].in_features == 2560
    assert net.requires() == feat.spec()
    assert "density" not in feat.spec()
    assert not any(isinstance(m, torch.nn.Conv2d) for m in net.modules())
    baseline = load_config("configs/exp-full-pretrain-mq4-free.toml")
    for path, k in (("configs/exp-full-pretrain-mq-global.toml", 1024),
                    ("configs/perf-mq-global-512.toml", 512)):
        cfg = load_config(path)
        assert cfg["featurize"]["k_global_bullets"] == k
        for section in baseline.keys() - {"model", "featurize"}:
            assert cfg[section] == baseline[section]


@pytest.mark.parametrize("k", [512, 1024])
def test_features_preserve_scales_include_near_and_ignore_raw_padding(k, monkeypatch):
    _, feat, _ = build(k)
    obs = observation()
    # This fails if the inherited path still computes a density grid.
    monkeypatch.setattr(feat, "_density", lambda *args: pytest.fail("density computed"))
    clean = feat(obs)
    assert clean.keys() == feat.spec().keys()
    assert clean["global_bullets"].shape == (2, k, 5)
    assert clean["global_bullets_mask"].sum(1).tolist() == [9, 9]
    if k == 1024:
        expected = torch.tensor([-45 / 192, -90 / 192, 0, 2 / 8, 2 / 8])
        torch.testing.assert_close(clean["global_bullets"][0, 0], expected)
    near = clean["bullets"][0, clean["bullets_mask"][0]]
    glob = clean["global_bullets"][0, clean["global_bullets_mask"][0]]
    assert all(((glob - row).abs().amax(-1) < 1e-6).any() for row in near)
    dirty = replace(obs,
        bullets=torch.where(obs.bullets_mask[..., None], obs.bullets, float("nan")),
        enemies=torch.where(obs.enemies_mask[..., None], obs.enemies, float("nan")),
        lasers=torch.where(obs.lasers_mask[..., None], obs.lasers, float("nan")))
    for name, tensor in feat(dirty).items():
        torch.testing.assert_close(tensor, clean[name])


def test_512_selects_edge_distance_from_unsorted_raw_table():
    _, feat, _ = build(512)
    obs = observation()
    obs.bullets_mask[:] = True
    obs.bullets.zero_()
    obs.bullets[..., 0] = torch.arange(1024, 0, -1)
    obs.bullets[..., 1] = obs.player_xy[:, None, 1]
    obs.bullets[..., 4] = 2
    # Far centre, large radius: edge distance makes this the closest row.
    obs.bullets[:, 0, 4] = 2048
    f = feat(obs)
    expected_x = torch.cat([torch.tensor([1024.0]), torch.arange(1.0, 512.0)])
    torch.testing.assert_close(f["global_bullets"][0, :, 0].sort().values,
                               ((expected_x - 5) / 192).sort().values)


@pytest.mark.parametrize("empty", [False, True])
def test_model_is_finite_and_padding_and_set_order_do_not_leak(empty):
    _, feat, net = build()
    f = feat(observation())
    entities = ("bullets", "lasers", "enemies", "global_bullets")
    if empty:
        for name in entities:
            f[name + "_mask"][:] = False
    expected = net(f)
    assert expected[0].shape == (2, 18) and expected[1].shape == (2,)
    g = dict(f)
    for name in entities:
        mask = f[name + "_mask"]
        g[name] = torch.where(mask[..., None], f[name], float("nan"))
    for a, b in zip(expected, net(g)):
        assert torch.isfinite(b).all()
        torch.testing.assert_close(a, b)
    for name in entities:
        perm = torch.arange(f[name].shape[1] - 1, -1, -1)
        g[name], g[name + "_mask"] = g[name][:, perm], f[name + "_mask"][:, perm]
    for a, b in zip(expected, net(g)):
        torch.testing.assert_close(a, b, atol=1e-5, rtol=1e-5)


@pytest.mark.parametrize("amp", [False, True])
def test_gradients_and_checkpoint_round_trip(amp, tmp_path):
    cfg, feat, net = build()
    f = feat(observation())
    with torch.autocast("cpu", dtype=torch.bfloat16, enabled=amp):
        logits, value = net(f)
    (logits.logsumexp(-1).sum() + value.sum()).backward()
    for name, p in net.named_parameters():
        assert p.grad is not None and torch.isfinite(p.grad).all(), name
        if p.ndim > 1:
            assert p.grad.abs().sum() > 0, name
    assert (net.global_readout.seeds.grad.abs().sum(-1) > 0).all()
    path = tmp_path / "model.pt"
    torch.save(net.state_dict(), path)
    restored = MODELS.get(cfg["model"]["name"])(cfg, feat.spec())
    restored.load_state_dict(torch.load(path, weights_only=True), strict=True)
    for a, b in zip(net(f), restored(f)):
        torch.testing.assert_close(a, b, atol=0, rtol=0)


@pytest.mark.parametrize("amp", ["none", "bf16"])
@pytest.mark.parametrize("reorder", [False, True])
def test_actual_cpu_ppo_rollout_and_update_without_density(amp, reorder):
    import stg_rl
    from stgtrain.cards import compile_cards, discover
    from stgtrain.envwrap import EnvWrapper
    from stgtrain.episodes import EpisodeTracker
    from stgtrain.ppo import PPO
    from stgtrain.reward import RewardFn

    cfg, feat, _ = build(512)
    cfg["env"]["cards_dir"] = str(FIXTURES / "laser_cards")
    cfg["ppo"]["num_steps"] = 2
    cfg["ppo"]["amp"] = amp
    images = compile_cards(discover(cfg["env"]["cards_dir"]))
    cpu = torch.device("cpu")
    env = EnvWrapper(cfg, images, [stg_rl.Start(next(iter(images)), 0, 2)], cpu, seed=4)
    def factory():
        net = MODELS.get(cfg["model"]["name"])(cfg, feat.spec())
        net.global_readout.reorder_kv = reorder
        return net

    ppo = PPO(cfg, factory, cpu)
    reward = RewardFn(cfg)
    tracker = EpisodeTracker(env.n, cpu, list(reward.terms), 24.0, 16.0, 1, 300)
    _, container, nv = ppo.rollout(env, feat, reward, tracker, None, env.reset())
    assert "density" not in container["feats"]
    assert container["feats", "global_bullets"].shape == (2, 8, 512, 5)
    assert container["feats", "global_bullets"].dtype == (torch.bfloat16 if amp == "bf16" else torch.float32)
    assert container["feats", "bullets"].dtype == torch.float32
    before = ppo.agent.model.actor.weight.detach().clone()
    stats = ppo.train_step(container, nv, iteration=1, num_iterations=2)
    assert stats["pg_loss"] == stats["pg_loss"]
    assert not torch.equal(before, ppo.agent.model.actor.weight)


def test_bf16_global_cache_preserves_amp_outputs_and_gradients():
    _, feat, net = build()
    f = feat(observation())
    f["global_bullets"] = torch.randn_like(f["global_bullets"])
    f["global_bullets_mask"] = torch.rand_like(f["global_bullets_mask"], dtype=torch.float32) > 0.25
    cached = {**f, "global_bullets": f["global_bullets"].bfloat16()}
    outputs, gradients = [], []
    for inputs in (f, cached):
        with torch.autocast("cpu", dtype=torch.bfloat16):
            logits, value = net(inputs)
        outputs.append((logits, value))
        gradients.append(torch.autograd.grad(logits.float().logsumexp(-1).sum() + value.float().sum(),
                                             tuple(net.parameters())))
    for a, b in zip(outputs[0] + gradients[0], outputs[1] + gradients[1]):
        torch.testing.assert_close(a, b, atol=0, rtol=0)


def test_reordered_global_readout_matches_projected_keys_and_values():
    from stgtrain.models.set_attn_mq import MultiQueryReadout

    torch.manual_seed(27)
    ref = MultiQueryReadout(64, 4, 32, 0, input_d=16).double()
    got = MultiQueryReadout(64, 4, 32, 0, input_d=16, reorder_kv=True).double()
    with torch.no_grad():
        ref.kv.bias.normal_(0, 0.15)
        ref.ln_kv.bias.normal_(0, 0.15)
    got.load_state_dict(ref.state_dict(), strict=True)
    mask = torch.rand(3, 37) > 0.3
    mask[0] = False
    mask[1] = True
    x = torch.randn(3, 37, 16, dtype=torch.float64)
    x = torch.where(mask[..., None], x, float("nan"))
    ctx = torch.randn(3, 64, dtype=torch.float64)
    probe = torch.randn(3, 32, 64, dtype=torch.float64)
    outputs, gradients = [], []
    for net in (ref, got):
        xx, cc = x.clone().requires_grad_(), ctx.clone().requires_grad_()
        out = net(xx, mask, cc)
        outputs.append(out)
        gradients.append(torch.autograd.grad((out * probe).sum(), (xx, cc, *net.parameters())))
    for a, b in zip((outputs[0], *gradients[0]), (outputs[1], *gradients[1])):
        torch.testing.assert_close(a, b, atol=1e-10, rtol=1e-10)


@pytest.mark.parametrize("gru_layer_norm", [False, True])
def test_global_gru_sequence_mask_and_gradient(gru_layer_norm):
    cfg, feat, old = build()
    cfg["model"].update(name="set_attn_mq_global_gru", gru_layer_norm=gru_layer_norm,
                        readout_null=True)
    torch.manual_seed(4)
    net = MODELS.get(cfg["model"]["name"])(cfg, feat.spec())
    assert net.requires() == feat.spec()
    assert not any(isinstance(m, torch.nn.Conv2d) for m in net.modules())
    assert net.gru.input_size == 256 and net.gru.hidden_size == 128
    assert net.actor.in_features == net.critic.in_features == 384
    assert net.global_readout.seeds.shape == (32, 64)
    assert net.global_readout.null_key is None
    assert net.readout.null_key.shape == (4, 16)
    # The encoder's persisted tensors and initialization are unchanged from FF Global.
    for name, param in old.state_dict().items():
        if not name.startswith(("actor.", "critic.")):
            torch.testing.assert_close(param, net.state_dict()[name], atol=0, rtol=0)

    frame = feat(observation())
    frames = {key: torch.stack([value, value, value]) for key, value in frame.items()}
    frames["player"][1:] += 0.25
    for name in ("bullets", "lasers", "enemies", "global_bullets"):
        mask = frames[name + "_mask"]
        mask[1, 0] = False  # Completely empty scene in one environment.
        frames[name] = torch.where(mask[..., None], frames[name], float("nan"))
    state = torch.randn(2, 128, requires_grad=True)
    starts = torch.tensor([[False, False], [True, False], [False, False]])
    logits, values, final_state = net.forward_sequence(frames, state, starts)
    assert logits.shape == (3, 2, 18) and values.shape == (3, 2)
    assert final_state.dtype == torch.float32
    assert all(torch.isfinite(x).all() for x in (logits, values, final_state))
    step_state = state.detach()
    for t, reset in enumerate(starts):
        step_state = torch.where(reset[:, None], 0.0, step_state)
        sl, sv, step_state = net.forward_step({k: v[t] for k, v in frames.items()}, step_state)
        torch.testing.assert_close(logits[t], sl, atol=1e-5, rtol=1e-5)
        torch.testing.assert_close(values[t], sv, atol=1e-5, rtol=1e-5)
    torch.testing.assert_close(final_state, step_state, atol=1e-5, rtol=1e-5)
    (logits[-1].logsumexp(-1).sum() + values[-1].sum()).backward()
    assert torch.count_nonzero(state.grad[0]) == 0
    assert torch.count_nonzero(state.grad[1]) > 0
    for param in (net.global_readout.seeds, net.global_bullets.phi[0].weight,
                  net.readout.null_key, net.gru.weight_hh):
        assert torch.isfinite(param.grad).all() and param.grad.abs().sum() > 0
