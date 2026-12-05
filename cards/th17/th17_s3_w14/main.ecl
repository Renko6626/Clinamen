// TH17 v1.00b Stage 3 MainSub09 (st03.ecl.txt:1227-1246) + GirlD02 (678-701)
// + GirlD02_at (703-752). Card t0 = main spawn; source MainSub09 entry = card 120
// (opening buffer added once). Source segment 100 + 300*2 + 60 = 760 frames from entry,
// after which main does enmKillAll; TIME_LIMIT adds the buffer once.
const TIME_LIMIT: int = 880;
const OPENING_BUFFER: int = 120;

const TH17_PELLET: int = 352;    // SHOOT_DATA type 0 / color 13
const TH17_BIG_BALL: int = 640;  // etSprite(0, 18, 6)

// Mother bullet of GirlD02_at (records 0-5, then etExSet record 8):
// 0 ANIM a=1 (birth retreat 4*2.0px, folded into sh_dist), 1 WAIT 10,
// 2 SHOOT mode5 with b=8, c=2 ways, d=1 layer, r=-999999 (current angle),
// s=pi, m=n=1: fixed half-lane ring -> alpha+pi/2, alpha+3pi/2, child speed 1,
// 3 SHOOT_DATA type0/color13 c=0 (keep parent), 4 WAIT 40/20/20/18,
// 5 GOTO index 2 with b=-999999 (unconditional). Records 6-7 stay empty.
// Children copy from record 8 = ANIM a=1 only, folded into their birth position.
// Engine bullet tasks start one frame after birth, so the first pair is at
// birth+11 instead of the source's birth+10.
async sub mother() {
    var rank: int = global(GVAR_RANK);
    var after: int = 20;
    if rank == 0 { after = 40; }
    if rank == 3 { after = 18; }
    wait(10);
    loop {
        var a: angle = $self_angle;
        var a0: angle = a + 90deg;    // mode5 i=0: alpha + pi/2
        var a1: angle = a + 270deg;   // mode5 i=1: alpha + 3pi/2
        _ = fire(TH17_PELLET, 13, $self_x - 4fx * cos(a0), $self_y - 4fx * sin(a0),
                 1fx, a0, none, none);
        _ = fire(TH17_PELLET, 13, $self_x - 4fx * cos(a1), $self_y - 4fx * sin(a1),
                 1fx, a1, none, none);
        wait(after);
    }
}

// GirlD02_at (703-752). Emitter configured once: etAim(0,3) fixed ring,
// etSprite(0,18,6), etCount E/N/H/L = 2/4/6/8 x 1 layer, etAngle base 3deg
// (per-layer only, unused at M=1), etSpeed first endpoint 2.0 (the 1.5 last
// endpoint is unused at M=1). %A starts 1.963495 rad (112.5deg), +0.785398 rad
// per round; Lunatic additionally adds %RANDF2 * 0.17453292 rad (10deg).
// etOn every 90 frames; the first of 10 rounds is at +60. The card window ends
// before the tail rounds and a real clear truncates them earlier.
async sub girl_gun() {
    var rank: int = global(GVAR_RANK);
    var n: int = 2;
    if rank == 1 { n = 4; }
    if rank == 2 { n = 6; }
    if rank == 3 { n = 8; }
    sh_reset(0);
    sh_sprite(0, TH17_BIG_BALL, 6);   // etSprite(0,18,6)
    sh_ring(0, 1);                    // etAim(0,3): fixed full ring
    sh_aim(0, 0);
    sh_count(0, n, 1);                // etCount(0,N,1)
    sh_speed(0, 2fx, 0fx);            // etSpeed(0,2.0,1.5), M=1 -> first only
    sh_dist(0, -8fx);                 // ANIM a=1: position -= 4 * 2.0
    sh_task(0, mother);
    wait(60);
    var a: angle = 112.5deg;          // %A = 1.963495
    for i in 0..10 {
        sh_angle(0, a, 3deg);         // etAngle(0,%A,0.05235988), step unused at M=1
        sh_fire(0);
        a = a + 45deg;                // %A += 0.785398
        if rank == 3 {                // !L %A += %RANDF2 * 10deg
            var off: int = ((rand(65536) - 32768) * 1820) / 32768;
            a = a + (off as angle);
        }
        wait(90);
    }
}

// GirlD02 (678-701). No source setInvuln -> damageable right after spawn.
// Source tail after wait(600) is moveSpeedTime(120,1,-2.3) at source t850; the
// segment clears at t760, so that reversal is never reached and is not run here.
async sub girl_main() {
    set_hurtbox(16fx);                          // setHurtbox(32,32): square half-side
    set_hitbox(12fx);                           // setHitbox(24,24)
    move_vel(0, 90deg, 3fx, EASE_LINEAR);       // moveVel(pi/2, 3.0)
    move_vel(60, 90deg, 0fx, EASE_QUAD_IN);     // moveVelTime(60, 1, pi/2, 0)
    spawn girl_gun();                           // @GirlD02_at() async
    wait(250);
    move_speed(120, 0.15fx, EASE_QUAD_IN);      // moveSpeedTime(120, 1, 0.15)
    wait(600);
    loop { wait(1000); }
}

// MainSub09 (1227-1246). Initial girl HP3000 at (0,-24); after 100 frames,
// 300 checks every 2 frames. A refill GirlD02 is created (x = %RANDF2*64,
// y=-24) only while no attack enemy of this segment remains; refill HP starts
// at 3000 and grows by 500 after each actual creation. The control director is
// not counted; only the girl handles tracked here release the condition.
async sub pattern() {
    wait(OPENING_BUFFER);
    var guard: int = spawn_enemy(0fx, -24fx, 3000, 0, 1000, 0, girl_main);
    wait(100);
    var hp: int = 3000;              // $A
    for i in 0..300 {                // $B = 300
        if enemy_alive(guard) == 0 {
            var r: int = rand(65536) - 32768;              // %RANDF2 * 32768
            var rx: fx = (r as fx) / 512fx;                // * _f(64) / 32768
            guard = spawn_enemy(rx, -24fx, hp, 0, 1000, 0, girl_main);
            hp = hp + 500;
        }
        wait(2);
    }
    wait(60);
}

async sub controller() {
    set_invuln(65535);
    set_enemy_flag(ENEMY_NO_BODY, 1);
    phase_begin(0, pattern, TIME_LIMIT, 0);
    wait_spell();
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0fx, 0fx, 1000, 0, 0, 0, controller);
    loop { wait(600); }
}
