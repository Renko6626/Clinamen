// TH17 v1.00b Stage 3 midboss-slot formation, MainSub07b (st03.ecl.txt:1187-1206).
// Real enemies: GirlBlueA02 (467-473) / GirlRedA02 (774-780) -> GirlA02 (154-168) ->
// GirlA02_at (170-225). Animal spirits, ANM and sound are omitted per approved scope.
// F/MF boss-slot gate (0x4211ce) is treated as "boss already gone": full formation.

const TIME_LIMIT: int = 1320;
const OPENING_BUFFER: int = 120;

// etSprite(0, 6, 6): type 6, color 6.
const TH17_RING_BALL: int = 448;

// GirlA02: hurtbox 24x24, hitbox 16x16 square -> inscribed radius.
// moveVel(pi/2, 0.8); at frame 60 the non-blocking moveVelTime(120, mode1
// quadratic-in, +-pi/4 mirrored, 2.2). GirlA02_at waits 60 more and fires one
// fixed-down fan ($A = 1, do-while: one etOn). E/N/H/L count 5/9/9/9,
// spacing 50/25/18/15 degrees, speed 1.8/1.8/2.5/3.2.
async sub girl(target: angle) {
    set_hurtbox(12fx);
    set_hitbox(8fx);
    move_vel(0, 90deg, 0.8fx, EASE_LINEAR);
    wait(60);
    move_vel(120, target, 2.2fx, EASE_QUAD_IN);
    wait(60);

    var rank: int = global(GVAR_RANK);
    var n: int = 9;
    var delta: int = 2730;                  // 15 deg
    var speed: fx = 3.2fx;
    var gap: int = 30;
    if rank == RANK_EASY { n = 5; delta = 9102; speed = 1.8fx; gap = 60; }      // 50 deg
    if rank == RANK_NORMAL { delta = 4551; speed = 1.8fx; gap = 60; }           // 25 deg
    if rank == RANK_HARD { delta = 3276; speed = 2.5fx; gap = 40; }             // 18 deg

    // Native F(N,i) = (-1)^i * floor((i+1)/2) * delta around base pi/2 (down).
    for i in 0..n {
        var off: int = ((i + 1) / 2) * delta;
        if i % 2 != 0 { off = -off; }
        var dir: angle = (90deg as int + off) as angle;
        // etEx ANIM(a=1): spawn 4*speed behind the bullet along its own angle.
        _ = fire(TH17_RING_BALL, 6,
                 $self_x - 4fx * speed * cos(dir), $self_y - 4fx * speed * sin(dir),
                 speed, dir, none, none);
    }
    wait(gap);                              // post-volley wait 60/60/40/30
    loop { wait(1000); }                    // GirlA02_216 infinite wait
}

// MainSub07b: 7 rounds x (4 + 4) enemies, 40 then 35 frames apart, HP 140 each.
// Negative x uses F (source motion 45 deg); positive x uses MF (mirrored 135 deg).
async sub pattern() {
    wait(OPENING_BUFFER);
    for r in 0..7 {
        // st03.ecl.txt:1193-1196
        _ = spawn_enemy(-50fx, -24fx, 140, 0, 1000, 0, girl(45deg));    // F GirlBlueA02
        _ = spawn_enemy(50fx, -24fx, 140, 0, 1000, 0, girl(135deg));    // MF GirlRedA02
        _ = spawn_enemy(-150fx, -24fx, 140, 0, 1000, 0, girl(45deg));   // F GirlBlueA02
        _ = spawn_enemy(150fx, -24fx, 140, 0, 1000, 0, girl(135deg));   // MF GirlRedA02
        wait(40);
        // st03.ecl.txt:1198-1201
        _ = spawn_enemy(-64fx, -24fx, 140, 0, 1000, 0, girl(45deg));    // F GirlRedA02
        _ = spawn_enemy(64fx, -24fx, 140, 0, 1000, 0, girl(135deg));    // MF GirlBlueA02
        _ = spawn_enemy(-150fx, -24fx, 140, 0, 1000, 0, girl(45deg));   // F GirlRedA02
        _ = spawn_enemy(150fx, -24fx, 140, 0, 1000, 0, girl(135deg));   // MF GirlBlueA02
        wait(35);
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
