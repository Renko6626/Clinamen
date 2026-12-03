// TH17 v1.00b st01bs Boss1 -- Stage 1 boss, first nonspell.
// Source: st01bs.ecl.txt:48-85 (Boss1), 87-166 (Boss1_at); entry context st01bs.ecl.txt:6-46.
//
// Segment entry: standalone boss at (0,128), hurtbox 20 / hitbox 24 (source setHurtbox(40,40),
// setHitbox(48,48), square boxes -> half-side). The Boss() 120-frame entry invuln ran through the
// entry wait and dialogue before Boss1 (task.md), so it is not re-added here. The separate practice
// buffer must stay damage-free: the boss is already on the field at spawn, so boss_entry applies
// its own OPENING_BUFFER-frame invuln covering exactly the buffer; damage starts with the source
// clock (killable contract).
//
// Omitted per approved policy: diffI($A) unused local, timerReset/setInterrupt (phase shell),
// lifeMarker/stars, anm*/playSound/fog/EffChargePoint2/debug22, EX SPEEDUP birth presentation.
// EX ANIM(a=1) keeps only its birth back-off (position -= 4*initial speed), folded into sh_dist.

const TIME_LIMIT: int = 1920;    // 120 practice buffer + 1800 source interrupt window
const OPENING_BUFFER: int = 120;
const TH18_SHARD: int = 512;    // source etSprite(0, 10, 6): TH17 type 10 -> TH18 logical SHARD

// ---- source moveLimit(0,128,280,64) + moveRand(60,4,1.0) ----
// Inner direction region x +-70, y 112..144; position clamp x[-140,140], y[96,160].
// Speed is linear 1 -> 0 over 60 ticks (the moveRand mode arg only writes the angle slot).
// Shared enemy slots: int0 = next-step counter, fx0/fx1 = logical unit direction.
sub arm_next_step() {
    var k: int = self_int(0) + 1;
    set_self_int(0, k);
    var speed: fx = 0fx;
    if k < 60 { speed = (60 - k) as fx / 60; }
    var nx: fx = $self_x + self_fx(0) * speed;
    var ny: fx = $self_y + self_fx(1) * speed;
    if nx < -140fx { nx = -140fx; }
    if nx > 140fx { nx = 140fx; }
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

// Arms the next movement tick each frame, so movement keeps running across source waits
// longer than 60 frames (it is inactive while k >= 60).
sub card_wait(frames: int) {
    for i in 0..frames {
        wait(1);
        arm_next_step();
    }
}

sub move_rand() {
    // Source 412 direction selection; values are unwrapped BAM ints.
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
    if $self_y < 112fx {
        if a < 0 { a = -a; }
    } else if $self_y > 144fx {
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

// Source Boss1_at: etAim(0,3) fixed-direction ring. Ways M x 1 layer: N = 1/1/2/3.
// etSpeed s0 (M=1, first endpoint) = 1.5/1.5/2.5/2.8; etAngle base A stepped by
// B = 0.18229938 rad (1901 BAM) each frame. etEx WAIT a = 100/100/60/50, then ACCEL a=120,
// r = 0.05/0.05/0.06/0.06, s = -999999 (keeps the current bullet angle).
// etOffset(0,0,-16) plus etDist(16): net birth distance = 16 - 4*s0 along the shot angle.
xformdef SHARD_MOTION(wait_frames: int, accel: fx) {
    wait(wait_frames);
    @120 set_accel(accel);
    set_accel(0fx);
}

async sub boss_at(base: angle, count: int) {
    var rank: int = global(GVAR_RANK);
    var ways: int = 1;
    var s0: fx = 1.5fx;
    var wait_frames: int = 100;
    var accel: fx = 0.05fx;
    if rank == RANK_HARD { ways = 2; s0 = 2.5fx; wait_frames = 60; accel = 0.06fx; }
    else if rank == RANK_LUNATIC { ways = 3; s0 = 2.8fx; wait_frames = 50; accel = 0.06fx; }

    sh_reset(0);
    sh_sprite(0, TH18_SHARD, 6);
    sh_ring(0, 1);
    sh_aim(0, 0);
    sh_count(0, ways, 1);
    sh_speed(0, s0, 0fx);
    sh_offset(0, 0fx, -16fx);
    sh_dist(0, 16fx - 4fx * s0);
    sh_xform(0, SHARD_MOTION(wait_frames, accel));

    var a: angle = base;
    for i in 0..count {
        sh_angle(0, a, 0deg);
        a = a + 1901bam;
        sh_fire(0);
        wait(1);
    }
}

async sub boss_pattern() {
    set_self_int(0, 60);    // movement idle until the first moveRand
    set_self_fx(0, 0fx);
    set_self_fx(1, 0fx);
    card_wait(OPENING_BUFFER);  // practice buffer, inside phase timer
    card_wait(60);              // Boss1:60 source intro wait
    var i0: int = 30;
    var d: int = 10;
    var delay: int = 60;
    var rank: int = global(GVAR_RANK);
    if rank == RANK_NORMAL { i0 = 40; d = 20; }
    else if rank == RANK_HARD { i0 = 60; d = 20; delay = 40; }
    else if rank == RANK_LUNATIC { i0 = 80; d = 20; delay = 20; }
    loop {
        // Boss1_428: base = ANGLE_PLAYER - 0.5235988 rad + RANDF2 * 0.06981317 rad.
        var off: int = ((rand(65536) - 32768) * 728) / 32768;
        var base: angle = aim_player() - 30deg + (off as angle);
        spawn boss_at(base, i0);
        card_wait(120);
        move_rand();            // Boss1:69 moveRand(60,4,1.0)
        card_wait(delay);
        if i0 <= 300 { i0 = i0 + d; }
    }
}

async sub boss_entry() {
    set_hurtbox(20fx);  // source setHurtbox(40,40) -> half-side 20
    set_hitbox(24fx);   // source setHitbox(48,48)  -> half-side 24
    set_invuln(OPENING_BUFFER);  // practice buffer: no damage until the source clock starts
    phase_begin(0, boss_pattern, TIME_LIMIT, 0);
    wait_spell();
    move_vel(0, 0deg, 0fx, EASE_LINEAR);
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0fx, 128fx, 12000, 0, 0, 0, boss_entry);
    loop { wait(600); }
}
