// TH17 v1.00b st02bs Boss3 -> BossCard3 (鬼符「デーモンシージ」/「ハングリー…」).
// Source st02bs.ecl.txt:342-381 (Boss3 entry/transition) and 626-746 (BossCard3/_at).
// The BossCard3_at2/at2b helpers (748-787) have no normal caller and are not emitted.
//
// Card frame 0 = spawn at (0,128). Timeline (matches source Boss3 -> BossCard3):
//   0..120   practice buffer (damage-free; killable contract)
//   120..280 Boss3: setInvuln(180), 90-frame QuadInOut recenter (already at (0,128)),
//            source wait(160); protection covers 120..300, so 20 frames spill into BossCard3
//   280..400 BossCard3: 60-frame QuadOut to (0,144), 60+60 source intro (anm omitted)
//   402..    attack loop; the source 2400-frame interrupt window is the tail 2400 of TIME_LIMIT
// Boss hp = source display 3000 x7 = 21000; hurtbox/hitbox from Boss() entry (40/48 square -> 20/24).
//
// Per volley the source fires `ways` bullets on one frame. Each bullet's four wall events and the
// post-bounce speed are solved up front by a one-frame task (see fire_ray); the emitting task only
// spawns those tasks one frame early so the group keeps the source launch frame and each solve
// fits the per-task instruction budget.

const TIME_LIMIT: int = 2680;     // 120 buffer + 160 transition + 2400 source spell window
const OPENING_BUFFER: int = 120;

const BAM_HALF_PI: int = 16384;   // 90 deg
const BAM_STEP_A: int = 910;      // 0.08726646 rad ~ 5 deg (per-volley base advance)
const BAM_DELTA_25: int = 4551;   // 0.436332 rad ~ 25 deg (fan step E/N/H)
const BAM_DELTA_24: int = 4369;   // 0.418879 rad ~ 24 deg (fan step L)

// Source etEx BOUNCE: a=4, b=13 (source L|R|U), r = post-bounce speed per difficulty.
// Native checks the pre-integration position each tick: any wall at/over the edge writes r once,
// then each armed wall reflects (x' = 2*wall - x). Target bounce_arm caps the count at 3, so the
// schedule is solved ahead and each event re-arms exactly the walls actually out (count 1 or 2).
// Target L/R/U/D = 1/2/4/8, so source mask 13 (L|R|U) is 7 here.
const HORIZON: int = 3000;
const NEVER: int = 60000;
const BOUNCE_WALLS: int = 7;
const BULLET_V0: fx = 1.5fx;
const BACKSTEP: int = 4;           // source ANIM a=1: -4*v0 along the shot

xformdef STATIC_REBOUND(t0: int, t1: int, t2: int, t3: int,
                        switch_tick: int, v: fx, walls: int) {
    wait(switch_tick);
    set_speed(v);
next:
    wait(at_effect(
        ($self_age <= t0)*(t0-$self_age) +
        ($self_age > t0 && $self_age <= t1)*(t1-$self_age) +
        ($self_age > t1 && $self_age <= t2)*(t2-$self_age) +
        ($self_age > t2 && $self_age <= t3)*(t3-$self_age)
    ));
    bounce_arm(at_effect(
        (walls%2)*($self_x < -192fx) + 2*(walls/2%2)*($self_x >= 192fx) +
        4*(walls/4%2)*($self_y < 0fx) + 8*(walls/8%2)*($self_y >= 448fx)),
        at_effect((walls%2)*($self_x < -192fx) + (walls/2%2)*($self_x >= 192fx) +
          (walls/4%2)*($self_y < 0fx) + (walls/8%2)*($self_y >= 448fx)));
    wait(1);
    loop(next, 4);
}

