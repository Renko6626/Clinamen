# 10 Hz MQ4-GRU：无点按与目标指引消融

[返回 MQ4 实验索引](mq4.md) · 当前研究路线与后续训练安排以[下一步](../next-steps.md)为准。

## 10 Hz 无点按（`hold6`）与激进快速换向（u4000）

2026-11-28。先在 10 Hz `intent6`（34 动作含短按、`quick_frames = 3`、`key_press = -0.001`、`quick_change = -0.003`）上试跑了路线 B1 混合意图（Job `71a9c810a1f172ef`，[配置](../../configs/exp-killable-hard-gru128-intent6-mixed-u4000.toml)，`mixed_v1` `free=0.60 / anchor=0.25 / follow=0.15`、`interval=[360, 720]`、`reward.mask_free_position_terms = true`）。该试跑 u2000 全池 6512/8816，但实测在无弹空场（含固定锚点 `fixed_point_v1` 正中心）仍有 92.5%–95.7% 的帧在移动、换向 ~11 次/秒；定位为 6 帧窗口下 `quick_frames = 3` 几乎失效（单局 `quick_change` 实罚仅约 -0.18 分）与 1–3 帧短按自带双换向叠加，遂在保存至 `u2500.pt` 后提前终止。

随后切到 **10 Hz 无点按 `hold6`**（18 动作 6 帧持续保持，取消 16 个 1–3 帧短按，复归旧运动闸 `hold=[2,6], delay=[0,2], slow=true`），将快速换向阈值提至 `quick_frames = 12`（罚 ≤2 拍 / 200 ms 换向）、按键与快换权重恢复至历史 `J`/`强请求 B` 的 `key_press = -0.003`、`quick_change = -0.01`（`shift_toggle = -0.003`），在 Magnus B2 上并行从零训练两路 `u4000`（单卡 A100、24 CPU 配额、`env.threads = 22`、`seed = 1`）：纯自由 `follow_player_v1`（Job `09fde21a8f799605`，[配置](../../configs/exp-killable-hard-gru128-hold6-q12-free-u4000.toml)）与混合 B1（Job `b337aeebafa5c0ee`，[配置](../../configs/exp-killable-hard-gru128-hold6-q12-mixed-u4000.toml)）。两路均通过自动 `gpucheck` 与 4 轮生产 CUDA 图 preflight，实测稳态吞吐分别约 146.9k 与 126.5k 世界帧/秒。

### 全池 8816 局走势与末轮结果（自由评测 `follow_player_v1`）

| 更新 | `hold6-free` 通过 / 8816（H / L / E） | `free` 换向/s | `hold6-mixed` 通过 / 8816（H / L / E） | `mixed` 换向/s |
|---|---:|---:|---:|---:|
| u500 | 4357（2191 / 1711 / 455） | 2.47 | 4408（2194 / 1731 / 483） | 2.06 |
| u1000 | 5311（2600 / 2146 / 565） | 2.79 | 5367（2622 / 2166 / 579） | 2.71 |
| u1500 | 5924（2872 / 2427 / 625） | 2.66 | 5588（2742 / 2262 / 584） | 3.03 |
| u2000 | 6209（2977 / 2552 / 680） | 2.20 | 6282（3050 / 2564 / 668） | 2.63 |
| u2500 | 6387（3040 / 2647 / 700） | 2.74 | 6484（3110 / 2668 / 706） | 3.11 |
| u3000 | 6549（3120 / 2712 / 717） | 2.96 | 6605（3168 / 2716 / 721） | 2.90 |
| u3500 | 6738（3209 / 2789 / 740） | 3.00 | 6742（3225 / 2796 / 721） | 2.62 |
| **u4000** | **6791（3241 / 2808 / 742，77.03%）** | **2.93** | **6881（3271 / 2849 / 761，78.05%）** | **2.52** |

末轮 `u4000` 两臂全池的 `quick3_per_s` 与 `seg_le3_frac` 均为 `0.00`；按键与 Shift 变化分别为 `free` 2.57 / 0.36 次/秒、`mixed` 2.04 / 0.21 次/秒，平均局长 1485.4 / 1554.8 帧。按卡档配对，`mixed` 对 `free` 为 235 胜 / 676 平 / 191 负。**两者均仅单训练种子，曲线至 u4000 仍在持续上升且中途互有胜负，末轮约 1 个百分点的差值处于单种子涨落范围内，不据此宣称混合训练显著优于纯自由。** 相比此前 60 Hz GRU u4000（6891/8816、7.59 次/秒）与 10 Hz `intent6` q3 u6000（7486/8816、9.55 次/秒），本轮的核心收益是在基本维持 u4000 级能力的同时，将全池操作频率压低至 ~2.5–2.9 次/秒，且 `mixed` 保留了可用的 `target_xy` 目标指引能力。

