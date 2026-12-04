# Magnus 训练迁移记录（2026-09-23 起）

Magnus（北大站点）上用 A100 跑训练，替代在 Vast.ai 租卡。本文保留迁移时的环境证据，维护 Job 入口、版本兼容和 wheel 来源；简要流程见[启动概况](agent-memory/training-workflow.md)，当前研究安排见[下一步](next-steps.md)，吞吐数据见[性能记录](perf-baseline.md)。

## 环境要求

Magnus已验证使用Python3.11、torch2.5.1+cu124、tensordict0.6.2及CUDA12.4 devel镜像。旧550驱动不能运行本地torch2.14的CUDA13包；runtime镜像缺编译器会使torch.compile失败。bootstrap负责本地wheel、小依赖和PYTHONPATH；不能直接用根run.sh替代。CPU可见核数可能是宿主机数据，按实际亲和性/配额选线程。

## 与本地 / Vast 环境的差异（踩过的坑）

- **版本栈不同**：Magnus 是 Python 3.11 + torch 2.5.1+cu124 + tensordict 0.6.2（`magnus/bootstrap.sh` 现装），本地与 Vast 是 Python 3.12 + torch 2.14 + tensordict 0.14。两边实验结果不能逐位对比。API 也有差：0.6.2 的 `CudaGraphModule` 没有 `device` 参数，首个 rollout 图 Job `356819cb7a21700f` 因此在 gpucheck 就失败了。**改到 torch / tensordict API 的代码，提交 Job 前先在同版本 CPU venv 里跑相关测试**（torch 2.5.1+cpu、tensordict 0.6.2、`PYTHONPATH=src`）。
- **跨 Job 波动约 6%**：同一份代码在不同 Job 之间，稳态帧率实测相差约 6%（69.1k 对 73.4k）。比较改动时优先在同一 Job 内做 A/B（`graph_probe.sh`、`phase_probe.sh 28 32`），跨 Job 比较时主要看分阶段耗时。

## Job 入口

所有入口先 `source magnus/bootstrap.sh`（校验镜像版本、安装 `magnus/wheels` 与小依赖、设置 `PYTHONPATH=src`），结束时把结果交给 File Custody，secret 写进 Job Result。

| 入口 | 用途 | 结果 |
|---|---|---|
| `bash magnus/smoke.sh` | 环境冒烟：`gpucheck` + 两次 PPO 更新 | 训练结果包 |
| `bash magnus/train.sh <配置> <运行名> [训练器参数]` | 正式单次训练；参数原样传给 `stgtrain.train`（`--total-updates N`、`--resume RUN_DIR`；`--runs-dir` 由脚本固定为 `runs/job-<JobID>`） | `job-<JobID>.tar.gz` |
| `bash magnus/train-multi.sh 配置:名字[:种子] … [-- 训练器参数]` | 同一张卡并跑 K 条训练；每条 env 线程 = (亲和性核数 − 2K) / K（`THREADS=` 可覆盖），配置副本写进结果目录 | `multi-<JobID>.tar.gz`（所有 run 一个包） |
| `bash magnus/bench.sh [配置] [名字]` | `threads × num_envs` 吞吐扫描（`stgtrain.train --bench`） | `bench.json` |
| `[GPUCHECK=1] bash magnus/archive/phase_probe.sh [线程数 …]` | 分阶段计时：每个线程数各跑 20 次更新，每 5 次采一次同步计时，汇总稳态帧率、各阶段中位秒数与每步计数；`GPUCHECK=1` 时先跑 gpucheck | `summary.json` + 各 run |
| `bash magnus/archive/graph_probe.sh` | rollout CUDA 图开 / 关 A/B（先跑 gpucheck） | `summary.json` + 各 run |
| `[KS="1 2 3 4"] [CONFIG=…] [UPDATES=20] bash magnus/archive/parallel_probe.sh` | 同卡并跑 K 条的吞吐扫描（线程按 `train-multi.sh` 的同一公式分），记每条 / 合计稳态帧率与显存峰值；默认配置 `exp-m0-rebase.toml` | `summary.json` + 各 run |

