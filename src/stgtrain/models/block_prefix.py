"""128-slot CUDA tiles for the global token MLP and LayerNorm."""

from __future__ import annotations

import torch
import triton
import triton.language as tl
from torch import Tensor

BLOCK_SIZE = 128
WIDTH = 16
FEATURES = 5
# Per-tile FP32 partials: W1, W2, b1, b2, LayerNorm scale, LayerNorm bias.
PARTIAL_WIDTH = WIDTH * FEATURES + WIDTH * WIDTH + 4 * WIDTH


@triton.jit
def _activations(X, W1, B1, W2, B2, row, channel, valid, eps: tl.constexpr):
    dt: tl.constexpr = W1.dtype.element_ty
    features = tl.load(X + row[:, None] * 5 + channel[None, :],
                       valid[:, None] & (channel[None, :] < 5), 0).to(dt)
    w1 = tl.load(W1 + channel[None, :] * 5 + channel[:, None],
                 channel[:, None] < 5, 0)
    w2 = tl.load(W2 + channel[None, :] * 16 + channel[:, None])
    bias1 = tl.load(B1 + channel).to(tl.float32)
    bias2 = tl.load(B2 + channel).to(tl.float32)
    pre1 = (tl.dot(features, w1, input_precision="ieee") + bias1[None, :]).to(dt)
    a1 = tl.maximum(pre1, 0).to(dt)
    pre2 = (tl.dot(a1, w2, input_precision="ieee") + bias2[None, :]).to(dt)
    a2 = tl.maximum(pre2.to(tl.float32), 0)
    centered = a2 - tl.sum(a2, axis=1)[:, None] / 16.0
    rstd = tl.rsqrt(tl.sum(centered * centered, axis=1) / 16.0 + eps)
    normalized = centered * rstd[:, None]
    return features, w1, w2, a1, pre2, normalized, rstd


@triton.jit
def _prefix_forward(X, M, W1, B1, W2, B2, G, P, Y, eps: tl.constexpr):
    row = tl.program_id(0) * 128 + tl.arange(0, 128)
    channel = tl.arange(0, 16)
    valid = tl.load(M + row) != 0
    if tl.sum(valid.to(tl.int32), axis=0) != 0:
        _, _, _, _, _, normalized, _ = _activations(X, W1, B1, W2, B2, row, channel, valid, eps)
        scale = tl.load(G + channel)
        shift = tl.load(P + channel)
        result = tl.where(valid[:, None], normalized * scale[None, :] + shift[None, :], 0.0)
        tl.store(Y + row[:, None] * 16 + channel[None, :], result)
    else:
        tl.store(Y + row[:, None] * 16 + channel[None, :], 0.0)


@triton.jit
def _prefix_backward(X, M, W1, B1, W2, B2, G, DY, DX, PARTIALS, eps: tl.constexpr,
                     need_x: tl.constexpr, partial_width: tl.constexpr):
    block = tl.program_id(0)
    row = block * 128 + tl.arange(0, 128)
    channel = tl.arange(0, 16)
    field = tl.arange(0, 512)
    valid = tl.load(M + row) != 0
    base = PARTIALS + block * partial_width
    if tl.sum(valid.to(tl.int32), axis=0) != 0:
        dt: tl.constexpr = W1.dtype.element_ty
        features, w1, w2, a1, pre2, normalized, rstd = _activations(
            X, W1, B1, W2, B2, row, channel, valid, eps
        )
        dy = tl.load(DY + row[:, None] * 16 + channel[None, :], valid[:, None], 0).to(tl.float32)
        scale = tl.load(G + channel)
        dnorm = dy * scale[None, :]
        mean = tl.sum(dnorm, axis=1) / 16.0
        corr = tl.sum(dnorm * normalized, axis=1) / 16.0
        da2 = (dnorm - mean[:, None] - normalized * corr[:, None]) * rstd[:, None]
        d2 = tl.where((pre2 > 0) & valid[:, None], da2, 0).to(dt)
        da1 = tl.dot(d2, tl.trans(w2), input_precision="ieee").to(dt)
        d1 = tl.where(a1 > 0, da1, 0).to(dt)
        dw1 = tl.dot(tl.trans(d1), features, input_precision="ieee")
        dw2 = tl.dot(tl.trans(d2), a1, input_precision="ieee")
        db1 = tl.sum(d1.to(tl.float32), axis=0)
        db2 = tl.sum(d2.to(tl.float32), axis=0)
        dscale = tl.sum(dy * normalized, axis=0)
        dshift = tl.sum(dy, axis=0)

        tl.store(base + channel[:, None] * 5 + channel[None, :], dw1, channel[None, :] < 5)
        tl.store(base + 80 + channel[:, None] * 16 + channel[None, :], dw2)
        tl.store(base + 336 + channel, db1)
        tl.store(base + 352 + channel, db2)
        tl.store(base + 368 + channel, dscale)
        tl.store(base + 384 + channel, dshift)
        if need_x:
            dx = tl.dot(d1, tl.trans(w1), input_precision="ieee").to(dt)
            tl.store(DX + row[:, None] * 5 + channel[None, :], dx, channel[None, :] < 5)
    else:
        tl.store(base + field, 0.0, field < partial_width)
        if need_x:
            tl.store(DX + row[:, None] * 5 + channel[None, :], 0.0, channel[None, :] < 5)


