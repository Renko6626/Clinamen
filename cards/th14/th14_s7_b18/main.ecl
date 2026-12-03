// th14_s7_b18 — TH14 v1.00b st07bs.ecl Boss10 (135-174) -> BossCard10 (997-1108).
// spellEx 119「プリスティンビート」, source !O -> rank 4 only.
// card frame 0 = Boss10 entry; native spell clock 0 = BossCard10's timerReset (~card frame 120).

const TIME_LIMIT: int = 7744;      // 120 wrapper + 7200 native + tail budget
const SPELL_ID: int = 119;
const SPELL_BONUS: int = 500000;   // spellEx third field
const SPELL_TIME: int = 7200;      // spellEx(119, $A*60), $A = 120
const BOSS_HP: int = 56000;        // source 8000 HP × 7
const PHASE_TIMEOUT: int = 5400;   // source ($A-30)*60 internal fallback

// Enemy shared slots owned by this card:
//   int0 = source $I0 (bullet colour)   int1 = moveRand step counter
//   int3 = emit phase gate (source killAsync(0/1))
//   fx0/fx1 = moveRand logical direction (cos, sin)

// ---- moveRand(60, 0, 0.6) + moveLimit(0,128,280,64), source 1130/1180/1220 ----
// Shared recipe (th16/movement.md): direction is sampled once per call, speed is the
// logical scalar 0.6*(1-k/60), position is clamped to x[-140,140] y[96,160] per frame,
// and the source's move->ECL order is emulated by arming the next step during ECL.
sub arm_next_step() {
    var k: int = self_int(1) + 1;
    set_self_int(1, k);
    var speed: fx = 0fx;
    if k < 60 { speed = 0.6fx * ((60 - k) as fx / 60); }
    var nx: fx = $self_x + self_fx(0) * speed;
    var ny: fx = $self_y + self_fx(1) * speed;
    if nx < -140fx { nx = -140fx; }
    if nx > 140fx { nx = 140fx; }
    if ny < 96fx { ny = 96fx; }
    if ny > 160fx { ny = 160fx; }
    move_vel_xy(0, nx - $self_x, ny - $self_y, EASE_LINEAR);
}

sub begin_dir(a: angle) {
    set_self_fx(0, cos(a));
    set_self_fx(1, sin(a));
    set_self_int(1, 0);
    arm_next_step();
}

