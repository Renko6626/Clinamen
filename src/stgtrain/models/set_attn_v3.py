"""弹／激光各自投影，联合自注意力，分类型池化；主干沿用v2。"""
from __future__ import annotations

from typing import Mapping

import torch
from torch import Tensor, nn
from torch.nn import functional as F

from ..registry import MODELS
from .set_attn_v1 import SelfAttnBlock
from .set_attn_v2 import SetAttnV2


@MODELS.register("set_attn_v3")
class SetAttnV3(SetAttnV2):
    def __init__(self, cfg: dict, spec: dict[str, tuple[int, ...]]):
        m = cfg["model"]
        if int(m.get("sa_layers", 0)) or int(m.get("laser_sa_layers", 0)):
            raise ValueError("set_attn_v3 用joint_sa_layers；sa_layers和laser_sa_layers须为0")
        layers = int(m.get("joint_sa_layers", 1))
        if layers < 0:
            raise ValueError("model.joint_sa_layers 须≥0")
        super().__init__(cfg, spec)
        self.density_enabled = bool(m.get("density_enabled", True))
        self.density_channels_last = bool(m.get("density_channels_last", True))
        if not self.density_enabled:
            self._spec.pop("density")
        d, heads = int(m["d"]), int(m["heads"])
        self.type_embedding = nn.Parameter(torch.randn(2, d) * 0.1)
        self.joint_sa = nn.ModuleList(SelfAttnBlock(d, heads, bool(m.get("ln_affine", True)))
                                      for _ in range(layers))

    def threat_tokens(self, feats: Mapping[str, Tensor]) -> tuple[Tensor, Tensor]:
        """交流后的弹和激光token；padding输入及每层输出均归零。"""
        h, _ = self.joint_tokens(feats)
        k = feats["bullets"].shape[1]
        return h[:, :k], h[:, k:]

    def joint_tokens(self, feats: Mapping[str, Tensor],
                     context_token: Tensor | None = None) -> tuple[Tensor, Tensor]:
        """联合实体表示与mask；可追加一个始终有效的[B,d]上下文token。"""
        bm, lm = feats["bullets_mask"], feats["lasers_mask"]
        bx = torch.where(bm[..., None], feats["bullets"], torch.zeros_like(feats["bullets"]))
        lx = torch.where(lm[..., None], feats["lasers"], torch.zeros_like(feats["lasers"]))
        bt = self.bullets.tokens(bx, bm)
        lt = self.lasers.tokens(lx, lm)
        # 类型参数保持fp32，激活沿用autocast精度，避免整个联合序列提升为fp32。
        bt = bt + self.type_embedding[0].to(bt.dtype)
        lt = lt + self.type_embedding[1].to(lt.dtype)
        mask = torch.cat([bm, lm], dim=1)
        h = torch.cat([bt, lt], dim=1) * mask[..., None]
        if context_token is not None:
            h = torch.cat([h, context_token.to(h.dtype)[:, None, :]], dim=1)
            mask = torch.cat([mask, torch.ones_like(mask[:, :1])], dim=1)
        for block in self.joint_sa:
            h = block(h, mask) * mask[..., None]
        return h, mask

    def global_summary(self, feats: Mapping[str, Tensor], ctx: Tensor, *, update: bool = False) -> Tensor:
        if not self.density_enabled:
            hd = torch.zeros_like(ctx)
        elif self.density_fp32:
            with torch.autocast(feats["density"].device.type, enabled=False):
                x = feats["density"].float()
                if self.density_channels_last and update:
                    hd = self._density_channels_last(x)
                else:
                    hd = self.dens_proj(self.density(x))
        else:
            hd = self.dens_proj(self.density(feats["density"]))
        return hd

    def _density_channels_last(self, x: Tensor) -> Tensor:
        # Keep the existing NCHW parameter layout (including Adam state). Convert
        # only convolution inputs/weights; the compiler can fuse ingress conversion.
        x = x.contiguous(memory_format=torch.channels_last)
        for i in (0, 2):
            conv = self.density[i]
            x = F.conv2d(x, conv.weight.contiguous(memory_format=torch.channels_last),
                         conv.bias, conv.stride, conv.padding).relu()
        n, c, h, w = x.shape
        projection = self.dens_proj[0]
        # Flatten the activation in its physical NHWC order; permute the much
        # smaller linear weight rather than materializing an NCHW activation.
        weight = projection.weight.reshape(-1, c, h, w).permute(0, 2, 3, 1).reshape(-1, c*h*w)
        return F.linear(x.permute(0, 2, 3, 1).reshape(n, -1), weight, projection.bias).relu()

    def forward(self, feats: Mapping[str, Tensor]) -> tuple[Tensor, Tensor]:
        ctx = self.ctx(torch.cat([feats["player"], feats["cond"]], dim=-1))
        bt, lt = self.threat_tokens(feats)
        hb = self.bullets(feats["bullets"], feats["bullets_mask"], ctx, bt)
        hl = self.lasers(feats["lasers"], feats["lasers_mask"], ctx, lt)
        he = self.enemies(feats["enemies"], feats["enemies_mask"], ctx)
        hd = self.global_summary(feats, ctx)
        h = self.trunk(torch.cat([hb, he, hd, ctx, hl], dim=-1))
        if self.action_query:
            logits = self.aq(torch.cat([bt, lt], dim=1),
                             torch.cat([feats["bullets_mask"], feats["lasers_mask"]], dim=1), h, feats["player"])
        else:
            logits = self.actor(h)
        return logits, self.critic(h).squeeze(-1)
