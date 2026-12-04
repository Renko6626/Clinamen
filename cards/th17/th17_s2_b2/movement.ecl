// TH17 v1.00b BossCard1 moveRand(60,4,1.0) with moveLimit(0,128,120,64).
// Reuses the verified TH18/stage1 recipe (same moveRand mode/speed; only the limit differs).
// Direction inner region: x < -30 / x > 30 / else; y < 112 / y > 144 / else.
// Position clamp: x in [-60,60], y in [96,160].
// Shared enemy slots: int0 = next motion step; fx0/fx1 = logical unit direction.
sub card_arm_next_step() {
    var k: int = self_int(0) + 1;
    set_self_int(0, k);
    var speed: fx = 0fx;
    if k < 60 { speed = (60 - k) as fx / 60; }
    var nx: fx = $self_x + self_fx(0) * speed;
    var ny: fx = $self_y + self_fx(1) * speed;
    if nx < -60fx { nx = -60fx; }
    if nx > 60fx { nx = 60fx; }
    if ny < 96fx { ny = 96fx; }
    if ny > 160fx { ny = 160fx; }
    move_vel_xy(0, nx - $self_x, ny - $self_y, EASE_LINEAR);
}

sub card_begin_angle(a: angle) {
    set_self_fx(0, cos(a));
    set_self_fx(1, sin(a));
    set_self_int(0, 0);
    card_arm_next_step();
}

sub card_move_rand() {
    // Source 412 direction selection; values are unwrapped BAM ints.
    var r: int = rand(65536) - 32768;
    var a: int = r / 3;
    if $self_x < -30fx {
        a = r / 3;
    } else if $self_x > 30fx {
        a = r / 3 + 32768;
        if a > 32768 { a = a - 65536; } // source normalizes only this branch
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
    if $self_y < 112fx {
        if a < 0 { a = -a; }
    } else if $self_y > 144fx {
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

// Replace the source wait(n) after moveRand: arm the next source motion tick each frame.
sub card_wait(frames: int) {
    for i in 0..frames {
        wait(1);
        card_arm_next_step();
    }
}
