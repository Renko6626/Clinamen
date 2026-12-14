// TH17 v1.00b Stage 6 关底符卡 4「埴輪「アイドルクリーチャー」」。
// 源：st06bs.ecl.txt:1500-1591（BossCard4）、1593-1618（BossCard4_AtEt）、
// 1620-1660（BossCard4_at）、1662-1702（BossCard4_at2）、1704-1742（BossCard4_at3）；
// 入口血线 st06bs.ecl.txt:488-493（Boss4）与 527-528（setInterrupt/lifeMarker）。
//
// 卡帧 0 = 出生于 (0,128)；120 帧练习缓冲，源 t0 = 卡帧 120（boss_main 次帧首跑、
// pattern 再晚一帧，故 pattern 只 wait 119）。源 +60/+60 入场表现保留为两次 wait，
// 首队子敌在源 t120（卡帧约 240）。TIME_LIMIT 3720 = 120 缓冲 + 源 3600 符卡窗。
// 显示 2700 x7 = 可削 HP 18900（目标不做符卡倍率，入口血量直接给 18900）。
//
// 源清理（etCancel/etClear/killAllAsync/enmKillAll/spellEnd/funcSet/laserCancel、
// BossItem、setInterrupt/lifeMarker、$GI0-3/$I1/$A/%C、anm/playSound/fog）属于上一段
// 残弹与结算/表现/死代码，独立卡不携残弹故不落地。已批准省略动物灵、掉落与纯表现；
// ANIM(type2,a=1) 只保留出生 4 帧反退（position -= 4*speed），动画减速/无判定省略。
//
// 子敌 BossCard4_AtEt（HP1000、score10、受击30->15、体碰48->24）：向下 0->4 二次入
// 200 帧；80 帧后异步 at2（固定上射扇形，每 60 帧一轮，源上限 1000 轮；箭出生 20 帧后
// 30 帧内 2->1 减速，方向不变），本体同步 4 轮
// at（每轮两批 5 发、间隔 3 帧，批后 wait50；上射箭 + 300 帧 0.01 向下 ACCEL）。
// 本体 at3（仅 NHL）：瞄准整周环，600 帧后每 60 帧一环，源上限 1000 轮。
// moveLimit(0,96,200,64)：方向内区 x±50、y 80..112；位置钳 x[-100,100]、y[64,128]。

const TIME_LIMIT: int = 3720;
const OPENING_BUFFER: int = 120;
const SPELL_ID: int = 72;
const BOSS_HP: int = 18900;       // 源显示 2700 x7

// TH17 逻辑弹型（transcribe/th17/touhou-bullets.ecl）；色号照源直传。
const TH17_BALL: int = 416;       // etSprite(1,4,4) 本体环
const TH17_ARROW: int = 848;      // etSprite(...,31,color) 埴輪箭

const BAM_UP: int = -16384;       // 源 -1.5707964 (= -pi/2)
const BAM_DOWN: int = 16384;      // 源 1.5707964 (= pi/2)
const AT_STEP: int = 9102;        // 源 0.87266463 rad = 50deg
const AT2_STEP_EASY: int = 5461;  // 源 1686-1693 !E 0.523599 rad = 30deg
const AT2_STEP: int = 2731;       // 源 1688-1693 N/H/L 0.261799 rad = 15deg

// 源 moveLimit(0,96,200,64)
const MOVE_CX: fx = 0.0fx;
const MOVE_CY: fx = 96.0fx;
const MOVE_HW: fx = 100.0fx;      // w/2
const MOVE_HH: fx = 32.0fx;       // h/2
const INNER_DX: fx = 50.0fx;      // w/4，方向抽选阈值
const INNER_DY: fx = 16.0fx;      // h/4
const HALF_PI_LO: int = 15862;    // +-pi/2 加 0.05 rad (~522 BAM) 的避直上/直下带
const HALF_PI_HI: int = 16906;
const BAM_HALF_PI: int = 16384;

// 源 etEx(type4, a=300, r=0.01, s=+pi/2)：上射箭的固定向下加速 300 帧。
xformdef ARROW_ACCEL {
    @300 set_gravity(0fx, 0.01fx);
    set_gravity(0fx, 0fx);
}

// ---------------------------------------------------------------- 本体 at 扇形
// BossCard4_at: 固定方向扇形（mode 1），基角 -pi/2，步长 50deg，速 1，type31/color6。
// 出生 = 本体 - 4*speed 沿弹角（ANIM 反退），再带 ARROW_ACCEL。
sub at_fan(n: int) {
    for i in 0..n {
        var off: int = ((i + 1) / 2) * AT_STEP;
        if n % 2 == 0 { off = (i / 2) * AT_STEP + AT_STEP / 2; }
        if i % 2 != 0 { off = 0 - off; }
        var a: angle = (BAM_UP + off) as angle;
        _ = fire(TH17_ARROW, 6,
                 $self_x - 4fx * cos(a), $self_y - 4fx * sin(a),
                 1fx, a, ARROW_ACCEL, none);
    }
}

