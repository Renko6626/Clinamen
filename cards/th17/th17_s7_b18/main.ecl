// TH17 v1.00b Extra final card (BossCard10 「鬼畜生の所業」).
// Source: st07bs.ecl.txt:151-199 (Boss10), 1027-1092 (BossCard10),
// 1094-1314 (BossCard10_at/at2/at2b/at3/at4/at4b/at5/move/wait);
// boundary st07bs.ecl.txt:2268-2276 (Boss9 tail); default.ecl.txt:2-14 (BossItem).
//
// Entry baseline (0,224) inherited from the previous card. Body hurtbox 30 /
// hitbox 24 from the carried-over source setHurtbox(60,60) / setHitbox(48,48)
// half-sides; the boss enters non-solid (source flag 3, cleared 60 frames into
// the prelude). Display life 10000 -> body HP 70000 (source 7x scaling folded
// into the spawn HP). TIME_LIMIT 7500 = 120 practice buffer + 180 source
// prelude + the 7200 source spell window; the engine timer starts at open, so
// it expires exactly 7200 after the BossCard10 declaration.
// Phase switch conditions (source BossCard10_wait) use display LIFE
// 7000/4500/2000/0 and source TIME 1800/3600/5400/6000, i.e. raw HP
// 49000/31500/14000/0. $GI2 never leaves 0 in this card.
//
// Omitted per approved policy: drops (BossItem/dropMain/dropItems), animal
// spirits, dialog/anm/fog/sound/lifeMarker/timerReset/setInterrupt/spellEnd
// boilerplate, bombShield (no bombs in practice), and bullet EX INVULN(600)
// (no target API, no bomb cancellation in training). Bullet EX ANIM keeps its
// 4-frame birth back-off (position -= 4 * initial speed along the true angle).

const TIME_LIMIT: int = 7500;
const SOURCE_TIME_LIMIT: int = 7200;
const OPENING_BUFFER: int = 120;
const SPELL_ID: int = 100;

// Long firing streams keep 10 fractional BAM bits, rounded only for use.
const TURN10: int = 67108864;        // 65536 << 10
const START_UP10: int = 50331648;    // source initial -pi/2 (270deg)
const STEP_GOLDEN10: int = 41475558; // source 3.883222 rad per shot
const STEP_7DEG10: int = 1304894;    // source 0.122173 rad per shot

// moveRand limits: source moveLimit(0,128,192,48) -> full size 192x48.
const LIMIT_X: int = 96;
const LIMIT_Y_LO: int = 104;
const LIMIT_Y_HI: int = 152;

// Source etOffset is the emitter origin; etDist 24 is reduced by the ANIM
// birth back-off 4*speed for every bullet, so net spawn distance is 24-4*speed.
sub fire_offset(shape: int, color: int, ox: fx, oy: fx, spd: fx, dir: angle) {
    var dist: fx = 24fx - 4fx * spd;
    var x: fx = $self_x + ox + dist * cos(dir);
    var y: fx = $self_y + oy + dist * sin(dir);
    _ = fire(shape, color, x, y, spd, dir, none, none);
}

// BossCard10_at: mode 1 single-way stream, sprite 10/4, offset 0, speed 1.0,
// +3.883222 rad per shot, wait(1).
async sub at_stream() {
    var b: int = START_UP10;
    loop {
        var dir: angle = (((b + 512) / 1024) as angle);
        fire_offset(TH17_SHARD, 4, 0fx, 0fx, 1fx, dir);
        b = (b + STEP_GOLDEN10) % TURN10;
        wait(1);
    }
}

// BossCard10_at2: sprite 12/6, offset (24,0), speed 1.8, +step, wait(3).
async sub at2_stream() {
    var b: int = START_UP10;
    loop {
        var dir: angle = (((b + 512) / 1024) as angle);
        fire_offset(TH17_ARROWHEAD, 6, 24fx, 0fx, 1.8fx, dir);
        b = (b + STEP_GOLDEN10) % TURN10;
        wait(3);
    }
}

// BossCard10_at2b: sprite 12/6, offset (-24,0), speed 1.8, -step, wait(3).
async sub at2b_stream() {
    var b: int = START_UP10;
    loop {
        var dir: angle = (((b + 512) / 1024) as angle);
        fire_offset(TH17_ARROWHEAD, 6, -24fx, 0fx, 1.8fx, dir);
        b = (b + TURN10 - STEP_GOLDEN10) % TURN10;
        wait(3);
    }
}

// BossCard10_at3: sprite 12/2, offset (0,-32), 1 way x 3 layers with endpoint
// speeds 2.0/1.65/1.3, +0.122173 rad per shot, wait(3).
async sub at3_stream() {
    var b: int = START_UP10;
    loop {
        var dir: angle = (((b + 512) / 1024) as angle);
        for q in 0..3 {
            var spd: fx = 2fx + (1.3fx - 2fx) * q / 2;
            fire_offset(TH17_ARROWHEAD, 2, 0fx, -32fx, spd, dir);
        }
        b = (b + STEP_7DEG10) % TURN10;
        wait(3);
    }
}

