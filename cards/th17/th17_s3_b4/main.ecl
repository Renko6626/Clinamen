// TH17 v1.00b st03bs.ecl BossCard2 (spell 24, 光符「見渡しの…」).
// Source st03bs.ecl.txt:638-801; at2a 710-743, at2b 745-801.
// Card frame 0 = spawn; the 120-frame practice buffer precedes source t0 (~frame 122).
// Source display HP 2700 is spell-scaled x7 -> equivalent 18900; source window 2100.
const TIME_LIMIT: int = 2220;
const OPENING_BUFFER: int = 120;

// Line (745-801): native rod grows from L=0 to 256 at speed 1+0.08k (k=1..60),
// then the tail translates. Judged interval is [0.1L, 0.9L] of the rod with full
// width 8 (source width 16 -> half-height w/4); it exists only while L>16.
const LINE_MAX: fx = 256fx;
const LINE_WIDTH: fx = 8fx;
const LINE_COLOR: int = 6;
// First rod tick is applied at creation; the task continues from t=1.
const LINE_T1: int = 1;
const LINE_L1: fx = 1.08fx;
const LINE_V1: fx = 1.08fx;
// Native Line judges only while L>16: 10th growth tick L=14.4, 11th L=16.28.
// Warn ends on the 11th tick (creation+10), so the first active frame has L=16.28.
const LINE_WARN: int = 10;
const LINE_ACTIVE: int = 3000;

// Source child EX index 8 WAIT 80, index 9 ACCEL r for 120 ticks along the
// entry angle (s=-999999 keeps the current bullet angle).
xformdef CHILD_MOTION(r: fx) {
    @80 add_speed(0fx);
    @120 set_gravity(at_effect(r * cos($self_angle)), at_effect(r * sin($self_angle)));
    set_gravity(0fx, 0fx);
}

// at2a (710-743): every 5 source frames one pair of type7/color10 bullets from
// y=448, x=(D-C)+U*C and (-D+C)+U*C; D starts 192+2C, -1 per group down to 192.
// C=48/72/72/72. Second etAngle overrides the angle to -pi/2 +/- 5deg; the first
// etAngle still consumes one RANDF2. ANIM a=1 retreats 4*2=8 px along the angle.
async sub at2a() {
    var C: fx = 48fx;
    var D: fx = 288fx;
    if global(GVAR_RANK) >= 1 { C = 72fx; D = 336fx; }
    loop {
        _ = rand(65536);                       // source first etAngle RANDF2 (overwritten)
        var u2: int = rand(65536) - 32768;     // final etAngle: -pi/2 + U*5deg
        var a: angle = 270deg + ((u2 * 910) / 32768) as angle;
        var u3: int = rand(65536) - 32768;
        var u4: int = rand(65536) - 32768;
        var x1: fx = (D - C) + (u3 as fx / 32768) * C;
        var x2: fx = (-D + C) + (u4 as fx / 32768) * C;
        var dx: fx = 8fx * cos(a);
        var dy: fx = 8fx * sin(a);
        var px1: fx = x1 - dx;
        var px2: fx = x2 - dx;
        // Native flank spawns keep their full x range; the target culls the ones
        // that stay far outside on its own, so no artificial clamp to the wall.
        _ = fire(TH17_RING_BALL2, 10, px1, 448fx - dy, 2fx, a, none, none);
        _ = fire(TH17_RING_BALL2, 10, px2, 448fx - dy, 2fx, a, none, none);
        if D > 192fx { D = D - 1fx; }
        wait(5);
    }
}

