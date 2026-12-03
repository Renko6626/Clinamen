// TH17 v1.00b Stage 1 道中第 6 波：st01 MainSub05 / MainSub05b。
// 源 MainSub05：wait(100) 后主调度左列 8 对妖精、async MainSub05b 并发右列 8 对，再等 290。
// 精灵 GirlA01：下移 30 帧 → moveVelTime(120, quad-in) 转向/加速；N/H/L 同步进入 GirlA01_at。
// Easy 不进入攻击子程序（源 !NHL 保护）。源 t=630 后 stage main 做 enmKillAll/etClear。

const TIME_LIMIT: int = 750;      // 源窗 630 + 120 开场缓冲
const OPENING_BUFFER: int = 120;

// 目标弹形词表：源 etSprite type 4（半径 4）→ BALL；原色号 6。
const TH18_BALL: int = 416;
const BULLET_COLOR: int = 6;

const FAIRY_HP: int = 120;        // enmCreate 的 life

// 左右两列在 x 上对称；红在外、蓝在内。镜像列把绝对运动角折到左下方。
sub spawn_left_pair() {
    _ = spawn_enemy(-120fx, -32fx, FAIRY_HP, 0, 0, 0, fairy(45deg));
    _ = spawn_enemy(-56fx, -32fx, FAIRY_HP, 0, 0, 0, fairy(45deg));
}
sub spawn_right_pair() {
    _ = spawn_enemy(120fx, -32fx, FAIRY_HP, 0, 0, 0, fairy(135deg));
    _ = spawn_enemy(56fx, -32fx, FAIRY_HP, 0, 0, 0, fairy(135deg));
}

// 源 GirlA01_at：每档不同的首发延迟、路数与速度；N 档 1/3 概率发射。
// 采样次数保持与源一致：N 抽一次 rand(60) 再抽一次 rand(3)；H/L 仅第一次（源 || 短路）。
sub attack() {
    var rank: int = global(GVAR_RANK);
    var delay: int = 0;
    var ways: int = 1;
    var speed: fx = 1.5fx;
    if rank == RANK_NORMAL {
        delay = 160 + rand(60);
    } else if rank == RANK_HARD {
        delay = 40 + rand(60);
        speed = 3fx;
    } else {
        delay = 1 + rand(60);          // Lunatic：!LO 取 L 分支
        ways = 3;
        speed = 4fx;
    }
    wait(delay);

    // etNew / etAim(0) / etSprite(4,6) / etCount / etAngle(0,pi/6) / etSpeed / etEx(ANIM)
    sh_reset(0);
    sh_aim(0, 1);                       // mode 0：自机狙扇形
    sh_sprite(0, TH18_BALL, BULLET_COLOR);
    sh_ring(0, 0);
    sh_count(0, ways, 1);
    sh_angle(0, 0deg, 30deg);           // 基准 0 + 相邻路 π/6
    sh_speed(0, speed, 0fx);            // 单层只用首速
    sh_dist(0, 0fx - 4fx * speed);      // 已核 ANIM 出生反退 position -= 4*velocity

    if rank == RANK_NORMAL {
        if rand(3) == 0 { sh_fire(0); } // 源 unless(DIFF>=2 || RAND%3==0)
        wait(30);
    } else if rank == RANK_HARD {
        sh_fire(0);
        wait(30);
    } else {
        for i in 0..3 {                 // diffI 的 $A=3
            sh_fire(0);
            wait(60);
        }
    }
}

async sub fairy(move_angle: angle) {
    set_hurtbox(12fx);                  // setHurtbox(24,24) 内切圆半边长
    set_hitbox(8fx);                    // setHitbox(16,16) 内切圆半边长
    move_vel(0, 90deg, 1fx, EASE_LINEAR);        // moveVel(pi/2, 1.0)
    wait(30);
    move_vel(120, move_angle, 1.5fx, EASE_QUAD_IN); // moveVelTime(120, mode1, angle, 1.5)
    if global(GVAR_RANK) >= RANK_NORMAL {
        attack();                       // 源 !NHL @GirlA01_at()
    }
    loop { wait(1000); }                // 源 GirlA01_236 存活循环
}

async sub right_group() {
    for i in 0..8 {
        spawn_right_pair();
        wait(30);
    }
}

async sub pattern() {
    wait(OPENING_BUFFER);
    wait(100);                          // 源 MainSub05 起始 wait(100)
    spawn right_group();                // 源 @MainSub05b() async
    for i in 0..8 {
        spawn_left_pair();
        wait(30);
    }
    wait(290);
    // 源 MainSub05 return 后由 stage main 做 enmKillAll/etClear，属波次→下一段的交接清场；
    // 按统一口径省略交接清场，改由本段的 phase 边界（计时到期自动清弹）收尾，不接下一段。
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
