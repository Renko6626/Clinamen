"""自机条件多查询读取联合威胁，摘要交流后展平进入策略主干。"""
from __future__ import annotations

from typing import Mapping

import torch
from torch import Tensor, nn
from torch.nn import functional as F

from ..actions import NUM_ACTIONS
from ..registry import MODELS
from .set_attn_v1 import SelfAttnBlock, SetEncoder, layer_init, token_mlp
from .set_attn_v3 import SetAttnV3


class _EfficientAttentionWithNull(torch.autograd.Function):
    """Exact zero-value null-key attention on K tokens (avoids K=64 -> K=65 CUTLASS tile spill).

    For value_null == 0:
      out = sigmoid(lse_K - s_null) * Attn_K(q, K, V)
      total_lse = logaddexp(lse_K, s_null)
    Passing (out, total_lse) to efficient_attention_backward computes exact dV, dK and K-side dQ;
    only the 1-token null contribution to dQ and d(null_key) is added analytically.
    """

    @staticmethod
    def forward(ctx, q: Tensor, kk: Tensor, vv: Tensor, bias: Tensor, null_key: Tensor, scale: float) -> Tensor:
        n, h, q_len, _ = q.shape
        k_len = kk.shape[2]
        attn_bias = bias.expand(n, h, q_len, k_len)
        out_k, lse, seed, offset = torch.ops.aten._scaled_dot_product_efficient_attention(
            q, kk, vv, attn_bias, True, 0.0, False, scale=scale
        )
        lse_q = lse[..., :q_len].float()
        s_null = (q.float() * null_key.float()[None, :, None, :]).sum(dim=-1) * scale
        total_lse_q = torch.logaddexp(lse_q, s_null)
        alpha = torch.sigmoid(lse_q - s_null)
        out = (out_k.float() * alpha.unsqueeze(-1)).to(q.dtype)
        pad = lse.shape[-1] - q_len
        total_lse = F.pad(total_lse_q, (0, pad)) if pad > 0 else total_lse_q
        ctx.scale = scale
        ctx.save_for_backward(q, kk, vv, attn_bias, out, total_lse, lse_q, s_null, null_key, seed, offset)
        return out

    @staticmethod
    def backward(ctx, grad_out: Tensor):
        q, kk, vv, attn_bias, out, total_lse, lse_q, s_null, null_key, seed, offset = ctx.saved_tensors
        scale = ctx.scale
        grad_out_c = grad_out.contiguous()
        dq, dk, dv, _ = torch.ops.aten._scaled_dot_product_efficient_attention_backward(
            grad_out_c, q, kk, vv, attn_bias, out, total_lse, seed, offset, 0.0,
            [True, True, True, False], False, scale=scale
        )
        p_null = torch.sigmoid(s_null - lse_q)
        d_dot = (grad_out_c.float() * out.float()).sum(dim=-1)
        ds_null = -p_null * d_dot * scale
        dq = (dq.float() + ds_null.unsqueeze(-1) * null_key.float()[None, :, None, :]).to(q.dtype)
        dnull = (ds_null.unsqueeze(-1) * q.float()).sum(dim=(0, 2)).to(null_key.dtype)
        return dq, dk, dv, None, dnull, None


class TokenEncoder(nn.Module):
    """复用逐实体MLP，仅生成token，不构造池化参数。"""

    def __init__(self, f_in: int, d: int):
        super().__init__()
        self.phi = token_mlp(f_in, d)

    def tokens(self, x: Tensor, mask: Tensor) -> Tensor:
        return self.phi(x) * mask[..., None]


