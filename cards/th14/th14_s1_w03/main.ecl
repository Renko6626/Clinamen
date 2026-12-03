// TH14 v1.00b Stage 1 wave 3, entry st01.ecl.txt:813-822 MainSub02.
// Independent practice wave. Source frame 0 = first GirlC01 creation (st01:815);
// card shell waits OPENING_BUFFER before that point.
// Source type -> TH14_* mapping per transcribe/th14/bullet-types.md (0-23 same slot).

const TIME_LIMIT: int = 2524;
const OPENING_BUFFER: int = 120;

const TH14_KUNAI: int = 496; // Native type 7.

// default.ecl.txt:53-92: Lunatic fairy death spawns three aimed kunai, five frames apart.
// The director owns this task, so the fairy disappearing cannot cancel its death shots.
async sub fairy_death_watch(target: int) {
    var x: fx = 0fx;
    var y: fx = 0fx;
    while enemy_alive(target) != 0 {
        x = enemy_x(target);
        y = enemy_y(target);
        wait(1);
    }
    // All watched fairy scripts stay alive until killed or the engine culls them
    // at its far bounds (x +/-448, y -256..704). Ignore natural culling there.
    if x < -440fx || x > 440fx || y < -248fx || y > 696fx { return; }
    for shot in 0..3 {
        var a: angle = atan2($player_y - y, $player_x - x);
        _ = fire(TH14_KUNAI, 2, x - 12fx * cos(a), y - 12fx * sin(a), 3fx, a, none, none);
        wait(5);
    }
}

sub spawn_fairy(x: fx, y: fx, mirror: int) {
    var target: int = spawn_enemy(x, y, 80, 0, 0, 0, fairy(mirror));
    if target != -1 && global(GVAR_RANK) == RANK_LUNATIC {
        spawn fairy_death_watch(target);
    }
}

const TH14_BALL2: int = 432;      // source type 5
const TH14_RING_BALL: int = 448;  // source type 6
const TH14_RICE: int = 480;       // source type 8

// Source EX type 2 (ANIM, a=1) on every emitter below: birth position -= 4*velocity.
// The birth animation itself is omitted per the shared policy; the displacement is kept.
sub fire_one(shape: int, color: int, speed: fx, a: angle) {
    var back: fx = -4fx * speed;
    var x: fx = $self_x + back * cos(a);
    var y: fx = $self_y + back * sin(a);
    _ = fire(shape, color, x, y, speed, a, none, none);
}

// etAim mode 0/1 fan: F(N,i) = 0,-d,+d,-2d,+2d... (aim-modes.md).
sub fire_fan(shape: int, color: int, n: int, spread: angle, speed: fx, aim: angle) {
    var step: int = spread as int;
    for i in 0..n {
        var off: int = 0;
        if n % 2 == 0 {
            off = (i / 2) * step + step / 2;
        } else {
            off = ((i + 1) / 2) * step;
        }
        if i % 2 != 0 { off = -off; }
        fire_one(shape, color, speed, ((aim as int) + off) as angle);
    }
}

// etAim mode 0, count=1, multiple speed layers on one aim angle.
sub fire_layers_aim(shape: int, color: int, m: int, s0: fx, s1: fx, aim: angle) {
    for q in 0..m {
        var v: fx = s0;
        if m > 1 { v = s0 + (s1 - s0) * q / (m - 1); }
        fire_one(shape, color, v, aim);
    }
}

// Source 424 mirror: at the writing point flip movement angle theta -> pi - theta.
sub mv(dur: int, a: angle, speed: fx, easing: int, mirror: int) {
    var aa: angle = a;
    if mirror != 0 { aa = 180deg - a; }
    move_vel(dur, aa, speed, easing);
}

// st01.ecl.txt:343-366 GirlC01 (called by both GirlC01 instances).
async sub girl_c01(mirror: int) {
    set_hurtbox(16fx);                    // st01:351 setHurtbox(32,32) -> r 16
    set_hitbox(12fx);                     // st01:352 setHitbox(24,24) -> r 12
    // st01:353-354 FINAL_X > 0 -> mirror; passed in as the entry snapshot.
    mv(0, 45deg, 3fx, EASE_LINEAR, mirror);          // st01:356 moveVel(0.7853982,3.0)
    mv(80, 0deg, 1fx, EASE_QUAD_IN, mirror);         // st01:357 moveVelTime(80,1,0,1.0)
    spawn girl_c01_at();                             // st01:358 async
    wait(60);                                        // st01:359
    loop { wait(1000); }                             // st01:361-364
}

