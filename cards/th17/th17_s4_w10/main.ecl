// TH17 v1.00b Stage 4 道中 第 10 波：st04.ecl.txt:1375-1390 MainSub09
// + GirlC01 (573-595) + GirlC01_at (597-665). Card t0 = main spawn; source MainSub09
// entry (= card 120, opening buffer). Source schedule 480 frames + MainLatter tail
// wait(360) -> enmKillAll at source 840 = card 960; TIME_LIMIT adds the buffer once.
// Animal-spirit drops (dropExtra 1/2) and ANM visuals omitted per approved scope.
const TIME_LIMIT: int = 960;        // 840 native segment + 120 practice buffer
const OPENING_BUFFER: int = 120;

const TH17_GLOW_BALL: int = 880;    // etSprite(0,33,1): type 33 base radius 12, original color 1
const ENEMY_HP: int = 2000;         // enmCreate life 2000

// GirlC01_at: etEx type 8 ANGLE_ACCEL issued before each etOn (a=240, r=0,
// s=%F0*0.5 deg/frame). Per-volley sign alternates +/-, %F0 mirror selects the base
// sign. Mapped to a per-bullet polar spin for 240 frames (set_ang_vel), then stop.
xformdef ROTATE(spin: angle) {
    @240 set_ang_vel(spin);
    set_ang_vel(0deg);
}

// GirlC01_at (597-665). wait(60), then one emitter; ring of N uses the per-diff count
// and first speed (M=1). Each volley = etEx(ANGLE_ACCEL) + etOn(0) + wait(W); two
// volleys per iteration with opposite spin, repeated A = diffI(2,3,4,5) times.
async sub girl_fire(mirror: int) {
    wait(60);
    var rank: int = global(GVAR_RANK);
    var n: int = 7;                 // etCount(0, [-1], 1): !E7 !N14 !H19 !LO24
    var delta: angle = 40deg;       // etAngle ang2: !E40 !N15 !H12 !LO10 deg (unused at M=1)
    var speed: fx = 2fx;            // etSpeed first endpoint: !E2 !N2 !H2.5 !LO3
    var gap: int = 120;             // etOn wait: !E120 !N80 !H60 !LO40
    var rounds: int = 2;            // diffI($A, 2,3,4,5)
    if rank == RANK_NORMAL { n = 14; delta = 15deg; gap = 80; rounds = 3; }
    if rank == RANK_HARD { n = 19; delta = 12deg; speed = 2.5fx; gap = 60; rounds = 4; }
    if rank == RANK_LUNATIC { n = 24; delta = 10deg; speed = 3fx; gap = 40; rounds = 5; }

    var spin: angle = 0.5deg;       // %F0 * 0.5 deg/frame
    if mirror < 0 { spin = -0.5deg; }

    sh_reset(0);                    // etNew(0)
    sh_sprite(0, TH17_GLOW_BALL, 1); // etSprite(0,33,1)
    sh_ring(0, 1);                  // etAim(0,3): fixed-direction full ring
    sh_aim(0, 0);
    sh_count(0, n, 1);              // etCount(0, N, 1)
    sh_angle(0, 0deg, delta);       // etAngle(0, 0.0, delta); ang2 unused at M=1
    sh_speed(0, speed, 0fx);        // etSpeed(first, 1.5): M=1 uses first only
    sh_dist(0, -4fx * speed);       // etEx ANIM a=1: position -= 4*velocity

    for i in 0..rounds {
        sh_xform(0, ROTATE(spin));  // etEx ANGLE_ACCEL s = +spin
        sh_fire(0);                 // etOn(0)
        wait(gap);
        spin = 0deg - spin;
        sh_xform(0, ROTATE(spin));  // etEx ANGLE_ACCEL s = -spin
        sh_fire(0);                 // etOn(0)
        wait(gap);
        spin = 0deg - spin;
    }
}

// GirlC01 (573-595). Square boxes -> half side. moveVel(pi/2,2.0) then three
// moveVelTime(80,1,pi/2,*) (mode 1 = quadratic-in). No source setInvuln -> damageable
// after spawn. Main task loops on wait(1000); delete() is unreachable.
async sub girl_c01(mirror: int) {
    set_hurtbox(16fx);              // setHurtbox(32,32) -> half side
    set_hitbox(12fx);               // setHitbox(24,24) -> half side
    move_vel(0, 90deg, 2fx, EASE_LINEAR);        // moveVel(pi/2, 2.0)
    move_vel(80, 90deg, 0.2fx, EASE_QUAD_IN);    // moveVelTime(80,1,pi/2,0.2)
    spawn girl_fire(mirror);                     // @GirlC01_at() async
    wait(300);
    move_vel(80, 90deg, 0.2fx, EASE_QUAD_IN);    // moveVelTime(80,1,pi/2,0.2)
    wait(300);
    move_vel(80, 90deg, 1.4fx, EASE_QUAD_IN);    // moveVelTime(80,1,pi/2,1.4)
    loop { wait(1000); }                         // source goto loops on wait(1000)
}

// MainSub09 (1375-1390): F0=+1 left / -1 right at t=0; F0=-1 left / +1 right at
// t=240 (the two wait(120) each side). Relative create = stage coords here.
async sub pattern() {
    wait(OPENING_BUFFER);
    _ = spawn_enemy(-64fx, -48fx, ENEMY_HP, 0, 1000, 0, girl_c01(1));
    _ = spawn_enemy(64fx, -48fx, ENEMY_HP, 0, 1000, 0, girl_c01(-1));
    wait(240);                      // source wait(120) x2
    _ = spawn_enemy(-64fx, -48fx, ENEMY_HP, 0, 1000, 0, girl_c01(-1));
    _ = spawn_enemy(64fx, -48fx, ENEMY_HP, 0, 1000, 0, girl_c01(1));
    wait(240);                      // source wait(120) x2
    wait(360);                      // MainLatter (1044-1046) tail; enmKillAll runs after return
}

async sub control() {
    set_invuln(65535);
    set_enemy_flag(ENEMY_NO_BODY, 1);   // director: no body collision, unhittable
    phase_begin(0, pattern, TIME_LIMIT, 0);
    wait_spell();
    // st04:1923 enmKillAll runs after MainLatter returns (= after the 840-frame segment);
    // the phase timeout already cleared residual bullets (etClear analog at 1924).
    kill_all_enemies(KILL_SILENT);
    loop { wait(1000); }
}

sub main() {
    _ = spawn_enemy(0fx, 0fx, 1000, 0, 0, 0, control);
    loop { wait(600); }
}
