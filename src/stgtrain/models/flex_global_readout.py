"""Block-sparse global readout from the MQ-global Magnus training run."""
from __future__ import annotations

import torch
from torch.nn.attention.flex_attention import BlockMask, flex_attention

from .set_attn_mq import MultiQueryReadout

BLOCK_SIZE = 128


def _attention(query, shared, valid, scale):
    # Torch 2.5.1 Inductor needs the input mask itself in the mask-mod closure.
    # FlexAttention's default empty-row handling allows zero active blocks.
    active = valid.view(valid.size(0), -1, BLOCK_SIZE).any(dim=-1)
    sizes = active.sum(dim=-1, dtype=torch.int32)[:, None, None]
    indices = active.to(torch.int32).argsort(dim=-1, descending=True, stable=True)
    indices = indices.to(torch.int32)[:, None, None, :]

    def keep(batch, head, query_index, key_index):
        return valid[batch, key_index]

    mask = BlockMask.from_kv_blocks(sizes, indices, BLOCK_SIZE=BLOCK_SIZE, mask_mod=keep)
    return flex_attention(query, shared, shared, block_mask=mask, scale=scale)


_compiled_attention = torch.compile(_attention, dynamic=False, fullgraph=True)


class BlockPrefixFlexGlobalReadout(MultiQueryReadout):
    """Identical learned parameters to dense, with a fixed-shape CUDA BF16 path."""

    def __init__(self, *args, sparse_enabled: bool = True, **kwargs):
        super().__init__(*args, **kwargs)
        self.sparse_enabled = sparse_enabled
        self.encode_blocks = None
        # Register the custom ops before Dynamo traces the first training forward.
        # Keep Triton an optional dependency for CPU evaluation and ONNX export.
        if sparse_enabled and torch.cuda.is_available():
            from .block_prefix import block_prefix

            self.encode_blocks = block_prefix

    def forward(self, tokens, mask, ctx, prefix_mlp):
        if (self.encode_blocks is not None and self.training and tokens.is_cuda
                and tokens.shape[-1] == 5 and self.ln_kv.normalized_shape == (16,)
                and tokens.shape[0] > 0
                and mask.shape[-1] >= BLOCK_SIZE and mask.shape[-1] % BLOCK_SIZE == 0
                and self.heads * self.seeds.size(0) == BLOCK_SIZE
                and self.reorder_kv and self.null_key is None and not self.sa
                and ctx.dtype == torch.bfloat16):
            return self._forward_sparse(tokens, mask, ctx, prefix_mlp)
        # In particular, variable-sized evaluations don't recompile a sparse kernel
        # for each surviving batch size. Invalid raw slots may contain NaNs.
        tokens = torch.where(mask[..., None], tokens, torch.zeros_like(tokens))
        tokens = prefix_mlp(tokens) * mask[..., None]
        return super().forward(tokens, mask, ctx)

    def _forward_sparse(self, tokens, mask, ctx, prefix_mlp):
        n = tokens.size(0)
        d = self.heads * self.dk
        z = self.ctx(ctx)
        z = z[:, None, :] + self.seeds.to(z.dtype)[None, :, :]
        q = self.q(self.ln_q(z)).view(n, -1, self.heads, self.dk).transpose(1, 2)
        mask = mask.contiguous()
        tokens = self.encode_blocks(tokens, mask, prefix_mlp, self.ln_kv, q.dtype)
        wk, wv = self.kv.weight.view(2, self.heads, self.dk, -1).unbind(0)
        q = torch.einsum("bhqd,hdi->bhqi", q, wk)
        # All projected heads share the same key/value tokens and mask.
        width = q.size(2)
        q = q.reshape(n, 1, self.heads * width, tokens.size(-1))
        shared = tokens.to(q.dtype)[:, None]
        # The rollout bootstrap value call can be eager.
        attention = _attention if torch.compiler.is_dynamo_compiling() else _compiled_attention
        att = attention(q, shared, mask, self.dk ** -0.5)
        att = att.reshape(n, self.heads, width, -1)
        att = torch.einsum("bhqi,hdi->bhqd", att, wv)
        att = att + self.kv.bias[d:].to(att.dtype).view(1, self.heads, 1, self.dk)
        att = self.proj(att.transpose(1, 2).reshape(n, -1, d))
        z = z + torch.where(mask.any(dim=1)[:, None, None], att, torch.zeros_like(att))
        return z + self.ffn(self.ln_ff(z))