sub move_rand() {
    // source 412: signed uniform angle * pi, x<-70 / x>70 / central branch, y 112..144
    // fabs fixup, then the native +-pi/2 guard (0.05 rad ~= 522 BAM).
    var r: int = rand(65536) - 32768;
    var a: int = r / 3;
    if $self_x < -70fx {
        a = r / 3;
    } else if $self_x > 70fx {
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
    if a > -16906 && a < -15862 {
        if a < -16384 { a = -16906; } else { a = -15862; }
    } else if a > 15862 && a < 16906 {
        if a < 16384 { a = 15862; } else { a = 16906; }
    }
    begin_dir(a as angle);
}

// Per-frame waits for the emitting task: stop when the source killAsync point hit,
// and keep the source movement stepping (only the driving task may call the arm helper).
sub emit_wait(ph: int, n: int) {
    for i in 0..n {
        if self_int(3) != ph { return; }
        wait(1);
        arm_next_step();
    }
}

// Parallel async emitter / non-driving waits: same stop gate, movement not armed.
sub emit_wait_plain(ph: int, n: int) {
    for i in 0..n {
        if self_int(3) != ph { return; }
        wait(1);
    }
}

sub w(arm: int, ph: int, n: int) {
    if arm != 0 { emit_wait(ph, n); } else { emit_wait_plain(ph, n); }
}

// ---- emitters (etNew/etAim/etSprite/etCount/etAngle/etSpeed/etEx/etDist/etOn) ----

// BossCard10_beat1 (1247-1259): 52-way aimed half-offset ring, speed 4.5,
// type42/colour6, etEx ANIM a=1 back-off 4*4.5=18, etDist 32 -> net 14.
sub beat1() {
    sh_reset(0);
    sh_sprite(0, TH14_REST, 6);
    sh_ring(0, 1);
    sh_aim(0, 1);
    sh_count(0, 52, 1);
    sh_speed(0, 4.5fx, 0fx);
    sh_angle(0, (32768 / 52) as angle, 0deg);
    sh_dist(0, 14fx);
    sh_fire(0);
}

// BossCard10_beat2/beat2b (1261-1289): aim mode 10, N ways x 3 layers, speeds
// 2.0/1.9/1.9, type8 colour $I0, one %RANDRAD base per wave, etOffset (ox,oy).
// mode10 layers: q0 = alpha+(R(i)+H), q1/q2 = alpha-(R(i)+delta) and H=delta for both,
// so q1/q2 are one duplicated ring; the mirrored ring is expressed as the same point
// set of a +ring (creation-order only difference, no consumer).
sub beat2_n(n: int, ox: fx, oy: fx) {
    var base: int = rand(65536) - 32768;
    sh_reset(1);
    sh_sprite(1, TH14_RICE, self_int(0));
    sh_ring(1, 1);
    sh_aim(1, 0);
    sh_count(1, n, 1);
    sh_speed(1, 2fx, 0fx);
    sh_angle(1, base as angle, 0deg);
    sh_offset(1, ox, oy);
    sh_dist(1, -8fx);
    sh_fire(1);
    sh_reset(2);
    sh_sprite(2, TH14_RICE, self_int(0));
    sh_ring(2, 1);
    sh_aim(2, 0);
    sh_count(2, n, 2);
    sh_speed(2, 1.9fx, 0fx);
    sh_angle(2, (base - 91) as angle, 0deg);
    sh_offset(2, ox, oy);
    sh_dist(2, -7.6fx);
    sh_fire(2);
}

// BossCard10_beat3 (1291-1304): 36-way aimed ring, speed 3.0, type39 colour 0,
// ANIM back-off 4*3=12, etDist 32 -> net 20.
sub beat3() {
    sh_reset(0);
    sh_sprite(0, TH14_NOTE_BLUE, 0);
    sh_ring(0, 1);
    sh_aim(0, 1);
    sh_count(0, 36, 1);
    sh_speed(0, 3fx, 0fx);
    sh_angle(0, 0deg, 0deg);
    sh_dist(0, 20fx);
    sh_fire(0);
}

// ---- BossCard10_at3b / at4b (1186-1202, 1226-1245) ----

sub at3b_body(arm: int, ph: int) {
    w(arm, ph, 22);
    if self_int(3) != ph { return; }
    beat2_n(32, 32fx, 0fx);
    w(arm, ph, 23);
    if self_int(3) != ph { return; }
    beat2_n(32, -32fx, 0fx);
    w(arm, ph, 11);
    if self_int(3) != ph { return; }
    beat2_n(32, 64fx, -32fx);
    w(arm, ph, 11);
    if self_int(3) != ph { return; }
    beat2_n(32, -64fx, -32fx);
    w(arm, ph, 12);
    if self_int(3) != ph { return; }
    beat2_n(32, 0fx, 32fx);
    w(arm, ph, 11);
}

sub at4b_body(arm: int, ph: int) {
    w(arm, ph, 22);
    if self_int(3) != ph { return; }
    beat2_n(25, 64fx, 0fx);
    w(arm, ph, 11);
    if self_int(3) != ph { return; }
    beat2_n(25, -64fx, 0fx);
    w(arm, ph, 12);
    w(arm, ph, 11);
    if self_int(3) != ph { return; }
    beat2_n(25, 32fx, -32fx);
    w(arm, ph, 6);
    if self_int(3) != ph { return; }
    beat2_n(25, -32fx, -32fx);
    w(arm, ph, 6);
    if self_int(3) != ph { return; }
    beat2_n(25, 96fx, -32fx);
    w(arm, ph, 11);
    if self_int(3) != ph { return; }
    beat2_n(25, -96fx, -32fx);
    w(arm, ph, 11);
    if self_int(3) != ph { return; }
    beat2_n(25, 0fx, 32fx);
}

async sub at3b_async(ph: int) {
    at3b_body(0, ph);
}

async sub at4b_async(ph: int) {
    at4b_body(0, ph);
}

// ---- async emitters = source async 0 (at / at2 / at3 / at4) ----

// BossCard10_at (1110-1134): $I0=6, 90 | beat1 | 45 | beat2 x2 | 45 | beat2 | moveRand
async sub at_emitter(ph: int) {
    set_self_int(0, 6);
    loop {
        emit_wait(ph, 90);
        if self_int(3) != ph { return; }
        beat1();
        emit_wait(ph, 45);
        if self_int(3) != ph { return; }
        beat2_n(32, 32fx, 0fx);
        beat2_n(32, -32fx, 0fx);
        emit_wait(ph, 45);
        if self_int(3) != ph { return; }
        beat2_n(32, 0fx, 32fx);
        move_rand();
    }
}

// BossCard10_at2 (1136-1162): $I0=4, 90 | beat1 | 45 | beat2 x2 | 33 | beat2 |
// 12 | beat2 | moveRand
async sub at2_emitter(ph: int) {
    set_self_int(0, 4);
    loop {
        emit_wait(ph, 90);
        if self_int(3) != ph { return; }
        beat1();
        emit_wait(ph, 45);
        if self_int(3) != ph { return; }
        beat2_n(32, 32fx, 0fx);
        beat2_n(32, -32fx, 0fx);
        emit_wait(ph, 33);
        if self_int(3) != ph { return; }
        beat2_n(32, 0fx, -32fx);
        emit_wait(ph, 12);
        if self_int(3) != ph { return; }
        beat2_n(32, 0fx, 32fx);
        move_rand();
    }
}

// BossCard10_at3 (1164-1184): $I0=2, 90 | beat1 | at3b sync (async id 1 spawn after)
// | moveRand. at3b occupies 90 frames, so the async copy starts at the loop tail.
async sub at3_emitter(ph: int) {
    set_self_int(0, 2);
    loop {
        emit_wait(ph, 90);
        if self_int(3) != ph { return; }
        beat1();
        at3b_body(1, ph);
        if self_int(3) != ph { return; }
        spawn at3b_async(ph);
        move_rand();
    }
}

// BossCard10_at4 (1204-1224): $I0=13, same shape with at4b (25-way bursts).
async sub at4_emitter(ph: int) {
    set_self_int(0, 13);
    loop {
        emit_wait(ph, 90);
        if self_int(3) != ph { return; }
        beat1();
        at4b_body(1, ph);
        if self_int(3) != ph { return; }
        spawn at4b_async(ph);
        move_rand();
    }
}

// ---- spell pattern: BossCard10 phase machine (1002-1108) ----

async sub card_pattern() {
    // 1018 movePosTime(60,4,0,144)
    move_to(60, 0fx, 144fx, EASE_QUAD_OUT);
    // 1025 "+60": at (async 0) starts at native 60
    wait(60);

    // 1030-1037: until LIFE<6200 or TIME>=5400
    set_self_int(3, 1);
    spawn at_emitter(1);
    while $self_hp >= 43400 && $self_age < PHASE_TIMEOUT { wait(1); }
    clear_bullets_at($self_x, $self_y, 640fx, 0);
    if $self_age < PHASE_TIMEOUT { wait(60); }

    // 1044-1053: until LIFE<4400 or TIME>=5400
    set_self_int(3, 2);
    spawn at2_emitter(2);
    while $self_hp >= 30800 && $self_age < PHASE_TIMEOUT { wait(1); }
    clear_bullets_at($self_x, $self_y, 640fx, 0);
    if $self_age < PHASE_TIMEOUT { wait(60); }

    // 1061-1072: until LIFE<2600 or TIME>=5400, GI0++ per surviving frame
    var gi0: int = 0;
    set_self_int(3, 3);
    spawn at3_emitter(3);
    while $self_hp >= 18200 && $self_age < PHASE_TIMEOUT {
        gi0 = gi0 + 1;
        wait(1);
    }
    clear_bullets_at($self_x, $self_y, 640fx, 0);
    if $self_age < PHASE_TIMEOUT { wait(60); }

    // 1080-1091: until LIFE<800 or TIME>=5400, GI0 reset then ++ per surviving frame
    gi0 = 0;
    set_self_int(3, 4);
    spawn at4_emitter(4);
    while $self_hp >= 5600 && $self_age < PHASE_TIMEOUT {
        gi0 = gi0 + 1;
        wait(1);
    }
    set_self_int(3, 5);
    clear_bullets_at($self_x, $self_y, 640fx, 0);
    if $self_age < PHASE_TIMEOUT { wait(60); }

    // 1093-1101: beat3 whenever GI0%45==22; source stops emitting at the 7200 interrupt
    while $self_age < SPELL_TIME {
        if gi0 % 45 == 22 { beat3(); }
        gi0 = gi0 + 1;
        wait(1);
    }
    // source setInterrupt(0,0,7200,"BossDead"): attack ends here, no next attack.
    // Remaining card window is tail budget only.
    while $self_age < TIME_LIMIT { wait(1); }
}

// ---- boss shell ----

sub boss_card10() {
    // 1002 timerReset -> pattern birth is the native clock 0.
    // 1016–1017: HP 0 or 7200 frames ends the spell. The 800 marker only changes the pattern.
    spell_begin(0, SPELL_ID, card_pattern, SPELL_TIME, SPELL_BONUS, 0, 0);
}

async sub boss_main() {
    // Boss10 protects the 120-frame entry (Boss() 48/48 -> r=24).
    set_invuln(121); // Integration decrements before damage, so all 120 prep frames are protected.
    set_hitbox(24fx);
    set_hurtbox(24fx);
    // Idle moveRand state: no residual step until the first source moveRand.
    set_self_int(1, 60);
    set_self_fx(0, 1fx);
    set_self_fx(1, 0fx);
    set_self_int(0, 0);
    set_self_int(3, 0);

    // Boss10 141-171: entry transition, then the explicit 120-frame break.
    clear_bullets_at($self_x, $self_y, 640fx, 0);          // 153 etCancel(640) entry clear
    move_to(60, 0fx, 128fx, EASE_QUAD_OUT);                // 168 movePosTime(60,4,0,128)
    wait(120);                                             // 169-171 setInvuln(120)+wait(120)
    boss_card10();
    wait_spell();
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0fx, 128fx, BOSS_HP, 0, 0, 0, boss_main);
    loop { wait(600); }
}