**退出时尝试交回结果**：`train.sh` / `train-multi.sh` / `parallel_probe.sh` 都装了 `trap EXIT`，正常结束、训练失败、
Magnus 发 SIGTERM（终止 / 超时）三种情形都会尝试把已有的 run 目录（含 checkpoint）打包交给 File Custody；
收到 SIGTERM 时先停训练、尝试写好 Result 再以 0 退出，Job 可能记为 Success，仍须检查实际训练与结果包。任一条训练失败时以非零码退出。
共用函数在 `magnus/lib.sh`。

**⚠ 手动 kill 救不回来**（2026-09-25，M0 Job `f58d88682d4b428d` 被用户终止）：Magnus 终止时**先清掉工作区**，训练进程还活着，
接着写 tensorboard 报 `FileNotFoundError` 退出；退出 trap 去打包时 run 目录已不存在，什么都没上传。兜底只对「训练自己失败」
与「超时 SIGTERM 且工作区还在」有效。要在终止前留住结果，得先让训练自己停（例如 `run.max_minutes`），或使用下述训练中定期托管入口。
评测数字仍在 Job 日志里（`magnus job logs`），可以解析出来。另：Job 实际跑在 zhustation 本机（tfevents 文件名里的主机名）。（2026-09-25 本机 CPU 用 smoke 配置验过三种情形，上传换成桩。）

## B2 抢占恢复

Hard GRU 单作业使用[恢复输入准备工具](../tools/prepare_magnus_recovery.py)。B 类抢占可能直接终止进程并清空工作区。此入口在每个完整 checkpoint 同步上传运行快照，上传成功后才把加密凭据写入该作业日志。同一 Job 重新获配时，用同一输入包里的恢复密钥从分页日志找到最近一次发布，校验归档并从下一次 PPO 更新继续。已发现的凭据无法认证、下载或校验时，入口会报错。没有已发布记录的首次启动从头训练。已完成目标更新的快照直接交回。

