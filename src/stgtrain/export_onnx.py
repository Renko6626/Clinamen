"""导出 checkpoint 成一张 ONNX 图：**特征化 + 网络一起**，图的输入是原始表（部署设计 §4）。

为什么特征化也进图：部署侧（th06nc / TH18 DLL）因此不必用 C 复刻 topk / 密度图 / 归一化 —— 逐位一致
由「两边是同一张图」保证，C 侧只剩下填数组。设计与决策记录见 renkolab
`docs/superpowers/specs/2026-09-18-th06nc-onnx-policy-design.md`（D2）。

图签名（batch 不出现在接口上，内部 unsqueeze 成 1）：

    bullets      f32[B, 5]   x, y, vx, vy, radius
    bullets_mask bool[B]
    enemies      f32[E, 6]   x, y, hit_w, boss, vx, vy
    enemies_mask bool[E]
    player       f32[5]      x, y, hit_radius, speed, focus
    target       f32[2]      锚点
    prev_action  i64[1]      上一步动作 id，0–17
    → logits     f32[18]

**图版本 2（2026-09-20）**：`enemies` 从四列加到六列，多出来的 `vx, vy` 是 `danger_topk_v3` 要的敌人速度。
训练侧由引擎 Tier 0 的 `vx`/`vy` 字段直接给出（`stg_rl` 0.2.0 起，本帧实际位移、瞬移不计入；此前
按 id 差分上一帧得到，见 2026-09-24 前的历史版本）；部署侧 C 端（契约仓 `sa_model_fill` +
`sa_model_track_t`）仍照旧按 id 差分上一帧填进来 —— **差分不在图里**，图是无状态的，两边算法不必逐位相同。
v2 的 checkpoint 也按六列签名导出（那两列进了图没人读），所以同一个 DLL 能换着装 F 与 J 的图；
版本 1 的旧图（四列）新 DLL 会在建会话时拒掉。

**图版本 3（2026-09-20）**：`danger_topk_v4`（实验 N，手部运动层）多一个输入

    dir_held     i64[1]      当前方向已经**实际执行**了多少帧（新局 = 很大；图里封顶 16 再归一化）

**图版本 4（2026-09-21）**：`danger_topk_v5`（实验 N3 / M，低速键也过运动层）再多一个输入

    slow_held    i64[1]      当前低速位（按着 / 松着）已经**实际执行**了多少帧（口径同 dir_held）

**图版本 5（2026-09-26）**：`danger_topk_v7`（激光）在九个输入之后再加两个

    lasers       f32[L, 12]  x, y, angle(弧度), start, end, half_h, speed, omega(弧度/帧), vx, vy, t_active, state
                             —— 世界坐标下的原始量，列同 `envwrap.LASER_COLS`；行序随意（图里按几何重选最近的 K 条）
    lasers_mask  bool[L]     活激光（预警 / 生效 / 收缩三态都填，收缩态由图自己挑掉）

C 侧照 th06nc 抽取器的激光口径填（`t_active` = 预警还剩几帧，同 `mods/th06nc/autoplay/TARGET.md`）。

**图版本 6（2026-10-01）**：`danger_topk_v8` 在版本5输入之后追加

    laser_start_len f32[L]  引擎设定棒长，严格与lasers行对齐，不可用当前长度替代

旧图签名不变。版本6需部署调用方适配；本模块完成训练侧包装和torch/ORT对拍。

**图版本 7（2026-10-22）**：沿用版本6的十二输入，原始子弹表扩大至2048行，
`bullets_mask`同步扩大。图内仍只选择原配置的K颗子弹；密度图读取完整原始表。
旧版本2–6的640行导出可用`--bullets-rows 640`保留。

**图版本 9**：沿用1024行、十二输入并追加 hidden f32[128]，输出 logits f32[34] 与 next_hidden f32[128]。
每四个实际帧调用一次，按 intent4 动作表执行。

**图版本 10**：独立模拟推理接口同版本9，但采用 intent6 六帧决策窗口（动作表 v5）。

**图版本 11**：沿用1024行、十二输入并追加 hidden f32[128]，输出 logits f32[18] 与 next_hidden f32[128]。
每六个实际帧调用一次，按 hold6 动作表（v6）+ 旧方向/Shift 运动闸执行。
近场 GRU 与逐弹全局 GRU 共享图版本 11；全局模型的子弹表提交口径同版本 8。

**图版本 12**：在版本 11 的 hidden 之后追加 target_valid bool[1]。自由意图传 False，
有目标时传 True（目标与自机重合也传 True）。沿用 hold6 时序与两个输出。

**图版本 8**：全局逐弹模型沿用十二输入，子弹表固定为1024行。
调用方先从所有活弹中按到自机的中心距离和池索引取最近1024颗，再按池索引提交，
`bullets_mask`表示入选弹是否有碰撞判定。近场仍在图中选择，1024档的全局支路读取所有真掩码行。

只有 v4 / v5 的 checkpoint 才导出成八 / 九输入；v2 / v3 仍是七输入的版本 2（整个输入没人读的话导出器会把它剪掉，
所以没法像敌人速度那样「同一套签名、旧图不读」）。C 侧 `sa_onnx` 两种都收，并据此知道这张图是不是
在运动层下练出来的。`prev_action` 在 v4 下的含义是上一步**实际执行**的动作（运动层之后的），不是策略想按的。

用法：

    uv run --frozen python -m stgtrain.export_onnx runs/<run>/checkpoints/best.pt --out dist
"""
from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path

