// TH17 v1.00b Extra midboss first spell: st07mbs.ecl.txt:72-77 (MBoss1),
// :168-212 (MBossCard1), :214-254 (MBossCard1_at2b).
// Normal flow: MBoss spawns at (-192,-64) (st07mbs:40-41), movePosTime(100, mode 4, 0,128),
// wait(40), then MBoss1 declares spellEx 88 directly (no separate mid-nonspell). No source
// invuln. MBoss entry lifeSet(2000) is the normal branch (spell-practice 2400 is not used);
// spell scaling gives 2000*7 = 14000 equivalent, threshold 0, slot clock 2400.
// Practice shell: 120-frame buffer + source prelude 40 + source slot clock 2400 = TIME_LIMIT.

const TH17_DROPLET: int = 896;        // bullet-types.md original type 34 (radius 2.4)

const SPELL_ID: int = 88;
const TIME_LIMIT: int = 2560;         // 120 buffer + 40 source prelude + 2400 slot clock
const OPENING_BUFFER: int = 120;
const BOSS_HP: int = 14000;           // lifeSet(2000) display HP x7

const BOSS_X: fx = -192fx;            // MBoss_944: movePos(-192,-64)
const BOSS_Y: fx = -64fx;
const HURT_R: fx = 24fx;              // setHurtbox(48,48) -> circle half-side
const HIT_R: fx = 20fx;               // setHitbox(40,40) -> circle half-side

const ENTRY_FRAMES: int = 100;        // movePosTime(100,4,0,128)
const PRELUDE_WAIT: int = 40;         // wait(40) before MBoss1
const CARD_MOVE_FRAMES: int = 60;     // MBossCard1 movePosTime(60,4,0,128)
const ARENA_CX: fx = 0fx;             // MBossCard1 moveLimit(0,128,120,64)
const ARENA_CY: fx = 128fx;
const ARENA_HW: fx = 60fx;            // width 120 / 2
const ARENA_HH: fx = 32fx;            // height 64 / 2
const INNER_X: fx = 30fx;             // width / 4 gate
const INNER_YLO: fx = 112fx;          // cy - height/4
const INNER_YHI: fx = 144fx;          // cy + height/4

// moveRand(60, mode 4, 1.0): one random direction, speed decays linearly 1.0 -> 0 over 60
// ticks; it runs in parallel with the source wait(60) after the two at2b calls.
const MR_FRAMES: int = 60;
const MR_SPEED: fx = 1fx;

// MBossCard1_at2b: 15 pairs. Each pair is two aimed 10-way fans, colors 2 then 1.
const PAIRS: int = 15;
const WAYS: int = 10;
const FAN_DELTA: angle = 13deg;       // etAngle delta 0.2268928 rad
const SHOT_A: angle = 18deg;          // at2b argument 0.31415927 rad
const BULLET_SPEED: fx = 1fx;
const BASE_STEP: angle = 20252bam;    // %C += 1.941611 rad (pi/2 start angle)
const C_JITTER: int = 1820;           // %RANDF2 * 0.17453292 rad (10 deg, BAM)
const SPAWN_DIST: fx = 28fx;          // etDist 32 with ANIM birth retreat -4*1.0
const OFFSET_RAD_ANGLE_R: fx = -32fx; // etOffsetRad(%C, -32)
const ACCEL_MAG: fx = 0.02fx;         // etEx type 4: 0.02 along literal %C
const ACCEL_FRAMES_A: int = 80;       // color-2 shot ACCEL duration
const ACCEL_FRAMES_B: int = 70;       // color-1 shot ACCEL duration

// Source per-bullet EX chain (async=0): ANIM(a=1) -> position -= 4*initial velocity, folded
// into SPAWN_DIST; ACCEL(0.02, literal %C) for 80/70 ticks then zeroed. This is a fixed
// vector, not a tangential accel (s3_b2 uses the same type-34 / 32 / -32 recipe).
xformdef DROPLET_ACCEL(gx: fx, gy: fx, frames: int) {
    set_gravity(gx, gy);
    wait(frames);
    set_gravity(0fx, 0fx);
}

// etNew(1), etAim(1,0) aimed fan, type34/color, WAYS x 1 layer, speed 1, alpha %B,
// delta 13deg. etOffsetRad(%C,-32) moves the firing descriptor (aim base) before the
// per-bullet dist; etDist(32) then ANIM -4 gives a net 28px along each bullet's own angle.
sub fire_fan(b: angle, c: angle, color: int, frames: int) {
    var gx: fx = ACCEL_MAG * cos(c);
    var gy: fx = ACCEL_MAG * sin(c);
    sh_reset(0);
    sh_sprite(0, TH17_DROPLET, color);
    sh_ring(0, 0);
    sh_aim(0, 1);
    sh_count(0, WAYS, 1);
    sh_speed(0, BULLET_SPEED, 0fx);
    sh_angle(0, b, FAN_DELTA);
    sh_offset_rad(0, c, OFFSET_RAD_ANGLE_R);
    sh_dist(0, SPAWN_DIST);
    sh_xform(0, DROPLET_ACCEL(gx, gy, frames));
    sh_fire(0);
}

