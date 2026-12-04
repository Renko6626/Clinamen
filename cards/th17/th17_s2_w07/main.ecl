// TH17 v1.00b Stage 2 道中：中 Boss 提前击破后的奖励编队。
// 源：st02.ecl.txt:1139-1144 (MainSub05) 创建两只 GirlC02；
//     562-583 (GirlC02) 本体运动，585-600 (GirlC02_at) 子敌排程；
//     1651-1669 (Phantom02b) 子敌运动，1671-1702 (Phantom02b_at) 子敌发弹。
// 完整奖励编队口径：独立卡固定为两只父敌，不复原原生 F 门（Boss 占槽则略过）。
// 动物灵与道具掉落按本作批准省略；ANM/音效为表现，省略。

const TIME_LIMIT: int = 2520;     // 120 开场缓冲 + 2400 练习预算
const OPENING_BUFFER: int = 120;

const TH17_BALL: int = 416;       // source etSprite type 4（半径 4）
const BULLET_COLOR: int = 13;     // source etSprite color 13

// Phantom02b_at 弹 EX：type2 ANIM(a=1) 出生反退 4 帧由 fire 出弹点 -0.8 承担；
// WAIT 60 帧后 VELTIME 80 帧把标量速 0.2 线性升到 2.0，保持当前角（s=-999999）。
xformdef PHANTOM02B_BULLET() {
    wait(60);
    step_speed(2fx, 80 + 65536 * EASE_LINEAR);
}

// st02:1651-1669 Phantom02b 本体。
// moveEllipseRel(RANDRAD, 0.034906585, 10, 0, %ABS_ANGLE, 0) 先于 moveVel 调用，
// 轴取新生敌默认 ABS 角 0；s=0 时 REL 偏移 = (0, 10*sin(theta))，为纵向正弦摆动。
// moveVel(%ANGLE_PLAYER,0) + moveVelTime(160,3,%ANGLE_PLAYER,1.2)：ABS 沿自机方向
// 四次入增速 0 -> 1.2。两层手动合成（目标无敌 REL 层），每帧写合成位移。
async sub phantom02b_main() {
    set_hurtbox(14fx);   // setHurtbox(28,28) 内切圆半径
    set_hitbox(8fx);     // setHitbox(16,16)
    var base_x: fx = $self_x;
    var base_y: fx = $self_y;
    var theta: angle = (rand(65536) - 32768) as angle; // %RANDRAD, [-pi, pi)
    var aim: angle = aim_player();                     // %ANGLE_PLAYER
    // 椭圆设置当下即合成初始位置（不先加 omega）。
    move_to(0, base_x, base_y + 10fx * sin(theta), EASE_LINEAR);
    spawn phantom02b_gun();            // @Phantom02b_at() async
    var drift: fx = 0fx;
    var k: int = 0;
    loop {
        k = k + 1;
        theta = theta + 2deg;          // omega 0.034906585 rad/帧
        var v: fx = 1.2fx;
        if k <= 160 {
            var u: fx = (k as fx) / 160fx;
            v = 1.2fx * u * u * u * u; // moveVelTime mode3 = 四次入，0 -> 1.2
        }
        drift = drift + v;
        var tx: fx = base_x + drift * cos(aim);
        var ty: fx = base_y + drift * sin(aim) + 10fx * sin(theta);
        move_vel_xy(0, tx - $self_x, ty - $self_y, EASE_LINEAR);
        wait(1);
    }
}

// st02:1671-1702 Phantom02b_at。etAim(0,1)+etCount(0,1,1)：固定方向单发，
// 每轮 etAngle 取一次 %RANDRAD（绝对随机角，非自机狙）。轮数 2/10/14/18，
// 间隔 60/20/20/10（E/N/H/L）。首发即时，之后每 interval 一发。
async sub phantom02b_gun() {
    var rank: int = global(GVAR_RANK);
    var rounds: int = 10;      // N
    var interval: int = 20;
    if rank == RANK_EASY { rounds = 2; interval = 60; }
    if rank == RANK_HARD { rounds = 14; interval = 20; }
    if rank == RANK_LUNATIC { rounds = 18; interval = 10; }
    for i in 0..rounds {
        var a: angle = (rand(65536) - 32768) as angle;   // %RANDRAD 每次重采
        _ = fire(TH17_BALL, BULLET_COLOR,
                 $self_x - 0.8fx * cos(a), $self_y - 0.8fx * sin(a),
                 0.2fx, a, PHANTOM02B_BULLET, none);
        wait(interval);
    }
}

// st02:585-600 GirlC02_at。wait80 后每次生 4 只 Phantom02b（相对父本体
// (±16,32)/(±48,-32)，HP300），每次间隔 160 帧。E 一轮，N/H/L 三轮。
// 源 enmCreate(opcode 300) 是相对创建：取该母当帧 FINAL 位置再加偏移。
// 父被击破时本任务随 owner 门禁清杀，后续轮次自然停止。
async sub girl_c02_at() {
    var rank: int = global(GVAR_RANK);
    var rounds: int = 3;
    if rank == RANK_EASY { rounds = 1; }
    wait(80);
    for i in 0..rounds {
        var px: fx = $self_x;
        var py: fx = $self_y;
        _ = spawn_enemy(px + 16fx, py + 32fx, 300, 0, 1000, 0, phantom02b_main);
        _ = spawn_enemy(px - 16fx, py + 32fx, 300, 0, 1000, 0, phantom02b_main);
        _ = spawn_enemy(px + 48fx, py - 32fx, 300, 0, 1000, 0, phantom02b_main);
        _ = spawn_enemy(px - 48fx, py - 32fx, 300, 0, 1000, 0, phantom02b_main);
        wait(160);
    }
}

// st02:562-583 GirlC02 本体。moveVel(pi/2,3) 下行，80 帧二次入减速到 0；
// 300 帧后 moveVel(-pi/2,0) 取向上速度 0，再 moveVelTime(80,1,+pi/2,0.2)
// 插值转向下 0.2（角度 -pi/2 -> +pi/2，不可写成上撤）。之后保持存活。
async sub girl_c02() {
    set_hurtbox(16fx);   // setHurtbox(32,32) 内切圆半径
    set_hitbox(12fx);    // setHitbox(24,24)
    move_vel(0, 90deg, 3fx, EASE_LINEAR);       // moveVel(1.5707964, 3.0)
    move_vel(80, 90deg, 0fx, EASE_QUAD_IN);     // moveVelTime(80,1,1.5707964,0)
    spawn girl_c02_at();                         // @GirlC02_at() async
    wait(300);
    move_vel(0, -90deg, 0fx, EASE_LINEAR);       // moveVel(-1.5707964, 0)
    move_vel(80, 90deg, 0.2fx, EASE_QUAD_IN);    // moveVelTime(80,1,+1.5707964,0.2)
    loop { wait(1000); }
}

// MainSub05：先 +32 后 -32。F 门按完整奖励编队口径固定创建两只。
async sub pattern() {
    wait(OPENING_BUFFER);
    _ = spawn_enemy(32fx, -48fx, 2000, 0, 1000, 0, girl_c02);
    _ = spawn_enemy(-32fx, -48fx, 2000, 0, 1000, 0, girl_c02);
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
