// TH17 v1.00b Extra 关底第七符 BossCard7「勁疾技「マッスルエクスプロージョン」」。
// 源：st07bs.ecl.txt:1975-2033 (BossCard7), 2035-2130 (BossCard7_at)。
// 前驱 Boss7 (682-745) 只用于定位：独立段从 (0,128) 起步，无前段残弹，不执行 Boss7/下一段。
// 源 spellEx(97, 4800)：源 t=0 = 练习缓冲结束帧（卡帧 120），源超时在卡帧 4920。
// 本体显示 3000 -> 等效 HP 21000（符卡七倍，本体真实击破收符）。
// 保留：真实 HP/受击窗、真实发弹与源时钟、moveRand 限位运动、出生 ANIM 反退 4×初速。
// 省略（已批准/表现）：anm/playSound/fog/stars/EffChargePoint/drop/动物灵、timerReset/
// setInterrupt/lifeMarker、$B 初值、$A=2 与 %GF0（本卡无消费者）、bombShield（练习无炸弹）。

const TIME_LIMIT: int = 4920;      // 120 练习缓冲 + 源 4800
const OPENING_BUFFER: int = 120;
const SPELL_ID: int = 97;
const BOSS_HP: int = 21000;        // 源 lifeSet(3000) × 7

// 源图集逻辑行：type 4 color 13（半径 4）；EX SETSPRITE type 20 color 1（半径 7）。
const TH17_BALL: int = 416;
const TH17_OVAL: int = 672;

const SPEED0: fx = 0.04fx;         // etSpeed(0, 0.04, 1.0)，M=1 只用首速
const ANIM_BACKOFF: fx = 0.16fx;   // EX ANIM a=1: position -= 4×初速
const OFFSET_Y: fx = -32fx;        // etOffset(0, 0, -32)

// %B 用 1/1024 BAM 的整数累加，发弹时取整（源按 float 弧度逐发累加）。
const SUB: int = 1024;
const FULL_TURN: int = 65536 * SUB;  // 2π
const HALF_TURN: int = 32768 * SUB;  // π

// 源 EX 记录按 index 顺序执行，WAIT/VELTIME 阻塞游标；每发 etOn 复制整条链。
// 三组共用 EX128(a=200)：源保护期内触碰仍判命中，弹不因触碰而取消。
// 目标命中自机本身就保留活弹，本段禁炸弹且无中途清弹，沿用普通敌弹判定。
// G1（index 3..9 全是逐发写入）：WAIT(E+RAND%20) -> VELTIME a1 -> WAIT60 -> VELTIME a40 到 0.7。
// BRIGHT/ANIM 播放按批准口径省略；ANIM 反退并入出生距离。
xformdef CARD7_G1(wait_frames: int, v1: fx) {
    wait(wait_frames);
    @1 step_speed(v1, 1 + 65536 * EASE_LINEAR);
    wait(60);
    @40 step_speed(0.7fx, 40 + 65536 * EASE_LINEAR);
}

// G2：index 3 WAIT；4 VELTIME a60 到 -(1+0.5C)；5 VELTIME a60 到 -(1+1.5C)；
// 6 SETSPRITE(20,1) 换型并刷新基础半径；7 BRIGHT（视觉，省略）；
// 8 VELTIME a40 到 0.5+2.5C；9 VELTIME a30 到 1.0。
xformdef CARD7_G2(wait_frames: int, v1: fx, v2: fx, v3: fx) {
    wait(wait_frames);
    @60 step_speed(v1, 60 + 65536 * EASE_LINEAR);
    @60 step_speed(v2, 60 + 65536 * EASE_LINEAR);
    set_sprite_scaled(TH17_OVAL, 1);
    @40 step_speed(v3, 40 + 65536 * EASE_LINEAR);
    @30 step_speed(1fx, 30 + 65536 * EASE_LINEAR);
}

// G3（2109–2110）：WAIT(N) 后 DELETE(a=0)，弹龄 N 起已取消，继承的 5..9 槽不生效。
// 出生帧设置寿命 N，弹龄 0..N-1 各积分和判碰一次，末次判碰后回收。
xformdef CARD7_G3(wait_frames: int) {
    set_life(wait_frames);
}

// ---- 源 moveLimit(0,180,240,32) + moveRand(100,4,0.8) ----
// 实际限位 x∈[-120,120]、y∈[164,196]；方向抽样内区 x±60、y 172..188。
// 速度按已核口径线性降到 0（moveRand 的 mode 不覆盖速度槽）。
// 敌共享槽：int0 = 下一步计数，fx0/fx1 = 逻辑单位方向。
sub card_arm_next_step() {
    var k: int = self_int(0) + 1;
    set_self_int(0, k);
    var speed: fx = 0fx;
    if k < 100 { speed = ((100 - k) as fx) * 0.8fx / 100fx; }
    var nx: fx = $self_x + self_fx(0) * speed;
    var ny: fx = $self_y + self_fx(1) * speed;
    if nx < -120fx { nx = -120fx; }
    if nx > 120fx { nx = 120fx; }
    if ny < 164fx { ny = 164fx; }
    if ny > 196fx { ny = 196fx; }
    move_vel_xy(0, nx - $self_x, ny - $self_y, EASE_LINEAR);
}

sub card_idle() {
    set_self_fx(0, 0fx);
    set_self_fx(1, 0fx);
    set_self_int(0, 100);
}

sub card_begin_angle(a: angle) {
    set_self_fx(0, cos(a));
    set_self_fx(1, sin(a));
    set_self_int(0, 0);
    card_arm_next_step();
}

