// TH17 v1.00b Stage 3 关底 Boss1（非符）
// 源：st03bs.ecl.txt:56-185（Boss1 / Boss1_at / Boss1_at2）；入口状态见 st03bs.ecl.txt:8-54。
// 独立非符段：源 18700 生命、下一血线 2700，可削 16000。
// 源 Boss() 的 setInvuln(120)/入场等待/对话已由练习缓冲替代；独立卡不再叠加。

const TIME_LIMIT: int = 1920;
const OPENING_BUFFER: int = 120;
const SOURCE_PRELUDE: int = 80;
const GROUP_PERIOD: int = 250;

const FAN_SHAPE: int = TH17_RICE;   // 源 etSprite(0, 8, $B)
const AT2_SHAPE: int = TH17_BALL2;  // 源 etSprite(1, 5, 15)

const MV_COS: int = 0;
const MV_SIN: int = 1;

// 源 Boss1_at EX 链：ANIM(a=1) → SPEEDUP(省略) → WAIT(D) → VELTIME(120, 当时自身角)。
// ANIM 的反退 4 帧由出生点沿角后退 4×初速 实现。
xformdef RED_BULLET(wait_frames: int, target_speed: fx) {
    wait(wait_frames);
    step_speed(target_speed, 120);
}

// 源 Boss1_at2 EX 链：ANIM(a=1) → VELTIME(70, 当时自身角)。
xformdef AT2_BULLET(target_speed: fx) {
    step_speed(target_speed, 70);
}

// 源 Boss1_at 的 etNew/setter 段；两方向共用敌人本体槽 0（后启动者覆盖外观）。
sub fan_setup(color: int, n: int, step: angle) {
    sh_reset(0);
    sh_sprite(0, FAN_SHAPE, color);
    sh_ring(0, 0);
    sh_aim(0, 0);
    sh_count(0, n, 1);
    sh_angle(0, 0deg, step);
    sh_speed(0, 0.5fx, 0fx);
    sh_dist(0, -2fx);
}

// 每轮 etExSet(index=2, WAIT=$E) + etAngle(%C, step) + etOn。
sub fan_volley(c: int, step: angle, e: int, target: fx) {
    sh_angle(0, c as angle, step);
    sh_xform(0, RED_BULLET(e, target));
    sh_fire(0);
}

sub ring_setup(n: int, color: int, target: fx) {
    sh_reset(1);
    sh_sprite(1, AT2_SHAPE, color);
    sh_ring(1, 1);
    sh_aim(1, 1);
    sh_count(1, n, 1);
    sh_angle(1, 0deg, 0deg);
    sh_speed(1, 3fx, 0fx);
    sh_dist(1, -12fx);
    sh_xform(1, AT2_BULLET(target));
}

// 源 moveRand(60, 4, 0.7)：限位宽 280 高 64，中心 (0,128)。
// 内区（方向抽样）为中心 ±宽高的 1/4：x∈[-70,70]，y∈[112,144]。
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

// 第 k 个源运动 tick：speed = 0.7×(1−k/60)，按固定方向、每帧限位夹取。
sub arm_move(k: int) {
    var speed: fx = 0fx;
    if k < 60 { speed = ((60 - k) as fx) / 60fx * 0.7fx; }
    var nx: fx = $self_x + self_fx(MV_COS) * speed;
    var ny: fx = $self_y + self_fx(MV_SIN) * speed;
    if nx < -140fx { nx = -140fx; }
    if nx > 140fx { nx = 140fx; }
    if ny < 96fx { ny = 96fx; }
    if ny > 160fx { ny = 160fx; }
    move_vel_xy(0, nx - $self_x, ny - $self_y, EASE_LINEAR);
}

// 源 Boss1：wait(80) 后按 250 帧大组循环。红方向异步、蓝方向在主线程同步跑 90 帧、
// 之后启动 at2 与 moveRand(60)，再 wait(100)。两方向共享本体发射器槽 0。
async sub boss_pattern() {
    set_invuln(OPENING_BUFFER);
    set_hurtbox(20fx);
    set_hitbox(24fx);
    wait(OPENING_BUFFER);
    wait(SOURCE_PRELUDE);

    var rank: int = global(GVAR_RANK);
    var fan_n: int = 3;
    if rank == 2 { fan_n = 5; }
    if rank >= 3 { fan_n = 7; }
    var fan_step: angle = 9deg;
    if rank == 0 { fan_step = 18deg; }
    var fan_target: fx = 3fx;
    if rank == 2 { fan_target = 3.4fx; }
    if rank >= 3 { fan_target = 4fx; }
    var at2_n: int = 14;
    if rank == 1 { at2_n = 30; }
    if rank >= 2 { at2_n = 40; }
    var at2_rounds: int = 4;
    if rank == 2 { at2_rounds = 5; }
    if rank >= 3 { at2_rounds = 7; }
    var at2_period: int = 40;
    if rank == 2 { at2_period = 30; }
    if rank >= 3 { at2_period = 25; }
    var at2_target: fx = 0.5fx;
    if rank >= 3 { at2_target = 1fx; }

    var t: int = SOURCE_PRELUDE;
    var g_start: int = SOURCE_PRELUDE;
    var at2_active: int = 0;
    var at2_next: int = 0;
    var at2_round: int = 0;
    var mv_active: int = 0;
    var mv_k: int = 0;

    loop {
        if t >= g_start + GROUP_PERIOD { g_start = g_start + GROUP_PERIOD; }
        var within: int = t - g_start;

        // 蓝方向：源主线程在组内 +60 帧同步调用 Boss1_at(2,2,...)，先于同帧红方向。
        if within >= 60 && within < 150 && (within - 60) % 3 == 0 {
            if within == 60 { fan_setup(2, fan_n, fan_step); }
            var jb: int = (within - 60) / 3;
            // 源 src:129 的 Easy 偶数轮门控由 Boss1_at 局部 $F 施加，两次调用各自从 0 起。
            if rank != 0 || jb % 2 == 0 {
                fan_volley(4096 + 1350 * jb, fan_step, 10 + 2 * jb, fan_target);
            }
        }

        // 红方向：组起点异步 Boss1_at(0,13,...)，两侧各自推进角度与 D。
        if within >= 0 && within < 90 && within % 3 == 0 {
            if within == 0 { fan_setup(13, fan_n, fan_step); }
            var jr: int = within / 3;
            if rank != 0 || jr % 2 == 0 {
                fan_volley(28672 - 1350 * jr, fan_step, 10 + 2 * jr, fan_target);
            }
        }

        // at2（槽 1）与 moveRand 在组内 +150 帧启动。
        if within == 150 {
            ring_setup(at2_n, 15, at2_target);
            at2_active = 1;
            at2_round = 0;
            at2_next = t;
            begin_move();
            mv_active = 1;
            mv_k = 0;
        }
        if at2_active == 1 && t == at2_next {
            sh_fire(1);
            at2_round = at2_round + 1;
            if at2_round >= at2_rounds { at2_active = 0; } else { at2_next = t + at2_period; }
        }

        // 引擎在 ECL 之后的相位积分，这里预先装好本帧的源运动 tick。
        if mv_active == 1 {
            mv_k = mv_k + 1;
            arm_move(mv_k);
            if mv_k >= 60 { mv_active = 0; }
        }

        wait(1);
        t = t + 1;
    }
}

async sub boss_main() {
    phase_begin(0, boss_pattern, TIME_LIMIT, 0);
    wait_spell();
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0fx, 128fx, 16000, 0, 0, 0, boss_main);
    loop { wait(600); }
}
