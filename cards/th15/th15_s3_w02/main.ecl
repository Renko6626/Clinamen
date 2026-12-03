// TH15 v1.00b Stage 3 道中 MainSub01（四只 GirlD01 + 六排 ECir01）
// 源行号、难度分支与栈取值解析见任务包 source.txt 与 report.md。

const TIME_LIMIT: int = 1924;
const OPENING_BUFFER: int = 120;

// 弹型：源 type -> 目标 appearance（复制自 transcribe/th15/touhou-bullets.ecl）
const TH15_BALL: int = 416;        // 源 etSprite type 4
const TH15_RING_BALL2: int = 464;  // 源 etSprite type 7

// 源 etAngle(0, 0.0f, 0.02617994f)：0.02617994 rad ~= 1.5deg -> 273 BAM
const GD_STEP: int = 273;

// ===== ECir01（源 114-148 / 150-190）=====
// 出生：REL 位置先取 RANDF2*16，再以 mode1(t^2) 收回 ABS 点，这里等价为
// 设免伤后在 (cx+ox, cy+oy) 就位，60 帧 move_to 回 (cx, cy)。
async sub ecir01(cx: fx, cy: fx, ox: fx, oy: fx, tx: fx, shots: int, gap: int, spd: fx) {
    set_invuln(60);
    // 槽复用时初始化可能迟一帧。先在自机弹越界线外创建，再带保护就位。
    set_hitbox(8fx);   // 源 setHitbox(16,16)：普通圆取第一值*0.5
    set_hurtbox(12fx); // 源 setHurtbox(24,24)
    var a: angle = 0deg;
    move_to(0, cx + ox, cy + oy, EASE_LINEAR);
    move_to(60, cx, cy, EASE_QUAD_IN);
    wait(60);
    set_invuln(0);
    spawn ecir01_fire(shots, gap, spd);  // 源 @ECir01_at() async（源帧 60）
    wait(60);
    // 源 getAngle(FINAL_X, FINAL_Y -> F0,F1) 后以 speed 0 起、120 帧线性加到 3
    a = atan2(320fx - $self_y, tx - $self_x);
    move_vel(0, a, 0fx, EASE_LINEAR);
    move_speed(120, 3fx, EASE_LINEAR);
    loop { wait(1); }
}

// 源 ECir01_at：wait(10) 后每次 etAngle(ANGLE_PLAYER) + etOn，间隔 70/50 帧。
// 目标 etSprite 单路单层，第二角 0.17453292 在 N=1,M=1 下不参与几何。
async sub ecir01_fire(shots: int, gap: int, spd: fx) {
    var a: angle = 0deg;
    var px: fx = 0fx;
    var py: fx = 0fx;
    wait(10);
    for i in 0..shots {
        a = aim_player();
        // 源 EX ANIM a=1 出生退位移 position -= 4*velocity（保留，沿本弹角向后）
        px = $self_x - 4fx * spd * cos(a);
        py = $self_y - 4fx * spd * sin(a);
        _ = fire(TH15_BALL, 6, px, py, spd, a, none, none);
        wait(gap);
    }
}

// 一排 10 只 ECir01：x 从 -180/+180 起每 10 帧走 +40/-40，y 为该排高度；
// F0/F1 快照作为飞向点 (tx, 320) 传入（源 MainSub01b 逐排设 %F0/%F1）。
sub row(y: fx, tx: fx, dir: int, shots: int, gap: int, spd: fx) {
    var x: fx = 180fx;
    var ox: fx = 0fx;
    var oy: fx = 0fx;
    var ns: int = shots;
    if dir > 0 { x = -180fx; }
    for i in 0..10 {
        // 源 movePosRel(%RANDF2 * 16, %RANDF2 * 16)：先 x 后 y，各抽一次
        ox = ((rand(65536) - 32768) as fx) / 2048fx;
        oy = ((rand(65536) - 32768) as fx) / 2048fx;
        // 源 diffI($B, $RAND % 2, 2, 2, 4)：Easy 逐敌抽 0/1 发
        if global(GVAR_RANK) == 0 { ns = rand(2); }
        _ = spawn_enemy(x, -192fx, 70, 0, 0, 0,
                        ecir01(x, y, ox, oy, tx, ns, gap, spd));
        x = x + (dir as fx) * 40fx;
        wait(10);
    }
}

