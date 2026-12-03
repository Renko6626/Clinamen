// TH15 v1.00b Stage 6 BossCard3
// source: st06bs.ecl.txt:1207-1289 (entry) + at/at2/at3/at4/at5 (1291-1483)
// 「原始の神霊界」(Easy/Normal) / 「現代の神霊界」(Hard/Lunatic)
//
// OPENING_BUFFER=120 后生成源 Boss，由本体持有符卡段。
// 源 setInterrupt 超时窗口 3600 帧，
// TIME_LIMIT = 120 + 3600 + 4 = 3724。
// 入口 st06bs.ecl.txt:1211/1225 的 etCancel(640)、1231 funcSet(0)、1232 laserCancel、
// 1222-1223 killAllAsync/enmKillAll 在独立练习卡的新敌上均无对象，保留为注释/一次清弹调用。
// 1248-1249 的 movePosTime 保留；moveLimit(0,144,240,64) 对静止停在 (0,144) 的 boss 不生效，
// 且目标没有恒久限位写口，省略。
const TH15_FIREBALL_RED: int = 752;
const TH15_FIREBALL_PURPLE: int = 768;
const TH15_FIREBALL_BLUE: int = 784;
const TH15_FIREBALL_YELLOW: int = 800;

const TIME_LIMIT: int = 3724;
const OPENING_BUFFER: int = 120;
const SPELL_ID: int = 86;
const SOURCE_BONUS: int = 500000;

// 源每颗弹的 EX 记录（609/611）：
//   0x2  ANIM a=1        -> 出生退位移 4*speed = 0.8px，按已核口径在 fire 坐标里保留
//   0x100000 BRIGHT 0    -> 纯混合表现，省略
//   0x80000000 WAIT 200  -> @200
//   0x200000 VELTIME a=120, r=1.4/1.8, s=-999999(保留角) 或 -1.5707964
// 目标用 120 帧线性 step_speed 表达同一标量升速；方向与源 VELTIME 一致。
xformdef KEEP_RAMP(dest: fx) {
    @200 add_speed(0fx);
    step_speed(dest, 120 + 65536 * EASE_LINEAR);
}
// at() 的 VELTIME s=-1.5707964：200 帧后转向正上再升速。
xformdef TURN_UP_RAMP(dest: fx) {
    @200 add_speed(0fx);
    set_angle(-90deg);
    step_speed(dest, 120 + 65536 * EASE_LINEAR);
}

// ---- BossCard3_at (source 1291-1328): sprite 25, aim3 ring 1x1 ----
// 每外圈内 5 发；x 带 [D-C,D+C] 右移收窄，y 由 448 上移 208，弹角 90deg±10deg。
sub at_body(f0: fx, dest: fx) {
    var b: fx = 448fx;
    var c: fx = 160fx;
    var d: fx = -32fx * f0;
    for j in 0..16 {
        for k in 0..5 {
            var ux: fx = ((rand(65536) - 32768) as fx) / 32768;
            var x: fx = c * ux + d;
            var ua: fx = ((rand(65536) - 32768) as fx) / 32768;
            var a: angle = 90deg + (((1820fx * ua) as int) as angle);
            var uy: fx = ((rand(65536) - 32768) as fx) / 32768;
            var y: fx = b + 8fx * uy;
            x = x - 0.8fx * cos(a);
            y = y - 0.8fx * sin(a);
            _ = fire(TH15_FIREBALL_RED, 0, x, y, 0.2fx, a, TURN_UP_RAMP(dest), none);
            wait(1);
        }
        c = c - 10fx;
        d = d + 12fx * f0;
        b = b - 16fx;
    }
}
async sub at_async(f0: fx, dest: fx) { at_body(f0, dest); }

