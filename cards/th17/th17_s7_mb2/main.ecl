// TH17 v1.00b Extra midboss 2nd spell (st07mbs.ecl.txt:79-121 MBoss2,
// 256-311 MBossCard2, 348-397 MBossCard2_at2b).
// Card frame 0 = spawn at (0,128); 120-frame practice buffer, then the source
// MBoss2 prelude (setInvuln(180) + wait(180)), then the MBossCard2 window.
// Display life 2400 x7 -> equivalent body HP 16800. TIME_LIMIT 2700 =
// 120 buffer + 180 prelude + source 2400; the spell clock resets at MBossCard2.
const TIME_LIMIT: int = 2700;
const SOURCE_TIME_LIMIT: int = 2400;
const OPENING_BUFFER: int = 120;
const SPELL_ID: int = 89;

// TH17 logical shape (transcribe/th17/bullet-types.md); source type 12.
const TH17_ARROWHEAD: int = 544;
const BULLET_COLOR: int = 2;

// Source laserOn (702) from emitter 1, size data (0, 256, 0, 16): rod max L=256,
// judged width 8 (Line w<32 -> w/2). Native rod grows L=0->256 at speed 1+0.08k
// (ACCEL a=60 r=0.08), then the tail translates; judged interval [0.1L, 0.9L].
const LINE_MAX: fx = 256fx;
const LINE_WIDTH: fx = 8fx;
const LINE_COLOR: int = 2;
const LINE_T1: int = 1;
const LINE_L1: fx = 1.08fx;
const LINE_V1: fx = 1.08fx;
// Line judges only while L>16: 10th growth tick L=14.4, 11th L=16.28.
const LINE_WARN: int = 10;
const LINE_ACTIVE: int = 3000;

// Child EX copy from index 8: WAIT 80 then ACCEL 120 r=0.01 along the entry angle.
xformdef CHILD_MOTION(r: fx) {
    @80 add_speed(0fx);
    @120 set_gravity(at_effect(r * cos($self_angle)), at_effect(r * sin($self_angle)));
    set_gravity(0fx, 0fx);
}

// st07mbs:348-397. Source parameter A is never read: all four Lines aim at the
// fixed +-192 corners. Body runs once ($C=1) and ends with wait(30).
async sub at2b(A: int) {
    var ox: fx = $self_x + 16fx;
    var oy: fx = $self_y - 40fx;
    // Source etAngle(1, B+RANDF2*3deg, ...) draws two RANDF2 before getAngle
    // overwrites the rod direction; kept for draw order only.
    _ = rand(65536);
    _ = rand(65536);
    // slot 0: etAim(0,3) fixed 40-way ring, etSprite(12,2), etCount(40,1),
    // etAngle(RANDRAD,0), etSpeed(0.5,1); M=1 uses the first speed.
    // ANIM a=1 retreats 4*0.5 px along each bullet's own angle.
    sh_reset(0);
    sh_sprite(0, TH17_ARROWHEAD, BULLET_COLOR);
    sh_ring(0, 1);
    sh_aim(0, 0);
    sh_count(0, 40, 1);
    sh_angle(0, rand(65536) as angle, 0deg);
    sh_speed(0, 0.5fx, 0fx);
    sh_offset(0, 16fx, -40fx);
    sh_dist(0, -2fx);
    sh_xform(0, CHILD_MOTION(0.01fx));
    sh_fire(0);

    // Two bottom-corner Lines share the first RANDRAD base; SHOOT mode3 50 ways.
    var base_bottom: angle = rand(65536) as angle;
    spawn line_body(ox, oy, atan2(448fx - oy, 192fx - ox), base_bottom, 50);
    spawn line_body(ox, oy, atan2(448fx - oy, -192fx - ox), base_bottom, 50);
    // Two top-corner Lines share the second RANDRAD base; SHOOT mode3 80 ways.
    var base_top: angle = rand(65536) as angle;
    spawn line_body(ox, oy, atan2(0fx - oy, 192fx - ox), base_top, 80);
    spawn line_body(ox, oy, atan2(0fx - oy, -192fx - ox), base_top, 80);
    wait(30);
}

// Native Line tick: EX, wall check on the pre-move head, then head/tail advance.
// Crossing strict x<-192 / x>192 / y<0 / y>448 triggers the mask-31 BOUNCE: the
// reflected child line is suppressed, EX is re-entered and one child ring fires
// from the head on the same frame. BOUNCE count a=1 -> one ring per rod. The rod
// keeps its direction; WAIT 80 / ACCEL 120 belong only to the copied children.
async sub line_body(ox: fx, oy: fx, ang: angle, base: angle, ways: int) {
    sh_reset(0);
    sh_sprite(0, TH17_ARROWHEAD, BULLET_COLOR);
    sh_ring(0, 1);
    sh_aim(0, 0);
    sh_count(0, ways, 1);
    sh_speed(0, 0.5fx, 0fx);
    sh_angle(0, base, 0deg);
    sh_xform(0, CHILD_MOTION(0.01fx));

    var lz: int = laser(LINE_COLOR, ox, oy, ang, 0fx, LINE_WIDTH, LINE_WARN, LINE_ACTIVE, 0);
    lz_start(lz, LINE_L1 * 0.1fx);
    lz_speed(lz, LINE_L1 * 0.8fx, LINE_L1 * 0.8fx);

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
        if fired == 0 {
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
        // Native retires the rod once the untrimmed rod, padded by 16, is
        // entirely outside the playfield.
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

async sub pattern() {
    // Pattern starts one frame after spell_begin, so 119 + that frame is the
    // 120-frame practice buffer from the open (once only).
    wait(OPENING_BUFFER - 1);
    set_invuln(180); // source MBoss2 setInvuln(180)
    // MBoss2 prelude: source movePosTime(90,9,0,128). The source etCancel/etClear,
    // drops/BossItem, callSTD, killAllAsync, enmKillAll, spellEnd, funcSet,
    // laserCancel, playSound, anm/stars and lifeMarker stay omitted.
    move_to(90, 0fx, 128fx, EASE_QUAD_IN_OUT);
    wait(180); // source MBoss2 wait(180); MBossCard2 follows
    // MBossCard2 entry (timer resets at the spellEx declaration).
    move_to(60, 0fx, 128fx, EASE_QUAD_OUT); // source movePosTime(60,4,0,128)
    wait(90); // source `goto MBossCard2_1320 @ 90`: first group at t=90
    var B: int = 192; // source %B; MBossCard2_at2b does not read it
    loop {
        spawn at2b(B);
        B = -B;
        if B > 64 { B = B - 32; } // source unless (%B > %C) skip %B -= %D
        wait(60);
        move_rand(); // source moveRand(60,4,1.0), non-blocking
        move_wait(60);
    }
}

async sub boss_main() {
    // Source MBoss setHurtbox(48,48)/setHitbox(40,40): square halves.
    set_hurtbox(24fx);
    set_hitbox(20fx);
    // 120-frame practice-buffer protection; the source 180 protection starts
    // with the MBoss2 prelude.
    set_invuln(OPENING_BUFFER + 1);
    // Display 2400 x7; real kill ends the spell, threshold 0.
    spell_begin(0, SPELL_ID, pattern, TIME_LIMIT, 0, 0, 0);
    wait_spell();
    move_vel(0, 0deg, 0fx, EASE_LINEAR);
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0fx, 128fx, 16800, 0, 0, 0, boss_main);
    loop { wait(600); }
}
