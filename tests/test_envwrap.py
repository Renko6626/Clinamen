import numpy as np
import pytest
import stg_rl
import torch
from stgagent import consts as C

from conftest import FIXTURES, small_cfg
from stgtrain.cards import compile_cards, discover
from stgtrain.config import dump_toml, load_config
from stgtrain.envwrap import EnvWrapper, _fx
from stgtrain.registry import load_builtins

load_builtins()
CPU = torch.device("cpu")
IMAGES = compile_cards(discover(FIXTURES / "cards"))


def ring(seed=1, mirror=False, **env):
    cfg = small_cfg(env={"mirror": mirror, **env})
    return EnvWrapper(cfg, IMAGES, [stg_rl.Start("example_ring", 0, 2)], CPU, seed=seed)


def fx_col(u8: np.ndarray, off: int) -> np.ndarray:
    return np.frombuffer(np.ascontiguousarray(u8[..., off:off + 4]).tobytes(), "<i4").astype(np.float64) / 65536


def still(n):
    return torch.zeros(n, dtype=torch.int64)


def test_reset_shapes():
    w = ring()
    o = w.reset()
    assert o.player_xy.shape == (8, 2) and o.bullets.shape == (8, 256, 5) and o.bullets_mask.shape == (8, 256)
    assert o.enemies.shape == (8, 256, 6) and o.enemies_mask.shape == (8, 256) and o.target_xy.shape == (8, 2)
    assert (o.player_xy[:, 0].abs() <= 192).all() and (o.player_xy[:, 1] <= 448).all()
    assert torch.allclose(o.target_xy, w.intent.target)


@pytest.mark.parametrize("override,shooting_enabled", [(None, True), (True, True), (False, True), (False, False)])
def test_enemy_invulnerability_uses_card_default_or_run_override(tmp_path, override, shooting_enabled):
    cards_dir = tmp_path / "cards"
    for card_name in ("default_shielded", "vulnerable"):
        card = cards_dir / card_name
        card.mkdir(parents=True)
        (card / "main.ecl").write_text("""
async sub target() { loop { wait(1); } }
sub main() { _ = spawn_enemy(0.0fx, 340.0fx, 1, 0, 0, 0, target); loop { wait(1); } }
""", encoding="utf-8")
    (cards_dir / "default_shielded" / "meta.toml").write_text(
        "force_enemy_invulnerable_by_default = true\n", encoding="utf-8")
    env_config = {"warmup_max": 0, "shooting_enabled": shooting_enabled}
    if override is not None:
        env_config["force_enemy_invulnerable"] = override
    snapshot = tmp_path / "config.toml"
    dump_toml(small_cfg(env=env_config), snapshot)
    cfg = load_config(snapshot)
    assert cfg["env"].get("force_enemy_invulnerable") is override
    assert ("force_enemy_invulnerable" in cfg["env"]) == (override is not None)

    images = compile_cards(discover(cards_dir))
    starts = [stg_rl.Start(name) for name in images]
    groups = [({start.image: images[start.image]}, start) for start in starts]
    expected = torch.tensor([False, True] if override is None else [not override, not override])
    expected &= shooting_enabled
    killed = stg_rl.EVENT_COLUMNS.index("enemies_killed")
    for env in (EnvWrapper(cfg, images, starts, CPU, seed=5),
                EnvWrapper(cfg, {}, [], CPU, seed=5, num_envs=1, groups=groups)):
        env.reset()
        observed = torch.zeros(env.n, dtype=torch.bool)
        for _ in range(16):
            _, info = env.step(still(env.n))
            observed |= info.events[:, killed] > 0
            assert ((info.buttons & C.BTN_SHOT) != 0).eq(shooting_enabled).all()
        start_indices = env.buf["start_index"].long()
        assert set(start_indices.tolist()) == {0, 1}
        assert torch.equal(observed, expected[start_indices])


