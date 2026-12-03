// th14_s3_w12 - TH14 v1.00b st03.ecl MainSub07 (source lines 777-791).
// Card frame 0 = shell start; source frame 0 starts after OPENING_BUFFER.
// Source coordinates are relative to the stage caller at (0,0), so they are
// world coordinates here.

const TIME_LIMIT: int = 2724;
const OPENING_BUFFER: int = 120;

const TH14_BULLET: int = 560;  // Death reply: native type 13.

// The director survives its Phantom. The last live snapshot is at most one
// drift step from the death position; outside the shot field only OOB can retire it.
async sub watch_phantom(handle: int, x: fx, y: fx) {
    if handle < 0 || global(GVAR_RANK) == RANK_EASY { return; }
    wait(1);
    while enemy_alive(handle) == 1 {
        x = enemy_x(handle);
        y = enemy_y(handle);
        wait(1);
    }
    if x <= -446fx || x >= 447fx { return; }
    // st03 :882-915, only when the player is at least 64px away.
    if dist($player_x - x, $player_y - y) < 64fx { return; }
    var layers: int = 1;
    var speed: fx = 1.5fx;
    var step: fx = 0fx;
    if global(GVAR_RANK) == RANK_HARD { layers = 2; speed = 1.9fx; step = -0.4fx; }
    if global(GVAR_RANK) == RANK_LUNATIC { layers = 3; speed = 2.5fx; step = -0.5fx; }
    var aim: angle = atan2($player_y - y, $player_x - x);
    for layer in 0..layers {
        var v: fx = speed + (layer as fx) * step;
        for way in 0..5 {
            var a: angle = aim + ((way * 65536 / 5) as angle);
            // ANIM=1: keep the four-frame retro displacement.
            _ = fire(TH14_BULLET, 4, x - 4fx * v * cos(a), y - 4fx * v * sin(a), v, a, none, none);
        }
    }
}

// ---------------------------------------------------------------------------
// Source: MainSub07.  @MainSub07b() async; @MainSub07c() async;
// wait(120); enmCreate GirlD01(0,-48); wait(300); enmCreate ECir00 pair.
// ---------------------------------------------------------------------------
async sub pattern() {
    wait(OPENING_BUFFER);
    spawn phantom_left();
    spawn phantom_right();
    wait(120);
    // GirlD01(0.0, -48.0), hp 1200
    var girl_center: int = spawn_enemy(0fx, -48fx, 1200, 0, 0, 0, girld01_main);
    spawn girld01_at(girl_center);
    wait(300);
    // ECir00(96,-32) with source F0=pi, F1=-0.349066; ECir00(-96,-32) F0=0, F1=+0.349066
    // F0/F1 are inherited enemy slots in source; here they are task arguments.
    _ = spawn_enemy(96fx, -32fx, 240, 0, 0, 0, ecir00_main(32768, -3641));
    _ = spawn_enemy(-96fx, -32fx, 240, 0, 0, 0, ecir00_main(0, 3641));
    loop { wait(1000); }
}

// ---------------------------------------------------------------------------
// Source: MainSub07b (lines 793-804) - left Phantom01 group.
// $A=10; create at (-192, 64 + RANDF*128); wait(40).
// ---------------------------------------------------------------------------
async sub phantom_left() {
    for i in 0..10 {
        var y: fx = 64fx + ((rand(65536) * 128 / 65536) as fx);
        var x: fx = -192fx;
        var spawn_y: fx = y;
        var phantom: int = spawn_enemy(x, spawn_y, 130, 0, 0, 0, phantom_main(1));
        spawn watch_phantom(phantom, x, spawn_y);
        wait(40);
    }
}

// Source: MainSub07c (lines 806-818) - right Phantom01 group, enmCreateM.
// wait(20); $A=10; create at (192, 64 + RANDF*128); wait(40).
// Mirror (enmCreateM) only flips the linear moveVel direction (dir=-1);
// circular setters are not mirrored per circular-motion.md.
async sub phantom_right() {
    wait(20);
    for i in 0..10 {
        var y: fx = 64fx + ((rand(65536) * 128 / 65536) as fx);
        var x: fx = 192fx;
        var spawn_y: fx = y;
        var phantom: int = spawn_enemy(x, spawn_y, 130, 0, 0, 0, phantom_main(-1));
        spawn watch_phantom(phantom, x, spawn_y);
        wait(40);
    }
}

