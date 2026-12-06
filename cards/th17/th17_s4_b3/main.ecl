// TH17 v1.00b Stage 4 关底 Boss2（非符）
// 源：st04bs.ecl.txt:195-267（Boss2 / Boss2_at）；入口状态见 st04bs.ecl.txt:8-54。
// 独立非符段：源 lifeSet(17400)、下一血线 2400，可削 15000；相位阈值 0。
// 练习缓冲 120 帧与源 Boss2 入口 setInvuln(120) 合并为一次 240 帧覆盖；时限 120+2100。
// 省略（已批准/表现）：BossItem 掉落、开场 etCancel/etClear（独立段无旧弹）、
// spellEnd/funcSet/laserCancel/playSound/anm*/stars/lifeMarker/setInterrupt/timerReset/killAll*/enmKillAll；
// EffChargePoint3 只省表现，其前后 wait(90)/wait(80) 保留为攻击前置节奏。
// 源 EX 链：ANIM(a=1，只保留出生反退 4*0.5) → SPEEDUP(并行，视觉) → WAIT(10) → VELTIME(120, 进入角)。

const TIME_LIMIT: int = 2220;
const OPENING_BUFFER: int = 120;      // 练习缓冲，期间受保护
const SOURCE_INVULN: int = 120;       // 源 Boss2 入口 setInvuln(120)
const PRELUDE_CHARGE: int = 90;       // 源 wait(90)（EffChargePoint3 表现省略）
const PRELUDE: int = 80;              // 源 wait(80)
const VOLLEYS: int = 180;             // 源 $G=180 的循环体次数
const Q: int = 1024;                  // 基角的 1/1024 BAM 定点
const Q_TURN: int = 65536 * 1024;
const E0_Q: int = 41475558;           // 3.883222 rad -> BAM*1024
const ED_Q: int = 1869;               // 0.000175 rad/轮的 BAM*1024 增量
const MV_COS: int = 0;                // moveRand 逻辑方向的敌人共享 fx 槽
const MV_SIN: int = 1;

// 源 Boss2_at 的每弹 EX：WAIT 10 帧后从初速 0.5 沿进入角 VELTIME 到目标速。
xformdef SHARD_VELTIME(target: fx) {
    wait(10);
    step_speed(target, 120);
}

// 源 Boss2_at 入口配置：etNew/etAim(3)/etSprite(10,$B)/etCount/etSpeed/etEx。
// 初始 etAngle(-pi/2) 在首次 etOn 前即被 %C 覆盖，不单独落地。
sub setup_shooter(slot: int, color: int, ways: int, target: fx) {
    sh_reset(slot);
    sh_sprite(slot, TH17_SHARD, color);
    sh_ring(slot, 1);
    sh_aim(slot, 0);
    sh_count(slot, ways, 1);
    sh_speed(slot, 0.5fx, 0fx);
    sh_dist(slot, -2fx);              // ANIM a=1: position -= 4 * 0.5
    sh_xform(slot, SHARD_VELTIME(target));
}