// 源 etEx(WAIT a=20) 后再 etEx(VELTIME a=30, r=1.0, s=-999999 取当前角)：出生 20 帧后
// 30 帧内标量速度 2 -> 1，方向不变。独立效果，与出生 ANIM 省略无关。
xformdef AT2_VELTIME {
    wait(20);
    step_speed(1fx, 30 + 65536 * EASE_LINEAR);
}

// ---------------------------------------------------------------- 子敌 at2 扇形
// BossCard4_at2: 固定方向扇形（mode 1），基角 -1.5707964 每轮再抽 ±1deg（RANDF2*0.017453292），
// 速 2，type31/color4；etDist 16 + ANIM 反退 4*2 -> 净 8 沿弹角。轮间 wait(60)，源上限 1000 轮。
// 步长按源 1686-1695 逐轮 etAngle 的难度栈取值：Easy 30°，N/H/L 15°。
sub at2_fan(n: int, step: int) {
    var base: int = BAM_UP + (rand(65536) - 32768) * 182 / 32768;
    for i in 0..n {
        var off: int = ((i + 1) / 2) * step;
        if n % 2 == 0 { off = (i / 2) * step + step / 2; }
        if i % 2 != 0 { off = 0 - off; }
        var a: angle = (base + off) as angle;
        _ = fire(TH17_ARROW, 4,
                 $self_x + 8fx * cos(a), $self_y + 8fx * sin(a),
                 2fx, a, AT2_VELTIME, none);
    }
}

// ---------------------------------------------------------------- 本体 at3 环
// BossCard4_at3: 自机狙整周环（mode 2，单层），type4/color4，etDist 16 + ANIM 反退。
sub at3_ring(n: int, spd: fx) {
    var aim: int = aim_player() as int;
    var r0: fx = 16fx - 4fx * spd;
    for i in 0..n {
        var a: angle = (aim + (i * 65536) / n) as angle;
        _ = fire(TH17_BALL, 4,
                 $self_x + r0 * cos(a), $self_y + r0 * sin(a),
                 spd, a, none, none);
    }
}

// 源 at3 的 NHL 独立异步任务：先 wait(600)，之后每 60 帧一环。
async sub boss_at3() {
    var rank: int = global(GVAR_RANK);
    var n: int = 16;
    var spd: fx = 2fx;
    if rank == RANK_HARD {
        n = 36;
        spd = 3fx;
    } else if rank == RANK_LUNATIC {
        n = 48;
        spd = 3.3fx;
    }
    wait(600);
    for k in 0..1000 {
        at3_ring(n, spd);
        wait(60);
    }
}

// ---------------------------------------------------------------- 子敌
// 源 BossCard4_at2 异步链：轮数上限 1000（卡片远早于此结束）。
async sub haniwa_at2() {
    var n: int = 12;
    var step: int = AT2_STEP;
    if global(GVAR_RANK) == RANK_EASY {
        n = 4;
        step = AT2_STEP_EASY;
    }
    for k in 0..1000 {
        at2_fan(n, step);
        wait(60);
    }
}

async sub haniwa_main() {
    set_hurtbox(15fx);   // 源 setHurtbox(30,30) 半边长
    set_hitbox(24fx);    // 源 setHitbox(48,48) 半边长
    move_vel(0, BAM_DOWN as angle, 0fx, EASE_LINEAR);
    move_vel(200, BAM_DOWN as angle, 4fx, EASE_QUAD_IN); // 源 moveVelTime(200,1,pi/2,4)
    wait(80);
    spawn haniwa_at2();
    // 源 at: 首批 5 发（Lunatic 4 路，其余 2 路），次批 5 发（Hard/Lunatic 4 路），
    // 逐发 wait(3)；每次同步调用后再 wait(50)，共 4 轮。
    var n1: int = 2;
    if global(GVAR_RANK) == RANK_LUNATIC { n1 = 4; }
    var n2: int = 2;
    if global(GVAR_RANK) >= RANK_HARD { n2 = 4; }
    for r in 0..4 {
        for i in 0..5 {
            at_fan(n1);
            wait(3);
        }
        for j in 0..5 {
            at_fan(n2);
            wait(3);
        }
        wait(50);
    }
}

