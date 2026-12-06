// TH17 v1.00b Stage 5 道中第 1 波。
// 源：st05.ecl.txt:930-956 MainSub00/MainSub00b；783-789 GirlRedA01、
//     428-434 GirlBlueA01、88-102 GirlA01、104-143 GirlA01_at、
//     616-637 GirlD01、639-681 GirlD01_at。
// 卡帧 = 源排程帧 + 120 开场缓冲（只加一次）。
const TIME_LIMIT: int = 2470;
const OPENING_BUFFER: int = 120;

const TH17_RICE: int = 480;   // etSprite(0,8,6)
const TH17_OVAL: int = 672;   // etSprite(0,20,1)

// GirlA01_at 的 ACCEL：type 4，a=100，s=-999999 保持出射角；
// 每帧沿出射方向 +r，r 按难度 0 / 0.02 / 0.02 / 0.03。
xformdef SMALL_GIRL_SHOT(r: fx) {
    @100 set_accel(r);
    set_accel(0fx);
}

// GirlD01_at：ANIM a=1 反退 4*0.6 并入 sh_dist；WAIT a=120 后
// VELTIME a=60、r=4.0、s=-999999，标量速 0.6 -> 4.0 沿出射方向线性上升。
xformdef BIG_GIRL_RING {
    wait(120);
    step_speed(4fx, 60 + 65536 * EASE_LINEAR);
}

// GirlA01_at (104-143)：etAim(0,0) 自机狙扇，N=1、M=1，α=0、δ=10°（M=1 不用），
// 首速 1.5；etOn 次数 3/10/10/30，间隔 160/90/30/15 帧，首轮在 wait(60) 后。
async sub girl_gun() {
    var rank: int = global(GVAR_RANK);
    var volleys: int = 3;
    var interval: int = 160;
    var accel: fx = 0fx;
    if rank == RANK_NORMAL { volleys = 10; interval = 90; accel = 0.02fx; }
    if rank == RANK_HARD { volleys = 10; interval = 30; accel = 0.02fx; }
    if rank >= RANK_LUNATIC { volleys = 30; interval = 15; accel = 0.03fx; }

    sh_reset(0);
    sh_sprite(0, TH17_RICE, 6);
    sh_ring(0, 0);
    sh_aim(0, 1);
    sh_count(0, 1, 1);
    sh_angle(0, 0deg, 10deg);
    sh_speed(0, 1.5fx, 0fx);
    sh_dist(0, 0fx - 4fx * 1.5fx);        // EX ANIM a=1: position -= 4*velocity
    sh_xform(0, SMALL_GIRL_SHOT(accel));
    wait(60);
    for i in 0..volleys {
        sh_fire(0);
        wait(interval);
    }
}

// GirlD01_at (639-681)：etAim(0,2) 自机狙环，N=10/20/20/30、M=1，
// 首速 0.6（末端点 1.6 在 M=1 不用）；etDist 16 与 ANIM 反退 4*0.6 合成出生距离，
// 瞄准仍从偏移前的出弹口取。每轮 etAngle(0,0,40°) 的 40° 只作用于层（M=1 不用）。
// etOn 次数 26/26/35/35，间隔 44/22/16/16 帧，首轮在 wait(60) 后。
async sub girl_d01_gun() {
    var rank: int = global(GVAR_RANK);
    var ways: int = 10;
    var volleys: int = 26;
    var interval: int = 44;
    if rank == RANK_NORMAL { ways = 20; interval = 22; }
    if rank == RANK_HARD { ways = 20; volleys = 35; interval = 16; }
    if rank >= RANK_LUNATIC { ways = 30; volleys = 35; interval = 16; }

    sh_reset(0);
    sh_sprite(0, TH17_OVAL, 1);
    sh_ring(0, 1);
    sh_aim(0, 1);
    sh_count(0, ways, 1);
    sh_angle(0, 0deg, 40deg);
    sh_speed(0, 0.6fx, 0fx);
    sh_dist(0, 16fx - 4fx * 0.6fx);
    sh_xform(0, BIG_GIRL_RING);
    wait(60);
    for i in 0..volleys {
        sh_fire(0);
        wait(interval);
    }
}

// GirlA01 (88-102)：moveVel(π/2,1.0)，60 帧后 GirlA01_at 开始发弹，
// wait(180) 后 moveVelTime(120, mode1, -22.5°, 1.2)；镜像角 180-(-22.5)=202.5°。
async sub girl(mirror: int, anm: int) {
    set_anm_state(anm);                   // anmSetMain(0, 5/0)
    set_hurtbox(12fx);                    // setHurtbox(24,24) 半边长
    set_hitbox(8fx);                      // setHitbox(16,16)
    move_vel(0, 90deg, 1fx, EASE_LINEAR);
    spawn girl_gun();
    wait(180);
    var turn: angle = -22.5deg;
    if mirror != 0 { turn = 202.5deg; }
    move_vel(120, turn, 1.2fx, EASE_QUAD_IN);
    loop { wait(1000); }
}

// GirlD01 (616-637)：moveVel(π/2,3.0)，60 帧二次入减速到 0，wait(700) 后
// moveSpeedTime(120,mode1,2.0)，再 wait(60) 保持存活（源 delete 不可达）。
async sub girl_d01() {
    set_anm_state(40);                    // anmSetMain(0, 40)
    set_hurtbox(16fx);                    // setHurtbox(32,32)
    set_hitbox(12fx);                     // setHitbox(24,24)
    move_vel(0, 90deg, 3fx, EASE_LINEAR);
    move_vel(60, 90deg, 0fx, EASE_QUAD_IN);
    spawn girl_d01_gun();
    wait(700);
    move_speed(120, 2fx, EASE_QUAD_IN);
    wait(60);
    loop { wait(1000); }
}

sub spawn_girl(x: fx, mirror: int, anm: int) {
    _ = spawn_enemy(x, -64fx, 300, 0, 1000, 0, girl(mirror, anm));
}

// MainSub00b (958-963)：MainSub00 第二段开始时异步，88 帧后创建 GirlD01。
async sub big_girl_later() {
    wait(88);
    _ = spawn_enemy(0fx, -64fx, 3400, 0, 1000, 0, girl_d01);
}

// MainSub00 (930-956)：8 组四只每 88 帧；随后 4 轮两批、每批 88 帧，
// 共 8*4 + 4*4 = 48 只 HP300。enmCreateM 的 x 即右半坐标，角度镜像。
async sub pattern() {
    wait(OPENING_BUFFER);
    for g in 0..8 {
        spawn_girl(-64fx, 0, 5);
        spawn_girl(64fx, 1, 5);
        spawn_girl(-128fx, 0, 0);
        spawn_girl(128fx, 1, 0);
        wait(88);
    }
    spawn big_girl_later();
    for h in 0..4 {
        spawn_girl(-164fx, 0, 5);
        spawn_girl(164fx, 1, 0);
        wait(88);
        spawn_girl(164fx, 1, 5);
        spawn_girl(-164fx, 0, 0);
        wait(88);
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
