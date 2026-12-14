// TH17 v1.00b Extra 关底 第九符 spellEx 99「鬼形のホイポロイ」 (耐久符)。
// 入口 st07bs.ecl.txt:865-906 Boss9 -> 2240-2340 BossCard9；子敌 2465-2575。
// 源 3000 显示 HP ×7 = 21000 等效；独立段 (0,128) 起步，前奏 180 帧内移向 (0,224)。
const TIME_LIMIT: int = 6180;      // 120 练习缓冲 + 180 源前奏 + 5880 符卡
const OPENING_BUFFER: int = 120;
const SPELL_TIME: int = 5880;      // 源 spellEx(99,5880,...) 计时
const BOSS_HP: int = 21000;        // 3000×7 等效，耐久符全程不掉
const SPELL_ID: int = 99;

// 目标 TH17 弹型行（源色号另传）。
const TH17_BALL2: int = 432;           // 源 etSprite(5,13)：连续弹
const TH17_FIREBALL_RED: int = 752;    // 源 etSprite(25,0)：自然到达反击
const TH17_FIREBALL_PURPLE: int = 768; // 源 etSprite(26,0)：击破反击

// globals 自由段：每只子敌 4 槽（状态/句柄/判定帧 x/判定帧 y，按 1/32px 保存）。
// 峰值同时在场 ≤75（后两批 30+45 交叠），环式复用 96 槽：复用间距远超自然寿命。
const MAXC: int = 96;
const ST_BASE: int = 16;   // 0=空 1=存活 2=自然到达
const HS_BASE: int = 112;
const X_BASE: int = 208;
const Y_BASE: int = 304;

// Boss 敌共享槽（Boss 主任务 / 模式任务 / 监视任务共享）。
const GI0_SELF: int = 0;      // int: 反击弹数（源 $GI0），逐次 +3 上限 <80
const CURSOR_SELF: int = 1;   // int: 子敌注册序号
const GF0_SELF: int = 0;      // fx: 反击二段目标速（源 %GF0），逐次 +0.2 上限 <5

// 子敌共享槽（子敌主任务 / 发弹子任务共享）。
const ANG_SELF: int = 0;      // int: 本帧运动角 BAM（源 %FINAL_ANGLE）

// 源出生 ANIM：出生位置沿真实弹角反退 4×初速（连续/击破弹初速 2 → 8px）。
xformdef SLOW_XFORM {
    offscreen_keep(65535);
    step_speed(0.5fx, 60 + 65536 * EASE_LINEAR);   // 源 VELTIME 60 → 0.5
    wait(5);
check_playfield:
    // 源 :2555–2575 的连续弹从第 6 次更新起，用 16×16 飞行图在位移后判出界。
    @1 set_life(at_effect(1 + 65534 * (
        ($self_x + $self_vx > -200fx) && ($self_x + $self_vx < 200fx) &&
        ($self_y + $self_vy > -72fx) && ($self_y + $self_vy < 456fx)
    )));
    goto check_playfield;
}
xformdef ARR_XFORM(tgt: fx) {
    step_speed(tgt, 60 + 65536 * EASE_LINEAR);     // 源 VELTIME 60 → 1.0+RANDF2*0.4，初速 0
}
xformdef DEATH_XFORM(tgt: fx) {
    @60 step_speed(0.5fx, 60 + 65536 * EASE_LINEAR); // 第一段 VELTIME 60 → 0.5
    step_speed(tgt, 60 + 65536 * EASE_LINEAR);       // 第二段 VELTIME 60 → %GF0
}

sub main() {
    _ = spawn_enemy(0.0fx, 128.0fx, BOSS_HP, 0, 0, 0, boss_main);
    loop { wait(1); }
}

