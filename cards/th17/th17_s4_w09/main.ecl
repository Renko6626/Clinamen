// TH17 v1.00b Stage 4 道中第 9 波：st04.ecl.txt:1342–1350 MainSub08。
// 依赖 1352–1373 MainSub08b、707–729 GirlD01、731–791 GirlD01_at、
// 793–833 GirlD01_at2、1512–1532 Phantom01b、1534–1571 Phantom01b_at。
// 源：async 08b 两轮各四对 Phantom01b(280)，同帧两只 GirlD01(1700，x=±48,y=-48)，
// 200 帧后中心 GirlD01(2000)。F 门检查的中 Boss 槽已释放，全部创建照常。
// 卡帧 = 源帧 + 120（开场缓冲只加一次）；08b 异步任务按引擎惯例晚一帧首跑。

const TIME_LIMIT: int = 1620;      // 120 帧开场缓冲 + 1500 帧练习预算
const OPENING_BUFFER: int = 120;

const TH17_BALL: int = 416;        // 源 etSprite(0,4,2)：type 4，色 2
const TH17_RING_BALL: int = 448;   // 源 etSprite(1,6,4)：type 6，色 4
const TH17_GLOW_BALL: int = 880;   // 源 etSprite(0,33,1)：type 33，色 1

// ── Phantom01b_at：etAim mode 1 固定向扇（1 路，etAngle 基准每发读自机角）；
// ANIM(a=1) 退位移 4×1.2=4.8 用 sh_dist；VELTIME(a=80, s<=-999990 保持弹角)
// 从出生起把标量速 1.2 线性升到分档目标。
xformdef PHANTOM_RAMP(target: fx) {
    step_speed(target, 80 + 65536 * EASE_LINEAR);
}

// Phantom01b_at 1555–1569：wait(10) 后 diffI($A,1,1,2,2) 组，每组 diffI($B,1,3,3,3) 发，
// 每发先 wait(3) 再按当帧 %ANGLE_PLAYER 发射；组末 wait(140)。
async sub phantom_attack() {
    var rank: int = global(GVAR_RANK);
    var rounds: int = 1;             // !E !N
    var shots: int = 1;              // !E
    var target: fx = 2fx;            // !E
    if rank == RANK_NORMAL { shots = 3; target = 3.3fx; }
    if rank == RANK_HARD { rounds = 2; shots = 3; target = 5fx; }
    if rank == RANK_LUNATIC { rounds = 2; shots = 3; target = 5fx; }

    sh_reset(0);
    sh_sprite(0, TH17_BALL, 2);
    sh_aim(0, 1);                    // etAim mode 1 → 基准角用当帧自机角
    sh_ring(0, 0);                   // fan
    sh_count(0, 1, 1);
    sh_angle(0, 0deg, 0deg);         // 1 路，etAngle 第二角不参与
    sh_speed(0, 1.2fx, 0fx);         // etSpeed(0,1.2,1.0)：单层取首速
    sh_dist(0, -4.8fx);              // ANIM a=1：position -= 4×1.2
    sh_xform(0, PHANTOM_RAMP(target));
    wait(10);
    for a in 0..rounds {
        for b in 0..shots {
            wait(3);
            sh_fire(0);
        }
        wait(140);
    }
}

// Phantom01b 1512–1532：框 28/28、16/16 取半边长；先按自机角零速朝向，
// 60 帧后启动攻击，再 180 帧朝自机零速、随后 moveVelTime(120, mode0, 2.0)。
async sub phantom_main() {
    set_hurtbox(14fx);
    set_hitbox(8fx);
    move_vel(0, aim_player(), 0fx, EASE_LINEAR);
    wait(60);
    spawn phantom_attack();
    wait(180);
    move_vel(0, aim_player(), 0fx, EASE_LINEAR);
    move_vel(120, aim_player(), 2fx, EASE_LINEAR);
    wait(180);
    loop { wait(1000); }
}

// ── GirlD01_at：etAim mode 0 自机狙扇，N=E1/N3/H5/L7、1 层；每波 etOn 前
// etAngle(0, 0, 40°/40°/20°/20°)，基准角恒为自机角。初速 0.6；
// ANIM(a=1) 4×0.6 与 etDist 16 合成为 sh_dist 13.6；WAIT 120 后 VELTIME(a=60)
// 线性升到 E/N4.0、H5.0、L6.0，方向保持。10 波，间隔 90/30/30/30。
xformdef GIRL_FAN_RAMP(target: fx) {
    wait(120);
    step_speed(target, 60 + 65536 * EASE_LINEAR);
}

