// TH17 v1.00b Stage 3 boss, second nonspell (Boss2).
// Source: st03bs.ecl.txt:187-240 (Boss2 entry), 242-301 (Boss2_at), 303-331 (Boss2_at2).
// Practice entry baseline (0,128). Source lifeSet 18700, next HP line 2700 -> killable 16000.
// Source clock runs 1800 frames after the 120-frame practice buffer -> TIME_LIMIT 1920.
//
// Source timeline (t = source clock; card frame ~= 122 + t):
//   t0..90   Boss2 entry wait(90)
//   t90..170 EffChargePoint3 + wait(80) (presentation omitted, both waits kept)
//   t170     red Boss2_at (async), 30 rounds x wait(3)
//   t230     blue Boss2_at (sync), 60 frames after the red spawn
//   t320     Boss2_at2 (async) + moveRand(60,4,0.7)
//   t420     next group (250-frame period: 60 + 90 + 100)
//
// Boss2_at per round j = 0..29 (one etOn of a mode-1 fan):
//   delay  D  = 10 + 2*j        (source etExSet rewrites EX index 2 WAIT each round)
//   base      = C, then C -= D  (red 157.5deg - 0.12944074/round, blue 22.5deg + )
//   ways/delta E/N/H/L = 5/18deg, 5/9deg, 7/9deg, 9/9deg; speed 0.5 -> 3/3/3.5/4 over 120
//   Easy only fires on odd j (source $F increments before the gate; DIFF==0 needs F even).
// ANIM a=1 keeps its 4-frame back-off (4*0.5px for rice, 4*3px for at2); SPEEDUP birth
// presentation is omitted. WAIT is independent: bullets fly at 0.5 while waiting.
// Boss2_at2 per volley: mode-2 aimed ring, 14/30/34/36 ways, speed 3 -> 0.5 over 70,
// 4/4/5/5 volleys 40 frames apart.

const TIME_LIMIT: int = 1920;
const OPENING_BUFFER: int = 120;

const TH17_RICE: int = 480;    // source etSprite type 8
const TH17_BALL2: int = 432;   // source etSprite type 5

// Angles as BAM: 157.5deg = 28672, 22.5deg = 4096, 0.12944074 rad ~= 1350.
const BAM_RED_BASE: int = 28672;
const BAM_BLUE_BASE: int = 4096;
const BAM_BASE_STEP: int = 1350;
const BAM_FAN_E: int = 3277;   // 18deg
const BAM_FAN_N: int = 1638;   // 9deg

// Rice: fly at 0.5 for D frames, then VELTIME a=120 from 0.5 to the rank target along its
// own fixed angle (s=-999999).
xformdef RICE_ACCEL(delay: int, vtarget: fx) {
    wait(delay);
    step_speed(vtarget, 120);
}

// at2: VELTIME a=70 from 3.0 down to 0.5 along each ring bullet's own angle.
xformdef AT2_DECEL {
    step_speed(0.5fx, 70);
}

// ---- source moveLimit(0,128,280,96) + moveRand(60,4,0.7) ----
// Inner direction region x +-70 (w/4), y 104..152 (cy +- h/4);
// position clamp x [-140,140], y [80,176]. Speed is linear 0.7 -> 0 over 60 ticks
// (the moveRand mode arg only writes the angle slot; the inherited speed slot is mode 0).
// Shared enemy slots: int0 = next-step counter, fx0/fx1 = logical unit direction.
sub arm_next_step() {
    var k: int = self_int(0) + 1;
    set_self_int(0, k);
    var speed: fx = 0fx;
    if k < 60 { speed = 0.7fx * ((60 - k) as fx) / 60fx; }
    var nx: fx = $self_x + self_fx(0) * speed;
    var ny: fx = $self_y + self_fx(1) * speed;
    if nx < -140fx { nx = -140fx; }
    if nx > 140fx { nx = 140fx; }
    if ny < 80fx { ny = 80fx; }
    if ny > 176fx { ny = 176fx; }
    move_vel_xy(0, nx - $self_x, ny - $self_y, EASE_LINEAR);
}

sub begin_angle(a: angle) {
    set_self_fx(0, cos(a));
    set_self_fx(1, sin(a));
    set_self_int(0, 0);
    arm_next_step();
}

sub card_wait(frames: int) {
    for i in 0..frames {
        wait(1);
        arm_next_step();
    }
}

sub move_rand() {
    // Source 412 direction selection; values are unwrapped BAM ints.
    // R = pi * signed_unit_random; r/3 or r/4 by the inner region, plus the y sign rules.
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
    if $self_y < 104fx {
        if a < 0 { a = -a; }
    } else if $self_y > 152fx {
        if a < 0 { a = -a; }
        a = -a;
    }
    // Native +/-pi/2 guard (epsilon 0.05 rad -> 522 BAM).
    if a > -16906 && a < -15862 {
        if a < -16384 { a = -16906; } else { a = -15862; }
    } else if a > 15862 && a < 16906 {
        if a < 16384 { a = 15862; } else { a = 16906; }
    }
    begin_angle(a as angle);
}