// 源 moveRand(60, 4, 0.7)：限位中心 (0,128) 宽 280 高 96，实际 x±140、y80..176；
// 方向抽样内区为中心的 1/4：x±70、y104..152。每次调用只抽一次固定方向。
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
        // 中央分支刻意不在此处 wrap，保留源码先加 pi 再做 fabs 的顺序。
    }
    if $self_y < 104fx {
        if a < 0 { a = 0 - a; }
    } else if $self_y > 152fx {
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

// 第 k 个源运动 tick：speed = 0.7*(1-k/60)，按固定方向、每帧限位夹取。
sub arm_move(k: int) {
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

// 源 Boss2：三组 Boss2_at 各占一个发射器槽（0/1/2；色 10/13/8；初始角 157.5/22.5/135 度各 ±5 度；
// 每轮 C += E*D，D=+1/-1/+1，E 从 3.883222 每轮 +0.000175）。首两组异步、第三组同步阻塞主线程；
// 每轮迭代末等待 E/N=1+(F%2)、H/L=1，Easy 仅偶数 F 实发。三组结束后 moveRand + wait(120)。
async sub boss_pattern() {
    // 练习缓冲与源入口保护一次性覆盖：两次相邻 set_invuln 在等待边界会漏 1 帧。
    set_invuln(OPENING_BUFFER + SOURCE_INVULN);
    wait(OPENING_BUFFER);
    wait(PRELUDE_CHARGE);
    wait(PRELUDE);

    var rank: int = global(GVAR_RANK);
    var ways: int = 3;                          // etCount: !E/!N/!H 3, !LO 6
    if rank >= RANK_LUNATIC { ways = 6; }
    var target: fx = 2fx;                       // etEx VELTIME r: 2.0/2.0/4.0/3.0
    if rank == RANK_HARD { target = 4fx; }
    if rank >= RANK_LUNATIC { target = 3fx; }
    var outer: int = 150;                       // 组间 wait: !E/!N 150, !H 80, !LO 180
    if rank == RANK_HARD { outer = 80; }
    if rank >= RANK_LUNATIC { outer = 180; }
    var dur: int = VOLLEYS;                     // H/L 每轮 1 帧
    if rank <= RANK_NORMAL { dur = 270; }       // E/N 每轮 1+(F%2)
    var t2: int = 2 * outer;
    var move_t: int = t2 + dur;                 // 同步第三组结束后 moveRand
    var period: int = move_t + 120;             // 源 moveRand 后 wait(120)

    var live0: int = 0; var k0: int = 0; var n0: int = 0; var c0: int = 0; var e0: int = 0;
    var live1: int = 0; var k1: int = 0; var n1: int = 0; var c1: int = 0; var e1: int = 0;
    var live2: int = 0; var k2: int = 0; var n2: int = 0; var c2: int = 0; var e2: int = 0;
    var mv_k: int = 0;
    var t: int = 0;

    loop {
        // 三个 Boss2_at 调用点，各自重新 etNew 并采一次初始基角（%RANDF2*5 度）。
        if t == 0 {
            live0 = 1; k0 = 0; n0 = 0; e0 = E0_Q;
            c0 = (28672 + ((rand(65536) - 32768) * 910) / 32768) * Q;
            setup_shooter(0, 10, ways, target);
        }
        if t == outer {
            live1 = 1; k1 = 0; n1 = outer; e1 = E0_Q;
            c1 = (4096 + ((rand(65536) - 32768) * 910) / 32768) * Q;
            setup_shooter(1, 13, ways, target);
        }
        if t == t2 {
            live2 = 1; k2 = 0; n2 = t2; e2 = E0_Q;
            c2 = (24576 + ((rand(65536) - 32768) * 910) / 32768) * Q;
            setup_shooter(2, 8, ways, target);
        }

        // 槽 0：Boss2_at(0, 10, 2.7488935 + U*0.08726646, +1)
        if live0 == 1 && t == n0 {
            if rank != RANK_EASY || k0 % 2 == 0 {
                sh_angle(0, (c0 / Q) as angle, 10deg);
                sh_fire(0);
            }
            c0 = c0 + e0;
            if c0 >= Q_TURN { c0 = c0 - Q_TURN; }
            e0 = e0 + ED_Q;
            k0 = k0 + 1;
            if k0 >= VOLLEYS {
                live0 = 0;
            } else {
                var w0: int = 1;
                if rank <= RANK_NORMAL && k0 % 2 == 0 { w0 = 2; }
                n0 = n0 + w0;
            }
        }

        // 槽 1：Boss2_at(1, 13, 0.3926991 + U*0.08726646, -1)
        if live1 == 1 && t == n1 {
            if rank != RANK_EASY || k1 % 2 == 0 {
                sh_angle(1, (c1 / Q) as angle, 10deg);
                sh_fire(1);
            }
            c1 = c1 - e1;
            if c1 < 0 { c1 = c1 + Q_TURN; }
            e1 = e1 + ED_Q;
            k1 = k1 + 1;
            if k1 >= VOLLEYS {
                live1 = 0;
            } else {
                var w1: int = 1;
                if rank <= RANK_NORMAL && k1 % 2 == 0 { w1 = 2; }
                n1 = n1 + w1;
            }
        }

        // 槽 2：Boss2_at(2, 8, 2.3561945 + U*0.08726646, +1)，源为同步调用
        if live2 == 1 && t == n2 {
            if rank != RANK_EASY || k2 % 2 == 0 {
                sh_angle(2, (c2 / Q) as angle, 10deg);
                sh_fire(2);
            }
            c2 = c2 + e2;
            if c2 >= Q_TURN { c2 = c2 - Q_TURN; }
            e2 = e2 + ED_Q;
            k2 = k2 + 1;
            if k2 >= VOLLEYS {
                live2 = 0;
            } else {
                var w2: int = 1;
                if rank <= RANK_NORMAL && k2 % 2 == 0 { w2 = 2; }
                n2 = n2 + w2;
            }
        }

        // 源主干在同步第三组返回后进入 moveRand(60,4,0.7)，随后 wait(120)。
        if t == move_t {
            begin_move();
            mv_k = 1;
            arm_move(1);
        } else if t > move_t && t < move_t + 60 {
            mv_k = mv_k + 1;
            arm_move(mv_k);
        }

        wait(1);
        t = t + 1;
        if t >= period { t = 0; }
    }
}

async sub boss_entry() {
    set_hurtbox(20fx);   // 源 setHurtbox(40,40) -> 半边长
    set_hitbox(24fx);    // 源 setHitbox(48,48)  -> 半边长
    phase_begin(0, boss_pattern, TIME_LIMIT, 0);
    wait_spell();
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0fx, 128fx, 15000, 0, 0, 0, boss_entry);
    loop { wait(600); }
}
