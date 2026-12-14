// TH17 v1.00b Extra ordinary route, MainSub05 (st07.ecl.txt:1100-1108).
// Source enemy GirlD01 (625-647), firing tasks GirlD01_at (649-673) and
// GirlD01_at2 (675-697).  ANM, dropExtra and the animal-spirit system are
// omitted per the approved scope; real HP, hurt/body boxes, movement, both
// independent firing routes and the source's own hit windows are kept.

const TH17_GLOW_BALL: int = 880;      // bullet-types: source type 33, color 1
const TH17_RING_BALL: int = 448;      // bullet-types: source type 6, color 4

const TIME_LIMIT: int = 1080;          // 120 opening buffer + 960 native segment
const ORIGINAL_TIME_LIMIT: int = 960;  // MainSub05 t=0 .. last enemy + 760 frames
const OPENING_BUFFER: int = 120;

const ENEMY_SCORE: int = 1000;

// GirlD01_at: etAim mode 0 aimed 5-way fan, etAngle(0, 40deg), etSpeed 0.6.
// etDist(16) pushes each bullet 16 along its own angle; the etEx ANIM(a=1)
// birth reverse 4*0.6 brings the net to 16-2.4=13.6.  The independent
// WAIT(120) then VELTIME(60, target 4.0, entered angle) is kept.
xformdef FAN_BIRTH_ACCEL {
    wait(120);
    step_speed(4fx, 60);
}

// GirlD01_at (649-673): 10 volleys, 30 frames apart.
async sub girl_fan() {
    sh_reset(0);
    sh_sprite(0, TH17_GLOW_BALL, 1);
    sh_aim(0, 1);
    sh_ring(0, 0);
    sh_count(0, 5, 1);
    sh_angle(0, 0deg, 40deg);
    sh_speed(0, 0.6fx, 0fx);
    sh_dist(0, 13.6fx);
    sh_xform(0, FAN_BIRTH_ACCEL);
    wait(60);
    var n: int = 0;
    while n < 10 {
        sh_fire(0);
        wait(30);
        n = n + 1;
    }
}

// GirlD01_at2 (675-697): fixed 48-way ring, speed 2.4, etDist(48) plus the
// ANIM(a=1) birth reverse 4*2.4 -> net 38.4 along each bullet angle.
// 10 volleys, 40 frames apart.
async sub girl_ring() {
    sh_reset(1);
    sh_sprite(1, TH17_RING_BALL, 4);
    sh_ring(1, 1);
    sh_count(1, 48, 1);
    sh_angle(1, 0deg, 0deg);
    sh_speed(1, 2.4fx, 0fx);
    sh_dist(1, 38.4fx);
    wait(60);
    var n: int = 0;
    while n < 10 {
        sh_fire(1);
        wait(40);
        n = n + 1;
    }
}

// GirlD01 (625-647): moveVel(pi/2, 3), moveVelTime(60, mode1, pi/2, 0),
// two async attack routes, then moveSpeedTime(120, mode1, 2.0) after 400 and
// an endless 1000-frame wait loop (source never reaches delete()).
async sub girl_d01() {
    set_hurtbox(16fx);                 // setHurtbox(32,32) square -> half side
    set_hitbox(12fx);                  // setHitbox(24,24) square -> half side
    move_vel(0, 90deg, 3fx, EASE_LINEAR);
    move_speed(60, 0fx, EASE_QUAD_IN);
    spawn girl_fan();
    spawn girl_ring();
    wait(400);
    move_speed(120, 2fx, EASE_QUAD_IN);
    wait(60);
    loop { wait(1000); }
}

// MainSub05: two HP-1700 enemies at t=0, one centre HP-2000 enemy at t=200.
async sub formation() {
    wait(OPENING_BUFFER);
    _ = spawn_enemy(-48fx, -48fx, 1700, 0, ENEMY_SCORE, 0, girl_d01);
    _ = spawn_enemy(48fx, -48fx, 1700, 0, ENEMY_SCORE, 0, girl_d01);
    wait(200);
    _ = spawn_enemy(0fx, -48fx, 2000, 0, ENEMY_SCORE, 0, girl_d01);
}

async sub control() {
    set_invuln(65535);
    set_enemy_flag(ENEMY_NO_BODY, 1);
    phase_begin(0, formation, TIME_LIMIT, 0);
    wait_spell();
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0fx, 0fx, 1000, 0, 0, 0, control);
    loop { wait(600); }
}
