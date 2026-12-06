# TH17 鬼形兽 · v1.00b

一面从普通流程 `main → MainFront → MBoss → MainLatter → MainBoss → Boss` 切分。[本作计伤](damage.md)给出敌／非符及符卡的两条原生扣血路径。执行与收卡标准见[统一流程](../README.md)和[可击破约定](../contracts/killable.md)。

**本作批准省略整个动物灵系统。** 动物灵的生成、掉落、移动、收集、槽位、咆哮、护盾与增伤，以及这些机制产生的自然时序后果均省略。作者和审核者不补偿其 DPS、等待或资源，也不以此阻塞。名为 Phantom 的可受击、可发弹的关卡敌是攻击实体，保留其自身行为。569/570 是章节权重统计，不能用来判断敌人是否受击。

## 作品参考与后续分面

新批次给写手和审核者附同一套[弹型与常量](bullet-types.md)、[效果、激光与移动](effects.md)、[特殊回调](special-functions.md)、[杂项指令差异](runtime-differences.md)及[计伤与退出](damage.md)。普通发射、圆运动和可击破规则沿用上层契约。以下按 22 份原版 ECL 中实际配置的机制安排探路。已收录 79 段（一面 14、二面 16、三面 21、四面 15、五面 13），搁置 4 段。

| 面 | 写审时优先检查 |
|---|---|
| 2 | 道中 MainSub03 击破后按敌 ID 补队。Boss 的 type 33/19 成对放大，基础半径不同，在 ENGINE_VER40 用同一 SIZE 曲线，分别验两颗弹的有效半径。 |
| 3 | BossCard2 的 Line 在棒首越墙时发射子弹，原线继续前进。两处 SIZE 都在未调用的 BossCard3_at2b 中。 |
| 4 | BossCard1/2 有逐帧向量追踪，部分弹同时缩放；BossCard3 的 VELADD 是额外向量。 |
| 5 | 本次差集未见新增专属回调或动态弹径；普通加速、等待、道中子发射及击破分支仍须实射核对。 |
| 6 | BossCard2 按组重排既有弹，BossCard3 由弹生成变宽 Infinite 激光；两段分别探路。后两符仅省略已批准的动物灵部分。 |
| Extra | 中 Boss 的 Line 与 SIZE、关底的运行中换型、带符号 STEP、HOMING、激光和 SIZE 分别核对。炸弹盾不改变常规开射口径。 |

## 一面共用口径

- 本机 `renkolab/local/th17.v1.00b/dat/` 有 22 份 ECL。一面用 `st01.ecl` 及其三个实际依赖 `default.ecl/st01mbs.ecl/st01bs.ecl`。用 thtk release 12 的 `thecl -j -d 17 -m common/th17.eclm -m names/priw8/th17.eclm` 解出带难度掩码的文本，源行号均指工作区 `source-context/`。地图的签名校验尚未实现，形参和栈取值结合[本作指令资料](../../../TouhouMaps/docs/ecl/th17/th17-instructions.md)及实际调用核对。
- 自机与敌共用中线 x=0、y 向下；直接用现代作坐标。保留相对／绝对运动分量和镜像；发射角为弧度，转为一周 65536 BAM。源 `!E/!N/!H/!LO` 在本面分别作用于 Easy/Normal/Hard/Lunatic；分档裸值先按执行顺序入栈，同条指令的 `[-1],[-2]` 按对应槽恢复。不要把连续出现在文本中的四档参数全压入同一档。
- 对普通敌的正方形碰撞框，按工作库既有内切圆口径使用半边长。道中导演独立、无体碰、免伤，真实发射敌在 120 帧缓冲后创建；移动、发弹和源保护绑定于真实实体，击破后停止属于它的任务，保留已经发出的独立弹。出生在缓冲后的目标不再额外无敌 120 帧。Boss 使用本体承载段事件。入场等待和可削血量由每卡 task 给出。
- 发射器在这版的 602（0x4242a2）设槽、型、色，607（0x424a95）设模式；`BulletManager::shoot_bullets` 在 0x4182d0 枚举层／路，`shoot_one` 在 0x415ae0。分发表 0x416548 的模式 0/1 共用 0x415bd6（扇），2/3 进 0x415e39/42（环），9 进 0x415fea。0/2/9 加一次发射时自机角，1/3 固定。本面 mode 9 按层 q 交替翻转环向：路角 2πi/N 加层偏移后整体取正负，再加基角和瞄准角。奇数层数 M 的层偏移为 floor((q+1)/2)·δ，偶数 M 为 (floor(q/2)+½)·δ。速度索引为 (q+(M%2)) & ~1，再除 M−1 插值首末速（M=1 只用首速），见 0x415fea–0x4160f3。其他 0–3 的实现配方见[发射模式](../th18/aim-modes.md)相应行。
- 新卡用[TH17 弹型与有效色槽](bullet-types.md)选择逻辑行，EX 换型与子发射也按该表取值。一面已收卡使用的同值 TH18 常量继续有效。
- `Bullet::run_et_ex`（0x4165b0）出生动画支路在 0x4166ae–0x416720 按速度反退四帧。沿用工作库已采用的普通弹出生表现简化：保留反退，略去动画减速、动画无判定和依附动画的等待；独立 DELAY、加速／转向和反弹行为须保留。原生 ACCEL、ANGLEACCEL、TURN、BOUNCE 的逐帧处理分别在 0x4183f0、0x418800、0x418990、0x418b80。工具包会给出[效果配方](../th18/ex-effects.md)作为对应目标 API 参考。
- `MainSub06` 使用 F/MF 创建：0x4211ce 先查 Boss 槽，存活则跳过该次创建；它是提前击破后的奖励编队，独立卡沿用已批准的完整编队口径。`MainLatterB`、Debug 和符卡练习分支不另切卡。末符 `BossCard2_at2` 的 560 调用改动活动反弹边界，绝不能简单换成固定底边。

