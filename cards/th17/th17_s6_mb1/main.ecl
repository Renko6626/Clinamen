// TH17 v1.00b Stage 6 midboss non-spell. Source: st06mbs.ecl.txt:8-42 (MBoss),
// :44-61 (MBoss1), :63-117 (MBoss1_at), default.ecl.txt:205-217 (EffChargePoint3, visual only).
// Practice shell: 120-frame opening buffer is folded into the phase timer; the boss exists from
// frame 0 protected by set_invuln, so HP cannot drop inside the buffer. Source t=0 begins after
// OPENING_BUFFER.

const TH17_ARROW: int = 848;          // bullet-types.md original type 31

const TIME_LIMIT: int = 1620;         // OPENING_BUFFER 120 + source 1500
const OPENING_BUFFER: int = 120;
const BOSS_HP: int = 17000;           // lifeSet(17000)

const BOSS_X: fx = -192fx;            // movePos(-192,-64)
const BOSS_Y: fx = -64fx;
const HURT_R: fx = 24fx;              // setHurtbox(48) -> inradius
const HIT_R: fx = 20fx;               // setHitbox(40) -> inradius

const MOVE_FRAMES: int = 100;         // movePosTime(100, mode 4, 0, 128)
const ARENA_CX: fx = 0fx;             // moveLimit(0, 128, 280, 256)
const ARENA_CY: fx = 128fx;
const ARENA_HW: fx = 140fx;           // width 280 / 2
const ARENA_HH: fx = 128fx;           // height 256 / 2
const INNER_X: fx = 70fx;             // width / 4 direction-selection gate
const INNER_YLO: fx = 64fx;           // cy - height/4
const INNER_YHI: fx = 192fx;          // cy + height/4

const MR_FRAMES: int = 200;           // moveRand(200, 0, 0.3)
const MR_SPEED: fx = 0.3fx;

const ROUNDS: int = 70;               // MBoss1_at $J = 70
const ROUND_STEP: angle = 9deg;       // (pi/20) * C per round
const SIDE_HALF_PI: angle = 90deg;    // pi/2: base = player angle -/+ pi/2
const BASE_OFFSET: fx = 160fx;        // etOffsetRad radius -160 / etDist 160
const ANIM_BACK_FRAMES: int = 4;      // ANIM birth reverse-roll position -= 4*velocity
const WAVE_WAIT: int = 5;             // wait(5) between waves
const SIDE_WAIT: int = 30;            // MBoss1 wait(30) after each side
const ENTRY_WAIT: int = 80;           // MBoss1 wait(80) before first side
const PRE_LIMIT_WAIT: int = 40;       // MBoss wait(40) before moveLimit

// Shared int slot 0 = moveRand step counter; fx slots 0/1 = logical direction cos/sin.
sub arm_step() {
    var k: int = self_int(0) + 1;
    set_self_int(0, k);
    var sp: fx = 0fx;
    if k < MR_FRAMES {
        sp = (MR_FRAMES - k) as fx / MR_FRAMES * MR_SPEED;
    }
    var nx: fx = $self_x + self_fx(0) * sp;
    var ny: fx = $self_y + self_fx(1) * sp;
    if nx < ARENA_CX - ARENA_HW { nx = ARENA_CX - ARENA_HW; }
    if nx > ARENA_CX + ARENA_HW { nx = ARENA_CX + ARENA_HW; }
    if ny < ARENA_CY - ARENA_HH { ny = ARENA_CY - ARENA_HH; }
    if ny > ARENA_CY + ARENA_HH { ny = ARENA_CY + ARENA_HH; }
    move_vel_xy(0, nx - $self_x, ny - $self_y, EASE_LINEAR);
}

