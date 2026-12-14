// TH17 v1.00b Extra 关底 Boss2（第二非符）。
// 源：st07bs.ecl.txt:228-287 Boss2，攻击子程 Boss2_at：289-314。
// 独立单段：入口 (0,128)，可削 HP 18000-3000=15000，TIME_LIMIT=3720（练习缓冲 120 + 段内 3600）。
// 源 setInvuln(120) 在练习缓冲之后；Boss2 未重设 moveLimit，沿用首符 (0,128,240,224)。

const TIME_LIMIT: int = 3720;
const OPENING_BUFFER: int = 120;   // 练习缓冲，含在 TIME_LIMIT 内
const SOURCE_INVULN: int = 120;    // 源 Boss2 入口 setInvuln(120)
const SOURCE_PREAMBLE: int = 60;   // 源 anmPlay + wait(60) 的时长（纯表现，保留时钟）

// 源 Boss2_at：etSprite type 12 / color 6（本作弹型表 TH17_ARROWHEAD=544）。
const TH17_ARROWHEAD: int = 544;
const ARROW_COLOR: int = 6;

// 源 Boss2_at 固定环：etAim mode 3（固定方向环），etCount 4 路 × 1 层，每轮 wait(3)，100 轮。
const RING_WAYS: int = 4;
const RING_ROUNDS: int = 100;
const RING_ROUND_WAIT: int = 3;
const BIRTH_SPEED: fx = 0.5fx;     // etSpeed 首速（M=1 只用首速）
// 净出生距离 = etDist 32 − ANIM 反退 4×初速 0.5；正负沿各自弹角，逐颗生效。
const SPAWN_DIST: fx = 30fx;
// 源角步 ±0.13962634 rad = ±8°（每轮对锁定基角累加）。
const GROUP_STEP: angle = 8deg;

// 源 VELTIME 2097152：先 a=60 至 5，再 a=30 至 1，方向取当前弹角（保持）。
xformdef RING_MOTION() {
    step_speed(5fx, 60);
    wait(60);
    step_speed(1fx, 30);
}

// moveRand(60,4,1.0) 在继承的 moveLimit(0,128,240,224) 下运行：
// 方向内区 x<±60（宽/4）、y<72 或 >184（中心 128 ± 高/4），位置夹 x∈[-120,120]、y∈[16,240]。
// 共享槽：int0=下一步计数；fx0/fx1=逻辑单位方向。目标在 ECL 之后积分，先武装下一次位移。
const MOVE_FRAMES: int = 60;

sub move_arm() {
    var k: int = self_int(0) + 1;
    set_self_int(0, k);
    var speed: fx = 0fx;
    if k < MOVE_FRAMES { speed = (MOVE_FRAMES - k) as fx / 60fx; } // 1 - k/60
    var nx: fx = $self_x + self_fx(0) * speed;
    var ny: fx = $self_y + self_fx(1) * speed;
    if nx < -120fx { nx = -120fx; }
    if nx > 120fx { nx = 120fx; }
    if ny < 16fx { ny = 16fx; }
    if ny > 240fx { ny = 240fx; }
    move_vel_xy(0, nx - $self_x, ny - $self_y, EASE_LINEAR);
}

sub move_begin(a: angle) {
    set_self_fx(0, cos(a));
    set_self_fx(1, sin(a));
    set_self_int(0, 0);
    move_arm();
}

sub move_rand() {
    // 源 412 方向抽样；下列为未回绕的整数 BAM。
    var r: int = rand(65536) - 32768;
    var a: int = r / 3;
    if $self_x < -60fx {
        a = r / 3;
    } else if $self_x > 60fx {
        a = r / 3 + 32768;
        if a > 32768 { a = a - 65536; } // 源仅本分支显式规约
    } else {
        a = r / 4;
        var choose: int = rand(65536) % 3;
        if $player_x > $self_x {
            if choose == 0 { a = a + 32768; }
        } else {
            if choose != 0 { a = a + 32768; }
        }
        // 源 fabs 判定先于中央分支的规约。
    }
    if $self_y < 72fx {
        if a < 0 { a = -a; }
    } else if $self_y > 184fx {
        if a < 0 { a = -a; }
        a = -a;
    }
    // 原生 ±pi/2 护栏，epsilon 0.05 rad（约 522 BAM）。
    if a > -16906 && a < -15862 {
        if a < -16384 { a = -16906; } else { a = -15862; }
    } else if a > 15862 && a < 16906 {
        if a < 16384 { a = 15862; } else { a = 16906; }
    }
    move_begin(a as angle);
}

// 源 moveRand 后的 wait(60)：每帧武装下一运动 tick 的限位位移（与源等待并行推进）。
sub move_wait(frames: int) {
    for i in 0..frames {
        wait(1);
        move_arm();
    }
}

sub main() {
    _ = spawn_enemy(0fx, 128fx, 15000, 0, 0, 0, boss_main);
    loop { wait(600); }
}

async sub boss_main() {
    set_hurtbox(20fx); // 源 setHurtbox(40,40) 正方形取内切圆半边长
    set_hitbox(24fx);  // 源 setHitbox(48,48) 正方形取内切圆半边长
    set_invuln(65535); // 练习缓冲期内不可削血；下一阶段由源的 setInvuln(120) 覆盖
    phase_begin(0, pattern, TIME_LIMIT, 0);
    wait_spell();
    loop { wait(1); }
}

async sub pattern() {
    wait(OPENING_BUFFER);          // 120 帧练习缓冲
    set_invuln(SOURCE_INVULN);     // 源 Boss2：setInvuln(120)，自缓冲后开始
    wait(SOURCE_PREAMBLE);         // 源动画/音效前奏仅保留时钟

    // 源 Boss2_1516/1284：两组交替，组间隔 160 帧；角步 +8°、-8° 交替。
    loop {
        spawn ring_group(8deg);
        wait(100);
        move_rand();
        move_wait(MOVE_FRAMES);
        spawn ring_group(-8deg);
        wait(100);
        move_rand();
        move_wait(MOVE_FRAMES);
    }
}

// 源 Boss2_at：每组开始仅锁一次玩家角，之后固定环每轮以该角 + 累加角步出 4 路。
async sub ring_group(step: angle) {
    sh_reset(0);
    sh_sprite(0, TH17_ARROWHEAD, ARROW_COLOR);
    sh_ring(0, 1);
    sh_aim(0, 0);
    sh_count(0, RING_WAYS, 1);
    sh_speed(0, BIRTH_SPEED, 0fx);
    sh_offset(0, 0fx, -24fx);       // 源 etOffset(0,-24)：以当时本体 +(0,-24) 为基准
    sh_dist(0, SPAWN_DIST);         // 源 etDist 32 叠加 ANIM 反退
    sh_xform(0, RING_MOTION());
    var c: angle = atan2($player_y - $self_y, $player_x - $self_x); // 源 %C = %ANGLE_PLAYER
    for i in 0..RING_ROUNDS {
        sh_angle(0, c, 0deg);
        sh_fire(0);
        c = c + step;
        wait(RING_ROUND_WAIT);
    }
}
