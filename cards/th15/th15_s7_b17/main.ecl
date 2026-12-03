// TH15 v1.00b Extra (stage 7) Boss9 -> BossCard9
// 「トリニタリアンラプソディ」 / spell id 117
// source: st07bs.ecl.txt:1271-1321 (Boss9 entry), 2508-2615 (BossCard9),
//         2657-2689 (tri1), 2691-2723 (tri2), 2725-2757 (tri3)
//
// Card frame 0 starts the phase timer.  The pattern task first runs one frame
// later, so its OPENING_BUFFER ends at card frame ~124 = source frame 0
// (Boss9 entry).  BossCard9's own timerReset is 160 frames later at ~284.
// TIME_LIMIT = 120 buffer + 160 wrapper wait + 5400 spell + 4 slack.

const TIME_LIMIT: int = 5684;
const OPENING_BUFFER: int = 120;

// TH15 type -> synthetic modern slot (type*16 + 352), see
// transcribe/th15/bullet-types.md.
const TH15_BALL2: int = 432;   // source type 5,  tri3 wave 1
const TH15_STAR_R: int = 608;  // source type 16, tri1/tri2 wave 1
const TH15_HEART: int = 816;   // source type 29, wave 2 (radius 10, color 0-7)

const SPELL_ID: int = 117;
const BOSS_HP: int = 3000;

// EX 0x2 ANIM a=1 keeps its birth retreat `position -= 4*velocity`:
// 4*2.5 = 10px for tri1/tri2, 4*1.5 = 6px for tri3.  Applied at fire().
//
// EX 0x80000000 WAIT n, then 0x200000 VELTIME a=40 target scalar speed.
// VELTIME ramps the scalar speed by a fixed per-frame delta and keeps the
// angle (r/s sentinel -999999); step_speed is the same linear scalar ramp.
xformdef RAMP40_TO_15 { wait(40); step_speed(1.5fx, 40 + 65536 * EASE_LINEAR); }
xformdef RAMP20_TO_15 { wait(20); step_speed(1.5fx, 40 + 65536 * EASE_LINEAR); }
xformdef RAMP20_TO_10 { wait(20); step_speed(1.0fx, 40 + 65536 * EASE_LINEAR); }
// EX WAIT n then 0x400 DELETE (a=0).  Target recycles at set_life(1).
xformdef ERASE_AFTER40 { wait(40); set_life(1); }
xformdef ERASE_AFTER20 { wait(20); set_life(1); }

// Each triangle receives protection on its first task frame, then moves
// from an off-field staging point to the original source position.

// tri1: 32x star (aimed ring, random base) then 64x heart, both 2.5,
// star decelerates to 1.5 after 40 frames, heart disappears after 40.
async sub tri1(tx: fx, ty: fx) {
    set_invuln(65535);
    set_enemy_flag(ENEMY_NO_BODY, 1);
    move_to(0, tx, ty, EASE_LINEAR);
    wait(109);                         // source wait(110) from the birth frame
    var base: angle = (rand(65536) - 32768) as angle;  // %RANDRAD, shared by both waves
    // etSprite(1,16,6), etAim(1,2), etCount(32,1), etAngle(%A,0), etSpeed(2.5),
    // ANIM(1), WAIT(40), VELTIME(40, r=1.5, s=-999999), etOn(1)
    sh_reset(0);
    sh_sprite(0, TH15_STAR_R, 6);
    sh_ring(0, 1);
    sh_aim(0, 1);
    sh_count(0, 32, 1);
    sh_speed(0, 2.5fx, 0fx);
    sh_angle(0, base, 0deg);
    sh_dist(0, -10fx);                 // ANIM a=1: 4*2.5 backward along each angle
    sh_xform(0, RAMP40_TO_15);
    sh_fire(0);
    // etNew(1), etSprite(1,29,3), etAim(1,2), etCount(64,1), etSpeed(2.5),
    // ANIM(1), BRIGHT(1), WAIT(40), DELETE(0), etOn(1)
    sh_reset(1);
    sh_sprite(1, TH15_HEART, 3);
    sh_ring(1, 1);
    sh_aim(1, 1);
    sh_count(1, 64, 1);
    sh_speed(1, 2.5fx, 0fx);
    sh_angle(1, base, 0deg);
    sh_dist(1, -10fx);
    sh_xform(1, ERASE_AFTER40);
    sh_fire(1);
}

