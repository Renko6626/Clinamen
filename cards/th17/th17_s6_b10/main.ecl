// TH17 v1.00b Stage 6 BossCard6 「ジオメトリッククリーチャー」.
// Source: st06bs.ecl.txt:650-695 (Boss6 transition), 1926-2085 (BossCard6),
// 2087-2134 (BossCard6_at). Animal spirits, beast, drops and presentation omitted.

const TH17_SHARD: int = 512;

const TIME_LIMIT: int = 5080;
const OPENING_BUFFER: int = 120;
const SPELL_GC: int = 80;
const ORIGINAL_TIME_LIMIT: int = 4800;

// BossCard6_at per-bullet EX: ANIM handled by spawn offset; WAIT(E);
// STEP(1,1,0,0) stop; WAIT 60; STEP(1,1,0,0) to rank speed.
xformdef GC_DELAY(e: int, sp: fx) {
    wait(e);
    step_speed(0fx, 1);
    wait(60);
    step_speed(sp, 1);
}

// BossCard6_at etOn: mode 3 fixed 4-way ring (alpha + i*90deg).
// Negative sh_dist is the ANIM birth branch displacement position -= 4*velocity.
sub gc_emit(dir: angle, v: fx) {
    sh_angle(0, dir, 0deg);
    sh_speed(0, v, 0fx);
    sh_dist(0, -4fx * v);
    sh_fire(0);
}

// One BossCard6_at call: forward G=0..(A-1)/A with C+F, then G=1..1/A with C-F.
// F = atan(G), speed = 1/cos(F); both halves are the two sides of a square edge.
sub gc_volley(base: angle, e: int, color: int, steps: int, sp: fx) {
    sh_reset(0);
    sh_sprite(0, TH17_SHARD, color);
    sh_ring(0, 1);
    sh_aim(0, 0);
    sh_count(0, 4, 1);
    sh_xform(0, GC_DELAY(e, sp));
    var inv: fx = 1fx / (steps as fx);
    var g: fx = 0fx;
    for i in 0..steps {
        var f: angle = atan2(g, 1fx);
        gc_emit(base + f, 1fx / cos(f));
        g = g + inv;
    }
    for j in 0..steps {
        var f2: angle = atan2(g, 1fx);
        gc_emit(base - f2, 1fx / cos(f2));
        g = g - inv;
    }
}

async sub gc_pattern() {
    move_to(60, 0fx, 144fx, EASE_QUAD_OUT); // movePosTime(60, 4, 0, 144)
    wait(60);                                // source +60 marker (anm omitted)
    wait(60);                                // source +120 marker (anm omitted)
    wait(20);

    var rank: int = global(GVAR_RANK);
    var sp: fx = 2fx;                        // STEP resume speed: E/N 2.0
    if rank == RANK_HARD { sp = 2.5fx; }
    if rank >= RANK_LUNATIC { sp = 3fx; }

    // First round: colors 6/6/13/13, arc steps 3/6/6/6, phase gap 120/60/50/40.
    var a1: int = 6;
    if rank == RANK_EASY { a1 = 3; }
    var c1: int = 13;
    if rank <= RANK_NORMAL { c1 = 6; }
    var w1: int = 60;
    if rank == RANK_EASY { w1 = 120; }
    if rank == RANK_HARD { w1 = 50; }
    if rank >= RANK_LUNATIC { w1 = 40; }

    var base: angle = aim_player();
    var rot: angle = 0deg;
    for k1 in 0..10 {
        gc_volley(base - rot, 100 - 10 * k1, c1, a1, sp);
        rot = rot + 10deg;
        wait(10);
    }
    wait(w1);

    // Loop rounds: alternate rotation and two parameter sets.
    var a2: int = 6;                         // arc steps 3/6/8/9
    if rank == RANK_EASY { a2 = 3; }
    if rank == RANK_HARD { a2 = 8; }
    if rank >= RANK_LUNATIC { a2 = 9; }
    var c2: int = 6;                         // colors 6/6/2/2
    if rank >= RANK_HARD { c2 = 2; }
    var a3: int = 6;                         // arc steps 3/6/6/6
    if rank == RANK_EASY { a3 = 3; }
    var c3: int = 13;                        // colors 6/6/13/13
    if rank <= RANK_NORMAL { c3 = 6; }
    var w2: int = 120;                       // phase gap 180/120/100/100
    if rank == RANK_EASY { w2 = 180; }
    if rank >= RANK_HARD { w2 = 100; }

    loop {
        base = aim_player();
        rot = 0deg;
        for k2 in 0..10 {
            gc_volley(base - rot, 100 - 10 * k2, c2, a2, sp);
            rot = rot + 10deg;
            wait(10);
        }
        wait(w2);

        base = aim_player();
        rot = 0deg;
        for k3 in 0..10 {
            gc_volley(base + rot, 100 - 10 * k3, c3, a3, sp);
            rot = rot + 10deg;
            wait(10);
        }
        // Source wait(0) before looping back to the C- round.
    }
}

async sub boss_main() {
    set_hurtbox(20fx);                       // Boss setHurtbox(40,40) -> r20
    set_hitbox(24fx);                        // Boss setHitbox(48,48) -> r24
    set_invuln(65535);
    wait(OPENING_BUFFER);                    // practice buffer: no damage
    set_invuln(180);                         // Boss6 setInvuln(180)
    move_to(90, 0fx, 128fx, EASE_QUAD_IN_OUT); // movePosTime(90,9,0,128), start==target
    wait(120);                               // Boss6 wait(120); dialog omitted
    set_invuln(40);                          // Boss6 setInvuln(40)
    wait(40);
    spell_begin(0, SPELL_GC, gc_pattern, ORIGINAL_TIME_LIMIT, 0, 0, 0);
    wait_spell();
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0fx, 128fx, 35000, 0, 0, 1, boss_main);
    loop { wait(600); }
}
