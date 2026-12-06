// TH17 v1.00b Stage 4 midboss non-spell: st04mbs.ecl MBoss / MBoss1 / MBoss1_at.
// Sources: st04.ecl.txt:1917-1925 (creation), st04mbs.ecl.txt:6-40 (entry/clock/end),
// 42-58 (MBoss1), 60-109 (MBoss1_at).
// The real MBoss carries HP, boxes and the phase. A 120-frame practice buffer
// precedes the source entry clock, so the source 2160-frame timeout becomes 2280.

const TIME_LIMIT: int = 2280;       // 2160 native timeout + 120 practice buffer
const OPENING_BUFFER: int = 120;

// MBoss1_at: etSprite(0, 10, $A) -> type 10 shard (base r=2.4), colours 10 / 13.
const SHARD_SHAPE: int = TH17_SHARD;

// MBoss1_at per-round base spin: B += D*sign, D starts at 3.883222 rad
// (40503.47 BAM) and grows 0.000175 rad (1.8253 BAM) per round. Whole BAM part
// stays in int; the accumulated fraction is carried in fx so 200 rounds do not
// drift by a whole degree.
const RING_SPIN0_INT: int = 40503;
const RING_SPIN0_FRAC: fx = 0.4751fx;
const RING_SPIN_STEP: fx = 1.8253fx;

// MBoss1_at EX chain: ANIM(a=1) -> SPEEDUP (visual, omitted) -> WAIT(10) ->
// VELTIME(a=120, r=3/3/3/4.5, s=-999999 keeps the fired angle). ANIM's reverse
// (position -= 4*speed along the bullet angle, speed 0.5 -> 2 px) is sh_dist(-2).
xformdef SHARD_RAMP(target: fx) {
    wait(10);
    step_speed(target, 120 + 65536 * EASE_LINEAR);
}

sub main() {
    // st04mbs.ecl.txt:8-27 entry: setBoss(0), lifeSet(20000), threshold marker 0,
    // 2160-frame timeout; movePos(-192,-64) fixes the named entrance position.
    _ = spawn_enemy(-192.0fx, -64.0fx, 20000, 0, 0, 0, mboss_main);
    loop { wait(600); }
}

async sub mboss_main() {
    // st04mbs.ecl.txt:21-22 setHurtbox(48,48) / setHitbox(40,40) -> half-side radii.
    set_hurtbox(24fx);
    set_hitbox(20fx);
    // Practice buffer only; the source entry adds no invulnerability.
    set_invuln(OPENING_BUFFER);
    phase_begin(0, mboss_attack, TIME_LIMIT, 0);
    wait_spell();
}

async sub mboss_attack() {
    wait(OPENING_BUFFER);
    // st04mbs.ecl.txt:28-30 movePos(-192,-64); movePosTime(100, 4, 0, 128);
    // wait(40). Mode 4 = quadratic out.
    move_to(0, -192.0fx, -64.0fx, EASE_LINEAR);
    move_to(100, 0.0fx, 128.0fx, EASE_QUAD_OUT);
    wait(40);
    // moveLimit(0,128,280,256) is installed from here; mv_step clamps every
    // moveRand tick. dialogWait() omitted; MBoss1: EffChargePoint3 is animation/
    // sound, then wait(80).
    wait(80);
    // MBoss1 loop (st04mbs.ecl.txt:50-55): the two MBoss1_at calls have no async
    // marker. Colour 10 ring runs its full 200 frames, then colour 13 its own
    // 200 frames, then moveRand(60,4,0.7) is non-blocking under wait(120).
    // Group period 200 + 200 + 120 = 520 frames.
    loop {
        shard_ring(10, 28672bam, 1);   // B0 = 2.7488935 rad, sign +1
        shard_ring(13, 4096bam, -1);   // B0 = 0.3926991 rad, sign -1
        mv_begin();
        mv_wait(120);
    }
}

// MBoss1_at (st04mbs.ecl.txt:60-109): fixed-angle ring (etAim mode 3), one
// 10-degree layer only (etAngle second arg unused at M=1), ways 3/3/6/6 and
// VELTIME target 3/3/3/4.5. Easy alone has the E%3 gate; the base angle still
// advances on skipped rounds.
sub shard_ring(color: int, init_base: angle, sign: int) {
    var rank: int = global(GVAR_RANK);
    var ways: int = 3;
    var target: fx = 3fx;
    if rank >= RANK_HARD { ways = 6; }
    if rank == RANK_LUNATIC { target = 4.5fx; }
    var easy: int = 0;
    if rank == RANK_EASY { easy = 1; }

    sh_reset(0);
    sh_sprite(0, SHARD_SHAPE, color);
    sh_ring(0, 1);
    sh_aim(0, 0);
    sh_count(0, ways, 1);
    sh_speed(0, 0.5fx, 0fx);
    sh_dist(0, -2fx);
    sh_xform(0, SHARD_RAMP(target));

    var b: angle = init_base;
    var spin: int = RING_SPIN0_INT;
    var dfrac: fx = RING_SPIN0_FRAC;
    var bfrac: fx = 0fx;
    for e in 0..200 {
        if easy == 0 || e % 3 == 0 {
            sh_angle(0, b, 0deg);
            sh_fire(0);
        }
        // B += D*sign, D = spin + dfrac; carry both fractions into B.
        var nf: fx = bfrac + dfrac;
        var whole: int = spin + (nf as int);
        if sign > 0 { b = b + (whole as angle); } else { b = b - (whole as angle); }
        bfrac = nf - ((nf as int) as fx);
        dfrac = dfrac + RING_SPIN_STEP;
        spin = spin + (dfrac as int);
        dfrac = dfrac - (((dfrac as int) as fx));
        wait(1);
    }
}

// --- Source moveRand(60, 4, 0.7) under moveLimit(0, 128, 280, 256) ----------
// Non-blocking: direction sampled once from the live position and player x,
// speed 0.7 -> 0 over 60 ticks; position clamped each tick (no bounce).
// Owner slots: int0 = step count, fx0/fx1 = logical direction.

sub mv_step() {
    var k: int = self_int(0) + 1;
    set_self_int(0, k);
    var speed: fx = 0fx;
    if k < 60 { speed = ((60 - k) as fx) * 0.7fx / 60fx; }
    var nx: fx = $self_x + self_fx(0) * speed;
    var ny: fx = $self_y + self_fx(1) * speed;
    if nx < -140.0fx { nx = -140.0fx; }
    if nx > 140.0fx { nx = 140.0fx; }
    if ny < 0.0fx { ny = 0.0fx; }
    if ny > 256.0fx { ny = 256.0fx; }
    move_vel_xy(0, nx - $self_x, ny - $self_y, EASE_LINEAR);
}

sub mv_begin() {
    var r: int = rand(65536) - 32768;
    var a: int = r / 3;
    if $self_x < -70.0fx {
        a = r / 3;
    } else if $self_x > 70.0fx {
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
    if $self_y < 64.0fx {
        if a < 0 { a = -a; }
    } else if $self_y > 192.0fx {
        if a < 0 { a = -a; }
        a = -a;
    }
    // Native +/-pi/2 guard, epsilon 0.05 rad (~522 BAM) around +/-16384 BAM.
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
