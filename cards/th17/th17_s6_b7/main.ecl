// th17_s6_b7 · Stage 6 Boss4（第四非符）
// 源：st06bs.ecl.txt:488-604（Boss4 / Boss4_at）；入口/前驱见 st06.ecl.txt:607-615。
// 独立段：真实 Boss 从 (0,128) 起，120 帧练习缓冲后进入源入口；本体可削 16000。
// 动物灵、掉落、fog/stars/anm/音效与弹幕特效等纯表现按批准口径省略。

const TH17_STAR_R: int = 608;
const TH17_BIG_BALL: int = 640;
const TH17_BIG_STAR_R: int = 720;
const TH17_STAR_L: int = 944;

const OPENING_BUFFER: int = 120;
const SEGMENT_FRAMES: int = 3000;   // 源 setInterrupt(0,2700,3000,"BossCard4") 的段内计时
const TIME_LIMIT: int = 3120;       // 120 练习缓冲 + 3000 段内

// 源 etExSet type 2097152（VELTIME）：60 帧内把标量速从 0.1 插到各档 %K，方向保持发射角。
xformdef VEL_RAMP(target: fx) {
    step_speed(target, 60 + 65536 * EASE_LINEAR);
}

// 源 Boss4_at 的一次“方向”：中心大玉 1 + 圆周星弹 10 + 尾部大星 1。
// 圆周半径 26、36° 步进（源 587-596）；etDist 0/-32；ANIM 进入 position -= 4*velocity（初速 0.1 → 0.4px，
// 由发射器 sh_dist 沿弹角实现）。每个方向由独立子任务发射，避免同帧 20×12 颗超过单任务指令预算。
async sub fire_dir(e: angle, k: fx) {
    sh_reset(0);
    sh_count(0, 1, 1);
    sh_speed(0, 0.1fx, 0fx);
    sh_aim(0, 0);
    sh_ring(0, 0);
    sh_dist(0, -0.4fx);
    sh_xform(0, VEL_RAMP(k));
    sh_angle(0, e, 0deg);
    // 中心大玉 type 18 / color 2，etDist 0
    sh_sprite(0, TH17_BIG_BALL, 2);
    sh_offset_rad(0, e, 0fx);
    sh_fire(0);
    var fa: angle = e;
    for j in 0..10 {
        if j % 2 == 0 {
            sh_sprite(0, TH17_STAR_L, 13);   // type 37 / color 13
        } else {
            sh_sprite(0, TH17_STAR_R, 4);    // type 16 / color 4
        }
        sh_offset_rad(0, fa, 26fx);
        sh_fire(0);
        fa = fa + 36deg;
    }
    // 尾部大星 type 23 / color 2，etDist -32
    sh_sprite(0, TH17_BIG_STAR_R, 2);
    sh_offset_rad(0, e, -32fx);
    sh_fire(0);
}

// 源 moveRand(30,0,2.0) 的单帧推进。源顺序是移动/限位→ECL，目标 ECL 在相位 2、移动在相位 5，
// 所以每个 ECL 帧把下一步的限位位移交给引擎；发弹读到的是上一运动 tick 后的位置。
sub arm_move_step(k: int, dc: fx, ds: fx) {
    var sp: fx = 0fx;
    if k < 30 { sp = (30 - k) as fx * 2fx / 30; }
    var nx: fx = $self_x + dc * sp;
    var ny: fx = $self_y + ds * sp;
    if nx < -140fx { nx = -140fx; }
    if nx > 140fx { nx = 140fx; }
    if ny < 96fx { ny = 96fx; }
    if ny > 160fx { ny = 160fx; }
    move_vel_xy(0, nx - $self_x, ny - $self_y, EASE_LINEAR);
}