// ---------------------------------------------------------------------------
// Source: Phantom01 (lines 832-857).
// setHurtbox(28,28)->14, setHitbox(16,16)->8;
// moveVel(0,1); moveCircleRel(RANDRAD, 1deg/frame, r=0, d=0);
// moveCircleRelTime(80, mode0 linear, omega keep, r 0->16, d 0).
// !HL @Phantom01_at() async; setDeath("Phantom01_at2") is !NHL but the shell
// never kills enemies (no player DPS), so the death burst is not synthesized.
// ---------------------------------------------------------------------------
async sub phantom_main(dir: int) {
    set_hurtbox(14fx);
    set_hitbox(8fx);
    if global(GVAR_RANK) >= 2 {          // source !HL
        spawn phantom_fire();
    }
    var phase: angle = (rand(65536) - 32768) as angle;   // %RANDRAD
    var x0: fx = $self_x;
    var y0: fx = $self_y;
    var t: int = 0;
    loop {
        t = t + 1;
        var r: fx = 16fx * (t as fx) / 80fx;
        if t >= 80 { r = 16fx; }
        phase = phase + 1deg;
        move_to(0,
            x0 + (dir as fx) * (t as fx) + r * cos(phase),
            y0 + r * sin(phase),
            EASE_LINEAR);
        wait(1);
    }
}

// Source: Phantom01_at (lines 859-880). etAim(0,0) single aimed shot,
// type5 color6, speed 2.0, ANIM a=1 -> keep the -4*velocity birth shift.
// diffWait arguments are all evaluated in source: keep four RAND draws per
// wait even though only the current rank's value is used.
async sub phantom_fire() {
    var rank: int = global(GVAR_RANK);
    var we: int = 60 + rand(180);
    var wn: int = 60 + rand(40);
    var wh: int = 60 + rand(40);
    var wl: int = 40 + rand(40);
    var w: int = wl;
    if rank == 2 { w = wh; }
    wait(w);
    for i in 0..9 {                      // first etOn + 8 loop bodies (A=8 on Lunatic)
        if i > 0 {
            we = 30 + rand(40);
            wn = 30 + rand(40);
            wh = 60 + rand(20);
            wl = 60 + rand(20);
            w = wl;
            if rank == 2 { w = wh; }
            wait(w);
        }
        var ang: angle = aim_player();
        _ = fire(TH14_BALL2, 6,
            $self_x - 8fx * cos(ang), $self_y - 8fx * sin(ang),
            2fx, ang, none, none);
    }
}

// ---------------------------------------------------------------------------
// Source: GirlD01 (lines 295-317). setHurtbox 32->16, setHitbox 24->12;
// moveVel(pi/2, 2.7); moveSpeedTime(60, mode1)->0; @GirlD01_at async;
// wait(120); moveSpeedTime(80, mode1)->1.0; wait(60); infinite wait.
// ---------------------------------------------------------------------------
async sub girld01_main() {
    set_hurtbox(16fx);
    set_hitbox(12fx);
    move_vel(0, 90deg, 2.7fx, EASE_LINEAR);
    move_speed(60, 0fx, EASE_QUAD_IN);
    wait(120);
    move_speed(80, 1fx, EASE_QUAD_IN);
    wait(60);
    loop { wait(1000); }
}

// Source: GirlD01_at (lines 319-374).
// wait(60); emitter: aim mode1 fan of 2, type19 color3, speed 0.2,
// EX: WAIT 120 then SHOOT (8 paths x 3 layers type5 color6, speed 3.0->0.9,
// r=RANDRAD, s=RANDRAD, delete parent). diffI B=2/4/6/8 volleys,
// etAngle(pi/2, A) with A starting pi/2 and -=15deg per volley,
// wait 40/20/13/10.
// The two parent bullets are tracked analytically: each splits 120 frames
// after birth at 24px along its own angle; both share the per-volley
// RANDRAD samples (source samples r/s once per volley on the emitter).
// ---------------------------------------------------------------------------
// Stop new volleys when the fairy goes away. Delayed splits belong to the
// director so parents already fired can still release their children.
async sub girld01_at(handle: int) {
    var rank: int = global(GVAR_RANK);
    var n: int = 8;
    if rank == 2 { n = 6; } else if rank == 1 { n = 4; } else if rank == 0 { n = 2; }
    var wt: int = 10;
    if rank == 2 { wt = 13; } else if rank == 1 { wt = 20; } else if rank == 0 { wt = 40; }
    if handle < 0 { return; }
    wait(61);
    var spread: int = 16384;             // %A = pi/2
    for k in 0..n {
        if enemy_alive(handle) == 0 { return; }
        var x: fx = enemy_x(handle);
        var y: fx = enemy_y(handle);
        var alpha: int = rand(65536) - 32768;   // SHOOT r = %RANDRAD
        var delta: int = rand(65536) - 32768;   // SHOOT s = %RANDRAD
        // mode1 fan, N=2: i=0 -> alpha+delta/2, i=1 -> alpha-delta/2
        var a0: int = 16384 + spread / 2;
        var a1: int = 16384 - spread / 2;
        var x0: fx = x - 0.8fx * cos(a0 as angle);
        var y0: fx = y - 0.8fx * sin(a0 as angle);
        var x1: fx = x - 0.8fx * cos(a1 as angle);
        var y1: fx = y - 0.8fx * sin(a1 as angle);
        _ = fire(TH14_BIG_BALL2, 3, x0, y0, 0.2fx, a0 as angle, GIRL_PARENT, none);
        _ = fire(TH14_BIG_BALL2, 3, x1, y1, 0.2fx, a1 as angle, GIRL_PARENT, none);
        spawn girl_children(119,
            x0 + 24fx * cos(a0 as angle), y0 + 24fx * sin(a0 as angle), alpha, delta);
        spawn girl_children(119,
            x1 + 24fx * cos(a1 as angle), y1 + 24fx * sin(a1 as angle), alpha, delta);
        spread = spread - 2731;          // %A -= 0.261799 rad (15 deg)
        wait(wt);
    }
}

