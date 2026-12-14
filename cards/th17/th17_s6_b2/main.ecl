// TH17 v1.00b st06bs::BossCard1 方形「方形造形術」, source st06bs.ecl.txt:775-1071.
// Source display HP 2600 is spell-scaled x7 -> equivalent 18200; source window 3300 frames.
// Card frame 0 is spawn; the 120-frame practice buffer is inside TIME_LIMIT and the source
// attack (first fire at source +90) runs after it.
const TH17_SHARD: int = 512;  // TH17 type 10
const TIME_LIMIT: int = 3420;
const OPENING_BUFFER: int = 120;

// moveRand(100, 0, 0.6) with moveLimit(0, 128, 120, 64): linear speed 0.6*(1-k/100),
// position clamped to x[-60,60], y[96,160]; direction inner region x+-30, y112..144.
const MOVE_FRAMES: int = 100;

// Boss1Card_at(count A, color B, base C, speed D), source st06bs.ecl.txt:120-154.
// Emitter: etAim 3 fixed-direction ring, etSprite(10, B), etCount(4, 1), etAngle(0, 0.349),
// etSpeed(1, 1), etEx type 2 ANIM a=1. Mode 3 with N=4, M=1 emits 4 bullets per etOn at
// alpha + 90k, speed = s0. The loop runs A times forward (C+E) then A times backward (C-E);
// E = getAngle from (1, F) to (0, 0) = atan2(-F, -1), so cos(E) is negative and the speed
// is negative (native reverse flight). F walks 0..(A-1)/A forward and 1..1/A backward.
// ANIM entry keeps position -= 4*velocity; the rest of the birth stage is omitted
// (approved). All shots of one call are fired at the current boss position.
// Each acc of one call fires from the same boss position; hoist it out of the loops.
// The 4-way ring directions are dir + 90k, so their unit vectors are (c,s), (-s,c),
// (-c,-s), (s,-c) and only ox = 4*spd*c, oy = 4*spd*s need one cos/sin pair per shot.
// One call can be 8A >= 112 bullets on Lunatic; keep the per-frame instruction count
// inside the 4096 task budget without adding waits (same-frame geometry is required).
sub card_at(count: int, color: int, base: angle, speed: fx) {
    var c_fx: fx = count as fx;
    var bx: fx = $self_x;
    var by: fx = $self_y;
    for fi in 0..count {
        var f: fx = (fi as fx) / c_fx;
        var e: angle = atan2(0fx - f, 0fx - 1fx);
        var dir: angle = base + e;
        var spd: fx = speed / cos(e);
        var c: fx = cos(dir);
        var s: fx = sin(dir);
        var ox: fx = 4fx * spd * c;
        var oy: fx = 4fx * spd * s;
        _ = fire(TH17_SHARD, color, bx - ox, by - oy, spd, dir, none, none);
        _ = fire(TH17_SHARD, color, bx + oy, by - ox, spd, dir + 90deg, none, none);
        _ = fire(TH17_SHARD, color, bx + ox, by + oy, spd, dir + 180deg, none, none);
        _ = fire(TH17_SHARD, color, bx - oy, by + ox, spd, dir + 270deg, none, none);
    }
    for ri in 0..count {
        var rf: fx = 1fx - (ri as fx) / c_fx;
        var re: angle = atan2(0fx - rf, 0fx - 1fx);
        var rdir: angle = base - re;
        var rspd: fx = speed / cos(re);
        var rc: fx = cos(rdir);
        var rs: fx = sin(rdir);
        var rox: fx = 4fx * rspd * rc;
        var roy: fx = 4fx * rspd * rs;
        _ = fire(TH17_SHARD, color, bx - rox, by - roy, rspd, rdir, none, none);
        _ = fire(TH17_SHARD, color, bx + roy, by - rox, rspd, rdir + 90deg, none, none);
        _ = fire(TH17_SHARD, color, bx + rox, by + roy, rspd, rdir + 180deg, none, none);
        _ = fire(TH17_SHARD, color, bx - roy, by + rox, rspd, rdir + 270deg, none, none);
    }
}

