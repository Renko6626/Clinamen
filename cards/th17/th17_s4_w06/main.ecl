// TH17 v1.00b Stage 4 道中第 6 波：st04 MainSub05 / MainSub05b / Phantom02 / Phantom02_at。
// MainSub05：A=4 轮，每轮 4 对（±140/96、±80/112、±30/128、±160/144），每对后 wait(50)，共 32 只。
// MainSub05b async：源时刻 400、800 在 (0,64) 各生成一只中心敌。
// Phantom02：wait(60) 后启动 Phantom02_at，静止到 t=240，再 moveVelTime 线性加速 0→1 朝自机。
// Phantom02_at：etAim(0,3) 固定方向整周环，每轮 etAngle(%RANDRAD) 重抽基角。
const TIME_LIMIT: int = 2120;       // 120 练习缓冲 + 2000 源窗预算
const OPENING_BUFFER: int = 120;
const PHANTOM_HP: int = 280;        // enmCreate 的 life
const TH17_ARROWHEAD: int = 544;    // 源 etSprite(0,12,4)：type 12 箭头
const BULLET_COLOR: int = 4;

// 源 enmCreate 的 x/y 各取一次 %RANDF2（[-1,1)），先左后右。
sub spawn_pair(xl: fx, xr: fx, y: fx) {
    var rx: fx = (rand(65536) - 32768) as fx / 32768;
    var ry: fx = (rand(65536) - 32768) as fx / 32768;
    _ = spawn_enemy(xl + 32fx * rx, y + 32fx * ry, PHANTOM_HP, 0, 1000, 0, phantom02());
    rx = (rand(65536) - 32768) as fx / 32768;
    ry = (rand(65536) - 32768) as fx / 32768;
    _ = spawn_enemy(xr + 32fx * rx, y + 32fx * ry, PHANTOM_HP, 0, 1000, 0, phantom02());
}

// Phantom02_at 1709-1757：etCount N=8(E)/20(NHL)，etSpeed 1.0/1.8/2.1/2.5，
// diffI($A,3,3,5,6) 次实发，轮间隔 140/140/90/70。
async sub phantom02_at() {
    var rank: int = global(GVAR_RANK);
    var ways: int = 8;
    var speed: fx = 1.0fx;
    var shots: int = 3;
    var gap: int = 140;
    if rank >= RANK_NORMAL {
        ways = 20;
        speed = 1.8fx;
    }
    if rank == RANK_HARD {
        speed = 2.1fx;
        shots = 5;
        gap = 90;
    }
    if rank == RANK_LUNATIC {
        speed = 2.5fx;
        shots = 6;
        gap = 70;
    }
    sh_reset(0);                    // etNew(0)
    sh_sprite(0, TH17_ARROWHEAD, BULLET_COLOR);
    sh_aim(0, 0);                   // mode 3：固定方向环，不叠加自机角
    sh_ring(0, 1);
    sh_count(0, ways, 1);           // etCount(0,[-1],1)
    sh_speed(0, speed, 0fx);        // M=1 只用首速
    wait(10);
    for i in 0..shots {             // goto 652 / if($A--) goto 504
        var base: angle = (rand(65536) - 32768) as angle;   // etAngle(0,%RANDRAD,0)
        sh_angle(0, base, 0deg);
        sh_fire(0);                 // etOn(0)
        wait(gap);
    }
    // 源 etEx(0,0,2,1,-999999,…) type1 SPEEDUP 只加速度表现，按已批准省略。
}

// Phantom02 1687-1707。源无 setInvuln；主任务不返回。
async sub phantom02() {
    set_hurtbox(14fx);              // setHurtbox(28,28) 半边长
    set_hitbox(8fx);                // setHitbox(16,16) 半边长
    move_vel(0, aim_player(), 0fx, EASE_LINEAR);        // moveVel(ANGLE_PLAYER, 0)
    wait(60);
    spawn phantom02_at();                               // @Phantom02_at() async
    wait(180);
    move_vel(0, aim_player(), 0fx, EASE_LINEAR);        // moveVel(ANGLE_PLAYER, 0)
    move_vel(120, aim_player(), 1fx, EASE_LINEAR);      // moveVelTime(120, 0, ANGLE_PLAYER, 1.0)
    wait(180);
    loop { wait(1000); }                                // 源 wait(1000) 循环
}

// MainSub05b 1278-1285：源时刻 400/800 各一只中心敌。
async sub center_group() {
    wait(400);
    _ = spawn_enemy(0fx, 64fx, PHANTOM_HP, 0, 1000, 0, phantom02());
    wait(400);
    _ = spawn_enemy(0fx, 64fx, PHANTOM_HP, 0, 1000, 0, phantom02());
}

// MainSub05 1254-1276：go-to 循环体执行 4 次，每次 4 对 + 4×wait(50)。
async sub pattern() {
    wait(OPENING_BUFFER);
    spawn center_group();           // 源 @MainSub05b() async，与主时间线同点起算
    for round in 0..4 {
        spawn_pair(-140fx, 140fx, 96fx);
        wait(50);
        spawn_pair(-80fx, 80fx, 112fx);
        wait(50);
        spawn_pair(-30fx, 30fx, 128fx);
        wait(50);
        spawn_pair(-160fx, 160fx, 144fx);
        wait(50);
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