// MBossCard1_at2b(A): %B starts at 0 and steps by A after every shot; %C starts at
// pi/2 + RANDF2*10deg and steps by 1.941611 rad after every shot and is both the
// polar spawn offset and the vector-accel direction of the shot it belongs to.
sub at2b(a: angle) {
    var b: angle = 0deg;
    var c: angle = 90deg + ((((rand(65536) - 32768) * C_JITTER) / 32768) as angle);
    for i in 0..PAIRS {
        fire_fan(b, c, 2, ACCEL_FRAMES_A);
        c = c + BASE_STEP;
        wait(2);
        b = b + a;
        fire_fan(b, c, 1, ACCEL_FRAMES_B);
        c = c + BASE_STEP;
        wait(2);
        b = b + a;
    }
}

sub arm_step(k: int, dc: fx, ds: fx) {
    var sp: fx = 0fx;
    if k < MR_FRAMES { sp = (MR_FRAMES - k) as fx * MR_SPEED / MR_FRAMES as fx; }
    var nx: fx = $self_x + dc * sp;
    var ny: fx = $self_y + ds * sp;
    if nx < ARENA_CX - ARENA_HW { nx = ARENA_CX - ARENA_HW; }
    if nx > ARENA_CX + ARENA_HW { nx = ARENA_CX + ARENA_HW; }
    if ny < ARENA_CY - ARENA_HH { ny = ARENA_CY - ARENA_HH; }
    if ny > ARENA_CY + ARENA_HH { ny = ARENA_CY + ARENA_HH; }
    move_vel_xy(0, nx - $self_x, ny - $self_y, EASE_LINEAR);
}

// moveRand direction choice: arena-zone rules, y reflection, and the native guard that
// keeps |angle| off +-pi/2 by 0.05 rad. motion ticks k=1..60 are armed inside the source
// wait(60): arm_step(1) at t0, then 59 arm+wait, then a bare wait(1) for the 60th frame.
sub card_move_rand() {
    var r: int = rand(65536) - 32768;
    var a: int = 0;
    if $self_x < ARENA_CX - INNER_X {
        a = r / 3;
    } else if $self_x > ARENA_CX + INNER_X {
        a = r / 3 + 32768;
        // Right-outer branch wraps into [-32768, 32768] before the y reflection test;
        // the central branch below deliberately does not wrap early.
        if a > 32768 { a = a - 65536; }
    } else {
        a = r / 4;
        var pick: int = rand(65536) % 3;
        if $player_x > $self_x {
            if pick == 0 { a = a + 32768; }
        } else {
            if pick != 0 { a = a + 32768; }
        }
    }
    if $self_y < INNER_YLO {
        if a < 0 { a = -a; }
    } else if $self_y > INNER_YHI {
        if a < 0 { a = -a; }
        a = -a;
    }
    if a > -16906 && a < -15862 {
        if a < -16384 { a = -16906; } else { a = -15862; }
    } else if a > 15862 && a < 16906 {
        if a < 16384 { a = 15862; } else { a = 16906; }
    }
    var dc: fx = cos(a as angle);
    var ds: fx = sin(a as angle);
    arm_step(1, dc, ds);
    var k: int = 2;
    while k <= MR_FRAMES {
        wait(1);
        arm_step(k, dc, ds);
        k = k + 1;
    }
    // Final tick: arm_step(MR_FRAMES) has speed 0, so the extra bare wait(1) consumes the
    // 60th frame without moving. Total 60 frames keeps the cycle at 120+60=180.
    wait(1);
}

async sub pattern() {
    wait(OPENING_BUFFER);
    // MBoss_944 entry: movePosTime(100,4,0,128), then wait(40). The move is non-blocking,
    // so the prelude wait overlaps its last 60 frames.
    move_to(ENTRY_FRAMES, ARENA_CX, ARENA_CY, EASE_QUAD_OUT);
    wait(PRELUDE_WAIT);
    // MBossCard1: re-aims at (0,128) over 60 frames; moveLimit(0,128,120,64) is enforced
    // by arm_step. `+90:` is a positive time label: the first entry waits 90 frames after
    // MBossCard1 starts (timerReset). The later `goto @90` only resets script time and does
    // not wait, so the loop body re-enters immediately each cycle.
    move_to(CARD_MOVE_FRAMES, ARENA_CX, ARENA_CY, EASE_QUAD_OUT);
    wait(90);
    loop {
        at2b(SHOT_A);
        at2b(0deg - SHOT_A);
        card_move_rand();
    }
}

async sub boss_main() {
    set_hurtbox(HURT_R);
    set_hitbox(HIT_R);
    // Only the practice buffer protects the entry; the source sets no invuln.
    // set_invuln(N) covers N-1 frames, so N+1 gives the full 120-frame buffer.
    set_invuln(OPENING_BUFFER + 1);
    // Replaces setInterrupt(0,0,2400,"MBoss2") + spellEx(88,...): HP threshold 0 ends the
    // segment on real break, the 2560-frame clock ends it on timeout. No next segment.
    spell_begin(0, SPELL_ID, pattern, TIME_LIMIT, 0, 0, 0);
    wait_spell();
    move_vel(0, 0deg, 0fx, EASE_LINEAR);
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(BOSS_X, BOSS_Y, BOSS_HP, 0, 0, 0, boss_main);
    loop { wait(600); }
}
