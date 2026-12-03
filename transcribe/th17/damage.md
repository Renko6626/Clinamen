# TH17 常规计伤、受击保护与段结束

核对：2026-12-04。范围为 TH17 v1.00b，用户提供的本机样本（image base `0x400000`）。依据是 renkolab 已导入 th-re-data 的持久工程，逐条以本版反编译和指令边界复核；尚无原作动态对拍。动物灵系统及其自然时序后果按本次已批准的范围省略，不重建动物灵／咆哮／灵击造成的伤害与清场。

## 计伤结论

**普通杂兵和非符按有效伤害全额扣血；符卡使用七倍累计生命值。** 这是本作二进制的结论，并非沿用 TH16／TH18 的推测。以下地址均为 TH17 v1.00b。

| 机制 | 原生证据及结果 |
| --- | --- |
| 普通自机射击 | `PlayerBullet__fire`（`0x44a180`）从射击表单条记录的 +2 读取有符号 16 位伤害，传入 `0x449de0` 建立伤害源；`PlayerBullet__on_tick`（`0x44ad70`）更新该源位置及伤害。 |
| 同帧同敌伤害 | `enm_compute_damage_sources`（`0x44b090`）检查伤害源存活、作用间隔、碰撞与去重条件；`0x44b425–0x44b481` 将命中的整数伤害（若有特殊非负回调返回值则使用该值）累加，`0x44b228–0x44b237` 以当前机体 SHT 表指针+0x28 的整数为上限。上限来自机体数据，不是固定 70；同组伤害源还有择较大值逻辑，不能把所有特殊源一概按普通单次命中求和。 |
| 常规有效伤害 | `EnemyData__step_game_logic`（`0x41f5e0`）调用累计函数后于 `0x41fa1a–0x41fa2e` 乘自机 +0x1907c 的浮点倍率并向零截断为整数。构造路径 `0x446d19`、每帧 `EnemyManager__on_tick` 的 `0x41e94f` 均写 1.0。额外转伤回调／累计量、玩家特殊状态、炸弹及对话各有独立门控（见下）。 |
| 普通 HP | `0x41fbb5`：当 `life.is_spell & 1 == 0`，直接从 `life.current` 减去有效伤害。成为 Boss 本身不等于开启符卡倍率。 |
| 符卡 HP | `EnemyLife__set_spell_life`（`0x41d7c0`）将显示 HP 乘 7；`0x41fb7b–0x41fbad` 先从该整数累计值减去有效伤害，再换算显示 HP。使用有符号整数除法向零截断（乘法常量 `0x92492493`、高位加法、算术右移及符号修正），不是对每发伤害独立除以 7。 |