// tri2: spawned at the player's position, 48x star + 64x heart at 2.5.
async sub tri2(tx: fx, ty: fx) {
    set_invuln(65535);
    set_enemy_flag(ENEMY_NO_BODY, 1);
    move_to(0, tx, ty, EASE_LINEAR);
    wait(109);
    var base: angle = (rand(65536) - 32768) as angle;
    // etSprite(1,16,10), etCount(48,1), etSpeed(2.5), ANIM(1), WAIT(20),
    // VELTIME(40, r=1.5), etOn(1)
    sh_reset(0);
    sh_sprite(0, TH15_STAR_R, 10);
    sh_ring(0, 1);
    sh_aim(0, 1);
    sh_count(0, 48, 1);
    sh_speed(0, 2.5fx, 0fx);
    sh_angle(0, base, 0deg);
    sh_dist(0, -10fx);
    sh_xform(0, RAMP20_TO_15);
    sh_fire(0);
    // etSprite(1,29,5), etCount(64,1), etSpeed(2.5), ANIM(1), BRIGHT(1),
    // WAIT(20), DELETE(0), etOn(1)
    sh_reset(1);
    sh_sprite(1, TH15_HEART, 5);
    sh_ring(1, 1);
    sh_aim(1, 1);
    sh_count(1, 64, 1);
    sh_speed(1, 2.5fx, 0fx);
    sh_angle(1, base, 0deg);
    sh_dist(1, -10fx);
    sh_xform(1, ERASE_AFTER20);
    sh_fire(1);
}

// tri3: 15x ball + 64x heart at 1.5.
async sub tri3(tx: fx, ty: fx) {
    set_invuln(65535);
    set_enemy_flag(ENEMY_NO_BODY, 1);
    move_to(0, tx, ty, EASE_LINEAR);
    wait(109);
    var base: angle = (rand(65536) - 32768) as angle;
    // etSprite(1,5,2), etCount(15,1), etSpeed(1.5), ANIM(1), WAIT(20),
    // VELTIME(40, r=1.0), etOn(1)
    sh_reset(0);
    sh_sprite(0, TH15_BALL2, 2);
    sh_ring(0, 1);
    sh_aim(0, 1);
    sh_count(0, 15, 1);
    sh_speed(0, 1.5fx, 0fx);
    sh_angle(0, base, 0deg);
    sh_dist(0, -6fx);                  // ANIM a=1: 4*1.5 backward along each angle
    sh_xform(0, RAMP20_TO_10);
    sh_fire(0);
    // etSprite(1,29,1), etCount(64,1), etSpeed(1.5), ANIM(1), BRIGHT(1),
    // WAIT(20), DELETE(0), etOn(1)
    sh_reset(1);
    sh_sprite(1, TH15_HEART, 1);
    sh_ring(1, 1);
    sh_aim(1, 1);
    sh_count(1, 64, 1);
    sh_speed(1, 1.5fx, 0fx);
    sh_angle(1, base, 0deg);
    sh_dist(1, -6fx);
    sh_xform(1, ERASE_AFTER20);
    sh_fire(1);
}

sub launch_tri1(tx: fx, ty: fx) {
    _ = spawn_enemy(0fx, -128fx, 10, 0, 1000, 0, tri1(tx, ty));
}

sub launch_tri2(tx: fx, ty: fx) {
    _ = spawn_enemy(0fx, -128fx, 10, 0, 1000, 0, tri2(tx, ty));
}

sub launch_tri3(tx: fx, ty: fx) {
    _ = spawn_enemy(0fx, -128fx, 10, 0, 1000, 0, tri3(tx, ty));
}