### 六卡 TH06 与空场 CPU 同口径复测

沿用 [16 份权重复测口径](control-evolution.md#16-份权重的六卡同场复测)（CPU FP32 贪心、seed 12345、六卡各 8 首局 + 无弹空场 8×300 帧）：

| 检查点 | 六卡方向变化/s | 含 Shift/s | 移动帧占比 | ≤8 帧 2D 往返 | 无弹空场移动 / 2400 帧 | 六卡通过 / 48 |
|---|---:|---:|---:|---:|---:|---:|
| `hold6-free` u4000 | 2.40 | 2.52 | 28.0% | **0.00%** | 48（2.0%） | 47 |
| `hold6-mixed` u3750 | 2.09 | 2.20 | 23.4% | 0.03% | 0（0.0%） | 46 |
| `hold6-mixed` u4000 | 2.43 | 2.55 | 28.8% | **0.00%** | 48（2.0%） | 45（5 张 Hard 全 8/8，Extra `s7_b18` 5/8） |

另在无弹空场给 `hold6-mixed` u4000 指定远端固定目标 `(-100, 280)`（距出生点 144 px），8/8 局在 30 帧内全部进入 24 px 圈，全段在圈内占比 92.0%，到位后仅 4/360 个窗口发生移动（最终均值距离 11.6 px）。

### 部署导出与 TH06NC 接入（图版本 11）

2026-11-28 先将 `hold6-mixed` u4000 导出为自包含 ONNX（**图版本 11**：13 路输入含 1024 弹行与 `hidden: f32[128]`，输出 `logits: f32[18]` 与 `next_hidden: f32[128]`，动作表 v6，6 帧决策窗口，使用旧方向/Shift 运动闸 `hold=[2,6]`、`delay=[0,2]`、`slow=true`）。在真实 TH06 符卡（激光卡 `th06_s1_b3` + 弹幕卡 `th06_s1_b1`）上动态切换 `target_xy` 连续跑 30 步/环境（共 60 次 GRU 决策 = 360 帧），PyTorch 与 ONNX Runtime 最大偏差 `logits = 5.72e-6`、`next_hidden = 3.77e-6`，贪心动作 `0/60` 分歧。同步更新 `stg-agent-proto`（`SA_MODEL_GRAPH_VERSION = 11`、`sa_onnx_allow_hold6`、`sa_onnx_num_actions`、`sa_onnx_uses_intent_motor`）与 `renkolab` TH06NC x64 插件（保留 8 帧激光滑动平均，`AUTO` 自由躲弹 / `BYPASS` Boss 优先追敌 + 高弹密自动转自由 / 鼠标左键实时指引），宿主机 C/ORT 回归（覆盖图 7/8/9/10/11）与 Windows x64 `VCRUNTIME140_1.dll` 交叉编译通过，生成 [u4000 安装包](../../dist/th06nc-ai-hold6-mixed-u4000.zip)（[清单](../../dist/hold6-mixed-u4000.manifest.json) · [发布报告](../../dist/th06nc-ai-hold6-mixed-u4000.release.json)）。

### `hold6-mixed` 续训至 u6000（Job `0efd9b54628d03f9`）

2026-11-28，鉴于 u4000 末段仍有明显上升斜率，从 `b337aeebafa5c0ee` 的 u4000 快照继承权重、Adam、RNG 与课程状态，在 Magnus B2（`1× A100` / `24 CPU` / `48G RAM` / `env.threads = 22`）续训 2000 更新至 u6000（[配置](../../configs/exp-killable-hard-gru128-hold6-q12-mixed-u6000.toml)）。`ppo.learning_rate` 设为 `9e-5`（`anneal_lr = true`），使 u4001 首步实际学习率为 `3e-5` 并线性衰减至 u6000 的 `0`。作业总耗时 `1:15:12`，新增 490,588,249 世界帧（累计 1,471,442,124 帧），u4101–u6000 稳态吞吐 **130.0k 世界帧/秒**，`u4001` `approx_kl = 0.0095` 后平稳收敛至 `0.0001`。

| 更新 | Hard /3824 | Lunatic /3824 | Extra /1168 | 全池 /8816 | 换向/s | 新按键/s | Shift/s | `seg≤3` |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| u4000（起点） | 3271（85.54%） | 2849（74.50%） | 761（65.15%） | 6881（78.05%） | 2.52 | 2.04 | 0.21 | 0.00% |
| u4500 | 3236（84.62%） | 2862（74.84%） | 751（64.30%） | 6849（77.69%） | 2.56 | 2.14 | 0.24 | 0.00% |
| u5000 | 3268（85.46%） | 2877（75.24%） | 756（64.73%） | 6901（78.28%） | 2.24 | 1.80 | 0.20 | 0.00% |
| **u5500（`best.pt`）** | **3328（87.03%）** | **2909（76.07%）** | 762（65.24%） | **6999（79.39%）** | 2.57 | 2.12 | 0.21 | 0.00% |
| **u6000（末轮）** | 3326（86.98%） | 2882（75.37%） | **775（66.35%）** | 6983（79.21%） | **2.34** | **1.90** | 0.21 | 0.00% |

按 1,102 组卡档配对，`u5500` 对 `u4000` 为 223 胜 / 705 平 / 174 负（净 `+118` 局），`u6000` 对 `u4000` 为 234 胜 / 703 平 / 165 负（净 `+102` 局）。分作品（u4000 → u5500 → u6000）：TH15 提升最大（`981 → 1041 → 1054/1800`，`+73`）、TH16（`1204 → 1244 → 1241/1528`，`+37`）、TH06（`2009 → 2023 → 2018/2136`，`+9`）、TH18（`1258 → 1272 → 1265/1616`，`+7`）、TH14 略回落（`1429 → 1419 → 1405/1736`，`-24`）。分段落类型：正式符卡 `+64`（`65.29% → 68.22%`）、非符 `+32`（`83.15% → 84.63%`）、道中 `+6`（`81.82% → 81.95%`）。至 u5500–u6000 区间收益已明显趋缓；`u6000` 比 `u5500` 少 16 局但换向更低且 Extra 与正式符卡更高。

### 目标指引（`follow`）遵从能力评测

2026-11-28，在 CPU FP32 贪心 + 训练运动闸 + `seed = 12345` 下对比 `mixed-u4000`、`mixed-u5500`、`mixed-u6000` 与纯自由 `free-u4000`：

1. **无弹空场（`example_calm`，`hold6` 6 帧决策窗口，8 局）**：远端单点 `(-100, 280)`（距出生点 144 px）三份 `mixed` 权重均 8/8 在中位 **28.0 帧**（最大 29 帧）进入 24 px 圈，全段 `in_r = 91.0%`，到位后 `0/360（0.0%）` 移动，终距 `11.59 px`；连续 3 路点每 2 秒跳变（`(-110,280) → (+110,320) → (0,400)`）三段均 8/8 到位（`u6000` 中位 `30.0 / 46.5 / 27.5` 帧）。`free-u4000` 对前两远点均 0/8 无响应。
2. **实战弹幕（20 张五作快速代表卡 × Hard × 8 局 = 160 局）**：

| 模型 | `follow_player_v1`（自由） | `boss_or_free_v1`（部署推荐） | `under_boss_v1`（恒追 Boss） | `follow_gentle_v1`（温和跟点） | `lower_half_uniform_v1`（强随机跟点） |
|---|---:|---:|---:|---:|---:|
| `mixed-u4000` | 78.1%（99.9% / 2.30/s） | 83.8%（65.2% / 2.76/s） | 85.6%（37.0% / 2.79/s） | 80.6%（19.9% / 431.4f） | 78.1%（17.8% / 488.5f） |
| `mixed-u5500` | 82.5%（99.9% / 2.46/s） | 81.2%（71.6% / 2.45/s） | 83.1%（44.5% / 2.47/s） | 79.4%（24.4% / 376.1f） | — |
| **`mixed-u6000`** | **85.0%（99.9% / 2.32/s）** | **85.0%（71.8% / 2.42/s）** | **83.8%（43.4% / 2.41/s）** | **82.5%（25.0% / 389.5f）** | **80.0%（18.3% / 486.3f）** |
| `free-u4000`（对照） | 80.0%（99.9% / 2.57/s） | — | 60.0%（10.8% / 3.48/s） | — | 53.1%（2.7% / 300.0f） |

括号内依次为 `in_r`（24 px 圈内时间占比）与换向/s（后两列为中位到位帧数）。续训 2000 轮不仅未遗忘指引，反而把实战 `boss_or_free` / `under_boss` / `follow_gentle` 的在圈占比分别提高 `+6.6 / +6.4 / +5.1pp`，同时降低换向频率。该阶段模型表现为**“空场秒到、低密追 Boss 实用、高密保命优先绝不硬穿弹幕的软指引”**；在弹幕中强行远距随机换点仍有较长到位延迟（因训练 `follow` 占比 15%、刷新间隔 6–12s，且 `death=10 / segment_survived=10` 远高于 `hold=0.01/帧`）。

随后已将 `hold6-mixed` u6000 按图版本 11 导出自检（`logits` 最大偏差 `7.63e-6`）并打包为 [TH06NC u6000 安装包](../../dist/th06nc-ai-hold6-mixed-u6000.zip)（[模型清单](../../dist/hold6-mixed-u6000.manifest.json) · [发布报告](../../dist/th06nc-ai-hold6-mixed-u6000.release.json)），待 Windows 实机验证。

[free u4000 权重](../../runs/research/hold6-q12-u4000/free-job/received/09fde21a8f799605/latest/checkpoints/u4000.pt) · [free 全池评测](../../runs/research/hold6-q12-u4000/free-job/received/09fde21a8f799605/latest/eval/4000.json) · [mixed u4000 权重](../../runs/research/hold6-q12-u4000/mixed-job/received/b337aeebafa5c0ee/latest/checkpoints/u4000.pt) · [mixed u5500/u6000 权重目录](../../runs/research/hold6-q12-u6000/mixed-job/received/0efd9b54628d03f9/latest/checkpoints/) · [mixed u6000 全池评测](../../runs/research/hold6-q12-u6000/mixed-job/received/0efd9b54628d03f9/latest/eval/6000.json) · [六卡与空场汇总](../../runs/research/hold6-q12-u4000/smoothness-6cards.json) · [目标指引评测目录](../../runs/research/hold6-q12-u6000/follow-eval/) · [GRU 与边缘残弹探针](../../runs/research/hold6-q12-u6000/edge-bullets-follow-probe.json)

### hold6-mixed readout null u4000

2026-11-29 核对。两臂均为 seed 1，自零训练至 u4000，唯一配置差异为 `model.readout_null=true`。新模型[权重与全池评测](../../runs/research/hold6-readout-null/mixed-job/received/05f2e5e8fc8e4d56/latest/)已回收。[旧 u4000 全池评测](../../runs/research/hold6-q12-u4000/mixed-job/received/b337aeebafa5c0ee/latest/eval/4000.json)

- **全池自由走位**：6881 → 6896 / 8816（78.05% → 78.22%）。Hard 训练卡 3170 → 3161 / 3720，Hard 留出 101 → 101 / 104，Lunatic 2849 → 2863 / 3824，Extra 761 → 771 / 1168。换向 2.52 → 2.69 次/秒，新按键 2.04 → 2.61 次/秒，Shift 0.21 → 0.89 次/秒，两臂 ≤3 帧移动段均为零。单种子全池差值不足以判断总体能力提升。
- **远角残弹**：固定出生点、目标、运动闸序列和 294 帧观测窗，两路输入均保留，正常携带 GRU 状态。持续呈现速度朝外的单弹时，旧模型未到位，新模型第 35 帧进入 24 px 圈（全段在圈 33.3%，末距 49.4 px）；各自空场为 71 / 35 帧。让弹移动直至离屏时，旧 / 新分别在第 74 / 35 帧进入圈。合成弹只进入观测，不产生碰撞。[旧探针](../../runs/research/hold6-readout-null/probe-old-u4000.json) · [新探针](../../runs/research/hold6-readout-null/probe-null-u4000.json)
- **同权重干预**：只在有真实 token 时屏蔽 null key，保留全部权重、全空路径和 GRU 状态传递。新模型在同一持续远弹场景变为 64 帧到位、13.9% 在圈。该场景中推理时使用 null 对结果有贡献；屏蔽后仍能到位。[干预结果和初始各头权重](../../runs/research/hold6-readout-null/probe-null-u4000-masked.json)

真实卡复评沿用旧实验的 20 张卡、Hard、每卡 8 局、CPU FP32、贪心和训练运动闸。表内通过数以 160 局计，在圈为 24 px 目标圈内时间占比。

| 目标指引 | 旧 → 新在圈 | 旧 → 新通过局数 |
|---|---:|---:|
| [自由走位](../../runs/research/hold6-readout-null/null-u4000__follow_player_v1.json) | 99.9% → 99.9% | 125 → 120 |
| [追 Boss / 自由](../../runs/research/hold6-readout-null/null-u4000__boss_or_free_v1.json) | 65.2% → 72.5% | 134 → 128 |
| [恒追 Boss](../../runs/research/hold6-readout-null/null-u4000__under_boss_v1.json) | 37.0% → 42.8% | 137 → 127 |
| [温和跟点](../../runs/research/hold6-readout-null/null-u4000__follow_gentle_v1.json) | 19.8% → 29.3% | 129 → 125 |
| [下半场随机跟点](../../runs/research/hold6-readout-null/null-u4000__lower_half_uniform_v1.json) | 17.8% → 27.7% | 125 → 123 |

温和、下半场随机跟点的到位时间指标分别从 431.4 降至 333.9 帧、从 488.5 降至 406.2 帧。四个有外部目标的模式都提高了在圈时间，各模式的小样本通过数均回落。[旧模型同场结果](../../runs/research/hold6-q12-u6000/follow-eval/)

**方向与真实退场事件。** 同一右上角残弹、六个左右对称目标，空场两臂都达到 6/6，持续显示残弹时旧 0/6、新 3/6；新模型只到达三个左侧点。把弹与速度镜像到左上角，复查 y=260 的两个目标，依然只到达左侧点。[目标与镜像复测](../../runs/research/hold6-readout-null/target-sweep-u4000.json)

另取 10 张真实 Hard 道中卡 × 4 局，用左右交替目标记录近弹退场后只余飞离弹的时段。每个决策检查过去 120 帧内曾有边缘距离 ≤64 px 的弹，当前只剩 1–32 颗边缘距离 ≥96 px 且径向飞离的弹，无激光或近敌。旧、新各观察到 27、17 次从圈外开始的事件，残弹仍在时进圈分别为 0、2 次。新模型的两例均在 TH18 同一张卡，分别用 18、6 帧。事件开始时距目标的中位数为 200.9、116.4 px，两个模型走出不同轨迹，事件不能逐次配对。该批通过为 39/40、40/40。[诊断脚本](../../runs/research/hold6-readout-null/real-wave-recovery.py) · [逐局事件](../../runs/research/hold6-readout-null/real-wave-recovery.json)

**Shift 切换间隔小测（2026-11-29）。** 在上述 20 卡 Hard 自由走位评测上逐世界帧记录请求和执行按钮，两臂各 160 个完整首局，复现原通过数及 Shift 频次。频次先逐局除以时长，再取均值。旧 / null 实际切换为 0.153 / 0.688 次/秒，低速时间占比为 75.6% / 76.7%。将切换归入与上一次切换相距的帧数，≤8 帧贡献频次增量的 63.9%，≤12 帧累计贡献 72.7%。完整低速段时长中位数由 48 降至 7 帧，完整松键段由 14 降至 8 帧；首尾未闭合区间不计。连续三个以上间隔均 ≤8 帧的按放串出现在旧 8/160 局、新 61/160 局。新模型请求 3353 次、实际切换 3350 次，策略已在请求端产生短间隔。单种子，未测单次切换对生存的因果影响。[逐局区间与汇总](../../runs/research/hold6-readout-null/shift-intervals-u4000.json)

### CNN 合并臂 u4000

2026-11-29 回收 Magnus B2 作业 `5d17799274cd22d1`。从零训练 980,883,084 个世界帧，u4000 为全池最佳。最终归档内末轮、best、latest 权重及八份评测 JSON 已与接收快照核对。相对于同种子 null-only u4000，本臂同时修改 GRU 门内 LayerNorm、快速 Shift 反切奖励及意图采样（free/anchor/follow 为 60%/15%/25%）。[权重与八轮评测](../../runs/research/hold6-null-ln-quickshift/mixed-job/received/5d17799274cd22d1/latest/) · [最终归档](../../runs/research/hold6-null-ln-quickshift/mixed-job/result.tar.gz)

| 更新 | 通过 / 8816 | 实际 Shift 次/秒 |
|---|---:|---:|
| u500 | 3764 | 0.171 |
| u1000 | 5209 | 0.199 |
| u1500 | 5847 | 0.148 |
| u2000 | 6195 | 0.150 |
| u2500 | 6384 | 0.145 |
| u3000 | 6636 | 0.133 |
| u3500 | 6829 | 0.122 |
| u4000 | 6956 | 0.114 |

- **全池自由走位**：末轮 6956/8816（78.90%），null-only 为 6896/8816（78.22%）。Hard 训练卡 3192/3720（+31），留出 102/104（+1）；Lunatic 2894/3824（+31），Extra 768/1168（−3）。TH15 多过 40 局，占 60 局净增量的三分之二。方向变化 2.695 → 2.675 次/秒，实际 Shift 切换 0.890 → 0.114 次/秒。
- **20 卡 Hard 自由走位，160 首局**：实际 Shift 频次 0.688 → 0.053 次/秒，低速帧占比（逐局均值）76.66% → 99.83%；出现连续 ≥4 次切换、相邻均 ≤8 帧的局数 61 → 1。通过 120 → 128 局。该小测中大部分时间保持低速。[逐局按键及统计](../../runs/research/hold6-null-ln-quickshift/shift-intervals-u4000.json)
- **GRU 饱和**：同两张 Hard 卡，候选状态分量绝对值 >0.99 的比例从 43.01% 降至 2.91%，实际隐状态分量从 40.32% 降至 2.16%。两权重各自闭环运行，有效决策分别为 2025、1699 次。[新臂探针](../../runs/research/hold6-null-ln-quickshift/gates-cnn-u4000.json) · [null-only](../../runs/research/hold6-null-ln-quickshift/gates-null-only-u4000.json)
- **无弹与稀疏残弹跟点**：同一组六个单点，294 帧内空场从 6/6 降至 1/6，持续显示远角离场弹从 3/6 降至 0/6。另用静场夹具的 12 路点协议，每段 180 帧、8 个环境，自然携带隐状态的到位数由 96/96 降至 0/96，换点时清零后新臂仍为 0/96。[六点复评](../../runs/research/hold6-null-ln-quickshift/target-sweep-cnn-u4000.json) · [12 路点复评](../../runs/research/hold6-null-ln-quickshift/calm-12wp-u4000.json)

实战外部指引沿用 null-only 的 20 张 Hard 代表卡、每种 160 个首局、CPU FP32、贪心、seed 12345 和训练运动闸。目标圈半径 24 px。

| 意图 | null-only → 新臂在圈时间 | null-only → 新臂通过局数 |
|---|---:|---:|
| [追 Boss / 自由](../../runs/research/hold6-null-ln-quickshift/cnn-u4000__boss_or_free_v1.json) | 72.5% → 56.7% | 128 → 130 |
| [恒追 Boss](../../runs/research/hold6-null-ln-quickshift/cnn-u4000__under_boss_v1.json) | 42.8% → 27.6% | 127 → 131 |
| [温和跟点](../../runs/research/hold6-null-ln-quickshift/cnn-u4000__follow_gentle_v1.json) | 29.3% → 7.0% | 125 → 130 |
| [下半场随机跟点](../../runs/research/hold6-null-ln-quickshift/cnn-u4000__lower_half_uniform_v1.json) | 27.7% → 2.9% | 123 → 123 |

### CNN 关闭 quick_shift 的单变量消融

同 seed 1，从零到 u4000。复用上一节 CNN 合并臂输入包，只把 `quick_shift` 从 −0.01 设为 0，保留 GRU 门内 LayerNorm、60/15/25 意图配比、死亡率课程和普通 Shift 切换成本。作业 `043236db70f1def1` 已完成。[配置](../../configs/exp-killable-hard-gru128-hold6-q12-mixed-null-ln-noquickshift-u4000.toml) · [权重、训练日志与八轮评测](../../runs/research/hold6-null-ln-noquickshift/mixed-job/received/043236db70f1def1/latest/) · [最终归档](../../runs/research/hold6-null-ln-noquickshift/mixed-job/result.tar.gz)

| u4000 指标 | 开 quick_shift | 关 quick_shift |
|---|---:|---:|
| 自由走位全池通过 | 6956/8816 | 6940/8816 |
| Hard 训练卡 / 留出卡通过 | 3192/3720 · 102/104 | 3165/3720 · 101/104 |
| Lunatic / Extra 通过 | 2894/3824 · 768/1168 | 2919/3824 · 755/1168 |
| 20 卡 Hard，实战跟点在圈时间 | 2.90% | 4.91% |
| 同组自由走位低速时间 | 99.83% | 99.43% |
| 实际 Shift 切换次数/秒，连续快速按放局数 | 0.053 · 1/160 | 0.093 · 3/160 |
| 六个独立目标到位，空场 / 固定远角残弹 | 1/6 · 0/6 | 0/6 · 0/6 |
| [静场 12 路点到位，自然携带隐状态](../../runs/research/hold6-null-ln-noquickshift/calm-12wp-u4000.json) | 0/96 | 0/96 |

按每个检查点前 200 次更新内结束的 follow 局等权统计，开／关在 u2000 的平均在圈时间为 3.01%／3.20%，u4000 为 3.01%／3.22%。取消额外反切成本后，实战跟点略有改善，仍持续低速，空场导航未恢复。[实战跟点](../../runs/research/hold6-null-ln-noquickshift/u4000__lower_half_uniform_v1.json) · [逐局按键](../../runs/research/hold6-null-ln-noquickshift/shift-intervals-u4000.json) · [六点复评](../../runs/research/hold6-null-ln-noquickshift/target-sweep-u4000.json)

### 正下方固定圈与 GRU 状态干预

三个 u4000 权重使用相同空场、自机起点 (0,384)、固定目标 (0,428)、训练运动闸、CPU FP32 贪心及 16 个配对副本。600 世界帧内首次距圆心小于 24 px 即成功。旧 null-only 16/16，第 5–7 帧进圈；带门内 LayerNorm 和新配比的 CNN 开／关 quick_shift 均为 0/16，最近距离均为起始的 44 px。强制低速向下时 16/16 在第 8–13 帧进圈。分别在每步清除上一时刻隐状态、或在动作头处屏蔽整个 GRU 输出，三个权重的到达数均未改变。

固定自机和零初态、只将目标放到同距离的上、下、左、右四个位置时，旧模型的首步分别为向上、向下、左上、右上快移；开 quick_shift 的新臂四次都选低速静止，关 quick_shift 的新臂四次都选低速左上。关 quick_shift 时屏蔽 GRU 输出后四次都选低速静止。模型输入核对显示仅四维 cond 改变。因而在该夹具中，GRU 会影响具体动作，但仅删除历史或屏蔽 GRU 输出均无法恢复跟点；门内归一化与意图配比对训练过程的影响仍待分离。[可复跑脚本](../../runs/research/hold6-null-ln-noquickshift/fixed-circle-probe.py) · [逐副本与动作头分支结果](../../runs/research/hold6-null-ln-noquickshift/fixed-circle-u4000.json)

### 目标有效位 CNN 从 u2000 续训至 u6000

作业 `34622aeea39485ad` 已完成并回收。沿用 GRU 门内 LayerNorm、`quick_shift=0` 和 60/15/25 意图配比。从 `d3814777f4c36ed6` 的 u2000 恢复权重、Adam 与课程统计，到 u6000 共 1,471,536,057 个世界帧。归档内末轮、latest、best 及 12 份评测 JSON 与已回收快照逐份一致；best 对应 u6000。[权重](../../runs/research/hold6-targetvalid-ln-noquickshift-u6000/mixed-job/received/34622aeea39485ad/latest/checkpoints/u6000.pt) · [全池评测](../../runs/research/hold6-targetvalid-ln-noquickshift-u6000/mixed-job/received/34622aeea39485ad/latest/eval/6000.json) · [最终归档](../../runs/research/hold6-targetvalid-ln-noquickshift-u6000/mixed-job/result.tar.gz)

| 同协议指标 | u2000 | u6000 |
|---|---:|---:|
| 自由走位全池通过 | 5979/8816 | 7056/8816 |
| Hard 训练卡 / 留出卡 | 2838/3720 · 93/104 | 3254/3720 · 99/104 |
| Lunatic / Extra | 2402/3824 · 646/1168 | 2962/3824 · 741/1168 |
| 20 卡 Hard 随机跟点：在圈时间 / 通过数 | 47.63% · 105/160 | 57.93% · 116/160 |
| 同组自由走位：实际 Shift 次数/秒 / 低速时间 | 0.477 · 92.59% | 0.395 · 87.95% |
| 同组自由走位：出现连续快速按放的局数 | 22/160 | 19/160 |
| 正下方固定圈：首次到达 | 16/16，第 13–16 帧 | 16/16，第 9–14 帧 |

20 卡评测沿用 CPU FP32、贪心、seed 12345 和训练运动闸；快速按放沿用连续至少 4 次切换、相邻间隔最多 8 个世界帧的定义。[随机跟点](../../runs/research/hold6-targetvalid-ln-noquickshift-u6000/u6000__lower_half_uniform_v1.json) · [自由走位按键](../../runs/research/hold6-targetvalid-ln-noquickshift-u6000/shift-intervals-u6000.json) · [固定圈](../../runs/research/hold6-targetvalid-ln-noquickshift-u6000/fixed-circle-u6000.json)

### 2.0 秒窗口 + 放宽 GAE 衰减（`4096×20`, `gae_lambda=0.98`）u2000 对照

2026-11-30 完成并回收 Magnus B2 作业 `04c72a4994a99f07`（1× A100 / 24 CPU / 48G RAM，`env.threads = 22`）。在有效位 CNN 基线（`target_valid=true`, `readout_null=true`, `gru_layer_norm=true`, `quick_shift=0`, seed 1）上从零训练至 u2000（980,796,951 世界帧，耗时 2h29m，稳态吞吐 128.2k 帧/秒，峰值预留显存 5.36 GiB）。将窗口由 `4096×10`（1.0 s）扩至 `4096×20`（2.0 s），同步调整 `gae_lambda = 0.98`（10 Hz 每决策步 `0.98^6 = 0.886`）、`num_minibatches = 16`（单 mb 保持 5,120 决策）、`update_epochs = 3`（每更新 48 次 Adam 步）、`curriculum.interval = 10` 及 `lr_schedule_updates = 3000`。[配置](../../configs/exp-killable-hard-gru128-hold6-q12-mixed-null-targetvalid-ln-noquickshift-s20-lam98-u2000.toml) · [权重与八轮评测](../../runs/research/hold6-targetvalid-ln-s20-lam98-u2000/mixed-job/received/04c72a4994a99f07/latest/) · [最终归档](../../runs/research/hold6-targetvalid-ln-s20-lam98-u2000/mixed-job/result.tar.gz)

| 模拟世界帧 | 新臂 (`s20-lam98`) | 全池 /8816 | Hard /3824 | Lunatic /3824 | Extra /1168 | 基线 (`s10-lam95`) | 基线全池 /8816 | 差值 |
|---:|---|---:|---:|---:|---:|---|---:|---:|
| ~122M | u250 | 3560 (40.38%) | 1873 | 1349 | 338 | u500 | 4041 (45.84%) | −481 |
| ~245M | u500 | 4894 (55.51%) | 2425 | 1947 | 522 | u1000 | 5324 (60.39%) | −430 |
| ~368M | u750 | 5441 (61.72%) | 2667 | 2178 | 596 | u1500 | 5728 (64.97%) | −287 |
| ~490M | u1000 | 5605 (63.58%) | 2732 | 2278 | 595 | u2000 | 5979 (67.82%) | −374 |
| ~612M | u1250 | 5803 (65.82%) | 2829 | 2375 | 599 | u2500 | 6199 (70.32%) | −396 |
| ~735M | u1500 | 6217 (70.52%) | 3019 | 2533 | 665 | u3000 | 6556 (74.36%) | −339 |
| ~858M | u1750 | 6247 (70.86%) | 3045 | 2567 | 635 | u3500 | 6628 (75.18%) | −381 |
| ~980M | u2000 | 6336 (71.87%) | 3062 | 2592 | 682 | u4000 | 6787 (76.99%) | −451 |

- **同帧与同优化步对照**：同世界帧（980M）落后基线 u4000 共 **451 局（−5.12 pp）**；按相同 Adam 梯度步数（96k 步，新 u2000 对基线 u3000 = 6556/8816）仍落后 **220 局（−2.50 pp）**，五作及道中／非符／符卡均低于基线（TH15 差最多 −74 局；Hard 破冰 4 张基线 u4000 为 0% 的卡：`th15_s3_w09`, `th16_s5_w03`, `th18_s5_b2`, `th18_s5_b4`）。全池换向 2.54/s、`seg≤3 = 0.00%`，实际 Shift 切换升至 0.66/s（基线 u4000 为 0.35/s）。
- **20 卡 Hard 随机跟点（`lower_half_uniform_v1`，160 局 CPU FP32）**：通过 **111/160（69.4%）**、在圈时间 **54.86%**、中位到位 **195.6 帧**（基线 u2000 为 105/160 · 47.63% · 271.4 帧）。[随机跟点结果](../../runs/research/hold6-targetvalid-ln-s20-lam98-u2000/u2000__lower_half_uniform_v1.json)
- **归因**：训练中 `approx_kl`（0.0085–0.0136）与 `clipfrac`（0.088–0.143）平稳，未见隐状态发散；主要代价来自两处叠加：（1）`gae_lambda = 0.98` 明显放大回报与优势方差，导致 `v_loss` 全程高出 60%–75%（后期 0.405 vs 0.255）、`explained_variance` 降低 ~0.05（0.806 vs 0.855）、策略熵全程高出 +0.34（0.942 vs 0.599）难以收紧；（2）每世界帧 Adam 步数减少 25% 且 `lr_schedule_updates = 3000` 尚未退完。不续训该臂，转用严格单变量对照 `2048×20, gae_lambda = 0.95` 单独验证 2.0 秒 GRU BPTT 效果，后续结果见[下一步](../next-steps.md)。

### 4096×20 续训至 u6000

2026-12-01，作业 `b3e7abfb9179194c` 从 `6a843210fc92fe07` 的 u4000 完整快照续训至 u6000。配置维持 4096 个环境、20 步 rollout 和 GAE λ=0.95。末轮全池通过 7436/8816（84.35%），比首段末轮多 55 局。Hard 3468/3824、Lunatic 3136/3824、Extra 832/1168。快照与结果包均已回收并通过最终核验。[续训配置](../../configs/exp-killable-hard-gru128-hold6-q12-mixed-null-targetvalid-ln-noquickshift-s20-lam95-u6000.toml) · [回收状态](../../runs/research/hold6-targetvalid-ln-s20-lam95-u6000/status.json)

20 卡 Hard 随机跟点复评通过 131/160，在圈率 58.58%，中位到位 155.25 帧。该项与上段的自由走位全池评测分别统计。[逐卡与汇总](../../runs/research/hold6-targetvalid-ln-s20-lam95-u6000/u6000__lower_half_uniform_v1.json)
