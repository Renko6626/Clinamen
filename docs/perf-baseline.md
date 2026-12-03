# 训练性能与设备对照

本页记录现行 10 Hz 流水线的测量方法、历次工程优化及最新 A100 实测。2026-12-03 最终生产默认版在同分配 A/B 上由 174.9k 提升至 200.5k 世界帧/s（+14.6%，共享 CPU 负载较重）。不同作业的绝对吞吐不可直接视为同机优化幅度。

- [最新 A100 实测（2026-12-03）](#10-hz-rl-传输窗口批推与-ppo-计算优化2026-12-03)
- [历史 15 Hz、评测动态池、全局 MQ4 与 56 弹/GRU 短测](archive/performance/multiframe-and-evaluation.md)
- [历史 Vast、K64、K128、SA2 与 CPU 推理](archive/performance/pretraining-hardware.md)
- [独立 CPU 模拟吞吐与内存](2026-11-15-cpu-simulation-profile.md) · [逐弹全局模型成本短测](experiments/mq-global.md#成本短测)

## 10 Hz (`hold6`, 4096×20) 流水线剖析与 Batch 1 性能优化（2026-12-02）

目标配置为本轮所用的 10 Hz 最佳路线（[u4000 配置](../configs/exp-killable-hard-gru128-hold6-q12-mixed-null-targetvalid-ln-noquickshift-s20-lam95-u4000.toml) / [u6000 配置](../configs/exp-killable-hard-gru128-hold6-q12-mixed-null-targetvalid-ln-noquickshift-s20-lam95-u6000.toml)：`4096 envs × 20 steps × 6 ticks = 490.6k` 世界帧/更新，`set_attn_mq_gru` + `readout_null=true` + `gru_layer_norm=true` + `target_valid=true` + `hold6` + `motor.slow=true` + `request_reward=true` + `hit_extra=[0,2]` + `mixed_v1` + `num_minibatches=16` + `update_epochs=4`）。

### 测量口径与对照结果

Magnus B2，1× NVIDIA A100 80GB PCIe / 32 CPU / 48G RAM（`env.threads = 30`，Py3.11 / torch 2.5.1+cu124 / tensordict 0.6.2）。固定加载 `u6000.pt` 权重与最终 `u6000` 课程权重，先预热 40 个窗口，再跑 20 次真实 PPO 更新（`u1–u5` 剔除编译与图捕获预热，`u6–u20` 统计稳态，其中每 5 次做一次同步 `PhaseTimer`，其余 12 次计为非同步稳态吞吐）。平均活动弹数约 `946k–961k` 行。

| 版本 | 引擎与代码基线 | 非同步单步中位 | 非同步稳态吞吐 | 同步单步总耗时 | 4000 upd 纯训练外推 | 相对旧 u6000 / 新基线 |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| 历史 `u6000` 正式训练 | `stg_rl 0.4.15` (`3794b2d`) | `3,507.0 ms` | `139,700 wf/s` | `3,598.0 ms` | `3.90 h` | 基准 |
| 新内核基线（Job `fdd3eed625e39dc6`） | `stg_rl 0.4.15` (`7a6075a`) | `2,957.6 ms` | `166,472 wf/s` | `3,258.5 ms` | `3.29 h` | `+19.2%` / 基准 |
| **Batch 1（Job `126fb2e739fb08b7`）** | **`stg_rl 0.4.16` (`1d826ee`) + 流水线优化** | **`2,245.5 ms`** | **`217,613 wf/s`** | **`2,475.2 ms`** | **`2.50 h`** | **`+55.8%` / `+30.7%`** |

### 分阶段实测对比（同步口径，ms / update）

| 阶段 | 新内核基线 (`fdd3eed625e39dc6`) | Batch 1 (`126fb2e739fb08b7`) | 变化 | 归因 |
| --- | ---: | ---: | ---: | --- |
| `env_step` (Rust) | `897.9` | `801.2` | `-96.7 (-10.8%)` | `stg_rl 0.4.16` 将 `step_masked_summary` / `step_masked` 接入 NUMA local-first 微片调度 |
| `h2d_state` | `378.6` | `166.5` | `-212.1 (-56.0%)` | `_post_graph` 融合 + 零拷贝 f32 `_draw_hit` + `MixedIntent` f32 逆 CDF / `BLOCK=64` 预抽 |
| `h2d_finish` | `73.3` | `12.1` | `-61.2 (-83.5%)` | `_decode_tick` 并入 `_post_tick_graph` + 紧凑行镜像 |
| `h2d_copy` | `155.8` | `128.5` | `-27.3 (-17.5%)` | `lmax == 0` 跳过激光 H2D 与解码 |
| `h2d_bullets / enemies / lasers` | `77.3` | `73.9` | `-3.4` | 完整边界解码（待 Batch 2 用 CSR `enemies/lasers` 压降） |
| rollout 未计时胶水（`pre/motor/D2H`） | `382.7` | `178.6` | `-204.2 (-53.3%)` | `_pre_graph` 融合 `request_reward` + `MotorLayer.apply` + `buttons` |
| `reward`（+ `tracker`） | `119.9` | `114.9` | `-5.0` | `FastCudaGraph` 消除 `tensordict 0.6.2` 每次 replay 的 `torch.cuda.synchronize()`（主要体现在非同步 `-712 ms`） |
| `featurize` + `policy` | `157.0` | `150.0` | `-7.0` | `FastCudaGraph` + `_EfficientAttentionWithNull` |
| `pop_finished` | `95.3` | `12.9` | `-82.5 (-86.5%)` | 设备端 `nonzero` 筛选终局再 D2H（传输量 `~91 MB → ~60 KB`） |
| `update`（`update_minibatches`） | `866.8` (`861.4`) | `798.0` (`788.9`) | `-68.9 (-7.9%)` | `_EfficientAttentionWithNull` 精确 `K=64` LSE 绕过 `K=65` CUTLASS tile 溢出（`-60.8 ms`）+ `[N, T]` 零拷贝切分（`-15 ms`）+ `Adam(fused=True)` |
| **合计（同步 / 非同步）** | **`3,258.5` / `2,957.6`** | **`2,475.2` / `2,245.5`** | **`-783.3` / `-712.1`** | — |

### 剖析发现与 Batch 1 落地清单（零语义改动）

- **根因证据**：基线细分剖析（[baseline summary.json](../runs/research/perf-10hz-baseline/results/summary.json)）定位了五处主要浪费：(1) `stg_rl 0.4.15` 中 `step_masked_summary` / `step_masked` 未切到 `run_local_first` 调度，且 `set_hit_radius_extra` 每步 `.tolist()` 逐元素转换占 `159 ms`；(2) `pre_motor_apply`（`250 ms`）与 `MixedIntent` `float64 multinomial`（`179 ms`）每更新发射数百个碎核；(3) `tensordict 0.6.2` 的 `CudaGraphModule` 每次 replay 强制调用 `torch.cuda.synchronize()` 并逐输出 `.clone()`（`tensordict 0.14` 仅在捕获期同步）；(4) `readout_null` 拼接 `K=64 → K=65` 跨过 CUTLASS tile 边界（实测 64 mb：`K=64` `91.5 ms` vs `K=65` `152.4 ms` vs `K=72` `152.9 ms`）；(5) `pop_finished` 把整批 `[120, 4096, C]` 拷回 CPU 再筛选（`95 ms`）。
- **已合入改动**：
  - `stg-engine`（commit `1d826ee`，`stg_rl 0.4.16`，`ENGINE_VER=39` 不变）：`step_masked_summary` / `step_masked` 切换至 `run_local_first` + `encode_csr_sticky`；`set_hit_radius_extra` 支持零拷贝 `PyArray1<f32>` / `PyArray1<f64>`。
  - `Clinamen`：`src/stgtrain/rollout_graph.py` 新增原生零同步 `FastCudaGraph`（`torch._foreach_copy_ → replay → _foreach_copy_`）并接管 `RolloutGraphs` 与 `EnvWrapper` step 图；`src/stgtrain/envwrap.py` 接入 `_pre_graph` / `_post_graph`、零拷贝 `_draw_hit`、`BLOCK=64` 镜像预抽、空激光快路径与紧凑行镜像；`src/stgtrain/intent.py` 改 float32 逆 CDF + `BLOCK=64` 预抽；`src/stgtrain/episodes.py` 改设备端终局筛选；`src/stgtrain/models/set_attn_mq.py` 新增 `_EfficientAttentionWithNull`（CUDA 且 `k % 8 == 0 and dk % 8 == 0` 启用，ONNX/CPU 走原拼接路径）；`src/stgtrain/ppo.py` 启用 `Adam(fused=True)` 与 `[N, T]` 零拷贝切分。
- **验证证据**：A100 真机对拍（[batch1 summary.json](../runs/research/perf-10hz-baseline/batch1_results/results/summary.json)）：`_EfficientAttentionWithNull`（eager 与 `torch.compile`）FP32 前/反向最大差 `< 1e-6`、BF16 `1 ULP`（`0.0078`）、空行 `0.0`；`EnvWrapper._step_graphs` + `RolloutGraphs(FastCudaGraph)` 512 局逐位一致（`mismatches=[]`、`max_rew_diff=0.0`、`max_feat_density_diff=0.0`）；本地 Py3.12（torch 2.14 / td 0.14）与旧 Magnus CPU 栈 `runs/.v062-cpu`（Py3.11 / torch 2.5.1 / td 0.6.2）12 套核心单测均 `167 passed, 1 skipped`，`tests/test_export_onnx.py` `27 passed`；`stg-engine` `cargo test --workspace` 1,325 全过、`verify-tables` / `clippy` / `fmt` 全过。

### 0.4.17 同轨拆分与观测搬运（2026-12-02）

用 u6000 权重和最终课程分布在 CPU 采样决策，记录运动层执行后的按钮、活跃掩码、重置和判定半径写入。4096 环境、30 线程，预热 40 个决策窗口后测 20 个窗口，实际推进 491,313 个世界帧、终局 82 次。每步平均约 79.3 万条 cap 内弹行。复测入口为 [profile_env_step.py](../scripts/diag/profile_env_step.py)，默认记录 CPU 轨迹，重放可指定 30B / 24B 行和 CPU / CUDA 距离舍入方式。

**观测构造的墙钟成本。** 同一诊断二进制中预触达并复用两套缓冲，在同一线程亲和性下逐调用交错执行，一组生成正常 24B 训练观测，另一组保留世界推进、事件、终局重置、掩码和调度，跳过观测导出。8 对回放全部使用相同轨迹和 CUDA 距离舍入。361 个调用的转移、最终 4096 个世界校验和以及恢复出的完整边界观测均一致。[原始对照](../runs/research/perf-env-step/sim-vs-observation-wall.json) · [录制输入与诊断补丁](../runs/research/perf-env-step/replay-inputs.tar.gz)

| 原生调用，每 20 窗口 | 正常导出中位 ms | 关闭观测中位 ms | 配对差中位 ms | 关闭观测后耗时占原耗时（配对中位） |
|---|---:|---:|---:|---:|
| 100 个摘要帧 | 450.87 | 440.06 | 7.79 | 98.2% |
| 20 个完整帧 | 119.97 | 89.45 | 31.09 | 74.1% |
| 全部 120 帧 | 565.56 | 527.97 | 33.18 | 94.1% |

各列分别取中位数。全部帧的配对保留比例范围为 86.3%–95.1%；改为逐段连续回放时中位为 97.6%。关闭导出的一组仍执行原生环境管理与并行调度。另一次独立插桩回放中，将各线程已计的 `Env` 和观测区间求和，世界核推进占 10.384 / 11.481 工作者秒（90.4%），摘要帧为 93.3%，完整帧为 78.5%。分母不含线程等待，不能与墙钟百分比相加。CPU 共享负载、两组并存的工作集和缓存状态会改变墙钟。这组测量独立于 A100 训练入口的 D2H、H2D、解码和策略推理。

**保留的实现。** 摘要仍返回精确最近弹边距，连续活跃弹用 AVX2 分组计算，按设备保留相同的浮点运算顺序。完整训练观测直接写 24 字节的六个 int32（位置、速度、半径、可碰撞位），省去训练未读的角度和速率计算，解码只需一次 float 转换。通用引擎接口默认沿用 30B 协议，回放渲染显式使用该协议。CUDA 单 VecEnv 把每个摘要帧的 6 笔小拷贝合成 1 笔。完整帧按敌机和激光各自的实际行数打包，传行内容与索引，在设备上恢复解码所需的布局。活行超过当前解码宽度的四分之一时走整表直传。普通更新跳过只供同步计时轮使用的计数归约。

固定轨迹的 20 个边界平均每环境只有 5.78 个敌机、2.35 条激光；每批最大激光数却始终达到 64。按实际行数计算，观测 H2D 载荷从 1.738 GB 降到 0.462 GB（−73.4%），提交从 820 笔降到 280 笔。其中敌机表 965 → 25.6 MB、激光表 252 → 10.8 MB（含行索引）、子弹表 481 → 385 MB。A100 PCIe 同轨行数微测（6 轮）包含主机准备、H2D 和目标表构造。两张实体表整表直传、CPU 按宽度分档、只打包活行（Torch index_select）分别为 68.3、61.5、39.5 ms。CUDA 二维拷贝探针为 33.5 ms，需要单独绑定 CUDA 运行时；生产路径使用现有 Torch 接口，并把无效行清零。微测只对有效行做精确对拍，未计入生产额外清零的成本。[载荷明细](../runs/research/perf-env-step/transfer-volume.json) · [A100 六轮实测](../runs/research/perf-env-step/a100-entity-transfer.json)

同一 0.4.17 wheel 的 30B / 24B 对照中，完整帧写弹行的工作线程累计耗时下降 63%–65%。旧版 0.4.16 到新版 0.4.17（24B）的原生调用及判定半径更新中位耗时，CPU 舍入为 559.1 → 523.6 ms，CUDA 舍入为 580.1 → 578.6 ms。两者都在同一共享 CPU 宿主上重放，实际 GPU 训练吞吐另计。两种舍入下 30B、24B 和插桩 24B 均通过全部 361 次有效观测对拍。[逐轮结果及测试条件](../runs/research/perf-env-step/final-4096.json)

**A100 训练入口阶段结果。** 活行方案前的分档版本做了固定请求的交错 rollout 对照（4096×20、hold6、BF16、CUDA 图、固定 u6000 权重，策略未启用 torch.compile）。每臂两组，每组 6 次普通采样，两组等帧数汇总后旧版 276.7k、新版 281.1k 世界帧/s。同步轮的子弹解码约 31 → 23 ms，但拷贝阶段约 154 → 174 ms，这促使后续用真实行数比较活行方案。分档版单独完成了 20 次真实 PPO 更新，稳态 12 轮合计 211.4k 世界帧/s，中位 2.313 s/update；同一分配下的旧版完整 PPO 未完成。最终活行版已完成本地两套 CPU 栈回归和 A100 实体搬运微测，生产入口的 A100 配对 rollout、CUDA 集成回归与整轮 PPO 吞吐复测按用户安排延期。两份待分配的 B2 作业已终止。[固定请求 rollout](../runs/research/perf-env-step/3d2a6ba4f79b5bab/rollout-matched-log.json) · [分档版 PPO](../runs/research/perf-env-step/3d2a6ba4f79b5bab/ppo-0.4.17.json)

**收尾与复测约定（2026-12-02）。** 最终活行补丁在本地与 Magnus 对应的旧 CPU 栈各通过 80 项相关测试，各跳过 4 项 CUDA 专用测试。北京时间 18:29 的 Magnus 快照显示，6 张 A100 均由 A2 作业占用，集群排队数为 0；两份环境短测（`3d2a6ba4f79b5bab`、`3b838bdc1a32a23f`）均已确认为 `Terminated`。截至当日收尾，最终活行版未与 0.4.16 完成同分配生产 PPO 对照。次日使用 0.4.17 作为新基线继续 A100 验证与优化，结果见下节。

### 10 Hz RL 传输、窗口批推与 PPO 计算优化（2026-12-03）

在当时的 `main` 工作区（沿用 `stg_rl 0.4.17` 活行打包与 24B 弹观测，未改 `stg-engine`）上分三步完成了纯 Clinamen 侧优化与三次同分配 A100 B2 实测（1× NVIDIA A100 80GB PCIe / 32 CPU / 48G / `env.threads=30`，Py3.11 / torch 2.5.1+cu124 / tensordict 0.6.2，固定 `u6000.pt` 与课程权重，40 窗预热 + 20 次更新，排除前 5 轮及每 5 轮同步点，统计 12 轮非同步稳态）。

1. **基线深度剖析与 Batch 1 RL 清理（Job `8483e8fe61345a5f`，46 min）**：
   - 落地特征化死计算清理（`v3+` 跳过重复 `v1` 敌机 Top-K、`static/dt=false` 去占位、`v8` 激光先选 8 行再算特征，同步 ONNX 导出）、`MixedIntent` 固定 CDF 64 帧整块转换、活行打包缓冲复用与单帧 `buttons+active` D2H 合并。CUDA `gpucheck`、1,032 组特征对拍、传输对拍及 192 tick 轨迹对拍全部通过（28 项浮点 `max_abs = 0.0`）。
   - 同步 `featurize` 实降 **10.0 ms/upd**（`83.3 → 73.3 ms`），`env_step_d2h` 降至 `10.5–11.5 ms`。
   - **关键归因结论**：(a) 真实 `u6000.pt` 完整 `--resume` 对照证实旧快照 `Adam(fused=None)` 已被 `torch.compile` 融合，生产图耗时 `781.9 ms`（裸图 `12.39 ms/mb`），并不慢于 `fused=True`（`789.4 ms` / `12.49 ms/mb`）；(b) 生产 TD 链式调用 vs 裸图 replay 仅差 `~0.13 ms/mb`，非头号瓶颈；(c) 分区诊断（97.5% 核覆盖）拆出 PPO update 中 `joint_sa`（26.1%）+ `readout`（24.9%）占 **51%**、`GRU+LN` 13.0%、`encoder` 12.4%、`density` CNN 9.7%、`enemy` 6.3%，生产 686 核图内核间空档 `71–104 ms/upd`；(d) Rollout 真实 PCIe DMA 仅 `43.5 ms/upd`，而 120 次往返、打包解码、状态胶水与每更新数 GB GPU DtoD 拷贝占绝大部分非模拟开销。[原始结果](../runs/research/perf-rl-b0/received/8483e8fe61345a5f/results/)
2. **测试启动瘦身 + Rollout 窗口批推/直通解码/合图 + PPO 四开关剖析（Job `1c846ab1000d360c`，16 min）**：
   - **启动瘦身**：`train.py` 延迟导入 `plots`，短测改用离线小 wheelhouse（去 `matplotlib`/`tensorboard`/`pytest`）+ 平台预装 SDK 探测 + 普通吞吐臂共享同 Job Inductor/Triton 缓存，启动从 **6 分 14 秒压至 32–36 秒**，日常双臂 A/B 全程压至 **8.5 分钟**。
   - **Rollout 落地**：新增 [window_batch.py](../src/stgtrain/window_batch.py) 实现 `hold6` 6 帧窗口批推（预推 6 帧 motor 按键并单次 D2H，动作 D2H 从 120→20 次/upd，CPU 仍按真实 `done` 截断调用 6 次原生步进与终局 `_draw_hit`）；活行打包改前缀槽号直通解码；[rollout_graph.py](../src/stgtrain/rollout_graph.py) 合并边界 `reward + featurize` 复读同一观测。实测非同步 rollout **`1,625.6 → 1,312.2 ms`**（**-313.4 ms / -19.3%**），GPU DtoD 拷贝 `6.21 → 3.97 GB`（**-2.24 GB**），`h2d_s` 减半。
   - **PPO 四开关实测红黑榜**（×64 mb 分区对照）：FP32 密度 CNN `channels_last` **-16.5 ms**（布局转换归零）、GRU 分组 LN（60→40 次 LN）**-11.9 ms**、敌机 K/V 合并投影 **-4.4 ms**；而四查询 `readout` 去掉全有效 mask 后在 `Q=4` 切到 FlashAttention 反而 **+84.5 ms 严重回退**（总 update `789 → 859 ms`），立即撤除。[剖析结果](../runs/research/perf-rl-b0/received/1c846ab1000d360c/results/)
3. **撤除回退分支并全量转正生产默认（Job `21510fb405a1647c`，8 分 31 秒）**：
   - 删除 `readout` 无 mask 分支，将上述 3 项 PPO 正收益优化与 Rollout 窗口批推/直通解码/边界合图均设为生产默认（100% 兼容旧 `u4000.pt`/`u6000.pt` 权重与 ONNX 导出；本地 Py3.12 与旧栈 `runs/.v062-cpu` 核心回归各 `147 passed, 4 skipped` + 扩展 `46 passed`，真机 CUDA 38 窗窗口对拍 `exact`）。

| 同分配 A/B 作业（0.4.17，同一 32 CPU / A100 节点） | 对比臂 | 非同步中位 ms | 非同步 Rollout ms | 非同步 Update ms | 非同步稳态 wf/s | 相对同机基线 |
|---|---|---:|---:|---:|---:|---:|
| Job `1c846ab1000d360c`（含 readout 回归项） | Batch 1 → 候选（4 开关） | `2,434.7 → 2,191.0` | `1,625.6 → 1,312.2` | `789.2 → 859.2` | `198.7k → 223.6k` | `+12.5%` |
| **Job `21510fb405a1647c`（最终生产默认，重共享负载）** | **Batch 1 → 生产默认** | **`2,830.1 → 2,467.2`** | **`2,015.5 → 1,682.2`** | **`788.4 → 767.2`** | **`174.9k → 200.5k`** | **`+14.6%` (`-362.9 ms`)** |

两次作业期间宿主机共享 CPU 负载不同（`env_step_summary + env_step_full` 在 `1c846ab1000d360c` 为 `~845 ms`，在 `21510fb405a1647c` 升至 `~979–1,029 ms`）；仅同分配内直接比值有效。生产默认版单步相对 Batch 1 稳定净省约 **`~340–363 ms/upd`**（Rollout `-313~333 ms` + Update `-21 ms`），Torch 峰值分配显存 `2,673 → 2,733 MiB`。[最终 A/B 原始结果](../runs/research/perf-rl-b0/received/21510fb405a1647c/results/)
