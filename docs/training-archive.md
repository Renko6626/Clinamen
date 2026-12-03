# 实验产物与历史路径索引

最后核对：2026-12-04。训练结论见[实验记录](experiments.md)、[性能记录](perf-baseline.md)及各专题。本页只定位仍保留的产物，不作为待执行队列。

## 标准火力 Hard 可击破训练

60 Hz 从零训练与续训的两段 B2 均为 Success。末轮权重、best.pt 和末轮评测均已核对本地快照与最终归档。已核对并去重的结果包以展开快照为准，作业独有的 preflight、环境信息与日志保留在对应作业目录。每 500 次更新的评测 JSON 可在对应 eval 目录读取。[协议与结果](experiments/mq4-gru.md#标准火力-hard-可击破训练)

| 模型或用途 | 本机产物 |
|---|---|
| 4096×20 有效位 CNN u6000，作业 `b3e7abfb9179194c` | [末轮权重](../runs/research/hold6-targetvalid-ln-s20-lam95-u6000/mixed-job/received/b3e7abfb9179194c/latest/checkpoints/u6000.pt) · [结果包](../runs/research/hold6-targetvalid-ln-s20-lam95-u6000/mixed-job/result.tar.gz) · [分档与跟点评测](experiments/mq4-hold6.md#409620-续训至-u6000) |
| 有效位 CNN u6000，作业 `34622aeea39485ad` | [末轮及最佳权重](../runs/research/hold6-targetvalid-ln-noquickshift-u6000/mixed-job/received/34622aeea39485ad/latest/checkpoints/u6000.pt) · [全池评测](../runs/research/hold6-targetvalid-ln-noquickshift-u6000/mixed-job/received/34622aeea39485ad/latest/eval/) · [最终快照](../runs/research/hold6-targetvalid-ln-noquickshift-u6000/mixed-job/received/34622aeea39485ad/latest/) · [实战复评](../runs/research/hold6-targetvalid-ln-noquickshift-u6000/u6000__lower_half_uniform_v1.json) · [TH06NC x64 可玩包（图 12）](../dist/th06nc-ai-hold6-targetvalid-ln-u6000.zip) |
| CNN 合并臂 u4000（null、GRU LayerNorm、quick_shift、新配比），作业 `5d17799274cd22d1` | [权重（同时为 best）](../runs/research/hold6-null-ln-quickshift/mixed-job/received/5d17799274cd22d1/latest/checkpoints/u4000.pt) · [八轮全池评测](../runs/research/hold6-null-ln-quickshift/mixed-job/received/5d17799274cd22d1/latest/eval/) · [最终快照](../runs/research/hold6-null-ln-quickshift/mixed-job/received/5d17799274cd22d1/latest/) · [目标与按键复评](../runs/research/hold6-null-ln-quickshift/) |
| 10 Hz 无点按 `hold6` q12 混合 B1 续训 u6000（继承 `b337aeebafa5c0ee`），作业 `0efd9b54628d03f9` | [best(u5500).pt](../runs/research/hold6-q12-u6000/mixed-job/received/0efd9b54628d03f9/latest/checkpoints/best.pt) · [u6000.pt](../runs/research/hold6-q12-u6000/mixed-job/received/0efd9b54628d03f9/latest/checkpoints/u6000.pt) · [十二轮评测](../runs/research/hold6-q12-u6000/mixed-job/received/0efd9b54628d03f9/latest/eval/) · [最终快照](../runs/research/hold6-q12-u6000/mixed-job/received/0efd9b54628d03f9/latest/) · [目标指引评测](../runs/research/hold6-q12-u6000/follow-eval/) · [TH06NC x64 包（图 11）](../dist/th06nc-ai-hold6-mixed-u6000.zip) |
| 10 Hz 无点按 `hold6` q12 混合 B1 u4000，作业 `b337aeebafa5c0ee` | [u4000.pt](../runs/research/hold6-q12-u4000/mixed-job/received/b337aeebafa5c0ee/latest/checkpoints/u4000.pt) · [八轮评测](../runs/research/hold6-q12-u4000/mixed-job/received/b337aeebafa5c0ee/latest/eval/) · [最终快照](../runs/research/hold6-q12-u4000/mixed-job/received/b337aeebafa5c0ee/latest/) · [六卡诊断](../runs/research/hold6-q12-u4000/smoothness-6cards.json) · [TH06NC x64 包（图 11）](../dist/th06nc-ai-hold6-mixed-u4000.zip) |
| 10 Hz 无点按 `hold6` q12 纯 free u4000，作业 `09fde21a8f799605` | [u4000.pt](../runs/research/hold6-q12-u4000/free-job/received/09fde21a8f799605/latest/checkpoints/u4000.pt) · [八轮评测](../runs/research/hold6-q12-u4000/free-job/received/09fde21a8f799605/latest/eval/) · [最终快照](../runs/research/hold6-q12-u4000/free-job/received/09fde21a8f799605/latest/) |
| 10 Hz `intent6` 混合 B1 试跑（u2500 终止），作业 `71a9c810a1f172ef` | [u2500.pt](../runs/research/mixed-intent6-u4000/intent6-mixed-job/received/71a9c810a1f172ef/latest/checkpoints/u2500.pt) · [中期评测](../runs/research/mixed-intent6-u4000/intent6-mixed-job/received/71a9c810a1f172ef/latest/eval/) |
| 15 Hz 可点按 u4000，后续训练参考 | [末轮权重](../runs/research/15hz-first/tap4-job/received/6caf1144bbae0e48/latest/checkpoints/u4000.pt) · [配置及八轮评测](../runs/research/15hz-first/tap4-job/received/6caf1144bbae0e48/latest/) · [分档与点按统计](experiments/mq4-gru.md#u4000-全池结果) |
| 15 Hz 仅保持 u4000，同频对照 | [末轮权重](../runs/research/15hz-first/hold4-job/received/c5496e4ae1cbf5fb/latest/checkpoints/u4000.pt) · [配置及八轮评测](../runs/research/15hz-first/hold4-job/received/c5496e4ae1cbf5fb/latest/) |
| 60 Hz 可击破 u4000，从零训练，作业 `8dfd22b3b234289e` | [u4000.pt](../runs/magnus-recovery/received/8dfd22b3b234289e/latest/checkpoints/u4000.pt) · [快照](../runs/magnus-recovery/received/8dfd22b3b234289e/latest/) |
| 可击破 u6000，继承上行 u4000，作业 `a269dc167ceb7228` | [u6000.pt](../runs/magnus-killable-u6000/received/a269dc167ceb7228/latest/checkpoints/u6000.pt) · [十二轮评测](../runs/magnus-killable-u6000/received/a269dc167ceb7228/latest/eval/) · [最终快照](../runs/magnus-killable-u6000/received/a269dc167ceb7228/latest/) |
| 历史躲弹 GRU u6000，以及它在可击破卡池的零更新复测 | [历史训练产物](../runs/mq4-gru128-u6000-inherited/results/gru128-u6000/) · [FP32 全池逐局记录](../runs/killable-eval-pool-magnus/results.tar.gz) |
| 续训使用的 CPython 3.11 离线 wheel | [39 个依赖的版本与哈希](../runs/magnus-wheelhouse/py311-cu124/requirements.txt) |

早期中断作业 `19d8e0115e372968` 和 `dbb3a960568968b8` 分别最后确认到 u499、u605。两者均未向这条从零训练谱系提供 checkpoint。已清理失败提交的输入包，保留停止状态；第二次提交的本地回收脚本仍保留。[首次中断](../runs/killable-hard-gru128-magnus/status.json) · [第二次中断](../runs/killable-hard-gru128-u4000/status.json)

## 逐弹全局模型

| 产物 | 本机位置 |
| --- | --- |
| 从零训练 u4000，实际提交配置与权重 | [原始结果](../runs/mq-global-u4000-magnus/results/) |
| 从 u4000 续到 u6000，重建课程 | [训练、评测与权重](../runs/mq-global-u6000-magnus/results/mq-global-u6000-s1/) |
| 从同一 u4000 续到 u6000，继承课程、起始学习率 1e-5 | [逐次评测](../runs/mq-global-u6000-lr1e5-inherited/results/mq-global-u6000-s1/eval/) · [含 u5500 的权重目录](../runs/mq-global-u6000-lr1e5-inherited/results/mq-global-u6000-s1/checkpoints/) |
| u4000 五作符卡、u5500 五作全段 | [176 张符卡](../runs/mq-global-u4000-allcards-cpu/README.md) · [639 段与逐局数据](../runs/mq-global-inherited-u5500-allsegments-cpu/README.md) |
| 512／1024 成本短测、A100 minibatch 与 kernel 对照 | [分设备报告与原始路径](experiments/mq-global.md#成本短测) |

## K64、MQ4 与五作诊断

| 内容 | 本机目录 |
| --- | --- |
| 无位置任务MQ4 | [runs/mq4-free-experiment-20261117/](../runs/mq4-free-experiment-20261117/)；[u4000 最终权重](../runs/mq4-free-resume-shaanxi-20261117/results/mq4-free-experiment-20261117/runs/20261116-233328-mq4-free-zero/checkpoints/u4000.pt) |
| MQ4自机token | [runs/mq4-player-experiment-20261116/results/](../runs/mq4-player-experiment-20261116/results/) |
| MQ4被终止的续训 | [runs/mq4-resume-shaanxi-20261116/results/](../runs/mq4-resume-shaanxi-20261116/results/)，latest u5250、best u4000 |
| 全 639 段四组评测 | [逐局 CSV、汇总 JSON 与操作轨迹](../runs/research/2026-11-16-full-card-comparison/README.md)；回放索引记录当时的文件名与校验结果。 |
| MQ4与旧K64同CPU比较 | [runs/mq4-u4000-compare-20261115/](../runs/mq4-u4000-compare-20261115/) |
| MQ4混合训练／TH16-only | [runs/mq4-experiment-20261115/](../runs/mq4-experiment-20261115/)；[runs/th16-mq4-probe-20261115/](../runs/th16-mq4-probe-20261115/) |
| K128及同量对照 | [runs/k128-experiment-20261115/](../runs/k128-experiment-20261115/)；[runs/k64-k128-u2000-compare-20261115/](../runs/k64-k128-u2000-compare-20261115/) |
| 单层全卡池u4000／u6000、SA2 | [runs/full-pretrain-20261113/](../runs/full-pretrain-20261113/)；[runs/full-pretrain-resume-20261114/](../runs/full-pretrain-resume-20261114/)；[runs/sa2-full-pretrain-20261114/](../runs/sa2-full-pretrain-20261114/) |
| 临时训练数据 | [runs/modern-drafts/](../runs/modern-drafts/)及其相对链接目标，不能随清理删除 |
| 性能短测 | [runs/vast-profile-20261113/](../runs/vast-profile-20261113/)；[runs/sa2-short-20261114/](../runs/sa2-short-20261114/)；[runs/token-profile-20261115/](../runs/token-profile-20261115/)；[runs/cpu-architecture-bench-20261114/](../runs/cpu-architecture-bench-20261114/) |

2026-12-03 清理了 `runs/` 下 813 个 GIF。五作比较的 639 份操作轨迹、逐局 CSV/JSON、渲染元数据和旧验收脚本均保留。复验使用当时的 stg_rl 0.4.7（ENGINE_VER 35）和[提交包内的卡](../runs/full-pretrain-20261113/payload/cards/)。先用 [render.py](../runs/research/2026-11-16-full-card-comparison/render.py) 按卡 ID 从轨迹重新渲染全部 639 个 GIF，再运行 [analyze.py](../runs/research/2026-11-16-full-card-comparison/analyze.py)。版本化的聚合结果见[专题证据](practice-cards/README.md)。

## TH06 与 P2 参考权重

| 参考 | 用途 | 本地目录 |
| --- | --- | --- |
| B/Shift K8 u1000 | 当时的游戏发布模型 | runs/job-b3ef72c1ca44515d |
| 轻请求A u1000 | 同初始化对照 | runs/job-9436bd073b636c2b |
| P2 CNN u2000 | CNN对照及历史性能负载 | runs/job-efee48f5a6b9127d |
| P2无CNN u2000 | 结构对照 | runs/job-d0b3a240f2628dcf |

## 2026-11-13历史路径映射

| 原位置 | 现位置 |
| --- | --- |
| 旧runs顶层的142项 | runs/archive/2026-11-before-full-pretrain/<原名称> |
| 旧dist顶层的52项 | dist/archive/2026-11-before-full-pretrain/<原名称> |
| 39份旧配置 | configs/archive/<原名称>.toml |
| Magnus旧实验脚本 | magnus/archive/<原名称>.sh |
| 旧夜间队列 | scripts/archive/run-night.sh |

2026-12-04 将其中 16 个无现行引用的 9 月实验收进[早期训练冷包](../runs/cold-archive/2026-09-early-training.tar.zst)。用 `tar --zstd -tf` 查看原名目录；部分旧提交包独有的日志和权重位于对应目录的 `old-package/`。其余历史位置见本机 runs/archive-maintenance-20261113/manifest.json 及 runs/archive/2026-11-before-full-pretrain/MANIFEST.json。日志和包内当时路径不改写；复算旧脚本前按映射调整输入，并使用新输出目录，避免覆盖结果。

以上四组早期参考权重仍在 runs 顶层。u5500 的 graph 8 [TH06NC／TH18 试用包](../README.md#th06nc-package)已加入 dist 顶层，同时保留 B/Shift K8 graph7、TH06NC 20261028系列、TH18 r5和TH16追敌草稿；训练模型与发布模型分别按checkpoint和manifest核对。工具构建与游戏内实机验收是不同证据。

配置和脚本的现行入口见[configs](../configs/README.md)、[scripts](../scripts/README.md)、[Magnus](../magnus/README.md)。存在历史配置或保留磁盘不代表恢复训练、启用卡或销毁资源的授权。
