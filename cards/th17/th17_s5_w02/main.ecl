// TH17 v1.00b Stage 5 MainSub01 (st05.ecl.txt:965-990) + GirlB01 (298-316)
// + GirlB01_at (318-365).
// 8 组，每组右侧 enmCreateM(+224, 镜像) -> wait 44 -> 左侧 enmCreate(-224, 非镜像)
// -> wait 44。第 4 组仅掉落参数 22/21 不同，动物灵与掉落按已批准范围省略，组间无差异。
const TIME_LIMIT: int = 2220;
const OPENING_BUFFER: int = 120;
const ENEMY_HP: int = 500;

// etSprite(0, 6, 4)：TH17 type 6 RING_BALL，行基址 448，色 4。
const TH17_RING_BALL: int = 448;

// moveVel(0.19634955 rad, 1.5) = 11.25deg；moveVelTime(120,1,0.0,0.5) 目标 0deg。
const MOVE_BAM: int = 2048;

// GirlB01_at：wait(44) 后配置一次自机狙扇形，每轮 etOn 后按难度等待。
// etEx type2(a=1) 保留出生反退 4*speed；etEx type1 SPEEDUP 属出生表现，省略。
async sub girl_fire() {
    var rank: int = global(GVAR_RANK);
    var n: int = 3;               // etCount(0,[-1],1)：E/N 3，H/L 5
    var speed: fx = 1.8fx;        // etSpeed(0,[-1],1.0)：L 2.2
    var rounds: int = 1;          // diffI($A,1,10,20,30)
    var gap: int = 66;            // wait([-1])：66/66/44/33
    if rank >= RANK_NORMAL { rounds = 10; }
    if rank >= RANK_HARD { n = 5; rounds = 20; gap = 44; }
    if rank >= RANK_LUNATIC { speed = 2.2fx; rounds = 30; gap = 33; }

    wait(44);
    sh_reset(0);
    sh_sprite(0, TH17_RING_BALL, 4);
    sh_aim(0, 1);                 // etAim(0,0)：自机狙扇
    sh_ring(0, 0);
    sh_count(0, n, 1);
    sh_angle(0, 0deg, 5deg);      // etAngle(0,0.0,0.08726646)
    sh_speed(0, speed, 0fx);      // M=1 只用首速
    sh_dist(0, -4fx * speed);     // ANIM a=1 出生反退 4*velocity
    for i in 0..rounds {
        sh_fire(0);               // etOn(0)
        wait(gap);
    }
}

// GirlB01：32/24 方框取半边长；11.25deg 进场，120 帧后转 0deg 减速至 0.5。
// 源无 setInvuln，无 ANM/dropExtra（表现与掉落省略）。
async sub girl_b01(mirror: int) {
    set_hurtbox(16fx);            // setHurtbox(32,32)
    set_hitbox(12fx);             // setHitbox(24,24)

    var a: angle = MOVE_BAM as angle;
    if mirror != 0 { a = 180deg - a; }      // enmCreateM：x 速度镜像
    move_vel(0, a, 1.5fx, EASE_LINEAR);     // moveVel(0.19634955,1.5)

    spawn girl_fire();            // @GirlB01_at() async
    wait(120);                    // wait(120)
    var t: angle = 0deg;
    if mirror != 0 { t = 180deg - t; }
    move_vel(120, t, 0.5fx, EASE_QUAD_IN);  // moveVelTime(120,1,0.0,0.5)
    loop { wait(1000); }          // GirlB01_308/328：无限等待，不主动 delete
}

sub spawn_girl(x: fx, y: fx, mirror: int) {
    // enmCreate/M(name,x,y,500,1000,drop)：drop 参数省略
    _ = spawn_enemy(x, y, ENEMY_HP, 0, 1000, 0, girl_b01(mirror));
}

// MainSub01：$B=8，每轮 A++；A==4 的掉落差异省略，所有组同为第二参数 2。
async sub pattern() {
    wait(OPENING_BUFFER);
    for g in 0..8 {
        var ur: fx = ((rand(65536) - 32768) as fx) / 32768;   // %RANDF2
        spawn_girl(224fx, 96fx + ur * 64fx, 1);
        wait(44);
        var ul: fx = ((rand(65536) - 32768) as fx) / 32768;   // 独立随机高度
        spawn_girl(-224fx, 96fx + ul * 64fx, 0);
        wait(44);
    }
    loop { wait(600); }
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
