// TH17 v1.00b Stage 2 · 道中奖励编队（提前击破中 Boss 后的完整编队）
// 源 st02.ecl.txt:1146-1172 MainSub06；c1/c2 1202-1230；GirlA01 58-72；GirlA01_at 74-104；
// GirlRedA01 750-756 / GirlBlueA01 425-431（二者仅 ANM 基号不同，行为相同）。
// 卡帧 = 源 t + 120（控制敌 1f + pattern 首跑 1f + OPENING_BUFFER 120），首个真实敌在卡帧 122。
const TIME_LIMIT: int = 1220;       // 120 开场缓冲 + 1100 独立练习预算
const OPENING_BUFFER: int = 120;
const TH17_RICE: int = 480;         // etSprite(0, 8, 6)：源 type 8 米弹，色 6

// st02.ecl.txt:74-104 GirlA01_at。配置一次发射器后按轮次 etOn；本段无 NHL 门，全部难度同步执行。
sub girl_a01_attack() {
    var rank: int = global(GVAR_RANK);
    // etSpeed 首值：!E 1.5f !N 1.5f !H 2.6f !LO 4.0f
    var speed: fx = 1.5fx;
    if rank == RANK_HARD { speed = 2.6fx; }
    if rank == RANK_LUNATIC { speed = 4.0fx; }
    // diffI($A, 1, 1, 3, 100)
    var rounds: int = 1;
    if rank == RANK_HARD { rounds = 3; }
    if rank == RANK_LUNATIC { rounds = 100; }

    wait(60 + rand(60));            // wait(60 + ($RAND % 60))
    sh_reset(0);                    // etNew(0)
    sh_sprite(0, TH17_RICE, 6);     // etSprite(0, 8, 6)
    sh_aim(0, 1);                   // etAim(0, 0)：自机狙扇
    sh_ring(0, 0);
    sh_count(0, 1, 1);              // etCount(0, 1, 1)
    sh_angle(0, 0deg, 3deg);        // etAngle(0, 0.0, 0.05235988)
    sh_speed(0, speed, 0fx);        // etSpeed(0, [-1.0], 1.0)：单层只用首速
    // etEx(0,0,2,1,...) = ANIM a=1：出生反退 4*初速（沿弹角）
    sh_dist(0, 0fx - 4fx * speed);

    for i in 0..rounds {
        // unless (($DIFF >= 1) || (($RAND % 3) == 0))：仅 E 走 1/3 概率门
        var fire_now: int = 1;
        if rank < RANK_NORMAL {
            fire_now = 0;
            if rand(3) == 0 { fire_now = 1; }
        }
        if fire_now == 1 { sh_fire(0); }
        wait(30);
    }
}

// st02.ecl.txt:58-72 GirlA01。镜像只作用于该实体自身运动：
// moveVel(0, 1) 与 moveVelTime(120,1,45°,2.5) 在 MF 实体上分别取 180°、135°。
async sub girl_a01(mirror: int) {
    set_hurtbox(12fx);              // setHurtbox(24,24) 正方形半边长
    set_hitbox(8fx);                // setHitbox(16,16)
    var a0: angle = 0deg;
    if mirror == 1 { a0 = 180deg; }
    move_vel(0, a0, 1fx, EASE_LINEAR);          // moveVel(0.0, 1.0)
    wait(30);
    var a1: angle = 45deg;
    if mirror == 1 { a1 = 135deg; }
    move_vel(120, a1, 2.5fx, EASE_QUAD_IN);     // moveVelTime(120, 1, 0.7853982, 2.5)
    girl_a01_attack();              // @GirlA01_at() 同步
    loop { wait(1000); }            // GirlA01_216/GirlA01_236 空转；真实退场由出界回收截断
}

// 一组 Red/Blue 交替编队：每只独立采样 y = 48 + RANDF2*64，间隔 gap 帧。
sub girl_group(x: fx, mirror: int, n: int, gap: int) {
    for i in 0..n {
        var yr: fx = 48fx + ((rand(65536) - 32768) as fx) / 512fx;
        _ = spawn_enemy(x, yr, 200, 0, 1000, 0, girl_a01(mirror));
        wait(gap);
        var yb: fx = 48fx + ((rand(65536) - 32768) as fx) / 512fx;
        _ = spawn_enemy(x, yb, 200, 0, 1000, 0, girl_a01(mirror));
        wait(gap);
    }
}

// MainSub06c1 以 async 启动；spawn 的任务首跑比同步 c2 晚一帧。
async sub girl_group_async(x: fx, mirror: int, n: int, gap: int) {
    girl_group(x, mirror, n, gap);
}

// st02.ecl.txt:1146-1172 MainSub06。
// 左 6 对 F(-224) 180 帧 + 停 30；右 6 对 MF(224) 180 帧 + 停 30；
// t420 起 c1(右,MF) async 与 c2(左,F) 同步各 5 对、间隔 20。
async sub wave() {
    wait(OPENING_BUFFER);
    girl_group(-224fx, 0, 6, 15);
    wait(30);
    girl_group(224fx, 1, 6, 15);
    wait(30);
    spawn girl_group_async(224fx, 1, 5, 20);    // @MainSub06c1() async
    girl_group(-224fx, 0, 5, 20);               // @MainSub06c2()
}

async sub control() {
    set_invuln(65535);
    set_enemy_flag(ENEMY_NO_BODY, 1);
    phase_begin(0, wave, TIME_LIMIT, 0);
    wait_spell();
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0fx, 0fx, 1000, 0, 0, 0, control);
    loop { wait(600); }
}
