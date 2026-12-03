// TH17 v1.00b Stage 1 midboss nonspell: st01mbs::MBoss.
// Sources: st01.ecl.txt:1422-1429 (creation), st01mbs.ecl.txt:6-39 (entry/HUD/timeout),
// 41-72 (MBoss1), 74-195 (MBoss1_at), 255-324 (MBossDead/Escape, segment end only),
// 326-395 (MBossPhantom01 + attack). Real MBoss owns the phase; 120-frame practice buffer
// precedes the source entry, so the source 1440-frame clock becomes TIME_LIMIT 1560.

const TIME_LIMIT: int = 1560;       // 1440 native timeout + 120 practice buffer
const OPENING_BUFFER: int = 120;
const TH18_BALL: int = 416;         // source etSprite type 4 (radius 4)
const TH18_RICE: int = 480;         // source etSprite type 8 (radius 2.4)
const BULLET_COLOR: int = 4;        // source etSprite color 4

// MBoss1_at: etEx type 2 ANIM (a=1) retreats 4*initial speed; sh_dist carries that.
// etEx type 8 ANGLE_ACCEL: a=120, r=0, s=+-0.017453292 rad/frame (1 deg/frame).
xformdef BOSS_RICE(spin: angle) {
    @120 set_ang_vel(spin);
    set_ang_vel(0deg);
}

// MBossPhantom01_at bullet: etEx WAIT 120, then VELTIME a=80 with r=1/1/2/3 by DIFF,
// s=-999999 keeps the fired angle. ANIM a=1 retreat (-0.8px) carried by sh_dist.
xformdef PHANTOM_BALL(target: fx) {
    @120 add_speed(0fx);
    step_speed(target, 80 + 65536 * EASE_LINEAR);
}

sub boss_fire_volley(n: int, spin: angle) {
    // MBoss1_at one volley: etNew(0), etAim(0,3), etSprite(0,8,4), etCount(0,N,1),
    // etAngle(90deg,40deg), etSpeed(1.5,1.0); M=1 uses the first speed only.
    sh_reset(0);
    sh_sprite(0, TH18_RICE, BULLET_COLOR);
    sh_ring(0, 1);
    sh_aim(0, 0);
    sh_count(0, n, 1);
    sh_angle(0, 90deg, 0deg);
    sh_speed(0, 1.5fx, 0fx);
    sh_dist(0, -6fx);
    sh_xform(0, BOSS_RICE(spin));
    sh_fire(0);
}

async sub phantom_at() {
    // MBossPhantom01_at (!NHL only): one aimed bullet per delay, 200 iterations.
    // etAngle(FINAL_ANGLE, 10deg) with 1 way: angle = player angle + FINAL_ANGLE.
    var target: fx = 1fx;
    var delay: int = 60;
    var rank: int = global(GVAR_RANK);
    if rank == RANK_HARD { target = 2fx; delay = 30; }
    if rank == RANK_LUNATIC { target = 3fx; delay = 13; }
    for i in 0..200 {
        wait(delay);
        var final_angle: angle = self_int(1) as angle; // published by phantom_main
        sh_reset(0);
        sh_sprite(0, TH18_BALL, BULLET_COLOR);
        sh_aim(0, 1);
        sh_count(0, 1, 1);
        sh_angle(0, final_angle, 0deg);
        sh_speed(0, 0.2fx, 0fx);
        sh_dist(0, -0.8fx);
        sh_xform(0, PHANTOM_BALL(target));
        sh_fire(0);
    }
}

async sub phantom_main() {
    // MBossPhantom01: boxes setHurtbox(28,28)/setHitbox(16,16); moveVel(90deg,0);
    // moveVelTime(150,3,90deg,1.0)=t^4 speed ramp; moveEllipseRel(RANDRAD, 2deg/frame,
    // r=10, d=0, axis=ABS_ANGLE=90deg, ratio=0) -> REL x = 10*cos(theta).
    set_hurtbox(14fx);
    set_hitbox(8fx);
    var base_x: fx = $self_x;
    var base_y: fx = $self_y;
    var theta: angle = rand(65536) as angle; // %RANDRAD
    var prev_x: fx = base_x + 10fx * cos(theta);
    var prev_y: fx = base_y;
    move_to(0, prev_x, prev_y, EASE_LINEAR); // ellipse setter composes immediately
    if global(GVAR_RANK) != RANK_EASY { spawn phantom_at(); }
    var acc: fx = 0fx;
    var k: int = 0;
    loop {
        k = k + 1;
        theta = theta + 2deg;
        var v: fx = 1fx;
        if k < 150 {
            var u: fx = (k as fx) / 150fx;
            v = u * u * u * u;
        }
        acc = acc + v;
        var nx: fx = base_x + 10fx * cos(theta);
        var ny: fx = base_y + acc;
        set_self_int(1, atan2(ny - prev_y, nx - prev_x) as int); // source FINAL_ANGLE
        move_to(0, nx, ny, EASE_LINEAR);
        prev_x = nx;
        prev_y = ny;
        wait(1);
    }
}

sub phantom_create() {
    // enmCreate relative to MBoss FINAL position, HP 300.
    _ = spawn_enemy($self_x + 64fx, $self_y + 48fx, 300, 0, 0, 0, phantom_main);
    _ = spawn_enemy($self_x - 64fx, $self_y + 48fx, 300, 0, 0, 0, phantom_main);
    _ = spawn_enemy($self_x + 64fx, $self_y - 64fx, 300, 0, 0, 0, phantom_main);
    _ = spawn_enemy($self_x - 64fx, $self_y - 64fx, 300, 0, 0, 0, phantom_main);
}

