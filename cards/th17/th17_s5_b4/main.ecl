// TH17 v1.00b Stage 5 关底 BossCard2 · 埴輪「剣士埴輪」
// 源：st05bs.ecl.txt:730-822（段本体）、824-845/847-877（内/外使魔）、
//     879-936/971-998（死亡旗与两种子发射）、938-969（本体异步环）。
// 练习缓冲 120 帧计入 TIME_LIMIT；源 2700 帧从 timerReset 起。

const TIME_LIMIT: int = 2820;
const OPENING_BUFFER: int = 120;
const BOSS_HP: int = 16100;       // 显示 HP 2300 ×7（本作符卡等效尺度）
const FAMILIAR_HP: int = 1800;    // 使魔是普通敌，不套七倍
const CARD_ID: int = 48;

// 源 etEx ANIM(a=1) 的出生反退（position -= 4*velocity）由出弹点后移 4 帧速实现；
// 其后的独立 WAIT 保留为槽内等待。
xformdef BULLET_ANIM {
    wait(35);
}

// 源 BossCard2_at2 的弹：ANIM → WAIT 20 → VELTIME(30, 当前角, 3→1)
xformdef RING_BULLET {
    wait(20);
    step_speed(1fx, 30);
}

// 源 BossCard2_at：红刀固定方向，任务开始时取玩家角，单发间隔 3 帧。
sub fire_red_fan() {
    var rk: int = global(GVAR_RANK);
    var n: int = 5;
    var sp: fx = 2fx;
    if rk >= RANK_NORMAL { n = 10; sp = 3fx; }
    if rk >= RANK_HARD { n = 15; sp = 4fx; }
    if rk >= RANK_LUNATIC { n = 20; sp = 4.5fx; }
    var a: angle = aim_player();
    var back: fx = 4fx * sp;
    for i in 0..n {
        _ = fire(TH17_DAGGER, 3, $self_x - back * cos(a), $self_y - back * sin(a),
                 sp, a, BULLET_ANIM, none);
        wait(3);
    }
}

// 源 BossCard2_at3：蓝刀环，每轮一次 RANDRAD 作基角，单发均匀角步进 2π/N，每帧一发。
sub fire_blue_ring() {
    var rk: int = global(GVAR_RANK);
    var n: int = 10;
    var sp: fx = 1.5fx;
    if rk >= RANK_NORMAL { n = 20; }
    if rk >= RANK_HARD { n = 25; sp = 2fx; }
    if rk >= RANK_LUNATIC { n = 30; sp = 2.5fx; }
    var base: angle = rand(65536) as angle;
    var back: fx = 4fx * sp;
    for i in 0..n {
        var a: angle = base + (((i * 65536) / n) as angle);
        _ = fire(TH17_DAGGER, 1, $self_x - back * cos(a), $self_y - back * sin(a),
                 sp, a, BULLET_ANIM, none);
        wait(1);
    }
}

// 内对：红后蓝，移速全档 2.2。
async sub atet_main() {
    set_hurtbox(24fx);
    set_hitbox(18fx);
    wait(80);
    loop {
        move_vel(0, aim_player(), 2.2fx, EASE_LINEAR);
        move_vel(100, aim_player(), 0fx, EASE_QUAD_OUT);
        fire_red_fan();
        wait(50);
        fire_blue_ring();
        wait(50);
    }
}

// 外对初生：蓝后红，移速 E 1.7 / N·H 2.0 / L 2.2。
async sub atet2_main() {
    set_hurtbox(24fx);
    set_hitbox(18fx);
    wait(80);
    loop {
        var sp: fx = 1.7fx;
        if global(GVAR_RANK) >= RANK_NORMAL { sp = 2fx; }
        if global(GVAR_RANK) >= RANK_LUNATIC { sp = 2.2fx; }
        move_vel(0, aim_player(), sp, EASE_LINEAR);
        move_vel(100, aim_player(), 0fx, EASE_QUAD_OUT);
        fire_blue_ring();
        wait(50);
        fire_red_fan();
        wait(50);
    }
}

