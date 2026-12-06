// TH17 v1.00b Stage 5 boss nonspell 2 (st05bs.Boss2, source lines 160-274).
// Normal-flow (TIMEOUT==0) branch only. Visual ANM, item drops, segment-clear
// calls and the unused $E bookkeeping are omitted per the pipeline conventions.

const TH17_ARROW: int = 848;

const TIME_LIMIT: int = 2520;
const OPENING_BUFFER: int = 120;
const SOURCE_INVULN: int = 120;
// Practice buffer and source setInvuln are one continuous window (source stacks
// its 120-frame protection after the buffer), so arm it once at boss init.
const TOTAL_INVULN: int = OPENING_BUFFER + SOURCE_INVULN;

const BOSS_HP: int = 16000;     // source lifeSet 18300 minus the 2300 interrupt
const BOSS_HITBOX: fx = 24fx;   // source setHitbox(48,48), square half side
const BOSS_HURTBOX: fx = 20fx;  // source setHurtbox(40,40)

// moveLimit(0.0, 128.0, 280.0, 96.0): full width/height.
const LIMIT_X: fx = 140fx;
const LIMIT_Y_TOP: fx = 80fx;
const LIMIT_Y_BOT: fx = 176fx;
const INNER_X: fx = 70fx;       // direction pick uses quarter extents
const INNER_Y_TOP: fx = 104fx;
const INNER_Y_BOT: fx = 152fx;
const MOVE_FRAMES: int = 200;
const MOVE_SPEED: fx = 0.3fx;

const ARROW_SPEED: fx = 2fx;
// etDist 160/180 with the ANIM birth branch rewinding four frames along the
// bullet's own velocity (4 * 2px); both offsets are per actual road angle.
const WAVE_NEAR: fx = 152fx;
const WAVE_FAR: fx = 172fx;
const FAN_STEP: angle = 11deg;
const SWEEP_STEP: angle = 3deg; // pi/60
const ROUNDS: int = 105;

// EX ANIM(1) + independent WAIT(35) + ACCEL(60, r, s=current angle) + zero.
// r is sampled once per round and shared by every bullet of that wave.
xformdef ARROW_SLOW(acc: fx) {
    wait(35);
    @60 set_gravity(at_effect(cos($self_angle) * acc), at_effect(sin($self_angle) * acc));
    set_gravity(0fx, 0fx);
}

// One emitter configuration plus the optional etOn of a single wave.
sub arrow_wave(s: int, color: int, base: angle, dist: fx, acc: fx, ways: int, emit: int) {
    sh_reset(s);
    sh_sprite(s, TH17_ARROW, color);
    sh_aim(s, 0);
    sh_ring(s, 0);
    sh_count(s, ways, 1);
    sh_speed(s, ARROW_SPEED, 0fx);
    sh_offset_rad(s, base, -160fx);
    sh_dist(s, dist);
    sh_angle(s, base, FAN_STEP);
    if acc != 0fx { sh_xform(s, ARROW_SLOW(acc)); }
    if emit != 0 { sh_fire(s); }
}