class MultiQueryReadout(nn.Module):
    def __init__(self, d: int, heads: int, queries: int, sa_layers: int, ln_affine: bool = True,
                 input_d: int | None = None, reorder_kv: bool = False, readout_null: bool = False):
        super().__init__()
        self.heads, self.dk = heads, d // heads
        self.reorder_kv = reorder_kv
        input_d = d if input_d is None else input_d
        self.seeds = nn.Parameter(torch.randn(queries, d) * 0.1)
        self.ctx = layer_init(nn.Linear(d, d), std=1.0)
        self.ln_q = nn.LayerNorm(d, elementwise_affine=ln_affine)
        self.ln_kv = nn.LayerNorm(input_d, elementwise_affine=ln_affine)
        self.q = layer_init(nn.Linear(d, d), std=1.0)
        self.kv = layer_init(nn.Linear(input_d, 2 * d), std=1.0)
        self.proj = layer_init(nn.Linear(d, d), std=1.0)
        self.ln_ff = nn.LayerNorm(d, elementwise_affine=ln_affine)
        self.ffn = nn.Sequential(layer_init(nn.Linear(d, 2 * d)), nn.ReLU(),
                                 layer_init(nn.Linear(2 * d, d), std=1.0))
        self.sa = nn.ModuleList(SelfAttnBlock(d, heads, ln_affine) for _ in range(sa_layers))
        # One extra projected key per head. Its value is always zero.
        self.null_key = nn.Parameter(torch.zeros(heads, self.dk)) if readout_null else None

    def forward(self, tokens: Tensor, mask: Tensor, ctx: Tensor) -> Tensor:
        n, k, _ = tokens.shape
        d = self.heads * self.dk
        z = self.ctx(ctx)
        z = z[:, None, :] + self.seeds.to(z.dtype)[None, :, :]
        q = self.q(self.ln_q(z)).view(n, -1, self.heads, self.dk).transpose(1, 2)
        tokens = torch.where(mask[..., None], tokens, torch.zeros_like(tokens))
        tokens = self.ln_kv(tokens)
        bias = (~mask).to(q.dtype)[:, None, None, :] * -1e4
        if self.reorder_kv:
            if self.null_key is not None:
                raise ValueError("reordered global KV does not support readout_null")
            # q (x Wk^T)^T = (q Wk) x^T; the key bias adds a row constant
            # and cancels in softmax. Move Wv/bv after the weighted sum.
            wk, wv = self.kv.weight.view(2, self.heads, self.dk, -1).unbind(0)
            q = torch.einsum("bhqd,hdi->bhqi", q, wk)
            shared = tokens.to(q.dtype)[:, None].expand(-1, self.heads, -1, -1)
            att = F.scaled_dot_product_attention(q, shared, shared, attn_mask=bias,
                                                scale=self.dk ** -0.5)
            att = torch.einsum("bhqi,hdi->bhqd", att, wv)
            att = att + self.kv.bias[d:].to(att.dtype).view(1, self.heads, 1, self.dk)
        else:
            kk, vv = self.kv(tokens).view(n, k, 2, self.heads, self.dk).permute(2, 0, 3, 1, 4)
            if self.null_key is not None:
                if q.is_cuda and k % 8 == 0 and self.dk % 8 == 0 and not torch.onnx.is_in_onnx_export():
                    att = _EfficientAttentionWithNull.apply(q, kk, vv, bias, self.null_key, self.dk ** -0.5)
                else:
                    null = self.null_key.to(kk.dtype)[None, :, None, :].expand(n, -1, -1, -1)
                    kk = torch.cat((kk, null), dim=2)
                    vv = torch.cat((vv, torch.zeros_like(null)), dim=2)
                    bias = F.pad(bias, (0, 1), value=0.0)
                    att = F.scaled_dot_product_attention(q, kk, vv, attn_mask=bias)
            else:
                att = F.scaled_dot_product_attention(q, kk, vv, attn_mask=bias)
        att = self.proj(att.transpose(1, 2).reshape(n, -1, d))
        if self.null_key is None:
            # 旧权重在全空时还会屏蔽输出投影的 bias。
            att = att * mask.any(dim=1)[:, None, None]
        z = z + att
        z = z + self.ffn(self.ln_ff(z))
        # At Q=4 the explicit all-valid mask selects the faster SDPA path on A100.
        query_mask = torch.ones(z.shape[:2], dtype=torch.bool, device=z.device)
        for block in self.sa:
            z = block(z, query_mask)
        return z


