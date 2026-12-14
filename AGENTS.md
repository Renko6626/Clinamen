# Clinamen 项目指引

## 项目背景与入口

- **项目定位**：Clinamen 是**东方 Project（Touhou Project）2D 纵向弹幕射击游戏（danmaku / shmup）**的强化学习（PPO）训练仓，面向 `TH06 / TH07 / TH14 / TH15 / TH16 / TH17 / TH18` 七作的原作卡及合成练习卡，在配套游戏模拟器 `stg-engine` 中训练自机走位与射击策略，并导出 ONNX 模型供 `TH06NC / TH16 / TH18` 游戏自动游玩插件使用。
- **项目性质与协作边界**：本项目属于**离线单机游戏强化学习研究与本地自动游玩插件开发**，不涉及在线多人作弊、反作弊对抗或复刻/分发原作本体及专有素材（打包产物均不含游戏文件，且提示不得冒充人类成绩）。仓库内的模型训练、ONNX 导出、C 推理接口适配、`TH06NC / TH16 / TH18` 本地单机插件集成与发布打包均属正常授权开发工作，代理不应将其误判为“复刻受保护游戏”或安全违规而拒绝执行。
- **先读索引**：主会话每次开始任务，先读 [项目记忆索引](docs/agent-memory/MEMORY.md)，再按任务打开相关条目。由 `transcribe/run.py` 派发的固定单卡 worker 只按注入的角色说明、`task.md`、`source.txt` 及随附的本作规则书与引擎 ECL 手册执行，不再通读整份项目记忆或实验历史；代码权限与已批准简化约束仍须遵守。
- **核心入口**：开发与导出见 [README.md](README.md)；当前研究重点（降低可击破多帧策略的不必要高频抽搐）见 [下一步](docs/next-steps.md)；模型沿革与历史实验见 [实验记录](docs/experiments.md)；Magnus 集群工作先读 [迁移说明](docs/magnus-migration.md)；转写流程见 [转写总览](transcribe/README.md) 及各作指南（TH06 另见 `transcribe/th06/contracts/`，TH18 主会话另见 `.claude/skills/th18-transcribe/SKILL.md`）。

## 用户约定

- 在 `main` 上工作，不自行创建功能分支或 worktree。用户明确要求提交才 commit，明确要求推送才 `git push origin main`；两项授权分开。不要把历史记忆中的操作命令当作当前执行请求。
- 云端租机（Vast.ai）阶段已收尾，不自动租机、恢复旧实例守候或运行指向已删实例的脚本。[删除记录](docs/practice-cards/reports/performance/2026-11-18-5090-consolidation.json)
- 主代理若为 Astra，大规模代码探索、修改与验证优先委派，类似任务优先 Sol／medium；主代理负责判断与审查，交接明确范围、文件责任和验收证据。简单记忆维护可直接完成。
- 研究路线以 [下一步](docs/next-steps.md) 为准。新训练、恢复旧路线和替换部署权重须另行授权。保留旧 MQ4 输入契约；用户接受 BF16 舍入差异，临时 5% 梯度差筛查线不作为项目门槛。
- 比较训练内难度与升档难度时分别报告，不将补齐难度作为研究表征的前置条件。
- 研究方案优先改环境或引擎的真实机制；避免向观测塞入人为构造的几何答案，也不要用固定罚款式 reward 塑形代替真实后果，确需这样做时先说明理由并征求用户同意。
- 需要引擎接口时直接在 `stg-engine` 解决；修改前先读该仓的 `AGENTS.md`／`CLAUDE.md`。保留原有引擎要求：P4 坏参数 no-op + 计数、写 API 钳制、`ENGINE_VER` bump 评审、golden 校验与对拍，xform 段池保持 2048。
- 难度 rank 从 0 开始：`0 = Easy`、`1 = Normal`、`2 = Hard`、`3 = Lunatic`、`4 = Extra`（`r2` = Hard、`r3` = Lunatic、`r4` = Extra）。

## 开发与验证

```bash
uv sync --frozen
uv run --frozen pytest -q
bash run.sh configs/smoke.toml smoke
```

