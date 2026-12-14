// TH17 v1.00b Extra 关底 Boss3（第 3 非符）
// 源：st07bs.ecl.txt:316-378 (Boss3), 380-404 (Boss3_at)；独立段从 (0,128) 起步。
// 源 lifeSet(18500) 到下一中断阈值 3500，可削 15000；独立段用等效 HP 15000 到零。
// 120 帧练习缓冲在段内；源 Boss3 的 setInvuln(120) 接在缓冲后连续覆盖，计入 3600 帧窗口。
// 省略（已批准/表现）：BossItem 掉落、anm*/playSound/fog/flags、timerReset/setInterrupt/
// lifeMarker/stars/spellEnd/killAllAsync/enmKillAll/laserCancel/bombShield(0,0)，
// 以及本段无对象的移动清理；ANIM(a=1) 只保留沿真实弹角的 4×初速反退（并入 sh_dist）。
//
// 敌运动：源 movePosTime(60,4,0,128) + moveLimit(0,128,240,64) + moveRand(60,4,1.0)。
// moveLimit 实际夹界 x[-120,120]、y[96,160]；moveRand 方向内区 x±60、y112..144，
// 速度 1→0 线性 60 步（mode 4 只写角槽，速度沿用线性槽）。
// 目标 ECL 先于阶段 5 移动执行，故每次 wait 后补排下一运动 tick（同已有 moveRand 卡）。
// 源 wait 与移动并行，攻击任务的 wait 全部走 card_wait。

const TIME_LIMIT: int = 3720;      // 120 练习缓冲 + 3600 源计时段
const OPENING_BUFFER: int = 120;
const SOURCE_INVULN: int = 120;    // 源 Boss3 setInvuln(120)，接在练习缓冲之后

const TH17_ARROWHEAD: int = 544;   // 源 etSprite(0, 12, 6)：TH17 type 12 → 逻辑 ARROWHEAD

const MOVE_COS: int = 0;           // 敌共享 fx 槽：本轮 moveRand 固定方向
const MOVE_SIN: int = 1;
const MOVE_STEP: int = 2;          // 敌共享 int 槽：moveRand 已走步数

// 源 Boss3_at 的子弹 EX：ANIM(a=1) 出生反退 4×初速(0.5)=2，与 etDist(32) 同向合成 30；
// VELTIME(a=60, r=5, s=-999999 取进入角)：标量速 0.5 线性升到 5，方向不变。
xformdef SPEED_RAMP {
    step_speed(5fx, 60 + 65536 * EASE_LINEAR);
}

sub move_next() {
    var k: int = self_int(MOVE_STEP) + 1;
    set_self_int(MOVE_STEP, k);
    var speed: fx = 0fx;
    if k < 60 { speed = ((60 - k) as fx) / 60fx; }
    var nx: fx = $self_x + self_fx(MOVE_COS) * speed;
    var ny: fx = $self_y + self_fx(MOVE_SIN) * speed;
    if nx < -120fx { nx = -120fx; }
    if nx > 120fx { nx = 120fx; }
    if ny < 96fx { ny = 96fx; }
    if ny > 160fx { ny = 160fx; }
    move_vel_xy(0, nx - $self_x, ny - $self_y, EASE_LINEAR);
}

sub move_rand() {
    // 源 412 方向选择；下方为未回绕 BAM int。
    var r: int = rand(65536) - 32768;
    var a: int = 0;
    if $self_x < -60fx {
        a = r / 3;
    } else if $self_x > 60fx {
        a = r / 3 + 32768;
        if a > 32768 { a = a - 65536; }
    } else {
        a = r / 4;
        var choose: int = rand(65536) % 3;
        if $player_x > $self_x {
            if choose == 0 { a = a + 32768; }
        } else {
            if choose != 0 { a = a + 32768; }
        }
    }
    if $self_y < 112fx {
        if a < 0 { a = -a; }
    } else if $self_y > 144fx {
        if a < 0 { a = -a; }
        a = -a;
    }
    // 源 ±π/2 护栏（0.05 rad ≈ 522 BAM）。
    if a > -16906 && a < -15862 {
        if a < -16384 { a = -16906; } else { a = -15862; }
    } else if a > 15862 && a < 16906 {
        if a < 16384 { a = 15862; } else { a = 16906; }
    }
    set_self_fx(MOVE_COS, cos(a as angle));
    set_self_fx(MOVE_SIN, sin(a as angle));
    set_self_int(MOVE_STEP, 0);
    move_next();
}

sub card_wait(frames: int) {
    for i in 0..frames {
        wait(1);
        move_next();
    }
}

// 源 Boss3_at(5, ±0.13962634)：每组开始锁一次玩家角；固定环 5 路，
// 60 轮、每轮 wait(3)，整环按 ±8°(1456 BAM) 角步旋转。
// 出弹点 = 当时本体 + (0,-24)，再沿每颗实际角推进 32-2=30。
async sub boss_at(step: angle) {
    sh_reset(0);
    sh_sprite(0, TH17_ARROWHEAD, 6);
    sh_ring(0, 1);
    sh_aim(0, 0);
    sh_count(0, 5, 1);
    sh_speed(0, 0.5fx, 0fx);
    sh_offset(0, 0fx, -24fx);
    sh_dist(0, 30fx);
    sh_xform(0, SPEED_RAMP);

    var c: angle = aim_player();
    for i in 0..60 {
        sh_angle(0, c, 0deg);
        c = c + step;
        sh_fire(0);
        wait(3);
    }
}

async sub boss_pattern() {
    set_self_int(MOVE_STEP, 60);   // 段首站定，直到首次 moveRand
    set_self_fx(MOVE_COS, 0fx);
    set_self_fx(MOVE_SIN, 0fx);

    wait(OPENING_BUFFER);

    // 源 t0: movePosTime(60,4,0,128)，独立段已在 (0,128)，保留同型非阻塞位置插值。    move_to(60, 0fx, 128fx, EASE_QUAD_OUT);
    card_wait(120);                // 源 wait(120)，moveLimit 同帧生效（helper 夹界）
    card_wait(60);                 // 源 anmPlay + wait(60)；此刻为源 t180

    loop {
        spawn boss_at(1456bam);    // 源 +0.13962634 rad
        card_wait(100);
        move_rand();
        card_wait(60);
        spawn boss_at(-1456bam);   // 源 -0.13962634 rad
        card_wait(100);
        move_rand();
        card_wait(60);
    }
}

async sub boss_entry() {
    set_hurtbox(20fx);  // 源 setHurtbox(40,40) -> 半边长 20
    set_hitbox(24fx);   // 源 setHitbox(48,48)  -> 半边长 24
    set_invuln(OPENING_BUFFER + SOURCE_INVULN); // 练习缓冲 120 + 源 Boss3 setInvuln(120)，连续覆盖至源 t120
    phase_begin(0, boss_pattern, TIME_LIMIT, 0);
    wait_spell();
    move_vel(0, 0deg, 0fx, EASE_LINEAR);
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0fx, 128fx, 15000, 0, 0, 0, boss_entry);
    loop { wait(600); }
}
