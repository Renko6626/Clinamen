// TH17 v1.00b st07bs.ecl BossCard6 — spellEx 96
// 「勁疾技「ブラックペガサス流星弾」」.
// Source: st07bs.ecl.txt:1841-1898 (BossCard6), 1900-1925 (BossCard6_at),
// 1927-1949 (BossCard6_at2), 1951-1973 (BossCard6_at3). Boss6 (588-653) only
// locates the entry (life 3000 interrupt for spell 96); its attack is not run.
//
// Card frame 0 = boss spawn; the first 120 frames are the practice buffer.
// Source script time is reproduced: entry has no wait, the nop after anmPlay
// sits at gate +90 (reached by the loop's `goto ... @ 90`), then the loop body
// is 60 + 120(at) + 60 + 60 = 300 frames. Pattern first runs one frame after
// spell_begin, so wait(119) puts source t0 at card frame 121 and the first
// trio at source t90+60. TIME_LIMIT = 120 buffer + source 4800.
//
// Omitted per task: segment-reset boilerplate (killAllAsync / enmKillAll /
// etClear / spellEnd / funcSet / laserCancel / moveVel* / movePosTime* resets),
// bombShield(1,0) (no bombs in training), all drops/anm/sound/fog/stars,
// %F0=1.3 (no reader inside this card), and the Boss7 interrupt registration
// (this standalone card ends at its own timeout). Bullet ANIM keeps only the
// 4-frame birth back-off (position -= 4 * initial velocity).

const TIME_LIMIT: int = 4920;
const SOURCE_TIME_LIMIT: int = 4800;
const OPENING_BUFFER: int = 120;

// BossCard6_at3 Line data: source laserNew(2, 0.0f, 220.0f, 0.0f, 16.0f)
// -> rod length 220, width 16. Line judge half-height is w/4 for w<32, so the
// target full judge width is 8. etSpeed(2, 5.0f, 0.0f): constant 5 px/step.
// Source etSprite(2, 8, 2) supplies the color slot.
const LINE_LEN: fx = 220fx;
const LINE_WIDTH: fx = 8fx;
const LINE_V: fx = 5fx;
const LINE_COLOR: int = 2;
// Native Line judges only while L>16. L grows 5 per tick, so the first active
// tick is the 4th (L=20); warn covers the first three.
const LINE_WARN: int = 3;
const LINE_ACTIVE: int = 3000;

// Source angle step %B += 3.883222f rad with validRad after each shot; the
// fired offset is %B * 0.2 rad (= b/5 in BAM).
const B_STEP: int = 40503;
const PI_BAM: int = 32768;

// ------------------------------------------------------------------ at (sync)
// ACCEL 0.1 px/frame^2 for 60 ticks = VELTIME from 0 to 6 along the entry angle
// (source etExSet(0, 1, 0, 2097152, 60, ..., 6.0f, -999999.0f)).
xformdef STAR_VELTIME {
    set_speed(0fx);
    @60 set_accel(0.1fx);
    set_accel(0fx);
}

// BossCard6_at (1900-1925): 30 single type23 stars, one per 4 frames. Each aims
// at the live player angle plus %B*0.2 rad; %B starts 0 and is reduced to
// [-pi, pi] after each shot. Initial speed 0; etExSet target index 1 leaves
// index 0 untouched, but any inherited ANIM back-off is 4*0 = 0 px anyway.
sub at() {
    var b: int = 0;
    for i in 0..30 {
        var a: angle = aim_player() + (b / 5) as angle;
        b = b + B_STEP;
        if b > PI_BAM { b = b - 65536; }
        else if b < -PI_BAM { b = b + 65536; }
        _ = fire(TH17_BIG_STAR_R, 1, $self_x, $self_y, 0fx, a, STAR_VELTIME, none);
        wait(4);
    }
}

// ----------------------------------------------------------------- at2 (async)
// BossCard6_at2 (1927-1949): six 30-way rings 20 frames apart. Mode 3 is a
// fixed-direction ring, base %RANDRAD per volley; sprite type16/color13 speed 3.
// ANIM a=1 back-off = 4*3 = 12 px along each bullet's own angle.
async sub at2() {
    sh_reset(0);
    sh_sprite(0, TH17_STAR_R, 13);
    sh_ring(0, 1);
    sh_aim(0, 0);
    sh_count(0, 30, 1);
    sh_speed(0, 3fx, 0fx);
    sh_dist(0, -12fx);
    for i in 0..6 {
        sh_angle(0, (rand(65536) - 32768) as angle, 0deg);
        sh_fire(0);
        wait(20);
    }
}

