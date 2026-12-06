// TH17 v1.00b st05bs::BossCard1 (Stage 5 boss first spell).
// Source: st05bs.ecl.txt:457-556 (BossCard1), 558-577 (AtEt), 579-616 (AtEt2),
//         618-648 (Dead), 650-695 (BossCard1_at), 697-728 (BossCard1_at2);
//         entry Boss() 8-60.
//
// Card frame 0 = spell_begin. 120-frame practice buffer, then the source card
// timeline: inner pair t90, outer pair t125/125/115/125, first inner shot t170,
// first outer shot t205/205/195/205, first respawn check t275/275/265/275,
// at2 first ring t590. Display HP 2500 x7 = 17500 (ordinary spell scale).
// The four familiars are ordinary enemies with real HP 3400; no damage is
// transferred to the boss and no 7x scale is applied to them.
//
// Omitted per approved policy: anm*/playSound/fog/dialog/chapter/flag/debug22,
// timerReset/setInterrupt/lifeMarker, BossItem drops and death-callback drops,
// entry etCancel/etClear/killAllAsync/enmKillAll (no previous segment residue),
// spellEnd/funcSet/laserCancel and the next attack (Boss2).

const TIME_LIMIT: int = 2820;
const OPENING_BUFFER: int = 120;
const SPELL_ID: int = 44;

// TH17 logical shape (transcribe/th17/bullet-types.md); source color raw.
const TH17_ARROW: int = 848;

// Source $GI0..$GI3 death flags, one per creation slot (I0 = 1/2/4/8).
const G_GI_BASE: int = 16;

// ------------------------------------------------------------ familiar volley
// Source BossCard1_at: etAim mode 1 fixed fan, etSprite(31, color), ways per
// rank 3/5/5/5, step 18/10/10/10 deg, speed 2/2.5/3.2/4. Emit point is 160px
// back along the aim angle (etOffsetRad -160); every bullet is pushed 160px
// along its own angle (etDist 160), and the ANIM birth back-off subtracts
// 4*speed. Ten volleys 3 frames apart; the WAIT 35 effect has no motion.
sub atet_volley(color: int, aim: angle) {
    var rank: int = global(GVAR_RANK);
    var ways: int = 5;
    var delta: int = 1820; // 10 deg
    var speed: fx = 2fx;
    if rank == RANK_EASY {
        ways = 3;
        delta = 3277;      // 18 deg
    } else if rank == RANK_NORMAL {
        speed = 2.5fx;
    } else if rank == RANK_HARD {
        speed = 3.2fx;
    } else {
        speed = 4fx;
    }
    sh_reset(0);
    sh_sprite(0, TH17_ARROW, color);
    sh_ring(0, 0); // fan
    sh_aim(0, 0);  // fixed direction
    sh_angle(0, aim, delta as angle);
    sh_count(0, ways, 1);
    sh_speed(0, speed, 0fx);
    sh_offset_rad(0, aim, -160fx);
    sh_dist(0, 160fx - 4fx * speed);
    for i in 0..10 {
        sh_fire(0);
        wait(3);
    }
}

// Source BossCard1_AtEt: red (3) fan aimed at the player sampled at each call,
// then blue (1) fan upward (pi/2). Each volley is 30 frames, then wait 50.
async sub atet_main() {
    set_hurtbox(24fx); // source setHurtbox(48,48) -> half-side
    set_hitbox(18fx);  // source setHitbox(36,36)  -> half-side
    wait(80);
    loop {
        atet_volley(3, aim_player());
        wait(50);
        atet_volley(1, 90deg);
        wait(50);
    }
}

// Source BossCard1_AtEt2 (initial outer pair only): blue upward first, then red
// aimed. Tail waits 50/50/20/10 for E/N/H/LO.
async sub atet2_main() {
    set_hurtbox(24fx);
    set_hitbox(18fx);
    wait(80);
    var rank: int = global(GVAR_RANK);
    var tail: int = 50;
    if rank == RANK_HARD { tail = 20; }
    else if rank == RANK_LUNATIC { tail = 10; }
    loop {
        atet_volley(1, 90deg);
        wait(tail);
        atet_volley(3, aim_player());
        wait(tail);
    }
}

// Source setDeath callback: I0 was copied into the child at creation, so a real
// death marks the matching GI slot. The familiars never move and never exit on
// their own, so alive -> 0 is a genuine kill (no offscreen reclamation).
async sub watch_atet(h: int, gi: int) {
    while enemy_alive(h) == 1 {
        wait(1);
    }
    set_global(G_GI_BASE + gi, 1);
}