// 源 BossCard2_at2：本体异步环，type31/color2，15/40/40/40 路，每 100 帧一圈，
// 每轮 RANDRAD 整体基角，初速 3。
async sub boss_ring() {
    var n: int = 15;
    if global(GVAR_RANK) >= RANK_NORMAL { n = 40; }
    wait(200);
    loop {
        var base: angle = rand(65536) as angle;
        for i in 0..n {
            var a: angle = base + (((i * 65536) / n) as angle);
            _ = fire(TH17_ARROW, 2, $self_x - 12fx * cos(a), $self_y - 12fx * sin(a),
                     3fx, a, RING_BULLET, none);
        }
        wait(100);
    }
}

async sub boss_card2_pattern() {
    wait(OPENING_BUFFER);
    move_to(60, 0fx, 128fx, EASE_QUAD_OUT);
    wait(90);
    spawn boss_ring();
    var h0: int = spawn_enemy($self_x - 64fx, $self_y + 16fx, FAMILIAR_HP, 0, 0, 0, atet_main);
    var h1: int = spawn_enemy($self_x + 64fx, $self_y + 16fx, FAMILIAR_HP, 0, 0, 0, atet_main);
    wait(35);
    var h2: int = spawn_enemy($self_x - 144fx, $self_y + 48fx, FAMILIAR_HP, 0, 0, 0, atet2_main);
    var h3: int = spawn_enemy($self_x + 144fx, $self_y + 48fx, FAMILIAR_HP, 0, 0, 0, atet2_main);
    // 源 BossCard2_1820：先查内对，隔 150 帧查外对，周期 300。
    // 只在实际死亡补建（死亡/悬垂句柄 hp <= 0，含 -1）；每次独立抽 RANDF2×32 的连续偏移。
    // 源 807/812 的外侧补建调用的是 AtEt（非 AtEt2），此处保留。
    loop {
        wait(150);
        if enemy_hp(h0) <= 0 {
            h0 = spawn_enemy($self_x - 64fx + (((rand(65536) - 32768) as fx) / 1024), $self_y + 16fx,
                             FAMILIAR_HP, 0, 0, 0, atet_main);
        }
        if enemy_hp(h1) <= 0 {
            h1 = spawn_enemy($self_x + 64fx + (((rand(65536) - 32768) as fx) / 1024), $self_y + 16fx,
                             FAMILIAR_HP, 0, 0, 0, atet_main);
        }
        wait(150);
        if enemy_hp(h2) <= 0 {
            h2 = spawn_enemy($self_x - 144fx + (((rand(65536) - 32768) as fx) / 1024), $self_y + 48fx,
                             FAMILIAR_HP, 0, 0, 0, atet_main);
        }
        if enemy_hp(h3) <= 0 {
            h3 = spawn_enemy($self_x + 144fx + (((rand(65536) - 32768) as fx) / 1024), $self_y + 48fx,
                             FAMILIAR_HP, 0, 0, 0, atet_main);
        }
    }
}

// 真实 Boss 本体承载段事件与可削 HP；体碰/受击框取源 Boss 入口 40x40 / 48x48 的内切圆。
async sub boss_main() {
    set_hurtbox(20fx);
    set_hitbox(24fx);
    set_invuln(OPENING_BUFFER);
    spell_begin(0, CARD_ID, boss_card2_pattern, TIME_LIMIT, 0, 0, 0);
    wait_spell();
}

sub main() {
    var boss: int = spawn_enemy(0fx, 128fx, BOSS_HP, 0, 0, 0, boss_main);
    loop {
        if enemy_alive(boss) == 0 {
            // 段结束只结算本段：源下一段入口会 enmKillAll，这里同步收掉存活使魔。
            kill_all_enemies(KILL_SILENT);
            loop { wait(60); }
        }
        wait(1);
    }
}
