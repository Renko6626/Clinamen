# ECL 转写与独立审核

`transcribe/run.py` 按卡调度作者、机器验收和独立审核。工作稿留在 `transcribe/work/`；操作者显式收卡后，训练与试玩才会从 [统一卡库](../cards/README.md) 读到它。

## 一份清单

把任务清单放在本地批次目录。每个角色各启一个新的官方 CLI 进程，执行器设定 cwd，把角色说明和实际文件路径交给 stdin。默认写手与审核者均用 **QoderCN 的 DeepSeek-Flash**，分别启动会话。清单例中的路径相对清单，模型与参数直接传给 CLI。

```json
{
  "writer": ["qodercn", "-p", "--model", "deepseek-flash", "--permission-mode", "auto", "--no-session-persistence", "-o", "json"],
  "reviewer": ["qodercn", "-p", "--model", "deepseek-flash", "--permission-mode", "auto", "--no-session-persistence", "-o", "json"],
  "references": {
    "受击和结段": "../../contracts/killable.md",
    "本作受击规则": "../../th18/enemy-state.md",
    "ECL 签名": "/path/to/stg-engine/docs/ecl-lang/7-reference.md"
  },
  "tasks": [
    {"id": "th18_s1_b2", "dir": "th18_s1_b2"}
  ]
}
```

2026-12-04 本机实测 CN 入口 `/data/sunyunbo/.qoder-cn/entry/qodercn`，版本 1.1.103。`qodercn --list-models` 显示 `DeepSeek-Flash`；以上模型参数可用，直接管道输入即可，无需位置参数，返回结果内计量键为 `dfmodel`。另在两个全新临时会话中，分别从作者和审核 cwd 读取指定参考、写出正确的测试值。本机国际版 `qoder` 入口提示未安装 CLI。换机器先安装并登录官方 CN CLI，用 `--list-models` 核对账号可见模型。权限由 CLI 决定；不传令牌、不自动换模型、不绕过批准。

`references` 只列本批实际需要的普通文本文件；worker 读这些文件的真实路径，整批共用。按需列出本作规则、引擎签名和有关专题，勿传目录、游戏包或全套历史记录。各卡可用 `writer` 或 `reviewer` 替换整条 argv。

## 每卡材料

- 准备者提供 [task.md 模板](templates/task.md)、`source.txt`（原文件、行号、入口与依赖闭包）及实射所需的源依据。作品入口见 [TH06](th06/README.md)、[TH07](th07/README.md)、[TH08](th08/README.md)、[TH14](th14/README.md)、[TH15](th15/README.md)、[TH16](th16/README.md)、[TH17](th17/README.md)、[TH18](th18/README.md)。排除、暂缓和停用边界以各作指南为准。
- 作者只写 `card/<id>/{main.ecl,辅助.ecl,meta.toml}`、`report.md` 和必要自检；报告首行必须为 `status: done` 或 `status: blocked`。审核者只写 `review/verdict.json` 和必要数值锚点。两种角色的具体要求见[作者契约](contracts/transcribe.md)和[审核契约](contracts/review.md)。
- 准备者在任务根的 `shot_probe.json` 写下代表难度、种子、走位和源预期。禁射与开射使用同一份已编译 ECL 和相同走位，只切换射击键。按[可击破契约](contracts/killable.md)核实际命中、血量、退场／反击或耐久结束。原文、探针和报告都留在工作区。

### 实射探针怎么填

`kind` 取 `boss`、`wave` 或 `durability`。`rank` 须在卡声明的区间内。`inputs` 按累计结束帧给出走位，例如 `{"until": 360, "directions": []}` 表示前 360 帧站定。禁射与实射共用走位；默认实射持续开火。保留轨迹的逐帧按钮可用 `stgtranscribe.shot_probe.inputs_from_buttons` 转成同格式。

`assertions` 给两种模式分别写有出处的预期。每条指定 `mode`（`no_shot` 或 `live`）、`frame`、`metric`、`source`，用 `eq` 或 `min/max` 判断。以实际敌编号读取 `enemy_hp`、`enemy_present` 时加 `enemy_id`。还可以检查命中、同帧击破、活弹或段结束事件；`segment_end` 取 1 非符／波次结束、2 收符、3 符卡失败、4 关卡结束。自机提前死亡不能证明后续结算。三个可重跑的完整例子覆盖普通符、击破停火与后继编队、耐久符可伤前奏和到时收符，见[实射样例](../tests/transcribe/test_shot_probe.py)。

无源断言的单独 `validate` 仍可检查编译、全段、开场安全并给出命中观测。收卡要求机器报告整体通过且源机制探针 `qualified=true`。

## 运行

```bash
runner=transcribe/run.py
batch=transcribe/work/batch/tasks.json
uv run --frozen python "$runner" "$batch" --dry-run
uv run --frozen python "$runner" "$batch" --jobs 2
uv run --frozen python "$runner" "$batch" --step review --ids th18_s1_b2
uv run --frozen python "$runner" "$batch" --step collect --ids th18_s1_b2
uv run --frozen python "$runner" "$batch" --step promote --ids th18_s1_b2
```

示例编号只说明命令格式。用当次获准的任务清单和 ID 执行。默认并发 2 卡，`--timeout` 默认每个 agent 3600 秒；用 `--engine-dir` 或 `STG_ENGINE_DIR` 指定 release harness。Ctrl+C 停止 worker 进程组和排队任务。

## 检查与结果

| 操作 | 行为 |
| --- | --- |
| 默认 `all` | 续跑未完成的步骤。同版机器验收通过且仅审核 CLI 超时时，从审核继续。作者 blocked 或审核确认机制错误时停卡。 |
| `write` | 显式返工，旧批准失效。只在缺口已解决且获准返工时执行。 |
| `check` / `review` | 先确认作者报告首行。改稿后重新验收；独审期间改稿会使结果失效。显式 check 重跑机器验收，同版复验通过时保留已有审核。显式 review 重开独立会话；更新规则书后可直接用它重审。 |
| `collect` | 显式选择已验收的 ID，将目标引擎的普通 `*.ecl` 和 `meta.toml` 收入 `cards/<source>/<id>/` 并进入 full。同版重复操作幂等，遇不同现行内容停止。 |
| `promote` | 显式选择已收卡、同版独审通过的 ID，只升级 `meta.toml` 中的 `verified=true`。 |

逐卡读取 `result.json`、`validate.json` 和独审结论。执行器只保存当前验收对照所需内容；成功的 CLI 会话保留调用摘要，失败的最近一次日志在该卡的 `logs/`。全难度空输入运行、32 局开场安全、实射机制检查和基于原文的独审分别给出证据。需要单独调试时：

```bash
uv run --frozen python -m stgtranscribe.validate <卡目录> --probe <工作包的shot_probe.json>
uv run --frozen pytest -q tests/transcribe
```

## 可击破迁移

五作 638 段已有唯一现行可击破版本。637 份迁移工作稿及 1 张 TH18 先导参照的材料见[本机工作区](work/README.md)，成员口径见[卡库](../cards/README.md)。旧批次的机器通过或 HP 快审各自保留原含义。纯躲弹用宿主禁射；受击窗口、真实击破后果和超时由同份脚本表达。

## 既有批次的 Opus 抽检

历史 DSH 审核批次的 Opus 抽检和逐条复核继续保留。须由实际 Opus 依据原文检查数值锚点并处理发现；尚未完成时如实标记。新的 QoderCN 会话独立审核遵循通用审核契约。