@torch.library.custom_op("clinamen::block_prefix", mutates_args=(), device_types="cuda")
def _forward(x: Tensor, mask: Tensor, w1: Tensor, b1: Tensor, w2: Tensor, b2: Tensor,
             scale: Tensor, shift: Tensor, eps: float) -> Tensor:
    y = x.new_empty((*x.shape[:-1], WIDTH), dtype=w1.dtype)
    _prefix_forward[(mask.numel() // BLOCK_SIZE,)](x, mask, w1, b1, w2, b2, scale, shift, y, eps)
    return y


@_forward.register_fake
def _forward_fake(x, mask, w1, b1, w2, b2, scale, shift, eps):
    return x.new_empty((*x.shape[:-1], WIDTH), dtype=w1.dtype)


@torch.library.custom_op("clinamen::block_prefix_backward", mutates_args=(), device_types="cuda")
def _backward(x: Tensor, mask: Tensor, w1: Tensor, b1: Tensor, w2: Tensor, b2: Tensor,
              scale: Tensor, dy: Tensor, eps: float, need_x: bool) -> tuple[Tensor, Tensor, Tensor, Tensor, Tensor, Tensor, Tensor]:
    blocks = mask.numel() // BLOCK_SIZE
    partials = x.new_empty((blocks, PARTIAL_WIDTH), dtype=torch.float32)
    dx = torch.empty_like(x) if need_x else x.new_empty((0,))
    _prefix_backward[(blocks,)](x, mask, w1, b1, w2, b2, scale, dy, dx, partials, eps, need_x,
                                 PARTIAL_WIDTH)
    a, c, b, d, g, p = partials.sum(0).split((80, 256, 16, 16, 16, 16))
    return (dx, a.reshape_as(w1).to(w1.dtype, copy=True), b.to(b1.dtype, copy=True),
            c.reshape_as(w2).to(w2.dtype, copy=True), d.to(b2.dtype, copy=True), g.clone(), p.clone())


@_backward.register_fake
def _backward_fake(x, mask, w1, b1, w2, b2, scale, dy, eps, need_x):
    dx = torch.empty_like(x) if need_x else x.new_empty((0,))
    return dx, torch.empty_like(w1), torch.empty_like(b1), torch.empty_like(w2), torch.empty_like(b2), torch.empty_like(scale), torch.empty_like(scale)


def _setup_context(ctx, inputs, output):
    x, mask, w1, b1, w2, b2, scale, _, eps = inputs
    ctx.save_for_backward(x, mask, w1, b1, w2, b2, scale)
    ctx.eps = eps


def _autograd(ctx, dy):
    need_x = ctx.needs_input_grad[0]
    dx, w1, b1, w2, b2, scale, shift = _backward(*ctx.saved_tensors, dy.contiguous(), ctx.eps, need_x)
    return dx if need_x else None, None, w1, b1, w2, b2, scale, shift, None


_forward.register_autograd(_autograd, setup_context=_setup_context)


def block_prefix(x: Tensor, mask: Tensor, mlp, norm, dtype: torch.dtype) -> Tensor:
    first, second = mlp[0], mlp[2]
    scale, shift = norm.weight, norm.bias
    if scale is None:
        scale = x.new_ones((WIDTH,), dtype=torch.float32)
        shift = x.new_zeros((WIDTH,), dtype=torch.float32)
    # Match autocast Linear operand rounding. Raw slots are converted inside active tiles.
    return _forward(x.contiguous(), mask.contiguous(), first.weight.to(dtype), first.bias.to(dtype),
                    second.weight.to(dtype), second.bias.to(dtype), scale.float(),
                    shift.float(), norm.eps)
