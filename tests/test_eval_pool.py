from contextlib import nullcontext
from types import SimpleNamespace

import pytest
import stg_rl
import torch

from conftest import FIXTURES, small_cfg
from stgtrain.cards import EvalSpec
from stgtrain.evaluate import InferencePolicy, evaluate, evaluation_precision, evaluation_runtime
from stgtrain.registry import load_builtins


class CountingPolicy:
    def __init__(self, mode):
        self.n_actions = 34 if mode in ('tap4', 'intent4', 'intent6') else 18

    def initial_state(self, batch_size, device):
        return torch.zeros(batch_size, 1, device=device)

    def forward_step(self, feats, state):
        action = ((state[:, 0].long() // 3 + feats['prev']) % self.n_actions).unsqueeze(-1)
        logits = state.new_zeros((len(state), self.n_actions)).scatter_(1, action, 1.0)
        return logits, logits[:, 0], state + 1


@pytest.mark.parametrize('width', [1, 5, 32])
@pytest.mark.parametrize('mode', ['frame', 'hold4', 'tap4', 'intent4', 'intent6'])
def test_reassigned_pool_returns_each_logical_first_episode(width, mode):
    load_builtins()
    cfg = small_cfg(eval={'intent': 'follow_player_v1', 'native_groups': True, 'warmup_max': 0, 'max_frames': 150},
                    motor={'enabled': True, 'hold': [2, 6], 'delay': [0, 2], 'slow': True})
    cfg['control'] = {'mode': mode}
    source = (FIXTURES / 'cards/example_calm/main.ecl').read_text()
    durations = {'short': 5, 'long': 101, 'medium': 36}
    images = {c: stg_rl.compile_sources([('main.ecl', source.replace('= 300;', f'= {d};'))])
              for c, d in durations.items()}
    specs = [EvalSpec('short', (2, 3), 3), EvalSpec('long', (2,), 2), EvalSpec('medium', (2,), 3)]
    cards = {c: SimpleNamespace(meta={'time_limit': d}) for c, d in durations.items()}
    args = (SimpleNamespace(agent_inference=SimpleNamespace(model=CountingPolicy(mode))),
            lambda obs: {'prev': obs.prev_action}, images, specs, torch.device('cpu'))
    baseline = evaluate(cfg, *args, include_records=True, card_sources=cards)
    cfg['eval']['pool_size'] = width
    rng = torch.get_rng_state()
    pooled = evaluate(cfg, *args, include_records=True, card_sources=cards)
    assert torch.equal(rng, torch.get_rng_state())
    assert len(pooled['records']) == 11
    assert pooled == baseline
    assert all(r['steps'] == r['frames'] for r in pooled['records'])



@pytest.mark.parametrize('precision,dtype', [('fp32', torch.float32), ('bf16', torch.bfloat16)])
def test_eval_precision_is_local_to_the_forward_pass(precision, dtype):
    class Probe(torch.nn.Linear):
        def forward(self, features):
            logits = super().forward(features['x'])
            observed.append(logits.dtype)
            return logits, logits[:, 0]

    observed = []
    model = Probe(3, 18)
    proxy = SimpleNamespace(agent_inference=SimpleNamespace(model=model))
    cpu = torch.device('cpu')
    cfg = small_cfg(eval={'precision': 'train'}, ppo={'amp': 'bf16' if precision == 'bf16' else 'off'})
    before = torch.get_rng_state()
    with evaluation_runtime(cfg, proxy, cpu) as (policy, device):
        assert not model.training
        InferencePolicy(policy, 2, device, evaluation_precision(cfg, device)).act({'x': torch.ones(2, 3)}, True)
    assert observed == [dtype]
    assert model.training and torch.equal(torch.get_rng_state(), before)


@pytest.mark.parametrize("supported,expected", [(True, "bf16"), (False, "fp32")])
def test_auto_precision_uses_native_support_on_selected_device(monkeypatch, supported, expected):
    cfg = small_cfg()
    assert cfg["eval"]["precision"] == "auto"
    assert evaluation_precision(cfg, torch.device("cpu")) == "fp32"
    devices = []

    def select_device(device):
        devices.append(device)
        return nullcontext()

    def native_support(*, including_emulation):
        assert not including_emulation
        return supported

    monkeypatch.setattr(torch.cuda, "device", select_device)
    monkeypatch.setattr(torch.cuda, "is_bf16_supported", native_support)
    assert evaluation_precision(cfg, torch.device("cuda:1")) == expected
    assert devices == [torch.device("cuda:1")]
