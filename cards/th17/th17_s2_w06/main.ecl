// TH17 v1.00b st02.ecl::MainSub04 (1111-1137) and closures:
// Phantom01c 1448-1467, Phantom01c_at 1469-1507.
// MainSub04 is the reward formation after an early MBoss kill. Four rounds of
// 18 Phantom01c (9 at y=96 left->right, 9 at y=128 right->left), 14 frames
// apart, 1008 frames total. enmCreateF's Boss-slot gate (0x4211ce) is treated
// as "MBoss already left": this standalone card creates all 72.
const TIME_LIMIT: int = 2120;
const OPENING_BUFFER: int = 120;
const PHANTOM_HP: int = 300;
// etSprite(0,4,4): source type 4 Ball radius 4, color 4.
const TH17_BALL: int = 416;
const BULLET_COLOR: int = 4;

// etEx 1479/1480/1490: ANIM a=1 (birth retreat 4*0.2=0.8 kept as sh_dist),
// then independent EX WAIT 60 (speed stays 0.2), then VELTIME a=80
// r=[rank 2/2/3/5] s=-999999 (keep angle): scalar speed ramps linearly from
// the 0.2 first-shot speed to the rank target over 80 frames.
xformdef PHANTOM01C_RAMP(target_speed: fx) {
    wait(60);                     // etEx(0,0,0x80000000,60,...): independent EX WAIT
    step_speed(target_speed, 80 + 65536 * EASE_LINEAR);
}

// Phantom01c_at 1469-1507. etAim(0,1) fixed fan: per-shot alpha is
// %ANGLE_PLAYER at etAngle time, so aim at fire (index 0 only, N=1).
// diffI($A,1,1,2,3) groups; diffI($B,2,2,3,5) shots per group, 5 frames
// apart, 60-frame pause after each group. First shot at source t=65.
async sub phantom01c_at() {
    var rank: int = global(GVAR_RANK);
    var groups: int = 1;          // diffI($A, 1, 1, 2, 3)
    var per_group: int = 2;       // diffI($B, 2, 2, 3, 5)
    var ramp_target: fx = 2fx;    // VELTIME r: E2 N2 H3 L5
    if rank == RANK_HARD { groups = 2; per_group = 3; ramp_target = 3fx; }
    if rank == RANK_LUNATIC { groups = 3; per_group = 5; ramp_target = 5fx; }

    sh_reset(0);                  // etNew(0)
    sh_sprite(0, TH17_BALL, BULLET_COLOR);
    sh_aim(0, 1);                 // etAim(0,1): alpha resolved at fire
    sh_ring(0, 0);                // fan
    sh_count(0, 1, 1);            // etCount(0,1,1)
    sh_angle(0, 0deg, 10deg);     // etAngle step 0.17453292 rad
    sh_speed(0, 0.2fx, 0fx);      // etSpeed(0,0.2,1.0), M=1 uses first
    sh_xform(0, PHANTOM01C_RAMP(ramp_target));
    sh_dist(0, -0.8fx);           // ANIM a=1: position -= 4*0.2 along angle
    wait(60);
    for g in 0..groups {
        for b in 0..per_group {
            wait(5);
            sh_fire(0);           // etAngle(%ANGLE_PLAYER) + etOn
        }
        wait(60);
    }
}

// Phantom01c 1448-1467. moveEllipseRel is issued before moveVel, so its
// %ABS_ANGLE axis is the construction default 0: the REL layer is a vertical
// 10px sine (random phase, 2deg/frame) over the ABS layer (enemy-state/
// circular-motion recipe). ABS is still for 60 frames, then moveVelTime
// (200, quartic-in) ramps downward speed to 0.6.
async sub phantom01c() {
    set_hurtbox(14fx);            // setHurtbox(28,28): half side
    set_hitbox(8fx);              // setHitbox(16,16): half side
    var theta: angle = (rand(65536) - 32768) as angle;   // %RANDRAD
    var ax: fx = $self_x;         // ABS layer, angle pi/2 speed 0
    var ay: fx = $self_y;
    move_to(0, ax, ay + 10fx * sin(theta), EASE_LINEAR);
    spawn phantom01c_at();        // @Phantom01c_at() async
    var t: int = 0;
    loop {
        wait(1);
        t = t + 1;
        theta = theta + 2deg;     // omega 0.034906585 rad
        var j: int = t - 60;      // moveVelTime armed at source t=60
        if j < 0 { j = 0; }
        if j > 200 { j = 200; }
        var u: fx = (j as fx) / 200fx;
        var speed: fx = 0.6fx * u * u * u * u;   // mode 3 quartic-in
        ay = ay + speed;
        move_to(0, ax, ay + 10fx * sin(theta), EASE_LINEAR);
    }
}

// MainSub04 1111-1137: row A x=-160..160 at y=96, then row B x=160..-160
// at y=128; wait(14) after every create; A resets to -160 each round.
async sub pattern() {
    wait(OPENING_BUFFER);
    for round in 0..4 {
        var x: fx = -160fx;
        for top in 0..9 {
            _ = spawn_enemy(x, 96fx, PHANTOM_HP, 0, 1000, 0, phantom01c());
            x = x + 40fx;
            wait(14);
        }
        for bottom in 0..9 {
            x = x - 40fx;
            _ = spawn_enemy(x, 128fx, PHANTOM_HP, 0, 1000, 0, phantom01c());
            wait(14);
        }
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