def test_decode_matches_raw_buffers():
    w = ring()
    w.reset()
    for _ in range(200):
        o, _ = w.step(still(8))
    p = w.buf["player"].numpy()
    x_off = stg_rl.OFFSETS["player"]["x"][0]
    assert np.allclose(o.player_xy[:, 0].numpy(), fx_col(p, x_off))
    rows, offs = w.buf["bullets"].numpy(), w.buf["bullets_offsets"].numpy()
    assert offs[-1] > 0, "200 帧后场上应有弹"
    bo = stg_rl.OFFSETS["bullets"]
    for i in range(8):
        r = rows[offs[i]:offs[i + 1]]
        k = len(r)
        if w._compact_bullets:
            fields = r.view("<i4").reshape(k, 6)
            assert np.allclose(o.bullets[i, :k].numpy(), fields[:, :5] / 65536)
            assert o.bullets_mask[i, :k].numpy().tolist() == (fields[:, 5] != 0).tolist()
        else:
            assert np.allclose(o.bullets[i, :k, 0].numpy(), fx_col(r, bo["x"][0]))
            assert np.allclose(o.bullets[i, :k, 4].numpy(), fx_col(r, bo["radius"][0]))
            assert o.bullets_mask[i, :k].numpy().tolist() == ((r[:, bo["flags"][0]] & 1) != 0).tolist()
        assert not o.bullets_mask[i, k:].any()
    assert (o.enemies_mask.sum(1) >= 1).all(), "boss 本体可碰撞"


@pytest.mark.skipif(getattr(stg_rl, "COMPACT_BULLET_STRIDE", None) != 24, reason="new engine required")
@pytest.mark.parametrize("intent", ["mixed_v1", "boss_or_free_v1"])
@pytest.mark.parametrize("device", [CPU, pytest.param(torch.device("cuda"), marks=pytest.mark.skipif(
    not torch.cuda.is_available(), reason="CUDA required"))])
def test_compact_bullets_match_legacy_observations_and_rewards(intent, device):
    from dataclasses import fields
    from stgtrain.reward import RewardFn

    cfg = small_cfg(env={"mirror": True, "warmup_max": 0, "max_frames": 120},
                    intent={"name": intent},
                    featurize={"target_valid": True})
    starts = [stg_rl.Start("example_ring", 0, 2)]
    a = EnvWrapper(cfg, IMAGES, starts, device, seed=17, compact_bullets=False)
    b = EnvWrapper(cfg, IMAGES, starts, device, seed=17)
    assert a.buf["bullets"].shape[1] == stg_rl.STRIDES["bullets"]
    assert b.buf["bullets"].shape[1] == 24
    reward = RewardFn(cfg)

    def compare(x, y):
        for f in fields(x):
            px, py = getattr(x, f.name), getattr(y, f.name)
            assert px is None and py is None or torch.equal(px, py), f.name

    oa, ob = a.reset(), b.reset()
    compare(oa, ob)
    gen = torch.Generator().manual_seed(2)
    seen_bullets = seen_done = False
    for _ in range(170):
        actions = torch.randint(0, 18, (a.n,), generator=gen).to(device)
        active = (torch.rand(a.n, generator=gen) > 0.2).to(device)
        na, ia = a.step(actions, active=active)
        nb, ib = b.step(actions, active=active)
        compare(na, nb)
        compare(ia, ib)
        ra, pa = reward(oa, na, ia)
        rb, pb = reward(ob, nb, ib)
        assert torch.equal(ra, rb)
        assert all(torch.equal(pa[k], pb[k]) for k in pa)
        seen_bullets |= bool(na.bullets_mask.any())
        seen_done |= bool(ia.done.any())
        oa, ob = na, nb
    assert seen_bullets and seen_done


def test_mirror_flips_x_consistently():
    a, b = ring(seed=5, mirror=False), ring(seed=5, mirror=True)
    a.reset()
    b.reset()
    for _ in range(120):
        oa, _ = a.step(still(8))  # 方向 0 在镜像下不变 ⇒ 两边物理输入相同
        ob, _ = b.step(still(8))
    s = torch.where(b.mirrored, -1.0, 1.0)
    assert b.mirrored.any() and (~b.mirrored).any(), "种子 5 下 8 个 env 应两种都有"
    assert torch.allclose(ob.player_xy[:, 0], s * oa.player_xy[:, 0])
    assert torch.allclose(ob.player_xy[:, 1], oa.player_xy[:, 1])
    assert torch.allclose(ob.target_xy[:, 0], s * oa.target_xy[:, 0])
    assert torch.allclose(ob.bullets[..., 0], s[:, None] * oa.bullets[..., 0])
    assert torch.allclose(ob.bullets[..., 2], s[:, None] * oa.bullets[..., 2])


def test_actions_are_mirrored_before_sending():
    w = ring(mirror=False)
    w.reset()
    right = torch.full((8,), 6, dtype=torch.int64)
    w.mirrored[:4] = True
    _, info = w.step(right)
    assert info.buttons[:4].eq(C.BTN_LEFT | C.BTN_SHOT).all()
    assert info.buttons[4:].eq(C.BTN_RIGHT | C.BTN_SHOT).all()
    _, info2 = w.step(right)
    assert torch.equal(info2.prev_buttons, info.buttons)


