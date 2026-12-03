// TH16 v1.00a st05.ecl.txt: ECir00 / ECir00_at（dependency，行 4-41、105-154）。
// 三组环形编队的每个成员：出生抖动回零 -> 60 帧后可体碰 -> 每 60 帧一组自机狙单发。

// etSprite(0, 4, 6) -> 原作 type4/color6；复用的已核 TH16 别名。
const TH16_BALL: int = 416;

// enmCreate("ECir00", ...) 的 150/1000/1：hp=150、score=1000；掉落按训练口径省略。
const ECIR_HP: int = 150;
const ECIR_SCORE: int = 1000;

// 行 995/998/...: circlePos(%A, %B, angle, 64.0f) 后 enmCreate 到 (%C+%A, %D+%B)。
// 父为关卡上下文 (0,0)，相对创建即这些世界坐标。
sub spawn_on_ring(cx: fx, cy: fx, a: angle) {
    spawn_ecir_at(cx + 64fx * cos(a), cy + 64fx * sin(a));
}
sub spawn_center(cx: fx, cy: fx) {
    spawn_ecir_at(cx, cy);
}

// ECir00DeadAttackEt1, source 53–103. Retain the ANIM birth displacement.
async sub ecir00_death_reply(birth_y: fx) {
    move_to(0, $self_x, birth_y, EASE_LINEAR);
    set_invuln(65535);
    set_enemy_flag(ENEMY_NO_BODY, 1);
    var rank: int = global(GVAR_RANK);
    var count: int = 13;
    var speed: fx = 1.2fx;
    if rank == RANK_EASY { count = 5; }
    if rank == RANK_HARD { speed = 1.7fx; }
    if rank == RANK_LUNATIC { speed = 2.2fx; }
    for wave in 0..3 {
        var base: angle = aim_player();
        for i in 0..count {
            var a: angle = base + (i * 65536 / count) as angle;
            _ = fire(480, 6, $self_x - 4fx * speed * cos(a),
                     $self_y - 4fx * speed * sin(a), speed, a, none, none);
        }
        wait(7);
    }
}

// One director scan leaves the firing tasks in their original scheduler order.
// Each entry holds the enemy handle and its last position, at 1/32 px.
const GVAR_DEATH_COUNT: int = 16;
const GVAR_DEATH_FIRST: int = 17;

sub watch_death(enemy: int) {
    if enemy < 0 { return; }
    var index: int = global(GVAR_DEATH_COUNT);
    set_global(GVAR_DEATH_FIRST + 3 * index, enemy + 1);
    set_global(GVAR_DEATH_COUNT, index + 1);
}

sub check_deaths() {
    for i in 0..global(GVAR_DEATH_COUNT) {
        var slot: int = GVAR_DEATH_FIRST + 3 * i;
        var enemy: int = global(slot) - 1;
        if enemy >= 0 {
            if enemy_alive(enemy) != 0 {
                set_global(slot + 1, (enemy_x(enemy) * 32fx) as int);
                set_global(slot + 2, (enemy_y(enemy) * 32fx) as int);
            } else {
                var x: fx = (global(slot + 1) as fx) / 32;
                var y: fx = (global(slot + 2) as fx) / 32;
                if y < 704fx {
                    _ = spawn_enemy(x, -256fx, 10, 0, 0, 0, ecir00_death_reply(y));
                }
                set_global(slot, 0);
            }
        }
    }
}

// 行 22: movePosRel(%RANDF2 * 16, %RANDF2 * 16)。先抽 x 再抽 y，两次独立读取。
sub spawn_ecir_at(px: fx, py: fx) {
    var jx: fx = ((rand(65536) - 32768) as fx / 32768) * 16fx;
    var jy: fx = ((rand(65536) - 32768) as fx / 32768) * 16fx;
    var enemy: int = spawn_enemy(px + jx, -256fx, ECIR_HP, 0, ECIR_SCORE, 0, ecir_body(px, py, py + jy));
    watch_death(enemy);
}

// The spawn frame is off-field, since only the new owner can set immunity.
async sub ecir_body(px: fx, py: fx, birth_y: fx) {
    move_to(0, $self_x, birth_y, EASE_LINEAR);
    set_invuln(60);
    // 行 10-11: setHurtbox(24,24) / setHitbox(16,16)，普通圆形取第一值×0.5。
    set_hurtbox(12fx);
    set_hitbox(8fx);
    // 行 15 flagSet(15)：其中 0x2 为禁体碰；0x4/0x8 屏外回收豁免在本段不可达。
    set_enemy_flag(ENEMY_NO_BODY, 1);
    // 行 23: movePosRelTime(60, 1, 0, 0)，mode1=t²；从抖动位置回到 (px,py)。
    move_to(60, px, py, EASE_QUAD_IN);
    wait(60);
    // 行 27 flagClear(15)
    set_enemy_flag(ENEMY_NO_BODY, 0);
    // 行 30: @ECir00_at() async
    spawn ecir_at();
    wait(60);
    // 行 32-34: getAngle(...,FINAL,(0,191)) -> moveVel(angle, 0) -> moveSpeedTime(120, 0, 1.0)
    move_angle(0, atan2(191fx - $self_y, 0fx - $self_x), EASE_LINEAR);
    move_speed(120, 1fx, EASE_LINEAR);
    // 行 36-39: 无限等待，敌保持存活。
    loop { wait(1000); }
}

async sub ecir_at() {
    wait(10);
    // 行 116-121 / 127 / 141-149：速度、散布、发数、间隔的难度分支。
    var rank: int = global(GVAR_RANK);
    var spd: fx = 1fx;
    var spread: angle = 1deg;
    var interval: int = 120;
    var shots: int = 1;
    if rank == RANK_NORMAL { spd = 2fx; spread = 10deg; shots = 2; }
    if rank == RANK_HARD { spd = 2.5fx; spread = 20deg; interval = 30; shots = 4; }
    if rank == RANK_LUNATIC { spd = 3fx; spread = 30deg; interval = 10; shots = 20; }
    for i in 0..shots {
        // 行 129-139: ANGLE_PLAYER + RANDF2*spread，每发抽一次。
        var u: fx = (rand(65536) - 32768) as fx / 32768;
        var off: int = (u * (spread as int)) as int;
        var a: angle = aim_player() + (off as angle);
        // 行 124 EX type2 ANIM a=1：出生位移 position -= 4*velocity。
        var bx: fx = $self_x - 4fx * spd * cos(a);
        var by: fx = $self_y - 4fx * spd * sin(a);
        _ = fire(TH16_BALL, 6, bx, by, spd, a, none, none);
        wait(interval);
    }
}
