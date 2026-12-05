// TH17 v1.00b Stage 3 Boss3 (third nonspell), st03bs.ecl.txt:333-478.
// Entry HP 18700 with next threshold 2600 -> 16100 damageable in this card.

const TIME_LIMIT: int = 1920;
const OPENING_BUFFER: int = 120;

const MOVE_HALF_W: fx = 140.0fx;   // moveLimit(0,128,280,96): x in [-140,140]
const MOVE_MIN_Y: fx = 80.0fx;     // y in [80,176]
const MOVE_MAX_Y: fx = 176.0fx;
const INNER_W: fx = 70.0fx;        // direction pick uses center +/- w/4
const INNER_MIN_Y: fx = 104.0fx;
const INNER_MAX_Y: fx = 152.0fx;

const COLOR_BLUE: int = 2;
const COLOR_RED: int = 13;
const COLOR_AT2: int = 15;

// st03bs.ecl.txt:403-409: ANIM reverse 4*velocity at birth (kept), SPEEDUP omitted.
// WAIT record rewritten to D = 10+2j every round; VELTIME 120 from 0.5 to 3.0.
xformdef B3_WAIT(frames: int) {
    wait(frames);
    step_speed(3.0fx, 120 + 65536 * EASE_LINEAR);
}

// st03bs.ecl.txt:455-468: no WAIT; VELTIME 70 from 3.0 to rank target.
xformdef B3_AT2(target: fx) {
    step_speed(target, 70 + 65536 * EASE_LINEAR);
}

// st03bs.ecl.txt:393-434: fixed-angle fan, N paths, source order F(N,i).
// ANIM birth reverse = 4 * 0.5 = 2px opposite the bullet's own angle.
sub b3_fan(base: angle, step: angle, n: int, wait_frames: int, color: int) {
    for i in 0..n {
        var off: int = ((i + 1) / 2) * (step as int);
        if n % 2 == 0 {
            off = (i / 2) * (step as int) + (step as int) / 2;
        }
        if i % 2 != 0 { off = -off; }
        var a: angle = base + (off as angle);
        var x: fx = $self_x - 2.0fx * cos(a);
        var y: fx = $self_y - 2.0fx * sin(a);
        _ = fire(TH17_RICE, color, x, y, 0.5fx, a, B3_WAIT(wait_frames), none);
    }
}

// st03bs.ecl.txt:388-436: 30 rounds, base advances every round even when Easy skips.
sub b3_boss_at(color: int, base0: angle, dbase: angle) {
    var rank: int = global(GVAR_RANK);
    var paths: int = 4;
    if rank == 2 { paths = 5; }
    else if rank == 3 { paths = 7; }
    var step: angle = 9deg;
    if rank == 0 { step = 18deg; }
    var base: angle = base0;
    var d: int = 10;
    for j in 0..30 {
        // Easy: F is incremented before the gate, so odd j fires.
        if rank != 0 || ((j + 1) % 2 == 0) {
            b3_fan(base, step, paths, d, color);
        }
        base = base + dbase;
        d = d + 2;
        wait(3);
    }
}

async sub b3_blue() {
    b3_boss_at(COLOR_BLUE, 4096bam, 1350bam);
}

// st03bs.ecl.txt:440-477: aimed ring, one fresh RANDRAD per ring.
async sub b3_at2() {
    var rank: int = global(GVAR_RANK);
    var n: int = 8;
    if rank == 1 { n = 30; }
    else if rank >= 2 { n = 32; }
    var target: fx = 0.5fx;
    if rank >= 2 { target = 0.6fx; }
    for r in 0..6 {
        var ra: angle = (rand(65536) - 32768) as angle;
        var aim: angle = aim_player();
        for i in 0..n {
            var a: angle = aim + ra + (((i * 65536) / n) as angle);
            // ANIM reverse = 4 * 3.0 = 12px opposite the bullet's own angle.
            var x: fx = $self_x - 12.0fx * cos(a);
            var y: fx = $self_y - 12.0fx * sin(a);
            _ = fire(TH17_BALL2, COLOR_AT2, x, y, 3.0fx, a, B3_AT2(target), none);
        }
        wait(40);
    }
}

// 412 moveRand(60,4,0.7): one direction sample, speed 0.7*(1-k/60), per-tick limit.
sub b3_move_rand() {
    var r: int = rand(65536) - 32768;
    var a: int = r / 3;
    if $self_x < -INNER_W {
        a = r / 3;
    } else if $self_x > INNER_W {
        a = r / 3 + 32768;
        if a > 32768 { a = a - 65536; }
    } else {
        a = r / 4;
        var c: int = rand(65536) % 3;
        if $player_x > $self_x {
            if c == 0 { a = a + 32768; }
        } else {
            if c != 0 { a = a + 32768; }
        }
    }
    if $self_y < INNER_MIN_Y {
        if a < 0 { a = -a; }
    } else if $self_y > INNER_MAX_Y {
        if a < 0 { a = -a; }
        a = -a;
    }
    if a > -16906 && a < -15862 {
        if a < -16384 { a = -16906; } else { a = -15862; }
    } else if a > 15862 && a < 16906 {
        if a < 16384 { a = 15862; } else { a = 16906; }
    }
    set_self_fx(0, cos(a as angle));
    set_self_fx(1, sin(a as angle));
    set_self_int(0, 0);
    b3_move_step();
}

sub b3_move_step() {
    var k: int = self_int(0) + 1;
    set_self_int(0, k);
    var sp: fx = 0.0fx;
    if k < 60 {
        sp = (60 - k) as fx / 60 * 0.7fx;
    }
    var nx: fx = $self_x + self_fx(0) * sp;
    var ny: fx = $self_y + self_fx(1) * sp;
    if nx < -MOVE_HALF_W { nx = -MOVE_HALF_W; }
    if nx > MOVE_HALF_W { nx = MOVE_HALF_W; }
    if ny < MOVE_MIN_Y { ny = MOVE_MIN_Y; }
    if ny > MOVE_MAX_Y { ny = MOVE_MAX_Y; }
    move_vel_xy(0, nx - $self_x, ny - $self_y, EASE_LINEAR);
}

sub b3_move_wait(frames: int) {
    for i in 0..frames {
        wait(1);
        b3_move_step();
    }
}

// st03bs.ecl.txt:376-384: blue at 0, red at 60 (90 frames), at2 + moveRand, wait 100.
sub b3_group() {
    spawn b3_blue();
    wait(60);
    b3_boss_at(COLOR_RED, 28672bam, -1350bam);
    spawn b3_at2();
    b3_move_rand();
    b3_move_wait(60);
    wait(40);
}

// st03bs.ecl.txt:335-375: source setInvuln(120) after the practice buffer; 90+80 intro.
// phase pattern first runs one frame after phase_begin, hence the -1.
async sub b3_pattern() {
    wait(OPENING_BUFFER - 1);
    set_invuln(120);
    wait(90);
    wait(80);
    loop { b3_group(); }
}

async sub b3_boss() {
    set_invuln(OPENING_BUFFER);
    set_hurtbox(20.0fx);
    set_hitbox(24.0fx);
    phase_begin(0, b3_pattern, TIME_LIMIT, 0);
    wait_spell();
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0.0fx, 128.0fx, 16100, 0, 0, 0, b3_boss);
    loop { wait(1); }
}