def test_done_resets_per_env_state():
    cfg = small_cfg(env={"mirror": True, "warmup_max": 0})
    w = EnvWrapper(cfg, IMAGES, [stg_rl.Start("example_calm", 0, 2)], CPU, seed=2)
    w.reset()
    for _ in range(400):
        _, info = w.step(torch.full((8,), 10, dtype=torch.int64))  # 一直按下：贴底，远离 (0,100) 的 boss 本体，不会撞死
        if (info.done == 2).all():
            break
    else:
        pytest.fail("静场卡 300 帧应以 done=2 收段")
    assert (info.ep_frames > 250).all()
    assert w.prev_buttons.eq(0).all(), "新局首步的上一帧按键清零"
    assert not info.refreshed.any(), "结束的 env 本步不算刷新"
    assert (w.intent.countdown >= 120).all()


def test_same_seed_is_deterministic():
    a, b = ring(seed=11, mirror=True), ring(seed=11, mirror=True)
    oa, ob = a.reset(), b.reset()
    g = torch.Generator().manual_seed(0)
    for _ in range(60):
        act = torch.randint(0, 18, (8,), generator=g)
        oa, ia = a.step(act)
        ob, ib = b.step(act)
    for f in ("player_xy", "bullets", "bullets_mask", "enemies", "target_xy"):
        assert torch.equal(getattr(oa, f), getattr(ob, f)), f
    assert torch.equal(ia.done, ib.done)


def test_fx_decodes_row_strides_not_divisible_by_4():
    """_fx 直测。bullets 表行跨步 = 30 不被 4 整除：切片 (k,4) 在 k==1 时仍是 PyTorch 眼中的
    “连续”张量（size-1 维的步长被忽略），旧实现 `.contiguous().view(int32)` 会抛 stride 错误。
    覆盖 (0,30)/(1,30)/(3,30)/(1,36)/(2,256,38)；单行用例取 (5,30) 的 `[:1]` 切片。
    另测 off=22（bullets `radius` 真实偏移，非 4 对齐）：`contiguous()` 对 size-1 / 空张量是 no-op，
    只压平不归零偏移仍会在空/单行时崩溃。"""
    rng = np.random.default_rng(20240521)

    def probe(shape, off, source_shape=None):
        src = source_shape if source_shape is not None else shape
        u8 = rng.integers(0, 256, size=src, dtype=np.uint8)
        vals = rng.integers(-(2**31), 2**31, size=src[:-1], dtype=np.int64).astype("<i4")
        u8[..., off:off + 4] = np.frombuffer(vals.tobytes(), dtype=np.uint8).reshape(src[:-1] + (4,))
        return (u8[:1] if source_shape is not None else u8), off

    cases = [
        ("(0,30) 空表 off=4", probe((0, 30), 4)),
        ("(0,30) 空表 off=22", probe((0, 30), 22)),
        ("(1,30) 单行切片 off=4", probe((1, 30), 4, source_shape=(5, 30))),
        ("(1,30) 单行切片 off=22", probe((1, 30), 22, source_shape=(5, 30))),
        ("(3,30) 多行 off=4", probe((3, 30), 4)),
        ("(1,36) 跨步整除 off=4", probe((1, 36), 4)),
        ("(2,256,38) 多维 off=4", probe((2, 256, 38), 4)),
    ]
    for name, (u8, off) in cases:
        want = (np.frombuffer(np.ascontiguousarray(u8[..., off:off + 4]).tobytes(), "<i4")
                .astype(np.float64) / 65536).reshape(u8.shape[:-1])
        got = _fx(torch.from_numpy(u8), off).numpy()
        assert got.shape == u8.shape[:-1], name
        assert np.array_equal(got, want.astype(np.float32)), name


def test_prev_action_tracks_agent_frame_and_resets():
    w = ring(mirror=False)
    obs = w.reset()
    assert obs.prev_action.eq(0).all()
    w.mirrored[:4] = True
    ids = torch.tensor([6, 7, 2, 0, 6, 7, 2, 0], dtype=torch.int64)
    obs, info = w.step(ids)
    assert torch.equal(obs.prev_action, ids), "记智能体坐标系的动作 id（镜像前），不是发给游戏的按键"
    obs, info = w.step(torch.zeros(8, dtype=torch.int64))
    assert obs.prev_action.eq(0).all()