import torch
from torch import Tensor, nn

from .actions import ACTION_TABLE_VERSION, INTENT_MODES, NUM_ACTIONS, decision_frames
from .checkpoint import load_checkpoint
from .config import RECURRENT_MODELS, from_dict
from .envwrap import LASER_COLS, RawObs
from .featurize.danger_topk_global import DangerTopKGlobal
from .featurize.danger_topk_v1 import _gather, closest_approach
from .featurize.danger_topk_v2 import DangerTopKV2
from .featurize.danger_topk_v3 import DangerTopKV3
from .featurize.danger_topk_v4 import DangerTopKV4
from .featurize.danger_topk_v5 import DangerTopKV5
from .featurize.danger_topk_v6 import DangerTopKV6
from .featurize.danger_topk_v7 import DangerTopKV7
from .featurize.danger_topk_v8 import DangerTopKV8
from .registry import FEATURIZERS, MODELS, load_builtins

GRAPH_VERSION = 2          # 七输入（v2 / v3）
GRAPH_VERSION_HELD = 3     # 八输入：多一个 dir_held（v4）。九输入（再加 slow_held，v5）= 4，即 GRAPH_VERSION + 「held 输入的个数」
GRAPH_VERSION_BULLETS_2048 = 7  # 十二输入与版本6相同，原始子弹表2048行
GRAPH_VERSION_GLOBAL = 8
GRAPH_VERSION_INTENT4 = 9
GRAPH_VERSION_INTENT6 = 10
GRAPH_VERSION_HOLD6 = 11
GRAPH_VERSION_HOLD6_TARGET_VALID = 12
RECURRENT_MODES = (*INTENT_MODES, "hold6")
HIDDEN_SIZE = 128
BULLET_COLS = 5
ENEMY_COLS = 6
PLAYER_COLS = 5
#: dynamo 导出器的自然输出就是 18；请求 17 会让 onnxscript 的降级器抛
#: `No initializer or constant input to node found`（TopK 的 axes 那类节点降不回去），
#: 失败后它静默留在 18。没有理由跟降级器较劲 —— ORT 支持 18 已久，直接钉 18。
OPSET = 18
INPUT_NAMES = ("bullets", "bullets_mask", "enemies", "enemies_mask", "player", "target", "prev_action")
HELD_INPUT = "dir_held"
HELD_INPUTS = ("dir_held", "slow_held")     # 按这个顺序追加在七个基本输入之后；v4 用第一个，v5 两个都用
LASER_INPUTS = ("lasers", "lasers_mask")    # 再追加在 held 之后（只有 v7，它两个 held 都用）
OUTPUT_NAMES = ("logits",)

#: `float("inf")` 的可导出替身。ONNX 能表达 inf，但 `torch.isfinite` 的导出不稳，
#: 而那一步检查本来就是多余的 —— 见 `DangerTopKV2Export._topk`。
SENTINEL = 1.0e30

# 部署原始表容量；子弹Top-K大小仍由checkpoint配置决定。契约仓 c/world.h 的 AP_MAX_*。
LEGACY_BULLETS_ROWS = 640
DEPLOY_BULLETS_ROWS = 2048
GLOBAL_BULLETS_ROWS = 1024
DEPLOY_ENEMIES_ROWS = 256
DEPLOY_LASERS_ROWS = 64    # = stg_rl.LASERS_CAP（训练侧每 env 至多给这么多条）


class _ExportTopK:
    """特征化器的可导出孪生用的 mixin：**只重写 `_topk`**，其余计算逐行继承，杜绝两份实现漂移。

    原版 `_topk` 有两处不适合导出：

    1. `masked_fill(~mask, float("inf"))` —— 换成 `where(mask, dmin, 1e30)`。`topk(largest=False)`
       的结果不变：真实净距的量级是 1e4 以内（坐标 ≤ 1e3、半径 ≤ 1e2），1e30 一样排在所有真实值之后；
       两个哨兵之间的平局与两个 `inf` 之间的平局同样由 `topk` 按下标裁决，选出的 `idx` 逐位相同。
    2. `sel = isfinite(kval) & (kval <= d_max)` —— `isfinite` 那一项是**多余的**：哨兵
       （无论 `inf` 还是 `1e30`）都远大于 `d_max`（128），第二项已经把它判掉。所以只留第二项。

    `d_norm` 也不受影响：`clamp(1e30, -d_max, d_max) / d_max` 与 `clamp(inf, …) / d_max` 都等于 1.0。
    这两条等价性由 `tests/test_export_onnx.py::test_deploy_wrapper_matches_training_path` 押运。
    """

    def _topk(self, p: Tensor, v: Tensor, radius: Tensor, mask: Tensor, hit_r: Tensor, k: int):
        dmin, t = closest_approach(p, v, radius + hit_r[:, None], self.horizon)
        key = torch.where(mask, dmin, torch.full_like(dmin, SENTINEL))
        kval, idx = torch.topk(key, k, dim=1, largest=False)
        sel = kval <= self.d_max
        d_norm = kval.clamp(-self.d_max, self.d_max) / self.d_max
        return idx, sel, d_norm, _gather(t, idx) / self.horizon


