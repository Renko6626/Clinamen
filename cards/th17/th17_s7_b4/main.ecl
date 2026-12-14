// TH17 v1.00b st07bs.ecl BossCard2 (Extra, spellEx 92, 勁疾技「ライトニングネイ」).
// Source: st07bs.ecl.txt:1371-1423 (BossCard2); emitter BossCard2_at 1425-1451.
// Entry baseline (0,128); source Boss() setHurtbox(40,40)/setHitbox(48,48)
// -> half-side 20/24. Display life 3000 is spell-scaled x7 -> body HP 21000.
// Card frame 0 = spawn; 120-frame practice buffer precedes source t0, then the
// source +90 preamble wait. TIME_LIMIT 4320 = 120 buffer + 4200 spell window.
const TIME_LIMIT: int = 4320;
const OPENING_BUFFER: int = 120;
const SPELL_CARD2: int = 92;

// Source emitter: etSprite(8,6) (TH17 rice, color 6); etSpeed 6; laserNew
// (initial 0, target 320, limit 0, width 16). Line half-height is w/4 for
// w<32, so the target judgment/drawn width is 8.
const LINE_LEN: fx = 320fx;
const LINE_WIDTH: fx = 8fx;
const LINE_COLOR: int = 6;
// Source EX chain: index1 ACCEL a=30 r=-0.2 (s keeps the line angle),
// index2 WAIT a=40, index3 ACCEL a=40 r=0.19. The rod grows by its current
// speed each tick until L=320, then the tail translates at that speed.
// Creation tick already applies one ACCEL tick: v=5.8, L=5.8.
const LINE_V0: fx = 6fx;
const LINE_A1: fx = 0.2fx;
const LINE_T1: int = 30;   // decel 6 -> 0
const LINE_T2: int = 70;   // + WAIT 40
const LINE_T3: int = 110;  // + ACCEL 40 -> 7.6
const LINE_V2: fx = 7.6fx;
const LINE_L1: fx = 5.8fx;
// Native Line collides only while L>16. Growth ticks give L 5.8, 11.4, 16.8,
// so the first judged tick is creation+2.
const LINE_WARN: int = 2;
const LINE_ACTIVE: int = 3000;

// OFFSCREEN protects the untrimmed Line for 120 ticks. Afterwards each end
// is tested separately against the playfield padded by its source width.
// lz_speed resets end=start on every call, so the [0.1L,0.9L] judged interval
// is re-asserted each tick and the rod translation is carried by lz_origin.
async sub line_body(lz: int, ox: fx, oy: fx, ang: angle) {
    var ux: fx = cos(ang);
    var uy: fx = sin(ang);
    var tx: fx = ox;
    var ty: fx = oy;
    var L: fx = LINE_L1;
    var v: fx = LINE_L1;
    var t: int = 1; // creation tick already applied
    loop {
        if lz_alive(lz) == 0 { return; }
        t = t + 1;
        if t <= LINE_T1 {
            v = LINE_V0 - LINE_A1 * (t as fx);
        } else if t <= LINE_T2 {
            v = 0fx;
        } else if t <= LINE_T3 {
            v = 0.19fx * ((t - LINE_T2) as fx);
        } else {
            v = LINE_V2;
        }
        if L < LINE_LEN {
            L = L + v;
            if L > LINE_LEN { L = LINE_LEN; }
        } else {
            tx = tx + ux * v;
            ty = ty + uy * v;
        }
        var hx: fx = tx + ux * L;
        var hy: fx = ty + uy * L;
        if t > 120 {
            if tx <= -208fx || tx >= 208fx || ty <= -16fx || ty >= 464fx {
                if hx <= -208fx || hx >= 208fx || hy <= -16fx || hy >= 464fx {
                    lz_cancel(lz);
                    return;
                }
            }
        }
        lz_origin(lz, tx, ty);
        lz_start(lz, L * 0.1fx);
        lz_speed(lz, L * 0.8fx, L * 0.8fx);
        wait(1);
    }
}