def test_prev_action_cleared_on_episode_end():
    cfg = small_cfg(env={"mirror": True, "warmup_max": 0})
    w = EnvWrapper(cfg, IMAGES, [stg_rl.Start("example_calm", 0, 2)], CPU, seed=2)
    w.reset()
    for _ in range(400):
        obs, info = w.step(torch.full((8,), 10, dtype=torch.int64))
        if (info.done == 2).all():
            break
    assert obs.prev_action.eq(0).all()


def test_reported_intent_mode_is_the_finished_episode_not_the_next_one():
    """局结束那一步，StepInfo.intent_mode 必须是**刚结束那局**的档。

    intent.reset(ended) 会给结束的 env 抽下一局的模式；晚读一步就把统计全打乱——
    三档独立抽样时，分组等于随机切一刀，三档指标会一模一样（实验 I 踩过这个坑）。
    """
    w = ring(max_frames=3)                      # 3 帧一局，保证很快有 ended
    w.reset()

    class Stub:                                  # 模式每次 reset 都翻面，便于分辨读的是哪一边
        def __init__(self, n):
            self.mode = torch.zeros(n, dtype=torch.int64)
            self.target = torch.zeros(n, 2)
        def reset(self, mask):
            self.mode = torch.where(mask, 1 - self.mode, self.mode)
        def reset_all(self):
            pass
        def advance(self, frames, active):
            return torch.zeros_like(active)

    w.intent = Stub(w.n)
    seen_ended = False
    for _ in range(12):
        _, info = w.step(still(w.n))
        ended = info.done != 0
        if ended.any():
            seen_ended = True
            # 结束的那些 env：报的必须是翻面**之前**的值，而不是 intent 当前持有的新值
            assert torch.equal(info.intent_mode[ended], 1 - w.intent.mode[ended])
    assert seen_ended, "没等到任何一局结束，测试没押到东西"


H2D_SUBPHASES = {"h2d_copy_s", "h2d_state_s", "h2d_bullets_s", "h2d_enemies_s", "h2d_finish_s"}


def test_step_reports_h2d_subphases_and_counts():
    from stgtrain.perf import PhaseTimer

    w = ring()
    w.reset()
    timer = PhaseTimer(sync_every=1, device=CPU)
    timer.start_iteration(1)
    w.step(still(w.n), timer)
    row = timer.pop_iteration()
    assert H2D_SUBPHASES <= row.keys()
    assert {"env_step_s", "env_step_d2h_s", "env_step_full_s", "h2d_bytes_mean"} <= row.keys()
    assert row["env_step_s"] >= row["env_step_d2h_s"] + row["env_step_full_s"]
    assert {"bullet_rows_mean", "bullet_rows_max", "bullets_env_max_max", "enemies_max_mean", "enemies_max_max"} <= row.keys()
    assert row["enemies_max_max"] <= stg_rl.ENEMIES_CAP


@pytest.mark.parametrize("device", [CPU, pytest.param(torch.device("cuda"), marks=pytest.mark.skipif(
    not torch.cuda.is_available(), reason="CUDA required"))])
@pytest.mark.parametrize("key,widths", [("enemies", (16, 64, 32, stg_rl.ENEMIES_CAP, 16)),
                                        ("lasers", (8, 32, 16, stg_rl.LASERS_CAP, 8))])