async sub boss4_pattern() {
    // 源 Boss4 入口的 setInvuln(120) 由 boss_main 在相位起始帧设置；
    // 其后 wait(90)+wait(80)，EffChargePoint3（530）属纯表现，省略。
    wait(90);
    wait(80);

    var rk: int = global(GVAR_RANK);
    var d: int = 10;          // diffI($D,10,16,18,20)
    var target: fx = 4fx;     // diffF(%K,4.0,5.5,6.0,6.5)
    if rk == 1 { d = 16; target = 5.5fx; }
    else if rk == 2 { d = 18; target = 6fx; }
    else if rk >= 3 { d = 20; target = 6.5fx; }

    var elapsed: int = 0;     // floatTime(0,%B,1200,0,30.0,0.0) 的已过帧数
    var base: int = 0;        // 每组随机基角 %A
    var i: int = 0;

    // 源在 t170 当帧发射；目标经 pattern 与 fire_dir 两次协程启动，首发指令晚 2 帧，
    // 弹体在再下一帧可见。首发后的 wait(1) 把后续周期对齐回源的 c+30。
    base = rand(65536);
    while i < d {
        spawn fire_dir((base + (i * 65536) / d) as angle, target);
        i = i + 1;
    }
    wait(1);

    loop {
        // 源 548-549：$C = _S(%B); wait($C)。B 在 1200 帧内从 30 线性到 0，按当下截断值等待。
        var rem: int = 1200 - elapsed;
        if rem < 0 { rem = 0; }
        var c: int = rem / 40;
        wait(c);

        // 源 550-551：moveRand(30,0,2.0) 与 wait(30) 并行；随机方向每次调用只抽一次。
        var r: int = rand(65536) - 32768;
        var a: int = r / 3;   // x<-70 分支的 ±60°
        if $self_x > 70fx {
            a = r / 3 + 32768;
            if a > 32768 { a = a - 65536; }
        } else if $self_x >= -70fx {
            a = r / 4;
            var choose: int = rand(65536) % 3;
            if $player_x > $self_x {
                if choose == 0 { a = a + 32768; }
            } else {
                if choose != 0 { a = a + 32768; }
            }
        }
        if $self_y < 112fx {
            if a < 0 { a = -a; }
        } else if $self_y > 144fx {
            if a < 0 { a = -a; }
            a = -a;
        }
        if a > -16906 && a < -15862 {
            if a < -16384 { a = -16906; } else { a = -15862; }
        } else if a > 15862 && a < 16906 {
            if a < 16384 { a = 15862; } else { a = 16906; }
        }
        var dc: fx = cos(a as angle);
        var ds: fx = sin(a as angle);
        arm_move_step(1, dc, ds);
        var s: int = 0;
        while s < 29 {
            wait(1);
            s = s + 1;
            arm_move_step(s + 1, dc, ds);
        }
        // 现在位于下一组的前一帧（第 30 个运动 tick 速度已为 0）：预派下一组的各方向子任务，
        // 它们在下一帧（源的下一次 Boss4 发射帧）首跑并发满弹。
        base = rand(65536);
        i = 0;
        while i < d {
            spawn fire_dir((base + (i * 65536) / d) as angle, target);
            i = i + 1;
        }
        wait(1);
        elapsed = elapsed + c + 30;
    }
}

async sub boss_main() {
    // 源 Boss() 的 40×40 受击 / 48×48 体碰 → 半径 20/24（st06bs.ecl.txt:29-30）。
    set_hurtbox(20fx);
    set_hitbox(24fx);
    // 练习缓冲 120 帧：本体首帧（enemy 任务首跑）起算；set_invuln(N) 覆盖 F..F+N-2，
    // 取 N+1 才满 120 帧。缓冲结束帧即源 Boss4 入口 t=0。
    set_invuln(OPENING_BUFFER + 1);
    wait(OPENING_BUFFER);
    // 源 st06bs.ecl.txt:491 setInvuln(120)：同样取 121 覆盖 120 帧；527 起 3000 帧计时。
    set_invuln(121);
    phase_begin(0, boss4_pattern, SEGMENT_FRAMES, 0);
    wait_spell();
    loop { wait(1); }
}

sub main() {
    // 独立起点 (0,128)；可削 HP 16000 = 源 18700 − 2700（独立段等效到零）。
    _ = spawn_enemy(0fx, 128fx, 16000, 0, 0, 0, boss_main);
    loop { wait(600); }
}
