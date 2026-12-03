# MQ4 注意力观察

两个 Python 脚本分别负责构造场景和观察模型。场景使用物理坐标，不依赖 checkpoint；
观察时使用 checkpoint 自带配置，重新生成近场 token 和全局密度图。

这是固定玩家的离线探针：模型的动作不改变玩家位置，不模拟碰撞、死亡或运动闸。
每帧玩家的上一动作与保持时间也是场景给定值，不由模型输出更新。目标点固定在玩家当前位置。
当前支持 `danger_topk_v8` / `set_attn_mq`，包括有自机 token 的变体；场景只支持圆形子弹。

## 运行

从仓库根目录执行。第一步不加载权重，也不导入训练代码：

```bash
.venv/bin/python tools/make_probe_scene.py \
  --preset competition --out runs/my-probe/scene.json
```

会得到 `scene.json` 和轨迹预览 `scene.png`。第二步指定模型：

```bash
CKPT=runs/mq4-free-resume-shaanxi-20261117/results/mq4-free-experiment-20261117/runs/20261116-233328-mq4-free-zero/checkpoints/u4000.pt
.venv/bin/python tools/inspect_mq_attention.py \
  runs/my-probe/scene.json "$CKPT" --out runs/my-probe/observed
```

默认 CPU float32，每个场景帧都推理；GIF 默认每三帧采样一次，保持原来的时间尺度。
用 `--head 2 --query 1` 选择场景着色对应的头和 query（编号从零开始），`--stride 1` 输出每帧动画。
在有桌面的本机可加 `--show` 打开 Matplotlib 窗口；服务器直接查看 PNG/GIF。

预设如下，默认 61 帧、60 FPS，玩家 `(0, 360)`：

| preset | 内容 |
| --- | --- |
| `approach` | threat 从 `(0,130)` 以每帧 `(0,3)` 接近，最后位于 `(0,310)` |
| `recede` | 同一条轨迹反向运动；与 approach 的倒序帧比较，位置相同、速度相反 |
| `competition` | 接近弹外增加 x=80 的平行通过弹 passing |
| `removed` | 只保留 passing，可与 competition 的同一帧对照 |
| `empty` | 无子弹，用于观察空输入响应 |

`--frames` 改变轨迹长度；脚本不会因接触玩家而结束，也不会自动删除离开画面的弹。
长轨迹或自定义场景应自行选择有效的观察区间。FPS 只影响播放时间，速度单位始终是像素/帧。

## 自定义场景

`--bullet ID X Y VX VY R` 可以重复指定；指定后替换预设的全部子弹。

```bash
.venv/bin/python tools/make_probe_scene.py \
  --player 0 360 --frames 61 \
  --bullet aimed 0 130 0 3 4 \
  --bullet passing 80 130 0 3 4 \
  --out runs/my-probe/custom.json
```

`--focus` 设置固定低速状态；`--hit-radius` 设置玩家有效判定半径。
也可以编辑 JSON 的逐帧子弹列表来构造曲线、加速或出生/消失；速度字段应与所需的当前运动一致。
每帧同一颗弹使用相同 `id`，同一帧内不可重复；空串和 `@` 开头的 ID 保留不用。

JSON 的 `player` 保存 `x/y/hit_radius/speed/focus/prev_action/dir_held/slow_held`；
`frames` 每项有 `frame` 和 `bullets`，弹字段为 `id/x/y/vx/vy/radius`。
坐标采用游戏的 x∈[-192,192]、y∈[0,448]，y 向下。改变任何物理量后重新运行观察脚本。

## 输出与解释

- `snapshot.png`：最后一帧场景着色、选定头的四查询注意力、query 激活、18动作概率和激活范数曲线。
- `probe.gif`：同一面板随时间播放。场景颜色固定在 0–1 标尺，不逐帧拉伸。
- `all_heads.png`：每个 query × 每个头的完整注意力时间曲线，按稳定子弹 ID 对齐；超过 8 个实体时改为实体 × 时间热图，共用整个场景的色阶，并显示实际权重刻度。完全空场景不输出此图。
- `activations.npz`：所有帧的数值，可独立做进一步分析。
- `report.json`：checkpoint 路径、更新数、配置、精度、数组尺寸、输出一致性与注意力重建误差。

NPZ 可用 `np.load(path, allow_pickle=False)` 读取：