// moveRand(200, 0, 0.3): source 412 picks one fixed direction from the FINAL
// position, the limit box quarter extents and the player x, then decelerates
// linearly to zero over 200 movement ticks.
sub boss_begin_move_rand() {
    var r: int = rand(65536) - 32768;
    var a: int = 0;
    if $self_x < -INNER_X {
        a = r / 3;
    } else if $self_x > INNER_X {
        a = r / 3 + 32768;
        if a > 32768 { a = a - 65536; }
    } else {
        a = r / 4;
        var c: int = rand(65536) % 3;
        if $player_x > $self_x {
            if c == 0 { a = a + 32768; }
        } else {
            if c != 0 { a = a + 32768; }
        }
    }
    if $self_y < INNER_Y_TOP {
        if a < 0 { a = -a; }
    } else if $self_y > INNER_Y_BOT {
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
    boss_step_move();
}

// One source movement tick: linear speed v*(1-k/200), clamped into the limit
// box, applied as a one-frame displacement. ECL runs before the movement phase,
// so this arms the tick that the next ECL read will observe.
sub boss_step_move() {
    var k: int = self_int(0) + 1;
    set_self_int(0, k);
    var sp: fx = 0fx;
    if k < MOVE_FRAMES {
        sp = (MOVE_SPEED * (MOVE_FRAMES - k)) / (MOVE_FRAMES as fx);
    }
    var nx: fx = $self_x + self_fx(0) * sp;
    var ny: fx = $self_y + self_fx(1) * sp;
    if nx < -LIMIT_X { nx = -LIMIT_X; }
    if nx > LIMIT_X { nx = LIMIT_X; }
    if ny < LIMIT_Y_TOP { ny = LIMIT_Y_TOP; }
    if ny > LIMIT_Y_BOT { ny = LIMIT_Y_BOT; }
    move_vel_xy(0, nx - $self_x, ny - $self_y, EASE_LINEAR);
}

sub card_wait(n: int) {
    for i in 0..n {
        wait(1);
        boss_step_move();
    }
}

// Async slot 0 (red, color 3): starts one frame after the group's moveRand.
async sub arrow_context(color: int, base: angle, step: angle) {
    var b: angle = base;
    var ways: int = global(GVAR_RANK) + 1;
    for j in 0..ROUNDS {
        // Source %RANDF is [0,1): r = -0.013 - RANDF*0.01. Center the rand int
        // before `as fx` so the Q16.16 cast cannot wrap.
        var u: fx = ((rand(65536) - 32768) as fx) / 65536 + 0.5fx;
        var acc: fx = -0.013fx - 0.01fx * u;
        if acc * -60fx >= ARROW_SPEED { acc = ARROW_SPEED / -61fx; }
        var emit: int = 1;
        if (global(GVAR_RANK) == RANK_EASY) && (j % 2 != 0) { emit = 0; }
        arrow_wave(0, color, b, WAVE_NEAR, acc, ways, emit);
        b = b + step;
        wait(1);
        arrow_wave(0, color, b, WAVE_FAR, 0fx, ways, emit);
        b = b + step;
        wait(1);
    }
}

async sub arrow_attack() {
    // The pattern task first runs one frame after phase_begin; this delay is the
    // 120-frame practice buffer that shifts the source clock. Protection is armed
    // once in boss_main so the buffer and source invuln stay continuous.
    wait(OPENING_BUFFER - 1);
    card_wait(90);
    card_wait(80);
    loop {
        boss_begin_move_rand();
        var aim: angle = aim_player();
        // Slot 0 is an async call in source (first body frame t+1); slot 1 is
        // the synchronous call and runs here at t.
        spawn arrow_context(3, aim - 90deg, SWEEP_STEP);
        var b: angle = aim + 90deg;
        var ways: int = global(GVAR_RANK) + 1;
        for j in 0..ROUNDS {
            var u: fx = ((rand(65536) - 32768) as fx) / 65536 + 0.5fx;
            var acc: fx = -0.013fx - 0.01fx * u;
            if acc * -60fx >= ARROW_SPEED { acc = ARROW_SPEED / -61fx; }
            var emit: int = 1;
            if (global(GVAR_RANK) == RANK_EASY) && (j % 2 != 0) { emit = 0; }
            arrow_wave(0, 1, b, WAVE_NEAR, acc, ways, emit);
            b = b - SWEEP_STEP;
            card_wait(1);
            arrow_wave(0, 1, b, WAVE_FAR, 0fx, ways, emit);
            b = b - SWEEP_STEP;
            card_wait(1);
        }
        card_wait(60);
        boss_begin_move_rand();
        card_wait(60);
    }
}

async sub boss_main() {
    set_hitbox(BOSS_HITBOX);
    set_hurtbox(BOSS_HURTBOX);
    set_invuln(TOTAL_INVULN);
    phase_begin(0, arrow_attack, TIME_LIMIT, 0);
    wait_spell();
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0fx, 128fx, BOSS_HP, 0, 10000, 0, boss_main);
    loop { wait(1); }
}
