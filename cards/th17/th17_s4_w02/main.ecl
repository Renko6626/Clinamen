// TH17 v1.00b Stage 4 MainSub01 (st04.ecl.txt:1113-1133) plus Cir00 (6-22)
// and Cir00_at (24-63). Source has no timeout or clear line; TIME_LIMIT is the
// practice budget from task.md.
// Card t0 = main spawn; pattern task starts one frame later, so the first real
// Cir00 is born at card frame 122 (control 1f + pattern start 1f + 120f buffer).
const TIME_LIMIT: int = 1720;
const OPENING_BUFFER: int = 120;

// etSprite(0, 15, 4): source type 15 / color 4.
const TH17_INVERT_RICE: int = 592;

// Cir00_at (24-63). Emitter config is the source et* block: etNew(0),
// etAim(0,1) fixed-direction fan, etSprite(0,15,4), etCount(0,1,1),
// etAngle(0,0,0.05235988), etSpeed(0,[1.2/1.2/1.8/2.3],1.0), N=M=1 so only
// s0 acts. etEx(0,0,2,1,...) is ANIM birth: keep the 4*speed backward retreat
// along the shot angle (sh_dist), skip the rest of the birth animation.
async sub cir00_at() {
    wait(20);
    var rank: int = global(GVAR_RANK);
    var rounds: int = 30;       // diffI($A, 30, 30, 50, 100)
    var gap: int = 45;          // wait([-1]): E 45 / N 15 / H 9 / LO 7
    var speed: fx = 1.2fx;      // etSpeed s0: E/N 1.2, H 1.8, LO 2.3
    if rank == RANK_NORMAL { gap = 15; }
    if rank == RANK_HARD { rounds = 50; gap = 9; speed = 1.8fx; }
    if rank == RANK_LUNATIC { rounds = 100; gap = 7; speed = 2.3fx; }

    sh_reset(0);
    sh_sprite(0, TH17_INVERT_RICE, 4);
    sh_aim(0, 0);               // etAim(0,1): mode 1, no player angle
    sh_ring(0, 0);
    sh_count(0, 1, 1);
    sh_angle(0, 0deg, 3deg);    // etAngle(0,0,0.05235988); delta unused at N=1
    sh_speed(0, speed, 0fx);
    sh_dist(0, -4fx * speed);   // ANIM a=1 birth retreat
    for i in 0..rounds {
        // Cir00_at_424: etAngle(0,%RANDRAD,0.0) then etOn(0).
        sh_angle(0, rand(65536) as angle, 0deg);
        sh_fire(0);
        wait(gap);
    }
}

// Cir00 (6-22). moveVel(2.7488935 + RANDF2*0.17453292, 1.0) = 157.5deg +-10deg,
// down-left. The main task never returns (Cir00_344/_364 infinite wait); the
// engine removes the enemy when it leaves the field, and its attack task with it.
async sub cir00() {
    set_hurtbox(14fx);          // setHurtbox(28,28) square -> half side
    set_hitbox(8fx);            // setHitbox(16,16) square -> half side
    var u: fx = ((rand(65536) - 32768) as fx) / 32768;   // %RANDF2 in [-1,1)
    var dir: angle = 28672bam + (((u * 1820fx) as int) as angle);  // 157.5deg +-10deg
    move_vel(0, dir, 1fx, EASE_LINEAR);
    spawn cir00_at();
    wait(60);
    loop { wait(1000); }
}

// MainSub01 (1113-1133): diffI($A, 40, 60, 60, 60) spawns; enmCreate args are
// hp 320, score 1000, item 2 (item/economy omitted per TH17 scope). The first
// enmCreate runs immediately, then wait([-1]) = E 15 / N/H/LO 10.
async sub pattern() {
    wait(OPENING_BUFFER);
    var count: int = 40;
    var gap: int = 15;
    if global(GVAR_RANK) != RANK_EASY { count = 60; gap = 10; }
    for i in 0..count {
        var u: fx = ((rand(65536) - 32768) as fx) / 32768;  // %RANDF2
        _ = spawn_enemy(224fx, 32fx + u * 64fx, 320, 0, 1000, 0, cir00);
        wait(gap);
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