class DangerTopKV2Export(_ExportTopK, DangerTopKV2):
    pass


class DangerTopKV3Export(_ExportTopK, DangerTopKV3):
    """v3 的敌人行再走一遍 `_topk`（带相对速度），同样落在 mixin 重写的那一份上。"""


class DangerTopKV4Export(_ExportTopK, DangerTopKV4):
    """v4 只在 player 向量后面多拼一维 dir_held，`_topk` 同样落在 mixin 上。"""


class DangerTopKV5Export(_ExportTopK, DangerTopKV5):
    """v5 再多拼一维 slow_held。"""


class DangerTopKV6Export(DangerTopKV6):
    """v6 两条选弹路径各自的可导出写法（`frame` 只影响 `player_velocity`，那一步本来就可导出）。

    - `dt = true`：与 v2–v5 相同，走 `_ExportTopK` 那一份（按 d 选、`d ≤ d_max`）。
    - `dt = false`：按当前边缘距离选、不设上限。原版用 `masked_fill(inf)` + `isfinite(kval)` 判「这一行是真弹」；
      这里换成哨兵 1e30 + `kval < 1e29`。真实边缘距离在 1e4 以内，哨兵照样排在所有真弹之后，选出的 `idx`
      与原版逐位相同；d / t 占位在 `__call__` 里连列删掉，不进图。
    """

    def _topk(self, p: Tensor, v: Tensor, radius: Tensor, mask: Tensor, hit_r: Tensor, k: int):
        if self.dt:
            return _ExportTopK._topk(self, p, v, radius, mask, hit_r, k)
        edge = p.norm(dim=-1) - radius - hit_r[:, None]
        kval, idx = torch.topk(torch.where(mask, edge, torch.full_like(edge, SENTINEL)), k, dim=1, largest=False)
        zeros = torch.zeros_like(kval)
        return idx, kval < SENTINEL * 0.1, zeros, zeros


class DangerTopKV7Export(DangerTopKV6Export, DangerTopKV7):
    """v7 = v6 的可导出写法 + 激光。激光那一路本来就用哨兵挑行（没有 inf / isfinite），训练与导出同一份代码。"""


class DangerTopKV8Export(DangerTopKV6Export, DangerTopKV8):
    """v8激光公式与训练一致，子弹沿用v6导出选择逻辑。"""


class DangerTopKGlobalExport(DangerTopKV6Export, DangerTopKGlobal):
    """复用全局特征计算和 v6 的可导出近场选弹。"""


#: checkpoint 的特征化器名 → 可导出孪生。不在表里的一律拒绝导出。
EXPORT_FEATURIZERS = {"danger_topk_v2": DangerTopKV2Export, "danger_topk_v3": DangerTopKV3Export,
                      "danger_topk_v4": DangerTopKV4Export, "danger_topk_v5": DangerTopKV5Export,
                      "danger_topk_v6": DangerTopKV6Export, "danger_topk_v7": DangerTopKV7Export,
                      "danger_topk_v8": DangerTopKV8Export, "danger_topk_global": DangerTopKGlobalExport}
#: 特征化器 → 要几个 held 输入（`HELD_INPUTS` 的前几个）。图版本 = GRAPH_VERSION + 这个数（+ 1 若带激光）
#: v6（Q1 / Q2 / R1a）的原始输入与 v5 完全相同，图版本仍是 4，DLL 不用改。
HELD_FEATURIZERS = {"danger_topk_v4": 1, "danger_topk_v5": 2, "danger_topk_v6": 2, "danger_topk_v7": 2,
                   "danger_topk_v8": 2, "danger_topk_global": 2}
#: 带激光输入的特征化器（图版本 5）
START_LEN_FEATURIZERS = {"danger_topk_v8", "danger_topk_global"}
LASER_FEATURIZERS = START_LEN_FEATURIZERS | {"danger_topk_v7"}


def uses_held(cfg: dict) -> int:
    """要几个 held 输入：0（v2 / v3）、1（v4：dir_held）、2（v5：dir_held + slow_held）。
    下面各处的 `with_held` 参数收的就是这个数（bool 也行：True = 1）。"""
    return HELD_FEATURIZERS.get(cfg["featurize"]["name"], 0)


def uses_lasers(cfg: dict) -> bool:
    return cfg["featurize"]["name"] in LASER_FEATURIZERS


def uses_start_len(cfg: dict) -> bool:
    """v8独立追加设定棒长输入，图版本6。"""
    return cfg["featurize"]["name"] in START_LEN_FEATURIZERS


def held_names(with_held: int) -> tuple[str, ...]:
    return HELD_INPUTS[:int(with_held)]


