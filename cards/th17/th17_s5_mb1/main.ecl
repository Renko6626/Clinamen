// TH17 v1.00b Stage 5 midboss nonspell: st05mbs::MBoss / MBoss1 / MBoss1_at.
// Sources: st05.ecl.txt:1695-1705 (creation), st05mbs.ecl.txt:6-39 (entry/HUD/timeout),
// 41-59 (MBoss1 loop), 61-116 (MBoss1_at), 118-192 (segment end only).
// Real MBoss carries HP, hurtbox/hitbox, movement and firing. A 120-frame practice
// buffer precedes the source entry, so the source 1500-frame clock becomes TIME_LIMIT 1620.

const TIME_LIMIT: int = 1620;       // 1500 native timeout + 120 practice buffer
const OPENING_BUFFER: int = 120;

const TH17_ARROW: int = 848;        // etSprite type 31 TH17_ARROW (r=4), color 3
const BULLET_COLOR: int = 3;
const BASE_STEP_BAM: int = 780;     // pi/42 rad ~= 4.2857 deg per shot

// Source MBoss1_at uses etOffsetRad(base, -160) at the enemy, then etDist(160) plus
// the ANIM (a=1) 4-frame retreat along each bullet's own way angle, both at the
// round's initial speed. Target: sh_offset_rad(base, -160) plus
// sh_dist(160 - 4*speed), which keeps the per-way angle and per-round speed.
// The ACCEL EX (type 4, a=60, s=-999999 = own angle) starts after WAIT(35); the
// second shot of each pair replaces that ACCEL with WAIT(0) and keeps the speed.
xformdef ARROW_ACCEL(r: fx) {
    wait(35);
    set_accel(r);
    wait(60);
    set_accel(0fx);
}

// --- moveRand(200, 0, 0.3) under moveLimit(0, 128, 280, 256) -----------------
// Non-blocking ABS direction/motion setup: direction sampled once from the live
// position and player x, speed 0.3 -> 0 over 200 ticks, position clamped each
// tick (no bounce). Owner slots: int0 = step count, fx0/fx1 = logical unit dir.
sub mv_step() {
    var k: int = self_int(0) + 1;
    set_self_int(0, k);
    var speed: fx = 0fx;
    if k < 200 { speed = 0.3fx * ((200 - k) as fx) / 200fx; }
    var nx: fx = $self_x + self_fx(0) * speed;
    var ny: fx = $self_y + self_fx(1) * speed;
    if nx < -140fx { nx = -140fx; }
    if nx > 140fx { nx = 140fx; }
    if ny < 0fx { ny = 0fx; }
    if ny > 256fx { ny = 256fx; }
    move_vel_xy(0, nx - $self_x, ny - $self_y, EASE_LINEAR);
}

sub mv_begin() {
    // Direction: signed pi*U with the source lateral/vertical branches; inner
    // region is centre +- quarter of the 280x256 moveLimit box (x +-70, y 64..192).
    var r: int = rand(65536) - 32768;
    var a: int = r / 3;
    if $self_x < -70fx {
        a = r / 3;
    } else if $self_x > 70fx {
        a = r / 3 + 32768;
        if a > 32768 { a = a - 65536; }
    } else {
        a = r / 4;
        var choose: int = rand(65536) % 3;
        if $player_x > $self_x {
            if choose == 0 { a = a + 32768; }
        } else {
            if choose != 0 { a = a + 32768; }
        }
    }
    if $self_y < 64fx {
        if a < 0 { a = -a; }
    } else if $self_y > 192fx {
        if a < 0 { a = -a; }
        a = -a;
    }
    // Native +/-pi/2 guard, epsilon 0.05 rad.
    if a > -16906 && a < -15862 {
        if a < -16384 { a = -16906; } else { a = -15862; }
    } else if a > 15862 && a < 16906 {
        if a < 16384 { a = 15862; } else { a = 16906; }
    }
    set_self_fx(0, cos(a as angle));
    set_self_fx(1, sin(a as angle));
    set_self_int(0, 0);
    mv_step();
}

sub mv_wait(frames: int) {
    for i in 0..frames {
        wait(1);
        mv_step();
    }
}

