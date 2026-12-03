// TH15 v1.00b stage 4 midboss wave: st04.ecl.txt MainSub01 917-959.
// ECir01 enemy body: st04.ecl.txt:105-139; laser volley ECir01_at: 141-175.
// Card frame 0 = source line 917. Enemies spawn over 0..120; each enemy's volley
// starts at enemy-local 60 and its source drift (moveVel/moveSpeedTime) at 240.

const TIME_LIMIT: int = 1224;
const OPENING_BUFFER: int = 120;

// F1 = 3.883222 rad per laser = 40503 BAM; Easy subtracts F1 twice (2*F1 mod 65536).
const STEP_F1: int = 40503;
const STEP_EASY: int = 15470;

// laserNew(0, 0, 128, 0, 16): Line judged segment is [0.1L, 0.9L], so the full
// judged length is 0.8*128 = 102.4 and w=16 (<32) gives half-height w/4=4 -> width 8.
const BEAM_LEN: fx = 102.4fx;
const BEAM_WIDTH: fx = 8.0fx;
// Source Line needs L>16 before it has judgment; at speed 0.4 that is frame 40.
const BEAM_WARN: int = 40;
// Backstop only; beams are normally cancelled once fully offscreen (~150 frames).
const BEAM_ACTIVE: int = 200;

// Source ECir01_at: etSpeed 0.4 px/frame, WAIT 60, then ACCEL 0.1 for 120 frames
// (0.4 -> 12.4 px/frame), then constant. F is the far-end travel distance.
sub beam_step(h: int, age: int, ex: fx, ey: fx) {
    if lz_alive(h) == 0 {
        return;
    }
    var a: angle = lz_angle(h);
    var u: int = age - 60;
    var f: fx = 0.0fx;
    if age <= 60 {
        f = 0.4fx * (age as fx);
    } else if u <= 120 {
        var uf: fx = u as fx;
        f = 24.0fx + 0.4fx * uf + 0.05fx * uf * uf;
    } else {
        f = 792.0fx + 12.4fx * ((u - 120) as fx);
    }
    // Near end of the judged segment: 0.1L while growing, then origin travel + 0.1L.
    var near: fx = 0.0fx;
    if f <= 128.0fx {
        near = 0.1fx * f;
    } else {
        near = f - 115.2fx;
    }
    var ca: fx = cos(a);
    var sa: fx = sin(a);
    var tx: fx = 30000.0fx;
    if ca > 0fx {
        tx = (192.0fx - ex) / ca;
    }
    if ca < 0fx {
        tx = (0.0fx - 192.0fx - ex) / ca;
    }
    var ty: fx = 30000.0fx;
    if sa > 0fx {
        ty = (448.0fx - ey) / sa;
    }
    if sa < 0fx {
        ty = (0.0fx - ey) / sa;
    }
    var lim: fx = tx;
    if ty < lim {
        lim = ty;
    }
    if near > lim + 8.0fx {
        lz_cancel(h);
        return;
    }
    lz_origin(h, ex + near * ca, ey + near * sa);
}

