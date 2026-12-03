"""rollout 每步的小算子录成 CUDA 图：特征化一张，reward + 逐局统计一张。

为什么：这几段在 2048 env 上每步只有几 MB 的数据，GPU 算起来是微秒级，真正花时间的是 Python 逐个发射
一两百个小核（A100 实测特征化 0.33 s + reward 0.27 s / 更新，而 512 → 2048 env 工作量 ×4、更新耗时只 +33%，
见 docs/perf-baseline.md）。录成图之后每步各只剩一次重放。

**不编译，只录图**：重放的是与 eager 相同的核，结果与 eager 一致（密度图的 scatter_add 用原子加，求和顺序
本来就不定，两边同样如此）；也省掉 torch.compile 的冷启动，不受 Magnus（torch 2.5）与 Vast（2.14）版本差影响。

录图的约束，改特征化器 / reward 项 / EpisodeTracker 时要守住：
- 不能有 CPU 同步（`.item()`、`.cpu()`、按张量值走 Python 分支）、不能新建 CPU 张量再搬上 GPU、不能用随机数；
- 输出形状只由 num_envs / bullets_cap 等配置决定；RawObs / StepInfo 哪些字段为 None 在一次训练内不能变；
- 图里不能插子阶段计时（计时要 synchronize）——所以开图时 perf 里只剩 featurize / reward 两个父阶段。
EpisodeTracker 的状态走图的输入 / 输出（`EpisodeTracker.step` 是纯函数），待 pop 的记录在图外追加。
"""
from __future__ import annotations

import dataclasses
from types import SimpleNamespace

import torch
from torch import Tensor
from torch.utils._pytree import tree_flatten, tree_unflatten

from .envwrap import RawObs, StepInfo, TickObs
from .episodes import EpisodeTracker
from .reward import RewardFn
from .decision import merge_active, track_active
from .perf import maybe_phase

WARMUP = 3   # 前几次在旁路流上直接执行（让 cuBLAS 等懒初始化先发生），之后才捕获


class FastCudaGraph:
    """无宿主同步的原生 CUDA Graph 包装器（兼容 torch 2.5 / 2.14，不依赖 tensordict 0.6.2）。

    tensordict 0.6.2 的 `CudaGraphModule` 每次 replay 都会调 `torch.cuda.synchronize()` 并逐个
    `.clone()` 所有输出，120 步 rollout 上仅同步就会卡出上百毫秒。本包装只在 warmup/capture
    阶段同步，replay 路径在当前流上顺序执行 `_foreach_copy_ -> graph.replay() -> _foreach_copy_`，
    零宿主同步；CPU 或非 CUDA 张量直接透传。
    """

    def __init__(self, module, warmup: int = 2, *, clone_outputs: bool | tuple[int, ...] = True):
        self.module = module
        self._warmup = max(1, int(warmup))
        self._clone_outputs = clone_outputs
        self._counter = 0
        self._has_cuda = torch.cuda.is_available()
        self._stream: torch.cuda.Stream | None = None
        self._graph: torch.cuda.CUDAGraph | None = None
        self._in_spec = None
        self._tensor_in_idx: list[int] = []
        self._in_flat: list = []
        self._in_dsts: list[Tensor] = []
        self._out_flat: list = []
        self._out_spec = None
        self._clone_idx: list[int] = []
        self._clone_srcs: list[Tensor] = []

    def __call__(self, *args):
        if not self._has_cuda:
            return self.module(*args)
        flat, spec = tree_flatten(args)
        if self._counter >= self._warmup:
            if self._tensor_in_idx:
                torch._foreach_copy_(self._in_dsts, [flat[i] for i in self._tensor_in_idx])
            self._graph.replay()
            outs = list(self._out_flat)
            if self._clone_idx:
                clones = [torch.empty_like(t) for t in self._clone_srcs]
                torch._foreach_copy_(clones, self._clone_srcs)
                for idx, c in zip(self._clone_idx, clones):
                    outs[idx] = c
            return tree_unflatten(outs, self._out_spec)
        first_t = next((x for x in flat if isinstance(x, Tensor)), None)
        if first_t is None or first_t.device.type != "cuda":
            return self.module(*args)
        dev = first_t.device
        with torch.cuda.device(dev):
            if self._stream is None:
                self._stream = torch.cuda.Stream(device=dev)
            cur = torch.cuda.current_stream(dev)
            if self._counter < self._warmup - 1:
                self._stream.wait_stream(cur)
                with torch.cuda.stream(self._stream):
                    out = self.module(*args)
                cur.wait_stream(self._stream)
                self._counter += 1
                return out
            self._in_spec = spec
            self._tensor_in_idx = [i for i, x in enumerate(flat) if isinstance(x, Tensor)]
            self._in_flat = [x.detach().clone() if isinstance(x, Tensor) else x for x in flat]
            self._in_dsts = [self._in_flat[i] for i in self._tensor_in_idx]
            static_args = tree_unflatten(self._in_flat, self._in_spec)
            torch.cuda.synchronize(dev)
            this_out = self.module(*args)
            torch.cuda.synchronize(dev)
            self._graph = torch.cuda.CUDAGraph()
            with torch.cuda.graph(self._graph, stream=self._stream):
                out = self.module(*static_args)
            torch.cuda.synchronize(dev)
            self._out_flat, self._out_spec = tree_flatten(out)
            if self._clone_outputs is True:
                self._clone_idx = [i for i, x in enumerate(self._out_flat) if isinstance(x, Tensor)]
            elif self._clone_outputs is False:
                self._clone_idx = []
            else:
                self._clone_idx = [i for i in self._clone_outputs if isinstance(self._out_flat[i], Tensor)]
            self._clone_srcs = [self._out_flat[i] for i in self._clone_idx]
            self._counter += 1
            return this_out