// 相对本体的编队：0；NHL ±30；±60；NHL ±90；±160、±190（源创建顺序）。
sub spawn_group() {
    _ = spawn_enemy($self_x, $self_y, 1000, 0, 10, 0, haniwa_main);
    if global(GVAR_RANK) >= RANK_NORMAL {
        _ = spawn_enemy($self_x + 30fx, $self_y, 1000, 0, 10, 0, haniwa_main);
        _ = spawn_enemy($self_x - 30fx, $self_y, 1000, 0, 10, 0, haniwa_main);
    }
    _ = spawn_enemy($self_x + 60fx, $self_y, 1000, 0, 10, 0, haniwa_main);
    _ = spawn_enemy($self_x - 60fx, $self_y, 1000, 0, 10, 0, haniwa_main);
    if global(GVAR_RANK) >= RANK_NORMAL {
        _ = spawn_enemy($self_x + 90fx, $self_y, 1000, 0, 10, 0, haniwa_main);
        _ = spawn_enemy($self_x - 90fx, $self_y, 1000, 0, 10, 0, haniwa_main);
    }
    _ = spawn_enemy($self_x + 160fx, $self_y, 1000, 0, 10, 0, haniwa_main);
    _ = spawn_enemy($self_x - 160fx, $self_y, 1000, 0, 10, 0, haniwa_main);
    _ = spawn_enemy($self_x + 190fx, $self_y, 1000, 0, 10, 0, haniwa_main);
    _ = spawn_enemy($self_x - 190fx, $self_y, 1000, 0, 10, 0, haniwa_main);
}

// ---------------------------------------------------------------- 本体随机漂移
// 源 412 moveRand(60,4,1.8)：方向按位置/玩家横坐标抽取，速度线性 1.8 -> 0（60 帧），
// 逐帧钳在 moveLimit 内。非阻塞：漂移作为子任务与源等待并行。
async sub boss_drift(dir: angle, frames: int, speed0: fx) {
    for k in 1..(frames + 1) {
        var sp: fx = speed0 * ((frames - k) as fx) / (frames as fx);
        var nx: fx = $self_x + sp * cos(dir);
        var ny: fx = $self_y + sp * sin(dir);
        if nx < MOVE_CX - MOVE_HW { nx = MOVE_CX - MOVE_HW; }
        if nx > MOVE_CX + MOVE_HW { nx = MOVE_CX + MOVE_HW; }
        if ny < MOVE_CY - MOVE_HH { ny = MOVE_CY - MOVE_HH; }
        if ny > MOVE_CY + MOVE_HH { ny = MOVE_CY + MOVE_HH; }
        move_vel_xy(0, nx - $self_x, ny - $self_y, EASE_LINEAR);
        wait(1);
    }
}

sub boss_move_rand() {
    var r: int = rand(65536) - 32768;
    var dir: int = 0;
    if $self_x < MOVE_CX - INNER_DX {
        dir = r / 3;
    } else if $self_x > MOVE_CX + INNER_DX {
        dir = r / 3 + 32768;
        if dir > 32768 { dir = dir - 65536; }
    } else {
        dir = r / 4;
        var c: int = rand(65536) % 3;
        if $player_x > $self_x {
            if c == 0 { dir = dir + 32768; }
        } else {
            if c != 0 { dir = dir + 32768; }
        }
    }
    if $self_y < MOVE_CY - INNER_DY {
        if dir < 0 { dir = -dir; }
    } else if $self_y > MOVE_CY + INNER_DY {
        if dir < 0 { dir = -dir; }
        dir = -dir;
    }
    if dir > -HALF_PI_HI && dir < -HALF_PI_LO {
        if dir < -BAM_HALF_PI { dir = -HALF_PI_HI; } else { dir = -HALF_PI_LO; }
    } else if dir > HALF_PI_LO && dir < HALF_PI_HI {
        if dir < BAM_HALF_PI { dir = HALF_PI_LO; } else { dir = HALF_PI_HI; }
    }
    spawn boss_drift(dir as angle, 60, 1.8fx);
}

// ---------------------------------------------------------------- 段编排
async sub pattern() {
    wait(OPENING_BUFFER - 1);
    move_to(60, 0fx, 128fx, EASE_QUAD_OUT); // 源 movePosTime(60,4,0,128)
    wait(60);                               // 源 +60 入场表现
    wait(60);                               // 源 +60；首队子敌在源 t120
    if global(GVAR_RANK) >= RANK_NORMAL {
        spawn boss_at3();
    }
    loop {
        spawn_group();
        wait(220);              // 源 wait(220)
        boss_move_rand();       // 源 moveRand(60,4,1.8)，与尾部 wait 并行
        wait(60);               // 源 wait(60)
    }
}

async sub boss_main() {
    set_hurtbox(20fx);          // 源 setHurtbox(40,40) 半边长
    set_hitbox(24fx);           // 源 setHitbox(48,48) 半边长
    // 引擎的一层保护覆盖 F..F+N-2；121 帧 + pattern 晚一帧 = 开段 120 帧练习缓冲。
    set_invuln(OPENING_BUFFER + 1);
    spell_begin(0, SPELL_ID, pattern, TIME_LIMIT, 0, 0, 0);
    wait_spell();
    kill_all_enemies(KILL_SILENT);
    move_vel(0, 0deg, 0fx, EASE_LINEAR);
    loop { wait(1); }
}

sub main() {
    var boss: int = spawn_enemy(0fx, 128fx, BOSS_HP, 0, 0, 0, boss_main);
    while enemy_alive(boss) == 1 { wait(1); }
    kill_all_enemies(KILL_SILENT);
    loop { wait(600); }
}