// ---- BossCard3_at2 (source 1330-1367): sprite 26 ----
// x 带 [D-C,D+C] 左移收窄，y 由 0 下移 270，弹角 90deg±10deg。
sub at2_body(f0: fx, dest: fx) {
    var b: fx = 0fx;
    var c: fx = 160fx;
    var d: fx = 32fx * f0;
    for j in 0..16 {
        for k in 0..5 {
            var ux: fx = ((rand(65536) - 32768) as fx) / 32768;
            var x: fx = c * ux + d;
            var ua: fx = ((rand(65536) - 32768) as fx) / 32768;
            var a: angle = 90deg + (((1820fx * ua) as int) as angle);
            var uy: fx = ((rand(65536) - 32768) as fx) / 32768;
            var y: fx = b + 0.13962634fx * uy;
            x = x - 0.8fx * cos(a);
            y = y - 0.8fx * sin(a);
            _ = fire(TH15_FIREBALL_PURPLE, 0, x, y, 0.2fx, a, KEEP_RAMP(dest), none);
            wait(1);
        }
        c = c - 10fx;
        d = d - 12fx * f0;
        b = b + 18fx;
    }
}
async sub at2_async(f0: fx, dest: fx) { at2_body(f0, dest); }

// ---- BossCard3_at3 (source 1369-1404): sprite 27 ----
// 每外圈内 8 发；x 由 -192 右移 78，y 带 [D-C,D+C] 下移，弹角 90deg±10deg。
sub at3_body(f0: fx, dest: fx) {
    var b: fx = -192fx;
    var c: fx = 192fx;
    var d: fx = 224fx - 48fx * f0;
    for j in 0..16 {
        for k in 0..8 {
            var uy: fx = ((rand(65536) - 32768) as fx) / 32768;
            var y: fx = c * uy + d;
            var ua: fx = ((rand(65536) - 32768) as fx) / 32768;
            var a: angle = 90deg + (((1820fx * ua) as int) as angle);
            var ux: fx = ((rand(65536) - 32768) as fx) / 32768;
            var x: fx = b + 0.15707964fx * ux;
            x = x - 0.8fx * cos(a);
            y = y - 0.8fx * sin(a);
            _ = fire(TH15_FIREBALL_BLUE, 0, x, y, 0.2fx, a, KEEP_RAMP(dest), none);
            wait(1);
        }
        c = c - 12fx;
        d = d + 16fx * f0;
        b = b + 18fx;
    }
}

// ---- BossCard3_at4 (source 1406-1441): sprite 28 ----
// 与 at3 镜像：x 由 192 左移 -78，y 带 [D-C,D+C] 上移。
sub at4_body(f0: fx, dest: fx) {
    var b: fx = 192fx;
    var c: fx = 192fx;
    var d: fx = 224fx + 48fx * f0;
    for j in 0..16 {
        for k in 0..8 {
            var uy: fx = ((rand(65536) - 32768) as fx) / 32768;
            var y: fx = c * uy + d;
            var ua: fx = ((rand(65536) - 32768) as fx) / 32768;
            var a: angle = 90deg + (((1820fx * ua) as int) as angle);
            var ux: fx = ((rand(65536) - 32768) as fx) / 32768;
            var x: fx = b + 0.15707964fx * ux;
            x = x - 0.8fx * cos(a);
            y = y - 0.8fx * sin(a);
            _ = fire(TH15_FIREBALL_YELLOW, 0, x, y, 0.2fx, a, KEEP_RAMP(dest), none);
            wait(1);
        }
        c = c - 12fx;
        d = d - 16fx * f0;
        b = b - 18fx;
    }
}
async sub at4_async(f0: fx, dest: fx) { at4_body(f0, dest); }

