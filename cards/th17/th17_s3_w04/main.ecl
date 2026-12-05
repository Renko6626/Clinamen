// TH17 v1.00b Stage 3 道中 MainSub03
// 入口 st03.ecl.txt:1012-1027；敌行为 GirlA01 58-72 / GirlA01_at 74-131；
// 动画包装 GirlBlueA01 447-453、GirlRedA01 754-760（两者仅 ANM 172/177，行为相同）。

const TIME_LIMIT: int = 1560;
const OPENING_BUFFER: int = 120;

// 真实敌：setHurtbox(24,24) / setHitbox(16,16) 按正方形内切圆口径取半边长。
// 右侧用 enmCreateM 创建的镜像体，moveVel 的角度按竖直轴反射（78.75° -> 101.25°）。
async sub girl(side: int) {
    set_hurtbox(12fx);
    set_hitbox(8fx);
    move_vel(0, 90deg, 0.8fx, EASE_LINEAR);
    wait(60);
    var turn: angle = 78.75deg;
    if side == 1 { turn = 101.25deg; }
    move_vel(120, turn, 1.2fx, EASE_QUAD_IN);

    // GirlA01_at 74-131：先等 60/60/3/3，再配置一发扇形并每 50 帧开火 1/1/2/4 轮。
    var rank: int = global(GVAR_RANK);
    var pre: int = 60;
    var ways: int = 3;
    var spread: angle = 30deg;
    var speed: fx = 2fx;
    var rounds: int = 1;
    if rank == RANK_NORMAL {
        ways = 5;
        spread = 15deg;
    } else if rank == RANK_HARD {
        pre = 3;
        ways = 7;
        spread = 13deg;
        rounds = 2;
    } else if rank >= RANK_LUNATIC {
        pre = 3;
        ways = 9;
        spread = 10deg;
        speed = 3fx;
        rounds = 4;
    }
    wait(pre);

    // etAim(0,0) 自机狙扇 + etCount/etAngle/etSpeed；etSprite(0,8,6) -> TH17_RICE/6。
    // etEx ANIM 的出生反退 4 帧按位置偏移保留，动画减速/无判定按批准口径省略。
    sh_reset(0);
    sh_sprite(0, TH17_RICE, 6);
    sh_aim(0, 1);
    sh_ring(0, 0);
    sh_count(0, ways, 1);
    sh_angle(0, 0deg, spread);
    sh_speed(0, speed, 0fx);
    sh_dist(0, 0fx - 4fx * speed);

    for k in 0..rounds {
        // Easy 独立 1/3 概率门，其余难度必然开火；$RAND 只在 Easy 求值。
        var fire_now: int = 1;
        if rank == RANK_EASY {
            if rand(3) != 0 { fire_now = 0; }
        }
        if fire_now == 1 { sh_fire(0); }
        wait(50);
    }
    loop { wait(1); }
}

// MainSub03 1012-1027：6 次循环，每次 t0 两敌、t40 两敌，共 24 只 HP200。
// 主调度只留 300 帧独占，后 180 帧与 MainSub04 重叠；独立卡不截短，按完整 480 帧调度。
async sub pattern() {
    wait(OPENING_BUFFER);
    for round in 0..6 {
        _ = spawn_enemy(-128fx, -24fx, 200, 0, 1000, 0, girl(0));
        _ = spawn_enemy(128fx, -24fx, 200, 0, 1000, 0, girl(1));
        wait(40);
        _ = spawn_enemy(-128fx, -24fx, 200, 0, 1000, 0, girl(0));
        _ = spawn_enemy(128fx, -24fx, 200, 0, 1000, 0, girl(1));
        wait(40);
    }
}

// 导演实体：无体碰、免伤，仅承载练习段计时，不因击破单只敌结段。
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