// Shared enemy slots: int slot0 = next motion step; fx slot0/1 = logical unit direction.
// Same recipe as the verified TH18 BossCard1 helper (moveRand ABS layer, linear speed
// interpolation inherited from the card entry moveVelTime(0,0,...)), only the source
// numbers differ. Bounds are applied per frame, no reflection.
sub card_arm_next_step() {
    var k: int = self_int(0) + 1;
    set_self_int(0, k);
    var spd: fx = 0fx;
    if k < MOVE_FRAMES { spd = ((MOVE_FRAMES - k) as fx) / (MOVE_FRAMES as fx) * 0.6fx; }
    var nx: fx = $self_x + self_fx(0) * spd;
    var ny: fx = $self_y + self_fx(1) * spd;
    if nx < -60fx { nx = -60fx; }
    if nx > 60fx { nx = 60fx; }
    if ny < 96fx { ny = 96fx; }
    if ny > 160fx { ny = 160fx; }
    move_vel_xy(0, nx - $self_x, ny - $self_y, EASE_LINEAR);
}
sub card_idle() {
    set_self_fx(0, 0fx);
    set_self_fx(1, 0fx);
    set_self_int(0, MOVE_FRAMES);
}
sub card_begin_angle(a: angle) {
    set_self_fx(0, cos(a));
    set_self_fx(1, sin(a));
    set_self_int(0, 0);
    card_arm_next_step();
}
sub card_move_rand() {
    // Source direction: signed random * pi (BAM ints, no wrap before the fabs tests).
    var r: int = rand(65536) - 32768;
    var a: int = r / 3;
    if $self_x < -30fx {
        a = r / 3;
    } else if $self_x > 30fx {
        a = r / 3 + 32768;
        if a > 32768 { a = a - 65536; } // source normalizes only this branch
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
    // Native +-pi/2 guard, 0.05 rad band around +-16384 BAM.
    if a > -16906 && a < -15862 {
        if a < -16384 { a = -16906; } else { a = -15862; }
    } else if a > 15862 && a < 16906 {
        if a < 16384 { a = 15862; } else { a = 16906; }
    }
    card_begin_angle(a as angle);
}
// Replace source wait(n) after moveRand: arm the next source motion tick each frame.
sub card_wait(frames: int) {
    for i in 0..frames {
        wait(1);
        card_arm_next_step();
    }
}

async sub pattern() {
    // Source difficulty stacks: big count A 5/8/12/14, ring count A 3/7/8/8,
    // color 6/6/13/13, big wait 60/60/50/40, ring wait 15/15/13/11; speed 2.0 all ranks.
    var rank: int = global(GVAR_RANK);
    var big_n: int = 5;
    var ring_n: int = 3;
    var color: int = 6;
    var big_gap: int = 60;
    var ring_gap: int = 15;
    if rank == 1 { big_n = 8; ring_n = 7; }
    if rank >= 2 { big_n = 12; ring_n = 8; color = 13; big_gap = 50; ring_gap = 13; }
    if rank == 3 { big_n = 14; big_gap = 40; ring_gap = 11; }

    wait(OPENING_BUFFER);
    // Source entry: stop old motion, movePosTime(60, 4, 0, 128); moveLimit(0,128,120,64).
    move_to(60, 0fx, 128fx, EASE_QUAD_OUT);
    card_idle();
    wait(90);
    loop {
        // First half: two big calls at ANGLE_PLAYER and ANGLE_PLAYER-45deg, then 20 rings
        // stepping +8deg, then moveRand and a 120-frame wait.
        var a: angle = aim_player();
        card_at(big_n, color, a, 2fx);
        card_wait(big_gap);
        a = a - 45deg;
        card_at(big_n, color, a, 2fx);
        card_wait(big_gap);
        card_wait(60);                       // source anmPlay/playSound + wait(60)
        a = aim_player();
        for i in 0..20 {
            card_at(ring_n, color, a, 2fx);
            a = a + 8deg;
            card_wait(ring_gap);
        }
        card_move_rand();
        card_wait(120);
        // Second half: mirror of the first, rings step -8deg.
        a = aim_player();
        card_at(big_n, color, a, 2fx);
        card_wait(big_gap);
        a = a - 45deg;
        card_at(big_n, color, a, 2fx);
        card_wait(big_gap);
        card_wait(60);
        a = aim_player();
        for j in 0..20 {
            card_at(ring_n, color, a, 2fx);
            a = a - 8deg;
            card_wait(ring_gap);
        }
        card_move_rand();
        card_wait(120);
    }
}

async sub boss_main() {
    set_invuln(122);   // 120-frame practice buffer plus spawn offset
    set_hitbox(24fx);  // source setHitbox(48,48): circle uses half the side
    set_hurtbox(20fx); // source setHurtbox(40,40)
    spell_begin(0, 60, pattern, TIME_LIMIT, 0, 0, 0);
    wait_spell();
    move_vel(0, 0deg, 0fx, EASE_LINEAR);
    loop { wait(1); }
}
sub main() {
    _ = spawn_enemy(0fx, 128fx, 18200, 0, 0, 0, boss_main);
    loop { wait(600); }
}