async sub mboss_at() {
    // MBoss1_at: ways 12/16/20/16, volleys 2/2/3/4, spacing 40/40/20/10.
    var rank: int = global(GVAR_RANK);
    var n: int = 12;
    if rank == RANK_NORMAL { n = 16; }
    if rank == RANK_HARD { n = 20; }
    if rank == RANK_LUNATIC { n = 16; }
    var delay: int = 40;
    if rank == RANK_HARD { delay = 20; }
    if rank == RANK_LUNATIC { delay = 10; }
    boss_fire_volley(n, 1deg);
    wait(delay);
    boss_fire_volley(n, -1deg);
    if rank < RANK_HARD { phantom_create(); return; }
    wait(delay);
    boss_fire_volley(n, 1deg);
    if rank < RANK_LUNATIC { phantom_create(); return; }
    wait(delay);
    boss_fire_volley(n, -1deg);
    wait(10);
    phantom_create();
}

sub mboss_arm_step() {
    // Source moveRand motion tick k: v(k)=0.7*(1-k/60), displacement v(k)*(cos a, sin a),
    // then clamp to the moveLimit(0,128,280,256) box (x +-140, y 0..256). Armed with
    // move_vel_xy(0,...) so the engine integration phase performs this tick.
    var k: int = self_int(0) + 1;
    set_self_int(0, k);
    var speed: fx = 0fx;
    if k < 60 { speed = 0.7fx * ((60 - k) as fx) / 60fx; }
    var nx: fx = $self_x + self_fx(0) * speed;
    var ny: fx = $self_y + self_fx(1) * speed;
    if nx < -140fx { nx = -140fx; }
    if nx > 140fx { nx = 140fx; }
    if ny < 0fx { ny = 0fx; }
    if ny > 256fx { ny = 256fx; }
    move_vel_xy(0, nx - $self_x, ny - $self_y, EASE_LINEAR);
}

sub mboss_move_rand() {
    // 412 moveRand(60,4,0.7) is a non-blocking setup: pick one direction from the
    // moveLimit inner zone (x +-70, y 64..192), then let the next original wait carry
    // the 60 motion ticks (the moveRand point itself adds no wait).
    var r: int = rand(65536) - 32768; // pi * signed unit, in BAM
    var a: int = 0;
    if $self_x < -70fx {
        a = r / 3;
    } else if $self_x > 70fx {
        a = r / 3 + 32768;
        if a > 32768 { a = a - 65536; }
        if a < -32768 { a = a + 65536; }
    } else {
        a = r / 4;
        var pick: int = rand(65536) % 3;
        if $player_x > $self_x {
            if pick == 0 { a = a + 32768; }
        } else {
            if pick != 0 { a = a + 32768; }
        }
    }
    if $self_y < 64fx {
        if a < 0 { a = -a; }
    } else if $self_y > 192fx {
        if a < 0 { a = -a; }
        a = -a;
    }
    // 0.05 rad guard around +-pi/2.
    if a > -16906 && a < -15862 {
        if a < -16384 { a = -16906; } else { a = -15862; }
    } else if a > 15862 && a < 16906 {
        if a < 16384 { a = 15862; } else { a = 16906; }
    }
    set_self_fx(0, cos(a as angle));
    set_self_fx(1, sin(a as angle));
    set_self_int(0, 0);
    mboss_arm_step();
}

sub mboss_wait(frames: int) {
    // Source wait(n) after moveRand: its 60 move ticks advance inside this wait.
    for i in 0..frames {
        wait(1);
        mboss_arm_step();
    }
}

async sub pattern() {
    wait(OPENING_BUFFER);
    // MBoss entry: spawn position is (192,-64); movePosTime(100,4,0,128).
    move_to(100, 0fx, 128fx, EASE_QUAD_OUT);
    wait(40);
    // MBoss1: EffChargePoint3 is ANM/sound only; source wait(80).
    wait(80);
    var rank: int = global(GVAR_RANK);
    var delay: int = 140;
    if rank == RANK_NORMAL { delay = 120; }
    if rank >= RANK_HARD { delay = 60; }
    loop {
        spawn mboss_at();
        wait(delay);
        mboss_move_rand();
        mboss_wait(delay); // moveRand's 60 ticks run inside the original second wait
    }
}

async sub boss_main() {
    // MBoss entry state: setHurtbox(48,48), setHitbox(40,40), lifeSet(8000).
    // Practice buffer: the real boss cannot be damaged during the opening 120 frames.
    set_hurtbox(24fx);
    set_hitbox(20fx);
    set_invuln(OPENING_BUFFER + 2);
    // setInterrupt(1, 0, 1440, "MBossDead") + setTimeout(1, "MBossEscape"):
    // HP 8000 -> threshold 0; native 1440-frame clock plus the 120-frame buffer.
    phase_begin(0, pattern, TIME_LIMIT, 0);
    wait_spell();
    move_vel(0, 0deg, 0fx, EASE_LINEAR);
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(192fx, -64fx, 8000, 0, 0, 0, boss_main);
    loop { wait(600); }
}
