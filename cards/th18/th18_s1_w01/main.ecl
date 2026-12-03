// TH18 v1.00a st01::MainSub00 (s:1430-1473) with Cir00m/p (s:163-184)
// -> Cir00func (s:135-161) -> async Cir00_at (s:27-57).
// Original coordinates once the Cir task starts. The control enemy at (0,0)
// owns the segment and has body collision off; the 20 real enemies keep the source
// hurtbox/body box and the source 90-frame no-body window.
const TIME_LIMIT: int = 1000;      // 120 opening buffer + ~880 local tail estimate
const SOURCE_LIMIT: int = 880;     // no source timer; local estimate of wave + tail
const OPENING_BUFFER: int = 120;
const TH18_BALL2: int = 432;       // etSprite type 5 Ball2, color kept from source

// s:27-57 Cir00_at. etCountD 1/1/1 + 1 layer all ranks; etSpeedD first group is the
// per-rank initial speed (E1.0/N1.3/H3.0/L4.0), second group unused at M=1.
// s:48-54 diffI round count E0/N1/H7/L10; first fire coincides with configuration.
async sub cir_shot() {
    var rank: int = global(GVAR_RANK);
    var w: int = 30 + rand(200);            // s:31/33/37 E/N/LO wait
    if rank == 2 { w = 10 + rand(60); }     // s:35 H wait
    wait(w);
    var speed: fx = 1.0fx;
    if rank == 1 { speed = 1.3fx; }
    if rank == 2 { speed = 3.0fx; }
    if rank == 3 { speed = 4.0fx; }
    var n: int = 0;
    if rank == 1 { n = 1; }
    if rank == 2 { n = 7; }
    if rank == 3 { n = 10; }
    sh_reset(0);
    sh_sprite(0, TH18_BALL2, 4);            // s:42 etSprite(0,5,4)
    sh_aim(0, 1);                           // s:41 etAim(0,0) aimed fan
    sh_ring(0, 0);                          // fan, N=1 = one aimed shot
    sh_count(0, 1, 1);                      // s:43 etCountD(...1...)
    sh_angle(0, 0deg, 0deg);                // s:44 etAngle(0,0,0)
    sh_speed(0, speed, 0fx);                // s:45 etSpeedD
    // s:47 etEx type2 = birth ANIM, omitted by the approved birth-stage policy.
    for i in 0..n {
        sh_fire(0);                         // s:51 etOn(0)
        wait(10);                           // s:52 wait(10)
    }
}

// s:135-161 Cir00func. s:163-184 Cir00m/p differ only in reward drops/ANIM sprite,
// both call this same body. f0 is the inherited parent F0 snapshot; F1 is 300.
async sub cir_main(x: fx, y: fx, f0: fx) {
    move_to(0, x, y, EASE_LINEAR);
    set_invuln(91);                         // Source flagSet(3); clear at local frame 90.
    set_hurtbox(14fx);                      // s:141 setHurtbox(28,28); ordinary circle width*0.5
    set_hitbox(8fx);                        // s:142 setHitbox(16,16); width*0.5
    set_enemy_flag(ENEMY_NO_BODY, 1);       // s:137 flagSet(3), body-collision bit
    // s:143 moveVel(-pi/2 + RANDF2*3deg, 0.6); one RANDF2 read per spawn.
    var u: int = rand(65536) - 32768;
    var a0: angle = -90deg + ((u * 546 / 32768) as angle);
    move_vel(0, a0, 0.6fx, EASE_LINEAR);
    wait(70);                               // s:144
    move_speed(20, 0fx, EASE_LINEAR);       // s:145 moveSpeedTime(20,0,0)
    spawn cir_shot();                       // s:146 async Cir00_at, next-tick first run
    wait(20);                               // s:147
    set_invuln(0);
    set_enemy_flag(ENEMY_NO_BODY, 0);       // s:148 flagClear(3)
    move_vel(0, aim_player(), 0fx, EASE_LINEAR); // s:149 moveVel(ANGLE_PLAYER,0)
    wait(80);                               // s:150
    var a1: angle = atan2(300fx - $self_y, f0 - $self_x); // s:151 to (F0,300)
    move_vel(0, a1, 0fx, EASE_LINEAR);      // s:152
    move_vel(120, a1, 1fx, EASE_LINEAR);    // s:153 moveVelTime(120,0,F2,1.0)
    wait(60);                               // s:154
    loop { wait(1000); }                    // s:156-159
}