// Parent bullet: source EX WAIT 120 then SHOOT_DATA deletes the parent.
// xform runs from the birth frame; the bullet task starts one frame later,
// so the task side waits 119 (documented off-by-one between sh_task/task and
// xformdef clocks).
xformdef GIRL_PARENT {
    wait(120);
    set_life(1);
}

// Source: GirlD01_at SHOOT effect, aim mode3 fixed ring: 8 paths x 3 layers,
// angle = alpha + i*65536/8 + j*delta, speed 3.0/1.95/0.9, type5 color6.
// Children copy parent EX at index 8 (ANIM a=1, sound): keep the -4*velocity
// birth shift, drop sound.
async sub girl_children(delay: int, px: fx, py: fx, alpha: int, delta: int) {
    wait(delay);
    for j in 0..3 {
        var sp: fx = 3fx - 1.05fx * (j as fx);
        var off: fx = 4fx * sp;
        for i in 0..8 {
            var ang: int = alpha + (i * 65536) / 8 + delta * j;
            _ = fire(TH14_BALL2, 6,
                px - off * cos(ang as angle), py - off * sin(ang as angle),
                sp, ang as angle, none, none);
        }
    }
}

// ---------------------------------------------------------------------------
// Source: ECir00 (lines 8-31). setHurtbox 24->12, setHitbox 16->8;
// moveVel(ANGLE_PLAYER, 3.0); moveSpeedTime(40, mode1)->0; wait(40);
// @ECir00_at(F0) async; wait(60); moveVel(ANGLE_PLAYER, 0.0);
// moveSpeedTime(120, mode1)->2.0; infinite wait.
// ---------------------------------------------------------------------------
async sub ecir00_main(f0: int, f1: int) {
    set_hurtbox(12fx);
    set_hitbox(8fx);
    move_vel(0, aim_player(), 3fx, EASE_LINEAR);
    move_speed(40, 0fx, EASE_QUAD_IN);
    wait(40);
    spawn ecir00_lasers(f0, f1);
    wait(60);
    move_vel(0, aim_player(), 0fx, EASE_LINEAR);
    move_speed(120, 2fx, EASE_QUAD_IN);
    loop { wait(1000); }
}

// Source: ECir00_at (lines 33-87): etAngle(A, 0); A += F1; laserOn;
// wait 7/5/4/4; B = 11/16/20/24.
// laserNew(0, initial 0, target 160, limit 0, width 14) with emitter speed 5.
// Target: constant-width growing rod; native Line hit segment is
// [0.1L, 0.9L] = [16,144] once grown, rod length 0.8*160 = 128, growth/travel
// speed from etSpeed = 5px/frame (laser_approx=true, see report.md).
async sub ecir00_lasers(a0: int, step: int) {
    var rank: int = global(GVAR_RANK);
    var n: int = 24;
    if rank == 2 { n = 20; } else if rank == 1 { n = 16; } else if rank == 0 { n = 11; }
    var wt: int = 4;
    if rank == 1 { wt = 5; } else if rank == 0 { wt = 7; }
    var a: int = a0;
    for k in 0..n {
        var h: int = laser(3, $self_x, $self_y, a as angle, 0fx, 7fx, 0, 180, 0);
        lz_start(h, 16fx);
        lz_speed(h, 5fx, 128fx);
        a = a + step;
        wait(wt);
    }
}

// ---------------------------------------------------------------------------
// Independent invincible wave shell (validation.md).
// ---------------------------------------------------------------------------
async sub control() {
    set_invuln(65535);
    set_enemy_flag(ENEMY_NO_BODY, 1);
    phase_begin(0, pattern, TIME_LIMIT, 0);
    wait_spell();
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0fx, 0fx, 1000, 0, 0, 0, control);
    loop { wait(600); }
}
