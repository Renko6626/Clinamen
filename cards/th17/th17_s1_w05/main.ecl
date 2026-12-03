// TH17 v1.00b st01 MainSub04 (st01.ecl.txt:1073-1099) + Phantom01 (1255-1273,
// 1275-1324) + GirlC02 (530-554, 556-575).  Animal spirits and item drops omitted
// per the approved TH17 scope; ANM/sound are presentation only.

const TIME_LIMIT: int = 1730;
const OPENING_BUFFER: int = 120;

// Source etSprite types: 4 -> BALL, 8 -> RICE; native color passed through.
const TH18_BALL: int = 416;
const TH18_RICE: int = 480;

const PHANTOM_HP: int = 400;
const GIRL_HP: int = 2000;

// Phantom01_at EX (source 1286-1305): ANIM(a=1, reverse handled at fire), WAIT(hold),
// VELTIME(a=80, target scalar speed, direction kept).  `hold` is only the bullet's own
// WAIT duration; the turret cadence is `interval` (source 1309-1318) and is separate.
xformdef PHANTOM_SHOT(hold: int, target_speed: fx) {
    wait(hold);
    step_speed(target_speed, 80);
}

// Phantom01 (source 1255-1273): anmSelect/anmSetSprite/playSound are presentation.
// moveVel(F0,0) + moveVelTime(200,mode3,F0,1) = ABS speed 0->1 as t^4 over 200 frames.
// moveEllipseRel(RANDRAD,2deg,r10,d0,ABS_ANGLE,s0) = fixed-axis sine sway, an independent
// REL offset added to ABS.  The bullet base angle is FINAL_ANGLE (source 1319): the
// direction of the combined ABS+REL per-tick displacement, NOT the birth F0.  Mode 0
// then adds the player angle sampled at fire.  Volleys are `interval` frames apart and
// the first also waits one interval (source 1322 do-while); `shots` caps the count.
async sub phantom(alpha: angle, hold: int, interval: int, target_speed: fx, shots: int) {
    set_hurtbox(14fx);   // source setHurtbox(28,28) square -> inscribed radius 14
    set_hitbox(8fx);     // source setHitbox(16,16) square -> inscribed radius 8
    var beta: angle = alpha;                          // %ABS_ANGLE snapshot at ellipse set
    var theta: angle = (rand(65536) - 32768) as angle; // %RANDRAD, one draw
    var omega: angle = 2deg;                          // 0.034906585 rad/frame
    var nx: fx = -sin(beta);
    var ny: fx = cos(beta);
    var abs_x: fx = $self_x;
    var abs_y: fx = $self_y;
    var rel: fx = 10fx * sin(theta - beta);
    move_vel_xy(0, rel * nx, rel * ny, EASE_LINEAR);  // set-time REL position write
    var prev_disp: angle = alpha;                     // last frame's applied displacement dir
    var k: int = 0;
    var fired: int = 0;
    var next_fire: int = interval;
    loop {
        wait(1);
        k = k + 1;
        var t: fx = 1fx;
        if k < 200 { t = (k as fx) / 200fx; }
        var sp: fx = t * t * t * t;                   // ABS speed(t) = (k/200)^4
        abs_x = abs_x + sp * cos(alpha);
        abs_y = abs_y + sp * sin(alpha);
        theta = theta + omega;
        var rel_new: fx = 10fx * sin(theta - beta);
        var drel: fx = rel_new - rel;
        rel = rel_new;
        var tx: fx = abs_x + rel * nx;
        var ty: fx = abs_y + rel * ny;
        move_vel_xy(0, tx - $self_x, ty - $self_y, EASE_LINEAR);
        // Combined displacement scheduled this frame; its direction is FINAL_ANGLE next ECL.
        var disp: angle = alpha + atan2(drel, sp);
        if fired < shots && k >= next_fire {
            var a: angle = aim_player() + prev_disp;   // mode 0: FINAL_ANGLE + player angle
            _ = fire(TH18_BALL, 4,
                     $self_x - 0.8fx * cos(a), $self_y - 0.8fx * sin(a),
                     0.2fx, a, PHANTOM_SHOT(hold, target_speed), none);
            fired = fired + 1;
            next_fire = next_fire + interval;
        }
        prev_disp = disp;
    }
}

