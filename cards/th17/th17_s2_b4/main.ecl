// TH17 v1.00b st02bs::BossCard2 (溺符「三途の淪溺」).
// Source: st02bs.ecl.txt:484-541 (entry), 543-578 (BossCard2_at2a), 580-624 (BossCard2_at2b).
// Practice entry baseline (0,128); source display HP 2200 x7 = 15400, threshold 0.
// Source window 2400 frames runs after the 120-frame practice buffer -> TIME_LIMIT 2520.
const TIME_LIMIT: int = 2520;
const OPENING_BUFFER: int = 120;
const SPELL_ID: int = 12;

// BossCard2_at2b EX chain (types 2/2097152/4194304/2097152 on both shooters, async=0 serial):
// VELTIME 60 3->1.0, then SIZE 60 1->2, then VELTIME 60 1->0.45. Both source bullets are
// real type-33 (radius 12) and type-19 (radius 8.5) ordinary bullets; SIZE scales the
// actual hit radius of each. ANIM a=1 keeps only its 4-frame back-off (handled at spawn).
xformdef PAIR_MOTION {
    @60 step_speed(1fx, 60 + 65536 * EASE_LINEAR);
    @60 size_over(1fx, 2fx, 60, EASE_LINEAR);
    step_speed(0.45fx, 60 + 65536 * EASE_LINEAR);
}

// BossCard2_at2a: etAim(0,3) fixed-angle ring with count 1; etSprite type8/color6;
// etAngle pi/2 + RANDF2*10deg; etSpeed 2.0; etOffsetAbs(RANDF2*180, 0).
// ANIM a=1 back-off = 4*2 = 8px opposite the shot angle.
async sub at2a() {
    var rank: int = global(GVAR_RANK);
    var gap: int = 10;
    if rank >= RANK_HARD { gap = 8; }
    if rank >= RANK_LUNATIC { gap = 3; }
    loop {
        var jit: int = ((rand(65536) - 32768) * 1820) / 32768;
        var a: angle = (16384 + jit) as angle;
        var ox: fx = (((rand(65536) - 32768) * 180) / 32768) as fx;
        _ = fire(TH17_RICE, 6, ox - 8fx * cos(a), 0fx - 8fx * sin(a), 2fx, a, none, none);
        wait(gap);
    }
}

// BossCard2_at2b: etAim(0) aimed fan, delta 30deg; diffI($B) = 1/1/3/3 ways (E/N/H/L).
// Shooter 1 is type33/color2, shooter 2 type19/color1, both speed 3.0 and the same
// pair position/angle/speed; creation order is all shooter-1 bullets, then shooter-2.
async sub at2b() {
    var rank: int = global(GVAR_RANK);
    var n: int = 1;
    var gap: int = 200;
    if rank >= RANK_NORMAL { gap = 60; }
    if rank >= RANK_HARD { n = 3; }
    loop {
        var aim: angle = aim_player();
        var i: int = 0;
        while i < n {
            var off: int = ((i + 1) / 2) * 5461;
            if i % 2 != 0 { off = -off; }
            var a: angle = (aim as int + off) as angle;
            _ = fire(TH17_GLOW_BALL, 2, $self_x - 12fx * cos(a), $self_y - 12fx * sin(a),
                     3fx, a, PAIR_MOTION, none);
            i = i + 1;
        }
        i = 0;
        while i < n {
            var off2: int = ((i + 1) / 2) * 5461;
            if i % 2 != 0 { off2 = -off2; }
            var a2: angle = (aim as int + off2) as angle;
            _ = fire(TH17_BIG_BALL2, 1, $self_x - 12fx * cos(a2), $self_y - 12fx * sin(a2),
                     3fx, a2, PAIR_MOTION, none);
            i = i + 1;
        }
        wait(gap);
    }
}

// BossCard2_444: movePosTime(60, mode4) recenter to (0,128); +90 intro then both async
// attacks start. Body cycle: wait(200) -> moveRand(60,4,1.0) -> wait(60).
async sub pattern() {
    wait(OPENING_BUFFER);
    move_to(60, 0fx, 128fx, EASE_QUAD_OUT);
    wait(90);
    spawn at2a();
    spawn at2b();
    loop {
        wait(200);
        card_move_rand();
        card_wait(60);
    }
}

async sub boss_main() {
    set_invuln(OPENING_BUFFER);
    set_hitbox(24fx);   // source setHitbox(48,48) -> ordinary circle half-side
    set_hurtbox(20fx);  // source setHurtbox(40,40) -> half-side
    spell_begin(0, SPELL_ID, pattern, TIME_LIMIT, 0, 0, 0);
    wait_spell();
    move_vel(0, 0deg, 0fx, EASE_LINEAR);
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0fx, 128fx, 15400, 0, 0, 0, boss_main);
    loop { wait(600); }
}
