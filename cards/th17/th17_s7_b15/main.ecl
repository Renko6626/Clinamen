// TH17 v1.00b Extra Boss8（st07bs.ecl.txt:774-863）：第 8 非符。
// 公共 Boss 段 st07bs.ecl.txt:6-121 给 40/40 hurt、48/48 hit 与 20000 血；
// Boss8 的 setInterrupt(0,5000,4200) 对应本卡可削量 15000 与源 4200 帧。

const TIME_LIMIT: int = 4320;      // 120 练习缓冲 + 源 4200
const BUFFER: int = 120;
const BOSS_HP: int = 15000;        // 源 20000 -> 5000
const TH17_ARROWHEAD: int = 544;   // 源 etSprite(0,12,2)
const GROUP_STEP_BAM: int = 40503; // 源 3.883222 rad，精确到 BAM 最近整数

xformdef B8_VELTIME {
    // 源 etEx(0,0,2097152,100,-999999,2.0,-999999)：100 帧内 1.0 -> 2.0，方向取当前角。
    step_speed(2fx, 100);
}

sub main() {
    _ = spawn_enemy(0fx, 128fx, BOSS_HP, 0, 0, 0, boss_main);
    loop { wait(60); }
}

async sub boss_main() {
    // 公共 Boss 段 @3：setHurtbox(40,40)/setHitbox(48,48)，方形取半边。
    set_hurtbox(20fx);
    set_hitbox(24fx);
    // 外壳练习缓冲；源自己的 setInvuln(120) 在缓冲结束后重新写入。
    set_invuln(65535);
    phase_begin(0, boss8_pattern, TIME_LIMIT, 0);
    wait_spell();
    loop { wait(1); }
}

async sub boss8_pattern() {
    wait(BUFFER);
    set_invuln(120);                          // 源 setInvuln(120)
    move_to(60, 0fx, 128fx, EASE_QUAD_OUT);   // 源 movePosTime(60,4,0,128)
    wait(120);                                // 源 wait(120)
    wait(60);                                 // 源 wait(60)；t=180 进攻击环
    // 源 moveLimitReset()/moveLimit(0,128,240,64) 由 b8_arm_next_step 的夹界承担。
    loop {
        spawn boss8_at(10, GROUP_STEP_BAM);   // @Boss8_at(10, 3.883222) async
        b8_wait(40);
        b8_move_rand();                       // moveRand(60,4,1.0)
        b8_wait(60);
        spawn boss8_at(10, -GROUP_STEP_BAM);  // @Boss8_at(10, -3.883222) async
        b8_wait(40);
        b8_move_rand();
        b8_wait(60);
    }
}

async sub boss8_at(ways: int, step_bam: int) {
    var step: angle = step_bam as angle;
    sh_reset(0);
    sh_sprite(0, TH17_ARROWHEAD, 2);
    sh_aim(0, 0);                 // 源 etAim(0,3)：固定方向环
    sh_ring(0, 1);
    sh_count(0, ways, 1);
    sh_speed(0, 1fx, 0fx);
    sh_xform(0, B8_VELTIME);
    // 源 etDist(0,32) 沿每颗实际角 32；出生 ANIM 再反退 4×初速 1.0，净 28。
    sh_dist(0, 28fx);
    sh_offset(0, 0fx, -24fx);     // 源 etOffset(0,0,-24)
    var c: angle = aim_player();  // 源每组只锁一次 %ANGLE_PLAYER
    for i in 0..37 {
        sh_angle(0, c, 0deg);
        c = c + step;
        sh_fire(0);
        wait(3);
    }
}

// moveRand(60,4,1.0) 与 moveLimit(0,128,240,64)：复用 TH18/movement.md 已核配方，
// 仅按本卡限位取界：位置 x±120、y96..160，方向内区 x±60、y112..144。
// int 槽 0 = 步计数，fx 槽 0/1 = 逻辑方向 cos/sin。
sub b8_arm_next_step() {
    var k: int = self_int(0) + 1;
    set_self_int(0, k);
    var speed: fx = 0fx;
    if k < 60 { speed = (60 - k) as fx / 60; }
    var nx: fx = $self_x + self_fx(0) * speed;
    var ny: fx = $self_y + self_fx(1) * speed;
    if nx < -120fx { nx = -120fx; }
    if nx > 120fx { nx = 120fx; }
    if ny < 96fx { ny = 96fx; }
    if ny > 160fx { ny = 160fx; }
    move_vel_xy(0, nx - $self_x, ny - $self_y, EASE_LINEAR);
}

sub b8_begin_angle(a: angle) {
    set_self_fx(0, cos(a));
    set_self_fx(1, sin(a));
    set_self_int(0, 0);
    b8_arm_next_step();
}

sub b8_wait(frames: int) {
    for i in 0..frames {
        wait(1);
        b8_arm_next_step();
    }
}

sub b8_move_rand() {
    var r: int = rand(65536) - 32768;
    var a: int = r / 3;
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
    // 原生 ±π/2 护栏（ε=0.05rad，最近 BAM 边界）。
    if a > -16906 && a < -15862 {
        if a < -16384 { a = -16906; } else { a = -15862; }
    } else if a > 15862 && a < 16906 {
        if a < 16384 { a = 15862; } else { a = 16906; }
    }
    b8_begin_angle(a as angle);
}