async sub boss_main() {
    // 耐久符：本体受击半径沿用 30，但禁伤且无体碰（源 2156 上段 + 本段 spellTimeout）。
    set_hurtbox(30.0fx);
    set_enemy_flag(ENEMY_NO_BODY, 1);
    set_invuln(65535);
    wait(OPENING_BUFFER);
    // 源 Boss9：movePosTime(120,4,0,224) 与 wait(180) 并行。
    move_to(120, 0.0fx, 224.0fx, EASE_QUAD_OUT);
    wait(180);
    spawn phantom_watch();
    // 源 BossCard9：spellEx(99,5880,0) + spellTimeout()（耐久符，到时收符）。
    spell_begin(0, SPELL_ID, card9_pattern, SPELL_TIME, 100000, SPELL_SURVIVAL, 0);
    wait_spell();
    // 源 :2270 时限中断：单段到此结束，静默停止独立子敌和反击发射体。
    kill_all_enemies(KILL_SILENT);
    loop { wait(1); }
}

// 源 BossCard9 九批；A/om/HP 按源，GI0/GF0 每批重设 10/2.0。
async sub card9_pattern() {
    wait(90);
    fire_batch(10, 182bam, 250);
    wait(660);
    fire_batch(15, -182bam, 250);
    wait(660);
    fire_batch(20, 182bam, 250);
    wait(660);
    fire_batch(25, -182bam, 250);
    wait(660);
    fire_batch(30, 182bam, 250);
    wait(660);
    fire_batch(30, -182bam, 250);
    wait(600);
    fire_batch(30, 237bam, 250);
    wait(520);
    fire_batch(30, -237bam, 250);
    wait(700);
    fire_batch(45, 273bam, 800);
    wait(520);
    loop { wait(1000); }
}

// 源 BossCard9_at：同帧创建 A 只子敌，相位自 π/2 起每只 +2π/A，半径 295，圆心 (0,224)。
sub fire_batch(n: int, om: angle, hp: int) {
    set_self_int(GI0_SELF, 10);
    set_self_fx(GF0_SELF, 2.0fx);
    for i in 0..n {
        var ph: angle = (16384 + (i * 65536) / n) as angle;
        var px: fx = 295.0fx * cos(ph);
        var py: fx = 224.0fx + 295.0fx * sin(ph);
        var idx: int = self_int(CURSOR_SELF);
        set_self_int(CURSOR_SELF, (idx + 1) % MAXC);
        var h: int = spawn_enemy(px, py, hp, 0, 0, 0, phantom_main(idx, ph, om));
        if h != -1 {
            set_global(HS_BASE + idx, h);
            set_global(X_BASE + idx, (px * 32fx) as int);
            set_global(Y_BASE + idx, (py * 32fx) as int);
            set_global(ST_BASE + idx, 1);
        }
    }
}

// 源 BossPhantom09：受击 28/2=14、体碰 16/2=8；收缩圆（r0=295, d=-0.405）叠加。
// 到达圆心 → 自然反击；被击破 → 由监视任务派发击破反击。
async sub phantom_main(idx: int, phase: angle, om: angle) {
    set_hurtbox(14.0fx);
    set_hitbox(8.0fx);
    set_self_int(ANG_SELF, phase as int);
    spawn phantom_fire();
    var theta: angle = phase;
    var r: fx = 295.0fx;
    loop {
        var rn: fx = r - 0.405fx;
        var tn: angle = theta + om;
        if rn <= 0fx {
            var aa: angle = atan2(-r * sin(theta), -r * cos(theta));
            move_to(0, 0.0fx, 224.0fx, EASE_LINEAR);
            var rv: fx = (rand(65536) - 32768) as fx / 32768;
            var tgt: fx = 1.0fx + rv * 0.4fx;     // 源 VELTIME 目标 1.0+RANDF2*0.4
            set_global(X_BASE + idx, 0);
            set_global(Y_BASE + idx, 224 * 32);
            wait(10); // 源 at2 在等待前锁定参数，等待期间仍可被击破
            set_global(ST_BASE + idx, 2);
            _ = fire(TH17_FIREBALL_RED, 0, 0.0fx, 224.0fx, 0.0fx, aa, ARR_XFORM(tgt), none);
            return;
        }
        var dx: fx = rn * cos(tn) - r * cos(theta);
        var dy: fx = rn * sin(tn) - r * sin(theta);
        set_self_int(ANG_SELF, atan2(dy, dx) as int);
        set_global(X_BASE + idx, (($self_x + dx) * 32fx) as int);   // 供击破反击取最后位置
        set_global(Y_BASE + idx, (($self_y + dy) * 32fx) as int);
        move_vel_xy(0, dx, dy, EASE_LINEAR);      // 阶段 5 积分到下一圆点
        r = rn;
        theta = tn;
        wait(1);
    }
}

