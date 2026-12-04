// TH17 v1.00b stage 2 midboss non-spell (st02mbs.ecl MBoss/MBoss1).
// Source: st02.ecl.txt:1751-1757 (creation), st02mbs.ecl.txt:6-218.
// Practice shell: real MBoss owns HP, hitbox and the phase; 120-frame opening
// buffer is inside the phase clock, source attack time 0 starts after it.

const TIME_LIMIT: int = 2280;       // 120 buffer + source 2160
const OPENING_BUFFER: int = 120;

const TH17_RICE: int = 480;         // source etSprite(0, 8, 13)
const TH17_GLOW_BALL: int = 880;    // source etSprite(1, 33, 6)
const TH17_BIG_BALL2: int = 656;    // source etSprite(2, 19, 1)

// Source type 64 BOUNCE: 4 events, mask 12=L/R (Easy) or 13=L/R/U, and the
// post-bounce speed r. bounce_arm allows at most 3, so the four events are
// predicted up front and armed one at a time. A same-tick corner is one source
// event but two target axis bits, so it is armed as count 2 in a single ARM.
const HORIZON: int = 3000;
const NEVER: int = 60000;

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

// Predict the speed-change tick and four boundary events of one fan bullet,
// then fire it with the arbiter above. Boundary rule from the source:
// left/up reflect on strict <, right/down on >=; any boundary equal/outside
// changes the speed; a same-tick two-axis corner stays one event.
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

    // Fold a boundary-outside birth before its first integration.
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

    // At most one speed-change event plus four reflection events. Each pass
    // jumps straight to the nearest relevant wall-contact age.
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
                    // division is bounded by HORIZON, even for tiny vx/vy.
                    hit = (dist/towards) as int;
                    if inclusive == 0 || towards*hit < dist { hit = hit+1; }
                }
                if hit < dt { dt = hit; }
            }
        }
        if dt > HORIZON-age { break; }
        px = px+vx*dt; py = py+vy*dt; age = age+dt;
        if speed_changed == 0 {
            // Any boundary equality/outside triggers the speed write, even an
            // unselected wall; the next pass handles a same-age reflection.
            switch_tick = age; speed_changed = 1;
            vx = vr*cos(a); vy = vr*sin(a);
        } else {
            var bounced: int = 0;
            if walls%2 != 0 && px < -192fx {
                px = -384fx-px; vx = -vx; bounced = 1;
            } else if walls/2%2 != 0 && px >= 192fx {
                px = 384fx-px; vx = -vx; bounced = 1;
            }
            if walls/4%2 != 0 && py < 0fx {
                py = -py; vy = -vy; bounced = 1;
            } else if walls/8%2 != 0 && py >= 448fx {
                py = 896fx-py; vy = -vy; bounced = 1;
            }
            if bounced == 0 { break; }
            if scheduled == 0 { t0 = age; }
            if scheduled == 1 { t1 = age; }
            if scheduled == 2 { t2 = age; }
            if scheduled == 3 { t3 = age; }
            n = n+1; scheduled = scheduled+1;
            px = px+vx; py = py+vy; age = age+1;
        }
    }
    _ = fire(TH17_RICE, 13, fx0, fy0, speed0, fa0,
             STATIC_REBOUND(t0, t1, t2, t3, switch_tick, vr, walls), none);
}

sub main() {
    _ = spawn_enemy(-192.0fx, -32.0fx, 16000, 0, 0, 0, mboss_main);
    loop { wait(600); }
}

async sub mboss_main() {
    // Source MBoss entry: setHurtbox(48,48), setHitbox(40,40) -> target radii 24/20.
    set_hurtbox(24fx);
    set_hitbox(20fx);
    // Practice buffer only: full HP and no damage during the first 120 frames.
    set_invuln(OPENING_BUFFER);
    phase_begin(0, mboss_attack, TIME_LIMIT, 0);
    wait_spell();
}

async sub mboss_attack() {
    wait(OPENING_BUFFER);

    var rank: int = global(GVAR_RANK);
    var walls: int = 7;
    var target: fx = 2fx;
    if rank == RANK_EASY {
        walls = 3;
    } else if rank == RANK_NORMAL {
        target = 2fx;
    } else if rank == RANK_HARD {
        target = 3fx;
    } else {
        target = 4fx;
    }
    var period: int = 120;
    if rank == RANK_HARD {
        period = 90;
    } else if rank == RANK_LUNATIC {
        period = 60;
    }

    // Source t=0: movePos(-192,-64); movePosTime(100, 4, 0, 128); wait(40).
    move_to(0, -192.0fx, -64.0fx, EASE_LINEAR);
    move_to(100, 0.0fx, 128.0fx, EASE_QUAD_OUT);
    wait(40);
    // Source moveLimit(0, 128, 160, 256) is represented by the moveRand helper's clamp.
    // Source MBoss1 entry: wait(80), then $I0=90; $I1=1. One frame earlier so the
    // per-path tasks below are born on this frame and fire on the source tick.
    wait(79);
    set_self_int(1, 90);   // I0: repeat interval, shrinks 90 -> 60
    set_self_int(2, 1);    // I1: repeat count, grows 1 -> 4

    loop {
        spawn at2_deferred();
        at_block(walls, target);
        mv_begin();
        mv_wait(period);
        var i1: int = self_int(2);
        if i1 < 4 {
            set_self_int(2, i1 + 1);
            var i0: int = self_int(1);
            if i0 > 60 {
                set_self_int(1, i0 - 10);
            }
        }
    }
}