def extra_names(with_held: int, with_lasers: bool = False, with_start_len: bool = False) -> tuple[str, ...]:
    """七个基本输入之后追加的输入名。激光只跟在两个 held 之后（v7）。"""
    if with_lasers and int(with_held) != len(HELD_INPUTS):
        raise ValueError("激光输入只接在两个 held 之后（v7）")
    if with_start_len and not with_lasers:
        raise ValueError("laser_start_len需要激光输入")
    return held_names(with_held) + (LASER_INPUTS if with_lasers else ()) + (("laser_start_len",) if with_start_len else ())


def graph_version(with_held: int, with_lasers: bool = False, with_start_len: bool = False,
                  bullets_rows: int = LEGACY_BULLETS_ROWS) -> int:
    extra_names(with_held, with_lasers, with_start_len)
    if bullets_rows == GLOBAL_BULLETS_ROWS:
        if not (int(with_held) == 2 and with_lasers and with_start_len):
            raise ValueError("1024行子弹表需要版本8的十二输入")
        return GRAPH_VERSION_GLOBAL
    if bullets_rows == DEPLOY_BULLETS_ROWS:
        if not (int(with_held) == 2 and with_lasers and with_start_len):
            raise ValueError("2048行子弹表需要版本7的十二输入；旧图请用--bullets-rows 640")
        return GRAPH_VERSION_BULLETS_2048
    return GRAPH_VERSION + int(with_held) + int(bool(with_lasers)) + int(bool(with_start_len))


def _recurrent_graph_version(mode: str, with_target_valid: bool = False) -> int:
    if with_target_valid:
        if mode != "hold6":
            raise ValueError("图版本12的 target_valid 输入需要 hold6 控制模式")
        return GRAPH_VERSION_HOLD6_TARGET_VALID
    versions = {"intent4": GRAPH_VERSION_INTENT4, "intent6": GRAPH_VERSION_INTENT6, "hold6": GRAPH_VERSION_HOLD6}
    if mode not in versions:
        raise ValueError(f"不支持的递归控制模式：{mode!r}")
    return versions[mode]


def input_names(cfg: dict) -> tuple[str, ...]:
    names = INPUT_NAMES + extra_names(uses_held(cfg), uses_lasers(cfg), uses_start_len(cfg))
    if cfg.get("model", {}).get("name") in RECURRENT_MODELS:
        names += ("hidden",)
    if cfg["featurize"].get("target_valid", False):
        names += ("target_valid",)
    return names


def export_featurizer(cfg: dict):
    if cfg["featurize"].get("target_valid", False) and not (
        cfg["model"]["name"] in RECURRENT_MODELS and cfg["control"]["mode"] == "hold6" and uses_start_len(cfg)
    ):
        raise ValueError("图版本12的 target_valid 输入需要 hold6 GRU 和完整的激光输入")
    name = cfg["featurize"]["name"]
    if name not in EXPORT_FEATURIZERS:
        raise ValueError(f"本导出器只支持 {sorted(EXPORT_FEATURIZERS)}，checkpoint 是 {name!r}"
                         "（换特征化器要加一个可导出孪生；动了图签名还要 bump GRAPH_VERSION）")
    return EXPORT_FEATURIZERS[name](cfg)


class DeployWrapper(nn.Module):
    """原始表 → logits。把扁平输入摊成 `RawObs`（batch=1），交给导出用特征化器与训练好的模型。"""

    def __init__(self, cfg: dict, model: nn.Module, *, bullets_rows: int, enemies_rows: int):
        super().__init__()
        self.feat = export_featurizer(cfg)
        self.with_held = int(uses_held(cfg))
        self.with_lasers = uses_lasers(cfg)
        self.with_start_len = uses_start_len(cfg)
        self.with_target_valid = cfg["featurize"].get("target_valid", False)
        self.input_names = input_names(cfg)
        self.model = model
        self.recurrent = cfg["model"]["name"] in RECURRENT_MODELS
        self.num_actions = model.actor.out_features if self.recurrent else NUM_ACTIONS
        self.bullets_rows = int(bullets_rows)
        self.enemies_rows = int(enemies_rows)
        if (isinstance(self.feat, DangerTopKGlobal) or self.recurrent) != (self.bullets_rows == GLOBAL_BULLETS_ROWS):
            raise ValueError("1024行子弹表仅用于全局模型及intent GRU图")
        if self.bullets_rows < int(cfg["featurize"]["k_bullets"]):
            raise ValueError(f"bullets_rows({bullets_rows}) < k_bullets({cfg['featurize']['k_bullets']})")
        if self.enemies_rows < int(cfg["featurize"]["k_enemies"]):
            raise ValueError(f"enemies_rows({enemies_rows}) < k_enemies({cfg['featurize']['k_enemies']})")

    def forward(self, bullets: Tensor, bullets_mask: Tensor, enemies: Tensor, enemies_mask: Tensor,
                player: Tensor, target: Tensor, prev_action: Tensor, dir_held: Tensor | None = None,
                slow_held: Tensor | None = None, lasers: Tensor | None = None,
                lasers_mask: Tensor | None = None, laser_start_len: Tensor | None = None, hidden: Tensor | None = None,
                target_valid: Tensor | None = None):
        obs = RawObs(
            player_xy=player[0:2].reshape(1, 2),
            player_hit_r=player[2:3],
            player_speed=player[3:4],
            # v1 对 focus 只做 `.to(float32)`，所以直接喂浮点 0/1，省掉图里一次 bool 往返
            player_focus=player[4:5],
            bullets=bullets.unsqueeze(0),
            bullets_mask=bullets_mask.unsqueeze(0),
            enemies=enemies.unsqueeze(0),
            enemies_mask=enemies_mask.unsqueeze(0),
            target_xy=target.reshape(1, 2),
            target_valid=target_valid,
            prev_action=prev_action,
            dir_held=dir_held if self.with_held >= 1 else None,
            slow_held=slow_held if self.with_held >= 2 else None,
            lasers=lasers.unsqueeze(0) if self.with_lasers else None,
            lasers_mask=lasers_mask.unsqueeze(0) if self.with_lasers else None,
            laser_start_len=laser_start_len.unsqueeze(0) if self.with_start_len else None,
        )
        if self.recurrent:
            logits, _, next_hidden = self.model(self.feat(obs), hidden.reshape(1, HIDDEN_SIZE))
            return logits.reshape(self.num_actions), next_hidden.reshape(HIDDEN_SIZE)
        logits, _ = self.model(self.feat(obs))
        return logits.reshape(NUM_ACTIONS)


