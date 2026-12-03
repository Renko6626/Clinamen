// TH17 v1.00b Stage 1 MainSub02 (st01.ecl.txt:1016-1065).
// Two GirlC01 (st01:447-471 body, 473-528 at) at t=0, then six Phantom01 pairs
// (st01:1255-1273 body, 1275-1324 at) at source t=400/440/480/580/620/660.
// Card frame = source t + 120 (opening buffer). No animal-spirit system (approved).
const TIME_LIMIT: int = 1860;       // 120 buffer + 1740 local practice budget
const OPENING_BUFFER: int = 120;

const TH17_RICE: int = 480;         // source etSprite type 8 (radius 2.4), color 6
const TH17_BALL: int = 416;         // source etSprite type 4 (radius 4),   color 4

// Phantom01_at EX: WAIT(120/120/100/40) then VELTIME 80 frames to target speed
// along the fixed bullet angle (s=-999999 keeps angle). ANIM retreat handled by sh_dist.
xformdef PHANTOM_BULLET(wt: int, target: fx) {
    wait(wt);
    step_speed(target, 80 + 65536 * EASE_LINEAR);
}

// st01:473-528 GirlC01_at. One emitter, aimed fan; per-rank count/angle/speed/rounds.
async sub girl_fire() {
    var rank: int = global(GVAR_RANK);
    var n: int = 4;                 // etCountD 4/4/4/6
    var delta: angle = 60deg;       // etAngleD 1.047/1.047/0.698/0.349 rad
    var speed: fx = 1fx;            // etSpeedD first 1.0/1.0/1.0/3.0
    var rounds: int = 8;            // diffI($B,1,8,8,60)
    var interval: int = 80;         // wait 80/80/80/20
    if rank == RANK_EASY { rounds = 1; }
    if rank == RANK_HARD { delta = 40deg; }
    if rank == RANK_LUNATIC { n = 6; delta = 20deg; speed = 3fx; rounds = 60; interval = 20; }

    wait(60);                       // st01:476 wait(60)
    sh_reset(0);
    sh_sprite(0, TH17_RICE, 6);     // etSprite(0,8,6)
    sh_aim(0, 1);                   // etAim(0,0) aimed fan
    sh_ring(0, 0);
    sh_count(0, n, 1);
    sh_angle(0, 0deg, delta);       // etAngle(0,0.0, ...)
    sh_speed(0, speed, 0fx);        // etSpeed(0, speed, 1.0), one layer
    for i in 0..rounds {
        sh_fire(0);                 // etOn(0)
        wait(interval);
    }
}

// st01:447-471 GirlC01 body. Vertical in/out; 32/24 boxes as radii 16/12.
// moveVel(pi/2,2) then moveVelTime(80,mode1,pi/2,0); after 130 frames reverse up.
async sub girl_c01() {
    set_hurtbox(16fx);              // setHurtbox(32,32)
    set_hitbox(12fx);               // setHitbox(24,24)
    move_vel(0, 90deg, 2fx, EASE_LINEAR);      // moveVel(1.5707964, 2.0)
    move_vel(80, 90deg, 0fx, EASE_QUAD_IN);    // moveVelTime(80,1,1.5707964,0.0)
    spawn girl_fire();              // @GirlC01_at() async
    wait(130);
    move_vel(0, -90deg, 0fx, EASE_LINEAR);     // moveVel(-1.5707964, 0.0)
    move_vel(80, -90deg, 0.2fx, EASE_QUAD_IN); // moveVelTime(80,1,-1.5707964,0.2)
    loop { wait(1000); }
}

// st01:1275-1324 Phantom01_at. Aimed single bullet: direction = player aim +
// FINAL_ANGLE (enemy movement angle). Speed 0.2 then VELTIME; volley count/interval ranked.
async sub phantom_fire() {
    var rank: int = global(GVAR_RANK);
    var wt: int = 120;              // WAIT 120/120/100/40
    var target: fx = 1fx;           // VELTIME target 1.0/1.0/2.0/3.5
    var volleys: int = 100;         // diffI($A,1,100,100,400)
    var interval: int = 90;         // wait 90/90/40/10
    if rank == RANK_EASY { volleys = 1; }
    if rank == RANK_HARD { wt = 100; target = 2fx; interval = 40; }
    if rank == RANK_LUNATIC { wt = 40; target = 3.5fx; volleys = 400; interval = 10; }

    sh_reset(0);
    sh_sprite(0, TH17_BALL, 4);     // etSprite(0,4,4)
    sh_aim(0, 1);                   // etAim(0,0) aimed
    sh_ring(0, 0);
    sh_count(0, 1, 1);
    sh_speed(0, 0.2fx, 0fx);        // etSpeed(0,0.2,1.0), one layer
    sh_dist(0, -0.8fx);             // ANIM a=1: position -= 4*0.2 along angle
    sh_xform(0, PHANTOM_BULLET(wt, target));
    var a: int = volleys;
    while a > 0 {
        wait(interval);
        sh_angle(0, self_int(0) as angle, 10deg); // etAngle(0,FINAL_ANGLE,0.1745)
        sh_fire(0);                 // etOn(0)
        a = a - 1;
    }
}

