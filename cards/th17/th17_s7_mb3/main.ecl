// TH17 v1.00b Extra 中Boss 第三符 血戦「全霊鬼渡り」
// 源：st07mbs.ecl.txt:123–166 MBoss3（spellEx 90）→ 399–448 MBossCard3
//     450–461 Pos（仅写 $GI0，消费者 MBossCard3_at/at2b 未调用）
//     489–500 at2（六只 Phantom）· 599–626 MBossPhantom01 · 666–692 Phantom01_at

const TIME_LIMIT: int = 2700;      // 120 练习缓冲 + 源前奏 180 + 段内 2400
const OPENING_BUFFER: int = 120;
const INTRO_FRAMES: int = 180;     // MBoss3 setInvuln(180) + wait(180)
const SEGMENT_TIME: int = 2400;    // spellEx 90, 2400
const BOSS_HP: int = 16800;        // 源显示 2400 × 7
const SPELL_ID: int = 90;

const TH17_RICE: int = 480;        // etSprite(0, 8, 4)

// mb1 受击 48/体碰 40 为方形框，取半：24/20
const BOSS_HURT: fx = 24fx;
const BOSS_HIT: fx = 20fx;

// Phantom：setHurtbox(28)/setHitbox(16) 方形框取半
const PHANTOM_HURT: fx = 14fx;
const PHANTOM_HIT: fx = 8fx;

const ELLIPSE_OMEGA: int = 364;    // 0.034906585 rad/frame ≈ 2°
const MOVE_LIM_X: fx = 48fx;       // moveLimit(0,170,96,48) 后两参为完整宽高
const MOVE_LIM_Y: fx = 24fx;

// Phantom01_at：ANIM 出生反退后 WAIT 60，再 VELTIME 80 帧线性加到 2.0
xformdef PHANTOM_ACCEL {
    wait(60);
    step_speed(2fx, 80 + 65536 * EASE_LINEAR);
}

// ── 本体：MBoss3 入口 ───────────────────────────────────────────────────────
async sub boss_main() {
    set_hurtbox(BOSS_HURT);
    set_hitbox(BOSS_HIT);
    set_invuln(OPENING_BUFFER + INTRO_FRAMES);
    wait(OPENING_BUFFER);
    // movePosTime(90, 9, 0.0f, 170.0f)：mode 9 = 二次先加速后减速
    move_to(90, 0fx, 170fx, EASE_QUAD_IN_OUT);
    wait(INTRO_FRAMES);
    // MBossCard3：timerReset + spellEx(90, 2400, 1, ...)；超时即失败，不执行下一段
    spell_begin(0, SPELL_ID, boss_pattern, SEGMENT_TIME, 0, 0, 0);
    wait_spell();
    loop { wait(1); }
}

// MBossCard3：+90、+60 标签到 t150 首组；之后每 160 帧一组
async sub boss_pattern() {
    wait(150);
    loop {
        spawn_phantoms();
        boss_move_rand();
        wait(40);
    }
}

sub spawn_phantoms() {
    // MBossCard3_at2：相对本体生成，HP300，score 1000
    _ = spawn_enemy($self_x + 64fx, $self_y, 300, 0, 1000, 0, phantom_main);
    _ = spawn_enemy($self_x - 64fx, $self_y, 300, 0, 1000, 0, phantom_main);
    _ = spawn_enemy($self_x + 32fx, $self_y + 16fx, 300, 0, 1000, 0, phantom_main);
    _ = spawn_enemy($self_x - 32fx, $self_y + 16fx, 300, 0, 1000, 0, phantom_main);
    _ = spawn_enemy($self_x + 48fx, $self_y - 16fx, 300, 0, 1000, 0, phantom_main);
    _ = spawn_enemy($self_x - 48fx, $self_y - 16fx, 300, 0, 1000, 0, phantom_main);
}

// moveRand(120, mode4, 0.5)：方向按当前 FINAL 位置/限位内区/玩家横向抽一次后固定，
// 速度按速度槽原有 mode(线性) 从 0.5 降到 0；位置逐帧夹在 moveLimit 内。
sub boss_move_rand() {
    var r: int = rand(65536) - 32768;  // RANDRAD 域的有符号 BAM（π = 32768）
    var alpha: int = 0;
    if $self_x < -24fx {
        alpha = r / 3;
    } else if $self_x > 24fx {
        alpha = r / 3 + 32768;
        if alpha > 32768 { alpha = alpha - 65536; }
    } else {
        alpha = r / 4;
        var choose: int = rand(65536) % 3;
        if $player_x > $self_x {
            if choose == 0 { alpha = alpha + 32768; }
        } else {
            if choose != 0 { alpha = alpha + 32768; }
        }
    }
    if $self_y < 170fx - 12fx {
        if alpha < 0 { alpha = -alpha; }
    } else if $self_y > 170fx + 12fx {
        if alpha < 0 { alpha = -alpha; }
        alpha = -alpha;
    }
    // 原生 ±π/2 ± 0.05rad 护栏
    if alpha > -16906 && alpha < -15862 {
        if alpha < -16384 { alpha = -16906; } else { alpha = -15862; }
    } else if alpha > 15862 && alpha < 16906 {
        if alpha < 16384 { alpha = 15862; } else { alpha = 16906; }
    }
    var cx: fx = cos(alpha as angle);
    var cy: fx = sin(alpha as angle);
    for k in 1..121 {
        wait(1);
        var spd: fx = ((120 - k) as fx) / 120 * 0.5fx;
        var nx: fx = $self_x + spd * cx;
        var ny: fx = $self_y + spd * cy;
        if nx < -MOVE_LIM_X { nx = -MOVE_LIM_X; }
        if nx > MOVE_LIM_X { nx = MOVE_LIM_X; }
        if ny < 170fx - MOVE_LIM_Y { ny = 170fx - MOVE_LIM_Y; }
        if ny > 170fx + MOVE_LIM_Y { ny = 170fx + MOVE_LIM_Y; }
        move_vel_xy(0, nx - $self_x, ny - $self_y, EASE_LINEAR);
    }
}

