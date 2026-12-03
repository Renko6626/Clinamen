// TH17 v1.00b Stage 1 道中第 1 波。
// 源：st01.ecl.txt:962-994 (MainSub00 左 / MainSub00b 右)，
//     58-74 (GirlA01 运动), 76-133 (GirlA01_at 分档发弹)。

const TH18_BALL: int = 416;   // source etSprite type 4
const TIME_LIMIT: int = 1520;
const OPENING_BUFFER: int = 120;

// source etAngle delta = 0.5235988 rad
const FAN_DELTA_BAM: int = 5461;

// GirlA01_at 的发弹：mode 0 自机狙扇，N=etCount 首参，M=1 层。
// 源 etSprite(4,6) → TH18_BALL/color 6；etEx(...,2,1,...) 的 ANIM(a=1)
// 按已批准简化保留出生反退 position -= 4*velocity。
sub girl_volley(n_routes: int, speed: fx) {
    var aim: int = aim_player() as int;   // 整波只求一次自机角，基点为出弹口
    for i in 0..n_routes {
        var off: int = ((i + 1) / 2) * FAN_DELTA_BAM;
        if i % 2 != 0 { off = -off; }     // 路序：中、-δ、+δ
        var a: angle = (aim + off) as angle;
        var bx: fx = $self_x - 4fx * (speed * cos(a));
        var by: fx = $self_y - 4fx * (speed * sin(a));
        _ = fire(TH18_BALL, 6, bx, by, speed, a, none, none);
    }
}

// GirlA01：受击框、体碰框、运动、然后 GirlA01_at。
async sub girl(mirror: int, anm: int) {
    set_hurtbox(12fx);          // setHurtbox(24,24) 内切圆半边长
    set_hitbox(8fx);            // setHitbox(16,16)
    set_anm_state(anm);         // anmSetMain(0, n)
    move_vel(0, 90deg, 1fx, EASE_LINEAR);           // moveVel(pi/2, 1.0)
    wait(30);
    var turn: angle = 45deg;                        // moveVelTime(120, mode1, pi/4, 1.5)
    if mirror != 0 { turn = 135deg; }               // enmCreateM 镜像运动
    move_vel(120, turn, 1.5fx, EASE_QUAD_IN);       // mode1 = 二次入

    // 源 GirlA01 的 @GirlA01_at() 位于 !NHL 门内：Easy 不调用，完全不发弹。
    var rank: int = global(GVAR_RANK);
    if rank != RANK_EASY {
        var w0: int = 160;                          // N
        if rank == RANK_HARD { w0 = 40; }
        if rank >= RANK_LUNATIC { w0 = 1; }
        wait(w0 + rand(60));

        var n_routes: int = 1;
        var speed: fx = 1.5fx;
        var interval: int = 30;
        var volleys: int = 1;
        if rank >= RANK_HARD { speed = 3fx; }
        if rank >= RANK_LUNATIC {
            n_routes = 3;
            speed = 4fx;
            interval = 60;
            volleys = 3;
        }
        for v in 0..volleys {
            if rank >= RANK_HARD || rand(3) == 0 {  // 仅 Normal 有 1/3 概率
                girl_volley(n_routes, speed);
            }
            wait(interval);
        }
    }

    // GirlA01_216/_236：源保持存活并持续漂移
    loop { wait(1000); }
}

sub spawn_girl(x: fx, mirror: int, anm: int) {
    _ = spawn_enemy(x, -32fx, 120, 0, 1000, 0, girl(mirror, anm));
}

// MainSub00 左：7 只红每 30 帧，随后 GirlB01。
async sub left_wave() {
    for i in 0..7 { spawn_girl(-120fx, 0, 5); wait(30); }
    spawn_girl(-120fx, 0, 20);
}

// MainSub00b 右：200 帧后 8 对（红@+120，蓝@+56）每 30 帧，随后 GirlB01。
async sub right_wave() {
    wait(200);
    for i in 0..8 {
        spawn_girl(120fx, 1, 5);
        spawn_girl(56fx, 1, 0);
        wait(30);
    }
    spawn_girl(120fx, 1, 32);
}

async sub pattern() {
    wait(OPENING_BUFFER);
    spawn left_wave();
    spawn right_wave();
}

async sub control() {
    set_invuln(65535);
    set_enemy_flag(ENEMY_NO_BODY, 1);
    phase_begin(0, pattern, TIME_LIMIT, 0);
    wait_spell();
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0fx, 0fx, 1000, 0, 0, 0, control);
    loop { wait(600); }
}
