// th17_s6_w04 · st06.ecl.txt MainSub03 (861-943), Phantom01 (965-986),
// Phantom01_at (988-1028), Phantom02 (1030-1049), Phantom02_at (1051-1073).
// Card frame = source frame + 120 (opening buffer added once). Source timeline:
// 20*30 + 3 fixed + 20*24 + 30*15 + 30*10 = 1830 frames, then wait(130);
// MainLatter's wait(400) closes the 2360-frame window.
// Animal spirits, item drops, ANM and sound are omitted per the approved TH17 scope.

const TIME_LIMIT: int = 2480;
const OPENING_BUFFER: int = 120;
const PHANTOM_HP: int = 100;
const TH17_BIG_BALL: int = 640;   // etSprite(0,18,6)
const JITTER_20DEG: int = 3641;   // %RANDF2 * 0.34906584 rad, in BAM

// Source etEx VELTIME(a=80, r=1.0, s=-999999): keep the cue angle and ramp the
// scalar speed from the emitted 0.2 to 1.0 over 80 frames (linear).
xformdef PHANTOM_SHOT {
    step_speed(1fx, 80);
}

sub phantom_gun() {
    sh_reset(0);
    sh_sprite(0, TH17_BIG_BALL, 6);   // etSprite(0,18,6)
    sh_aim(0, 1);                     // etAim(0,1)
    sh_ring(0, 0);
    sh_count(0, 1, 1);                // etCount(0,1,1)
    sh_speed(0, 0.2fx, 0fx);          // etSpeed(0,0.2,1.0): one speed layer -> first
    sh_dist(0, -0.8fx);               // ANIM a=1 reverse: 4 * 0.2
    sh_xform(0, PHANTOM_SHOT);
}

// Phantom01_at (988-1028), spawned by Phantom01 only for Hard/Lunatic (!HL).
async sub phantom01_at() {
    phantom_gun();
    var shots: int = 1;
    var delay: int = 0;
    if global(GVAR_RANK) == RANK_LUNATIC {
        delay = rand(600);            // !LO
        shots = 2;                    // diffI($A,1,1,1,2)
    } else {
        delay = rand(1200);           // !H
    }
    wait(delay);
    for i in 0..shots {
        sh_angle(0, 0deg, 90deg);     // etAngle(0,%ANGLE_PLAYER,1.5707964)
        sh_fire(0);
        wait(60 + rand(1200));
    }
}

// Phantom02_at (1051-1073): six aimed shots, first after $RAND % 600.
async sub phantom02_at() {
    phantom_gun();
    wait(rand(600));
    for i in 0..6 {
        sh_angle(0, 0deg, 90deg);
        sh_fire(0);
        wait(60 + rand(1200));
    }
}

// Phantom01 (965-986). moveVel(%F2,0.3) then moveSpeedTime(120,0,0.3+RANDF*0.6);
// at source t200 moveSpeedTime(60,0,2.3+RANDF*0.6); tail wait(1000) never deletes.
async sub phantom01(alpha: angle) {
    set_hurtbox(14fx);                // setHurtbox(28,28) square -> inscribed
    set_hitbox(8fx);                  // setHitbox(16,16)
    if global(GVAR_RANK) >= RANK_HARD { spawn phantom01_at(); }
    move_vel(0, alpha, 0.3fx, EASE_LINEAR);
    var u: fx = ((rand(65536) - 32768) as fx) / 32768;
    var rf: fx = (u + 1fx) * 0.5fx;                                // %RANDF in [0,1)
    move_speed(120, 0.3fx + rf * 0.6fx, EASE_LINEAR);
    wait(200);
    var u2: fx = ((rand(65536) - 32768) as fx) / 32768;
    var rf2: fx = (u2 + 1fx) * 0.5fx;
    move_speed(60, 2.3fx + rf2 * 0.6fx, EASE_LINEAR);
    loop { wait(1000); }
}

