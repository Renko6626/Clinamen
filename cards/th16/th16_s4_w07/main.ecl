// TH16 v1.00a stage 4, MainSub05 wave (GirlA01/A03/A02/A04, three rounds).
// Source: st04.ecl.txt:1632-1682 (MainSub05) and 335-813 (GirlA01..A04 deps).
// Source S=0 is MainSub05 entry; this card places it after OPENING_BUFFER.

const TIME_LIMIT: int = 2400;
const OPENING_BUFFER: int = 120;

// Spawn schedule (MainSub05): each round
//   9 x GirlA01 x=-192+48i (right sweep), 7 x GirlA03 x=192-64i, 3f apart, then wait(100)
//   9 x GirlA02M x=-192+48i (mirrored, left sweep), 7 x GirlA04 x=192-64i, 3f apart, wait(100)
// Round length 496 frames; 3 rounds -> 1488. main() clears the field 300 frames later.

// ---------------------------------------------------------------- volley helpers

// Source etCount/etSpeed: layer speed v(q) = s0 + (s1-s0)*q/(M-1); M=1 uses s0 only.
// Every source emitter here carries etEx(type 2, a=1) ANIM; its birth retreat
// (position -= 4*velocity) is kept per the approved policy.
sub fire_line(x: fx, y: fx, a: angle, layers: int, s0: fx, s1: fx, shape: int, color: int) {
    for q in 0..layers {
        var speed: fx = s0;
        if layers > 1 {
            speed = s0 + (s1 - s0) * (q as fx) / ((layers - 1) as fx);
        }
        var sx: fx = x - 4.0fx * speed * cos(a);
        var sy: fx = y - 4.0fx * speed * sin(a);
        _ = fire(shape, color, sx, sy, speed, a, none, none);
    }
}

// GirlA04 0x200000 VELTIME(a=60, r=0.8/0.9/1.0, s<=-999990 keeps the birth angle):
// scalar speed ramps to r along the fixed birth direction.
xformdef VELTIME_TO(target: fx) {
    step_speed(target, 60 + 65536 * EASE_LINEAR);
}

// Source etAim mode 3 fixed ring: angle = base + (i*65536)/n + q*delta; delta=0 here.
sub fire_ring_vt(x: fx, y: fx, base: angle, n: int, layers: int, s0: fx, s1: fx, vt: fx)
{
    for q in 0..layers {
        var speed: fx = s0;
        if layers > 1 {
            speed = s0 + (s1 - s0) * (q as fx) / ((layers - 1) as fx);
        }
        for i in 0..n {
            var a: angle = base + (((i * 65536) / n) as angle);
            var sx: fx = x - 4.0fx * speed * cos(a);
            var sy: fx = y - 4.0fx * speed * sin(a);
            _ = fire(TH16_RICE, 2, sx, sy, speed, a, VELTIME_TO(vt), none);
        }
    }
}

// ---------------------------------------------------------------- attack subs
// Source time labels are kept as cumulative waits (age measured from enemy spawn).

// GirlA01_at (369-412): slot0, etAim 1 (fixed fan), type 8 color 6, 90 deg,
// 5 shots 5f apart then wait(30), 40 cycles. First shot at age 60.
async sub girl_a01_at() {
    var rank: int = global(GVAR_RANK);
    var layers: int = 1;
    var s0: fx = 1.5fx;                       // E 1.5 / N 2.0 / H,L 3.5
    if rank >= 1 { s0 = 2.0fx; }
    if rank >= 2 { layers = 2; s0 = 3.5fx; }
    wait(60);
    for k in 0..40 {
        for j in 0..5 {
            fire_line($self_x, $self_y, 90deg, layers, s0, 2.2fx, TH16_RICE, 6);
            wait(5);
        }
        wait(30);
    }
}

// GirlA01_at2 (414-451): slot1, etAim 0 (aimed fan), type 8 color 2, one shot per
// 60f for 40 cycles. N:1 layer 2.2, H:1 layer 3.0, L:2 layers 3.5/2.2.
async sub girl_a01_at2() {
    var rank: int = global(GVAR_RANK);
    var layers: int = 1;
    var s0: fx = 2.2fx;
    if rank >= 2 { s0 = 3.0fx; }
    if rank >= 3 { layers = 2; s0 = 3.5fx; }
    wait(160);
    for k in 0..40 {
        var a: angle = atan2($player_y - $self_y, $player_x - $self_x);
        fire_line($self_x, $self_y, a, layers, s0, 2.2fx, TH16_RICE, 2);
        wait(60);
    }
}