// 源 BossPhantom09_at：每 60 帧沿当前运动角发 1 颗，speed 2.0 → 0.5，共 100 次。
async sub phantom_fire() {
    for i in 0..100 {
        wait(60);
        var ang: angle = self_int(ANG_SELF) as angle;
        var bx: fx = $self_x - 8.0fx * cos(ang);
        var by: fx = $self_y - 8.0fx * sin(ang);
        _ = fire(TH17_BALL2, 13, bx, by, 2.0fx, ang, SLOW_XFORM, none);
    }
}

// 监视存活子敌：消失时区分自然到达(2)与击破(1) 并派发击破反击；位置由子敌自行写入。
async sub phantom_watch() {
    loop {
        // 结算清场不触发源 :2549 的击破反击。
        if spell_timer() < 0 { return; }
        for i in 0..MAXC {
            var st: int = global(ST_BASE + i);
            if st == 1 {
                var h: int = global(HS_BASE + i);
                if enemy_alive(h) == 0 {
                    var px: fx = (global(X_BASE + i) as fx) / 32fx;
                    var py: fx = (global(Y_BASE + i) as fx) / 32fx;
                    launch_burst(px, py);
                    set_global(ST_BASE + i, 0);
                }
            } else if st == 2 {
                var h2: int = global(HS_BASE + i);
                if enemy_alive(h2) == 0 {
                    set_global(ST_BASE + i, 0);
                }
            }
        }
        wait(1);
    }
}

// 源 BossPhantom09DeadFunc/DeadAt：击破时在原位创建 100HP 发射体，配置后 wait(10) 开火。
// 源 GI0/GF0 为全局，逐次击破递增（GI0<80 +3，GF0<5.0 +0.2），每批由 fire_batch 重设。
sub launch_burst(px: fx, py: fx) {
    var n: int = self_int(GI0_SELF);
    var tgt2: fx = self_fx(GF0_SELF);
    if n < 80 { set_self_int(GI0_SELF, n + 3); }
    if tgt2 < 5.0fx { set_self_fx(GF0_SELF, tgt2 + 0.2fx); }
    var rnd: angle = (rand(65536) - 32768) as angle;   // 源 RANDRAD
    _ = spawn_enemy(px, py, 100, 0, 0, 0, dead_at(n, tgt2, rnd));
}

// st07bs:2494 flagSet(288)，沿用三面同类发射体的无伤、无体碰口径。
async sub dead_at(n: int, tgt2: fx, rnd: angle) {
    set_invuln(65535);
    set_hurtbox(0fx);
    set_hitbox(0fx);
    set_enemy_flag(ENEMY_NO_BODY, 1);
    wait(10);
    sh_reset(0);
    sh_sprite(0, TH17_FIREBALL_PURPLE, 0);
    sh_ring(0, 1);                                     // 源 etAim 3：整周环，基角 rnd
    sh_count(0, n, 1);
    sh_speed(0, 2.0fx, 0fx);
    sh_angle(0, rnd, 0deg);
    sh_xform(0, DEATH_XFORM(tgt2));
    sh_dist(0, -8.0fx);                                // ANIM 反退 4×2.0

    sh_fire(0);
    return;
}
