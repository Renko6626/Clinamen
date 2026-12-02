#!/usr/bin/env python3
"""Offline parameter census and tensor-size inventory for the approved MQ global design.

This is NOT a trainable model implementation or a CUDA peak-memory measurement.
All modules are constructed on the meta device; no training, GPU or engine starts.
"""
from __future__ import annotations

import argparse
import json
import math
from pathlib import Path

import torch
from torch import nn

from stgtrain.config import load_config
from stgtrain.featurize.danger_topk_v8 import DangerTopKV8
from stgtrain.models.set_attn_mq import SetAttnMQ, MultiQueryReadout
from stgtrain.models.set_attn_v1 import SelfAttnBlock, token_mlp

GIB = 2**30


def count(module):
    return sum(p.numel() for p in module.parameters())


def census(cfg):
    m, f = cfg['model'], cfg['featurize']
    if (m['name'], m['d'], m['heads'], m['trunk'], m.get('readout_queries'),
        m.get('readout_sa_layers'), m.get('joint_sa_layers'), f['k_bullets'], f['k_lasers']) != (
            'set_attn_mq', 64, 4, 256, 4, 1, 1, 64, 8):
        raise ValueError('estimator expects the approved MQ4 d64/h4/trunk256/K64/L8 baseline')
    if m.get('player_token_enabled', False) or not m.get('ln_affine', True):
        raise ValueError('estimator expects no player token and affine LayerNorm')
    if f.get('frame') != 'static' or f.get('dt') is not False:
        raise ValueError('estimator expects 5D raw bullets: static frame, dt=false')
    spec = DangerTopKV8(cfg).spec()
    with torch.device('meta'):
        baseline = SetAttnMQ(cfg, spec)
        # A module inventory only. nn.Module has no forward implementation here.
        proposed = nn.Module()
        for name, module in baseline.named_children():
            if name not in ('density', 'dens_proj', 'trunk'):
                proposed.add_module(name, module)
        proposed.register_parameter('type_embedding', baseline.type_embedding)
        global_read = MultiQueryReadout(64, 4, 32, 0)
        global_read.ln_kv = nn.LayerNorm(16)
        global_read.kv = nn.Linear(16, 128)
        proposed.add_module('global_encoder', token_mlp(5, 16))
        proposed.add_module('global_readout', global_read)
        proposed.add_module('fusion', nn.ModuleList(SelfAttnBlock(64, 4) for _ in range(2)))
        proposed.add_module('trunk', nn.Sequential(nn.Linear(2560, 256), nn.ReLU(),
                                                   nn.Linear(256, 256), nn.ReLU()))
    modules = {name: count(module) for name, module in proposed.named_children()}
    modules['type_embedding'] = proposed.type_embedding.numel()
    assert sum(modules.values()) == count(proposed)
    # Independent layer arithmetic for the changes to the existing model.
    linear = lambda i, o: i * o + o
    read_count = (32*64 + linear(64,64) + 2*64 + 2*16 + linear(64,64)
                  + linear(16,128) + linear(64,64) + 2*64 + linear(64,128) + linear(128,64))
    block_count = 4*64 + linear(64,192) + linear(64,64) + linear(64,128) + linear(128,64)
    arithmetic = (count(baseline) - count(baseline.density) - count(baseline.dens_proj)
                  + (2560 - baseline.trunk[0].in_features)*256
                  + linear(5,16) + linear(16,16) + read_count + 2*block_count)
    assert arithmetic == count(proposed)
    return {'baseline': count(baseline), 'proposed': count(proposed),
            'ratio': count(proposed)/count(baseline), 'modules': modules,
            'fp32_weights_MiB': count(proposed)*4/2**20,
            'fp32_weights_grad_adam_MiB': count(proposed)*16/2**20}, spec


