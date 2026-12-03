// TH18 v1.00a st04bs.ecl.txt::Boss1 (B:56-189), ranks 0-3. Non-spell with native 2400f timeout.
// The 120f practice buffer precedes the source wait80 and the first ring wave.
// TIME_LIMIT/CARD_END are a local training window: 8 main-loop ring waves plus tail.
const TIME_LIMIT: int = 2400;
const CARD_END: int = 2401; // phase_begin executes on card1 and times out 2400f later.

// Needed rows from the TH18 bullet word table (engine/touhou-bullets.ecl).
const TH18_BIG_BALL: int = 640;      // source etSprite type18
const TH18_DROPLET: int = 896;       // source etSprite type34
const TH18_YIN_YANG_R: int = 1056;   // source etSprite type44
const TH18_YIN_YANG_L: int = 1072;   // source etSprite type45

// B:100-103 / B:121-124: ANGLE_ACCEL type8 a360 r0.005/f s0.013962634rad/f.
// r is the per-frame scalar speed gain; s is the per-frame angle gain (0.8deg=146bam).
// B:101/122 OFFSCREEN type256 a600 b0. ANIM a1 only contributes the 4*velocity birth
// retraction, carried by sh_dist below (birth animation/window omitted per policy).
xformdef RING_MOTION {
    offscreen_keep(600);
    set_ang_vel(146);
    set_accel(0.005fx);
    wait(360);
    set_ang_vel(0);
    set_accel(0fx);
}

// B:148-150: ANIM a1; then WAIT type0x80000000 a120; then VELTIME type0x200000
// a120 r3.0 with s=-9999994 (keep current angle).
xformdef DROPLET_MOTION {
    wait(120);
    step_speed(3fx, 120);
}

// B:79-127. at() is called synchronously by Boss1; it reinitialises et0/et1 each call.
sub b1_at() {
    var rank: int = global(GVAR_RANK);
    var n: int = 5;
    if rank == 1 { n = 10; }
    if rank == 2 { n = 13; }
    if rank == 3 { n = 16; }

    // B:84-104: et0 type44 color1, mode3 fixed ring, base -pi/2, speed1.5, M1.
    sh_reset(0);
    sh_sprite(0, TH18_YIN_YANG_R, 1);
    sh_ring(0, 1);
    sh_aim(0, 0);
    sh_count(0, n, 1);
    sh_angle(0, -90deg, 0deg);
    sh_speed(0, 1.5fx, 0fx);
    sh_dist(0, -6fx); // ANIM a1: -4*1.5
    sh_xform(0, RING_MOTION);
    sh_fire(0);

    // B:105-125: et1 type45 color2, same geometry, opposite angle acceleration.
    sh_reset(1);
    sh_sprite(1, TH18_YIN_YANG_L, 2);
    sh_ring(1, 1);
    sh_aim(1, 0);
    sh_count(1, n, 1);
    sh_angle(1, -90deg, 0deg);
    sh_speed(1, 1.5fx, 0fx);
    sh_dist(1, -6fx); // ANIM a1: -4*1.5
    sh_xform(1, RING_MOTION);
    sh_fire(1);
}

// B:129-166. async at2: first run next frame, wait60, then 80 cycles of 5 random-base
// droplet rings 20f apart plus wait120 (220f per cycle).
async sub b1_at2() {
    var rank: int = global(GVAR_RANK);
    var n: int = 12;
    if rank == 1 { n = 24; }
    if rank == 2 { n = 30; }
    if rank == 3 { n = 40; }

    wait(60); // B:132
    sh_reset(0);
    sh_sprite(0, TH18_DROPLET, 13);
    sh_ring(0, 1);
    sh_aim(0, 0);
    sh_count(0, n, 1);
    sh_speed(0, 0.6fx, 0fx);
    sh_dist(0, -2.4fx); // ANIM a1: -4*0.6
    sh_xform(0, DROPLET_MOTION);

    for cycle in 0..80 { // B:151/164: $A=80, post-decrement
        for shot in 0..5 { // B:154/161: $B=5, post-decrement
            if $frame >= CARD_END { return; }
            // B:157/158: etAngle(2,%RANDRAD,0); etOn(2); wait20.
            sh_angle(0, (rand(65536)-32768) as angle, 0deg);
            sh_fire(0);
            wait(20);
        }
        if $frame >= CARD_END { return; }
        wait(120);
    }
}

// B:168-188. async at3: et3 type18 color6, mode2 aimed ring, count1, speed1.6,
// fires only when DIST_PLAYER <= 190, then waits 50; $A=8000 iterations.
async sub b1_at3() {
    for i in 0..8000 {
        if $frame >= CARD_END { return; }
        var dx: fx = $player_x-$self_x;
        var dy: fx = $player_y-$self_y;
        if dist(dx, dy) <= 190fx {
            var a: angle = atan2(dy, dx);
            // ANIM a1: -4*1.6 along the firing direction.
            var sx: fx = $self_x-6.4fx*cos(a);
            var sy: fx = $self_y-6.4fx*sin(a);
            _ = fire(TH18_BIG_BALL, 6, sx, sy, 1.6fx, a, none, none);
        }
        wait(50);
    }
}

// B:56-77. Source wait80 then spawn at2/at3 async and enter the synchronous at() loop.
async sub b1_pattern() {
    wait(119);                  // pattern starts one frame after declaration
    wait(80);                   // B:63
    spawn b1_at2();
    spawn b1_at3();
    loop {
        if $frame >= CARD_END { break; }
        b1_at();
        wait(140);
        if $frame >= CARD_END { break; }
        card_move_rand();       // B:72 moveRand(60,4,0.7)
        card_wait(160, CARD_END);
    }
    loop { wait(600); }         // keep the real enemy for the bullet tail
}

async sub b1_boss() {
    set_invuln(120);
    set_hitbox(24fx);
    set_hurtbox(20fx);
    phase_begin(0, b1_pattern, TIME_LIMIT, 3400);
    wait_spell();
    die();
}

sub main() {
    _ = spawn_enemy(0fx, 128fx, 19400, 0, 0, 0, b1_boss);
    loop { wait(600); }
}