def test_sparse_entity_rows_preserve_live_bytes_and_decoded_observations(device, key, widths):
    w = EnvWrapper(small_cfg(), IMAGES, [stg_rl.Start("example_ring", 0, 2)], device, seed=1)
    w.reset()
    if device.type == "cuda":
        torch.cuda.current_stream(device).synchronize()
    table, counts = w.buf[key], w.buf[f"{key}_count"]
    for width in (*widths, 0):
        # One env reaches the bucket width; all others have few live rows.
        # Stale rows contain distinct synthetic bytes and must be masked out.
        table.random_(0, 256)
        counts.zero_()
        if width:
            counts[0] = width
            counts[1] = 1
        bucket = width or widths[0]
        expected = table[:, :bucket].clone()
        live = torch.arange(bucket)[None, :] < counts[:, None]
        m = int(counts.sum())
        # Exercise the same packing/materialization on CPU when CUDA is absent.
        actual, nbytes, ncopies = w._copy_sparse_entity_rows(key, bucket, counts.numpy(), m)
        if device.type == "cuda":
            # Match step's blocking D2H before reusing the staging buffers.
            torch.cuda.current_stream(device).synchronize()
            actual, nbytes, ncopies = w._copy_entity_rows(key, bucket)
        native_slots = (torch.arange(w.n)[:, None] * table.shape[1] + torch.arange(bucket))[live]
        assert torch.equal(actual.slots.cpu(), native_slots)
        assert torch.equal(actual.rows.cpu(), expected[live])
        assert nbytes == m * (table.shape[-1] + 8)
        assert ncopies == int(m > 0)
        from stgtrain.perf import PhaseTimer
        timer = PhaseTimer(1, device)
        timer.start_iteration(1)
        raw = w._copy_small(compact=False)
        if w._small_slab is None:
            small_bytes = sum(t.numel() * t.element_size() for t in raw.values())
            small_copies = len(raw)
        else:
            small_bytes, small_copies = w._small_slab.full_end, 1
        raw[key] = actual
        w._record_copy(timer, raw, compact=False, entity_transfers={key: (nbytes, ncopies)})
        profile = timer.pop_iteration()
        assert profile["h2d_bytes_mean"] == small_bytes + nbytes
        assert profile["h2d_copies_mean"] == small_copies + ncopies
        count_dev = counts.to(device)
        if key == "enemies":
            dense_result = w._decode_enemies(expected.to(device), count_dev, width)
            sparse_result = w._decode_enemies(actual, count_dev, width)
        else:
            dense_result = w._decode_lasers(expected.to(device), count_dev, width)
            sparse_result = w._decode_lasers(actual, count_dev, width)
        assert all(torch.equal(a, b) for a, b in zip(dense_result, sparse_result))
        # Dense fallback copies unchanged rows directly rather than repacking.
        counts.fill_(bucket)
        dense, nbytes, ncopies = w._copy_entity_rows(key, bucket)
        assert torch.equal(dense.cpu()[:, :bucket], expected)
        assert nbytes == (table.numel() if device.type == "cuda" else expected.numel())
        assert ncopies == 1


def test_small_obs_slab_matches_native_independent_buffers():
    from stgtrain.envwrap import _SmallObsSlab, _SMALL_KEYS

    n, cap = 3, 256  # odd n exercises alignment padding after done
    plain = stg_rl.alloc_buffers(n, cap, backend="torch", pin=False)
    grouped = stg_rl.alloc_buffers(n, cap, backend="torch", pin=False)
    slab = _SmallObsSlab(grouped, n, pin=False)
    starts = [stg_rl.Start("example_ring", 0, 2)]
    a = stg_rl.VecEnv(n, 1, IMAGES, starts, buffers=plain, bullets_cap=cap, seed=13)
    b = stg_rl.VecEnv(n, 1, IMAGES, starts, buffers=grouped, bullets_cap=cap, seed=13)
    a.reset()
    b.reset()
    near = torch.empty(n)
    mask = torch.tensor([True, False, True])
    for compact in (False, True, True, False):
        if compact:
            a.step_masked_summary(still(n), mask, near)
            b.step_masked_summary(still(n), mask, slab.near_edge)
        else:
            a.step_masked(still(n), mask)
            b.step_masked(still(n), mask)
        # Model the transfer with one CPU clone, then reconstruct typed views.
        host = slab.slab if compact else slab.slab[:slab.full_end]
        copied = slab.views(host.clone(), compact=compact)
        assert copied.keys() == set(_SMALL_KEYS) | ({"near_edge"} if compact else set())
        for key in _SMALL_KEYS:
            assert torch.equal(plain[key], copied[key]), key
        if compact:
            assert torch.equal(near, copied["near_edge"])


def test_step_outputs_identical_with_and_without_timer():
    """计时只加了同步边界、把设备拷贝挪到了最前面；观测必须逐位不变。"""
    from stgtrain.perf import PhaseTimer

    a, b = ring(seed=3, mirror=True), ring(seed=3, mirror=True)
    a.reset(), b.reset()
    timer = PhaseTimer(sync_every=1, device=CPU)
    for _ in range(20):
        timer.start_iteration(1)
        oa, ia = a.step(still(a.n))
        ob, ib = b.step(still(b.n), timer)
        timer.pop_iteration()
        for f in ("player_xy", "bullets", "bullets_mask", "enemies", "enemies_mask", "target_xy", "dir_held"):
            assert torch.equal(getattr(oa, f), getattr(ob, f)), f
        assert torch.equal(ia.done, ib.done) and torch.equal(ia.refreshed, ib.refreshed)


