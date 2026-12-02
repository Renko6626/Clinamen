import torch

from conftest import FIXTURES, small_cfg
from stgtrain.cards import EvalSpec, compile_cards, discover
from stgtrain.evaluate import evaluate
from stgtrain.ppo import PPO
from stgtrain.registry import FEATURIZERS, MODELS, load_builtins


def test_cpu_worker_first_episodes_match_serial():
    load_builtins()
    cfg = small_cfg(eval={"device": "cpu", "native_groups": True, "groups_per_batch": 1,
                          "env_threads": 1, "torch_threads": 1, "warmup_max": 0, "max_frames": 80})
    cards = discover(FIXTURES / "cards")
    images = compile_cards(cards)
    specs = [EvalSpec("example_ring", (2, 3), 3), EvalSpec("example_calm", (2,), 3)]
    feat = FEATURIZERS.get(cfg["featurize"]["name"])(cfg)
    device = torch.device("cpu")
    ppo = PPO(cfg, lambda: MODELS.get(cfg["model"]["name"])(cfg, feat.spec()), device)
    single = evaluate(cfg, ppo, feat, images, specs, device, include_records=True)
    cfg["eval"]["cpu_workers"] = 2
    multi = evaluate(cfg, ppo, feat, images, specs, device, include_records=True, card_sources=cards)
    assert multi == single
