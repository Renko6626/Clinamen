// TH17 v1.00b Stage 1 · 第7波（提前击破中Boss的奖励编队）
// 源: st01.ecl.txt:1134-1158 MainSub06；GirlB03/GirlBlueA02 及各自攻击见 source.txt。

const TIME_LIMIT: int = 2210;
const OPENING_BUFFER: int = 120;

// 源 etSprite(0, 4, 6)：type 4 -> BALL，色号 6（TH17 README 弹型表）
const TH18_BALL: int = 416;
const BULLET_COLOR: int = 6;

// GirlA01_at（st01.ecl.txt:76-133），仅由 GirlB03 在 N/H/L 调用：!NHL @GirlA01_at()
sub girl_a01_attack() {
    var rank: int = global(GVAR_RANK);
    // 首发延迟 !E 160+R !N 160+R !H 40+R !LO 1+R；$RAND%60
    var delay: int = 160 + rand(60);
    if rank == RANK_HARD { delay = 40 + rand(60); }
    if rank == RANK_LUNATIC { delay = 1 + rand(60); }
    wait(delay);
    // 弹速 !E 1.5 !N 1.5 !H 3.0 !LO 4.0
    var speed: fx = 1.5fx;
    if rank == RANK_HARD { speed = 3.0fx; }
    if rank == RANK_LUNATIC { speed = 4.0fx; }
    // diffI($A, 1, 1, 1, 3)：H 以下 1 轮，L 3 轮
    var waves: int = 1;
    if rank == RANK_LUNATIC { waves = 3; }
    // 轮间等待 30（L 60）
    var post: int = 30;
    if rank == RANK_LUNATIC { post = 60; }
    sh_reset(0);
    sh_sprite(0, TH18_BALL, BULLET_COLOR);
    sh_aim(0, 1);                       // etAim(0, 0) 自机狙扇形
    sh_ring(0, 0);
    // etCount(0, N, 1)：N = 1，L 为 3
    var ways: int = 1;
    if rank == RANK_LUNATIC { ways = 3; }
    sh_count(0, ways, 1);
    sh_angle(0, 0deg, 30deg);           // etAngle(0, 0.0, 0.5235988)
    sh_speed(0, speed, 0fx);            // 单层只用首速
    // etEx(0,0,2,1,...) = ANIM a=1：出生反退 4 帧位移（-4*speed）
    sh_dist(0, 0fx - 4fx * speed);
    for i in 0..waves {
        // unless (($DIFF >= 2) || (($RAND % 3) == 0)) 跳过本发
        var fire_now: int = 1;
        if rank < RANK_HARD {
            fire_now = 0;
            if rand(3) == 0 { fire_now = 1; }
        }
        if fire_now == 1 { sh_fire(0); }
        wait(post);
    }
}

// GirlA02_at（st01.ecl.txt:180-226），仅由 GirlBlueA02 在 N/H/L 异步调用
async sub girl_a02_attack() {
    var rank: int = global(GVAR_RANK);
    // 首发延迟 !E/N/H ($RAND%180)+3，!LO ($RAND%60)+3
    var delay: int = rand(180) + 3;
    if rank == RANK_LUNATIC { delay = rand(60) + 3; }
    wait(delay);
    // 弹速 !E 1.5 !N 1.5 !H 2.0 !LO 3.0
    var speed: fx = 1.5fx;
    if rank == RANK_HARD { speed = 2.0fx; }
    if rank == RANK_LUNATIC { speed = 3.0fx; }
    // diffI($A, 1, 1, 4, 10)
    var waves: int = 1;
    if rank == RANK_HARD { waves = 4; }
    if rank == RANK_LUNATIC { waves = 10; }
    // 轮间等待 !E/N 30 !H 20 !LO 15
    var post: int = 30;
    if rank == RANK_HARD { post = 20; }
    if rank == RANK_LUNATIC { post = 15; }
    sh_reset(0);
    sh_sprite(0, TH18_BALL, BULLET_COLOR);
    sh_aim(0, 1);                       // etAim(0, 0)
    sh_ring(0, 0);
    sh_count(0, 3, 1);                  // etCount(0, 3, 1)
    sh_angle(0, 0deg, 30deg);
    sh_speed(0, speed, 0fx);
    sh_dist(0, 0fx - 4fx * speed);      // etEx ANIM a=1 的出生反退
    for i in 0..waves {
        sh_fire(0);
        wait(post);
    }
}

// GirlA01（st01.ecl.txt:58-74）：GirlB03 使用，无死亡回调
async sub girl_b03(mirror: int) {
    set_hurtbox(12fx);                  // setHurtbox(24,24) 平方框半边长
    set_hitbox(8fx);                    // setHitbox(16,16)
    move_vel(0, 90deg, 1fx, EASE_LINEAR);
    wait(30);
    // moveVelTime(120, 1, 0.7853982, 1.5)：二次入，镜像时角度取 180-angle
    var a: angle = 45deg;
    if mirror == 1 { a = 135deg; }
    move_vel(120, a, 1.5fx, EASE_QUAD_IN);
    // !NHL @GirlA01_at()（同步等待）
    if global(GVAR_RANK) >= RANK_NORMAL { girl_a01_attack(); }
    loop { wait(1000); }
}

// GirlA02（st01.ecl.txt:156-178）：GirlBlueA02 使用
async sub girl_blue_a02(mirror: int) {
    set_hurtbox(12fx);
    set_hitbox(8fx);
    move_vel(0, 90deg, 1fx, EASE_LINEAR);
    wait(30);
    // !NHL @GirlA02_at() async
    if global(GVAR_RANK) >= RANK_NORMAL { spawn girl_a02_attack(); }
    // moveVelTime 的绝对角在镜像实体上取 180-angle
    var right: angle = 0deg;
    var down: angle = 90deg;
    var left: angle = 180deg;
    if mirror == 1 {
        right = 180deg;
        left = 0deg;
    }
    move_vel(100, right, 2fx, EASE_LINEAR);
    wait(120);
    move_vel(100, down, 2fx, EASE_LINEAR);
    wait(30);
    move_vel(100, left, 2fx, EASE_LINEAR);
    wait(60);
    // moveVelTime(60, 0, -999999, 3)：角度保留当前值
    move_vel(60, $self_angle, 3fx, EASE_LINEAR);
    loop { wait(1000); }
}

// MainSub06（st01.ecl.txt:1134-1158）：28 对，44 帧间隔；
// A==14 左、A==24 右换 GirlB03(300)，其余 GirlBlueA02(160)。
// F/MF 的 Boss 槽门在本独立卡中已离场，保留完整 28 轮排程。
async sub wave_director() {
    wait(OPENING_BUFFER);
    for i in 0..28 {
        if i == 14 {
            _ = spawn_enemy(-64fx, -16fx, 300, 0, 1000, 0, girl_b03(0));
        } else {
            _ = spawn_enemy(-64fx, -16fx, 160, 0, 1000, 0, girl_blue_a02(0));
        }
        if i == 24 {
            _ = spawn_enemy(64fx, -16fx, 300, 0, 1000, 0, girl_b03(1));
        } else {
            _ = spawn_enemy(64fx, -16fx, 160, 0, 1000, 0, girl_blue_a02(1));
        }
        wait(44);
    }
}

async sub control() {
    set_invuln(65535);
    set_enemy_flag(ENEMY_NO_BODY, 1);
    phase_begin(0, wave_director, TIME_LIMIT, 0);
    wait_spell();
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0fx, 0fx, 1000, 0, 0, 0, control);
    loop { wait(600); }
}
