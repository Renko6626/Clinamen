# TH17 v1.00b · 发射模式、弹 EX 与激光兼容性

适用本机 v1.00b，依据全部 22 份 ECL 的静态调用盘点及原生程序的 PE 反汇编（renkolab 已导入的函数命名）。未做游戏内逐帧对拍；地址均为 imagebase 0x400000 下的虚拟地址。子程序名称供在本机源中定位，静态次数包含不可达分支及不同难度调用，不代表实发次数。

## 发射器状态与模式

609/610 为指定 EX index 的短式/长式，611/612 为追加的短式/长式；短式参数 `id,index,async,type,a,b,r,s`（追加省略 index），长式增加 c/d（在 r 前）和 m/n（在 s 后）。本作发射器步长 0x380，18 个 0x2c 记录（一颗弹的 run_et_ex 在 0x4181b7 检查 index < 18；0x417b45 复制 0xc6 DWORD）。不能套用 TH18 的 24 项。0x424be6–0x424c37 及 0x424c6d–0x424cc8 只在长式写入 c/d/m/n；短式确实保留该槽原值。0x424cda–0x424cfc 更新追加游标；不能把槽位与追加索引混淆。原作 type 是分派用单值，async 是允许并行效果的入口门（0x41662f：async=0 时除 OFFSCREEN 外的活动位阻塞；0x41664b 同 type 已 active 也阻塞），不是将多个 type OR 为一项。见 [TH18 EX 公共配方](../th18/ex-effects.md)，以下版本差异优先。

直接 etAim 静态分布：0 有 50 次、1 有 75 次、2 有 44 次、3 有 80 次、9 有 2 次、10 有 3 次。原生 shoot_one 0x415ae0 的分发表位于 0x416548。

- 0/1 扇、2/3 环，各以原生一次发射时的瞄准角与固定角区分；配方参考 [TH18 发射模式](../th18/aim-modes.md)。
- 9/10 共用 0x415fea；只有 9 在 0x4160db–0x4160e5 加玩家角。两者是分层交替环，路角与层偏移整体按层奇偶反号，最后加 base（9 再加 aim）。奇数层数 M 的偏移为 floor((q+1)/2)·δ，偶数 M 为 (floor(q/2)+1/2)·δ，速度索引 (q+(M%2)) & ~1，按 M−1 插值首末速；M=1 取首速。9 出现在 st01:GirlD01_at/02_at，10 出现在 st02/03:GirlD01_at、st07bs:BossCard10_at4b。
- 普通弹 EX 子发射还使用 mode 5 固定环及 mode 6；应分别读取 0x415e80、0x415ec0 分支，不能使用直接 etAim 统计作为全部覆盖证明。5 见各面 GirlD02_at，6 见 st01bs:BossCard1_at。5 的固定环在 0x415e80–0x415ebb 每路加 π/N 半间距，并加 q·δ（普通层速度插值）；6 在 0x415ec0–0x415ef8 对每弹使用 signed RNG×δ 加 base，跳 0x415c45 保留普通层速度插值；每弹随机的是角，不是速度。

## 23 个实际 EX type（692 处）

以下是 etEx/etEx2/etExSet/etExSet2 的 type 字面统计；四个入口分别为 550/22/113/7 次，总计 692；下表 23 行逐项加总亦为 692。原生 Bullet::run_et_ex 0x4165b0 与消费者为证据入口。“组合”只说明已有 ECL 运算或任务可表达数学行为；不是所有并发链、时间和池约束已达到逐帧等价。

