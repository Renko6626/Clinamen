// TH17 v1.00b st02bs::BossCard1 (石符「ストーンベイビー」), source st02bs.ecl.txt:383-482.
// Entry display HP 2200 -> spell-scaled x7 = 15400 equivalent; source threshold 0, window 1800.
// Card frame 0 is spawn; the 120-frame practice buffer is inside TIME_LIMIT and the source
// 1800-frame clock starts after it. First paired ring is at source t+90.
const TIME_LIMIT: int = 1920;
const OPENING_BUFFER: int = 120;
const SPELL_WIND: int = 8; // source spell(8,1800,...) id; engine does not register it

// Per-bullet EX chain (source async=0, serial order):
//   ANIM(a=1)  -> position -= 4*initial velocity; applied as sh_dist(-12) at spawn below.
//   VELTIME    -> a=60, r=1.0, s=-999999: scalar speed 3.0 -> 1.0, direction kept.
//   SIZE       -> a=160, b=0, r=1.0, s=3.0: scale 1 -> 3, kept after (source line 455).
// Base radii 12 (type 33) / 8.5 (type 19) scale to 36 / 25.5 at the end.
xformdef PAIR_MOTION(unused: int) {
    step_speed(1fx, 60);
    wait(60);                     // source serial: SIZE starts after VELTIME completes
    size_over(1fx, 3fx, 160, EASE_LINEAR);
}

// Configure the two source emitters once. Each round fires a full aimed ring of `ways` bullets
// (etAim mode 2 / etAngle alpha / etCount B,1 / etSpeed 3,1; single layer uses the first speed).
// The type-19 LAYER=3 is render-only; both emitters are real bullets at the same origin/angle/
// speed, so they are kept as a distinct pair, not merged.
sub configure_emitters(ways: int) {
    sh_reset(0);
    sh_sprite(0, TH17_GLOW_BALL, 2);
    sh_ring(0, 1);
    sh_aim(0, 1);
    sh_count(0, ways, 1);
    sh_speed(0, 3fx, 0fx);
    sh_angle(0, 0deg, 0deg);
    sh_dist(0, -12fx);
    sh_xform(0, PAIR_MOTION(0));

    sh_reset(1);
    sh_sprite(1, TH17_BIG_BALL2, 1);
    sh_ring(1, 1);
    sh_aim(1, 1);
    sh_count(1, ways, 1);
    sh_speed(1, 3fx, 0fx);
    sh_angle(1, 0deg, 0deg);
    sh_dist(1, -12fx);
    sh_xform(1, PAIR_MOTION(0));
}

// One emitter fires; the pair shares the round's base angle offset (source %A).
sub fire_round(off: angle) {
    sh_angle(0, off, 0deg);
    sh_fire(0);
    sh_angle(1, off, 0deg);
    sh_fire(1);
}

async sub pattern() {
    wait(OPENING_BUFFER);
    // Source movePosTime(60,4,0,128): standalone entry is already at (0,128); kept for the
    // source clock (mode 4 = quad out). First fire follows at source t+90.
    move_to(60, 0fx, 128fx, EASE_QUAD_OUT);
    wait(90);

    var rank: int = global(GVAR_RANK);
    var ways: int = 5;   // source diffI($B,5,10,14,16)
    var gap: int = 50;   // source wait: !E 50, !N 50, !H 40, !LO 36
    if rank == RANK_NORMAL { ways = 10; }
    else if rank == RANK_HARD { ways = 14; gap = 40; }
    else if rank == RANK_LUNATIC { ways = 16; gap = 36; }
    configure_emitters(ways);

    loop {
        // Source BossCard1_at2b: $C=7 rounds; %A starts at 0 and grows by pi/B each round.
        for r in 0..7 {
            fire_round(((r * 32768) / ways) as angle);
            wait(gap);
        }
        // Non-blocking moveRand(60,4,1.0) runs in parallel with the source wait(60).
        card_move_rand();
        card_wait(60);
    }
}

async sub boss_main() {
    set_invuln(122);   // 120-frame practice buffer plus spawn/timer offset
    set_hurtbox(20fx); // source setHurtbox(40,40): circle half-side
    set_hitbox(24fx);  // source setHitbox(48,48): circle half-side
    spell_begin(0, SPELL_WIND, pattern, TIME_LIMIT, 0, 0, 0);
    wait_spell();
    move_vel(0, 0deg, 0fx, EASE_LINEAR);
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0fx, 128fx, 15400, 0, 0, 0, boss_main);
    loop { wait(600); }
}
