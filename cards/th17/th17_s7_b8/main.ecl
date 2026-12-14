// TH17 v1.00b Extra 关底 · BossCard4 符卡「勁疾技「ビーストエピデミシティ」」
// source: st07bs.ecl.txt:1562-1613 (BossCard4), 1615-1641 (BossCard4_at);
//         entry state st07bs.ecl.txt:6-121 (Boss/Boss4 branch).
//
// Standalone spell segment: source lifeSet(3000) -> equivalent HP 3000*7 = 21000; the source
// setInterrupt(0, 0, 4800, "Boss5") becomes spell_begin(hp_threshold 0, timer 4800).  The
// 120-frame practice buffer is added once and is the only protection here: BossCard4 itself
// has no setInvuln, and bombShield(1, 0) only writes the bomb-shield flag (runtime-differences)
// so it grants no normal-shot invulnerability.
//
// Omitted per approved scope: BossItem / animal-spirit drops, stars, fog, anm/sound, timerReset,
// the previous segment's killAllAsync/enmKillAll/etCancel/etClear, spellEnd/funcSet/laserCancel,
// the $MISS/$BOMB/$CAPTURE resets and moveVel/moveVelTime resets, moveLimitReset +
// moveLimit(0,192,240,64) (inert: no later movement is scheduled), and the outer retry loop
// (BossCard4_at itself runs 1000 volleys = 150000 frames, far past the 4800 timer, so the
// outer wait($C) never becomes the group interval).
//
// BossCard4_at is called synchronously at script time 90 (the source nop carries the +90
// instruction time; the `goto @90` only sets the script clock and does not wait).  Each call
// fires a 16-way fixed ring immediately and repeats every 150 frames, base angle +10 deg.

const TIME_LIMIT: int = 4920;      // 120 practice buffer + 4800 card timer
const SPELL_TIME: int = 4800;
const SPELL_ID: int = 94;
const OPENING_BUFFER: int = 120;
const HOMING_TICKS: int = 120;     // etEx2 HOMING a = 120
const VOLLEY_GAP: int = 150;       // source wait(150) inside BossCard4_at
const FIRST_VOLLEY: int = 90;      // source +90 instruction time
const BULLET_SPEED: fx = 2.5fx;    // etSpeed(2.5, 1.0); M = 1 uses the first value
const ANIM_BACKOFF: fx = -10fx;    // ANIM a=1: position -= 4 * 2.5
const HOMING_MIX: fx = 0.02fx;     // etEx2 m: per-tick velocity vector mix
const BASE_TURN_NUM: int = 65536;  // 10 deg per volley in BAM numerator
const BASE_START_NUM: int = 589824; // 90 deg * 36, keeps base = (start + n*65536)/36

// Bullet EX chain (source order): ANIM(2, a=1, back-off folded into sh_dist), LAYER(4, visual,
// omitted), OFFSCREEN(256, 460), WAIT(60), SETSPRITE(512, type 28 / color 0), HOMING(120).
// The birth animation stage and its waits are omitted; the independent WAIT is kept, and the
// sprite changes at bullet age 60.
// WAIT and HOMING complete with same-tick EX reruns, consuming two OFFSCREEN ticks.
xformdef BEAST_BULLET(target: fx) {
    offscreen_keep(458);
    @60 add_speed(0fx);
    set_sprite_scaled(TH17_FIREBALL_YELLOW, 0);
homing:
    set_gravity(at_effect((target * cos(atan2($player_y - $self_y, $player_x - $self_x)) - $self_vx) * HOMING_MIX),
                at_effect((target * sin(atan2($player_y - $self_y, $player_x - $self_x)) - $self_vy) * HOMING_MIX));
    wait(1);
    loop(homing, HOMING_TICKS);
    set_gravity(0fx, 0fx);
}

// etNew / etAim(3) / etSprite(27, 6) / etCount(16, 1) / etSpeed(2.5, 1.0).
// The initial etAngle(0, 30 deg) is overwritten before the first etOn, so it is not kept.
sub setup_shooter(slot: int, target: fx) {
    sh_reset(slot);
    sh_sprite(slot, TH17_FIREBALL_BLUE, 6);
    sh_ring(slot, 1);
    sh_aim(slot, 0);
    sh_count(slot, 16, 1);
    sh_speed(slot, BULLET_SPEED, 0fx);
    sh_dist(slot, ANIM_BACKOFF);
    sh_xform(slot, BEAST_BULLET(target));
}

async sub card_pattern() {
    // movePosTime(60, mode 0, 0, 192) from the standalone start (0, 128); non-blocking.
    move_to(60, 0fx, 192fx, EASE_LINEAR);
    wait(FIRST_VOLLEY);

    // %RANDF2 is the signed float in [-1, 1), so r = 1.8 + %RANDF2 * 0.5 spans [1.3, 2.3).
    // Locked at configuration time; all bullets of all volleys share this value.
    var u: fx = (rand(65536) - 32768) as fx / 32768;
    setup_shooter(0, 1.8fx + u * 0.5fx);

    var n: int = 0;
    loop {
        // %A starts at 1.570796 rad and grows by 0.174533 rad per volley.  Accumulate the
        // numerator so the sequence stays within 1 BAM of the source instead of drifting.
        var base: int = (BASE_START_NUM + n * BASE_TURN_NUM) / 36;
        sh_angle(0, base as angle, 0deg);
        sh_fire(0);
        n = n + 1;
        wait(VOLLEY_GAP);
    }
}

async sub boss_main() {
    set_hurtbox(20fx);   // Boss entry setHurtbox(40, 40) -> half side, not revised by this card
    set_hitbox(24fx);    // Boss entry setHitbox(48, 48)  -> half side
    set_invuln(OPENING_BUFFER);
    wait(OPENING_BUFFER);
    spell_begin(0, SPELL_ID, card_pattern, SPELL_TIME, 0, 0, 0);
    wait_spell();
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0fx, 128fx, 21000, 0, 0, 0, boss_main);
    loop { wait(600); }
}