def deploy_inputs(obs: RawObs, env: int, *, bullets_rows: int, enemies_rows: int,
                  with_held: bool = False, with_lasers: bool = False,
                  lasers_rows: int = DEPLOY_LASERS_ROWS, with_start_len: bool = False) -> tuple[Tensor, ...]:
    """从训练侧 `RawObs` 取第 `env` 个 env，摊成图的七个输入（+ held + 激光）。行数不足补零行 + 假掩码，超出则截断。

    `enemies` 六列全取（后两列是引擎 Tier 0 给出的速度，`stg_rl` 0.2.0 起）。摊出来的形状与 dtype 就是 `INPUT_NAMES` 的契约，
    ONNX 会话的输入校验、C 侧 `sa_model_in` 填的数组，三者必须一致。
    """
    def fit(t: Tensor, rows: int, cols: int) -> Tensor:
        out = torch.zeros(rows, cols, dtype=torch.float32)
        n = min(rows, t.shape[0])
        out[:n] = t[:n, :cols].to(torch.float32)
        return out

    def fit_mask(t: Tensor, rows: int) -> Tensor:
        out = torch.zeros(rows, dtype=torch.bool)
        n = min(rows, t.shape[0])
        out[:n] = t[:n].to(torch.bool)
        return out

    extra_names(with_held, with_lasers, with_start_len)
    if with_start_len and obs.laser_start_len is None:
        raise ValueError("v8部署输入缺少laser_start_len")
    start_len = (fit(obs.laser_start_len[env, :, None], lasers_rows, 1).squeeze(-1),) if with_start_len else ()
    prev = obs.prev_action
    prev_id = 0 if prev is None else int(prev[env])
    def one(t: Tensor | None) -> Tensor:
        return torch.tensor([int(t[env]) if t is not None else 1 << 20], dtype=torch.int64)

    held = tuple(one(getattr(obs, name)) for name in held_names(with_held))
    lasers = (fit(obs.lasers[env], lasers_rows, len(LASER_COLS)), fit_mask(obs.lasers_mask[env], lasers_rows)) \
        if with_lasers else ()
    return (
        fit(obs.bullets[env], bullets_rows, BULLET_COLS),
        fit_mask(obs.bullets_mask[env], bullets_rows),
        fit(obs.enemies[env], enemies_rows, ENEMY_COLS),
        fit_mask(obs.enemies_mask[env], enemies_rows),
        torch.tensor([float(obs.player_xy[env, 0]), float(obs.player_xy[env, 1]),
                      float(obs.player_hit_r[env]), float(obs.player_speed[env]),
                      float(obs.player_focus[env])], dtype=torch.float32),
        obs.target_xy[env].to(torch.float32).clone(),
        torch.tensor([prev_id], dtype=torch.int64),
    ) + held + lasers + start_len


