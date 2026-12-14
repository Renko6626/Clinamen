// TH17 v1.00b Extra BossCard5 (st07bs.ecl.txt:1643-1711, closure at/at2/at3 1713-1839)
// 勁疾技「トライアングルチェイス」

const TH17_ARROWHEAD: int = 544; // source type 12, color 6

const SPELL_TRIANGLE: int = 95;
const TIME_LIMIT: int = 4920; // 120 practice buffer + source spell 4800
const OPENING_BUFFER: int = 120;
const SEGMENT_FRAMES: int = TIME_LIMIT - OPENING_BUFFER;
const BOSS_HP: int = 15400; // source displayed 2200 x7
const SPELL_BONUS: int = 100000;

// enemy shared int slots ($GI0/$GI1/%GF0 across the card's subs)
const SLOT_GF0: int = 0;
const SLOT_GI1: int = 1;
const SLOT_STOP: int = 2;
const SLOT_GI0: int = 3;

// source EX chain per bullet: ANIM(1), INVULN, WAIT($GI1), VELTIME(60 -> speed 1.0)
// ANIM birth keeps -4*initial speed along the true bullet angle (done at the fire site);
// st07bs:1829 sets EX128 INVULN(1000) per shot: contact can hit the player
// without removing the bullet. In ENGINE_VER40 the default hit path retains
// the bullet, which preserves this behavior for the card's bomb-free RL play.
// st07bs:1830 supplies a separate WAIT($GI1) before the speed change.
xformdef TRIANGLE_BULLET(hold: int) {
    wait(hold);
    step_speed(1.0fx, 60); // VELTIME a=60, r=1.0, direction = current angle
}

// Boss carries the spell: source lifeSet(2200) x7 and setInterrupt(0, 0, 4800, "Boss6").
async sub boss_main() {
    set_hurtbox(20fx);
    set_hitbox(24fx);
    set_invuln(OPENING_BUFFER);
    wait(OPENING_BUFFER);
    spell_begin(0, SPELL_TRIANGLE, triangle_pattern, SEGMENT_FRAMES, SPELL_BONUS, 0, 0);
    wait_spell();
    loop { wait(1); } // next segment (Boss6) is never entered
}

async sub triangle_pattern() {
    // source :1672 +90 is a forward time gate; the later goto @90 adds no extra wait.
    wait(90);
    set_hurtbox(20fx);
    set_hitbox(14fx);
    set_self_int(SLOT_GF0, (-90deg) as int); // %GF0 = -1.570796f
    set_self_int(SLOT_GI1, 1000);
    set_self_int(SLOT_STOP, 0);
    var rounds: int = 1000; // $D = 1000; if ($D--) tests the old value -> 1000 rounds
    loop {
        set_self_int(SLOT_GI1, 800); // at_1136
        for volley in 0..5 {         // $E = 5; if ($E--) tests the old value -> 5 volleys
            wait(30);
            set_self_int(SLOT_GI1, self_int(SLOT_GI1) - 30);
            set_self_int(SLOT_STOP, 0);
            spawn triangle_emit(); // source @BossCard5_at3() async 1
            triangle_move();       // source @BossCard5_at() movement half
            set_self_int(SLOT_STOP, 1); // source killAsync(1), bullets persist
            set_self_int(SLOT_GI1, self_int(SLOT_GI1) - 10);
            wait(10);
        }
        move_to(180, 0fx, 192fx, EASE_LINEAR); // movePosTime(180, 0, 0, 192)
        wait(300);
        wait(60);
        rounds = rounds - 1;
        if rounds == 0 { break; }
    }
    loop { wait(1000); } // at_1720
}

// One bullet per 2 frames along the rotating base angle, until the card kills this task.
async sub triangle_emit() {
    var i: int = 0;
    loop {
        if self_int(SLOT_STOP) != 0 { return; }
        var hold: int = self_int(SLOT_GI1);
        if hold < 0 { hold = 0; }
        var a: angle = self_int(SLOT_GF0) as angle;
        _ = fire(TH17_ARROWHEAD, 6,
                 $self_x - 0.04fx * cos(a), $self_y - 0.04fx * sin(a),
                 0.01fx, a, TRIANGLE_BULLET(hold), none);
        wait(2);
        if self_int(SLOT_STOP) != 0 { return; } // st07bs:1770 cancels the pending writes at :1834-1835
        set_self_int(SLOT_GF0, self_int(SLOT_GF0) + (8deg as int)); // %GF0 += 0.139626f
        set_self_int(SLOT_GI1, self_int(SLOT_GI1) - 2);
        i = i + 1;
        if i >= 1000 { return; } // at3 $A = 1000; if ($A--) tests the old value -> 1000 shots
    }
}

// Source BossCard5_at body: pick the opposite-side target, dash at the player,
// then clamp at the first boundary (at2). %FINAL_x is the post-tick position,
// which in the target is the live position plus the velocity about to integrate.
sub triangle_move() {
    var tx: fx = 0fx;
    var ty: fx = 0fx;
    var u: fx = 0fx;
    if self_int(SLOT_GI0) == 0 {
        var dy: fx = $self_y - $player_y;
        if dy < 48fx && dy > -48fx {
            u = (rand(65536) - 32768) as fx / 32768; // %RANDF2 in [-1,1)
            ty = 224fx + u * 128fx;
        } else {
            ty = ($self_y + $player_y) / 2fx;
        }
        if $player_x < 0fx { tx = 176fx; } else { tx = -176fx; }
    } else {
        var dx: fx = $self_x - $player_x;
        if dx < 48fx && dx > -48fx {
            u = (rand(65536) - 32768) as fx / 32768; // %RANDF2 in [-1,1)
            tx = u * 96fx;
        } else {
            tx = ($self_x + $player_x) / 2fx;
        }
        if $player_y < 224fx { ty = 432fx; } else { ty = 16fx; }
    }
    move_to(60, tx, ty, EASE_QUAD_IN); // movePosTime(60, 1, ...)
    wait(60);
    move_vel(0, aim_player(), 8fx, EASE_LINEAR);
    move_vel(120, aim_player(), 4fx, EASE_LINEAR);
    wait(10); // at2 entry
    loop {
        var nx: fx = $self_x + $self_vx;
        var ny: fx = $self_y + $self_vy;
        if nx < -192fx {
            move_to(0, -192fx, ny, EASE_LINEAR);
            set_self_int(SLOT_GI0, 1);
            break;
        }
        if nx > 192fx {
            move_to(0, 192fx, ny, EASE_LINEAR);
            set_self_int(SLOT_GI0, 1);
            break;
        }
        if ny < 16fx {
            move_to(0, nx, 16fx, EASE_LINEAR);
            set_self_int(SLOT_GI0, 0);
            break;
        }
        if ny > 432fx {
            move_to(0, nx, 432fx, EASE_LINEAR);
            set_self_int(SLOT_GI0, 0);
            break;
        }
        wait(1);
    }
    move_vel(0, aim_player(), 0fx, EASE_LINEAR);
    move_vel(20, aim_player(), 0fx, EASE_LINEAR);
}

sub main() {
    _ = spawn_enemy(0fx, 128fx, BOSS_HP, 0, 0, 0, boss_main);
    loop { wait(600); }
}
