from inspect import signature
from types import SimpleNamespace

import pytest
import stg_rl
import torch

from conftest import FIXTURES, small_cfg
from stgtrain.cards import compile_cards, discover, load_splits
from stgtrain.evaluate import evaluate, run_groups, score, summarize_eval
from stgtrain.ppo import PPO
from stgtrain.registry import FEATURIZERS, MODELS, load_builtins

load_builtins()


def rec(done, frames=100, reach=50.0, in_r=0.5):
    return {"env": 0, "done": done, "frames": frames, "return": 1.0, "steps": frames, "in_r_frac": in_r,
            "edge_frac": 0.0, "shift_toggles_per_s": 1.0, "dir_changes_per_s": 2.0, "reach_frames": reach,
            "key_presses_per_s": 3.0, "graze_per_s": 1.0, "close4_frac": 0.1, "close12_frac": 0.3, "dir_changes_in_r": 0, "secs_in_r": 0.0, "dir_changes_out_r": 0, "secs_out_r": 0.0,
            "quick_frac": 0.2, "quick3_frac": 0.3, "quick3_per_s": 1.5,
            "dir_changes_near": 4, "secs_near": 1.0, "dir_changes_far": 2, "secs_far": 4.0}


def test_summarize_eval_and_score():
    s = summarize_eval([rec(2, reach=10.0), rec(1, reach=30.0, in_r=0.1), rec(2, reach=300.0), rec(3)])
    assert (s["graze_per_s"], s["close4_frac"], s["close12_frac"]) == pytest.approx((1.0, 0.1, 0.3))
    assert s["episodes"] == 4 and s["survival"] == 0.5 and s["death"] == 0.25 and s["timeout"] == 0.25
    assert s["reach_frames_median"] == pytest.approx(40.0)
    assert s["in_r_frac"] == pytest.approx((0.5 + 0.1 + 0.5 + 0.5) / 4)
    # 临危 / 平时的变向率按总时长合并：4 局各 4 次 / 1 秒 与 2 次 / 4 秒
    assert s["dir_changes_near_per_s"] == pytest.approx(4.0) and s["dir_changes_far_per_s"] == pytest.approx(0.5)
    assert s["quick_frac"] == pytest.approx(0.2) and s["quick3_frac"] == pytest.approx(0.3)
    assert summarize_eval([]) == {"episodes": 0.0}
    assert score({"survival": 0.5, "in_r_frac": 0.9}) > score({"survival": 0.4, "in_r_frac": 1.0})


def test_evaluate_calm_card_counts_exact_episodes():
    cfg = small_cfg()
    device = torch.device("cpu")
    images = compile_cards(discover(FIXTURES / "cards"))
    specs = load_splits(FIXTURES / "eval_splits.toml", cfg["eval"]["episodes"])
    feat = FEATURIZERS.get("danger_topk_v1")(cfg)
    ppo = PPO(cfg, lambda: MODELS.get("set_attn_v1")(cfg, feat.spec()), device)
    # 固定「一直按下」：测的是评测管线，不是策略（未训练的网络可能撞上 boss 本体）
    ppo.act = lambda feats, greedy: torch.full((feats["player"].shape[0],), 10, dtype=torch.int64)
    res = evaluate(cfg, ppo, feat, images, specs, device, include_records=True)
    r2 = res["cards"]["example_calm"]["r2"]
    assert r2["episodes"] == 4 and r2["survival"] == 1.0
    # 静场卡脚本段在引擎第 303 帧结束；env 预热（warmup_max=120，且不占 ep_frames）会先吃掉最多 120 帧，
    # 所以每局 183..303 帧、均值约 222。阈值放宽到 150 仍能抓住评测管线提前截断的 bug。
    assert r2["frames_mean"] > 150
    assert res["overall"]["episodes"] == 4
    records = res["records"]
    assert len(records) == 4 and {r["env"] for r in records} == set(range(4))
    assert all(r["card"] == "example_calm" and r["rank"] == 2
               and r["eval_seed"] == cfg["eval"]["seed"] for r in records)
    assert summarize_eval(records) == res["overall"]


