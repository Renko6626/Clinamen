// TH17 v1.00b Stage 6 MainSub01 (st06.ecl.txt:753-808) with ECir01 (137-171)
// and ECir01_at (226-257). Card frame = source frame + 120 opening buffer.
// Animal spirits, item drops, ANM, colour/alpha/layer and sound are omitted per
// the approved TH17 scope; the real ECir keep their native 60-frame protection
// window and a kill stops only that enemy's own firing task.
const TIME_LIMIT: int = 1230;
const OPENING_BUFFER: int = 120;

const TH17_BALL2: int = 432;       // etSprite(0,5,6): type 5 Ball2, color 6
const ECIR_HP: int = 600;          // enmCreate life
const SHOT_SPREAD_BAM: int = 728;  // 0.06981317 rad = 4 deg

// ECir01 (137-171). setHurtbox(24,24)/setHitbox(16,16) use the square inradius
// 12/8. flagSet(15) for 60 frames is the native no-damage + no-body window
// (bits 0 and 1 of the low flag word). moveVelTime(60, mode1, F2, 1.0) is a
// 60-frame quad-in acceleration from 0 to 1; at t=60 the speed snaps to 0.4,
// quad-in decelerates to 0 over 200 frames, then to the signed -1 return leg
// over 60 frames and keeps drifting (cannot clamp the negative speed).
async sub ecir(ang: angle, speed: fx, origin_y: fx) {
    set_hurtbox(12fx);
    move_to(0, $self_x, origin_y, EASE_LINEAR);
    set_hitbox(8fx);
    set_invuln(61);
    set_enemy_flag(ENEMY_NO_BODY, 1);
    move_vel(0, ang, 0fx, EASE_LINEAR);
    move_vel(60, ang, 1fx, EASE_QUAD_IN);
    wait(60);
    set_enemy_flag(ENEMY_NO_BODY, 0);
    spawn ecir_fire(speed);
    move_vel(0, ang, 0.4fx, EASE_LINEAR);
    move_speed(200, 0fx, EASE_QUAD_IN);
    wait(200);
    move_speed(60, -1fx, EASE_QUAD_IN);
    loop { wait(1000); }
}

// ECir01_at (226-257). wait(10), then etOn volleys; count 5/5/10/20 with
// intervals 180/60/40/20. etAim mode 3 with etCount(0,1,1) means each bullet
// flies at alpha = ANGLE_PLAYER + RANDF2*4deg. a=1 ANIM keeps the birth
// retreat position -= 4*velocity, so the muzzle is 4*speed back along alpha.
async sub ecir_fire(speed: fx) {
    wait(9);  // The child task starts one tick after the t=60 handoff.
    var rank: int = global(GVAR_RANK);
    var shots: int = 5;
    var interval: int = 180;
    if rank == RANK_NORMAL { interval = 60; }
    if rank >= RANK_HARD { shots = 10; interval = 40; }
    if rank >= RANK_LUNATIC { shots = 20; interval = 20; }
    for k in 0..shots {
        var off: int = ((rand(65536) - 32768) * SHOT_SPREAD_BAM) / 32768;
        var a: angle = aim_player() + (off as angle);
        var bx: fx = $self_x - 4fx * (speed * cos(a));
        var by: fx = $self_y - 4fx * (speed * sin(a));
        _ = fire(TH17_BALL2, 6, bx, by, speed, a, none, none);
        wait(interval);
    }
}

sub spawn_ecir(x: fx, y: fx, ang: angle, speed: fx) {
    _ = spawn_enemy(x, 600fx, ECIR_HP, 0, 1000, 0, ecir(ang, speed, y));
}

// MainSub01 (753-808). F = 4/8/8/8, F1 = 1.3/2/3/4, F' = 6/12/12/12.
// t0: both sides x=+-90,y=128 (F each); t240: y=64 and y=224 (F each);
// t540: midline x=0,y=128 (F'). Angles step by 2*pi/F (65536/F BAM) from
// pi/2 downward (upward for the midline group) and every ECir inherits the
// current F2 and F1. The source's final 570-frame clear wait is the phase tail.
async sub pattern() {
    var rank: int = global(GVAR_RANK);
    var n: int = 8;
    var speed: fx = 2fx;
    if rank == RANK_EASY { n = 4; speed = 1.3fx; }
    if rank >= RANK_HARD { speed = 3fx; }
    if rank >= RANK_LUNATIC { speed = 4fx; }
    var n_last: int = 12;
    if rank == RANK_EASY { n_last = 6; }

    // Reserve the enemy off-screen one tick before its owner task starts.
    wait(OPENING_BUFFER - 1);

    var step: int = 65536 / n;
    var m: int = n - 1;
    var ang: int = 16384;  // pi/2
    for i in 0..n {
        ang = ang - step;
        spawn_ecir(90fx, 128fx, ang as angle, speed);
    }
    ang = 16384;
    for j in 0..n {
        ang = ang - step;
        spawn_ecir(-90fx, 128fx, ang as angle, speed);
    }

    wait(240);

    ang = 16384;
    for k in 0..m {
        ang = ang - step;
        spawn_ecir(0fx, 64fx, ang as angle, speed);
    }
    ang = ang - step;
    spawn_ecir(0fx, 64fx, ang as angle, speed);
    ang = 16384;
    for l in 0..m {
        ang = ang - step;
        spawn_ecir(0fx, 224fx, ang as angle, speed);
    }
    ang = ang - step;
    spawn_ecir(0fx, 224fx, ang as angle, speed);

    wait(300);

    var step_last: int = 65536 / n_last;
    var m_last: int = n_last - 1;
    ang = -16384;  // -pi/2
    for w in 0..m_last {
        ang = ang + step_last;
        spawn_ecir(0fx, 128fx, ang as angle, speed);
    }
    ang = ang + step_last;
    spawn_ecir(0fx, 128fx, ang as angle, speed);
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
