// TH17 v1.00b Stage 3 · 道中第8波（MainSub07）
// 源 st03.ecl.txt:1164-1185 MainSub07；467-473 GirlBlueA02；774-780 GirlRedA02；
//     154-168 GirlA02；170-225 GirlA02_at。
// 每轮 t0 重建左蓝(-50,-24)/右红(+50,-24)/左蓝(-150,-24)/右红(+150,-24)；
// t40 左红(-64,-24)/右蓝(+64,-24)/左红(-150,-24)/右蓝(+150,-24)。9 轮共 72 只，
// t720 再补尾部左红(-30,-24)/右蓝(+30,-24) 两只，合计 74 只 HP140。
// F=左（不镜像），MF=右（x 方向镜像，自身转向取 180°−θ）。蓝/红仅 ANM 基号不同，
// 行为一致。ANM、掉落与动物灵按批准省略。
// 卡帧 = 源 t + 120（控制敌与 pattern 首跑各 1 帧，外加一次 120 帧开场缓冲）。

const TIME_LIMIT: int = 1840;
const OPENING_BUFFER: int = 120;
const TH17_RING_BALL: int = 448;   // etSprite(0, 6, 6)：type 6 环玉，色 6

// st03.ecl.txt:170-225 GirlA02_at。配置一次发射器，仅一轮；同步先 wait60。
sub girl_attack() {
    var rank: int = global(GVAR_RANK);
    wait(60);

    // etCount 首值 5/9/9/9；etAngle delta 50/25/18/15°；etSpeed 首值 1.8/1.8/2.5/3.2。
    var routes: int = 9;
    var delta: angle = 25deg;
    var speed: fx = 1.8fx;
    if rank == RANK_EASY { routes = 5; delta = 50deg; }
    if rank == RANK_HARD { delta = 18deg; speed = 2.5fx; }
    if rank == RANK_LUNATIC { delta = 15deg; speed = 3.2fx; }

    sh_reset(0);
    sh_sprite(0, TH17_RING_BALL, 6);   // etSprite(0, 6, 6)
    sh_ring(0, 0);                     // etAim 模式 1：固定方向扇形
    sh_aim(0, 0);
    sh_count(0, routes, 1);            // etCount(0, [-1], 1)，单层
    sh_angle(0, 90deg, delta);         // 基准角 1.5707964 rad 向下
    sh_speed(0, speed, 0fx);           // etSpeed(0, [-1], 1.0)，M=1 只用首速
    sh_dist(0, -4fx * speed);          // etEx ANIM(a=1)：出生沿弹角反退 4×速度
    sh_fire(0);

    // etOn 后 wait：E/N 60、H 40、L 30。
    var hold: int = 60;
    if rank == RANK_HARD { hold = 40; }
    if rank == RANK_LUNATIC { hold = 30; }
    wait(hold);
}

// st03.ecl.txt:154-168 GirlA02。本体受击 24×24（内切半径 12）、体碰 16×16（半径 8）。
async sub girl(mirror: int) {
    set_hurtbox(12fx);                              // setHurtbox(24,24)
    set_hitbox(8fx);                                // setHitbox(16,16)
    move_vel(0, 90deg, 0.8fx, EASE_LINEAR);         // moveVel(pi/2, 0.8)
    wait(60);
    var turn: angle = 45deg;                        // moveVelTime(120, 1, 45°, 2.2)；模式 1 二次入
    if mirror == 1 { turn = 135deg; }
    move_vel(120, turn, 2.2fx, EASE_QUAD_IN);
    girl_attack();                                  // @GirlA02_at() 同步
    loop { wait(1000); }                            // GirlA02_216/_236 空转
}

// st03.ecl.txt:1164-1185 MainSub07。$A=9 恰好 9 轮，每轮两组各 4 只、t40 间隔；
// t720 后无条件补尾两只。
async sub wave() {
    wait(OPENING_BUFFER);
    for i in 0..9 {
        _ = spawn_enemy(-50fx, -24fx, 140, 0, 1000, 0, girl(0));
        _ = spawn_enemy(50fx, -24fx, 140, 0, 1000, 0, girl(1));
        _ = spawn_enemy(-150fx, -24fx, 140, 0, 1000, 0, girl(0));
        _ = spawn_enemy(150fx, -24fx, 140, 0, 1000, 0, girl(1));
        wait(40);
        _ = spawn_enemy(-64fx, -24fx, 140, 0, 1000, 0, girl(0));
        _ = spawn_enemy(64fx, -24fx, 140, 0, 1000, 0, girl(1));
        _ = spawn_enemy(-150fx, -24fx, 140, 0, 1000, 0, girl(0));
        _ = spawn_enemy(150fx, -24fx, 140, 0, 1000, 0, girl(1));
        wait(40);
    }
    _ = spawn_enemy(-30fx, -24fx, 140, 0, 1000, 0, girl(0));
    _ = spawn_enemy(30fx, -24fx, 140, 0, 1000, 0, girl(1));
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