// moveRand(200, 0, 0.3): one fixed direction from the current position/player x; the speed
// then decays linearly from MR_SPEED to 0 over MR_FRAMES ticks.
sub pick_move_dir() {
    var r: int = rand(65536) - 32768;   // signed unit random * pi, already BAM
    var a: int = r / 3;
    if $self_x < -INNER_X {
        a = r / 3;
    } else if $self_x > INNER_X {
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
    if $self_y < INNER_YLO {
        if a < 0 { a = -a; }
    } else if $self_y > INNER_YHI {
        if a < 0 { a = -a; }
        a = -a;
    }
    // Native guard keeps |angle| off +-pi/2 by 0.05 rad (~522 BAM).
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

sub step_wait(n: int) {
    for i in 0..n {
        wait(1);
        arm_step();
    }
}

// MBoss1_at: one side of the sweeping fan. Source does etNew/etSprite/etAim(1)/etCount each
// call; each of ROUNDS rounds rewrites etOffsetRad/etAngle then fires one fan of `count` ways.
// Delta is the per-way angle step; speed is the fan speed. dir=+1 -> base = player-pi/2,
// advancing +9deg; dir=-1 -> base = player+pi/2, advancing -9deg.
sub shoot_side(count: int, delta: angle, speed: fx, dir: int) {
    var rk: int = global(GVAR_RANK);
    var base: angle = aim_player();
    if dir > 0 { base = base - SIDE_HALF_PI; } else { base = base + SIDE_HALF_PI; }
    var adv: angle = ROUND_STEP;
    if dir < 0 { adv = 0deg - ROUND_STEP; }

    sh_reset(0);
    sh_sprite(0, TH17_ARROW, 6);
    sh_ring(0, 0);                    // mode 1 = fixed fan about the base
    sh_aim(0, 0);
    sh_count(0, count, 1);
    sh_speed(0, speed, 0fx);
    // Net birth distance folds the ANIM reverse-roll: etDist 160 - 4*speed.
    sh_dist(0, BASE_OFFSET - ANIM_BACK_FRAMES as fx * speed);

    var cur: angle = base;
    for r in 0..ROUNDS {
        sh_offset_rad(0, cur, 0fx - BASE_OFFSET);
        sh_angle(0, cur, delta);
        // Easy fires only on even rounds but still advances the base angle.
        if rk != RANK_EASY || r % 2 == 0 {
            sh_fire(0);
        }
        cur = cur + adv;
        step_wait(WAVE_WAIT);
    }
}

async sub boss_pattern() {
    var rank: int = global(GVAR_RANK);
    var count: int = 14;
    var delta: angle = 12deg;
    var speed: fx = 1.8fx;
    if rank == RANK_EASY {
        count = 7; delta = 16deg; speed = 1.2fx;
    } else if rank == RANK_NORMAL {
        count = 10; delta = 14deg; speed = 1.2fx;
    } else if rank == RANK_HARD {
        count = 12; delta = 12deg; speed = 1.6fx;
    }

    wait(OPENING_BUFFER);
    move_to(MOVE_FRAMES, ARENA_CX, ARENA_CY, EASE_QUAD_OUT);
    wait(PRE_LIMIT_WAIT);
    wait(ENTRY_WAIT);
    loop {
        pick_move_dir();
        shoot_side(count, delta, speed, 1);
        step_wait(SIDE_WAIT);
        pick_move_dir();
        shoot_side(count, delta, speed, -1);
        step_wait(SIDE_WAIT);
    }
}

async sub boss_main() {
    set_hurtbox(HURT_R);
    set_hitbox(HIT_R);
    set_invuln(OPENING_BUFFER);
    // Replaces setInterrupt(1,0,1500,"MBossDead") / setTimeout(1,"MBossEscape"):
    // HP to 0 -> hitkill end, time -> timeout end. Drops/FX omitted per task.
    phase_begin(0, boss_pattern, TIME_LIMIT, 0);
    wait_spell();
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(BOSS_X, BOSS_Y, BOSS_HP, 0, 0, 0, boss_main);
    loop { wait(600); }
}
