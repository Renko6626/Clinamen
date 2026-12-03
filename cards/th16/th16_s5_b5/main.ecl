// TH16 v1.00a Stage 5 boss parallel nonspell 3.
// source: st05bs.ecl.txt Boss3p 1122-1179 + Boss3Bp 923-980;
//         dependencies Boss3_at 982-1035 / Boss3_at1B 1037-1090 /
//                       Boss3B_at 805-847 / Boss3B_at1B 849-891.
// Both bosses run from the same interrupt round: one card, two real enemies.

const TIME_LIMIT: int = 2944;      // 120 opening buffer + 2820 source timeout + 4 startup margin
const OPENING_BUFFER: int = 120;
const TH16_TALISMAN: int = 528;    // source etSprite type 11, colors 4 / 10

// ---- Boss3_at / Boss3_at1B bullets (main boss), type 11 color 4 ----------
// Source EX chain (async=0, sequential): ANIM a=1 (birth offset only, applied as
// sh_dist) then four STEP records c=0,d=0,b=1:
//   a=30 r=+30deg / a=30 r=-60deg / a=30 r=+90deg / a=20 r=-120deg, last target
//   speed 1.0 (E/N) or 2.0 (H/L); earlier records keep the entering speed.
// STEP decelerates drawing velocity v(t)=v0*(1-t/a) then restores the logical
// speed and turns at the segment boundary -> linear step_speed(0,a) + turn + set_speed.
xformdef BOSS3_STEP(v0: fx, v1: fx) {
    @30 step_speed(0fx, 30);
    turn(30deg);
    set_speed(v0);
    @30 step_speed(0fx, 30);
    turn(-60deg);
    set_speed(v0);
    @30 step_speed(0fx, 30);
    turn(90deg);
    set_speed(v0);
    @20 step_speed(0fx, 20);
    turn(-120deg);
    set_speed(v1);
}
xformdef BOSS3_STEP1B(v0: fx, v1: fx) {
    @30 step_speed(0fx, 30);
    turn(-30deg);
    set_speed(v0);
    @30 step_speed(0fx, 30);
    turn(60deg);
    set_speed(v0);
    @30 step_speed(0fx, 30);
    turn(-90deg);
    set_speed(v0);
    @20 step_speed(0fx, 20);
    turn(120deg);
    set_speed(v1);
}

// ---- Boss3B_at / Boss3B_at1B bullets (BossB), type 11 color 10 -----------
// Source EX chain: ANIM a=1 (offset via sh_dist), OFFSCREEN a=240 b=0,
// ANGLE_ACCEL a=600 r=0.008 px/frame^2 s=+/-0.008726646 rad/frame (0.5 deg/frame).
xformdef BOSSB_SPIN_CW {
    offscreen_keep(240);
    set_ang_vel(0.5deg);
    @600 set_accel(0.008fx);
    set_ang_vel(0deg);
    set_accel(0fx);
}
xformdef BOSSB_SPIN_CCW {
    offscreen_keep(240);
    set_ang_vel(-0.5deg);
    @600 set_accel(0.008fx);
    set_ang_vel(0deg);
    set_accel(0fx);
}

// ---- Boss3_at: 10 volleys, 20 frames apart; fixed ring base 90deg -2deg/volley
sub boss3_at() {
    var base: angle = 90deg;
    var n: int = 16;
    var spd: fx = 2fx;
    var vf: fx = 1fx;
    var d: fx = 12fx;              // etDist 20 - 4*2.0 (ANIM birth offset)
    if global(GVAR_RANK) >= RANK_LUNATIC {
        n = 24;
        spd = 3.5fx;
        vf = 2fx;
        d = 6fx;                   // 20 - 4*3.5
    }
    sh_reset(0);
    sh_sprite(0, TH16_TALISMAN, 4);
    sh_ring(0, 1);
    sh_aim(0, 0);
    sh_count(0, n, 1);
    sh_speed(0, spd, 0fx);
    sh_dist(0, d);
    sh_xform(0, BOSS3_STEP(spd, vf));
    for i in 0..10 {
        sh_angle(0, base, 0deg);
        sh_fire(0);
        wait(20);
        base = base - 2deg;
    }
}

