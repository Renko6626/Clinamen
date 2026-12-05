// TH17 v1.00b stage 3 midboss non-spell (st03mbs.ecl MBoss / MBoss1 /
// MBoss1_at / MBoss1_at2).
// Source: st03.ecl.txt:1622-1629 (creation), st03mbs.ecl.txt:6-158.
// Practice shell: the real MBoss carries HP, hurtbox/hitbox and the phase.
// A 120-frame opening buffer sits inside the phase clock; source attack time 0
// starts after it. No extra invulnerability follows the buffer.

const TIME_LIMIT: int = 2280;       // 120 buffer + source 2160
const OPENING_BUFFER: int = 120;

const TH17_RICE: int = 480;         // etSprite(0, 8, color): type 8 rice, r=2.4
const TH17_BALL2: int = 432;        // etSprite(1, 5, 15): type 5, r=4

// Source moveLimit(0, 128, 280, 256): hard clamp is centre +/- half size;
// the moveRand direction inner region is centre +/- a quarter size.
const LIM_X_IN: int = 70;           // 280 / 4
const LIM_Y0_IN: int = 64;          // 128 - 256 / 4
const LIM_Y1_IN: int = 192;         // 128 + 256 / 4

// Source MBoss1_at: etEx ANIM reverse 4 frames => spawn offset -4*speed along
// the bullet's own angle. The WAIT EX (index 2) is rewritten per round to
// D = 10 + 2*j; after it the VELTIME ramps 0.5 -> 3 over 120 frames.
xformdef FAN_WAIT(d: int) {
    wait(d);
    step_speed(3fx, 120 + 65536 * EASE_LINEAR);
}

// Source MBoss1_at2: ANIM reverse 4 frames at speed 3 (handled by sh_dist),
// then VELTIME 3 -> target speed over 70 frames along the current angle.
xformdef RING_RAMP(target: fx) {
    step_speed(target, 70 + 65536 * EASE_LINEAR);
}

sub main() {
    // st03.ecl.txt:1627 enmCreateA("MBoss", -192, -32, ...); entry lifeSet(20000).
    _ = spawn_enemy(-192.0fx, -32.0fx, 20000, 0, 0, 0, mboss_main);
    loop { wait(600); }
}

async sub mboss_main() {
    // st03mbs.ecl.txt:21-22 setHurtbox(48,48) / setHitbox(40,40) -> radii 24 / 20.
    set_hurtbox(24fx);
    set_hitbox(20fx);
    // Practice opening buffer only; flagSet(76) carries no damage-forbid bit and
    // the source sets no extra invulnerability.
    set_invuln(OPENING_BUFFER);
    phase_begin(0, mboss_attack, TIME_LIMIT, 0);
    wait_spell();
}

async sub mboss_attack() {
    var rank: int = global(GVAR_RANK);
    // etCount / etAngle way counts and per-way spacing by rank.
    var ways: int = 3;
    var step: angle = 18deg;
    // MBoss1_at2 ring size, wave count, wave interval, VELTIME target speed.
    var waves: int = 4;
    var interval: int = 40;
    var target: fx = 0.5fx;
    if rank == RANK_NORMAL {
        step = 9deg;
    } else if rank == RANK_HARD {
        ways = 5; step = 9deg;
        waves = 5; interval = 30;
    } else if rank == RANK_LUNATIC {
        ways = 7; step = 9deg;
        waves = 7; interval = 25; target = 1.0fx;
    }

    wait(OPENING_BUFFER);

    // Source t=0: movePos(-192,-64); movePosTime(100, 4, 0, 128) non-blocking;
    // wait(40); moveLimit(0,128,280,256); dialogWait() omitted; MBoss1 wait(80).
    move_to(0, -192.0fx, -64.0fx, EASE_LINEAR);
    move_to(100, 0.0fx, 128.0fx, EASE_QUAD_OUT);
    wait(40);
    wait(80);

    // MBoss1: group = red fan (90) + blue fan (90) + async at2 + moveRand with
    // wait(120) overlapping it; 300-frame group period.
    loop {
        fan(13, 28672, -1, ways, step);   // 157.5deg base, -1350 BAM/round
        fan(2, 4096, 1, ways, step);      // 22.5deg base,  +1350 BAM/round
        spawn at2(waves, interval, target);
        mv_begin();
        mv_wait(120);
    }
}

// Source MBoss1_at: fixed fan, 30 configured rounds, one wait(3) per round.
// The per-round WAIT length and base angle advance even when Easy skips the
// shot (Easy fires only even rounds).
sub fan(color: int, init_bam: int, sign: int, ways: int, step: angle) {
    sh_reset(0);
    sh_sprite(0, TH17_RICE, color);
    sh_ring(0, 0);
    sh_aim(0, 0);
    sh_count(0, ways, 1);
    sh_speed(0, 0.5fx, 0fx);
    sh_dist(0, -2fx);
    var easy: int = 0;
    if global(GVAR_RANK) == RANK_EASY { easy = 1; }
    for e in 0..30 {
        var b: int = init_bam + sign * 1350 * e;
        if easy == 0 || e % 2 == 0 {
            sh_angle(0, b as angle, step);
            sh_xform(0, FAN_WAIT(10 + 2 * e));
            sh_fire(0);
        }
        wait(3);
    }
}

// Source MBoss1_at2: aimed ring, one wave every interval, waves times.
async sub at2(waves: int, interval: int, target: fx) {
    var ways: int = 14;
    var rank: int = global(GVAR_RANK);
    if rank == RANK_NORMAL {
        ways = 30;
    } else if rank >= RANK_HARD {
        ways = 40;
    }
    sh_reset(1);
    sh_sprite(1, TH17_BALL2, 15);
    sh_ring(1, 1);
    sh_aim(1, 1);
    sh_count(1, ways, 1);
    sh_speed(1, 3fx, 0fx);
    sh_dist(1, -12fx);
    sh_angle(1, 0deg, 0deg);
    sh_xform(1, RING_RAMP(target));
    for w in 0..waves {
        sh_fire(1);
        wait(interval);
    }
}

// --- Source moveRand(60, 4, 0.7) under moveLimit(0, 128, 280, 256) ----------
// Non-blocking: direction sampled once from the live position and player x,
// speed 0.7 -> 0 over 60 ticks (mode 4 does not override the linear speed
// slot), position clamped each tick (no bounce). Owner slots: int0 step count,
// fx0/fx1 logical direction. Only this card's attack task uses them.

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
