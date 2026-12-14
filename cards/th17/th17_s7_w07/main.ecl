// TH17 v1.00b Extra 道中 MainSub06。
// 源：st07.ecl.txt:1115-1130 MainSub06；534-556 GirlC01；558-583 GirlC01_at。
// 卡帧 = 源排程帧 + 120 开场缓冲（只加一次）；两批敌在同一缓冲后按源 t0/t240 创建，主任务次帧首跑。
// 掉落、ANM、动物灵按批准口径省略；真实发射敌保留源 HP、受击窗口和自身移动/发射任务。

const TIME_LIMIT: int = 1360;        // 120 缓冲 + 源前奏 0 + 段内 1240
const OPENING_BUFFER: int = 120;
const GIRL_HP: int = 2000;           // enmCreate 的整数生命
const GIRL_SCORE: int = 1000;

// etSprite(0, 33, 1): TH17 type 33 GLOW_BALL，色 1，基础半径 12。
const TH17_GLOW_BALL: int = 880;
const BULLET_COLOR: int = 1;

// 源每波 %A += 3.883222 rad（约 222.493°），以 BAM 整数累加。
const ANGLE_STEP: int = 40503;

// 源 etExSet(0,1,0,8,240,...) ANGLE_ACCEL a=240、r=0、s=±0.3°/frame：转 240 帧后置零。
xformdef ROTATE(rate: angle) {
    @240 set_ang_vel(rate);
    set_ang_vel(0deg);
}

// GirlC01_at (558-583)。%RANDRAD 为 [-π,π) 随机角；$B=80 波，每波同角发两颗。
async sub girl_at() {
    wait(60);
    sh_reset(0);                                 // etNew(0)
    sh_sprite(0, TH17_GLOW_BALL, BULLET_COLOR);  // etSprite(0,33,1)
    sh_ring(0, 1);                               // etAim(0,3)：固定向环
    sh_aim(0, 0);
    sh_count(0, 1, 1);                           // etCount(0,1,1)
    sh_speed(0, 1fx, 1.5fx);                     // etSpeed(0,1.0,1.5)，M=1 只用首速
    sh_dist(0, -4fx);                            // etEx ANIM a=1：出生位置沿弹角反退 4×初速
    var a: angle = (rand(65536) - 32768) as angle;  // %RANDRAD
    for i in 0..80 {
        a = a + (ANGLE_STEP as angle);
        sh_angle(0, a, 0deg);
        sh_xform(0, ROTATE(0.3deg));             // ANGLE_ACCEL s=+0.3°/frame
        sh_fire(0);
        sh_xform(0, ROTATE(-0.3deg));            // ANGLE_ACCEL s=-0.3°/frame
        sh_fire(0);
        wait(8);
    }
}

// GirlC01 (534-556)。enmCreate 的相对坐标为父 FINAL + 源值；源无无敌窗口，不加保护。
async sub girl() {
    set_hurtbox(16fx);                           // setHurtbox(32,32) 的半边长
    set_hitbox(12fx);                            // setHitbox(24,24) 的半边长
    move_vel(0, 90deg, 2fx, EASE_LINEAR);        // moveVel(π/2, 2.0)
    move_vel(80, 90deg, 0.2fx, EASE_QUAD_IN);    // moveVelTime(80,1,π/2,0.2)
    spawn girl_at();                             // @GirlC01_at() async
    wait(300);
    move_vel(80, 90deg, 0.2fx, EASE_QUAD_IN);    // moveVelTime(80,1,π/2,0.2)
    wait(300);
    move_vel(80, 90deg, 1.4fx, EASE_QUAD_IN);    // moveVelTime(80,1,π/2,1.4)
    loop { wait(1000); }                         // 源 goto 无限 wait(1000)，delete 不可达
}

// MainSub06 (1115-1130)：t0 两只 (-64,-48)/(64,-48)，t240 同位置两只。
// 源 %F0 的 ±1 在本调用闭包内无消费者，不传槽。
async sub pattern() {
    wait(OPENING_BUFFER - 1);                    // 缓冲后创建；实际首帧含外壳启动偏移，见 report
    _ = spawn_enemy(-64fx, -48fx, GIRL_HP, 0, GIRL_SCORE, 0, girl);
    _ = spawn_enemy(64fx, -48fx, GIRL_HP, 0, GIRL_SCORE, 0, girl);
    wait(120);
    wait(120);
    _ = spawn_enemy(-64fx, -48fx, GIRL_HP, 0, GIRL_SCORE, 0, girl);
    _ = spawn_enemy(64fx, -48fx, GIRL_HP, 0, GIRL_SCORE, 0, girl);
    wait(120);
    wait(120);
}

// 免伤、无体碰、不发弹的计时导演；道中没有独立血线，按练习时限结束。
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
