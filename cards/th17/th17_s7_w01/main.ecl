// TH17 v1.00b Extra 道中 MainSub00：蓝妖精两翼编队。
// 源：st07.ecl.txt:949-966 (MainSub00), 474-480 (GirlBlueA01),
//     131-146 (GirlA01), 148-179 (GirlA01_at)。

const TIME_LIMIT: int = 1520;   // 120 帧练习缓冲 + 源前奏 0 + 段内 1400
const OPENING_BUFFER: int = 120;
const TH17_BALL2: int = 432;    // 源 etSprite(0, 5, 6)：type 5, color 6
const TH17_RICE: int = 480;     // 源 etSprite(1, 8, 6)：type 8, color 6

// 源 GirlA01_at：两只发射器各配置一次；$A=10 的外环每轮三发自机狙
// （间隔 40 帧）后接一发 20 路固定环，共 10 轮。goto 的 @0 只设脚本时间，
// 因此环与下一轮首狙同帧。etEx(type 2) 的出生 ANIM 按批准简化只保留
// 沿每颗弹真实角的 4*初速反退，由 sh_dist 逐颗处理。
async sub girl_volley() {
    sh_reset(0);
    sh_sprite(0, TH17_BALL2, 6);
    sh_aim(0, 1);              // etAim(0, 0)：自机狙扇，N=1
    sh_ring(0, 0);
    sh_count(0, 1, 1);         // etCount(0, 1, 1)
    sh_angle(0, 0deg, 30deg);  // etAngle(0, 0.0, 0.5235988)
    sh_speed(0, 3.2fx, 0fx);   // etSpeed(0, 3.2, 1.0)，M=1 只用首速
    sh_dist(0, -12.8fx);       // 出生反退 4*3.2

    sh_reset(1);
    sh_sprite(1, TH17_RICE, 6);
    sh_aim(1, 0);              // etAim(1, 3)：固定方向环
    sh_ring(1, 1);
    sh_count(1, 20, 1);        // etCount(1, 20, 1)
    sh_angle(1, 0deg, 30deg);  // etAngle(1, 0.0, 0.5235988)，单层不用层差
    sh_speed(1, 2.5fx, 0fx);   // etSpeed(1, 2.5, 1.0)，M=1
    sh_dist(1, -10fx);         // 出生反退 4*2.5

    for cycle in 0..10 {
        sh_fire(0); wait(40);  // GirlA01_at_564 的三次 etOn(0)
        sh_fire(0); wait(40);
        sh_fire(0); wait(40);
        sh_fire(1);            // etOn(1)：20 路环
    }
}

// 源 GirlBlueA01 → GirlA01：方形受击/体碰框各取半边长；水平镜像只翻
// 自身运动角。dropExtra 与 anmSelect/anmSetSprite 的表现/掉落按已批准
// 范围省略，仅保留状态号。
async sub girl(mirror: int) {
    set_hurtbox(12fx);         // setHurtbox(24, 24)
    set_hitbox(8fx);           // setHitbox(16, 16)
    set_anm_state(172);        // anmSetMain(0, 172)
    spawn girl_volley();       // @GirlA01_at() async：子任务次帧首跑

    move_vel(0, 90deg, 0.8fx, EASE_LINEAR);   // moveVel(pi/2, 0.8)
    wait(60);
    var turn: angle = 22.5deg;                // moveVelTime(240, mode1, 0.3926991, 1.2)
    if mirror != 0 { turn = 157.5deg; }       // MF：pi - 0.3926991
    move_vel(240, turn, 1.2fx, EASE_QUAD_IN);
    loop { wait(1000); }       // GirlA01_240/260 空转，敌保持存活
}

// 源 MainSub00：t0..540 每 60 帧一对抗性镜像；t600 再补 5 只，共 25 只。
async sub wave() {
    wait(OPENING_BUFFER);
    for i in 0..10 {
        // 源 %RANDF2 * 32：各次创建独立取 [-32, 32)
        var off_l: fx = ((rand(65536) - 32768) as fx) / 1024fx;
        var off_r: fx = ((rand(65536) - 32768) as fx) / 1024fx;
        _ = spawn_enemy(-110fx + off_l, -32fx, 200, 0, 1000, 2, girl(0));
        _ = spawn_enemy(110fx + off_r, -32fx, 200, 0, 1000, 2, girl(1));
        wait(60);
    }
    _ = spawn_enemy(-150fx, -32fx, 200, 0, 1000, 2, girl(0));
    _ = spawn_enemy(150fx, -32fx, 200, 0, 1000, 2, girl(1));
    _ = spawn_enemy(0fx, -32fx, 200, 0, 1000, 2, girl(1));
    _ = spawn_enemy(-50fx, -32fx, 200, 0, 1000, 2, girl(0));
    _ = spawn_enemy(50fx, -32fx, 200, 0, 1000, 2, girl(1));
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
