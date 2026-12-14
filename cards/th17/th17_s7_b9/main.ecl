// TH17 v1.00b Extra · Boss5 (5th nonspell)
// Source: st07bs.ecl.txt:498-560 (Boss5), 562-586 (Boss5_at)
// Entry: lifeSet(17200), next breakpoint 2200 -> 15000 removable HP; phase threshold 0.
// Isolated segment starts at (0,128); 120-frame practice buffer runs before the source segment.
//
// Approved omissions: BossItem drops, etCancel/etClear cleanup (no old bullets), bombShield
// (no bombs; it never grants damage immunity), spellEnd/funcSet/laserCancel/playSound,
// $MISS_COUNT/$BOMB_COUNT/$CAPTURE, timerReset/killAll*/enmKillAll, lifeMarker, stars,
// anmSelect/anmSetMain/anmPlay, setInterrupt bookkeeping (timer carried by phase_begin).

const TIME_LIMIT: int = 4320;          // 120 practice buffer + 4200 source timer
const OPENING_BUFFER: int = 120;
const SOURCE_INVULN: int = 120;        // Boss5 entry setInvuln(120)
const SOURCE_TIMER: int = 4200;        // setInterrupt slot0 time

const TH17_ARROWHEAD: int = 544;       // source etSprite(0,12,8): type 12 row
const BULLET_COLOR: int = 8;
const WAYS: int = 7;                   // etCount(0,7,1)
const ROUNDS: int = 40;                // $D = 40
const ROUND_WAIT: int = 3;             // wait(3) per round
const INIT_SPEED: fx = 0.5fx;          // etSpeed first value (one speed layer)
const DIST_NET: fx = 30fx;             // etDist 32 + ANIM(a=1) back-off -4*0.5
const EMIT_OFFSET_Y: fx = -24fx;       // etOffset(0,0,-24)
const Q: int = 1024;                   // sub-BAM accumulator for the source radian step
const E0_Q: int = 41475558;            // 3.883222 rad in BAM * 1024

// moveRand(60,4,1.0) against moveLimit(0,128,240,64): full box x +-120, y 96..160;
// direction sampling inner region is a quarter of the box: x +-60, y 112..144.
const LIMIT_X: fx = 120fx;
const LIMIT_Y0: fx = 96fx;
const LIMIT_Y1: fx = 160fx;
const INNER_X: fx = 60fx;
const INNER_Y0: fx = 112fx;
const INNER_Y1: fx = 144fx;
const MV_COS: int = 0;                 // shared enemy fx slot: logical unit direction
const MV_SIN: int = 1;
const MV_STEP: int = 0;                // shared enemy int slot: next source motion tick

// Source per-bullet EX chain: type 2 ANIM(a=1) keeps only its 4x initial-speed back-off
// (folded into sh_dist); type 2097152 VELTIME(a=60, r=6.0, direction kept) is a linear
// scalar ramp from the 0.5 launch speed.
xformdef ARROW_VELTIME {
    step_speed(6fx, 60);
}

// One Boss5_at group: etAim(3) fixed 7-way ring, base locked once from ANGLE_PLAYER,
// then each round C += +-3.883222 rad and etOn fires. Groups overlap independently.
async sub ring_group(step_q: int) {
    sh_reset(0);
    sh_sprite(0, TH17_ARROWHEAD, BULLET_COLOR);
    sh_ring(0, 1);
    sh_aim(0, 0);
    sh_count(0, WAYS, 1);
    sh_speed(0, INIT_SPEED, 0fx);
    sh_offset(0, 0fx, EMIT_OFFSET_Y);
    sh_dist(0, DIST_NET);
    sh_xform(0, ARROW_VELTIME);

    var c: int = (aim_player() as int) * Q;   // %C = %ANGLE_PLAYER, once per group
    for i in 0..ROUNDS {
        sh_angle(0, (c / Q) as angle, 0deg);  // etAngle(0, %C, 0)
        c = c + step_q;                       // %C = %C + %B
        sh_fire(0);                           // etOn(0)
        wait(ROUND_WAIT);
    }
}