原生移动插值共用函数 0x402fe0 的表 0x403608：模式 0 线性，1/2/3 分别为二／三／四次入，4/5 为二／三次出。moveRand 的本作角槽、速度槽继承和场地限位见[三作逐指令核对](../../../TouhouMaps/docs/ecl/topics/th16-th18-movement-instructions.md)。560 的两个参数在 0x42658a 调用 0x414510 写活动宽高；下边反射（0x418d46）在 H>0 时用 224+H/2，反射后 y=448+H−y，不能把 H 当底边坐标。符卡练习分支在 Boss 入口将位置设为 (0,128)，两符直达均先设显示 HP 2400；正常前驱位置可能依赖击破时刻。

## 一面切分

`w01…w10` 顺序对应 `st01:MainSub00…09`；同一主调度内的异步左右编队不拆开。中 Boss 插在 w06/w07 之间，`mb1` 是一段非符。关底 `b1/b2/b3/b4` 分别对应 `Boss1/BossCard1/Boss2/BossCard2`，普通非符可削 14400−2400，普通符等效 2400×7。中 Boss 可削 8000、1440 帧，关底四段的原生超时均为 1800 帧。

一面使用的 FINAL_ANGLE（−9958）在 0x428262 由最终位移分量求角，ABS_ANGLE（−9971）在 0x42824a 直接读 ABS 角；相对摆动可使二者不同。创建函数 0x426d36–0x426d64 将父敌四个 I、八个 F 槽复制到创建参数。对首符的 STEP c=4，段界分支 0x4189fc 设绝对目标角；正计数 GOTO（0x41735a）首次装入计数并回跳、计数到 1 时清零落到下一项，因此该符的 SHOOT 总共执行 b+1 次，随后按源 DELETE 回收母弹。二非的独立练习以 (0,128) 为基准；本作 Boss 入口先设该位置，debug22 中的 Boss2 是调试标注，原版 22 走空操作，正常连战的继承位置取决于前段。

**一面 15 段中已收录 14 段**。w01–w10、mb1、b1–b3 已通过双模式实射与独立审核，均已升为 verified。mb1 的非阻塞移动与原有等待并行，E/N/H/L 组周期分别为 280/240/120/120 帧。[正式卡库](../../cards/th17) · [mb1 返工独审](../work/th17/th17_s1_mb1/review/verdict.json)

**搁置 th17_s1_b4**。末符要求活动弹在越界当帧读取持续变化的反弹底墙，固定边界无法表达。流水线已在派发及收卡入口拦截该 ID。工作包与未收稿保留在本机。[b4 作者结论](../work/th17/th17_s1_b4/report.md) · [本地任务清单](../work/th17/tasks.json)

## 二面收录

二面共 16 张，均已通过实射和独立审核并升为 verified：道中 `w01–w10`、中 Boss 非符 `mb1`、关底 `b1–b5`。末符保留 Boss3 的过场。中 Boss 主扇在 E/N/H/L 的组周期为 220/220/190/160 帧。道中按敌 ID 补队见 [w04 实射](../work/th17/stage02/th17_s2_w04/validate.json)，三张实际放大的关底卡为 b1、b2、b4，见 [SIZE 语义](effects.md)及[二面任务包](../work/th17/stage02/tasks.json)。

## 三面收录

三面 21 段均已升为 verified，包括道中 `w01–w14`、中 Boss 非符 `mb1` 和关底 `b1–b6`。关底二符已实测 Line 的碰撞起帧、越墙子发射与父线退场。[三面任务包](../work/th17/stage03/tasks.json) · [二符独审](../work/th17/stage03/th17_s3_b4/review/verdict.json)

## 四面收录与搁置

四面 17 段中已收录 15 段：道中 `w01–w10`、中 Boss `mb1`、关底 `b1`、`b3–b5`。均已通过实射与独立审核并升为 verified。[四面任务包](../work/th17/stage04/tasks.json)

- **搁置 `th17_s4_b2`**。首符的递归发射链在四档均耗尽敌槽和 xform 段池，部分子敌及其慢弹无法生成。[作者结论](../work/th17/stage04/th17_s4_b2/report.md) · [Easy 诊断](../work/th17/stage04/th17_s4_b2/checks/run_rank0.log)
- **搁置 `th17_s4_b6`**。末符的附加速度与旋转可以同时表达，但 Lunatic 的存活弹占满 2048 个 xform 段，后续分配失败。[作者结论](../work/th17/stage04/th17_s4_b6/report.md) · [Lunatic 诊断](../work/th17/stage04/th17_s4_b6/checks/run_rank3_capacity.log)

## 五面收录与搁置

五面 14 段中已收录 13 段：道中 `w01–w03`、`w05–w06`，中 Boss `mb1`，关底 `b1–b7`。均已通过实射和独立审核并升为 verified。[五面任务包](../work/th17/stage05/tasks.json)

**搁置 `th17_s5_w04`**。原生编队的逐弹变速超过 2048 个 xform 段的容量，Normal 和 Lunatic 分别出现 7 次和 26 次分配失败。派发和收卡入口均拦截该段。[作者结论](../work/th17/stage05/th17_s5_w04/report.md) · [Lunatic 诊断](../work/th17/stage05/th17_s5_w04/checks/run_rank3.log)
