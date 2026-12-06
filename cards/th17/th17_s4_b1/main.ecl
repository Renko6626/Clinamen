// TH17 v1.00b st04bs Boss1 -- Stage 4 boss first nonspell (normal flow).
// Source: st04bs.ecl.txt:56-85 (Boss1), 87-145 (Boss1_at), 205-217 (EffChargePoint3);
// entry state st04bs.ecl.txt:8-54 (Boss/Boss1).
//
// Standalone segment: source entry 17400 HP, next interrupt at 2400 -> 15000 killable.
// Boss() entry invuln(120) already ran through the entry wait/dialogue and Boss1 adds
// none (task.md), so only the 120-frame practice buffer protects here. The phase timer
// is 120 buffer + 2100 source interrupt window and is continuous with the source clock.
//
// Omitted per approved policy: EffChargePoint3/anm/sound/lifeMarker/stars/fog, the
// unused $I0/$I1 writes, EX SPEEDUP (visual), and the Easy-gate is kept as the source
// `unless ($DIFF != 0 || $F % 2 == 0)` test. ANIM(a=1) keeps only its birth back-off
// (4 x initial speed along the shot angle), folded into sh_dist.

const TIME_LIMIT: int = 2220;
const OPENING_BUFFER: int = 120;
const SOURCE_PRELUDE: int = 80;     // source wait(80) before the first volley
const DIR_FRAMES: int = 180;        // $G = 180 -> 180 volleys per Boss1_at
const REST_WAIT: int = 120;         // source wait(120) after moveRand

const BASE_ASYNC: int = 28672;      // 2.7488935 rad = 157.5 deg
const BASE_SYNC: int = 4096;        // 0.3926991 rad = 22.5 deg
const RAND_SPAN: int = 910;         // %RANDF2 * 0.08726646 rad = [0, 5 deg)
const E0_BAM: int = 40503;          // 3.883222 rad: first per-volley base step
const E_DRIFT_NUM: int = 9127;      // 0.000175 rad/volley /2 in BAM x 10000

// Source Boss1_at EX chain: ANIM(a=1, back-off -> sh_dist) -> SPEEDUP (visual,
// omitted) -> WAIT(10) -> VELTIME(120, r = 2.1/3.5/3.0, s = -1 keeps the shot angle).
xformdef SHARD_MOTION(wait_frames: int, target_speed: fx) {
    wait(wait_frames);
    step_speed(target_speed, 120);
}

// Source etNew/etAim(3)/etSprite(10,$B)/etCount(3|3|3|6,1)/etSpeed(0.5,1.0):
// fixed-direction ring, one layer (the source 10 deg layer step is inert at M = 1).
sub setup_emitter(id: int, color: int, ways: int, target: fx) {
    sh_reset(id);
    sh_sprite(id, TH17_SHARD, color);
    sh_ring(id, 1);
    sh_aim(id, 0);
    sh_count(id, ways, 1);
    sh_speed(id, 0.5fx, 0fx);
    sh_dist(id, -2fx);
    sh_xform(id, SHARD_MOTION(10, target));
}

// One BOSS1_at_712 volley at local frame u. E/N alternate 1/2-frame waits, so volleys
// land at u % 3 in {0, 1} with j = 2*(u/3) + u%3; H/L fire every frame (j = u).
// Base angle: C_j = C0 + D * (j*E0 + 0.000175 rad * j*(j-1)/2), i.e. the source
// %C += %E*$D with %E growing 0.000175 rad per volley.
sub fire_volley(id: int, u: int, c0: int, d: int, slow: int, rank: int) {
    var j: int = 0;
    var due: int = 0;
    if slow == 1 {
        var rem: int = u % 3;
        if rem < 2 {
            due = 1;
            j = 2 * (u / 3) + rem;
        }
    } else {
        due = 1;
        j = u;
    }
    if due == 1 && j < DIR_FRAMES {
        if rank != RANK_EASY || j % 2 == 0 {
            var c: int = c0 + d * (j * E0_BAM + (j * (j - 1) * E_DRIFT_NUM) / 10000);
            sh_angle(id, c as angle, 0deg);
            sh_fire(id);
        }
    }
}

