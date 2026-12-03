// TH17 v1.00b st01.ecl::MainSub08 (s1188-1204) + async MainSub08b (s1206-1220);
// closures GirlRedA01 (s789-795) / GirlBlueA01 (s384-390) / GirlB01 (s315-321)
// -> GirlA01 (s58-74) -> GirlA01_at (s76-133). Source has no native timeout.
const TIME_LIMIT: int = 1520;
const TH18_BALL: int = 416; // source etSprite type4, radius4; source color 6

// GirlA01_at. Source !NHL gate is applied by the caller (Easy never enters).
async sub a01_shoot() {
    var rank: int = global(GVAR_RANK);
    var w: int = 160 + rand(60);        // source !N 160+($RAND%60)
    if rank == 2 { w = 40 + rand(60); } // source !H
    if rank == 3 { w = 1 + rand(60); }  // source !LO
    wait(w);
    var n: int = 1;                     // etCount 1/1/1/3
    var speed: fx = 1.5fx;              // etSpeed s0 1.5/1.5/3.0/4.0
    var rounds: int = 1;                // diffI($A,1,1,1,3)
    var gap: int = 30;
    if rank == 2 { speed = 3fx; }
    if rank == 3 { n = 3; speed = 4fx; rounds = 3; gap = 60; }
    sh_reset(0);
    sh_sprite(0, TH18_BALL, 6);          // etSprite(0,4,6)
    sh_aim(0, 1);                        // etAim(0,0): aimed fan
    sh_ring(0, 0);
    sh_count(0, n, 1);                   // etCount(0,[-1],1)
    sh_angle(0, 0deg, 30deg);            // etAngle(0,0.0,0.5235988)
    sh_speed(0, speed, 0fx);             // M=1: first endpoint only
    // etEx(0,0,2,1,...): type2 ANIM a=1 retro-displaces 4*velocity; animation
    // slowdown, no-hit window and attached waits are omitted per policy.
    sh_dist(0, -4fx * speed);
    for i in 0..rounds {
        var roll: int = rand(3);         // source evaluates $RAND%3 on every pass
        // unless (($DIFF >= 2) || (($RAND % 3) == 0)) goto skip
        if rank >= 2 || roll == 0 { sh_fire(0); }
        wait(gap);
    }
}

// GirlA01 (s58-74). enmCreateM children carry the mirror flag: absolute
// velocity angle reflects across the y axis (45deg -> 135deg); 90deg unchanged.
async sub girl_a01(mirror: int) {
    set_hurtbox(12fx);                    // setHurtbox(24,24): half side
    set_hitbox(8fx);                      // setHitbox(16,16): half side
    move_vel(0, 90deg, 1fx, EASE_LINEAR); // moveVel(1.5707964,1.0)
    wait(30);
    var aim: angle = 45deg;               // moveVelTime target 0.7853982 rad
    if mirror != 0 { aim = 135deg; }
    move_vel(120, aim, 1.5fx, EASE_QUAD_IN); // moveVelTime(120,1,0.7853982,1.5)
    if global(GVAR_RANK) != 0 { spawn a01_shoot(); } // !NHL @GirlA01_at()
    loop { wait(1000); }
}

// MainSub08 body, x = -120 / -56; GirlB01 tail at -56. Source creates one pair
// per 30 frames after a 100-frame entry wait, then the tail.
async sub right_branch() {
    wait(100);
    for i in 0..8 {
        _ = spawn_enemy(-120fx, -32fx, 120, 0, 0, 0, girl_a01(0)); // GirlRedA01
        _ = spawn_enemy(-56fx, -32fx, 120, 0, 0, 0, girl_a01(0));  // GirlBlueA01
        wait(30);
    }
    _ = spawn_enemy(-56fx, -32fx, 120, 0, 0, 0, girl_a01(0)); // GirlB01
}

// MainSub08b, x = +120 / +56 with mirror create; tail at +120.
async sub left_branch() {
    wait(100);
    for i in 0..8 {
        _ = spawn_enemy(120fx, -32fx, 120, 0, 0, 0, girl_a01(1)); // GirlRedA01 M
        _ = spawn_enemy(56fx, -32fx, 120, 0, 0, 0, girl_a01(1));  // GirlBlueA01 M
        wait(30);
    }
    _ = spawn_enemy(120fx, -32fx, 120, 0, 0, 0, girl_a01(1)); // GirlB01 M
}

// Both branches first run on the same frame (source starts them together);
// the source entry wait(100) lives in each branch so the 120-frame opening
// buffer is added once.
async sub pattern() {
    wait(120);
    spawn right_branch();
    spawn left_branch();
}

async sub boss_main() {
    set_invuln(65535);
    set_enemy_flag(ENEMY_NO_BODY, 1);
    phase_begin(0, pattern, TIME_LIMIT, 0);
    wait_spell();
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0fx, 0fx, 1000, 0, 0, 0, boss_main);
    loop { wait(600); }
}
