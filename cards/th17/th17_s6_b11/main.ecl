// TH17 v1.00b Stage 6 final boss card (BossCard7 「イドラディアボルス」).
// Source: st06bs.ecl.txt:697-737 (Boss7), 2174-2273 (BossCard7),
// 2275-2332 (BossCard7_at). Boundary only: 2334-2360 (BossCard7_beast),
// 2362-2385 (BossDead); default.ecl.txt:2-14 (BossItem).
//
// Entry baseline (0,128). Body hurtbox 40x40 / body hitbox 48x48 -> half-side
// 20 / 24 (st06bs:29-30). Display life 10000 -> target body HP 70000 (no spell
// scaling in the target; the source 7x life is folded into the spawn HP).
// TIME_LIMIT 7500 = 120 practice buffer + 180 source prelude (Boss7 wait(180) with
// setInvuln(180)) + source 7200 spell window. The source spell clock ($TIME) starts
// at the BossCard7 declaration, i.e. after the 180 prelude; the local `t` below is
// that clock. Phase switch conditions use thresholds LIFE 7000/4500/2500 and TIME
// 1800/3600/5400 (strictly greater), so the raw HP lines are 49000/31500/17500.
//
// Omitted per approved policy: animal spirits (BossCard7_beast, enmCreate), spec1,
// every drop (BossItem, dropMain/dropItemsSp), dialog/anm/playSound/fog/lifeMarker/
// stars, timerReset/setInterrupt/funcSet/laserCancel/spellEnd boilerplate, and the
// BossDead / Ecl_EtBreak2 exit presentation. Bullet EX ANIM keeps only its 4-frame
// birth back-off (position -= 4 * initial velocity).

const TIME_LIMIT: int = 7500;
const SOURCE_TIME_LIMIT: int = 7200;
const OPENING_BUFFER: int = 120;
const SPELL_ID: int = 84;

// TH17 logical shape (transcribe/th17/touhou-bullets.ecl); source etSprite type 9.
const TH17_KUNAI: int = 496;

// Source %GF0 shared float slot; the old async emitters read the newest value.
const GF0: int = 0;

// Keep 10 fractional BAM bits across the long firing sequence, round only for use.
const TURN: int = 67108864;
const INITIAL_F: int = 11184811;   // 1.0471976 rad
const INITIAL_G: int = 16777217;   // 1.5707964 rad
const ONE_DEG: int = 186414;       // 0.017453292 rad
const SHOT_STEP: int = 41475558;   // 3.883222 rad

// source BossCard7_at(A, B, C, D, E): A = emitter slot / phase group 1..4,
// B = kunai color, C = 3.883222 rad bullet-angle step, D = -1deg offset-angle step,
// E = +1deg radial-phase step.
async sub burst_group(a: int, color: int) {
    var f: int = INITIAL_F * a;  // source %F = 60deg * A
    var g: int = INITIAL_G * a;  // source %G = 90deg * A
    var i: int = 0;           // source %I: radial sine phase
    var m: int = 0;           // source $M: shot index for the rank wait
    var n: int = 10000;       // source $N
    var rank: int = global(GVAR_RANK);
    var period: int = 5;      // source Hard: $L = M % 5
    if rank == RANK_LUNATIC { period = 4; } // source Lunatic: $L = M % 4
    while n > 0 {
        var spd: fx = self_fx(GF0);        // source etSpeed(A, %GF0, 0)
        var ia: int = (i + 512) / 1024;
        var off: fx = sin(ia as angle) * 128fx; // source %J = sin(I) * 128
        i = (i + ONE_DEG) % TURN;                     // source I += E
        var ga: int = (g + 512) / 1024;
        var ox: fx = $self_x + off * cos(ga as angle); // source etOffsetRad(G, J)
        var oy: fx = $self_y + off * sin(ga as angle);
        g = (g + TURN - ONE_DEG) % TURN;                     // source G += D
        var dir: int = (f + 512) / 1024;
        var ang: angle = dir as angle;     // source etAngle(A, F, 0)
        f = (f + SHOT_STEP) % TURN;                  // source F += C
        // Source etEx type 2 ANIM: keep only the 4-frame birth back-off.
        var back: fx = 4fx * spd;
        _ = fire(TH17_KUNAI, color,
                 ox - back * cos(ang), oy - back * sin(ang),
                 spd, ang, none, none);
        // source wait: Easy 3, Normal 1, Hard L=M%5, Lunatic L=M%4;
        // `unless (L != 0)` leaves L = 0 on the M%period == 0 shots.
        var w: int = 1;
        if rank == RANK_EASY {
            w = 3;
        } else if rank >= RANK_HARD {
            if m % period == 0 { w = 0; }
        }
        wait(w);
        m = m + 1;
        n = n - 1;
    }
}