sub card_move_rand() {
    var r: int = rand(65536) - 32768;
    var a: int = r / 3;
    if $self_x < -60fx {
        a = r / 3;
    } else if $self_x > 60fx {
        a = r / 3 + 32768;
        if a > 32768 { a = a - 65536; }
    } else {
        a = r / 4;
        var choose: int = rand(65536) % 3;
        if $player_x > $self_x {
            if choose == 0 { a = a + 32768; }
        } else {
            if choose != 0 { a = a + 32768; }
        }
    }
    if $self_y < 172fx {
        if a < 0 { a = -a; }
    } else if $self_y > 188fx {
        if a < 0 { a = -a; }
        a = -a;
    }
    if a > -16906 && a < -15862 {
        if a < -16384 { a = -16906; } else { a = -15862; }
    } else if a > 15862 && a < 16906 {
        if a < 16384 { a = 15862; } else { a = 16906; }
    }
    card_begin_angle(a as angle);
}

sub card_wait(frames: int) {
    for i in 0..frames {
        wait(1);
        card_arm_next_step();
    }
}

// 同拍保留 F+F+2F 发。将 2F 拆半，单任务至多 40 发，前一帧派发以抵消首次调度延迟。
// G1/G2 各自抽取 C，先写入本弹的 EX，再按 2068–2073、2094–2099 递推。
async sub fire_g1(dist: fx, b0: int, step: int, count: int, e: int) {
    var c: fx = rand(32768) as fx / 32768;
    var r: fx = dist - ANIM_BACKOFF;
    for k in 0..count {
        var ang: angle = ((b0 + k * step + SUB / 2) / SUB) as angle;
        _ = fire(TH17_BALL, 13, $self_x + r * cos(ang), $self_y + OFFSET_Y + r * sin(ang),
                 SPEED0, ang, CARD7_G1(e + rand(20), 1fx + c * 2.5fx), none);
        c = c + 0.236068fx;
        if c > 1fx { c = c - 1fx; }
    }
}

async sub fire_g2(dist: fx, b0: int, step: int, count: int, e: int) {
    var c: fx = rand(32768) as fx / 32768;
    var r: fx = dist - ANIM_BACKOFF;
    for k in 0..count {
        var ang: angle = ((b0 + k * step + SUB / 2) / SUB) as angle;
        _ = fire(TH17_BALL, 13, $self_x + r * cos(ang), $self_y + OFFSET_Y + r * sin(ang),
                 SPEED0, ang, CARD7_G2(e + rand(20), -1fx - c * 0.5fx,
                                     -1fx - c * 1.5fx, 0.5fx + c * 2.5fx), none);
        c = c + 0.236068fx;
        if c > 1fx { c = c - 1fx; }
    }
}

async sub fire_g3(dist: fx, b0: int, step: int, count: int, e: int) {
    var r: fx = dist - ANIM_BACKOFF;
    for k in 0..count {
        var ang: angle = ((b0 + k * step + SUB / 2) / SUB) as angle;
        _ = fire(TH17_BALL, 13, $self_x + r * cos(ang), $self_y + OFFSET_Y + r * sin(ang),
                 SPEED0, ang, CARD7_G3(e + rand(20)), none);
    }
}

sub card7_at() {
    var f: int = 40;
    for i in 0..30 {
        var dist: fx = 80fx - (i as fx) * 1.8fx;
        var e: int = 60 - i;
        var b0: int = rand(65536) * SUB;
        var step: int = FULL_TURN / f;
        var b2: int = b0 + HALF_TURN / f;
        var b3: int = b2 + (HALF_TURN / 2) / f;  // source 2105: π / (2F)
        spawn fire_g1(dist, b0, step, f, e);
        spawn fire_g2(dist, b2, step, f, e);
        spawn fire_g3(dist, b3, HALF_TURN / f, f, e);
        spawn fire_g3(dist, b3 + HALF_TURN, HALF_TURN / f, f, e);
        if f > 10 { f = f - 9; }
        wait(1);
    }
}

async sub boss_card7() {
    // 练习缓冲：源 t=0 在卡帧 120（pattern 任务次帧首跑，故等 119）。
    wait(OPENING_BUFFER - 1);
    // 源 t=0：movePosTime(60,4,0,180)；+90 段才启用 moveLimit 并开始循环。
    move_to(60, 0fx, 180fx, EASE_QUAD_OUT);
    wait(90);
    card_idle();
    loop {
        // 源 BossCard7_988：wait(60) -> BossCard7_at -> wait(60) -> wait(100)
        // -> moveRand(100,4,0.8) 与 wait(100) 并行。
        card_wait(59);
        card7_at();
        card_wait(61);
        card_wait(100);
        card_move_rand();
        card_wait(100);
    }
}

async sub boss_main() {
    set_hurtbox(20fx);  // 源 setHurtbox(40,40)：方形取半边
    set_hitbox(24fx);   // 源 setHitbox(48,48)：方形取半边
    // 只加一次 120 帧练习缓冲；源符卡自身没有额外无敌窗。
    set_invuln(OPENING_BUFFER + 1);
    spell_begin(0, SPELL_ID, boss_card7, TIME_LIMIT, 0, 0, 0);
    wait_spell();
    move_vel(0, 0deg, 0fx, EASE_LINEAR);
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0fx, 128fx, BOSS_HP, 0, 0, 0, boss_main);
    loop { wait(600); }
}
