// TH15 v1.00b st04 道中 MainSub01 首组镜像直线激光扇（源 898-916）+ ECir01(105-139)/ECir01_at(141-175)。
// 源 caller 为关卡 main 的 MainFront（STAGE，坐标原点），故 enmCreate 相对坐标即世界坐标。

const TIME_LIMIT: int = 1124;
const OPENING_BUFFER: int = 120;

// 源 laserNew(0, 0, 128, 0, 16)：L=targetLength 128，宽 16（<32 → 半高 4）。
// Line 的 0x2 位未设 → 判定段 [0.1L, 0.9L]；w=16 → 目标判定宽 8。
const BEAM_NEAR: fx = 12.8fx;
const BEAM_FAR: fx = 115.2fx;
const BEAM_WIDTH: fx = 8fx;
const BEAM_COLOR: int = 4;          // etSprite(0, 8, 4) 的色号

// 源 etSpeed 0.4；etEx WAIT(60) 后 ACCEL(a=120, r=0.1, s=-999999 保留当前角)。
const BEAM_SPEED: fx = 0.4fx;
const BEAM_ACCEL: fx = 0.1fx;
const BEAM_FRAMES: int = 180;

// 源 ECir01_at 的直线激光：出生在发射体位置，沿 %A 以源速度曲线外飞。
// 增长段（initialLength 0）按目标近似为出生即全长判定段，见 report。
async sub beam(h: int, ang: angle, x: fx, y: fx) {
    var px: fx = x;
    var py: fx = y;
    var c: fx = cos(ang);
    var s: fx = sin(ang);
    for t in 0..BEAM_FRAMES {
        var v: fx = BEAM_SPEED;
        if t >= 60 {
            v = BEAM_SPEED + BEAM_ACCEL * ((t - 60) as fx);
        }
        px = px + v * c;
        py = py + v * s;
        lz_origin(h, px, py);
        wait(1);
    }
    lz_cancel(h);   // 源已整体出屏；目标自身不会因平移回收
}

// 源 ECir01_at：%A = ANGLE_PLAYER + F0；每轮 etAngle+laserOn，等待后 %A -= F1（Easy 再减一次）。
// The wave owns the fan. The target gates future shots; existing beam tasks
// continue to move their lasers even if the emitting enemy has been defeated.
async sub fan(target: int, x: fx, y: fx, f0: angle, f1: angle) {
    wait(61);  // enemy's first task frame + 60 entrance + fan dispatch
    var ang: angle = atan2($player_y - y, $player_x - x) + f0;
    if ang >= 180deg { ang = ang - 360deg; }
    if ang < -180deg { ang = ang + 360deg; }
    var count: int = 20;
    var dt: int = 5;
    var step: angle = f1;
    if global(GVAR_RANK) == 0 {
        count = 10;
        dt = 10;
        step = f1 + f1;
    }
    for k in 0..count {
        if enemy_alive(target) == 0 { return; }
        var h: int = laser(BEAM_COLOR, x, y, ang, BEAM_FAR, BEAM_WIDTH, 0, 400, 0);
        lz_start(h, BEAM_NEAR);
        spawn beam(h, ang, x, y);
        wait(dt);
        ang = ang - step;
        if ang >= 180deg { ang = ang - 360deg; }
        if ang < -180deg { ang = ang + 360deg; }
    }
}

// 源 ECir01：REL 层 (-64,-128) 瞬时写入，60 帧二次减速回 (x,y)；+60 起 ECir01_at。
// +180 wait 后 moveVel(ANGLE_PLAYER,0)+moveSpeedTime(120,0,1.0) 朝自机漂移。
// 出生动画、flagSet(15)/flagClear(15)、掉落与音效按共用口径省略。
async sub ecir01(entry_x: fx, entry_y: fx, x: fx, y: fx) {
    // Creation precedes this task by one frame. Enter the field after protection is installed.
    set_invuln(60);
    move_to(0, entry_x, entry_y, EASE_LINEAR);
    set_hurtbox(12fx);              // setHurtbox(24,24) → 半径 12
    set_hitbox(8fx);                // setHitbox(16,16) → 半径 8
    move_to(60, x, y, EASE_QUAD_OUT);
    wait(60);
    wait(180);
    move_vel(0, aim_player(), 0fx, EASE_LINEAR);
    move_speed(120, 1fx, EASE_LINEAR);
    loop { wait(1000); }
}

// 源 MainSub01 898-916：F0/F1 成对快照给各子敌；H/L 与 L 额外发射体逐档保留。
sub spawn_ecir01(entry_x: fx, entry_y: fx, hp: int, x: fx, y: fx, f0: angle, f1: angle) {
    var target: int = spawn_enemy(entry_x, -240fx, hp, 0, 1000, 0, ecir01(entry_x, entry_y, x, y));
    if target >= 0 { spawn fan(target, x, y, f0, f1); }
}

async sub pattern() {
    wait(OPENING_BUFFER);
    spawn_ecir01(-192fx, 0fx, 600, -128fx, 128fx, 90deg, 15deg);
    if global(GVAR_RANK) >= 2 {
        spawn_ecir01(-32fx, -96fx, 300, 32fx, 32fx, 90deg, 15deg);
    }
    if global(GVAR_RANK) >= 3 {
        spawn_ecir01(16fx, -48fx, 200, 80fx, 80fx, 90deg, 15deg);
    }
    spawn_ecir01(64fx, 0fx, 600, 128fx, 128fx, -90deg, -15deg);
    if global(GVAR_RANK) >= 2 {
        spawn_ecir01(-96fx, -96fx, 300, -32fx, 32fx, -90deg, -15deg);
    }
    if global(GVAR_RANK) >= 3 {
        spawn_ecir01(-144fx, -48fx, 200, -80fx, 80fx, -90deg, -15deg);
    }
    wait(150);
}

async sub control() {
    set_invuln(65535);
    set_enemy_flag(ENEMY_NO_BODY, 1);
    phase_begin(0, pattern, TIME_LIMIT, 0);
    wait_spell();
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0fx, 0fx, 1000, 0, 0, 0, control);
    loop { wait(600); }
}
