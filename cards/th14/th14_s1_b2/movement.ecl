// TH14 v1.00b BossCard1 movement only (source 412 moveRand + 504 moveLimit(0,128,240,64)).
// Shared int slot 0 = random-move step count; fx slots 0/1 = logical unit direction.
// The source attack does not read these slots; movement.ecl owns them.
// Limits: final position x in [-120,120], y in [96,160]; random-direction inner zone
// is the source quarter box x +-60, y 112..144 (width 240 / height 64).
sub card_arm_next_step() {
    var k: int = self_int(0)+1;
    set_self_int(0, k);
    // Source speed(k) = 2*(1 - k/60), k = 1..60; 412's mode arg does not drive the speed slot.
    var speed: fx = 0fx;
    if k < 60 { speed = ((60-k) as fx) * 2fx / 60fx; }
    var nx: fx = $self_x+self_fx(0)*speed;
    var ny: fx = $self_y+self_fx(1)*speed;
    if nx < -120fx { nx = -120fx; }
    if nx > 120fx { nx = 120fx; }
    if ny < 96fx { ny = 96fx; }
    if ny > 160fx { ny = 160fx; }
    move_vel_xy(0, nx-$self_x, ny-$self_y, EASE_LINEAR);
}
sub card_begin_angle(a: angle) {
    set_self_fx(0, cos(a));
    set_self_fx(1, sin(a));
    set_self_int(0, 0);
    card_arm_next_step();
}
sub card_move_rand() {
    // Source random direction: signed unit random * pi, then quarter/third scaling by position.
    // Values below are unwrapped BAM ints computed like the verified TH18 recipe.
    var r: int = rand(65536)-32768;
    var a: int = r/3;
    if $self_x < -60fx {
        a = r/3;
    } else if $self_x > 60fx {
        a = r/3+32768;
        if a > 32768 { a = a-65536; } // source normalizes this branch before the fabs tests
    } else {
        a = r/4;
        var choose: int = rand(65536)%3; // source WORD modulo 3, including its tiny bias
        if $player_x > $self_x {
            if choose == 0 { a = a+32768; }
        } else {
            if choose != 0 { a = a+32768; }
        }
        // Deliberately do not normalize this branch before the source fabs tests.
    }
    if $self_y < 112fx {
        if a < 0 { a = -a; }
    } else if $self_y > 144fx {
        if a < 0 { a = -a; }
        a = -a;
    }
    // Native +-pi/2 guard, epsilon 0.05 rad; nearest BAM boundaries (normal angle quantization).
    if a > -16906 && a < -15862 {
        if a < -16384 { a = -16906; } else { a = -15862; }
    } else if a > 15862 && a < 16906 {
        if a < 16384 { a = 15862; } else { a = 16906; }
    }
    card_begin_angle(a as angle);
}
sub card_wait(frames: int) {
    // Source moveRand ticks once per frame; arm the next source tick for the target phase-5 move.
    for i in 0..frames {
        wait(1);
        card_arm_next_step();
    }
}
