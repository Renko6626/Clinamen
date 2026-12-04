// TH17 v1.00b Stage 2 st02.ecl MainSub07 (1232-1247) + MainSub07b (1249-1261),
// GirlD02 (677-700) / GirlD02_at (702-748),
// Phantom01c (1448-1467) / Phantom01c_at (1469-1507).
// Card t0 = main spawn. Source MainSub07 entry = card frame 120 (opening buffer added once).
// Source has no native timeout: MainSub07 schedules 700 frames, MainLatter then waits 300
// before the next wave and does not clear the field. 1550 is a local practice budget that
// covers the girl's retreat, the phantom pair and the repeated sub-shots; TIME_LIMIT adds
// the 120-frame buffer once.
const TIME_LIMIT: int = 1670;
const OPENING_BUFFER: int = 120;

const TH17_PELLET: int = 352;    // source SHOOT_DATA type 0 / color 13
const TH17_BIG_BALL: int = 640;  // source etSprite(0,18,6)
const TH17_BALL: int = 416;      // source etSprite(0,4,4)

// Mother bullet (GirlD02_at emitter slot 0). EX records: 0 ANIM a=1 (position -= 4*1.5px,
// folded into sh_dist at fire), 1 WAIT 10, 2 SHOOT mode5 N=2 M=1 (r=-999999 current bullet
// angle, half-lane offset pi/2 -> perpendicular pair), 3 SHOOT_DATA type0/color13 no-delete,
// 4 WAIT 60(E)/30(NHL), 5 GOTO index 2 non-positive count = unconditional repeat. Records 6-7
// stay empty; record 8 = ANIM a=1 is what the children copy (handled at their birth).
// The bullet task starts one frame after birth (engine rule), so the first pair lands at
// birth+11 rather than the source's birth+10.
async sub mother() {
    var after: int = 30;
    if global(GVAR_RANK) == 0 { after = 60; }
    wait(10);
    loop {
        var a: angle = $self_angle;
        var a1: angle = a + 90deg;   // mode5 i=0: alpha + pi/2
        var a2: angle = a - 90deg;   // mode5 i=1: alpha + 3pi/2
        _ = fire(TH17_PELLET, 13, $self_x - 4fx * cos(a1), $self_y - 4fx * sin(a1),
                 1fx, a1, none, none);
        _ = fire(TH17_PELLET, 13, $self_x - 4fx * cos(a2), $self_y - 4fx * sin(a2),
                 1fx, a2, none, none);
        wait(after);
    }
}

// GirlD02_at (702-748). Emitter configured once: etAim(0,3) fixed ring, etSprite(0,18,6),
// etCount E/N/H/L = 2/4/6/8 x 1, etAngle alpha 3deg (per-layer, unused at M=1),
// etSpeed 1.5. Body: %A starts 1.963495 rad (112.5deg), +0.785398 rad per round, etOn every
// 120 frames, $B=10 rounds, first at +60. Natural exit truncates the tail rounds.
async sub girl_gun() {
    var rank: int = global(GVAR_RANK);
    var n: int = 2;
    if rank == 1 { n = 4; }
    if rank == 2 { n = 6; }
    if rank == 3 { n = 8; }
    sh_reset(0);
    sh_sprite(0, TH17_BIG_BALL, 6);
    sh_ring(0, 1);
    sh_aim(0, 0);
    sh_count(0, n, 1);
    sh_speed(0, 1.5fx, 0fx);
    sh_dist(0, -6fx);              // ANIM a=1: position -= 4 * 1.5
    sh_task(0, mother);
    wait(60);
    var a: angle = 112.5deg;
    for i in 0..10 {
        sh_angle(0, a, 3deg);
        sh_fire(0);
        a = a + 45deg;
        wait(120);
    }
}

// GirlD02 (677-700). No source setInvuln -> damageable right after spawn.
// Source tail: goto wait(1000) forever, delete() unreachable, so only the offscreen
// cleanup removes her; the signed -2.3 target speed must not be clamped to 0.
async sub girl_main() {
    set_hurtbox(16fx);                          // setHurtbox(32,32): square half-side
    set_hitbox(12fx);                           // setHitbox(24,24)
    move_vel(0, 90deg, 3fx, EASE_LINEAR);       // moveVel(pi/2, 3)
    move_vel(60, 90deg, 0fx, EASE_QUAD_IN);     // moveVelTime(60, 1, pi/2, 0)
    spawn girl_gun();                           // @GirlD02_at() async
    wait(250);
    move_speed(120, 0.15fx, EASE_QUAD_IN);      // moveSpeedTime(120, 1, 0.15)
    wait(600);
    move_speed(120, -2.3fx, EASE_QUAD_IN);      // moveSpeedTime(120, 1, -2.3)
    wait(60);
    loop { wait(1000); }
}

// Phantom01c_at (1469-1507). etAim(0,1) single fixed lane re-aimed with ANGLE_PLAYER each
// etOn -> sh_aim resolves at sh_fire. Bullet EX: ANIM a=1 (0.8px retro), WAIT 60, then
// VELTIME a=80 with direction sentinel -999999 (keep angle), scalar target 2/2/3/5.
xformdef PHANTOM_ACCEL(target: fx) {
    wait(60);
    step_speed(target, 80 + 65536 * EASE_LINEAR);
}

