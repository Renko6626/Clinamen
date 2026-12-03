// TH18 st02bs Boss2, source reset t0 at card frame 124.
const TIME_LIMIT: int = 2222;
const SOURCE_LIMIT: int = 2100;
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
sub rice_fan(center: angle, n: int, gap: int) {
    for i in 0..n {
        var off: int = ((i+1)/2)*gap;
        if n%2 == 0 { off = (2*(i/2)+1)*gap/2; }
        if i%2 != 0 { off = -off; }
        sh_angle(0, center+(off as angle), 0deg);
        sh_fire(0);
    }
}
sub rice_attack(start: int, turn: int, omega: angle) {
    var rank: int = global(GVAR_RANK);
    var n: int = 13;
    var gap: int = 4551; // 0.436332 radians
    if rank == 0 { n = 8; gap = 4915; }
    if rank == 3 { n = 15; }
    sh_reset(0);
    sh_sprite(0, TH18_RICE, 10);
    sh_aim(0, 0);
    sh_ring(0, 0);
    sh_count(0, 1, 1);
    sh_speed(0, 1.5fx, 0fx);
    sh_dist(0, -6fx);
    sh_xform(0, RICE_MOTION(omega));
    for j in 0..13 {
        if $frame >= self_int(1) { return; }
        rice_fan((start-j*turn) as angle, n, gap);
        card_wait(9);
    }
}
async sub balls() {
    var rank: int = global(GVAR_RANK);
    var n: int = 8;
    var times: int = 1;
    var target: fx = 0.8fx;
    if rank == 1 { n = 10; }
    if rank == 2 { n = 20; times = 3; target = 1fx; }
    if rank == 3 { n = 26; times = 5; target = 1.6fx; }
    sh_reset(2);
    sh_sprite(2, TH18_BIG_BALL2, 3);
    sh_aim(2, 1);
    sh_ring(2, 1);
    sh_count(2, n, 1);
    sh_speed(2, 3fx, 0fx);
    sh_angle(2, 0deg, 30deg);
    sh_dist(2, -12fx);
    sh_xform(2, BALL_MOTION(target));
    for i in 0..times {
        if $frame >= self_int(1) { return; }
        sh_fire(2);
        if i+1 < times { wait(40); }
    }
}
async sub pattern() {
    wait(120);
    set_self_int(1, $frame+SOURCE_LIMIT);
    set_self_int(0, 60);
    set_self_fx(0, 0fx);
    set_self_fx(1, 0fx);
    wait(120);
    loop {
        if $frame >= self_int(1) { return; }
        rice_attack(32768, 4915, 182bam);
        if $frame >= self_int(1) { return; }
        spawn balls();
        card_move_rand();
        card_wait(10);
        if $frame >= self_int(1) { return; }
        rice_attack(0, -4915, -182bam);
        if $frame >= self_int(1) { return; }
        spawn balls();
        card_move_rand();
        card_wait(10);
    }
}
async sub boss_main() {
    set_invuln(240);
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
