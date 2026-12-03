// th15_s6_b11 — Stage 6 BossCard7 純符「純粋な弾幕地獄」/ 純符「ピュアリーバレットヘル」
// 源: st06bs.ecl.txt Boss7(674-736) -> BossCard7(1821-1914) + at/at2/at2b/at3/at3b/at4.
// 本体承载 56000 等效 HP，血线与旧卡计时并行检查。
// 源 Boss() 入场充能期 flagSet(3) 禁体碰, Boss7 入口 flagClear(3); 本卡从 Boss7 入口开始,
// 故真实 Boss 保持体碰: set_hitbox(25) = 源 setHitbox(50,50), set_hurtbox(28) = 源 setHurtbox(56,56).
// Boss4_pos(576-585) 只是每帧 enm322(3,0); enm322 公开手册待核且无目标 API, 未接入, 见 report.
// 源入口的 drop/anm/playSound/章节 setChapter/unknown569 与 Boss4_pos 按共用/表现口径省略.

const TIME_LIMIT: int = 7484;
const OPENING_BUFFER: int = 120;
const SLOT_FRAMES: int = TIME_LIMIT - OPENING_BUFFER - 2;
const SOURCE_PRELUDE: int = 160 + 4;

// TH15 type 5 -> TH15_BALL2, type 20 -> TH15_OVAL (touhou-bullets.ecl 合成映射)
const TH15_BALL2: int = 432;
const TH15_OVAL: int = 672;

// ---- 以下每个源发射器闭包各占一个 async 任务, 用自己的 shooter 槽 0 ----

// BossCard7_at (源 C=0): mode3 固定整周环, base pi/2 (整环等价), 每波 32px 随机极坐标偏移.
// type5/color2, 初速 2.0; etDist48 + ANIM 退位移 -4*2 => 净出生距离 40.
async sub at_ring() {
    var rank: int = global(GVAR_RANK);
    var cnt: int = 22;
    var pause: int = 30;
    if rank == 0 { cnt = 15; }
    if rank == 1 { cnt = 22; }
    if rank == 2 { cnt = 24; }
    if rank == 3 { cnt = 28; pause = 20; }
    sh_reset(0);
    sh_sprite(0, TH15_BALL2, 2);
    sh_ring(0, 1);
    sh_aim(0, 0);
    sh_count(0, cnt, 1);
    sh_speed(0, 2fx, 0fx);
    sh_angle(0, 90deg, 0deg);   // 源 etAngle(pi/2,0): 整环相位固定
    sh_dist(0, 40fx);           // etDist48 - 4*2.0
    loop {
        sh_offset_rad(0, rand(65536) as angle, 32fx);   // 每波一次 %RANDRAD 偏移
        sh_fire(0);
        wait(pause);
    }
}

// BossCard7_at2 (源 C=1): mode3 整周环, base 每波随机; 绝对出弹点 (96,144) + 32px 随机极偏移.
// type5/color4. 初速 E/N 1.0, H 1.4, L 1.9; etDist48 - 4*v 为净出生距离.
async sub at2_ring() {
    var rank: int = global(GVAR_RANK);
    var cnt: int = 10;
    var spd: fx = 1fx;
    var net: fx = 44fx;
    var pause: int = 40;
    if rank == 0 { cnt = 7; }
    if rank == 1 { cnt = 10; }
    if rank == 2 { cnt = 10; spd = 1.4fx; net = 42.4fx; }
    if rank == 3 { cnt = 10; spd = 1.9fx; net = 40.4fx; pause = 30; }
    sh_reset(0);
    sh_sprite(0, TH15_BALL2, 4);
    sh_ring(0, 1);
    sh_aim(0, 0);
    sh_count(0, cnt, 1);
    sh_speed(0, spd, 0fx);
    sh_dist(0, net);
    sh_offset_abs(0, 96fx, 144fx);   // 源 etOffsetAbs(96,144), 世界绝对点
    loop {
        sh_angle(0, rand(65536) as angle, 0deg);        // etAngle(%RANDRAD): 先抽环相位
        sh_offset_rad(0, rand(65536) as angle, 32fx);   // 再抽极偏移
        sh_fire(0);
        wait(pause);
    }
}

// BossCard7_at2b (源 C=2): 同 at2, 出弹点 (-96,144).
async sub at2b_ring() {
    var rank: int = global(GVAR_RANK);
    var cnt: int = 10;
    var spd: fx = 1fx;
    var net: fx = 44fx;
    var pause: int = 40;
    if rank == 0 { cnt = 7; }
    if rank == 1 { cnt = 10; }
    if rank == 2 { cnt = 10; spd = 1.4fx; net = 42.4fx; }
    if rank == 3 { cnt = 10; spd = 1.9fx; net = 40.4fx; pause = 30; }
    sh_reset(0);
    sh_sprite(0, TH15_BALL2, 4);
    sh_ring(0, 1);
    sh_aim(0, 0);
    sh_count(0, cnt, 1);
    sh_speed(0, spd, 0fx);
    sh_dist(0, net);
    sh_offset_abs(0, -96fx, 144fx);   // 源 etOffsetAbs(-96,144)
    loop {
        sh_angle(0, rand(65536) as angle, 0deg);
        sh_offset_rad(0, rand(65536) as angle, 32fx);
        sh_fire(0);
        wait(pause);
    }
}