async sub pattern() {
    var t: int = 0; // source $TIME, 0 at the BossCard7 declaration
    // Practice buffer: the pattern task starts one frame after spell_begin, so
    // 119 + that frame is the 120-frame buffer from the open (once only).
    wait(OPENING_BUFFER - 1);
    set_invuln(180); // source Boss7 setInvuln(180)
    wait(180);       // source Boss7 wait(180); declaration follows
    // BossCard7 body (st06bs:2208-2266).
    move_to(60, 0fx, 144fx, EASE_QUAD_OUT); // source movePosTime(60,4,0,144)
    wait(60); t = t + 60;                   // source +60 ANM intro
    wait(60); t = t + 60;                   // source +60 ANM intro
    // @ 120 resets the script clock at the jump target. Only wait(1) advances each test.
    if global(GVAR_RANK) >= RANK_HARD { set_self_fx(GF0, 1.1fx); }
    else { set_self_fx(GF0, 1.0fx); }
    spawn burst_group(1, 2);
    while ($self_hp > 49000 && t <= 1800) {
        wait(1); t = t + 1;
    }
    // source etCancel(640): phase-switch clear, drops omitted. Phase 2 (diffF 1.1/1.4/1.4/1.4).
    clear_bullets_at($self_x, $self_y, 640fx, 0);
    if global(GVAR_RANK) == RANK_EASY { set_self_fx(GF0, 1.1fx); }
    else { set_self_fx(GF0, 1.4fx); }
    spawn burst_group(2, 6);
    while ($self_hp > 31500 && t <= 3600) {
        wait(1); t = t + 1;
    }
    // Phase 3: diffF 1.2/1.6/1.6/1.6 then %GF0 = 1.6 unconditionally.
    clear_bullets_at($self_x, $self_y, 640fx, 0);
    set_self_fx(GF0, 1.6fx);
    spawn burst_group(3, 13);
    while ($self_hp > 17500 && t <= 5400) {
        wait(1); t = t + 1;
    }
    // Phase 4: diffF 1.3/1.8/1.8/1.8.
    clear_bullets_at($self_x, $self_y, 640fx, 0);
    if global(GVAR_RANK) == RANK_EASY { set_self_fx(GF0, 1.3fx); }
    else { set_self_fx(GF0, 1.8fx); }
    spawn burst_group(4, 4);
    loop { wait(1000); }
}

async sub boss_main() {
    set_hurtbox(20fx); // source setHurtbox(40,40) half-side
    set_hitbox(24fx);  // source setHitbox(48,48) half-side
    // Engine covers frames F..F+N-2; 120 immune frames for the practice buffer.
    set_invuln(OPENING_BUFFER + 1);
    spell_begin(0, SPELL_ID, pattern, TIME_LIMIT, 0, 0, 0);
    wait_spell();
    kill_all_enemies(KILL_SILENT);
    move_vel(0, 0deg, 0fx, EASE_LINEAR);
    loop { wait(1); }
}

sub main() {
    // Source BossDead's enmKillAll is a segment boundary, not an attack.
    var boss: int = spawn_enemy(0fx, 128fx, 70000, 0, 0, 0, boss_main);
    while enemy_alive(boss) == 1 { wait(1); }
    kill_all_enemies(KILL_SILENT);
    loop { wait(600); }
}
