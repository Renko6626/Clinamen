// TH17 v1.00b Stage 4 MainSub00 (st04.ecl.txt:1089-1111).
// Source: Phantom01 (1433-1453) + Phantom01_at (1455-1510).
// Animal spirits / item drops are omitted per the approved TH17 scope; ANM, sound
// and dropExtra are presentation-only.  All 33 enemies keep the source HP 240.

const TIME_LIMIT: int = 1320;
const OPENING_BUFFER: int = 120;
const PHANTOM_HP: int = 240;

// Source etSprite type 4 / color 2.
const TH17_BALL: int = 416;

// Source etEx VELTIME(a=80, target 2/4/5/5.5) along the entered bullet angle.
xformdef PHANTOM_ACCEL(target: fx) {
    step_speed(target, 80);
}

// Phantom01_at (1455-1510): one aimed bullet per volley.  etAim mode 1 with
// etCount(1,1) is a one-way fixed fan whose etAngle base is re-read from the
// player angle before each etOn.  A outer groups x B volleys = A*B fires.
async sub phantom_at() {
    var rank: int = global(GVAR_RANK);
    var groups: int = 1;
    var volleys: int = 1;
    var volley_wait: int = 3;
    var group_wait: int = 200;
    var speed: fx = 2fx;                    // !E
    if (rank == RANK_NORMAL) { volleys = 3; speed = 4fx; }          // !N
    if (rank == RANK_HARD) {                                        // !H
        groups = 3; volleys = 5; volley_wait = 2; group_wait = 100; speed = 5fx;
    }
    if (rank == RANK_LUNATIC) {                                     // !LO
        groups = 5; volleys = 9; volley_wait = 1; group_wait = 50; speed = 5.5fx;
    }
    wait(10);
    for g in 0..groups {
        for v in 0..volleys {
            wait(volley_wait);
            var dir: angle = aim_player();  // etAngle(ANGLE_PLAYER, 10deg)
            // ANIM(a=1) reverse: spawn 4*1.2 px behind along the shot angle.
            _ = fire(TH17_BALL, 2,
                     $self_x - 4.8fx * cos(dir), $self_y - 4.8fx * sin(dir),
                     1.2fx, dir, PHANTOM_ACCEL(speed), none);
        }
        wait(group_wait);
    }
}

// Phantom01 (1433-1453): 28x28 hurtbox / 16x16 hitbox squares, stand still for
// 240 frames while attacking, then re-read the player angle and accelerate to 4
// over 120 frames.  Never returns; the enemy stays until killed or off-screen.
async sub phantom() {
    set_hurtbox(14fx);
    set_hitbox(8fx);
    var dir0: angle = aim_player();         // moveVel(%ANGLE_PLAYER, 0)
    move_vel(0, dir0, 0fx, EASE_LINEAR);
    wait(60);
    spawn phantom_at();
    wait(180);
    var dir1: angle = aim_player();         // moveVelTime(120, 0, %ANGLE_PLAYER, 4)
    move_vel(0, dir1, 0fx, EASE_LINEAR);
    move_vel(120, dir1, 4fx, EASE_LINEAR);
    wait(180);
    loop { wait(1000); }
}

// Source enmCreate draws RANDF2 twice per enemy (x then y) and creates the left
// member before the right one.  cx is the left-side base; the right side is -cx.
sub spawn_pair(cx: fx, cy: fx) {
    var ux: fx = ((rand(65536) - 32768) as fx) / 32768;
    var uy: fx = ((rand(65536) - 32768) as fx) / 32768;
    _ = spawn_enemy(cx + ux * 32fx, cy + uy * 32fx, PHANTOM_HP, 0, 1000, 0, phantom());
    ux = ((rand(65536) - 32768) as fx) / 32768;
    uy = ((rand(65536) - 32768) as fx) / 32768;
    _ = spawn_enemy(-cx + ux * 32fx, cy + uy * 32fx, PHANTOM_HP, 0, 1000, 0, phantom());
}

// MainSub00_100 loop: A=4 iterations of four pairs, 10 frames apart, then one
// centre tail enemy at (0,64).
async sub formation() {
    wait(OPENING_BUFFER);
    for g in 0..4 {
        spawn_pair(-140fx, 96fx);
        wait(10);
        spawn_pair(-80fx, 112fx);
        wait(10);
        spawn_pair(-30fx, 128fx);
        wait(10);
        spawn_pair(-160fx, 144fx);
        wait(10);
    }
    _ = spawn_enemy(0fx, 64fx, PHANTOM_HP, 0, 1000, 0, phantom());
}

async sub control() {
    set_invuln(65535);
    set_enemy_flag(ENEMY_NO_BODY, 1);
    phase_begin(0, formation, TIME_LIMIT, 0);
    wait_spell();
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0fx, 0fx, 1000, 0, 0, 0, control);
    loop { wait(600); }
}