// Phantom02 (1030-1049): same body, always fires.
async sub phantom02(alpha: angle) {
    set_hurtbox(14fx);
    set_hitbox(8fx);
    spawn phantom02_at();
    move_vel(0, alpha, 0.3fx, EASE_LINEAR);
    var u: fx = ((rand(65536) - 32768) as fx) / 32768;
    var rf: fx = (u + 1fx) * 0.5fx;
    move_speed(120, 0.3fx + rf * 0.6fx, EASE_LINEAR);
    wait(200);
    var u2: fx = ((rand(65536) - 32768) as fx) / 32768;
    var rf2: fx = (u2 + 1fx) * 0.5fx;
    move_speed(60, 2.3fx + rf2 * 0.6fx, EASE_LINEAR);
    loop { wait(1000); }
}

// One MainSub03 round: x=+192, x=-192, then x=RANDF2*160 at y=0.
// Draw order per round: F2, y, F2, y, F2, x.
// late!=0 is the final 30-round group: N/H/L use Phantom02, Easy keeps Phantom01.
sub row(g1: int, g2: int, g3: int, late: int) {
    var rank: int = global(GVAR_RANK);
    var alpha: angle = 180deg + ((((rand(65536) - 32768) * JITTER_20DEG) / 32768) as angle);
    var ur: fx = ((rand(65536) - 32768) as fx) / 32768;
    var y: fx = 48fx + ((ur + 1fx) * 0.5fx) * 370fx;
    if late != 0 && rank != RANK_EASY {
        _ = spawn_enemy(192fx, y, PHANTOM_HP, 0, 1000, 0, phantom02(alpha));
    } else {
        _ = spawn_enemy(192fx, y, PHANTOM_HP, 0, 1000, 0, phantom01(alpha));
    }
    wait(g1);

    alpha = ((((rand(65536) - 32768) * JITTER_20DEG) / 32768) as angle);
    ur = ((rand(65536) - 32768) as fx) / 32768;
    y = 48fx + ((ur + 1fx) * 0.5fx) * 370fx;
    if late != 0 && rank != RANK_EASY {
        _ = spawn_enemy(-192fx, y, PHANTOM_HP, 0, 1000, 0, phantom02(alpha));
    } else {
        _ = spawn_enemy(-192fx, y, PHANTOM_HP, 0, 1000, 0, phantom01(alpha));
    }
    wait(g2);

    alpha = 90deg + ((((rand(65536) - 32768) * JITTER_20DEG) / 32768) as angle);
    var ux: fx = ((rand(65536) - 32768) as fx) / 32768;
    var x: fx = ux * 160fx;
    if late != 0 && rank != RANK_EASY {
        _ = spawn_enemy(x, 0fx, PHANTOM_HP, 0, 1000, 0, phantom02(alpha));
    } else {
        _ = spawn_enemy(x, 0fx, PHANTOM_HP, 0, 1000, 0, phantom01(alpha));
    }
    wait(g3);
}

// Source t600: three fixed-position Phantom01 created with no waits between.
sub fixed_trio() {
    var alpha: angle = ((((rand(65536) - 32768) * JITTER_20DEG) / 32768) as angle);
    _ = spawn_enemy(-192fx, 128fx, PHANTOM_HP, 0, 1000, 0, phantom01(alpha));
    alpha = 180deg + ((((rand(65536) - 32768) * JITTER_20DEG) / 32768) as angle);
    _ = spawn_enemy(192fx, 128fx, PHANTOM_HP, 0, 1000, 0, phantom01(alpha));
    alpha = 90deg + ((((rand(65536) - 32768) * JITTER_20DEG) / 32768) as angle);
    _ = spawn_enemy(0fx, 0fx, PHANTOM_HP, 0, 1000, 0, phantom01(alpha));
}

async sub pattern() {
    wait(OPENING_BUFFER);
    for r0 in 0..20 { row(10, 10, 10, 0); }   // $A = 20, 30 frames/round
    fixed_trio();
    for r1 in 0..20 { row(8, 8, 8, 0); }      // $B = 20, 24 frames/round
    for r2 in 0..30 { row(5, 5, 5, 0); }      // $C = 30, 15 frames/round
    for r3 in 0..30 { row(4, 3, 3, 1); }      // $D = 30, 10 frames/round
    wait(130);
}

async sub control() {
    set_invuln(65535);
    set_enemy_flag(ENEMY_NO_BODY, 1);
    phase_begin(0, pattern, TIME_LIMIT, 0);
    wait_spell();
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0fx, 0fx, 1000, 0, 0, 0, control);
    loop { wait(600); }
}
