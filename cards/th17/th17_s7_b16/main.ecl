// TH17 v1.00b Extra BossCard8 (spellEx 98)
// Source: st07bs.ecl.txt:2132-2185 BossCard8, 2187-2238 BossCard8_at/BossCard8_at2.
// Independent single segment: 120-frame practice buffer inside the spell, then the
// source body (5940) on one real boss carrier.

const TIME_LIMIT: int = 6060;      // OPENING_BUFFER + source BossCard8 5940
const ORIGINAL_TIME_LIMIT: int = 5940;
const SPELL_ID: int = 98;
const OPENING_BUFFER: int = 120;
const BOSS_HP: int = 35000;        // source display life 5000, sevenfold

// TH17 logical rows, source colors (bullet-types.md).
const TH17_BALL2: int = 432;       // source type 5
const TH17_GLOW_BALL: int = 880;   // source type 33

const QUARTER_TURN: int = 16384;   // pi/2 in BAM
const FOUR_DEG: int = 728;         // 0.06981317 rad, source 4deg step

// ANIM type 2 (a=1) keeps only the birth reverse (4 x initial speed); the reverse is
// applied by sh_dist below. VELTIME 120 frames, target scalar speed 8 along current angle.
xformdef CARD8_BALL {
    step_speed(8fx, 120);
}

// SIZE a=1,b=0,r=s=4: scale 1 on the birth tick, 4 afterwards (base radius 12 -> 48).
// VELTIME 120 frames, target scalar speed 3 along the aimed angle.
xformdef CARD8_GLOW {
    size_over(1fx, 4fx, 1, EASE_LINEAR);
    step_speed(3fx, 120);
}

// BossCard8_at: every 4 frames one type 5 / color 6 bullet from y=-16, random x in
// [-224,224], direction pi/2 +-4deg (GF0) +-4deg (random).
async sub card8_at() {
    sh_reset(0);
    sh_sprite(0, TH17_BALL2, 6);
    sh_aim(0, 0);
    sh_count(0, 1, 1);
    sh_speed(0, 2fx, 0fx);
    sh_dist(0, -8fx);
    sh_xform(0, CARD8_BALL);
    loop {
        var rx: int = rand(65536);
        var ux: fx = (rx - 32768) as fx / 32768;
        var ra: int = rand(65536);
        var ua: fx = (ra - 32768) as fx / 32768;
        var g: int = self_int(0);
        sh_offset_abs(0, ux * 224fx, -16fx);
        sh_angle(0, ((QUARTER_TURN + g * FOUR_DEG + (ua * 728fx) as int) as angle), 0deg);
        sh_fire(0);
        wait(4);
    }
}

// BossCard8_at2: after 100 frames, one type 33 / color 1 aimed bullet; interval starts
// at 200 frames and drops by 10 per shot until 60.
async sub card8_at2() {
    sh_reset(1);
    sh_sprite(1, TH17_GLOW_BALL, 1);
    sh_aim(1, 1);
    sh_count(1, 1, 1);
    sh_speed(1, 1fx, 0fx);
    sh_dist(1, -4fx);
    sh_xform(1, CARD8_GLOW);
    wait(100);
    var b: int = 200;
    loop {
        sh_fire(1);
        wait(b);
        if (b > 60) {
            b = b - 10;
        }
    }
}

// BossCard8 body: entry teleport to (0,0), 120-frame descent to (0,128), then the two
// concurrent emitters and the alternating movers (move 400 / wait 430).
async sub card8_body() {
    wait(OPENING_BUFFER);
    move_to(0, 0fx, 0fx, EASE_LINEAR);
    move_to(120, 0fx, 128fx, EASE_QUAD_OUT);
    set_self_int(0, 1);
    wait(120);
    spawn card8_at();
    spawn card8_at2();
    // Source loop is entered immediately at t=120 and flips GF0 before the first shot.
    set_self_int(0, -1);
    move_to(400, -128fx, 128fx, EASE_LINEAR);
    wait(430);
    loop {
        var g: int = -self_int(0);
        set_self_int(0, g);
        move_to(400, (g * 128) as fx, 128fx, EASE_LINEAR);
        wait(430);
    }
}

async sub boss_main() {
    set_hitbox(24fx);
    set_hurtbox(30fx);
    set_invuln(OPENING_BUFFER);
    spell_begin(0, SPELL_ID, card8_body, TIME_LIMIT, 5000, 0, 0);
    wait_spell();
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0fx, 128fx, BOSS_HP, 0, 0, 1, boss_main);
    loop { wait(600); }
}