sub boss3_at1b() {
    var base: angle = 90deg;
    var n: int = 12;
    var spd: fx = 2fx;
    var vf: fx = 1fx;
    var d: fx = 12fx;
    if global(GVAR_RANK) >= RANK_LUNATIC {
        n = 24;
        spd = 3.5fx;
        vf = 2fx;
        d = 6fx;
    }
    sh_reset(0);
    sh_sprite(0, TH16_TALISMAN, 4);
    sh_ring(0, 1);
    sh_aim(0, 0);
    sh_count(0, n, 1);
    sh_speed(0, spd, 0fx);
    sh_dist(0, d);
    sh_xform(0, BOSS3_STEP1B(spd, vf));
    for i in 0..10 {
        sh_angle(0, base, 0deg);
        sh_fire(0);
        wait(20);
        base = base + 2deg;
    }
}

// ---- BossB volleys: type 11 color 10 --------------------------------------
sub boss3b_at() {
    var base: angle = 90deg;
    var n: int = 16;
    var spd: fx = 1fx;
    var d: fx = 16fx;              // 20 - 4*1.0
    if global(GVAR_RANK) >= RANK_LUNATIC {
        n = 32;
        spd = 2.5fx;
        d = 10fx;                  // 20 - 4*2.5
    }
    sh_reset(0);
    sh_sprite(0, TH16_TALISMAN, 10);
    sh_ring(0, 1);
    sh_aim(0, 0);
    sh_count(0, n, 1);
    sh_speed(0, spd, 0fx);
    sh_dist(0, d);
    sh_xform(0, BOSSB_SPIN_CW);
    for i in 0..10 {
        sh_angle(0, base, 0deg);
        sh_fire(0);
        wait(20);
        base = base - 2deg;
    }
}

sub boss3b_at1b() {
    var base: angle = 90deg;
    var n: int = 16;
    var spd: fx = 1fx;
    var d: fx = 16fx;
    if global(GVAR_RANK) >= RANK_LUNATIC {
        n = 32;
        spd = 2.5fx;
        d = 10fx;
    }
    sh_reset(0);
    sh_sprite(0, TH16_TALISMAN, 10);
    sh_ring(0, 1);
    sh_aim(0, 0);
    sh_count(0, n, 1);
    sh_speed(0, spd, 0fx);
    sh_dist(0, d);
    sh_xform(0, BOSSB_SPIN_CCW);
    for i in 0..10 {
        sh_angle(0, base, 0deg);
        sh_fire(0);
        wait(20);
        base = base + 2deg;
    }
}

// ---- moveRand(60,4,1.0) per movement.md recipe: 60 linear steps 1.0->0,
// per-tick clamp to the entry moveLimit rectangle. Enemy slots:
// self_int(0)=next step count, self_fx(0/1)=logical unit direction.
sub arm_next(ylo: fx, yhi: fx) {
    var k: int = self_int(0) + 1;
    set_self_int(0, k);
    var sp: fx = 0fx;
    if k < 60 { sp = (60 - k) as fx / 60; }
    var nx: fx = $self_x + self_fx(0) * sp;
    var ny: fx = $self_y + self_fx(1) * sp;
    if nx < -72fx { nx = -72fx; }
    if nx > 72fx { nx = 72fx; }
    if ny < ylo { ny = ylo; }
    if ny > yhi { ny = yhi; }
    move_vel_xy(0, nx - $self_x, ny - $self_y, EASE_LINEAR);
}