// GirlA02_at (498-541): slot0, etAim 0 (aimed), type 4 color 6,
// 3 shots 3f apart then wait(50), 40 cycles. E/N/H:1 layer, L:2 layers.
async sub girl_a02_at() {
    var rank: int = global(GVAR_RANK);
    var layers: int = 1;
    var s0: fx = 1.5fx;
    if rank == 1 { s0 = 2.2fx; }
    if rank == 2 { s0 = 3.0fx; }
    if rank == 3 { layers = 2; s0 = 3.5fx; }
    wait(60);
    for k in 0..40 {
        for j in 0..3 {
            var a: angle = atan2($player_y - $self_y, $player_x - $self_x);
            fire_line($self_x, $self_y, a, layers, s0, 1.8fx, TH16_BALL, 6);
            wait(3);
        }
        wait(50);
    }
}

// GirlA02_at2 (543-580): slot1, etAim 1 (fixed fan), type 8 color 2, 90 deg,
// one shot per 20f for 40 cycles. N:1 layer 2.0, H:2 layers 2.4/2.2, L:2 layers 3.0/2.2.
async sub girl_a02_at2() {
    var rank: int = global(GVAR_RANK);
    var layers: int = 1;
    var s0: fx = 2.0fx;
    if rank >= 2 { layers = 2; s0 = 2.4fx; }
    if rank >= 3 { s0 = 3.0fx; }
    wait(60);
    for k in 0..40 {
        fire_line($self_x, $self_y, 90deg, layers, s0, 2.2fx, TH16_RICE, 2);
        wait(20);
    }
}

// GirlA03_at (615-668): slot0, etAim 0 (aimed fan), type 8 color 6,
// 3 cycles; each sets a fresh +-10 deg center offset, bursts diffI(B)=1/3/3/3
// shots 3f apart, then waits 140/70/35/35.
async sub girl_a03_at() {
    var rank: int = global(GVAR_RANK);
    var layers: int = 1;
    var s0: fx = 1.5fx;                       // E 1.5 / N 2.8 / H,L 3.5
    var burst: int = 1;                       // E 1 / N,H,L 3
    var pause: int = 140;                     // E 140 / N 70 / H,L 35
    if rank == 1 { s0 = 2.8fx; burst = 3; pause = 70; }
    if rank == 2 { s0 = 3.5fx; burst = 3; pause = 35; }
    if rank == 3 { layers = 2; s0 = 3.5fx; burst = 3; pause = 35; }
    wait(60);
    for k in 0..3 {
        var r: int = rand(65536);
        var u: fx = (r - 32768) as fx / 32768;   // signed unit, RANDF2 range
        var off: int = (1820fx * u) as int;      // +-10 deg in BAM
        for j in 0..burst {
            var a: angle = atan2($player_y - $self_y, $player_x - $self_x)
                + (off as angle);
            fire_line($self_x, $self_y, a, layers, s0, 2.2fx, TH16_RICE, 6);
            wait(3);
        }
        wait(pause);
    }
}

// GirlA04_at (742-813): slot0, etAim 3 (fixed ring), type 8 color 2,
// ring base 90+-10 deg each cycle, 30 cycles; one volley then wait(3)+150/50/50/40.
// Layers: E 1, N/H/L 2. VELTIME target speed 0.8/0.8/0.9/1.0.
async sub girl_a04_at() {
    var rank: int = global(GVAR_RANK);
    var n: int = 3;                           // E 3 / N,H,L 8
    var layers: int = 1;
    var s0: fx = 1.5fx;                       // E 1.5 / N 3.5 / H,L 3.8
    var vt: fx = 0.8fx;
    var pause: int = 150;                     // E 150 / N,H 50 / L 40
    if rank == 1 { n = 8; layers = 2; s0 = 3.5fx; pause = 50; }
    if rank == 2 { n = 8; layers = 2; s0 = 3.8fx; vt = 0.9fx; pause = 50; }
    if rank == 3 { n = 8; layers = 2; s0 = 3.8fx; vt = 1.0fx; pause = 40; }
    wait(60);
    for k in 0..30 {
        var r: int = rand(65536);
        var u: fx = (r - 32768) as fx / 32768;
        var off: int = (1820fx * u) as int;
        var base: angle = 90deg + (off as angle);
        fire_ring_vt($self_x, $self_y, base, n, layers, s0, 2.2fx, vt);
        wait(3);
        wait(pause);
    }
}

// ---------------------------------------------------------------- enemy main subs
// Source *_F subs: setHurtbox(24,24)/setHitbox(16,16) -> radius 12/8; movement
// timeline from lines 345-367 / 592-613 / 474-496 / 719-740.

