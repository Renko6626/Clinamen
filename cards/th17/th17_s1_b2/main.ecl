// TH17 v1.00b st01bs::BossCard1 (石符), source st01bs.ecl.txt:292-435.
// Source display HP 2400 is spell-scaled x7 -> equivalent 16800; source window 1800 frames.
// Card frame 0 is spawn; the 120-frame practice buffer is inside TIME_LIMIT, the source
// attack (first fire at source t+90) runs after it.
const TIME_LIMIT: int = 1920;
const OPENING_BUFFER: int = 120;

// Mother parametrisation handoff: pattern writes these, then fires one mother; the bullet
// task first runs next frame and latches them. Emits are >=40 frames apart, so no overlap.
const G_MOTHER_N: int = 16;
const G_MOTHER_GAP: int = 17;
const G_MOTHER_COLOR: int = 18;

// Source DELETE (EX idx8) removes the mother after its SHOOT loop; already-fired children
// survive on their own. The source tick is fixed by spawn geometry + accel + wall hit +
// loop schedule, so the mother carries its own set_life at that delay.
xformdef MOTHER_LIFE(delay: int) {
    wait(delay);
    set_life(1);
}

// Child bullet EX records 10-13: WAIT 120, then fixed-vector ACCEL 0.02 along its
// spawn angle for 60 ticks (source etExSet 0,13,0,4,60,...; r=[-1.0] = 0.02 all ranks).
xformdef CHILD_ACCEL(gx: fx, gy: fx) {
    @120 add_speed(0fx);
    @60 set_gravity(gx, gy);
    set_gravity(0fx, 0fx);
}

// Mother (etSprite type18 = BIG_BALL). EX chain: ACCEL 0.05 along the aim line for 60
// ticks (idx1), one bottom-wall BOUNCE with post-bounce speed 4 (idx2), STEP a1 b1 c4
// (idx3) whose segment boundary fixes -pi/2 and speed 4, then the SHOOT loop (idx4/5)
// and DELETE (idx8).
async sub mother_body() {
    var n: int = global(G_MOTHER_N);
    var gap: int = global(G_MOTHER_GAP);
    var color: int = global(G_MOTHER_COLOR);
    var a: angle = $self_angle;
    var vx: fx = $self_speed * cos(a);
    var vy: fx = $self_speed * sin(a);
    var ax: fx = 0.05fx * cos(a);
    var ay: fx = 0.05fx * sin(a);
    for t in 0..60 {
        vx = vx + ax;
        vy = vy + ay;
        set_vel(0, vx, vy);
        wait(1);
    }
    // Sink to the bottom bounce rectangle (default 384x448) at speed 4.
    while $self_y + vy < 448fx {
        set_vel(0, vx, vy);
        wait(1);
    }
    // BOUNCE idx2: mirror y across the wall, then the speed is set to 4 (r=4.0).
    set_vel(0, vx, 2fx * (448fx - $self_y) - vy);
    wait(1);
    // STEP idx3 segment boundary: saved target angle -pi/2, target speed 4.
    vx = 0fx;
    vy = -4fx;
    set_vel(0, vx, vy);
    // SHOOT idx4/5: mode6 alpha=-pi delta=pi -> one uniform random full-turn direction;
    // single layer uses first speed 0.3. GOTO count b is entered after the first SHOOT,
    // so b+1 children are fired, each followed by the source WAIT (2 frames E/N, 1 H/L).
    for i in 0..(n + 1) {
        var ca: angle = (rand(65536)) as angle;
        var gx: fx = 0.02fx * cos(ca);
        var gy: fx = 0.02fx * sin(ca);
        // ANIM a1 retreats 4*0.3 = 1.2 px opposite the spawn direction.
        _ = fire(TH18_BALL2, color, $self_x - 1.2fx * cos(ca), $self_y - 1.2fx * sin(ca),
                 0.3fx, ca, CHILD_ACCEL(gx, gy), none);
        for k in 0..gap {
            wait(1);
        }
    }
    // MOTHER_LIFE deletes the mother at the source DELETE tick; children outlive it.
    loop { wait(1); }
}

