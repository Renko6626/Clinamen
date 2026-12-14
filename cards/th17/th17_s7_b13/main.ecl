// TH17 v1.00b Extra Boss7 (st07bs.ecl.txt:682-745), 7th nonspell.
// Source lifeSet(18000) with interrupt threshold 3000 -> equivalent killable HP 15000.
const TIME_LIMIT: int = 4320;          // 120 practice buffer + 4200 source segment
const SEGMENT_LIMIT: int = 4200;       // source setInterrupt(0, 3000, 4200, ...)
const OPENING_BUFFER: int = 120;

const TH17_ARROWHEAD: int = 544;       // source etSprite(0, 12, 8)
const B7_STEP_BAM: int = 1638;         // source 0.15707964 rad, added each fired pair
const B7_GROUP_SHOTS: int = 120;       // source $D = 120

// Source etEx VELTIME: a=50 -> speed 6, then a=30 -> speed 2; direction sentinel
// keeps the spawn angle, so a scalar ramp over the true bullet angle is exact.
xformdef B7_VELTIME {
    step_speed(6fx, 50 + 65536 * EASE_LINEAR);
    wait(50);                          // second VELTIME enters after the first ends
    step_speed(2fx, 30 + 65536 * EASE_LINEAR);
}

// Boss7_at(2, +-0.15707964): fixed two-way ring, player angle locked once per group,
// one fire per frame for 120 frames; overlapping groups keep their own angle.
async sub b7_group(dir: int) {
    var c: angle = aim_player();       // %C = %ANGLE_PLAYER, sampled once at group start
    var step: angle = dir as angle;    // %B
    sh_reset(0);
    sh_sprite(0, TH17_ARROWHEAD, 8);
    sh_ring(0, 1);
    sh_aim(0, 0);
    sh_count(0, 2, 1);
    sh_speed(0, 1fx, 0fx);
    sh_offset(0, 0fx, -24fx);          // etOffset(0, 0, -24)
    sh_dist(0, 28fx);                  // etDist 32 minus ANIM retreat 4*initial speed
    sh_xform(0, B7_VELTIME);
    for i in 0..B7_GROUP_SHOTS {
        sh_angle(0, c, 0deg);
        c = c + step;
        sh_fire(0);
        wait(1);
    }
}

// Source moveRand(60, 4, 1.0) with moveLimit(0, 128, 240, 64): fixed direction,
// speed 1 -> 0 over 60 ticks, position clamped to x[-120,120], y[96,160].
// Shared slots: int0 = step count, fx0/fx1 = logical unit vector. Not inherited.
sub b7_arm_next_step() {
    var k: int = self_int(0) + 1;
    set_self_int(0, k);
    var speed: fx = 0fx;
    if k < 60 { speed = (60 - k) as fx / 60; }
    var nx: fx = $self_x + self_fx(0) * speed;
    var ny: fx = $self_y + self_fx(1) * speed;
    if nx < -120fx { nx = -120fx; }
    if nx > 120fx { nx = 120fx; }
    if ny < 96fx { ny = 96fx; }
    if ny > 160fx { ny = 160fx; }
    move_vel_xy(0, nx - $self_x, ny - $self_y, EASE_LINEAR);
}

sub b7_move_rand() {
    var r: int = rand(65536) - 32768;
    var a: int = r / 3;
    if $self_x < -60fx {
        a = r / 3;
    } else if $self_x > 60fx {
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
    if $self_y < 112fx {
        if a < 0 { a = -a; }
    } else if $self_y > 144fx {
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
    b7_arm_next_step();
}

sub b7_wait_moving(frames: int) {
    for i in 0..frames {
        wait(1);
        b7_arm_next_step();
    }
}

// Boss7: 180-frame prologue, then one group every 100 frames with alternating sign.
async sub b7_pattern() {
    wait(120);             // source movePosTime(60, 4, 0, 128) then wait(120)
    wait(60);              // source wait(60) after moveLimit / anmPlay
    set_self_int(0, 60);   // park the moveRand step counter until the first moveRand
    loop {
        spawn b7_group(B7_STEP_BAM);
        wait(40);
        b7_move_rand();
        b7_wait_moving(60);
        spawn b7_group(-B7_STEP_BAM);
        wait(40);
        b7_move_rand();
        b7_wait_moving(60);
    }
}

async sub b7_boss() {
    set_hurtbox(20fx);     // source Boss() setHurtbox(40, 40): half side
    set_hitbox(24fx);      // source Boss() setHitbox(48, 48): half side
    set_invuln(OPENING_BUFFER);   // practice buffer: real boss cannot be chipped
    wait(OPENING_BUFFER - 1);     // first task frame is card frame 1
    set_invuln(120);              // source setInvuln(120) at segment start
    phase_begin(0, b7_pattern, SEGMENT_LIMIT, 0);
    wait_spell();
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0fx, 128fx, 15000, 0, 0, 0, b7_boss);
    loop { wait(600); }
}