// Source default.ecl DeadAttack1 / DeadAttackEt1: a separate emitter survives the killed Cir.
async sub cir_death_reply(enemy: int, spawn_x: fx, spawn_y: fx) {
    var x: fx = spawn_x;
    var y: fx = spawn_y;
    while enemy_alive(enemy) == 1 {
        x = enemy_x(enemy);
        y = enemy_y(enemy);
        wait(1);
    }
    // The Cir tasks never return. Near the engine's cleanup boundary only offscreen
    // removal is possible: player shots are culled 192 px before that boundary.
    if x < -444fx || x > 444fx || y < -252fx || y > 700fx { return; }
    for i in 0..3 {
        var aim: angle = atan2($player_y - y, $player_x - x);
        _ = fire(464, 2, x - 12fx*cos(aim), y - 12fx*sin(aim), 3fx, aim, none, none); // ANIM birth offset.
        wait(5);
    }
}

sub watch_cir(enemy: int, x: fx, y: fx) {
    if enemy >= 0 && global(GVAR_RANK) == RANK_LUNATIC {
        spawn cir_death_reply(enemy, x, y);
    }
}

sub spawn_cir(x: fx, y: fx, target_x: fx) {
    // The task starts next tick. Stage the enemy beyond shot range during its birth tick.
    var enemy: int = spawn_enemy(x, -128fx, 120, 0, 0, 0, cir_main(x, y, target_x));
    watch_cir(enemy, x, -128fx);
}

// s:1430-1473 MainSub00 spawn schedule. F0 snapshots: 0 until t20, 120 at t140-160,
// 0 at t280, -120 at t290 and t310 first pair, 120 from t300 until t320.
async sub wave_pattern() {
    wait(OPENING_BUFFER);
    // s:1436 t0
    spawn_cir(0fx, 144fx, 0fx);
    wait(10);
    // s:1438-1439 t10
    spawn_cir(-60fx, 160fx, 0fx);
    spawn_cir(60fx, 160fx, 0fx);
    wait(10);
    // s:1441-1442 t20
    spawn_cir(-120fx, 192fx, 0fx);
    spawn_cir(120fx, 192fx, 0fx);
    wait(120);                              // s:1443
    // s:1444-1446 t140, F0=120
    spawn_cir(-160fx, 128fx, 120fx);
    spawn_cir(160fx, 128fx, 120fx);
    wait(10);
    // s:1448-1449 t150
    spawn_cir(-120fx, 160fx, 120fx);
    spawn_cir(120fx, 160fx, 120fx);
    wait(10);
    // s:1451-1452 t160
    spawn_cir(-30fx, 192fx, 120fx);
    spawn_cir(30fx, 192fx, 120fx);
    wait(120);                              // s:1453
    // s:1454-1455 t280, F0=0
    spawn_cir(0fx, 144fx, 0fx);
    wait(10);
    // s:1457-1459 t290, F0=-120
    spawn_cir(-40fx, 160fx, -120fx);
    spawn_cir(40fx, 160fx, -120fx);
    wait(10);
    // s:1461-1463 t300, F0=120
    spawn_cir(-80fx, 192fx, 120fx);
    spawn_cir(80fx, 192fx, 120fx);
    wait(10);
    // s:1465-1467 t310, F0=-120 for this pair
    spawn_cir(-120fx, 192fx, -120fx);
    spawn_cir(120fx, 192fx, -120fx);
    // s:1468 F0=120 before the next wait
    wait(10);
    // s:1470-1471 t320, F0=120
    spawn_cir(-160fx, 192fx, 120fx);
    spawn_cir(160fx, 192fx, 120fx);
}

async sub control_main() {
    set_invuln(65535);
    set_enemy_flag(ENEMY_NO_BODY, 1);       // control enemy never body-collides
    phase_begin(0, wave_pattern, TIME_LIMIT, 0);
    wait_spell();
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0fx, 0fx, 1000, 0, 0, 0, control_main);
    loop { wait(600); }
}
