const TIME_LIMIT: int = 2222;
const TH18_RICE: int = 480;
const TH18_BIG_BALL2: int = 656;

xformdef RICE_MOTION(omega: angle) {
    offscreen_keep(200);
    set_ang_vel(omega);
    @200 set_accel(0.02fx);
    set_ang_vel(0bam);
    set_accel(0fx);
}
xformdef BALL_MOTION(target: fx) {
    @60 set_accel((target-3fx)/60);
    set_accel(0fx);
}
sub ball_emit(target: fx) {
    sh_reset(1);
    sh_sprite(1, TH18_BIG_BALL2, 3);
    sh_aim(1, 1);
    sh_ring(1, 1);
    sh_count(1, 32, 1);
    sh_angle(1, 0deg, 30deg);
    sh_speed(1, 3fx, 0fx);
    sh_dist(1, -12fx);
    sh_xform(1, BALL_MOTION(target));
    sh_fire(1);
}
async sub ball_wave(target: fx, repeats: int) {
    for i in 0..repeats {
        if $frame >= self_int(1) { return; }
        ball_emit(target);
        if i+1 < repeats { wait(40); }
    }
}
sub rice_config(omega: angle) {
    sh_reset(0);
    sh_sprite(0, TH18_RICE, 10);
    sh_aim(0, 0);
    sh_ring(0, 0);
    sh_count(0, 1, 1);
    sh_speed(0, 1.5fx, 0fx);
    sh_dist(0, -6fx);
    sh_xform(0, RICE_MOTION(omega));
}
sub rice_fan(center: angle, n: int) {
    for i in 0..n {
        var off: int = ((i+1)/2)*3641;
        if n%2 == 0 { off = (2*(i/2)+1)*3641/2; }
        if i%2 != 0 { off = -off; }
        sh_angle(0, center+(off as angle), 0deg);
        sh_fire(0);
    }
}
sub rice_wave(n: int, count: int, interval: int, turn: int, omega: angle) {
    rice_config(omega);
    for j in 0..count {
        if $frame >= self_int(1) { return; }
        rice_fan((-16384-j*turn) as angle, n);
        card_wait(interval);
    }
}
async sub pattern() {
    wait(120);
    set_self_int(1, $frame+2100);
    set_self_int(0, 60);
    set_self_fx(0, 0fx);
    set_self_fx(1, 0fx);
    var rank: int = global(GVAR_RANK);
    var n: int = 3;
    var count: int = 18;
    var interval: int = 9;
    var repeats: int = 1;
    var target: fx = 0.8fx;
    if rank == 1 { n = 7; }
    if rank == 2 { n = 9; count = 22; interval = 7; repeats = 3; target = 1fx; }
    if rank == 3 { n = 11; count = 28; interval = 6; repeats = 5; target = 1.5fx; }
    wait(60);
    loop {
        if $frame >= self_int(1) { return; }
        spawn ball_wave(target, repeats);
        rice_wave(n, count, interval, 4005, 182bam);
        if $frame >= self_int(1) { return; }
        card_move_rand();
        card_wait(10);
        if $frame >= self_int(1) { return; }
        spawn ball_wave(target, repeats);
        rice_wave(n, count, interval, -4005, -182bam);
        if $frame >= self_int(1) { return; }
        card_move_rand();
        card_wait(10);
    }
}
async sub boss_main() {
    set_invuln(120);
    set_hitbox(24fx);
    set_hurtbox(20fx);
    phase_begin(0, pattern, TIME_LIMIT, 2300);
    wait_spell();
    move_vel(0, 0deg, 0fx, EASE_LINEAR);
    loop { wait(1); }
}
sub main() {
    _ = spawn_enemy(0fx, 128fx, 17300, 0, 0, 0, boss_main);
    loop { wait(600); }
}