符卡累计变量 $S$、有效伤害 $D$、下一段的生命基准 $T$ 对应 `life.current_scaled_by_seven`、当帧结算伤害及 `life.starting_value_for_next_attack`。初始显示 HP 为 $H$ 时 $S=7H$，命中后 $S'=S-D$，显示生命 $H'=T+\operatorname{trunc}((S'-7T)/7)$。若当前阈值稳定为 $T$，接近该血线时最多有 6 点原始伤害的整数舍入差。Clinamen 已采用的统一平行火力与等效血量是训练近似，不声称复刻原版机体的逐帧伤害上限：普通目标用实际可削 HP 差，普通符卡的等效尺度为可削 HP 差的 7 倍，保留同一尺度的段内血线，记录舍入差异。不要将七倍尺度套给普通使魔、道中小怪或非符。

普通射击和此尺度的核查应排除炸弹、转伤及异常状态：`0x41fa32–0x41fa59` 额外回调及正附加伤害；自机状态为 0 或 2 时 `0x41fa5a–0x41fa7c` 整数除 5；对话存在时 `0x41fa7e–0x41fa8b` 令伤害为零；炸弹活动且倍率小于 1 时 `0x41fada–0x41fb2a` 乘敌倍率并截断；符卡全局标志 `(flags & 0x21) == 0x21` 时 `0x41fb36–0x41fb58` 整数除 30。转伤按[共用可击破约定](../contracts/killable.md)省略，不把这些条件合并成普通单次命中的额外倍率。

## 免伤、体碰与结段

- `0x41f9a8` 对低位 flags 的 `0x21` 掩码非零时跳过主伤害过程；`0x41f9b1` 检查正受击框尺寸。即使计算出非零伤害，`0x41fb5a–0x41fb6a` 仍要求 `flags_low & 0x10 == 0` 且 `invuln_timer.current <= 0` 才实际扣血。被免伤时仍可累计 `total_damage_including_ignored`，不能以命中或累计量上升推断 HP 已下降。
- ECL 502／503 在 `0x423c4c`／`0x423c87` 置／清低位 flags；515 `setInvuln`（`0x423e8e`）调用 `Timer__set_value`（`0x405bc0`），写 `EnemyData+0x4040` 计时结构，当前值位于 +0x4044。免伤与敌体碰独立；主逻辑末尾体碰另检查 flags 0x22、0x4000000 和 no_hitbox_timer.current（+0x4058）。保留源本身要求的受击窗口及控制实体保护，不因禁射练习给真实敌追加全程无敌。
- ECL 511 `lifeSet`（`0x423d73–0x423dca`）依次设置 current、maximum、remaining，并同步七倍累计变量；ECL 522／528 符卡开始共用入口 `0x42513e`，`0x425206–0x425225` 置 `life.is_spell` bit 0、将 current 同步到七倍累计变量。不能从 `setBoss` 推定七倍伤害。
- ECL 514 `setInterrupt` 普通路径（`0x424f5f–0x424fae`）按槽号写生命阈值、时间及回调名；helper `0x428c10` 将时间写入该槽，将名称同时写入击破与超时回调。521 `setTimeout`（`0x424fb8`，helper `0x428c80`）另写超时回调。槽 0–7 按索引顺序处理，不按血量排序。
- 游戏逻辑先检查首个生命阈值非负且时间正数的槽；若计时达到时限，写 current=阈值，令槽失效（-1），走超时回调（函数 `0x41f5e0` 内、回调调用处 `0x41f952`）。主扣血之后从槽0向后取首个生命阈值非负者，若 current <= 阈值则在 `0x41fc92–0x41fcf3` 将 HP 钳到阈值并使槽失效，执行该槽击破回调；同一帧不是遍历并执行所有满足的槽。独立练习段只结算本段，不连入下一段。普通 HP<=0 时若 flags_low bit 0x80 未置，`0x41fc33–0x41fc53` 进入死亡处理 `0x420a40`，其中包含掉落和已登记的死亡脚本。自然退场与实际击破专属反击必须区分。

## 证据位置

结构偏移取自本机 `renkolab/local/vendor/th-re-data/data/th17.v1.00b/type-structs-own.json`，再与上述指令的寻址逐项交叉核对：`zEnemy.data` 位于 +0x120c；`zEnemyData.life` +0x3f74，`zEnemyLife` 内 current、maximum、remaining、scaled、threshold、total_damage、is_spell 分别为 +0/+4/+8/+0xc/+0x10/+0x14/+0x18；`zEnemyData.interrupts` +0x4098，对应整敌 +0x52a4（stride 0x88，hp/time/life和timeout子名各位于 +0/+4/+8/+0x48）。ECL opcode 与 handler 对应见 [TH17 指令表](../../../TouhouMaps/docs/ecl/th17/th17-instructions.md) 和本机 th-re-data `labels.json`。本次以 [持久工程登记](../../../renkolab/games/th17.v1.00b/INDEX.md) 的工具键 `th17.v1.00b` 调用已有 `tooling/ghidra/scripts/decompile_funcs.py`、`dump_func_asm.py`、`find_struct_writes.py` 只读核查，未重新建库、未改原生工程。机体 SHT 上限的各机体实际数值未提取，不作为独立训练火力配置的前置条件。

### 章节统计（569）

569 的本作 handler `0x423b63` 读取 `EnemyData+0x454c` 的旧权重；旧值0可写新值并只在正数时通过 `0x429b50` 累加全局生成权重；旧值1可修改并累加新值减1；其余旧值不变。570（`0x423bbc`）在章匹配且权重非零时提交权重并清字段。已有 [三作章节标志专题](../../../TouhouMaps/docs/ecl/topics/th16-th18-chapter-flags.md#569登记本敌的章节生成权重) 的本作机器码片段差分验证；本次又读取原生指令确认，未见该指令直接改变碰撞、受击或弹幕，按已批准章节统计省略。该专题没有确认合计的奖励消费者，不将其误认成动物灵掉落 API。
