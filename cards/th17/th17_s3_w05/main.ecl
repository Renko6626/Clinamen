// TH17 v1.00b Stage 3 道中 第 5 段：MainSub04 / MainSub04b (st03.ecl.txt:1029-1057)
// + Phantom01 (1289-1305) / Phantom01_at (1307-1364).
// 左支 7 只 (-216) + 尾敌；右支 7 只 (+216, enmCreateM 镜像) + 尾敌 (-216, 非镜像)。
// 两个尾敌源都在左侧（1040 / 1054）。动物灵与道具按已批准范围省略：源 item 2/22/21
// 不落表，统一 drop_table=0。ANM/音效仅表现，省略。

const TIME_LIMIT: int = 1280;
const OPENING_BUFFER: int = 120;
const PHANTOM_HP: int = 120;

// etSprite(0, 4, 4) -> TH17 type 4 color 4 ball.
const TH17_BALL: int = 416;

// etEx(0,0,-2147483648,60,...) WAIT 60，随后 etEx(0,0,2097152,80,[-1],...)
// VELTIME 80 帧到难度目标速；进入时取当前角，speed 0.2 线性增至目标。
xformdef PHANTOM_ACCEL(target: fx) {
    wait(60);
    step_speed(target, 80);
}

// Phantom01_at：etNew/etAim(mode1 固定扇)/etSprite/etCount(1,1)/etAngle/
// etSpeed(0.2,1.0) 固定一次；每轮先等，再 3 次 (wait1, etAngle(%ANGLE_PLAYER
// +10deg 扇), etOn)，轮间等待尾随。N=1 时扇宽不产生偏移，逐发取当时玩家角。
async sub phantom_attack() {
    var rank: int = global(GVAR_RANK);
    var first_wait: int = 60;               // !E 60 / !N 60 / !H 10 / !LO 10
    if rank >= RANK_HARD { first_wait = 10; }
    var rounds: int = 3;                    // diffI($A, 3, 3, 8, 20)
    if rank == RANK_HARD { rounds = 8; }
    if rank >= RANK_LUNATIC { rounds = 20; }
    var gap: int = 60;                      // !E 60 / !N 60 / !H 35 / !LO 20
    if rank == RANK_HARD { gap = 35; }
    if rank >= RANK_LUNATIC { gap = 20; }
    var target: fx = 2.5fx;                 // !E 2.5 / !N 4.0 / !H 5.0 / !LO 5.0
    if rank == RANK_NORMAL { target = 4fx; }
    if rank >= RANK_HARD { target = 5fx; }

    wait(first_wait);
    for i in 0..rounds {
        // 1342: unless((DIFF!=0)||(($RAND%3)==0)) goto 轮条件；$RAND%3 每轮都抽。
        var roll: int = rand(3);
        if rank != RANK_EASY || roll == 0 {
            for b in 0..3 {
                wait(1);
                var aim: angle = aim_player();
                // ANIM(a=1) 出生反退 4*0.2 = 0.8px，沿弹角向后。
                _ = fire(TH17_BALL, 4,
                         $self_x - 0.8fx * cos(aim), $self_y - 0.8fx * sin(aim),
                         0.2fx, aim, PHANTOM_ACCEL(target), none);
            }
            // Easy 门跳过时连本轮尾随等待一起跳过（goto 直接到轮条件）。
            wait(gap);
        }
    }
}

// Phantom01：28x28 受击 / 16x16 体碰按内切圆取半边长。moveVel(45deg,1)
// 后同帧启动 120 帧线性过渡到 0deg、speed 4；镜像支角度折为 135deg -> 180deg。
// 攻击任务异步并行，本体 wait 180 后无限挂住，跨场自然退场。
async sub phantom(mirror: int) {
    set_hurtbox(14fx);
    set_hitbox(8fx);
    var dir: angle = 45deg;
    var turn: angle = 0deg;
    if mirror != 0 {
        dir = 135deg;
        turn = 180deg;
    }
    move_vel(0, dir, 1fx, EASE_LINEAR);
    move_vel(120, turn, 4fx, EASE_LINEAR);
    spawn phantom_attack();
    wait(180);
    loop { wait(1000); }
}

// enmCreate 的 y = 32 + %RANDF2*32，每次独立抽取。
sub spawn_phantom(x: fx, mirror: int) {
    var r: int = rand(65536);
    var y: fx = 32fx + ((r - 32768) as fx / 32768) * 32fx;
    _ = spawn_enemy(x, y, PHANTOM_HP, 0, 1000, 0, phantom(mirror));
}

// MainSub04（左，非镜像）：7 只每 40 帧，t=0..240，第 7 次等待后 t=280 出尾敌。
async sub branch_left() {
    for i in 0..7 {
        spawn_phantom(-216fx, 0);
        wait(40);
    }
    spawn_phantom(-216fx, 0);               // 尾敌，源 item 22
}

// MainSub04b（右，镜像）：7 只每 40 帧，尾敌用 enmCreate 且在左侧（源 1054）。
async sub branch_right() {
    for i in 0..7 {
        spawn_phantom(216fx, 1);
        wait(40);
    }
    spawn_phantom(-216fx, 0);               // 尾敌，源 item 21，非镜像
}

// MainFront:1622 的 MainSub04 起点；源先 async 04b 再跑 04 本体，两支同帧起步。
// 前驱 1050 帧与后继 MainSub05 的 200 帧不并入本段。
async sub pattern() {
    wait(OPENING_BUFFER);
    spawn branch_right();
    spawn branch_left();
    loop { wait(60); }
}

// 独立练习导演：无体碰、免伤，只以练习时限结段，不因单只击破结束。
async sub control() {
    set_invuln(65535);
    set_enemy_flag(ENEMY_NO_BODY, 1);
    phase_begin(0, pattern, TIME_LIMIT, 0);
    wait_spell();
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0fx, 0fx, 1000, 0, 1000, 0, control);
    loop { wait(600); }
}
