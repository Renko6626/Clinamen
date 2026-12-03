# 当前研究进展

最后核对 2026-12-03。10 Hz 有效位 CNN 的 4096×20 续训已完成并回收，u6000 全池通过 7436/8816；本轮 0.4.17 传输与 PPO 优化已完成 A100 对照。当前关注高频换向和目标指引。TH06NC 导出包仍待 Windows 实机检验。[续训与分档结果](experiments/mq4-hold6.md#409620-续训至-u6000) · [10 Hz 性能基线](perf-baseline.md) · [16 份权重复测](experiments/control-evolution.md)

## 下一阶段的研究问题

优先降低不必要的高频操作（区分“空场/低压闲不住”和“弹幕中 ≤8 帧连续反打”两类现象）。比较时允许小幅通过率差异，保留同频同更新数的能力对照，再由用户决定新的训练预算或部署权重。六张 TH06 卡上，P2 CNN u2000 是兼顾通过与平滑的参照，强请求 B u3500 是较少换向的参照。后续同时看实际方向与 Shift 变化、同向停后再起、5–8 帧的连续局部往返、代表卡的 HP 击破／收符／时限结束，以及完整首局的通过和死亡。Hard 训练档（含留出卡）、Lunatic 与 Extra 升档分列。[复测口径与权重](experiments/control-evolution.md#16-份权重的六卡同场复测)

### 阶段结果：10 Hz 无点按 `hold6` + 激进 `quick_change` 双臂 u4000 与 `mixed` 续训 u6000

同种子 u4000 对照中，free 臂通过 6791/8816，mixed 臂通过 6881/8816，两者的 ≤3 帧方向片段均降至 0%。mixed 续训至 u6000 后通过 6983/8816，全池换向 2.34 次/秒。该版已导出图 11，待 Windows 实机检验追敌和鼠标指引。[双臂分档与操作频率](experiments/mq4-hold6.md#10-hz-无点按hold6与激进快速换向u4000) · [u6000 安装包](../dist/th06nc-ai-hold6-mixed-u6000.zip)

### 残弹、目标指引与训练对照

围绕 TH06NC 实机反馈“旧弹幕飞向边缘、自机周围很空时仍失去目标追踪”以及长路径 GRU 状态漂移，对 `hold6-mixed` u6000 完成了三组因果探针（[GRU 隐状态探针](../runs/research/hold6-q12-u6000/rnn-follow-probe.json) · [空→满→空探针](../runs/research/hold6-q12-u6000/empty-full-empty-probe.py) · [边缘残弹探针](../runs/research/hold6-q12-u6000/edge-bullets-follow-probe.json)）：

- 持续注入远弹时，旧模型在 294 帧内未到目标；加入 readout null 后第 35 帧进圈，但只在圈内停留 33.3% 的时间。仍需在真实波次中分开测量残弹退场后的跟点延迟与新来弹下的死亡。[单变量对照](experiments/mq4-hold6.md#hold6-mixed-readout-null-u4000) · [复评工具](../tools/probe_readout_null.py)
- 合并 GRU 门内 LayerNorm、quick_shift 和训练配比的 u4000，把连续短按放降到 1/160 局，但低速占比升到 99.83%。关闭 quick_shift 单项后跟点仍弱。长路径跟点应继续区分历史状态和当前观测的影响。[合并臂](experiments/mq4-hold6.md#cnn-合并臂-u4000) · [关闭 quick_shift 消融](experiments/mq4-hold6.md#cnn-关闭-quick_shift-的单变量消融)

后续对照均已完成：

- 两个从零到 u2000 的单变量消融均已完成并回收，以 `043236db70f1def1` 的 u2000 为共同对照。两臂使用 seed 1、60/15/25 意图比例、原死亡率课程、`quick_shift=0` 和 4000 更新的线性学习率日程。[目标有效位臂](../configs/exp-killable-hard-gru128-hold6-q12-mixed-null-targetvalid-ln-noquickshift-u2000.toml)保留 GRU 门内 LayerNorm，将无指令编码成全零、有指令时第五位置 1，新增输入列零初始化；Magnus B2 `d3814777f4c36ed6`。[去 LayerNorm 臂](../configs/exp-killable-hard-gru128-hold6-q12-mixed-null-noln-noquickshift-u2000.toml)保留四维目标输入和 GRU，只关闭三道门的归一化；Magnus B2 `e480a2df295dd1ac`。同更新数比较 follow 在圈时间、固定圈首达和自由走位分档通过率。[有效位臂状态](../runs/research/hold6-targetvalid-ln-noquickshift-u2000/status.json) · [去 LayerNorm 臂状态](../runs/research/hold6-noln-noquickshift-u2000/status.json)
- 有效位臂 u6000 已完成并回收，作业 `34622aeea39485ad`。末轮为全池最佳，7056/8816；20 卡 Hard 随机跟点在圈时间 57.93%，通过 116/160。[续训结果及权重](experiments/mq4-hold6.md#目标有效位-cnn-从-u2000-续训至-u6000)
- **2.0 秒 rollout 窗口 + 放宽 GAE 衰减对照（已完成并回收）**：作业 `04c72a4994a99f07`（[配置](../configs/exp-killable-hard-gru128-hold6-q12-mixed-null-targetvalid-ln-noquickshift-s20-lam98-u2000.toml)，`4096×20`, `gae_lambda=0.98`, `mb=16`, `epochs=3`, `curriculum.interval=10`, `lr_schedule_updates=3000`）已跑完 u2000（980.8M 世界帧，2h29m，稳态 128.2k 帧/s，显存峰值 5.36 GiB）。全池 **6336/8816（71.87%）**，同世界帧落后基线 u4000（6787）451 局、同优化步落后基线 u3000（6556）220 局；20 卡 Hard 随机跟点 111/160（在圈 54.86%、中位 195.6 帧）。归因：`gae_lambda=0.98` 推高回报方差（`v_loss` 0.405 vs 0.255、`EV` 0.806 vs 0.855、策略熵 0.942 vs 0.599）叠加优化步数减少 25%。不续训该臂。[结果与对比](experiments/mq4-hold6.md#20-秒窗口--放宽-gae-衰减409620-gae_lambda098u2000-对照) · [作业与回收状态](../runs/research/hold6-targetvalid-ln-s20-lam98-u2000/status.json)
- **方案 A · 2.0 秒 BPTT 严格单变量对照（已完成并回收）**：作业 `b0e3772c1bfa3b55`（[配置](../configs/exp-killable-hard-gru128-hold6-q12-mixed-null-targetvalid-ln-noquickshift-e2048-s20-u2000.toml)，相对有效位基线仅改 `num_envs=2048, num_steps=20`）已完成 u2000（~490M 帧，显存 4.22 GiB，稳态 98.5k 帧/s）。全池 **6323/8816（71.72%）**，相对基线 u2000（5979/8816）**净胜 +344 局（+3.90 pp）**，三档（Hard +111 / Lunatic +210 / Extra +23）、五作及道中/非符/符卡全胜，`EV` 全程高于基线 ~0.02；20 卡 Hard 随机跟点在圈 53.21%（基线 47.63%）、中位到位 242.5 帧（基线 271.4 帧）、通过 96/160；自由走位换向 2.99/s、Shift 0.82/s 偏高。[作业与回收状态](../runs/research/hold6-targetvalid-ln-e2048-s20-u2000/status.json) · [随机跟点](../runs/research/hold6-targetvalid-ln-e2048-s20-u2000/u2000__lower_half_uniform_v1.json)
- **`4096×20, gae_lambda=0.95` 大轮次正式训练（u4000、u6000 均已完成并回收）**：
  - 首段 u4000 作业 `6a843210fc92fe07`（[u4000 配置](../configs/exp-killable-hard-gru128-hold6-q12-mixed-null-targetvalid-ln-noquickshift-s20-lam95-u4000.toml)，`4096×20`, `gae_lambda=0.95`, `mb=16`, `epochs=4`, `curriculum.interval=10`, 32 CPU / `threads=30`）已完成 1.96B 世界帧（末段吞吐 136.1k 帧/s）。末轮 u4000 创 `hold6` 历史最佳：**全池 7381/8816（83.72%，比原基线 u6000 +325 局）**，Hard **3455/3824（90.35%，留出 100/104）**、Lunatic **3104/3824（81.17%）**、Extra **822/1168（70.38%）**；换向 2.58/s、Shift 0.41/s、`seg≤3 = 0.00%`；20 卡 Hard 随机跟点 **119/160（74.4%）· 在圈 61.17% · 中位 163.9 帧**。已导出图 12 ONNX 并打包 [TH06NC x64 u4000 包](../dist/th06nc-ai-hold6-targetvalid-ln-s20-u4000.zip)（360 步连续 GRU 对拍 `0/360` 偏差，待 Windows 实机验收）。[u4000 状态](../runs/research/hold6-targetvalid-ln-s20-lam95-u4000/status.json) · [随机跟点](../runs/research/hold6-targetvalid-ln-s20-lam95-u4000/u4000__lower_half_uniform_v1.json)
  - 续训至 u6000（2026-12-01 完成并通过回收验收）：[u6000 续训配置](../configs/exp-killable-hard-gru128-hold6-q12-mixed-null-targetvalid-ln-noquickshift-s20-lam95-u6000.toml)从 `6a843210fc92fe07` 的 u4000 快照完整恢复权重、Adam、RNG 与课程状态，设置 `total_updates = 6000`, `lr_schedule_updates = 6000`, `learning_rate = 0.00018`（u4001 首步实际 LR = `6e-5`，线性退火至 0，总计 ~2.94B 世界帧）。Magnus B2 作业 `b3e7abfb9179194c`（1× A100 / 32 CPU / 64G RAM）。[末轮结果与随机跟点](experiments/mq4-hold6.md#409620-续训至-u6000)
- **1024 弹全局读取与密度 CNN 的同配置对照。** [全局 GRU 臂](../configs/exp-killable-hard-global-gru128-hold6-q12-mixed-null-ln-quickshift-u4000.toml)从零起训，与 CNN 合并臂同为 hold6、GRU-128 门内 LayerNorm、近场 null、quick_shift 和 60% free / 15% anchor / 25% follow。沿用旧 MQ-Global 的 32 个查询读取 1024 个普通弹槽，与 4 个近场查询经两层自注意力融合，再接同规格 GRU。全局读出保留历史空场规则，仅近场有 null。对比包含远场读出及融合、主干输入宽度的变化。每更新仍为 4096×10 个决策、8 个 minibatch、4 个 epoch；旧全局模型的学习率、课程和权重均不参与初始化。比较同更新数的分档通过、指引遵从、稀疏残弹和 Shift 频次，并记录吞吐及显存。全局臂 B2 作业 `825ecc094a706127` 的 u4000 已回收，分档通过数为 Hard 3259/3824、Lunatic 2873/3824、Extra 727/1168。CNN 对照 `5d17799274cd22d1`。[全局臂训练及回收状态](../runs/research/hold6-global1024-ln-quickshift/status.json)

可先用相同动作请求比较一次急转、孤立短按、连续反打在不同运动闸下的实际效果。如果要区分运动闸与奖励的贡献，先固定奖励只换闸，再单独评估重复反向代价。真人输入分布仍待校准。阈值 5／8 只做过旧轨迹覆盖分析，没有训练结果。[执行器交叉重放](../runs/research/quick-window-u6000/wide-jitter-15hz.zip) · [阈值实验](experiments/mq4-gru.md#快速换向奖励阈值对照)

## 15 Hz 保持与点按

标准火力 Hard 可击破路线仍从 [tap4 模板](../configs/exp-killable-hard-gru128-tap4.toml)起步，[hold4](../configs/exp-killable-hard-gru128-hold4.toml)为同频对照。每四个世界帧决策一次，保留逐帧奖励、原随机运动闸与独立 Shift 约束。续训与复评按 checkpoint 自带契约执行。Magnus 打包时显式指定模板、运行名和独立目录。[u4000 分档与走位](experiments/mq4-gru.md#u4000-全池结果) · [正式训练吞吐](archive/performance/multiframe-and-evaluation.md#15-hz-正式训练吞吐)

### 新运动闸的 15 Hz 与 10 Hz 实验

两组的 34 个动作由八方向的长短按、快慢，以及两种速度下的静止组成。世界按 60 Hz 更新。下列时序为本轮实验配置。

| 方向意图 | 首轮执行规则 |
|---|---|
| 短按 | 从实际起步起，分别以 25%、50%、25% 的概率移动 1、2、3 帧，随后自动松方向。松手的早晚已计入这次抽样。 |
| 连续同向短按 | 两次都执行，中间至少有 1 帧松开方向键。若下一次起步恰好落在前一次的松键帧，顺延到下一帧。 |
| 长按与收尾 | 一次长按持续一个名义决策窗口，15 Hz 为 4 帧，10 Hz 为 6 帧。同向续走时跨窗口保持按下，同向长按接短按时从当前移动再走抽出的 1–3 帧后松开。 |
| 起步、主动松手、换向 | 各次状态切换抽取 0 或 1 帧延迟，各占 50%。一次换向只抽一次，延迟期间沿用原方向。孤立长按受两端延迟影响，15 Hz 实际可走 3–5 帧，10 Hz 为 5–7 帧。 |

[15 Hz 配置](../configs/exp-killable-hard-gru128-intent4.toml) · [10 Hz 配置](../configs/exp-killable-hard-gru128-intent6.toml) · [新运动闸 u6000 成绩与吞吐](experiments/mq4-gru.md#新运动闸-u6000)

### 快速换向奖励的同频对照

15 Hz 将阈值 3 提至 4、10 Hz 将 3 提至 6，两组均从零训到 u6000。12 轮分档、空场与六卡诊断见[实验记录](experiments/mq4-gru.md#快速换向奖励阈值对照)。末轮权重、归档和每组 8,816 局评测已核验。[回收状态](../runs/research/quick-window-u6000/status.json)