// ---- BossCard3_at5 (source 1443-1483): H/L only ----
// 每外圈内 8 发；半径 I 每外圈 +15。弹角 90deg+2pi*rand（整周），
// 出生点 = 角落 + I*(cos,sin)(F + pi/2*rand)。
// diffI(J,16,16,16,18)：Lunatic 外圈 18，其余用到本 sub 的 Hard 为 16。
sub at5_body(shape: int, ex: fx, ey: fx, base: angle, dest: fx, rings: int) {
    var r: fx = 0fx;
    for j in 0..rings {
        for k in 0..8 {
            var a: angle = 90deg + ((rand(65536) - 32768) as angle);
            var uo: fx = ((rand(65536) - 32768) as fx) / 32768;
            var oa: angle = base + (((16384fx * uo) as int) as angle);
            var x: fx = ex + r * cos(oa);
            var y: fx = ey + r * sin(oa);
            x = x - 0.8fx * cos(a);
            y = y - 0.8fx * sin(a);
            _ = fire(shape, 0, x, y, 0.2fx, a, KEEP_RAMP(dest), none);
            wait(1);
        }
        r = r + 15fx;
    }
}
async sub at5_async(shape: int, ex: fx, ey: fx, base: angle, dest: fx, rings: int) {
    at5_body(shape, ex, ey, base, dest, rings);
}

// ---- 源 BossCard3 主循环 (source 1176-1287) ----
async sub boss_attack() {
    // 入口清弹：独立卡入口没有残留敌弹；保留一次源 etCancel(640) 的等价清弹。
    clear_bullets_at(0fx, 128fx, 640fx, 0);
    // 1248: movePosTime(60, mode4=二次减速, 0, 144)
    move_to(60, 0fx, 144fx, EASE_QUAD_OUT);

    var f0: fx = 1fx;                  // %F0，每轮翻转
    var rank: int = global(GVAR_RANK);
    // 开段绑定任务晚一帧，首轮等待扣除这一帧。
    wait(119);
    loop {
        if rank >= 2 {
            // 1265: unless($DIFF>=2) -> H/L 四角 at5；L 速度 1.8，H 1.4。
            var dest: fx = 1.4fx;
            var rings: int = 16;
            if rank >= 3 {
                dest = 1.8fx;
                rings = 18;
            }
            spawn at5_async(TH15_FIREBALL_RED, -192fx, 0fx, 0deg, dest, rings);
            spawn at5_async(TH15_FIREBALL_PURPLE, 192fx, 0fx, 90deg, dest, rings);
            spawn at5_async(TH15_FIREBALL_BLUE, -192fx, 448fx, -90deg, dest, rings);
            at5_body(TH15_FIREBALL_YELLOW, 192fx, 448fx, 180deg, dest, rings);
        } else {
            if rank >= 1 {
                // 1272-1274: Normal 追加 at()/at2() async。
                spawn at_async(f0, 1.4fx);
                spawn at2_async(f0, 1.4fx);
            }
            // 1276-1277: at4() async + at3() 同步（同步调用阻塞 128 帧）。
            spawn at4_async(f0, 1.4fx);
            at3_body(f0, 1.4fx);
        }
        wait(400);                     // 1279
        f0 = -f0;                      // 1280
        wait(120);                     // 1176: wait(60)+wait(30)+wait(30)
    }
}

async sub boss_card() {
    set_hurtbox(28fx);   // source setHurtbox(56,56)：普通圆取 56*0.5
    set_hitbox(25fx);    // source setHitbox(50,50)：普通圆取 50*0.5；保留体碰
    spell_begin(0, SPELL_ID, boss_attack, TIME_LIMIT - OPENING_BUFFER - 2, SOURCE_BONUS, 0, 0);
    wait_spell();
}

async sub control() {
    set_invuln(65535);
    set_enemy_flag(ENEMY_NO_BODY, 1);
    wait(OPENING_BUFFER + 1);
    _ = spawn_enemy(0fx, 128fx, 28000, 0, 0, 0, boss_card);
    loop { wait(600); }
}

sub main() {
    _ = spawn_enemy(0fx, 0fx, 1000, 0, 0, 0, control);
    loop { wait(600); }
}
