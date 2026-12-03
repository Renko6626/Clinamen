# 五作混合训练与 64 弹 MQ4

各实验沿用混合卡池的留出规则。现代 16 卡用于观察训练进展，Hard 在训练内，Lunatic 用于升档评测。u 表示已完成的 PPO 更新数。

当前研究集中于 10 Hz 无点按 MQ4-GRU：保留 60 Hz 世界推进和运动闸，减少不必要的高频换向，并保持目标指引能力。研究路线见[下一步](../next-steps.md)，权重等产物见[产物索引](../training-archive.md)。

| 阶段 | 主要内容 | 原始实验结果 |
| --- | --- | --- |
| 五作前馈混合训练 | 单层 K64、SA2、K128、MQ4 多查询、TH16 专训、取消位置任务与共同弱项 | [K64 与前馈 MQ4](mq4-feedforward.md) |
| GRU 与可击破、多帧决策 | 局内路线记忆、标准火力 Hard、15 Hz 保持/点按、15/10 Hz 新运动闸与阈值对照 | [MQ4-GRU 与多帧决策](mq4-gru.md) |
| 10 Hz 无点按 | hold6 双臂、续训、指引、readout null、GRU-LN、quick_shift、目标有效位、GAE 与 BPTT | [hold6 与目标指引](mq4-hold6.md) |

相关专题：[逐弹全局模型](mq-global.md) · [运动控制沿革](control-evolution.md) · [训练性能与设备对照](../perf-baseline.md) · [实验总览](../experiments.md)。
