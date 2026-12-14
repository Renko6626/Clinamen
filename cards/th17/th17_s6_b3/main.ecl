// TH17 v1.00b Stage 6 Boss2 (二非).
// Source: st06bs.ecl.txt:217-270 Boss2 + sub Boss2_at 272-352.
// Practice shell: boss carrier at (0,128), killable HP = 19800 - 3800 = 16000,
// 120-frame opening buffer is inside TIME_LIMIT. Source wait(90)+wait(80) preamble,
// 60-round bursts, per-round player angle and decreasing fan step are kept.
// Pure presentation/drops and the next-attack transition are omitted (approved scope).

const TIME_LIMIT: int = 3120;

// TH17 shape bases (bullet-types.md); source etSprite types 10/16/18/23.
const TH17_SHARD: int = 512;
const TH17_STAR_R: int = 608;
const TH17_BIG_BALL: int = 640;
const TH17_BIG_STAR_R: int = 720;

const SHARD_COLOR: int = 6;
const STAR_COLOR: int = 13;
const BIG_COLOR: int = 4;

// Boss2_at: %H starts 46.283184 rad and loses 4.2715445 rad per round.
const H0_BAM: int = 482751;
const STEP_BAM: int = 44554;
const ROUNDS: int = 60;

// moveRand(100, 0, 0.6); Boss2 moveLimit(0,128,280,96).
const MOVE_FRAMES: int = 100;

// Source EX 2097152 VELTIME: speed 0.1 -> r over 90 frames, direction kept.
xformdef VELTIME_RAMP(target: fx) {
    step_speed(target, 90);
}

sub main() {
    _ = spawn_enemy(0fx, 128fx, 16000, 0, 0, 0, boss_main);
    loop { wait(600); }
}

async sub boss_main() {
    set_hurtbox(20fx);  // setHurtbox 40x40 -> half side
    set_hitbox(24fx);   // setHitbox 48x48 -> half side
    // Practice buffer; the source attack installs its own setInvuln(120).
    set_invuln(65535);
    set_self_int(0, MOVE_FRAMES); // idle movement counter until first moveRand
    set_self_fx(0, 0fx);
    set_self_fx(1, 0fx);
    phase_begin(0, attack, TIME_LIMIT, 0);
    wait_spell();
    loop { wait(1); }
}

async sub attack() {
    step_wait(120);     // practice opening buffer (inside TIME_LIMIT)
    set_invuln(120);    // source Boss2: setInvuln(120)
    // source: wait(90), EffChargePoint3 (presentation), wait(80)
    step_wait(90);
    step_wait(80);

    var target: fx = 4fx; // source VELTIME r = 4.0 on Normal/Hard/Lunatic
    if global(GVAR_RANK) == RANK_EASY { target = 3fx; }

    // Emitter A: source type 10/6, two ways of the E +/- H/2 fan, birth speed 0.1.
    sh_reset(0);
    sh_sprite(0, TH17_SHARD, SHARD_COLOR);
    sh_count(0, 1, 1);
    sh_speed(0, 0.1fx, 0fx);
    sh_xform(0, VELTIME_RAMP(target));

    // Emitter A+1: source type 16/13.
    sh_reset(1);
    sh_sprite(1, TH17_STAR_R, STAR_COLOR);
    sh_count(1, 1, 1);
    sh_speed(1, 0.1fx, 0fx);
    sh_xform(1, VELTIME_RAMP(target));

    // Emitter A+2: source type 18/4 (tails switch to type 23/4 in boss2_at).
    sh_reset(2);
    sh_sprite(2, TH17_BIG_BALL, BIG_COLOR);
    sh_count(2, 1, 1);
    sh_speed(2, 0.1fx, 0fx);
    sh_xform(2, VELTIME_RAMP(target));

    loop {
        boss2_at();
        step_wait(60);
        begin_move_rand(); // source moveRand(100, 0, 0.6)
        step_wait(60);
    }
}

