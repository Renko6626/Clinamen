// TH17 v1.00b st02bs::Boss1 -- Stage 2 boss, first nonspell.
// Source: st02bs.ecl.txt:53-81 (Boss1), 83-127 (Boss1_at), 129-148 (Boss1_at2),
// 150-174 (Boss1_at2b); entry state st02bs.ecl.txt:6-51.
//
// Entry: boss at (0,128). Source setHurtbox(40,40)/setHitbox(48,48) are square boxes,
// mapped to the library's inscribed circles (half-side 20 / 24). The entry invuln of
// Boss() was already spent by the pre-segment wait + dialogue, so only the 120-frame
// practice buffer is applied once here. Source lifeSet(16200) with first interrupt
// threshold 2200 leaves 14000 killable HP; the phase threshold is 0.
// TIME_LIMIT = 120 practice buffer + 1800 source interrupt window.
//
// Omitted per approved policy: anm*/playSound/fog/dialog/setChapter/flag*/debug22,
// timerReset/setInterrupt/lifeMarker/stars, $CAPTURE, and the whole animal-spirit
// system with its natural timing consequences. EX ANIM keeps its 4-frame birth
// back-off only (position -= 4 * initial velocity); its presentation wait is omitted.

const TIME_LIMIT: int = 1920;
const OPENING_BUFFER: int = 120;

// TH17 logical shapes (transcribe/th17/touhou-bullets.ecl); source color passed raw.
const TH17_RICE: int = 480;       // source etSprite(0, 8, 13)
const TH17_GLOW_BALL: int = 880;  // source etSprite(1, 33, 6), base radius 12
const TH17_BIG_BALL2: int = 656;  // source etSprite(2, 19, 1), base radius 8.5

// bounce_arm walls: L/R/U/D = 1/2/4/8 (source UI/UR/LR re-encoded).
const WALLS_EASY: int = 3;   // source mask 12 = L|R
const WALLS_TOP: int = 7;    // source mask 13 = L|R|U
const FAN_DELTA: int = 4551; // source 0.43633232 rad in BAM
const FAN_HALF: int = 2275;  // delta/2 in BAM
const FAN_SPEED: fx = 1.5fx;
const FIELD_RIGHT: fx = 192fx;
const FIELD_LEFT: fx = -192fx;
const FIELD_BOTTOM: fx = 448fx;
const NO_WALL: int = 60000;

// Shared enemy slots: int0 = movement step counter, int1 = source I0, int2 = I1.

