// TH17 v1.00b Extra ordinary route, MainSub07 + MainSub07b.
//   entry  : st07.ecl.txt:1132-1176 MainSub07, 1178-1221 MainSub07b
//   enemy  : st07.ecl.txt:90-106  Cir02
//   firing : st07.ecl.txt:108-129 Cir02_at
// Item drops / animal spirits are omitted per the approved TH17 scope; the real
// Cir02 enemies, their movement, firing, HP and hurt/body boxes are kept.

const TIME_LIMIT: int = 2020;        // 120 opening buffer + 1900 native (1400 formation + 500 tail)
const ORIGINAL_TIME_LIMIT: int = 1900; // MainSub07's 1400 plus MainLatter's trailing wait(500)
const OPENING_BUFFER: int = 120;

const ENEMY_HP: int = 320;           // enmCreate(..., 320, 1000, item)
const ENEMY_SCORE: int = 1000;
const TH17_RICE: int = 480;          // bullet-types row: source type 8, color 2

// Cir02_at: wait(20), one etNew(0) block, then $A=60 do-while iterations of
// etAngle(%RANDRAD,0) + etOn(0) + wait(15).
// etAim(0,1) is the fixed-direction fan and etCount(0,1,1) is a single lane, so
// each shot is one rice bullet at a fresh random full-circle angle, speed 0.9.
// etEx(0,0,2,1,...) is ANIM a=1: keep only the 4*speed backward birth offset
// along the real shot angle (other birth-animation parts omitted by scope).
async sub cir02_at() {
    wait(20);
    sh_reset(0);
    sh_sprite(0, TH17_RICE, 2);
    sh_aim(0, 0);                 // etAim(0,1): no player angle added
    sh_ring(0, 0);
    sh_count(0, 1, 1);
    sh_speed(0, 0.9fx, 0fx);      // etSpeed(0, 0.9, 1.0); M=1 uses s0 only
    sh_dist(0, 0fx - 4fx * 0.9fx);
    for i in 0..60 {
        sh_angle(0, (rand(65536) - 32768) as angle, 0deg); // etAngle(0,%RANDRAD,0)
        sh_fire(0);               // etOn(0)
        wait(15);
    }
}

// Cir02: setHurtbox(28,28) square -> half side 14; setHitbox(16,16) -> 8.
// moveVel(2.7488935 + RANDF2*0.17453292, 1.0) = 157.5deg +-10deg, speed 1.
// enmCreateM mirror reflects the entity's own velocity direction (180deg - dir)
// while x = -224.  The source main task never returns; the enemy is removed by
// leaving the field and its firing task dies with it.
async sub cir02(mirror: int) {
    set_hurtbox(14fx);
    set_hitbox(8fx);
    var u: fx = ((rand(65536) - 32768) as fx) / 32768;  // %RANDF2 in [-1,1)
    var dir: angle = (28672 + ((u * 1820fx) as int)) as angle; // 157.5deg +-10deg
    if mirror == 1 { dir = (32768 - (dir as int)) as angle; }
    move_vel(0, dir, 1fx, EASE_LINEAR);
    spawn cir02_at();             // @Cir02_at() async
    wait(60);
    loop { wait(1000); }          // Cir02_344/Cir02_364
}

// enmCreate("Cir02", +-224, 32 + RANDF2*64, 320, 1000, item).
sub spawn_one(x: fx, mirror: int) {
    var y: fx = 32fx + ((rand(65536) - 32768) as fx) / 512fx; // 32 + RANDF2*64
    _ = spawn_enemy(x, y, ENEMY_HP, 0, ENEMY_SCORE, 0, cir02(mirror));
}

// One 20-spawn group: create then wait(14), including after the last creation.
sub row(x: fx, mirror: int) {
    for i in 0..20 {
        spawn_one(x, mirror);
        wait(14);
    }
}

// MainSub07: five 20-groups; one extra enemy is created immediately after each
// inter-group wait, in the same frame as the next group's first enemy.  The last
// group has no trailing extra (source returns after its wait).
sub side_right() {
    row(224fx, 0);
    spawn_one(224fx, 0);
    row(224fx, 0);
    spawn_one(224fx, 0);
    row(224fx, 0);
    spawn_one(224fx, 0);
    row(224fx, 0);
    spawn_one(224fx, 0);
    row(224fx, 0);
}

// MainSub07b: the M-mirrored left column, started async so its first task run
// (and therefore its first spawn) lands one frame after the right column's.
async sub side_left() {
    row(-224fx, 1);
    spawn_one(-224fx, 1);
    row(-224fx, 1);
    spawn_one(-224fx, 1);
    row(-224fx, 1);
    spawn_one(-224fx, 1);
    row(-224fx, 1);
    spawn_one(-224fx, 1);
    row(-224fx, 1);
}

async sub pattern() {
    wait(OPENING_BUFFER);
    spawn side_left();            // @MainSub07b() async
    side_right();                 // @MainSub07()
}

// Invulnerable, no-body director: carries the segment timer and does not fire.
async sub control() {
    set_invuln(65535);
    set_enemy_flag(ENEMY_NO_BODY, 1);
    phase_begin(0, pattern, TIME_LIMIT, 0);
    wait_spell();
    loop { wait(1); }
}

sub main() {
    if global(GVAR_RANK) == RANK_EXTRA {
        _ = spawn_enemy(0fx, 0fx, 1000, 0, 0, 0, control);
    }
    loop { wait(600); }
}
