// TH17 v1.00b Stage 4 wave 4: st04.ecl.txt:1176-1213 MainSub03 + 1215-1235 MainSub03b.
// Left Cir01 at x=-224 then right Cir00 at x=+224, 25 (Easy) / 50 (NHL) each with
// 20/10-frame spacing; MainSub03b starts asynchronously right after the left loop and
// spawns 6 Phantom01b pairs (HP 280) interleaved with waits 200/130/80/50/30.
// Card frame = source frame + 120 opening buffer; TIME_LIMIT = 2050 + 120 = 2170.

const TIME_LIMIT: int = 2170;
const OPENING_BUFFER: int = 120;
const TH17_INVERT_RICE: int = 592;   // Cir01_at/Cir00_at etSprite(0,15,2/4)
const TH17_BALL: int = 416;          // Phantom01b_at etSprite(0,4,2)

// etEx type 0x200000 VELTIME: a=80, r=per-rank target speed, s=-999999 keeps the fired
// angle, so the scalar speed ramps along the unchanged direction.
// The type-2 ANIM birth retreat (position -= 4*initial speed) is folded into sh_dist at
// each fire site; the approved simplification drops the animation timer/deceleration.
xformdef SPEED_UP(target: fx) {
    step_speed(target, 80 + 65536 * EASE_LINEAR);
}

// Cir01_at (st04:83-122) / Cir00_at (st04:24-63). One random-direction bullet per volley:
// etAim(0,1) fixed fan with 1 way, etAngle(%RANDRAD,0), then etOn.
// Cir01: sprite color 2, speed 1.2/1.2/1.8/2.2, 60 volleys.
// Cir00: sprite color 4, speed 1.2/1.2/1.8/2.3, volleys 30/30/50/100.
// Both: speed is constant per rank (only type-2 ANIM, no VELTIME); wait after each volley 45/15/9/7.
async sub cir_attack(kind: int) {
    var rank: int = global(GVAR_RANK);
    var speed: fx = 1.2fx;
    var interval: int = 45;
    var volleys: int = 60;
    var color: int = 2;
    if kind == 1 {
        color = 4;
        volleys = 30;
        if rank == RANK_HARD { volleys = 50; }
        if rank == RANK_LUNATIC { volleys = 100; }
    }
    if rank == RANK_NORMAL { interval = 15; }
    if rank == RANK_HARD { speed = 1.8fx; interval = 9; }
    if rank == RANK_LUNATIC {
        speed = 2.2fx;
        interval = 7;
        if kind == 1 { speed = 2.3fx; }
    }

    wait(20);                                  // Cir_at wait(20)
    sh_reset(0);                               // etNew(0)
    sh_sprite(0, TH17_INVERT_RICE, color);     // etSprite(0,15,color)
    sh_ring(0, 0);
    sh_aim(0, 0);                              // etAim(0,1): fixed direction, 1 way
    sh_count(0, 1, 1);                         // etCount(0,1,1)
    sh_speed(0, speed, 0fx);                   // etSpeed(0,[-1],1.0); M=1 uses first speed
    sh_dist(0, 0fx - 4fx * speed);             // ANIM a=1 birth retreat; speed stays constant
    for i in 0..volleys {
        var j: int = rand(65536) - 32768;      // %RANDRAD = [-pi, pi)
        sh_angle(0, j as angle, 0deg);         // etAngle(0,%RANDRAD,0)
        sh_fire(0);                            // etOn(0)
        wait(interval);
    }
}

// Cir01 (st04:65-81) / Cir00 (st04:6-22): 28/16 squares as inner-circle radii 14/8,
// moveVel(base + RANDF2*0.17453292 rad, 1.0), attack coroutine at spawn, wait(60),
// then the source's infinite wait.
async sub cir_body(kind: int) {
    set_hurtbox(14fx);                         // setHurtbox(28,28)
    set_hitbox(8fx);                           // setHitbox(16,16)
    var j: int = ((rand(65536) - 32768) * 1820) / 32768;  // RANDF2 * 10deg
    var dir: angle = 22.5deg;                  // Cir01 moveVel 0.3926991
    if kind == 1 { dir = 157.5deg; }           // Cir00 moveVel 2.7488935
    move_vel(0, dir + (j as angle), 1fx, EASE_LINEAR);
    spawn cir_attack(kind);                    // @Cir_at() async
    wait(60);
    loop { wait(1000); }
}

// enmCreate("Cir", x, 32 + RANDF2*64, 320, 1000, 2). The drop table is omitted by the
// approved drop omission; the height draw stays at the source creation site.
sub spawn_cir(kind: int, x: fx) {
    var u: fx = ((rand(65536) - 32768) as fx) / 32768;   // %RANDF2 = [-1, 1)
    _ = spawn_enemy(x, 32fx + u * 64fx, 320, 0, 1000, 0, cir_body(kind));
}

