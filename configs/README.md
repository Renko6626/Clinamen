# 训练配置

本页按用途定位训练与评测配置模板；当前研究重点见[下一步](../docs/next-steps.md)，每次正式训练实际采用的快照、权重与结果见[产物索引](../docs/training-archive.md)。

| 用途 | 配置与使用条件 |
| --- | --- |
| `4096×20, λ=0.95` 大轮次 | [u4000 首段](exp-killable-hard-gru128-hold6-q12-mixed-null-targetvalid-ln-noquickshift-s20-lam95-u4000.toml) · [u6000 续训](exp-killable-hard-gru128-hold6-q12-mixed-null-targetvalid-ln-noquickshift-s20-lam95-u6000.toml)：2.0s BPTT 窗口 + 4096 环境 + `gae_lambda=0.95`、`mb=16`、`epochs=4`、`curriculum.interval=10`（32 CPU / `threads=30`；u4000 全池 83.72%，u6000 已回收，末轮 84.35%）。 |
| 2.0s BPTT 单变量对照（方案 A） | [hold6 targetvalid + LN + e2048-s20 u2000](exp-killable-hard-gru128-hold6-q12-mixed-null-targetvalid-ln-noquickshift-e2048-s20-u2000.toml)：相对有效位 u2000 基线仅改 `num_envs=2048, num_steps=20`（保持同世界帧、同 minibatch 5,120 决策、`gae_lambda=0.95`、`lr_schedule_updates=4000`）。 |
| 2.0s 窗口 + `gae_lambda=0.98` 对照 | [hold6 targetvalid + LN + s20-lam98 u2000](exp-killable-hard-gru128-hold6-q12-mixed-null-targetvalid-ln-noquickshift-s20-lam98-u2000.toml)：在有效位臂（`target_valid=true`, `readout_null=true`, `gru_layer_norm=true`, `quick_shift=0`）上将窗口扩大至 `4096×20`（2.0s）、`gae_lambda=0.98`、`num_minibatches=16`、`update_epochs=3`、`curriculum.interval=10`、`lr_schedule_updates=3000`（已完成，不续训）。 |
| 目标有效位 + GRU LayerNorm | [u2000 消融](exp-killable-hard-gru128-hold6-q12-mixed-null-targetvalid-ln-noquickshift-u2000.toml) · [u6000 续训](exp-killable-hard-gru128-hold6-q12-mixed-null-targetvalid-ln-noquickshift-u6000.toml)：显式第 5 维 `target_valid`、GRU 门内 LayerNorm、`readout_null=true`、`quick_shift=0`。 |
| 1024 弹全局 GRU 对照 | [Global + GRU u4000](exp-killable-hard-global-gru128-hold6-q12-mixed-null-ln-quickshift-u4000.toml)，与下列 CNN 臂同时训练；用 32 个全局查询及两层融合替换密度 CNN。 |
| Shift 快速反切与 GRU 归一化 | [hold6 mixed null + LN + quick_shift u4000](exp-killable-hard-gru128-hold6-q12-mixed-null-ln-quickshift-u4000.toml)，在 null-only 基线上合并测试 GRU LayerNorm、12 帧内反切奖励和新训练配比（free 60%、anchor 15%、follow 25%）。 |
| 稀疏残弹跟点实验 | [hold6 mixed null-only u4000](exp-killable-hard-gru128-hold6-q12-mixed-null-u4000.toml)，在混合 B1 对照上单独启用 readout null key。[探针与评测口径](../docs/next-steps.md) |
| 10 Hz 无点按激进降抖双臂（`hold6`） | [纯 free](exp-killable-hard-gru128-hold6-q12-free-u4000.toml) · [混合 B1](exp-killable-hard-gru128-hold6-q12-mixed-u4000.toml)：18 动作 6 帧保持（无点按）、旧运动闸、`quick_frames=12`、`key_press=-0.003`、`quick_change=-0.01`、24 CPU 配额（`threads=22`）、u4000。[双臂结果](../docs/experiments/mq4-hold6.md#10-hz-无点按hold6与激进快速换向u4000) |
| 10 Hz `intent6` 混合意图试跑（B1） | [10 Hz intent6 混合意图 u4000](exp-killable-hard-gru128-intent6-mixed-u4000.toml)：已于 u2500 终止存档；`mixed_v1`（`free=0.60 / anchor=0.25 / follow=0.15`、`interval=[360,720]`）+ `reward.mask_free_position_terms = true`。 |
| 新运动闸频率实验 | [15 Hz](exp-killable-hard-gru128-intent4.toml) 与 [10 Hz](exp-killable-hard-gru128-intent6.toml) 各从零按 u6000 安排学习率，同一 34 动作表、每环境每更新最多 60 世界帧。[参数与评测](../docs/next-steps.md#新运动闸的-15-hz-与-10-hz-实验) |
| 标准火力 Hard 可击破训练 | 旧闸基线为 [15 Hz 可点按模板](exp-killable-hard-gru128-tap4.toml)，对照用 [15 Hz 仅保持](exp-killable-hard-gru128-hold4.toml)和[历史 60 Hz](exp-killable-hard-gru128.toml)。[训练与分档评测协议](../docs/next-steps.md#15-hz-保持与点按) |
| 路线记忆对照（躲弹） | [56＋8 前馈对照](exp-full-pretrain-mq4-56.toml) · [GRU-128](exp-full-pretrain-mq4-gru128.toml) |
| 日常开发 | [已验证池示例](base.toml) · [CPU 冒烟](smoke.toml) · [新机器巡检](probe.toml) |
| 五作混合训练 | [单层 K64](exp-full-pretrain.toml) · [两层 SA2](exp-full-pretrain-sa2.toml) · [提前结束的 K128](exp-full-pretrain-k128.toml) |
| MQ4 及其对照 | [原 MQ4](exp-full-pretrain-mq4.toml) · [自机 token](exp-full-pretrain-mq4-player.toml) · [无位置任务](exp-full-pretrain-mq4-free.toml) |
| TH16 专训 | [u500 配置](exp-th16-mq4-u500.toml)须用[专用入口](../tools/train_th16_probe.py)，保持与混合训练前 500 次更新相同的学习率轨迹。 |
| 逐弹全局输入 | [1024 模板](exp-full-pretrain-mq-global.toml) · [512 模板](perf-mq-global-512.toml)。现行模板近场为 56 弹＋8 激光，正式训练采用高速快照。[实际提交配置](../runs/mq-global-u4000-magnus/results/submitted.toml) |
| 全局模型成本探针 | [512](perf-mq-global-512-mb32.toml) · [1024](perf-mq-global-1024-mb32.toml)。4096×64 rollout，8192 minibatch；最早短测的近场为 64 弹＋8 激光。[短测条件与结果](../docs/experiments/mq-global.md#成本短测) |
| 近场容量成本探针 | [K128](perf-k128.toml) · [K256](perf-k256.toml)。单层、4096×64 rollout、32 个 minibatch、30 更新，使用 [GPU 探针](../tools/vast_token_profile.py)。 |
| 早期模型参考 | [B/Shift K8](exp-request-light-shift-k8.toml) · [P2 CNN](exp-density-cnn.toml) · [P2 无 CNN](exp-density-none.toml) · [历代配置归档](archive/README.md) |

## 自机射击配置

[平行双发配置](shots/parallel.json)每 4 帧从自机左右各 8 px 发射一枚直线弹，每发伤害 30，沿用 12 px/帧弹速和 4 px 判定半径。弹在首次有效命中后消失。射击参数在各火力档和高低速下相同。

在训练配置的 `[env]` 中设置 `shot_profile = "configs/shots/parallel.json"`，也可从仓库根目录直接为一次新训练启用：

```bash
bash run.sh configs/base.toml parallel-shot --shot-profile configs/shots/parallel.json
```

相对路径以启动命令的工作目录为基准，与 `cards_dir` 和 `eval_splits` 一致。配置快照和 checkpoint 保存文件路径，续训、独立评估和回放都按该路径加载配置。复现时需保留同一份 JSON 文件。省略 `shot_profile` 或设为空字符串会使用引擎默认射击。

## Checkpoint 评测

当前 Hard GRU 模板在 A100 上使用 4,096 槽和 BF16，每 500 次更新按全池成绩选优（`quick_checkpoints = false`）。离线 `--quick` 仍可选择已配置的小集合。设为 `true` 后，训练用短集并按 `full_every` 插入全评。

`[eval].device` 取 `train`、`cpu` 或 `cuda`。训练中途的 GPU 评测由训练进程内的推理模型执行，`cpu_workers = 1`。`pool_size` 控制持续补充首局任务的模拟槽数；0 保留原批次模式，启用池时不再按固定卡档批次等待整批结束，要求 `greedy = true`、`batched = true`、`intent = "follow_player_v1"`、`warmup_max = 0`。`native_groups` 让单个原生 VecEnv 同时执行所有组；`compact_finished` 在原批次模式的贪心、自由走位评测中缩小已结束首局之后的策略前向批量。新配置的 `precision = "auto"` 在支持原生 BF16 的 CUDA 设备上选 BF16，在 CPU 和其余设备上选 FP32。指定 `fp32`、`bf16` 可固定精度，`train` 跟随 `ppo.amp`。早期 checkpoint 缺少精度字段时按原有 FP32 复现，输出 JSON 的 `runtime.policy_precision` 记录实际取值。精度只作用于策略前向，动作分数转回 FP32 后再选动作，运动、奖励与统计沿用原精度。做逐局或跨 checkpoint 对照时应固定这一项，独立 CLI 可用 `--precision` 覆盖。环境模拟仍在 CPU 执行。`env_threads` 控制原生模拟线程，`torch_threads` 控制 CPU 推理线程。`log_progress` 报告已完成组合数和每秒有效首局帧数。

终端与每份评测 JSON 的 `completion` 都按实际完成的首局汇总。表中每格给出通过率和「通过局数/评测局数」，通过沿用 `done=2` 的存活完成口径。总计、各作品、段类型均按局数加权，难度列只显示本次实测的档位。道中编队、非符、正式符卡分行，耐久符并入符卡，中 Boss 按该段类型归类。缺少分类依据的段归入 Other。JSON 的 `completion.by_source_segment` 还可交叉查看某一作品内各段类型的分档成绩，完整逐卡指标保存在 `cards`。

在 `[eval]` 里设置 `focus_cards = ["th18_s1_w02", "th06_s7_b18"]`，或独立评测时传 `--focus-cards th18_s1_w02,th06_s7_b18`，即可逐段查看各难度通过率。关注名单只控制报告。某卡档在本次评测范围外时，终端显示 `-`，JSON 中没有该档的样本。训练的 `metrics.jsonl` 和启用的 TensorBoard 也记录相应分组的通过率。

独立评测时可从指定模板只载入 `[eval]`，其余模型和环境配置来自 checkpoint。下例用相同模型权重在 CPU 上评测明确列出的两张卡、Hard 与 Lunatic 两档，各档 8 个首局；只编译这些卡，不会加载其他评测卡的脚本。种子与配置中的协议一致，也可用 `--eval-seed` 显式覆盖。

```bash
.venv/bin/python -m stgtrain.eval_ckpt "$CHECKPOINT" \
  --eval-config configs/exp-killable-hard-gru128.toml --device cpu --precision fp32 \
  --card-ids th06_s1_w01,th14_s1_w03 --ranks 2,3 --episodes 8 \
  --cpu-workers 4 --pool-size 0 --groups-per-batch 1 \
  --env-threads 1 --eval-torch-threads 1 --records --out subset.json
```

`--card-ids` 从 checkpoint 的有效卡池中选择，不受原 eval split 限制；缺失、停用、过滤掉的卡或不支持的档均明确报错。未指定 `--ranks` 时，每张卡取自身支持难度与模板 `all_card_ranks` 的交集；模板未设置难度时用 Hard。输出 JSON 记录实际卡档、种子、引擎版本、墙钟时间和有效首局帧率。也可使用 `--quick` 选择配置中的短评测、`--splits` 选择文件中的评测组，或 `--all-cards` 选择全池（仅保留已支持的档）。多 CPU 进程动态分配卡档批次，每进程默认单线程推理、单线程模拟，只有一个批次时直接在本进程评测，多个批次的进程数上限是实际批次数；按本机可用资源设置参数即可。`--pool-size` 大于 0 时须使用单进程（`--cpu-workers 1`）；如只指定多进程 CPU 而 checkpoint 中继承了池宽，则自动关闭池，显式指定的池宽与多进程冲突时报错；未显式指定的批组宽亦恢复为单卡档分配。GPU 评测使用 `--device cuda --cpu-workers 1`。组内各局种子与局数独立于槽数和批容量。

## 训练卡池与射击

`[env].card_pool` 选择 `verified` 或 `full`，再应用 `card_filter`、难度和训练留出规则。缺省训练配置使用已验证池，显式指定旧卡目录而未选池的历史包仍可读取无标记卡。成员定义与数量见[卡库](../cards/README.md)。

`shooting_enabled` 默认开启。设为 `false` 时，引擎收到的逐帧按钮清除射击位，回放记录同一组执行按钮；动作编号、方向和 Shift 保持原契约。普通可击破配置保留原射击资源和敌方受击规则。早期强制免伤对照仍可显式指定 `force_enemy_invulnerable=true`。

## 复现五作混合训练

现行旧生存实验模板（含 archive）在现行卡库上禁射，未声明开关的旧作业快照仍按其原先的恒按射击执行。现行纯躲弹混合模板使用 `full` 并禁射，按五作与合成卡的显式来源筛选，685 张启用卡按原划分产生 667 个训练起点；TH16 专训继续按来源筛选。标准火力 Hard 配置选择五作原作，638 段产生 465 个严格 Hard 起点。独立提交包携带此次选中的普通文件。历史旧 ECL 和旧配置以当时的提交包为准；早期混合包的 686 张、668 个起点属于当时的实验口径。

K128历史运行入口（现代诊断与旧留出分别保存；本轮已结束，命令仅供复现，不是续训授权）：

```bash
.venv/bin/python tools/train_with_diagnostics.py --diagnostic-splits eval/modern-diagnostic.toml configs/exp-full-pretrain-k128.toml sa1-k128-zero --no-pack
```

MQ4正式训练入口（2026-11-15用户明确跳过短测后已完成；下列为历史入口，不重复启动）：

```bash
.venv/bin/python tools/train_with_diagnostics.py --diagnostic-splits eval/modern-diagnostic.toml configs/exp-full-pretrain-mq4.toml mq4-zero --no-pack
```

以上为历史命令。旧 5090 使用的 4096 环境、30 线程和 64 步 rollout 属于已测配置；各设备条件见[性能记录](../docs/perf-baseline.md)。线程可用 `scripts/run-exp.sh <配置> <名称> --threads N` 覆盖。