def test_summarize_pools_radius_split_rates():
    a = {**rec(2), "key_presses_per_s": 4.0, "dir_changes_in_r": 6, "secs_in_r": 1.0, "dir_changes_out_r": 1, "secs_out_r": 2.0}
    b = {**rec(2), "key_presses_per_s": 2.0, "dir_changes_in_r": 0, "secs_in_r": 0.0, "dir_changes_out_r": 3, "secs_out_r": 2.0}
    s = summarize_eval([a, b])
    assert s["key_presses_per_s"] == pytest.approx(3.0)
    assert s["dir_changes_in_r_per_s"] == pytest.approx(6 / 1.0), "按总时长合并，不对各局比率取平均"
    assert s["dir_changes_out_r_per_s"] == pytest.approx(4 / 4.0)
    assert summarize_eval([b])["dir_changes_in_r_per_s"] == 0.0, "点内时长为 0 时记 0"


def test_hysteresis_keeps_prev_action_unless_margin_exceeds_tau():
    import torch

    from stgtrain.evaluate import hysteresis_action

    logits = torch.tensor([[0.0, 1.0, 0.5],    # 最优 1，上一步 2：差 0.5
                           [0.0, 1.0, 0.5],
                           [3.0, 1.0, 0.0],    # 最优 0，上一步 2：差 3.0
                           [0.0, 2.0, 0.0]])   # 上一步就是最优
    prev = torch.tensor([2, 2, 2, 1])
    assert hysteresis_action(logits, prev, 0.0).tolist() == [1, 1, 0, 1], "τ = 0 等价 argmax"
    assert hysteresis_action(logits, prev, 0.6).tolist() == [2, 2, 0, 1]
    assert hysteresis_action(logits, prev, 5.0).tolist() == [2, 2, 2, 1]


def test_eval_intent_is_pinned_and_does_not_mutate_the_training_cfg():
    """训练意图换成混合档时，评测仍走 eval.intent 那一档——尺子不跟着实验变。"""
    from stgtrain.evaluate import eval_cfg
    cfg = {"intent": {"name": "mixed_v1", "mix": {"follow": 1.0}}, "eval": {"intent": "lower_half_uniform_v1"}}
    out = eval_cfg(cfg)
    assert out["intent"]["name"] == "lower_half_uniform_v1"
    assert cfg["intent"]["name"] == "mixed_v1", "不得就地改调用方的配置"
    same = {"intent": {"name": "lower_half_uniform_v1"}, "eval": {"intent": ""}}
    assert eval_cfg(same) is same, "空串 = 跟训练一致，直接返回原配置"


def test_by_rank_keeps_each_difficulty_separately_comparable():
    """评测集加档后 `overall` 换了口径；`by_rank.rN` 必须能把各档单独拎出来
    （历史实验只测 rank 2，回看时对的是 by_rank.r2，不是 overall）。"""
    from stgtrain.cards import EvalSpec
    cfg = small_cfg()
    device = torch.device("cpu")
    images = compile_cards(discover(FIXTURES / "cards"))
    feat = FEATURIZERS.get("danger_topk_v1")(cfg)
    ppo = PPO(cfg, lambda: MODELS.get("set_attn_v1")(cfg, feat.spec()), device)
    ppo.act = lambda feats, greedy: torch.full((feats["player"].shape[0],), 10, dtype=torch.int64)
    res = evaluate(cfg, ppo, feat, images, [EvalSpec(card="example_calm", ranks=(1, 2), episodes=2)], device)
    assert set(res["by_rank"]) == {"r1", "r2"}
    assert res["by_rank"]["r1"]["episodes"] == 2 and res["by_rank"]["r2"]["episodes"] == 2
    assert res["overall"]["episodes"] == 4
    # 分档聚合必须与分卡那份一致（同一批局的两种切法）
    assert res["by_rank"]["r2"]["survival"] == res["cards"]["example_calm"]["r2"]["survival"]


