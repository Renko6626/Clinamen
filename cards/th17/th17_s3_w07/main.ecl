// TH17 v1.00b Stage 3 道中第 7 段：MainSub06 / MainSub06b 左右 Phantom01 编队。
// 源 st03.ecl.txt:1074-1101（编队）、1289-1364（Phantom01 / Phantom01_at）。
// 独立练习从 MainFront 的 MainSub06 调用起算，不携带前后等待与 enmKillAll。

const TIME_LIMIT: int = 1440;
const OPENING_BUFFER: int = 120;

const PHANTOM_HP: int = 120;
const SIDE_X: fx = 216fx;

// 源 etSprite(0, 4, 4)：type 4 -> BALL，色号 4（TH17 README 弹型表）
const TH17_BALL: int = 416;
const BULLET_COLOR: int = 4;

// Phantom01_at 的弹 EX 链：ANIM(a=1) 出生反退 4 帧速度、WAIT 60、VELTIME 80 帧到目标速。
// 出生反退由 sh_dist 保留（已批准：动画减速/无判定/等待省略）；WAIT 与加速保留。
xformdef PHANTOM_BULLET(target: fx) {
    @60 add_speed(0fx);
    step_speed(target, 80 + 65536 * EASE_LINEAR);
}

// Phantom01_at（st03.ecl.txt:1307-1364）
async sub phantom_at() {
    var rank: int = global(GVAR_RANK);
    // 首等 !E/N 60、!H/L 10
    var first: int = 60;
    if rank >= RANK_HARD { first = 10; }
    // 外层次数 diffI($A, 3, 3, 8, 20)，轮间 !E/N 60、!H 35、!L 20
    var rounds: int = 3;
    var post: int = 60;
    if rank == RANK_HARD { rounds = 8; post = 35; }
    if rank >= RANK_LUNATIC { rounds = 20; post = 20; }
    // VELTIME 目标速 !E 2.5 !N 4.0 !H 5.0 !LO 5.0
    var target: fx = 2.5fx;
    if rank == RANK_NORMAL { target = 4fx; }
    if rank >= RANK_HARD { target = 5fx; }

    sh_reset(0);
    sh_sprite(0, TH17_BALL, BULLET_COLOR);   // etSprite(0, 4, 4)
    sh_aim(0, 0);                            // etAim(0, 1)：固定扇，不作自机狙偏移
    sh_ring(0, 0);
    sh_count(0, 1, 1);                       // etCount(0, 1, 1)
    sh_angle(0, 0deg, 3deg);                 // etAngle(0, 0.0, 0.05235988)，首发前被覆盖
    sh_speed(0, 0.2fx, 0fx);                 // etSpeed(0, 0.2, 1.0)，单层取首速
    sh_dist(0, 0fx - 4fx * 0.2fx);           // ANIM 出生反退 4*初速
    sh_xform(0, PHANTOM_BULLET(target));

    wait(first);
    for i in 0..rounds {
        // unless (($DIFF != 0) || (($RAND % 3) == 0))：OR 两操作数都求值，
        // 非 Easy 每轮也抽一次；Easy 只在 1/3 命中时发射并等待。
        var gate: int = rand(3);
        var fire_now: int = 1;
        if rank == RANK_EASY {
            if gate != 0 { fire_now = 0; }
        }
        if fire_now == 1 {
            for j in 0..3 {
                wait(1);
                sh_angle(0, aim_player(), 10deg);  // etAngle(0, %ANGLE_PLAYER, 0.17453292)
                sh_fire(0);                        // etOn(0)
            }
            wait(post);
        }
    }
}

// Phantom01（st03.ecl.txt:1289-1305）：28×28 受击、16×16 体碰按内切圆取 14/8，无源免伤。
// 45°@1 同帧线性 120 帧到 0°@4；镜像侧 x 分量取反（θ -> 180°-θ）。
async sub phantom(mirror: int) {
    set_hurtbox(14fx);
    set_hitbox(8fx);
    var start: angle = 45deg;
    var end: angle = 0deg;
    if mirror != 0 {
        start = 135deg;
        end = 180deg;
    }
    move_vel(0, start, 1fx, EASE_LINEAR);
    move_vel(120, end, 4fx, EASE_LINEAR);
    spawn phantom_at();          // 源 @Phantom01_at() async
    wait(180);
    loop { wait(1000); }
}

// MainSub06/MainSub06b：左 20 只 t0..380、右 19 只镜像 t0..360，t380 06b 再补一只非镜像左。
// 06b 先于 06 创建，故每轮先右后左；F/MF 的 Boss 槽门不在本卡实现（完整编队）。
// y = 32 + RANDF2*32，逐只独立抽取；源第 6 参为敌方精灵变体，转写沿既有口径不映射。
sub spawn_phantom(side: int, mirror: int) {
    var r: int = rand(65536);
    var u: fx = ((r - 32768) as fx) / 32768;
    var x: fx = -SIDE_X;
    if side > 0 { x = SIDE_X; }
    _ = spawn_enemy(x, 32fx + u * 32fx, PHANTOM_HP, 0, 1000, 0, phantom(mirror));
}

async sub wave_director() {
    wait(OPENING_BUFFER);
    for i in 0..20 {
        if i < 19 {
            spawn_phantom(1, 1);
        } else {
            spawn_phantom(-1, 0);   // 06b 末只 x=-216 非镜像
        }
        spawn_phantom(-1, 0);
        wait(20);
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
