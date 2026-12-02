"""Graph 8 keeps masked slots and the last of 1024 bullets in the global input."""
import pytest
import torch

from conftest import raw_obs, small_cfg
from stgtrain.export_onnx import build_deploy, deploy_inputs, export_graph, graph_version, input_names
from stgtrain.registry import FEATURIZERS, MODELS, load_builtins


def test_graph8_matches_global_training_on_full_and_empty_inputs(tmp_path):
    ort = pytest.importorskip("onnxruntime")
    load_builtins()
    cfg = small_cfg(
        env={"bullets_cap": 1024},
        featurize={"name": "danger_topk_global", "k_bullets": 56, "k_lasers": 8,
                   "frame": "static", "dt": False},
        model={"name": "set_attn_mq_global", "global_input_d": 8, "global_queries": 4},
    )
    feat = FEATURIZERS.get(cfg["featurize"]["name"])(cfg)
    torch.manual_seed(5500)
    model = MODELS.get(cfg["model"]["name"])(cfg, feat.spec()).eval()
    model.global_readout.reorder_kv = True
    cp = tmp_path / "best.pt"
    torch.save(
        {"format": 1, "action_table_version": 1, "update": 5500, "env_steps": 123,
         "cfg": {**cfg, "ppo": {**cfg["ppo"], "anneal_from_update": 4000}},
         "model_name": cfg["model"]["name"], "featurizer_name": cfg["featurize"]["name"],
         "state": {"agent": {f"model.{k}": v for k, v in model.state_dict().items()}},
         "torch_rng": torch.get_rng_state(), "cuda_rng": None},
        cp,
    )

    obs = raw_obs(n=2, cap=1024)
    obs.bullets[0] = torch.randn(1024, 5) * 100
    obs.bullets[0, :, 4] = obs.bullets[0, :, 4].abs() / 100
    obs.bullets_mask[0] = True
    obs.bullets_mask[0, 1::4] = False
    obs.bullets[~obs.bullets_mask] = float("nan")
    obs.lasers = torch.zeros(2, 64, 12)
    obs.lasers_mask = torch.zeros(2, 64, dtype=torch.bool)
    obs.laser_start_len = torch.zeros(2, 64)
    args = [deploy_inputs(obs, i, bullets_rows=1024, enemies_rows=8, with_held=2,
                          with_lasers=True, with_start_len=True) for i in range(2)]
    with torch.no_grad():
        expected, _ = model(feat(obs))
    wrapper, meta = build_deploy(cp, enemies_rows=8)
    assert wrapper.model.global_readout.reorder_kv
    assert graph_version(meta["with_held"], meta["with_lasers"], meta["with_start_len"], wrapper.bullets_rows) == 8
    path = export_graph(wrapper, args[0], tmp_path / "global.onnx")
    options = ort.SessionOptions()
    options.intra_op_num_threads = 1
    runtime = ort.InferenceSession(str(path), options, providers=["CPUExecutionProvider"])
    names = input_names(cfg)
    assert [value.name for value in runtime.get_inputs()] == list(names)
    assert runtime.get_inputs()[0].shape == [1024, 5]
    for expected_row, row in zip(expected, args):
        outputs = runtime.run(["logits"], {name: value.numpy() for name, value in zip(names, row)})
        torch.testing.assert_close(torch.from_numpy(outputs[0]), expected_row, atol=1e-5, rtol=1e-5)