@pytest.mark.parametrize("native_groups", [False, True])
def test_batched_evaluation_matches_group_by_group(monkeypatch, native_groups):
    if native_groups and "fixed_start_indices" not in signature(stg_rl.VecEnv).parameters:
        pytest.skip("stg_rl fixed starts unavailable")
    """批量评测的全部价值建立在「与逐组单跑是同一把尺子」上：每组同种子同规模 ⇒ 每一局逐条相同。

    故意选最容易分叉的配置：混合意图（每组自己的随机目标点 / 模式）+ 手部运动层（每组自己的抽样）+ 未训练的
    真网络贪心（不是固定动作）。三组里两组是同一张卡的不同难度，第三组是另一张卡。"""
    from stgtrain.cards import EvalSpec

    device = torch.device("cpu")
    images = compile_cards(discover(FIXTURES / "cards"))
    specs = [EvalSpec("example_ring", (1, 2), 6), EvalSpec("example_calm", (2,), 6)]
    import stgtrain.evaluate as evaluation
    sizes = []

    original = evaluation._run_groups
    def tracked_groups(cfg, ppo, featurizer, groups, episodes, device, hysteresis):
        sizes.append(len(groups))
        return original(cfg, ppo, featurizer, groups, episodes, device, hysteresis)

    monkeypatch.setattr(evaluation, "_run_groups", tracked_groups)
    out = {}
    for batched, groups_per_batch, expected in ((False, 0, [1, 1, 1]), (True, 0, [3]), (True, 2, [2, 1])):
        cfg = small_cfg(featurize={"name": "danger_topk_v4", "k_bullets": 8, "k_enemies": 4},
                        intent={"name": "mixed_v1"}, motor={"enabled": True, "hold": [2, 6], "delay": [0, 2]},
                        eval={"batched": batched, "intent": ""})
        cfg["eval"]["groups_per_batch"] = groups_per_batch
        cfg["eval"]["native_groups"] = native_groups and batched
        feat = FEATURIZERS.get("danger_topk_v4")(cfg)
        torch.manual_seed(0)
        ppo = PPO(cfg, lambda: MODELS.get("set_attn_v1")(cfg, feat.spec()), device)
        sizes.clear()
        out[batched, groups_per_batch] = evaluate(cfg, ppo, feat, images, specs, device, include_records=True)
        assert sizes == expected
    a, b = out[False, 0], out[True, 0]
    assert a["overall"]["episodes"] == b["overall"]["episodes"] == 18
    for card in a["cards"]:
        for rank, want in a["cards"][card].items():
            got = b["cards"][card][rank]
            for key, v in want.items():
                assert got[key] == pytest.approx(v, rel=1e-6, abs=1e-9), f"{card} {rank} {key}"
    assert a["overall"]["motor_override_frac"] > 0, "运动层得真的起过作用，否则这条等价性是空的"
    assert out[True, 2] == b, "分批必须保留组内首局记录、种子、汇总及顺序"


