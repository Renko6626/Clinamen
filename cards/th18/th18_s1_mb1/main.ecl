// TH18 st01mbs MBoss, MBoss1 and MBoss1_at. The real boss owns the phase.
const TIME_LIMIT: int = 1322;
const BOSS_SPAWN_FRAME: int = 122;
const SOURCE_LIMIT: int = TIME_LIMIT - BOSS_SPAWN_FRAME;
const TH18_RICE: int = 480;

xformdef RICE_MOTION(speed: fx, offset: angle, gain: fx, spin: angle) {
    @30 step_speed(0fx, 30);
    set_angle(at_effect(atan2($player_y-$self_y, $player_x-$self_x)+offset));
    set_speed(speed);
    set_ang_vel(spin);
    @100 set_accel(gain);
    set_ang_vel(0deg);
    set_accel(0fx);
}
sub volley(base: angle, offset: angle, spin: angle, n: int, layers: int, speed: fx) {
    for j in 0..layers {
        var gain: fx = (0.5fx+(j as fx)*0.35fx)/100;
        sh_reset(0);
        sh_sprite(0, TH18_RICE, 14);
        sh_ring(0, 1);
        sh_count(0, n, 1);
        sh_angle(0, base, 0deg);
        sh_speed(0, speed, 0fx);
        sh_dist(0, -4fx*speed);
        sh_xform(0, RICE_MOTION(speed, offset, gain, spin));
        sh_fire(0);
    }
}
async sub pattern() {
    wait(119); // Pattern starts one frame after the boss starts moving.
    var rank: int = global(GVAR_RANK);
    var n: int = 16;
    var layers: int = 4;
    var delay: int = 110;
    var speed: fx = 2.5fx;
    if rank == 1 { layers = 7; }
    if rank == 2 { n = 20; layers = 9; delay = 80; speed = 3.5fx; }
    if rank == 3 { n = 24; layers = 9; delay = 60; speed = 4.5fx; }
    set_self_int(0, 60);
    set_self_fx(0, 0fx);
    set_self_fx(1, 0fx);
    loop {
        if $frame >= self_int(1) { return; }
        volley(90deg, 60deg, (237 as angle), n, layers, speed);
        card_wait(delay);
        if $frame >= self_int(1) { return; }
        volley(aim_player(), -60deg, (-237 as angle), n, layers, speed);
        card_move_rand();
        card_wait(delay);
    }
}
async sub boss() {
    set_hitbox(20fx);
    set_hurtbox(24fx);
    set_self_int(1, $frame + SOURCE_LIMIT);
    move_to(100, 0fx, 128fx, EASE_QUAD_OUT);
    phase_begin(0, pattern, SOURCE_LIMIT, 0);
    wait_spell();
    loop { wait(600); }
}
sub main() {
    wait(BOSS_SPAWN_FRAME);
    _ = spawn_enemy(-192fx, -64fx, 7000, 0, 0, 0, boss);
    loop { wait(600); }
}
