// TH17 v1.00b Stage 6 关底 Boss1（非符）
// 源：st06bs.ecl.txt:89-118 (Boss1), 156-215 (Boss1_at)；入口状态 st06bs.ecl.txt:8-87。
// 独立非符段：源 lifeSet(18600)、首中断阈值 2600，可削 16000；相位阈值 0。
// 源 Boss() 前置 setInvuln(120) 已随入场消耗，独立卡由练习缓冲承担，不再叠加。
// 省略（已批准/表现）：anm*/fog/EffChargePoint3/dialog/setChapter/flag*/debug22、
// timerReset/setInterrupt/lifeMarker/stars、$I0/$I1；EX ANIM 只保留出生反退 4 帧（并入 sh_dist）。

const TIME_LIMIT: int = 3120;      // 120 练习缓冲 + 3000 源中断窗口
const OPENING_BUFFER: int = 120;
const SOURCE_PRELUDE: int = 80;    // 源 Boss1 wait(80) 后首轮发射

const TH17_SHARD: int = 512;       // 源 etSprite(_, 10, 6)：type10 半径 2.4
const TH17_STAR_R: int = 608;      // 源 etSprite(_, 16, 10)：type16 半径 4
const TH17_BIG_BALL: int = 640;    // 源中心 etSprite(_, 18, 6)：type18 半径 8.5
const TH17_BIG_STAR_R: int = 720;  // 源尾部 etSprite(_, 23, 6)：type23 半径 7

const MOVE_COS: int = 0;           // 敌共享 fx 槽：本轮 moveRand 固定方向
const MOVE_SIN: int = 1;
const MOVE_STEP: int = 2;          // 敌共享 int 槽：moveRand 已走步数

// 源 Boss1_at 三发射器共用的 EX 链：ANIM(a=1) → WAIT(120) → VELTIME(a=60, r=3/4/5, s=-999999 取进入角)。
// ANIM 反退 4*初速(=1) 并入出生点（见各 sh_dist）；WAIT 期间保持初速 1 直飞；之后 60 帧线性加速到 target。
// 目标速度 E/N/H/L = 3/3/4/5。
xformdef SPEED_UP(target: fx) {
    wait(120);
    step_speed(target, 60 + 65536 * EASE_LINEAR);
}

// 源 moveLimit(0,128,280,64)：实际限位 x∈[-140,140]、y∈[96,160]；
// 方向抽样内区为宽高 1/4：x±70、y112..144（两者不是同一组边界）。
// 源 moveRand(100,0,0.6)：方向在本轮调用时取一次（当时 FINAL 位置与玩家 x），
// 第 k=1..100 步速度 0.6*(1-k/100)，逐帧限位夹取、不积墙外、不反弹。
sub move_next() {
    var k: int = self_int(MOVE_STEP) + 1;
    set_self_int(MOVE_STEP, k);
    var speed: fx = 0fx;
    if k < 100 { speed = ((100 - k) as fx) / 100fx * 0.6fx; }
    var nx: fx = $self_x + self_fx(MOVE_COS) * speed;
    var ny: fx = $self_y + self_fx(MOVE_SIN) * speed;
    if nx < -140fx { nx = -140fx; }
    if nx > 140fx { nx = 140fx; }
    if ny < 96fx { ny = 96fx; }
    if ny > 160fx { ny = 160fx; }
    move_vel_xy(0, nx - $self_x, ny - $self_y, EASE_LINEAR);
}

