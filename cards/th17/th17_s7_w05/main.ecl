// TH17 v1.00b Extra 道中 MainSub04（st07.ecl.txt:1057-1077）与异步 MainSub04b
// （1079-1098），闭包 Cir01（49-65）/ Cir01_at（67-88）。
// 右线 enmCreate(+224)，左线 enmCreateM(-224, 镜像)；两线各 30 + 1 + 20 = 51 只，
// 每 14 帧一只，第 421 帧（源相对）双生，合计 102 只。源无血线或超时，
// 700 帧排程 + 560 帧尾为练习预算。动物灵、掉落、ANM、音效按批准口径省略；
// 真实敌保留 320 HP、源受击窗口与自身移动／发射任务。

const TIME_LIMIT: int = 1380;      // 120 帧练习缓冲 + 700 排程 + 560 尾
const OPENING_BUFFER: int = 120;
const ENEMY_HP: int = 320;         // enmCreate 的整数生命
const SPAWN_X: fx = 224fx;

// etSprite(0, 8, 2): TH17 type 8 RICE，行基址 480，色 2。
const TH17_RICE: int = 480;
const BULLET_COLOR: int = 2;

// Cir01_at (67-88)：wait(20) 后配置一次固定向单发，然后每 15 帧把基角重设为
// %RANDRAD（整圆随机）再 etOn；$A=60 经 check-first 的 if($A--) 共发 60 波。
// N=M=1 时 etSpeed 只取首速 2.5，etAngle 的 3° 层步长不参与。
// etEx type 2 a=1：出生沿真实弹角反退 4*2.5 = 10px，其余出生动画省略。
async sub cir01_fire(mirror: int) {
    wait(20);
    sh_reset(0);
    sh_sprite(0, TH17_RICE, BULLET_COLOR);
    sh_aim(0, 0);                  // etAim(0,1)：固定方向，无自机角
    sh_ring(0, 0);
    sh_count(0, 1, 1);             // etCount(0,1,1)
    sh_angle(0, 0deg, 3deg);       // etAngle(0,0.0,0.05235988)，M=1 不用步长
    sh_speed(0, 2.5fx, 0fx);       // etSpeed(0,2.5,1.0)，M=1 只用首速
    sh_dist(0, -10fx);             // ANIM a=1 出生反退
    for i in 0..60 {
        var a: angle = rand(65536) as angle;
        if mirror != 0 { a = 180deg - a; }   // enmCreateM：角度过 y 轴镜像
        sh_angle(0, a, 0deg);
        sh_fire(0);
        wait(15);
    }
}

// Cir01 (49-65)：28x28 受击、16x16 体碰按内切圆取半边长；无 setInvuln/flagSet，
// 保留真实受击。moveVel(2.7488935 + %RANDF2*0.17453292, 1.0) = 157.5°±10°。
// 源 goto 循环遇 wait(1000) 永不返回，delete 不可达。
async sub cir01(mirror: int) {
    set_hurtbox(14fx);
    set_hitbox(8fx);
    var u: fx = ((rand(65536) - 32768) as fx) / 32768;   // %RANDF2 in [-1,1)
    var dir: angle = 28672bam + (((u * 1820fx) as int) as angle);
    if mirror != 0 { dir = 180deg - dir; }
    move_vel(0, dir, 1fx, EASE_LINEAR);
    spawn cir01_fire(mirror);      // @Cir01_at() async
    wait(60);
    loop { wait(1000); }
}

// enmCreate(M)(name,x,y,320,1000,drop)：y = 32 + %RANDF2*64，掉落参数省略。
sub spawn_cir(x: fx, mirror: int) {
    var u: fx = ((rand(65536) - 32768) as fx) / 32768;
    _ = spawn_enemy(x, 32fx + u * 64fx, ENEMY_HP, 0, 1000, 0, cir01(mirror));
}

// MainSub04b (1079-1098)：左侧镜像线，比右侧异步子任务晚一帧首跑。
async sub left_line() {
    for i in 0..30 { spawn_cir(-SPAWN_X, 1); wait(14); }
    spawn_cir(-SPAWN_X, 1);        // 源第 31 只（末参 30，属掉落）
    for j in 0..20 { spawn_cir(-SPAWN_X, 1); wait(14); }
}

// MainSub04 (1057-1077)：先起左侧异步，再立刻进入右侧 A=30 循环。
// goto 先跳到计数检查，因此首只立即创建；A 段结束后补 1 只，再进 B=20 段。
async sub right_line() {
    spawn left_line();
    for i in 0..30 { spawn_cir(SPAWN_X, 0); wait(14); }
    spawn_cir(SPAWN_X, 0);         // 源第 31 只（末参 19，属掉落）
    for j in 0..20 { spawn_cir(SPAWN_X, 0); wait(14); }
}

async sub pattern() {
    wait(OPENING_BUFFER);
    spawn right_line();
    loop { wait(600); }
}

// 导演：独立免伤、无体碰、不发弹，只以练习时限结段。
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
