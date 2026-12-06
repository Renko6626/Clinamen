// TH17 v1.00b st04bs.ecl Boss3 —— Stage 4 关底第三非符。
// 源：st04bs.ecl.txt:377-438（Boss3 入口与主循环），攻击子程序 Boss3_at 440-501。
// 卡帧 0 = 出生；120 帧练习缓冲对上源入口 t0；源入口 setInvuln(120) 与缓冲连续，卡内合并。
// 源显示生命 17400、下一血线 4000、超时 2100 → 可削 13400；段由 phase 计时/血线结束，
// 练习段不连入下一段 BossCard3。
//
// 主循环（源 421-434）：异步 Boss3_at(槽0,色10,157.5°±5°,+1)，wait(400/400/200/400)，
// 同步 Boss3_at(槽2,色8,135°±5°,-1)，moveRand(60,4,0.7)，wait(120)。
// Boss3_at（源 440-501）：etNew/etAim(3 固定环)/etSprite(10,$B)/etCount(3|6,1)/
// etAngle(-90°,10°)/etSpeed(0.5,1.0)；EX 链 ANIM(a=1)→SPEEDUP→WAIT(10)→VELTIME(120,当前角)。
// 400 轮：每轮基角 %C += %E*%D、%E += 0.000105（Lunatic 另 +0.000122），Easy 仅偶数轮发射，
// E/N 轮间 wait 1+(F%2)，H/L wait 1。

const TIME_LIMIT: int = 2220;       // 120 练习缓冲 + 源 2100
const ORIGINAL_TIME_LIMIT: int = 2100;
const OPENING_BUFFER: int = 120;
const SOURCE_INVULN: int = 120;     // 源入口 setInvuln(120)
const SOURCE_PRELUDE: int = 170;    // 源 wait(90) + wait(80)
const VOLLEYS: int = 400;           // 源 $G = 400 的后减一循环

// 基角：槽0 2.7488935 rad = 7π/8 = 157.5°，槽2 2.3561945 rad = 3π/4 = 135°；
// 每次调用各抽一次 %RANDF2 ∈ [-1,1) 乘 0.08726646 rad（5°）。
const BASE_A: int = 28672;
const BASE_B: int = 24576;
const JITTER_BAM: int = 910;

// 源 %E 起始 3.883222 rad；每轮 += 0.000105 rad（Lunatic 再 += 0.000122）。
// 角度以 BAM 整数 + 1/16384 BAM 分数累加，避免 1 BAM 量化把二次项放大。
const FRAC: int = 16384;
const E0_BAM: int = 40503;
const E0_FRAC: int = 7795;
const G_BAM: int = 1;
const G_FRAC: int = 1560;
const G_BAM_L: int = 2;
const G_FRAC_L: int = 6025;

const MV_COS: int = 0;
const MV_SIN: int = 1;

// 源 EX：ANIM(a=1) 反退由出生点沿角后退 4×0.5 实现；SPEEDUP 表现省略；
// WAIT(10) 后 VELTIME(a=120, r=难度目标, s=-999999 取当前角)，标量速 0.5 → 目标。
xformdef SHARD_RAMP(target: fx) {
    wait(10);
    step_speed(target, 120);
}

// 源 Boss3_at 的 etNew 段；槽、色、路数、出生角与加速目标。
sub setup_shooter(slot: int, color: int, ways: int, base: angle, ramp: fx) {
    sh_reset(slot);
    sh_sprite(slot, TH17_SHARD, color);
    sh_ring(slot, 1);              // etAim(3)：固定方向整周环
    sh_aim(slot, 0);
    sh_count(slot, ways, 1);
    sh_speed(slot, 0.5fx, 0fx);    // etSpeed(0.5, 1.0)，单层只用首速
    sh_dist(slot, -2fx);           // ANIM a=1：4 × 0.5 px 反退
    sh_angle(slot, base, 0deg);    // etAngle 第二参 10° 在单层下不参与几何
    sh_xform(slot, SHARD_RAMP(ramp));
}

// 源 Boss3_at 的 400 轮；dir=+1 为异步槽0（槽2 为 -1）。
sub run_emitter(slot: int, color: int, ways: int, base: angle, ramp: fx, rank: int, dir: int) {
    setup_shooter(slot, color, ways, base, ramp);
    var c: int = base as int;      // 基角整数 BAM（可越过 65536，引擎按低 16 位取角）
    var cf: int = 0;               // 基角的 1/FRAC BAM 分数
    var eb: int = E0_BAM;
    var ef: int = E0_FRAC;
    var gb: int = G_BAM;
    var gf: int = G_FRAC;
    if rank >= RANK_LUNATIC { gb = G_BAM_L; gf = G_FRAC_L; }
    var f: int = 0;
    while f < VOLLEYS {
        // Easy（$DIFF==0）只在偶数轮 etOn。
        if rank != RANK_EASY || f % 2 == 0 {
            sh_angle(slot, c as angle, 0deg);
            sh_fire(slot);
        }
        c = c + dir * eb;
        cf = cf + dir * ef;
        if cf >= FRAC { cf = cf - FRAC; c = c + 1; }
        if cf < 0 { cf = cf + FRAC; c = c - 1; }
        ef = ef + gf;
        if ef >= FRAC { ef = ef - FRAC; eb = eb + gb + 1; } else { eb = eb + gb; }
        f = f + 1;
        var w: int = 1;
        if rank <= RANK_NORMAL && f % 2 == 0 { w = 2; }
        wait(w);
    }
}

