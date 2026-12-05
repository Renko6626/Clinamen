// TH17 v1.00b st03bs::BossCard3 (鬼符「鬼渡の試練」), final spell of Stage 3 boss.
// Source: st03bs.ecl.txt:803-862 (BossCard3), 890-903 (BossCard3_at2),
//         977-996 (BossPhantom01), 1043-1050 (DeadFunc), 1052-1092 (_at),
//         998-1041 (BossPhantom01DeadAt/_at); entry Boss() 8-54, Boss3 333-386.
//
// Card frame 0 = spawn at (0,128). Timeline: 120-frame practice buffer, then
// movePosTime(60,4,0,128) with the source 60+60 intro, so the first group is at
// source t120. Display HP 2600 x7 = 18200; source interrupt slot0 = (0, 2400).
// The normal Boss3 path interrupts into BossCard3, so Boss()'s setInvuln(120)
// does not run here; only the single practice buffer protects the boss.
//
// Omitted per approved policy: anm*/playSound/fog/dialog/setChapter/flag*/debug22,
// timerReset/setInterrupt/lifeMarker, BossItem drops, spellEnd and the BossDead
// exit sequence, and the whole animal-spirit system with its natural timing
// consequences. The unreachable BossCard3_at / BossCard3_at2b helpers (ordinary
// rebound rice and the SIZE pair) are not emitted.

const TIME_LIMIT: int = 2520;
const OPENING_BUFFER: int = 120;
const SPELL_ID: int = 28;

// TH17 logical shapes (transcribe/th17/bullet-types.md); source color passed raw.
const TH17_BALL: int = 416;          // source etSprite(0, 4, 4)
const TH17_FIREBALL_RED: int = 752;  // source etSprite(0, 25, 0)

// Source $GI0 death counter; no consumer in this segment.
const G_GI0: int = 16;

// Source moveLimit(0,128,200,64): direction inner region x +-50, y 112..144;
// actual position clamp x in [-100,100], y in [96,160].
sub card_arm_next_step() {
    var k: int = self_int(0) + 1;
    set_self_int(0, k);
    var speed: fx = 0fx;
    if k < 120 { speed = (120 - k) as fx / 120fx; }
    var nx: fx = $self_x + self_fx(0) * speed;
    var ny: fx = $self_y + self_fx(1) * speed;
    if nx < -100fx { nx = -100fx; }
    if nx > 100fx { nx = 100fx; }
    if ny < 96fx { ny = 96fx; }
    if ny > 160fx { ny = 160fx; }
    move_vel_xy(0, nx - $self_x, ny - $self_y, EASE_LINEAR);
}

sub card_begin_angle(a: angle) {
    set_self_fx(0, cos(a));
    set_self_fx(1, sin(a));
    set_self_int(0, 0);
    card_arm_next_step();
}

sub card_move_rand() {
    // Source 412 moveRand(120,4,1.0); unwrapped BAM ints before the fabs tests.
    var r: int = rand(65536) - 32768;
    var a: int = r / 3;
    if $self_x < -50fx {
        a = r / 3;
    } else if $self_x > 50fx {
        a = r / 3 + 32768;
        if a > 32768 { a = a - 65536; }
    } else {
        a = r / 4;
        var choose: int = rand(65536) % 3;
        if $player_x > $self_x {
            if choose == 0 { a = a + 32768; }
        } else {
            if choose != 0 { a = a + 32768; }
        }
    }
    if $self_y < 112fx {
        if a < 0 { a = -a; }
    } else if $self_y > 144fx {
        if a < 0 { a = -a; }
        a = -a;
    }
    // Native +/-pi/2 guard, epsilon 0.05 rad (~522 BAM).
    if a > -16906 && a < -15862 {
        if a < -16384 { a = -16906; } else { a = -15862; }
    } else if a > 15862 && a < 16906 {
        if a < 16384 { a = 15862; } else { a = 16906; }
    }
    card_begin_angle(a as angle);
}

sub card_wait(frames: int) {
    for i in 0..frames {
        wait(1);
        card_arm_next_step();
    }
}