@MODELS.register("set_attn_mq")
class SetAttnMQ(SetAttnV3):
    """复用v3的threat_tokens/global_summary；独立构造实际使用的模块。"""

    def __init__(self, cfg: dict, spec: dict[str, tuple[int, ...]]):
        nn.Module.__init__(self)
        m = cfg["model"]
        self.player_token_enabled = m.get("player_token_enabled", False)
        if not isinstance(self.player_token_enabled, bool):
            raise ValueError("model.player_token_enabled must be boolean")
        if cfg["featurize"]["name"] != "danger_topk_v8":
            raise ValueError("set_attn_mq requires danger_topk_v8")
        if m.get("action_query", False) or not m.get("density_enabled", True):
            raise ValueError("set_attn_mq requires action_query=false, density_enabled=true")
        if int(m.get("sa_layers", 0)) or int(m.get("laser_sa_layers", 0)):
            raise ValueError("set_attn_mq uses joint_sa_layers; sa_layers/laser_sa_layers must be 0")
        d, heads, trunk = int(m["d"]), int(m["heads"]), int(m["trunk"])
        layers = int(m.get("joint_sa_layers", 1))
        queries, readout_layers = int(m.get("readout_queries", 4)), int(m.get("readout_sa_layers", 1))
        if d < 1 or heads < 1 or d % heads or queries < 1 or min(layers, readout_layers) < 0:
            raise ValueError("invalid set_attn_mq dimensions, queries or layers")
        self._spec = {k: tuple(spec[k]) for k in (
            "bullets", "bullets_mask", "lasers", "lasers_mask", "enemies", "enemies_mask",
            "density", "player", "cond")}
        affine = bool(m.get("ln_affine", True))
        inputs = spec["player"][0] + spec["cond"][0]
        target_valid = cfg["featurize"].get("target_valid", False)
        ctx = layer_init(nn.Linear(inputs - int(target_valid), d))
        if target_valid:
            # 同 seed 对照共享全部旧权重，新增指令位从零学习。
            ctx.weight = nn.Parameter(F.pad(ctx.weight.detach(), (0, 1)))
            ctx.in_features = inputs
        self.ctx = nn.Sequential(ctx, nn.ReLU())
        self.bullets = TokenEncoder(spec["bullets"][1], d)
        self.lasers = TokenEncoder(spec["lasers"][1], d)
        self.type_embedding = nn.Parameter(torch.randn(2, d) * 0.1)
        self.joint_sa = nn.ModuleList(SelfAttnBlock(d, heads, affine) for _ in range(layers))
        self.readout = MultiQueryReadout(d, heads, queries, readout_layers, affine,
                                         readout_null=m.get("readout_null", False))
        self.enemies = SetEncoder(spec["enemies"][1], d, heads, d,
                                  packed_kv=bool(m.get("enemy_packed_kv", True)))
        self.density_enabled = True
        self.density_fp32 = bool(m.get("density_fp32", False))
        self.density_channels_last = bool(m.get("density_channels_last", True))
        c, h, w = spec["density"]
        self.density = nn.Sequential(
            layer_init(nn.Conv2d(c, 16, 3, padding=1)), nn.ReLU(),
            layer_init(nn.Conv2d(16, 16, 3, stride=2, padding=1)), nn.ReLU(), nn.Flatten())
        self.dens_proj = nn.Sequential(layer_init(nn.Linear(16 * ((h + 1) // 2) * ((w + 1) // 2), d)), nn.ReLU())
        self.trunk = nn.Sequential(layer_init(nn.Linear(queries * d + self.enemies.out_dim + 2 * d, trunk)),
                                   nn.ReLU(), layer_init(nn.Linear(trunk, trunk)), nn.ReLU())
        self._init_heads(trunk)
        if self.player_token_enabled:
            self.player_type_embedding = nn.Parameter(torch.randn(d) * 0.1)

    def _init_heads(self, trunk: int) -> None:
        self.actor = layer_init(nn.Linear(trunk, NUM_ACTIONS), std=0.01)
        self.critic = layer_init(nn.Linear(trunk, 1), std=1.0)

    def encode(self, feats: Mapping[str, Tensor], *, update: bool = False) -> Tensor:
        ctx = self.ctx(torch.cat([feats["player"], feats["cond"]], dim=-1))
        player_token = (ctx + self.player_type_embedding.to(ctx.dtype)
                        if self.player_token_enabled else None)
        tokens, mask = self.joint_tokens(feats, player_token)
        z = self.readout(tokens, mask, ctx).flatten(1)
        he = self.enemies(feats["enemies"], feats["enemies_mask"], ctx, update=update)
        hd = self.global_summary(feats, ctx, update=update)
        return self.trunk(torch.cat([z, he, hd, ctx], dim=-1))

    def forward(self, feats: Mapping[str, Tensor]) -> tuple[Tensor, Tensor]:
        h = self.encode(feats)
        return self.actor(h), self.critic(h).squeeze(-1)
