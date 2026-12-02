# 当前研究进展

最后核对 2026-11-29。**10 Hz 无点按（`hold6` / 18 动作）+ 激进快速换向（`quick_frames=12, key_press=-0.003, quick_change=-0.01`）双臂 u4000 对照及 `hold6-mixed` 续训至 u6000 均已完成并回收，完成空场与实战 5 意图 `follow` 遵从评测，并已将 `hold6-mixed` u6000 按图版本 11 导出打包为 TH06NC x64 插件包（含目标指引），待 Windows 实机检验**。跨阶段的架构、训练卡池、能力及操作频率见[模型沿革与 16 份权重复测](experiments/control-evolution.md)。

## 下一阶段的研究问题

优先降低不必要的高频操作（区分“空场/低压闲不住”和“弹幕中 ≤8 帧连续反打”两类现象）。比较时允许小幅通过率差异，保留同频同更新数的能力对照，再由用户决定新的训练预算或部署权重。六张 TH06 卡上，P2 CNN u2000 是兼顾通过与平滑的参照，强请求 B u3500 是较少换向的参照。后续同时看实际方向与 Shift 变化、同向停后再起、5–8 帧的连续局部往返、代表卡的 HP 击破／收符／时限结束，以及完整首局的通过和死亡。Hard 训练档（含留出卡）、Lunatic 与 Extra 升档分列。[复测口径与权重](experiments/control-evolution.md#16-份权重的六卡同场复测)

### 阶段结果：10 Hz 无点按 `hold6` + 激进 `quick_change` 双臂 u4000 与 `mixed` 续训 u6000

2026-11-28 完成（各 `B2` / `1× A100` / `24 CPU` / `48G RAM`，`env.threads = 22`，详情见[实验记录](experiments/mq4.md#10-hz-无点按hold6与激进快速换向u4000)）：
- **纯 free 臂 u4000**（Job `09fde21a8f799605`，[配置](../configs/exp-killable-hard-gru128-hold6-q12-free-u4000.toml)）：u4000 全池 **6791/8816（77.03%）**（Hard 3241 / Lunatic 2808 / Extra 742），全池换向 **2.93 次/秒**，`seg≤3 = 0.00%`；六卡 47/48、方向变化 2.40 次/秒、≤8 帧 2D 往返 **0.00%**、空场移动 48/2400 帧；24 CPU 稳态吞吐 146.9k 帧/秒。
- **混合 B1 臂 u4000**（Job `b337aeebafa5c0ee`，[配置](../configs/exp-killable-hard-gru128-hold6-q12-mixed-u4000.toml)）：u4000 全池 **6881/8816（78.05%）**（Hard 3271 / Lunatic 2849 / Extra 761），全池换向 **2.52 次/秒**、`seg≤3 = 0.00%`；六卡 45/48、方向变化 2.43 次/秒、≤8 帧 2D 往返 **0.00%**、空场移动 48/2400 帧；24 CPU 稳态吞吐 126.5k 帧/秒。
- **混合 B1 臂续训至 u6000**（Job `0efd9b54628d03f9`，[配置](../configs/exp-killable-hard-gru128-hold6-q12-mixed-u6000.toml)，从 `b337aeebafa5c0ee` u4000 继承权重/Adam/RNG/课程，首步 `lr = 3e-5` 线性衰减至 0，稳态吞吐 130.0k 帧/秒）：全池最佳 **u5500 为 6999/8816（79.39%，+118 局）**，末轮 **u6000 为 6983/8816（79.21%，+102 局）**（Hard 3326 / Lunatic 2882 / Extra 775），增量主要来自 TH15（+73 局）、TH16（+37 局）与正式符卡（+64 局），且全池换向进一步降至 **2.34 次/秒**（新按键 1.90/s、Shift 0.21/s、`seg≤3 = 0.00%`）。
- **目标指引（`follow`）遵从实测**：空场 `hold6` 6 帧窗口下远端单点 `(-100, 280)` 8/8 在 **28 帧**内到位、到位后 `0/360 (0.0%)` 多余移动，3 路点连续切换全部 8/8 跟上；实战 20 张五作代表卡 Hard（160 局，CPU FP32）上，`mixed-u6000` 相比 `u4000` 遵从度继续提升，`boss_or_free_v1` 达 **85.0% 通过 / 71.8% 在圈**、`under_boss_v1` 达 **83.8% 通过 / 43.4% 在圈**（换向 2.41–2.42/s），但在弹幕中强行远距随机换点（`follow_gentle_v1` / `lower_half_uniform_v1`）呈“保命优先的软指引”（25.0% / 18.3% 在圈，中位到位 389.5 / 486.3 帧，通过率 82.5% / 80.0%）；对比 `free-u4000` 一旦给外部目标即 OOD 掉分至 53.1%–60.0%。

阶段判断：u4000 双臂均为单种子、~1pp 差值属单种子涨落；续训 2000 轮对 `hold6-mixed` 带来稳定正向收益且操作更平滑、目标指引增强，至 u5500–u6000 区间增长趋缓。**取消 1–3 帧点按 + `quick_frames = 12` + `-0.003/-0.01` + 旧运动闸**已明确把高频抽搐压至 `0.00%` 且维持接近 80% 的全池通关能力。`hold6-mixed` u6000 已按图版本 11 导出自检（PyTorch/ORT `logits` 最大偏差 `7.63e-6`）并打包为 TH06NC x64 安装包（[u6000 安装包](../dist/th06nc-ai-hold6-mixed-u6000.zip) · [模型清单](../dist/hold6-mixed-u6000.manifest.json) · [发布清单](../dist/th06nc-ai-hold6-mixed-u6000.release.json)，旧包 [u4000 安装包](../dist/th06nc-ai-hold6-mixed-u4000.zip) 保留），待 Windows 实机检验走位手感、BYPASS 追敌与鼠标目标指引后，再决定下一轮训练改动。

### 新定位的结构性问题与下一阶段候选方案（2026-11-28 探针实锤）

围绕 TH06NC 实机反馈“旧弹幕飞向边缘、自机周围很空时仍失去目标追踪”以及长路径 GRU 状态漂移，对 `hold6-mixed` u6000 完成了三组因果探针（[GRU 隐状态探针](../runs/research/hold6-q12-u6000/rnn-follow-probe.json) · [空→满→空探针](../runs/research/hold6-q12-u6000/empty-full-empty-probe.py) · [边缘残弹探针](../runs/research/hold6-q12-u6000/edge-bullets-follow-probe.json)）：

1. **readout null 单变量 u4000 已完成。持续远弹下恢复进圈，实战跟点更紧，Shift 切换增加。**
   - 旧 u6000 在空场 16/16 到位，中位 34.5 帧。每次决策都在同一位置注入一颗初距 383 px、速度朝外的弹，零隐状态与战斗隐状态下都为 0/16。旧探针的静止动作编号有误，以实际位置和是否到位为准。
   - [分支交叉探针](../tools/probe_readout_null.py)在无敌人的引擎空场上固定目标、初始状态与运动闸随机序列，分别保留单弹 token、密度图或两者。持续注入时，[旧 u4000](../runs/research/hold6-readout-null/probe-old-u4000.json) 与[旧 u6000](../runs/research/hold6-readout-null/probe-old-u6000.json) 都只需单弹 token 就会改掉首步左上快移，294 帧内未到位。仅保留密度图分别在 71、35 帧到位，与各自空场相同。让同一颗弹移动并离屏时，两路输入都保留的到位时间分别为 74、44 帧。每一条件使用同一配对起点，合成弹只进入观测。
   - [null-only 配置](../configs/exp-killable-hard-gru128-hold6-q12-mixed-null-u4000.toml)从零训练至 u4000，与历史 mixed-u4000 的完整配置仅差 `model.readout_null=true`。联合自注意力之后，每个 readout 头多一个零初始化的可学习 key 和固定零 value。所有查询都能给 null 分配权重，空场也沿用同一读取路径。Magnus B2 作业 `05f2e5e8fc8e4d56` 已完成并回收。全池 6896/8816，比同更新数基线多 15 局；持续远弹复现从 294 帧未到位改善到第 35 帧进圈，但全段只在圈内 33.3%。[结果与实战跟点对照](experiments/mq4.md#hold6-mixed-readout-null-u4000) [作业与回收状态](../runs/research/hold6-readout-null/status.json)
   - 同更新数复评命令为 `.venv/bin/python tools/probe_readout_null.py CHECKPOINT --out RESULT.json`。先看弹仍可见时能否进入 24 px 目标圈，以及飞离弹与反向来弹的响应差异；再用真实波次检查残弹退场后恢复跟点的时延和来弹时的死亡。照旧分列 Hard、Lunatic、Extra 全池通过率及操作频率。[固定场景注意力工具](../tools/inspect_mq_attention.py)可逐头、逐查询读取 `@null` 的权重。
2. **长路径 GRU 状态与 Shift 快速反切：CNN 合并臂已完成 u4000 并回收，作业 `5d17799274cd22d1`。[训练及回收状态](../runs/research/hold6-null-ln-quickshift/status.json)**
   - 旧 `mixed-u6000` 在空场 12 路点的第 10 段 0/8 到位，换目标时清零隐状态后恢复到 8/8。实战 64 局中，30 s 后的在圈占比从 1.6% 提至 4.3%。这些观测支持历史状态影响跟点，门的饱和与卡死之间仍需检验。
   - `null-only u4000` 在两张 Hard 符卡、每卡 4 局的 2,025 次有效决策中，43.0% 的候选状态分量、40.3% 的隐状态分量绝对值超过 0.99；更新门低于 0.01 和高于 0.99 的占比分别为 35.3% 和 0.93%。旧作业 4,000 条更新日志的裁剪前梯度范数均有限，中位 2.70、最大 8.31。[实战门统计](../runs/research/hold6-null-ln-quickshift/gates-null-only-u4000.json) · [同口径复测脚本](../runs/research/hold6-null-ln-quickshift/gate-probe.py)
   - [合并臂配置](../configs/exp-killable-hard-gru128-hold6-q12-mixed-null-ln-quickshift-u4000.toml)从零训至 u4000，沿用 null-only 的种子、训练日程、动作和 GRU 初始化。训练意图配比为 free 60%、anchor 15%、follow 25%。reset、update、candidate 三路分别在 sigmoid / tanh 前做 128 维可学习仿射 LayerNorm；PPO 沿用原有的 0.5 全局梯度裁剪。额外的 `quick_shift = -0.01` 仅作用于距上一次 Shift 请求切换 ≤12 世界帧的反切，首切豁免，原 `shift_toggle = -0.003` 仍独立计费。
   - 与同更新数 null-only 比较连续短按放的局数（小测基线 61/160）、近弹通过率、跟点在圈率和空场 12 路点到位情况，按同一探针复测饱和比例。CNN u4000 全池 6956/8816，连续快速按放降至 1/160 局，低速占比升至 99.83%，四种外部指引在圈时间均下降；这些结果反映三项改动的整体效果。[最终结果](experiments/mq4.md#cnn-合并臂-u4000)
   - [关闭 quick_shift 的 CNN 消融](../configs/exp-killable-hard-gru128-hold6-q12-mixed-null-ln-noquickshift-u4000.toml)已完成并回收 u4000。20 卡 Hard 实战跟点在圈时间由 2.90% 升至 4.91%，自由走位仍有 99.43% 的时间处于低速。单独撤去快速反切成本未恢复跟点能力。[消融结果](experiments/mq4.md#cnn-关闭-quick_shift-的单变量消融)
   - 两个从零到 u2000 的单变量消融，以 `043236db70f1def1` 的 u2000 为共同对照。两臂使用 seed 1、60/15/25 意图比例、原死亡率课程、`quick_shift=0` 和 4000 更新的线性学习率日程。[目标有效位臂](../configs/exp-killable-hard-gru128-hold6-q12-mixed-null-targetvalid-ln-noquickshift-u2000.toml)保留 GRU 门内 LayerNorm，将无指令编码成全零、有指令时第五位置 1，新增输入列零初始化；Magnus B2 `d3814777f4c36ed6`。[去 LayerNorm 臂](../configs/exp-killable-hard-gru128-hold6-q12-mixed-null-noln-noquickshift-u2000.toml)保留四维目标输入和 GRU，只关闭三道门的归一化；Magnus B2 `e480a2df295dd1ac`。同更新数比较 follow 在圈时间、固定圈首达和自由走位分档通过率。[有效位臂状态](../runs/research/hold6-targetvalid-ln-noquickshift-u2000/status.json) · [去 LayerNorm 臂状态](../runs/research/hold6-noln-noquickshift-u2000/status.json)
   - 有效位臂 u6000 已完成并回收，作业 `34622aeea39485ad`。末轮为全池最佳，7056/8816；20 卡 Hard 随机跟点在圈时间 57.93%，通过 116/160。[续训结果及权重](experiments/mq4.md#目标有效位-cnn-从-u2000-续训至-u6000)
   - **2.0 秒 rollout 窗口 + 放宽 GAE 衰减对照（已完成并回收）**：作业 `04c72a4994a99f07`（[配置](../configs/exp-killable-hard-gru128-hold6-q12-mixed-null-targetvalid-ln-noquickshift-s20-lam98-u2000.toml)，`4096×20`, `gae_lambda=0.98`, `mb=16`, `epochs=3`, `curriculum.interval=10`, `lr_schedule_updates=3000`）已跑完 u2000（980.8M 世界帧，2h29m，稳态 128.2k 帧/s，显存峰值 5.36 GiB）。全池 **6336/8816（71.87%）**，同世界帧落后基线 u4000（6787）451 局、同优化步落后基线 u3000（6556）220 局；20 卡 Hard 随机跟点 111/160（在圈 54.86%、中位 195.6 帧）。归因：`gae_lambda=0.98` 推高回报方差（`v_loss` 0.405 vs 0.255、`EV` 0.806 vs 0.855、策略熵 0.942 vs 0.599）叠加优化步数减少 25%。不续训该臂。[结果与对比](experiments/mq4.md#20-秒窗口--放宽-gae-衰减409620-gae_lambda098u2000-对照) · [作业与回收状态](../runs/research/hold6-targetvalid-ln-s20-lam98-u2000/status.json)
   - **方案 A · 2.0 秒 BPTT 严格单变量对照（已完成并回收）**：作业 `b0e3772c1bfa3b55`（[配置](../configs/exp-killable-hard-gru128-hold6-q12-mixed-null-targetvalid-ln-noquickshift-e2048-s20-u2000.toml)，相对有效位基线仅改 `num_envs=2048, num_steps=20`）已完成 u2000（~490M 帧，显存 4.22 GiB，稳态 98.5k 帧/s）。全池 **6323/8816（71.72%）**，相对基线 u2000（5979/8816）**净胜 +344 局（+3.90 pp）**，三档（Hard +111 / Lunatic +210 / Extra +23）、五作及道中/非符/符卡全胜，`EV` 全程高于基线 ~0.02；20 卡 Hard 随机跟点在圈 53.21%（基线 47.63%）、中位到位 242.5 帧（基线 271.4 帧）、通过 96/160；自由走位换向 2.99/s、Shift 0.82/s 偏高。[作业与回收状态](../runs/research/hold6-targetvalid-ln-e2048-s20-u2000/status.json) · [随机跟点](../runs/research/hold6-targetvalid-ln-e2048-s20-u2000/u2000__lower_half_uniform_v1.json)
   - **`4096×20, gae_lambda=0.95` 大轮次正式训练（u4000 已完成并回收，续训至 u6000 进行中）**：
     - 首段 u4000 作业 `6a843210fc92fe07`（[u4000 配置](../configs/exp-killable-hard-gru128-hold6-q12-mixed-null-targetvalid-ln-noquickshift-s20-lam95-u4000.toml)，`4096×20`, `gae_lambda=0.95`, `mb=16`, `epochs=4`, `curriculum.interval=10`, 32 CPU / `threads=30`）已完成 1.96B 世界帧（末段吞吐 136.1k 帧/s）。末轮 u4000 创 `hold6` 历史最佳：**全池 7381/8816（83.72%，比原基线 u6000 +325 局）**，Hard **3455/3824（90.35%，留出 100/104）**、Lunatic **3104/3824（81.17%）**、Extra **822/1168（70.38%）**；换向 2.58/s、Shift 0.41/s、`seg≤3 = 0.00%`；20 卡 Hard 随机跟点 **119/160（74.4%）· 在圈 61.17% · 中位 163.9 帧**。已导出图 12 ONNX 并打包 [TH06NC x64 u4000 包](../dist/th06nc-ai-hold6-targetvalid-ln-s20-u4000.zip)（360 步连续 GRU 对拍 `0/360` 偏差，待 Windows 实机验收）。[u4000 状态](../runs/research/hold6-targetvalid-ln-s20-lam95-u4000/status.json) · [随机跟点](../runs/research/hold6-targetvalid-ln-s20-lam95-u4000/u4000__lower_half_uniform_v1.json)
     - 续训至 u6000（2026-12-01 已启动）：[u6000 续训配置](../configs/exp-killable-hard-gru128-hold6-q12-mixed-null-targetvalid-ln-noquickshift-s20-lam95-u6000.toml)从 `6a843210fc92fe07` 的 u4000 快照完整恢复权重、Adam、RNG 与课程状态，设置 `total_updates = 6000`, `lr_schedule_updates = 6000`, `learning_rate = 0.00018`（u4001 首步实际 LR = `6e-5`，线性退火至 0，总计 ~2.94B 世界帧）。Magnus B2 作业 `b3e7abfb9179194c`（1× A100 / 32 CPU / 64G RAM）。[续训状态](../runs/research/hold6-targetvalid-ln-s20-lam95-u6000/status.json)


3. **1024 弹全局读取与密度 CNN 的同配置对照。** [全局 GRU 臂](../configs/exp-killable-hard-global-gru128-hold6-q12-mixed-null-ln-quickshift-u4000.toml)从零起训，与 CNN 合并臂同为 hold6、GRU-128 门内 LayerNorm、近场 null、quick_shift 和 60% free / 15% anchor / 25% follow。沿用旧 MQ-Global 的 32 个查询读取 1024 个普通弹槽，与 4 个近场查询经两层自注意力融合，再接同规格 GRU。全局读出保留历史空场规则，仅近场有 null。对比包含远场读出及融合、主干输入宽度的变化。每更新仍为 4096×10 个决策、8 个 minibatch、4 个 epoch；旧全局模型的学习率、课程和权重均不参与初始化。比较同更新数的分档通过、指引遵从、稀疏残弹和 Shift 频次，并记录吞吐及显存。Magnus B2 作业 `825ecc094a706127`，CNN 对照 `5d17799274cd22d1`。[全局臂训练及回收状态](../runs/research/hold6-global1024-ln-quickshift/status.json)

可先用相同动作请求比较一次急转、孤立短按、连续反打在不同运动闸下的实际效果。如果要区分运动闸与奖励的贡献，先固定奖励只换闸，再单独评估重复反向代价。真人输入分布仍待校准。阈值 5／8 只做过旧轨迹覆盖分析，没有训练结果。[执行器交叉重放](../runs/research/quick-window-u6000/wide-jitter-15hz.zip) · [阈值实验](experiments/mq4.md#快速换向奖励阈值对照)

## 15 Hz 保持与点按

标准火力 Hard 可击破路线仍从 [tap4 模板](../configs/exp-killable-hard-gru128-tap4.toml)起步，[hold4](../configs/exp-killable-hard-gru128-hold4.toml)为同频对照。每四个世界帧决策一次，保留逐帧奖励、原随机运动闸与独立 Shift 约束。续训与复评按 checkpoint 自带契约执行。Magnus 打包时显式指定模板、运行名和独立目录。[u4000 分档与走位](experiments/mq4.md#u4000-全池结果) · [正式训练吞吐](perf-baseline.md#15-hz-正式训练吞吐)

### 新运动闸的 15 Hz 与 10 Hz 实验

两组的 34 个动作由八方向的长短按、快慢，以及两种速度下的静止组成。世界按 60 Hz 更新。下列时序为本轮实验配置。

| 方向意图 | 首轮执行规则 |
|---|---|
| 短按 | 从实际起步起，分别以 25%、50%、25% 的概率移动 1、2、3 帧，随后自动松方向。松手的早晚已计入这次抽样。 |
| 连续同向短按 | 两次都执行，中间至少有 1 帧松开方向键。若下一次起步恰好落在前一次的松键帧，顺延到下一帧。 |
| 长按与收尾 | 一次长按持续一个名义决策窗口，15 Hz 为 4 帧，10 Hz 为 6 帧。同向续走时跨窗口保持按下，同向长按接短按时从当前移动再走抽出的 1–3 帧后松开。 |
| 起步、主动松手、换向 | 各次状态切换抽取 0 或 1 帧延迟，各占 50%。一次换向只抽一次，延迟期间沿用原方向。孤立长按受两端延迟影响，15 Hz 实际可走 3–5 帧，10 Hz 为 5–7 帧。 |

[15 Hz 配置](../configs/exp-killable-hard-gru128-intent4.toml) · [10 Hz 配置](../configs/exp-killable-hard-gru128-intent6.toml) · [新运动闸 u6000 成绩与吞吐](experiments/mq4.md#新运动闸-u6000)

### 快速换向奖励的同频对照

15 Hz 将阈值 3 提至 4、10 Hz 将 3 提至 6，两组均从零训到 u6000。12 轮分档、空场与六卡诊断见[实验记录](experiments/mq4.md#快速换向奖励阈值对照)。末轮权重、归档和每组 8,816 局评测已核验。[回收状态](../runs/research/quick-window-u6000/status.json)