def build_deploy(ckpt_path, *, bullets_rows: int | None = None,
                 enemies_rows: int = DEPLOY_ENEMIES_ROWS) -> tuple[DeployWrapper, dict]:
    """读 checkpoint，按它自带的配置重建模型并装上权重，返回 (wrapper, 元数据)。"""
    ck = load_checkpoint(ckpt_path, map_location="cpu")
    if ck["model_name"] in RECURRENT_MODELS and ck["cfg"].get("control", {}).get("mode") not in RECURRENT_MODES:
        raise ValueError("当前递归图版本仅支持 intent4、intent6 和 hold6")
    # Export needs no optimizer or curriculum settings. Training snapshots can
    # carry experimental keys in those sections that the current tree lacks.
    sections = ("env", "intent", "motor", "featurize", "model", "reward", "control")
    cfg = from_dict({key: ck["cfg"][key] for key in sections if key in ck["cfg"]})
    if ck["featurizer_name"] != cfg["featurize"]["name"]:
        raise ValueError(f"checkpoint 自相矛盾：featurizer_name={ck['featurizer_name']!r}，"
                         f"cfg 里是 {cfg['featurize']['name']!r}")
    load_builtins()
    is_global = ck["featurizer_name"] == "danger_topk_global"
    if bullets_rows is None:
        bullets_rows = GLOBAL_BULLETS_ROWS if is_global or ck["model_name"] in RECURRENT_MODELS else DEPLOY_BULLETS_ROWS
    feat_spec = export_featurizer(cfg).spec()
    model = MODELS.get(ck["model_name"])(cfg, feat_spec)
    agent_sd = ck["state"]["agent"]
    prefix = "model."
    model_sd = {k[len(prefix):]: v for k, v in agent_sd.items() if k.startswith(prefix)}
    model.load_state_dict(model_sd)
    if is_global:
        # 复用 Magnus 快照 CPU 评测的等价投影次序，避免逐弹生成扩宽的 K/V。
        model.global_readout.reorder_kv = True
    model.eval()
    wrap = DeployWrapper(cfg, model, bullets_rows=bullets_rows, enemies_rows=enemies_rows).eval()
    meta = {
        "update": int(ck["update"]), "env_steps": int(ck["env_steps"]),
        "featurizer_name": ck["featurizer_name"], "model_name": ck["model_name"],
        "action_table_version": int(ck["action_table_version"]),
        "featurize": dict(cfg["featurize"]), "model": dict(cfg["model"]),
        "hold_radius": float(cfg["reward"]["hold_radius"]),
        "motor": dict(cfg["motor"]), "with_held": uses_held(cfg), "with_lasers": uses_lasers(cfg),
        "with_start_len": uses_start_len(cfg),
        "extra": ck.get("extra", {}),
    }
    if wrap.recurrent:
        mode = cfg["control"]["mode"]
        if cfg["env"]["frame_skip"] != 1 or cfg["env"]["bullets_cap"] != 1024 or not (cfg["motor"]["enabled"] and cfg["motor"]["slow"]):
            raise ValueError("递归 GRU 图需要1024弹行、frame_skip=1且启用方向及Shift运动闸")
        if mode in INTENT_MODES and (cfg["motor"]["intent_delay_p_one"] != .5 or cfg["motor"]["tap_duration_probs"] != [.25,.5,.25]):
            raise ValueError("intent GRU当前仅支持默认短按时序分布")
        meta.update(control=dict(cfg["control"]), hidden_size=HIDDEN_SIZE, num_actions=wrap.num_actions,
                    decision_frames=decision_frames(mode),
                    quick_frames=int(cfg["reward"]["quick_frames"]))
    if is_global or wrap.recurrent:
        meta["intent"] = cfg["intent"]["name"]
        meta["frame_skip"] = int(cfg["env"]["frame_skip"])
    return wrap, meta


def _inline_external_data(path: Path) -> None:
    """把权重收回 `.onnx` 里。

    dynamo 导出器默认把 initializer 甩进旁挂的 `<name>.onnx.data`，而部署侧只往游戏目录拖**一个**
    图文件（设计 §7）—— 旁挂文件一旦漏拷，ORT 建会话时才会失败，而那已经是玩家机器上了。
    这里连外部数据一起读进内存、以自包含形式重写，再删掉旁挂文件，最后断言图里确实没有
    `EXTERNAL` 的 initializer 了。
    """
    import onnx

    head = onnx.load(str(path), load_external_data=False)
    sidecars = {
        Path(kv.value)
        for t in head.graph.initializer
        if t.data_location == onnx.TensorProto.EXTERNAL
        for kv in t.external_data
        if kv.key == "location"
    }
    if not sidecars:
        return
    onnx.save_model(onnx.load(str(path)), str(path), save_as_external_data=False)
    for rel in sidecars:
        f = path.parent / rel
        if f.exists():
            f.unlink()
    left = [t.name for t in onnx.load(str(path), load_external_data=False).graph.initializer
            if t.data_location == onnx.TensorProto.EXTERNAL]
    if left:
        raise RuntimeError(f"图仍有外部 initializer，收不回来：{left[:4]}…（共 {len(left)} 个）")


def export_graph(wrap: DeployWrapper, example: tuple[Tensor, ...], out_path) -> Path:
    """导出定形图，权重内联成单文件。dynamo 导出器优先，失败退回 TorchScript 路径。"""
    graph_version(wrap.with_held, wrap.with_lasers, wrap.with_start_len, wrap.bullets_rows)
    out_path = Path(out_path)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    names = wrap.input_names
    outputs = OUTPUT_NAMES
    if wrap.recurrent:
        outputs += ("next_hidden",)
    if len(example) != len(names):
        raise ValueError("导出样例输入个数与图签名不符")
    kw = dict(input_names=list(names), output_names=list(outputs), opset_version=OPSET)
    try:
        torch.onnx.export(wrap, example, str(out_path), dynamo=True, **kw)
    except Exception as exc:  # noqa: BLE001 —— 退回路径本身就是为了兜住任意导出器内部错误
        print(f"[export] dynamo 导出失败，退回 TorchScript 路径：{type(exc).__name__}: {exc}")
        torch.onnx.export(wrap, example, str(out_path), dynamo=False, **kw)
    _inline_external_data(out_path)
    return out_path


