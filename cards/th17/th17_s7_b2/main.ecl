// TH17 v1.00b Extra st07bs BossCard1 -- first spell 「勁疾技「スリリングショット」」.
// Source: st07bs.ecl.txt:962-1025 (BossCard1), 1316-1339 (BossCard1_at),
// 1341-1369 (BossCard1_at2); entry context 6-166 (Boss / Boss1).
//
// Standalone segment at (0,128). The $SPELL_ID==91 branch sets lifeSet(3000);
// display life 3000 * 7 = equivalent target HP 21000. TIME_LIMIT 4324 =
// 120 practice buffer + 4-frame prelude (+2 / +2 before timerReset) + the
// source spellEx window 4200. setInterrupt(0, 0, 4200) is the segment end:
// real HP 0 captures the spell, timeout fails it.
//
// The Boss() setInvuln(120) ran long before this card in the normal flow, so
// the only extra protection is the 120-frame practice buffer; damage is legal
// during the source prelude, as in the source.
//
// Omitted per approved policy: chapter bookkeeping (setChapter / unknown569),
// BossItem / drops, timerReset / spellEnd / funcSet / laserCancel / bombShield
// shell, the segment-boundary etCancel / etClear (no predecessor bullets),
// movePosTime / moveLimit (boss already at rest at (0,128)), lifeMarker /
// stars / anm / playSound / fog / anm316, the unread $A=%F0 writes, and the
// EX ANIM birth slowdown / BRIGHT mixing. ANIM keeps only its birth back-off
// (position -= 4 * initial speed), folded into sh_dist.

const TIME_LIMIT: int = 4324;
const OPENING_BUFFER: int = 120;
const SOURCE_PRELUDE: int = 4;   // source +2 / +2 before timerReset
const FIRST_DELAY: int = 90;     // source time label +90 (entry + 94)

const TH17_BALL: int = 416;      // source etSprite type 4
const TH17_ARROWHEAD: int = 544; // source etSprite type 12

const RING_VOLLEYS: int = 140;   // source $D = 140
const RING_WAYS: int = 4;        // source etCount($A, 4, 1)
const FAN_WAYS: int = 22;        // source etCount($A, 22, 1)
const FAN_VOLLEYS: int = 30;     // source $E = 30

// Source BossCard1_at2 per-bullet EX: WAIT($C) with $C = 200 - k, then
// VELTIME(40, 2.0 -> 0.1), WAIT(80), VELTIME(40, 0.1 -> 3.0), all with
// s = -999999 (keep the current angle, so the scalar and the vector stay
// aligned and step_speed is the same straight-line ramp). The first step is
// issued when the wait ends; pausing 120 frames from that point covers the
// 40-frame step plus the source 80-frame wait before the second step.
xformdef RING_MOTION(wait_frames: int) {
    wait(wait_frames);
    step_speed(0.1fx, 40);
    wait(120);
    step_speed(3fx, 40);
}

// Source BossCard1_at2(3): one 4-way fixed ring every frame for 140 frames.
// etOffsetRad(%RANDRAD, %RANDF2 * 32) and etAngle(%RANDRAD, 0.08726646) are
// re-sampled per volley; RANDRAD is [-pi,pi) and RANDF2 is [-1,1), so the
// polar radius spans +-32 px. The 5 deg step is a per-layer offset and is
// inert at one layer.
async sub ring() {
    sh_reset(0);
    sh_sprite(0, TH17_BALL, 2);
    sh_ring(0, 1);
    sh_aim(0, 0);
    sh_count(0, RING_WAYS, 1);
    sh_speed(0, 2fx, 0fx);
    sh_dist(0, -8fx);            // ANIM a=1: 4 * 2.0 px back-off
    for k in 0..RING_VOLLEYS {
        var oa: angle = (rand(65536) - 32768) as angle;
        var u: int = rand(65536) - 32768;
        sh_offset_rad(0, oa, (u as fx) / 1024fx);
        sh_angle(0, (rand(65536) - 32768) as angle, 0deg);
        sh_xform(0, RING_MOTION(200 - k)); // source $C starts at 200
        sh_fire(0);
        wait(1);
    }
}

// Source BossCard1_at(A, B, C): fixed fan (etAim 1), type 12 color 6,
// etCount(22, 1), etSpeed(9.3, 0.2) -> 9.3 at one layer, EX ANIM a=1
// (4 * 9.3 px back-off). %D is sampled once by getAngle from
// (FINAL_X + B, FINAL_Y + C) to the player and then reused by all 30 volleys,
// each followed by wait(3).
sub fan(x_off: fx, y_off: fx) {
    sh_reset(0);
    sh_sprite(0, TH17_ARROWHEAD, 6);
    sh_ring(0, 0);
    sh_aim(0, 0);
    sh_count(0, FAN_WAYS, 1);
    sh_speed(0, 9.3fx, 0fx);
    sh_offset(0, x_off, y_off);
    sh_dist(0, -37.2fx);
    var base: angle = atan2($player_y - ($self_y + y_off),
                            $player_x - ($self_x + x_off));
    sh_angle(0, base, 9deg);
    for v in 0..FAN_VOLLEYS {
        sh_fire(0);
        wait(3);
    }
}

async sub fan_task(x_off: fx, y_off: fx) {
    fan(x_off, y_off);
}

// Source BossCard1 main loop. The pattern task starts one frame after
// spell_begin, so 119 more frames complete the 120-frame buffer. The source
// body fires at2 (async), waits 200 + 60, then two async fans and one sync
// fan 90 frames long; the loop re-enters at source time 94, a 350-frame cycle.
async sub pattern() {
    wait(OPENING_BUFFER - 1);
    wait(SOURCE_PRELUDE);
    wait(FIRST_DELAY);

    var d: int = 10000; // source $D
    while d > 0 {
        d = d - 1;
        spawn ring();
        wait(200);
        wait(60);
        spawn fan_task(0fx, 0fx);
        spawn fan_task(32fx, -32fx);
        fan(-32fx, -32fx);
    }
    loop { wait(1000); }
}

async sub boss_main() {
    set_hurtbox(20fx); // source setHurtbox(40,40): square half-side
    set_hitbox(24fx);  // source setHitbox(48,48): square half-side
    // Engine covers frames F..F+N-2; 120 immune frames for the practice buffer.
    set_invuln(OPENING_BUFFER + 1);
    spell_begin(0, 91, pattern, TIME_LIMIT, 0, 0, 0);
    wait_spell();
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0fx, 128fx, 21000, 0, 0, 0, boss_main);
    loop { wait(600); }
}