# ---- 敌人表只处理到 emax 的分档宽度（2026-09-24）----

def enemy_rows(n, rows_per_env):
    """手搓 [n, ENEMIES_CAP, STRIDE] 敌人字节表。
    rows_per_env[i] = [(id, x, y, hit_w, collidable[, vx, vy]), ...]（vx/vy 缺省为 0）。"""
    stride = stg_rl.STRIDES["enemies"]
    t = torch.zeros(n, stg_rl.ENEMIES_CAP, stride, dtype=torch.uint8)
    off = lambda f: stg_rl.OFFSETS["enemies"][f][0]   # noqa: E731

    def put(i, j, o, v, width):
        t[i, j, o:o + width] = torch.tensor(list(int(v).to_bytes(width, "little", signed=width == 4 and v < 0)),
                                            dtype=torch.uint8)

    for i, rows in enumerate(rows_per_env):
        for j, row in enumerate(rows):
            eid, x, y, r, coll = row[:5]
            vx, vy = (row[5], row[6]) if len(row) > 5 else (0.0, 0.0)
            put(i, j, off("x"), int(x * 65536), 4)
            put(i, j, off("y"), int(y * 65536), 4)
            put(i, j, off("hit_w"), int(r * 65536), 4)
            put(i, j, off("flags"), 0x10 if coll else 0, 2)
            put(i, j, off("id"), eid, 4)
            put(i, j, off("vx"), int(vx * 65536), 4)
            put(i, j, off("vy"), int(vy * 65536), 4)
    return t


def test_enemy_velocity_read_from_engine_fields_and_mirrored():
    """敌人 vx/vy 直接取 Tier 0 字段（Q16.16），镜像 env 的 vx 取负、vy 不变（Review Focus 5）。"""
    w = ring(mirror=False)
    n = w.n
    t = enemy_rows(n, [[(11, 10.0, 20.0, 8.0, True, 1.5, -0.25)]] * n)
    enemies, emask = w._decode_enemies(t, torch.full((n,), 1, dtype=torch.int32), 1)
    assert enemies[:, 0, 4:6].tolist() == [[1.5, -0.25]] * n
    assert emask[:, 0].all()
    # 镜像在 _decode 里做：直接走一次完整 step，看镜像 env 的符号
    w2 = ring(mirror=False)
    w2.reset()
    w2.mirrored[:] = torch.arange(w2.n) % 2 == 1
    raw = w2._copy_in()
    raw["enemies"] = enemy_rows(w2.n, [[(11, 10.0, 20.0, 8.0, True, 1.5, -0.25)]] * w2.n)
    raw["enemies_count"] = torch.full((w2.n,), 1, dtype=torch.int32)
    raw["emax"] = 1
    obs = w2._decode(raw)
    assert obs.enemies[0, 0, 4:6].tolist() == [1.5, -0.25]
    assert obs.enemies[1, 0, 4:6].tolist() == [-1.5, -0.25]


def test_enemy_width_buckets():
    from stgtrain.envwrap import enemy_width

    assert [enemy_width(e) for e in (0, 1, 16, 17, 54, 61, 64, 65, 200, 256)] == \
        [16, 16, 16, 32, 64, 64, 64, 128, 256, 256]


def test_stale_enemy_rows_never_match_and_are_zeroed():
    """Rust 只覆写前 count 行，后面是以前的陈旧行（id 非零，vx/vy 可能也非零）。速度直接读字段，
    不再靠匹配上一帧；这里只验 count 之后的陈旧行（含速度）被清零、掩码只覆盖前 count 行。"""
    w = ring()
    n = w.n
    count = lambda c: torch.full((n,), c, dtype=torch.int32)   # noqa: E731
    cur = enemy_rows(n, [[
        (11, 1.0, 0.0, 8.0, True, 1.0, 0.0),
        (44, 5.0, 0.0, 8.0, True, -2.0, 3.0),
        (99, 7.0, 7.0, 8.0, True, 9.0, 9.0),   # 陈旧行：count=2 之外，速度非零也要被清零
    ]] * n)
    enemies, emask = w._decode_enemies(cur, count(2), 3)
    assert enemies.shape == (n, stg_rl.ENEMIES_CAP, 6) and emask.shape == (n, stg_rl.ENEMIES_CAP)
    assert enemies[0, 0, 4:6].tolist() == [1.0, 0.0]
    assert enemies[0, 1, 4:6].tolist() == [-2.0, 3.0]
    assert emask[0, :2].all() and not emask[0, 2:].any()
    assert enemies[:, 2:].abs().sum() == 0, "count 之后的陈旧行（含速度）清零"


