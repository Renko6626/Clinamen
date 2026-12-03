// TH18 v1.00a st04bs.ecl.txt:698-821 (BossCard2 / BossCard2_at), ranks 0-3.
// Source card "女王珠「虹の扉の向こうに」" (E/N "玉将「クイーンオブインヤンスフィア」"),
// spell id 36, setInterrupt(0,0,2700) + spell(36,2700).
// The real boss owns the spell, including the practice buffer.
// Source t0 = first attack frame of boss_pattern; TIME_LIMIT = 120 + 2700 + 2 = 2822.
const TIME_LIMIT: int = 2822;
const SOURCE_LIMIT: int = 2700;
const SPELL_ID: int = 36;

// TH18 bullet word table (godot/ecl/game/touhou-bullets.ecl).
const TH18_YIN_YANG_R: int = 1056;     // source etSprite type 44
const TH18_YIN_YANG_L: int = 1072;     // source etSprite type 45
const TH18_BIG_YIN_YANG_R: int = 1088; // source etSprite type 46
const HALF_FAN: int = 20480;           // 225deg fan / 2

// B:788-803 SHOOT_DATA cycles (45,2),(44,4),(45,6),(44,1) every 20 ticks.
// B:815-818 child EX from index15: ANIM(1), INVULN(120), WAIT(120), VELTIME(60,r=1).
// INVULN only writes the bomb-cancel counter (ex-effects.md); the EX cursor is not
// blocked by it, and training never bombs. Birth ANIM a=1 retreat is 4*0.1=0.4px.
xformdef CHILD_MOTION {
    @120 add_speed(0fx);       // explicit source WAIT(120)
    @60 set_accel(0.015fx);    // VELTIME (1.0-0.1)/60 per tick, heading kept
    set_accel(0fx);
}

// B:767-819. Every parent orb copies the whole 24-record EX program; slots 3/6/9/12
// are SHOOT, slots 4/7/10/13 the paired SHOOT_DATA, slot 14 GOTO back to slot 1.
// Slots 1-2 (INVULN one-shot, WAIT20) and the four WAIT20 between bursts make one
// continuous 20-tick cadence. sh_task starts one frame after birth, so wait(19)
// puts the first child burst on source t=20.
async sub big_orb_children() {
    var k: int = 0;
    wait(19);
    loop {
        var shape: int = TH18_YIN_YANG_L;
        var color: int = 2;
        if k == 1 { shape = TH18_YIN_YANG_R; color = 4; }
        if k == 2 { shape = TH18_YIN_YANG_L; color = 6; }
        if k == 3 { shape = TH18_YIN_YANG_R; color = 1; }
        // SHOOT a=1 fixed fan, c=2 ways, s=225deg, r=current parent angle.
        var aa: angle = $self_angle+(HALF_FAN as angle);
        var ab: angle = $self_angle-(HALF_FAN as angle);
        _ = fire(shape, color, $self_x-0.4fx*cos(aa), $self_y-0.4fx*sin(aa),
                 0.1fx, aa, CHILD_MOTION, none);
        _ = fire(shape, color, $self_x-0.4fx*cos(ab), $self_y-0.4fx*sin(ab),
                 0.1fx, ab, CHILD_MOTION, none);
        k = k+1;
        if k == 4 { k = 0; }
        wait(20);
    }
}

// B:767-819, called synchronously once per main-loop iteration; the source wait(180)
// is inside this helper. etNew(0) resets the whole emitter each call.
sub b4_at() {
    var rank: int = global(GVAR_RANK);
    var n: int = 6;
    if rank == 1 { n = 14; }
    if rank == 2 { n = 20; }
    if rank == 3 { n = 27; }

    // B:769-784: playSound dropped; etSprite type46 color0, mode3 fixed ring,
    // etAngle(%RANDRAD, pi/6) with M=1 -> base only, etSpeed(2.5,1.0) -> 2.5.
    var base: angle = (rand(65536)-32768) as angle;
    sh_reset(0);
    sh_sprite(0, TH18_BIG_YIN_YANG_R, 0);
    sh_aim(0, 0);
    sh_ring(0, 1);
    sh_count(0, n, 1);
    sh_angle(0, base, 0deg);
    sh_speed(0, 2.5fx, 0fx);
    sh_dist(0, -10fx); // ANIM a1 retreat 4*2.5
    sh_task(0, big_orb_children);
    sh_fire(0);

    wait(180); // B:815
}

// B:698-765. Source t90 starts the synchronous at() loop:
// at(180) + wait190/194 + moveRand(60) + wait60 = 430/434 frames per wave.
async sub boss_pattern() {
    wait(121); // Match the former delayed boss task start.
    set_enemy_flag(ENEMY_NO_BODY, 0);
    set_hitbox(24fx);
    set_hurtbox(20fx);
    var until: int = $frame+SOURCE_LIMIT;

    // B:734-735: 60-frame quad-out move to (0,128); independent entry is already
    // (0,128), so this is the source zero-displacement timing. B:739 +90 label.
    move_to(60, 0fx, 128fx, EASE_QUAD_OUT);
    wait(90);
    loop {
        if $frame >= until { break; }
        b4_at();
        if $frame >= until { break; }
        var iv: int = 190; // B:745-753
        if global(GVAR_RANK) == 3 { iv = 194; }
        wait(iv);
        if $frame >= until { break; }
        card_move_rand();      // B:755 moveRand(60,4,1.0)
        card_wait(60, until);  // B:756
    }
}

async sub b4_boss() {
    // The boss owns the phase during the shell buffer, with both judgments disabled.
    set_enemy_flag(ENEMY_NO_BODY, 1);
    set_hurtbox(0fx);
    set_invuln(122);
    spell_begin(0, SPELL_ID, boss_pattern, TIME_LIMIT, 0, 0, 0);
    wait_spell();
    die();
}

sub main() {
    _ = spawn_enemy(0fx, 128fx, 23800, 0, 0, 0, b4_boss);
    loop { wait(600); }
}