// ECir01_at. Source keeps 20 (Lunatic/Normal/Hard) or 10 (Easy) shots per enemy;
// each shot turns the beam by F1 from the previous one. Aim is sampled once.
// The wave owns the in-flight lasers and checks the emitter only for new shots.
async sub ecir_volley(target: int, ex: fx, ey: fx) {
    wait(61);
    var shots: int = 20;
    var gap: int = 5;
    var sb: angle = 40503bam;
    if global(GVAR_RANK) == RANK_EASY {
        shots = 10;
        gap = 10;
        sb = 15470bam;
    }
    var a: angle = atan2($player_y - ey, $player_x - ex);
    var h0: int = -1;
    var h1: int = -1;
    var h2: int = -1;
    var h3: int = -1;
    var h4: int = -1;
    var h5: int = -1;
    var h6: int = -1;
    var h7: int = -1;
    var h8: int = -1;
    var h9: int = -1;
    var h10: int = -1;
    var h11: int = -1;
    var h12: int = -1;
    var h13: int = -1;
    var h14: int = -1;
    var h15: int = -1;
    var h16: int = -1;
    var h17: int = -1;
    var h18: int = -1;
    var h19: int = -1;
    var t: int = 0;
    var last: int = (shots - 1) * gap + 240;
    while t < last {
        var firing: int = enemy_alive(target);
        if firing == 1 && t == 0 {
            h0 = laser(4, ex, ey, a, BEAM_LEN, BEAM_WIDTH, BEAM_WARN, BEAM_ACTIVE, 0);
        }
        if firing == 1 && t == gap {
            a = a - sb;
            if (a as int) < 0 {
                a = a + (65536 as angle);
            }
            h1 = laser(4, ex, ey, a, BEAM_LEN, BEAM_WIDTH, BEAM_WARN, BEAM_ACTIVE, 0);
        }
        if firing == 1 && t == 2 * gap {
            a = a - sb;
            if (a as int) < 0 {
                a = a + (65536 as angle);
            }
            h2 = laser(4, ex, ey, a, BEAM_LEN, BEAM_WIDTH, BEAM_WARN, BEAM_ACTIVE, 0);
        }
        if firing == 1 && t == 3 * gap {
            a = a - sb;
            if (a as int) < 0 {
                a = a + (65536 as angle);
            }
            h3 = laser(4, ex, ey, a, BEAM_LEN, BEAM_WIDTH, BEAM_WARN, BEAM_ACTIVE, 0);
        }
        if firing == 1 && t == 4 * gap {
            a = a - sb;
            if (a as int) < 0 {
                a = a + (65536 as angle);
            }
            h4 = laser(4, ex, ey, a, BEAM_LEN, BEAM_WIDTH, BEAM_WARN, BEAM_ACTIVE, 0);
        }
        if firing == 1 && t == 5 * gap {
            a = a - sb;
            if (a as int) < 0 {
                a = a + (65536 as angle);
            }
            h5 = laser(4, ex, ey, a, BEAM_LEN, BEAM_WIDTH, BEAM_WARN, BEAM_ACTIVE, 0);
        }
        if firing == 1 && t == 6 * gap {
            a = a - sb;
            if (a as int) < 0 {
                a = a + (65536 as angle);
            }
            h6 = laser(4, ex, ey, a, BEAM_LEN, BEAM_WIDTH, BEAM_WARN, BEAM_ACTIVE, 0);
        }
        if firing == 1 && t == 7 * gap {
            a = a - sb;
            if (a as int) < 0 {
                a = a + (65536 as angle);
            }
            h7 = laser(4, ex, ey, a, BEAM_LEN, BEAM_WIDTH, BEAM_WARN, BEAM_ACTIVE, 0);
        }
        if firing == 1 && t == 8 * gap {
            a = a - sb;
            if (a as int) < 0 {
                a = a + (65536 as angle);
            }
            h8 = laser(4, ex, ey, a, BEAM_LEN, BEAM_WIDTH, BEAM_WARN, BEAM_ACTIVE, 0);
        }
        if firing == 1 && t == 9 * gap {
            a = a - sb;
            if (a as int) < 0 {
                a = a + (65536 as angle);
            }
            h9 = laser(4, ex, ey, a, BEAM_LEN, BEAM_WIDTH, BEAM_WARN, BEAM_ACTIVE, 0);
        }
        if firing == 1 && t == 10 * gap {
            a = a - sb;
            if (a as int) < 0 {
                a = a + (65536 as angle);
            }
            h10 = laser(4, ex, ey, a, BEAM_LEN, BEAM_WIDTH, BEAM_WARN, BEAM_ACTIVE, 0);
        }
        if firing == 1 && t == 11 * gap {
            a = a - sb;
            if (a as int) < 0 {
                a = a + (65536 as angle);
            }
            h11 = laser(4, ex, ey, a, BEAM_LEN, BEAM_WIDTH, BEAM_WARN, BEAM_ACTIVE, 0);
        }
        if firing == 1 && t == 12 * gap {
            a = a - sb;
            if (a as int) < 0 {
                a = a + (65536 as angle);
            }
            h12 = laser(4, ex, ey, a, BEAM_LEN, BEAM_WIDTH, BEAM_WARN, BEAM_ACTIVE, 0);
        }
        if firing == 1 && t == 13 * gap {
            a = a - sb;
            if (a as int) < 0 {
                a = a + (65536 as angle);
            }
            h13 = laser(4, ex, ey, a, BEAM_LEN, BEAM_WIDTH, BEAM_WARN, BEAM_ACTIVE, 0);
        }
        if firing == 1 && t == 14 * gap {
            a = a - sb;
            if (a as int) < 0 {
                a = a + (65536 as angle);
            }
            h14 = laser(4, ex, ey, a, BEAM_LEN, BEAM_WIDTH, BEAM_WARN, BEAM_ACTIVE, 0);
        }
        if firing == 1 && t == 15 * gap {
            a = a - sb;
            if (a as int) < 0 {
                a = a + (65536 as angle);
            }
            h15 = laser(4, ex, ey, a, BEAM_LEN, BEAM_WIDTH, BEAM_WARN, BEAM_ACTIVE, 0);
        }
        if firing == 1 && t == 16 * gap {
            a = a - sb;
            if (a as int) < 0 {
                a = a + (65536 as angle);
            }
            h16 = laser(4, ex, ey, a, BEAM_LEN, BEAM_WIDTH, BEAM_WARN, BEAM_ACTIVE, 0);
        }
        if firing == 1 && t == 17 * gap {
            a = a - sb;
            if (a as int) < 0 {
                a = a + (65536 as angle);
            }
            h17 = laser(4, ex, ey, a, BEAM_LEN, BEAM_WIDTH, BEAM_WARN, BEAM_ACTIVE, 0);
        }
        if firing == 1 && t == 18 * gap {
            a = a - sb;
            if (a as int) < 0 {
                a = a + (65536 as angle);
            }
            h18 = laser(4, ex, ey, a, BEAM_LEN, BEAM_WIDTH, BEAM_WARN, BEAM_ACTIVE, 0);
        }
        if firing == 1 && t == 19 * gap {
            a = a - sb;
            if (a as int) < 0 {
                a = a + (65536 as angle);
            }
            h19 = laser(4, ex, ey, a, BEAM_LEN, BEAM_WIDTH, BEAM_WARN, BEAM_ACTIVE, 0);
        }
        beam_step(h0, t, ex, ey);
        beam_step(h1, t - gap, ex, ey);
        beam_step(h2, t - 2 * gap, ex, ey);
        beam_step(h3, t - 3 * gap, ex, ey);
        beam_step(h4, t - 4 * gap, ex, ey);
        beam_step(h5, t - 5 * gap, ex, ey);
        beam_step(h6, t - 6 * gap, ex, ey);
        beam_step(h7, t - 7 * gap, ex, ey);
        beam_step(h8, t - 8 * gap, ex, ey);
        beam_step(h9, t - 9 * gap, ex, ey);
        beam_step(h10, t - 10 * gap, ex, ey);
        beam_step(h11, t - 11 * gap, ex, ey);
        beam_step(h12, t - 12 * gap, ex, ey);
        beam_step(h13, t - 13 * gap, ex, ey);
        beam_step(h14, t - 14 * gap, ex, ey);
        beam_step(h15, t - 15 * gap, ex, ey);
        beam_step(h16, t - 16 * gap, ex, ey);
        beam_step(h17, t - 17 * gap, ex, ey);
        beam_step(h18, t - 18 * gap, ex, ey);
        beam_step(h19, t - 19 * gap, ex, ey);
        wait(1);
        t = t + 1;
    }
}

