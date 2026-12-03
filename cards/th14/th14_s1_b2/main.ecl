// TH14 v1.00b st01bs::BossCard1, source lines 282-344; helpers BossCard1_at/at2 346-420.
// Source segment timer 0/2400 -> Boss2 is exit context only; this card runs an independent
// practice segment: 120-frame opening buffer, 2400 source frames, then tail margin.
// Source t0 = pattern start; first shot at source t90 (card frame ~212).
const TIME_LIMIT: int = 2884;
const SOURCE_LIMIT: int = 2400;
const OPENING_BUFFER: int = 120;

xformdef CARD_ANGLE_ACCEL(r: fx, w: angle) {
    // Source per-bullet EX: ANIM(a=1), WAIT 60, ANGLE_ACCEL(a=60, r=F/60, s=RANDRAD/600).
    // Birth stage plus its animation wait omitted by user policy; accel starts at first
    // target effect update. stop_fx clears both POLAR_FX terms after the 60 updates.
    set_ang_vel(w);
    set_accel(r);
    wait(60);
    stop_fx();
}

sub card_at(a_count: int, g: fx, until: int) {
    // Source BossCard1_at: C = ANGLE_PLAYER - B*20 (B=0.17453292 rad = 10deg);
    // D starts at C + E*A, decreases by E; C increases by B each of 60 rounds.
    var e: angle = 1013bam; // source E = 0.097081 rad
    var ea: angle = 0bam;
    for i in 0..a_count { ea = ea + e; }
    var aim: angle = aim_player(); // source ANGLE_PLAYER snapshot at helper entry
    var c: angle = aim - 200deg;
    for round in 0..60 {
        var d: angle = c + ea;
        var f: fx = 0.8fx;
        for j in 0..a_count {
            if $frame >= until { return; }
            // Source samples RANDRAD once per bullet inside etExSet; -pi..pi scaled by 1/600.
            var w: angle = ((rand(65536)-32768)/600) as angle;
            var r: fx = f / 60fx;
            // etDist(20) along the bullet angle minus ANIM's 4*initial-speed retreat (4*0.4).
            var x: fx = $self_x + 18.4fx*cos(d);
            var y: fx = $self_y + 18.4fx*sin(d);
            _ = fire(TH14_ARROWHEAD, 6, x, y, 0.4fx, d, CARD_ANGLE_ACCEL(r, w), none);
            d = d - e;
            f = f + g;
        }
        c = c + 10deg;
        wait(2);
    }
}

sub card_at2(a_count: int, g: fx, until: int) {
    // Source BossCard1_at2: C = ANGLE_PLAYER + B*20; D starts at C - E*A, increases by E;
    // C decreases by B each round. Source E here is 0.388322 rad.
    var e: angle = 4050bam;
    var ea: angle = 0bam;
    for i in 0..a_count { ea = ea + e; }
    var aim: angle = aim_player();
    var c: angle = aim + 200deg;
    for round in 0..60 {
        var d: angle = c - ea;
        var f: fx = 0.8fx;
        for j in 0..a_count {
            if $frame >= until { return; }
            var w: angle = ((rand(65536)-32768)/600) as angle;
            var r: fx = f / 60fx;
            var x: fx = $self_x + 18.4fx*cos(d);
            var y: fx = $self_y + 18.4fx*sin(d);
            _ = fire(TH14_ARROWHEAD, 6, x, y, 0.4fx, d, CARD_ANGLE_ACCEL(r, w), none);
            d = d + e;
            f = f + g;
        }
        c = c - 10deg;
        wait(2);
    }
}

async sub protect_tail() {
    wait(OPENING_BUFFER + SOURCE_LIMIT - 1);
    set_invuln(65535);
}

async sub pattern() {
    spawn protect_tail();
    wait(OPENING_BUFFER);
    var until: int = $frame + SOURCE_LIMIT;
    // Source diffI(A,1,2,6,10), diffI(C,3,6,12,14), diffF(G,0.4,0.4,0.33,0.23).
    var rank: int = global(GVAR_RANK);
    var a_count: int = 1;
    var c_limit: int = 3;
    var g: fx = 0.4fx;
    if rank == 1 { a_count = 2; c_limit = 6; }
    if rank == 2 { a_count = 6; c_limit = 12; g = 0.33fx; }
    if rank == 3 { a_count = 10; c_limit = 14; g = 0.23fx; }
    // Source 294-296: clear old velocity, settle from the reachable (0,128) entry over 60 frames.
    move_vel(0, 0deg, 0fx, EASE_LINEAR);
    move_to(60, 0fx, 128fx, EASE_QUAD_OUT);
    wait(60); // source +60 time label
    loop {
        if $frame >= until { break; }
        wait(30); // 812
        card_at(a_count, g, until);
        if $frame >= until { break; }
        wait(120); // movePosTime has no wait; the next moveRand starts after this source wait
        card_move_rand();
        card_wait(60);
        if a_count < c_limit { a_count = a_count + 1; }
        if $frame >= until { break; }
        card_at2(a_count, g, until); // 1248
        if $frame >= until { break; }
        wait(120);
        card_move_rand();
        card_wait(60);
        if a_count < c_limit { a_count = a_count + 1; }
    }
    move_vel(0, 0deg, 0fx, EASE_LINEAR);
}

async sub boss_main() {
    set_invuln(OPENING_BUFFER + 1);
    set_hitbox(24fx); // Source setHitbox(48,48): native ordinary circle uses width*0.5.
    set_hurtbox(20fx); // Source setHurtbox(40,40).
    spell_begin(0, 2, pattern, TIME_LIMIT, 500000, 0, 0);
    wait_spell();
    move_vel(0, 0deg, 0fx, EASE_LINEAR);
    loop { wait(1); }
}

sub main() {
    // Ordinary predecessor clamps to 1500. Spell HP is 1500 * 7.
    _ = spawn_enemy(0fx, 128fx, 10500, 0, 0, 0, boss_main);
    loop { wait(600); }
}
