// TH17 v1.00b Extra 道中第 2 波（MainSub01）。
// 源：st07.ecl.txt:968-988 MainSub01；990-995 MainSub01b；8-24 Cir00；
// 26-47 Cir00_at；625-647 GirlD01；649-673 GirlD01_at；675-697 GirlD01_at2。
// 卡帧 = 源排程帧 + 120 开场缓冲（只加一次）。
// 动物灵、掉落、ANM/音效按批准口径省略；真实发射敌保留原生 HP、框与全部发射。

const TIME_LIMIT: int = 1370;        // 120 缓冲 + 段内 1250
const OPENING_BUFFER: int = 120;
const CIR_HP: int = 320;             // enmCreate 的整数生命
const GIRL_HP: int = 1600;

// etSprite 的原 type 查 TH17 逻辑行，色号沿用源值。
const TH17_INVERT_RICE: int = 592;   // etSprite(0,15,4)
const TH17_GLOW_BALL: int = 880;     // etSprite(0,33,1)
const TH17_RING_BALL: int = 448;     // etSprite(1,6,4)

// Cir00 (8-24)：右界外 (224, 32±32) 创建，157.5°±10° 方向、速 1；
// 主任务只承载移动，60 帧后挂起（源 delete 经 forever 等待不可达）。
async sub cir00() {
    set_hurtbox(14fx);               // setHurtbox(28,28) 半边长
    set_hitbox(8fx);                 // setHitbox(16,16) 半边长
    var jitter: int = rand(3641) - 1820; // %RANDF2 * 0.17453292 rad ≈ [-10°,10°)
    move_vel(0, (28672 + jitter) as angle, 1fx, EASE_LINEAR); // moveVel(2.7488935+…,1.0)
    spawn cir00_at();                // @Cir00_at() async
    wait(60);
    loop { wait(1000); }
}

// Cir00_at (26-47)：mode 1 固定向单发；每 12 帧把 alpha 换成 %RANDRAD 后开火，共 60 发。
// 速 2；ANIM a=1 沿真实弹角反退 4×初速。首段 wait 20 扣除子任务次帧启动的 1 帧。
async sub cir00_at() {
    wait(19);
    sh_reset(0);                     // etNew(0)
    sh_sprite(0, TH17_INVERT_RICE, 4);
    sh_ring(0, 0);                   // etAim(0,1) 固定向扇，N=1
    sh_aim(0, 0);
    sh_count(0, 1, 1);
    sh_angle(0, 0deg, 3deg);
    sh_speed(0, 2fx, 0fx);
    sh_dist(0, -8fx);                // ANIM a=1: 2.0 × 4 帧反退
    for i in 0..60 {
        sh_angle(0, (rand(65536) - 32768) as angle, 0deg); // %RANDRAD ∈ [-π,π)
        sh_fire(0);
        wait(12);
    }
}

// GirlD01_at 每颗弹的 EX：WAIT 120 后沿当前角 60 帧线性加速 0.6→4.0。
xformdef GIRL_AT_TRAJ {
    wait(120);
    step_speed(4fx, 60 + 65536 * EASE_LINEAR);
}

// GirlD01_at (649-673)：etNew(0) 自机狙扇 5 路（alpha 0、路间 40°）、速 0.6，
// ANIM a=1 反退 4×0.6，etDist 16；每 30 帧一波共 10 波。每颗弹独立保留 WAIT/VELTIME。
async sub girl_at() {
    wait(59);
    sh_reset(0);                     // etNew(0)
    sh_sprite(0, TH17_GLOW_BALL, 1); // etSprite(0,33,1)
    sh_ring(0, 0);                   // etAim(0,0) 自机狙扇
    sh_aim(0, 1);
    sh_count(0, 5, 1);
    sh_angle(0, 0deg, 40deg);        // 每波 etAngle(0,0,0.6981317)
    sh_speed(0, 0.6fx, 0fx);
    sh_dist(0, 13.6fx);              // etDist 16 − ANIM 4×0.6
    sh_xform(0, GIRL_AT_TRAJ);
    for i in 0..10 {
        sh_angle(0, 0deg, 40deg);
        sh_fire(0);
        wait(30);
    }
}

// GirlD01_at2 (675-697)：etNew(1) 固定环 48 路、速 2.4，ANIM a=1 反退 4×2.4，
// etDist 48；每 40 帧一波共 10 波（M=1 时层步长不参与）。
async sub girl_at2() {
    wait(59);
    sh_reset(1);                     // etNew(1)
    sh_sprite(1, TH17_RING_BALL, 4);
    sh_ring(1, 1);                   // etAim(1,3) 固定向环
    sh_aim(1, 0);
    sh_count(1, 48, 1);
    sh_angle(1, 0deg, 20deg);
    sh_speed(1, 2.4fx, 0fx);
    sh_dist(1, 38.4fx);              // etDist 48 − ANIM 4×2.4
    for i in 0..10 {
        sh_angle(1, 0deg, 20deg);
        sh_fire(1);
        wait(40);
    }
}

// GirlD01 (625-647)：中线 (0,-48) 以 3.0 向下入场，60 帧二次入减速到 0；
// 400 帧后 120 帧二次入加速到 2.0，再 60 帧后挂起（源 delete 不可达）。
async sub girl01() {
    set_hurtbox(16fx);               // setHurtbox(32,32) 半边长
    set_hitbox(12fx);                // setHitbox(24,24) 半边长
    move_vel(0, 90deg, 3fx, EASE_LINEAR);         // moveVel(π/2, 3.0)
    move_vel(60, 90deg, 0fx, EASE_QUAD_IN);       // moveVelTime(60,1,π/2,0.0)
    spawn girl_at();                 // @GirlD01_at() async
    spawn girl_at2();                // @GirlD01_at2() async
    wait(400);
    move_speed(120, 2fx, EASE_QUAD_IN);           // moveSpeedTime(120,1,2.0)
    wait(60);
    loop { wait(1000); }
}

// MainSub01b (990-995)：独立异步任务在源 t300 于中线创建 1600HP GirlD01。
async sub girl_spawner() {
    wait(299);                       // 源 wait(300)；子任务次帧首跑，扣 1 帧
    _ = spawn_enemy(0fx, -48fx, GIRL_HP, 0, 1000, 0, girl01);
}

// MainSub01 (968-988)：t0 起每 14 帧在 (224, 32±32) 创建 Cir00，共 30 只；
// t420 另创建末参 19 的“特殊只”（末参属掉落，已省略）；t420 起再按 14 帧创建 20 只至 t700。
async sub pattern() {
    wait(OPENING_BUFFER - 1);
    spawn girl_spawner();            // @MainSub01b() async
    for i in 0..30 {
        _ = spawn_enemy(224fx, 32fx + ((rand(32768) - 16384) as fx) / 16384 * 64fx,
                        CIR_HP, 0, 1000, 0, cir00);
        wait(14);
    }
    _ = spawn_enemy(224fx, 32fx + ((rand(32768) - 16384) as fx) / 16384 * 64fx,
                    CIR_HP, 0, 1000, 0, cir00);   // 源末参 19：仅掉落差异
    for j in 0..20 {
        _ = spawn_enemy(224fx, 32fx + ((rand(32768) - 16384) as fx) / 16384 * 64fx,
                        CIR_HP, 0, 1000, 0, cir00);
        wait(14);
    }
}

// 源无原生血线；练习段由主调度推进，导演免伤无体碰，只承载计时。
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
