// TH17 v1.00b Stage 3 道中 · MainSub01 (th17_s3_w02)
// 源: st03.ecl.txt MainFront/MainSub01/GirlBlueA01/GirlRedA01/GirlA01/GirlA01_at
// 独立练习外壳: 120 帧开场缓冲一次, 之后跑 MainSub01 完整 480 帧调度; 真实敌在缓冲后按源时序创建。

const TIME_LIMIT: int = 1560;
const OPENING_BUFFER: int = 120;

// etSprite(0, 8, 6): TH17 type 8 = RICE(行基址 480), 色 6
const TH17_RICE: int = 480;
const RICE_COLOR: int = 6;

// etAngle 角距, 弧度 -> BAM (65536/2pi)
const DELTA_E: int = 5461;   // 0.523599 rad ~= 30deg
const DELTA_N: int = 2731;   // 0.261799 rad ~= 15deg
const DELTA_H: int = 2367;   // 0.226893 rad ~= 13deg
const DELTA_L: int = 1820;   // 0.174533 rad ~= 10deg
// moveVelTime 目标角 1.3744467 rad = 78.75deg; 镜像支为 180-78.75 = 101.25deg
const TURN_NORMAL: int = 14336;
const TURN_MIRROR: int = 18432;

// 单只妖精: GirlBlueA01 / GirlRedA01 只做动画后调 GirlA01, 行为完全一致。
// 左侧 x=-64 为 enmCreate(非镜像), 右侧 x=+64 为 enmCreateM(镜像), 故按 x 符号镜像运动角。
async sub girl() {
    set_hurtbox(12fx);   // 源 setHurtbox(24,24) 方形碰撞框内切圆半径 12
    set_hitbox(8fx);     // 源 setHitbox(16,16) 内切圆半径 8
    var mirrored: int = 0;
    if $self_x > 0fx { mirrored = 1; }

    // GirlA01: moveVel(90deg, 0.8); wait 60; moveVelTime(120, mode1=quad-in, 1.3744467, 1.2)
    move_vel(0, 90deg, 0.8fx, EASE_LINEAR);
    wait(60);
    var turn: angle = TURN_NORMAL as angle;
    if mirrored == 1 { turn = TURN_MIRROR as angle; }
    move_vel(120, turn, 1.2fx, EASE_QUAD_IN);

    // GirlA01_at 难度分支: wait 60/60/3/3, 路 3/5/7/9, 角距/速度按源, 外层 1/1/2/4 轮。
    var rank: int = global(GVAR_RANK);
    var w0: int = 60;
    var ways: int = 3;
    var delta: int = DELTA_E;
    var speed: fx = 2.0fx;
    var volleys: int = 1;
    if rank == RANK_NORMAL {
        ways = 5;
        delta = DELTA_N;
    }
    if rank == RANK_HARD {
        w0 = 3;
        ways = 7;
        delta = DELTA_H;
        volleys = 2;
    }
    if rank == RANK_LUNATIC {
        w0 = 3;
        ways = 9;
        delta = DELTA_L;
        speed = 3.0fx;
        volleys = 4;
    }

    wait(w0);
    for v in 0..volleys {
        // Easy 独立的 1/3 概率门; 其他难度短路, 不消耗 RNG。
        var shoot: int = 1;
        if rank == RANK_EASY {
            if rand(3) != 0 { shoot = 0; }
        }
        if shoot == 1 {
            // mode0 自机狙扇形: 整波一次求自机角 A, 每弹 A + F(N,i); 出生 ANIM 反退 4*velocity。
            var base: int = aim_player() as int;
            var back: fx = 4fx * speed;
            for i in 0..ways {
                var off: int = ((i + 1) / 2) * delta;
                var a: int = base + off;
                if i % 2 == 1 { a = base - off; }
                var aa: angle = a as angle;
                var px: fx = $self_x - back * cos(aa);
                var py: fx = $self_y - back * sin(aa);
                _ = fire(TH17_RICE, RICE_COLOR, px, py, speed, aa, none, none);
            }
        }
        wait(50);
    }
    // GirlA01 尾循环: 存活挂住, 由击破/清场/时限结束。
    loop { wait(1000); }
}

// MainSub01: 6 轮, 每轮 t0 左蓝/右红, t40 左红/右蓝; 每 80 帧一轮, 共 24 只 HP200。
async sub pattern() {
    wait(OPENING_BUFFER);
    for k in 0..6 {
        _ = spawn_enemy(-64fx, -24fx, 200, 0, 1000, 0, girl);
        _ = spawn_enemy(64fx, -24fx, 200, 0, 1000, 0, girl);
        wait(40);
        _ = spawn_enemy(-64fx, -24fx, 200, 0, 1000, 0, girl);
        _ = spawn_enemy(64fx, -24fx, 200, 0, 1000, 0, girl);
        wait(40);
    }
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