// Keeps at2's first run one frame after the loop top, as before the rework.
async sub at2_deferred() {
    spawn at2();
}

// Source MBoss1_at: fixed-direction fan, 10 ways x 10 shots, one shot every
// 10 frames. Each way is predicted in its own short task one frame before the
// source fire tick; the task reads the live owner position when it fires.
sub at_block(walls: int, target: fx) {
    for shot in 0..10 {
        for i in 0..10 {
            // Source etAngle(-1.5707964, 0.43633232), N=10 even:
            // F(i) = (-1)^i * ((i/2)*delta + delta/2), delta ~ 4551 BAM.
            var h: int = (i / 2) * 4551 + 2275;
            var off: int = h;
            if i % 2 != 0 {
                off = 0 - h;
            }
            spawn fan_path((-16384 + off) as angle, walls, target);
        }
        wait(10);
    }
}

async sub fan_path(a: angle, walls: int, vr: fx) {
    emit_reflected($self_x, $self_y, a, 1.5fx, vr, walls, 4);
}

// Source MBoss1_at2: initial wave, H/L extra waves at +40/+80, then up to I1
// repeats spaced by the live I0 and gated on player distance <= 100.
async sub at2() {
    pair_wave();
    if global(GVAR_RANK) >= RANK_HARD {
        wait(40);
        pair_wave();
        wait(40);
        pair_wave();
    }
    var a: int = self_int(2);
    while a > 0 {
        var w: int = self_int(1);
        for j in 0..w {
            wait(1);
        }
        var dx: fx = $player_x - $self_x;
        var dy: fx = $player_y - $self_y;
        if dist(dx, dy) <= 100.0fx {
            pair_wave();
        }
        a = a - 1;
    }
}

sub pair_wave() {
    var n: int = 1;
    if global(GVAR_RANK) >= RANK_LUNATIC {
        n = 3;
    }
    var base: angle = aim_player();
    for i in 0..n {
        var off: int = 0;
        if n == 3 {
            if i == 1 {
                off = 0 - (30deg as int);
            } else if i == 2 {
                off = 30deg as int;
            }
        }
        pair_one(base + (off as angle));
    }
}

// Source MBoss1_at2b: one type 33 / type 19 overlapping pair, speed 3,
// ANIM reverse, VELTIME to 0.8 over 60. LAYER on type 19 is visual only.
sub pair_one(a: angle) {
    var speed: fx = 3fx;
    var vx: fx = speed * cos(a);
    var vy: fx = speed * sin(a);
    var x0: fx = $self_x - 4fx * vx;
    var y0: fx = $self_y - 4fx * vy;
    _ = fire(TH17_GLOW_BALL, 6, x0, y0, speed, a, PAIR_VELTIME(0.8fx), none);
    _ = fire(TH17_BIG_BALL2, 1, x0, y0, speed, a, PAIR_VELTIME(0.8fx), none);
}

// Source VELTIME 3.0 -> 0.8 over 60 frames along the current angle.
xformdef PAIR_VELTIME(target: fx) {
    step_speed(target, 60 + 65536 * EASE_LINEAR);
}

// --- moveRand(60, 4, 0.7) with moveLimit(0, 128, 160, 256) -------------------
// Native direction sample: FINAL position + player x; speed 0.7 -> 0 over 60
// ticks, clamped each tick to x in [-80,80], y in [0,256]. The inner region is
// the limit center +/- a quarter size: x +/-40, y 64..192. Non-blocking; the
// caller's wait advances the movement one tick per frame.

sub mv_step() {
    var k: int = self_int(0) + 1;
    set_self_int(0, k);
    var speed: fx = 0fx;
    if k < 60 {
        speed = ((60 - k) as fx) * 0.7fx / 60fx;
    }
    var nx: fx = $self_x + self_fx(0) * speed;
    var ny: fx = $self_y + self_fx(1) * speed;
    if nx < -80.0fx { nx = -80.0fx; }
    if nx > 80.0fx { nx = 80.0fx; }
    if ny < 0.0fx { ny = 0.0fx; }
    if ny > 256.0fx { ny = 256.0fx; }
    move_vel_xy(0, nx - $self_x, ny - $self_y, EASE_LINEAR);
}

sub mv_begin() {
    var r: int = rand(65536) - 32768;
    var a: int = r / 3;
    if $self_x < -40.0fx {
        a = r / 3;
    } else if $self_x > 40.0fx {
        a = r / 3 + 32768;
        if a > 32768 { a = a - 65536; }
    } else {
        a = r / 4;
        var choose: int = rand(65536) % 3;
        if $player_x > $self_x {
            if choose == 0 { a = a + 32768; }
        } else {
            if choose != 0 { a = a + 32768; }
        }
    }
    if $self_y < 64.0fx {
        if a < 0 { a = -a; }
    } else if $self_y > 192.0fx {
        if a < 0 { a = -a; }
        a = -a;
    }
    if a > -16906 && a < -15862 {
        if a < -16384 { a = -16906; } else { a = -15862; }
    } else if a > 15862 && a < 16906 {
        if a < 16384 { a = 15862; } else { a = 16906; }
    }
    set_self_fx(0, cos(a as angle));
    set_self_fx(1, sin(a as angle));
    set_self_int(0, 0);
    mv_step();
}

sub mv_wait(frames: int) {
    for i in 0..frames {
        wait(1);
        mv_step();
    }
}
