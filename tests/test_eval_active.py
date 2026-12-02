from types import SimpleNamespace

import pytest
import stg_rl
import torch

from conftest import FIXTURES, small_cfg
from stgtrain.evaluate import run_groups
from stgtrain.registry import load_builtins

load_builtins()


@pytest.mark.parametrize("recurrent", [False, True])
@pytest.mark.parametrize("native_groups", [False, True])
@pytest.mark.parametrize("mode", ["frame", "hold4", "tap4"])
def test_compact_evaluation_retains_first_episode_and_slot_state(recurrent, native_groups, mode):
    source = (FIXTURES / "cards/example_calm/main.ecl").read_text()
    groups = [(stg_rl.compile_sources([("main.ecl", source.replace("= 300;", f"= {duration};"))]),
               f"calm_{duration}", 2) for duration in (100, 4, 300)]
    cfg = small_cfg(eval={"intent": "follow_player_v1", "native_groups": native_groups,
                          "warmup_max": 0, "max_frames": 320},
                    motor={"enabled": True, "hold": [2, 6], "delay": [0, 2]})
    cfg["control"] = {"mode": mode}
    seen = []

    def featurize(obs):
        seen.append(len(obs.player_xy))
        return {"prev": obs.prev_action}

    class FeedForward:
        def __call__(self, feats):
            prev = feats["prev"]
            logits = torch.zeros(len(prev), 18, device=prev.device)
            logits.scatter_(1, torch.where(prev == 0, 10, 0)[:, None], 1.0)
            return logits, logits[:, 0]

    class Recurrent:
        def initial_state(self, batch_size, device):
            return torch.zeros(batch_size, 1, device=device)

        def forward_step(self, feats, state):
            logits = torch.zeros(len(state), 18, device=state.device)
            selected = torch.where(state[:, 0].long() % 3 == 0, 10, 0)
            logits.scatter_(1, selected[:, None], 1.0)
            return logits, logits[:, 0], state + 1

    model = Recurrent() if recurrent else FeedForward()
    ppo = SimpleNamespace(agent_inference=SimpleNamespace(model=model))
    records = run_groups(cfg, ppo, featurize, groups, 2, torch.device("cpu"))
    assert set(seen) == {6}
    seen.clear()
    cfg["eval"]["compact_finished"] = True
    compacted = run_groups(cfg, ppo, featurize, groups, 2, torch.device("cpu"))
    assert compacted == records
    chunk = 64 if mode == "frame" else 16
    assert seen[:chunk] == [6] * chunk
    assert seen[chunk:2 * chunk] == [4] * chunk
    assert set(seen[2 * chunk:]) == {2}


@pytest.mark.parametrize("greedy,intent", [(False, "follow_player_v1"), (True, "fixed_point_v1")])
def test_compaction_keeps_original_batch_for_other_evaluations(greedy, intent):
    source = (FIXTURES / "cards/example_calm/main.ecl").read_text()
    groups = [(stg_rl.compile_sources([("main.ecl", source.replace("= 300;", f"= {duration};"))]),
               f"calm_{duration}", 2) for duration in (4, 100)]
    cfg = small_cfg(eval={"intent": intent, "greedy": greedy, "compact_finished": True,
                          "warmup_max": 0, "max_frames": 110})
    seen = []

    def featurize(obs):
        seen.append(len(obs.player_xy))
        return obs.player_xy

    ppo = SimpleNamespace(act=lambda x, greedy: torch.zeros(len(x), dtype=torch.int64))
    run_groups(cfg, ppo, featurize, groups, 1, torch.device("cpu"))
    assert len(seen) > 64
    assert set(seen) == {2}