// 源 MainSub01b：六排；第 5 排前有 wait(60)。F0 交替 -64/+64，F1 恒 320。
async sub main_sub01b() {
    var rank: int = global(GVAR_RANK);
    var shots: int = 2;
    var gap: int = 70;
    var spd: fx = 1.2fx;
    // 源 etSpeed 1.2/1.2/1.2/2.0 + wait 70/70/70/50；Easy 的发数在 row 内逐敌抽样
    if rank == 3 { shots = 4; gap = 50; spd = 2.0fx; }
    row(64fx, -64fx, 1, shots, gap, spd);
    row(140fx, 64fx, -1, shots, gap, spd);
    row(128fx, -64fx, 1, shots, gap, spd);
    row(96fx, 64fx, -1, shots, gap, spd);
    wait(60);
    row(64fx, -64fx, 1, shots, gap, spd);
    row(140fx, 64fx, -1, shots, gap, spd);
}

// ===== GirlD01（源 841-865 / 867-913）=====
// 源 etAim(0,9)：自机狙交替层环，N 路 x 17 层。
// 每层角 = A + (-1)^q*(R(i)+H(M,q))；环对负角封闭，故等价于以 A+(-1)^q*H 为基准的
// N 路整周环。速度 k=(q+1)&~1 成对，v=s0+(1.8-s0)*k/16。
async sub girl_vol(lo: int, hi: int, ways: int, volleys: int, gap: int, s0: fx) {
    var aim: angle = 0deg;
    var h: int = 0;
    var off: int = 0;
    var kk: int = 0;
    var v: fx = 0fx;
    var ang: angle = 0deg;
    var px: fx = 0fx;
    var py: fx = 0fx;
    wait(60);
    for n in 0..volleys {
        aim = aim_player();
        for q in lo..hi {
            h = (q + 1) / 2;
            kk = h * 2;
            off = h * GD_STEP;
            if q % 2 != 0 { off = 0 - off; }
            v = s0 + (1.8fx - s0) * (kk as fx) / 16fx;
            for i in 0..ways {
                ang = ((aim as int) + off + (i * 65536) / ways) as angle;
                // 源 EX ANIM a=1 出生退位移 4*velocity（沿本弹角向后）
                px = $self_x - 4fx * v * cos(ang);
                py = $self_y - 4fx * v * sin(ang);
                _ = fire(TH15_RING_BALL2, 2, px, py, v, ang, none, none);
            }
        }
        wait(gap);
    }
}

async sub girl_d01() {
    set_hitbox(12fx);   // 源 setHitbox(24,24)：普通圆取第一值*0.5
    set_hurtbox(16fx);  // 源 setHurtbox(32,32)
    var rank: int = global(GVAR_RANK);
    var ways: int = 10;
    var volleys: int = 6;
    var gap: int = 90;
    var s0: fx = 3.5fx;
    // etCount 5/10/10/10 路；diffI($A,2,4,6,6) 轮数；wait 125/125/90/90；speed 2.6/2.6/3.2/3.5 -> 1.8
    if rank == 0 { ways = 5; volleys = 2; gap = 125; s0 = 2.6fx; }
    if rank == 1 { volleys = 4; gap = 125; s0 = 2.6fx; }
    if rank == 2 { s0 = 3.2fx; }
    // 源 moveVel(pi/2, 2.5) + moveVelTime(70, mode1, pi/2, 0)
    move_vel(0, 90deg, 2.5fx, EASE_LINEAR);
    move_vel(70, 90deg, 0fx, EASE_QUAD_IN);
    // 源 @GirlD01_at() async：17 层按 4 个任务分摊，单任务每帧指令预算内
    spawn girl_vol(0, 5, ways, volleys, gap, s0);
    spawn girl_vol(5, 9, ways, volleys, gap, s0);
    spawn girl_vol(9, 13, ways, volleys, gap, s0);
    spawn girl_vol(13, 17, ways, volleys, gap, s0);
    wait(80);
    move_speed(120, 0.2fx, EASE_QUAD_IN);   // 源 moveSpeedTime(120, mode1, 0.2)
    wait(400);
    move_speed(120, 3fx, EASE_QUAD_IN);     // 源 moveSpeedTime(120, mode1, 3.0)
    loop { wait(1000); }
}

// ===== 源 MainSub01（1256-1267）：实测卡帧 = 源帧 + 124（120 缓冲 + 4 帧外壳启动偏移） =====
async sub pattern() {
    wait(OPENING_BUFFER);
    _ = spawn_enemy(128fx, -24fx, 2000, 0, 0, 0, girl_d01);   // 源帧 0
    _ = spawn_enemy(-128fx, -24fx, 2000, 0, 0, 0, girl_d01);
    wait(120);
    spawn main_sub01b();                                      // 源帧 120
    wait(240);
    _ = spawn_enemy(96fx, -24fx, 1200, 0, 0, 0, girl_d01);    // 源帧 360
    wait(200);
    _ = spawn_enemy(-96fx, -24fx, 1200, 0, 0, 0, girl_d01);   // 源帧 560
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
