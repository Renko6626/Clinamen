// TH17 v1.00b Stage 3: MainSub00 / MainSub00b Phantom01 left+right wave
// Source: st03.ecl.txt:938-965 (spawn), 1289-1364 (Phantom01, Phantom01_at)

const TIME_LIMIT: int = 1280;
const OPENING_BUFFER: int = 120;
const PHANTOM_HP: int = 220;
const TH17_BALL: int = 416;   // source type 4, row base 416 (base radius 4)

xformdef PHANTOM_BULLET(spd: fx) {
    // Source etEx: ANIM type2 a=1 (4-frame back-step applied via sh_dist),
    // WAIT a=60 (constant for all ranks), VELTIME a=80 to 2.5/4/5/5.
    @60 add_speed(0fx);
    step_speed(spd, 80);
}

async sub phantom_at() {
    var r: int = global(GVAR_RANK);
    var spd: fx = 5fx;
    var first_wait: int = 10;
    var round_wait: int = 20;
    var rounds: int = 20;
    var left: int = 0;
    if (r == 0) { spd = 2.5fx; first_wait = 60; round_wait = 60; rounds = 3; }
    if (r == 1) { spd = 4fx; first_wait = 60; round_wait = 60; rounds = 3; }
    if (r == 2) { spd = 5fx; first_wait = 10; round_wait = 35; rounds = 8; }
    sh_reset(0);
    sh_aim(0, 1);
    sh_sprite(0, TH17_BALL, 4);
    sh_count(0, 1, 1);
    sh_angle(0, 0deg, 10deg);
    sh_speed(0, 0.2fx, 1fx);
    sh_dist(0, -0.8fx);
    sh_xform(0, PHANTOM_BULLET(spd));
    wait(first_wait);
    left = rounds;
    while (left > 0) {
        left = left - 1;
        // Easy only: one-in-three gate; a skipped round also skips its round wait.
        if (r == 0 && rand(3) != 0) { continue; }
        for i in 0..3 {
            wait(1);
            sh_fire(0);
        }
        wait(round_wait);
    }
}

async sub phantom_main(mirror: int) {
    set_hurtbox(14fx);
    set_hitbox(8fx);
    if (mirror == 0) {
        move_vel(0, 45deg, 1fx, EASE_LINEAR);
        move_vel(120, 0deg, 4fx, EASE_LINEAR);
    } else {
        move_vel(0, 135deg, 1fx, EASE_LINEAR);
        move_vel(120, 180deg, 4fx, EASE_LINEAR);
    }
    spawn phantom_at();
    wait(180);
    loop { wait(1000); }
}

// y = 32 + rand_signed * 32, one draw per enemy; source RANDF2 in [-1, 1).
// 00 and 00b are both roots of the source wave; spawn both as siblings so that
// the engine's born-frame delay applies equally and the two sides stay in lockstep.
async sub phantom_left_wave() {
    for i in 0..7 {
        _ = spawn_enemy(-216fx, 32fx + ((rand(65536) - 32768) as fx) / 1024fx,
                        PHANTOM_HP, 0, 1000, 0, phantom_main(0));
        wait(40);
    }
    _ = spawn_enemy(-216fx, 32fx + ((rand(65536) - 32768) as fx) / 1024fx,
                    PHANTOM_HP, 0, 1000, 0, phantom_main(0));
}

async sub phantom_right_wave() {
    for i in 0..8 {
        _ = spawn_enemy(216fx, 32fx + ((rand(65536) - 32768) as fx) / 1024fx,
                        PHANTOM_HP, 0, 1000, 0, phantom_main(1));
        wait(40);
    }
}

async sub phantom_pattern() {
    wait(OPENING_BUFFER);
    spawn phantom_left_wave();
    spawn phantom_right_wave();
}

async sub control() {
    set_invuln(65535);
    set_enemy_flag(ENEMY_NO_BODY, 1);
    phase_begin(0, phantom_pattern, TIME_LIMIT, 0);
    wait_spell();
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0fx, 0fx, 1000, 0, 0, 0, control);
    loop { wait(600); }
}