// ---------------------------------------------------------------- at3 (async)
// Native LaserLine tick (0x437060): the head advances at the emitter speed
// until the rod reaches its configured length, then the tail translates. The
// judged segment for flags bit1=0 is [0.1L, 0.9L] (0x437830); the rod retires
// once the whole untrimmed rod is outside the field with 16 px padding.
async sub line_body(lz: int, ox: fx, oy: fx, ang: angle) {
    var ux: fx = cos(ang);
    var uy: fx = sin(ang);
    var tx: fx = ox;
    var ty: fx = oy;
    var L: fx = LINE_V;   // creation tick already advanced the head one step
    loop {
        if lz_alive(lz) == 0 { return; }
        if L < LINE_LEN {
            L = L + LINE_V;
            if L > LINE_LEN { L = LINE_LEN; }
        } else {
            tx = tx + ux * LINE_V;
            ty = ty + uy * LINE_V;
        }
        var hx: fx = tx + ux * L;
        var hy: fx = ty + uy * L;
        var minx: fx = tx;
        var maxx: fx = tx;
        var miny: fx = ty;
        var maxy: fx = ty;
        if hx < minx { minx = hx; }
        if hx > maxx { maxx = hx; }
        if hy < miny { miny = hy; }
        if hy > maxy { maxy = hy; }
        if maxx + 16fx < -192fx || minx - 16fx > 192fx ||
           maxy + 16fx < 0fx || miny - 16fx > 448fx {
            lz_cancel(lz);
            return;
        }
        lz_origin(lz, tx, ty);
        lz_start(lz, L * 0.1fx);
        lz_speed(lz, L * 0.8fx, L * 0.8fx);
        wait(1);
    }
}

// BossCard6_at3 (1951-1973): 60 rods, one per 2 frames. %A = ANGLE_PLAYER is
// captured once; each rod aims at A+pi +/- 2.0943952 rad (%RANDF2 in [-1,1])
// with a fresh polar origin offset (RANDRAD, RANDF*16) around the boss.
async sub at3() {
    var aim: angle = aim_player();
    for i in 0..60 {
        var r2: int = rand(65536) - 32768;
        var a: angle = aim + 180deg + ((r2 * 21845) / 32768) as angle;
        var off: angle = (rand(65536) - 32768) as angle;
        var u: int = rand(65536);
        var rad: fx = (u as fx / 65536) * 16fx;
        var ox: fx = $self_x + rad * cos(off);
        var oy: fx = $self_y + rad * sin(off);
        var lz: int = laser(LINE_COLOR, ox, oy, a, 0fx, LINE_WIDTH, LINE_WARN, LINE_ACTIVE, 0);
        // Creation tick: L=5, judged [0.5, 4.5] (still in warn).
        lz_start(lz, LINE_V * 0.1fx);
        lz_speed(lz, LINE_V * 0.8fx, LINE_V * 0.8fx);
        spawn line_body(lz, ox, oy, a);
        wait(2);
    }
}

// ------------------------------------------------------------------- pattern
async sub pattern() {
    wait(OPENING_BUFFER - 1);   // pattern starts one frame after spell_begin
    // Source movePosTime(60,4,0,128): standalone entry is already at (0,128),
    // so this recenter has zero displacement; kept for the source clock.
    move_to(60, 0fx, 128fx, EASE_QUAD_OUT);
    wait(90);                   // source +90 gate (nop / moveLimit / goto @ 90)
    card_idle();                // moveRand not running yet: hold at (0,128)
    loop {
        card_wait(60);          // source BossCard6_944 wait(60)
        spawn at3();            // async, first run next frame
        spawn at2();
        at();                   // sync: 30 shots * wait(4) = 120 frames
        card_wait(60);
        card_move_rand();       // moveRand(50,4,1.0), non-blocking
        card_wait(60);
    }
}

async sub boss_main() {
    set_hurtbox(20fx); // source setHurtbox(40,40): square half-side
    set_hitbox(24fx);  // source setHitbox(48,48): square half-side
    set_invuln(OPENING_BUFFER + 1); // 120 practice-buffer frames from the open
    // Source display life 3000 (interrupt threshold) x7 = equivalent 21000.
    spell_begin(0, 96, pattern, TIME_LIMIT, 0, 0, 0);
    wait_spell();
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0fx, 128fx, 21000, 0, 0, 0, boss_main);
    loop { wait(600); }
}
