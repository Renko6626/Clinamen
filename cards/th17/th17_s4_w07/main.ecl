// TH17 v1.00b Stage 4 道中第 7 段：MainSub06 编队，含 Phantom03 / Phantom03_at。
// 源 st04.ecl.txt:1287-1308（编队）、1803-1823（Phantom03）、1825-1865（Phantom03_at）。
// 独立练习从 MainFront 的 MainSub06 同步调用起算：760 帧排程 + 140 帧尾部 = 900 帧段界，
// 其后源做 enmKillAll/etClear（本卡由段时限收尾，不额外清场）。120 帧练习缓冲在段内。

const TIME_LIMIT: int = 1020;
const OPENING_BUFFER: int = 120;

// 源 enmCreate("Phantom03", x, y, 280, 1000, 2)：HP 280、分数 1000、末参（道具/精灵变体）不映射。
const PHANTOM_HP: int = 280;
const PHANTOM_SCORE: int = 1000;
// 源 etSprite(0, 12, 2)：type 12 -> ARROWHEAD，色号 2（见 th17/bullet-types.md）。
const TH17_ARROWHEAD: int = 544;
const BULLET_COLOR: int = 2;
// 源 etSpeed(0, 0.8, 1.0)：M=1 只用首速 0.8。
const BULLET_SPEED0: fx = 0.8fx;

// Phantom03_at 的弹 EX：ANIM(2,a=1) 出生反退 4 帧速度（已批准反退保留，减速/无判定省略）；
// VELTIME(2097152,a=80,r=target,s=当前角) 沿各自环角线性加速到目标标量速。
xformdef PHANTOM03_BULLET(target: fx) {
    step_speed(target, 80 + 65536 * EASE_LINEAR);
}

// Phantom03_at（st04.ecl.txt:1825-1865）：固定方向环，路数/目标速按难度，随机基准角。
async sub phantom03_at() {
    var rank: int = global(GVAR_RANK);
    // 源 etCount(0, [-1], 1)：E14/N36/H42/L42 路，1 层。
    var n: int = 14;
    // 源 etEx(...2097152,80,-999999,[-1.0])：E1.5/N2.2/H2.6/L3.0。
    var target: fx = 1.5fx;
    // 源 diffI($A,1,1,1,3)：E/N/H 发 1 次，L 发 3 次。
    var rounds: int = 1;
    if rank == RANK_NORMAL { n = 36; target = 2.2fx; }
    if rank == RANK_HARD { n = 42; target = 2.6fx; }
    if rank == RANK_LUNATIC { n = 42; target = 3.0fx; rounds = 3; }

    sh_reset(0);
    sh_sprite(0, TH17_ARROWHEAD, BULLET_COLOR);  // etSprite(0, 12, 2)
    sh_ring(0, 1);
    sh_aim(0, 0);                                // etAim(0, 3)：固定方向环
    sh_count(0, n, 1);                           // etCount(0, N, 1)
    sh_speed(0, BULLET_SPEED0, 0fx);             // etSpeed(0, 0.8, 1.0)
    sh_dist(0, 0fx - 4fx * BULLET_SPEED0);       // ANIM 出生反退 4*初速
    sh_xform(0, PHANTOM03_BULLET(target));       // etEx VELTIME

    wait(10);
    for i in 0..rounds {
        // etAngle(0, %RANDRAD, 0)：每轮随机基准角；环对称，等价于整环相位随机。
        sh_angle(0, rand(65536) as angle, 0deg);
        sh_fire(0);                              // etOn(0)
        wait(60);
    }
}

// Phantom03（st04.ecl.txt:1803-1823）：28x28 受击、16x16 体碰按半边长取 14/8，无源免伤。
// 前 180 帧静止发环，t=180 起朝入射时自机方向 120 帧线性加速到 3px/帧并维持。
async sub phantom03() {
    // 源 anmSelect(2)/anmSetSprite(0,87)/dropExtra(1,1)：表现与掉落，练习卡省略。
    set_hurtbox(14fx);
    set_hitbox(8fx);
    move_vel(0, aim_player(), 0fx, EASE_LINEAR);   // moveVel(ANGLE_PLAYER, 0)
    wait(60);
    spawn phantom03_at();                          // @Phantom03_at() async
    wait(120);
    // moveVel(ANGLE_PLAYER, 0) 先锁当前角，再由 moveVelTime 只加速不改向。
    move_vel(0, aim_player(), 0fx, EASE_LINEAR);
    move_vel(120, aim_player(), 3fx, EASE_LINEAR); // moveVelTime(120, 0, ANGLE_PLAYER, 3.0)
    wait(180);
    loop { wait(1000); }
}

// 按源顺序逐敌两次 RANDF2（先 x 后 y）：x=base_x+U*32，y=base_y+U*32，U in [-1,1)。
sub spawn_phantom03(bx: fx, by: fx) {
    var ux: fx = ((rand(65536) - 32768) as fx) / 32768;
    var uy: fx = ((rand(65536) - 32768) as fx) / 32768;
    _ = spawn_enemy(bx + ux * 32fx, by + uy * 32fx, PHANTOM_HP, 0, PHANTOM_SCORE, 0, phantom03);
}

// 一对：先左（-|x|）后右（+|x|），各两次 RANDF2。
sub spawn_pair(ax: fx, y: fx) {
    spawn_phantom03(0fx - ax, y);   // 左：x = -|x| + U*32
    spawn_phantom03(ax, y);         // 右：x = +|x| + U*32
}

// MainSub06（st04.ecl.txt:1287-1308）：A=4 轮，每轮四对（左右各一），
// 对间 wait 50/50/50，轮尾 wait 40，单轮 190 帧，四轮 760 帧。
// 每轮四对的 (|x|, y)：(-140,96)(-80,112)(-30,128)(-160,144)。
async sub wave_director() {
    wait(OPENING_BUFFER);
    for round in 0..4 {
        spawn_pair(140fx, 96fx);  wait(50);
        spawn_pair(80fx, 112fx);  wait(50);
        spawn_pair(30fx, 128fx);  wait(50);
        spawn_pair(160fx, 144fx); wait(40);
    }
}

async sub control() {
    set_invuln(65535);
    set_enemy_flag(ENEMY_NO_BODY, 1);
    phase_begin(0, wave_director, TIME_LIMIT, 0);
    wait_spell();
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0fx, 0fx, 1000, 0, 0, 0, control);
    loop { wait(600); }
}