1. **本机准备**。新的 15 Hz 训练按[当前训练模板](next-steps.md#15-hz-保持与点按)显式传入 `--config`、`--run-name` 和独立的 `--directory`，后续 stage 与回收沿用该目录。复现历史 60 Hz 作业时可在仓库根目录执行 `.venv/bin/python tools/prepare_magnus_recovery.py prepare`。默认生成私有目录 `runs/magnus-recovery/`，含自足的 `input.tar.gz` 和 `recovery.key`。重复准备保留该目录原有密钥；单独的新实验可用 `--directory` 隔离。此步只写本机文件。
2. **获准上机后暂存并提交**。用 `/opt/pipx/venvs/magnus-sdk/bin/python tools/prepare_magnus_recovery.py stage --ttl 1440` 暂存输入包。工具允许多次下载并生成私有的 `entry-command`。在明确授权的 B2 提交中，将此文件内容作为 SDK 的 `entry_command` 参数。保护好输入包、恢复密钥和启动文件。TTL 以分钟计，同时用于输入和每次新发布的快照，并受站点上限约束。
3. **在本机保留一份**。取得 Job ID 后运行 `uv run --frozen --with magnus-sdk==0.8.2 python magnus/receive_checkpoints.py JOB_ID --watch`。每分钟轮询一次，仅在出现新快照时下载并验证，再切换 `runs/magnus-recovery/received/JOB_ID/latest`。省略 `--watch` 可只接收一次。这个副本可以跨越托管 TTL；单纯保留密钥不能延长托管有效期。
4. **旧 Job 已终止或输入过期**。若本机已有完整运行目录，可以 `prepare --seed-run <已回收的运行目录>` 重新准备，再暂存新输入。旧作业的快照尚在有效期内时，也可用同一密钥 `stage --resume-job OLD_JOB_ID`。新作业优先采用自己的已发布快照；发现损坏或过期的已发布快照时会显式失败。若要从指定本地快照恢复，请单独使用 `--seed-run`。这些操作只准备下次入口，另行授权后才提交。

当前保存间隔为 250 次更新。快照保留 `latest.pt`、周期权重、已有 `best.pt`、评测和运行日志。权重、Adam、PPO 更新号、环境步数、Torch 随机数以及课程的失败率 EMA、样本数和实际下发的起点权重均可恢复。局内游戏世界和 GRU 隐状态从新局开始。旧 checkpoint 缺少课程状态时从均匀采样重新积累。恢复以完整、已发布的更新为边界，第一次发布前发生抢占需要重做开头一段。最后一次 checkpoint 之后生成的图表等收尾文件由正常退出时的最终归档交付。

本地演练用替身模拟 File Custody 与 Job 日志，强杀真实 CPU 训练进程、删除第一次工作区，然后用新目录接续并回收。2026-11-25 至 26 日，B2 作业 `8dfd22b3b234289e` 在重新分配后从已发布的 u750 恢复并完成 u4000；续训作业 `a269dc167ceb7228` 从本地 u4000 快照恢复并完成 u6000。两段最终归档均已取回。续训包携带 39 个离线 wheel，取输入包前先安装 Magnus SDK，解包后通过本地 wheel 目录安装训练与恢复依赖。[产物位置](training-archive.md#标准火力-hard-可击破训练) [演练用例](../tests/test_magnus_requeue.py)

## 提交与取回

用已推送的固定 commit SHA，分支为 `main`。**优先级一律 `B2`（站点默认；用户 09-25 定，共享集群不抢 A2）**。下例的 32 核、64 GB 来自 2026-09 的测量，核数和内存须按当前空闲量与任务需要调整：

作业名采用 `clinamen-<model>-<experiment>-s<seed>`，例如 `clinamen-mq4-throughput-s1`。描述注明弹幕模拟环境、运行目的和配置，按需补充更新次数或时间预算。以下命令中的名称、描述和配置均为占位示例。

```bash
magnus job submit \
  --task-name 'clinamen-<model>-<experiment>-s<seed>' \
  --description 'PPO obstacle avoidance in the stg-engine projectile simulator. Objective: <objective>. Config: <config path>.' \
  --namespace Renko6626 --repo-name Clinamen \
  --branch main --commit-sha '<pushed commit SHA>' \
  --gpu-type a100 --gpu-count 1 --cpu-count 32 --memory-demand 64G \
  --ephemeral-storage 20G --job-type B2 \
  --container-image docker://pytorch/pytorch:2.5.1-cuda12.4-cudnn9-devel \
  --entry-command 'bash magnus/train.sh configs/base.toml RUN_NAME'
```

Job 完成后先用 `magnus job status <ID>` 取得 Result 中的 File Custody secret，再用 `magnus receive <SECRET> --output <本地结果包.tar.gz>` 取回。secret 有效期 240 分钟。

`--resume` 指向的 run 目录必须在 Job 启动前已放进 Job 可见的持久挂载路径；目前尚未确认本站给该账号提供的挂载点。

## 旧 CPU 栈检查

涉及 PPO、CUDA 图或 torch／tensordict API 的修改，提交 Magnus 前先在对应旧 CPU 栈运行受影响的已有测试。首次准备示例（`<检查目录>` 自行替换；不要复用旧会话的临时绝对路径）：

```bash
uv venv -p 3.11 <检查目录>/v062
uv pip install --python <检查目录>/v062/bin/python \
  --extra-index-url https://download.pytorch.org/whl/cpu \
  'torch==2.5.1+cpu' 'tensordict==0.6.2' 'numpy<2.3' \
  pytest matplotlib psutil nvidia-ml-py tensorboard magnus/wheels/*.whl
PYTHONPATH=src <检查目录>/v062/bin/python -m pytest -q tests/test_ppo.py
```

最后一行按实际改动选择相关测试。CPU 通过不能替代 CUDA 图在实际 GPU 的验证。

## 项目自有 wheel

本地 `pyproject.toml` 的 `tool.uv.sources` 与 Magnus bootstrap 共用 `magnus/wheels/`。升级时同步 `pyproject.toml`、`uv.lock`、wheel 与 `SHA256SUMS`，核对两端字节一致；构建快照可以基于已核对的源码和补丁，不要求先发布上游 Release。

### 当前版本与来源（2026-12-04）

- 当前 **stg_rl 0.4.18／ENGINE_VER40** 增加逐弹线性 SIZE 和显式原生换型。Python 3.11 与 3.12 共用仓内的 cp310-abi3、manylinux_2_34_x86_64 wheel。24 B／30 B 弹行和 MQ4 输入沿用原格式，半径字段返回当帧有效半径。旧存档与带版本头的回放使用原版本引擎。 与 0.4.17 对拍 699 张启用卡（固定 seed 1、各卡支持的 Hard 或最近档、首个 mark、静止禁射），至首个结段共 1,575,888 帧，事件和有效观测一致。复用 u6000 的 4096 环境、30 线程、40 窗预热／20 窗测量轨迹，6 对交错回放的原生推进与自机判定更新中位耗时为 651／512 ms（旧／新，共享 CPU）。[固定轨迹与测量口径](perf-baseline.md#0417-同轨拆分与观测搬运2026-12-02)
- **stg_rl 0.4.17／ENGINE_VER39** 从引擎本地 `1d826ee` 加本轮修改构建，`build_info().git_sha = 1d826ee-dirty`，内建表哈希 `7091aec34290ffd7`。本地和 Magnus 使用同一个 abi3 wheel。训练使用 24B 紧凑弹行，默认公共协议及回放素材仍使用 30B 行。分项计时 API 为 `step_masked_profiled`。[同轨验证与吞吐](perf-baseline.md#0417-同轨拆分与观测搬运2026-12-02)
- **stg_rl 0.4.15／ENGINE_VER39** 提供 `step_masked_summary`，供 15 Hz 非决策帧使用。它推进世界并返回玩家、事件、终局和最近可碰撞弹的边缘距离。下一次完整观测会补齐冻结槽及局部重置后的实体表。该版 wheel 从已发布源码 `7a6075a`（tag `rl-v0.4.15`）以 `maturin build --release --locked --compatibility manylinux_2_34` 重建，`build_info().git_sha = 7a6075a`，内建表哈希 `7091aec34290ffd7`。替换前 `3794b2d-dirty` wheel 曾在本地栈和 Magnus 对应的旧 CPU 栈对拍，三张真实卡的 1002 次完整观测与 0.4.14 一致，4500 个最近边缘距离与对应 PyTorch CPU 计算逐位一致；新旧两版在本机 8 环境 × 300 步固定种子与动作下，19 项观测缓冲和起点索引逐字节一致。已提交的 15 Hz 双组训练使用各自输入包中的 0.4.14。[精简观测测速](archive/performance/multiframe-and-evaluation.md#15-hz-中间帧精简观测)
- **stg_rl 0.4.14／ENGINE_VER39** 新增 `VecEnv.step_masked(actions, active)`：跳过不活动槽，保留其下一局 ready observation、帧和实体数据，不重复产生终局事件。构建标识为 `3794b2d-dirty`，内建表哈希为 `7091aec34290ffd7`，wheel 路径为 `magnus/wheels/stg_rl-0.4.14-cp310-abi3-manylinux_2_34_x86_64.whl`。本机对照 0.4.13 普通 `step`、0.4.14 普通 `step`、0.4.14 全 true mask：`th06_s1_w01`、`th18_s1_b2`、`th18_s5_b2` 三卡，Hard、6 环境、frame_skip=4、固定 seed/动作序列；随机起点与固定起点各 700 步，所有 18 项有效输出缓冲（含终局统计）和当前起点索引逐步相同，两种起点设置各产生 66 次超时终局。Python 3.11.15 的旧 CPU 栈（torch 2.5.1+cpu、tensordict 0.6.2、numpy 2.2.6）当时使用同一 0.4.14 wheel 完成对照。
- **stg_rl 0.4.13／ENGINE_VER39** 提供评测槽重分配和停驻。已完成的槽可加载新的卡档和局内复制编号。构建标识为 `3794b2d-dirty`，内建表哈希为 `7091aec34290ffd7`。在三张真实卡、6 个环境、相同动作下，普通训练用起点采样和旧固定起点评测各跑 700 步，两个 wheel 的 18 项观测缓冲逐步对拍一致。
- **0.4.12／ENGINE_VER39** 在原生 VecEnv 中支持按槽固定起点，随机种子按同起点的局内序号分配。wheel 从 3794b2d 的源码归档叠加评测相关改动构建，构建版本中的 Git SHA 为 `unknown`，内建表哈希为 `7091aec34290ffd7`。旧 CUDA 作业 19d8e0115e372968 使用提交时打包的 0.4.11。
- 上一版 **0.4.11／ENGINE_VER39**，从 stg-engine main `df6676f` 加本地工作区修改，以 `maturin build --release --locked --compatibility manylinux_2_34` 构建。wheel 的 `build_info().git_sha` 为 `df6676f-dirty`。已发布的[引擎源码 3794b2d](https://github.com/Renko6626/stg-engine/commit/3794b2d0223bd5a11760e01d395fe38c00a09dd7)包含这份 wheel 使用的 33–35 基线和 39 版改动。从该提交的源码树重建后，与训练仓 wheel 在两张工作卡、两种免伤设置下各跑 720 帧，18 项输出缓冲逐帧相同。
- 新版可在编译卡时绑定射击资源。经典训练机体的可选平行直射弹在首次有效命中后消失；内建表仍走原来的贯穿结算。ENGINE_VER37 加入首次命中消耗，38 把敌人强制无敌纳入每局碰撞规则、存档与引擎回放。训练配置的选择方法见[配置说明](../configs/README.md)。xform 段池仍为 **2048**；已撤回的 0.4.8／ENGINE_VER36 曾使用 4096 段。
- 0.4.11 修正活动血条的大血量溢出，真实 HP、伤害与 ECL 血线沿用整数。TH06 一面道中首波和 TH18 四面末符各 420 帧、18 项 wheel 缓冲与 0.4.10 逐帧一致。三段标准场景的本机新旧 release 和新版 debug 校验和一致。
- 0.4.10 与 0.4.9 本地对拍：未指定无敌开关时，TH06 一面道中第一波和 TH18 一面首符各 2 个环境、420 帧、18 项缓冲逐帧相同。
- 0.4.9 与 0.4.7／ENGINE_VER35 对拍：使用默认表，TH06 一面道中第一波和 TH18 一面首符各 2 个环境、320 帧、18 项缓冲逐帧相同。新表在 Python 环境验证了单路与双路命中扣血、发射间隔及前排遮挡。引擎默认三段 golden 与本轮改动前逐字节一致。
- 默认仍为 LEGACY／擦弹开启。0.4.5→0.4.6 的 ENGINE_VER32 修改了擦弹统计，旧版 graze 不能直接作同口径对照；该轮三卡回放其余缓冲一致。校验值只维护在 lock 和 `SHA256SUMS`，不在记忆另抄一份。
- `stgagent` wheel 为 0.1.0，来自 `stg-agent-proto` 的 `v0.1.0`（`6b61fa052640377d640e5a7ecee9641b6ac3df96`）。

早期接入的来源与检查分别见 [0.4.3](practice-cards/reports/performance/stg-rl-043-adoption.json)、[0.4.4](practice-cards/reports/performance/stg-rl-044-adoption.json)、[0.4.5](practice-cards/reports/performance/stg-rl-045-adoption.json)；更早实验保留当时版本，不因升级改写其结果。

## 续训与结果保留

续训目录必须先放到 Job 可见的位置；本页尚未登记可直接复用的本站持久挂载路径，实际使用前核验。File Custody 是结果取回渠道，不能作为唯一长期存储；手动终止的工作区丢失风险见上文。迁移初期的锁定环境、专用镜像等建议不再列为当前自动执行待办，研究顺序以[下一步](next-steps.md)为准。

## 日志与指标

终端日志记录训练、评测和检查点。复算与绘图使用 `metrics.jsonl` 和 `eval/*.json`。日志里的 Completion rate 对应 `survival`，Time in target area 对应 `in_r_frac`。评测产物记录场景 ID 和难度，场景来源见[场景目录](../cards/README.md)。

Magnus 参考：`/data/sunyunbo/magnus-docs/official/docs/internals/job-runtime.zh-CN.md` 与 `.../uv-image.zh-CN.md`。
