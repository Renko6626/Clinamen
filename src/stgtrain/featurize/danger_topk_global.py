"""保留v8近场输入，以512/1024颗逐弹特征替代密度图。"""
from __future__ import annotations

from dataclasses import replace

import torch
from torch import Tensor

from ..envwrap import RawObs
from ..registry import FEATURIZERS
from .danger_topk_v1 import _gather
from .danger_topk_v8 import DangerTopKV8


@FEATURIZERS.register("danger_topk_global")
class DangerTopKGlobal(DangerTopKV8):
    def __init__(self, cfg: dict):
        super().__init__(cfg)
        self.k_global = int(cfg["featurize"].get("k_global_bullets", 1024))
        if cfg["env"]["bullets_cap"] != 1024 or self.k_global not in (512, 1024):
            raise ValueError("danger_topk_global requires bullets_cap=1024 and k_global_bullets=512/1024")
        if self.frame != "static" or self.dt:
            raise ValueError("danger_topk_global requires frame=static, dt=false")
        self.omit_density = True

    def spec(self) -> dict[str, tuple[int, ...]]:
        return {**super().spec(), "global_bullets": (self.k_global, 5),
                "global_bullets_mask": (self.k_global,)}

    def __call__(self, obs: RawObs, timer=None) -> dict[str, Tensor]:
        if obs.bullets.shape[1] != 1024:
            raise ValueError("danger_topk_global requires exactly 1024 raw bullet slots")
        # Mask before the inherited arithmetic: NaN padding must not survive NaN * 0.
        obs = replace(obs,
            bullets=torch.where(obs.bullets_mask[..., None], obs.bullets, torch.zeros_like(obs.bullets)),
            enemies=torch.where(obs.enemies_mask[..., None], obs.enemies, torch.zeros_like(obs.enemies)))
        return super().__call__(obs, timer=timer)

    def extra_bullet_features(self, obs: RawObs, relative: Tensor, idx: Tensor,
                              selected: Tensor) -> dict[str, Tensor]:
        mask = obs.bullets_mask
        raw = torch.cat([relative / 192.0, obs.bullets[..., 2:4] / 8.0,
                         obs.bullets[..., 4:5] / 8.0], dim=-1)
        if self.k_global == 512:
            # Same current edge distance as the near-set, including radius and hitbox.
            idx, mask, _, _ = self._topk(relative, obs.bullets[..., 2:4],
                obs.bullets[..., 4], mask, obs.player_hit_r, self.k_global)
            raw = _gather(raw, idx)
        return {"global_bullets": torch.where(mask[..., None], raw, torch.zeros_like(raw)),
                "global_bullets_mask": mask}