| type 十进制 | 次数 | 字段及行为 | 证据与目标口径 |
|---:|---:|---|---|
| 1 | 29 | SPEEDUP | 0x41672d；动画加速部分依照本作共用口径，不另引入动画等待 |
| 2 | 259 | ANIM，a 为出生动画选择 | 0x41668f；保留速度反退四帧，动画减速/无判定已获准省略 |
| 4 | 32 | ACCEL，a 时长、r 向量加速度大小、s 方向、m 玩家角偏移 | 0x416780、0x4183f0；目标 set_gravity 固定向量加速，到期置零 |
| 8 | 21 | ANGLE_ACCEL：a 时长、r 速度增量、s 角速度 | 0x416913、0x418800；目标 set_accel + set_ang_vel，到期置零；与 ACCEL 并行另核 |
| 16 | 5 | STEP：a 段时长、b 段数、c 角模式、d 私态、r 角、s 段界速 | 0x416976、0x418990；详见下文 |
| 64 | 14 | BOUNCE：a 次数、b 墙掩码与控制位、r 反射后速度 | 0x418b80；源 U/D/L/R=1/2/4/8，目标 bounce_arm L/R/U/D=1/2/4/8 且次数上限3；活动宽高、4次反弹与抑制反射见下文 |
| 128 | 12 | INVULN：a 保护计数 | 0x416e10 写 +0x24；0x4154c9 先检查该值再进入命中后的取消路径，保留弹并非自动无玩家致死判定，不用目标无判定替代 |
| 256 | 7 | OFFSCREEN：a 计数、b 视锥附加模式 | 0x419590；实际 b=0，可用 offscreen_keep；需按同帧重跑扣减折算 |
| 512 | 3 | SETSPRITE：a 型、b 色 | 0x416ecc 附近；新型默认半径须一并更新，ENGINE_VER40 用 `set_sprite_scaled(shape,color)` 刷新基础半径 |
| 1024 | 3 | DELETE：a=1 先改取消脚本 | 立即进取消态与 set_life(1) 当帧仍积分/碰撞不同 |
| 2048 | 1 | PLAYSOUND：a 音效 | st01bs:BossCard1_at，仅音效 |
| 8192 | 9 | SHOOT：a mode、b 子记录起点、c/d 路/层、r/s 角、m/n 首末速 | 0x417121；配对下一项，逐弹取样；目标弹任务须考虑出生晚一帧 |
| 16384 | 10 | SHOOT_DATA：a/b 子型色、c 删父，或其他配对参数 | 仅配对消费。第十项是 st06bs:BossCard3_at 的激光参数，不能解成子弹型色 |
| 32768 | 1 | REACT：a 编号 | 0x41710a 写弹 +0x658；st06bs:BossCard2_at，0x428fe7 被 funcCall(1) 读取（见[特殊回调](special-functions.md)）；不是目标信号广播 |
| 65536 | 6 | GOTO：a 目标 index、b 正数循环计数 | 0x41735a，共享逐弹计数；正数 b 为回跳次数，循环体总执行 b+1；目标 loop 不照抄 b |
| 524288 | 2 | VELADD：a 时限、r 方向、s 额外速度 | 0x4173eb–0x417474 转极坐标为附加向量；st04bs:BossCard3_at 与原速度并行，不是沿原速度持续加速 |
| 1048576 | 7 | BRIGHT：a 混合方式 | 0x4177aa 修改混合标志，视觉 |
| 2097152 | 123 | VELTIME：a 时长、r 目标标量速、s 方向、m 玩家角偏移 | 0x4178d5、0x418610；每步标量增加 (r−进入时速)/a，向量同步加固定方向的 delta，标量不总等于向量模 |
| 4194304 | 19 | SIZE：a 时长、b 插值模式、r/s 首末尺寸 | 0x41784e 设置活动位、尺寸槽、插值参数及弹状态位；原生碰撞读尺寸，见下文，ENGINE_VER40 用 `size_over(r,s,a,0)` |
| 33554432 | 13 | LAYER：a 渲染层 | 0x418064 写入 +0x688，视觉分桶 |
| 134217728 | 1 | LASER：a 形态、b/c 型色、d flags、r 角、s speed、m/n 长度字段 | 0x417b05；配对下一项，本作实际 a=1，见下文 |
| 1073741824 | 4 | HOMING：a 时长、r 目标速、s 玩家角偏移、m 向量混合系数 | 0x41810e、0x419090；逐 tick 跟踪玩家，以向量差乘 m 改速，不是定期硬转 |
| -2147483648 | 111 | WAIT：a 等待时长 | 0x4180b5；目标 wait(a)，a≤0 续取，已有活动效果与运动继续；独立 WAIT 不受出生动画省略影响 |

### 方向哨兵与 STEP

ACCEL（0x416791–0x416877）与 VELTIME（0x417901–0x4179e7）有相同三段角口径。s≤−999990 取当前角；−999990<s<999990 取字面角；s≥999990 取弹到玩家角+m。原生常量在 0x4a3eac 与 0x4a3de0。**不要照搬 TH18 的 2/3/4/5 百万分档方向解析**，TH17 此处没有那些额外条件。SHOOT/LASER 的高角分支另按当帧玩家角处理，不添加 ACCEL 的 m（m 是首速/长度）。

