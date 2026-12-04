const TIME_LIMIT: int = 1520;
const OPENING_BUFFER: int = 120;
const TH17_BALL: int = 416;

// Source st02.ecl.txt:1600-1649 etEx list for Phantom02: ANIM, WAIT 60,
// then VELTIME 80 along the bullet's current angle to the per-rank speed.
xformdef phantom_bullet(target: fx) {
    @60 add_speed(0fx);
    step_speed(target, 80 + 65536 * EASE_LINEAR);
}

// Source st02.ecl.txt:1600-1649 Phantom02_at.
async sub phantom_fire() {
    var rank: int = global(GVAR_RANK);
    var ways: int = 1;
    if rank >= RANK_HARD { ways = 3; }
    var target: fx = 2fx;
    if rank >= RANK_HARD { target = 3fx; }
    if rank == RANK_LUNATIC { target = 4fx; }
    var interval: int = 120;
    if rank >= RANK_HARD { interval = 90; }
    if rank == RANK_LUNATIC { interval = 60; }
    var bursts: int = 1;
    if rank == RANK_NORMAL { bursts = 2; }
    if rank == RANK_HARD { bursts = 3; }
    if rank == RANK_LUNATIC { bursts = 6; }
    var k: int = 0;
    // if($A--) at the tail: A volleys total (A=1 -> one etOn).
    while k < bursts {
        var i: int = 0;
        while i < ways {
            var a: angle = 90deg;
            if i == 1 { a = 60deg; }
            if i == 2 { a = 120deg; }
            // ANIM a=1 birth reverse: 4 frames * 0.2 px/frame behind the origin.
            var bx: fx = $self_x - 0.8fx * cos(a);
            var by: fx = $self_y - 0.8fx * sin(a);
            _ = fire(TH17_BALL, 4, bx, by, 0.2fx, a, phantom_bullet(target), none);
            i = i + 1;
        }
        wait(interval);
        k = k + 1;
    }
}

// Source st02.ecl.txt:1580-1598 Phantom02. REL ellipse r=10, s=0, omega=2deg,
// axis is the ABS-angle snapshot at construction (default 0); ABS moves at
// ANGLE_PLAYER with moveVelTime(160, mode3=quart-in, 1.2).
async sub phantom_main() {
    set_hurtbox(14fx);   // source 28x28 -> inscribed half side
    set_hitbox(8fx);     // source 16x16
    var beta: angle = $self_angle;
    var theta: angle = rand(65536) as angle;   // %RANDRAD initial phase
    var vv: fx = 10fx * sin(theta - beta);
    var ox: fx = -vv * sin(beta);
    var oy: fx = vv * cos(beta);
    move_to(0, $self_x + ox, $self_y + oy, EASE_LINEAR);
    var alpha: angle = atan2($player_y - ($self_y + oy), $player_x - ($self_x + ox));
    spawn phantom_fire();
    var t: int = 0;
    var px: fx = ox;
    var py: fx = oy;
    loop {
        t = t + 1;
        theta = theta + 2deg;
        vv = 10fx * sin(theta - beta);
        var nx: fx = -vv * sin(beta);
        var ny: fx = vv * cos(beta);
        var speed: fx = 1.2fx;
        if t < 160 {
            var u: fx = (t as fx) / 160fx;
            speed = 1.2fx * u * u * u * u;
        }
        move_vel_xy(0, speed * cos(alpha) + (nx - px), speed * sin(alpha) + (ny - py), EASE_LINEAR);
        px = nx;
        py = ny;
        wait(1);
    }
}

// Source st02.ecl.txt:509-560 GirlC01_at; Easy spawns one group, others three.
async sub girl_at() {
    wait(80);
    var rank: int = global(GVAR_RANK);
    var groups: int = 3;
    var hp: int = 300;
    if rank == RANK_EASY {
        groups = 1;
        hp = 100;
    }
    while groups > 0 {
        _ = spawn_enemy($self_x + 32fx, $self_y + 32fx, hp, 0, 1000, 0, phantom_main);
        _ = spawn_enemy($self_x - 32fx, $self_y + 32fx, hp, 0, 1000, 0, phantom_main);
        _ = spawn_enemy($self_x + 48fx, $self_y - 32fx, hp, 0, 1000, 0, phantom_main);
        _ = spawn_enemy($self_x - 48fx, $self_y - 32fx, hp, 0, 1000, 0, phantom_main);
        wait(160);
        groups = groups - 1;
    }
}

// Source st02.ecl.txt:486-507 GirlC01.
async sub girl_main() {
    set_hurtbox(16fx);   // source 32x32
    set_hitbox(12fx);    // source 24x24
    move_vel(0, 90deg, 2fx, EASE_LINEAR);
    move_vel(80, 90deg, 0fx, EASE_QUAD_IN);
    spawn girl_at();
    wait(130);
    move_vel(0, -90deg, 0fx, EASE_LINEAR);
    move_vel(80, -90deg, 0.2fx, EASE_QUAD_IN);
    loop { wait(1000); }
}

// Source st02.ecl.txt:963-970 MainSub01, after the 120-frame opening buffer.
async sub director_pattern() {
    wait(OPENING_BUFFER);
    _ = spawn_enemy(0fx, -24fx, 2000, 0, 1000, 0, girl_main);
    wait(180);
    _ = spawn_enemy(-120fx, -24fx, 2000, 0, 1000, 0, girl_main);
    _ = spawn_enemy(120fx, -24fx, 2000, 0, 1000, 0, girl_main);
}

async sub director_control() {
    set_invuln(65535);
    set_enemy_flag(ENEMY_NO_BODY, 1);
    phase_begin(0, director_pattern, TIME_LIMIT, 0);
    wait_spell();
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0fx, 0fx, 1000, 0, 0, 0, director_control);
    loop { wait(1); }
}