// BossCard7_at3 (源 C=3): mode3 整周环, 出弹点 (160,160), type5/color6.
// 初速 E1.5/N2.0/H2.4/L2.5; 发射间隔 E120/N110/H100/L60.
async sub at3_ring() {
    var rank: int = global(GVAR_RANK);
    var cnt: int = 52;
    var spd: fx = 2fx;
    var net: fx = 40fx;
    var pause: int = 110;
    if rank == 0 { cnt = 40; spd = 1.5fx; net = 42fx; pause = 120; }
    if rank == 1 { cnt = 52; spd = 2fx; net = 40fx; pause = 110; }
    if rank == 2 { cnt = 52; spd = 2.4fx; net = 38.4fx; pause = 100; }
    if rank == 3 { cnt = 52; spd = 2.5fx; net = 38fx; pause = 60; }
    sh_reset(0);
    sh_sprite(0, TH15_BALL2, 6);
    sh_ring(0, 1);
    sh_aim(0, 0);
    sh_count(0, cnt, 1);
    sh_speed(0, spd, 0fx);
    sh_dist(0, net);
    sh_offset_abs(0, 160fx, 160fx);   // 源 etOffsetAbs(160,160)
    loop {
        sh_angle(0, rand(65536) as angle, 0deg);
        sh_offset_rad(0, rand(65536) as angle, 32fx);
        sh_fire(0);
        wait(pause);
    }
}

// BossCard7_at3b (源 C=4): 同 at3, 出弹点 (-160,160).
async sub at3b_ring() {
    var rank: int = global(GVAR_RANK);
    var cnt: int = 52;
    var spd: fx = 2fx;
    var net: fx = 40fx;
    var pause: int = 110;
    if rank == 0 { cnt = 40; spd = 1.5fx; net = 42fx; pause = 120; }
    if rank == 1 { cnt = 52; spd = 2fx; net = 40fx; pause = 110; }
    if rank == 2 { cnt = 52; spd = 2.4fx; net = 38.4fx; pause = 100; }
    if rank == 3 { cnt = 52; spd = 2.5fx; net = 38fx; pause = 60; }
    sh_reset(0);
    sh_sprite(0, TH15_BALL2, 6);
    sh_ring(0, 1);
    sh_aim(0, 0);
    sh_count(0, cnt, 1);
    sh_speed(0, spd, 0fx);
    sh_dist(0, net);
    sh_offset_abs(0, -160fx, 160fx);   // 源 etOffsetAbs(-160,160)
    loop {
        sh_angle(0, rand(65536) as angle, 0deg);
        sh_offset_rad(0, rand(65536) as angle, 32fx);
        sh_fire(0);
        wait(pause);
    }
}

// BossCard7_at4 (源 C=5): mode5 半路错开整周环, 24 路, base pi/2 + pi/24, 每 10 帧一波.
// type20/color3, 初速 4.0; etDist64 - 4*4 => 净出生距离 48. 无偏移/无随机.
async sub at4_ring() {
    sh_reset(0);
    sh_sprite(0, TH15_OVAL, 3);
    sh_ring(0, 1);
    sh_aim(0, 0);
    sh_count(0, 24, 1);
    sh_speed(0, 4fx, 0fx);
    sh_angle(0, 90deg + ((32768 / 24) as angle), 0deg);   // mode5: alpha + pi/N
    sh_dist(0, 48fx);                                     // etDist64 - 4*4.0
    loop {
        sh_fire(0);
        wait(10);
    }
}

// ---- 真实 Boss: 承载原 Boss7/BossCard7 排程 ----
async sub boss_attack() {
    // Boss7 充能 wait 80+30+50 = 160; 两处 +2 章节计时门中 Boss7 的按章节状态省略,
    // BossCard7 timerReset 前的 +2/+2 = 4 保留 (anmPlay/playSound 纯表现省略, 时序保留)
    wait(159);
    wait(4);
    // timerReset(t0) 后 +90 首波 (BossCard7 +90 门 -> 脚本时间 94)
    wait(90);
    spawn at_ring();
    // 血线按 ×7 换算，时钟阈值保留旧卡的无射击变招帧。
    while $self_hp > 38500 && spell_timer() > SLOT_FRAMES - SOURCE_PRELUDE - 1800 { wait(1); }
    clear_bullets_at($self_x, $self_y, 640fx, 0);  // 源 etClear(640)
    spawn at2_ring();
    spawn at2b_ring();
    while $self_hp > 24500 && spell_timer() > SLOT_FRAMES - SOURCE_PRELUDE - 3600 { wait(1); }
    clear_bullets_at($self_x, $self_y, 640fx, 0);  // 源 etClear(640)
    spawn at3_ring();
    spawn at3b_ring();
    while $self_hp > 8400 && spell_timer() > SLOT_FRAMES - SOURCE_PRELUDE - 5400 { wait(1); }
    spawn at4_ring();                            // 源此处不清弹
    wait_spell();
}

async sub boss_main() {
    set_hitbox(25fx);
    set_hurtbox(28fx);
    set_invuln(180);
    move_to(0, 0fx, 128fx, EASE_LINEAR);
    spell_begin(0, 102, boss_attack, SLOT_FRAMES, 500000, 0, 0);
    wait_spell();
}

async sub control() {
    set_invuln(65535);
    set_enemy_flag(ENEMY_NO_BODY, 1);
    wait(OPENING_BUFFER + 1);
    // 在出生帧避开自机上行射击，初始化保护后移到本体原位。
    _ = spawn_enemy(0fx, 600fx, 56000, 0, 0, 0, boss_main);
    loop { wait(600); }
}

sub main() {
    _ = spawn_enemy(0fx, 0fx, 1000, 0, 0, 0, control);
    loop { wait(600); }
}