STEP 入段目标速 s≤−999990 保存进入时逻辑速；其 r 预解析按当前角、字面角、玩家角+m，额外 r≥9999990 取已保存角（常量 0x4a3de4）。0x418278 的 c 表指出：c0/1/4 采用预解析结果，c2 另取 SAVE 位置朝玩家方向再加预解析角；c3 采用 SAVE 角+预解析角；c5/6 在进入时均以 r 乘 signed RNG；c7 走独立入口 0x416c89（本作未实际使用，不能直接套 TH18）。
0x418b64 的段界表：c0/5 加保存偏角，c1/6 重新瞄玩家再加保存偏角，c2/3/4 直接设保存角。普通降速段用逻辑 speed×(1−t/a)，段界恢复目标速后递增段计数，结束后同帧可继续处理。d 存入 +0xac0，其完整消费者未核清。实际五处都为 d=0，c=0 或 4，分别见 st01bs:BossCard1_at/BossCard2_at，st06bs:BossCard6_at，st07bs:BossCard3_at2。a=0 的实际例不必补一帧等待；a=1 仍须区分 t=0 更新与段界操作。负目标速度不是保留哨兵，例如 Extra 的 c0、s=-1 表示设负标量速；目标 API 若钳制负速，须将运动向量与逻辑负标量分别保存，不能只翻转角后丢掉符号状态。

### 特殊组合与目标缺口

- BOUNCE 实际 mask 2/12/13/15 是各墙子集；31 (0x1f) 只见 st03bs:BossCard2_at2b 和 st07mbs:MBossCard2_at2b 的 **Line** EX，包含禁止反射位 0x10；不能当普通四墙反射。普通弹的活动下边由 560 设置宽高，见 [一面说明](README.md)。动态墙边与激光消费者均需单独验算；Line 0x43690a/0x436a59/0x436bb7/0x436c84 各墙检查明确读取 0x10 并跳过反射写回。
- SIZE 的原生逐帧判定消费者已核，详见下面独立小节。
- HOMING 出现在 st04bs:BossCard1_at2/BossCard2_at2 与 st07bs:BossCard4_at；与长 OFFSCREEN、SIZE、WAIT、VELTIME 共存。向量更新与逻辑速需分别保存，按实际进入时点和同 tick 完成后的重跑顺序推进；不能在发射时取一次玩家位置。
- INVULN 的 12 处集中 st06bs:BossCard2_at/BossCard3_at 与 Extra 多段。作为长保护计数时和清弹／反应编号有关，必须保留到卡片机制判定；无通用目标保护 API。st06bs:BossCard2_at 的 REACT 与长 OFFSCREEN/INVULN 同时出现；[特殊回调](special-functions.md) 已核 funcCall(1) 遍历活动弹并修改运动。0x428fe0–0x428ffa 按编号区间筛选（读取 +0x658），0x429003 重设 EX index，0x42907e 写入 type 0x20000。不是纯视觉。
- Extra 第五符、第七符在禁炸弹、无中途清弹的单段内，触碰自机后仍须保留保护中的弹。ENGINE_VER40 的普通敌弹命中只触发自机决死窗口，不会仅因接触置清除位；独立 WAIT 仍按原值执行。第五符按固定方向前 975 帧禁射、此后空输入，帧 1060 触弹，1061 同弹仍按速度积分。[第五符接触实测](../work/th17/stage07/th17_s7_b10/checks/ex128_rank4.log)
- DELETE/SETSPRITE 需分别保留源取消时点及新型几何。逐弹任务和 xform 的物理槽、任务池限制见 [目标 EX](../th18/ex-effects.md)；若无法表达，不通过减少弹数、缩短时间或池扩大来掩盖。

### 普通弹出生与屏外回收

TH17 v1.00b 的 `shoot_one` 在 0x4163f7 将 +0x664 置为 5。每拍位移后，0x415319–0x4153db 先检查显式 OFFSCREEN 和该计数，再减计数。没有显式保护时，前 5 次更新免于屏外回收，第 6 次起检查当前位置，不要求弹已进入过场内。设当前精灵矩形宽、高分别为 W、H，倍率为 S，弹心须满足 `−192−SW/2 < x < 192+SW/2` 和 `−64−SH/2 < y < 448+SH/2`。这里用精灵矩形，不用碰撞半径。

Extra 第九符的 type 5 / color 13 连续弹沿用省略出生动画、保留反退的口径。飞行精灵 16×16，倍率 1；弹心边界为 x∈(−200,200)、y∈(−72,456)。`SLOW_XFORM` 屏蔽目标固定回收边距，从第 6 拍起用当拍位移后的坐标判界。第一批在卡帧 456 和 460 各有 10 颗，461 剩 4 颗。[第九符机验](../work/th17/stage07/th17_s7_b17/validate.json)

### SIZE：碰撞尺寸随插值实际生效

