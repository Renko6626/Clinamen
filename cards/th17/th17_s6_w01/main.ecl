// TH17 v1.00b Stage 6 道中第 1 波。
// 源：st06.ecl.txt:715-751 MainSub00；6-40 ECir00；95-135 ECir00_at。
// 卡帧 = 源排程帧 + 120 开场缓冲（只加一次）。
// 动物灵、掉落、anm/音效等按批准口径省略；真实发射敌保留原生 HP 与 60 帧保护。

const TIME_LIMIT: int = 960;       // 120 缓冲 + 段内 840
const OPENING_BUFFER: int = 120;
const ECIR_HP: int = 600;          // enmCreate 的整数生命

// etSprite(0, 5, 6): TH17 type 5 BALL2，色 6，基础半径 4。
const TH17_BALL2: int = 432;
const BULLET_COLOR: int = 6;

// ECir00 (6-40)：按继承来的 %F2 方向。t0 速度 0，60 帧二次入加速到 1.0；
// 60 帧后清 flag 15 保护并开始 ECir00_at；随即速度降到 0.4，200 帧到 1.0，
// 再 60 帧到 4.0，之后静止等待（源 goto wait(1000) 循环，delete 不可达）。
async sub ecir(dir: angle, origin_y: fx) {
    set_hurtbox(12fx);                 // setHurtbox(24,24) 半边长
    move_to(0, $self_x, origin_y, EASE_LINEAR);
    set_hitbox(8fx);                   // setHitbox(16,16) 半边长
    set_invuln(61);                    // flagSet(15)
    set_enemy_flag(ENEMY_NO_BODY, 1);
    move_vel(0, dir, 0fx, EASE_LINEAR);        // moveVel(%F2, 0.0)
    move_vel(60, dir, 1fx, EASE_QUAD_IN);      // moveVelTime(60,1,%F2,1.0)
    wait(60);
    set_invuln(0);                     // flagClear(15)
    set_enemy_flag(ENEMY_NO_BODY, 0);
    spawn ecir_fire();                 // @ECir00_at() async
    move_vel(0, dir, 0.4fx, EASE_LINEAR);      // moveVel(%F2, 0.4)
    move_speed(200, 1fx, EASE_QUAD_IN);        // moveSpeedTime(200,1,1.0)
    wait(200);
    move_speed(60, 4fx, EASE_QUAD_IN);         // moveSpeedTime(60,1,4.0)
    loop { wait(1000); }
}

// ECir00_at (95-135)：etAim(0,3) 固定环、etCount(0,1,1)、etAngle(0,[aim],10°)。
// N=1、M=1 时环退化为单发固定角：每波取一次自机角加 RANDF2 抖动后立即开火。
// 首速 %F1 = 1.0/1.6/2.6/3.0；开火次数 2/20/50/80，间隔 180/60/40/20 帧；
// 抖动 Easy 仅 ±1°（0.017453292 rad），其余 ±30°（0.5235988 rad）。
// etEx type 2 ANIM a=1 按速度反退四帧，用 sh_dist 保留。
async sub ecir_fire() {
    var rank: int = global(GVAR_RANK);
    var speed: fx = 1fx;
    var volleys: int = 2;
    var gap: int = 180;
    var jitter_bam: int = 182;         // ±1°
    if rank == RANK_NORMAL { speed = 1.6fx; volleys = 20; gap = 60; jitter_bam = 5461; }
    if rank == RANK_HARD { speed = 2.6fx; volleys = 50; gap = 40; jitter_bam = 5461; }
    if rank >= RANK_LUNATIC { speed = 3fx; volleys = 80; gap = 20; jitter_bam = 5461; }

    sh_reset(0);                       // etNew(0)
    sh_sprite(0, TH17_BALL2, BULLET_COLOR);
    sh_ring(0, 1);                     // etAim(0,3) 固定向环
    sh_aim(0, 0);
    sh_count(0, 1, 1);                 // etCount(0,1,1)
    sh_angle(0, 0deg, 10deg);          // etAngle 的 10° 层步长在 M=1 不用
    sh_speed(0, speed, 0fx);           // etSpeed(0,%F1,1.0)，M=1 只用首速
    sh_dist(0, -4fx * speed);          // ANIM a=1: 出生位置按速度反退四帧
    wait(9);  // The child task starts one tick after the t=60 handoff.
    for i in 0..volleys {
        var off: int = (rand(65536) - 32768) * jitter_bam / 32768;
        sh_angle(0, aim_player() + (off as angle), 10deg);
        sh_fire(0);
        wait(gap);
    }
}

// MainSub00 (715-751)：批次一 t0 从 (0,192) 放 8 只，%F2 从 90° 每只减 45°；
// 批次二 t200（wait 200 后）在 (±90,128) 同帧放两组各 8 只，方向序列相同。
// 每组末只的 enmCreate 末参 30/31/32 属掉落，已省略；其创建行为与普通只相同。
async sub pattern() {
    // Reserve the enemy off-screen one tick before its owner task starts.
    wait(OPENING_BUFFER - 1);
    var dir: angle = 45deg;
    for i in 0..8 {
        _ = spawn_enemy(0fx, 600fx, ECIR_HP, 0, 1000, 0, ecir(dir, 192fx));
        dir = dir - 45deg;
    }
    wait(200);
    dir = 45deg;
    for j in 0..8 {
        _ = spawn_enemy(90fx, 600fx, ECIR_HP, 0, 1000, 0, ecir(dir, 128fx));
        dir = dir - 45deg;
    }
    dir = 45deg;
    for k in 0..8 {
        _ = spawn_enemy(-90fx, 600fx, ECIR_HP, 0, 1000, 0, ecir(dir, 128fx));
        dir = dir - 45deg;
    }
}

// 源无原生血线或超时；练习段由主调度推进到下一波，导演只承载计时，
// 免伤且无体碰，不参与可击破目标。
async sub director() {
    set_invuln(65535);
    set_enemy_flag(ENEMY_NO_BODY, 1);
    phase_begin(0, pattern, TIME_LIMIT, 0);
    wait_spell();
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0fx, 0fx, 1000, 0, 0, 0, director);
    loop { wait(600); }
}