// One Boss2_at round: mode-1 fan of `ways` bullets around `base`, alternating offsets
// 0, -delta, +delta, -2delta, ... (source odd-N fan order). ANIM back-off 4*0.5px.
sub rice_volley(color: int, base: int, delta: int, ways: int, delay: int, vtarget: fx) {
    for i in 0..ways {
        var off: int = ((i + 1) / 2) * delta;
        if i % 2 != 0 { off = 0 - off; }
        var a: angle = (base + off) as angle;
        var px: fx = $self_x - 0.5fx * cos(a) * 4;
        var py: fx = $self_y - 0.5fx * sin(a) * 4;
        _ = fire(TH17_RICE, color, px, py, 0.5fx, a, RICE_ACCEL(delay, vtarget), none);
    }
}

// 30-round direction sequence. Counters and the base angle advance even on skipped rounds.
sub rice_dir_run(color: int, base0: int, step: int, ways: int, delta: int,
                 vtarget: fx, rank: int) {
    var base: int = base0;
    for j in 0..30 {
        var delay: int = 10 + 2 * j;
        if rank != RANK_EASY || j % 2 == 1 {
            rice_volley(color, base, delta, ways, delay, vtarget);
        }
        base = base + step;
        wait(3);
    }
}

// Red direction is spawned async; it starts one engine frame later than the source call.
async sub rice_dir_async(color: int, base0: int, step: int, ways: int, delta: int,
                         vtarget: fx, rank: int) {
    rice_dir_run(color, base0, step, ways, delta, vtarget, rank);
}

// Boss2_at2: aimed ring, decelerating 3 -> 0.5 over 70 frames; 4 (E/N) or 5 (H/L) volleys,
// 40 frames apart. Aim is resolved at each volley.
async sub at2_task() {
    var rank: int = global(GVAR_RANK);
    var n: int = 14;
    if rank >= RANK_NORMAL { n = 30; }
    if rank >= RANK_HARD { n = 34; }
    if rank >= RANK_LUNATIC { n = 36; }
    var rounds: int = 4;
    if rank >= RANK_HARD { rounds = 5; }
    for r in 0..rounds {
        var aim: int = aim_player() as int;
        for i in 0..n {
            var a: angle = (aim + (i * 65536) / n) as angle;
            var px: fx = $self_x - 3fx * cos(a) * 4;
            var py: fx = $self_y - 3fx * sin(a) * 4;
            _ = fire(TH17_BALL2, 15, px, py, 3fx, a, AT2_DECEL, none);
        }
        wait(40);
    }
}

async sub pattern() {
    wait(OPENING_BUFFER);
    // Source setInvuln(120) at Boss2 entry is folded into boss_main's 242-frame protection.
    wait(90);   // source wait(90)
    // EffChargePoint3 (ANM/playSound) omitted; source wait(80) kept.
    wait(80);
    var rank: int = global(GVAR_RANK);
    var ways: int = 5;
    var delta: int = BAM_FAN_E;
    var vtarget: fx = 3fx;
    if rank == RANK_NORMAL { delta = BAM_FAN_N; }
    else if rank == RANK_HARD { ways = 7; delta = BAM_FAN_N; vtarget = 3.5fx; }
    else if rank == RANK_LUNATIC { ways = 9; delta = BAM_FAN_N; vtarget = 4fx; }
    loop {
        spawn rice_dir_async(13, BAM_RED_BASE, 0 - BAM_BASE_STEP,
                             ways, delta, vtarget, rank);
        wait(60);
        rice_dir_run(2, BAM_BLUE_BASE, BAM_BASE_STEP, ways, delta, vtarget, rank);
        spawn at2_task();
        move_rand();
        card_wait(100);
    }
}

async sub boss_main() {
    // 120 practice buffer + source setInvuln(120) + startup frames: the body is on the field
    // before the buffer but must not lose HP until source t120 (card frame 242).
    set_invuln(242);
    set_hitbox(24fx);   // source setHitbox(48,48) -> ordinary circle half-side
    set_hurtbox(20fx);  // source setHurtbox(40,40) -> half-side
    phase_begin(0, pattern, TIME_LIMIT, 0);
    wait_spell();
    move_vel(0, 0deg, 0fx, EASE_LINEAR);
    loop { wait(1); }
}

sub main() {
    // Killable amount = source lifeSet 18700 - next interrupt line 2700.
    _ = spawn_enemy(0fx, 128fx, 16000, 0, 0, 0, boss_main);
    loop { wait(600); }
}
