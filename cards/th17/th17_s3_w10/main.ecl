// TH17 v1.00b Stage 3 道中 第 10 波：st03.ecl.txt:1102-1131 MainSub06c/MainSub06d
// + Phantom01 (1289-1305) + Phantom01_at (1307-1364).
// 源 MainSub06c 同步 400 帧（左 19 只 + 尾 1 只，间隔 20）；同帧 @MainSub06d() async
// 右 20 只 + 尾 1 只、420 帧。卡帧 = 源帧 + 120 开场缓冲（启动偏移另计）；右列异步
// 任务按引擎惯例下一帧首跑，尾敌不随左列返回被截断。动物灵/掉落/anm 省略；F/MF 镜像
// 只折叠该实体自身的绝对运动角，实时自机角不镜像。

const TIME_LIMIT: int = 1170;
const OPENING_BUFFER: int = 120;

const TH17_BALL: int = 416;   // etSprite(0,4,4)：type 4 基础半径 4，原色 4
const ENEMY_HP: int = 120;    // enmCreateF/MF 的 life

// 源 etEx(WAIT 60) + VELTIME(a=80, r=2.5/4/5/5, s<=-999990 取当前角)：
// 出生后 60 帧保持 0.2 速直飞，随后 80 帧线性加到目标标量速。
xformdef PHANTOM_ACCEL(target: fx) {
    wait(60);
    step_speed(target, 80);
}

// Phantom01_at (1307-1364)：首发等待 60/60/10/10，diffI($A,3,3,8,20) 组；
// 每组 3 发、每发前 wait(1)、先 etAngle(ANGLE_PLAYER, 10°) 再 etOn；
// 组末等待 60/60/35/20。Easy 每轮按 RAND%3 决定是否整组跳过（跳过不等待）。
async sub phantom_fire() {
    var rank: int = global(GVAR_RANK);
    var rounds: int = 3;                 // diffI($A, 3,3,8,20)
    if rank == RANK_HARD { rounds = 8; }
    if rank == RANK_LUNATIC { rounds = 20; }
    var first: int = 60;                 // !E60 !N60 !H10 !LO10
    var group: int = 60;                 // !E60 !N60 !H35 !LO20
    if rank == RANK_HARD { first = 10; group = 35; }
    if rank == RANK_LUNATIC { first = 10; group = 20; }
    var target: fx = 2.5fx;              // !E !N 4.0 !H !LO 5.0
    if rank == RANK_NORMAL { target = 4fx; }
    if rank >= RANK_HARD { target = 5fx; }

    sh_reset(0);                         // etNew(0)
    sh_sprite(0, TH17_BALL, 4);          // etSprite(0,4,4)
    sh_aim(0, 1);                        // etAim(0,1)：每发按当帧自机角
    sh_ring(0, 0);
    sh_count(0, 1, 1);                   // etCount(0,1,1)
    sh_angle(0, 0deg, 0deg);             // 单路扇形，正中即基准角
    sh_speed(0, 0.2fx, 0fx);             // etSpeed(0,0.2,1.0)：单层只用首速
    sh_dist(0, 0fx - 0.8fx);             // ANIM(a=1)：沿弹角反退 4×0.2
    sh_xform(0, PHANTOM_ACCEL(target));

    wait(first);
    for i in 0..rounds {
        var fire_group: int = 1;
        if rank < RANK_NORMAL {          // unless(DIFF!=0 || RAND%3==0) goto 下轮
            fire_group = 0;
            if rand(3) == 0 { fire_group = 1; }
        }
        if fire_group == 1 {
            for b in 0..3 {              // $B=3：先 wait(1) 再按当前自机角发射
                wait(1);
                sh_fire(0);
            }
            wait(group);
        }
    }
}

// Phantom01 (1289-1305)：28/16 方框按内切圆取半边长；moveVel(pi/4,1) 后
// moveVelTime(120,mode0,0.0,4.0)。MF 镜像把绝对运动角折成 pi-theta。
// 发射子程序 async 启动；主任务在源 wait(180) 后无限等待，退场由出界回收。
async sub phantom(mirror: int) {
    set_hurtbox(14fx);                   // setHurtbox(28,28)
    set_hitbox(8fx);                     // setHitbox(16,16)
    var a0: angle = 45deg;               // moveVel(0.7853982, 1.0)
    var a1: angle = 0deg;                // moveVelTime(..., 0.0, 4.0)
    if mirror != 0 { a0 = 135deg; a1 = 180deg; }
    move_vel(0, a0, 1fx, EASE_LINEAR);
    move_vel(120, a1, 4fx, EASE_LINEAR);
    spawn phantom_fire();                // @Phantom01_at() async
    wait(180);
    loop { wait(1000); }                 // Phantom01_284 无限等待
}

// enmCreateF/MF("Phantom01", ±216, 32 + RANDF2*32, 120, 1000, 1)：
// RANDF2 取 [-1,1)；尾敌仅掉落参数 33 不同，掉落省略。
sub spawn_phantom(x: fx, mirror: int) {
    var u: fx = ((rand(65536) - 32768) as fx) / 32768;   // %RANDF2
    _ = spawn_enemy(x, 32fx + u * 32fx, ENEMY_HP, 0, 1000, 0, phantom(mirror));
}

// st03:1102-1116 MainSub06c：$A=19，t0..360 每 20 帧一只，t380 尾敌，wait20。
sub wave_left() {
    for i in 0..19 {
        spawn_phantom(-216fx, 0);
        wait(20);
    }
    spawn_phantom(-216fx, 0);
    wait(20);
}

// st03:1118-1131 MainSub06d：$A=20，t0..380 每 20 帧一只，t400 尾敌，wait20。
async sub wave_right() {
    for i in 0..20 {
        spawn_phantom(216fx, 1);
        wait(20);
    }
    spawn_phantom(216fx, 1);
    wait(20);
}

async sub pattern() {
    wait(OPENING_BUFFER);
    spawn wave_right();                  // 源 @MainSub06d() async，晚一帧首跑
    wave_left();                         // 源 MainSub06c 同步 400 帧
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
