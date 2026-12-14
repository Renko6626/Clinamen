// TH17 v1.00b Extra 道中 MainSub02 (st07.ecl.txt:997-1020) and its closure:
// MainSub02b 1022-1027, Cir00 8-24, Cir00_at 26-47, GirlD01 625-647,
// GirlD01_at 649-673, GirlD01_at2 675-697.
// Dropped: anm*/dropExtra visuals and items, animal spirits. Kept: real enemies,
// HP, hurt/hit boxes, firing, stops on kill.

const TIME_LIMIT: int = 1370;   // 120 practice buffer + 1250 source segment
const OPENING_BUFFER: int = 120;

const CIR_HP: int = 320;
const CIR_SCORE: int = 1000;
const GIRL_HP: int = 1600;

// GirlD01_at EX: ANIM(1) then WAIT 120, then VELTIME a=60 r=4.0 along current angle.
xformdef GIRL_SLOW_RUSH {
    wait(120);
    step_speed(4fx, 60 + 65536 * EASE_LINEAR);
}

// Cir00_at: 60 shots, one every 12 frames after wait(20); etAim(1) fixed
// direction, etSprite 15/4, speed 2.0, ANIM(a=1) backs the spawn 4*2px along
// the shot angle.
async sub cir00_at() {
    wait(20);
    var shots: int = 60;
    while shots > 0 {
        var a: int = rand(65536);   // RANDRAD: signed full turn
        _ = fire(TH17_INVERT_RICE, 4,
                 $self_x - 8fx * cos(a as angle),
                 $self_y - 8fx * sin(a as angle),
                 2fx, a as angle, none, none);
        shots = shots - 1;
        wait(12);
    }
}

// Cir00: source setHurtbox(28,28)/setHitbox(16,16) -> half sides.
// moveVel(157.5deg +-10deg, 1.0) under enmCreateM mirror: x component negated,
// i.e. the same speed on the mirrored angle 22.5deg -+10deg.
async sub cir00() {
    set_hurtbox(14fx);
    set_hitbox(8fx);
    var off: int = (rand(65536) - 32768) * 1820 / 32768;
    move_vel(0, (4096 - off) as angle, 1fx, EASE_LINEAR);
    spawn cir00_at();
    wait(60);
    loop { wait(1000); }
}

// GirlD01_at: wait(60), then 10 waves every 30 frames of a 5-way player-aimed
// fan (+-80deg), sprite 33/1, speed 0.6, etDist 16 with ANIM backoff 2.4 ->
// net 13.6. EX WAIT 120 then VELTIME 60 frames to speed 4 (GIRL_SLOW_RUSH).
async sub girl_d01_at() {
    wait(60);
    sh_reset(0);
    sh_sprite(0, TH17_GLOW_BALL, 1);
    sh_ring(0, 0);
    sh_aim(0, 1);
    sh_count(0, 5, 1);
    sh_angle(0, 0deg, 40deg);
    sh_speed(0, 0.6fx, 0fx);
    sh_dist(0, 13.6fx);
    sh_xform(0, GIRL_SLOW_RUSH);
    var waves: int = 10;
    while waves > 0 {
        sh_fire(0);
        waves = waves - 1;
        wait(30);
    }
}

// GirlD01_at2: 10 waves every 40 frames of a 48-way fixed ring (mode 3,
// single layer so the 20deg step is unused), sprite 6/4, speed 2.4,
// etDist 48 with ANIM backoff 9.6 -> net 38.4.
async sub girl_d01_at2() {
    wait(60);
    sh_reset(0);
    sh_sprite(0, TH17_RING_BALL, 4);
    sh_ring(0, 1);
    sh_count(0, 48, 1);
    sh_angle(0, 0deg, 20deg);
    sh_speed(0, 2.4fx, 0fx);
    sh_dist(0, 38.4fx);
    var waves: int = 10;
    while waves > 0 {
        sh_fire(0);
        waves = waves - 1;
        wait(40);
    }
}

// GirlD01: source setHurtbox(32,32)/setHitbox(24,24) -> half sides.
// moveVel(90deg, 3.0), moveVelTime(60, mode1 quad-in, 90deg, 0.0), both async
// attacks, then wait(400), moveSpeedTime(120, mode1, 2.0), wait(60), idle.
async sub girl_d01() {
    set_hurtbox(16fx);
    set_hitbox(12fx);
    move_vel(0, 90deg, 3fx, EASE_LINEAR);
    move_vel(60, 90deg, 0fx, EASE_QUAD_IN);
    spawn girl_d01_at();
    spawn girl_d01_at2();
    wait(400);
    move_speed(120, 2fx, EASE_QUAD_IN);
    wait(60);
    loop { wait(1000); }
}

// MainSub02 spawn line: parent is the stage task (0,0), so enmCreateM's
// relative position is absolute; mirror only enters through Cir00's motion.
sub spawn_cir00() {
    var y: fx = 32fx + ((rand(65536) - 32768) as fx) / 512;   // 32 + 64*RANDF2
    _ = spawn_enemy(-224fx, y, CIR_HP, 0, CIR_SCORE, 0, cir00);
}

async sub girl_later() {
    wait(300);
    _ = spawn_enemy(0fx, -48fx, GIRL_HP, 0, 1000, 0, girl_d01);
}

// MainSub02: 30 spawns at 14-frame spacing, one more at t=420 plus 20 spaced
// from t=420, then three at t=700 (54 total).
async sub pattern() {
    wait(OPENING_BUFFER);
    spawn girl_later();
    var i: int = 0;
    while i < 30 {
        spawn_cir00();
        i = i + 1;
        wait(14);
    }
    spawn_cir00();
    i = 0;
    while i < 20 {
        spawn_cir00();
        i = i + 1;
        wait(14);
    }
    spawn_cir00();
    spawn_cir00();
    spawn_cir00();
    loop { wait(1); }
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
