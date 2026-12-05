// TH17 v1.00b Stage 3 道中第 9 波（中 Boss 槽门编队）。
// 源：st03.ecl.txt:1208–1225 (MainSub08)，507–529 (GirlC01)，531–588 (GirlC01_at)。
// 8 只真实 GirlC01；原生 F/MF 创建的 Boss 槽检查按已批准口径视为无 Boss，完整编队照常。

const TIME_LIMIT: int = 2420;      // 120 帧开场缓冲 + 2300 帧独立练习预算
const OPENING_BUFFER: int = 120;
const SPAWN_WAIT: int = 300;       // MainSub08 源内等待，不能并入或替代开场缓冲

const TH17_BIG_BALL: int = 640;    // 源 etSprite(0, 18, 3)：type 18 大玉，基础半径 8.5
const BULLET_COLOR: int = 3;       // 源色号

const GIRL_HP: int = 2800;
const GIRL_HP_LATE: int = 2000;

// etEx index 1：type 2097152 VELTIME，a=120，r=分档目标速，s=-999999 保持弹角。
// 初速 1.5 线性升至目标；标量速独立缓动，角度不动。
xformdef BULLET_RAMP(target: fx) {
    step_speed(target, 120 + 65536 * EASE_LINEAR);
}

// GirlC01_at：wait(60) 后按分档整波发扇形，共 10/10/14/20 波，间隔 40/40/30/20。
// 源 etCount(N,1) + etAim mode 0 + etAngle(0, delta)，M=1 只用首速 1.5。
async sub girl_attack() {
    wait(60);
    var rank: int = global(GVAR_RANK);
    var ways: int = 3;             // E
    var delta: angle = 40deg;
    var target: fx = 3.5fx;
    var volleys: int = 10;
    var interval: int = 40;
    if rank == RANK_NORMAL { ways = 7; delta = 15deg; }
    if rank == RANK_HARD {
        ways = 9; delta = 12deg; target = 4fx; volleys = 14; interval = 30;
    }
    if rank == RANK_LUNATIC {
        ways = 11; delta = 10deg; target = 4.5fx; volleys = 20; interval = 20;
    }
    // 源 GOTO 用 $B 后减：循环体（etOn + wait）执行 $B 次。
    for v in 0..volleys {
        sh_reset(0);
        sh_sprite(0, TH17_BIG_BALL, BULLET_COLOR);
        sh_ring(0, 0);             // fan：以 angle0 为中轴对称展开
        sh_aim(0, 1);              // etAim mode 0：开火时取一次自机角
        sh_count(0, ways, 1);
        sh_angle(0, 0deg, delta);
        sh_speed(0, 1.5fx, 0fx);
        sh_dist(0, -6fx);          // etEx ANIM(a=1)：position -= 4 * velocity (4×1.5)
        sh_xform(0, BULLET_RAMP(target));
        sh_fire(0);
        wait(interval);
    }
}

// GirlC01：源无 setInvuln，创建并设框后普通 HP 可伤；框按内切圆取半边长。
async sub girl_main() {
    set_hurtbox(16fx);             // setHurtbox(32, 32)
    set_hitbox(12fx);              // setHitbox(24, 24)
    move_vel(0, 90deg, 2fx, EASE_LINEAR);      // moveVel(pi/2, 2.0)
    move_vel(80, 90deg, 0fx, EASE_QUAD_IN);    // moveVelTime(80, 1, pi/2, 0)：非阻塞
    spawn girl_attack();
    wait(130);
    move_vel(80, 90deg, 0.2fx, EASE_QUAD_IN);  // t130 加到 0.2
    wait(300);
    move_vel(80, 90deg, 1.4fx, EASE_QUAD_IN);  // t430 加到 1.4
    loop { wait(1000); }                       // 源依次 1000 帧空转，随后自然移出
}

sub spawn_girl(x: fx, hp: int) {
    _ = spawn_enemy(x, -48fx, hp, 0, 1000, 0, girl_main);
}

async sub pattern() {
    wait(OPENING_BUFFER);
    wait(SPAWN_WAIT);
    spawn_girl(32fx, GIRL_HP);     // 源 t300 双敌，+32 先建
    spawn_girl(-32fx, GIRL_HP);
    wait(200);
    spawn_girl(128fx, GIRL_HP);
    wait(200);
    spawn_girl(-128fx, GIRL_HP);
    wait(200);
    spawn_girl(-64fx, GIRL_HP);
    wait(200);
    spawn_girl(64fx, GIRL_HP);
    wait(200);
    spawn_girl(-32fx, GIRL_HP_LATE);  // t1300 末两敌，HP 2000
    spawn_girl(32fx, GIRL_HP_LATE);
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
