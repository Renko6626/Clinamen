// TH17 v1.00b Stage 3 MainSub02 (st03.ecl.txt:983-1010) + Phantom01/Phantom01_at (1289-1364).
// Two async queues: left 7 non-mirrored at x=-216 (MainSub02) and right 7 mirrored at x=+216
// (MainSub02b); each queue ends with one line-994/1008 tail at x=-216, non-mirrored.

const TIME_LIMIT: int = 1280;
const OPENING_BUFFER: int = 120;

// Source etSprite(0, 4, 4): TH17 type 4 / color 4.
const TH17_BALL: int = 416;

// Source etEx WAIT(60) then VELTIME(a=80, current angle, difficulty speed) on every bullet.
xformdef PHANTOM_ACCEL(target: fx) {
    wait(60);
    step_speed(target, 80);
}

// Phantom01_at (1307-1364): fixed fan mode 1, one bullet per etOn, re-aimed at the player
// before each shot. Easy has an independent 1/3 gate per round that also skips that round's wait.
async sub phantom_fire() {
    var rank: int = global(GVAR_RANK);
    var rounds: int = 3;
    var pre: int = 60;
    var gap: int = 60;
    var target: fx = 2.5fx;                     // !E
    if rank == RANK_NORMAL { target = 4fx; }    // !N
    if rank == RANK_HARD { pre = 10; gap = 35; rounds = 8; target = 5fx; }   // !H
    if rank == RANK_LUNATIC { pre = 10; gap = 20; rounds = 20; target = 5fx; } // !LO

    wait(pre);
    for r in 0..rounds {
        // Gate failure (1342) jumps to 1361-1362: skips this round's 3 shots and the
        // round wait, but $A-- still runs, so later rounds remain independent.
        if rank == RANK_EASY && rand(3) != 0 { continue; }
        for s in 0..3 {
            wait(1);
            var aim: angle = aim_player();      // etAngle(0, ANGLE_PLAYER, ...) at etOn
            // ANIM(a=1) birth reverse: 4 * 0.2 px behind along the shot angle.
            _ = fire(TH17_BALL, 4,
                     $self_x - 0.8fx * cos(aim), $self_y - 0.8fx * sin(aim),
                     0.2fx, aim, PHANTOM_ACCEL(target), none);
        }
        wait(gap);
    }
}

// Phantom01 (1289-1305): 28x28 hurtbox, 16x16 hitbox, 45deg speed 1 eased to 0deg speed 4
// over 120 frames (mode 0 linear). Mirrored enemies negate the x component (135deg -> 180deg).
async sub phantom(mirror: int) {
    set_hurtbox(14fx);
    set_hitbox(8fx);
    var a0: angle = 45deg;
    var a1: angle = 0deg;
    if mirror != 0 { a0 = 135deg; a1 = 180deg; }
    move_vel(0, a0, 1fx, EASE_LINEAR);
    move_vel(120, a1, 4fx, EASE_LINEAR);
    spawn phantom_fire();
    wait(180);
    loop { wait(1000); }
}

// MainSub02 (983-996): seven creates at t=0..240, then the line-994 tail at t=280.
async sub formation_left() {
    for i in 0..7 {
        var u: fx = ((rand(65536) - 32768) as fx) / 32768;   // %RANDF2
        _ = spawn_enemy(-216fx, 32fx + u * 32fx, 120, 0, 1000, 0, phantom(0));
        wait(40);
    }
    var u2: fx = ((rand(65536) - 32768) as fx) / 32768;
    _ = spawn_enemy(-216fx, 32fx + u2 * 32fx, 120, 0, 1000, 0, phantom(0));   // tail, line 994
}

// MainSub02b (998-1010): mirrored queue; its tail (line 1008) is at x=-216 and not mirrored.
async sub formation_right() {
    for i in 0..7 {
        var u: fx = ((rand(65536) - 32768) as fx) / 32768;
        _ = spawn_enemy(216fx, 32fx + u * 32fx, 120, 0, 1000, 0, phantom(1));
        wait(40);
    }
    var u2: fx = ((rand(65536) - 32768) as fx) / 32768;
    _ = spawn_enemy(-216fx, 32fx + u2 * 32fx, 120, 0, 1000, 0, phantom(0));   // tail, line 1008
}

async sub pattern() {
    wait(OPENING_BUFFER);
    spawn formation_right();
    spawn formation_left();
    loop { wait(1); }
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