// Phantom01b_at (st04:1534-1571): aimed single ball (type 4 color 2), speed 1.2 then
// VELTIME 80 frames to 2.0/3.3/5.0/5.0; bursts of 1/3/3/3 preceded by wait(3),
// 1/1/2/2 outer rounds with wait(140) after each burst.
async sub phantom_attack() {
    var rank: int = global(GVAR_RANK);
    var target: fx = 2.0fx;
    var inner: int = 1;
    var outer: int = 1;
    if rank == RANK_NORMAL { target = 3.3fx; inner = 3; }
    if rank >= RANK_HARD { target = 5.0fx; inner = 3; outer = 2; }

    sh_reset(0);                               // etNew(0)
    sh_sprite(0, TH17_BALL, 2);                // etSprite(0,4,2)
    sh_ring(0, 0);
    sh_aim(0, 1);                              // etAngle(%ANGLE_PLAYER,10deg), 1 way: aimed
    sh_count(0, 1, 1);
    sh_angle(0, 0deg, 0deg);
    sh_speed(0, 1.2fx, 0fx);                   // etSpeed(0,1.2,1.0)
    sh_dist(0, 0fx - 4.8fx);                   // ANIM a=1: 4*1.2
    sh_xform(0, SPEED_UP(target));
    wait(10);                                  // source wait(10) before burst loops
    for a in 0..outer {
        for b in 0..inner {
            wait(3);
            sh_fire(0);
        }
        wait(140);
    }
}

// Phantom01b (st04:1512-1532): 28/16 boxes as radii 14/8; initial moveVel(ANGLE_PLAYER,0),
// attack at t=60, at t=240 re-aim and moveVelTime(120, mode 0, ANGLE_PLAYER, 2.0),
// then the source's infinite wait.
async sub phantom_body() {
    set_hurtbox(14fx);                         // setHurtbox(28,28)
    set_hitbox(8fx);                           // setHitbox(16,16)
    move_vel(0, aim_player(), 0fx, EASE_LINEAR);   // moveVel(%ANGLE_PLAYER,0.0)
    wait(60);
    spawn phantom_attack();                    // @Phantom01b_at() async
    wait(180);
    move_vel(0, aim_player(), 0fx, EASE_LINEAR);   // moveVel(%ANGLE_PLAYER,0.0)
    move_vel(120, aim_player(), 2fx, EASE_LINEAR); // moveVelTime(120,0,%ANGLE_PLAYER,2.0)
    wait(180);
    loop { wait(1000); }
}

// enmCreate("Phantom01b", ±x + RANDF2*32, y + RANDF2*32, 280, 1000, 2). Both sides take an
// independent signed jitter; this is not a mirrored pair.
sub spawn_phantom(x: fx, y: fx) {
    var ux: fx = ((rand(65536) - 32768) as fx) / 32768;
    var uy: fx = ((rand(65536) - 32768) as fx) / 32768;
    _ = spawn_enemy(x + ux * 32fx, y + uy * 32fx, 280, 0, 1000, 0, phantom_body);
}

// MainSub03b (st04:1215-1235): two Phantom01b per round, same frame, waits 200/130/80/50/30.
async sub phantom_pairs() {
    spawn_phantom(0fx - 140fx, 96fx);
    spawn_phantom(140fx, 96fx);
    wait(200);
    spawn_phantom(0fx - 80fx, 112fx);
    spawn_phantom(80fx, 112fx);
    wait(130);
    spawn_phantom(0fx - 30fx, 128fx);
    spawn_phantom(30fx, 128fx);
    wait(80);
    spawn_phantom(0fx - 160fx, 144fx);
    spawn_phantom(160fx, 144fx);
    wait(50);
    spawn_phantom(0fx - 140fx, 96fx);
    spawn_phantom(140fx, 96fx);
    wait(30);
    spawn_phantom(0fx - 80fx, 112fx);
    spawn_phantom(80fx, 112fx);
}

// MainSub03 (st04:1176-1213): left Cir01 loop, async MainSub03b, right Cir00 loop.
async sub pattern() {
    wait(OPENING_BUFFER);
    var rank: int = global(GVAR_RANK);
    var count: int = 50;                       // diffI($A/$B,25,50,50,50)
    var interval: int = 10;                    // !E20 !N10 !H10 !LO10
    if rank == RANK_EASY { count = 25; interval = 20; }
    for i in 0..count {
        spawn_cir(0, 0fx - 224fx);
        wait(interval);
    }
    spawn phantom_pairs();                     // @MainSub03b() async (first run next frame)
    for k in 0..count {
        spawn_cir(1, 224fx);
        wait(interval);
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
