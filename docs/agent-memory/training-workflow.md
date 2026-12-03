# 训练启动概况

最后核对 2026-12-03（当前主力训练在 Magnus B2，使用可重排恢复入口）。

此页保留可复用操作；具体方案、预算及运行结果见[下一步](../next-steps.md)和[实验记录](../experiments.md)。旧实例号、价格、余额与停止记录不作为当前事实。

## Magnus（当前主力）

1. `magnus cluster -f json` 查当前空闲 GPU、`cpu_free` 和 `mem_free_mb`；提交已授权的任务，显式 `--job-type B2`。
2. 可击破 Hard GRU（含 15 Hz / 10 Hz `intent4` / `intent6` / `hold6`）使用[可重排入口](../magnus-migration.md#b2-抢占恢复)（`tools/prepare_magnus_recovery.py prepare/stage`），本机私存恢复密钥并在作业运行时持续回收已发布快照。普通 `train.sh` / `train-multi.sh` 的退出归档只属尽力交付。2026-11-28 `hold6` 双臂实测在 B2 单卡 A100 上申请 **24 CPU / 48G RAM（`env.threads = 22`）** 即可稳态跑到 126.5k–146.9k 世界帧/秒，无需默认 32/64 核。
3. 从 Job Result 取得 secret 后及时 `magnus receive` 下载；历史有效期 240 分钟，实际以服务返回为准。手动 kill 可能先删除工作区，不能保证救回 checkpoint。

Magnus 为 Python 3.11、torch 2.5.1+cu124、tensordict 0.6.2，使用 CUDA 12.4 devel 镜像；本地按锁文件。PPO、奖励快路径或相关 API 变化先做[旧 CPU 栈检查](../magnus-migration.md#旧-cpu-栈检查)，CUDA 图另需实际 GPU 验证。wheel 升级同步依赖、锁、`magnus/wheels` 和 `SHA256SUMS`，细节见[Magnus 说明](../magnus-migration.md)。

## 本地／备用单机

```bash
bash run.sh configs/base.toml my-run
bash run.sh --resume runs/<运行目录>
```

`run.sh` 负责锁定依赖、训练、评测、出图和打包；`base.toml` 只是 TH06 示例，当前实验模板见[配置入口](../../configs/README.md)。[脚本入口](../../scripts/README.md)说明线程选择。

- 开跑前查 CPU cgroup `cpu.max`/`cpu.stat`、亲和性和 GPU；`nproc` 与逐核占用可能来自宿主机。线程数按当前配额和实测选，不照抄历史核数。
- `--resume` 恢复权重、Adam、RNG、全局计数及课程统计，游戏环境和局内 GRU 状态重建；扩大总更新终点会重算 LR，不等价无缝续训。
- 后台启动须核对真实 Python 进程、日志和 CPU/GPU 占用；监控同时处理完成与提前退出。
- **云端租机归档（2026-11-18 已收尾）**：Vast.ai 租机阶段已结束（[删除记录](../practice-cards/reports/performance/2026-11-18-5090-consolidation.json)），不自动租机或恢复旧守候。若将来用户再次授权启用，凭据在被 Git 忽略的 `.env`（`0600`）与独立工具 `/data/sunyunbo/.local/bin/vastai`，切勿将凭据或含令牌响应写入日志。

## 临时现代作卡池

2026-11-25 通过 `configured_cards` 与 `train_starts` 核对，移出 TH15 Extra 第四波后的混合池有 685 张启用卡，依现有留出规则有 667 张可用于训练（可击破 Hard 池另见 `runs/killable-drafts/cards`，465 张训练卡 + 13 张 TH06 留出卡）。临时池链接原作者稿，后续 HP 迁移工作包单独保存，整卡独立审核与正式收卡另计。[TH15 停用项](../../transcribe/th15/README.md) · [迁移进度](../../transcribe/README.md#可击破迁移)

四张 TH16 Extra 的 rank 区间在临时副本中记为 `[4,4]`。传输其他临时稿时须携带相对链接目标，或解引用复制。[本机卡池入口](../../runs/modern-drafts/data.toml)

## 当前会话收尾快照（2026-12-03）

- **10 Hz 流水线优化已落地并转正（已提交至 `main`；未改 `stg-engine`）**：在 `stg_rl 0.4.17` 活行打包基础上，落地了 Batch 1（特征化死计算清理、`MixedIntent` 整块转换、单帧 D2H 合并）与 Batch 2+3 生产默认优化（`hold6` 6 帧窗口批推 [window_batch.py](../../src/stgtrain/window_batch.py)、活行前缀直通解码、边界 `reward+featurize` 合图，以及 3 项 PPO 模型优化：FP32 密度 CNN `channels_last`、GRU 分组 LN、敌机 K/V 合并；已撤除导致 `Q=4` 切 FlashAttn 慢 84.5 ms 的 readout 无 mask 分支）。
- **真机 A100 实锤与双栈回归**：最终生产默认版同分配 A/B（Job `21510fb405a1647c`，8 分 31 秒）相对 Batch 1 + 0.4.17 净省 **`-362.9 ms/upd`**（Rollout `-333.3 ms`、Update `-21.2 ms`、`174.9k → 200.5k wf/s` / `+14.6%`，重共享负载；低负载同架构 rollout `1,312 ms` + update `767 ms` 对应 `~236k wf/s`），CUDA 38 窗窗口对拍 `exact`，真实 `u4000.pt`/`u6000.pt` 权重与 ONNX 对拍通过；本地 Py3.12 与旧栈 `runs/.v062-cpu` 核心回归各 `147 passed, 4 skipped`。详细分项见[性能记录](../perf-baseline.md#10-hz-rl-传输窗口批推与-ppo-计算优化2026-12-03)。
- **轻量 A100 短测脚手架已就绪**：`runs/research/perf-rl-b0/` 已改为离线小 wheelhouse + 平台 SDK 探测 + 共享 Inductor/Triton 缓存，启动耗时从 6 分 14 秒压至 **32–36 秒**，日常双臂 A/B 仅需 **~8.5 分钟**（加 `--profile` 约 16 分钟）。
- **旧栈验证环境**：`runs/.v062-cpu`（Py3.11 / torch 2.5.1+cpu / tensordict 0.6.2 / stg-rl 0.4.17）已就绪并补装 ONNX 对拍依赖。
