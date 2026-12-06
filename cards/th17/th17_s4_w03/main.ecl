// TH17 v1.00b Stage 4 MainSub02 (st04.ecl.txt:1135-1151) + MainSub02b (1153-1174)
// and the created enemies: GirlD01 (707-729), GirlD01_at (731-791), GirlD01_at2 (793-833),
// Phantom01b (1512-1532), Phantom01b_at (1534-1571).
// Card frame = source t + 120 opening buffer. Animal-spirit system and its natural timing
// consequences omitted (approved). Real enemies keep source boxes and get no extra invuln.
const TIME_LIMIT: int = 3020;
const OPENING_BUFFER: int = 120;

const TH17_GLOW_BALL: int = 880;   // etSprite(0,33,1): source type 33, radius 12, color 1
const TH17_RING_BALL: int = 448;   // etSprite(1,6,4): source type 6, radius 4, color 4
const TH17_BALL: int = 416;        // etSprite(0,4,2): source type 4, radius 4, color 2

// GirlD01_at EX: ANIM(a=1) birth retreat is folded into sh_dist (16 - 4*0.6);
// separate WAIT 120, then VELTIME 60 frames along the fired angle to the rank target.
xformdef GIRL_A_BULLET(target: fx) {
    wait(120);
    step_speed(target, 60 + 65536 * EASE_LINEAR);
}

// Phantom01b_at EX: VELTIME 80 starts at spawn (ANIM retreat 4*1.2 carried by sh_dist).
xformdef PHANTOM_B_BULLET(target: fx) {
    step_speed(target, 80 + 65536 * EASE_LINEAR);
}

// st04:731-791 GirlD01_at. Aimed fan of type 33/color 1; one emitter volley per etOn.
// Count 1/3/5/7, fan step 40/40/20/20deg, VELTIME target 4/4/5/6, gap 90/30/30/30.
async sub girl_fire_a() {
    var rank: int = global(GVAR_RANK);
    var n: int = 1;                 // etCount(0,[-1],1): E1 N3 H5 L7
    var delta: angle = 40deg;       // etAngle step: E/N 0.698132, H/L 0.349066
    var target: fx = 4fx;           // VELTIME target: E4 N4 H5 L6
    var gap: int = 90;              // wait after etOn: E90, N/H/L 30
    if rank == RANK_NORMAL { n = 3; gap = 30; }
    if rank == RANK_HARD { n = 5; delta = 20deg; target = 5fx; gap = 30; }
    if rank >= RANK_LUNATIC { n = 7; delta = 20deg; target = 6fx; gap = 30; }

    wait(60);
    sh_reset(0);
    sh_sprite(0, TH17_GLOW_BALL, 1);
    sh_aim(0, 1);                   // etAim(0,0): aimed fan
    sh_ring(0, 0);
    sh_count(0, n, 1);
    sh_angle(0, 0deg, delta);
    sh_speed(0, 0.6fx, 1.6fx);      // M=1 uses the first speed only
    sh_dist(0, 13.6fx);             // etDist 16 - ANIM 4*0.6
    sh_xform(0, GIRL_A_BULLET(target));

    for i in 0..10 {                // $B=10 volleys
        sh_fire(0);
        wait(gap);
    }
}

// st04:793-833 GirlD01_at2. Fixed ring of type 6/color 4.
// Count 12/32/32/32, rounds 4/4/8/12, gap 100/100/50/30.
async sub girl_fire_b() {
    var rank: int = global(GVAR_RANK);
    var n: int = 12;                // etCount(1,[-1],1): E12, N/H/L 32
    var rounds: int = 4;            // diffI($B,4,4,8,12)
    var gap: int = 100;             // wait([-1]): E100 N100 H50 L30
    if rank == RANK_NORMAL { n = 32; }
    if rank == RANK_HARD { n = 32; rounds = 8; gap = 50; }
    if rank >= RANK_LUNATIC { n = 32; rounds = 12; gap = 30; }

    wait(60);
    sh_reset(0);
    sh_sprite(0, TH17_RING_BALL, 4);
    sh_aim(0, 0);                   // etAim(1,3): fixed ring
    sh_ring(0, 1);
    sh_count(0, n, 1);
    sh_angle(0, 0deg, 20deg);       // etAngle(1,0.0,0.349066); single layer
    sh_speed(0, 2.4fx, 1.6fx);      // M=1 uses the first speed only
    sh_dist(0, 38.4fx);             // etDist 48 - ANIM 4*2.4

    for i in 0..rounds {
        sh_fire(0);
        wait(gap);
    }
}

// st04:1534-1571 Phantom01b_at. etAim(0,1) fixed fan, base re-read as ANGLE_PLAYER every
// volley. One bullet: speed 1.2 then VELTIME 80 to 2/3.3/5/5.
// $A rounds 1/1/2/2, $B volleys 1/3/3/3, 3 frames between volleys, 140 after each round.
async sub phantom_fire() {
    var rank: int = global(GVAR_RANK);
    var target: fx = 2fx;           // VELTIME target: E2 N3.3 H5 L5
    var rounds: int = 1;            // $A: E/N 1, H/L 2
    var volleys: int = 1;           // $B: E/N 1, H/L 3
    if rank == RANK_NORMAL { target = 3.3fx; volleys = 3; }
    if rank == RANK_HARD { target = 5fx; rounds = 2; volleys = 3; }
    if rank >= RANK_LUNATIC { target = 5fx; rounds = 2; volleys = 3; }

    sh_reset(0);
    sh_sprite(0, TH17_BALL, 2);
    sh_aim(0, 0);                   // etAim(0,1): fixed fan
    sh_ring(0, 0);
    sh_count(0, 1, 1);
    sh_angle(0, 0deg, 3deg);
    sh_speed(0, 1.2fx, 1.0fx);      // M=1 uses the first speed only
    sh_dist(0, -4.8fx);             // ANIM a=1: 4*1.2 retreat
    sh_xform(0, PHANTOM_B_BULLET(target));

    wait(10);
    for a in 0..rounds {
        for i in 0..volleys {
            wait(3);
            sh_angle(0, aim_player(), 10deg);   // etAngle(0,ANGLE_PLAYER,0.174533)
            sh_fire(0);
        }
        wait(140);
    }
}

