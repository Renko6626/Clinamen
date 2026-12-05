// TH17 v1.00b Stage 3 · MainSub06e/MainSub06f 中 Boss 槽门条件编队
// st03.ecl.txt:1133-1162 (MainSub06e/f), 1420-1436 (Phantom01d),
// 1438-1478 (Phantom01d_at).
// Card frame = source t + 122: control enemy 1f + pattern first run 1f +
// OPENING_BUFFER 120.  Source t=0 is MainSub06e's first create.
// MainSub06e/f are the F/MF stage-enemy formations whose single create is
// skipped while the midboss slot is occupied; the standalone card uses the
// approved full-formation reading (no midboss, nothing compensated).
// Animal spirits and item drops are omitted per the approved TH17 scope.
const TIME_LIMIT: int = 1620;
const OPENING_BUFFER: int = 120;

const TH17_BALL: int = 416;   // etSprite(0,4,4): source type 4 Ball radius 4, color 4

// Phantom01d_at EX 1441-1459: ANIM a=1 (birth reverse 4*0.2 kept via sh_dist),
// WAIT 60, then VELTIME a=80 linear with direction kept (s=-999999) to the
// difficulty target scalar speed: E 2.5, N/H/L 4.0.
xformdef PHANTOM_ACCEL(target: fx) {
    wait(60);
    step_speed(target, 80 + 65536 * EASE_LINEAR);
}

// Phantom01d_at 1438-1478.  etAim(0,1) is a single fixed lane; etAngle's
// ANGLE_PLAYER sentinel re-aims at the player at each etOn, which maps to
// sh_aim(0,1) resolved at sh_fire with zero offset.  Three rounds; each round
// fires three shots with wait(1) before each, then waits 60 regardless.
// Easy rolls its own rand%3==0 gate per round and skips only the three shots.
async sub phantom01d_at() {
    var rank: int = global(GVAR_RANK);
    var target: fx = 4fx;
    if rank == RANK_EASY { target = 2.5fx; }
    sh_reset(0);                           // etNew(0)
    sh_sprite(0, TH17_BALL, 4);            // etSprite(0,4,4)
    sh_aim(0, 1);                          // etAim(0,1) + ANGLE_PLAYER
    sh_ring(0, 0);
    sh_count(0, 1, 1);                     // etCount(0,1,1)
    sh_speed(0, 0.2fx, 0fx);               // etSpeed(0,0.2,1.0), M=1 -> 0.2
    sh_dist(0, -0.8fx);                    // ANIM a=1: position -= 4 * 0.2 along the angle
    sh_xform(0, PHANTOM_ACCEL(target));
    wait(60);
    for r in 0..3 {
        var can_fire: int = 1;
        if rank == RANK_EASY {
            can_fire = 0;
            if rand(3) == 0 { can_fire = 1; }
        }
        if can_fire == 1 {
            for i in 0..3 {
                wait(1);
                sh_angle(0, 0deg, 10deg);  // etAngle(0, ANGLE_PLAYER, 10deg)
                sh_fire(0);                // etOn(0)
            }
        }
        wait(60);
    }
}

// Phantom01d 1420-1436.  ABS moveVel(pi/4,1) then moveVelTime(120,0,0.0,4.0)
// linear; the MF copies mirror it (45deg -> 135deg, target 0deg -> 180deg) and
// carry no ellipse.  Main task keeps the enemy alive; the tail loop matches the
// source's unreachable delete() and ends by offscreen recycling.
async sub phantom01d(mirror: int) {
    set_hurtbox(14fx);                     // setHurtbox(28,28) square half-side
    set_hitbox(8fx);                       // setHitbox(16,16) square half-side
    var a0: angle = 45deg;
    var a1: angle = 0deg;
    if mirror == 1 {
        a0 = 135deg;
        a1 = 180deg;
    }
    move_vel(0, a0, 1fx, EASE_LINEAR);     // moveVel(0.7853982, 1.0)
    move_vel(120, a1, 4fx, EASE_LINEAR);   // moveVelTime(120,0,0.0,4.0)
    spawn phantom01d_at();                 // @Phantom01d_at() async
    wait(180);
    loop { wait(1000); }
}

// One formation side: 44 HP90 enemies every 15 frames, then one HP120 tail and
// a 20-frame tail wait.  y = 32 + RANDF2*32 with RANDF2 in [-1,1).
sub side(x: fx, mirror: int) {
    for i in 0..44 {
        var y: fx = 32fx + ((rand(65536) - 32768) as fx) / 1024fx;
        _ = spawn_enemy(x, y, 90, 0, 1000, 0, phantom01d(mirror));
        wait(15);
    }
    var yt: fx = 32fx + ((rand(65536) - 32768) as fx) / 1024fx;
    _ = spawn_enemy(x, yt, 120, 0, 1000, 0, phantom01d(mirror));
    wait(20);
}

async sub side_async(x: fx, mirror: int) {
    side(x, mirror);
}

// MainSub06e (left, F) and MainSub06f (right, MF, started async first).  A
// spawned task first runs one frame later, so the right formation lags the
// left by one frame (both keep the 15-frame cadence).
async sub pattern() {
    wait(OPENING_BUFFER);
    spawn side_async(216fx, 1);
    side(-216fx, 0);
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
