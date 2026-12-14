const TIME_LIMIT: int = 1088;
const OPENING_BUFFER: int = 120;
const DIVE_FRAMES: int = 60;
const TH06_PELLET: int = 192;
const PELLET_SPEED: fx = 2.15fx;
const FAN_HALF_ANGLE: angle = 512bam;

async sub fairy(mirror: int) {
    // Sub3 92, 96: the 24x24 source hurtbox and the 60-frame dive.
    set_hurtbox(12fx);
    set_hitbox(8fx);
    move_to(DIVE_FRAMES, $self_x, $self_y + 168fx, EASE_QUAD_OUT);
    wait(DIVE_FRAMES);

    // Sub3 98–100: independent direction and speed draws; only dx mirrors.
    var direction: angle = 3413bam + (rand(1366) as angle);
    var speed: fx = 1.7fx + 0.8fx * ((rand(32768) as fx) / 32768);
    move_vel_xy(0, cos(direction) * speed * mirror, sin(direction) * speed, EASE_LINEAR);

    // The straight dive has already entered the field. Retire when the
    // entire 32x32 sprite leaves it, or at Sub3's +2000 delete.
    for elapsed in 0..2000 {
        if $self_x < -208fx || $self_x > 208fx || $self_y < -16fx || $self_y > 464fx {
            return;
        }
        wait(1);
    }
}

sub fire_pellet(x: fx, y: fx, direction: angle) {
    // -4v + 16 * 0.4v = +2.4v before the first normal integration.
    var advance: fx = 2.4fx * PELLET_SPEED;
    _ = fire(TH06_PELLET, 6, x + cos(direction) * advance,
             y + sin(direction) * advance, PELLET_SPEED, direction, none, none);
}

async sub lunatic_fan(enemy: int) {
    // Starts alongside the enemy task, after the common spawn delay.
    wait(DIVE_FRAMES);
    if enemy_alive(enemy) == 0 {
        return;
    }
    var x: fx = enemy_x(enemy);
    var y: fx = enemy_y(enemy);
    var aim: angle = atan2($player_y - y, $player_x - x);
    // Sub3 101: after lock the birth motion belongs to the bullets.
    wait(15);
    fire_pellet(x, y, aim + FAN_HALF_ANGLE);
    fire_pellet(x, y, aim - FAN_HALF_ANGLE);
}

sub spawn_fairy(x: fx, y: fx, mirror: int) {
    var enemy: int = spawn_enemy(x, y, 10, 0, 500, 0, fairy(mirror));
    if global(GVAR_RANK) == RANK_LUNATIC && enemy != -1 {
        spawn lunatic_fan(enemy);
    }
}

sub formation(side: int) {
    // Timeline0 coordinates already centered; side sets the actual spawn
    // column, while -side gives the independent horizontal motion sign.
    spawn_fairy(142fx * side, -16fx, -side);
    wait(8);
    spawn_fairy(102fx * side, -16fx, -side);
    wait(8);
    spawn_fairy(152fx * side, -32fx, -side);
    wait(8);
    spawn_fairy(112fx * side, -32fx, -side);
    wait(8);
    spawn_fairy(162fx * side, -48fx, -side);
    wait(8);
    spawn_fairy(122fx * side, -48fx, -side);
}

async sub pattern() {
    wait(OPENING_BUFFER);
    // Timeline0 1935–2030, source group starts at 600/672/776/848/
    // 952/1024/1096/1168. Each formation spans 40 frames.
    formation(1);
    wait(32);
    formation(1);
    wait(64);
    formation(-1);
    wait(32);
    formation(-1);
    wait(64);
    formation(1);
    wait(32);
    formation(1);
    wait(32);
    formation(-1);
    wait(32);
    formation(-1);
}

async sub director() {
    set_invuln(65535);
    set_enemy_flag(ENEMY_NO_BODY, 1);
    phase_begin(0, pattern, TIME_LIMIT, 0);
    wait_spell();
    loop { wait(600); }
}

sub main() {
    _ = spawn_enemy(0fx, 0fx, 1000, 0, 0, 0, director);
    loop { wait(600); }
}