// st01.ecl.txt:368-423 GirlC01_at
async sub girl_c01_at() {
    var r: int = global(GVAR_RANK);
    var cnt: int = 1;      // st01:375-384 E1 N1 H3 L5
    var bursts: int = 1;   // st01:388 diffI(1,3,6,12)
    var gap: int = 4;      // st01:398-407 E4 N4 H2 L1
    var tail: int = 60;    // st01:410-419 E60 N60 H30 L20
    var base: fx = 1fx;    // st01:391 diffF(1,1,2,3)
    if r == 2 { cnt = 3; bursts = 6; gap = 2; tail = 30; base = 2fx; }
    if r >= 3 { cnt = 5; bursts = 12; gap = 1; tail = 20; base = 3fx; }
    wait(60);                                        // st01:371
    for b in 0..bursts {
        var spd: fx = base;                          // st01:391 reset per burst
        for c in 0..12 {
            // st01:372-387 aimed fan, type8 color6, spread 5deg
            fire_fan(TH14_RICE, 6, cnt, 5deg, spd, aim_player());
            spd = spd + 0.1fx;                       // st01:396 after etSpeed
            wait(gap);
        }
        wait(tail);
    }
}

// st01.ecl.txt:196-221 GirlB01
async sub girl_b01() {
    set_hurtbox(16fx);                    // st01:204
    set_hitbox(12fx);                     // st01:205
    // st01:206-208 FINAL_X = 0 is not > 0, so no mirror.
    mv(0, 90deg, 2.3fx, EASE_LINEAR, 0);             // st01:209 moveVel(1.5707964,2.3)
    // st01:210 moveVelTime(80,1,-999999,0): -999999 angle sentinel keeps heading,
    // mode 1 = quad-in deceleration to speed 0.
    move_speed(80, 0fx, EASE_QUAD_IN);
    spawn girl_b01_at();                             // st01:211
    wait(180);                                       // st01:212
    mv(80, 22.5deg, 1fx, EASE_QUAD_IN, 0);           // st01:213 moveVelTime(80,1,0.3926991,1.0)
    wait(60);                                        // st01:214
    loop { wait(1000); }                             // st01:216-219
}

// st01.ecl.txt:223-251 GirlB01_at
async sub girl_b01_at() {
    var r: int = global(GVAR_RANK);
    var n1: int = 6;   var m1: int = 1;   var s1: fx = 1.2fx;  // st01:238 etCountD/etSpeedD
    var m0: int = 5;   var s0: fx = 1.2fx;                     // st01:230/232
    var waves: int = 1;                                        // st01:243 diffI(1,3,3,3)
    if r >= 1 { waves = 3; }
    if r == 2 { n1 = 24; m1 = 2; s1 = 2.2fx; m0 = 1; s0 = 2.2fx; }
    if r >= 3 { n1 = 32; m1 = 3; s1 = 3.2fx; m0 = 3; s0 = 3.2fx; }
    wait(60);                                        // st01:226
    // st01:239 %RANDRAD, sampled once at emitter-1 configuration.
    var rb: int = rand(65536) - 32768;
    // st01:235-242 etOn(1): fixed ring, type8 color4, spread 3deg as layer rotation.
    // Emit each speed layer in native order. Bulk ring emission keeps the
    // 32-by-3 Lunatic volley within the VM budget without spreading it over frames.
    sh_reset(1);
    sh_sprite(1, TH14_RICE, 4);
    sh_ring(1, 1);
    sh_count(1, n1, 1);
    for q in 0..m1 {
        var v: fx = s1;
        if m1 > 1 { v = s1 + (1fx - s1) * q / (m1 - 1); }
        sh_speed(1, v, 0fx);
        sh_dist(1, -4fx * v);
        sh_angle(1, (rb + q * (3deg as int)) as angle, 0deg);
        sh_fire(1);
    }
    for w in 0..waves {
        // st01:245-248 etOn(0): aimed, 1 path x m0 speed layers, type6 color6.
        fire_layers_aim(TH14_RING_BALL, 6, m0, s0, 1fx, aim_player());
        wait(40);
    }
}