async sub girl_a01_main() {
    set_invuln(60);    // GirlA01_color disables damage during the entry fade.
    set_hurtbox(12fx);
    set_hitbox(8fx);
    spawn girl_a01_at();
    if global(GVAR_RANK) >= 1 { spawn girl_a01_at2(); }
    move_vel(0, 90deg, 0.5fx, EASE_LINEAR);
    wait(60);
    move_vel(60, 45deg, 1.5fx, EASE_LINEAR);
    wait(60);
    move_vel(60, 0deg, 2.5fx, EASE_LINEAR);
    loop {
        wait(1);
        if $self_x < -192fx || $self_x > 192fx
            || $self_y < 0fx || $self_y > 448fx { return; }
    }
}

// enmCreateM: child mirror=1 -> movement angles mirrored across the vertical axis
// (90 -> 90, 45 -> 135, 0 -> 180); firing angles are not mirrored.
async sub girl_a02_main() {
    set_invuln(60);    // GirlA01_color disables damage during the entry fade.
    set_hurtbox(12fx);
    set_hitbox(8fx);
    spawn girl_a02_at();
    if global(GVAR_RANK) >= 1 { spawn girl_a02_at2(); }
    move_vel(0, 90deg, 0.5fx, EASE_LINEAR);
    wait(60);
    move_vel(60, 135deg, 1.5fx, EASE_LINEAR);
    wait(60);
    move_vel(60, 180deg, 2.5fx, EASE_LINEAR);
    loop {
        wait(1);
        if $self_x < -192fx || $self_x > 192fx
            || $self_y < 0fx || $self_y > 448fx { return; }
    }
}

async sub girl_a03_main() {
    set_invuln(60);    // GirlA01_color disables damage during the entry fade.
    set_hurtbox(12fx);
    set_hitbox(8fx);
    spawn girl_a03_at();
    move_vel(0, 90deg, 0.5fx, EASE_LINEAR);
    wait(60);
    move_vel(60, 90deg, 2.0fx, EASE_LINEAR);
    wait(80);                                  // source t=140: sample direction
    var r: int = rand(65536);
    var u: fx = (r - 32768) as fx / 32768;
    var off: int = (5461fx * u) as int;        // +-30 deg (pi/6) in BAM
    var turn: angle = 90deg + (off as angle);
    wait(80);                                  // source t=220
    move_vel(60, turn, -2.0fx, EASE_LINEAR);   // decelerate, reverse upward
    loop {
        wait(1);
        if $self_x < -192fx || $self_x > 192fx
            || $self_y < 0fx || $self_y > 448fx { return; }
    }
}

async sub girl_a04_main() {
    set_invuln(60);    // GirlA01_color disables damage during the entry fade.
    set_hurtbox(12fx);
    set_hitbox(8fx);
    spawn girl_a04_at();
    move_vel(0, 90deg, 0.5fx, EASE_LINEAR);
    wait(60);
    move_vel(60, 90deg, 0.5fx, EASE_LINEAR);
    wait(190);                                 // source t=250: sample direction
    var r: int = rand(65536);
    var u: fx = (r - 32768) as fx / 32768;
    var off: int = (5461fx * u) as int;
    var turn: angle = 90deg + (off as angle);
    wait(190);                                 // source t=440
    move_vel(60, turn, -1.0fx, EASE_LINEAR);   // decelerate, reverse upward
    loop {
        wait(1);
        if $self_x < -192fx || $self_x > 192fx
            || $self_y < 0fx || $self_y > 448fx { return; }
    }
}

// ---------------------------------------------------------------- wave + shell

async sub wave() {
    wait(OPENING_BUFFER);
    for round in 0..3 {
        for i1 in 0..9 {
            _ = spawn_enemy((-192 + i1 * 48) as fx, 32fx, 200, 0, 1000, 0, girl_a01_main);
            wait(3);
        }
        wait(100);
        for i2 in 0..7 {
            _ = spawn_enemy((192 - i2 * 64) as fx, 32fx, 200, 0, 1000, 0, girl_a03_main);
            wait(3);
        }
        wait(100);
        for i3 in 0..9 {
            _ = spawn_enemy((-192 + i3 * 48) as fx, 32fx, 200, 0, 1000, 0, girl_a02_main);
            wait(3);
        }
        wait(100);
        for i4 in 0..7 {
            _ = spawn_enemy((192 - i4 * 64) as fx, 32fx, 200, 0, 1000, 0, girl_a04_main);
            wait(3);
        }
        wait(100);
    }
    wait(300);                                 // main(): wait(300) then enmKillAll
    kill_all_enemies(KILL_SILENT);
}

async sub control() {
    set_invuln(65535);
    set_enemy_flag(ENEMY_NO_BODY, 1);
    phase_begin(0, wave, TIME_LIMIT, 0);
    wait_spell();
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0fx, 0fx, 1000, 0, 0, 0, control);
    loop { wait(600); }
}
