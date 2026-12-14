// TH17 v1.00b Stage 6 ordinary route, MainSub02.
//   entry  : st06.ecl.txt:810-859  MainSub02
//   enemies: st06.ecl.txt:259-293  ECir02
//   firing : st06.ecl.txt:348-379  ECir02_at
// Visuals (anm*), drops and the whole animal-spirit system are omitted per the
// approved scope; real enemy behaviour, protection window and scheduling kept.

const TH17_BALL2: int = 432;          // bullet-types row: source type 5, color 2

const TIME_LIMIT: int = 710;          // 120 opening buffer + 590 native (390 formation + 200 to next wave)
const ORIGINAL_TIME_LIMIT: int = 590; // native MainSub02 timeline incl. MainLatter's trailing wait(200)
const OPENING_BUFFER: int = 120;

const ENEMY_HP: int = 600;            // enmCreateF(..., 600, 1000, 2)
const ENEMY_SCORE: int = 1000;

// MainSub02: four waves of ECir02 formation. Each wave is A enemies stacked on one
// point, angles stepping -2pi/A from pi/2; the 4th wave adds a fixed left group of 8.
async sub pattern() {
    // Reserve the enemy off-screen one tick before its owner task starts.
    wait(OPENING_BUFFER - 1);

    var rank: int = global(GVAR_RANK);
    var f1: fx = 5.0fx;      // diffF 1.5 / 3.0 / 4.0 / 5.0 (bullet speed, ECir02_at etSpeed)
    var a: int = 8;          // diffI $A = 4 / 8 / 8 / 8 (wave count)
    var shots: int = 15;     // diffI $B = 7 / 7 / 10 / 15 (ECir02_at volley count)
    var interval: int = 25;  // !E/!N/!H/!LO wait = 120 / 45 / 30 / 25
    if rank == RANK_EASY   { f1 = 1.5fx; a = 4; shots = 7;  interval = 120; }
    if rank == RANK_NORMAL { f1 = 3.0fx; a = 8; shots = 7;  interval = 45; }
    if rank == RANK_HARD   { f1 = 4.0fx; a = 8; shots = 10; interval = 30; }

    spawn_ring(140fx, a, f1, shots, interval);   // t = 0
    wait(130);
    spawn_ring(-140fx, a, f1, shots, interval);  // t = 130
    wait(130);
    spawn_ring(140fx, a, f1, shots, interval);   // t = 260
    wait(130);
    spawn_ring(90fx, a, f1, shots, interval);    // t = 390, right
    spawn_ring(-90fx, 8, f1, shots, interval);   // t = 390, fixed left group of 8
}

// Spawn one stacked wave: F2 starts at pi/2 and steps -2pi/count before each create.
sub spawn_ring(cx: fx, count: int, f1: fx, shots: int, interval: int) {
    var f2: angle = 90deg;
    var step: angle = (0 - (65536 / count)) as angle;
    var k: int = 0;
    while k < count {
        f2 = f2 + step;
        _ = spawn_enemy(cx, 600fx, ENEMY_HP, 0, ENEMY_SCORE, 0, ecir02(f1, f2, shots, interval));
        k = k + 1;
    }
}

// ECir02: 60-frame protected spin-in, then cruise, then reverse drift. ECir02_at fires
// in a child task; killing this enemy tears down its tree while fired bullets persist.
async sub ecir02(f1: fx, f2: angle, shots: int, interval: int) {
    set_hurtbox(12fx);                     // setHurtbox(24,24) square -> inscribed half-side
    move_to(0, $self_x, 128fx, EASE_LINEAR);
    set_hitbox(8fx);                       // setHitbox(16,16) square -> inscribed half-side
    set_invuln(61);                        // flagSet(15): no damage for 60 frames
    set_enemy_flag(ENEMY_NO_BODY, 1);      // flagSet(15): no body collision for 60 frames

    // moveVel(F2, 0) + moveVelTime(60, mode1, F2, 1.0): speed 0 -> 1.0, quadratic-in
    move_vel(0, f2, 0fx, EASE_LINEAR);
    move_speed(60, 1.0fx, EASE_QUAD_IN);

    wait(60);
    set_enemy_flag(ENEMY_NO_BODY, 0);      // flagClear(15)
    spawn ecir_fire(f1, shots, interval);  // @ECir02_at() async

    // moveVel(F2, 0.4) + moveSpeedTime(200, mode1, 0.0): speed 0.4 -> 0
    move_vel(0, f2, 0.4fx, EASE_LINEAR);
    move_speed(200, 0fx, EASE_QUAD_IN);

    wait(200);
    // moveSpeedTime(60, mode1, -1.0): reverse along F2; expressed as flipped angle at
    // zero speed so the drift is identical without relying on a negative-speed write.
    move_angle(0, f2 + 180deg, EASE_LINEAR);
    move_speed(60, 1.0fx, EASE_QUAD_IN);

    loop { wait(1000); }                   // ECir02_720/740: stay alive until killed
}

// ECir02_at: aimed single shots with +/-4deg jitter, one per difficulty interval.
async sub ecir_fire(f1: fx, shots: int, interval: int) {
    wait(9);  // The child task starts one tick after the t=60 handoff.
    var i: int = 0;
    while i < shots {
        // etAngle: ANGLE_PLAYER + RANDF2 * 0.06981317 (4 deg); RANDF2 in [-1,1] -> discrete BAM
        var a: angle = aim_player() + ((rand(1457) - 728) as angle);
        // etEx ANIM a=1: entry keeps position -= 4 * velocity (birth output stays put)
        var bx: fx = $self_x - 4.0fx * f1 * cos(a);
        var by: fx = $self_y - 4.0fx * f1 * sin(a);
        _ = fire(TH17_BALL2, 2, bx, by, f1, a, none, none);
        wait(interval);
        i = i + 1;
    }
}

// Independent director: invulnerable, no body collision, does not fire. Carries the
// segment timer; real ECir02 enemies are spawned by pattern after the opening buffer.
async sub control() {
    set_invuln(65535);
    set_enemy_flag(ENEMY_NO_BODY, 1);
    phase_begin(0, pattern, TIME_LIMIT, 0);
    wait_spell();
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0fx, 0fx, 1000, 0, 0, 0, control);
    loop { wait(60); }
}