@pytest.mark.parametrize("mode,hysteresis", [("frame", 0.0), ("frame", 0.5), ("hold4", 0.0), ("tap4", 0.0), ("intent4", 0.0), ("intent6", 0.0)])
@pytest.mark.parametrize("native_groups", [False, True])
def test_recurrent_evaluation_resets_only_the_envs_that_finish(hysteresis, native_groups, mode):
    if native_groups and "fixed_start_indices" not in signature(stg_rl.VecEnv).parameters:
        pytest.skip("stg_rl fixed starts unavailable")
    cfg = small_cfg()
    cfg["control"] = {"mode": mode}
    cfg["eval"].update(warmup_max=0, max_frames=16, native_groups=native_groups)
    from stgtrain.evaluate import eval_cfg
    assert eval_cfg(cfg)["env"]["warmup_max"] == 0
    assert eval_cfg(cfg)["env"]["max_frames"] == 16
    assert cfg["env"]["warmup_max"] == 120 and cfg["env"]["max_frames"] == 3600
    source = (FIXTURES / "cards/example_calm/main.ecl").read_text()
    short = stg_rl.compile_sources([("main.ecl", source.replace("= 300;", "= 4;"))])
    long = stg_rl.compile_sources([("main.ecl", source)])
    seen = []

    class RecurrentPolicy:
        def initial_state(self, batch_size, device):
            return torch.zeros(batch_size, 1, device=device)

        def forward_step(self, feats, state):
            seen.append(state[:, 0].tolist())
            logits = torch.zeros(len(state), 34 if mode in ("tap4", "intent4", "intent6") else 18, device=state.device)
            logits[:, 0] = 1
            return logits, state[:, 0], state + 1

    ppo = SimpleNamespace(agent_inference=SimpleNamespace(model=RecurrentPolicy()))
    done, ongoing = run_groups(cfg, ppo, lambda obs: {}, [(short, "short", 2), (long, "long", 2)],
                               2, torch.device("cpu"), hysteresis)
    completed_steps = done[0]["steps"]
    assert done[0]["done"] == 2 and ongoing[0]["done"] == 3
    assert 1 < completed_steps < ongoing[0]["steps"]
    assert seen[0] == [0, 0, 0, 0]
    from stgtrain.actions import decision_frames
    ticks = decision_frames(mode)
    decisions = (completed_steps + ticks - 1) // ticks
    assert seen[decisions - 1] == [decisions - 1] * 4
    assert seen[decisions] == [0, 0, decisions, decisions]
    assert seen[(ongoing[0]["steps"] + ticks - 1) // ticks][2:] == [0, 0]


@pytest.mark.parametrize("greedy,hysteresis", [(True, 0.0), (True, 0.5), (False, 0.0)])
def test_cross_device_eval_snapshot_preserves_training_state(greedy, hysteresis):
    from stgtrain.evaluate import evaluation_runtime, InferencePolicy

    cfg = small_cfg()
    cfg["eval"]["device"] = "cpu"
    class Model(torch.nn.Linear):
        def forward(self, feats):
            logits = super().forward(feats["x"])
            return logits, logits[:, 0]

    model = Model(2, 18)
    ppo = SimpleNamespace(agent_inference=SimpleNamespace(model=model))
    # 模拟另一设备上的训练入口，避免 CPU 测试依赖 CUDA 可用性。
    original = model.weight.detach().clone()
    rng = torch.random.get_rng_state()
    with evaluation_runtime(cfg, ppo, torch.device("cuda:0")) as (policy, device):
        replica = policy.agent_inference.model
        assert replica is not model and replica.weight.data_ptr() != model.weight.data_ptr()
        assert not replica.weight.requires_grad and model.weight.requires_grad
        assert device == torch.device("cpu")
        assert torch.equal(replica.weight, original)
        action = InferencePolicy(policy, 2, device).act(
            {"x": torch.ones(2, 2)}, greedy, torch.zeros(2, dtype=torch.long), hysteresis)
        assert action.shape == (2,)
    assert torch.equal(rng, torch.random.get_rng_state())
    assert torch.equal(model.weight, original)


def test_eval_cpu_threads_restored_on_error():
    from stgtrain.evaluate import evaluation_runtime

    previous = torch.get_num_threads()
    cfg = {"eval": {"torch_threads": 1 if previous != 1 else 2}}
    with pytest.raises(RuntimeError, match="evaluation failed"):
        with evaluation_runtime(cfg, object(), torch.device("cpu")):
            assert torch.get_num_threads() == cfg["eval"]["torch_threads"]
            raise RuntimeError("evaluation failed")
    assert torch.get_num_threads() == previous


def test_native_gru_free_intent_matches_legacy_batch():
    from stgtrain.cards import EvalSpec
    cfg = small_cfg(
        featurize={"name": "danger_topk_v8", "frame": "static", "dt": False, "k_lasers": 8},
        model={"name": "set_attn_mq_gru", "joint_sa_layers": 1,
               "readout_queries": 4, "readout_sa_layers": 1},
        eval={"intent": "follow_player_v1", "warmup_max": 4, "max_frames": 32})
    device = torch.device("cpu")
    images = compile_cards(discover(FIXTURES / "cards"))
    specs = [EvalSpec("example_ring", (2, 3), 2), EvalSpec("example_calm", (2,), 2)]
    feat = FEATURIZERS.get("danger_topk_v8")(cfg)
    ppo = PPO(cfg, lambda: MODELS.get("set_attn_mq_gru")(cfg, feat.spec()), device)
    cfg["eval"]["native_groups"] = False
    expected = evaluate(cfg, ppo, feat, images, specs, device, include_records=True)
    original_params = list(ppo.agent.parameters())
    original_optimizer = ppo.optimizer
    cfg["eval"]["native_groups"] = True
    cfg["eval"]["device"] = "cpu"
    # CPU 环境模拟从不同训练设备发起评测，覆盖实际共享参数 PPO 的权重快照。
    result = evaluate(cfg, ppo, feat, images, specs, torch.device("cuda:0"), include_records=True)
    assert result == expected
    assert all(p is original for p, original in zip(ppo.agent.parameters(), original_params))
    assert ppo.optimizer is original_optimizer


def test_completion_report_handles_unequal_groups_and_unmeasured_focus():
    from stgtrain.cards import EvalSpec
    from stgtrain.console import eval_block
    from stgtrain.eval_report import completion_scalars
    from stgtrain.evaluate import summarize_eval_subset

    wave, boss, spell = "th06_s1_w01", "th06_s1_mb1", "th16_s7_b17"
    cards = {wave: SimpleNamespace(meta={"source": "th06"}),
             boss: SimpleNamespace(meta={"source": "th06", "title": "Midboss non-spell"}),
             spell: SimpleNamespace(meta={"source": "th16", "segment_kind": "survival"})}
    cfg = small_cfg(eval={"focus_cards": [wave, spell]})
    specs = [EvalSpec(wave, (2, 3), 2), EvalSpec(boss, (2,), 1), EvalSpec(spell, (4,), 3)]
    rows = [dict(rec(done), card=c, rank=r, env=i)
            for c, r, outcomes in [(wave, 2, [2, 2]), (wave, 3, [1, 3]), (boss, 2, [1]), (spell, 4, [2, 1, 2])]
            for i, done in enumerate(outcomes)]
    report = summarize_eval_subset(cfg, specs, rows, cards)
    table = report["completion"]
    assert table["overall"]["all"] == {"passed": 4, "episodes": 8, "survival": 0.5}
    assert table["by_source"]["th06"]["r2"]["survival"] == pytest.approx(2/3)
    assert table["by_segment"]["wave"] == table["focus_cards"][wave]
    assert table["by_segment"]["nonspell"]["all"]["passed"] == 0
    assert table["by_segment"]["spell"]["r4"]["episodes"] == 3
    assert table["by_source_segment"]["th16"]["spell"] == table["focus_cards"][spell]
    assert completion_scalars(table, "eval")["eval/focus_cards/th16_s7_b17/r4/survival"] == pytest.approx(2/3)
    assert boss not in eval_block(1, report, False, 1)
    quick = summarize_eval_subset(cfg, specs[:1], rows, cards)
    assert quick["completion"]["focus_cards"][spell] == {}
    assert quick["overall"]["episodes"] == 4
    text = eval_block(1, quick, False, 1)
    assert "100.0% 2/2" in text and "0.0% 0/2" in text
    assert "Hard" in text and "Lunatic" in text and "Extra" not in text
    assert next(line for line in text.splitlines() if spell in line).split()[-3:] == ["-", "-", "-"]