// st01:1255-1273 Phantom01 body. moveVel(F0,0) + moveVelTime(200,mode3,F0,1.0) on ABS;
// moveEllipseRel(RANDRAD,2deg,10,0,beta=ABS_ANGLE=F0,0): s=0 so REL is a 10*sin swing
// perpendicular to F0, centre captured at setter (REL origin). beta passed as F0.
async sub phantom(beta: angle) {
    set_hurtbox(14fx);              // setHurtbox(28,28)
    set_hitbox(8fx);                // setHitbox(16,16)
    var ax: fx = $self_x;           // ABS layer origin
    var ay: fx = $self_y;
    var theta: angle = rand(65536) as angle;   // %RANDRAD
    var rel: fx = 10fx * sin(theta - beta);
    var offx: fx = 0fx - rel * sin(beta);
    var offy: fx = rel * cos(beta);
    move_to(0, ax + offx, ay + offy, EASE_LINEAR); // setter composes immediately
    set_self_int(0, beta as int);
    spawn phantom_fire();
    var t: int = 0;
    wait(1);
    loop {
        t = t + 1;
        var v: fx = 1fx;
        if t <= 200 {
            var u: fx = (t as fx) / 200fx;
            v = u * u * u * u;      // moveVelTime mode3 = quartic in, 0 -> 1
        }
        ax = ax + v * cos(beta);
        ay = ay + v * sin(beta);
        theta = theta + 2deg;       // omega 0.034906585 rad
        var r2: fx = 10fx * sin(theta - beta);
        var tx: fx = ax - r2 * sin(beta);
        var ty: fx = ay + r2 * cos(beta);
        var dx: fx = tx - $self_x;
        var dy: fx = ty - $self_y;
        move_vel_xy(0, dx, dy, EASE_LINEAR);
        set_self_int(0, atan2(dy, dx) as int); // FINAL_ANGLE for next volley
        wait(1);
    }
}

// st01:1019-1041 create schedule. Pair x/y and player-aim direction read at spawn.
sub spawn_pair(ax: fx, by: fx) {
    var hp: int = 400;
    var b_r: angle = atan2($player_y - by, $player_x - ax);
    var b_l: angle = atan2($player_y - by, $player_x + ax);
    _ = spawn_enemy(ax, by, hp, 0, 0, 0, phantom(b_r));
    _ = spawn_enemy(0fx - ax, by, hp, 0, 0, 0, phantom(b_l));
}

async sub wave() {
    wait(OPENING_BUFFER);
    // st01:1019-1020 two GirlC01, HP 1000
    _ = spawn_enemy(-60fx, -24fx, 1000, 0, 0, 0, girl_c01);
    _ = spawn_enemy(60fx, -24fx, 1000, 0, 0, 0, girl_c01);
    wait(400);                      // st01:1021
    spawn_pair(128fx, 96fx);        // st01:1022-1027
    wait(40);
    spawn_pair(96fx, 64fx);         // st01:1029-1034
    wait(40);
    spawn_pair(64fx, 32fx);         // st01:1036-1041
    wait(100);                      // st01:1042
    spawn_pair(128fx, 96fx);        // st01:1043-1048
    wait(40);
    spawn_pair(96fx, 64fx);         // st01:1050-1055
    wait(40);
    spawn_pair(64fx, 32fx);         // st01:1057-1062
    loop { wait(600); }
}

async sub control() {
    set_invuln(65535);
    set_enemy_flag(ENEMY_NO_BODY, 1);
    phase_begin(0, wave, TIME_LIMIT, 0);
    wait_spell();
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0fx, 0fx, 1000, 0, 0, 0, control);
    loop { wait(600); }
}
