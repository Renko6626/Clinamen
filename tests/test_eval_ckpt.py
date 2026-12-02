"""checkpoint 独立评测入口：评测划分 / 全卡两种模式，输出 json 与终端块。"""
import json

import torch
import pytest

from conftest import small_cfg
from stgtrain.eval_ckpt import main
from stgtrain.train import make_run_dir, train


def test_eval_ckpt_splits_and_all_cards(tmp_path, capsys, monkeypatch):
    cfg = small_cfg(run={"total_updates": 1, "ckpt_every": 1, "eval_every": 1})
    run_dir = make_run_dir(tmp_path, "ck")
    train(cfg, run_dir, pack_result=False)
    ck = run_dir / "checkpoints" / "best.pt"
    capsys.readouterr()

    out1 = tmp_path / "splits.json"
    assert main([str(ck), "--device", "cpu", "--episodes", "2", "--eval-seed", "23456",
                 "--records", "--splits", cfg["env"]["eval_splits"], "--no-native-groups", "--groups-per-batch", "1", "--env-threads", "1", "--out", str(out1)]) == 0
    res = json.loads(out1.read_text(encoding="utf-8"))
    assert list(res["cards"]) == ["example_calm"] and res["overall"]["episodes"] == 2
    assert "dir_changes_in_r_per_s" in res["overall"] and res["checkpoint"]["update"] == 1
    assert res["checkpoint"]["eval_device"] == "cpu"
    assert len(res["records"]) == 2 and all(r["eval_seed"] == 23456 for r in res["records"])
    assert "[eval] Update 1 | Episodes 2" in capsys.readouterr().out

    out2 = tmp_path / "all.json"
    assert main([str(ck), "--device", "cpu", "--all-cards", "--ranks", "2,3", "--episodes", "2", "--out", str(out2)]) == 0
    res = json.loads(out2.read_text(encoding="utf-8"))
    assert sorted(res["cards"]) == ["example_calm", "example_ring"]
    # 与卡 meta 的 ranks 取交集：example_calm 只有 r2
    groups = {c: sorted(per) for c, per in res["cards"].items()}
    assert groups == {"example_calm": ["r2"], "example_ring": ["r2", "r3"]}
    assert res["overall"]["episodes"] == 3 * 2

    splits = tmp_path / "rank-splits.toml"
    splits.write_text('[[eval]]\ncard = "example_ring"\nranks = [2, 3]\nepisodes = 2\n')
    out3 = tmp_path / "rank3.json"
    assert main([str(ck), "--device", "cpu", "--splits", str(splits), "--ranks", "3",
                 "--records", "--out", str(out3)]) == 0
    res = json.loads(out3.read_text())
    assert list(res["cards"]["example_ring"]) == ["r3"]
    assert len(res["records"]) == 2 and all(r["rank"] == 3 for r in res["records"])

    from stgtrain.checkpoint import load_checkpoint
    payload = load_checkpoint(ck)
    payload["cfg"]["eval"].update(device="cpu", quick_cards=["example_calm"], full_every=2)
    quick_ck = tmp_path / "quick.pt"
    torch.save(payload, quick_ck)
    out4 = tmp_path / "quick.json"
    eval_template = tmp_path / "eval-template.toml"
    eval_template.write_text('[eval]\ndevice = "cpu"\nquick_cards = ["example_calm"]\n')
    assert main([str(ck), "--eval-config", str(eval_template), "--quick", "--ranks", "2", "--episodes", "1",
                 "--native-groups", "--eval-torch-threads", "1", "--out", str(out4)]) == 0
    res = json.loads(out4.read_text())
    assert list(res["cards"]) == ["example_calm"]
    assert res["overall"]["episodes"] == 1
    assert res["checkpoint"]["eval_device"] == "cpu"

    # 显式设备参数优先于 checkpoint 中可能只在训练机器上可用的设备。
    payload["cfg"]["eval"]["device"] = "cuda"
    torch.save(payload, quick_ck)
    assert main([str(quick_ck), "--quick", "--device", "cpu", "--episodes", "1",
                 "--out", str(out4)]) == 0
    assert json.loads(out4.read_text())["checkpoint"]["eval_device"] == "cpu"

    # Explicit selection may include training cards and must not compile unrelated cards.
    from stgtrain import train as train_module
    original_compile = train_module.compile_cards
    compiled = []

    def compile_selected(cards, **kwargs):
        compiled.append(set(cards))
        return original_compile(cards, **kwargs)

    monkeypatch.setattr(train_module, "compile_cards", compile_selected)
    payload["cfg"]["env"]["eval_splits"] = str(tmp_path / "missing-split.toml")
    payload["cfg"]["eval"]["pool_size"] = 256
    payload["cfg"]["eval"]["groups_per_batch"] = 32
    torch.save(payload, quick_ck)
    out5 = tmp_path / "selected.json"
    assert main([str(quick_ck), "--device", "cpu", "--card-ids", "example_ring", "--ranks", "2,3",
                 "--cpu-workers", "2", "--episodes", "1",
                 "--records", "--out", str(out5)]) == 0
    res = json.loads(out5.read_text())
    assert compiled == [{"example_ring"}]
    assert set(res["cards"]) == {"example_ring"}
    assert res["checkpoint"]["eval_config"]["pool_size"] == 0
    assert res["checkpoint"]["eval_config"]["groups_per_batch"] == 0
    assert {r["rank"] for r in res["records"]} == {2, 3}
    for card_ids, ranks, msg in [("unknown", "2", "missing"), ("example_calm", "3", "Unsupported"),
                                  ("", "2", "nonempty"), ("example_ring", "2,2", "unique")]:
        with pytest.raises(SystemExit):
            main([str(quick_ck), "--device", "cpu", "--card-ids", card_ids, "--ranks", ranks])
        assert msg in capsys.readouterr().err
    assert compiled == [{"example_ring"}]
