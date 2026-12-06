// TH17 v1.00b Stage 4 MainSub07 (st04.ecl.txt:1319-1340).
// Source closure: Phantom03 (1803-1823) + Phantom03_at (1825-1865).
// MainSub07 runs 8 rounds of 8 enmCreateF Phantom03 (waits 50/50/50/40 per round).
// enmCreateF checks boss0 and skips the creation while the midboss lives; standalone
// practice treats that slot as released and reproduces the whole 8x8 formation, while
// the source clock keeps running (the gates never pause the waits).
// Animal spirits, item drops (dropExtra), ANM and sound are omitted per the approved
// TH17 scope; the real Phantoms keep their native hit windows.

const TIME_LIMIT: int = 2370;
const OPENING_BUFFER: int = 120;

// Source etSprite(0, 12, 2): TH17 type 12 ARROWHEAD, radius 2.4, color 2.
const TH17_ARROWHEAD: int = 544;
const BULLET_COLOR: int = 2;
const PHANTOM_HP: int = 280;

// Source etSpeed(0, 0.8, 1.0) with etCount(...,1): M=1 so every route uses 0.8.
const BULLET_SPEED: fx = 0.8fx;
// Source etEx ANIM a=1: position -= 4 * velocity at spawn, 4 * 0.8 = 3.2 px.
const SPAWN_BACKOFF: fx = 3.2fx;

// Source etEx VELTIME a=80, r = 1.5/2.2/2.6/3.0 by rank, s=-999999 (keep the
// current bullet angle): scalar speed ramps linearly from 0.8 over 80 frames.
xformdef PHANTOM_RAMP(target: fx) {
    step_speed(target, 80 + 65536 * EASE_LINEAR);
}

// Phantom03_at (1825-1865). etNew/etAim(0,3) fixed ring, etSprite(0,12,2),
// etCount E/N/H/L = 14/36/42/42 x 1, etAngle base 0 with delta 3deg (the initial
// angle is overwritten before the first etOn and is unused at M=1).
// do-while: goto the if($A--) check first, so the body (etAngle %RANDRAD,
// etOn, wait(60)) runs diffI(A,1,1,1,3) = 1/1/1/3 times; each volley re-draws
// the ring base angle. VELTIME is attached once and sampled per spawned bullet.
async sub phantom_fire() {
    var rank: int = global(GVAR_RANK);
    var ways: int = 36;              // !E 14 / !N 36 / !H 42 / !LO 42
    var target: fx = 2.2fx;          // !E 1.5 / !N 2.2 / !H 2.6 / !LO 3.0
    var volleys: int = 1;            // diffI($A, 1, 1, 1, 3)
    if rank == RANK_EASY { ways = 14; target = 1.5fx; }
    if rank == RANK_HARD { ways = 42; target = 2.6fx; }
    if rank == RANK_LUNATIC { ways = 42; target = 3fx; volleys = 3; }

    sh_reset(0);                    // etNew(0)
    sh_sprite(0, TH17_ARROWHEAD, BULLET_COLOR);  // etSprite(0, 12, 2)
    sh_ring(0, 1);                  // etAim(0, 3) fixed full ring, no aim
    sh_count(0, ways, 1);           // etCount(0, N, 1)
    sh_speed(0, BULLET_SPEED, 0fx); // M=1 -> 0.8 on every route
    sh_dist(0, -SPAWN_BACKOFF);     // ANIM a=1 birth retreat
    sh_xform(0, PHANTOM_RAMP(target));  // etEx VELTIME(80, target, current angle)
    wait(10);
    for v in 0..volleys {
        sh_angle(0, (rand(65536) - 32768) as angle, 0deg);  // etAngle(%RANDRAD, 0)
        sh_fire(0);
        wait(60);
    }
}

// Phantom03 (1803-1823). 28x28 hurtbox and 16x16 hitbox (half side); zero-speed
// moveVel, then at source t=180 a re-sampled ANGLE_PLAYER with moveVelTime(120,
// mode 0, ANGLE_PLAYER, 3.0): linear speed ramp 0 -> 3. The source then waits
// forever between Phantom03_352/_372, so delete() is unreachable and the enemy
// leaves only when killed (or recycles offscreen).
async sub phantom() {
    set_hurtbox(14fx);                         // setHurtbox(28,28)
    set_hitbox(8fx);                           // setHitbox(16,16)
    move_vel(0, aim_player(), 0fx, EASE_LINEAR);   // moveVel(%ANGLE_PLAYER, 0)
    wait(60);
    spawn phantom_fire();                      // @Phantom03_at() async
    wait(120);
    move_vel(0, aim_player(), 0fx, EASE_LINEAR);   // moveVel(%ANGLE_PLAYER, 0)
    move_vel(120, aim_player(), 3fx, EASE_LINEAR); // moveVelTime(120, 0, ...)
    wait(180);
    loop { wait(1000); }                       // Phantom03_352/_372
}

// enmCreateF("%RANDF2" x/y): x drawn first, then y, each in [-32, 32); positions
// are relative to the (0,0) stage director, so they equal the source coordinates.
sub spawn_phantom(xbase: fx, ybase: fx) {
    var rx: fx = (((rand(65536) - 32768) as fx) / 32768) * 32fx;
    var ry: fx = (((rand(65536) - 32768) as fx) / 32768) * 32fx;
    _ = spawn_enemy(xbase + rx, ybase + ry, PHANTOM_HP, 0, 1000, 0, phantom);
}

// MainSub07 loop body: four pairs per round, 8 rounds, gaps 50/50/50/40.
async sub pattern() {
    wait(OPENING_BUFFER);
    for r in 0..8 {
        spawn_phantom(-140fx, 96fx);
        spawn_phantom(140fx, 96fx);
        wait(50);
        spawn_phantom(-80fx, 112fx);
        spawn_phantom(80fx, 112fx);
        wait(50);
        spawn_phantom(-30fx, 128fx);
        spawn_phantom(30fx, 128fx);
        wait(50);
        spawn_phantom(-160fx, 144fx);
        spawn_phantom(160fx, 144fx);
        wait(40);
    }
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