// ── MBossPhantom01 ──────────────────────────────────────────────────────────
// 槽：int0 ABS 角、int1 β、int2 椭圆相位、int3 发布给发射的 FINAL_ANGLE
//     fx0/fx1 ABS 坐标、fx2 ABS 速率
async sub phantom_main() {
    set_invuln(65535);              // flagSet(1)：源永久禁伤，体碰保留
    set_hurtbox(PHANTOM_HURT);
    set_hitbox(PHANTOM_HIT);
    spawn phantom_shot();
    var beta: int = aim_player() as int;   // moveVel(%ANGLE_PLAYER, 0) 后的 ABS_ANGLE
    set_self_int(0, beta);
    set_self_int(1, beta);
    set_self_int(2, rand(65536) - 32768);  // %RANDRAD：−π..π
    set_self_fx(0, $self_x);
    set_self_fx(1, $self_y);
    set_self_fx(2, 0fx);
    phantom_apply();                // moveEllipseRel 设置当下按当前 θ 合成一次位置
    // 30 段 moveVelTime(10, mode4, %ANGLE_PLAYER, 1.6) + wait(10)
    for seg in 0..30 {
        var v0: fx = self_fx(2);
        var a0: int = self_int(0);
        var at: int = aim_player() as int;
        for k in 1..11 {
            wait(1);
            var t: fx = (k as fx) / 10;
            var u: fx = 1fx - t;
            var f: fx = 1fx - u * u;
            set_self_fx(2, v0 + (1.6fx - v0) * f);
            var d: int = at - a0;
            if d >= 32768 { d = d - 65536; }
            if d < -32768 { d = d + 65536; }
            set_self_int(0, a0 + (((d as fx) * f) as int));
            phantom_step();
        }
    }
    // moveVelTime(150, mode4, %ANGLE_PLAYER, 2.0)
    var fv0: fx = self_fx(2);
    var fa0: int = self_int(0);
    var fat: int = aim_player() as int;
    for k2 in 1..151 {
        wait(1);
        var t2: fx = (k2 as fx) / 150;
        var u2: fx = 1fx - t2;
        var f2: fx = 1fx - u2 * u2;
        set_self_fx(2, fv0 + (2fx - fv0) * f2);
        var d2: int = fat - fa0;
        if d2 >= 32768 { d2 = d2 - 65536; }
        if d2 < -32768 { d2 = d2 + 65536; }
        set_self_int(0, fa0 + (((d2 as fx) * f2) as int));
        phantom_step();
    }
    loop {
        wait(1);
        phantom_step();
    }
}

sub phantom_apply() {
    // REL 椭圆：s=0，r=10，β 固定；P = ABS + r·sin(θ−β)·(−sinβ, cosβ)
    var beta: int = self_int(1);
    var th: int = self_int(2);
    var srel: fx = sin((th - beta) as angle);
    var t: fx = 10fx * srel;
    var relx: fx = (0fx - t) * sin(beta as angle);
    var rely: fx = t * cos(beta as angle);
    var nx: fx = self_fx(0) + relx;
    var ny: fx = self_fx(1) + rely;
    var dx: fx = nx - $self_x;
    var dy: fx = ny - $self_y;
    set_self_int(3, atan2(dy, dx) as int);
    move_vel_xy(0, dx, dy, EASE_LINEAR);
}

sub phantom_step() {
    set_self_int(2, self_int(2) + ELLIPSE_OMEGA);
    var ang: int = self_int(0);
    var spd: fx = self_fx(2);
    set_self_fx(0, self_fx(0) + spd * cos(ang as angle));
    set_self_fx(1, self_fx(1) + spd * sin(ang as angle));
    phantom_apply();
}

// MBossPhantom01_at：每 22 帧一枚 rice/4，角以 %FINAL_ANGLE 为基准逐发加 ±2°
async sub phantom_shot() {
    wait(10);
    var a: int = self_int(3);
    var b: int = ((rand(65536) - 32768) * 364) / 32768;  // %RANDF2 * 0.034906585
    for i in 0..200 {
        wait(22);
        // ANIM 出生表现：沿真实弹角反退 4×初速
        var dx: fx = 0fx - 0.8fx * cos(a as angle);
        var dy: fx = 0fx - 0.8fx * sin(a as angle);
        _ = fire(TH17_RICE, 4, $self_x + dx, $self_y + dy, 0.2fx, a as angle, PHANTOM_ACCEL, none);
        a = a + b;
    }
}

sub main() {
    _ = spawn_enemy(0fx, 128fx, BOSS_HP, 0, 0, 0, boss_main);
    loop { wait(600); }
}