async sub emitter_a(base: angle, ways: int, ramp: fx, rank: int) {
    run_emitter(0, 10, ways, base, ramp, rank, 1);
}

// 源 moveRand(60, 4, 0.7) 与 moveLimit(0, 128, 280, 96)：位置夹界 x∈[-140,140]、
// y∈[80,176]，方向分区取宽高 1/4（|x| 70、y 104/152）。每帧装下一次源运动 tick。
sub arm_next_step() {
    var k: int = self_int(0) + 1;
    set_self_int(0, k);
    var speed: fx = 0fx;
    if k < 60 { speed = ((60 - k) as fx) / 60fx * 0.7fx; }
    var nx: fx = $self_x + self_fx(MV_COS) * speed;
    var ny: fx = $self_y + self_fx(MV_SIN) * speed;
    if nx < -140fx { nx = -140fx; }
    if nx > 140fx { nx = 140fx; }
    if ny < 80fx { ny = 80fx; }
    if ny > 176fx { ny = 176fx; }
    move_vel_xy(0, nx - $self_x, ny - $self_y, EASE_LINEAR);
}

sub begin_move_dir(a: angle) {
    set_self_fx(MV_COS, cos(a));
    set_self_fx(MV_SIN, sin(a));
    set_self_int(0, 0);
    arm_next_step();
}

sub move_rand() {
    // 源 412 的有符号方向抽样，保留未 wrap 的整数 BAM。
    var r: int = rand(65536) - 32768;
    var a: int = r / 3;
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
    }
    if $self_y < 104fx {
        if a < 0 { a = 0 - a; }
    } else if $self_y > 152fx {
        if a > 0 { a = 0 - a; }
    }
    // 原生 ±pi/2 护栏，epsilon 0.05 rad（约 522 BAM）。
    if a > -16906 && a < -15862 {
        if a < -16384 { a = -16906; } else { a = -15862; }
    } else if a > 15862 && a < 16906 {
        if a < 16384 { a = 15862; } else { a = 16906; }
    }
    begin_move_dir(a as angle);
}

sub move_wait(frames: int) {
    for i in 0..frames {
        wait(1);
        arm_next_step();
    }
}

async sub pattern() {
    wait(OPENING_BUFFER);
    // 源入口 etClear(640)（$TIMEOUT!=0 分支；TIMEOUT==0 的 etCancel 只差消弹道具）。
    clear_bullets_at($self_x, $self_y, 640fx, 0);
    // 源入场 moveVel/moveVelTime/movePosTime 清零上一段运动。
    move_vel(0, 0deg, 0fx, EASE_LINEAR);
    // 提前一帧，让异步发射任务的首次开火落在源调用帧上（新协程次帧首跑）。
    wait(SOURCE_PRELUDE - 1);

    var rank: int = global(GVAR_RANK);
    var ways: int = 3;
    if rank >= RANK_LUNATIC { ways = 6; }
    var ramp: fx = 2fx;                 // VELTIME r：E2.0 N2.1 H3.5 L2.5
    if rank == RANK_NORMAL { ramp = 2.1fx; }
    if rank == RANK_HARD { ramp = 3.5fx; }
    if rank == RANK_LUNATIC { ramp = 2.5fx; }
    var outer: int = 400;               // 源 wait 栈：E400 N400 H200 L400
    if rank == RANK_HARD { outer = 200; }

    loop {
        var j1: int = ((rand(65536) - 32768) * JITTER_BAM) / 32768;
        spawn emitter_a((BASE_A + j1) as angle, ways, ramp, rank);
        wait(outer + 1);
        // 同步 Boss3_at：随机量在调用帧抽取，槽1 色8、反向。
        var j2: int = ((rand(65536) - 32768) * JITTER_BAM) / 32768;
        run_emitter(1, 8, ways, (BASE_B + j2) as angle, ramp, rank, -1);
        move_rand();
        move_wait(60);
        wait(59);                       // 源 wait(120)：余下 59 帧，第 120 帧起下一轮异步
    }
}

async sub boss_main() {
    // 120 帧练习缓冲 + 源 setInvuln(120) + 启动偏移；缓冲期内本体不能被削血。
    set_invuln(OPENING_BUFFER + SOURCE_INVULN + 2);
    // 外围 Boss() 的 setHurtbox(40,40)/setHitbox(48,48)，正方形取内切圆半边长。
    set_hitbox(24fx);
    set_hurtbox(20fx);
    // 普通可削 13400 = 源显示 17400 − 下一线 4000；阈值 0，超时 2220 = 缓冲 + 2100。
    phase_begin(0, pattern, TIME_LIMIT, 0);
    wait_spell();
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0fx, 128fx, 13400, 0, 0, 0, boss_main);
    loop { wait(600); }
}