sub boss2_at() {
    var h: angle = H0_BAM as angle; // source %H, kept unwrapped
    var e: angle = 0deg;
    var ap: angle = 0deg;
    var am: angle = 0deg;
    var i: angle = 0deg;
    var half: int = 0;
    var rank: int = global(GVAR_RANK);
    var r: int = 0;
    while r < ROUNDS {
        e = atan2($player_y - $self_y, $player_x - $self_x); // source %ANGLE_PLAYER
        half = (h as int) / 2; // source fan way offset delta/2
        ap = e + (half as angle);
        am = e - (half as angle);

        // A+2 center pair (source etDist 0, type 18/4)
        sh_sprite(2, TH17_BIG_BALL, BIG_COLOR);
        fire_at(2, ap, 0fx);
        fire_at(2, am, 0fx);

        // A / A+1: five pairs around the radius-20 spawn circle (source etOffsetRad)
        i = e;
        for s in 0..5 {
            sh_offset_rad(0, i, 20fx);
            fire_at(0, ap, 0fx);
            fire_at(0, am, 0fx);
            i = i + 36deg; // source increment 0.628319 rad
            sh_offset_rad(1, i, 20fx);
            fire_at(1, ap, 0fx);
            fire_at(1, am, 0fx);
            i = i + 36deg;
        }

        // A+2 tails behind the center, type 23/4; source DIFF adds 1/2/3 pairs.
        if rank >= 1 {
            sh_sprite(2, TH17_BIG_STAR_R, BIG_COLOR);
            fire_at(2, ap, -32fx);
            fire_at(2, am, -32fx);
        }
        if rank >= 2 {
            sh_sprite(2, TH17_BIG_STAR_R, BIG_COLOR);
            fire_at(2, ap, -48fx);
            fire_at(2, am, -48fx);
        }
        if rank >= 3 {
            sh_sprite(2, TH17_BIG_STAR_R, BIG_COLOR);
            fire_at(2, ap, -64fx);
            fire_at(2, am, -64fx);
        }

        h = h - (STEP_BAM as angle); // source %H -= 4.2715445, then validRad
        // TH17 validRad uses signed angles. An extra turn would rotate the half-step by 180°.
        var hn: int = (h as int) % 65536;
        if hn > 32768 { hn = hn - 65536; }
        if hn < -32768 { hn = hn + 65536; }
        h = hn as angle;
        if rank == RANK_EASY { step_wait(10); } else { step_wait(6); }
        r = r + 1;
    }
}

// Net spawn distance is etDist - 4*0.1 (ANIM a=1 rewind along own angle).
// sh_dist drops the fractional part, so the 0.4 px rewind rides the Cartesian offset.
sub fire_at(id: int, a: angle, dist: fx) {
    sh_offset(id, -0.4fx * cos(a), -0.4fx * sin(a));
    sh_dist(id, dist);
    sh_angle(id, a, 0deg);
    sh_fire(id);
}

// moveRand(100, 0, 0.6) with moveLimit(0,128,280,96):
// inner zone x in [-70,70], y in [104,152]; clamp x [-140,140], y [80,176].
sub arm_step() {
    var k: int = self_int(0) + 1;
    set_self_int(0, k);
    var speed: fx = 0fx;
    if k < MOVE_FRAMES { speed = ((MOVE_FRAMES - k) as fx) * 0.006fx; } // 0.6*(1-k/100)
    var nx: fx = $self_x + self_fx(0) * speed;
    var ny: fx = $self_y + self_fx(1) * speed;
    if nx < -140fx { nx = -140fx; }
    if nx > 140fx { nx = 140fx; }
    if ny < 80fx { ny = 80fx; }
    if ny > 176fx { ny = 176fx; }
    move_vel_xy(0, nx - $self_x, ny - $self_y, EASE_LINEAR);
}

sub step_wait(n: int) {
    for f in 0..n {
        wait(1);
        arm_step();
    }
}

sub begin_move_rand() {
    // source 412: signed uniform * pi, then /3 or /4 with the player-x branch.
    var r: int = rand(65536) - 32768;
    var a: int = r / 3;
    if $self_x < -70fx {
        a = r / 3;
    } else if $self_x > 70fx {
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
    if $self_y < 104fx {
        if a < 0 { a = -a; }
    } else if $self_y > 152fx {
        if a < 0 { a = -a; }
        a = -a;
    }
    // native +/-pi/2 guard, 0.05 rad ~ 522 BAM
    if a > -16906 && a < -15862 {
        if a < -16384 { a = -16906; } else { a = -15862; }
    } else if a > 15862 && a < 16906 {
        if a < 16384 { a = 15862; } else { a = 16906; }
    }
    set_self_fx(0, cos(a as angle));
    set_self_fx(1, sin(a as angle));
    set_self_int(0, 0);
    arm_step();
}