原生普通弹状态的实际消费者证明它不是只改视觉：

- shoot_one 0x415dd2 将当前尺度（弹 +0xe20）初始化为 1；0x416407–0x416417 从弹型表读基础半径、写 +0x64c/+0x650。
- run_et_ex 0x41784e–0x4178d0 将 r/s 写入 +0xdf0/+0xdf4，a 写 +0xe18、b 写 +0xe1c，挂 active 0x400000，并置弹状态 +0x20 的 bit6。下一次普通弹 update 入口 0x414b7e–0x414b9c 调用插值器 0x40d8d0，返回尺度写 +0xe20；该插值在主 EX 取指之前，所以新启动 SIZE 的首次推进是在后续 tick。常用 b=0 在 dt=1 时第 k 次推进取 r+(s-r)*min(k/a,1)（0x40d92e–0x40d96f 先推进时钟，在结束时返回 s；0x40da94–0x40dab8 调缓动及线性组合）。到期清 active bit；只有 s=1 才同时清状态 bit6（0x414ba6–0x414bbd），否则末尺度继续生效。
- Bullet::check_player_collision 0x415410：检查原有可判定门和正基础半径后，0x41546e 检查该 bit6；若置位，0x415485–0x4154ad 把两个基础尺寸分量乘当前尺度传入 0x448dd0，另一种判定入口 0x4154b4 同样将半径乘尺度传入 0x448ef0。因此只改 sprite 不可能实现动态判定；0x419f50–0x419f58 在另一碰撞／消弹路径亦读当前尺度与半径。这里保留已批准的原作/目标几何公式差异，不以缩放改变公式来补偿。

二面 Boss 的 10 个 SIZE 全部为 b=0、r=1、s>1，并且各调用直接配置在逐路成对叠放、同位置/角/速的真实普通弹上，type 33 与 19 分别在 shooter 1/2，不是单个视觉 ANM overlay。源弹型表 0x4af4c4+0x118×type 的半径分别为 12 与 8.5。每对都进入相同的尺度变化；不能因初始 r=1 或重叠显示就认定始终固定判定。按静态脚本，这五组映射如下（末尺度是结束后的持续尺度）：

| st02bs 子程序 | 时长 | 初→末尺度 | 两颗基础半径的末尺度值 |
|---|---:|---|---|
| Boss1_at2b、Boss2_at2b、BossCard3_at2b | 160 | 1→2 | 24 / 17 |
| BossCard1_at2b | 160 | 1→3 | 36 / 25.5 |
| BossCard2_at2b | 60 | 1→2 | 24 / 17 |

实际可见时期还受卡片清弹、出屏及玩家路径影响；没有任何二面 SIZE 配置写成恒 1。在整体 19 处中，另有 st03bs:BossCard3_at2b、st07mbs:MBossCard3_at2b、st07bs:BossCard9_at2b 各两处 1→2（160）；st04bs:BossCard1_at2 两处常量 1.5（8）；st07bs:BossCard8_at2 一处常量 4（1）。后两类虽然持续完成后不再变化，也仍非基础尺寸，而且要看进入时点是否有前置正常判定，不把它们一律按动态 160 帧处理。

ENGINE_VER 40／stg_rl 0.4.18 可在敌弹 xform 中使用 `size_over(from_scale, to_scale, frames, 0)`。两颗二面首符弹都写 `size_over(1fx, 3fx, 160, 0)`，按各自基础半径放大。启动帧保留当前尺度，之后每 tick 线性推进，末帧保留终值。同弹另一次 SIZE 等旧插值结束，再按新起终值运行。原生换型用 `set_sprite_scaled(shape, color)`，保留当前倍率，重读新型基础半径。旧 `set_sprite` 只换外观。其他 EX 的异步与等待按源安排；每弹限一个段、16 个物理槽，按实际峰值验 `pool_full`。实射／Python 转写预览分别读取当帧有效半径／倍率。[引擎操作表](../../../stg-engine/docs/xform-ops.md)

## 激光（700、702、EX LASER）