sub emit_reflected(x: fx, y: fx, angle0: angle, v0: fx, vr: fx,
                   walls: int, backstep: int) {
    var a: angle = angle0;
    var vx: fx = v0*cos(a);
    var vy: fx = v0*sin(a);
    var px: fx = x-vx*backstep;
    var py: fx = y-vy*backstep;
    var fx0: fx = px;
    var fy0: fx = py;
    var fa0: angle = a;
    var speed0: fx = v0;
    var switch_tick: int = NEVER;
    var t0: int = NEVER;
    var t1: int = NEVER;
    var t2: int = NEVER;
    var t3: int = NEVER;
    var age: int = 0;
    var n: int = 0;
    var scheduled: int = 0;
    var speed_changed: int = 0;

    // Birth point outside a boundary: the source has no such spawn here, but fold it the same way.
    if px <= -192fx || px >= 192fx || py <= 0fx || py >= 448fx {
        speed_changed = 1;
        switch_tick = 0;
        speed0 = vr;
        var reflected: int = 0;
        if walls%2 != 0 && px < -192fx {
            px = -384fx-px; a = 180deg-a; reflected = 1;
        } else if walls/2%2 != 0 && px >= 192fx {
            px = 384fx-px; a = 180deg-a; reflected = 1;
        }
        if walls/4%2 != 0 && py < 0fx {
            py = -py; a = 0deg-a; reflected = 1;
        } else if walls/8%2 != 0 && py >= 448fx {
            py = 896fx-py; a = 0deg-a; reflected = 1;
        }
        fx0 = px; fy0 = py; fa0 = a;
        vx = vr*cos(a); vy = vr*sin(a);
        if reflected != 0 { n = 1; px = px+vx; py = py+vy; age = 1; }
    }

    // One speed write at the first boundary contact, then up to four reflection events.
    // Ages are bounded by HORIZON so tiny |vx|/|vy| cannot overflow the fixed-point division.
    for event in 0..5 {
        if n >= 4 || age >= HORIZON { break; }
        var dt: int = NEVER;
        for axis in 0..4 {
            var dist: fx = px+192fx;
            var towards: fx = -vx;
            var inclusive: int = 0;
            var active: int = walls%2;
            if axis == 1 { dist = 192fx-px; towards = vx; inclusive = 1; active = walls/2%2; }
            if axis == 2 { dist = py; towards = -vy; active = walls/4%2; }
            if axis == 3 { dist = 448fx-py; towards = vy; inclusive = 1; active = walls/8%2; }
            if speed_changed == 0 { active = 1; inclusive = 1; }
            if active != 0 {
                var hit: int = NEVER;
                if dist < 0fx || (dist == 0fx && inclusive != 0) { hit = 0; }
                else if towards > 0fx && towards*(HORIZON-age) >= dist {
                    hit = (dist/towards) as int;
                    if inclusive == 0 || towards*hit < dist { hit = hit+1; }
                }
                if hit < dt { dt = hit; }
            }
        }
        if dt > HORIZON-age { break; }
        px = px+vx*dt; py = py+vy*dt; age = age+dt;
        if speed_changed == 0 {
            switch_tick = age; speed_changed = 1;
            vx = vr*cos(a); vy = vr*sin(a);
        } else {
            var event_bounced: int = 0;
            if walls%2 != 0 && px < -192fx {
                px = -384fx-px; vx = -vx; event_bounced = 1;
            } else if walls/2%2 != 0 && px >= 192fx {
                px = 384fx-px; vx = -vx; event_bounced = 1;
            }
            if walls/4%2 != 0 && py < 0fx {
                py = -py; vy = -vy; event_bounced = 1;
            } else if walls/8%2 != 0 && py >= 448fx {
                py = 896fx-py; vy = -vy; event_bounced = 1;
            }
            if event_bounced == 0 { break; }
            if scheduled == 0 { t0 = age; }
            if scheduled == 1 { t1 = age; }
            if scheduled == 2 { t2 = age; }
            if scheduled == 3 { t3 = age; }
            n = n+1; scheduled = scheduled+1;
            px = px+vx; py = py+vy; age = age+1;
        }
    }
    _ = fire(TH17_RICE, 2, fx0, fy0, speed0, fa0,
             STATIC_REBOUND(t0, t1, t2, t3, switch_tick, vr, walls), none);
}

// One bullet of a volley: read the owner position on the source launch frame, solve its wall
// schedule, and fire. Spawned one frame early by boss_card3_at.
async sub fire_ray(a: angle, r: fx) {
    emit_reflected($self_x, $self_y, a, BULLET_V0, r, BOUNCE_WALLS, BACKSTEP);
}

// Source BossCard3_at(A): C volleys of `ways` bullets; base angle starts at -90deg and advances
// by A per volley; fan step delta; spacing frames between volleys.
// Tasks are spawned one frame before each source launch frame (fire itself lands next frame).
// The loop therefore enters one frame early each half; the trailing wait puts the return back on
// the source frame so moveRand and the 150-frame idle start on their source frames.
sub boss_card3_at(dir: int) {
    var rank: int = global(GVAR_RANK);
    var C: int = 3;
    var ways: int = 6;
    var delta: int = BAM_DELTA_25;
    var spacing: int = 10;
    var r: fx = 1.8fx;
    if rank == RANK_NORMAL {
        C = 7;
    } else if rank == RANK_HARD {
        C = 9; ways = 7; spacing = 8; r = 1.9fx;
    } else if rank == RANK_LUNATIC {
        C = 10; ways = 9; delta = BAM_DELTA_24; spacing = 7; r = 2.0fx;
    }
    var base: int = 0 - BAM_HALF_PI;
    for j in 0..C {
        for i in 0..ways {
            var off: int = 0;
            if ways % 2 == 0 {
                off = (((i / 2) * 2 + 1) * delta) / 2;
                if i % 2 != 0 { off = 0 - off; }
            } else {
                off = ((i + 1) / 2) * delta;
                if i % 2 != 0 { off = 0 - off; }
            }
            spawn fire_ray((base + off) as angle, r);
        }
        base = base + dir;
        wait(spacing);
    }
    wait(1);
}

async sub card3_pattern() {
    wait(OPENING_BUFFER);           // practice buffer, damage-free
    set_invuln(180);                // source Boss3 setInvuln(180); 20 frames spill forward
    move_to(90, 0fx, 128fx, EASE_QUAD_IN_OUT);  // source movePosTime(90,9,0,128); zero displacement
    wait(160);                      // source Boss3 wait(160)
    move_to(60, 0fx, 144fx, EASE_QUAD_OUT);     // source BossCard3 movePosTime(60,4,0,144)
    wait(119);                      // source 60+60 intro blocks; -1 frame = volley task lead
    card_idle();
    loop {
        boss_card3_at(BAM_STEP_A);
        card_move_rand();
        card_wait(149);             // source wait(150); -1 frame offsets the next call's task lead
        boss_card3_at(0 - BAM_STEP_A);
        card_move_rand();
        card_wait(149);
    }
}

async sub boss_main() {
    set_invuln(OPENING_BUFFER + 2);  // buffer plus spawn offset
    set_hitbox(24fx);                // source setHitbox(48,48) -> half-side
    set_hurtbox(20fx);               // source setHurtbox(40,40) -> half-side
    spell_begin(0, 16, card3_pattern, TIME_LIMIT, 0, 0, 0);
    wait_spell();
    move_vel(0, 0deg, 0fx, EASE_LINEAR);
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0fx, 128fx, 21000, 0, 0, 0, boss_main);
    loop { wait(600); }
}
