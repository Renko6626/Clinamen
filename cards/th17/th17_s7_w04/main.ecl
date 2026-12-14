// TH17 v1.00b Extra 道中 MainSub03 (st07.ecl.txt:1029-1055)。
// 闭包：Phantom01 (1296-1319) + Phantom01_at (1321-1350)。
// 卡帧 = 源排程帧 + 120 练习缓冲（只加一次）。5 轮 × 6 对 = 60 只可击破 Phantom01。
// 每轮 5×wait(35)=175；轮末无额外等待，末对与下轮首对同帧。
// 5×175=875，之后 wait(320) 到 MainFront 原生清场；段内 1195，TIME_LIMIT=1315。
// 动物灵、掉落、ANM/音效按批准口径省略；真实敌保留原生 HP、受击和移动/发射。

const TIME_LIMIT: int = 1315;
const OPENING_BUFFER: int = 120;
const TAIL_CLEAR: int = 320;

const PHANTOM_HP: int = 340;       // enmCreate 的整数生命
const PHANTOM_SCORE: int = 1000;   // enmCreate 的分数；末项道具已省略

// etSprite(0, 12, 2): TH17 type 12 ARROWHEAD，色 2，基础半径 2.4。
const TH17_ARROWHEAD: int = 544;
const BULLET_COLOR: int = 2;
const BULLET_SPEED0: fx = 1.2fx;   // etSpeed(0,1.2,1.0)，M=1 只用首速
// etAngle 第二参数 0.17453292 rad = 10°（M=1 层不用）。
const LAYER_STEP: angle = 10deg;
// etAngle 的 (%RANDF2 * 0.06981317 rad) ≈ ±4° 抖动。
const JITTER_4DEG: int = 728;

// etEx VELTIME(a=80, r=0.0) → WAIT(60) → VELTIME(a=80, r=2.2)：
// 1.2 线性减速到 0（80 帧），静止 60 帧，再线性加速到 2.2（80 帧）。
xformdef PHANTOM_BULLET {
    step_speed(0fx, 80);
    wait(140);                 // 80 帧减速 + 60 帧 WAIT
    step_speed(2.2fx, 80);
}

// Phantom01_at (1321-1350)：etAim 3 固定环、etCount 2×1、etAngle 每波 90°+抖动。
// 两路弹角为 base 与 base+180°；每路 ANIM a=1 沿自身弹角反退 4×1.2。
// 每波先 wait(20) 再改角开火；$A=60 × $B=10 在阶段时限内远未耗尽。
async sub phantom_at() {
    sh_reset(0);
    sh_sprite(0, TH17_ARROWHEAD, BULLET_COLOR);
    sh_ring(0, 1);                 // etAim(0,3): 固定向整周环
    sh_aim(0, 0);
    sh_count(0, 2, 1);             // etCount(0,2,1)
    sh_angle(0, 0deg, 3deg);       // etAngle 初值，循环内即覆盖
    sh_speed(0, BULLET_SPEED0, 0fx);   // M=1 只用首速
    sh_dist(0, -4.8fx);            // ANIM a=1: 4 × 1.2
    sh_xform(0, PHANTOM_BULLET);
    wait(10);
    for i in 0..600 {
        wait(20);
        var jitter: int = (rand(65536) - 32768) * JITTER_4DEG / 32768;
        sh_angle(0, 90deg + (jitter as angle), LAYER_STEP);
        sh_fire(0);
    }
}

// Phantom01 (1296-1319)：28/16 方形框取半边 14/8；0 速朝自机摆角。
// 出生 60 帧后启动发射；再等 180 帧沿源最终位置朝 (0,200) 方向由 0 线性加速到 2.0；
// 之后进入源 wait(1000) 死循环，实体保留到原生清场或被击破。
async sub phantom() {
    set_hurtbox(14fx);                          // setHurtbox(28,28)
    set_hitbox(8fx);                            // setHitbox(16,16)
    move_vel(0, aim_player(), 0fx, EASE_LINEAR);  // moveVel(%ANGLE_PLAYER, 0.0)
    wait(60);
    spawn phantom_at();                         // @Phantom01_at() async
    wait(180);
    // getAngle(%A, %FINAL_X, %FINAL_Y, 0.0, 200.0)：0 速下最终位置即出生位置。
    var dir: angle = atan2(200fx - $self_y, 0fx - $self_x);
    move_vel(0, dir, 0fx, EASE_LINEAR);         // moveVel(%A, 0.0)
    move_vel(120, dir, 2fx, EASE_LINEAR);       // moveVelTime(120,0,%A,2.0)
    wait(180);
    loop { wait(1000); }
}

// 同帧一对：左侧先建、右侧后建，各坐标独立抽一次 %RANDF2 ∈ [-1,1)。
sub phantom_pair(bx: fx, by: fx) {
    _ = spawn_enemy(-bx + ((rand(65536) - 32768) as fx) / 32768 * 32fx,
                    by + ((rand(65536) - 32768) as fx) / 32768 * 32fx,
                    PHANTOM_HP, 0, PHANTOM_SCORE, 0, phantom);
    _ = spawn_enemy(bx + ((rand(65536) - 32768) as fx) / 32768 * 32fx,
                    by + ((rand(65536) - 32768) as fx) / 32768 * 32fx,
                    PHANTOM_HP, 0, PHANTOM_SCORE, 0, phantom);
}

// MainSub03 (1029-1055)：5 轮，每轮 6 对（±140/96、±80/112、±30/128、
// ±160/144、±140/96、±80/112），对间 wait(35)，末对后立即进入下轮首对。
async sub pattern() {
    wait(OPENING_BUFFER);
    for r in 0..5 {
        phantom_pair(140fx, 96fx);   wait(35);
        phantom_pair(80fx, 112fx);   wait(35);
        phantom_pair(30fx, 128fx);   wait(35);
        phantom_pair(160fx, 144fx);  wait(35);
        phantom_pair(140fx, 96fx);   wait(35);
        phantom_pair(80fx, 112fx);
    }
    wait(TAIL_CLEAR);
}

// 导演免伤、无体碰、不发弹，只承载段计时。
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