// Phantom01c_at body: A rounds x B shots, WAIT 5 before each shot, WAIT 60 after each round.
// diffI($A,1,1,2,3), diffI($B,2,2,3,5); first etOn at +60+5.
async sub phantom_gun() {
    var rank: int = global(GVAR_RANK);
    var rounds: int = 1;          // diffI($A, 1,1,2,3)
    var shots: int = 2;           // diffI($B, 2,2,3,5)
    var target: fx = 2fx;         // !E 2.0 / !N 2.0 / !H 3.0 / !LO 5.0
    if rank == 2 { rounds = 2; shots = 3; target = 3fx; }
    if rank == 3 { rounds = 3; shots = 5; target = 5fx; }
    sh_reset(0);
    sh_sprite(0, TH17_BALL, 4);   // etSprite(0,4,4)
    sh_ring(0, 0);
    sh_aim(0, 1);
    sh_count(0, 1, 1);
    sh_speed(0, 0.2fx, 0fx);      // etSpeed(0,0.2,1.0), M=1 -> 0.2
    sh_dist(0, -0.8fx);           // ANIM a=1: 4 * 0.2
    sh_xform(0, PHANTOM_ACCEL(target));
    wait(60);
    for r in 0..rounds {
        for i in 0..shots {
            wait(5);
            sh_angle(0, 0deg, 10deg);  // etAngle(0, ANGLE_PLAYER, 10deg)
            sh_fire(0);
        }
        wait(60);
    }
}

// Phantom01c (1448-1467). moveEllipseRel(RANDRAD, 2deg/tick, r=10, d=0, beta=ABS_ANGLE, s=0)
// runs before moveVel, so beta is the construction default 0: REL = (0, 10*sin(theta)) and
// the axis no longer follows the later ABS turn. ABS moveVel(pi/2,0) then
// moveVelTime(200,3,pi/2,0.6) = quartic-in 0 -> 0.6. The target has no two-layer mover:
// compose ABS drift + REL offset per tick and hand the delta to move_vel_xy.
async sub phantom01c(bx: fx, by: fx, theta0: angle) {
    set_hurtbox(14fx);            // setHurtbox(28,28)
    set_hitbox(8fx);              // setHitbox(16,16)
    spawn phantom_gun();
    var phase: angle = theta0;
    var dist: fx = 0fx;
    var t: int = 0;
    loop {
        t = t + 1;
        var spd: fx = 0fx;
        if t > 60 {
            var tt: int = t - 60;
            if tt > 200 { tt = 200; }
            var u: fx = (tt as fx) / 200fx;
            spd = 0.6fx * u * u * u * u;      // moveVelTime mode3 quartic-in
        }
        dist = dist + spd;
        phase = phase + 2deg;                 // 0.034906585 rad/tick
        var ny: fx = by + dist + 10fx * sin(phase);
        move_vel_xy(0, bx - $self_x, ny - $self_y, EASE_LINEAR);
        wait(1);
    }
}

// enmCreate is parent-relative and the stage director sits at (0,0). RANDRAD is sampled per
// phantom; the setter's immediate recompute puts the first visible y at sy + 10*sin(theta0).
sub spawn_phantom(sx: fx, sy: fx) {
    var theta: angle = (rand(65536) - 32768) as angle; // RANDRAD = [-pi, pi)
    _ = spawn_enemy(sx, sy + 10fx * sin(theta), 500, 0, 1000, 0,
                    phantom01c(sx, sy, theta));
}

// MainSub07 (1232-1247) is the stage script that creates the girl and schedules the phantoms;
// it is independent of the girl's life. MainSub07b (1249-1261) starts together at source
// t=500 with a different coordinate order (not a simple mirror); each side adds one phantom
// per 50 frames. Left(b) branch creates before the main branch on the shared frames.
async sub wave() {
    wait(500);
    spawn_phantom(-80fx, 48fx);    // MainSub07b #1
    spawn_phantom(128fx, 96fx);    // MainSub07 #1
    wait(50);
    spawn_phantom(-144fx, 80fx);
    spawn_phantom(160fx, 128fx);
    wait(50);
    spawn_phantom(-96fx, 144fx);
    spawn_phantom(96fx, 144fx);
    wait(50);
    spawn_phantom(-160fx, 128fx);
    spawn_phantom(144fx, 80fx);
    wait(50);
    spawn_phantom(-128fx, 96fx);
    spawn_phantom(80fx, 48fx);
}

async sub pattern() {
    wait(OPENING_BUFFER);
    _ = spawn_enemy(0fx, -24fx, 9000, 0, 1000, 0, girl_main); // GirlD02 HP9000
    spawn wave();
}

async sub controller() {
    set_invuln(65535);
    set_enemy_flag(ENEMY_NO_BODY, 1);
    phase_begin(0, pattern, TIME_LIMIT, 0);
    wait_spell();
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0fx, 0fx, 1000, 0, 0, 0, controller);
    loop { wait(600); }
}