# 保持模块级符号名与既有单测的 monkeypatch 约定一致
CudaGraphModule = FastCudaGraph


def _pack(x) -> dict[str, Tensor]:
    """dataclass → 只含张量的 dict（CudaGraphModule 按 pytree 展开输入；None 字段不进图）。"""
    return {f.name: v for f in dataclasses.fields(x) if (v := getattr(x, f.name)) is not None}


def supports_compact_reward(reward_fn, tracker) -> bool:
    # A custom tracker or reward can observe arbitrary RawObs fields.
    return (type(reward_fn) is RewardFn and reward_fn.supports_compact_ticks
            and type(tracker) is EpisodeTracker)


def _reward_observations(prev, cur):
    p = {"player_xy": prev.player_xy, "target_xy": prev.target_xy}
    c = {"player_xy": cur.player_xy}
    if isinstance(cur, RawObs):
        c.update(player_hit_r=cur.player_hit_r, bullets=cur.bullets, bullets_mask=cur.bullets_mask)
    else:
        c["near_edge"] = cur.near_edge
    return p, c


class RolloutGraphs:
    def __init__(self, featurizer, reward_fn, tracker, graphs: bool, *, compact_reward: bool = False,
                 prepare_features: bool = False):
        from .featurize.danger_topk_v8 import DangerTopKV8

        self.featurizer, self.reward_fn, self.tracker = featurizer, reward_fn, tracker
        self.compact_reward = bool(compact_reward and supports_compact_reward(reward_fn, tracker))
        self.graphs = bool(graphs)
        # The PPO caller consumes these immutable boundary features at its next
        # decision (or bootstrap). Other callbacks may mutate observations.
        self.prepare_features = prepare_features and self.compact_reward and type(featurizer) is DangerTopKV8 and graphs
        self._prepared = None
        if not self.graphs:
            return

        def feat(obs: dict[str, Tensor]) -> dict[str, Tensor]:
            return featurizer(RawObs(**obs))

        def reward_track(prev: dict[str, Tensor], cur: dict[str, Tensor], info: dict[str, Tensor], state):
            p, c, i = RawObs(**prev), RawObs(**cur), StepInfo(**info)
            total, raw = reward_fn(p, c, i)
            new_state, entry = tracker.step(state, p, c, i, total, raw)
            return total, new_state, entry

        # 只用 tensordict 0.6.2（Magnus 镜像）与 0.14（Vast）共有的参数：0.6.2 没有 device，默认当前设备
        self._feat = CudaGraphModule(feat, warmup=WARMUP)
        if self.compact_reward:
            def compact_track(prev, cur, info, state, active):
                p, c, i = SimpleNamespace(**prev), SimpleNamespace(**cur), StepInfo(**info)
                total, raw = reward_fn(p, c, i)
                new_state, entry = tracker.step(state, p, c, i, total, raw)
                new_state, entry = merge_active(state, new_state, entry, active)
                # Capture and warmup can return input aliases. Pending records
                # must not retain the static StepInfo input buffers. TensorDict
                # 0.6.2 clones graph outputs on replay.
                return total, new_state, (*entry[:2], *(t.clone() for t in entry[2:]))

            # A graph accepts a fixed pytree signature; the boundary still
            # computes the original full bullet-table distance on device.
            def boundary_track(prev, cur, info, state, active):
                total, state, entry = compact_track(prev, cur, info, state, active)
                return total, state, entry, feat(cur)

            self._reward_boundary = CudaGraphModule(boundary_track if self.prepare_features else compact_track,
                                                    warmup=WARMUP)
            self._reward_interior = CudaGraphModule(compact_track, warmup=WARMUP)
        else:
            self._reward_track = CudaGraphModule(reward_track, warmup=WARMUP)

    def matches(self, featurizer, reward_fn, tracker) -> bool:
        return self.featurizer is featurizer and self.reward_fn is reward_fn and self.tracker is tracker

    def featurize(self, obs: RawObs, timer=None) -> dict[str, Tensor]:
        if self._prepared is not None:
            boundary, features = self._prepared
            self._prepared = None
            if boundary is obs:
                return features
        if not self.graphs:
            return self.featurizer(obs, timer=timer)
        return self._feat(_pack(obs))

    def reward(self, prev: RawObs | TickObs, cur: RawObs | TickObs, info: StepInfo, timer=None, *, active: Tensor | None = None) -> Tensor:
        """本步奖励；顺带把这一步并入逐局统计。"""
        if not self.graphs:
            with maybe_phase(timer, "reward_terms"):
                total, raw = self.reward_fn(prev, cur, info)
            with maybe_phase(timer, "episode_tracker"):
                if active is None:
                    self.tracker.update(prev, cur, info, total, raw)
                else:
                    self.tracker.push(track_active(self.tracker, prev, cur, info, total, raw, active))
            return total
        old = self.tracker.state()
        if self.compact_reward:
            graph = self._reward_boundary if isinstance(cur, RawObs) else self._reward_interior
            p, c = _reward_observations(prev, cur)
            mask = active if active is not None else torch.ones_like(info.done, dtype=torch.bool)
            if self.prepare_features and isinstance(cur, RawObs):
                with maybe_phase(timer, "boundary_reward_features"):
                    total, state, entry, features = graph(p, _pack(cur), _pack(info), old, mask)
                self._prepared = (cur, features)
            else:
                total, state, entry = graph(p, c, _pack(info), old, mask)
        else:
            total, state, entry = self._reward_track(_pack(prev), _pack(cur), _pack(info), old)
            if active is not None:
                state, entry = merge_active(old, state, entry, active)
                entry = tuple(t.clone() for t in entry)
        self.tracker.load_state(state)
        self.tracker.push(entry)
        return total