// ---------------------------------------------------------------- movement
// Source moveLimit(0,128,160,64): inner half-size 40 x 16, outer clamp 80 x 32.
// Source moveRand(60,4,2.0): direction slots as in the verified stage-1 Boss1,
// speed linear 2 -> 0 over 60 ticks; the call itself is non-blocking, so it runs
// in parallel with the source wait(120).
sub arm_next_step() {
    var k: int = self_int(0) + 1;
    set_self_int(0, k);
    var speed: fx = 0fx;
    if k < 60 { speed = ((60 - k) * 2) as fx / 60; }
    var nx: fx = $self_x + self_fx(0) * speed;
    var ny: fx = $self_y + self_fx(1) * speed;
    if nx < -80fx { nx = -80fx; }
    if nx > 80fx { nx = 80fx; }
    if ny < 96fx { ny = 96fx; }
    if ny > 160fx { ny = 160fx; }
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
    // Source 412 direction selection (mode 4), unwrapped BAM ints.
    var r: int = rand(65536) - 32768;
    var a: int = 0;
    if $self_x < -40fx {
        a = r / 3;
    } else if $self_x > 40fx {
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
    if $self_y < 112fx {
        if a < 0 { a = -a; }
    } else if $self_y > 144fx {
        if a < 0 { a = -a; }
        a = -a;
    }
    // Native +/-pi/2 guard (0.05 rad -> 522 BAM).
    if a > -16906 && a < -15862 {
        if a < -16384 { a = -16906; } else { a = -15862; }
    } else if a > 15862 && a < 16906 {
        if a < 16384 { a = 15862; } else { a = 16906; }
    }
    begin_angle(a as angle);
}

// ---------------------------------------------------------------- Boss1_at
// Source BOUNCE a=4. Target bounce_arm is capped at 3 and keeps the entry speed,
// so the first armed-wall crossing is armed with only the bounces that actually
// occur in that tick (1, or 2 for a same-tick corner). One tick after the
// reflection the transform applies the source post-bounce speed r and re-arms the
// remaining count. The crossing tick is computed per bullet from its real birth
// position (after the ANIM back-off) and real entry velocity using strict
// overflow floor(distance/|v|)+1 over the armed walls and both axes.
xformdef FAN_BOUNCE(wait_ticks: int, walls: int, first_count: int, rest_count: int, post_speed: fx) {
    bounce_arm(walls, first_count);
    wait(wait_ticks);
    set_speed(post_speed);
    bounce_arm(walls, rest_count);
}

sub emit_fan() {
    var rank: int = global(GVAR_RANK);
    var ways: int = 10;
    var walls: int = WALLS_EASY;
    var post: fx = 2fx;
    var top_on: int = 0;
    if rank == RANK_NORMAL {
        walls = WALLS_TOP;
        top_on = 1;
    } else if rank == RANK_HARD {
        ways = 12;
        walls = WALLS_TOP;
        post = 3fx;
        top_on = 1;
    } else if rank == RANK_LUNATIC {
        ways = 14;
        walls = WALLS_TOP;
        post = 3fx;
        top_on = 1;
    }
    for i in 0..ways {
        // Source etAngle base -pi/2, step 0.43633232 rad; fan offset alternates.
        var off: int = ((i + 1) / 2) * FAN_DELTA;
        if ways % 2 == 0 { off = (i / 2) * FAN_DELTA + FAN_HALF; }
        if i % 2 != 0 { off = -off; }
        var a: angle = -90deg + (off as angle);
        var vx: fx = FAN_SPEED * cos(a);
        var vy: fx = FAN_SPEED * sin(a);
        // EX ANIM birth back-off: position -= 4 * velocity.
        var px: fx = $self_x - 4fx * vx;
        var py: fx = $self_y - 4fx * vy;
        var tx: int = NO_WALL;
        if vx > 0fx {
            tx = ((FIELD_RIGHT - px) / vx) as int + 1;
        } else if vx < 0fx {
            tx = ((px - FIELD_LEFT) / (0fx - vx)) as int + 1;
        }
        if tx < 1 { tx = 1; }
        var first: int = tx;
        var corner: int = 0;
        if top_on == 1 && vy < 0fx {
            var ty: int = (py / (0fx - vy)) as int + 1;
            if ty < 1 { ty = 1; }
            if ty < first {
                first = ty;
            } else if ty == first {
                corner = 1;
            }
        }
        // An unarmed wall crossed first means the source bullet never bounces;
        // schedule the transform past the bullet's life so no speed change or
        // re-arm happens off-screen.
        var unarmed: int = NO_WALL;
        if vy > 0fx {
            var tb: int = ((FIELD_BOTTOM - py) / vy) as int + 1;
            if tb < 1 { tb = 1; }
            if tb < unarmed { unarmed = tb; }
        }
        if top_on == 0 && vy < 0fx {
            var tt: int = (py / (0fx - vy)) as int + 1;
            if tt < 1 { tt = 1; }
            if tt < unarmed { unarmed = tt; }
        }
        // Transform cursor starts one frame after birth; wait(first) therefore
        // lands in the phase-4 slot of the frame right after the reflection.
        var wait_ticks: int = first;
        if unarmed <= first { wait_ticks = NO_WALL; }
        _ = fire(TH17_RICE, 13, px, py, FAN_SPEED, a,
                 FAN_BOUNCE(wait_ticks, walls, 1 + corner, 3 - corner, post), none);
    }
}

sub boss_at() {
    for v in 0..10 {
        emit_fan();
        wait(10);
    }
}

// --------------------------------------------------------------- Boss1_at2
// Source Boss1_at2b: type 33 color 6 and type 19 color 1 fired from the same point
// with the same aimed direction and speed 3. EX chain is serial: ANIM birth
// back-off (kept), VELTIME 60 -> 0.8 scalar, then SIZE 160: 1 -> 2. Type 19's
// LAYER=3 is render-only, so both bullets stay real.
xformdef PAIR_MOTION {
    @60 step_speed(0.8fx, 60 + 65536 * EASE_LINEAR);
    size_over(1fx, 2fx, 160, EASE_LINEAR);
}

sub boss_pair() {
    var a: angle = aim_player();
    var px: fx = $self_x - 12fx * cos(a); // 4 * 3.0 px ANIM back-off
    var py: fx = $self_y - 12fx * sin(a);
    _ = fire(TH17_GLOW_BALL, 6, px, py, 3fx, a, PAIR_MOTION, none);
    _ = fire(TH17_BIG_BALL2, 1, px, py, 3fx, a, PAIR_MOTION, none);
}

async sub boss_at2() {
    boss_pair(); // all ranks
    if global(GVAR_RANK) >= RANK_HARD {
        wait(40);
        boss_pair();
        wait(40);
        boss_pair();
    }
    var A: int = self_int(2);
    for i in 0..A {
        wait(self_int(1));
        var dx: fx = $player_x - $self_x;
        var dy: fx = $player_y - $self_y;
        if dist(dx, dy) <= 100fx { boss_pair(); }
    }
}

// ---------------------------------------------------------------- segment
async sub boss_pattern() {
    set_self_int(0, 60); // movement idle until the first moveRand
    set_self_fx(0, 0fx);
    set_self_fx(1, 0fx);
    set_self_int(1, 60); // source I0
    set_self_int(2, 1);  // source I1
    card_wait(OPENING_BUFFER); // practice buffer, inside the phase timer
    card_wait(60);             // source Boss1 intro wait
    loop {
        spawn boss_at2();
        boss_at();
        move_rand();
        card_wait(120);
        var i1: int = self_int(2);
        if i1 < 4 {
            set_self_int(2, i1 + 1);
            var i0: int = self_int(1);
            if i0 > 30 { set_self_int(1, i0 - 10); }
        }
    }
}

async sub boss_entry() {
    set_hurtbox(20fx); // source setHurtbox(40,40) -> half-side 20
    set_hitbox(24fx);  // source setHitbox(48,48)  -> half-side 24
    set_invuln(OPENING_BUFFER); // practice buffer only; source clock starts after it
    phase_begin(0, boss_pattern, TIME_LIMIT, 0);
    wait_spell();
    move_vel(0, 0deg, 0fx, EASE_LINEAR);
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0fx, 128fx, 14000, 0, 0, 0, boss_entry);
    loop { wait(600); }
}