// GirlC02_at (source 556-575): fixed 5-way fan (mode 1), 8 volleys 30 frames apart,
// birth reverse 4*1.0 kept as 4px spawn offset along each lane.  The monotone sweep
// below produces the same {0,-d,+d,-2d,+2d} angle set; no consumer depends on order.
async sub girl_fire() {
    wait(60);
    for i in 0..8 {
        var a: angle = -210deg;
        for j in 0..5 {
            _ = fire(TH18_RICE, 6,
                     $self_x - 4fx * cos(a), $self_y - 4fx * sin(a),
                     1fx, a, none, none);
            a = a + 60deg;
        }
        wait(30);
    }
}

// GirlC02 (source 530-554): dropExtra omitted; mirror is behaviour-neutral here because
// both motion legs are vertical and the fan is symmetric about the vertical axis.
async sub girl_main() {
    set_hurtbox(16fx);   // source setHurtbox(32,32) square -> inscribed radius 16
    set_hitbox(12fx);    // source setHitbox(24,24) square -> inscribed radius 12
    move_vel(0, 90deg, 2fx, EASE_LINEAR);          // moveVel(pi/2, 2.0)
    move_speed(80, 0fx, EASE_QUAD_IN);             // moveVelTime(80,1,pi/2,0)
    spawn girl_fire();
    wait(130);
    move_vel(0, -90deg, 0fx, EASE_LINEAR);         // moveVel(-pi/2, 0)
    move_speed(80, 0.2fx, EASE_QUAD_IN);           // moveVelTime(80,1,-pi/2,0.2)
    loop { wait(1); }
}

// enmCreate is relative to the (0,0) stage director, so world coords equal source coords.
// alpha is getAngle(aim point -> player) sampled at the creation frame (also the ABS move
// angle); the last pair aims from x=+-64 but spawns at x=+-144 (source 1089-1093).
sub spawn_phantom(x: fx, y: fx, aim_x: fx, aim_y: fx, hold: int, interval: int, spd: fx, shots: int) {
    var alpha: angle = atan2($player_y - aim_y, $player_x - aim_x);
    _ = spawn_enemy(x, y, PHANTOM_HP, 0, 1000, 0, phantom(alpha, hold, interval, spd, shots));
}

async sub pattern() {
    wait(OPENING_BUFFER);
    var rank: int = global(GVAR_RANK);
    var hold: int = 120;       // bullet WAIT: E/N 120, H 100, L 40 (source 1286-1295)
    var interval: int = 90;    // volley cadence: E/N 90, H 40, L 10 (source 1309-1318)
    var spd: fx = 1fx;         // VELTIME target speed: E/N 1.0, H 2.0, L 3.5
    var shots: int = 100;      // diffI($A,1,100,100,400)
    if rank == RANK_EASY { shots = 1; }
    if rank == RANK_HARD { hold = 100; interval = 40; spd = 2fx; }
    if rank == RANK_LUNATIC { hold = 40; interval = 10; spd = 3.5fx; shots = 400; }

    spawn_phantom(128fx, 96fx, 128fx, 96fx, hold, interval, spd, shots);
    spawn_phantom(-128fx, 96fx, -128fx, 96fx, hold, interval, spd, shots);
    wait(30);
    spawn_phantom(96fx, 64fx, 96fx, 64fx, hold, interval, spd, shots);
    spawn_phantom(-96fx, 64fx, -96fx, 64fx, hold, interval, spd, shots);
    wait(30);
    spawn_phantom(144fx, 48fx, 144fx, 48fx, hold, interval, spd, shots);
    spawn_phantom(-144fx, 48fx, -144fx, 48fx, hold, interval, spd, shots);
    wait(30);
    spawn_phantom(144fx, 48fx, 64fx, 48fx, hold, interval, spd, shots);
    spawn_phantom(-144fx, 48fx, -64fx, 48fx, hold, interval, spd, shots);
    wait(30);
    _ = spawn_enemy(-64fx, -24fx, GIRL_HP, 0, 1000, 0, girl_main);
    _ = spawn_enemy(0fx, -48fx, GIRL_HP, 0, 1000, 0, girl_main);
    _ = spawn_enemy(64fx, -24fx, GIRL_HP, 0, 1000, 0, girl_main);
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
