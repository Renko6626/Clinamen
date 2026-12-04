// TH17 v1.00b Stage 2 MainSub08 (st02.ecl.txt:1263-1299) + GirlB01 (296-313)
// + GirlB01_at (315-362). Card t0 = main spawn; source MainSub08 entry = card 120
// (opening buffer, added once). Source schedule 1060 f; MainLatter waits 170 before
// main clears the stage -> original 1230. TIME_LIMIT adds the buffer once.
const TIME_LIMIT: int = 1350;
const OPENING_BUFFER: int = 120;

const TH17_RING_BALL: int = 448;  // source etSprite(0,6,6): type 6 radius 4, color 6
const MOVE_BAM: int = -1866;      // moveVel(-0.17889625 rad, 2.0) = -10.25 deg
const TURN_BAM: int = 30720;      // moveVelTime(120,1,2.9452431 rad,1.5) = 168.75 deg

// GirlB01_at: initial RAND%60, aimed fan; per-rank count/speed/rounds/interval.
async sub girl_fire() {
    var rank: int = global(GVAR_RANK);
    var n: int = 1;               // etCount(0,[-1],1): E/N/H 1, L 3
    var speed: fx = 2fx;          // etSpeed(0,[-1],1.0): E/N 2, H 3, L 4
    var rounds: int = 1;          // diffI($A,1,2,4,8)
    var base: int = 60;           // wait([-1]): 60/30/10/5 + RAND%20
    if rank == RANK_NORMAL { base = 30; rounds = 2; }
    if rank == RANK_HARD { base = 10; speed = 3fx; rounds = 4; }
    if rank == RANK_LUNATIC { base = 5; n = 3; speed = 4fx; rounds = 8; }

    wait(rand(60));               // source wait($RAND % 60)
    sh_reset(0);                  // etNew(0)
    sh_sprite(0, TH17_RING_BALL, 6); // etSprite(0,6,6)
    sh_aim(0, 1);                 // etAim(0,0): fan centred on player aim
    sh_ring(0, 0);
    sh_count(0, n, 1);            // etCount(0,[-1],1)
    sh_angle(0, 0deg, 30deg);     // etAngle(0,0.0,0.5235988)
    sh_speed(0, speed, 0fx);      // one layer -> first endpoint only
    sh_dist(0, -4fx * speed);     // EX type 2 (a=1): position -= 4*velocity
    for i in 0..rounds {
        sh_fire(0);               // etOn(0)
        wait(base + rand(20));    // wait([-1]); RAND%20 redrawn every pass
    }
}

// GirlB01 (296-313). 32/24 boxes -> half sides 16/12; no source setInvuln.
// anmSelect/anmSetMain/dropExtra omitted (visual and item drops).
async sub girl_b01(mirror: int) {
    set_hurtbox(16fx);            // setHurtbox(32,32)
    set_hitbox(12fx);             // setHitbox(24,24)
    var a: angle = MOVE_BAM as angle;
    if mirror != 0 { a = 180deg - a; }   // enmCreateM: reflect x velocity
    move_vel(0, a, 2fx, EASE_LINEAR);    // moveVel(-0.17889625, 2.0)
    spawn girl_fire();            // @GirlB01_at() async
    wait(120);
    var t: angle = TURN_BAM as angle;
    if mirror != 0 { t = 180deg - t; }
    move_vel(120, t, 1.5fx, EASE_QUAD_IN); // moveVelTime(120,1,2.9452431,1.5)
    loop { wait(1000); }          // source goto loops on wait(1000)
}

sub spawn_girl(x: fx, y: fx, mirror: int) {
    // source enmCreate/M(name,x,y,300,1000,drop): drop table omitted (items)
    _ = spawn_enemy(x, y, 300, 0, 1000, 0, girl_b01(mirror));
}

// st02:1263-1299. Left/right groups interleave in source time order.
async sub pattern() {
    wait(OPENING_BUFFER);
    wait(100);                                          // st02:1267
    for g1 in 0..8 { spawn_girl(-224fx, 128fx, 0); wait(30); } // t100..310
    for g2 in 0..8 { spawn_girl(224fx, 128fx, 1); wait(30); }  // t340..550
    for g3 in 0..8 { spawn_girl(-224fx, 144fx, 0); wait(30); } // t580..790
    spawn_girl(-224fx, 144fx, 0);                       // tail t820 (drop 33)
    for g4 in 0..8 { spawn_girl(224fx, 144fx, 1); wait(30); }  // t820..1030
    spawn_girl(224fx, 144fx, 1);                        // tail t1060 (drop 33, mirrored)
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