// One BossCard2_at call: 40 rods, one every 2 frames. Offset starts at (ex,ey)
// and steps (gx,hy); angle starts at base and steps dtheta (source etOffset /
// etAngle order: both increments happen after the line is created).
sub line_group(base: angle, dtheta: angle, ex: fx, ey: fx, gx: fx, hy: fx) {
    var E: fx = ex;
    var F: fx = ey;
    var C: angle = base;
    for k in 0..40 {
        var ox: fx = $self_x + E;
        var oy: fx = $self_y + F;
        var lz: int = laser(LINE_COLOR, ox, oy, C, 0fx, LINE_WIDTH, LINE_WARN, LINE_ACTIVE, 0);
        lz_start(lz, LINE_L1 * 0.1fx);
        lz_speed(lz, LINE_L1 * 0.8fx, LINE_L1 * 0.8fx);
        spawn line_body(lz, ox, oy, C);
        E = E + gx;
        F = F + hy;
        C = C + dtheta;
        wait(2);
    }
}

async sub line_group_async(base: angle, dtheta: angle, ex: fx, ey: fx, gx: fx, hy: fx) {
    line_group(base, dtheta, ex, ey, gx, hy);
}

// Source moveRand(60,4,1.0) with moveLimit(0,128,240,64): position bounds
// x in [-120,120], y in [96,160]; direction zones |x|<60 >60 and y 112/144;
// speed k=1..60 is 1-k/60 (linear, mode 0). The engine integrates in phase 5
// after ECL, so each frame arms the next source motion tick.
sub arm_next_step() {
    var k: int = self_int(0) + 1;
    set_self_int(0, k);
    var speed: fx = 0fx;
    if k < 60 { speed = (60 - k) as fx / 60fx; }
    var nx: fx = $self_x + self_fx(0) * speed;
    var ny: fx = $self_y + self_fx(1) * speed;
    if nx < -120fx { nx = -120fx; }
    if nx > 120fx { nx = 120fx; }
    if ny < 96fx { ny = 96fx; }
    if ny > 160fx { ny = 160fx; }
    move_vel_xy(0, nx - $self_x, ny - $self_y, EASE_LINEAR);
}

sub begin_move_dir(a: angle) {
    set_self_fx(0, cos(a));
    set_self_fx(1, sin(a));
    set_self_int(0, 0);
    arm_next_step();
}

sub move_rand() {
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
    if $self_y < 112fx {
        if a < 0 { a = -a; }
    } else if $self_y > 144fx {
        if a < 0 { a = -a; }
        a = -a;
    }
    // Native +/-pi/2 guard, epsilon 0.05 rad.
    if a > -16906 && a < -15862 {
        if a < -16384 { a = -16906; } else { a = -15862; }
    } else if a > 15862 && a < 16906 {
        if a < 16384 { a = 15862; } else { a = 16906; }
    }
    begin_move_dir(a as angle);
}

// moveRand is non-blocking in the source and runs while the async+sync line
// groups of the same iteration still emit; the spawned tail arms steps 2..60.
async sub drift_tail() {
    for i in 0..59 {
        arm_next_step();
        wait(1);
    }
}

async sub pattern() {
    wait(OPENING_BUFFER);
    // Source entry re-centers at (0,128) over 60 frames; the standalone starts
    // there already, so only the +90 preamble wait remains.
    wait(90);
    loop {
        // Source %RANDF2 is signed [-1,1): base angle +/- 10deg (groups 1/2)
        // or +/- 45deg (groups 3/4). 1820 BAM = 10deg, 8192 BAM = 45deg.
        var u1: int = rand(65536) - 32768;
        line_group(28672bam + (((u1 * 1820) / 32768) as angle), -1638bam, -80fx, 20fx, 8fx, -2fx);
        var u2: int = rand(65536) - 32768;
        line_group(4096bam + (((u2 * 1820) / 32768) as angle), 1638bam, 80fx, 20fx, -8fx, -2fx);
        move_rand();
        spawn drift_tail();
        var u3: int = rand(65536) - 32768;
        spawn line_group_async(32768bam + (((u3 * 8192) / 32768) as angle), -2185bam, -80fx, 40fx, 8fx, -2fx);
        var u4: int = rand(65536) - 32768;
        line_group(((u4 * 8192) / 32768) as angle, 2185bam, 80fx, 40fx, -8fx, -2fx);
        wait(60);
    }
}

async sub boss_main() {
    set_hurtbox(20fx); // source setHurtbox(40,40) half-side
    set_hitbox(24fx);  // source setHitbox(48,48) half-side
    set_invuln(OPENING_BUFFER + 1);
    spell_begin(0, SPELL_CARD2, pattern, TIME_LIMIT, 0, 0, 0);
    wait_spell();
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0fx, 128fx, 21000, 0, 0, 0, boss_main);
    loop { wait(600); }
}