// enmCreate is relative to the boss: inner pair (-+64,+16), outer (-+144,+48).
sub spawn_atet(dx: fx, dy: fx, gi: int) {
    var h: int = spawn_enemy($self_x + dx, $self_y + dy, 3400, 0, 10, 0, atet_main);
    spawn watch_atet(h, gi);
}

sub spawn_atet2(dx: fx, dy: fx, gi: int) {
    var h: int = spawn_enemy($self_x + dx, $self_y + dy, 3400, 0, 10, 0, atet2_main);
    spawn watch_atet(h, gi);
}

// -------------------------------------------------------------- boss-body ring
// Source BossCard1_at2: mode 3 fixed ring, type31/color2, 20/40/40/40 ways,
// initial speed 3. Per bullet: ANIM back-off 12px, then WAIT 20, then VELTIME
// 30 frames down to speed 1 (serial). Base angle re-rolled every volley.
xformdef RING_DECEL {
    wait(20);
    step_speed(1fx, 30 + 65536 * EASE_LINEAR);
}

async sub at2_ring() {
    var rank: int = global(GVAR_RANK);
    var ways: int = 40;
    if rank == RANK_EASY { ways = 20; }
    sh_reset(0);
    sh_sprite(0, TH17_ARROW, 2);
    sh_ring(0, 1);
    sh_aim(0, 0);
    sh_count(0, ways, 1);
    sh_speed(0, 3fx, 0fx);
    sh_dist(0, -12fx); // ANIM birth back-off: position -= 4*velocity
    sh_xform(0, RING_DECEL);
    wait(500);
    for i in 0..1000 {
        sh_angle(0, rand(65536) as angle, 0deg); // %RANDRAD base each volley
        sh_fire(0);
        wait(200);
    }
}

// -------------------------------------------------------------------- segment
async sub pattern() {
    wait(OPENING_BUFFER);
    move_to(60, 0fx, 128fx, EASE_QUAD_OUT); // source movePosTime(60,4,0,128)
    // source moveLimit(0,128,120,64) is inert: this card has no moveRand.
    wait(90);                               // source +90 label
    set_global(G_GI_BASE + 0, 0);
    set_global(G_GI_BASE + 1, 0);
    set_global(G_GI_BASE + 2, 0);
    set_global(G_GI_BASE + 3, 0);
    spawn at2_ring();                       // source t90 async
    spawn_atet(-64fx, 16fx, 0);             // inner pair at source t90
    spawn_atet(64fx, 16fx, 1);
    var rank: int = global(GVAR_RANK);
    if rank == RANK_HARD { wait(25); } else { wait(35); } // source t125 / t115
    spawn_atet2(-144fx, 48fx, 2);           // outer pair (AtEt2 initially)
    spawn_atet2(144fx, 48fx, 3);
    loop {
        wait(150);
        if global(G_GI_BASE + 0) != 0 {
            var o0: fx = ((rand(65536) - 32768) as fx) / 1024fx;
            spawn_atet(-64fx + o0, 16fx, 0);
            set_global(G_GI_BASE + 0, 0);
        }
        if global(G_GI_BASE + 1) != 0 {
            var o1: fx = ((rand(65536) - 32768) as fx) / 1024fx;
            spawn_atet(64fx + o1, 16fx, 1);
            set_global(G_GI_BASE + 1, 0);
        }
        wait(150);
        if global(G_GI_BASE + 2) != 0 {
            var o2: fx = ((rand(65536) - 32768) as fx) / 1024fx;
            spawn_atet(-144fx + o2, 48fx, 2); // revived outer uses AtEt
            set_global(G_GI_BASE + 2, 0);
        }
        if global(G_GI_BASE + 3) != 0 {
            var o3: fx = ((rand(65536) - 32768) as fx) / 1024fx;
            spawn_atet(144fx + o3, 48fx, 3);
            set_global(G_GI_BASE + 3, 0);
        }
    }
}

async sub boss_main() {
    set_invuln(OPENING_BUFFER); // one practice opening buffer only
    set_hurtbox(20fx);          // source setHurtbox(40,40) -> half-side
    set_hitbox(24fx);           // source setHitbox(48,48)  -> half-side
    spell_begin(0, SPELL_ID, pattern, TIME_LIMIT, 0, 0, 0);
    wait_spell();
    move_vel(0, 0deg, 0fx, EASE_LINEAR);
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0fx, 128fx, 17500, 0, 0, 0, boss_main);
    loop { wait(600); }
}