// Source ECir01 body. Birth animation (scale/alpha/movePosRel slide) and drops are
// omitted; the enemy is placed at its final spawn point from frame 0.
async sub ecir_enemy(entry_x: fx, entry_y: fx) {
    // Creation precedes this task by one frame. Enter the field after protection is installed.
    set_invuln(60);
    move_to(0, entry_x, entry_y, EASE_LINEAR);
    set_hurtbox(12.0fx);   // setHurtbox(24,24): 24*0.5
    set_hitbox(8.0fx);     // setHitbox(16,16): 16*0.5
    wait(60);
    wait(180);
    move_vel(0, aim_player(), 0.0fx, EASE_LINEAR);  // moveVel(ANGLE_PLAYER, 0)
    move_speed(120, 1.0fx, EASE_LINEAR);            // moveSpeedTime(120, 0, 1.0)
    loop {
        wait(1000);
    }
}

sub spawn_ecir(x: fx, y: fx, hp: int) {
    var target: int = spawn_enemy(x, -240fx, hp, 0, 1000, 1, ecir_enemy(x, y));
    if target >= 0 { spawn ecir_volley(target, x, y); }
}

async sub pattern() {
    wait(OPENING_BUFFER);
    var r: int = global(GVAR_RANK);
    spawn_ecir(0.0fx, 128.0fx, 400);
    if r == RANK_LUNATIC {
        spawn_ecir(128.0fx, 96.0fx, 200);
    }
    wait(15);
    if r == RANK_HARD || r == RANK_LUNATIC {
        spawn_ecir(0.0fx, 32.0fx, 400);
    }
    wait(15);
    spawn_ecir(32.0fx, 128.0fx, 400);
    if r == RANK_LUNATIC {
        spawn_ecir(-128.0fx, 96.0fx, 200);
    }
    wait(15);
    if r == RANK_HARD || r == RANK_LUNATIC {
        spawn_ecir(-96.0fx, 64.0fx, 400);
    }
    wait(15);
    spawn_ecir(-64.0fx, 128.0fx, 400);
    if r == RANK_LUNATIC {
        spawn_ecir(128.0fx, 96.0fx, 200);
    }
    wait(15);
    if r == RANK_HARD || r == RANK_LUNATIC {
        spawn_ecir(0.0fx, 64.0fx, 400);
    }
    wait(15);
    spawn_ecir(64.0fx, 128.0fx, 400);
    if r == RANK_LUNATIC {
        spawn_ecir(-128.0fx, 96.0fx, 200);
    }
    wait(15);
    if r == RANK_HARD || r == RANK_LUNATIC {
        spawn_ecir(96.0fx, 64.0fx, 400);
    }
    wait(15);
    spawn_ecir(-32.0fx, 128.0fx, 400);
    if r == RANK_LUNATIC {
        spawn_ecir(0.0fx, 96.0fx, 200);
    }
    wait(140);
}

async sub control() {
    set_invuln(65535);
    set_enemy_flag(ENEMY_NO_BODY, 1);
    phase_begin(0, pattern, TIME_LIMIT, 0);
    wait_spell();
    loop {
        wait(1);
    }
}

sub main() {
    _ = spawn_enemy(0.0fx, 0.0fx, 1000, 0, 0, 0, control);
    loop {
        wait(600);
    }
}
