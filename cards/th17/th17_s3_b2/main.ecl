// TH17 v1.00b st03bs::BossCard1 (水符「水配りの試練」), source st03bs.ecl.txt:480-537 (entry)
// and 539-636 (BossCard1_at2b).
// Source display HP 2700 -> spell-scaled x7 = 18900 equivalent; source threshold 0, window 2100.
// Card frame 0 is spawn; the 120-frame practice buffer is inside TIME_LIMIT and the source
// clock starts after it. First ring group is at source t+90.
const TIME_LIMIT: int = 2220;
const OPENING_BUFFER: int = 120;
const SPELL_ID: int = 20;

// Per-bullet EX chain (source serial, async=0):
//   ANIM(a=1)  -> position -= 4*initial velocity (4px along the bullet angle), folded into
//                 sh_dist(32-4=28) below.
//   ACCEL type4 -> fixed vector 0.02 along the literal direction %B for 90/110 ticks, then
//                 zeroed. Not a tangential accel and not a per-frame aiming roll.
xformdef DROPLET_ACCEL(gx: fx, gy: fx, frames: int) {
    set_gravity(gx, gy);
    wait(frames);
    set_gravity(0fx, 0fx);
}

// One source group: etNew(1), etAim(1,2) aimed ring, type34 color, C ways x 1 layer, speed 1,
// base angle %A. etDist(32) then ANIM -4 gives a net 28px birth offset along each bullet's own
// angle; etOffsetRad(%B,-32) moves the emission descriptor so the aim (and spawn base) is
// taken from that point, never from the per-bullet offset position. The Lunatic-only third
// group has no etOffsetRad, so the descriptor stays on the boss.
sub fire_group(ways: int, base: angle, bdir: angle, color: int, frames: int, offset: int) {
    var gx: fx = 0.02fx * cos(bdir);
    var gy: fx = 0.02fx * sin(bdir);
    sh_reset(0);
    sh_sprite(0, TH17_DROPLET, color);
    sh_ring(0, 1);
    sh_aim(0, 1);
    sh_count(0, ways, 1);
    sh_speed(0, 1fx, 0fx);
    sh_angle(0, base, 0deg);
    if offset != 0 { sh_offset_rad(0, bdir, -32fx); }
    sh_dist(0, 28fx);
    sh_xform(0, DROPLET_ACCEL(gx, gy, frames));
    sh_fire(0);
}

// Source BossCard1_at2b: 25 rounds per big group. Each round fires color8, waits 8/8/7/6,
// steps %A by pi/C, fires color13, waits, steps %A again; on Lunatic a color6 group follows
// with no trailing wait and no %A step, so the next round's first group fires on the same
// tick. %B starts at pi/2 and advances 1.941611 rad (20252 BAM) after every group; it is both
// the etOffsetRad angle and the ACCEL direction of the *next* group.
sub at2b() {
    var rank: int = global(GVAR_RANK);
    var ways: int = 4;             // source diffI($C, 4, 10, 12, 10)
    if rank == RANK_NORMAL { ways = 10; }
    else if rank == RANK_HARD { ways = 12; }
    else if rank == RANK_LUNATIC { ways = 10; }
    var frames: int = 90;          // source ACCEL duration: !E 90, !N/H/LO 110
    if rank != RANK_EASY { frames = 110; }
    var gap: int = 8;              // source wait: !E 8, !N 8, !H 7, !LO 6
    if rank == RANK_HARD { gap = 7; }
    else if rank == RANK_LUNATIC { gap = 6; }

    var a: int = 0;                // %A starts at 0
    var b: int = 16384;            // %B = pi/2
    var astep: int = 32768 / ways; // pi/C per group
    for r in 0..25 {
        fire_group(ways, a as angle, b as angle, 8, frames, 1);
        b = b + 20252;
        wait(gap);
        a = a + astep;
        fire_group(ways, a as angle, b as angle, 13, frames, 1);
        b = b + 20252;
        wait(gap);
        a = a + astep;
        if rank == RANK_LUNATIC {
            fire_group(ways, a as angle, b as angle, 6, frames, 0);
            b = b + 20252;
        }
    }
}

async sub pattern() {
    wait(OPENING_BUFFER);
    // Source movePosTime(60,4,0,128): standalone entry is already at (0,128); kept for the
    // source clock (mode 4 = quad out). First group follows at source t+90.
    move_to(60, 0fx, 128fx, EASE_QUAD_OUT);
    wait(90);
    loop {
        at2b();
        // Non-blocking moveRand(60,4,1.0) runs in parallel with the source wait(60).
        card_move_rand();
        card_wait(60);
    }
}

async sub boss_main() {
    // Only the 120-frame practice buffer (plus spawn/task start offset). Boss()'s source
    // setInvuln(120) belongs to the dialog entry and is spent long before BossCard1 in the
    // normal flow, so it must not be restacked here.
    set_invuln(OPENING_BUFFER + 2);
    set_hurtbox(20fx);  // source setHurtbox(40,40): circle half-side
    set_hitbox(24fx);   // source setHitbox(48,48): circle half-side
    spell_begin(0, SPELL_ID, pattern, TIME_LIMIT, 0, 0, 0);
    wait_spell();
    move_vel(0, 0deg, 0fx, EASE_LINEAR);
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0fx, 128fx, 18900, 0, 0, 0, boss_main);
    loop { wait(600); }
}
