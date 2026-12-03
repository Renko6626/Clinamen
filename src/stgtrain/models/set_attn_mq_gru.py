"""MQ4 单帧摘要与跨帧 GRU 状态共同进入策略和价值头。"""
from __future__ import annotations

import math
from typing import Mapping

import torch
from torch import Tensor, nn
from torch.nn import functional as F

from ..actions import NUM_ACTIONS, TAP_ACTIONS, TAP_MODES
from ..registry import MODELS
from .set_attn_mq import SetAttnMQ


class MQRecurrentHeads:
    """共享MQ的GRU状态、门归一化以及策略/价值头。"""
    hidden_size = 128

    def __init__(self, cfg: dict, spec: dict[str, tuple[int, ...]]):
        super().__init__(cfg, spec)
        self.gru_grouped_ln = bool(cfg["model"].get("gru_grouped_ln", True))
        if cfg["model"].get("gru_layer_norm", False):
            self.reset_norm = nn.LayerNorm(self.hidden_size)
            self.update_norm = nn.LayerNorm(self.hidden_size)
            self.candidate_norm = nn.LayerNorm(self.hidden_size)
        else:
            self.reset_norm = nn.Identity()
            self.update_norm = nn.Identity()
            self.candidate_norm = nn.Identity()
        if cfg.get("control", {}).get("mode") in TAP_MODES:
            # Both arms start with identical GRU/critic weights and direction probabilities.
            # Divide each moving command's initial probability equally between holding and tapping.
            hold = self.actor
            self.actor = nn.Linear(hold.in_features, TAP_ACTIONS)
            with torch.no_grad():
                self.actor.weight[:NUM_ACTIONS].copy_(hold.weight)
                self.actor.weight[NUM_ACTIONS:].copy_(hold.weight[2:])
                self.actor.bias[:NUM_ACTIONS].copy_(hold.bias)
                self.actor.bias[NUM_ACTIONS:].copy_(hold.bias[2:])
                self.actor.bias[2:].sub_(math.log(2.0))

    def _init_heads(self, trunk: int) -> None:
        super()._init_heads(trunk + self.hidden_size)
        self.gru = nn.GRUCell(trunk, self.hidden_size)

    def initial_state(self, batch_size: int, device: torch.device | str) -> Tensor:
        return torch.zeros(batch_size, self.hidden_size, dtype=torch.float32, device=device)

    def _input_gates(self, summary: Tensor) -> Tensor:
        return F.linear(summary, self.gru.weight_ih, self.gru.bias_ih)

    def _advance(self, gates: Tensor, state: Tensor) -> Tensor:
        # GRUCell equations let the sequence path batch the input projection across time.
        # Keep gate arithmetic and the carried state in FP32 under autocast.
        reset_x, update_x, new_x = gates.to(state.dtype).chunk(3, dim=-1)
        hidden_gates = F.linear(state, self.gru.weight_hh, self.gru.bias_hh)
        reset_h, update_h, new_h = hidden_gates.to(state.dtype).chunk(3, dim=-1)
        reset = torch.sigmoid(self.reset_norm(reset_x + reset_h))
        update = torch.sigmoid(self.update_norm(update_x + update_h))
        candidate = torch.tanh(self.candidate_norm(new_x + reset * new_h))
        return candidate + update * (state - candidate)

    def _grouped_norm_affine(self) -> tuple[Tensor, Tensor]:
        weight = torch.stack((self.reset_norm.weight, self.update_norm.weight))
        bias = torch.stack((self.reset_norm.bias, self.update_norm.bias))
        return weight, bias

    def _advance_grouped(self, gates: Tensor, state: Tensor,
                         affine: tuple[Tensor, Tensor]) -> Tensor:
        hidden_gates = F.linear(state, self.gru.weight_hh, self.gru.bias_hh)
        return self._grouped_gates(gates, state, hidden_gates, affine)

    def _grouped_gates(self, gates: Tensor, state: Tensor, hidden_gates: Tensor,
                       affine: tuple[Tensor, Tensor]) -> Tensor:
        # Reset/update do not depend on each other. Reduce the two H-wide
        # rows together, not a single 2H-wide row. Candidate still depends on
        # reset, and all gate arithmetic remains FP32.
        x = gates.to(state.dtype).reshape(-1, 3, self.hidden_size)
        h = hidden_gates.to(state.dtype).reshape_as(x)
        ru = F.layer_norm(x[:, :2] + h[:, :2], (self.hidden_size,),
                          eps=self.reset_norm.eps)
        reset, update = torch.sigmoid(ru * affine[0] + affine[1]).unbind(1)
        candidate = torch.tanh(self.candidate_norm(x[:, 2] + reset * h[:, 2]))
        return candidate + update * (state - candidate)

    def forward_step(self, feats: Mapping[str, Tensor], state: Tensor) -> tuple[Tensor, Tensor, Tensor]:
        summary = self.encode(feats)
        state = self._advance(self._input_gates(summary), state)
        h = torch.cat((summary, state), dim=-1)
        return self.actor(h), self.critic(h).squeeze(-1), state

    forward = forward_step

    def _encode_sequence(self, feats: Mapping[str, Tensor]) -> Tensor:
        return self.encode(feats)

    def forward_sequence(self, feats: Mapping[str, Tensor], state: Tensor,
                         episode_starts: Tensor) -> tuple[Tensor, Tensor, Tensor]:
        """Encode [T, B, ...] features together and reset each state before its first frame."""
        steps, batch = episode_starts.shape
        flat = {key: feats[key].flatten(0, 1) for key in self._spec}
        summary = self._encode_sequence(flat).reshape(steps, batch, -1)
        inputs = self._input_gates(summary)
        states = []
        if self.gru_grouped_ln and isinstance(self.reset_norm, nn.LayerNorm):
            affine = self._grouped_norm_affine()
            for gates, start in zip(inputs.unbind(), episode_starts.unbind()):
                state = self._advance_grouped(gates, torch.where(start[:, None], 0.0, state), affine)
                states.append(state)
        else:
            for gates, start in zip(inputs.unbind(), episode_starts.unbind()):
                state = self._advance(gates, torch.where(start[:, None], 0.0, state))
                states.append(state)
        h = torch.cat((summary, torch.stack(states)), dim=-1)
        return self.actor(h), self.critic(h).squeeze(-1), state


@MODELS.register("set_attn_mq_gru")
class SetAttnMQGRU(MQRecurrentHeads, SetAttnMQ):
    def _encode_sequence(self, feats: Mapping[str, Tensor]) -> Tensor:
        # Model layout/backend experiments affect PPO updates only. Rollout
        # sampling, evaluation and export keep the reference one-step encoder.
        return self.encode(feats, update=True)
