// TH17 v1.00b Stage 5 BossCard3 (spell 52), source st05bs.ecl.txt:1000-1270.
// Card clock = 120-frame practice buffer + source 2700; source t=0 lands at card t=120.
// Wall-clock anchors use the prepared source analysis: creation gap 45/30/30/30,
// group gap 100, four-group cycle 1120.

const TIME_LIMIT: int = 2820;
const OPENING_BUFFER: int = 120;
const SPELL_ID: int = 52;

const TH17_ARROWHEAD: int = 544; // source bullet type 12
const TH17_ARROW: int = 848;     // source bullet type 31

const BOSS_HP: int = 16100;      // 2300 displayed x7 (st05bs:1030-1032)
const CAVALRY_SCORE: int = 10;

// Source etEx type 4 on BossCard3_at: a=300 downward (pi/2) vector accel r.
xformdef DOWN_ACCEL(ay: fx) {
    set_gravity(0fx, ay);
    wait(300);
    set_gravity(0fx, 0fx);
}

// Source BossCard3_at2: WAIT 20 then VELTIME 30 down to scalar speed 1.
xformdef RING_SLOW {
    wait(20);
    step_speed(1fx, 30);
}

// BossCard3_at fan: fixed direction -pi/2, per-shot RANDF2*1deg, 50deg between
// ways, speed 1, ANIM four-frame reverse (position -= 4*velocity).
sub fire_fan(n: int, r: fx) {
    var i: int = 0;
    var base: int = -16384 + (rand(365) - 182);
    var delta: int = 9102; // 50deg in BAM
    var half: int = ((n - 1) * delta) / 2;
    while i < n {
        var a: angle = (base + i * delta - half) as angle;
        var px: fx = $self_x - 4fx * cos(a);
        var py: fx = $self_y - 4fx * sin(a);
        _ = fire(TH17_ARROWHEAD, 13, px, py, 1fx, a, DOWN_ACCEL(r), none);
        i = i + 1;
    }
}

// Source BossCard3_AtEt: HP 1500/1700/1800/1800 (not x7), 30x30 hurtbox,
// 48x48 body, velocity 0 -> 7 down over 400 frames, first shot after 80.
async sub cavalry() {
    set_hurtbox(15fx);
    set_hitbox(24fx);
    move_vel(0, 90deg, 0fx, EASE_LINEAR);   // moveVel(pi/2, 0): pin angle down before speeding up
    move_vel(400, 90deg, 7fx, EASE_QUAD_IN); // moveVelTime(400, 1, pi/2, 7)
    var r: fx = 0.01fx;
    if global(GVAR_RANK) >= RANK_HARD { r = 0.012fx; }
    var j: int = 5;
    var n1: int = 2;
    var k: int = 0;
    var n2: int = 2;
    var rank: int = global(GVAR_RANK);
    if rank == RANK_NORMAL { j = 10; }
    if rank == RANK_HARD { n1 = 4; k = 5; }
    if rank == RANK_LUNATIC { n1 = 4; k = 5; n2 = 4; }
    wait(80);
    loop {
        var t: int = 0;
        while t < j {
            fire_fan(n1, r);
            wait(3);
            t = t + 1;
        }
        t = 0;
        while t < k {
            fire_fan(n2, r);
            wait(3);
            t = t + 1;
        }
        wait(50);
    }
}

sub spawn_cavalry(x: fx, hp: int) {
    _ = spawn_enemy(x, 40fx, hp, 0, CAVALRY_SCORE, 0, cavalry);
}

// Source BossCard3_1492..3088: four groups per cycle, B=4/6/6/6,
// spacing 340/(B-1), groups at -170..170, random, 170..-170, random.
sub formation() {
    var b: int = 6;
    var gap: int = 30;
    var hp: int = 1800;
    var rank: int = global(GVAR_RANK);
    if rank == RANK_EASY { b = 4; gap = 45; hp = 1500; }
    if rank == RANK_NORMAL { hp = 1700; }
    var spacing: fx = 340fx / (b - 1);
    var c: fx = 0fx;
    var i: int = 0;
    loop {
        c = -170fx;
        i = 0;
        while i < b {
            spawn_cavalry(c, hp);
            c = c + spacing;
            wait(gap);
            i = i + 1;
        }
        wait(100);
        i = 0;
        while i < b {
            var rx: fx = ((rand(32001) - 16000) as fx) / 100fx;
            spawn_cavalry(rx, hp);
            wait(gap);
            i = i + 1;
        }
        wait(100);
        c = 170fx;
        i = 0;
        while i < b {
            spawn_cavalry(c, hp);
            c = c - spacing;
            wait(gap);
            i = i + 1;
        }
        wait(100);
        i = 0;
        while i < b {
            var rx2: fx = ((rand(32001) - 16000) as fx) / 100fx;
            spawn_cavalry(rx2, hp);
            wait(gap);
            i = i + 1;
        }
        wait(100);
    }
}

// Source BossCard3_at2: first ring at source t320, then 200/100/100/100.
async sub boss_ring() {
    wait(200);
    var n: int = 60;
    var gap: int = 100;
    var rank: int = global(GVAR_RANK);
    if rank == RANK_EASY { n = 15; gap = 200; }
    if rank == RANK_NORMAL { n = 40; }
    loop {
        var alpha: int = rand(65536);
        var i: int = 0;
        while i < n {
            var a: angle = (alpha + (i * 65536) / n) as angle;
            var px: fx = $self_x - 12fx * cos(a);
            var py: fx = $self_y - 12fx * sin(a);
            _ = fire(TH17_ARROW, 2, px, py, 3fx, a, RING_SLOW, none);
            i = i + 1;
        }
        wait(gap);
    }
}

async sub boss_pattern() {
    wait(OPENING_BUFFER);
    wait(120); // source 60+60 intro before source t120
    spawn boss_ring();
    formation();
}

// Real boss carries the segment. Source entry is (0,128); the 60-frame mode-4
// move and moveLimit are static here (no later boss movement).
async sub boss_main() {
    set_hurtbox(20fx);
    set_hitbox(24fx);
    set_invuln(120);
    spell_begin(0, SPELL_ID, boss_pattern, TIME_LIMIT, 0, 0, 0);
    wait(120);
    move_to(60, 0fx, 128fx, EASE_QUAD_OUT);
    wait_spell();
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0fx, 128fx, BOSS_HP, 0, 0, 0, boss_main);
    loop { wait(60); }
}
