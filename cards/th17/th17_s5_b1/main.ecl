// TH17 v1.00b Stage 5 关底 Boss1（非符）
// 源：st05bs.ecl.txt:62-85 (Boss1), 87-158 (Boss1_at)；入口状态 st05bs.ecl.txt:8-60。
// 独立非符段：源 lifeSet(18500)、首中断阈值 2500，可削 16000；相位阈值 0。
// 源 Boss() 的 setInvuln(120)/入场等待/对话已由练习缓冲替代；独立卡不再叠加。
// 省略（已批准/表现）：anm*/playSound/fog/EffChargePoint3/dialog/setChapter/flag*/debug22、
// timerReset/setInterrupt/lifeMarker/stars、$I0/$I1；EX ANIM 只保留出生反退 4 帧（并入 sh_dist）。

const TIME_LIMIT: int = 2520;      // 120 练习缓冲 + 2400 源中断窗口
const OPENING_BUFFER: int = 120;
const SOURCE_PRELUDE: int = 80;    // Boss1 wait(80) 后首发
const TH17_ARROW: int = 848;       // 源 etSprite(_, 31, color)：TH17 type31 箭弹，半径 4
const MV_COS: int = 0;             // moveRand 逻辑方向的敌人共享 fx 槽
const MV_SIN: int = 1;

// 源 Boss1_at EX 链：ANIM(a=1) → WAIT(35) → ACCEL(60, r=本轮采样, s=-999999 即进入时自身角)。
// ANIM 反退 4 帧并入出生点（sh_dist = 160 - 4*初速）；WAIT(35) 期间保持初速直飞；
// 之后沿进入角作固定向量减速 60 帧再清零（范围与 -60r>=G 保护在采样处已限定不反向）。
xformdef ARROW_ACCEL(accel: fx) {
    wait(35);
    @60 set_gravity(at_effect(accel * cos($self_angle)), at_effect(accel * sin($self_angle)));
    set_gravity(0fx, 0fx);
}

// 源每发：先在当前敌位置沿本轮基角偏移 -160（etOffsetRad），再沿每颗实际路角偏移 etDist 160，
// 其中 ANIM 再沿路角后退 4*初速（两种偏移不抵消）。目标：sh_offset_rad(基角,-160) + sh_dist(160-4g)。
sub fire_wave(slot: int, base: angle, g: fx, accel: fx, has_accel: int) {
    sh_angle(slot, base, 10deg); // 源 etAngle delta = 0.17453292 rad = 10°（路间角间隔）
    sh_offset_rad(slot, base, -160fx);
    sh_dist(slot, 160fx - 4fx * g);
    sh_speed(slot, g, 0fx);
    if has_accel == 1 {
        sh_xform(slot, ARROW_ACCEL(accel));
    } else {
        sh_xform(slot, none);
    }
    sh_fire(slot);
}

// 源 moveRand(200,0,0.3)：限位宽 280 高 64、中心 (0,128)；方向抽样内区为中心 ±1/4：x±70、y112..144。
// 每次调用在当时 FINAL 位置与玩家 x 上取一次固定方向（中央分支未 wrap 后再做 y 的 abs 处理）。
sub begin_move() {
    var r: int = rand(65536) - 32768;
    var a: int = r / 4;
    if $self_x < -70fx {
        a = r / 3;
    } else if $self_x > 70fx {
        a = r / 3 + 32768;
        if a > 32768 { a = a - 65536; }
    } else {
        var choose: int = rand(65536) % 3;
        if $player_x > $self_x {
            if choose == 0 { a = a + 32768; }
        } else {
            if choose != 0 { a = a + 32768; }
        }
        // 中央分支刻意不在此处 wrap，保留源码先加 π 再做 fabs 的顺序。
    }
    if $self_y < 112fx {
        if a < 0 { a = 0 - a; }
    } else if $self_y > 144fx {
        if a > 0 { a = 0 - a; }
    }
    if a > -16906 && a < -15862 {
        if a < -16384 { a = -16906; } else { a = -15862; }
    } else if a > 15862 && a < 16906 {
        if a < 16384 { a = 15862; } else { a = 16906; }
    }
    set_self_fx(MV_COS, cos(a as angle));
    set_self_fx(MV_SIN, sin(a as angle));
}

