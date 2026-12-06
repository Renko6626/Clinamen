// TH17 v1.00b Stage 5 final boss card (BossCard4 「無尽兵団」).
// Source: st05bs.ecl.txt:416-454 (Boss4 entry), 1272-1397 (BossCard4),
// 558-695 (archer BossCard1_AtEt / _at / death), 824-998 (swordsman BossCard2_*),
// 1142-1228 (cavalry BossCard3_AtEt / _at).
//
// Entry baseline (0,128). Body hurtbox 40x40 / body hitbox 48x48 -> half-side 20 / 24.
// Source spell 3000 display HP -> 21000 target equivalent (no spell scaling in target;
// the entry lifeSet(3000) is folded into the spawn HP). TIME_LIMIT 3880 =
// 120 practice buffer + 160 source prelude + source 3600 spell window; BossCard4's own
// 60+60 intro runs inside that window (archers/swordsmen appear there, t=120).
//
// Omitted per approved policy: animal-spirit system, dialog/story, anm/playSound/fog,
// timerReset/setInterrupt/stars/lifeMarker/$CAPTURE, enemy drop bookkeeping and the
// end-of-segment BossDead presentation. Bullet EX ANIM keeps only its 4-frame birth
// back-off (position -= 4 * initial velocity); its animation wait/delay is omitted.

const TIME_LIMIT: int = 3880;
const OPENING_BUFFER: int = 120;

// TH17 logical shapes (transcribe/th17/touhou-bullets.ecl); source color passed raw.
const TH17_ARROW: int = 848;     // source etSprite type 31, archer
const TH17_DAGGER: int = 688;    // source etSprite type 21, swordsman
const TH17_ARROWHEAD: int = 544; // source etSprite type 12, cavalry

// Source $GI0/$GI1 death bits (boss-local in the original; one boss per card).
const GVAR_GI0: int = 16;
const GVAR_GI1: int = 17;

// Source angles in BAM.
const BAM_UP: int = 49152;   // 3*pi/2 == -pi/2
const BAM_DOWN: int = 16384; // pi/2

// ---------------------------------------------------------------- archers
// BossCard1_AtEt: static pair at (-128,32)/(128,32), HP 7000, I0 = 1 / 2.
// Cycle: aimed volley (color 3), wait 50, fixed down volley (color 1), wait 50.
async sub archer_main() {
    set_hurtbox(24fx); // source setHurtbox(48,48) half-side
    set_hitbox(18fx);  // source setHitbox(36,36) half-side
    wait(80);
    loop {
        archer_volley(3, aim_player() as int);
        wait(50);
        archer_volley(1, BAM_DOWN);
        wait(50);
    }
}

// BossCard1_at: mode-1 fan, `ways` x 1 layer, step delta, speed by rank; 10 rounds
// 3 frames apart. etOffsetRad(F,-160) plus etDist(160) along each bullet, minus the
// ANIM back-off (4*speed along the bullet) gives spawn = owner + (-160 along F) +
// (160 - 4v) along the bullet.
sub archer_volley(color: int, base: int) {
    var rank: int = global(GVAR_RANK);
    var ways: int = 5;
    var delta: int = 1820;  // 10deg
    var spd: fx = 2.5fx;
    if rank == RANK_EASY { ways = 3; delta = 3277; spd = 2fx; }
    else if rank == RANK_HARD { spd = 3.2fx; }
    else if rank == RANK_LUNATIC { spd = 4fx; }
    var a0: angle = base as angle;
    sh_reset(0);
    sh_sprite(0, TH17_ARROW, color);
    sh_ring(0, 0);
    sh_aim(0, 0);
    sh_count(0, ways, 1);
    sh_angle(0, a0, delta as angle);
    sh_speed(0, spd, 0fx);
    sh_offset(0, 0fx - 160fx * cos(a0), 0fx - 160fx * sin(a0));
    sh_dist(0, 160fx - spd * 4fx);
    for i in 0..10 {
        sh_fire(0);
        wait(3);
    }
}

// ---------------------------------------------------------------- swordsmen
// BossCard2_AtEt: pair relative to the boss at (-160,-50)/(160,-50), HP 1400.
// Each cycle: move at 2.2 toward the player, quad-out to 0 over 100 frames (non-blocking),
// mode-1 single shot (color 3), wait 50, mode-3 ring (color 1), wait 50.
async sub swordsman_main() {
    set_hurtbox(24fx);
    set_hitbox(18fx);
    wait(80);
    loop {
        var ang: angle = aim_player();
        move_vel(0, ang, 2.2fx, EASE_LINEAR);
        move_vel(100, ang, 0fx, EASE_QUAD_OUT);
        swordsman_shot(ang);
        wait(50);
        swordsman_ring();
        wait(50);
    }
}