sub move_rand_begin(ylo: fx, yhi: fx, iylo: fx, iyhi: fx) {
    var r: int = rand(65536) - 32768;
    var a: int = r / 3;
    if $self_x < -36fx {
        a = r / 3;
    } else if $self_x > 36fx {
        a = r / 3 + 32768;
        if a > 32768 { a = a - 65536; }
    } else {
        a = r / 4;
        var pick: int = rand(65536) % 3;
        if $player_x > $self_x {
            if pick == 0 { a = a + 32768; }
        } else {
            if pick != 0 { a = a + 32768; }
        }
    }
    if $self_y < iylo {
        if a < 0 { a = -a; }
    } else if $self_y > iyhi {
        if a < 0 { a = -a; }
        a = -a;
    }
    if a > -16906 && a < -15862 {
        if a < -16384 { a = -16906; } else { a = -15862; }
    } else if a > 15862 && a < 16906 {
        if a < 16384 { a = 15862; } else { a = 16906; }
    }
    set_self_fx(0, cos(a as angle));
    set_self_fx(1, sin(a as angle));
    set_self_int(0, 0);
    arm_next(ylo, yhi);
}

sub card_wait(frames: int, ylo: fx, yhi: fx) {
    for i in 0..frames {
        wait(1);
        arm_next(ylo, yhi);
    }
}

// ---- Boss3p entry (main boss). Entry state: (64,128) from Boss init.
// Either real boss can trigger the shared transition.
async sub watch_partner() {
    while spell_timer() >= 0 {
        if enemy_hp(global(GVAR_PARTNER) - 1) <= 2300 {
            spell_end();
            return;
        }
        wait(1);
    }
}

async sub boss_a() {
    move_to(0, 64fx, 128fx, EASE_LINEAR);
    phase_begin(0, none, TIME_LIMIT - OPENING_BUFFER - 2, 2300);
    spawn watch_partner();
    set_invuln(120);
    set_hurtbox(20fx);                       // source setHurtbox(40,40)
    set_hitbox(24fx);                        // source setHitbox(48,48)
    move_vel(0, 0deg, 0fx, EASE_LINEAR);     // moveVel(0,0) / moveVelTime(0,...)
    move_to(120, 0fx, 144fx, EASE_QUAD_OUT); // movePosTime(120,4,0,144)
    wait(120);
    wait(60);                                // source 180 frames before first Boss3_at
    loop {
        boss3_at();
        wait(20);
        move_rand_begin(96fx, 160fx, 112fx, 144fx);   // moveLimit(0,128,144,64)
        card_wait(70, 96fx, 160fx);
        boss3_at1b();
        wait(20);
        move_rand_begin(96fx, 160fx, 112fx, 144fx);
        card_wait(70, 96fx, 160fx);
    }
}

// ---- Boss3Bp entry (BossB). Entry state: (-64,128) from BossB init.
async sub boss_b() {
    move_to(0, -64fx, 128fx, EASE_LINEAR);
    set_invuln(120);
    set_hurtbox(20fx);
    set_hitbox(24fx);
    move_vel(0, 0deg, 0fx, EASE_LINEAR);
    move_to(120, 0fx, 64fx, EASE_QUAD_OUT);  // movePosTime(120,4,0,64)
    wait(120);
    wait(60);
    loop {
        boss3b_at();
        wait(20);
        move_rand_begin(32fx, 96fx, 48fx, 80fx);      // moveLimit(0,64,144,64)
        card_wait(70, 32fx, 96fx);
        boss3b_at1b();
        wait(20);
        move_rand_begin(32fx, 96fx, 48fx, 80fx);
        card_wait(70, 32fx, 96fx);
    }
}

const GVAR_PARTNER: int = 16;

async sub control() {
    set_invuln(65535);
    set_enemy_flag(ENEMY_NO_BODY, 1);
    wait(OPENING_BUFFER + 1);
    // Off-field for the allocation frame, before the enemy can set its own immunity.
    _ = spawn_enemy(64fx, -256fx, 16300, 0, 0, 0, boss_a);
    set_global(GVAR_PARTNER, spawn_enemy(-64fx, -256fx, 16300, 0, 0, 0, boss_b) + 1);
    while spell_result(0) == 0 { wait(1); }
    kill_all_enemies(KILL_SILENT);
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0fx, 0fx, 1000, 0, 0, 0, control);
    loop { wait(600); }
}
