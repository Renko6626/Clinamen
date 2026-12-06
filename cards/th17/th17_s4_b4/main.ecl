// st04bs.ecl.txt:752-812 BossCard2 — final spell of the segment.
// The source shows 2400 (7x = 16800 internal), plus the 120-frame practice buffer.
const TIME_LIMIT: int = 2520;
const SPELL_B4: int = 36;

// st04bs.ecl.txt:814-869 BossCard2_at2: per volley etSprite(25,6), ANIM(1)/LAYER(4),
// OFFSCREEN(460,0), WAIT(60), HOMING(400, r=speed+rand*0.5, offset 0, m=0.02).
// ANIM reverse offset 4*2.5 = 10px is applied at the fire call.
// WAIT and HOMING each finish with a same-tick EX rerun, costing OFFSCREEN one
// extra tick apiece, so 460 -> 458 for the target keep counter.
xformdef B4_HOMING(spd: fx) {
    offscreen_keep(458);
    @60 add_speed(0fx);
homing:
    set_gravity(at_effect((spd * cos(atan2($player_y - $self_y, $player_x - $self_x)) - $self_vx) * 0.02fx),
                at_effect((spd * sin(atan2($player_y - $self_y, $player_x - $self_x)) - $self_vy) * 0.02fx));
    wait(1);
    loop(homing, 400);
    set_gravity(0fx, 0fx);
}

// st04bs.ecl.txt:795-806 at2: one volley attempt per iteration (Easy only B%4==0),
// then wait 10/8/4/8 and alpha += 5deg.
async sub b4_at2() {
    var b: int = -1;
    var alpha: angle = 90deg;
    var rank: int = global(GVAR_RANK);
    var interval: int = 8;
    if rank == RANK_EASY { interval = 10; }
    if rank == RANK_HARD { interval = 4; }
    var ways: int = 1;
    if rank == RANK_LUNATIC { ways = 2; }
    var base: fx = 1.8fx;
    if rank >= RANK_HARD { base = 2.1fx; }
    for c in 0..1000 {
        b = b + 1;
        // TH17 %RANDF2 is a signed unit random, [-1,1); sampled when the EX record is
        // configured, before etOn (Easy-skipped rounds still consume it).
        var u: fx = (rand(65536) - 32768) as fx / 32768;
        var spd: fx = base + u * 0.5fx;
        if rank != RANK_EASY || b % 4 == 0 {
            // etAim mode 2, 1 way (2 on Lunatic): aim angle + alpha, second way +180deg.
            var aim: angle = atan2($player_y - $self_y, $player_x - $self_x);
            if $player_x == $self_x && $player_y == $self_y { aim = 90deg; }
            var d: angle = aim + alpha;
            _ = fire(TH17_FIREBALL_RED, 6,
                     $self_x - 10fx * cos(d), $self_y - 10fx * sin(d),
                     2.5fx, d, B4_HOMING(spd), none);
            if ways == 2 {
                var d2: angle = d + 180deg;
                _ = fire(TH17_FIREBALL_RED, 6,
                         $self_x - 10fx * cos(d2), $self_y - 10fx * sin(d2),
                         2.5fx, d2, B4_HOMING(spd), none);
            }
        }
        wait(interval);
        alpha = alpha + 5deg;
    }
}

// st04bs.ecl.txt:790-793 movePosTime(60,4,0,128), moveLimit(0,128,96,64);
// st04bs.ecl.txt:802 moveRand(60,4,1.0): fixed direction, inherited speed slot ramps
// 1.0 -> 0 linearly over 60 ticks. The standing limit is not an engine API, so each
// movement tick is armed with its clamped displacement (w/2 = 48, h/2 = 32).
// Enemy int slot 0 = step count, fx slots 0/1 = unit direction (owned by this card).
sub b4_arm_next_step() {
    var k: int = self_int(0) + 1;
    set_self_int(0, k);
    var speed: fx = 0fx;
    if k < 60 { speed = (60 - k) as fx / 60; }
    var nx: fx = $self_x + self_fx(0) * speed;
    var ny: fx = $self_y + self_fx(1) * speed;
    if nx < -48fx { nx = -48fx; }
    if nx > 48fx { nx = 48fx; }
    if ny < 96fx { ny = 96fx; }
    if ny > 160fx { ny = 160fx; }
    move_vel_xy(0, nx - $self_x, ny - $self_y, EASE_LINEAR);
}

sub b4_move_rand() {
    // r = pi * signed-unit-random in BAM. Direction inner band is +-w/4 = +-24 for x
    // and 112..144 for y; the hard position limit is +-48 / 96..160.
    var r: int = rand(65536) - 32768;
    var a: int = 0;
    if $self_x < -24fx {
        a = r / 3;
    } else if $self_x > 24fx {
        a = r / 3 + 32768;
        if a > 32768 { a = a - 65536; }  // source explicitly wraps this branch only
    } else {
        a = r / 4;
        var pick: int = rand(65536) % 3;
        if $player_x > $self_x {
            if pick == 0 { a = a + 32768; }
        } else if pick != 0 {
            a = a + 32768;
        }
        // central +pi stays unwrapped: the y-band fabs tests below see the stored value
    }
    if $self_y < 112fx {
        if a < 0 { a = -a; }
    } else if $self_y > 144fx {
        if a < 0 { a = -a; }
        a = -a;
    }
    // Push off exactly vertical when within 0.05 rad (522 BAM) of +-pi/2.
    if a > -16906 && a < -15862 {
        if a < -16384 { a = -16906; } else { a = -15862; }
    } else if a > 15862 && a < 16906 {
        if a < 16384 { a = 15862; } else { a = 16906; }
    }
    set_self_fx(0, cos(a as angle));
    set_self_fx(1, sin(a as angle));
    set_self_int(0, 0);
    b4_arm_next_step();
}

// st04bs.ecl.txt:790-810: at +90 spawn at2, then wait 260 / moveRand / wait 60 forever.
// The 120-frame practice buffer runs before the source clock, so source t90 (first
// volley) lands at card f~215 instead of f95; TIME_LIMIT below stays at 2520.
async sub b4_pattern() {
    wait(120);
    move_to(60, 0fx, 128fx, EASE_QUAD_OUT);
    wait(90);
    spawn b4_at2();
    loop {
        wait(260);
        b4_move_rand();  // arms source movement tick 1
        // Source wait(60) after 412: arm one clamped tick per frame; the last armed
        // steps are zero-speed, so the enemy holds through the following wait(260).
        for i in 0..60 {
            wait(1);
            b4_arm_next_step();
        }
    }
}

async sub b4_boss() {
    // Practice buffer only; the source card entry has no native protection of its own.
    set_invuln(120);
    set_hurtbox(20fx);  // Boss() setHurtbox(40,40): half side
    set_hitbox(24fx);   // Boss() setHitbox(48,48): half side
    spell_begin(0, SPELL_B4, b4_pattern, TIME_LIMIT, 0, 0, 0);
    wait_spell();
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0fx, 128fx, 16800, 0, 0, 1, b4_boss);
    loop { wait(600); }
}
