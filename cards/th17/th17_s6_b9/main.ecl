// TH17 v1.00b Stage 6 · Boss5 (prelude) + BossCard5 「鬼形造形術」
// source: st06bs.ecl.txt:606–648 Boss5, 1744–1800 BossCard5,
//         1827–1880 BossCard5_at, 1882–1924 BossCard5_at2

const TIME_LIMIT: int = 3880;   // 120 practice buffer + 160 prelude + 3600 card timer
const SPELL_TIME: int = 3600;   // spell(76, 3600, ...) / setInterrupt slot0 time
const SPELL_ID: int = 76;
const TH17_SHARD: int = 512;    // source etSprite type 10, ANIM a=1 (4-frame back-off kept)

// BossCard5_at($A=1..4): one of the four independent stream contexts (source shooter slots 1..4).
// Per update the source stores F/G/I *before* stepping them, then etOn fires (K<L of each 15).
async sub stream(a: int) {
    // Accumulate half-degrees before converting to BAM. Rounding each increment
    // separately shifts the emitter by several degrees late in the spell.
    var k: int = 0;                        // $K shot gate
    var m: int = 0;                        // $M
    var l: int = 6;                        // diffI($L, 6, 10, 7, 9)
    var sp: fx = 1fx;                      // etSpeed first speed
    var odd: int = 0;                      // !HL wait($M % 2)
    var rk: int = global(GVAR_RANK);
    if rk == RANK_NORMAL { l = 10; }
    if rk == RANK_HARD { l = 7; sp = 1.2fx; odd = 1; }
    if rk == RANK_LUNATIC { l = 9; sp = 1.8fx; odd = 1; }
    loop {
        var f: angle = ((((a * 120 + m * 3) % 720) * 65536 + 360) / 720) as angle;
        var i: angle = (((m % 360) * 65536 + 180) / 360) as angle;
        var g: angle = (a * 16384) as angle - i;
        var rad: fx = 128fx * sin(i);
        var px: fx = $self_x + rad * cos(g);
        var py: fx = $self_y + rad * sin(g);
        if k < l {
            _ = fire(TH17_SHARD, 2,
                     px - 4fx * sp * cos(f), py - 4fx * sp * sin(f),
                     sp, f, none, none);
        }
        k = k + 1;
        if k >= 15 { k = 0; }
        if odd == 1 { wait(m % 2); } else { wait(1); }
        m = m + 1;
    }
}

// BossCard5_at2 ring: etAim(3) 8 ways, etAngle base = C±E, etSpeed |D/cos(E)|, D=1.
sub ring(base: angle, spd: fx) {
    sh_angle(0, base, 0deg);
    sh_speed(0, spd, 0fx);
    sh_dist(0, -4fx * spd);
    sh_fire(0);
}

// BossCard5_at2 loop body: two runs of A bullets, each an 8-way ring at C±E.
sub ring_wave(count: int) {
    sh_reset(0);
    sh_sprite(0, TH17_SHARD, 6);
    sh_ring(0, 1);
    sh_aim(0, 0);
    sh_count(0, 8, 1);
    var c: angle = aim_player();
    var f: fx = 0fx;
    var step: fx = 1fx / (count as fx);
    var e: angle = 0deg;
    var sp: fx = 1fx;
    for j in 0..count {
        e = atan2(0fx - f, -1fx);
        sp = 1fx / cos(e);
        if sp < 0fx { sp = 0fx - sp; }
        ring(c + e, sp);
        f = f + step;
    }
    for reverse_step in 0..count {
        e = atan2(0fx - f, -1fx);
        sp = 1fx / cos(e);
        if sp < 0fx { sp = 0fx - sp; }
        ring(c - e, sp);
        f = f - step;
    }
}

async sub card5_pattern() {
    var count: int = 3;   // at2([-1],...) E3 N8 H8 LO10
    var gap: int = 200;   // wait([-1]) E200 N200 H200 LO160
    var rk: int = global(GVAR_RANK);
    if rk == RANK_NORMAL { count = 8; }
    if rk == RANK_HARD { count = 8; }
    if rk == RANK_LUNATIC { count = 10; gap = 160; }
    move_to(60, 0fx, 144fx, EASE_QUAD_OUT);   // movePosTime(60, 4, 0, 144)
    wait(60);                                 // +60: anmPlay(1,73)
    wait(60);                                 // +120: anmPlay(1,88); four async slots
    spawn stream(1);
    wait(5);
    spawn stream(2);
    wait(5);
    spawn stream(3);
    wait(5);
    spawn stream(4);
    wait(400);                                // last slot + 400: main task joins the ring loop
    loop {
        ring_wave(count);
        wait(gap);
    }
}

async sub boss_main() {
    set_hurtbox(20fx);   // Boss setHurtbox(40,40) half-width
    set_hitbox(24fx);    // Boss setHitbox(48,48) half-width
    set_invuln(300);     // 120 practice buffer + Boss5 setInvuln(180); ~20 left at declaration
    wait(120);           // opening buffer: real boss exists but cannot lose HP
    move_to(90, 0fx, 128fx, EASE_QUAD_IN_OUT);   // movePosTime(90, 9, 0, 128); no displacement from (0,128)
    wait(160);                                   // Boss5 pre-timer cutscene
    spell_begin(0, SPELL_ID, card5_pattern, SPELL_TIME, 100000, 0, 0);
    wait_spell();
    loop { wait(1); }    // isolated card: no Boss6 follow-up
}

sub main() {
    // lifeSet(3500) at Boss5 entry: display HP 3500, spell-scale 24500.
    _ = spawn_enemy(0fx, 128fx, 24500, 0, 1000, 0, boss_main);
    loop { wait(600); }
}
