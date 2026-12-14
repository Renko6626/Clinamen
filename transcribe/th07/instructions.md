# TH07 v1.00b · zero318 指令索引

按编号查指令，按名称查签名。仅列八份解码文本实际使用的条目。子程序与时间轴有各自的编号空间；“处”是源指令静态条数，包含已收、搁置及不同难度的分支，不是发弹次数。负时间尾不计。映射来源为 [thtk 格式](../../../TouhouMaps/common/th07.eclm) 与 [zero318](../../../TouhouMaps/names/zero318/th07.eclm)，枚举见[本机统计](../work/th07/source-context/opcodes.json)。

签名按参数次序排列。S/U 为有符号/无符号 32 位整数，s/u 为 16 位整数，f 为浮点，N/n 为子程序引用，t/o 为目标脚本时间和指令位置，C 为颜色，m 为字符串。原文中的 `$` / `%` 是按整数/浮点读取变量，不能仅凭符号推断底层槽类型。角为弧度，x 向右、y 向下。实质行为优先按[运行语义](semantics.md)和[本作特殊函数](README.md#硬编码函数)核对。

## 时间轴

| ID | zero318 | 签名 | 处 | 含义 |
|---:|---|---|---:|---|
| 0 | `enemy_create` | `nfffSSS` | 1493 | 创建敌人（sub、x/y/z、HP、掉落、分数），有全局 Boss 门控。 |
| 2 | `enemy_create_mirror` | `nfffSSS` | 922 | 镜像创建，x 已是实际出生坐标；反转横移。 |
| 8 | `msg_read` | `s` | 20 | 开始对话。只作段界与状态依据。 |
| 9 | `msg_wait` | `—` | 29 | 对话未完成则本轨停表、重试。 |
| 10 | `boss_interrupt` | `SS` | 13 | 向指定 Boss 槽写入中断号，查该敌的 108 注册。 |
| 12 | `boss_wait` | `s` | 17 | 指定槽仍有活动 Boss 则本轨停表、重试。 |

## 敌人子程序

| ID | zero318 | 签名 | 处 | 含义 |
|---:|---|---|---:|---|
| 0 | `nop` | `—` | 86 | 无操作，时间标签仍有效。 |
| 1 | `enemy_delete` | `—` | 252 | 删除当前敌，停止其执行。 |
| 2 | `jump` | `to` | 393 | 跳到指定脚本时间和标签。 |
| 3 | `_loop` | `toS` | 375 | 计数槽先减一，仍大于零才跳。 |
| 4 | `set_int` | `SS` | 2543 | 写整数。 |
| 5 | `set_float` | `ff` | 2279 | 写浮点。 |
| 6 | `set_int_rand_bound` | `SU` | 7 | 写有界随机整数。 |
| 7 | `set_int_rand_bound_add` | `SUS` | 4 | 随机整数加第三参偏移。 |
| 8 | `set_float_rand_bound` | `ff` | 15 | 写浮点 U×第二参，U∈[0,1)。 |
| 9 | `set_float_rand_bound_add` | `fff` | 340 | 写 U×第二参+第三参。 |
| 10 | `set_int_rand_sign` | `SS` | 1 | 整数随机正负号。 |
| 11 | `set_float_rand_sign` | `ff` | 123 | 浮点随机正负号。 |
| 12 | `math_int_add` | `SSS` | 102 | 整数加。 |
| 13 | `math_int_sub` | `SSS` | 88 | 整数减。 |
| 14 | `math_int_mul` | `SSS` | 3 | 整数乘。 |
| 15 | `math_int_div` | `SSS` | 30 | 整数除，向零截断。 |
| 16 | `math_int_mod` | `SSS` | 27 | 整数余数。 |
| 17 | `math_inc` | `S` | 117 | 整数槽自增。 |
| 18 | `math_dec` | `S` | 1 | 整数槽自减。 |
| 19 | `math_float_add` | `fff` | 653 | 浮点加。 |
| 20 | `math_float_sub` | `fff` | 405 | 浮点减。 |
| 21 | `math_float_mul` | `fff` | 179 | 浮点乘。 |
| 22 | `math_float_div` | `fff` | 68 | 浮点除。 |
| 24 | `math_sin` | `ff` | 49 | 正弦。 |
| 25 | `math_cos` | `ff` | 42 | 余弦。 |
| 26 | `math_line_angle` | `fffff` | 2 | 写从 (x₁,y₁) 到 (x₂,y₂) 的角度。 |
| 27 | `math_float_interp` | `fSSSffff` | 165 | 目标、时长、插值族、缓动、起点、终点、起止切线。非阻塞。 |
| 28 | `jump_int_equ` | `SSto` | 46 | 整数比较，左等于右时按末两参跳转。 |
| 30 | `jump_int_neq` | `SSto` | 171 | 整数比较，左不等于右时按末两参跳转。 |
| 31 | `jump_float_neq` | `ffto` | 6 | 浮点比较，左不等于右时按末两参跳转。 |
| 32 | `jump_int_lss` | `SSto` | 15 | 整数比较，左小于右时按末两参跳转。 |
| 33 | `jump_float_lss` | `ffto` | 2 | 浮点比较，左小于右时按末两参跳转。 |
| 34 | `jump_int_leq` | `SSto` | 37 | 整数比较，左小于等于右时按末两参跳转。 |
| 35 | `jump_float_leq` | `ffto` | 11 | 浮点比较，左小于等于右时按末两参跳转。 |
| 36 | `jump_int_gre` | `SSto` | 9 | 整数比较，左大于右时按末两参跳转。 |
| 37 | `jump_float_gre` | `ffto` | 1 | 浮点比较，左大于右时按末两参跳转。 |
| 38 | `jump_int_geq` | `SSto` | 72 | 整数比较，左大于等于右时按末两参跳转。 |
| 39 | `jump_float_geq` | `ffto` | 30 | 浮点比较，左大于等于右时按末两参跳转。 |
| 40 | `math_reduce_angle` | `f` | 316 | 原位规约角度到 ±π。 |
| 41 | `call` | `N` | 857 | 同步调用；ARG 快照进入 PARAM。 |
| 42 | `ret` | `—` | 192 | 恢复调用者上下文。 |
| 43 | `set_int_from_boss` | `SSS` | 29 | 从第 3 参 Boss 槽按第 2 参读整数，写第 1 参。 |
| 44 | `set_float_from_boss` | `ffS` | 13 | 同 43，按浮点读写。 |
| 45 | `wait` | `S` | 67 | 当前敌等待指定帧数，移动和已有发射器独立推进。 |
| 46 | `move_position` | `fff` | 49 | 写当前绝对位置。 |
| 47 | `move_axis_velocity` | `fff` | 1 | 设置笛卡尔速度。 |
| 48 | `move_angular_velocity` | `f` | 21 | 设置每拍角速度。 |
| 49 | `move_speed` | `f` | 12 | 设置标量速率。 |
| 50 | `move_acceleration` | `f` | 46 | 设置沿向加速度。 |
| 52 | `__set_float_rand_in_bounds` | `fff` | 84 | 依自机横坐标与运动边界选角，详见运行语义。 |
| 54 | `move_velocity_interp` | `SSff` | 301 | 时长、缓动、角、速率。正时长插总位移，非正时长直接切速度。 |
| 55 | `move_position_interp` | `SSfff` | 329 | 时长、缓动、绝对目标 x/y/z。 |
| 56 | `move_orbit_abs` | `Sfffffff` | 48 | 公转时长、中心 x/y/z、相位、角速度、半径、径向速度。 |
| 57 | `set_orbit_distance` | `ff` | 3 | 改公转半径和径向速度。 |
| 59 | `move_as_velocity` | `S` | 6 | 切回极坐标速度运动并设置运动计时。 |
| 62 | `move_bounds_set` | `ffff` | 91 | 设置 xmin、ymin、xmax、ymax。 |
| 63 | `move_bounds_disable` | `—` | 47 | 解除限位。 |
| 64 | `bullet_fan_aimed` | `ssSSffffS` | 339 | 自机狙扇。 |
| 65 | `bullet_fan` | `ssSSffffS` | 400 | 绝对角扇。 |
| 66 | `bullet_circle_aimed` | `ssSSffffS` | 97 | 自机狙整环。 |
| 67 | `bullet_circle` | `ssSSffffS` | 426 | 绝对角整环。 |
| 69 | `bullet_offset_circle` | `ssSSffffS` | 9 | 绝对角半格错相环。 |
| 72 | `bullet_random` | `ssSSffffS` | 74 | 随机角和随机速率。 |
| 73 | `shoot_interval` | `S` | 130 | 设置周期并重置计时，零停。 |
| 74 | `shoot_interval_delayed` | `S` | 38 | 设置周期，随机化初始计时。 |
| 75 | `shoot_disable` | `—` | 16 | 只配置，抑制配置时立即发射。 |
| 76 | `shoot_enable` | `—` | 16 | 恢复后续配置即发，本指令不补发。 |
| 78 | `shoot_offset` | `fff` | 265 | 发射原点相对本敌偏移。 |
| 79 | `bullet_effects` | `SSSSSff` | 520 | 写指定 EX 槽，参数见效果表。 |
| 80 | `bullet_cancel` | `—` | 7 | 消弹，保留对后续控制流的作用。 |
| 81 | `bullet_sound` | `SS` | 147 | 发射及变换音效可省略。 |
| 82 | `laser_create` | `ssffffffSSSSSS` | 60 | 创建绝对角直线激光，区分预警和实际判定。 |
| 84 | `laser_index` | `S` | 43 | 选择下一次创建使用的本敌激光槽。 |
| 85 | `laser_rotate` | `Sf` | 43 | 槽内激光相对转角。 |
| 87 | `laser_offset` | `Sfff` | 31 | 按本敌当时位置加偏移写激光原点。 |
| 89 | `laser_cancel` | `S` | 1 | 槽内激光开始消退，解除槽关联。 |
| 90 | `spellcard_start` | `sum` | 141 | 宣言并触发清弹，参数是表现索引、源 ID、标题。 |
| 91 | `spellcard_end` | `—` | 81 | 结束符卡状态。 |
| 92 | `enemy_create_abs` | `NfffSSS` | 104 | 创建子敌，原生绝对坐标。 |
| 93 | `enemy_create_rel` | `NfffSSS` | 255 | 创建子敌，相对当前敌。 |
| 94 | `enemy_kill_all` | `—` | 134 | 清场，核对受影响者与死亡回调。 |
| 95 | `anm_set_main` | `S` | 643 | 本体 ANM；识别敌种和出屏尺寸。 |
| 96 | `anm_set_poses` | `ssssS` | 93 | 方向姿态 ANM。 |
| 97 | `anm_set_slot` | `SS` | 22 | 附加 ANM 槽。 |
| 98 | `anm_death_effects` | `S` | 254 | 死亡视觉效果。 |
| 99 | `boss_set` | `S` | 46 | 非负注册 Boss 并抑制时间轴出生，负数注销。 |
| 100 | `spellcard_effect` | `Sffff` | 138 | 符卡背景演出。 |
| 101 | `enemy_set_hitbox` | `fff` | 255 | 本体盒完整三轴尺寸。 |
| 102 | `enemy_flag_collision` | `S` | 283 | 体碰开关。 |
| 103 | `enemy_flag_invulnerable` | `S` | 360 | 写可扣血位，0 禁伤、1 开伤，勿照名字取反。 |
| 104 | `enemy_flag_can_take_damage` | `S` | 99 | 命中检测开关；0 时关闭自机弹命中。 |
| 105 | `effect_sound` | `S` | 182 | 播放声音。 |
| 106 | `enemy_flags_death` | `S` | 208 | 死亡处理模式，区分销毁、保留、切阶段。 |
| 107 | `death_callback_sub` | `N` | 183 | 设死亡回调。 |
| 108 | `enemy_interrupt_set` | `NS` | 105 | 注册 sub 到中断号。 |
| 110 | `enemy_life_set` | `S` | 108 | 重设生命及显示上限。 |
| 111 | `boss_timer_set` | `S` | 120 | 设置 Boss 时钟。 |
| 112 | `life_callback_threshold` | `S` | 19 | 设置主血线。 |
| 113 | `life_callback_sub` | `N` | 22 | 指定主血线跳转。 |
| 114 | `timer_callback_threshold` | `S` | 210 | 设超时并将计时归零。 |
| 115 | `timer_callback_sub` | `N` | 91 | 设超时目标。 |
| 116 | `enemy_flag_interactable` | `S` | 28 | 交互总开关，同时门控受击和体碰。 |
| 117 | `effect_particle` | `SUC` | 45 | 粒子表现。 |
| 118 | `effect_create` | `SUCfff` | 138 | 创建特效。 |
| 119 | `drop_items` | `S` | 80 | 掉落道具。 |
| 120 | `anm_flag_rotation` | `S` | 24 | 图像随角转动。 |
| 121 | `ex_ins_call` | `SS` | 77 | 即时调用本作硬编码函数。 |
| 122 | `ex_ins_repeat` | `SS` | 59 | 替换持续回调，负号清除，0 有效。 |
| 124 | `drop_item_id` | `S` | 19 | 按 ID 掉落。 |
| 125 | `std_interrupt` | `S` | 5 | 场景脚本中断，先分辨是否仅演出。 |
| 126 | `boss_set_life_count` | `S` | 57 | Boss 剩余阶段显示。 |
| 128 | `anm_interrupt_main` | `S` | 77 | 本体动画中断。 |
| 131 | `bullet_rank_influence` | `ffSSSS` | 85 | 设置动态 Rank 的速度、路数、层数上下端点。 |
| 132 | `enemy_flag_invisible` | `S` | 99 | 不可见标记，不等于禁体碰或无敌。 |
| 133 | `boss_phase_advance` | `—` | 120 | 当前死亡回调转为超时目标，归零计时。 |
| 135 | `spellcard_flag_timeout` | `S` | 6 | 耐久标记，核收符条件及其复位。 |
| 136 | `enemy_flag_grazeable` | `S` | 17 | 打开体碰擦弹逻辑。 |
| 137 | `enemy_flag_oob_immune` | `S` | 99 | 越界保活。 |
| 138 | `trail_set` | `SSSS` | 24 | 设置尾迹标志、历史长度、判定深度、表现步长。核对尾部体碰。 |
| 139 | `enemy_lifebar_color` | `SSSC` | 52 | 血条分段颜色。 |
| 140 | `particle_color` | `ffff` | 27 | 粒子颜色。 |
| 141 | `nop_141` | `S` | 18 | 直接跳到下一指令。 |
| 142 | `enemy_invincible_time` | `S` | 292 | 临时保护时长，覆盖写入；Boss 在常规减伤后再整除 9。 |
| 143 | `bullet_cancel_radius` | `f` | 2 | 以本敌为中心按半径消弹。 |
| 144 | `call_repeat` | `SN` | 78 | 每隔指定帧数调用子程序，重装会重置参数副本和相位。 |
| 145 | `boss_interrupt` | `SS` | 84 | 向指定 Boss 槽发送中断。 |
| 146 | `bullet_clear` | `—` | 1 | 全局清弹。 |
| 148 | `life_callback_ex` | `SSN` | 32 | 按槽设置血线和回调。 |
| 149 | `spellcard_effect_position` | `Sfff` | 1 | 符卡表现位置。 |
| 150 | `anm_rotate` | `f` | 1 | 动画旋转。 |
| 151 | `math_circle_pos` | `ffff` | 8 | 按角和半径写 dx、dy 两个目标槽。 |
| 152 | `laser_angle` | `Sf` | 10 | 直接覆盖槽内激光角。 |
| 153 | `enemy_set_low_damage_hitbox` | `fff` | 3 | 设置低伤附加受击框，按统一契约处理。 |
| 154 | `drop_point_items` | `S` | 80 | 掉落点道具。 |
| 155 | `__set_float_rand_angle_to_bottom` | `f` | 47 | 依自机和左右边界选左右扇区内的角，不是随机朝下。 |
| 156 | `laser_flag_force_visible` | `SS` | 12 | 激光强制显示标志。 |
| 157 | `laser_end_length` | `Sf` | 4 | 改激光最大棒长。 |
| 158 | `laser_start_length` | `Sff` | 4 | 同时写近端和远端。 |
| 159 | `math_float_lerp` | `ffff` | 16 | 写 b+(a−b)×t，参数为 dst,a,b,t。 |
| 160 | `cherry_add` | `S` | 2 | 增加樱点，按本作约定省略。 |
| 161 | `enemy_flag_armored` | `S` | 7 | 炸弹等状态下的特殊暂停门控，不能视作常规射击免伤。 |
