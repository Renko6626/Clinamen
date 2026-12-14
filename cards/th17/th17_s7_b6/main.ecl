// TH17 v1.00b Extra 关底第三符 BossCard3 「勁疾技「デンスクラウド」」.
// 源：st07bs.ecl.txt:1453-1501 (BossCard3), 1503-1532 (BossCard3_at)。
// 入口依据：st07bs.ecl.txt:6-121 (Boss 调度), 316-378 (Boss3，另一段)。
//
// 独立符卡段：源 lifeSet(3500) 显示血量 -> 本体等效 HP 24500 (x7)，血线 0；
// 击破本体收符，超时失败。入口 (0,128)，Boss 默认框 setHurtbox(40,40)/
// setHitbox(48,48) 取半边长 20/24。TIME_LIMIT = 120 练习缓冲 + 源前奏 0 +
// 源 4200 帧符卡窗。
//
// 源 BossCard3 在 t=0 发起 movePosTime(60,4,0,224)；+90 标签后进入同步
// BossCard3_at()，该调用在段结束前不返回（外层 $B/$C 循环与 wait(40) 不可达），
// 实际攻击即其内部 10000 次、每 2 帧一发的发射循环。未调用的 BossCard3_at2 不引入。
//
// 省略（外壳/表现/已批准）：timerReset/killAllAsync/enmKillAll/etCancel/etClear 的
// 段边界，spellEnd/funcSet/laserCancel/playSound/moveVel*/movePosTime(0,0)/
// moveLimitReset，$MISS_COUNT/$BOMB_COUNT/$CAPTURE，bombShield(1,0)（无炸弹，不额外
// 免伤），setInterrupt（由 spell_begin 的血线与时限承接），moveLimit(0,224,240,64)
// （之后无移动指令），anm/fog/debug22/掉落/动物灵。

const TIME_LIMIT: int = 4320;
const OPENING_BUFFER: int = 120;
const SPELL_ID: int = 93;

// TH17 逻辑行（transcribe/th17/touhou-bullets.ecl）；色号沿用源值。
const TH17_BALL2: int = 432;      // etSprite(0, 5, 2)
const TH17_ARROWHEAD: int = 544;  // SETSPRITE type 12 / color 13

// 源 %A 为弧度浮点；按 1/1024 BAM 定点累加，只在发射时取整。
// -1.570796 rad 存为 3pi/2，使取整在负角上仍对称且 mod 2pi 等价。
const Q: int = 1024;
const TURN_Q: int = 65536 * Q;
const INITIAL_A_Q: int = 49152 * Q;
const SHOT_STEP_Q: int = 41475558;  // 3.883222 rad -> BAM*1024

// 源每发出生位置：etDist(0,-280) 沿弹角，再叠加 ANIM(a=1) 的 -4*初速(0.5)。
const SPAWN_DIST: fx = -282fx;

// 源 BossCard3_at 每弹 EX 链：
//   OFFSCREEN(a=200,b=0) -> ANGLE_ACCEL(a=10, r=0.01, s=±1deg)
//   -> WAIT(320) -> SETSPRITE(12,13, 刷新基础半径) -> ANGLE_ACCEL(a=100, r=0.01, s=±1deg)
// 两个 s 在源中按配置顺序各抽一次 RANDF2；at_spawn 在每弹出生时按操作序抽样。
// OFFSCREEN 200 按“有限效果结束同帧重跑多减一次”(a=10 的 ANGLE_ACCEL 结束)折算为 199。
// ANGLE_ACCEL 到期只停加速度与角速度，已得速度保留。
xformdef CLOUD_DRIFT {
    offscreen_keep(199);
    set_ang_vel(at_spawn((((rand(65536) - 32768) * 182) / 32768) as angle));
    set_accel(0.01fx);
    wait(10);
    set_ang_vel(0deg);
    set_accel(0fx);
    wait(320);
    set_sprite_scaled(TH17_ARROWHEAD, 13);
    set_ang_vel(at_spawn((((rand(65536) - 32768) * 182) / 32768) as angle));
    set_accel(0.01fx);
    wait(100);
    set_ang_vel(0deg);
    set_accel(0fx);
}

async sub pattern() {
    // pattern 任务在 spell_begin 次帧首跑：119 + 1 覆盖 120 帧练习缓冲，只加一次。
    wait(OPENING_BUFFER - 1);
    // 源 t=0：movePosTime(60, 4, 0, 224)，mode 4 为二次减速。
    move_to(60, 0fx, 224fx, EASE_QUAD_OUT);
    wait(90);  // 源 +90 标签；此处的 moveLimit 与 %F0/$A/$B/$C 不参与攻击

    // 源 BossCard3_at 入口配置：etAim(3)/etSprite(5,2)/etCount(1,1)/etSpeed(0.5,1.0)/
    // etEx(ANIM a=1)。etAngle(0,0,0) 在首轮前即被 %A 覆盖，不单独落地。
    sh_reset(0);
    sh_sprite(0, TH17_BALL2, 2);
    sh_ring(0, 1);
    sh_aim(0, 0);
    sh_count(0, 1, 1);
    sh_speed(0, 0.5fx, 0fx);
    sh_dist(0, SPAWN_DIST);
    sh_xform(0, CLOUD_DRIFT);

    var a_q: int = INITIAL_A_Q;
    loop {
        sh_angle(0, ((a_q + 512) / Q) as angle, 0deg);  // etAngle(0, %A, 0)
        sh_fire(0);                                     // etOn(0)
        // %A += 3.883222；源 validRad(%A) 只约束浮点区间，mod 2pi 对发射角等价。
        a_q = (a_q + SHOT_STEP_Q) % TURN_Q;
        wait(2);
    }
}

async sub boss_main() {
    set_hurtbox(20fx);  // 源 setHurtbox(40,40) -> 半边长
    set_hitbox(24fx);   // 源 setHitbox(48,48)  -> 半边长
    // 引擎覆盖 F..F+N-2；121 对应 120 帧练习缓冲（与 spell_begin 同帧起算）。
    set_invuln(OPENING_BUFFER + 1);
    spell_begin(0, SPELL_ID, pattern, TIME_LIMIT, 0, 0, 0);
    wait_spell();
    kill_all_enemies(KILL_SILENT);
    move_vel(0, 0deg, 0fx, EASE_LINEAR);
    loop { wait(1); }
}

sub main() {
    // 源 BossDead 的 enmKillAll 只是段边界，不属于攻击。
    var boss: int = spawn_enemy(0fx, 128fx, 24500, 0, 0, 0, boss_main);
    while enemy_alive(boss) == 1 { wait(1); }
    kill_all_enemies(KILL_SILENT);
    loop { wait(600); }
}