sub move_rand() {
    var r: int = rand(65536) - 32768;
    var a: int = 0;
    if $self_x < -70fx {
        a = r / 3;
    } else if $self_x > 70fx {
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
    set_self_fx(MOVE_COS, cos(a as angle));
    set_self_fx(MOVE_SIN, sin(a as angle));
    set_self_int(MOVE_STEP, 0);
    move_next();   // 预先安排下一源运动 tick（目标在阶段 5 积分）
}

// 源等待期间运动仍在推进。目标 ECL 先于阶段 5 移动执行，故每帧等待后补排下一运动 tick。
sub card_wait(frames: int) {
    for i in 0..frames {
        wait(1);
        move_next();
    }
}

// 源 Boss1_at 单轮：三发射器同为 2 路扇（etCount 2,1；etAim 1 固定方向；etAngle 基角 E、路间步进 H）。
// 顺序照源：中心（A+2=18/6, etDist 0）→ A/A+1 各 5 个半径 20 的圆周偏移点（每点间隔 36°）→ 尾部（A+2=23/6, etDist -32）。
// 每颗净出生距离 = etDist - 4*初速(1)，即 ANIM 四帧反退（保留）。
// 源 H 以 400° 起每轮递减、可越过一周；sh_angle 的 step 按有符号 16 位消费（>180° 会翻到负侧）。
// 两路恒为 {E±H/2}：先把 H 规约到 [0,720)；s≥540 取 s−720（基角 E），180≤s<540 取 s−360 且基角
// E+180°，否则取 s（基角 E）。三种情况下 s 都落在 [-180,180) 内，可安全下发。
sub fire_round(e: angle, hdeg: int) {
    var s: int = hdeg % 720;
    if s < 0 { s = s + 720; }
    var base: angle = e;
    if s >= 540 {
        s = s - 720;
    } else if s >= 180 {
        s = s - 360;
        base = e + 180deg;
    }
    var step: angle = (s * 65536 / 360) as angle;
    sh_angle(0, base, step);
    sh_angle(1, base, step);
    sh_angle(2, base, step);
    // 中心：源 etSprite(A+2,18,6) + etDist(A+2,0)
    sh_sprite(2, TH17_BIG_BALL, 6);
    sh_dist(2, -4fx);
    sh_fire(2);
    // 圆周 10 点：源 %I 从 E 起每次 +0.628319 rad(36°)，A 与 A+1 交替；
    // 每颗同样沿自身角度反退 4（ANIM 四帧，并入 sh_dist）。
    sh_dist(0, -4fx);
    sh_dist(1, -4fx);
    var i: angle = e;
    for j in 0..5 {
        sh_offset_rad(0, i, 20fx);
        sh_fire(0);
        i = i + 36deg;
        sh_offset_rad(1, i, 20fx);
        sh_fire(1);
        i = i + 36deg;
    }
    // 尾部：源 etSprite(A+2,23,6) + etDist(A+2,-32)
    sh_sprite(2, TH17_BIG_STAR_R, 6);
    sh_dist(2, -36fx);
    sh_fire(2);
}

async sub boss_pattern() {
    set_self_int(MOVE_STEP, 100);  // 段首站定：源在首轮前无移动
    wait(OPENING_BUFFER);
    wait(SOURCE_PRELUDE);

    var rank: int = global(GVAR_RANK);
    var fdeg: int = 31;        // 源 !E/N/H 0.541052 rad = 31°；!LO 0.471239 rad = 27°
    var vtarget: fx = 3fx;
    var easy_skip: int = 0;
    if rank == RANK_HARD { vtarget = 4fx; }
    if rank == RANK_LUNATIC { fdeg = 27; vtarget = 5fx; }
    if rank == RANK_EASY { easy_skip = 1; }

    // 三个发射器：0=源 A（10/6），1=源 A+1（16/10），2=源 A+2（中心与尾部换型）
    sh_reset(0);
    sh_sprite(0, TH17_SHARD, 6);
    sh_ring(0, 0);
    sh_aim(0, 0);
    sh_count(0, 2, 1);
    sh_speed(0, 1fx, 0fx);
    sh_xform(0, SPEED_UP(vtarget));
    sh_reset(1);
    sh_sprite(1, TH17_STAR_R, 10);
    sh_ring(1, 0);
    sh_aim(1, 0);
    sh_count(1, 2, 1);
    sh_speed(1, 1fx, 0fx);
    sh_xform(1, SPEED_UP(vtarget));
    sh_reset(2);
    sh_sprite(2, TH17_BIG_BALL, 6);
    sh_ring(2, 0);
    sh_aim(2, 0);
    sh_count(2, 2, 1);
    sh_speed(2, 1fx, 0fx);
    sh_xform(2, SPEED_UP(vtarget));

    loop {
        // 源 %ANGLE_PLAYER 在每次 Boss1_at 调用时只锁一次，30 轮共用。
        var e: angle = aim_player();
        var hdeg: int = 400;   // 源 %H 初值 6.981317 rad = 400°（勿先规约至一周）
        var l: int = -1;       // 源 $L；Easy 仅发偶数轮
        for m in 0..30 {
            l = l + 1;
            if easy_skip == 0 || l % 2 == 0 {
                fire_round(e, hdeg);
            }
            hdeg = hdeg - fdeg; // 源 %H = %H - %F
            card_wait(5);
        }
        card_wait(60);
        move_rand();           // 源 moveRand(100, 0, 0.6)
        card_wait(60);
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
    _ = spawn_enemy(0fx, 128fx, 16000, 0, 0, 0, boss_entry);
    loop { wait(600); }
}
