const TIME_LIMIT: int = 3125;
const OPENING_BUFFER: int = 120;
const TH15_TALISMAN: int = 528;

// BCirC03Dead: ANIM's -4*initial_velocity displacement is applied at fire.
// Birth animation is omitted. VELTIME(60,4,keep_angle) is collinear here,
// so its (4-1)/60 slope is an along-angle acceleration.
xformdef CROWN_ACCEL {
    @60 set_accel(0.05fx);
    set_accel(0fx);
}

sub death_fan(direction: angle, x: fx, y: fx) {
    var rank: int = global(GVAR_RANK);
    var count: int = 3;
    var spacing: int = 5063; // 0.485403 rad, E/N/L
    if rank == 2 { count = 5; spacing = 3641; } // 0.349066 rad
    if rank == 3 { count = 9; }
    // FINAL_ANGLE is the displacement direction; this single-layer straight
    // flight has the same direction as the live enemy velocity.
    var axis: int = direction as int;
    // etAim(1): fixed fan, source creation order center, negative, positive.
    for i in 0..count {
        var offset: int = ((i + 1) / 2) * spacing;
        if i % 2 != 0 { offset = -offset; }
        var a: angle = (axis + offset) as angle;
        _ = fire(TH15_TALISMAN, 13,
            x - 4fx * cos(a), y - 4fx * sin(a),
            1fx, a, CROWN_ACCEL, none);
    }
    // BI3 += 50 is damage feedback and is omitted by this task's approval.
}

// One three-slot record per recent spawn. Flight exits the enemy bounds
// before age 180 even on the longest diagonal. At most one carrier spawns/frame.
const TRACK_BASE: int = 16;
const TRACK_COUNT: int = 192;

async sub carrier(direction: angle, x: fx, y: fx, track: int) {
    // The spawn frame is staged beyond player-shot reach until this task can
    // set the source protection and move to the launch point.
    move_to(0, x, y, EASE_LINEAR);
    set_invuln(31); // Invulnerability is decremented before collisions.
    set_hurtbox(12fx);
    set_hitbox(8fx);
    set_enemy_flag(ENEMY_NO_BODY, 1);
    move_vel(0, direction, 2fx, EASE_LINEAR);
    wait(30);
    set_enemy_flag(ENEMY_NO_BODY, 0);
    move_speed(120, 10fx, EASE_LINEAR);

    var step: int = 1;
    loop {
        // Motion integrates after ECL, so use the upcoming tween step.
        var speed: fx = 2fx + 8fx * ((step as fx) / 120);
        var next_x: fx = $self_x + speed * cos(direction);
        var next_y: fx = $self_y + speed * sin(direction);
        // Retire silently when the upcoming move would cross the engine's
        // enemy bounds. The observer can then distinguish culling from a kill.
        if next_x < -448fx || next_x >= 449fx || next_y < -256fx || next_y >= 705fx {
            set_global(track, 1);
            return;
        }
        set_global(track + 1, (next_x * 32) as int);
        set_global(track + 2, (next_y * 32) as int);
        wait(1);
        if step < 120 { step = step + 1; }
    }
}

async sub watch_carrier(enemy: int, direction: angle, track: int) {
    while spell_timer() >= 0 && enemy_alive(enemy) == 1 { wait(1); }
    if spell_timer() >= 0 && global(track) == 0 {
        death_fan(direction, (global(track + 1) as fx) / 32,
                             (global(track + 2) as fx) / 32);
    }
}

sub crown_schedule() {
    // BossCard3_at 1612-1643: ONE random F0 sample, then +3.883222
    // before each relative enmCreate. Q8 BAM retains fractional increments.
    var phase: int = (rand(65536) - 32768) * 256;
    var delay: int = 3;
    var rank: int = global(GVAR_RANK);
    if rank == 3 { delay = 1; }
    for e in 0..13000 {
        phase = (phase + 10368890) % 16777216;
        var direction: angle = (phase / 256) as angle;
        var track: int = TRACK_BASE + (e % TRACK_COUNT) * 3;
        set_global(track, 0);
        var enemy: int = spawn_enemy($self_x, -240fx, 100, 0, 0, 0,
            carrier(direction, $self_x, $self_y, track));
        if enemy >= 0 { spawn watch_carrier(enemy, direction, track); }
        // E starts at -1 and is incremented BEFORE creation. The changed
        // wait applies after spawn number 61 / 181, not one spawn earlier.
        if e == 60 { delay = 2; }
        if e == 180 { delay = 1; }
        if rank == 0 { wait(delay * 2); }
        else { wait(delay); }
    }
}

async sub pattern() {
    wait(OPENING_BUFFER);
    // BossCard3 1549-1555: retain four entry-cleanup frames before reset.
    wait(4);
    // Source timer 0. No previous enemies, bullets, async or residual velocity.
    move_to(60, 0fx, 144fx, EASE_QUAD_OUT);
    // moveLimit(0,144,240,64) is inactive throughout this path:
    // x=0, y stays in [128,144], within x=[-120,120], y=[112,176].
    wait(90);
    // Source @BossCard3_at() is SYNCHRONOUS. Its 13000 creations cannot
    // finish inside this 3000-frame phase; the parent's wait(120) is unreachable.
    crown_schedule();
    loop { wait(1000); }
}

async sub boss() {
    // Source HP chain 2500 -> 0, using the ordinary spell HP scale.
    set_invuln(OPENING_BUFFER + 4 + 1);
    set_hitbox(24fx);
    set_hurtbox(20fx);
    // 120 opening + 4 cleanup + 1 pattern dispatch + 3000 source frames.
    spell_begin(0, 50, pattern, TIME_LIMIT, 500000, 0, 0);
    wait_spell();
    loop { wait(600); }
}

sub main() {
    _ = spawn_enemy(0fx, 128fx, 17500, 0, 0, 0, boss);
    while spell_result(0) == 0 { wait(1); }
    // Boss4 is the successor boundary. Both spell outcomes retire survivors.
    kill_all_enemies(KILL_SILENT);
    loop { wait(600); }
}