def test_narrowed_enemy_decode_matches_full_width_reference():
    """100 只敌人 ⇒ 宽度 128；结果与在全 256 列上直接解码 x/y/vx/vy（按 count 屏蔽陈旧行）算的参考一致。"""
    from stgtrain.envwrap import _fx, _off

    w = ring()
    n = w.n
    g = torch.Generator().manual_seed(0)
    ids = torch.randperm(1000, generator=g)[:120] + 1

    rows = [[(int(ids[j]), float(j), 2.0 * j, 8.0, j % 3 != 0, 0.1 * j, -0.2 * j) for j in range(120)]] * n
    b = enemy_rows(n, rows)
    enemies, emask = w._decode_enemies(b, torch.full((n,), 100, dtype=torch.int32), 100)

    live = torch.arange(stg_rl.ENEMIES_CAP)[None, :] < 100
    ref_xy = torch.stack([_fx(b, _off("enemies", "x")), _fx(b, _off("enemies", "y"))], -1)
    ref_v = torch.stack([_fx(b, _off("enemies", "vx")), _fx(b, _off("enemies", "vy"))], -1)
    assert torch.equal(enemies[..., 4:6], ref_v * live[..., None])
    assert torch.equal(enemies[..., 0:2], ref_xy * live[..., None])
    assert torch.equal(emask[:, :100], torch.tensor([j % 3 != 0 for j in range(100)]).expand(n, -1))
    assert not emask[:, 100:].any()


def test_step_records_dropped_bullets():
    from stgtrain.perf import PhaseTimer

    w = ring()
    w.reset()
    timer = PhaseTimer(sync_every=1, device=CPU)
    timer.start_iteration(1)
    w.step(still(w.n), timer)
    row = timer.pop_iteration()
    assert {"bullets_dropped_max", "bullets_drop_envs_max"} <= row.keys()


def test_threads_zero_means_cpus_this_process_may_use(monkeypatch):
    """threads = 0 取进程亲和性里的 CPU 数，不是宿主机总核数（Magnus：cpu_count 112、实际只给 32）。"""
    import os

    from stgtrain.envwrap import usable_cpus

    monkeypatch.setattr(os, "cpu_count", lambda: 112)
    monkeypatch.setattr(os, "sched_getaffinity", lambda pid: set(range(32)), raising=False)
    assert usable_cpus() == 32


# ── 判定点随机增大（env.hit_extra，实验 S；stg_rl ≥ 0.4.0 的 set_hit_radius_extra）─────────────────

def _hit_wrap(extra, seed=0, n=16):
    cfg = small_cfg(env={"num_envs": n, "hit_extra": extra})
    return EnvWrapper(cfg, IMAGES, [stg_rl.Start("example_ring", 0, 2)], CPU, seed=seed)


def test_hit_extra_off_by_default_leaves_table_radius():
    w = _hit_wrap([0.0, 0.0])
    o = w.reset()
    assert w.hit_extra is None
    base = float(o.player_hit_r[0])
    assert torch.allclose(o.player_hit_r, torch.full_like(o.player_hit_r, base))


def test_hit_extra_draws_per_env_in_range_and_shows_in_engine():
    w = _hit_wrap([1.0, 4.0])
    o = w.reset()
    assert w.hit_extra is not None and w.hit_extra.shape == (16,)
    assert bool(((w.hit_extra >= 1.0) & (w.hit_extra <= 4.0)).all()) and float(w.hit_extra.std()) > 0
    o, _ = w.step(torch.zeros(16, dtype=torch.int64))
    base = float(_hit_wrap([0.0, 0.0]).reset().player_hit_r[0])
    assert torch.allclose(o.player_hit_r, base + w.hit_extra.to(o.player_hit_r.dtype), atol=1e-4)


def test_hit_extra_redraws_only_for_ended_envs_and_is_deterministic():
    a, b = _hit_wrap([0.0, 4.0], seed=3), _hit_wrap([0.0, 4.0], seed=3)
    a.reset(); b.reset()
    ended_seen = False
    for t in range(400):
        act = torch.full((16,), t % 18, dtype=torch.int64)
        before = a.hit_extra.clone()
        _, ia = a.step(act)
        b.step(act)
        ended = ia.done != 0
        assert torch.equal(a.hit_extra, b.hit_extra), "同种子逐位相同"
        assert torch.equal(a.hit_extra[~ended], before[~ended]), "没结束的 env 不重抽"
        ended_seen |= bool(ended.any())
    assert ended_seen


