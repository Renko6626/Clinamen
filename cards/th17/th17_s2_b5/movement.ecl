// TH17 v1.00b BossCard3 moveRand(60,4,1.0) with moveLimit(0,144,128,64).
// Inner direction region (width/4, height/4): x +-32, y 128..160.
// Position clamp (width/2, height/2): x [-64,64], y [112,176].
// Speed degrades linearly 1 -> 0 over 60 ticks (mode arg only writes the angle slot).
// Shared enemy slots: int0 = next motion step; fx0/fx1 = logical unit direction.
sub card_arm_next_step() {
    var k: int = self_int(0) + 1;
    set_self_int(0, k);
    var speed: fx = 0fx;
    if k < 60 { speed = (60 - k) as fx / 60; }
    var nx: fx = $self_x + self_fx(0) * speed;
    var ny: fx = $self_y + self_fx(1) * speed;
    if nx < -64fx { nx = -64fx; }
    if nx > 64fx { nx = 64fx; }
    if ny < 112fx { ny = 112fx; }
    if ny > 176fx { ny = 176fx; }
    move_vel_xy(0, nx - $self_x, ny - $self_y, EASE_LINEAR);
}

// Hold still before the first moveRand: finished step count, zero direction.
sub card_idle() {
    set_self_fx(0, 0fx);
    set_self_fx(1, 0fx);
    set_self_int(0, 60);
}

sub card_begin_angle(a: angle) {
    set_self_fx(0, cos(a));
    set_self_fx(1, sin(a));
    set_self_int(0, 0);
    card_arm_next_step();
}

sub card_move_rand() {
    // Source random direction: signed unit random * pi expressed as unwrapped BAM ints.
    var r: int = rand(65536) - 32768;
    var a: int = r / 3;
    if $self_x < -32fx {
        a = r / 3;
    } else if $self_x > 32fx {
        a = r / 3 + 32768;
        if a > 32768 { a = a - 65536; } // source normalizes this branch
    } else {
        a = r / 4;
        var choose: int = rand(65536) % 3; // source WORD modulo 3
        if $player_x > $self_x {
            if choose == 0 { a = a + 32768; }
        } else {
            if choose != 0 { a = a + 32768; }
        }
        // Source fabs tests run before any wrap of this branch.
    }
    if $self_y < 128fx {
        if a < 0 { a = -a; }
    } else if $self_y > 160fx {
        if a < 0 { a = -a; }
        a = -a;
    }
    // Native +/-pi/2 guard, 0.05 rad ~ nearest BAM bounds.
    if a > -16906 && a < -15862 {
        if a < -16384 { a = -16906; } else { a = -15862; }
    } else if a > 15862 && a < 16906 {
        if a < 16384 { a = 15862; } else { a = 16906; }
    }
    card_begin_angle(a as angle);
}

// Replace source wait(n) after moveRand: arm the next source motion tick each frame.
sub card_wait(frames: int) {
    for i in 0..frames {
        wait(1);
        card_arm_next_step();
    }
}
