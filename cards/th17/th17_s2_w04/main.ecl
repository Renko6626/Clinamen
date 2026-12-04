// TH17 v1.00b Stage 2 MainSub03 (st02.ecl.txt:1058-1079).
// Source: GirlD01 (602-623) + GirlD01_at (625-675);
//         MainSub03a/b (1081-1121) + Phantom01d (1509-1527) + Phantom01d_at (1529-1578).
// Animal spirits and item drops are omitted per the approved TH17 scope; ANM/sound are
// presentation only.  The 480-frame poll keeps the handle of the last real GirlD01 and
// respawns only when that exact enemy is gone (task: identity, not count/timer).

const TIME_LIMIT: int = 1700;
const OPENING_BUFFER: int = 120;

// Source etSprite types: GirlD01_at type 6/color 2, Phantom01d_at type 4/color 4.
const TH17_BALL: int = 416;
const TH17_RING_BALL: int = 448;

// Source etAngle delta 0.05235988 rad = 3 degrees.
const RING_DELTA_BAM: int = 546;
// Source %F0 = 0.261799 rad = 15 degrees; sign flips per respawn.
const F0_BAM: int = 2731;

// Source etEx VELTIME(a=60, r=2.4/2.4/3.2/4.0, current angle) on every GirlD01 bullet.
xformdef GIRL_ACCEL(target: fx) {
    step_speed(target, 60);
}

// Source etEx WAIT(60) then VELTIME(a=80, r=2.0/2.0/3.0/4.0, current angle)
// on every Phantom01d_at bullet.

xformdef PHANTOM_ACCEL(target: fx) {
    wait(60);
    step_speed(target, 80);
}

// GirlD01_at (625-675): mode 10 fixed alternating-layer ring, N=5 routes,
// M=2/3/4/5 layers by difficulty, speed 1.6 on all layers, base angle starts 0
// and advances by the inherited F0 each volley.
async sub girl_fire(f0: angle) {
    wait(60);
    var rank: int = global(GVAR_RANK);
    var layers: int = 2;
    var interval: int = 20;
    var volleys: int = 20;
    var target: fx = 2.4fx;                 // !E / !N
    if rank == RANK_EASY { interval = 40; volleys = 10; }
    if rank == RANK_NORMAL { layers = 3; }
    if rank == RANK_HARD { layers = 4; target = 3.2fx; }
    if rank == RANK_LUNATIC { layers = 5; target = 4fx; }

    var base: angle = 0deg;                 // %A = 0
    for v in 0..volleys {
        for q in 0..layers {                // native order: layer q outer, route i inner
            var h: int = 0;
            if layers % 2 == 1 { h = ((q + 1) / 2) * RING_DELTA_BAM; }
            else { h = (q / 2) * RING_DELTA_BAM + RING_DELTA_BAM / 2; }
            for i in 0..5 {
                var off: int = (i * 65536) / 5 + h;
                if q % 2 != 0 { off = -off; }   // whole (R+H) mirrors per layer
                var dir: angle = (base as int + off) as angle;
                // ANIM(a=1) reverse: spawn 4*1.6 px behind the bullet along its angle.
                _ = fire(TH17_RING_BALL, 2,
                         $self_x - 6.4fx * cos(dir), $self_y - 6.4fx * sin(dir),
                         1.6fx, dir, GIRL_ACCEL(target), none);
            }
        }
        base = base + f0;
        wait(interval);
    }
}

// GirlD01 (602-623): boxes, downward decel (3 -> 0 over 60 frames, quadratic in),
// concurrent attack, then at source frame 400 a 120-frame acceleration to 2.
async sub girl(f0: angle) {
    set_hurtbox(16fx);                      // setHurtbox(32,32) square -> inscribed radius
    set_hitbox(12fx);                       // setHitbox(24,24) square
    move_vel(0, 90deg, 3fx, EASE_LINEAR);   // moveVel(pi/2, 3.0)
    move_vel(60, 90deg, 0fx, EASE_QUAD_IN); // moveVelTime(60, mode1, pi/2, 0)
    spawn girl_fire(f0);
    wait(400);
    move_speed(120, 2fx, EASE_QUAD_IN);     // moveSpeedTime(120, mode1, 2.0)
    wait(60);
    loop { wait(1000); }                    // GirlD01_380/_400 infinite wait
}

