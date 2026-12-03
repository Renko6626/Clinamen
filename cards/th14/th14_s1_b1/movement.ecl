// TH14 v1.00b st01bs::Boss1 moveRand(30,4,2.0f) under moveLimit(0,128,280,64).
// Same verified modern-series moveRand recipe as TH18/TH16 (transcribe/th16/movement.md):
// direction sampled once at the call from FINAL position and player x; speed(k)=v0*(1-k/N);
// target position clamped per tick to x[-140,140] y[96,160] (limit center 0,128, full 280x64).
// Owner slots: int0=next-step index, int1=source end frame (set by pattern), fx0/1=unit vector.
// The card pattern task is the only movement driver; child emission tasks never arm steps.

sub card_arm_next_step() {
    var k: int = self_int(0)+1;
    set_self_int(0, k);
    var speed: fx = 0fx;
    if k < 30 { speed = 2fx*((30-k) as fx)/30fx; }
    var nx: fx = $self_x+self_fx(0)*speed;
    var ny: fx = $self_y+self_fx(1)*speed;
    if nx < -140fx { nx = -140fx; }
    if nx > 140fx { nx = 140fx; }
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
    // Signed unit random * pi; values below are unwrapped BAM ints.
    var r: int = rand(65536)-32768;
    var a: int = r/3;
    // Inner direction region = limit center +- width/4 = x +-70, y 112..144.
    if $self_x < -70fx {
        a = r/3;
    } else if $self_x > 70fx {
        a = r/3+32768;
        if a > 32768 { a = a-65536; } // source explicitly normalizes this branch
    } else {
        a = r/4;
        var choose: int = rand(65536)%3; // source WORD modulo3, including its tiny bias
        if $player_x > $self_x {
            if choose == 0 { a = a+32768; }
        } else {
            if choose != 0 { a = a+32768; }
        }
        // Deliberately not normalized before the source fabs tests.
    }
    if $self_y < 112fx {
        if a < 0 { a = -a; }
    } else if $self_y > 144fx {
        if a < 0 { a = -a; }
        a = -a;
    }
    // Native +-pi/2 guard, epsilon 0.05rad; nearest BAM boundaries.
    if a > -16906 && a < -15862 {
        if a < -16384 { a = -16906; } else { a = -15862; }
    } else if a > 15862 && a < 16906 {
        if a < 16384 { a = 15862; } else { a = 16906; }
    }
    card_begin_angle(a as angle);
}

sub card_wait_until(frames: int, until: int) {
    // Same per-frame movement arming as the verified card_wait, but stops at the source cutoff.
    for i in 0..frames {
        if $frame >= until { return; }
        wait(1);
        card_arm_next_step();
    }
}