// BossCard2_at: one mode-1 shot per round, 3 frames apart; speed by rank. The enemy is
// still decelerating during the volley, so each shot uses its position at that frame.
sub swordsman_shot(ang: angle) {
    var rank: int = global(GVAR_RANK);
    var spd: fx = 3fx;
    var j: int = 10;
    if rank == RANK_EASY { spd = 2fx; j = 5; }
    else if rank == RANK_HARD { spd = 4fx; j = 15; }
    else if rank == RANK_LUNATIC { spd = 4.5fx; j = 20; }
    var back: fx = spd * 4;
    for i in 0..j {
        _ = fire(TH17_DAGGER, 3, $self_x - back * cos(ang), $self_y - back * sin(ang),
                 spd, ang, none, none);
        wait(3);
    }
}

// BossCard2_at3: mode-3 ring, one bullet per frame from a random start angle, 2*pi/J apart.
sub swordsman_ring() {
    var rank: int = global(GVAR_RANK);
    var spd: fx = 1.5fx;
    var j: int = 20;
    if rank == RANK_EASY { j = 10; }
    else if rank == RANK_HARD { spd = 2fx; j = 25; }
    else if rank == RANK_LUNATIC { spd = 2.5fx; j = 30; }
    var start: int = rand(65536);
    for i in 0..j {
        var a: angle = (start + (i * 65536) / j) as angle;
        _ = fire(TH17_DAGGER, 1, $self_x - spd * cos(a) * 4, $self_y - spd * sin(a) * 4,
                 spd, a, none, none);
        wait(1);
    }
}

// ---------------------------------------------------------------- cavalry
// ACCEL type 4: 300 frames of a fixed vector 0.01/0.012 at pi/2 (down).
xformdef CAV_ACCEL(g: fx) {
    @300 set_gravity(0fx, g);
    set_gravity(0fx, 0fx);
}

// BossCard3_AtEt: absolute spawn, HP 1500; speed 0 -> 7 down over 400 frames (quad-in),
// then a volley every 50 frames. No death callback.
async sub cavalry_main() {
    set_hurtbox(15fx); // source setHurtbox(30,30)
    set_hitbox(24fx);  // source setHitbox(48,48)
    move_vel(0, BAM_DOWN as angle, 0fx, EASE_LINEAR);
    move_vel(400, BAM_DOWN as angle, 7fx, EASE_QUAD_IN);
    wait(80);
    loop {
        cavalry_volley();
        wait(50);
    }
}

// BossCard3_at: mode-1 fan around -pi/2, step 50deg, speed 1, base rotated by +/-1deg
// per volley; first batch 2/2/4/4 ways 5/10/5/5 times, second 2/2/2/4 ways 0/0/5/5
// times, 3 frames apart.
sub cavalry_volley() {
    var rank: int = global(GVAR_RANK);
    var n1: int = 2;
    var j1: int = 10;
    var n2: int = 2;
    var k2: int = 0;
    var g: fx = 0.01fx;
    if rank == RANK_EASY { j1 = 5; }
    else if rank == RANK_HARD { n1 = 4; j1 = 5; k2 = 5; g = 0.012fx; }
    else if rank == RANK_LUNATIC { n1 = 4; j1 = 5; n2 = 4; k2 = 5; g = 0.012fx; }
    for i in 0..j1 {
        cavalry_fan(n1, BAM_UP + (rand(65536) - 32768) * 182 / 32768, g);
        wait(3);
    }
    for m in 0..k2 {
        cavalry_fan(n2, BAM_UP + (rand(65536) - 32768) * 182 / 32768, g);
        wait(3);
    }
}

sub cavalry_fan(n: int, base: int, g: fx) {
    var delta: int = 9102; // 50deg
    for i in 0..n {
        // Source odd-N fan 0,-d,+d,-2d,+2d...; even N sits half a step off centre.
        var off: int = ((i + 1) / 2) * delta;
        if n % 2 == 0 { off = (i / 2) * delta + delta / 2; }
        if i % 2 != 0 { off = 0 - off; }
        var a: angle = (base + off) as angle;
        _ = fire(TH17_ARROWHEAD, 13, $self_x - cos(a) * 4fx, $self_y - sin(a) * 4fx,
                 1fx, a, CAV_ACCEL(g), none);
    }
}

// ---------------------------------------------------------------- death bits
// Source death callbacks set GI0 for I0==1, GI1 for I0==2 (other I0 values set none).
// The watcher is owned by the boss, so it outlives the watched enemy by a frame.
// A natural off-screen reclamation must not count as a kill: the last seen position
// is inside the field for a real kill, at the edge for an exit.
async sub watch_death(h: int, gi: int) {
    var lx: fx = 0fx;
    var ly: fx = 0fx;
    var live: int = 1;
    while live == 1 {
        wait(1);
        if enemy_alive(h) == 1 {
            lx = enemy_x(h);
            ly = enemy_y(h);
        } else {
            live = 0;
        }
    }
    if lx > -184fx && lx < 184fx && ly > 8fx && ly < 440fx {
        if gi == 1 { set_global(GVAR_GI0, 1); }
        else { set_global(GVAR_GI1, 1); }
    }
}

