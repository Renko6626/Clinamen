// TH17 v1.00b BossCard6 moveRand(50,4,1.0) with moveLimit(0,128,240,64).
// Same native ABS-412 algorithm as the verified TH17 BossCard1 helper
// (cards/th17/th17_s1_b2/movement.ecl, recipe transcribe/th18/movement.md):
// position bounds x in [-120,120], y in [96,160]; the direction-selection
// inner region uses a quarter of the full size, x in [-60,60], y 112..144.
// Speed decays linearly 1 -> 0 over 50 steps; mode 4 changes only the angle
// slot, the speed slot stays linear.
// Shared enemy slots: int slot2 = next motion step; fx slots 4/5 = logical
// unit direction (F0..F3 are left as the source has them).
sub card_arm_next_step() {
    var k: int = self_int(2)+1;
    set_self_int(2, k);
    var speed: fx = 0fx;
    if k < 50 { speed = (50-k) as fx / 50; }
    var nx: fx = $self_x+self_fx(4)*speed;
    var ny: fx = $self_y+self_fx(5)*speed;
    if nx < -120fx { nx = -120fx; }
    if nx > 120fx { nx = 120fx; }
    if ny < 96fx { ny = 96fx; }
    if ny > 160fx { ny = 160fx; }
    move_vel_xy(0, nx-$self_x, ny-$self_y, EASE_LINEAR);
}
// Hold still before the first moveRand: finished step count, zero direction.
sub card_idle() {
    set_self_fx(4, 0fx);
    set_self_fx(5, 0fx);
    set_self_int(2, 50);
}
sub card_begin_angle(a: angle) {
    set_self_fx(4, cos(a));
    set_self_fx(5, sin(a));
    set_self_int(2, 0);
    card_arm_next_step();
}
sub card_move_rand() {
    // Source random direction: signed unit random * pi in unwrapped BAM ints.
    var r: int = rand(65536)-32768;
    var a: int = r/3;
    if $self_x < -60fx {
        a = r/3;
    } else if $self_x > 60fx {
        a = r/3+32768;
        if a > 32768 { a = a-65536; } // source normalizes only this branch
    } else {
        a = r/4;
        var choose: int = rand(65536)%3; // source WORD modulo 3, bias kept
        if $player_x > $self_x {
            if choose == 0 { a = a+32768; }
        } else {
            if choose != 0 { a = a+32768; }
        }
        // No wrap here: the source fabs tests run before any normalization.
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
// Replace source wait(n) after moveRand: arm the next motion tick each frame.
sub card_wait(frames: int) {
    for i in 0..frames {
        wait(1);
        card_arm_next_step();
    }
}
