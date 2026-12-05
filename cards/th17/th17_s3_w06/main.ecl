// TH17 v1.00b Stage 3 MainSub05 (st03.ecl.txt:1058-1072).
// Source closure: GirlC01 (507-529) and GirlC01_at (531-588).
// MainFront enters MainSub05 before the Boss slot is filled, so every
// enmCreateF succeeds naturally (this is not the early-kill reward formation).
// Animal spirits, item drops (dropExtra), ANM and sound are omitted per the
// approved TH17 scope; the real girls keep their native hit windows.
const TIME_LIMIT: int = 2400;
const OPENING_BUFFER: int = 120;

// Source etSprite(0, 18, 3): TH17 type 18 BIG_BALL, radius 8.5, color 3.
const TH17_BIG_BALL: int = 640;
const BULLET_COLOR: int = 3;

// Source etSpeed(0, 1.5, 1.5) with M=1 uses the 1.5 first-shot speed.
const BULLET_SPEED: fx = 1.5fx;
// Source etEx ANIM a=1: position -= 4 * velocity at spawn, 4 * 1.5 = 6 px.
const SPAWN_BACKOFF: fx = 6fx;

// Source etEx VELTIME a=120, r=[3.5/3.5/4.0/4.5], s=-999999 (keep the
// current bullet angle): scalar speed ramps linearly from 1.5 over 120 frames.
xformdef GIRL_RAMP(target: fx) {
    step_speed(target, 120 + 65536 * EASE_LINEAR);
}

// GirlC01_at (531-588). wait(60), then etOn with an etAim(0,0) aimed fan:
// 3/7/9/11 ways, spacing 40/15/12/10 degrees, B = 10/10/14/20 volleys and
// 40/40/30/20 frame gaps. Source jumps to the if($B--) check first, so the
// body (etOn + wait) runs exactly B times; A is resolved per volley.
async sub girl_fire() {
    var rank: int = global(GVAR_RANK);
    var ways: int = 3;
    var delta: angle = 40deg;       // 0.698132 rad
    var volleys: int = 10;
    var gap: int = 40;
    var target: fx = 3.5fx;
    if rank == RANK_NORMAL { ways = 7; delta = 15deg; }              // 0.261799 rad
    if rank == RANK_HARD { ways = 9; delta = 12deg; volleys = 14; gap = 30; target = 4fx; }   // 0.20944 rad
    if rank == RANK_LUNATIC { ways = 11; delta = 10deg; volleys = 20; gap = 20; target = 4.5fx; } // 0.174533 rad

    sh_reset(0);                    // etNew(0)
    sh_sprite(0, TH17_BIG_BALL, BULLET_COLOR);  // etSprite(0,18,3)
    sh_aim(0, 1);                   // etAim(0,0): player angle added at fire time
    sh_ring(0, 0);                  // mode 0 fan
    sh_count(0, ways, 1);           // etCount(0,N,1)
    sh_angle(0, 0deg, delta);       // etAngle(0, 0.0, per-rank step)
    sh_speed(0, BULLET_SPEED, 0fx); // etSpeed(0,1.5,1.5), M=1
    sh_xform(0, GIRL_RAMP(target)); // etEx VELTIME 120
    sh_dist(0, -SPAWN_BACKOFF);     // ANIM a=1 birth retreat
    wait(60);
    for v in 0..volleys {
        sh_fire(0);
        wait(gap);
    }
}

// GirlC01 (507-529). 32x32 hurtbox and 24x24 hitbox (half side), then moveVel
// down at 2 and a 80-frame quadratic-in decel to 0; the firing task starts
// concurrently. At source t=130 speed eases to 0.2 over 80 frames, at t=430
// to 1.4 over 80 frames; it keeps drifting down and offscreen recycling
// removes it. No invuln is added (native hurt window).
async sub girl() {
    set_hurtbox(16fx);                        // setHurtbox(32,32)
    set_hitbox(12fx);                         // setHitbox(24,24)
    move_vel(0, 90deg, 2fx, EASE_LINEAR);     // moveVel(pi/2, 2.0)
    move_vel(80, 90deg, 0fx, EASE_QUAD_IN);   // moveVelTime(80, 1, pi/2, 0)
    spawn girl_fire();                        // @GirlC01_at() async
    wait(130);
    move_vel(80, 90deg, 0.2fx, EASE_QUAD_IN); // moveVelTime(80, 1, pi/2, 0.2)
    wait(300);
    move_vel(80, 90deg, 1.4fx, EASE_QUAD_IN); // moveVelTime(80, 1, pi/2, 1.4)
    loop { wait(1000); }                      // GirlC01_416/_436 wait loop
}

// MainSub05 (1058-1072): two 2800 HP girls at t=0, then one every 280-300
// frames; the last pair has 2000 HP. The pattern does not end the segment on
// a kill; phase time is the practice budget.
async sub pattern() {
    wait(OPENING_BUFFER);
    _ = spawn_enemy(32fx, -48fx, 2800, 0, 1000, 0, girl());
    _ = spawn_enemy(-32fx, -48fx, 2800, 0, 1000, 0, girl());
    wait(300);
    _ = spawn_enemy(128fx, -48fx, 2800, 0, 1000, 0, girl());
    wait(280);
    _ = spawn_enemy(-128fx, -48fx, 2800, 0, 1000, 0, girl());
    wait(280);
    _ = spawn_enemy(-64fx, -48fx, 2800, 0, 1000, 0, girl());
    wait(280);
    _ = spawn_enemy(-32fx, -48fx, 2000, 0, 1000, 0, girl());
    _ = spawn_enemy(32fx, -48fx, 2000, 0, 1000, 0, girl());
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