// Phantom01d (1509-1527) + Phantom01d_at (1529-1578).
// moveEllipseRel(%RANDRAD, 2deg/f, r10, d0, %ABS_ANGLE, s0) is a fixed-axis
// sine sway; the ABS angle is still the construction default 0 when the ellipse
// is set (moveVel runs afterwards), so the REL offset is vertical.  The ABS
// velocity starts at 0 and at frame 180 is eased to 0.6 over 200 frames
// (mode 3 = quartic in) along ANGLE_PLAYER+pi sampled at that moment.
// Movement and firing stay in one task so the shot reads the just-written position.
async sub phantom() {
    set_hurtbox(14fx);                      // setHurtbox(28,28) square
    set_hitbox(8fx);                        // setHitbox(16,16) square
    var beta: angle = 0deg;                 // %ABS_ANGLE at moveEllipseRel
    var theta: int = rand(65536) - 32768;   // %RANDRAD
    var omega: int = 364;                   // 0.034906585 rad/frame ~= 2deg
    var aim0: angle = aim_player() + 180deg;  // %ANGLE_PLAYER + pi at moveVel
    var aim1: angle = aim0;
    var turn: int = 0;
    var abs_x: fx = $self_x;
    var abs_y: fx = $self_y;
    // Setter applies the initial REL position immediately.
    move_to(0, abs_x, abs_y + 10fx * sin((theta as angle) - beta), EASE_LINEAR);

    var k: int = 0;
    var total_bursts: int = 0;
    var gap: int = 60;
    loop {
        wait(1);
        k = k + 1;
        if k == 180 {
            aim1 = aim_player() + 180deg;   // re-sampled ANGLE_PLAYER + pi
            turn = (aim1 - aim0) as int;
            if turn > 32768 { turn = turn - 65536; }
            if turn < -32768 { turn = turn + 65536; }
        }
        var speed: fx = 0fx;
        var dir: angle = aim0;
        if k >= 180 {
            var tt: fx = 1fx;
            if k < 380 { tt = ((k - 180) as fx) / 200fx; }
            var u: fx = tt * tt * tt * tt;  // mode 3 quartic in
            speed = 0.6fx * u;
            var off: int = ((turn as fx) * u) as int;
            dir = aim0 + (off as angle);
        }
        abs_x = abs_x + speed * cos(dir);
        abs_y = abs_y + speed * sin(dir);
        theta = theta + omega;
        move_to(0, abs_x, abs_y + 10fx * sin((theta as angle) - beta), EASE_LINEAR);

        // Phantom01d_at: wait(60), Easy has a 1/3 chance, then A bursts of
        // 3 shots 5 frames apart; post-burst wait is 60/60/40/20.
        if k == 60 {
            var rank: int = global(GVAR_RANK);
            var ok: int = 1;
            if rank == RANK_EASY && rand(3) != 0 { ok = 0; }
            if ok == 1 {
                total_bursts = 1;
                if rank == RANK_HARD { total_bursts = 4; gap = 40; }
                if rank == RANK_LUNATIC { total_bursts = 8; gap = 20; }
            }
        }
        if total_bursts > 0 && k > 60 {
            var span: int = 15 + gap;       // 3 pre-shot waits + post-burst wait
            var rel: int = k - 60;
            var bi: int = rel / span;
            if bi < total_bursts {
                var within: int = rel - bi * span;
                if within >= 5 && within <= 15 && within % 5 == 0 {
                    var tgt: fx = 2fx;      // !E / !N
                    if global(GVAR_RANK) == RANK_HARD { tgt = 3fx; }
                    if global(GVAR_RANK) == RANK_LUNATIC { tgt = 4fx; }
                    var aim: angle = aim_player();  // etAngle(ANGLE_PLAYER)
                    // ANIM(a=1) reverse: 4*0.2 px behind along the shot angle.
                    _ = fire(TH17_BALL, 4,
                             $self_x - 0.8fx * cos(aim), $self_y - 0.8fx * sin(aim),
                             0.2fx, aim, PHANTOM_ACCEL(tgt), none);
                }
            }
        }
    }
}

// MainSub03a (1081-1094): right-side formation, one Phantom01d per 100 frames
// after the first 60.
async sub formation_right() {
    wait(60);
    _ = spawn_enemy(128fx, 96fx, 400, 0, 1000, 0, phantom());
    wait(100);
    _ = spawn_enemy(160fx, 128fx, 400, 0, 1000, 0, phantom());
    wait(100);
    _ = spawn_enemy(96fx, 144fx, 400, 0, 1000, 0, phantom());
    wait(100);
    _ = spawn_enemy(144fx, 80fx, 400, 0, 1000, 0, phantom());
    wait(100);
    _ = spawn_enemy(80fx, 48fx, 400, 0, 1000, 0, phantom());
}

// MainSub03b (1096-1109): left-side mirror.
async sub formation_left() {
    wait(60);
    _ = spawn_enemy(-80fx, 48fx, 400, 0, 1000, 0, phantom());
    wait(100);
    _ = spawn_enemy(-144fx, 80fx, 400, 0, 1000, 0, phantom());
    wait(100);
    _ = spawn_enemy(-96fx, 144fx, 400, 0, 1000, 0, phantom());
    wait(100);
    _ = spawn_enemy(-160fx, 128fx, 400, 0, 1000, 0, phantom());
    wait(100);
    _ = spawn_enemy(-128fx, 96fx, 400, 0, 1000, 0, phantom());
}

// MainSub03 (1058-1079): one 3000 HP centre GirlD01, both formations, then
// exactly 480 one-frame polls of that enemy's handle.  F0 flips on every death
// and the fresh 4000 HP GirlD01 spawns at signed_random*64 on the same frame.
async sub pattern() {
    wait(OPENING_BUFFER);
    var sgn: int = 1;
    var cur: int = spawn_enemy(0fx, -24fx, 3000, 0, 1000, 0, girl((sgn * F0_BAM) as angle));
    spawn formation_right();
    spawn formation_left();
    for i in 0..480 {
        if enemy_alive(cur) == 0 {
            sgn = -sgn;
            var u: fx = ((rand(65536) - 32768) as fx) / 32768;   // %RANDF2
            cur = spawn_enemy(u * 64fx, -24fx, 4000, 0, 1000, 0,
                              girl((sgn * F0_BAM) as angle));
        }
        wait(1);
    }
}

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
