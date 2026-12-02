"""MQ4近场摘要与32个逐弹全局摘要联合计算，无密度图/CNN。"""
from __future__ import annotations

from typing import Mapping

import torch
from torch import Tensor, nn

from ..actions import NUM_ACTIONS
from ..registry import MODELS
from .set_attn_mq import MultiQueryReadout, TokenEncoder
from .set_attn_mq_gru import MQRecurrentHeads
from .set_attn_v1 import SelfAttnBlock, SetEncoder, layer_init
from .set_attn_v3 import SetAttnV3


@MODELS.register("set_attn_mq_global")
class SetAttnMQGlobal(SetAttnV3):
    supports_readout_null = False

    def __init__(self, cfg: dict, spec: dict[str, tuple[int, ...]]):
        nn.Module.__init__(self)
        m = cfg["model"]
        if cfg["featurize"]["name"] != "danger_topk_global":
            raise ValueError("set_attn_mq_global requires danger_topk_global")
        if m.get("action_query", False) or m.get("player_token_enabled", False) or m.get("density_enabled", False):
            raise ValueError("set_attn_mq_global requires action_query/player_token_enabled/density_enabled=false")
        if int(m.get("sa_layers", 0)) or int(m.get("laser_sa_layers", 0)):
            raise ValueError("set_attn_mq_global uses joint_sa_layers, not sa_layers/laser_sa_layers")
        d, heads, trunk = int(m["d"]), int(m["heads"]), int(m["trunk"])
        joint_layers = int(m.get("joint_sa_layers", 1))
        queries, readout_layers = int(m.get("readout_queries", 4)), int(m.get("readout_sa_layers", 1))
        input_d = int(m.get("global_input_d", 16))
        global_queries, fusion_layers = int(m.get("global_queries", 32)), int(m.get("fusion_layers", 2))
        if min(d, heads, trunk, queries, input_d, global_queries) < 1 or d % heads or min(joint_layers, readout_layers, fusion_layers) < 0:
            raise ValueError("invalid set_attn_mq_global dimensions, queries or layers")
        self._spec = {k: tuple(spec[k]) for k in (
            "bullets", "bullets_mask", "lasers", "lasers_mask", "enemies", "enemies_mask",
            "global_bullets", "global_bullets_mask", "player", "cond")}
        affine = bool(m.get("ln_affine", True))
        self.ctx = nn.Sequential(layer_init(nn.Linear(spec["player"][0] + spec["cond"][0], d)), nn.ReLU())
        self.bullets = TokenEncoder(spec["bullets"][1], d)
        self.lasers = TokenEncoder(spec["lasers"][1], d)
        self.type_embedding = nn.Parameter(torch.randn(2, d) * 0.1)
        self.joint_sa = nn.ModuleList(SelfAttnBlock(d, heads, affine) for _ in range(joint_layers))
        self.readout = MultiQueryReadout(d, heads, queries, readout_layers, affine,
                                         readout_null=self.supports_readout_null and m.get("readout_null", False))
        self.enemies = SetEncoder(spec["enemies"][1], d, heads, d)
        self.global_bullets = TokenEncoder(spec["global_bullets"][1], input_d)
        self.global_readout = self._make_global_readout(m, d, heads, global_queries, affine, input_d)
        self.fusion = nn.ModuleList(SelfAttnBlock(d, heads, affine) for _ in range(fusion_layers))
        self.trunk = nn.Sequential(
            layer_init(nn.Linear((queries + global_queries) * d + self.enemies.out_dim + d, trunk)),
            nn.ReLU(), layer_init(nn.Linear(trunk, trunk)), nn.ReLU())
        self._init_heads(trunk)

    def _init_heads(self, trunk: int) -> None:
        self.actor = layer_init(nn.Linear(trunk, NUM_ACTIONS), std=0.01)
        self.critic = layer_init(nn.Linear(trunk, 1), std=1.0)

    def _make_global_readout(self, m: dict, d: int, heads: int, queries: int,
                             affine: bool, input_d: int) -> MultiQueryReadout:
        return MultiQueryReadout(d, heads, queries, 0, affine, input_d=input_d)

    def _read_global(self, feats: Mapping[str, Tensor], ctx: Tensor) -> Tensor:
        gm = feats["global_bullets_mask"]
        gx = torch.where(gm[..., None], feats["global_bullets"], torch.zeros_like(feats["global_bullets"]))
        return self.global_readout(self.global_bullets.tokens(gx, gm), gm, ctx)

    def encode(self, feats: Mapping[str, Tensor]) -> Tensor:
        ctx = self.ctx(torch.cat([feats["player"], feats["cond"]], dim=-1))
        near, near_mask = self.joint_tokens(feats)
        near = self.readout(near, near_mask, ctx)
        glob = self._read_global(feats, ctx)
        z = torch.cat([near, glob], dim=1)
        mask = torch.ones(z.shape[:2], dtype=torch.bool, device=z.device)
        for block in self.fusion:
            z = block(z, mask)
        em = feats["enemies_mask"]
        ex = torch.where(em[..., None], feats["enemies"], torch.zeros_like(feats["enemies"]))
        he = self.enemies(ex, em, ctx)
        return self.trunk(torch.cat([z.flatten(1), he, ctx], dim=-1))

    def forward(self, feats: Mapping[str, Tensor]) -> tuple[Tensor, Tensor]:
        h = self.encode(feats)
        return self.actor(h), self.critic(h).squeeze(-1)


@MODELS.register("set_attn_mq_global_gru")
class SetAttnMQGlobalGRU(MQRecurrentHeads, SetAttnMQGlobal):
    supports_readout_null = True

    def _make_global_readout(self, m: dict, d: int, heads: int, queries: int,
                             affine: bool, input_d: int) -> MultiQueryReadout:
        from .flex_global_readout import BlockPrefixFlexGlobalReadout

        return BlockPrefixFlexGlobalReadout(d, heads, queries, 0, affine, input_d=input_d,
                                            reorder_kv=True, sparse_enabled=m.get("global_sparse_enabled", True))

    def _read_global(self, feats: Mapping[str, Tensor], ctx: Tensor) -> Tensor:
        return self.global_readout(feats["global_bullets"], feats["global_bullets_mask"], ctx,
                                   prefix_mlp=self.global_bullets.phi)
