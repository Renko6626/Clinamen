// TH17 v1.00b Extra 关底 第6非符 (st07bs.ecl.txt:588-653 Boss6).
// 源血 18000->3000（setInterrupt 阈值），独立卡等效可削 HP 15000；方形框 40/48 各取半边 20/24。

const TIME_LIMIT: int = 4320;      // 120 练习缓冲 + 源 Boss6 段 4200 帧
const OPENING_BUFFER: int = 120;   // 额外练习缓冲，只加一次
const B6_HP: int = 15000;          // 源 lifeSet(18000) - 中断阈值 3000
const B6_INVULN: int = 120;        // 源 Boss6 入口 setInvuln(120)
const B6_STEP: int = 2276;         // 源角步 0.21816616 rad (=12.5deg) 的 BAM 值
const B6_SHAPE: int = 544;         // 源 etSprite(0,12,8): TH17_ARROWHEAD 逻辑行，色号 8

// 源 EX: VELTIME a=40 到速 6，再 VELTIME a=30 到速 2；s 为哨兵→沿每颗弹自身角。
xformdef B6_VEL {
    step_speed(6fx, 40);
    wait(40);
    step_speed(2fx, 30);
}

// 源 412 moveRand(60,4,1.0) + 场地 moveLimit(0,128,240,64)。
// 取角内区 x±60、y112..144；实际位置逐帧夹在 x±120、y96..160。
// 本卡占用该敌共享 int 槽0 = 下一运动步计数，fx 槽0/1 = 逻辑单位向量。
sub b6_arm_next_step() {
    var k: int = self_int(0) + 1;
    set_self_int(0, k);
    var speed: fx = 0fx;
    if k < 60 { speed = (60 - k) as fx / 60; }   // 源 speed(k)=1-k/60，第60步为0
    var nx: fx = $self_x + self_fx(0) * speed;
    var ny: fx = $self_y + self_fx(1) * speed;
    if nx < -120fx { nx = -120fx; }
    if nx > 120fx { nx = 120fx; }
    if ny < 96fx { ny = 96fx; }
    if ny > 160fx { ny = 160fx; }
    move_vel_xy(0, nx - $self_x, ny - $self_y, EASE_LINEAR);
}

sub b6_move_rand() {
    // 源 405b90 = 有符号单位随机量 * π；以下为未 wrap 的整数 BAM。
    var r: int = rand(65536) - 32768;
    var a: int = r / 3;
    if $self_x < -60fx {
        a = r / 3;
    } else if $self_x > 60fx {
        a = r / 3 + 32768;
        if a > 32768 { a = a - 65536; }            // 只有右侧分支显式规约
    } else {
        a = r / 4;
        var choose: int = rand(65536) % 3;         // 源 WORD 取模3，含其微小偏差
        if $player_x > $self_x {
            if choose == 0 { a = a + 32768; }
        } else {
            if choose != 0 { a = a + 32768; }
        }
        // 中央分支在源 fabs 之前不规约，保留未 wrap 值。
    }
    if $self_y < 112fx {
        if a < 0 { a = -a; }                       // 上带：强制朝下（正角）
    } else if $self_y > 144fx {
        if a < 0 { a = -a; }
        a = -a;                                    // 下带：强制朝上（负角）
    }
    // 源 ±π/2 护栏，epsilon 0.05 rad ≈ 522 BAM（本卡方向区间实际不可达）。
    if a > -16906 && a < -15862 {
        if a < -16384 { a = -16906; } else { a = -15862; }
    } else if a > 15862 && a < 16906 {
        if a < 16384 { a = 15862; } else { a = 16906; }
    }
    set_self_fx(0, cos(a as angle));
    set_self_fx(1, sin(a as angle));
    set_self_int(0, 0);
    b6_arm_next_step();
}

sub b6_wait(frames: int) {
    for i in 0..frames {
        wait(1);
        b6_arm_next_step();
    }
}

// 源 Boss6_at(A=4,B=±step)：每组只锁一次玩家角，40 轮固定 4 路环，每轮 wait(3)，角步 ±step。
// 原生层 q 速 1/0.5/0，每层沿自身角反退 4×初速，故出生距离 32-4*v 分为三个发射器。
async sub b6_group(step: angle) {
    sh_reset(0);
    sh_ring(0, 1); sh_aim(0, 0); sh_sprite(0, B6_SHAPE, 8);
    sh_count(0, 4, 1); sh_speed(0, 1.0fx, 0fx); sh_dist(0, 28fx);
    sh_offset(0, 0fx, -24fx); sh_xform(0, B6_VEL);

    sh_reset(1);
    sh_ring(1, 1); sh_aim(1, 0); sh_sprite(1, B6_SHAPE, 8);
    sh_count(1, 4, 1); sh_speed(1, 0.5fx, 0fx); sh_dist(1, 30fx);
    sh_offset(1, 0fx, -24fx); sh_xform(1, B6_VEL);

    sh_reset(2);
    sh_ring(2, 1); sh_aim(2, 0); sh_sprite(2, B6_SHAPE, 8);
    sh_count(2, 4, 1); sh_speed(2, 0fx, 0fx); sh_dist(2, 32fx);
    sh_offset(2, 0fx, -24fx); sh_xform(2, B6_VEL);

    var base: angle = aim_player();        // %C = %ANGLE_PLAYER，每组仅锁一次
    for i in 0..40 {
        sh_angle(0, base, 0deg);
        sh_angle(1, base, 0deg);
        sh_angle(2, base, 0deg);
        sh_fire(0);
        sh_fire(1);
        sh_fire(2);
        base = base + step;                // %C += %B
        wait(3);
    }
}

async sub b6_pattern() {
    // 额外练习缓冲：仅在缓冲期无敌，体碰照源保留；首 235 帧不掉血。
    set_invuln(65535);
    wait(OPENING_BUFFER);

    // ---- 源 Boss6 入口 t=0 ----
    set_invuln(B6_INVULN);                 // 源 setInvuln(120)，计入攻击时限
    set_hurtbox(20fx);                     // 源 setHurtbox(40,40) 取半边
    set_hitbox(24fx);                      // 源 setHitbox(48,48) 取半边
    move_vel(0, 0deg, 0fx, EASE_LINEAR);   // 源 moveVel/moveVelTime(0,0)：停下
    wait(120);                             // 源 wait(120)
    wait(60);                              // 源 wait(60)，t=180 首组

    // 源 Boss6_1432：两组交替，组间隔 100 帧；moveRand 之后的 wait(60) 逐帧推进移动。
    loop {
        spawn b6_group(B6_STEP as angle);
        wait(40);
        b6_move_rand();
        b6_wait(60);
        spawn b6_group((0 - B6_STEP) as angle);
        wait(40);
        b6_move_rand();
        b6_wait(60);
    }
}

async sub b6_boss() {
    set_hurtbox(20fx);
    set_hitbox(24fx);
    phase_begin(0, b6_pattern, TIME_LIMIT, 0);   // 非符；打到 0 或超时结段
    wait_spell();
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0fx, 128fx, B6_HP, 0, 0, 0, b6_boss);
    loop { wait(60); }
}