// ------------------------------------------------------------ phantom
// Source BossCard3_at2: E4 / NHL6 real creatures, each inheriting F0 from its
// creation point. The N/H/L-only (+-96,+32) pair is created first.
sub spawn_group() {
    var rank: int = global(GVAR_RANK);
    if rank >= RANK_NORMAL {
        spawn_phantom(96fx, 32fx, 90deg);
        spawn_phantom(-96fx, 32fx, 90deg);
    }
    spawn_phantom(64fx, 48fx, 90deg);
    spawn_phantom(-64fx, 48fx, 90deg);
    spawn_phantom(64fx, -48fx, -90deg);
    spawn_phantom(-64fx, -48fx, -90deg);
}

sub spawn_phantom(dx: fx, dy: fx, f0: angle) {
    var h: int = spawn_enemy($self_x + dx, $self_y + dy, 300, 0, 1000, 0,
                             phantom(f0));
    spawn watch_phantom(h);
}

// Source BossPhantom01:
//   moveVel(F0 + RANDF2*pi/6, 0), moveVelTime(150,3,F0,1),
//   moveEllipseRel(RANDRAD, 2deg/frame, 10, 0, ABS_ANGLE, 0).
// The ellipse axis beta is the ABS angle captured at setup (= a0). With ratio 0
// the REL layer is a one-dimensional oscillation along the axis normal:
//   rel = r*sin(theta-beta) * (-sin beta, cos beta).
// The scripted REL ellipse is reproduced with per-tick move_vel_xy for the next
// source motion tick (target integrates after ECL), and the FINAL_ANGLE of that
// tick is published in int1 for the shot.
async sub phantom(f0: angle) {
    set_hurtbox(14fx); // source setHurtbox(28,28) -> half-side
    set_hitbox(8fx);   // source setHitbox(16,16)  -> half-side

    var rnd: int = rand(65536) - 32768;                 // %RANDF2 in [-1,1]
    var a0: int = (f0 as int) + (rnd * 10923) / 65536;  // +-pi/6 (5461 BAM)
    var theta: int = rand(65536);                       // %RANDRAD
    var beta: int = a0;
    var cb: fx = cos(beta as angle);
    var sb: fx = sin(beta as angle);
    var rel0: fx = 10fx * sin((theta - beta) as angle);
    move_to(0, $self_x - rel0 * sb, $self_y + rel0 * cb, EASE_LINEAR);

    var rank: int = global(GVAR_RANK);
    var gap: int = 60;
    if rank == RANK_HARD { gap = 40; }
    if rank == RANK_LUNATIC { gap = 25; }
    var tgt: fx = 1fx;
    if rank == RANK_LUNATIC { tgt = 1.6fx; }

    var k: int = 0;
    var count: int = 0;
    var shots: int = 0;
    set_self_int(1, a0);
    loop {
        if count >= gap {
            count = 0;
            if shots < 200 {
                shots = shots + 1;
                var dir: angle = self_int(1) as angle;
                // EX ANIM (a=1) birth back-off: position -= 4*0.2 along the shot.
                _ = fire(TH17_BALL, 4, $self_x - 0.8fx * cos(dir),
                         $self_y - 0.8fx * sin(dir), 0.2fx, dir,
                         PHANTOM_BULLET(tgt), none);
            }
        }
        // Advance one source motion tick: speed/angle mode 3 = t^4 towards F0 / 1.
        k = k + 1;
        var e: fx = 1fx;
        if k < 150 {
            var t: fx = (k as fx) / 150fx;
            e = t * t;
            e = e * e;
        }
        var diff: fx = ((f0 as int) - a0) as fx;
        var ang: int = a0 + (diff * e) as int;
        var prev: int = theta;
        theta = theta + 364; // 2 deg per frame
        var ds: fx = sin((theta - beta) as angle) - sin((prev - beta) as angle);
        var dx: fx = e * cos(ang as angle) - 10fx * ds * sb;
        var dy: fx = e * sin(ang as angle) + 10fx * ds * cb;
        move_vel_xy(0, dx, dy, EASE_LINEAR);
        set_self_int(1, atan2(dy, dx) as int);
        wait(1);
        count = count + 1;
    }
}

