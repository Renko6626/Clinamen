// TH17 v1.00b Stage 1 wave 8: st01.ecl MainSub07 (S:1160-1186) and closures
// GirlC02 S:530-554 / GirlC02_at S:556-575; Phantom01 S:1255-1273 / Phantom01_at S:1275-1324.
// Card t0 = main spawn; source MainSub07 entry is card frame 122 (120 shell buffer + task starts).
const TIME_LIMIT: int = 1730;
const OPENING_BUFFER: int = 120;

const TH17_GIRL_BULLET: int = 480;   // source etSprite type 8 -> TH18_RICE vocabulary
const TH17_PHANTOM_BULLET: int = 416; // source etSprite type 4 -> TH18_BALL vocabulary

// Source Phantom01_at VELTIME: angle sentinel -999999 keeps the bullet angle; scalar speed
// ramps linearly from 0.2 to v over 80 ticks. WAIT before it is rank dependent (120/120/100/40).
xformdef PHANTOM_ACCEL(delay: int, target: fx) {
    wait(delay);
    step_speed(target, 80 + 65536 * EASE_LINEAR);
}

// GirlC02_at S:556-575: wait60, fixed-direction 5-way fan (mode 1), base -90deg, 60deg step,
// speed 1.0; etOn every 30 ticks, 8 volleys. ANIM a=1 keeps position -= 4*velocity.
async sub girl_c02_gun() {
    wait(60);
    sh_reset(0);
    sh_sprite(0, TH17_GIRL_BULLET, 6);   // etSprite(0,8,6)
    sh_ring(0, 0);
    sh_aim(0, 0);                        // etAim(0,1): fixed-direction fan
    sh_count(0, 5, 1);                   // etCount(0,5,1)
    sh_angle(0, -90deg, 60deg);          // etAngle(0,-1.5707964,1.0471976)
    sh_speed(0, 1fx, 0fx);               // etSpeed(0,1.0,1.0), M=1 -> first endpoint
    sh_dist(0, -4fx);                    // EX type2 ANIM a=1: 4*initial speed retreat
    for i in 0..8 {
        sh_fire(0);
        wait(30);
    }
}

// GirlC02 S:530-554. moveVel(pi/2,2) then mode1 (t^2 in) ramp to 0 over 80 ticks;
// after 130 ticks turn up and ramp 0 -> 0.2. Main task idles forever (source loops on wait1000).
// moveSetMirror for x<=0 only selects the ANM side; target has no enemy sprite mirror write.
async sub girl_c02() {
    set_hurtbox(16fx);                   // setHurtbox(32,32): square half-side
    set_hitbox(12fx);                    // setHitbox(24,24)
    move_vel(0, 90deg, 2fx, EASE_LINEAR);
    move_vel(80, 90deg, 0fx, EASE_QUAD_IN);
    spawn girl_c02_gun();
    wait(130);
    move_vel(0, -90deg, 0fx, EASE_LINEAR);
    move_vel(80, -90deg, 0.2fx, EASE_QUAD_IN);
    loop { wait(1000); }
}

// Phantom01_at S:1275-1324: aimed single bullet (mode 0, N=1); base angle is the owner's
// current final movement angle plus 0 offset, step 10deg unused at N=1. Ranks:
// shots 1/100/100/400, gap 90/90/40/10, WAIT 120/120/100/40, target speed 1/1/2/3.5.
async sub phantom_gun() {
    var rank: int = global(GVAR_RANK);
    var shots: int = 100;
    var gap: int = 90;
    var delay: int = 120;
    var target: fx = 1fx;
    if rank == 0 { shots = 1; }
    if rank == 2 { gap = 40; delay = 100; target = 2fx; }
    if rank == 3 { shots = 400; gap = 10; delay = 40; target = 3.5fx; }
    sh_reset(0);
    sh_sprite(0, TH17_PHANTOM_BULLET, 4); // etSprite(0,4,4)
    sh_ring(0, 0);
    sh_aim(0, 1);                         // etAim(0,0): aimed fan
    sh_count(0, 1, 1);                    // etCount(0,1,1)
    sh_speed(0, 0.2fx, 0fx);              // etSpeed(0,0.2,1.0), M=1 -> 0.2
    sh_dist(0, -0.8fx);                   // EX type2 ANIM a=1: 4*0.2 retreat
    sh_xform(0, PHANTOM_ACCEL(delay, target));
    for i in 0..shots {
        wait(gap);                        // source wait is before etAngle/etOn
        sh_angle(0, self_int(0) as angle, 10deg); // etAngle(0,%FINAL_ANGLE,0.17453292)
        sh_fire(0);
    }
}