sub spawn_swordsmen(i0: int) {
    var h1: int = spawn_enemy($self_x - 160fx, $self_y - 50fx, 1400, 0, 0, 0, swordsman_main);
    var h2: int = spawn_enemy($self_x + 160fx, $self_y - 50fx, 1400, 0, 0, 0, swordsman_main);
    if i0 == 1 {
        spawn watch_death(h1, 1);
        spawn watch_death(h2, 1);
    } else if i0 == 2 {
        spawn watch_death(h1, 2);
        spawn watch_death(h2, 2);
    }
}

// One cavalry row: `count` enemies from x0 to x1, y fixed, one per wait frames.
sub cavalry_row(x0: fx, y: fx, dir: int) {
    var rank: int = global(GVAR_RANK);
    var count: int = 4;
    var cwait: int = 45;
    if rank >= RANK_NORMAL { count = 6; cwait = 30; }
    var step: fx = 340fx / (count - 1);
    var x: fx = x0;
    for i in 0..count {
        _ = spawn_enemy(x, y, 1500, 0, 0, 0, cavalry_main);
        x = x + step * (dir as fx);
        wait(cwait);
    }
}

// ---------------------------------------------------------------- segment
// BossCard4 body. t = 0 at spell declaration; source Boss4 wait(160) before it.
async sub pattern() {
    // The pattern task starts one frame after the segment's first frame, so 119 + that
    // frame is the 120-frame practice buffer measured from the open.
    wait(OPENING_BUFFER - 1);
    set_invuln(180);            // source setInvuln(180); 20 left at the source declaration
    wait(160);                  // source Boss4 wait(160)
    move_to(60, 0fx, 144fx, EASE_QUAD_OUT); // source movePosTime(60,4,0,144)
    wait(60);
    wait(60);                   // source +60/+60 ANM intro (presentation kept as waits)
    set_global(GVAR_GI0, 0);
    set_global(GVAR_GI1, 0);
    var a1: int = spawn_enemy(-128fx, 32fx, 7000, 0, 0, 0, archer_main);
    spawn watch_death(a1, 1);
    var a2: int = spawn_enemy(128fx, 32fx, 7000, 0, 0, 0, archer_main);
    spawn watch_death(a2, 2);
    var i0: int = 60; // source $I0 = 60; $I1 = 1 after the first archer pair
    loop {
        spawn_swordsmen(i0);
        wait(200);
        cavalry_row(-170fx, 80fx, 1);
        wait(300);
        if global(GVAR_GI0) != 0 {
            i0 = 1;
            var r1: int = spawn_enemy(-128fx, 32fx, 7000, 0, 0, 0, archer_main);
            spawn watch_death(r1, 1);
            set_global(GVAR_GI0, 0);
        }
        if global(GVAR_GI1) != 0 {
            i0 = 2;
            var r2: int = spawn_enemy(128fx, 32fx, 7000, 0, 0, 0, archer_main);
            spawn watch_death(r2, 2);
            set_global(GVAR_GI1, 0);
        }
        spawn_swordsmen(i0);
        wait(200);
        cavalry_row(170fx, 40fx, -1);
        wait(300);
        if global(GVAR_GI0) != 0 {
            i0 = 1;
            var r3: int = spawn_enemy(-128fx, 32fx, 7000, 0, 0, 0, archer_main);
            spawn watch_death(r3, 1);
            set_global(GVAR_GI0, 0);
        }
        if global(GVAR_GI1) != 0 {
            i0 = 2;
            var r4: int = spawn_enemy(128fx, 32fx, 7000, 0, 0, 0, archer_main);
            spawn watch_death(r4, 2);
            set_global(GVAR_GI1, 0);
        }
    }
}

async sub boss_main() {
    set_hurtbox(20fx); // source setHurtbox(40,40) half-side
    set_hitbox(24fx);  // source setHitbox(48,48) half-side
    set_invuln(OPENING_BUFFER + 1); // engine covers F..F+N-2; 120 immune frames from F
    spell_begin(0, 56, pattern, TIME_LIMIT, 0, 0, 0);
    wait_spell();
    kill_all_enemies(KILL_SILENT);
    move_vel(0, 0deg, 0fx, EASE_LINEAR);
    loop { wait(1); }
}

sub main() {
    // Source BossDead's enmKillAll is the segment boundary, not an attack: clear the
    // familiars silently once the boss is gone (HP path included) without kill callbacks.
    var boss: int = spawn_enemy(0fx, 128fx, 21000, 0, 0, 0, boss_main);
    while enemy_alive(boss) == 1 { wait(1); }
    kill_all_enemies(KILL_SILENT);
    loop { wait(600); }
}
