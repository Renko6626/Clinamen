const TIME_LIMIT: int = 1924;
const OPENING_BUFFER: int = 120;
const TH15_BIG_BALL: int = 640; // Source type18; approved modern-catalog alias.

sub death_shot(x: fx, y: fx) {
    // st06:1071-1097: mode1, N=1, M=1/3/5/7; fixed downward layers.
    var rank: int = global(GVAR_RANK);
    var layers: int = 1;
    var top: fx = 2fx;
    if rank == 1 { layers = 3; top = 4fx; }
    if rank == 2 { layers = 5; top = 5fx; }
    if rank == 3 { layers = 7; top = 6fx; }
    for q in 0..layers {
        var speed: fx = top;
        if layers > 1 { speed = top + (1fx-top)*q/(layers-1); }
        // EX2 ANIM a=1: retain -4*velocity displacement; omit birth phase.
        _ = fire(TH15_BIG_BALL, 2, x, y-4*speed,
                 speed, 90deg, none, none);
    }
}

// Each enemy reserves x/y (1/128 px) and a silent-exit flag.
sub save_impact(slot: int, x: fx, y: fx) {
    set_global(slot, (x * 128) as int);
    set_global(slot+1, (y * 128) as int);
}

async sub watch_phantom(handle: int, slot: int) {
    while enemy_alive(handle) == 1 { wait(1); }
    // A damage kill reclaims the owner task, but this watcher belongs to the wave.
    if global(slot+2) == 0 {
        death_shot(global(slot) as fx / 128, global(slot+1) as fx / 128);
    }
}

async sub phantom(slot: int, phase: int) {
    // st06:1049-1050: source diameters 28/16 -> radii 14/8.
    set_hurtbox(14fx);
    set_hitbox(8fx);
    var cx: fx = $self_x;
    var cy: fx = $self_y;
    var age: int = 0;
    // st06:1055-1060: grow the relative orbit, then accelerate its center upward.
    // Reclaim silently above the top edge, beyond the orbit and body radii.
    while $self_y >= -32fx {
        age = age+1;
        var radius: fx = 16fx;
        if age < 180 { radius = 16fx*age/180; }
        if age > 260 {
            var exit_age: int = age-260;
            if exit_age > 120 { exit_age = 120; }
            cy = cy-3fx*exit_age/120;
        }
        // Taking the remainder keeps the fixed-point angle calculation in range.
        var theta: angle = (phase+((age%180)*65536)/180) as angle;
        var nx: fx = cx+radius*cos(theta);
        var ny: fx = cy+radius*sin(theta);
        move_vel_xy(0, nx-$self_x, ny-$self_y, EASE_LINEAR);
        // Velocity integrates before shot collision, so this is the impact point.
        save_impact(slot, nx, ny);
        wait(1);
    }
    set_global(slot+2, 1);
}

async sub pattern() {
    wait(OPENING_BUFFER);
    // Source 699 entry = logical source0; 702 wait120 is retained in addition
    // to the card opening buffer. All four creates in source are enmCreate,
    // not enmCreateM, so no mirror flag is introduced.
    wait(120);
    var x: fx = -160fx;
    for wave in 0..4 {
        for i in 0..32 {
            // 708/718/728/738: distinct signed random X then Y draws.
            var rx: fx = (rand(65536)-32768) as fx / 32768;
            var ry: fx = (rand(65536)-32768) as fx / 32768;
            var px: fx = x+16fx*rx;
            var py: fx = 128fx+32fx*ry;
            var slot: int = 16+(wave*32+i)*3;
            save_impact(slot, px, py);
            var handle: int = spawn_enemy(px, py, 170, 0, 0, 0, phantom(slot, rand(65536)));
            if handle >= 0 { spawn watch_phantom(handle, slot); }
            if wave%2 == 0 { x = x+10fx; }
            else { x = x-10fx; }
            wait(3);
        }
        if wave < 3 { wait(180); }
    }
    // Source main's following wait400/clear is outside the selected entry;
    // the supplied 1800-frame synthetic window leaves the slow tail intact.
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
