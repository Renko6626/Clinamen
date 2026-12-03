"""包 stg_rl.VecEnv：pinned 缓冲 → 设备张量（RawObs / StepInfo），外加意图、镜像、上一帧按键（spec §3.1）。

镜像：镜像局里 RawObs 的所有 x 类量取反，模型输出的动作先按动作表置换再发给 env——模型始终活在一个自洽的镜像世界里。
意图目标在 intent 里存未镜像坐标；RawObs.target_xy 是镜像后的。
"""
from __future__ import annotations

import contextlib
import os
from dataclasses import dataclass

import numpy as np
import stg_rl
import torch
from stgagent import consts as C
from torch import Tensor

from . import actions
from .perf import maybe_record
from .registry import INTENTS

_STG_RL_MIN = (0, 4, 0)   # 敌人行带 vx/vy（0.2.0）、lasers 表有内容且 t_active 定稿（0.3.x → 0.4.0）
if tuple(int(x) for x in stg_rl.build_info()["version"].split(".")[:3]) < _STG_RL_MIN:
    raise ImportError(f"stg_rl >= 0.4.0 required (敌人速度 + 激光表), got {stg_rl.build_info()['version']}")

FX_SCALE = 1.0 / 65536.0
ENEMY_FLAG_BOSS = 0x01
ENEMY_FLAG_COLLIDABLE = 0x10
BULLET_FLAG_COLLIDABLE = 0x01


@dataclass
class RawObs:
    player_xy: Tensor
    player_hit_r: Tensor
    player_speed: Tensor
    player_focus: Tensor
    bullets: Tensor
    bullets_mask: Tensor
    enemies: Tensor
    enemies_mask: Tensor
    target_xy: Tensor
    prev_action: Tensor | None = None  # 上一步**实际执行**的动作 id（智能体坐标系、镜像前），新局首步为 0（不动）；v2 特征化用
    dir_held: Tensor | None = None     # 当前方向已经执行了多少帧（新局 = 很大）；v4 特征化用
    slow_held: Tensor | None = None    # 当前低速位（按着 / 松着）已经执行了多少帧（新局 = 很大）；v5 特征化用
    lasers: Tensor | None = None       # [n, LASERS_CAP, LASER_COLS]，列见 LASER_COLS；v7 特征化用
    lasers_mask: Tensor | None = None  # 活激光（预警 / 生效 / 收缩三态都算，收缩态由特征化器自己挑掉）
    laser_start_len: Tensor | None = None  # [n, LASERS_CAP]；v8用，设定棒长，与lasers严格同行
    target_valid: Tensor | None = None  # [n] 布尔；启用五维 cond 时由意图给出


@dataclass
class TickObs:
    """Interior world tick: only fields needed by built-in rewards and episode statistics."""
    player_xy: Tensor
    player_hit_r: Tensor
    target_xy: Tensor
    near_edge: Tensor


@dataclass
class StepInfo:
    done: Tensor
    events: Tensor
    ep_frames: Tensor
    refreshed: Tensor
    buttons: Tensor
    prev_buttons: Tensor
    dir_hold: Tensor | None = None      # 本步做决策时，上一个方向已经保持了多少步（变向那步读它 = 上段的长度）
    overridden: Tensor | None = None    # 本步运动层是否替策略做了主（执行的方向 != 想按的方向）；没开运动层为全 False
    start_index: Tensor | None = None   # 本步所属那一局的起点下标（done≠0 时是**刚结束**那局的，env 在 reset 前取）
    intent_mode: Tensor | None = None   # 混合意图的模式（0 跟点 / 1 锚点 / 2 自由），无混合时 None
    request_buttons: Tensor | None = None       # 奖励专用：本步原始请求，按本局镜像转换到按钮坐标系
    prev_request_buttons: Tensor | None = None  # 奖励专用：上一步请求按钮，首局为0
    request_dir_hold: Tensor | None = None      # 奖励专用：改变请求前，上段请求方向持续的帧数
    window_action: Tensor | None = None         # window policy action id, all phases
    window_phase: Tensor | None = None          # physical tick within a decision
    executed_action: Tensor | None = None       # actual physical action id, before mirroring
    repeated_tap_start: Tensor | None = None    # second adjacent same-direction tap starts
    shift_hold: Tensor | None = None           # 本次执行切换前，低速位持续的世界帧数
    request_shift_hold: Tensor | None = None   # 本次请求切换前，低速位持续的世界帧数


# 激光行（stg_rl 0.3.0 起 Tier 0 的 lasers 表，引擎按「离自机最近」排好、至多 LASERS_CAP 条）解码后的列。
# 全是世界坐标下的原始量（部署侧 DLL 照同一口径填）：原点 x / y、方向角（弧度，y 朝下、0 = 向右）、射线上
# [start, end] 一段（px）、判定半宽 half_h（= width / 2）、生长速度 speed（px/帧）、角速度 omega（弧度/帧）、
# 原点本帧位移 vx / vy、t_active（预警态还有几帧开始判定；生效 / 收缩态恒 0）、state（0 预警 · 1 生效 · 2 收缩）。
LASER_COLS = ("x", "y", "angle", "start", "end", "half_h", "speed", "omega", "vx", "vy", "t_active", "state")
LASER_WIDTHS = (8, 16, 32, stg_rl.LASERS_CAP)
_TWO_PI_OVER_BAM = 2.0 * 3.141592653589793 / 65536.0


def laser_width(lmax: int) -> int:
    """激光表本步要解码的列数：盖住 lmax 的最小档（同 `enemy_width`）。"""
    return next(w for w in LASER_WIDTHS if w >= lmax)


def _off(table: str, field: str) -> int:
    return stg_rl.OFFSETS[table][field][0]


def _i32(rows: Tensor, off: int, words: int = 1) -> Tensor:
    """rows[..., off:off+4] 小端 int32。先压平再 view：规避 size-1 维度步长不整除 4 的问题。"""
    part = rows[..., off:off + 4 * words]
    flat = part.contiguous().reshape(-1)
    if flat.storage_offset() % 4 != 0:
        # size-1 / 空张量在 PyTorch 眼里“连续”，`.contiguous()` 是 no-op，会留下不整除 4 的存储偏移
        # （如 bullets `radius` 偏移 22），`view(int32)` 仍会报错；clone 成偏移 0 的紧凑副本。
        flat = flat.clone()
    shape = part.shape[:-1] if words == 1 else (*part.shape[:-1], words)
    return flat.view(torch.int32).reshape(shape)


def _word_fields(rows: Tensor, table: str, fields: tuple[str, ...]) -> Tensor:
    """Read adjacent native words with a single realignment of the byte rows."""
    offsets = [_off(table, field) for field in fields]
    if all(off == offsets[0] + 4 * i for i, off in enumerate(offsets)):
        return _i32(rows, offsets[0], len(fields))
    return torch.stack([_i32(rows, off) for off in offsets], dim=-1)


def _fx(rows: Tensor, off: int) -> Tensor:
    """rows[..., off:off+4] 小端 int32 定点 → float32 像素。"""
    return _i32(rows, off).to(torch.float32) * FX_SCALE


def _u16(rows: Tensor, off: int) -> Tensor:
    return rows[..., off].to(torch.int64) | (rows[..., off + 1].to(torch.int64) << 8)


def _u32(rows: Tensor, off: int) -> Tensor:
    v = rows[..., off].to(torch.int64)
    for k in (1, 2, 3):
        v = v | (rows[..., off + k].to(torch.int64) << (8 * k))
    return v


def usable_cpus() -> int:
    """本进程能用的 CPU 数（亲和性），`env.threads = 0` 取它。不用 `os.cpu_count()`：容器里它报的是
    宿主机总核数——Magnus Job 申请 32 核，cpu_count 却是 112，rayon 就会开 112 个线程挤 32 个 CPU。"""
    try:
        return max(1, len(os.sched_getaffinity(0)))
    except AttributeError:   # 非 Linux
        return os.cpu_count() or 1


DIR_HOLD_NEVER = 1 << 20   # dir_hold 的初值 / 新局值：开局第一次变向不算连击


ENEMY_WIDTHS = (16, 32, 64, 128, stg_rl.ENEMIES_CAP)


def enemy_width(emax: int) -> int:
    """敌人表本步要处理的列数：盖住 emax 的最小档。分档是为了让形状只在少数几种之间变。"""
    return next(w for w in ENEMY_WIDTHS if w >= emax)


_M32 = 0xFFFFFFFF
_RNG_C_ENV, _RNG_C_STEP, _RNG_C_STREAM = 0x9E3779B1, 0x85EBCA6B, 0xC2B2AE35


def _mix32(x: Tensor) -> Tensor:
    """lowbias32（Chris Wellons）：32 位整数的雪崩混合。int64 张量里算，每次乘完掩回 32 位 ——
    int64 乘法溢出是按 2^64 回绕的，低 32 位不受影响，所以与 C 的 uint32 运算逐位相同。"""
    x = x ^ (x >> 16)
    x = (x * 0x7FEB352D) & _M32
    x = x ^ (x >> 15)
    x = (x * 0x846CA68B) & _M32
    return x ^ (x >> 16)


def counter_draw(seed: int, env_ids: Tensor, step0: int, steps: int, stream: int, lo: int, hi: int) -> Tensor:
    """**基于计数器的随机数**：第 `t` 步、第 `e` 个 env、第 `stream` 路的抽样值只由 (seed, e, t, stream) 决定。
    返回 `[steps, n]`，取值 U{lo..hi}。

    为什么不用 `torch.Generator`：① 有状态的发生器，抽样值取决于**此前调过多少次**，于是「20 组评测串行跑」与
    「20 组并成一批跑」没法逐位一致；计数器式的与调用顺序无关，给定 env 编号就能复现。② 同一个公式用 C 写出来
    逐位相同（契约仓 `sa_motor.c`），DLL 侧的运动层因此可以和训练侧对拍。③ 一次算一整块（`[steps, n]`），
    每步只取一行视图，不再每步发射随机数核。取模偏差 < 3e-8，可忽略。
    """
    if hi <= lo:
        return torch.full((steps, env_ids.shape[0]), lo, dtype=torch.int64, device=env_ids.device)
    t = torch.arange(step0, step0 + steps, dtype=torch.int64, device=env_ids.device)
    x = (int(seed) & _M32) + env_ids[None, :] * _RNG_C_ENV + t[:, None] * _RNG_C_STEP + int(stream) * _RNG_C_STREAM
    return lo + _mix32(x & _M32) % (hi - lo + 1)