| 键 | 含义／维度 |
| --- | --- |
| `readout.attention` | `[帧, 头, query, token槽]`，四查询读取联合实体的权重 |
| `token_ids`, `token_mask` | `[帧, token槽]`，有效槽对应的子弹 ID；padding ID 为空，额外自机 token 为 `@player` |
| `joint_sa.N.attention` | `[帧, 头, 接收token, 来源token]`，第 N 层联合自注意力 |
| `readout.sa.N.attention` | `[帧, 头, 接收query, 来源query]`，第 N 层摘要交流 |
| `joint_tokens` | 进入多查询读取的联合实体表示 |
| `readout.activation` | `[帧, query, 通道]`，完成摘要交流后的激活 |
| `trunk`, `dens_proj`, `ctx` | 主干、密度摘要、自机条件激活 |
| `probabilities`, `logits`, `values` | 18动作概率、原始 logits、状态价值；value 不是生存概率 |
| `density` | 原特征化器生成的两通道全局密度图 |
| `bullets`, `bullets_mask`, `bullet_ids` | 原始场景实体行及 ID，用于坐标映射 |
| `selected_indices` | 每帧生产 Top-K 实际选中的原始行；只解释有效 token 对应的索引 |

注意力矩阵从真实前向捕获的 Q/K/V 重建，并与真实 SDPA 加权 V 对拍；hooks 前后 logits/value 要逐值一致。
没有改写模型前向，也没有修改 checkpoint。CPU float32 诊断不承诺与训练 GPU bf16 逐位相同。

注意力反映相对读取比例，不是危险分数或因果贡献。只有一个有效 key 时，权重为 1 是归一化的结果；
完全空输入的底层 softmax 会包含 padding 均匀值，图和 NPZ 将无效 key／query 行归零，避免将其当作有效注意力。
CNN 仍可影响动作，联合 token 也已交换过信息。建议同时查看动作变化，
尤其对照 competition/removed，以及按位置配对的 approach/recede。

## 本次验证（2026-11-17）

相关检查命令：

```bash
.venv/bin/python -m pytest -q tests/test_attention_probe.py tests/test_model_mq.py
```

实际四组产物位于 `runs/mq-attention-probe-20261117/`，使用上述无位置任务 MQ4 u4000。
上述检查 27 项通过，四组脚本均成功退出；hooks 前后 logits/value 逐值一致，注意力重建最大绝对误差约 3.6e-7。
已查看两弹场景的面板和全头曲线 PNG；未验证桌面 `--show` 窗口。
此探针不替代引擎闭环躲弹评测；本次没有开训或验证 GPU 精度。

## 带门弹墙例子

`runs/mq-attention-probe-20261117/wall-gap/build_scenes.py` 独立生成左右门洞的场景 JSON，
再用上述观察脚本分别读取 `scenes/wall-gap-right.json` 和 `scenes/wall-gap-left.json`。
44 颗半径 4 的弹从 y=130 向下运动，速度 3 像素/帧，持续 75 帧。
弹心间距 8；门中心为 x=64 或 x=-64，物理净宽 40，玩家中心通过时还需扣除判定半径。
所有弹均可进入当前 K64 近场输入。终帧墙位于 y=352，玩家仍固定在 `(0,360)`。

`wall-gap/plot_comparison.py` 从两组 NPZ 生成 `wall-gap/comparison.png` 和对应数值 JSON。
左右方向概率分别合并三个方向及快慢速动作，图上未列出的概率为纯上/纯下移动。
各场景的 `all_heads.png` 和 NPZ 保留逐头注意力与动作信息。6 个探针 GIF 已于 2026-12-03 清理，可由上述观察脚本重新生成。

本次 u4000 观察：第 60 帧墙在 y=310，与固定玩家相距 50 像素，右门向右概率 95.55%，
左门向左概率 95.61%；最大概率动作分别为右下和左下。到第 74 帧墙在 y=352，
两种门位置都变为向右约 99.999%，最大概率动作均为右下，不能只取中间帧认定策略稳定穿门。
右门第 60 帧按 query 平均后，H1 最关注 x=40 的左门沿弹，H2/H3 分别更关注 x=-16/-8 的弹；
这些是读取权重，不能单凭它们确定动作的因果来源，也没有代表空白门洞的独立 token。
两组运行的 hooks 前后输出误差均为 0，注意力重建最大绝对误差约 1.43e-6。
已检查对照图和密集注意力热图；未运行引擎闭环。