// Native Line::tick: EX, wall check on the pre-move head, then head/tail advance.
// Wall crossing (strict x<-192 / x>192 / y<0 / y>448) triggers the mask-31 BOUNCE,
// which suppresses the reflected child line and re-enters EX, firing one ring from
// the head. The rod keeps its direction; the WAIT 80 / ACCEL 120 only belong to the
// bullets copied from EX index 8, never to the parent rod.
async sub line_body(lz: int, ox: fx, oy: fx, ang: angle, alpha: angle) {
    var rank: int = global(GVAR_RANK);
    var ways: int = 36;
    var layers: int = 1;
    var accel: fx = 0.02fx;
    if rank == 0 { ways = 26; }
    if rank <= 1 { accel = 0.021fx; }
    if rank == 3 { layers = 2; }
    var step: fx = 0fx;
    if layers > 1 { step = (0.01fx - 0.5fx) / 1fx; }
    sh_reset(0);
    sh_sprite(0, TH17_RICE, 6);
    sh_ring(0, 1);
    sh_aim(0, 0);
    sh_count(0, ways, layers);
    sh_speed(0, 0.5fx, step);
    sh_angle(0, alpha, 30deg);
    sh_xform(0, CHILD_MOTION(accel));

    var ux: fx = cos(ang);
    var uy: fx = sin(ang);
    var tx: fx = ox;
    var ty: fx = oy;
    var L: fx = LINE_L1;
    var v: fx = LINE_V1;
    var t: int = LINE_T1;
    var fired: int = 0;
    loop {
        if lz_alive(lz) == 0 { return; }
        t = t + 1;
        if t <= 60 { v = v + 0.08fx; }
        if fired == 0 && t > 60 {
            var hx: fx = tx + ux * L;
            var hy: fx = ty + uy * L;
            if hx < -192fx || hx > 192fx || hy < 0fx || hy > 448fx {
                sh_offset_abs(0, hx, hy);
                sh_fire(0);
                fired = 1;
            }
        }
        if L < LINE_MAX {
            L = L + v;
            if L > LINE_MAX { L = LINE_MAX; }
        } else {
            tx = tx + ux * v;
            ty = ty + uy * v;
        }
        // Native on_tick retires the rod once the untrimmed tail/head, padded by 16,
        // is entirely outside the playfield.
        var hx2: fx = tx + ux * L;
        var hy2: fx = ty + uy * L;
        var minx: fx = tx;
        var maxx: fx = tx;
        var miny: fx = ty;
        var maxy: fx = ty;
        if hx2 < minx { minx = hx2; }
        if hx2 > maxx { maxx = hx2; }
        if hy2 < miny { miny = hy2; }
        if hy2 > maxy { maxy = hy2; }
        if maxx + 16fx < -192fx || minx - 16fx > 192fx || maxy + 16fx < 0fx || miny - 16fx > 448fx {
            lz_cancel(lz);
            return;
        }
        lz_origin(lz, tx, ty);
        lz_start(lz, L * 0.1fx);
        lz_speed(lz, L * 0.8fx, L * 0.8fx);
        wait(1);
    }
}

// at2b (745-801): one line group per call. Source etAngle carries two independent
// RANDF2 draws (base angle, layer delta); the base tilts the single-layer rod, the
// delta is only consumed. Then RANDRAD sets the SHOOT ring base, shared by both H/L
// lines. Angle aims from boss+(16,-40) at (A,448).
async sub at2b(A: int) {
    var ox: fx = $self_x + 16fx;
    var oy: fx = $self_y - 40fx;
    var u1: int = rand(65536) - 32768;
    var u2: int = rand(65536) - 32768;
    var a1: angle = atan2(448fx - oy, (A as fx) - ox) + ((u1 * 546) / 32768) as angle;
    var alpha: angle = (rand(65536) - 32768) as angle;
    var lz: int = laser(LINE_COLOR, ox, oy, a1, 0fx, LINE_WIDTH, LINE_WARN, LINE_ACTIVE, 0);
    // Rod's first native tick (speed 1.08, L 1.08) happens at creation.
    lz_start(lz, LINE_L1 * 0.1fx);
    lz_speed(lz, LINE_L1 * 0.8fx, LINE_L1 * 0.8fx);
    spawn line_body(lz, ox, oy, a1, alpha);
    if global(GVAR_RANK) >= 2 {
        var a2: angle = atan2(448fx - oy, (-A as fx) - ox);
        var lz2: int = laser(LINE_COLOR, ox, oy, a2, 0fx, LINE_WIDTH, LINE_WARN, LINE_ACTIVE, 0);
        lz_start(lz2, LINE_L1 * 0.1fx);
        lz_speed(lz2, LINE_L1 * 0.8fx, LINE_L1 * 0.8fx);
        spawn line_body(lz2, ox, oy, a2, alpha);
    }
    wait(30);
}

async sub pattern() {
    wait(OPENING_BUFFER);
    // Source entry clears the previous attack's bullets (etCancel/etClear path).
    clear_bullets_at($self_x, $self_y, 640fx, 0);
    // Source movePosTime(60,4,0,128) runs under the 90-frame preamble label.
    move_to(60, 0fx, 128fx, EASE_QUAD_OUT);
    wait(90);
    spawn at2a();
    var rank: int = global(GVAR_RANK);
    var B: int = 192;
    var C: int = 64;
    var D: int = 16;
    if rank >= 1 { D = 32; }
    loop {
        spawn at2b(B);
        B = -B;
        if B > C { B = B - D; }
        move_wait(60);
        move_rand();
        move_wait(60);
    }
}

async sub boss_main() {
    set_invuln(122);   // 120-frame practice buffer plus spawn offset
    // Outer Boss() entry setHurtbox(40,40)/setHitbox(48,48): square halves -> radii.
    set_hitbox(24fx);
    set_hurtbox(20fx);
    // Source display 2700 x7; spell threshold 0, timeout 2100.
    spell_begin(0, 24, pattern, TIME_LIMIT, 0, 0, 0);
    wait_spell();
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0fx, 128fx, 18900, 0, 0, 0, boss_main);
    loop { wait(600); }
}