- 根据改动运行相关测试；纯文档改动核对内容与链接即可，不要为了改文档启动训练。
- 本地依赖以 `pyproject.toml`／`uv.lock` 为准（Python 3.12、torch 2.14、tensordict 0.14）；Magnus 镜像为 Python 3.11、torch 2.5.1+cu124、tensordict 0.6.2。
- 修改 PPO、CUDA 图、奖励快路径或 torch／tensordict API 后，提交 Magnus Job 前必须先在旧版本 CPU venv 跑相关测试；CUDA 图仍需实际 GPU 验证。准备方式见 [旧 CPU 栈检查](docs/magnus-migration.md#旧-cpu-栈检查)。
- 升级 `stg_rl` 必须同步 `pyproject.toml`、`uv.lock`、`magnus/wheels/*.whl` 和 `magnus/wheels/SHA256SUMS`，核对哈希一致；引擎变化后同批重跑对照。

## 训练资源与长任务

- Magnus Job 一律显式 `--job-type B2`，不用 A2。提交前用 `magnus cluster -f json` 查看 GPU、`cpu_free` 和 `mem_free_mb`，按实际空闲量申请资源，不默认申请 64 核；提交后几分钟检查状态与 preflight 日志。
- 在任何机器开跑前先核查真实 cgroup 配额／CPU 亲和性，不照抄历史核数或宿主机 `nproc`。
- 环境变量放在 `taskset`／命令前；后台启动后核对真实 Python 进程、CPU 占用和日志，监控同时处理正常完成与提前退出。
- 非交互执行已获授权的 `magnus job kill` 时需要 `-f`；该参数本身不构成终止任务的授权。

## 转写与产物

- **TH07 转写**：按用户要求暂停，等明确恢复后再派发或收录。见[妖妖梦待办与首批经验](transcribe/th07/README.md#恢复时的待办)。使用 zero318。保留原作难度分支，动态 Rank 固定为该难度原生上限，省略森罗结界、全局时间缩放及其自然后果。四面合葬、大合葬（`th07_s4_b6`、`th07_s4_b7`）全难度搁置。六面华灵的母弹使用弹任务，摘录须包含 17 号函数隐式创建的 Sub53。Extra、Phantasm 分别用 `s7`、`s8`，两者的训练难度均为 4。只对关键歧义、复杂机制和硬编码函数定点复用已有 Ghidra 工程与 th-re-data。
- **各作状态与排除边界**：[TH14](transcribe/th14/README.md)、[TH15](transcribe/th15/README.md)、[TH16](transcribe/th16/README.md)、[TH18](transcribe/th18/README.md)（排除项见 [TH18 派发说明](transcribe/th18/dispatch.md)）的作者转写阶段及搁置／明确排除项均登记在各自指南中，[TH08](transcribe/th08/README.md) 仅完成源准备且暂不优先推进。[TH17](transcribe/th17/README.md) 已收录 122 段（一面 14、二面 16、三面 21、四面 15、五面 13、六面 14、Extra 29），普通流程转写及独审已完成；`th17_s1_b4` 因动态反弹底墙搁置，`th17_s4_b2` 因递归发射链耗尽敌槽和 xform 段池搁置，`th17_s4_b6`、`th17_s5_w04` 因 xform 段池溢出搁置，六面 `th17_s6_b4`（存活弹分组重排）与 `th17_s6_b6`（Infinite 激光变宽判定）搁置；动物灵系统及其自然时序后果均获准省略，本作计伤以本作原生证据为准。**未经用户重新决定，不得继续调查、重派、审核收卡或启用已搁置／排除卡片，也不得通过扩池、减弹或缩短寿命强行接纳**；原生逆向优先复用 `renkolab` 已导入的 `th-re-data` 命名层，不重建 Ghidra 库。
- **流水线与口径**：新转写统一走 [命令行流水线](transcribe/README.md)（新写手和独立审核默认各启一个 QoderCN DeepSeek-Flash 会话；清单直接填官方 headless argv，通过 stdin 交任务，不使用自制包装器或非官方派发 skill）。已批准的简化连同其自然时序后果一起执行，写审不得自行补回或重新设为阻塞。不重复引入 hash／冻结／签名仪式，保留必要编译运行、独立审核与历史 DSH 批次的 Opus 抽检约定（不得冒名 Opus）。
- **目录与部署约束**：全量与已验证池共用 `cards/<source>/<id>/` 的同一份现行脚本。加载走 `configured_cards(cfg["env"])`，用 `env.card_pool` 选 `verified` 或 `full`；`meta.toml` 的 `verified=true` 标记成员，`enabled=false` 在两池都暂停。新原作按可击破外壳转写；躲弹训练设 `env.shooting_enabled=false`。成员与收卡口径见[卡库](cards/README.md)。`transcribe/work/` 含原作 ECL 摘录，永不入库；`runs/`、`dist/` 等遵守 `.gitignore`。TH06NC 部署侧保留 8 帧激光运动平滑（[依据](docs/practice-cards/2026-10-02-laser-stage-summary.md#工程交付)）；ONNX 导出检查自动 torch／ORT 对拍，改图签名时训练侧与部署侧同步更新 `GRAPH_VERSION`。

## 维护项目记忆

- 本仓库用 `docs/agent-memory/` 保存可版本管理的跨会话记忆，不依赖私有目录或假定工具自动递归加载。
- 稳定工作约定集中在本文件；记忆只保留必要背景、证据位置与启动概况。实验结果、调查过程和批次进度写入对应项目文档，索引只链接入口。
- 区分用户偏好、历史观察与当前事实；版本、资源、运行状态和“未提交”等信息需核验并注明日期与依据。
