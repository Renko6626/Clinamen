// TH15 v1.00b st05.ecl::MainSub08 (entry) 1666-1720, with GirlD05 1226-1237,
// GirlD05_at 1239-1254, GirlD05_at2 1256-1292.
// Source t0 = MainSub08 selected entry (line1666); card t0 = phase start, opening 120.
// Chapter/queue gates and drops/presentation omitted per TH15 policy; real rank sampling kept.
const TIME_LIMIT: int = 1424;
const OPENING_BUFFER: int = 120;

// Source VELTIME EX: etEx(0,0,0x200000,120,-999999,r=4E/8NHL,-999999) ramps scalar speed
// from 0 to target over a=120 along the spawn angle (s sentinel -> keep angle).
// Birth ANIM (record 0, a=1) omitted by policy; spawn speed is 0 so its retreat is 0.
xformdef SPEED_RAMP(target: fx) {
    step_speed(target, 120);
}

// GirlD05_at 1239-1254: ABS polar move; source mode1 = quad-in, mode0 = linear.
// enmCreateM mirror is resolved per side at the write point (enemy-state: mirror is not
// auto-applied to fire angles, only to movement angle): right uses pi-theta.
async sub girl05(i1: int, vt: fx, f0: angle, f1: angle, mv1: angle, mv2: angle) {
    set_hurtbox(12fx); // source setHurtbox(24,24): ordinary circle radius = 24*0.5
    set_hitbox(8fx);   // source setHitbox(16,16): ordinary circle radius = 16*0.5
    move_vel(0, 16384bam, 3fx, EASE_LINEAR);     // source moveVel(pi/2, 3.0)
    move_vel(60, mv1, 0fx, EASE_QUAD_IN);        // source moveVelTime(60,1,mv1,0.0)
    spawn firing(i1, vt, f0, f1);                // source @GirlD05_at2() async
    wait(40);
    move_vel(60, mv2, 4fx, EASE_LINEAR);         // source moveVelTime(60,0,mv2,4.0)
    loop { wait(1000); }                         // source wait(1000) loop; engine culls offscreen
}

// GirlD05_at2 1256-1292: mode3 fixed-direction ring, 8x1, etSpeed(0,1) M=1 -> 0.
// Every frame A += F1; on (B%20)>=I1 re-aim the ring base to A and fire.
async sub firing(i1: int, vt: fx, f0: angle, f1: angle) {
    sh_reset(0);
    sh_sprite(0, TH15_STAR_R, 2); // source type16 color2
    sh_ring(0, 1);                // source etAim(0,3): full ring
    sh_aim(0, 0);                 // fixed direction
    sh_count(0, 8, 1);            // source etCount(0,8,1)
    sh_speed(0, 0fx, 0fx);        // source etSpeed(0,0,1): M=1 -> s0
    sh_xform(0, SPEED_RAMP(vt));
    var a: angle = f0;
    var b: int = -1;
    var c: int = 3000;
    while c != 0 {
        b = b + 1;
        if (b % 20) >= i1 {
            sh_angle(0, a, 0deg); // source etAngle(0,A,45deg); 45deg is inert at 1 layer
            sh_fire(0);
        }
        a = a + f1;
        wait(1);
        c = c - 1;
    }
}

// MainSub08 1666-1719: nine GirlD05, alternating left/right, 70-frame spacing.
// diffI tables per group; VELTIME target speed 4 (Easy) / 8 (Normal/Hard/Lunatic).
async sub pattern() {
    wait(OPENING_BUFFER);
    var rank: int = global(GVAR_RANK);
    var vt: fx = 8fx;
    if rank == 0 { vt = 4fx; }
    var i1: int = 5;

    // 1666-1677 group0 diffI(18,10,7,5)
    i1 = 5; if rank == 0 { i1 = 18; } if rank == 1 { i1 = 10; } if rank == 2 { i1 = 7; }
    _ = spawn_enemy(-128fx, -48fx, 300, 0, 1000, 0, girl05(i1, vt, 8192bam, 146bam, 14336bam, -2048bam));
    wait(70);
    _ = spawn_enemy(128fx, -48fx, 300, 0, 1000, 0, girl05(i1, vt, 24576bam, -146bam, 18432bam, 34816bam));
    wait(70);

    // 1678-1689 group1 diffI(16,8,6,5)
    i1 = 5; if rank == 0 { i1 = 16; } if rank == 1 { i1 = 8; } if rank == 2 { i1 = 6; }
    _ = spawn_enemy(-96fx, -48fx, 300, 0, 1000, 0, girl05(i1, vt, 8192bam, 146bam, 14336bam, -2048bam));
    wait(70);
    _ = spawn_enemy(96fx, -48fx, 300, 0, 1000, 0, girl05(i1, vt, 24576bam, -146bam, 18432bam, 34816bam));
    wait(70);

    // 1690-1701 group2 diffI(15,7,5,4)
    i1 = 4; if rank == 0 { i1 = 15; } if rank == 1 { i1 = 7; } if rank == 2 { i1 = 5; }
    _ = spawn_enemy(-192fx, -48fx, 300, 0, 1000, 0, girl05(i1, vt, 8192bam, 146bam, 14336bam, -2048bam));
    wait(70);
    _ = spawn_enemy(192fx, -48fx, 300, 0, 1000, 0, girl05(i1, vt, 24576bam, -146bam, 18432bam, 34816bam));
    wait(70);

    // 1702-1713 group3 diffI(15,6,4,3)
    i1 = 3; if rank == 0 { i1 = 15; } if rank == 1 { i1 = 6; } if rank == 2 { i1 = 4; }
    _ = spawn_enemy(-128fx, -48fx, 300, 0, 1000, 0, girl05(i1, vt, 8192bam, 146bam, 14336bam, -2048bam));
    wait(70);
    _ = spawn_enemy(128fx, -48fx, 300, 0, 1000, 0, girl05(i1, vt, 24576bam, -146bam, 18432bam, 34816bam));
    wait(70);

    // 1714-1719 group4 diffI(13,5,3,2), left only
    i1 = 2; if rank == 0 { i1 = 13; } if rank == 1 { i1 = 5; } if rank == 2 { i1 = 3; }
    _ = spawn_enemy(-64fx, -48fx, 300, 0, 1000, 0, girl05(i1, vt, 8192bam, 146bam, 14336bam, -2048bam));
    wait(70);
    loop { wait(1); }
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
