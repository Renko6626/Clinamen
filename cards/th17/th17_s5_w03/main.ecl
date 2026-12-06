// TH17 v1.00b Stage 5: MainSub02 — six GirlC01 waves
// Source: st05.ecl.txt:992-1014 (MainSub02), 456-478 (GirlC01), 480-534 (GirlC01_at)
// Animal spirits and item drops are omitted per the approved TH17 scope; ANM/sound are
// presentation only.  The ANIM(a=1) birth reverse is folded into the spawn distance:
// etDist 32 - 4 * 2.0 initial speed = 24 px along each bullet's own angle.

const TIME_LIMIT: int = 2500;
const OPENING_BUFFER: int = 120;
const GIRL_HP: int = 2500;

const TH17_RICE: int = 480;            // source etSprite type 8, color 2

// Source etAngle/etEx angle delta 0.05235988 rad = 3 degrees.
const SET_ANGLE_BAM: int = 546;
// Source ANGLE_ACCEL angular speed 0.017453292 * 0.7 rad = 0.7 degrees per frame.
const W_07_BAM: int = 127;
// Source etDist(0, 32) minus the ANIM birth reverse 4 * 2.0 px.
const BIRTH_DIST: fx = 24fx;

// Source etExSet slot 1 type 8 ANGLE_ACCEL: a=60, r=-0.01/-0.015/-0.02 speed per frame,
// s=+-0.7deg*F0 per frame.  The record is rewritten before each volley and captured at fire.
xformdef ACCEL_TURN(acc: fx, w: angle) {
    set_accel(acc);
    set_ang_vel(w);
    wait(60);
    set_accel(0fx);
    set_ang_vel(0deg);
}

// GirlC01_at (480-534): three-route fixed ring (mode 3), one emitter rewritten every
// round.  Source loop $C=66 rounds; each round spans four script frames on every rank:
//   E/N: shot, wait, wait, shot, wait, wait
//   H  : shot, wait, shot, wait, shot, wait, wait
//   L  : shot, wait, shot, wait, shot, wait, shot, wait
// Easy fires exactly one of the first two shots per round ($B parity).
async sub girl_at(f0: int) {
    wait(60);
    var rank: int = global(GVAR_RANK);
    var base: int = -16384;                 // %A = -pi/2
    var step: int = SET_ANGLE_BAM * f0;     // %A += 0.05235988 * %F0
    sh_reset(0);
    sh_sprite(0, TH17_RICE, 2);
    sh_ring(0, 1);                          // mode 3: fixed-direction ring
    sh_count(0, 3, 1);                      // N=3 routes, M=1 layer
    sh_speed(0, 2fx, 0fx);                  // etSpeed(2.0, 1.5); M=1 uses s0 only
    sh_dist(0, BIRTH_DIST);
    for b in 0..66 {
        // Shot 1: EX slot 1 = WAIT(0).
        if rank != RANK_EASY || b % 2 == 0 {
            sh_angle(0, base as angle, 0deg);
            sh_xform(0, none);
            sh_fire(0);
        }
        base = base + step;
        wait(1);
        if rank <= RANK_NORMAL { wait(1); }
        // Shot 2: ANGLE_ACCEL r=-0.01, s=-0.7deg*F0.
        if rank != RANK_EASY || b % 2 == 1 {
            sh_angle(0, base as angle, 0deg);
            sh_xform(0, ACCEL_TURN(-0.01fx, ((-W_07_BAM) * f0) as angle));
            sh_fire(0);
        }
        base = base + step;
        wait(1);
        if rank <= RANK_NORMAL { wait(1); }
        if rank >= RANK_HARD {
            // Shot 3: ANGLE_ACCEL r=-0.015, s=+0.7deg*F0.
            sh_angle(0, base as angle, 0deg);
            sh_xform(0, ACCEL_TURN(-0.015fx, (W_07_BAM * f0) as angle));
            sh_fire(0);
            wait(1);
            if rank == RANK_HARD { wait(1); }
        }
        if rank >= RANK_LUNATIC {
            // Shot 4: pure deceleration r=-0.02.
            sh_angle(0, base as angle, 0deg);
            sh_xform(0, ACCEL_TURN(-0.02fx, 0deg));
            sh_fire(0);
            wait(1);
        }
    }
}

// GirlC01 (456-478): square boxes as inscribed radius, downward decel 2.0 -> 0.2 over
// 80 frames (mode 1 = quadratic in), a redundant 0.2 retarget at frame 300 and the 1.4
// drift at frame 600.  The attack task is the async GirlC01_at and dies with this enemy.
async sub girl(f0: int) {
    set_hurtbox(16fx);                      // setHurtbox(32, 32)
    set_hitbox(12fx);                       // setHitbox(24, 24)
    move_vel(0, 90deg, 2fx, EASE_LINEAR);   // moveVel(pi/2, 2.0)
    move_vel(80, 90deg, 0.2fx, EASE_QUAD_IN);
    spawn girl_at(f0);
    wait(300);
    move_vel(80, 90deg, 0.2fx, EASE_QUAD_IN);
    wait(300);
    move_vel(80, 90deg, 1.4fx, EASE_QUAD_IN);
    loop { wait(1000); }                    // GirlC01_436 / GirlC01_416
}

// MainSub02 (992-1014): six spawns at 0/264/528/792/1056/1188 with alternating F0.
async sub pattern() {
    wait(OPENING_BUFFER);
    _ = spawn_enemy(-64fx, -48fx, GIRL_HP, 0, 1000, 0, girl(1));
    wait(264);
    _ = spawn_enemy(64fx, -48fx, GIRL_HP, 0, 1000, 0, girl(-1));
    wait(264);
    _ = spawn_enemy(-96fx, -48fx, GIRL_HP, 0, 1000, 0, girl(1));
    wait(264);
    _ = spawn_enemy(96fx, -48fx, GIRL_HP, 0, 1000, 0, girl(-1));
    wait(264);
    _ = spawn_enemy(-64fx, -48fx, GIRL_HP, 0, 1000, 0, girl(1));
    wait(132);
    _ = spawn_enemy(64fx, -48fx, GIRL_HP, 0, 1000, 0, girl(-1));
    wait(132);
    wait(100);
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