// Source EX chain of BossPhantom01_at bullets: ANIM (handled at spawn), WAIT 120,
// then VELTIME 80 frames from 0.2 to the rank speed with the direction held.
xformdef PHANTOM_BULLET(target: fx) {
    wait(120);
    step_speed(target, 80 + 65536 * EASE_LINEAR);
}

// ------------------------------------------------------- death callback
// Source setDeath(BossPhantom01_DeadFunc) runs only on a real HP kill. The watcher
// is owned by the card tree (not the phantom), so it survives the phantom's task
// teardown for one frame and distinguishes a kill from offscreen reclamation:
// a real kill can only happen inside the visible field, while natural exits are
// reclaimed after leaving it. GI0 is incremented for every death either way.
async sub watch_phantom(h: int) {
    var lx: fx = 0fx;
    var ly: fx = 0fx;
    var live: int = 1;
    while live == 1 {
        wait(1);
        if enemy_alive(h) == 1 {
            lx = enemy_x(h);
            ly = enemy_y(h);
        } else {
            live = 0;
        }
    }
    set_global(G_GI0, global(G_GI0) + 1);
    if lx > -192fx && lx < 192fx && ly > 0fx && ly < 448fx {
        if dist(lx - $player_x, ly - $player_y) > 64fx {
            _ = spawn_enemy(lx, ly, 100, 0, 0, 0, dead_at_main);
        }
    }
}

// Source BossPhantom01DeadAt: flagSet(288) -> no damage, no body; the aim angle is
// sampled once at entry, then a fixed fan fires every 10 frames.
async sub dead_at_main() {
    set_invuln(65535);
    set_hurtbox(0fx);
    set_hitbox(0fx);
    set_enemy_flag(ENEMY_NO_BODY, 1);

    var aim: angle = aim_player(); // %ANGLE_PLAYER, sampled once
    var rank: int = global(GVAR_RANK);
    var ways: int = 1;
    var rounds: int = 2;
    var speed: fx = 2fx;
    if rank == RANK_NORMAL { rounds = 10; }
    else if rank == RANK_HARD { ways = 3; rounds = 10; speed = 2.5fx; }
    else if rank == RANK_LUNATIC { ways = 3; rounds = 10; speed = 3.5fx; }

    for r in 0..rounds {
        wait(10);
        for i in 0..ways {
            // Mode 1 fixed fan, 20deg step; source creation order center, -1, +1.
            var off: int = 0;
            if ways == 3 {
                if i == 1 { off = -3641; } else if i == 2 { off = 3641; }
            }
            var a: angle = (aim as int + off) as angle;
            // EX ANIM (a=1) birth back-off: position -= 4*speed along the shot.
            _ = fire(TH17_FIREBALL_RED, 0,
                     $self_x - 4fx * speed * cos(a),
                     $self_y - 4fx * speed * sin(a),
                     speed, a, none, none);
        }
    }
}

// ---------------------------------------------------------------- segment
async sub pattern() {
    wait(OPENING_BUFFER);
    move_to(60, 0fx, 128fx, EASE_QUAD_OUT); // source movePosTime(60,4,0,128)
    wait(60);                              // source +60
    wait(60);                              // source +60; first group at t120
    loop {
        spawn_group();
        card_move_rand();                  // non-blocking, parallel with wait(160)
        card_wait(160);
    }
}

async sub boss_main() {
    set_invuln(OPENING_BUFFER);       // one practice opening buffer only
    set_hurtbox(20fx);                // source setHurtbox(40,40) -> half-side
    set_hitbox(24fx);                 // source setHitbox(48,48)  -> half-side
    spell_begin(0, SPELL_ID, pattern, TIME_LIMIT, 0, 0, 0);
    wait_spell();
    move_vel(0, 0deg, 0fx, EASE_LINEAR);
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0fx, 128fx, 18200, 0, 0, 0, boss_main);
    loop { wait(600); }
}