// BossCard9 body.  Boss9's 160-frame hide/reposition is kept as the wrapper
// wait before this sub's own timer origin.
async sub card9() {
    wait(OPENING_BUFFER);              // source frame 0 = Boss9 entry
    // Boss9 1273-1302 boundary/no-op sequence: setInvuln(180) is covered by
    // the 65535 shell invuln; etCancel/etClear, killAllAsync, enmKillAll,
    // spellEnd, funcSet(0), laserCancel, bombShield, fog, setChapter,
    // unknown569, stars and the BossItemPhase3 drops have no standalone
    // effect here.  moveLimit(0,128,280,96) is reset before the only move
    // and the boss is stationary while it is active, so it cannot clip.
    // Boss9 1303-1316: stop motion, hide above the field, wait 160.
    // movePosTime(130, mode 1, 0, -64): mode 1 = EASE_QUAD_IN.
    move_to(130, $self_x, -64fx, EASE_QUAD_IN);
    wait(160);
    // flagSet(32) clears body/hit gates; anm sprites -1; movePos(0,224).
    set_enemy_flag(ENEMY_NO_BODY, 1);
    move_to(0, 0fx, 224fx, EASE_LINEAR);
    var t0: int = spell_timer();       // timerReset origin, in phase frames

    // ---- BossCard9 (timerReset is this instant) ----
    // First tri1 group at source label +90 (script time 94, i.e. 90 frames
    // after BossCard9's timerReset at nominal script time 4).
    wait(90);
    launch_tri1($self_x, $self_y);
    wait(120);
    launch_tri1($self_x + 128fx, $self_y - 128fx);
    launch_tri1($self_x - 128fx, $self_y - 128fx);
    wait(120);
    launch_tri1($self_x + 128fx, $self_y + 128fx);
    launch_tri1($self_x - 128fx, $self_y + 128fx);
    wait(120);
    launch_tri1($self_x, $self_y);
    wait(180);
    launch_tri1($self_x, $self_y - 160fx);
    launch_tri1($self_x + 160fx, $self_y + 144fx);
    launch_tri1($self_x - 160fx, $self_y + 144fx);
    wait(180);
    launch_tri1($self_x, $self_y + 160fx);
    launch_tri1($self_x + 160fx, $self_y - 144fx);
    launch_tri1($self_x - 160fx, $self_y - 144fx);
    wait(180);
    launch_tri1($self_x - 144fx, $self_y);
    launch_tri1($self_x + 144fx, $self_y + 180fx);
    launch_tri1($self_x + 144fx, $self_y - 180fx);
    wait(180);
    launch_tri1($self_x + 144fx, $self_y);
    launch_tri1($self_x - 144fx, $self_y + 180fx);
    launch_tri1($self_x - 144fx, $self_y - 180fx);
    wait(180);
    launch_tri1($self_x + 144fx, $self_y - 180fx);
    launch_tri1($self_x + 144fx, $self_y + 180fx);
    launch_tri1($self_x - 144fx, $self_y - 180fx);
    launch_tri1($self_x - 144fx, $self_y + 180fx);
    wait(280);

    // floatTime(0, %A, 1500, 0, 90, 20): interval A = 90 -> 20 over 1500f.
    // tri2 group spawns at the player position until $TIME >= 3300.
    // Read the phase timer instead of trusting the local sum: the pattern task
    // starts one frame after spell_begin, so this keeps the $TIME anchor exact.
    var a: fx = 90fx;
    var t: int = t0 - spell_timer();   // spell-relative frame at this point
    while t < 3300 {
        launch_tri2($player_x, $player_y);
        var b: int = a as int;         // _S(%A): float -> int
        wait(b);
        t = t0 - spell_timer();
        if t >= 2950 {
            a = 20fx;
        } else {
            a = 90fx - ((t - 1450) as fx * (70fx / 1500fx));
        }
    }
    // exit branch waits 280, then etClear and tri3 interval 120 -> 20 / 1620f.
    wait(280);
    t = t0 - spell_timer();
    var t3: int = t;
    var c: fx = 120fx;
    var d: angle = -90deg;             // %D = -1.570796f
    var g: int = 1000;
    // Stop spawning far enough before the 5400 timeout that every tri3 still
    // fires before the source attack is cleared (110-frame spawn delay).
    while g > 0 && t <= 5290 {
        launch_tri3($self_x + 192fx * cos(d),
                    $self_y + 192fx * sin(d));
        launch_tri3($self_x + 192fx * cos(d - 120deg),
                    $self_y + 192fx * sin(d - 120deg));
        launch_tri3($self_x + 192fx * cos(d + 120deg),
                    $self_y + 192fx * sin(d + 120deg));
        d = d + 15deg;                 // %D += 0.261799f
        var b2: int = c as int;
        wait(b2);
        t = t0 - spell_timer();
        g = g - 1;
        if t >= t3 + 1620 {
            c = 20fx;
        } else {
            c = 120fx - ((t - t3) as fx * (100fx / 1620fx));
        }
    }
    loop { wait(1); }
}

// Shell: the real boss carries the phase/spell.  The boss is invulnerable and
// has no body collision (source flagSet(32) before entering BossCard9).
async sub boss_main() {
    set_invuln(65535);
    set_enemy_flag(ENEMY_NO_BODY, 1);
    set_hurtbox(20fx);                 // st07bs 8-39: setHurtbox(40,40)
    set_hitbox(24fx);                  // st07bs 8-39: setHitbox(48,48)
    spell_begin(0, SPELL_ID, card9, TIME_LIMIT, 500000, SPELL_SURVIVAL, 0);
    wait_spell();
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0fx, 128fx, BOSS_HP, 0, 0, 0, boss_main);
    loop { wait(1); }
}
