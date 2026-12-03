// TH17 v1.00b st01.ecl::MainSub01 wave (996-1014) and closures:
// Phantom01 1255-1273, Phantom01_at 1275-1324. No source timeout.
// Card t0 = main spawn; source MainSub01 first enmCreate = card frame 122
// (control task 1f + pattern start 1f + OPENING_BUFFER 120). See report.md.
const TIME_LIMIT: int = 1560;
const OPENING_BUFFER: int = 120;
const TH18_BALL: int = 416;   // etSprite(0,4,4): source type4 Ball radius4, color4

// etEx 1295 + 1305: WAIT([rank]) pauses the bullet EX cursor, then VELTIME 80f
// ramps scalar speed to [rank] with the current angle kept (s=-999999).
// ANIM a=1 (etEx 1285) retreats 4*initial speed; the rest of the birth
// animation is omitted by policy and carried by sh_dist below.
xformdef PHANTOM_BULLET(w: int, target: fx) {
    wait(w);
    step_speed(target, 80 + 65536 * EASE_LINEAR);
}

// Phantom01_at 1275-1324. etAim(0,0) = aimed fan: per-bullet angle
// A + alpha + F(N,i); N=1 so angle = aim + FINAL_ANGLE. One 0.2-speed ball
// per round, per-rank round count and gap from diffI/wait stack.
async sub phantom01_at() {
    var rank: int = global(GVAR_RANK);
    var rounds: int = 400;        // diffI($A, 1, 100, 100, 400)
    var gap: int = 10;            // wait([-1]): E90 N90 H40 L10
    var ex_wait: int = 40;        // etEx WAIT: E120 N120 H100 L40
    var ex_speed: fx = 3.5fx;     // etEx VELTIME target: E1 N1 H2 L3.5
    if rank == 0 { rounds = 1; gap = 90; ex_wait = 120; ex_speed = 1fx; }
    if rank == 1 { rounds = 100; gap = 90; ex_wait = 120; ex_speed = 1fx; }
    if rank == 2 { rounds = 100; gap = 40; ex_wait = 100; ex_speed = 2fx; }
    sh_reset(0);                  // etNew(0)
    sh_sprite(0, TH18_BALL, 4);   // etSprite(0,4,4)
    sh_aim(0, 1);                 // etAim(0,0)
    sh_ring(0, 0);
    sh_count(0, 1, 1);            // etCount(0,1,1)
    sh_speed(0, 0.2fx, 0fx);      // etSpeed(0,0.2,1.0), M=1 -> s0 only
    sh_xform(0, PHANTOM_BULLET(ex_wait, ex_speed));
    sh_dist(0, -0.8fx);           // ANIM a=1: birth retreat 4*0.2 along angle
    for i in 0..rounds {
        wait(gap);
        sh_angle(0, self_int(0) as angle, 10deg); // etAngle(0,FINAL_ANGLE,pi/18)
        sh_fire(0);               // etOn(0)
    }
}

// Phantom01 1255-1273. ABS velocity 0 -> 1.0 over 200f, mode3 quart-in
// (0x402fe0 table). REL ellipse s=0, r=10, omega=2deg/frame, phase %RANDRAD,
// axis = ABS_ANGLE snapshot (= F0). Final = ABS + REL, so the per-frame
// displacement direction is FINAL_ANGLE; it is published to slot 0 for the
// firing task (same owner, main task runs first).
async sub phantom01(dir: angle) {
    set_hurtbox(14fx);            // setHurtbox(28,28): half side
    set_hitbox(8fx);              // setHitbox(16,16): half side
    var theta: angle = (rand(65536) - 32768) as angle; // %RANDRAD
    var beta: angle = dir;        // %ABS_ANGLE at moveEllipseRel
    var cb: fx = cos(beta);
    var sb: fx = sin(beta);
    var ax: fx = $self_x;
    var ay: fx = $self_y;
    set_self_int(0, dir as int);
    // Non-time ellipse setter recomputes position at once from current theta/r.
    var s0: fx = sin(theta - beta);
    var px: fx = ax - 10fx * s0 * sb;
    var py: fx = ay + 10fx * s0 * cb;
    move_to(0, px, py, EASE_LINEAR);
    spawn phantom01_at();         // @Phantom01_at() async
    var k: int = 0;
    loop {
        wait(1);
        k = k + 1;
        theta = theta + 2deg;
        var kk: int = k;
        if kk > 200 { kk = 200; }
        var u: fx = (kk as fx) / 200fx;
        var speed: fx = u * u * u * u;
        ax = ax + speed * cb;
        ay = ay + speed * sb;
        var s: fx = sin(theta - beta);
        var nx: fx = ax - 10fx * s * sb;
        var ny: fx = ay + 10fx * s * cb;
        set_self_int(0, atan2(ny - py, nx - px) as int);
        move_to(0, nx, ny, EASE_LINEAR);
        px = nx;
        py = ny;
    }
}

// MainSub01 996-1014: pair at (128,96)/(-128,96), wait40, pair at (96,64),
// wait40, pair at (144,48), wait40. F0 is sampled from the player at each
// spawn. Two animal-spirit drop value 1 -> drop_table 0 (system omitted).
async sub pattern() {
    wait(OPENING_BUFFER);
    _ = spawn_enemy(128fx, 96fx, 400, 0, 1000, 0,
        phantom01(atan2($player_y - 96fx, $player_x - 128fx)));
    _ = spawn_enemy(-128fx, 96fx, 400, 0, 1000, 0,
        phantom01(atan2($player_y - 96fx, $player_x + 128fx)));
    wait(40);
    _ = spawn_enemy(96fx, 64fx, 400, 0, 1000, 0,
        phantom01(atan2($player_y - 64fx, $player_x - 96fx)));
    _ = spawn_enemy(-96fx, 64fx, 400, 0, 1000, 0,
        phantom01(atan2($player_y - 64fx, $player_x + 96fx)));
    wait(40);
    _ = spawn_enemy(144fx, 48fx, 400, 0, 1000, 0,
        phantom01(atan2($player_y - 48fx, $player_x - 144fx)));
    _ = spawn_enemy(-144fx, 48fx, 400, 0, 1000, 0,
        phantom01(atan2($player_y - 48fx, $player_x + 144fx)));
    wait(40);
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