// BossCard1_at(target x, repeat count): one mother plus its child spray.
sub emit(tx: fx, n: int) {
    var color: int = 1;   // source etSprite stack: !E/!N 1, !H/!LO 5
    var ccolor: int = 2;  // source SHOOT_DATA stack: !E/!N 2, !H/!LO 8
    var gap: int = 2;     // source WAIT: !E/!N 2, !H/!LO 1
    if global(GVAR_RANK) >= RANK_HARD { color = 5; ccolor = 8; gap = 1; }
    // getAngle(%C, FINAL_X, FINAL_Y, A, 448): aim from the pre-offset boss position.
    var a: angle = atan2(448fx - $self_y, tx - $self_x);
    // ANIM a2 birth retreat 4*initial speed = 4 px.
    var px: fx = $self_x - 4fx * cos(a);
    var py: fx = $self_y - 4fx * sin(a);
    // DELETE tick: along-path distance when the 60 accel ticks end is
    // -4 (retreat) +1 (spawn) + sum(1+0.05k, k=1..60) = 148.5; the rest runs at 4.
    // Then bounce + STEP boundary (2 ticks), b+1 SHOOTs with a trailing WAIT each.
    // The +1 frame is the phase margin between the bullet task and its xform clock.
    var len: fx = dist(tx - $self_x, 448fx - $self_y);
    var rem: fx = len - 148.5fx;
    var straight: int = 0;
    if rem > 0fx { straight = ((rem + 3.999fx) / 4fx) as int; }
    var delay: int = 60 + straight + 2 + (n + 1) * gap;
    set_global(G_MOTHER_N, n);
    set_global(G_MOTHER_GAP, gap);
    set_global(G_MOTHER_COLOR, ccolor);
    _ = fire(TH18_BIG_BALL, color, px, py, 1fx, a, MOTHER_LIFE(delay), mother_body);
}

async sub pattern() {
    wait(OPENING_BUFFER);
    var rank: int = global(GVAR_RANK);
    var A: int = 10;   // source diffI($A,10,10,50,50)
    var C: int = 60;   // source diffI($C,60,70,80,80)
    if rank == 1 { C = 70; }
    if rank >= 2 { A = 50; C = 80; }
    // Source entry: stop old motion, 60-frame QuadOut to (0,128); first fire at source +90.
    move_to(60, 0fx, 128fx, EASE_QUAD_OUT);
    wait(90);
    card_idle();
    loop {
        if rank >= 1 { emit(100fx, A); }      // source !NHL
        card_wait(40);
        emit(180fx, A);
        card_wait(50);
        if rank == 3 { emit(130fx, A / 2); }  // source !L
        card_wait(50);
        card_move_rand();
        card_wait(60);
        if rank >= 1 { emit(-100fx, A); }     // source !NHL
        card_wait(40);
        emit(-180fx, A);
        card_wait(40);
        if rank == 3 { emit(-130fx, A / 2); } // source !L
        card_move_rand();
        card_wait(60);
        // source: unless ($A <= $C) skip add; $B (step) is 10 on all ranks.
        if A <= C { A = A + 10; }
    }
}

async sub boss_main() {
    set_invuln(122);   // 120-frame practice buffer plus spawn offset
    set_hitbox(24fx);  // source setHitbox(48,48): ordinary circle uses width*0.5
    set_hurtbox(20fx); // source setHurtbox(40,40)
    spell_begin(0, 0, pattern, TIME_LIMIT, 0, 0, 0);
    wait_spell();
    move_vel(0, 0deg, 0fx, EASE_LINEAR);
    loop { wait(1); }
}
sub main() {
    _ = spawn_enemy(0fx, 128fx, 16800, 0, 0, 0, boss_main);
    loop { wait(600); }
}