// BossCard10_at4: sprite 8/13, offset (64,0), speed 1.3, -step, wait(1).
async sub at4_stream() {
    var b: int = START_UP10;
    loop {
        var dir: angle = (((b + 512) / 1024) as angle);
        fire_offset(TH17_RICE, 13, 64fx, 0fx, 1.3fx, dir);
        b = (b + TURN10 - STEP_GOLDEN10) % TURN10;
        wait(1);
    }
}

// BossCard10_at4b: mode 10 one-way, sprite 8/13, offset (-64,0), speed 1.3,
// +step, wait(2).
async sub at4b_stream() {
    var b: int = START_UP10;
    loop {
        var dir: angle = (((b + 512) / 1024) as angle);
        fire_offset(TH17_RICE, 13, -64fx, 0fx, 1.3fx, dir);
        b = (b + STEP_GOLDEN10) % TURN10;
        wait(2);
    }
}

// BossCard10_at5: sprite 12/4, offset (0,16), speed 2.5, +step, wait(2).
async sub at5_stream() {
    var b: int = START_UP10;
    loop {
        var dir: angle = (((b + 512) / 1024) as angle);
        fire_offset(TH17_ARROWHEAD, 4, 0fx, 16fx, 2.5fx, dir);
        b = (b + STEP_GOLDEN10) % TURN10;
        wait(2);
    }
}

// BossCard10_move: source moveRand(120, 0, 0.4) every 240 frames, non-blocking.
// Speed decays linearly 0.4*(1-k/120); the direction is sampled once per call
// from the current position and player x (shared TH16-18 moveRand recipe).
sub arm_next_move() {
    var k: int = self_int(0) + 1;
    set_self_int(0, k);
    var spd: fx = 0fx;
    if k < 120 { spd = ((120 - k) as fx / 120) * 0.4fx; }
    var nx: fx = $self_x + self_fx(0) * spd;
    var ny: fx = $self_y + self_fx(1) * spd;
    if nx < -96fx { nx = -96fx; }
    if nx > 96fx { nx = 96fx; }
    if ny < 104fx { ny = 104fx; }
    if ny > 152fx { ny = 152fx; }
    move_vel_xy(0, nx - $self_x, ny - $self_y, EASE_LINEAR);
}

sub pick_move_direction() {
    var r: int = rand(65536) - 32768;
    var a: int = 0;
    if $self_x < -48fx {
        a = r / 3;
    } else if $self_x > 48fx {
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
    if $self_y < 116fx {
        if a < 0 { a = -a; }
    } else if $self_y > 140fx {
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
}

async sub move_stream() {
    loop {
        for i in 0..240 {
            wait(1);
            arm_next_move();
        }
        pick_move_direction();
        arm_next_move();
    }
}

async sub pattern() {
    var t: int = 0; // source $TIME, 0 at the BossCard10 declaration
    wait(OPENING_BUFFER - 1);
    // Source Boss10 prelude: setInvuln(180), movePosTime(60,4,0,128),
    // wait(60), flagClear(3), moveLimitReset, wait(120).
    set_invuln(180);
    move_to(60, 0fx, 128fx, EASE_QUAD_OUT);
    wait(60);
    set_enemy_flag(ENEMY_NO_BODY, 0);
    wait(120);
    // BossCard10: declaration, then the source +90 label starts movement
    // and the first stream.
    wait(90);
    t = 90;
    spawn move_stream();
    spawn at_stream();
    while ($self_hp > 49000 && t < 1800) { wait(1); t = t + 1; }
    spawn at2_stream();
    spawn at2b_stream();
    while ($self_hp > 31500 && t < 3600) { wait(1); t = t + 1; }
    spawn at3_stream();
    while ($self_hp > 14000 && t < 5400) { wait(1); t = t + 1; }
    spawn at4_stream();
    spawn at4b_stream();
    while ($self_hp > 0 && t < 6000) { wait(1); t = t + 1; }
    spawn at5_stream();
    loop { wait(1000); }
}

async sub boss_main() {
    set_hurtbox(30fx); // source setHurtbox(60,60) half-side
    set_hitbox(24fx);  // source setHitbox(48,48) half-side
    set_enemy_flag(ENEMY_NO_BODY, 1); // carried-over source flag 3
    set_invuln(OPENING_BUFFER + 1);
    spell_begin(0, SPELL_ID, pattern, TIME_LIMIT, 0, 0, 0);
    wait_spell();
    kill_all_enemies(KILL_SILENT);
    move_vel(0, 0deg, 0fx, EASE_LINEAR);
    loop { wait(1); }
}

sub main() {
    var boss: int = spawn_enemy(0fx, 224fx, 70000, 0, 0, 0, boss_main);
    while enemy_alive(boss) == 1 { wait(1); }
    kill_all_enemies(KILL_SILENT);
    loop { wait(600); }
}
