// TH18 v1.00a st01bs Boss2, local source 0 = card frame 124.
const TIME_LIMIT: int = 2222;
const SOURCE_LIMIT: int = 2100;
const TH18_RICE: int = 480;
xformdef MOTION(gain: fx, turn_angle: angle, angular: angle) {
    @30 step_speed(0fx, 30);
    turn(turn_angle);
    set_ang_vel(angular);
    @100 set_accel(gain);
    set_accel(0fx);
    set_ang_vel(0deg);
}
sub group(a: angle, turn_angle: angle, angular: angle, n: int, inc: fx, until: int) {
    for i in 0..7 {
        if $frame >= until { return; }
        var color: int = 2;
        if i == 0 { color = 4; }
        if i == 1 { color = 6; }
        if i == 2 { color = 8; }
        if i == 3 { color = 11; }
        if i == 4 { color = 13; }
        if i == 5 { color = 14; }
        sh_reset(0);
        sh_sprite(0, TH18_RICE, color);
        sh_ring(0, 1);
        sh_count(0, n, 1);
        sh_angle(0, a+((i*1820) as angle), 0deg);
        sh_speed(0, 2.5fx, 0fx);
        sh_dist(0, -10fx);
        sh_xform(0, MOTION((1.2fx+(i as fx)*inc)/100, turn_angle, angular));
        sh_fire(0);
        if i < 6 { card_wait(3); }
    }
}
async sub pattern() {
    wait(120);
    var until: int = $frame+SOURCE_LIMIT;
    set_self_int(1, until);
    set_self_int(0, 60);
    set_self_fx(0, 0fx);
    set_self_fx(1, 0fx);
    var rank: int = global(GVAR_RANK);
    var n: int = 8;
    var inc: fx = 0.2fx;
    var pause: int = 180;
    if rank == 1 { n = 16; }
    if rank == 2 { n = 20; inc = 0.24fx; pause = 100; }
    if rank == 3 { n = 28; inc = 0.28fx; pause = 100; }
    wait(180);
    loop {
        if $frame >= until { return; }
        group(90deg, 60deg, 237 as angle, n, inc, until);
        if $frame >= until { return; }
        group(aim_player(), -60deg, -237 as angle, n, inc, until);
        if $frame >= until { return; }
        card_move_rand();
        card_wait(pause);
    }
}
async sub boss_main() {
    set_invuln(242); // Practice buffer and Boss2 entry protection.
    set_hitbox(24fx);
    set_hurtbox(20fx);
    phase_begin(0, pattern, TIME_LIMIT, 2200);
    wait_spell();
    move_vel(0, 0deg, 0fx, EASE_LINEAR);
    loop { wait(1); }
}
sub main() {
    _ = spawn_enemy(0fx, 128fx, 14200, 0, 0, 0, boss_main);
    loop { wait(600); }
}