def inventory(cfg, spec, n_global, minibatch):
    samples = cfg['env']['num_envs'] * cfg['ppo']['num_steps']
    per_sample = lambda fields: sum(math.prod(shape)*(1 if k.endswith('_mask') else 4)
                                     for k, shape in fields.items())
    new_spec = {k:v for k,v in spec.items() if k != 'density'}
    new_spec.update(global_bullets=(n_global,5), global_bullets_mask=(n_global,))
    old_bytes, new_bytes = per_sample(spec)*samples, per_sample(new_spec)*samples
    global_bytes = samples*n_global*21
    # The large K/V projection is 16 -> 2*64, not 16 -> 2*16.
    kv = minibatch*n_global*128*2
    encoded = minibatch*n_global*16*2
    scores = minibatch*4*32*n_global*2
    return {
        'global_bullets': n_global, 'minibatch_samples': minibatch,
        'feature_spec': new_spec, 'feature_bytes_per_sample': per_sample(new_spec),
        'global_feature_and_mask_GiB': global_bytes/GIB,
        'all_features_one_rollout_GiB': new_bytes/GIB,
        'baseline_all_features_one_rollout_GiB': old_bytes/GIB,
        'net_one_rollout_increase_GiB': (new_bytes-old_bytes)/GIB,
        'original_plus_shuffled_features_GiB': 2*new_bytes/GIB,
        'three_feature_copies_transient_GiB': 3*new_bytes/GIB,
        'global_kv_one_bf16_tensor_GiB': kv/GIB,
        'one_global_encoded16_bf16_tensor_GiB': encoded/GIB,
        'one_fusion36x64_bf16_tensor_GiB': minibatch*36*64*2/GIB,
        'one_unfused_cross_attention_score_bf16_GiB': scores/GIB,
        'two_feature_copies_plus_global_kv_only_GiB': (2*new_bytes+kv)/GIB,
    }


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--config', default='configs/exp-full-pretrain-mq4-free.toml')
    ap.add_argument('--out', type=Path, required=True)
    args = ap.parse_args()
    cfg = load_config(args.config)
    parameters, spec = census(cfg)
    batch = cfg['env']['num_envs']*cfg['ppo']['num_steps']
    mb = batch//cfg['ppo']['num_minibatches']
    if batch % cfg['ppo']['num_minibatches']:
        raise ValueError('non-divisible rollout batch')
    result = {
        'status': 'offline design estimate; production model not implemented; no GPU measurement',
        'baseline_config': args.config, 'parameters': parameters,
        'rollout_samples': batch, 'current_minibatch_samples': mb,
        'current_shape': [inventory(cfg,spec,n,mb) for n in (512,1024)],
        'sensitivity_only_not_approved_training_changes': [
            inventory(cfg,spec,n,b) for n in (512,1024) for b in (16384,8192)],
        'notes': [
            'Sizes are GiB, using FP32 raw features, bool masks and bf16 model activations.',
            'Two full feature copies persist during update: original container and shuffled gather.',
            'A third can coexist while replacing the previous shuffled copy or stacking the next rollout.',
            'Transient three-copy and backprop activation maxima need not occur at the same time.',
            'The subtotal is NOT peak VRAM: excludes near/fusion autograd, extra narrow activations, '
            'gradient intermediates, graph buffers/private pools, CUDA context and allocator reservation.',
            'SDPA fused kernels need not materialize the score matrix; math fallback can be much larger.',
            'Weights, grads and two Adam moments are FP32; excludes optimizer temporary storage.',
            'Smaller minibatches change PPO optimization steps and require separate approval.',
        ],
    }
    args.out.parent.mkdir(parents=True,exist_ok=True)
    args.out.write_text(json.dumps(result,ensure_ascii=False,indent=2)+'\n')
    print(json.dumps({'parameters':parameters,'current_shape':[
        {k:v for k,v in r.items() if k not in ('feature_spec','feature_bytes_per_sample')}
        for r in result['current_shape']]},indent=2))


if __name__ == '__main__':
    main()