async sub girl_fan_attack() {
    var rank: int = global(GVAR_RANK);
    var ways: int = 1;               // !E
    var gap: angle = 40deg;          // !E !N
    var target: fx = 4fx;            // !E !N
    var interval: int = 90;
    if rank == RANK_NORMAL { ways = 3; interval = 30; }
    if rank == RANK_HARD { ways = 5; gap = 20deg; target = 5fx; interval = 30; }
    if rank == RANK_LUNATIC { ways = 7; gap = 20deg; target = 6fx; interval = 30; }

    wait(60);
    sh_reset(0);
    sh_sprite(0, TH17_GLOW_BALL, 1);
    sh_aim(0, 1);
    sh_ring(0, 0);
    sh_count(0, ways, 1);
    sh_angle(0, 0deg, gap);
    sh_speed(0, 0.6fx, 0fx);
    sh_dist(0, 13.6fx);              // etDist 16 + ANIM -4×0.6
    sh_xform(0, GIRL_FAN_RAMP(target));
    for v in 0..10 {
        sh_fire(0);                  // 源循环体：etAngle → etOn → wait
        wait(interval);
    }
}

// GirlD01_at2：etAim mode 3 固定环，N=E12/N32、1 层；每波 etAngle(0, 20°) 的
// 第二角只在 M>1 时作层偏移，本卡 M=1 故环基角恒 0。速度 2.4；
// etDist 48 与 ANIM(a=1) 4×2.4 合成 sh_dist 38.4。波数 E/N4 H8 L12，
// 间隔 E/N100 H50 L30。
async sub girl_ring_attack() {
    var rank: int = global(GVAR_RANK);
    var ways: int = 12;              // !E
    var volleys: int = 4;            // diffI($B,4,4,8,12)
    var interval: int = 100;
    if rank >= RANK_NORMAL { ways = 32; }
    if rank == RANK_HARD { volleys = 8; interval = 50; }
    if rank == RANK_LUNATIC { volleys = 12; interval = 30; }

    wait(60);
    sh_reset(0);
    sh_sprite(0, TH17_RING_BALL, 4);
    sh_aim(0, 0);
    sh_ring(0, 1);
    sh_count(0, ways, 1);
    sh_angle(0, 0deg, 0deg);
    sh_speed(0, 2.4fx, 0fx);
    sh_dist(0, 38.4fx);              // etDist 48 + ANIM -4×2.4
    for v in 0..volleys {
        sh_fire(0);
        wait(interval);
    }
}

// GirlD01 707–729：框 32/32、24/24 取半边长；moveVel(π/2,3) 后
// moveVelTime(60, mode1, π/2, 0) 非阻塞减速；同帧启动两条攻击；
// 400 帧后 moveSpeedTime(120, mode1, 2.0)，再 60 帧进入源 wait(1000) 循环。
async sub girl_main() {
    set_hurtbox(16fx);
    set_hitbox(12fx);
    move_vel(0, 90deg, 3fx, EASE_LINEAR);
    move_vel(60, 90deg, 0fx, EASE_QUAD_IN);
    spawn girl_fan_attack();
    spawn girl_ring_attack();
    wait(400);
    move_speed(120, 2fx, EASE_QUAD_IN);
    wait(60);
    loop { wait(1000); }
}

sub spawn_girl(x: fx, hp: int) {
    _ = spawn_enemy(x, -48fx, hp, 0, 1000, 0, girl_main);   // 源 y=-48，掉落省略
}

// enmCreateF("Phantom01b", x0+RANDF2×32, y0+RANDF2×32, 280, 1000, 2)。
// %RANDF2 为 [-1,1) 有符号浮点；每只先抽 x 再抽 y，保持源顺序。
sub spawn_phantom(x0: fx, y0: fx) {
    var ux: fx = ((rand(65536) - 32768) as fx) / 32768;
    var uy: fx = ((rand(65536) - 32768) as fx) / 32768;
    _ = spawn_enemy(x0 + ux * 32fx, y0 + uy * 32fx, 280, 0, 1000, 0, phantom_main);
}

// MainSub08b 1352–1373：$A=2 两轮，四对依次 y=96/112/128/144，对间 wait(50)。
async sub wave_08b() {
    for round in 0..2 {
        spawn_phantom(-140fx, 96fx);
        spawn_phantom(140fx, 96fx);
        wait(50);
        spawn_phantom(-80fx, 112fx);
        spawn_phantom(80fx, 112fx);
        wait(50);
        spawn_phantom(-30fx, 128fx);
        spawn_phantom(30fx, 128fx);
        wait(50);
        spawn_phantom(-160fx, 144fx);
        spawn_phantom(160fx, 144fx);
        wait(50);
    }
}

// MainSub08 1342–1350：先 async 08b，再两只 ±48，wait(200) 后中心一只。
async sub pattern() {
    wait(OPENING_BUFFER);
    spawn wave_08b();                // 源 @MainSub08b() async，晚一帧首跑
    spawn_girl(-48fx, 1700);
    spawn_girl(48fx, 1700);
    wait(200);
    spawn_girl(0fx, 2000);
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