// One source motion tick: speed = 1.0 * (1 - k/60), fixed direction, per-frame clamp.
sub arm_move_next() {
    var k: int = self_int(MV_STEP) + 1;
    set_self_int(MV_STEP, k);
    var spd: fx = 0fx;
    if k < 60 { spd = ((60 - k) as fx) / 60fx; }
    var nx: fx = $self_x + self_fx(MV_COS) * spd;
    var ny: fx = $self_y + self_fx(MV_SIN) * spd;
    if nx < 0fx - LIMIT_X { nx = 0fx - LIMIT_X; }
    if nx > LIMIT_X { nx = LIMIT_X; }
    if ny < LIMIT_Y0 { ny = LIMIT_Y0; }
    if ny > LIMIT_Y1 { ny = LIMIT_Y1; }
    move_vel_xy(0, nx - $self_x, ny - $self_y, EASE_LINEAR);
}

// Source moveRand(60,4,1.0): direction sampled once per call, speed inherits mode 0.
sub begin_move() {
    var r: int = rand(65536) - 32768;
    var a: int = r / 4;
    if $self_x < 0fx - INNER_X {
        a = r / 3;
    } else if $self_x > INNER_X {
        a = r / 3 + 32768;
        if a > 32768 { a = a - 65536; }  // source normalizes only this branch
    } else {
        a = r / 4;
        var choose: int = rand(65536) % 3;
        if $player_x > $self_x {
            if choose == 0 { a = a + 32768; }
        } else {
            if choose != 0 { a = a + 32768; }
        }
        // Keep the source order: add pi here, apply the vertical fabs corrections below.
    }
    if $self_y < INNER_Y0 {
        if a < 0 { a = 0 - a; }
    } else if $self_y > INNER_Y1 {
        if a > 0 { a = 0 - a; }
    }
    // Native +-pi/2 guard (0.05 rad band), nearest integer BAM boundaries.
    if a > -16906 && a < -15862 {
        if a < -16384 { a = -16906; } else { a = -15862; }
    } else if a > 15862 && a < 16906 {
        if a < 16384 { a = 15862; } else { a = 16906; }
    }
    set_self_fx(MV_COS, cos(a as angle));
    set_self_fx(MV_SIN, sin(a as angle));
    set_self_int(MV_STEP, 0);
    arm_move_next();
}

// Source wait(n) after moveRand runs concurrently with the motion ticks.
sub card_wait(frames: int) {
    for i in 0..frames {
        wait(1);
        arm_move_next();
    }
}

async sub boss_pattern() {
    // Practice buffer and the source entry setInvuln(120), contiguous for 240 frames.
    set_invuln(OPENING_BUFFER + SOURCE_INVULN);
    wait(OPENING_BUFFER);

    // Source prelude: movePosTime(60,4,0,128); wait(120); moveLimit; wait(60).
    // The boss already starts at (0,128), so this move has no displacement.
    move_to(60, 0fx, 128fx, EASE_QUAD_OUT);
    wait(120);
    wait(60);

    // Source Boss5_1368: one async group, wait(40), moveRand, wait(60); group period 100.
    loop {
        spawn ring_group(E0_Q);
        wait(40);
        begin_move();
        card_wait(60);

        spawn ring_group(0 - E0_Q);
        wait(40);
        begin_move();
        card_wait(60);
    }
}

async sub boss_main() {
    set_hurtbox(20fx);   // source setHurtbox(40,40): circle uses half the side
    set_hitbox(24fx);    // source setHitbox(48,48): circle uses half the side
    phase_begin(0, boss_pattern, TIME_LIMIT, 0);
    wait_spell();
    loop { wait(1); }    // isolated nonspell: no BossCard5 follow-up
}

sub main() {
    // Source lifeSet(17200) minus the 2200 breakpoint = 15000 removable HP (normal damage).
    _ = spawn_enemy(0fx, 128fx, 15000, 0, 1000, 0, boss_main);
    loop { wait(600); }
}