// 第 k 个源运动 tick：speed = 0.3*(1-k/200)（k>=200 停在 0），按固定方向、每帧限位夹取。
sub arm_move(k: int) {
    var speed: fx = 0fx;
    if k < 200 { speed = ((200 - k) as fx) / 200fx * 0.3fx; }
    var nx: fx = $self_x + self_fx(MV_COS) * speed;
    var ny: fx = $self_y + self_fx(MV_SIN) * speed;
    if nx < -140fx { nx = -140fx; }
    if nx > 140fx { nx = 140fx; }
    if ny < 96fx { ny = 96fx; }
    if ny > 160fx { ny = 160fx; }
    move_vel_xy(0, nx - $self_x, ny - $self_y, EASE_LINEAR);
}

// 源 Boss1：wait(80) 后按大组循环（组周期 210/140 射 + 60 + 60）；红槽 0（color3, 基角 A-π/2, D=+1）异步、
// 蓝槽 1（color1, 基角 A+π/2, D=-1）同步，两侧独立槽、独立轮次，同帧发射。每大组起点与同步结束后 60 帧各设一次 moveRand。
async sub boss_pattern() {
    wait(OPENING_BUFFER);
    wait(SOURCE_PRELUDE);

    var rank: int = global(GVAR_RANK);
    var ways: int = 1;
    var fire_int: int = 3;
    var duration: int = 210;
    if rank == RANK_NORMAL { ways = 3; }
    else if rank == RANK_HARD { ways = 4; }
    else if rank == RANK_LUNATIC { ways = 4; fire_int = 2; duration = 140; }
    var group_period: int = duration + 120;

    // 两侧各自独立发射器槽，外观/环向/层数固定。
    sh_reset(0);
    sh_sprite(0, TH17_ARROW, 3);
    sh_ring(0, 0);
    sh_aim(0, 0);
    sh_count(0, ways, 1);
    sh_reset(1);
    sh_sprite(1, TH17_ARROW, 1);
    sh_ring(1, 0);
    sh_aim(1, 0);
    sh_count(1, ways, 1);

    var fl: angle = 0deg;   // 红槽当前基角
    var fr: angle = 0deg;   // 蓝槽当前基角
    var k: int = 200;       // 移动步计数（初值 >=200 → 初始零速，首发前站定）
    var t: int = 0;
    var g_start: int = 0;

    loop {
        if t - g_start >= group_period { g_start = g_start + group_period; }
        var within: int = t - g_start;

        // 每大组起点重新取实际玩家角，两侧各偏 ±π/2。
        if within == 0 {
            var aim: angle = aim_player();
            fl = aim - 90deg;
            fr = aim + 90deg;
        }

        // 两个 moveRand 点（组起点、同步结束后 +60）重采样方向并重启 200 帧斜坡。
        if within == 0 || within == group_period - 60 {
            begin_move();
            k = 0;
        }
        k = k + 1;
        arm_move(k);

        // 每 fire_int 帧发射一次；第 j 发交替：偶=第一波(带 ACCEL)、奇=第二波(WAIT(0) 替换，无加速)。
        if within < duration && within % fire_int == 0 {
            var j: int = within / fire_int;
            var r: int = j / 2;
            var dd: int = r - 20;
            if dd < 0 { dd = 0; }
            var g: fx = 2fx - 0.05fx * dd; // 初速 2；第 22 轮起每轮 -0.05，第 35 轮 1.30
            if j % 2 == 0 {
                // 每轮独立采样一次 r，复制给本侧本波所有弹；-60r>=g 时改为 g/-61 不反向。
                // 源 %I=(%RANDF*-0.01)-0.013，%RANDF∈[0,1)：randf=(u-32768)/65536+0.5。
                var u1: int = rand(65536) - 32768;
                var r1: fx = (u1 as fx) / 65536 + 0.5fx;
                var il: fx = 0fx - 0.013fx - r1 * 0.01fx;
                if il * (0fx - 60fx) >= g { il = (0fx - g) / 61fx; }
                var u2: int = rand(65536) - 32768;
                var r2: fx = (u2 as fx) / 65536 + 0.5fx;
                var ir: fx = 0fx - 0.013fx - r2 * 0.01fx;
                if ir * (0fx - 60fx) >= g { ir = (0fx - g) / 61fx; }
                fire_wave(0, fl, g, il, 1);
                fire_wave(1, fr, g, ir, 1);
            } else {
                fire_wave(0, fl, g, 0fx, 0);
                fire_wave(1, fr, g, 0fx, 0);
            }
            fl = fl + 780bam; // (π/42) 每发推进；红 +, 蓝 -
            fr = fr - 780bam;
        }

        wait(1);
        t = t + 1;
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
