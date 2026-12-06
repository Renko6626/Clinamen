// TH17 v1.00b Stage 5 MainSub05 (st05.ecl.txt:1099-1120) with GirlC02 (536-558)
// and GirlC02_at (560-614). Card frame = source frame + 120 opening buffer; the
// source segment plus MainLatter's trailing 400 frames gives the 1504-frame
// practice window, so TIME_LIMIT = 1504 + 120. Animal spirits, item drops and
// ANM are omitted per the approved TH17 scope; the real girls keep native hurt
// windows (no extra invuln) and a kill stops only their own firing task.
const TIME_LIMIT: int = 1624;
const OPENING_BUFFER: int = 120;

const TH17_RICE: int = 480;       // etSprite(0,8,4): type 8 Rice, base radius 2.4, color 4
const GIRL_HP: int = 2600;        // enmCreateF life

// etDist(0,32) plus the ANIM a=1 birth retreat position -= 4*velocity (speed 2):
// each bullet is born 24 px out along its own angle.
const SPAWN_DIST: fx = 24fx;

// etExSet(0,1,0,8,60,-999999,r,s) ANGLE_ACCEL: for 60 frames speed += r and
// angle += s every frame (s = 0 means it only slows), then both stop.
xformdef SPIN_SLOW(omega: angle, dv: fx) {
    set_ang_vel(omega);
    set_accel(dv);
    wait(60);
    set_ang_vel(0deg);
    set_accel(0fx);
}

// GirlC02_at (560-614). wait(60), then a fixed-direction 3-way ring every
// volley: etAim mode 3, etCount(0,3,1), etSpeed(0,2.0,1.5) uses s0 = 2.0,
// etAngle alpha = A (delta 0), A advances +-5 deg per configured volley.
// $C=44 outer iterations of the 424/896/1424 blocks (6 frames each).
// Easy skips both early volleys on odd $B, i.e. fires only on even $B.
async sub girl_fire(f0: fx) {
    var rank: int = global(GVAR_RANK);
    var step: angle = 5deg;
    var spin: angle = 0.7deg;
    if f0 < 0fx { step = -5deg; spin = -0.7deg; }

    wait(60);
    sh_reset(0);                        // etNew(0)
    sh_sprite(0, TH17_RICE, 4);         // etSprite(0,8,4)
    sh_aim(0, 0);                       // etAim(0,3): fixed-direction ring
    sh_ring(0, 1);
    sh_count(0, 3, 1);                  // etCount(0,3,1)
    sh_speed(0, 2fx, 0fx);              // etSpeed(0,2.0,1.5), single layer uses s0
    sh_dist(0, SPAWN_DIST);

    var a: angle = -90deg;              // %A = -1.570796
    var b: int = -1;
    var c: int = 44;
    while c > 0 {                       // if ($C--) goto GirlC02_at_424
        c = c - 1;
        // GirlC02_at_424
        b = b + 1;
        sh_xform(0, none);              // etExSet slot1 WAIT(0): first volley has no accel
        sh_angle(0, a, 0deg);
        a = a + step;
        if rank != RANK_EASY || b % 2 == 0 { sh_fire(0); }

        // GirlC02_at_896
        wait(2);
        if rank < RANK_HARD { wait(1); }        // source !EN
        sh_xform(0, SPIN_SLOW(spin, -0.01fx));
        sh_angle(0, a, 0deg);
        a = a + step;
        if rank != RANK_EASY || b % 2 == 0 { sh_fire(0); }

        // GirlC02_at_1424
        wait(2);
        if rank < RANK_HARD { wait(1); }        // source !EN
        if rank >= RANK_HARD {                  // unless ($DIFF >= 2) goto end
            sh_xform(0, SPIN_SLOW(spin, -0.015fx));
            sh_angle(0, a, 0deg);
            sh_fire(0);
            wait(1);
            if rank == RANK_HARD { wait(1); }       // source !H
            if rank >= RANK_LUNATIC {               // unless ($DIFF >= 3) goto end
                sh_xform(0, SPIN_SLOW(0deg, -0.02fx));
                sh_angle(0, a, 0deg);
                sh_fire(0);
                wait(1);
            }
        }
    }
}

// GirlC02 (536-558). 32x32 hurtbox and 24x24 hitbox (half side as inradius),
// moveVel down at 2 then an 80-frame quad-in decel to 0.2; the firing task
// starts concurrently. At source t=300 the 0.2 target is set again, at t=600
// it eases to 1.4; the girl then keeps drifting down and offscreen recycling
// removes it (natural exit, no kill).
async sub girl(f0: fx) {
    set_hurtbox(16fx);                       // setHurtbox(32,32)
    set_hitbox(12fx);                        // setHitbox(24,24)
    move_vel(0, 90deg, 2fx, EASE_LINEAR);    // moveVel(pi/2, 2.0)
    move_vel(80, 90deg, 0.2fx, EASE_QUAD_IN); // moveVelTime(80, mode1, pi/2, 0.2)
    spawn girl_fire(f0);                     // @GirlC02_at() async
    wait(300);
    move_vel(80, 90deg, 0.2fx, EASE_QUAD_IN);
    wait(300);
    move_vel(80, 90deg, 1.4fx, EASE_QUAD_IN);
    loop { wait(1000); }                     // GirlC02_416/_436 wait loop
}

// MainSub05 (1101-1119): wait(300), then three mirrored pairs of HP2600 girls
// at x = +-64/96/144, y = -48; 352 frames between pairs, both members of a
// pair share the creation frame. F0 = +1 on the left, -1 on the right.
async sub pattern() {
    wait(OPENING_BUFFER);
    wait(300);
    _ = spawn_enemy(-64fx, -48fx, GIRL_HP, 0, 1000, 0, girl(1fx));
    _ = spawn_enemy(64fx, -48fx, GIRL_HP, 0, 1000, 0, girl(-1fx));
    wait(352);
    _ = spawn_enemy(-96fx, -48fx, GIRL_HP, 0, 1000, 0, girl(1fx));
    _ = spawn_enemy(96fx, -48fx, GIRL_HP, 0, 1000, 0, girl(-1fx));
    wait(352);
    _ = spawn_enemy(-144fx, -48fx, GIRL_HP, 0, 1000, 0, girl(1fx));
    _ = spawn_enemy(144fx, -48fx, GIRL_HP, 0, 1000, 0, girl(-1fx));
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
