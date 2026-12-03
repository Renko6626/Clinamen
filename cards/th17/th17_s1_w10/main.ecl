// TH17 v1.00b Stage 1 MainSub09 (st01.ecl.txt:1222-1233) + GirlD02 (710-731) + GirlD02_at (733-787).
// Card t0 = main spawn; source MainSub09 entry = card 120 (opening buffer). Source window
// 100+60 (MainSub09) then main wait 460 -> enmKillAll = 620 frames; TIME_LIMIT adds the buffer once.
const TIME_LIMIT: int = 740;
const OPENING_BUFFER: int = 120;
const TH18_RICE: int = 480;      // source etSprite(0,8,13): type8 Rice radius 2.4
const ANGLE_STEP: int = 40503;   // source %A += 3.883222 rad (~222.493 deg) per volley

// Source etEx type8 ANGLE_ACCEL a=120, r=0, s=+-1deg/frame: spin 1 deg/frame for 120 frames.
xformdef ROTATE(rate: angle) {
    @120 set_ang_vel(rate);
    set_ang_vel(0deg);
}

// Source GirlD02_at (733-787): twin emitters share the fire geometry, spin opposite ways.
async sub girl_d02_at(alpha: angle) {
    wait(60);
    var rank: int = global(GVAR_RANK);
    var n: int = 4;                 // !E 4 / !N 8 / !H 12 / !LO 16
    var speed: fx = 1.5fx;          // etSpeed first endpoint; E/N 1.5
    var gap: int = 120;             // wait 120 (E/N/H), 60 (L)
    if rank == 1 { n = 8; }
    if rank == 2 { n = 12; speed = 2fx; }
    if rank == 3 { n = 16; speed = 2.4fx; gap = 60; }
    sh_reset(0);
    sh_sprite(0, TH18_RICE, 13);    // etSprite(0,8,13)
    sh_ring(0, 1);                  // etAim(0,9) with M=1 is a full ring
    sh_aim(0, 1);                   // modes 0/2/9 add the aim angle
    sh_count(0, n, 1);              // etCount(0,N,1)
    sh_angle(0, 0deg, 3deg);        // base set per volley; source ang2=3deg unused at M=1
    sh_speed(0, speed, 0fx);        // M=1 -> first endpoint only
    sh_dist(0, -4fx * speed);       // etEx ANIM a=1: position -= 4*velocity
    sh_xform(0, ROTATE(1deg));      // etEx ANGLE_ACCEL s=+1deg/frame
    sh_reset(1);                    // etCopy(1,0) shares the config; EX differs below
    sh_sprite(1, TH18_RICE, 13);
    sh_ring(1, 1);
    sh_aim(1, 1);
    sh_count(1, n, 1);
    sh_angle(1, 0deg, 3deg);
    sh_speed(1, speed, 0fx);
    sh_dist(1, -4fx * speed);
    sh_xform(1, ROTATE(-1deg));     // etEx ANGLE_ACCEL s=-1deg/frame
    var a: angle = alpha;           // %A = _f(0), inherits the creation F0
    for i in 0..5 {                 // $B=5 volleys
        sh_angle(0, a, 3deg);
        sh_angle(1, a, 3deg);
        a = a + (ANGLE_STEP as angle);
        sh_fire(0);
        sh_fire(1);
        wait(gap);
    }
}

// Source GirlD02 (710-731). No source setInvuln -> damageable after spawn.
async sub girl_d02(alpha: angle) {
    set_hurtbox(16fx);              // setHurtbox(32,32) -> half side
    set_hitbox(12fx);               // setHitbox(24,24) -> half side
    move_vel(0, 90deg, 3fx, EASE_LINEAR);        // moveVel(pi/2, 3)
    move_vel(60, 90deg, 0fx, EASE_QUAD_IN);      // moveVelTime(60, 1, pi/2, 0)
    spawn girl_d02_at(alpha);                    // @GirlD02_at() async
    wait(250);
    move_speed(120, 0.3fx, EASE_QUAD_IN);        // moveSpeedTime(120, 1, 0.3)
    wait(60);
    loop { wait(1000); }                         // source goto loops on wait(1000); delete is unreachable
}

// Source MainSub09 (1222-1233): F0 = +pi/12 (center), -pi/12 (right), +pi/12 (left).
async sub pattern() {
    wait(OPENING_BUFFER);
    _ = spawn_enemy(0fx, -24fx, 2400, 0, 1000, 0, girl_d02(15deg));
    wait(100);
    _ = spawn_enemy(80fx, -24fx, 2400, 0, 1000, 0, girl_d02(-15deg));
    _ = spawn_enemy(-80fx, -24fx, 2400, 0, 1000, 0, girl_d02(15deg));
    wait(60);
}

async sub controller() {
    set_invuln(65535);
    set_enemy_flag(ENEMY_NO_BODY, 1);   // control enemy: no body collision
    phase_begin(0, pattern, TIME_LIMIT, 0);
    wait_spell();
    loop { wait(1000); }
}

sub main() {
    _ = spawn_enemy(0fx, 0fx, 1000, 0, 0, 0, controller);
    loop { wait(600); }
}
