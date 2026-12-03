// TH18 st01bs Boss1; source segment t0 is target pattern start after 120-frame buffer.
const TIME_LIMIT: int = 2222;
const SOURCE_LIMIT: int = 2100;
const TH18_RICE: int = 480;
xformdef MOTION(gain: fx, turn: angle, spin: angle) {
    @30 step_speed(0fx, 30);
    set_angle(at_effect($self_angle + turn));
    set_ang_vel(spin);
    @100 set_accel(gain);
    set_ang_vel(0deg);
    set_accel(0fx);
}
sub group(a: angle, turn: angle, spin: angle, n: int, gainstep: fx, delta: angle, until: int) {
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
        sh_angle(0, a + ((i * (delta as int)) as angle), 0deg);
        sh_speed(0, 2.5fx, 0fx);
        sh_dist(0, -10fx);
        sh_xform(0, MOTION((1.2fx + (i as fx)*gainstep)/100, turn, spin));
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
    var delay: int = 110;
    var gainstep: fx = 0.14fx;
    var delta: angle = 10deg;
    if rank == 1 { n = 16; gainstep = 0.2fx; }
    if rank == 2 { n = 20; gainstep = 0.24fx; delay = 60; }
    if rank == 3 { n = 26; gainstep = 0.26fx; delay = 40; delta = 5deg; }
    card_wait(60);
    loop {
        if $frame >= until { return; }
        group(90deg, 60deg, 237 as angle, n, gainstep, delta, until);
        card_wait(delay);
        if $frame >= until { return; }
        group(aim_player(), -60deg, -237 as angle, n, gainstep, delta, until);
        if $frame >= until { return; }
        card_move_rand();
        card_wait(delay);
    }
}
async sub boss_main() {
    set_invuln(122); // Practice buffer.
    set_hitbox(24fx);
    set_hurtbox(20fx);
    phase_begin(0, pattern, TIME_LIMIT, 2100);
    wait_spell();
    move_vel(0, 0deg, 0fx, EASE_LINEAR);
    loop { wait(1); }
}
sub main() {
    _ = spawn_enemy(0fx, 128fx, 14100, 0, 0, 0, boss_main);
    loop { wait(600); }
}