// st04:1512-1532 Phantom01b. 28x28/16x16 boxes as radii 14/8. Faces the player, speed 0;
// fires from t+60; at t+240 re-aims and eases to speed 2 toward the player over 120 frames.
async sub phantom01b() {
    set_hurtbox(14fx);              // setHurtbox(28,28)
    set_hitbox(8fx);                // setHitbox(16,16)
    move_vel(0, aim_player(), 0fx, EASE_LINEAR);          // moveVel(ANGLE_PLAYER, 0)
    wait(60);
    spawn phantom_fire();           // @Phantom01b_at() async
    wait(180);
    move_vel(0, aim_player(), 0fx, EASE_LINEAR);          // moveVel(ANGLE_PLAYER, 0)
    move_vel(120, aim_player(), 2fx, EASE_LINEAR);        // moveVelTime(120,0,ANGLE_PLAYER,2.0)
    wait(180);
    loop { wait(1000); }
}

// st04:707-729 GirlD01. 32x32/24x24 boxes as radii 16/12. Down at speed 3, eased to 0
// over 60 frames; two async attack tasks at t=0; at t=400 ease to speed 2 over 120 frames.
async sub girl_d01() {
    set_hurtbox(16fx);              // setHurtbox(32,32)
    set_hitbox(12fx);               // setHitbox(24,24)
    move_vel(0, 90deg, 3fx, EASE_LINEAR);       // moveVel(pi/2, 3.0)
    move_vel(60, 90deg, 0fx, EASE_QUAD_IN);     // moveVelTime(60,1,pi/2,0.0)
    spawn girl_fire_a();            // @GirlD01_at() async
    spawn girl_fire_b();            // @GirlD01_at2() async
    wait(400);
    move_speed(120, 2fx, EASE_QUAD_IN);         // moveSpeedTime(120,1,2.0)
    wait(60);
    loop { wait(1000); }
}

sub spawn_girl(x: fx, y: fx, hp: int) {
    _ = spawn_enemy(x, y, hp, 0, 1000, 0, girl_d01);
}

sub spawn_phantom(x: fx, y: fx) {
    _ = spawn_enemy(x, y, 280, 0, 1000, 0, phantom01b);
}

// st04:1153-1174 MainSub02b: $A=3 rounds x 4 pairs, 50 frames apart, 8 Phantom01b each.
// Positions carry independent %RANDF2 draws on x and y, drawn in source argument order.
async sub formation_b() {
    for r in 0..3 {
        var ux: fx = ((rand(65536) - 32768) as fx) / 32768;
        var uy: fx = ((rand(65536) - 32768) as fx) / 32768;
        spawn_phantom(-140fx + ux * 32fx, 96fx + uy * 32fx);
        ux = ((rand(65536) - 32768) as fx) / 32768;
        uy = ((rand(65536) - 32768) as fx) / 32768;
        spawn_phantom(140fx + ux * 32fx, 96fx + uy * 32fx);
        wait(50);

        ux = ((rand(65536) - 32768) as fx) / 32768;
        uy = ((rand(65536) - 32768) as fx) / 32768;
        spawn_phantom(-80fx + ux * 32fx, 112fx + uy * 32fx);
        ux = ((rand(65536) - 32768) as fx) / 32768;
        uy = ((rand(65536) - 32768) as fx) / 32768;
        spawn_phantom(80fx + ux * 32fx, 112fx + uy * 32fx);
        wait(50);

        ux = ((rand(65536) - 32768) as fx) / 32768;
        uy = ((rand(65536) - 32768) as fx) / 32768;
        spawn_phantom(-30fx + ux * 32fx, 128fx + uy * 32fx);
        ux = ((rand(65536) - 32768) as fx) / 32768;
        uy = ((rand(65536) - 32768) as fx) / 32768;
        spawn_phantom(30fx + ux * 32fx, 128fx + uy * 32fx);
        wait(50);

        ux = ((rand(65536) - 32768) as fx) / 32768;
        uy = ((rand(65536) - 32768) as fx) / 32768;
        spawn_phantom(-160fx + ux * 32fx, 144fx + uy * 32fx);
        ux = ((rand(65536) - 32768) as fx) / 32768;
        uy = ((rand(65536) - 32768) as fx) / 32768;
        spawn_phantom(160fx + ux * 32fx, 144fx + uy * 32fx);
        wait(50);
    }
}

// st04:1135-1151 MainSub02: seven GirlD01 at t=0/330/660/1040/1420/1420/1620;
// MainSub02b starts concurrently at t=660 (third create).
async sub pattern() {
    wait(OPENING_BUFFER);
    spawn_girl(-64fx, -48fx, 2000);
    wait(330);
    spawn_girl(64fx, -48fx, 2000);
    wait(330);
    spawn_girl(-128fx, -48fx, 2000);
    spawn formation_b();            // @MainSub02b() async at t=660
    wait(380);
    spawn_girl(128fx, -48fx, 2000);
    wait(380);
    spawn_girl(-48fx, -48fx, 1700);
    spawn_girl(48fx, -48fx, 1700);
    wait(200);
    spawn_girl(0fx, -48fx, 2000);
    loop { wait(600); }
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