// Phantom01 S:1255-1273 plus moveEllipseRel (S:1264). ABS moveVelTime(200,3,F0,1.0) is a
// quartic-in ramp 0->1; REL ellipse theta0=RANDRAD, omega=2deg/tick, r=10, d=0, beta=ABS angle
// at set time, s=0. With s=0 the REL offset is r*sin(theta-beta)*(-sin beta, cos beta)
// (circular-motion.md). Target has no two-layer mover: compose both layers each tick and
// hand the delta to move_vel_xy(0,...). Slot0 publishes the previous tick's final movement
// angle, matching the source's ECL-phase read of FINAL_ANGLE.
async sub phantom01(bx: fx, by: fx, dir: angle, theta0: angle) {
    set_hurtbox(14fx);                   // setHurtbox(28,28)
    set_hitbox(8fx);                     // setHitbox(16,16)
    spawn phantom_gun();
    var phase: angle = theta0;
    var dist: fx = 0fx;
    var heading: angle = dir;
    var t: int = 0;
    loop {
        set_self_int(0, heading as int);
        t = t + 1;
        var tt: int = t;
        if tt > 200 { tt = 200; }
        var u: fx = (tt as fx) / 200fx;
        var spd: fx = u * u * u * u;     // mode3 quartic-in, endpoint 1.0
        dist = dist + spd;
        phase = phase + 2deg;            // 0.034906585 rad/tick
        var s: fx = sin(phase - dir);
        var nx: fx = bx + dist * cos(dir) - 10fx * s * sin(dir);
        var ny: fx = by + dist * sin(dir) + 10fx * s * cos(dir);
        var dx: fx = nx - $self_x;
        var dy: fx = ny - $self_y;
        move_vel_xy(0, dx, dy, EASE_LINEAR);
        heading = atan2(dy, dx);
        wait(1);
    }
}

// MainSub07 S:1160-1186. enmCreate is parent-relative; the stage director sits at (0,0).
// The fourth pair aims from (+-64,48) but is created at (+-144,48) (source overlap kept).
// RANDRAD is sampled per phantom at spawn; F0 (getAngle) is inherited by the child.
sub spawn_phantom(sx: fx, sy: fx, ax: fx, ay: fx) {
    var dir: angle = atan2($player_y - ay, $player_x - ax);
    var theta: angle = (rand(65536) - 32768) as angle; // RANDRAD = [-pi, pi)
    var s0: fx = sin(theta - dir);
    _ = spawn_enemy(sx - 10fx * s0 * sin(dir), sy + 10fx * s0 * cos(dir),
                    400, 0, 0, 0, phantom01(sx, sy, dir, theta));
}

async sub wave() {
    wait(OPENING_BUFFER);
    _ = spawn_enemy(-64fx, -24fx, 2000, 0, 0, 0, girl_c02); // enmCreate GirlC02 x3
    _ = spawn_enemy(0fx, -48fx, 2000, 0, 0, 0, girl_c02);
    _ = spawn_enemy(64fx, -24fx, 2000, 0, 0, 0, girl_c02);
    spawn_phantom(128fx, 96fx, 128fx, 96fx);
    spawn_phantom(-128fx, 96fx, -128fx, 96fx);
    wait(30);
    spawn_phantom(96fx, 64fx, 96fx, 64fx);
    spawn_phantom(-96fx, 64fx, -96fx, 64fx);
    wait(30);
    spawn_phantom(144fx, 48fx, 144fx, 48fx);
    spawn_phantom(-144fx, 48fx, -144fx, 48fx);
    wait(30);
    spawn_phantom(144fx, 48fx, 64fx, 48fx);
    spawn_phantom(-144fx, 48fx, -64fx, 48fx);
    wait(30);
    loop { wait(600); }
}

async sub director() {
    set_invuln(65535);
    set_enemy_flag(ENEMY_NO_BODY, 1);
    phase_begin(0, wave, TIME_LIMIT, 0);
    wait_spell();
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0fx, 0fx, 1000, 0, 0, 0, director);
    loop { wait(600); }
}
