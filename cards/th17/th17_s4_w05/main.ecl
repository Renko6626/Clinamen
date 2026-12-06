// TH17 v1.00b Stage 4 MainSub04 (st04.ecl.txt:1237-1252).
// Source closure: GirlC01 (573-595), GirlC01_at (597-665).
// Animal spirits, dropExtra, ANM and sound are omitted per the approved TH17
// scope; the real girls keep their native hit windows (2000 HP, no invuln).

const TIME_LIMIT: int = 1570;      // 120-frame practice buffer + 1450 practice budget
const OPENING_BUFFER: int = 120;
const GIRL_HP: int = 2000;

// Source etSprite(0, 33, 1): TH17 type 33 GLOW_BALL, radius 12, color 1.
const TH17_GLOW_BALL: int = 880;
const BULLET_COLOR: int = 1;
const SPIN_RATE: angle = 0.5deg;   // source (0.017453292 * 0.5) rad = 0.5 deg/frame

// Source etEx(0,0,2,...) ANIM a=1: position -= 4 * velocity at spawn, carried by sh_dist.
// Source etEx(0,0,8,240,-999999,0.0,s) ANGLE_ACCEL: a=240, r=0 (speed increment),
// s = %F0 * 0.5 deg/frame.  Each volley copies the emitter when it fires, so the
// alternating +-rate is configured per volley (same idiom as the verified s1_mb1).
xformdef GIRL_SPIN(rate: angle) {
    @240 set_ang_vel(rate);
    set_ang_vel(0deg);
}

// GirlC01_at (597-665). wait(60), etNew(0), etAim(0,3) fixed-direction ring,
// N = 7/14/19/24 ways, base 0, layer delta 40/15/12/10 deg (unused at M=1),
// speed 2.0/2.0/2.5/3.0 (M=1 first endpoint only).  The loop is entered via the
// if($A--) check first, so the body (shot, wait, shot, wait) runs A=2/3/4/5 times;
// gaps 120/80/60/40 frames.  Odd volleys spin +%F0, even volleys -%F0.
async sub girl_fire(f0: int) {
    wait(60);
    var rank: int = global(GVAR_RANK);
    var ways: int = 7;
    var delta: angle = 40deg;      // 0.698132 rad
    var speed: fx = 2fx;
    var gap: int = 120;
    var rounds: int = 2;
    if rank == RANK_NORMAL { ways = 14; delta = 15deg; gap = 80; rounds = 3; }   // 0.261799 rad
    if rank == RANK_HARD { ways = 19; delta = 12deg; speed = 2.5fx; gap = 60; rounds = 4; } // 0.20944 rad
    if rank == RANK_LUNATIC { ways = 24; delta = 10deg; speed = 3fx; gap = 40; rounds = 5; } // 0.174533 rad

    var spin: angle = SPIN_RATE;
    if f0 < 0 { spin = 0deg - SPIN_RATE; }

    sh_reset(0);                                             // etNew(0)
    sh_sprite(0, TH17_GLOW_BALL, BULLET_COLOR);              // etSprite(0,33,1)
    sh_ring(0, 1);                                           // etAim(0,3): fixed ring
    sh_aim(0, 0);
    sh_count(0, ways, 1);                                    // etCount(0,N,1)
    sh_angle(0, 0deg, delta);                                // etAngle(0,0.0,delta)
    sh_speed(0, speed, 0fx);                                 // etSpeed(0,s0,1.5); M=1 uses s0
    sh_dist(0, -4fx * speed);                                // ANIM a=1 birth reverse

    for r in 0..rounds {
        sh_xform(0, GIRL_SPIN(spin));
        sh_fire(0);
        wait(gap);
        sh_xform(0, GIRL_SPIN(0deg - spin));
        sh_fire(0);
        wait(gap);
    }
}

// GirlC01 (573-595). 32x32 hurtbox and 24x24 hitbox (half side = inscribed radius),
// moveVel(pi/2, 2.0) plus a concurrent 80-frame quadratic-in decel to 0.2.  The
// attack task is the async GirlC01_at and dies with this enemy.  The second 0.2
// retarget at source t=300 is redundant; at t=600 the speed ramps to 1.4 and the
// enemy keeps drifting down until the native wait(1000) loop.
async sub girl(f0: int) {
    set_hurtbox(16fx);                              // setHurtbox(32, 32)
    set_hitbox(12fx);                               // setHitbox(24, 24)
    move_vel(0, 90deg, 2fx, EASE_LINEAR);           // moveVel(pi/2, 2.0)
    move_vel(80, 90deg, 0.2fx, EASE_QUAD_IN);       // moveVelTime(80,1,pi/2,0.2)
    spawn girl_fire(f0);                            // @GirlC01_at() async
    wait(300);
    move_vel(80, 90deg, 0.2fx, EASE_QUAD_IN);       // moveVelTime(80,1,pi/2,0.2)
    wait(300);
    move_vel(80, 90deg, 1.4fx, EASE_QUAD_IN);       // moveVelTime(80,1,pi/2,1.4)
    loop { wait(1000); }                            // GirlC01_416 / _436 wait loop
}

// MainSub04 (1237-1252): first pair at t=0, F0 +1 (left) / -1 (right); second pair
// at t=240 with the signs swapped.  Every girl inherits its own F0 at creation.
async sub pattern() {
    wait(OPENING_BUFFER);
    _ = spawn_enemy(-64fx, -48fx, GIRL_HP, 0, 1000, 0, girl(1));
    _ = spawn_enemy(64fx, -48fx, GIRL_HP, 0, 1000, 0, girl(-1));
    wait(240);
    _ = spawn_enemy(-64fx, -48fx, GIRL_HP, 0, 1000, 0, girl(-1));
    _ = spawn_enemy(64fx, -48fx, GIRL_HP, 0, 1000, 0, girl(1));
    wait(240);
}

// No native HP line or source timeout in this wave: the director only carries the
// practice clock, is not hittable and has no body collision.
async sub director() {
    set_hurtbox(0fx);
    set_enemy_flag(ENEMY_NO_BODY, 1);
    phase_begin(0, pattern, TIME_LIMIT, 0);
    wait_spell();
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0fx, 0fx, 1000, 0, 0, 0, director);
    loop { wait(600); }
}
