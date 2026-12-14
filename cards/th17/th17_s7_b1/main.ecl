// TH17 v1.00b Extra 关底 Boss1（非符）
// 源：st07bs.ecl.txt:122-149 (Boss1), 201-226 (Boss1_at)；入口状态 st07.ecl.txt:842-856。
// 独立非符段：源 lifeSet(18000)、首中断阈值 3000，可削 15000；相位阈值 0。
// 源 Boss() 前置 setInvuln(120)/入场等待已随剧情消耗，独立卡由练习缓冲承担，不再叠加。
// 省略（已批准/表现）：anm*/playSound/fog/EffChargePoint/dialog/setChapter/flag*/debug22、
// timerReset/setInterrupt/lifeMarker/stars、$GI1/$CAPTURE/$SPELL_ID；EX ANIM 只保留出生反退 4 帧（并入 sh_dist）。

const TIME_LIMIT: int = 3720;      // 120 练习缓冲 + 3600 源中断窗口
const OPENING_BUFFER: int = 120;
const SOURCE_PRELUDE: int = 60;    // 源 Boss1 wait(60) 后首组异步
const TH17_ARROWHEAD: int = 544;   // 源 etSprite(_, 12, 2)：type12 半径 2.4

const MV_COS: int = 0;             // 敌共享 fx 槽：本轮 moveRand 固定方向
const MV_SIN: int = 1;
const MV_STEP: int = 2;            // 敌共享 int 槽：本轮 moveRand 已走步数

const ROUNDS: int = 100;           // 每组 100 轮
const FIRE_INTERVAL: int = 3;      // 每轮 wait(3)
const MOVE_FRAMES: int = 60;       // moveRand(60,4,1.0) 的时长

// 源 Boss1_at EX 链：ANIM(a=1) → VELTIME(a=60,r=4,s=-999999 取进入角) → VELTIME(a=30,r=1,s=-999999)。
// ANIM 反退 4*初速(=0.5) 并入出生点（sh_dist=32-2=30）。两段 VELTIME 顺序执行：60 帧到 4、再 30 帧到 1。
xformdef SPEED_RAMP {
    @60 step_speed(4fx, 60 + 65536 * EASE_LINEAR);
    step_speed(1fx, 30 + 65536 * EASE_LINEAR);
}

// 源 Boss1_at 一组：进入时锁一次玩家角（%C=%ANGLE_PLAYER），
// 每轮 etAngle(C)、C+=B、etOn，100 轮、每轮 wait(3)。3 路固定环（etAim 3，alpha=C，delta=0）。
// 每次以当时本体 +(0,-24) 为基点，etDist 32 沿每颗实际角并叠加 ANIM 反退。
async sub boss_at(dir: angle) {
    var base: angle = aim_player();
    sh_reset(0);
    sh_sprite(0, TH17_ARROWHEAD, 2);
    sh_ring(0, 1);
    sh_aim(0, 0);
    sh_count(0, 3, 1);
    sh_speed(0, 0.5fx, 0fx);
    sh_offset(0, 0fx, -24fx);
    sh_dist(0, 30fx);
    sh_xform(0, SPEED_RAMP);
    for r in 0..ROUNDS {
        sh_angle(0, base, 0deg);
        sh_fire(0);
        base = base + dir;
        wait(FIRE_INTERVAL);
    }
}

// 源 moveLimit(0,128,240,64)：实际限位 x∈[-120,120]、y∈[96,160]；
// 方向抽样内区为宽高 1/4：x±60、y112..144。
// 源 moveRand(60,4,1.0)：方向在调用时取一次（当时 FINAL 位置与玩家 x），
// 第 k 步速度 1.0*(1-k/60)，逐帧限位夹取、不积墙外、不反弹。
sub move_next() {
    var k: int = self_int(MV_STEP) + 1;
    set_self_int(MV_STEP, k);
    var speed: fx = 0fx;
    if k < MOVE_FRAMES { speed = ((MOVE_FRAMES - k) as fx) / 60fx * 1fx; }
    var nx: fx = $self_x + self_fx(MV_COS) * speed;
    var ny: fx = $self_y + self_fx(MV_SIN) * speed;
    if nx < -120fx { nx = -120fx; }
    if nx > 120fx { nx = 120fx; }
    if ny < 96fx { ny = 96fx; }
    if ny > 160fx { ny = 160fx; }
    move_vel_xy(0, nx - $self_x, ny - $self_y, EASE_LINEAR);
}

sub move_rand() {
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
        // 中央分支刻意不先 wrap，保留源先加 π 再做 fabs 的顺序。
    }
    if $self_y < 112fx {
        if a < 0 { a = 0 - a; }
    } else if $self_y > 144fx {
        if a < 0 { a = 0 - a; }
        a = 0 - a;
    }
    // 源 ±π/2 护栏（0.05 rad ≈ 522 BAM）。
    if a > -16906 && a < -15862 {
        if a < -16384 { a = -16906; } else { a = -15862; }
    } else if a > 15862 && a < 16906 {
        if a < 16384 { a = 15862; } else { a = 16906; }
    }
    set_self_fx(MV_COS, cos(a as angle));
    set_self_fx(MV_SIN, sin(a as angle));
    set_self_int(MV_STEP, 0);
    move_next();   // 预先安排本段首 tick（目标在阶段 5 积分）
}

// 源等待期间运动仍在推进。目标 ECL 先于阶段 5 移动执行，故每帧等待后补排下一运动 tick。
sub card_wait(frames: int) {
    for i in 0..frames {
        wait(1);
        move_next();
    }
}

// 源 Boss1：wait(60) 后进入两组交替（组间隔 160）：
// 启动 +B 组 → wait(100) → moveRand(60,4,1.0) 并行 wait(60)；启动 -B 组 → 同上 → 回到 +B 组。
async sub boss_pattern() {
    set_self_int(MV_STEP, MOVE_FRAMES);  // 段首站定：源在首组前无移动
    wait(OPENING_BUFFER);
    wait(SOURCE_PRELUDE);

    var dir: angle = 8deg;   // 源 ±0.13962634 rad
    loop {
        spawn boss_at(dir);
        card_wait(100);
        move_rand();
        card_wait(60);
        dir = 0deg - dir;
    }
}

async sub boss_entry() {
    set_hurtbox(20fx); // 源 setHurtbox(40,40) -> 半边长 20
    set_hitbox(24fx);  // 源 setHitbox(48,48)  -> 半边长 24
    set_invuln(OPENING_BUFFER); // 仅练习缓冲；源时钟开始后不再人为免伤
    phase_begin(0, boss_pattern, TIME_LIMIT, 0);
    wait_spell();
    move_vel(0, 0deg, 0fx, EASE_LINEAR);
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0fx, 128fx, 15000, 0, 0, 0, boss_entry);
    loop { wait(600); }
}