// st01.ecl.txt:34-80 GirlA01_at
async sub girl_a01_at() {
    var r: int = global(GVAR_RANK);
    var d: int = 0;
    if r < 2 { d = rand(300); } else { d = rand(60); }   // st01:37-46 RAND % 300 / % 60
    var spd: fx = 1.2fx;   // st01:52-61 E1.2 N1.2 H2.4 L4.0
    var waves: int = 1;    // st01:63 diffI(1,1,5,10)
    var gap: int = 30;     // st01:67-76 E30 N30 H60 L60
    if r == 2 { spd = 2.4fx; waves = 5; gap = 60; }
    if r >= 3 { spd = 4fx; waves = 10; gap = 60; }
    wait(d);
    for w in 0..waves {
        // st01:47-62 aimed single, type5 color6
        fire_one(TH14_BALL2, 6, spd, aim_player());
        wait(gap);
    }
}

// st01.ecl.txt:103-125 GirlA01b, entered via GirlBlueA01b/GirlRedA01b (st01:316-323, 577-584).
async sub fairy(mirror: int) {
    set_hurtbox(12fx);                    // st01:105 setHurtbox(24,24) -> r 12
    set_hitbox(8fx);                      // st01:106 setHitbox(16,16) -> r 8
    mv(0, 67.5deg, 4fx, EASE_LINEAR, mirror);        // st01:107 moveVel(1.1780972,4.0)
    mv(60, 45deg, 2.4fx, EASE_LINEAR, mirror);       // st01:108 moveVelTime(60,0,0.7853982,2.4)
    wait(60);                                        // st01:112
    if global(GVAR_RANK) >= 1 { spawn girl_a01_at(); }  // st01:113-114 !NHL async
    mv(120, -45deg, 1.2fx, EASE_LINEAR, mirror);     // st01:116
    wait(120);                                       // st01:117
    var off: int = rand(3641) - 1820;                // st01:118 %RANDF2 * 0.08726646 (5deg)
    mv(120, 180deg + (off as angle), 2.5fx, EASE_LINEAR, mirror);
    loop { wait(1000); }                             // st01:120-123
}

// st01.ecl.txt:824-844 MainSub02b: x=-192 side, 5 GirlBlueA01b then 4 GirlRedA01b.
async sub wave_left() {
    spawn wave_right();                              // st01:828 @MainSub02c() async
    for i in 0..5 {                                  // st01:829-835 $B=5
        spawn_fairy(-192fx, -16fx, 0);
        wait(30);
    }
    for j in 0..4 {                                  // st01:836-842 $C=4
        spawn_fairy(-192fx, -16fx, 0);
        wait(30);
    }
}

// st01.ecl.txt:846-865 MainSub02c: x=+192 side via enmCreateM (child mirror=1),
// 4 GirlRedA01b then 5 GirlBlueA01b.
async sub wave_right() {
    for k in 0..4 {                                  // st01:850-856 $B=4
        spawn_fairy(192fx, -16fx, 1);
        wait(30);
    }
    for l in 0..5 {                                  // st01:857-863 $C=5
        spawn_fairy(192fx, -16fx, 1);
        wait(30);
    }
}

// st01.ecl.txt:813-822 MainSub02 timing chain.
async sub pattern() {
    wait(OPENING_BUFFER);
    _ = spawn_enemy(-224fx, 32fx, 600, 0, 0, 0, girl_c01(0));  // st01:815
    wait(120);                                                  // st01:816
    _ = spawn_enemy(224fx, 32fx, 600, 0, 0, 0, girl_c01(1));   // st01:817
    wait(180);                                                  // st01:818
    _ = spawn_enemy(0fx, -24fx, 400, 0, 0, 0, girl_b01);       // st01:819
    spawn wave_left();                                          // st01:820 async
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
    loop { wait(60); }
}
