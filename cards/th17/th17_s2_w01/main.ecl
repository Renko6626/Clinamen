// TH17 v1.00b Stage 2 道中第 1 波（st02.ecl.txt:932-961, 1334-1394）。
// MainSub00(+x) 与 MainSub00b(-x) 两侧各 5 只 Phantom01，HP500，两侧同帧 t=0/40/80/120/160
// 创建，各自再等 290 帧；本卡只转这一段的调用/创建/死亡回调闭包。
// setHurtbox(28,28)/setHitbox(16,16) 取内切半径；源无 setInvuln，不补练习无敌。
// 动物灵与掉落按已批准范围省略；anmSelect/anmSetSprite/playSound 为表现。
const TIME_LIMIT: int = 1520;
const OPENING_BUFFER: int = 120;

const TH17_BALL: int = 416;   // etSprite(0,4,4): source type 4, color 4
const PHANTOM_HP: int = 500;

// Phantom01_at 的弹 EX（源 1364-1375）：ANIM a=1 的出生反退由 sh_dist 表达；
// 另一条独立 WAIT 60，之后 VELTIME 80 帧沿当前角把标量速线性拉到 target。
xformdef PHANTOM_BULLET(hold: int, target: fx) {
    wait(hold);
    step_speed(target, 80);
}

// Phantom01_at（源 1354-1394）：etAim(0,1) 单路固定方向扇；每 5 帧重读 ANGLE_PLAYER
// 再开火。3 轮，每轮 3/3/5/7 发；Easy 每轮按源 1/3 概率决定是否发射。
async sub phantom_fire() {
    var rank: int = global(GVAR_RANK);
    var shots: int = 3;          // diffI($B, 3, 3, 5, 7)
    var target: fx = 2fx;        // VELTIME 目标速：E/N 2.0, H 3.5, L 5.0
    if rank == RANK_HARD { shots = 5; target = 3.5fx; }
    if rank >= RANK_LUNATIC { shots = 7; target = 5fx; }

    sh_reset(0);
    sh_sprite(0, TH17_BALL, 4);  // etSprite(0,4,4)
    sh_aim(0, 0);                // mode 1 = 固定方向扇
    sh_ring(0, 0);
    sh_count(0, 1, 1);           // etCount(0,1,1)
    sh_speed(0, 0.2fx, 0fx);     // etSpeed(0,0.2,1.0)，M=1 只取首速
    sh_angle(0, 0deg, 3deg);     // etAngle(0,0.0,0.05235988)
    sh_dist(0, -0.8fx);          // ANIM a=1: 沿弹角反退 4*0.2
    sh_xform(0, PHANTOM_BULLET(60, target));

    wait(60);                    // 源 1376 wait(60)
    for r in 0..3 {              // 源 1377 $A=3 + 1392 ($A--)
        var go: int = 1;
        if rank == RANK_EASY && rand(3) != 0 { go = 0; }  // 源 1380 E 档 1/3
        if go != 0 {
            for i in 0..shots {  // 源 1381-1388 do-while
                wait(5);         // 源 1384
                sh_angle(0, aim_player(), 10deg);  // 源 1385 每发重读 ANGLE_PLAYER
                sh_fire(0);      // 源 1386 etOn
            }
        }
        wait(60);                // 源 1390
    }
}

// Phantom01（源 1334-1352）。ABS 先零速；REL 椭圆 r10、ω=2°/帧、随机相位。
// 源先 moveEllipseRel 再 moveVel：β 在设置椭圆时求值，取构造默认 ABS 角 0，初段纯纵向摆动
// （x 保持出生 x），之后 ABS 转向也不改这条 REL 轴。wait(180) 后按当时自机角反向做 200 帧
// 四次入缓动的非阻塞加速，最高 0.6，随后继续自然移出界。
async sub phantom() {
    set_hurtbox(14fx);           // setHurtbox(28,28)
    set_hitbox(8fx);             // setHitbox(16,16)
    var ax: fx = $self_x;
    var ay: fx = $self_y;
    var theta: angle = rand(65536) as angle;   // %RANDRAD
    var beta: angle = 0deg;                    // 构造默认 ABS 角
    var rel: fx = 10fx * sin(theta - beta);
    move_to(0, ax - rel * sin(beta), ay + rel * cos(beta), EASE_LINEAR); // setter 即刻合成
    spawn phantom_fire();        // @Phantom01_at() async
    var dir: angle = aim_player() + 180deg;    // moveVel(ANGLE_PLAYER+pi, 0)，此处单独读玩家角
    var k: int = 0;
    wait(1);
    loop {
        k = k + 1;
        if k == 180 {
            dir = aim_player() + 180deg;       // moveVelTime 在此重读 ANGLE_PLAYER
        }
        var v: fx = 0fx;
        if k > 180 {
            var u: fx = ((k - 180) as fx) / 200fx;
            if u > 1fx { u = 1fx; }
            v = 0.6fx * u * u * u * u;         // moveVelTime(200, mode3=四次入, 0->0.6)
        }
        ax = ax + v * cos(dir);
        ay = ay + v * sin(dir);
        theta = theta + 2deg;                  // 0.034906585 rad/帧
        var r2: fx = 10fx * sin(theta - beta);
        var tx: fx = ax - r2 * sin(beta);
        var ty: fx = ay + r2 * cos(beta);
        move_vel_xy(0, tx - $self_x, ty - $self_y, EASE_LINEAR);
        wait(1);
    }
}

// enmCreate 相对舞台导演 (0,0)，世界坐标即源坐标。
sub spawn_phantom(x: fx, y: fx) {
    _ = spawn_enemy(x, y, PHANTOM_HP, 0, 1000, 0, phantom());
}

// MainSub00(932-946) + MainSub00b(948-961)，两侧同步、每 40 帧一对。
async sub wave() {
    wait(OPENING_BUFFER);
    spawn_phantom(128fx, 96fx);  spawn_phantom(-80fx, 48fx);
    wait(40);
    spawn_phantom(160fx, 128fx); spawn_phantom(-144fx, 80fx);
    wait(40);
    spawn_phantom(96fx, 144fx);  spawn_phantom(-96fx, 144fx);
    wait(40);
    spawn_phantom(144fx, 80fx);  spawn_phantom(-160fx, 128fx);
    wait(40);
    spawn_phantom(80fx, 48fx);   spawn_phantom(-128fx, 96fx);
}

async sub control() {
    set_invuln(65535);
    set_enemy_flag(ENEMY_NO_BODY, 1);
    phase_begin(0, wave, TIME_LIMIT, 0);
    wait_spell();
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0fx, 0fx, 1000, 0, 0, 0, control);
    loop { wait(600); }
}
