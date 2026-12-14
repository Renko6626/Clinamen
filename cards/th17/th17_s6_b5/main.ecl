// TH17 v1.00b Stage 6 boss non-spell 3, st06bs.ecl.txt:354-486 (Boss3 / Boss3_at).
// Independent single segment. The real boss carries the phase; the 120-frame practice
// buffer is inside the segment, then the source's own invuln, waits and attack follow.

const TIME_LIMIT: int = 3120;      // 120 buffer + 3000 source timer
const OPENING_BUFFER: int = 120;
const SOURCE_INVULN: int = 120;    // source setInvuln(120)
const BOSS_HP: int = 16000;        // lifeSet(19000) - next interrupt threshold 3000

// Birth ANIM (etEx type 2, a=1) only keeps position -= 4*velocity; speed is 0.1 px/frame.
const ANIM_BACKOFF: fx = -0.4fx;

// etExSet index 1: VELTIME (type 2097152), a=90, direction = current angle, target scalar k.
xformdef BOSS3_ACCEL(k: fx) {
    step_speed(k, 90);
}

async sub boss3_pattern() {
    var rank: int = global(GVAR_RANK);
    var gap: int = 20;             // !E 20; !N 10; !H 9; !LO 7
    if rank == 1 { gap = 10; }
    if rank == 2 { gap = 9; }
    if rank == 3 { gap = 7; }

    wait(OPENING_BUFFER);
    set_invuln(SOURCE_INVULN);
    wait(90);                      // source intro: playSound(75)
    wait(150);                     // source intro: playSound(77)
    wait(80);                      // source intro: EffChargePoint3 (visual, omitted)

    // etNew + etCopy give all three slots the same base: mode 1 fan, 1x1, speed 0.1.
    sh_ring(0, 0);
    sh_ring(1, 0);
    sh_ring(2, 0);
    sh_aim(0, 0);
    sh_aim(1, 0);
    sh_aim(2, 0);
    sh_count(0, 1, 1);
    sh_count(1, 1, 1);
    sh_count(2, 1, 1);
    sh_speed(0, 0.1fx, 0fx);
    sh_speed(1, 0.1fx, 0fx);
    sh_speed(2, 0.1fx, 0fx);
    sh_sprite(0, TH17_STAR_L, 13);   // etSprite(A, 37, 13)
    sh_sprite(1, TH17_STAR_R, 2);    // etSprite(A+1, 16, 2)
    sh_dist(0, ANIM_BACKOFF);
    sh_dist(1, ANIM_BACKOFF);

    // %I = RANDRAD; %G = %I * 192/pi, advanced by 3.883222 rad per round.
    var gx: fx = (((rand(65536) - 32768) as fx) / 32768) * 192fx;

    loop {
        // validRad(%I) into [-pi, pi) == gx into [-192, 192)
        while gx >= 192fx { gx = gx - 384fx; }
        while gx < -192fx { gx = gx + 384fx; }

        // diffF(%K, 4+r, 4+r, 4.5+r, 5+r): four draws, one shared K per round.
        var a0: fx = ((rand(65536) - 32768) as fx) / 32768;
        var a1: fx = ((rand(65536) - 32768) as fx) / 32768;
        var a2: fx = ((rand(65536) - 32768) as fx) / 32768;
        var a3: fx = ((rand(65536) - 32768) as fx) / 32768;
        var k: fx = 4fx + a0;
        if rank == 1 { k = 4fx + a1; }
        if rank == 2 { k = 4.5fx + a2; }
        if rank == 3 { k = 5fx + a3; }

        // %E = pi/2 + RANDF2 * 10deg
        var e2: fx = ((rand(65536) - 32768) as fx) / 32768;
        var e: angle = 90deg + (((e2 * 1820.4444fx) as int) as angle);
        // %H = RANDF * 128
        var u: fx = ((rand(65536) - 32768) as fx) / 65536 + 0.5fx;
        var hy: fx = u * 128fx;

        sh_offset_abs(0, gx, hy);
        sh_offset_abs(1, gx, hy);
        sh_offset_abs(2, gx, hy);
        gx = gx + 237.325fx;

        sh_xform(0, BOSS3_ACCEL(k));
        sh_xform(1, BOSS3_ACCEL(k));
        sh_xform(2, BOSS3_ACCEL(k));

        // etSprite(A+2, 18, 1); etDist 0; etOn(A+2)
        sh_angle(2, e, 0deg);
        sh_sprite(2, TH17_BIG_BALL, 1);
        sh_dist(2, ANIM_BACKOFF);
        sh_fire(2);

        // Boss3_at_2304: two bulbs per pass, radial offset grows by 36deg each shot.
        var f: angle = e;
        for j in 0..5 {
            sh_offset_rad(0, f, 20fx);
            sh_angle(0, e, 0deg);
            sh_fire(0);
            f = f + 36deg;
            sh_offset_rad(1, f, 20fx);
            sh_angle(1, e, 0deg);
            sh_fire(1);
            f = f + 36deg;
        }

        // etSprite(A+2, 23, 1) with dist -32, then -52 / -72 behind it on higher ranks.
        sh_sprite(2, TH17_BIG_STAR_R, 1);
        sh_dist(2, -32fx + ANIM_BACKOFF);
        sh_angle(2, e, 0deg);
        sh_fire(2);
        if rank >= 2 {
            sh_dist(2, -52fx + ANIM_BACKOFF);
            sh_fire(2);
        }
        if rank >= 3 {
            sh_dist(2, -72fx + ANIM_BACKOFF);
            sh_fire(2);
        }

        wait(gap);
    }
}

async sub boss3_main() {
    set_hurtbox(20fx);             // setHurtbox 40x40 -> half side
    set_hitbox(24fx);              // setHitbox 48x48 -> half side
    set_invuln(OPENING_BUFFER + SOURCE_INVULN);
    phase_begin(0, boss3_pattern, TIME_LIMIT, 0);
    wait_spell();
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0fx, 128fx, BOSS_HP, 0, 0, 0, boss3_main);
    loop { wait(60); }
}