// MBoss1_at: synchronous 35-round fan, two shots per round 3 frames apart.
// Base angle advances by +-pi/42 after every shot; ways 2/5/7/8 by rank at a
// fixed 10-degree spacing; initial speed 2.0 drops 0.05 after round 21.
sub volley(b: angle, dir: int) {
    var e: angle = b;
    var step_bam: int = dir * BASE_STEP_BAM;
    var f: fx = 2fx;
    var ways: int = 2;
    if global(GVAR_RANK) == RANK_NORMAL { ways = 5; }
    if global(GVAR_RANK) == RANK_HARD { ways = 7; }
    if global(GVAR_RANK) == RANK_LUNATIC { ways = 8; }

    sh_reset(0);
    sh_sprite(0, TH17_ARROW, BULLET_COLOR);
    sh_ring(0, 0);                  // mode 1: fixed-direction fan (no re-aim)
    sh_aim(0, 0);
    sh_count(0, ways, 1);

    for round in 1..36 {
        // Source %H = %RANDF * -0.01 - 0.013, %RANDF in [0,1); one sample per round.
        var ru: int = rand(65536);
        var u: fx = (ru - 32768) as fx / 65536 + 0.5fx;
        var r: fx = -0.013fx - 0.01fx * u;
        if r * (-60fx) >= f { r = f / -61fx; }

        // First shot: ACCEL after WAIT(35).
        sh_offset_rad(0, e, -160fx);
        sh_angle(0, e, 10deg);
        sh_speed(0, f, 0fx);
        sh_dist(0, 160fx - 4fx * f);
        sh_xform(0, ARROW_ACCEL(r));
        sh_fire(0);
        mv_wait(3);
        e = e + (step_bam as angle);

        // Second shot: WAIT(0) replaces the ACCEL record, speed unchanged.
        sh_offset_rad(0, e, -160fx);
        sh_angle(0, e, 10deg);
        sh_speed(0, f, 0fx);
        sh_dist(0, 160fx - 4fx * f);
        sh_xform(0, none);
        sh_fire(0);
        mv_wait(3);
        e = e + (step_bam as angle);

        if round > 20 { f = f - 0.05fx; }
    }
}

async sub pattern() {
    wait(OPENING_BUFFER);
    // Source t0: movePos(-192,-64); movePosTime(100, 4, 0, 128) non-blocking.
    // Spawned at the movePos point, so only the timed move remains.
    move_to(100, 0fx, 128fx, EASE_QUAD_OUT);
    wait(40);                       // wait(40), then moveLimit(0,128,280,256)
    wait(80);                       // MBoss1 wait(80), then EffChargePoint3 (ANM only)
    wait(80);                       // MBoss1 wait(80) -> first shot at source t200
    loop {
        // moveRand -> left fan (base = player angle - pi/2, advancing +pi/42),
        // 210 frames, wait(30); then right fan (base = player angle + pi/2).
        mv_begin();
        volley(aim_player() - 90deg, 1);
        mv_wait(30);
        mv_begin();
        volley(aim_player() + 90deg, -1);
        mv_wait(30);
    }
}

async sub boss_main() {
    // MBoss entry: setHurtbox(48,48)/setHitbox(40,40) -> radii 24 / 20;
    // lifeSet(17000); setInterrupt(1, 0, 1500, "MBossDead") + setTimeout(1, ...).
    // flagSet(76) carries no damage-forbid bit, so only the practice buffer protects.
    set_hurtbox(24fx);
    set_hitbox(20fx);
    set_invuln(OPENING_BUFFER);
    phase_begin(0, pattern, TIME_LIMIT, 0);
    wait_spell();
    move_vel(0, 0deg, 0fx, EASE_LINEAR);
    loop { wait(1); }
}

sub main() {
    // st05.ecl.txt:1701 enmCreateA("MBoss", -192, -32, 40, ...); entry movePos(-192,-64)
    // and lifeSet(17000) apply before any player damage, so spawn directly there.
    _ = spawn_enemy(-192fx, -64fx, 17000, 0, 0, 0, boss_main);
    loop { wait(600); }
}