实际 4 处 laserNew、8 处 laserOn、62 处 laserCancel，无 703/711/713 直接创建。Line 配置出现在 st03bs:BossCard2_at2b、st07mbs:MBossCard2_at2b、st07bs:BossCard2_at/BossCard6_at3。700 的 4 个浮点写入 0x424d84–0x424db6；702 在 0x4252cf–0x42547b 复制 18 条 EX、发射位置/角/速及四项尺寸，向 LaserManager::allocate_new_laser(0, …) 创建 LaserLine。实际参数首项及第三项均为零，第二项为棒长量级，末项为宽度。不能把 702 当作普通弹扇面发射，原生只创建一条 Line。
Line 的 EX 消费者不同于普通弹（0x435f90），tick 在 0x437060。三面和 Extra 中 Boss 的 Line 使用 mask=31 的 BOUNCE、SHOOT/SHOOT_DATA 等配对；Extra 关底 Line 还使用 OFFSCREEN、WAIT 与 ACCEL 改速等。须确认端点、发弹基点、与生效期的关系才能写目标；单靠 lz_speed 不具备 EX 复制、反弹、逐条子发射的同形通路。

Extra 关底 BossCard2_at 的 Line 在创建帧就处理首个 ACCEL。速度从 6 开始，前 30 拍每拍减 0.2，第 31–70 拍停留，第 71–110 拍每拍加 0.19。ACCEL、WAIT 先检查旧计数，到期后同拍重入 EX，分别见 0x4370b2、0x437425、0x4374d2。Line 的 OFFSCREEN(120) 在 0x4363e7–0x436429 写入 +0x5b8，0x4375ab 和 0x437698 在计数仍为正时跳过屏外回收并递减。此后 0x4375b9–0x437677 分别检查未裁剪的尾、首端点，按源宽 16 扩界；两个端点均在外才回收。这里用源宽，不用命中判定宽 8。目标每拍先更新尾部原点、再以 `lz_start(lz, L * 0.1fx)` 和 `lz_speed(lz, L * 0.8fx, L * 0.8fx)` 重建当帧判定区间，避免随加减速反复从零增长。

另有 st06bs:BossCard3_at 通过普通弹 EX LASER(a=1) 创建 Infinite。0x417b25–0x417d70 将 d 的低字节 flags 清 bit1 再置 bit1，bits8..15 作为起始 EX index，bit16 作为删父；实际 d=67584（0x10800），复制从 index 8 开始，删父。后记录的 type 虽是 16384，其 4 个整数在此处实际是 startup/expand/hold/shrink，r/s 为宽度/距离，不能按 SHOOT_DATA 解。双方原生创建数据表同类，但目标三态 laser 没有动态宽度写口，原生 Infinite 的 expansion 是碰撞期；恒宽直接替代不能宣称精确（消费者 0x439b20 / 0x43a0e0）。Line 碰撞函数 0x437830 要求 L>16 且 w>3。flag bit1 为 0 时沿角前移 L/10，判定长 4L/5，否则使用整段。Infinite 碰撞函数 0x43a0e0 只允许状态 2/4 且 L>16，长度取 0.9L，不做近端缩短。两者 w<32 时判定完整宽为 w/2；w≥32 时 Line 为 (w−16)/2，Infinite 为 2(w−8)/3。证据常量：0x4a3cc8=16、0x4a3c58=3、0x4a3cb4=10、0x4a3c84=4、0x4a3c98=5、0x4a3ce8=32、0x4a3b48=0.5、0x4a3b88≈0.9。与 [TH18 激光表](../th18/lasers.md) 对应子集一致；实际 w=16 的目标判定宽为8，但仍需逐帧核对增长和缩短。可用目标 `laser/lz_speed/lz_start/lz_rotate/lz_origin/lz_anchor/lz_cancel` 表达静态/直线棒子子集；现有 API 的 `lz_speed` 会重设 end，且无 width setter，见 [引擎激光 API](../../../stg-engine/docs/ecl-lang/9-lasers.md)。

## 敌运动差异

22 份源的 moveRand 70 处；全为 ABS 412。唯一椭圆时间变体 423 位于 st01:Phantom02，先配置 REL 椭圆，后改变半径。原生 0x423634 两次写角槽 mode，速度继承旧速度槽 mode；非阻塞，不能额外等待。423 0x423116 即时重抓中心，正常 tick 0x41eee0/0x402cf0 只推进角速和半径/径增槽，不推进轴角/比例槽。一并参考 [三作移动原生核查](../../../TouhouMaps/docs/ecl/topics/th16-th18-movement-instructions.md)。moveCircle 唯一实参动态调用见 st07bs:BossPhantom09（四个 F 槽），圆心、相位、径向速度分别保留，并叠加 REL 位移，不能将它理解为相对角匀速转向。其他实际移动类调用为 movePos 32、movePosTime 142、moveVel 209、moveVelTime 201、moveSpeedTime 28、moveEllipseRel 22、moveLimit 71、moveLimitReset 34、moveSetMirror 7、moveReset 1。静态姿态与插值时点应分别处理；本页未做所有插值 mode 的逐帧验证。