def test_hit_extra_rejects_bad_range():
    with pytest.raises(ValueError):
        small_cfg(env={"hit_extra": [3.0, 1.0]})
    with pytest.raises(ValueError):
        small_cfg(env={"hit_extra": [-1.0, 2.0]})


@pytest.mark.parametrize("shooting_enabled,batch_ticks", [(True, False), (False, False), (True, True), (False, True)])
def test_step_graphs_match_eager_bit_exact_on_hold6_mixed(shooting_enabled, batch_ticks):
    from stgtrain.decision import run_window, track_active
    from stgtrain.episodes import EpisodeTracker
    from stgtrain.reward import RewardFn

    cfg = small_cfg(
        env={"num_envs": 8, "mirror": True, "warmup_max": 0, "max_frames": 19, "hit_extra": [0.0, 2.0],
             "shooting_enabled": shooting_enabled},
        control={"mode": "hold6"},
        model={"name": "set_attn_mq_gru", "joint_sa_layers": 1},
        featurize={"name": "danger_topk_v8", "k_lasers": 8, "frame": "static", "dt": False},
        intent={"name": "mixed_v1", "interval": [4, 10], "mix": {"follow": 0.4, "anchor": 0.2, "free": 0.4}},
        motor={"enabled": True, "hold": [2, 6], "delay": [0, 2], "slow": True},
        reward={"action_source": "request", "quick_frames": 12, "mask_free_position_terms": True,
                "terms": {"death": 10.0, "follow_shaping": 1.0, "hold": 0.01, "segment_survived": 10.0,
                          "key_press": -0.003, "quick_change": -0.01, "quick_shift": 0.0,
                          "shift_toggle": -0.003, "edge_hug": -0.02}},
    )
    starts = [stg_rl.Start("example_ring", 0, 2), stg_rl.Start("example_calm", 0, 2)]
    eager = EnvWrapper(cfg, IMAGES, starts, CPU, seed=7)
    graphed = EnvWrapper(cfg, IMAGES, starts, CPU, seed=7)
    eager._step_graphs = False
    graphed._step_graphs = True
    rf = RewardFn(cfg)
    t_e = EpisodeTracker(8, CPU, list(rf.terms), 24, 16, 1, 10, control_mode="hold6")
    t_g = EpisodeTracker(8, CPU, list(rf.terms), 24, 16, 1, 10, control_mode="hold6")
    oe, og = eager.reset(), graphed.reset()
    gen = torch.Generator().manual_seed(13)
    total_eps = 0
    for _ in range(15):
        act = torch.randint(0, 18, (8,), generator=gen)
        snaps_e, snaps_g = [], []

        def mk_cb(tr, snaps):
            def cb(prev, nxt, info, active):
                tot, raw = rf(prev, nxt, info)
                tr.push(track_active(tr, prev, nxt, info, tot, raw, active))
                snaps.append((nxt, info, tot))
                return tot
            return cb

        oe, de, re = run_window(eager, oe, act, "hold6", gamma=0.995, on_step=mk_cb(t_e, snaps_e), compact=True)
        og, dg, rg = run_window(graphed, og, act, "hold6", gamma=0.995, on_step=mk_cb(t_g, snaps_g),
                                compact=True, batch_ticks=batch_ticks)
        assert torch.equal(de, dg)
        assert torch.equal(re, rg)
        for (ne, ie, te), (ng, ig, tg) in zip(snaps_e, snaps_g):
            assert torch.equal(te, tg)
            assert ((ig.buttons & C.BTN_SHOT) != 0).eq(shooting_enabled).all()
            assert ((ig.request_buttons & C.BTN_SHOT) != 0).all()
            for k, ve in vars(ne).items():
                vg = getattr(ng, k)
                if ve is None:
                    assert vg is None, k
                else:
                    assert torch.equal(ve, vg), f"obs.{k}"
            for k, ve in vars(ie).items():
                vg = getattr(ig, k)
                if ve is None:
                    assert vg is None, k
                else:
                    assert torch.equal(ve, vg), f"info.{k}"
        fe, fg = t_e.pop_finished(), t_g.pop_finished()
        assert fe == fg
        total_eps += len(fe)
    assert total_eps > 0
    assert graphed._pre_graph is not None and graphed._post_tick_graph is not None
    if batch_ticks:
        assert graphed._batched_windows == 15
    else:
        assert graphed._post_state_graph is not None
