// TH18 v1.00a BossCard3 moveRand(50,0,0.8) and moveLimit(0,128,200,64).
// Same recipe as the checked Stage01 moveRand helper, with speed 0.8 and
// x limit [-100,100], y limit [96,160]; direction inner region is width/4,
// so x thresholds are +/-50 (y keeps 112/144).
// Boss int slot0 = next movement step; fx0/fx1 = chosen unit direction.

sub card_arm_next_step() {
    var k: int = self_int(0)+1;
    set_self_int(0, k);
    var speed: fx = 0fx;
    if k < 50 { speed = 0.8fx*((50-k) as fx)/50fx; }
    var nx: fx = $self_x+self_fx(0)*speed;
    var ny: fx = $self_y+self_fx(1)*speed;
    if nx < -100fx { nx = -100fx; }
    if nx > 100fx { nx = 100fx; }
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
    var r: int = rand(65536)-32768;
    var a: int = 0;
    if $self_x < -50fx {
        a = r/3;
    } else if $self_x > 50fx {
        a = r/3+32768;
        if a > 32768 { a = a-65536; }
    } else {
        a = r/4;
        var choose: int = rand(65536)%3;
        if $player_x > $self_x {
            if choose == 0 { a = a+32768; }
        } else {
            if choose != 0 { a = a+32768; }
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
    card_begin_angle(a as angle);
    for i in 0..50 {
        wait(1);
        card_arm_next_step();
    }
}
