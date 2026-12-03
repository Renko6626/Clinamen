// TH18 v1.00a Stage 4 MainSub02 (st04.ecl 908-929) + GirlC01 (283-439).
// Source coordinates are used unchanged. Ranks 0..3 follow the source !E/!N/!H/!LO branches.
const TIME_LIMIT: int = 1800;
const OPENING_BUFFER: int = 120;

// Source GirlC01_at/at2 etEx type8 (ANGLE_ACCEL): a=120 frames, speed += r per frame,
// angle += 0.0052359877 rad/frame (0.3 deg), positive at / negative at2.
// The etEx type2 ANIM birth retreat (-4*initial speed) is folded into sh_dist below.
xformdef SPIN_P(accel: fx) {
    set_ang_vel(0.3deg);
    @120 set_accel(accel);
    set_ang_vel(0deg);
    set_accel(0fx);
}
xformdef SPIN_N(accel: fx) {
    set_ang_vel(-0.3deg);
    @120 set_accel(accel);
    set_ang_vel(0deg);
    set_accel(0fx);
}

// Source GirlC01_at S:340-377: et1 (called at) waits 30/15/15/10 before the first ring,
// then one RANDRAD base per volley; count/delta/EX accel/rounds/interval are rank-split.
async sub girl_at() {
    var rank: int = global(GVAR_RANK);
    var n: int = 15;
    var delta: angle = 30deg;
    var accel: fx = 0.008333fx;
    var rounds: int = 5;
    var interval: int = 60;
    var delay: int = 30;
    if rank == 1 { n = 25; delta = 30deg; rounds = 10; interval = 30; delay = 15; }
    if rank == 2 { n = 25; delta = 20deg; accel = 0.011667fx; rounds = 10; interval = 30; delay = 15; }
    if rank == 3 { n = 25; delta = 15deg; accel = 0.015fx; rounds = 15; interval = 20; delay = 10; }
    sh_reset(0);
    sh_sprite(0, TH18_RICE, 10);
    sh_ring(0, 1);
    sh_aim(0, 1);
    sh_count(0, n, 1);
    sh_speed(0, 1.5fx, 0fx);
    // Source etDist(16) plus ANIM -4*1.5px, both along the bullet angle.
    sh_dist(0, 10fx);
    sh_xform(0, SPIN_P(accel));
    wait(delay);
    for i in 0..rounds {
        var base: angle = rand(65536) as angle; // %RANDRAD, one per volley
        sh_angle(0, base, 0deg);
        sh_fire(0);
        wait(interval);
    }
}

// Source GirlC01_at2 S:380-438: mirrored angular acceleration, no extra entry wait.
async sub girl_at2() {
    var rank: int = global(GVAR_RANK);
    var n: int = 15;
    var delta: angle = 30deg;
    var accel: fx = 0.008333fx;
    var rounds: int = 5;
    var interval: int = 60;
    if rank == 1 { n = 25; delta = 30deg; rounds = 10; interval = 30; }
    if rank == 2 { n = 25; delta = 20deg; accel = 0.011667fx; rounds = 10; interval = 30; }
    if rank == 3 { n = 25; delta = 15deg; accel = 0.015fx; rounds = 15; interval = 20; }
    sh_reset(0);
    sh_sprite(0, TH18_RICE, 10);
    sh_ring(0, 1);
    sh_aim(0, 1);
    sh_count(0, n, 1);
    sh_speed(0, 1.5fx, 0fx);
    sh_dist(0, 10fx);
    sh_xform(0, SPIN_N(accel));
    for i in 0..rounds {
        var base: angle = rand(65536) as angle; // %RANDRAD, one per volley
        sh_angle(0, base, 0deg);
        sh_fire(0);
        wait(interval);
    }
}

// Source GirlC01 S:283-307: decelerate over 80 frames, then start both emitters,
// accelerate again, wait 300, then leave downward at 1.4.
async sub girl() {
    set_hurtbox(16fx);              // source setHurtbox(32,32): native radius = width*0.5
    set_hitbox(12fx);               // source setHitbox(24,24): native radius = width*0.5
    move_vel(0, 90deg, 2fx, EASE_LINEAR);
    move_speed(80, 0fx, EASE_QUAD_IN);   // source moveVelTime mode1 (t^2)
    wait(80);
    spawn girl_at();                // source lines 297-298, same frame
    spawn girl_at2();
    move_speed(80, 0.2fx, EASE_QUAD_IN);
    wait(300);
    move_speed(80, 1.4fx, EASE_QUAD_IN);
    loop { wait(1000); }
}

// Source MainSub02 S:908-929: first GirlC01 at (0,-32), then 800 one-frame polls that
// replace the tracked enemy only while it is not alive; ±128 alternating x plus RANDF2*48.
// After the loop one fixed creation, then wait 400. No fixed kill count is introduced.
async sub wave() {
    wait(OPENING_BUFFER);
    var last: int = spawn_enemy(0fx, -32fx, 3200, 0, 0, 0, girl);
    var f0: fx = 128fx;
    var c: int = 800;
    while c > 0 {
        if enemy_alive(last) == 0 {
            var u: fx = rand(65536) as fx / 65536;
            last = spawn_enemy(f0 + u * 48fx, -32fx, 2000, 0, 0, 0, girl);
            f0 = -f0;
        }
        wait(1);
        c = c - 1;
    }
    var u2: fx = rand(65536) as fx / 65536;
    _ = spawn_enemy(f0 + u2 * 48fx, -32fx, 1800, 0, 0, 0, girl);
    wait(400);
    loop { wait(600); }
}

async sub encounter() {
    // Training-only phase owner at (0,0), no body collision; real enemies keep source geometry.
    set_enemy_flag(ENEMY_NO_BODY, 1);
    set_invuln(65535);
    phase_begin(0, wave, TIME_LIMIT, 0);
    wait_spell();
    loop { wait(600); }
}

sub main() {
    _ = spawn_enemy(0fx, 0fx, 1000, 0, 0, 0, encounter);
    loop { wait(600); }
}
