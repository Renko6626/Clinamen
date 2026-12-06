// th17_s5_w05 · st05.ecl.txt MainSub04
// 源: 1067-1090 MainSub04; 803-809 GirlRedA03; 448-454 GirlBlueA03;
//     232-246 GirlA03; 248-296 GirlA03_at

const TH17_KUNAI: int = 496;   // 源 etSprite(0, 9, 10): type 9, color 10
const TIME_LIMIT: int = 3020;  // 120 帧练习缓冲 + 2900 帧练习预算

// 源 etEx type 2 (ANIM): 只保留 position -= 4*velocity 的出生反退（另一发用于 sh_dist）。
// 源 etEx type 4 (ACCEL): a=100, r=[-1.0f] 取紧邻分档裸值 (E/N .02, H .03, L .04),
// s=-999999 取效果进入时该弹自身角, 到期清零。固定向量沿发射角, 弹速每帧 +r。
xformdef GIRL_SHOT_ACCEL(r: fx) {
    @100 set_gravity(at_effect(r * cos($self_angle)), at_effect(r * sin($self_angle)));
    set_gravity(0fx, 0fx);
}

// 源 GirlA03 + GirlA03_at。源的两个协程在这里合并为单任务，逐帧对齐原时刻：
// t=0 为敌主任务首帧, t=61 首次 etOn (源 GirlA03_at 晚一帧 + wait(60)),
// 之后每 (120/44/22/22) 帧一次, 共 (1/10/20/30) 次; t=180 开始 moveVelTime。
async sub girl(state: int, mirror: int) {
    set_hurtbox(12.0fx);   // 源 24x24 方框取半边长
    set_hitbox(8.0fx);     // 源 16x16 方框取半边长
    set_anm_state(state);
    move_vel(0, 90deg, 1.0fx, EASE_LINEAR);   // 源 moveVel(pi/2, 1.0)

    var ways: int = 1;
    var times: int = 10;
    var period: int = 44;
    var accel: fx = 0.02fx;
    if global(GVAR_RANK) == RANK_EASY {
        times = 1;
        period = 120;
    }
    if global(GVAR_RANK) == RANK_HARD {
        times = 20;
        period = 22;
        accel = 0.03fx;
    }
    if global(GVAR_RANK) == RANK_LUNATIC {
        ways = 3;
        times = 30;
        period = 22;
        accel = 0.04fx;
    }
    var turn: angle = -22.5deg;
    if mirror != 0 { turn = 202.5deg; }   // 镜像: pi - 目标角

    wait(61);
    sh_reset(0);
    sh_sprite(0, TH17_KUNAI, 10);
    sh_aim(0, 1);
    sh_count(0, ways, 1);
    sh_angle(0, 0deg, 40deg);   // 源 etAngle(0, 0.0f, 0.6981317f)
    sh_speed(0, 0.5fx, 0fx);    // 源 etSpeed(0, 0.5f, 1.0f), M=1 只用首速
    sh_dist(0, -2.0fx);         // 出生反退 4*初速 = 2px
    sh_xform(0, GIRL_SHOT_ACCEL(accel));

    var t: int = 61;
    var next_fire: int = 61;
    var fired: int = 0;
    var turned: int = 0;
    loop {
        if fired < times && t == next_fire {
            sh_fire(0);
            fired = fired + 1;
            next_fire = next_fire + period;
        }
        if turned == 0 && t == 180 {
            move_vel(120, turn, 1.2fx, EASE_QUAD_IN);
            turned = 1;
        }
        wait(1);
        t = t + 1;
    }
}

// 源 MainSub04: E 60 组 x 33 帧, N/H/L 90 组 x 22 帧; 每组 F/MF 四个同批.
async sub wave_pattern() {
    wait(120);
    var groups: int = 90;
    var period: int = 22;
    if global(GVAR_RANK) == RANK_EASY {
        groups = 60;
        period = 33;
    }
    for g in 0..groups {
        _ = spawn_enemy(-64.0fx, -64.0fx, 200, 0, 1000, 2, girl(15, 0));
        _ = spawn_enemy(64.0fx, -64.0fx, 200, 0, 1000, 2, girl(15, 1));
        _ = spawn_enemy(-128.0fx, -64.0fx, 200, 0, 1000, 2, girl(10, 0));
        _ = spawn_enemy(128.0fx, -64.0fx, 200, 0, 1000, 2, girl(10, 1));
        wait(period);
    }
    loop { wait(1); }
}

// 独立导演: 免射、免体碰、无受击框, 只承载练习段计时.
async sub director() {
    set_hurtbox(0fx);
    set_enemy_flag(ENEMY_NO_BODY, 1);
    phase_begin(0, wave_pattern, TIME_LIMIT, 0);
    wait_spell();
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0.0fx, -40.0fx, 1, 0, 0, 0, director);
    loop { wait(1); }
}
