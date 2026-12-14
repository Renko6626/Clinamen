// TH17 v1.00b Extra 关底 Boss4（第 4 非符）
// 源：st07bs.ecl.txt:406-469 (Boss4)，471-496 (Boss4_at)；入口状态 6-121 (Boss)。
// 独立非符段：源 lifeSet(18000)、下一中断阈值 3000 -> 本体等效 15000 HP；相位阈值 0。
// 源 Boss() 的 setInvuln(120) 与本段 Boss4 自身的 setInvuln(120) 分开：前者是练习缓冲，
// 后者在源 t0 开始并计入 3600 攻击时限。
// 省略（已批准/表现/无前段残弹）：etCancel/etClear 段首清弹、bombShield(0,0)、flagClear、
// BossItem 掉落、timerReset/killAllAsync/enmKillAll、spellEnd/funcSet/laserCancel、
// anm/playSound/fog/stars/lifeMarker、setInterrupt（改由 phase_begin 负责）与 debug22。
// EX ANIM 只保留出生反退 4 帧（4 x 初速 0.5），并入 sh_dist；VELTIME 链与独立等待保留。

const TIME_LIMIT: int = 3720;    // 120 练习缓冲 + 源 3600 攻击时限
const OPENING_BUFFER: int = 120; // 练习缓冲：真实 Boss 在缓冲内不被削血
const SOURCE_INVULN: int = 120;  // 源 Boss4 setInvuln(120)，从源 t0 起
const SOURCE_PRELUDE: int = 60;  // 源 wait(120) 之后的 wait(60)，首组在源 t180

const TH17_ARROWHEAD: int = 544; // 源 etSprite(12,13)：type12 箭弹，半径 2.4

const SHOT_WAYS: int = 7;        // 源 etCount(0, $A, 1)，$A = 7
const SHOT_ROUNDS: int = 60;     // 源 $D = 60
const SHOT_INTERVAL: int = 3;    // 源每轮 wait(3)

// 源 etEx VELTIME 链：60 帧 0.5 -> 4.5，再 30 帧 -> 1.0；方向哨兵 = 保持当前弹角。
// @N 是后置等待，所以第一条 STEP 发射后等 60 帧再启动第二条。
xformdef SPEED_CHAIN {
    @60 step_speed(4.5fx, 60);
    step_speed(1fx, 30);
}

// 敌共享槽：移动逻辑方向。源 Boss4 本身不读这些槽。
const MV_COS: int = 0;
const MV_SIN: int = 1;
const MV_STEP: int = 0; // int 槽 0 保存 moveRand 步计数

// 源 Boss4_at：每组开始锁一次玩家角，固定 7 路环、每轮 wait(3)，基角每轮加减源弧度
// 0.13962634（8°）。出弹点 = 当时本体 + (0,-24)，再沿每颗实际弹角推 32，
// 其中出生 ANIM 反退 4 x 初速 0.5，故净 etDist = 30。
async sub boss4_at(sign: angle) {
    var base: angle = aim_player();
    sh_reset(0);
    sh_sprite(0, TH17_ARROWHEAD, 13);
    sh_ring(0, 1);
    sh_aim(0, 0);
    sh_count(0, SHOT_WAYS, 1);
    sh_speed(0, 0.5fx, 0fx);
    sh_offset(0, 0fx, -24fx);
    sh_dist(0, 30fx); // 32 - 4*0.5
    sh_xform(0, SPEED_CHAIN);
    for i in 0..SHOT_ROUNDS {
        sh_angle(0, base, 0deg);
        sh_fire(0);
        base = base + sign;
        wait(SHOT_INTERVAL);
    }
}

// 源 moveRand(60,4,1.0) + moveLimit(0,128,240,64)：
// 实际位置界 x[-120,120]、y[96,160]；方向抽样内区 x±60、y112..144。
sub arm_move() {
    var k: int = self_int(MV_STEP) + 1;
    set_self_int(MV_STEP, k);
    var speed: fx = 0fx;
    if k < 60 { speed = (60 - k) as fx / 60fx; }
    var nx: fx = $self_x + self_fx(MV_COS) * speed;
    var ny: fx = $self_y + self_fx(MV_SIN) * speed;
    if nx < -120fx { nx = -120fx; }
    if nx > 120fx { nx = 120fx; }
    if ny < 96fx { ny = 96fx; }
    if ny > 160fx { ny = 160fx; }
    move_vel_xy(0, nx - $self_x, ny - $self_y, EASE_LINEAR);
}

sub move_rand_begin() {
    var r: int = rand(65536) - 32768;
    var a: int = r / 3;
    if $self_x < -60fx {
        a = r / 3;
    } else if $self_x > 60fx {
        a = r / 3 + 32768;
        if a > 32768 { a = a - 65536; } // 源右侧分支显式规约
    } else {
        a = r / 4;
        var choose: int = rand(65536) % 3;
        if $player_x > $self_x {
            if choose == 0 { a = a + 32768; }
        } else {
            if choose != 0 { a = a + 32768; }
        }
        // 源中央分支加 pi 后不先规约，fabs 修正不能提前 wrap。
    }
    if $self_y < 112fx {
        if a < 0 { a = 0 - a; }
    } else if $self_y > 144fx {
        if a < 0 { a = 0 - a; }
        a = 0 - a;
    }
    if a > -16906 && a < -15862 {
        if a < -16384 { a = -16906; } else { a = -15862; }
    } else if a > 15862 && a < 16906 {
        if a < 16384 { a = 15862; } else { a = 16906; }
    }
    set_self_fx(MV_COS, cos(a as angle));
    set_self_fx(MV_SIN, sin(a as angle));
    set_self_int(MV_STEP, 0);
    arm_move();
}

// 源移动与父任务 wait 并行：每次 wait(1) 只安排下一源运动 tick。
sub move_wait(frames: int) {
    for i in 0..frames {
        wait(1);
        arm_move();
    }
}

async sub boss_pattern() {
    wait(OPENING_BUFFER);
    set_invuln(SOURCE_INVULN); // 源 t0 setInvuln(120)，计入 3600
    wait(120);                 // 源 movePosTime 在 (0,128) 起步，零位移后的 wait(120)
    // 源 moveLimit(0,128,240,64) 从此生效；helper 直接使用该界。
    wait(SOURCE_PRELUDE);      // 源 wait(60)，首组在缓冲后 t180

    loop {
        spawn boss4_at(8deg);    // 源 Boss4_at(7, +0.13962634) async
        wait(100);
        move_rand_begin();       // 非阻塞移动；与随后 wait(60) 并行
        move_wait(60);
        spawn boss4_at(0deg - 8deg); // 源 Boss4_at(7, -0.13962634) async
        wait(100);
        move_rand_begin();
        move_wait(60);
    }
}

async sub boss_entry() {
    set_hurtbox(20fx); // Boss 默认 40x40 -> 半边长 20
    set_hitbox(24fx);  // Boss 默认 48x48 -> 半边长 24
    set_invuln(65535);
    phase_begin(0, boss_pattern, TIME_LIMIT, 0);
    wait_spell();
    move_vel(0, 0deg, 0fx, EASE_LINEAR);
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0fx, 128fx, 15000, 0, 0, 0, boss_entry);
    loop { wait(600); }
}