class MotorLayer:
    """手部运动层（实验 N）：把人手的限制写进环境 —— 策略只说「想按哪个方向」，实际按出去的由这里决定。

    两种**随机**约束（设计与理由见 docs/experiments.md「N1 / N2 手部运动层」）：

    - `hold = [lo, hi]`：每换一次方向，为新的一段抽一个最短长度 L ~ U{lo..hi}；这一段没执行满 L 帧不许再换。
      **L 对模型不可见**（它只看得到 `dir_held` = 已经执行了几帧）—— 想点一下，出来 2 帧还是 6 帧自己说了不算。
    - `delay = [lo, hi]`：想换方向时，抽一个延迟 d ~ U{lo..hi}，d 帧后才生效；期间改主意就按新意图重抽，
      改回当前方向则撤销。

    随机数是基于计数器的（见 `counter_draw`），不用 `torch.Generator`。

    确定性的「至少 N 帧」不行：那只是把时间轴量化成 N 帧一格，模型照样能在粗格子上精确操作。
    `slow = false`（N1 / N2）：只锁方向，低速键直通。这是个被实测用上的漏洞 —— 方向被锁住时，高速 4.5 / 低速 2 px
    来回切是模型手里唯一还能立即生效的调节手段，N1 / N2 的 shift 切换因此是 J 的 4 倍。
    `slow = true`（N3）：低速键走**同一套规则的另一路状态机**（各自的锁、待生效请求、随机抽样），与方向互不牵连 ——
    人按 shift 的手指和按方向的手指是两根。按住低速微调本来就是人的打法，这里禁的只是「切得太快、太精确」。
    作用在智能体坐标系的动作 id 上（镜像之前），只做相等与计数，天然左右对称。
    """

    BLOCK = 64     # 一次预抽多少步
    MAX_EVAL_DRAW_VALUES = 4_000_000  # int64 表至多约 32 MB
    STREAM_HOLD, STREAM_DELAY, STREAM_SLOW_HOLD, STREAM_SLOW_DELAY = 0, 1, 2, 3

    def __init__(self, cfg: dict, n: int, device: torch.device, seed: int, env_ids: Tensor | None = None, *, eval_pool: bool = False,
                 eval_replicas: int | None = None):
        m = cfg["motor"]
        self.n, self.device = int(n), device
        self.hold_lo, self.hold_hi = int(m["hold"][0]), int(m["hold"][1])
        self.delay_lo, self.delay_hi = int(m["delay"][0]), int(m["delay"][1])
        self.slow = bool(m.get("slow", False))
        self.seed = (int(seed) * 40503 + 7919) & _M32
        # env 编号进随机数的键。批量评测把多组并成一批时，每组各传自己的 0..k-1，结果就与逐组单跑逐位相同。
        self.env_ids = (torch.arange(self.n, device=device) if env_ids is None else env_ids.to(device)).to(torch.int64)
        self.eval_pool = eval_pool
        self.masked = cfg.get("control", {}).get("mode", "frame") != "frame"
        self._eval_table = None
        if eval_pool and eval_replicas is not None:
            frame_skip = int(cfg["env"]["frame_skip"])
            horizon = (int(cfg["env"]["max_frames"]) + frame_skip - 1) // frame_skip
            streams = [(self.STREAM_HOLD, self.hold_lo, self.hold_hi),
                       (self.STREAM_DELAY, self.delay_lo, self.delay_hi)]
            if self.slow:
                streams += [(self.STREAM_SLOW_HOLD, self.hold_lo, self.hold_hi),
                            (self.STREAM_SLOW_DELAY, self.delay_lo, self.delay_hi)]
            if eval_replicas * horizon * len(streams) <= self.MAX_EVAL_DRAW_VALUES:
                replicas = torch.arange(eval_replicas, device=self.device)
                self._eval_table = torch.stack([
                    counter_draw(self.seed, replicas, 0, horizon, stream, lo, hi)
                    for stream, lo, hi in streams
                ], dim=-1)
        self.reset_all()

    def reset_all(self) -> None:
        self.t = 0                       # 已走过的步数 = 随机数的计数器；reset_all 归零 ⇒ 同种子的评测可复现
        self._block0 = -1
        if self.eval_pool or self.masked:
            self.age = torch.zeros(self.n, dtype=torch.int64, device=self.device)
            self.active = torch.ones(self.n, dtype=torch.bool, device=self.device)
        # 每路通道一份 [need, pend, wait]：need = 本段最短长度（新局 0 = 第一下不受限）、pend = 待生效的取值（−1 = 无）
        zeros = lambda: torch.zeros(self.n, dtype=torch.int64, device=self.device)   # noqa: E731
        self.dir_state = [zeros(), zeros() - 1, zeros()]
        self.slow_state = [zeros(), zeros() - 1, zeros()]

    # 旧名字留着：测试与诊断脚本读的是方向那一路
    need = property(lambda self: self.dir_state[0])
    pend = property(lambda self: self.dir_state[1])
    wait = property(lambda self: self.dir_state[2])

    def reset(self, mask: Tensor) -> None:
        for st in (self.dir_state, self.slow_state):
            st[0] = torch.where(mask, torch.zeros_like(st[0]), st[0])
            st[1] = torch.where(mask, torch.full_like(st[1], -1), st[1])
            st[2] = torch.where(mask, torch.zeros_like(st[2]), st[2])

    def reset_eval_slots(self, slots: Tensor, replica_ids: Tensor, active: Tensor) -> None:
        self.env_ids[slots] = replica_ids
        self.age[slots] = 0
        self.active[slots] = active
        mask = torch.zeros(self.n, dtype=torch.bool, device=self.device)
        mask[slots] = True
        self.reset(mask)

    def _draws(self, active: Tensor | None = None) -> tuple[Tensor, ...]:
        """本步的 (hold, delay, slow_hold, slow_delay) 抽样。整块预抽，每步只取一行视图。
        四路各用各的 stream ⇒ 开不开低速那一路，方向这一路抽到的值都不变（N3 关掉 slow 就逐位退回 N2）。"""
        if self.eval_pool or self.masked:
            advance = self.active if active is None else self.active & active
            if self._eval_table is not None:
                # A completed row can sit at exactly horizon while others
                # consume the remaining ticks of their decision.
                age = self.age if active is None else self.age.clamp_max(self._eval_table.shape[0] - 1)
                draws = self._eval_table[age, self.env_ids].unbind(-1)
                self.age += advance
                return draws
            # 与旧分组评测的第一局逐位使用同一 (seed, replica, local step, stream)。
            key = (int(self.seed) & _M32) + self.env_ids * _RNG_C_ENV + self.age * _RNG_C_STEP

            def draw(stream, lo, hi):
                if hi <= lo:
                    return torch.full_like(self.age, lo)
                return lo + _mix32((key + stream * _RNG_C_STREAM) & _M32) % (hi - lo + 1)

            draws = [draw(self.STREAM_HOLD, self.hold_lo, self.hold_hi),
                     draw(self.STREAM_DELAY, self.delay_lo, self.delay_hi)]
            if self.slow:
                draws += [draw(self.STREAM_SLOW_HOLD, self.hold_lo, self.hold_hi),
                          draw(self.STREAM_SLOW_DELAY, self.delay_lo, self.delay_hi)]
            self.age += advance
            return tuple(draws)
        b0 = self.t - self.t % self.BLOCK
        if b0 != self._block0:
            d = lambda stream, lo, hi: counter_draw(self.seed, self.env_ids, b0, self.BLOCK, stream, lo, hi)  # noqa: E731
            self._tab = [d(self.STREAM_HOLD, self.hold_lo, self.hold_hi), d(self.STREAM_DELAY, self.delay_lo, self.delay_hi)]
            if self.slow:
                self._tab += [d(self.STREAM_SLOW_HOLD, self.hold_lo, self.hold_hi),
                              d(self.STREAM_SLOW_DELAY, self.delay_lo, self.delay_hi)]
            self._block0 = b0
        k = self.t - b0
        return tuple(t[k] for t in self._tab)

    @staticmethod
    def _channel(st: list, want: Tensor, cur: Tensor, held: Tensor, hold_draw: Tensor, delay_draw: Tensor) -> Tensor:
        """一路通道走一帧：想要 `want`、正在执行 `cur`（已执行 `held` 帧）。返回本帧实际执行的取值，就地更新 `st`。"""
        need, pend, wait = st
        diff = want != cur
        wait = torch.where(diff & (want != pend), delay_draw, wait)      # 新意图（或改了主意）→ 重抽延迟
        go = diff & (wait <= 0) & (held >= need)
        st[2] = torch.where(diff & ~go, (wait - 1).clamp_min(0), wait)
        st[0] = torch.where(go, hold_draw, need)
        st[1] = torch.where(diff & ~go, want, torch.full_like(pend, -1))  # 想回当前取值 = 撤销；放行了也清掉
        return torch.where(go, want, cur)

    def apply(self, want: Tensor, prev_exec: Tensor, held: Tensor, slow_held: Tensor | None = None,
              active: Tensor | None = None) -> Tensor:
        """`want` = 策略选的动作 id；`prev_exec` = 上一步实际执行的；`held` / `slow_held` = 当前方向 / 低速位已执行帧数。
        返回本步实际执行的动作 id。"""
        want = want.to(torch.int64)
        draws = self._draws(active)
        self.t += 1
        if active is not None:
            old_dir, old_slow = self.dir_state[:], self.slow_state[:]
        exec_dir = self._channel(self.dir_state, want // 2, prev_exec // 2, held, draws[0], draws[1])
        slow = want % 2
        if self.slow:
            if slow_held is None:
                raise ValueError("motor.slow = true 需要 slow_held")
            slow = self._channel(self.slow_state, slow, prev_exec % 2, slow_held, draws[2], draws[3])
        executed = exec_dir * 2 + slow
        if active is not None:
            self.dir_state = [torch.where(active, cur, old) for cur, old in zip(self.dir_state, old_dir)]
            self.slow_state = [torch.where(active, cur, old) for cur, old in zip(self.slow_state, old_slow)]
            executed = torch.where(active, executed, prev_exec)
        return executed


class IntentMotorLayer(MotorLayer):
    """长/短按窗口的方向执行器；Shift 保持旧运动闸及其随机流。

    tap_left 表示尚未执行的短按帧数（-1 为长按，0 为已完成）。
    延迟期间不消耗短按长度；相邻同向短按冲突时先执行一帧松手。
    """

    STREAM_INTENT_DELAY, STREAM_TAP_LENGTH = 4, 5

    def __init__(self, cfg: dict, *args, **kwargs):
        m = cfg["motor"]
        self.delay_threshold = round(float(m.get("intent_delay_p_one", .5)) * (1 << 32))
        p1, p2, p3 = m.get("tap_duration_probs", [.25, .5, .25])
        self.tap_threshold_1 = round(p1 * (1 << 32))
        self.tap_threshold_2 = (1 << 32) if p3 == 0 else round((p1 + p2) * (1 << 32))
        super().__init__(cfg, *args, **kwargs)

    def reset_all(self) -> None:
        super().reset_all()
        self.target = torch.zeros(self.n, dtype=torch.int64, device=self.device)
        self.remaining_delay = torch.zeros_like(self.target)
        self.tap_left = torch.full_like(self.target, -1)
        self.last_tap_direction = torch.zeros_like(self.target)
        self.repeat_pending = torch.zeros_like(self.target, dtype=torch.bool)
        self.repeated_tap_start = torch.zeros_like(self.repeat_pending)

    def reset(self, mask: Tensor) -> None:
        super().reset(mask)
        self.target = torch.where(mask, 0, self.target)
        self.remaining_delay = torch.where(mask, 0, self.remaining_delay)
        self.tap_left = torch.where(mask, -1, self.tap_left)
        self.last_tap_direction = torch.where(mask, 0, self.last_tap_direction)
        self.repeat_pending = self.repeat_pending & ~mask

    def _intent_draws(self) -> tuple[Tensor, Tensor]:
        key = self.seed + self.env_ids * _RNG_C_ENV + self.age * _RNG_C_STEP
        delay = (_mix32((key + self.STREAM_INTENT_DELAY * _RNG_C_STREAM) & _M32) <
                 self.delay_threshold).to(torch.int64)
        length_draw = _mix32((key + self.STREAM_TAP_LENGTH * _RNG_C_STREAM) & _M32)
        # 在 2^32 个等概率整数上切分概率区间，默认三段恰好有 1/4、1/2、1/4。
        length = 1 + (length_draw >= self.tap_threshold_1).to(torch.int64) + (length_draw >= self.tap_threshold_2).to(torch.int64)
        return delay, length

    def apply(self, want: Tensor, prev_exec: Tensor, held: Tensor, slow_held: Tensor | None = None,
              active: Tensor | None = None, *, window_action: Tensor, window_phase: int) -> Tensor:
        want = want.to(torch.int64)
        active = self.active if active is None else self.active & active
        target, wait, tap_left = self.target, self.remaining_delay, self.tap_left
        repeat_pending = self.repeat_pending
        cur = prev_exec // 2
        # 完成短按即自动释放，不能因下一次换键延迟额外延长旧脉冲。
        released = tap_left == 0
        direction = torch.where(released, 0, cur)
        if window_phase == 0:
            delay, length = self._intent_draws()
            tap = window_action >= actions.NUM_ACTIONS
            target = torch.where(tap, window_action - (actions.NUM_ACTIONS - 2), window_action) // 2
            repeat_pending = tap & (target == self.last_tap_direction)
            self.last_tap_direction = torch.where(active, torch.where(tap, target, 0), self.last_tap_direction)
            wait = torch.where(target != direction, delay, 0)
            # 旧短按在窗口边界刚结束，若同向再次按下，须留出松手帧。
            gap = released & (cur != 0) & (target == cur)
            wait = torch.where(gap, 1, wait)
            tap_left = torch.where(tap, length, -1)
        # 未生效的换向沿用旧方向；生效后才开始计算实际短按长度。
        waiting = wait > 0
        direction = torch.where(waiting, direction, target)
        direction = torch.where(tap_left == 0, 0, direction)
        self.repeated_tap_start = active & repeat_pending & ~waiting & (cur == 0) & (direction != 0)
        self.repeat_pending = torch.where(active, repeat_pending & ~self.repeated_tap_start, self.repeat_pending)
        tap_left = torch.where(~waiting & (tap_left > 0), tap_left - 1, tap_left)
        self.target = torch.where(active, target, self.target)
        self.remaining_delay = torch.where(active, (wait - 1).clamp_min(0), self.remaining_delay)
        self.tap_left = torch.where(active, tap_left, self.tap_left)

        draws = self._draws(active)
        self.t += 1
        slow = want % 2
        if self.slow:
            if slow_held is None:
                raise ValueError("motor.slow = true 需要 slow_held")
            old_slow = self.slow_state[:]
            slow = self._channel(self.slow_state, slow, prev_exec % 2, slow_held, draws[2], draws[3])
            self.slow_state = [torch.where(active, new, old) for new, old in zip(self.slow_state, old_slow)]
        return torch.where(active, direction * 2 + slow, prev_exec)


class MultiVecEnv:
    """把 G 个小 `VecEnv`（各 k 个 env、各自一个起点）并成一个大的给 `EnvWrapper` 用 —— **批量评测**的底座。

    为什么不是一个 640-env 的 VecEnv：引擎的起点是按权重**随机**抽的，没法把第 i 个 env 钉在第 j 张卡上；
    而评测要的正是「每张卡每个难度恰好 k 局」。所以保留 G 个独立的小 VecEnv（种子、env 数都与逐组单跑时相同，
    于是每一局的弹幕与逐组单跑逐位相同），只把它们的输出缓冲拼起来，让解码 / 特征化 / 策略前向 / 统计在 G×k 的
    大批量上各做**一次**。逐组单跑时 GPU 每步只推理 32 条、20 组串行，几乎全在空转（一次评测 6–7 分钟，
    占整条训练墙钟的两成）。
    """

    def __init__(self, cfg: dict, groups: list[tuple[dict, "stg_rl.Start"]], k: int, seed: int, threads: int):
        e = cfg["env"]
        self.k, self.g = int(k), len(groups)
        self.cap = int(e["bullets_cap"])
        self.bufs = [stg_rl.alloc_buffers(self.k, self.cap, backend="torch", pin=False) for _ in groups]
        self.envs = [
            stg_rl.VecEnv(self.k, max(1, min(int(threads), self.k)), images, [start], frame_skip=int(e["frame_skip"]),
                          max_frames=int(e["max_frames"]), warmup_max=int(e["warmup_max"]), bullets_cap=self.cap,
                          seed=int(seed), buffers=buf, force_enemy_invulnerable=e.get("force_enemy_invulnerable"))
            for (images, start), buf in zip(groups, self.bufs)
        ]
        self.buf: dict[str, Tensor] = {}

    @property
    def supports_compact_ticks(self) -> bool:
        return all(hasattr(env, "step_masked_summary") for env in self.envs)

    def _gather(self, *, compact: bool = False) -> None:
        bs = self.bufs
        keys = ("done", "events", "ep_frames", "player", "bullets_total", "bullets_dropped")
        if not compact:
            keys += ("enemies", "enemies_count", "lasers", "lasers_count")
        out = {key: torch.cat([b[key] for b in bs]) for key in keys}
        if not compact:
            counts = [int(b["bullets_offsets"][self.k]) for b in bs]
            out["bullets"] = torch.cat([b["bullets"][:m] for b, m in zip(bs, counts)])
            base, offs = 0, []
            for b, m in zip(bs, counts):
                offs.append(b["bullets_offsets"][:self.k] + base)
                base += m
            offs.append(torch.tensor([base], dtype=bs[0]["bullets_offsets"].dtype))
            out["bullets_offsets"] = torch.cat(offs)
        # start_index：各组自己的都是 0，这里改记「第几组」，逐局统计按它归组
        out["start_index"] = torch.arange(self.g, dtype=bs[0]["start_index"].dtype).repeat_interleave(self.k)
        self.buf.clear()
        self.buf.update(out)

    def reset(self) -> None:
        for env in self.envs:
            env.reset()
        self._gather()

    def step(self, buttons: Tensor) -> None:
        for i, env in enumerate(self.envs):
            env.step(buttons[i * self.k:(i + 1) * self.k].contiguous())
        self._gather()

    def step_masked(self, buttons: Tensor, active: Tensor) -> None:
        for i, env in enumerate(self.envs):
            rows = slice(i * self.k, (i + 1) * self.k)
            env.step_masked(buttons[rows].contiguous(), active[rows].contiguous())
        self._gather()

    def step_masked_summary(self, buttons: Tensor, active: Tensor, near_edge: Tensor, *, fused_norm: bool) -> None:
        for i, env in enumerate(self.envs):
            rows = slice(i * self.k, (i + 1) * self.k)
            env.step_masked_summary(buttons[rows].contiguous(), active[rows].contiguous(), near_edge[rows],
                                    fused_norm=fused_norm)
        self._gather(compact=True)

    def set_start_weights(self, w: list[float]) -> None:
        raise RuntimeError("批量评测的每组只有一个起点，没有权重可调")


class StackedIntent:
    """G 个同种子、各 k 个 env 的意图生成器并排放。逐组单跑时每组各有一个这样的实例；并成一批后仍然各用各的，
    随机数的消耗与逐组单跑逐步相同，于是目标点序列逐位相同。"""

    def __init__(self, make, g: int, k: int):
        self.parts = [make() for _ in range(g)]
        self.k = int(k)

    def _cat(self, name: str) -> Tensor:
        return torch.cat([getattr(p, name) for p in self.parts])

    @property
    def target(self) -> Tensor:
        return self._cat("target")

    def __getattr__(self, name: str):
        if name == "target_valid":
            return self._cat(name)
        # mode / track / track_world 只有部分意图有：有就转发，没有就照常 AttributeError（envwrap 用 hasattr / getattr 探测）
        parts = self.__dict__.get("parts")
        if not parts or not hasattr(parts[0], name):
            raise AttributeError(name)
        if name == "mode":
            return self._cat("mode")
        if name in ("track", "track_world", "track_bullets"):
            def call(*args, **kwargs):
                for i, p in enumerate(parts):
                    rows = slice(i * self.k, (i + 1) * self.k)
                    getattr(p, name)(*(a[rows] for a in args), **{k: v[rows] for k, v in kwargs.items()})
            return call
        raise AttributeError(name)

    def reset_all(self) -> None:
        for p in self.parts:
            p.reset_all()

    def reset(self, mask: Tensor) -> None:
        for i, p in enumerate(self.parts):
            p.reset(mask[i * self.k:(i + 1) * self.k])

    def advance(self, frames: int, active: Tensor) -> Tensor:
        return torch.cat([p.advance(frames, active[i * self.k:(i + 1) * self.k]) for i, p in enumerate(self.parts)])


def _phase(timer, name: str):
    return timer.phase(name) if timer is not None else contextlib.nullcontext()


_SMALL_KEYS = ("done", "events", "ep_frames", "start_index", "player")


@dataclass
class _PackedEntityRows:
    rows: Tensor
    slots: Tensor  # Flat index in the original [N, native_cap] table.

    def scatter(self, values: Tensor, n: int, cap: int) -> Tensor:
        dense = values.new_zeros((n * cap, *values.shape[1:]))
        dense.index_copy_(0, self.slots, values)
        return dense.view(n, cap, *values.shape[1:])


class _SmallObsSlab:
    """Disjoint, aligned native views into one byte allocation for H2D."""
    def __init__(self, buffers: dict[str, Tensor], n: int, *, pin: bool):
        fields = {k: buffers[k] for k in _SMALL_KEYS}
        fields["near_edge"] = torch.empty(n, dtype=torch.float32)
        self.layout = {}
        end = 0
        for key, field in fields.items():
            align = field.element_size()
            start = (end + align - 1) // align * align
            end = start + field.numel() * align
            self.layout[key] = (start, end, field.dtype, field.shape)
        self.slab = torch.zeros(end, dtype=torch.uint8, pin_memory=pin)
        views = self.views(self.slab, compact=True)
        buffers.update({k: views[k] for k in _SMALL_KEYS})
        self.near_edge = views["near_edge"]
        self.full_end = self.layout["player"][1]

    def views(self, slab: Tensor, *, compact: bool) -> dict[str, Tensor]:
        return {k: slab[start:end].view(dtype).view(shape)
                for k, (start, end, dtype, shape) in self.layout.items()
                if compact or k != "near_edge"}


class EnvWrapper:
    def __init__(self, cfg: dict, images: dict, starts: list, device: torch.device, seed: int,
                 num_envs: int | None = None, mirror: bool | None = None,
                 groups: list[tuple[dict, "stg_rl.Start"]] | None = None,
                 start_intent_mixes: list[dict[str, float]] | None = None,
                 native_groups: bool = False, eval_pool: bool = False, eval_replicas: int | None = None,
                 compact_bullets: bool = True):
        """`groups` 非空 = 批量评测：每个 (images, start) 一组、每组 `num_envs` 个 env，并成一批（默认 MultiVecEnv，native_groups=True 时使用单个固定起点 VecEnv）。
        此时 `images` / `starts` 不用；意图与运动层的随机数按组各自为政，与逐组单跑逐位相同。"""
        e = cfg["env"]
        k = int(num_envs if num_envs is not None else e["num_envs"])
        self.eval_pool = eval_pool
        self.eval_replicas = eval_replicas
        if eval_replicas is not None and eval_replicas < 1:
            raise ValueError("eval_replicas must be positive")
        if eval_pool and (groups or cfg["intent"]["name"] != "follow_player_v1"
                          or int(e["warmup_max"]) != 0
                          or bool(e["mirror"] if mirror is None else mirror)
                          or any(float(v) != 0 for v in e["hit_extra"])):
            raise ValueError("eval_pool requires follow_player_v1, warmup=0, no mirror or hit_extra, and no groups")
        self.n = k * len(groups) if groups else k
        self.cap = int(e["bullets_cap"])
        self.frame_skip = int(e["frame_skip"])
        self.device = device
        self._compact_bullets = (compact_bullets and getattr(stg_rl, "COMPACT_BULLET_STRIDE", None) == 24
                                 and not (groups and not native_groups))
        self._small_slab: _SmallObsSlab | None = None
        self._near_edge: Tensor | None = None
        self.card_mix_enabled = bool(cfg["intent"].get("card_mix_enabled", False))
        self.use_target_valid = cfg.get("featurize", {}).get("target_valid", False)
        if self.card_mix_enabled:
            if groups or cfg["intent"]["name"] != "mixed_v1":
                raise ValueError("card_mix_enabled 只用于 mixed_v1 训练环境")
            if start_intent_mixes is None or len(start_intent_mixes) != len(starts):
                raise ValueError("card_mix_enabled 需要每个训练起点的 start_intent_mixes")
            if not hasattr(stg_rl.VecEnv, "current_start_indices"):
                raise RuntimeError("card_mix_enabled requires stg_rl current_start_indices() API (>= 0.4.1)")
        threads = max(1, min(int(e["threads"]) or usable_cpus(), k))
        make_intent = lambda: INTENTS.get(cfg["intent"]["name"])(cfg, k, device, seed)   # noqa: E731
        if groups and not native_groups:
            self.env = MultiVecEnv(cfg, groups, k, seed,
                                   threads=threads if cfg.get("eval", {}).get("env_threads", 0) else min(threads, 8))
            self.buf = self.env.buf
            self.intent = StackedIntent(make_intent, len(groups), k)
        else:
            # The old engine remains usable for comparison and diagnostics.
            # Replay/inspection callers can explicitly keep the full byte layout.
            bullet_layout = {"compact_bullets": True} if self._compact_bullets else {}
            self.buf = stg_rl.alloc_buffers(self.n, self.cap, backend="torch", pin=device.type == "cuda",
                                            **bullet_layout)
            if device.type == "cuda":
                self._small_slab = _SmallObsSlab(self.buf, self.n, pin=True)
                self._near_edge = self._small_slab.near_edge
            fixed = {}
            if groups:
                images = {name: image for group_images, _ in groups for name, image in group_images.items()}
                starts = [start for _, start in groups]
                threads = max(1, min(int(e["threads"]) or usable_cpus(), self.n))
                fixed["fixed_start_indices"] = [i for i in range(len(groups)) for _ in range(k)]
            self.env = stg_rl.VecEnv(
                self.n, threads, images, starts, frame_skip=self.frame_skip, max_frames=int(e["max_frames"]),
                warmup_max=int(e["warmup_max"]), bullets_cap=self.cap, seed=int(seed), buffers=self.buf,
                force_enemy_invulnerable=e.get("force_enemy_invulnerable"), **fixed, **bullet_layout,
            )
            if groups and cfg["intent"]["name"] == "follow_player_v1":
                self.intent = INTENTS.get("follow_player_v1")(cfg, self.n, device, seed)
            else:
                self.intent = StackedIntent(make_intent, len(groups), k) if groups else make_intent()
        if self.card_mix_enabled:
            self.intent.set_start_mixes(start_intent_mixes)
        self._group_k = k if groups else None
        self.mirror_enabled = bool(e["mirror"] if mirror is None else mirror)
        self._mirror_gen = torch.Generator(device=device)
        self._mirror_gen.manual_seed((int(seed) * 2654435761 + 97) % (2**63))
        self.mirrored = torch.zeros(self.n, dtype=torch.bool, device=device)
        self._mirror_sign = torch.ones(self.n, dtype=torch.float32, device=device)
        self._mirror_block = 64
        self._mirror_pos = self._mirror_block
        self._mirror_buf: Tensor | None = None
        self.prev_buttons = torch.zeros(self.n, dtype=torch.int64, device=device)
        self.prev_action = torch.zeros(self.n, dtype=torch.int64, device=device)
        self._requested_buttons = actions.buttons_table(device)
        self._buttons = self._requested_buttons
        if not e.get("shooting_enabled", True):
            self._buttons = self._buttons & ~C.BTN_SHOT
        self._mirror = actions.mirror_table(device)
        self._arange_n = torch.arange(self.n, device=device)
        self._arange_e = torch.arange(stg_rl.ENEMIES_CAP, device=device)
        self._arange_l = torch.arange(stg_rl.LASERS_CAP, device=device)
        self.dir_hold = torch.full((self.n,), DIR_HOLD_NEVER, dtype=torch.int64, device=device)
        self.slow_held = torch.full((self.n,), DIR_HOLD_NEVER, dtype=torch.int64, device=device)
        self.request_reward = cfg["reward"].get("action_source", "executed") == "request"
        self.track_quick_shift = "quick_shift" in cfg["reward"]["terms"]
        if self.request_reward:
            self.prev_request_buttons = torch.zeros_like(self.prev_buttons)
            self.request_dir_hold = torch.full_like(self.dir_hold, DIR_HOLD_NEVER)
            if self.track_quick_shift:
                self.request_shift_hold = torch.full_like(self.dir_hold, DIR_HOLD_NEVER)
        env_ids = torch.arange(self.n, device=device) % self._group_k if self._group_k else None
        self.intent_motor_mode = cfg.get("control", {}).get("mode") in actions.INTENT_MODES
        motor_cls = IntentMotorLayer if self.intent_motor_mode else MotorLayer
        self.motor = motor_cls(cfg, self.n, device, seed, env_ids=env_ids,
                                eval_pool=eval_pool, eval_replicas=eval_replicas) if cfg["motor"]["enabled"] else None
        # 判定点随机增大（实验 S）：每局每 env 一个 m ~ U[lo, hi] px，对模型不可见；引擎按放大的判定真判死。
        # 只在 CPU 上抽、只在有 env 结束的那步重抽并下发，不碰 GPU 同步。
        lo, hi = (float(v) for v in e["hit_extra"])
        self.hit_extra: Tensor | None = None
        if hi > 0:
            if groups:
                raise ValueError("env.hit_extra 只用于训练；批量评测请经 evaluate.eval_cfg 关掉它")
            self._hit_lo, self._hit_hi = lo, hi
            self._hit_gen = torch.Generator().manual_seed((int(seed) * 1000003 + 71) % (2**63))
            self.hit_extra = torch.zeros(self.n)

        self._entity_staging: dict[str, Tensor] = {}
        self._entity_env_indices = np.arange(self.n, dtype=np.int64)
        self._entity_row_indices = np.empty(0, dtype=np.int64)
        self._masked_input_cpu = self._masked_input_dev = None
        if device.type == "cuda":
            # Contiguous native uint32 buttons followed by one byte per active slot.
            self._masked_input_cpu = torch.empty(5 * self.n, dtype=torch.uint8, pin_memory=True)
            self._masked_input_dev = torch.empty(5 * self.n, dtype=torch.uint8, device=device)
            self._masked_buttons_dev = self._masked_input_dev[:4 * self.n].view(torch.int32)
            self._masked_active_dev = self._masked_input_dev[4 * self.n:].view(torch.bool)
            self._masked_buttons_cpu = self._masked_input_cpu[:4 * self.n].view(torch.uint32)
            self._masked_active_cpu = self._masked_input_cpu[4 * self.n:].view(torch.bool)
        self._step_graphs = (device.type == "cuda") and bool(cfg.get("ppo", {}).get("rollout_cudagraphs", True))
        self._window_batch = None
        self._batched_windows = 0
        self._window_mode = cfg.get("control", {}).get("mode", "frame")
        self._pre_graph = None
        self._post_tick_graph = None
        self._post_state_graph = None

    def _next_mirror_flips(self) -> Tensor:
        if not self.mirror_enabled:
            return self.mirrored
        if self._mirror_pos >= self._mirror_block or self._mirror_buf is None:
            self._mirror_buf = torch.rand(self._mirror_block, self.n, generator=self._mirror_gen, device=self.device) < 0.5
            self._mirror_pos = 0
        k = self._mirror_pos
        self._mirror_pos = k + 1
        return self._mirror_buf[k]

    @property
    def supports_compact_ticks(self) -> bool:
        """Only known player-only intents can consume summary ticks."""
        from .intent import LowerHalfUniform, MixedIntent
        from .intent_follow import FollowPlayer, FixedPoint
        from .intent_gentle import FollowNear, FollowSlow, FollowGentle

        # A subclass can change step/decode semantics; opt in by overriding this property.
        if type(self) is not EnvWrapper:
            return False
        supported = (LowerHalfUniform, MixedIntent, FollowPlayer, FixedPoint, FollowNear, FollowSlow, FollowGentle)
        parts = self.intent.parts if type(self.intent) is StackedIntent else (self.intent,)
        if not all(type(part) in supported and not hasattr(part, "track_bullets")
                   and not hasattr(part, "track_world") for part in parts):
            return False
        if isinstance(self.env, MultiVecEnv):
            return self.env.supports_compact_ticks
        return hasattr(self.env, "step_masked_summary")

    def _dev(self, t: Tensor) -> Tensor:
        # CUDA：从 pinned 缓冲异步拷贝。安全性来自下一次 step 之前 `buttons.to("cpu")` 的阻塞同步——
        # 在那之前 env 不会再写缓冲。CPU：必须 clone，否则 RawObs 与下一步被覆写的缓冲共享内存。
        return t.to(self.device, non_blocking=True) if self.device.type == "cuda" else t.clone()

    def _copy_sparse_entity_rows(self, key: str, width: int, counts: np.ndarray,
                                 m: int) -> tuple[_PackedEntityRows, int, int]:
        """One pinned transfer containing native slot indices and only their live bytes."""
        table = self.buf[key]
        n, cap, stride = table.shape
        if not m:
            return _PackedEntityRows(torch.empty((0, stride), dtype=table.dtype, device=self.device),
                                     torch.empty(0, dtype=torch.int64, device=self.device)), 0, 0
        size = m * (8 + stride)
        host = self._entity_staging.get(key)
        if host is None or host.numel() < size:
            capacity = max(m, n * width // 4)
            host = torch.empty(capacity * (8 + stride), dtype=torch.uint8, pin_memory=self.device.type == "cuda")
            self._entity_staging[key] = host
        if self._entity_row_indices.size < m:
            self._entity_row_indices = np.arange(max(m, n * width // 4), dtype=np.int64)
        slots = host[:8*m].view(torch.int64)
        # Row j belongs to an env whose compact prefix starts at offsets[env].
        # Its native slot is j + env*cap - offsets[env]. No [N,width] scan.
        offsets = np.cumsum(counts, dtype=np.int64) - counts
        np.add(self._entity_row_indices[:m], np.repeat(self._entity_env_indices * cap - offsets, counts),
               out=slots.numpy())
        torch.index_select(table.view(-1, stride), 0, slots, out=host[8*m:size].view(m, stride))
        slab = self._dev(host[:size])
        return _PackedEntityRows(slab[8*m:].view(m, stride), slab[:8*m].view(torch.int64)), size, 1

    def _copy_entity_rows(self, key: str, width: int) -> tuple[Tensor | _PackedEntityRows, int, int]:
        """Sparse CUDA transport for low-occupancy native tables; otherwise direct copy."""
        table = self.buf[key]
        n = table.shape[0]
        if self.device.type == "cuda" and table.is_pinned():
            counts = self.buf[f"{key}_count"].numpy()
            m = int(counts.sum(dtype=np.int64))
            # Sparse indexing pays off when considerably fewer than the
            # bucket's rows are live. Dense tables avoid a host repack entirely.
            if m * 4 <= n * width:
                return self._copy_sparse_entity_rows(key, width, counts, m)
            src = table
        else:
            src = table[:, :width] if self.device.type == "cpu" else table
        return self._dev(src), src.numel() * src.element_size(), 1

    def _step_inputs(self, buttons: Tensor, active: Tensor | None) -> tuple[Tensor, Tensor | None]:
        if active is None or self._masked_input_cpu is None:
            return buttons.to("cpu"), None if active is None else active.to("cpu").contiguous()
        self._masked_buttons_dev.copy_(buttons)
        self._masked_active_dev.copy_(active)
        # One blocking transfer also fences previous pinned observation uploads.
        self._masked_input_cpu.copy_(self._masked_input_dev)
        return self._masked_buttons_cpu, self._masked_active_cpu

    def _draw_mirror(self, mask: Tensor) -> None:
        if not self.mirror_enabled:
            return
        flips = self._next_mirror_flips()
        self.mirrored = torch.where(mask, flips, self.mirrored)
        self._mirror_sign = torch.where(self.mirrored, -1.0, 1.0)

    def set_start_weights(self, w: list[float]) -> None:
        """课程学习：改起点采样权重（下一次 reset 生效，即各 env 下一局才换分布）。"""
        self.env.set_start_weights(list(w))

    def _draw_hit(self, mask: Tensor) -> None:
        if self.hit_extra is None or not bool(mask.any()):
            return
        u = torch.rand(self.n, generator=self._hit_gen)
        self.hit_extra = torch.where(mask, self._hit_lo + (self._hit_hi - self._hit_lo) * u, self.hit_extra)
        self.env.set_hit_radius_extra(self.hit_extra)

    def reset(self) -> RawObs:
        if self.eval_pool:
            raise RuntimeError("eval_pool must be initialized using reset_eval_slots")
        if self.device.type == "cuda":
            torch.cuda.current_stream(self.device).synchronize()
        self.env.reset()
        self._draw_hit(torch.ones(self.n, dtype=torch.bool))
        if self.card_mix_enabled:
            self._sync_intent_starts()
        self.intent.reset_all()
        self._draw_mirror(torch.ones(self.n, dtype=torch.bool, device=self.device))
        self.prev_buttons = torch.zeros(self.n, dtype=torch.int64, device=self.device)
        self.prev_action = torch.zeros(self.n, dtype=torch.int64, device=self.device)
        self.dir_hold = torch.full((self.n,), DIR_HOLD_NEVER, dtype=torch.int64, device=self.device)
        self.slow_held = torch.full((self.n,), DIR_HOLD_NEVER, dtype=torch.int64, device=self.device)
        if self.request_reward:
            self.prev_request_buttons = torch.zeros_like(self.prev_buttons)
            self.request_dir_hold = torch.full_like(self.dir_hold, DIR_HOLD_NEVER)
            if self.track_quick_shift:
                self.request_shift_hold = torch.full_like(self.dir_hold, DIR_HOLD_NEVER)
        if self.motor is not None:
            self.motor.reset_all()
        return self._decode()

    def reset_eval_slots(self, slots: list[int], start_indices: list[int], replica_ids: list[int]) -> RawObs:
        """换入新任务（或停驻槽），原样保留未换槽上一帧观测。"""
        if not self.eval_pool:
            raise RuntimeError("reset_eval_slots requires eval_pool=True")
        if self.eval_replicas is not None and any(r >= self.eval_replicas for r in replica_ids):
            raise ValueError("replica_id outside eval_replicas")
        # 上一次 step 的 pinned H2D 可能尚未结束，此处将直接覆写原生缓冲。
        if self.device.type == "cuda":
            torch.cuda.current_stream(self.device).synchronize()
        self.env.reset_eval_slots(slots, start_indices, replica_ids)
        ids = torch.as_tensor(slots, dtype=torch.int64, device=self.device)
        mask = torch.zeros(self.n, dtype=torch.bool, device=self.device)
        mask[ids] = True
        self.prev_buttons = torch.where(mask, 0, self.prev_buttons)
        self.prev_action = torch.where(mask, 0, self.prev_action)
        self.dir_hold = torch.where(mask, DIR_HOLD_NEVER, self.dir_hold)
        self.slow_held = torch.where(mask, DIR_HOLD_NEVER, self.slow_held)
        if self.request_reward:
            self.prev_request_buttons = torch.where(mask, 0, self.prev_request_buttons)
            self.request_dir_hold = torch.where(mask, DIR_HOLD_NEVER, self.request_dir_hold)
            if self.track_quick_shift:
                self.request_shift_hold = torch.where(mask, DIR_HOLD_NEVER, self.request_shift_hold)
        if self.motor is not None:
            replicas = torch.as_tensor(replica_ids, dtype=torch.int64, device=self.device)
            active = torch.as_tensor(start_indices, device=self.device) >= 0
            self.motor.reset_eval_slots(ids, replicas, active)
        self.intent.reset(mask)
        # 原生仅重写所选槽，CSR 压实后的未选槽各行仍逐字节一致。
        # follow_player 无历史依赖；解码的敌人、激光列宽固定，按新计数截断再补零。
        return self._decode()

    def _sync_intent_starts(self) -> None:
        # 当前/下一局的起点独立读取；step 缓冲 start_index 仍归属于刚结束的一局。
        indices = torch.as_tensor(self.env.current_start_indices(), dtype=torch.int64, device=self.device)
        self.intent.use_start_indices(indices)

    @property
    def supports_batched_hold6(self) -> bool:
        from .intent import MixedIntent
        return (type(self) is EnvWrapper and self._window_mode == "hold6" and self.frame_skip == 1
                and self._group_k is None and not self.eval_pool and not self.card_mix_enabled
                and type(self.intent) is MixedIntent and type(self.motor) is MotorLayer
                and self.motor.slow and self.request_reward and self.supports_compact_ticks
                and (self.device.type == "cpu" or self._step_graphs))

    def batched_hold6(self, action, timer=None):
        from .window_batch import Hold6Batch
        if self._window_batch is None:
            self._window_batch = Hold6Batch(self)
        result = self._window_batch.run(action, timer)
        self._batched_windows += 1
        return result

    def _can_use_pre_graph(self, active: Tensor | None) -> bool:
        return (self._step_graphs and active is not None and self.motor is not None
                and type(self.motor) is MotorLayer and not self.eval_pool
                and self.request_reward and self.motor.slow)

    def _can_use_post_graph(self, active: Tensor | None) -> bool:
        from .intent import MixedIntent
        return (self._step_graphs and active is not None and type(self.intent) is MixedIntent
                and not self.card_mix_enabled and self.motor is not None
                and type(self.motor) is MotorLayer and self.request_reward)

    def _get_pre_graph(self):
        if self._pre_graph is not None:
            return self._pre_graph
        from .rollout_graph import FastCudaGraph

        mirror_tbl = self._mirror
        buttons_tbl = self._buttons
        request_tbl = self._requested_buttons
        motor = self.motor
        seed = int(motor.seed) & _M32
        env_ids = motor.env_ids
        motor_active = motor.active
        hold_lo, hold_span = motor.hold_lo, motor.hold_hi - motor.hold_lo + 1
        delay_lo, delay_span = motor.delay_lo, motor.delay_hi - motor.delay_lo + 1
        frame_skip = self.frame_skip
        track_qs = self.track_quick_shift

        def _draw(key: Tensor, stream: int, lo: int, span: int) -> Tensor:
            if span <= 1:
                return torch.full_like(key, lo)
            return lo + _mix32((key + stream * _RNG_C_STREAM) & _M32) % span

        def _fn(want, active, mirrored, prev_action, dir_hold, slow_held,
                prev_req_btn, req_dir_hold, req_shift_hold,
                d_need, d_pend, d_wait, s_need, s_pend, s_wait, age):
            want64 = want.to(torch.int64)
            req_ids = torch.where(mirrored, mirror_tbl[want64], want64)
            req_btn = request_tbl[req_ids]
            prev_req_snap = prev_req_btn.clone()
            req_hold = (req_dir_hold + 1).clamp_max(DIR_HOLD_NEVER)
            req_chg = actions.direction_changed(prev_req_btn, req_btn)
            new_req_dir_hold = torch.where(active, torch.where(req_chg, torch.zeros_like(req_hold), req_hold), req_dir_hold)
            if track_qs:
                req_sh_out = torch.where(active, req_shift_hold, DIR_HOLD_NEVER)
                req_sh_chg = ((prev_req_btn ^ req_btn) & C.BTN_SLOW) != 0
                new_req_sh = torch.where(
                    active,
                    torch.where(req_sh_chg, frame_skip, (req_shift_hold + frame_skip).clamp_max(DIR_HOLD_NEVER)),
                    req_shift_hold,
                )
            else:
                req_sh_out = req_shift_hold
                new_req_sh = req_shift_hold

            advance = motor_active & active
            key = seed + env_ids * _RNG_C_ENV + age * _RNG_C_STEP
            h_draw = _draw(key, MotorLayer.STREAM_HOLD, hold_lo, hold_span)
            d_draw = _draw(key, MotorLayer.STREAM_DELAY, delay_lo, delay_span)
            sh_draw = _draw(key, MotorLayer.STREAM_SLOW_HOLD, hold_lo, hold_span)
            sd_draw = _draw(key, MotorLayer.STREAM_SLOW_DELAY, delay_lo, delay_span)
            new_age = age + advance

            d_st = [d_need, d_pend, d_wait]
            s_st = [s_need, s_pend, s_wait]
            exec_dir = MotorLayer._channel(d_st, want64 // 2, prev_action // 2, dir_hold + 1, h_draw, d_draw)
            exec_slow = MotorLayer._channel(s_st, want64 % 2, prev_action % 2, slow_held, sh_draw, sd_draw)
            executed = torch.where(active, exec_dir * 2 + exec_slow, prev_action)
            new_dn = torch.where(active, d_st[0], d_need)
            new_dp = torch.where(active, d_st[1], d_pend)
            new_dw = torch.where(active, d_st[2], d_wait)
            new_sn = torch.where(active, s_st[0], s_need)
            new_sp = torch.where(active, s_st[1], s_pend)
            new_sw = torch.where(active, s_st[2], s_wait)

            action_out = executed.to(want.dtype)
            overridden = action_out != want
            slow_chg = (action_out % 2) != (prev_action % 2)
            new_slow_held = torch.where(
                active,
                torch.where(slow_chg, torch.ones_like(slow_held), (slow_held + 1).clamp_max(DIR_HOLD_NEVER)),
                slow_held,
            )
            ids = torch.where(mirrored, mirror_tbl[action_out], action_out)
            buttons = buttons_tbl[ids]
            return (action_out, overridden, buttons, req_btn, prev_req_snap, req_hold, req_sh_out,
                    new_req_dir_hold, new_req_sh, new_slow_held,
                    new_dn, new_dp, new_dw, new_sn, new_sp, new_sw, new_age)

        self._pre_graph = FastCudaGraph(_fn, warmup=3, clone_outputs=tuple(range(7)))
        return self._pre_graph

    def _get_post_graph(self, *, with_tick: bool):
        cached = self._post_tick_graph if with_tick else self._post_state_graph
        if cached is not None:
            return cached
        from .rollout_graph import FastCudaGraph
        from .intent import MixedIntent

        frame_skip = self.frame_skip
        mirror_enabled = self.mirror_enabled
        track_qs = self.track_quick_shift
        never_val = MixedIntent.NEVER
        px_off = _off("player", "x")
        py_off = _off("player", "y")
        hr_off = _off("player", "hit_radius")

        def _fn(raw_done, raw_events, raw_ep_frames, raw_start_index, raw_player,
                active, buttons, req_buttons, req_hold, action_ids,
                m_flips, i_mode, i_xy1, i_cd1, i_xy2, i_cd2,
                prev_buttons, dir_hold, slow_held, prev_action,
                prev_req_buttons, req_dir_hold, req_shift_hold, mirrored,
                intent_mode, intent_target, intent_cd,
                d_need, d_pend, d_wait, s_need, s_pend, s_wait):
            done = torch.where(active, raw_done.to(torch.int64), 0)
            events = raw_events.to(torch.int64)
            ep_frames = raw_ep_frames.to(torch.int64)
            start_index = raw_start_index.to(torch.int64)
            ended = done != 0

            prev_btn_snap = prev_buttons.clone()
            dir_chg = actions.direction_changed(prev_buttons, buttons)
            hold_now = dir_hold + 1
            dh_mid = torch.where(active, torch.where(dir_chg, torch.zeros_like(hold_now), hold_now), dir_hold)
            mode_snap = intent_mode.clone()

            # MixedIntent.reset(ended)
            new_mode = torch.where(ended, i_mode, intent_mode)
            cd1 = torch.where(new_mode == 0, i_cd1, never_val)
            t1 = torch.where(ended[:, None], i_xy1, intent_target)
            c1 = torch.where(ended, cd1, intent_cd)

            # _draw_mirror(ended)
            if mirror_enabled:
                new_mirrored = torch.where(ended, m_flips, mirrored)
                new_sign = torch.where(new_mirrored, -1.0, 1.0)
            else:
                new_mirrored = mirrored
                new_sign = torch.ones_like(m_flips, dtype=torch.float32)

            # MixedIntent.advance(frame_skip, active & ~ended)
            adv_mask = active & ~ended
            c2 = c1 - frame_skip * adv_mask.to(torch.int64)
            refreshed = adv_mask & (c2 <= 0)
            cd2 = torch.where(new_mode == 0, i_cd2, never_val)
            new_target = torch.where(refreshed[:, None], i_xy2, t1)
            new_cd = torch.where(refreshed, cd2, c2)

            # Post-step state updates & motor reset
            new_prev_req = torch.where(active, torch.where(ended, torch.zeros_like(req_buttons), req_buttons), prev_req_buttons)
            new_req_dh = torch.where(ended, DIR_HOLD_NEVER, req_dir_hold)
            new_req_sh = torch.where(ended, DIR_HOLD_NEVER, req_shift_hold) if track_qs else req_shift_hold
            new_prev_btn = torch.where(active, torch.where(ended, torch.zeros_like(buttons), buttons), prev_buttons)
            new_dh = torch.where(ended, DIR_HOLD_NEVER, dh_mid)
            new_sh = torch.where(ended, DIR_HOLD_NEVER, slow_held)
            new_prev_act = torch.where(active, torch.where(ended, torch.zeros_like(action_ids), action_ids.to(torch.int64)), prev_action)
            zero_i = torch.zeros_like(d_need)
            neg1_i = torch.full_like(d_pend, -1)
            new_dn = torch.where(ended, zero_i, d_need)
            new_dp = torch.where(ended, neg1_i, d_pend)
            new_dw = torch.where(ended, zero_i, d_wait)
            new_sn = torch.where(ended, zero_i, s_need)
            new_sp = torch.where(ended, neg1_i, s_pend)
            new_sw = torch.where(ended, zero_i, s_wait)

            if with_tick:
                px, py = _fx(raw_player, px_off), _fx(raw_player, py_off)
                hit_r = _fx(raw_player, hr_off)
                player_raw = torch.stack([px, py], dim=-1)
                new_target = torch.where((new_mode == 2)[:, None], player_raw, new_target)
                target_out = torch.stack([new_target[:, 0] * new_sign, new_target[:, 1]], dim=-1)
                player_out = torch.stack([px * new_sign, py], dim=-1)
                return (done, events, ep_frames, start_index, refreshed, prev_btn_snap, hold_now, mode_snap,
                        player_out, hit_r, target_out,
                        new_prev_req, new_req_dh, new_req_sh, new_prev_btn, new_dh, new_sh, new_prev_act,
                        new_mirrored, new_sign, new_mode, new_target, new_cd,
                        new_dn, new_dp, new_dw, new_sn, new_sp, new_sw)
            return (done, events, ep_frames, start_index, refreshed, prev_btn_snap, hold_now, mode_snap,
                    new_prev_req, new_req_dh, new_req_sh, new_prev_btn, new_dh, new_sh, new_prev_act,
                    new_mirrored, new_sign, new_mode, new_target, new_cd,
                    new_dn, new_dp, new_dw, new_sn, new_sp, new_sw)

        graph = FastCudaGraph(_fn, warmup=3, clone_outputs=tuple(range(11 if with_tick else 8)))
        if with_tick:
            self._post_tick_graph = graph
        else:
            self._post_state_graph = graph
        return graph

    def step(self, action_ids: Tensor, timer=None, *, active: Tensor | None = None,
             compact: bool = False, window_action: Tensor | None = None,
             window_phase: int | None = None) -> tuple[RawObs | TickObs, StepInfo]:
        if compact and (active is None or not self.supports_compact_ticks):
            raise ValueError("compact ticks require a mask, native summary support and a player-only built-in intent")
        if compact and self._near_edge is None:
            self._near_edge = torch.empty(self.n, dtype=torch.float32, pin_memory=self.device.type == "cuda")
        # 运动层：物理执行、RawObs和操作统计按实际动作；request模式的动作奖励单独读下面的请求快照。
        # dir_hold 在变向那步清零、之后每步 +1，所以「当前方向已执行帧数」= dir_hold + 1。
        want = action_ids
        # Inactive rows retain the fresh reset observation and all motor state.
        def keep(new, old):
            return new if active is None else torch.where(active, new, old)

        request_buttons = prev_request_buttons = request_hold = None
        request_shift_hold = shift_hold = None
        repeated_tap_start = None
        if self._can_use_pre_graph(active):
            rsh_in = self.request_shift_hold if self.track_quick_shift else self.request_dir_hold
            (action_ids, overridden, buttons, request_buttons, prev_request_buttons, request_hold, rsh_out,
             new_req_dh, new_req_sh, new_slow_held,
             new_dn, new_dp, new_dw, new_sn, new_sp, new_sw, new_age) = self._get_pre_graph()(
                want, active, self.mirrored, self.prev_action, self.dir_hold, self.slow_held,
                self.prev_request_buttons, self.request_dir_hold, rsh_in,
                self.motor.dir_state[0], self.motor.dir_state[1], self.motor.dir_state[2],
                self.motor.slow_state[0], self.motor.slow_state[1], self.motor.slow_state[2],
                self.motor.age,
            )
            request_shift_hold = rsh_out if self.track_quick_shift else None
            dsts = [self.request_dir_hold, self.slow_held,
                    self.motor.dir_state[0], self.motor.dir_state[1], self.motor.dir_state[2],
                    self.motor.slow_state[0], self.motor.slow_state[1], self.motor.slow_state[2],
                    self.motor.age]
            srcs = [new_req_dh, new_slow_held, new_dn, new_dp, new_dw, new_sn, new_sp, new_sw, new_age]
            if self.track_quick_shift:
                dsts.append(self.request_shift_hold)
                srcs.append(new_req_sh)
            torch._foreach_copy_(dsts, srcs)
            self.motor.t += 1
        else:
            if self.request_reward:
                request_ids = torch.where(self.mirrored, self._mirror[want], want)
                request_buttons = self._requested_buttons[request_ids]
                prev_request_buttons = self.prev_request_buttons
                request_hold = (self.request_dir_hold + 1).clamp_max(DIR_HOLD_NEVER)
                request_changed = actions.direction_changed(prev_request_buttons, request_buttons)
                self.request_dir_hold = keep(torch.where(request_changed, torch.zeros_like(request_hold), request_hold),
                                             self.request_dir_hold)
                if self.track_quick_shift:
                    request_shift_hold = keep(self.request_shift_hold, DIR_HOLD_NEVER)
                    request_shift_changed = ((prev_request_buttons ^ request_buttons) & C.BTN_SLOW) != 0
                    self.request_shift_hold = keep(torch.where(request_shift_changed, self.frame_skip,
                        (self.request_shift_hold + self.frame_skip).clamp_max(DIR_HOLD_NEVER)), self.request_shift_hold)
            if isinstance(self.motor, IntentMotorLayer):
                if window_action is None or window_phase is None:
                    raise ValueError("intent motor requires the original window action and phase")
                action_ids = self.motor.apply(want, self.prev_action, self.dir_hold + 1, self.slow_held, active,
                                              window_action=window_action, window_phase=window_phase).to(want.dtype)
                repeated_tap_start = self.motor.repeated_tap_start
            elif self.motor is not None:
                action_ids = self.motor.apply(want, self.prev_action, self.dir_hold + 1, self.slow_held, active).to(want.dtype)
            elif self.intent_motor_mode:
                repeated_tap_start = torch.zeros_like(want, dtype=torch.bool)
            overridden = action_ids != want          # 方向或低速位，任一路被运动层否决都算
            # 低速位已执行帧数：换了 → 1，否则 +1（与 dir_held = dir_hold + 1 同口径）；不管开没开运动层都记
            slow_chg = (action_ids % 2) != (self.prev_action % 2)
            if self.track_quick_shift and not self.request_reward:
                shift_hold = self.slow_held if self.frame_skip == 1 else \
                    (self.slow_held * self.frame_skip).clamp_max(DIR_HOLD_NEVER)
                shift_hold = keep(shift_hold, DIR_HOLD_NEVER)
            self.slow_held = keep(torch.where(slow_chg, torch.ones_like(self.slow_held),
                                         (self.slow_held + 1).clamp_max(DIR_HOLD_NEVER)), self.slow_held)
            ids = torch.where(self.mirrored, self._mirror[action_ids], action_ids)
            buttons = self._buttons[ids]
        with _phase(timer, "env_step"):
            with _phase(timer, "env_step_d2h"):
                cpu_buttons, cpu_active = self._step_inputs(buttons, active)
            with _phase(timer, "env_step_summary" if compact else "env_step_full"):
                if compact:
                    # Match the two-element norm's accumulation order on the observation device.
                    self.env.step_masked_summary(cpu_buttons, cpu_active, self._near_edge,
                                                 fused_norm=self.device.type == "cpu")
                elif active is None:
                    self.env.step(cpu_buttons)
                else:
                    self.env.step_masked(cpu_buttons, cpu_active)
        with _phase(timer, "h2d"):
            # 子阶段计时（2026-09-24）：「h2d」名不副实，拷贝之外还有解码、敌人速度匹配与意图状态，分开量
            with _phase(timer, "h2d_copy"):
                raw = self._copy_summary(timer) if compact else self._copy_in(timer)
            if self._can_use_post_graph(active):
                with _phase(timer, "h2d_state"):
                    m_flips = self._next_mirror_flips()
                    i_mode = self.intent._sample_modes()
                    i_xy1, i_cd1 = self.intent._sample()
                    i_xy2, i_cd2 = self.intent._sample()
                    rsh_in = self.request_shift_hold if self.track_quick_shift else self.request_dir_hold
                    post_out = self._get_post_graph(with_tick=compact)(
                        raw["done"], raw["events"], raw["ep_frames"], raw["start_index"], raw["player"],
                        active, buttons, request_buttons, request_hold, action_ids,
                        m_flips, i_mode, i_xy1, i_cd1, i_xy2, i_cd2,
                        self.prev_buttons, self.dir_hold, self.slow_held, self.prev_action,
                        self.prev_request_buttons, self.request_dir_hold, rsh_in, self.mirrored,
                        self.intent.mode, self.intent.target, self.intent.countdown,
                        self.motor.dir_state[0], self.motor.dir_state[1], self.motor.dir_state[2],
                        self.motor.slow_state[0], self.motor.slow_state[1], self.motor.slow_state[2],
                    )
                    if compact:
                        (done, events, ep_frames, start_index, refreshed, prev_btn_snap, hold_now, mode_snap,
                         player_out, hit_r, target_out,
                         new_prev_req, new_req_dh, new_req_sh, new_prev_btn, new_dh, new_sh, new_prev_act,
                         new_mirrored, new_sign, new_mode, new_target, new_cd,
                         new_dn, new_dp, new_dw, new_sn, new_sp, new_sw) = post_out
                    else:
                        (done, events, ep_frames, start_index, refreshed, prev_btn_snap, hold_now, mode_snap,
                         new_prev_req, new_req_dh, new_req_sh, new_prev_btn, new_dh, new_sh, new_prev_act,
                         new_mirrored, new_sign, new_mode, new_target, new_cd,
                         new_dn, new_dp, new_dw, new_sn, new_sp, new_sw) = post_out
                    dsts = [self.prev_request_buttons, self.request_dir_hold, self.prev_buttons,
                            self.dir_hold, self.slow_held, self.prev_action, self.mirrored, self._mirror_sign,
                            self.intent.mode, self.intent.target, self.intent.countdown,
                            self.motor.dir_state[0], self.motor.dir_state[1], self.motor.dir_state[2],
                            self.motor.slow_state[0], self.motor.slow_state[1], self.motor.slow_state[2]]
                    srcs = [new_prev_req, new_req_dh, new_prev_btn,
                            new_dh, new_sh, new_prev_act, new_mirrored, new_sign,
                            new_mode, new_target, new_cd,
                            new_dn, new_dp, new_dw, new_sn, new_sp, new_sw]
                    if self.track_quick_shift:
                        dsts.append(self.request_shift_hold)
                        srcs.append(new_req_sh)
                    torch._foreach_copy_(dsts, srcs)
                    if self.hit_extra is not None:
                        self._draw_hit(self.buf["done"][:self.n] != 0)
                    info = StepInfo(done=done, events=events, ep_frames=ep_frames, refreshed=refreshed,
                                    buttons=buttons, prev_buttons=prev_btn_snap,
                                    dir_hold=hold_now, overridden=overridden,
                                    start_index=start_index, intent_mode=mode_snap,
                                    request_buttons=request_buttons, prev_request_buttons=prev_request_buttons,
                                    request_dir_hold=request_hold, executed_action=action_ids,
                                    repeated_tap_start=repeated_tap_start, shift_hold=shift_hold,
                                    request_shift_hold=request_shift_hold)
                obs = TickObs(player_out, hit_r, target_out, raw["near_edge"]) if compact else self._decode(raw, timer, active=active)
                return obs, info
            with _phase(timer, "h2d_state"):
                done = raw["done"].to(torch.int64)
                if active is not None:
                    done = torch.where(active, done, 0)
                events = raw["events"].to(torch.int64)
                ep_frames = raw["ep_frames"].to(torch.int64)
                ended = done != 0
                # **先拍下模式再 reset**：reset 会给结束的 env 抽新一局的模式，晚读就把刚结束那局
                # 标成了下一局的档，三档统计等于随机切一刀（2026-09-19 实验 I 踩过）。
                # start_index 没这个问题——它是 env 在自动 reset 之前写进缓冲的。
                # 方向保持步数：本步决策相对上一步换没换方向；换了就读出上一段保持了多久，然后清零。
                # reward 的 quick_change 与 episodes 的连击统计都吃这一份，避免两处各算一遍算岔。
                dir_chg = actions.direction_changed(self.prev_buttons, buttons)
                hold_now = self.dir_hold + 1
                self.dir_hold = keep(torch.where(dir_chg, torch.zeros_like(hold_now), hold_now), self.dir_hold)
                mode = getattr(self.intent, "mode", None)
                mode = mode.clone() if mode is not None else None
                if self.card_mix_enabled and bool(self.buf["done"].any()):
                    self._sync_intent_starts()
                self.intent.reset(ended)
                self._draw_mirror(ended)
                if self.hit_extra is not None:   # 读 CPU 缓冲的 done，不触发 GPU 同步
                    self._draw_hit(self.buf["done"][:self.n] != 0)
                refreshed = self.intent.advance(self.frame_skip, ~ended if active is None else active & ~ended)
                info = StepInfo(done=done, events=events, ep_frames=ep_frames, refreshed=refreshed,
                                buttons=buttons, prev_buttons=self.prev_buttons,
                                dir_hold=hold_now, overridden=overridden,
                                start_index=raw["start_index"].to(torch.int64),
                                intent_mode=mode, request_buttons=request_buttons,
                                prev_request_buttons=prev_request_buttons, request_dir_hold=request_hold,
                                executed_action=action_ids if active is not None else None,
                                repeated_tap_start=repeated_tap_start, shift_hold=shift_hold,
                                request_shift_hold=request_shift_hold)
                if self.request_reward:
                    # StepInfo保留旧局快照；这里只替换状态，不能原地清空终止帧的数据。
                    self.prev_request_buttons = keep(torch.where(ended, torch.zeros_like(request_buttons), request_buttons),
                                                     self.prev_request_buttons)
                    self.request_dir_hold = torch.where(ended, torch.full_like(request_hold, DIR_HOLD_NEVER),
                                                        self.request_dir_hold)
                    if self.track_quick_shift:
                        self.request_shift_hold = torch.where(ended, DIR_HOLD_NEVER, self.request_shift_hold)
                self.prev_buttons = keep(torch.where(ended, torch.zeros_like(buttons), buttons), self.prev_buttons)
                self.dir_hold = torch.where(ended, torch.full_like(self.dir_hold, DIR_HOLD_NEVER), self.dir_hold)
                self.slow_held = torch.where(ended, torch.full_like(self.slow_held, DIR_HOLD_NEVER), self.slow_held)
                # 智能体坐标系的动作 id：镜像只在新局重抽，而新局这里清零，所以不会与镜像标志错位
                self.prev_action = keep(torch.where(ended, torch.zeros_like(action_ids), action_ids.to(torch.int64)),
                                        self.prev_action)
                if self.motor is not None:
                    self.motor.reset(ended)
            obs = self._decode_tick(raw, timer) if compact else self._decode(raw, timer, active=active)
        return obs, info

    def _copy_small(self, *, compact: bool) -> dict[str, Tensor]:
        if self._small_slab is not None:
            grouped = self._small_slab
            host = grouped.slab if compact else grouped.slab[:grouped.full_end]
            return grouped.views(self._dev(host), compact=compact)
        raw = {k: self._dev(self.buf[k]) for k in _SMALL_KEYS}
        if compact:
            raw["near_edge"] = self._dev(self._near_edge)
        return raw

    def _record_copy(self, timer, raw: dict[str, Tensor], *, compact: bool,
                     entity_transfers: dict[str, tuple[int, int]] | None = None,
                     small_already_copied: bool = False) -> None:
        if timer is None:
            return
        entity_transfers = entity_transfers or {}
        nbytes, copies = 0, 0
        for key, value in raw.items():
            if small_already_copied and key in _SMALL_KEYS:
                continue
            size, count = (entity_transfers[key] if key in entity_transfers else
                           (value.numel() * value.element_size(), 1))
            nbytes += size
            copies += count
        if self._small_slab is not None and not small_already_copied:
            keys = (*_SMALL_KEYS, "near_edge") if compact else _SMALL_KEYS
            copies -= len(keys) - 1
            end = self._small_slab.slab.numel() if compact else self._small_slab.full_end
            nbytes += end - sum(raw[k].numel() * raw[k].element_size() for k in keys)
        maybe_record(timer, "h2d_bytes", nbytes)
        maybe_record(timer, "h2d_copies", copies)

    def _copy_summary(self, timer=None) -> dict[str, Tensor]:
        b = self.buf
        if timer is not None:
            # Summary counts are current, unlike heavy table offsets/counts.
            # enemy width is therefore timed/sampled only at full observations.
            dropped = b["bullets_dropped"]
            counts = b["bullets_total"] - dropped
            maybe_record(timer, "bullet_rows", int(counts.sum()))
            maybe_record(timer, "bullets_env_max", int(counts.max()))
            maybe_record(timer, "bullets_dropped", int(dropped.sum()))
            maybe_record(timer, "bullets_drop_envs", int((dropped > 0).sum()))
        raw = self._copy_small(compact=True)
        self._record_copy(timer, raw, compact=True)
        return raw

    def _decode_tick(self, raw: dict[str, Tensor], timer=None) -> TickObs:
        with _phase(timer, "h2d_finish"):
            player = raw["player"]
            px, py = _fx(player, _off("player", "x")), _fx(player, _off("player", "y"))
            hit_r = _fx(player, _off("player", "hit_radius"))
            if hasattr(self.intent, "track"):
                self.intent.track(torch.stack([px, py], dim=-1))
            target = self.intent.target.clone()
            sign = torch.where(self.mirrored, -1.0, 1.0)
            target[:, 0] *= sign
            px = px * sign
        return TickObs(torch.stack([px, py], dim=-1), hit_r, target, raw["near_edge"])

    def _copy_in(self, timer=None, *, raw_small=None) -> dict[str, Tensor]:
        """本步要用的缓冲一次性搬上设备。计数全取自 CPU 缓冲，不触发 GPU 同步。"""
        b, n = self.buf, self.n
        m = int(b["bullets_offsets"][n])  # CPU 缓冲，读它不触发 GPU 同步
        emax = int(b["enemies_count"].max())
        if timer is not None:
            per_env = b["bullets_offsets"][1:] - b["bullets_offsets"][:-1]
            maybe_record(timer, "bullet_rows", m)
            maybe_record(timer, "bullets_env_max", int(per_env.max()))
            maybe_record(timer, "enemies_max", emax)
            if "bullets_dropped" in b:   # 本步超出 bullets_cap 被丢掉的弹（逐 env、逐步，不累计）
                dropped = b["bullets_dropped"]
                maybe_record(timer, "bullets_dropped", int(dropped.sum()))
                maybe_record(timer, "bullets_drop_envs", int((dropped > 0).sum()))
        lmax = int(b["lasers_count"].max())
        raw = self._copy_small(compact=False) if raw_small is None else dict(raw_small)
        entity_transfers = {}
        raw["enemies"], size, copies = self._copy_entity_rows("enemies", enemy_width(emax))
        entity_transfers["enemies"] = size, copies
        if lmax > 0:
            raw["lasers"], size, copies = self._copy_entity_rows("lasers", laser_width(lmax))
            entity_transfers["lasers"] = size, copies
        for key in entity_transfers:
            if not isinstance(raw[key], _PackedEntityRows):
                raw[f"{key}_count"] = self._dev(b[f"{key}_count"])
        raw["bullets"] = self._dev(b["bullets"][:m])
        raw["bullets_offsets"] = self._dev(b["bullets_offsets"])
        self._record_copy(timer, raw, compact=False, entity_transfers=entity_transfers,
                          small_already_copied=raw_small is not None)
        raw["m"], raw["emax"], raw["lmax"] = m, emax, lmax
        return raw

    def _decode_enemies(self, en: Tensor | _PackedEntityRows, ecount: Tensor | None, emax: int, timer=None,
                        sign: Tensor | None = None) -> tuple[Tensor, Tensor]:
        """Decode live slots, preserving noncollidable enemies and the fixed RawObs width."""
        with _phase(timer, "h2d_enemies"):
            cap = stg_rl.ENEMIES_CAP
            packed = en if isinstance(en, _PackedEntityRows) else None
            ew = enemy_width(emax)
            en = packed.rows if packed is not None else en[:, :ew]
            eflags = _u16(en, _off("enemies", "flags"))
            collidable = (eflags & ENEMY_FLAG_COLLIDABLE) != 0
            ex, ey = (_word_fields(en, "enemies", ("x", "y")).float() * FX_SCALE).unbind(-1)
            evx, evy = (_word_fields(en, "enemies", ("vx", "vy")).float() * FX_SCALE).unbind(-1)
            if sign is not None:
                scale = sign[packed.slots // cap] if packed is not None else sign[:, None]
                ex = ex * scale
                evx = evx * scale
            rows = torch.stack([
                ex, ey, _fx(en, _off("enemies", "hit_w")),
                ((eflags & ENEMY_FLAG_BOSS) != 0).to(torch.float32), evx, evy,
            ], dim=-1)
            if packed is not None:
                return packed.scatter(rows, self.n, cap), packed.scatter(collidable, self.n, cap)
            live = self._arange_e[None, :ew] < ecount[:, None]
            rows = rows * live.unsqueeze(-1)
            mask = live & collidable
            if ew == cap:
                return rows, mask
            return torch.nn.functional.pad(rows, (0, 0, 0, cap - ew)), torch.nn.functional.pad(mask, (0, cap - ew))

    def _decode_lasers(self, lz: Tensor | _PackedEntityRows | None, lcount: Tensor | None, lmax: int, timer=None) -> tuple[Tensor, Tensor, Tensor]:
        """激光字节表 → (未镜像的12列、掩码、设定棒长)。陈旧行清零；`lmax == 0` 直接跳过解码。"""
        with _phase(timer, "h2d_lasers"):
            if lmax == 0:
                return (torch.zeros(self.n, stg_rl.LASERS_CAP, len(LASER_COLS), device=self.device),
                        torch.zeros(self.n, stg_rl.LASERS_CAP, dtype=torch.bool, device=self.device),
                        torch.zeros(self.n, stg_rl.LASERS_CAP, device=self.device))
            lw = laser_width(lmax)
            cap = stg_rl.LASERS_CAP
            packed = lz if isinstance(lz, _PackedEntityRows) else None
            lz = packed.rows if packed is not None else lz[:, :lw]
            x, y = (_word_fields(lz, "lasers", ("x", "y")).float() * FX_SCALE).unbind(-1)
            fields = ("start", "end", "start_len", "speed", "half_h", "omega", "vx", "vy", "t_active")
            words = _word_fields(lz, "lasers", fields).float()
            words[..., :-1].mul_(FX_SCALE)
            start, end, start_len, speed, half_h, omega, vx, vy, t_active = words.unbind(-1)
            angle = _u16(lz, _off("lasers", "angle")).float() * _TWO_PI_OVER_BAM
            state = lz[..., _off("lasers", "state")].float()
            rows = torch.stack((x, y, angle, start, end, half_h, speed, omega, vx, vy, t_active, state), dim=-1)
            if packed is not None:
                mask = torch.zeros(self.n * cap, dtype=torch.bool, device=self.device)
                mask.index_fill_(0, packed.slots, True)
                return packed.scatter(rows, self.n, cap), mask.view(self.n, cap), packed.scatter(start_len, self.n, cap)
            live = self._arange_l[None, :lw] < lcount[:, None]
            rows = rows * live.unsqueeze(-1)
            start_len = start_len * live
            if lw == cap:
                return rows, live, start_len
            return (torch.nn.functional.pad(rows, (0, 0, 0, cap - lw)),
                    torch.nn.functional.pad(live, (0, cap - lw)), torch.nn.functional.pad(start_len, (0, cap - lw)))

    def _decode(self, raw: dict | None = None, timer=None, *, active: Tensor | None = None) -> RawObs:
        raw = self._copy_in() if raw is None else raw
        n, cap, dev = self.n, self.cap, self.device
        needs_raw_bullets = hasattr(self.intent, "track_bullets")
        needs_raw_enemies = hasattr(self.intent, "track_world")
        sign = torch.where(self.mirrored, -1.0, 1.0)
        with _phase(timer, "h2d_bullets"):
            player = raw["player"]
            px, py = _fx(player, _off("player", "x")), _fx(player, _off("player", "y"))
            hit_r = _fx(player, _off("player", "hit_radius"))
            speed = _fx(player, _off("player", "speed"))
            focus = player[:, _off("player", "focus")] != 0

            m = raw["m"]
            rows = raw["bullets"]
            offs = raw["bullets_offsets"].to(torch.int64)
            counts = offs[1:] - offs[:-1]
            env_idx = torch.repeat_interleave(self._arange_n, counts, output_size=m)
            base = self._arange_n * cap - offs[:-1]
            slot = torch.arange(m, device=dev) + base.index_select(0, env_idx)
            if self._compact_bullets:
                # Aligned x/y/vx/vy/radius Q16.16 followed by collidable 0/1.
                fields = rows.view(torch.int32)
                feats = fields[:, :5].to(torch.float32).mul_(FX_SCALE)
                collidable = fields[:, 5] != 0
                if sign is not None and not needs_raw_bullets and m > 0:
                    feats[:, :4:2] *= sign[env_idx, None]
            else:
                bx = _fx(rows, _off("bullets", "x"))
                by = _fx(rows, _off("bullets", "y"))
                bvx = _fx(rows, _off("bullets", "vx"))
                bvy = _fx(rows, _off("bullets", "vy"))
                br = _fx(rows, _off("bullets", "radius"))
                if sign is not None and not needs_raw_bullets and m > 0:
                    s_row = sign[env_idx]
                    bx = bx * s_row
                    bvx = bvx * s_row
                feats = torch.stack([bx, by, bvx, bvy, br], dim=-1)
                collidable = (rows[:, _off("bullets", "flags")] & BULLET_FLAG_COLLIDABLE) != 0
            bullets = torch.zeros(n, cap, 5, device=dev)
            bmask = torch.zeros(n, cap, dtype=torch.bool, device=dev)
            bullets.view(-1, 5).index_copy_(0, slot, feats)
            bmask.view(-1).index_copy_(0, slot, collidable)

        enemies, emask = self._decode_enemies(
            raw["enemies"], raw.get("enemies_count"), raw["emax"], timer,
            sign=None if needs_raw_enemies else sign,
        )
        lasers, lmask, start_len = self._decode_lasers(
            raw.get("lasers"), raw.get("lasers_count"), raw["lmax"], timer,
        )
        with _phase(timer, "h2d_finish"):
            if hasattr(self.intent, "track"):   # 自由躲弹诊断：目标点锁自机（未镜像坐标）
                self.intent.track(torch.stack([px, py], dim=-1))
            if needs_raw_bullets:   # 按弹幕压力切换指令的意图（未镜像坐标；只算有判定的弹）
                extra = {} if active is None else {"active": active}
                self.intent.track_bullets(torch.stack([px, py], dim=-1), bullets, bmask, **extra)
            if needs_raw_enemies:   # 跟随场上实体的意图（如 boss 正下方），同样用未镜像坐标
                self.intent.track_world(torch.stack([px, py], dim=-1), enemies[..., 0:2],
                                        enemies[..., 3] != 0, emask)
            target = self.intent.target.clone()
            if sign is not None:
                px = px * sign
                if needs_raw_bullets:
                    bullets[..., 0] *= sign[:, None]
                    bullets[..., 2] *= sign[:, None]
                if needs_raw_enemies:
                    enemies[..., 0] *= sign[:, None]
                    enemies[..., 4] *= sign[:, None]   # 敌人速度 x 分量随镜像取反
                if raw["lmax"] > 0:
                    lw = laser_width(raw["lmax"])
                    mirror_lasers_(lasers[:, :lw], self.mirrored[:, None] & lmask[:, :lw])
                target[:, 0] *= sign
            target_valid = None
            if self.use_target_valid:
                target_valid = getattr(self.intent, "target_valid", None)
                if target_valid is None:  # 普通跟点和固定锚点始终有指令。
                    target_valid = torch.ones_like(self.mirrored)
        return RawObs(
            player_xy=torch.stack([px, py], dim=-1), player_hit_r=hit_r, player_speed=speed, player_focus=focus,
            bullets=bullets, bullets_mask=bmask, enemies=enemies, enemies_mask=emask, target_xy=target,
            prev_action=self.prev_action.clone(), dir_held=(self.dir_hold + 1).clone(),
            slow_held=self.slow_held.clone(), lasers=lasers, lasers_mask=lmask, laser_start_len=start_len,
            target_valid=target_valid,
        )


def mirror_lasers_(lasers: Tensor, rows: Tensor) -> Tensor:
    """就地左右镜像 `rows`（[n, L] 布尔）选中的激光行：x、vx 取反，方向角 θ → π − θ（归到 [0, 2π)），角速度取反。
    start / end / half_h / speed / t_active / state 与方向无关，不动。调用方只选活行，空行保持全零。"""
    m = rows
    lasers[..., 0] = torch.where(m, -lasers[..., 0], lasers[..., 0])
    lasers[..., 8] = torch.where(m, -lasers[..., 8], lasers[..., 8])
    lasers[..., 7] = torch.where(m, -lasers[..., 7], lasers[..., 7])
    two_pi = 2.0 * 3.141592653589793
    flipped = torch.remainder(3.141592653589793 - lasers[..., 2], two_pi)
    lasers[..., 2] = torch.where(m, flipped, lasers[..., 2])
    return lasers
