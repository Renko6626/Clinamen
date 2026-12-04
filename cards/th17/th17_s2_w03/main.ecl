// TH17 v1.00b Stage 2, MainSub02 / MainSub02b (st02.ecl.txt:972-1056).
// Source entry: MainFront:860 reads player x, x>=0 -> MainSub02 (left first),
// x<0 -> MainSub02b (right first). Both formations are mutually exclusive.

const TIME_LIMIT: int = 1600;
const OPENING_BUFFER: int = 120;

const GIRL_HP: int = 200;
const GIRL_SCORE: int = 1000;
const SIDE_X: fx = 224fx;

const RICE_COLOR: int = 6;

// One GirlA01 main task; mirror = 1 reproduces enmCreateM (x-flipped motion).
// GirlA01 source: st02.ecl.txt:58-72.
async sub girl_main(mirror: int) {
    set_hurtbox(12fx);              // source setHurtbox(24,24): square half-side
    set_hitbox(8fx);                // source setHitbox(16,16): square half-side
    if mirror == 0 {
        move_vel(0, 0deg, 1fx, EASE_LINEAR);                 // moveVel(0, 1)
        wait(30);
        move_vel(120, 45deg, 2.5fx, EASE_QUAD_IN);           // moveVelTime(120,1,pi/4,2.5)
    } else {
        move_vel(0, 180deg, 1fx, EASE_LINEAR);
        wait(30);
        move_vel(120, 135deg, 2.5fx, EASE_QUAD_IN);
    }
    girl_attack();
    // GirlA01_216/GirlA01_236: hold position forever until killed or cleared.
    loop { wait(1000); }
}

// GirlA01_at source: st02.ecl.txt:74-104.
sub girl_attack() {
    wait(60 + rand(60));            // wait(60 + ($RAND % 60))
    var rank: int = global(GVAR_RANK);
    var count: int = 1;             // diffI($A, 1, 1, 3, 100)
    if rank == 2 { count = 3; }
    if rank == 3 { count = 100; }
    var spd: fx = 1.5fx;            // etSpeed first slot: E/N 1.5, H 2.6, L 4.0
    if rank == 2 { spd = 2.6fx; }
    if rank == 3 { spd = 4.0fx; }
    var i: int = 0;
    while i < count {
        // Source OR evaluates both operands, so the 1/3 draw happens every round.
        var gate: int = rand(3);
        if rank >= 1 || gate == 0 {
            var a: angle = aim_player();     // etAim mode 0, N=1, alpha=0
            // EX type 2 (ANIM a=1) keeps the four-frame velocity rewind.
            _ = fire(TH17_RICE, RICE_COLOR,
                     $self_x - 4fx * spd * cos(a),
                     $self_y - 4fx * spd * sin(a),
                     spd, a, none, none);
        }
        wait(30);                   // GirlA01_at_696
        i = i + 1;
    }
}

// y = 48 + signed_random * 64, drawn independently per enemy creation.
sub spawn_girl(side: int, mirror: int) {
    var r: int = rand(65536);
    var y: fx = 48fx + (((r - 32768) as fx) / 32768) * 64fx;
    var x: fx = -SIDE_X;
    if side > 0 { x = SIDE_X; }
    _ = spawn_enemy(x, y, GIRL_HP, 0, GIRL_SCORE, 0, girl_main(mirror));
}

// Six Red/Blue pairs at one side, 15 frames apart, then the source's 30-frame gap.
sub first_batch(side: int, mirror: int) {
    for i in 0..6 {
        spawn_girl(side, mirror);
        wait(15);
        spawn_girl(side, mirror);
        wait(15);
    }
    wait(30);
}

// MainSub02c1 source: st02.ecl.txt:1028-1041, async right-side ten.
async sub sub02c1() {
    for i in 0..5 {
        spawn_girl(1, 1);
        wait(20);
        spawn_girl(1, 1);
        wait(20);
    }
}

// MainSub02c2 source: st02.ecl.txt:1043-1056, synchronous left-side ten.
sub sub02c2() {
    for i in 0..5 {
        spawn_girl(-1, 0);
        wait(20);
        spawn_girl(-1, 0);
        wait(20);
    }
}

// MainSub02 source: st02.ecl.txt:972-998 (left 6 pairs, right 6 pairs, then c1 async + c2 sync).
sub sub02_main_a() {
    first_batch(-1, 0);
    first_batch(1, 1);
    spawn sub02c1();
    sub02c2();
}

// MainSub02b source: st02.ecl.txt:1000-1026 (right 6 pairs, left 6 pairs, then c1 async + c2 sync).
sub sub02_main_b() {
    first_batch(1, 1);
    first_batch(-1, 0);
    spawn sub02c1();
    sub02c2();
}

// Formation select happens at first spawn, mirroring MainFront:860.
async sub pattern() {
    wait(OPENING_BUFFER);
    if $player_x >= 0fx {
        sub02_main_a();
    } else {
        sub02_main_b();
    }
}

// Director: independent, invulnerable, no body; segment ends on the practice timer only.
async sub control() {
    set_invuln(65535);
    set_enemy_flag(ENEMY_NO_BODY, 1);
    phase_begin(0, pattern, TIME_LIMIT, 0);
    wait_spell();
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0fx, 0fx, 1000, 0, 0, 0, control);
    loop { wait(600); }
}