def _sha256(path) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def graph_signature(bullets_rows: int, enemies_rows: int, with_held: bool = False, with_lasers: bool = False,
                    lasers_rows: int = DEPLOY_LASERS_ROWS, with_start_len: bool = False) -> list[dict]:
    shapes = {
        "bullets": ([bullets_rows, BULLET_COLS], "float32"),
        "bullets_mask": ([bullets_rows], "bool"),
        "enemies": ([enemies_rows, ENEMY_COLS], "float32"),
        "enemies_mask": ([enemies_rows], "bool"),
        "player": ([PLAYER_COLS], "float32"),
        "target": ([2], "float32"),
        "prev_action": ([1], "int64"),
        **{name: ([1], "int64") for name in HELD_INPUTS},
        "lasers": ([lasers_rows, len(LASER_COLS)], "float32"),
        "lasers_mask": ([lasers_rows], "bool"),
        "laser_start_len": ([lasers_rows], "float32"),
    }
    names = INPUT_NAMES + extra_names(with_held, with_lasers, with_start_len)
    return [{"name": n, "dtype": shapes[n][1], "shape": shapes[n][0]} for n in names]


def write_manifest(path, *, checkpoint, onnx, meta: dict, bullets_rows: int, enemies_rows: int,
                   lasers_rows: int = DEPLOY_LASERS_ROWS) -> Path:
    """出处清单：部署侧靠它确认「装的是哪一版模型」，对拍脚本靠它核签名。"""
    path = Path(path)
    with_held = int(meta.get("with_held", 0))
    with_lasers = bool(meta.get("with_lasers", False))
    with_start_len = bool(meta.get("with_start_len", False))
    payload = {
        "graph_version": graph_version(with_held, with_lasers, with_start_len, bullets_rows),
        "opset": OPSET,
        "num_actions": NUM_ACTIONS,
        "action_table_version": meta.get("action_table_version", ACTION_TABLE_VERSION),
        "checkpoint": str(checkpoint),
        "onnx": Path(onnx).name,
        "update": meta.get("update"),
        "env_steps": meta.get("env_steps"),
        "featurizer_name": meta.get("featurizer_name"),
        "model_name": meta.get("model_name"),
        "featurize": meta.get("featurize"),
        "model": meta.get("model"),
        "hold_radius": meta.get("hold_radius"),
        # 这张图是在什么运动层下练出来的 —— 部署侧 DLL 要照这组参数跑同一个运动层
        "motor": meta.get("motor"),
        "eval": meta.get("extra", {}).get("eval"),
        "inputs": graph_signature(bullets_rows, enemies_rows, with_held, with_lasers, lasers_rows, with_start_len),
        "outputs": [{"name": "logits", "dtype": "float32", "shape": [NUM_ACTIONS]}],
        "sha256": {"checkpoint": _sha256(checkpoint), "onnx": _sha256(onnx)},
    }
    if meta.get("hidden_size"):
        with_target_valid = meta.get("featurize", {}).get("target_valid", False)
        payload.update(graph_version=_recurrent_graph_version(meta["control"]["mode"], with_target_valid),
                       num_actions=meta["num_actions"], control=meta["control"],
                       decision_frames=meta["decision_frames"], quick_frames=meta["quick_frames"],
                       intent=meta["intent"], frame_skip=meta["frame_skip"])
        payload["inputs"].append({"name": "hidden", "dtype": "float32", "shape": [HIDDEN_SIZE]})
        if with_target_valid:
            payload["inputs"].append({"name": "target_valid", "dtype": "bool", "shape": [1]})
        payload["outputs"] = [{"name": "logits", "dtype": "float32", "shape": [meta["num_actions"]]},
                              {"name": "next_hidden", "dtype": "float32", "shape": [HIDDEN_SIZE]}]
    if meta.get("featurizer_name") == "danger_topk_global":
        payload.update(intent=meta["intent"], frame_skip=meta["frame_skip"], global_readout_reorder_kv=True)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(payload, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    return path


def _example_inputs(bullets_rows: int, enemies_rows: int, with_held: int = 0, with_lasers: bool = False,
                    lasers_rows: int = DEPLOY_LASERS_ROWS, with_start_len: bool = False) -> tuple[Tensor, ...]:
    """导出用的样例输入：一颗迎面弹 + 一只敌（+ 一条生效中的竖激光），够让每一路都有非零值。"""
    extra_names(with_held, with_lasers, with_start_len)
    bullets = torch.zeros(bullets_rows, BULLET_COLS)
    bullets[0] = torch.tensor([8.0, 320.0, 0.0, 3.0, 4.0])
    bmask = torch.zeros(bullets_rows, dtype=torch.bool)
    bmask[0] = True
    enemies = torch.zeros(enemies_rows, ENEMY_COLS)
    enemies[0] = torch.tensor([0.0, 96.0, 16.0, 1.0, 1.5, 2.0])
    emask = torch.zeros(enemies_rows, dtype=torch.bool)
    emask[0] = True
    player = torch.tensor([0.0, 384.0, 2.5, 4.5, 0.0])
    target = torch.tensor([0.0, 384.0])
    base = (bullets, bmask, enemies, emask, player, target, torch.zeros(1, dtype=torch.int64))
    held = tuple(torch.tensor([v], dtype=torch.int64) for v in (3, 5)[:int(with_held)])
    if not with_lasers:
        return base + held
    lasers = torch.zeros(lasers_rows, len(LASER_COLS))
    lasers[0] = torch.tensor([30.0, 100.0, 1.5707964, 0.0, 400.0, 8.0, 0.0, 0.01, 0.0, 0.0, 0.0, 1.0])
    lmask = torch.zeros(lasers_rows, dtype=torch.bool)
    lmask[0] = True
    start_len = torch.zeros(lasers_rows)
    start_len[0] = 400.0
    return base + held + (lasers, lmask) + ((start_len,) if with_start_len else ())


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description="checkpoint → ONNX（特征化 + 网络一起）")
    ap.add_argument("checkpoint")
    ap.add_argument("--out", default="dist", help="产物目录（默认 dist/）")
    ap.add_argument("--name", default="best", help="产物基名（如 j-best → j-best.onnx / j-best.manifest.json）")
    ap.add_argument("--bullets-rows", type=int, help="默认全局模型用1024行，其余用2048行")
    ap.add_argument("--enemies-rows", type=int, default=DEPLOY_ENEMIES_ROWS)
    ap.add_argument("--lasers-rows", type=int, default=DEPLOY_LASERS_ROWS)
    a = ap.parse_args(argv)

    wrap, meta = build_deploy(a.checkpoint, bullets_rows=a.bullets_rows, enemies_rows=a.enemies_rows)
    out_dir = Path(a.out)
    onnx_path = out_dir / f"{a.name}.onnx"
    example = _example_inputs(wrap.bullets_rows, a.enemies_rows, with_held=int(meta["with_held"]),
                              with_lasers=meta["with_lasers"], lasers_rows=a.lasers_rows, with_start_len=meta["with_start_len"])
    if wrap.recurrent:
        example += (torch.zeros(HIDDEN_SIZE),)
    if wrap.with_target_valid:
        example += (torch.tensor([True]),)
    export_graph(wrap, example, onnx_path)
    if wrap.recurrent:
        import onnx
        graph = onnx.load(str(onnx_path))
        version = _recurrent_graph_version(meta["control"]["mode"], wrap.with_target_valid)
        for key, value in {
            "graph_version": version, "action_table_version": meta["action_table_version"],
            "control_mode": meta["control"]["mode"], "decision_frames": meta["decision_frames"],
            "quick_frames": meta["quick_frames"], "checkpoint": a.checkpoint, "update": meta["update"],
            **({"global_readout_reorder_kv": True} if meta["featurizer_name"] == "danger_topk_global" else {}),
        }.items():
            prop = graph.metadata_props.add()
            prop.key, prop.value = key, str(value)
        onnx.save_model(graph, str(onnx_path))
    man = write_manifest(out_dir / f"{a.name}.manifest.json", checkpoint=a.checkpoint, onnx=onnx_path, meta=meta,
                         bullets_rows=wrap.bullets_rows, enemies_rows=a.enemies_rows, lasers_rows=a.lasers_rows)

    with torch.no_grad():
        ref = wrap(*example)
    try:
        import onnxruntime as ort
    except ImportError:
        print("[export] 没装 onnxruntime，跳过导出后自检（CI 与本地 pytest 会跑）")
    else:
        sess = ort.InferenceSession(str(onnx_path), providers=["CPUExecutionProvider"])
        names = wrap.input_names
        if wrap.recurrent:
            got, next_hidden = map(torch.from_numpy, sess.run(None, {n: t.numpy() for n, t in zip(names, example)}))
            ref, ref_hidden = ref
            torch.testing.assert_close(next_hidden, ref_hidden, atol=1e-5, rtol=1e-5)
        else:
            got = torch.from_numpy(sess.run(["logits"], {n: t.numpy() for n, t in zip(names, example)})[0])
        dev = (got - ref).abs().max().item()
        # The u5500 snapshot has larger logits and more FP32 attention steps.
        atol = 1e-4 if wrap.bullets_rows == GLOBAL_BULLETS_ROWS or wrap.recurrent else 1e-5
        finite = torch.isfinite(got).all() and torch.isfinite(ref).all()
        if not finite or dev > atol or got.argmax().item() != ref.argmax().item():
            raise SystemExit(f"导出后自检失败：logits 最大偏差 {dev:.3g}，argmax {got.argmax()} vs {ref.argmax()}")
        print(f"[export] 自检通过：logits 最大偏差 {dev:.3g}")

    print(f"[export] {onnx_path}（{onnx_path.stat().st_size / 1e6:.2f} MB）")
    print(f"[export] {man}")
    print(f"[export] update={meta['update']} env_steps={meta['env_steps']} "
          f"feat={meta['featurizer_name']} 动作表 v{meta['action_table_version']}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