// Source moveRand(60, 4, 0.7f) over Boss() moveLimit(0, 128, 280, 64):
// inner direction region x +-70, y 112..144; position clamp x[-140,140], y[96,160].
sub begin_move() {
    var r: int = rand(65536) - 32768;
    var a: int = r / 4;
    if $self_x < -70fx {
        a = r / 3;
    } else if $self_x > 70fx {
        a = r / 3 + 32768;
        if a > 32768 { a = a - 65536; }
    } else {
        var choose: int = rand(65536) % 3;
        if $player_x > $self_x {
            if choose == 0 { a = a + 32768; }
        } else {
            if choose != 0 { a = a + 32768; }
        }
    }
    if $self_y < 112fx {
        if a < 0 { a = 0 - a; }
    } else if $self_y > 144fx {
        if a > 0 { a = 0 - a; }
    }
    if a > -16906 && a < -15862 {
        if a < -16384 { a = -16906; } else { a = -15862; }
    } else if a > 15862 && a < 16906 {
        if a < 16384 { a = 15862; } else { a = 16906; }
    }
    set_self_fx(0, cos(a as angle));
    set_self_fx(1, sin(a as angle));
}

// k-th source movement tick: speed = 0.7 * (1 - k/60), clamped per axis.
sub arm_move(k: int) {
    var speed: fx = 0fx;
    if k < 60 { speed = ((60 - k) as fx) / 60fx * 0.7fx; }
    var nx: fx = $self_x + self_fx(0) * speed;
    var ny: fx = $self_y + self_fx(1) * speed;
    if nx < -140fx { nx = -140fx; }
    if nx > 140fx { nx = 140fx; }
    if ny < 96fx { ny = 96fx; }
    if ny > 160fx { ny = 160fx; }
    move_vel_xy(0, nx - $self_x, ny - $self_y, EASE_LINEAR);
}

// Source Boss1 cycle: async Boss1_at(0) starts at cycle frame 0; main waits
// 140/140/100/170 then calls Boss1_at(1) synchronously, which blocks for the same
// 180-volley run; moveRand and wait(120) follow. So dir 1 starts at `main_wait`
// and the next cycle begins 120 frames after the sync run ends. The two rings
// overlap while both are firing (separate emitter slots 0 and 1).
async sub boss_pattern() {
    set_invuln(OPENING_BUFFER);
    set_hurtbox(20fx);
    set_hitbox(24fx);
    wait(OPENING_BUFFER);
    wait(SOURCE_PRELUDE);

    var rank: int = global(GVAR_RANK);
    var ways: int = 3;
    var target: fx = 2.1fx;
    var main_wait: int = 140;
    var dir_len: int = 270;     // E/N: 90 waits of 1 + 90 waits of 2
    var slow: int = 1;
    if rank == RANK_HARD {
        target = 3.5fx;
        main_wait = 100;
        dir_len = 180;
        slow = 0;
    } else if rank == RANK_LUNATIC {
        ways = 6;
        target = 3.0fx;
        main_wait = 170;
        dir_len = 180;
        slow = 0;
    }
    var cycle_len: int = main_wait + dir_len + REST_WAIT;

    setup_emitter(0, 10, ways, target);
    setup_emitter(1, 13, ways, target);

    var u: int = 0;
    var c0_async: int = BASE_ASYNC;
    var c0_sync: int = BASE_SYNC;
    var mv_active: int = 0;
    var mv_k: int = 0;

    loop {
        if u >= cycle_len { u = 0; }

        if u == 0 { c0_async = BASE_ASYNC + rand(RAND_SPAN); }
        var u1: int = u - main_wait;
        if u1 == 0 { c0_sync = BASE_SYNC + rand(RAND_SPAN); }

        if u < dir_len { fire_volley(0, u, c0_async, 1, slow, rank); }
        if u1 >= 0 && u1 < dir_len { fire_volley(1, u1, c0_sync, -1, slow, rank); }

        if u == main_wait + dir_len {
            begin_move();
            mv_active = 1;
            mv_k = 0;
        }
        if mv_active == 1 {
            mv_k = mv_k + 1;
            arm_move(mv_k);
            if mv_k >= 60 { mv_active = 0; }
        }

        wait(1);
        u = u + 1;
    }
}

async sub boss_main() {
    phase_begin(0, boss_pattern, TIME_LIMIT, 0);
    wait_spell();
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0fx, 128fx, 15000, 0, 0, 0, boss_main);
    loop { wait(600); }
}
