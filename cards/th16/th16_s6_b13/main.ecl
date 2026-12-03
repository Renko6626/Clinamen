// TH16 v1.00a stage 6 boss card — st06bs.ecl.txt BossCard8 (Boss6 line 733, SUBSEASON==2).
// Source lines are noted per block. Frame relations and approved omissions: ../report.md.

const TIME_LIMIT: int = 7324;
const OPENING_BUFFER: int = 120;

// transcribe/th16/touhou-bullets.ecl aliases used by this card (source etSprite types 12/13).
const TH16_ARROWHEAD: int = 544;
const TH16_BULLET: int = 560;

const FAN_STEP: int = 2731; // 0.2617994 rad = 15 deg in BAM

// 2517: EX VELTIME 0x200000, a=60, s=-999999 (keep entry angle), r=2.0/2.2.
// Entering speed is the configured 0.1 (2506), ramp is the source scalar slope.
xformdef AT4_RAMP(target: fx) {
    step_speed(target, 60 + 65536 * EASE_LINEAR);
}

// ---------------------------------------------------------------------------
// 2354-2392 BossCard8_at: weave, plus 2357's @BossCard8_at_f(12,2,...) async.
// anmPlay/playSound calls are pure presentation; their explicit waits stay.
// ---------------------------------------------------------------------------
async sub card_at() {
    wait(60);          // 2356
    spawn card_at_f(); // 2357
    wait(100);         // 2358
    loop {
        wait(40);      // 2361
        wait(60);      // 2364
        move_to(40, 140fx, 280fx, EASE_QUAD_OUT);  wait(40); // 2365-2366
        move_to(40, -140fx, 240fx, EASE_QUAD_OUT); wait(40); // 2367-2368
        move_to(40, 140fx, 40fx, EASE_QUAD_OUT);   wait(40); // 2369-2370
        move_to(40, -140fx, 80fx, EASE_QUAD_OUT);  wait(40); // 2371-2372
        move_to(60, 0fx, 120fx, EASE_QUAD_OUT);    wait(60); // 2373-2374
        wait(40);      // 2375
        wait(60);      // 2378
        move_to(40, -140fx, 280fx, EASE_QUAD_OUT); wait(40); // 2379-2380
        move_to(40, 140fx, 240fx, EASE_QUAD_OUT);  wait(40); // 2381-2382
        move_to(40, -140fx, 40fx, EASE_QUAD_OUT);  wait(40); // 2383-2384
        move_to(40, 140fx, 80fx, EASE_QUAD_OUT);   wait(40); // 2385-2386
        move_to(60, 0fx, 120fx, EASE_QUAD_OUT);    wait(60); // 2387-2388
    }
}

// ---------------------------------------------------------------------------
// 2541-2584 BossCard8_at_f: arrowhead rain, straight down at 3.0.
// etOffset is relative to the boss; the ANIM(1) birth retreat is -4*velocity
// = -12px in y for these straight-down bullets and is folded into the offset.
// 2553-2554 %E/%F are dead stores in the source and consume no result.
// ---------------------------------------------------------------------------
async sub card_at_f() {
    var h: int = 40000;        // 2556
    var rank: int = global(GVAR_RANK);
    wait(60);                  // 2544
    sh_reset(0);
    sh_sprite(0, TH16_ARROWHEAD, 2); // 2548 type 12 color 2
    sh_ring(0, 0);
    sh_aim(0, 0);
    sh_count(0, 1, 1);                // 2549
    sh_angle(0, 90deg, 0deg);         // 2550
    sh_speed(0, 3fx, 0fx);            // 2551
    while h > 0 {
        h = h - 1;
        sh_offset(0, 48fx, -12fx);   sh_fire(0); // 2561-2562
        sh_offset(0, -48fx, -12fx);  sh_fire(0); // 2563-2564
        if rank >= 1 {
            sh_offset(0, 64fx, -28fx);  sh_fire(0); // 2566-2567
            sh_offset(0, -64fx, -28fx); sh_fire(0); // 2568-2569
            sh_offset(0, 80fx, -44fx);  sh_fire(0); // 2570-2571
            sh_offset(0, -80fx, -44fx); sh_fire(0); // 2572-2573
        }
        if rank >= 2 {
            sh_offset(0, 108fx, -72fx);  sh_fire(0); // 2575-2576
            sh_offset(0, -108fx, -72fx); sh_fire(0); // 2577-2578
        }
        wait(15); // 2580
    }
}

// ---------------------------------------------------------------------------
// 2394-2447 BossCard8_at2: 3/3/5/7-way aimed fan at 2.0 (E,N) / 2.5 (H,L).
// etAim(0) resolves A at etOn from the muzzle (= boss position, no offset).
// ANIM(1) birth retreat -4*velocity is applied per bullet along its own angle.
// 2414-2416 %B/%C/%D are dead stores in the source.
// The source restarts this task with killAsync(2) at later phases; the boss
// bumps self_int(0) instead and the stale task drops out of its loop.
// ---------------------------------------------------------------------------
async sub card_at2(epoch: int) {
    var rank: int = global(GVAR_RANK);
    var n: int = 3;     // 2401-2409
    var spd: fx = 2fx;  // 2423-2431
    var gap: int = 80;  // 2434-2443
    if rank >= 2 { n = 5; spd = 2.5fx; gap = 60; }
    if rank >= 3 { n = 7; spd = 2.5fx; gap = 50; }
    var back: fx = 4fx * spd; // ANIM a=1 retreat against spawn speed
    while self_int(0) == epoch {
        var aim: angle = aim_player();
        for i in 0..n {
            var off: int = ((i + 1) / 2) * FAN_STEP;
            if i % 2 != 0 { off = -off; }
            var a: angle = aim + (off as angle);
            _ = fire(TH16_BULLET, 2, $self_x - back * cos(a), $self_y - back * sin(a),
                     spd, a, none, none);
        }
        wait(gap);
    }
}

// ---------------------------------------------------------------------------
// 2449-2486 BossCard8_at3: two arrowheads from (+-104,-56), straight down 3.5.
// ANIM(1) retreat 4*3.5 = 14px folded into the offset.
// 2460-2461 %B/%C are dead stores in the source.
// ---------------------------------------------------------------------------
async sub card_at3(epoch: int) {
    var rank: int = global(GVAR_RANK);
    var gap: int = 30; // 2473-2481
    if rank >= 1 { gap = 15; }
    if rank >= 2 { gap = 12; }
    if rank >= 3 { gap = 10; }
    sh_reset(0);
    sh_sprite(0, TH16_ARROWHEAD, 14); // 2455 type 12 color 14
    sh_ring(0, 0);
    sh_aim(0, 0);
    sh_count(0, 1, 1);                // 2456
    sh_angle(0, 90deg, 0deg);         // 2457
    sh_speed(0, 3.5fx, 0fx);          // 2458
    while self_int(0) == epoch {
        sh_offset(0, 104fx, -70fx);  sh_fire(0);  // 2468-2469 (+retreat -14)
        sh_offset(0, -104fx, -70fx); sh_fire(0);  // 2471-2472
        wait(gap);
    }
}

// ---------------------------------------------------------------------------
// 2488-2539 BossCard8_at4: 24 (E) / 48 way fixed ring, half-step offset (mode 5),
// spawn 0.1 ramping to 2.0 (E,N,H) / 2.2 (L) over 60 frames keeping the angle.
// ANIM(1) retreat 4*0.1 = 0.4px along each bullet's own angle.
// 2518-2520 %B/%C/%D are dead stores in the source.
// ---------------------------------------------------------------------------
async sub card_at4(epoch: int) {
    var rank: int = global(GVAR_RANK);
    var n: int = 24;      // 2495-2504
    var spd: fx = 2fx;    // 2508-2517
    var gap: int = 90;    // 2526-2534
    if rank >= 1 { n = 48; }
    if rank >= 2 { n = 48; }
    if rank >= 3 { n = 48; spd = 2.2fx; gap = 80; }
    var half: int = 32768 / n; // mode 5: pi/N half-way offset
    while self_int(0) == epoch {
        for i in 0..n {
            var a: angle = 90deg + ((((i * 65536) / n) + half) as angle);
            _ = fire(TH16_BULLET, 2, $self_x - 0.4fx * cos(a), $self_y - 0.4fx * sin(a),
                     0.1fx, a, AT4_RAMP(spd), none);
        }
        wait(gap);
    }
}

// ---------------------------------------------------------------------------
// 2255-2352 BossCard8 main body.
// 2258-2263 / 2273-2274 etCancel/etClear/killAllAsync/enmKillAll are the
// previous card's transfer cleanup. 2264 LIFE 3200, 2272 timerReset,
// 2291-2292: the spell owns its 7200-frame window and internal TIME fallbacks.
// ---------------------------------------------------------------------------
async sub boss_card8() {
    move_to(60, 0fx, 128fx, EASE_QUAD_OUT); // 2297 (entry is already here)
    wait(90);                               // 2302 +90 time label
    spawn card_at();                        // 2307 @BossCard8_at() async 1

    // 2312: ($LIFE > 2400) && ($TIME <= 30*60)
    while $self_hp > 16800 && $self_age <= 1800 { wait(1); }
    clear_bullets_at($self_x, $self_y, 640fx, 0); // 2314
    set_self_int(0, 1);
    spawn card_at2(1);                            // 2315

    // 2320: ($LIFE > 1600) && ($TIME <= 60*60)
    while $self_hp > 11200 && $self_age <= 3600 { wait(1); }
    clear_bullets_at($self_x, $self_y, 640fx, 0); // 2322
    set_self_int(0, 2);                           // 2323 killAsync(2)
    spawn card_at2(2);                            // 2324
    spawn card_at3(2);                            // 2325

    // 2330: ($LIFE > 800) && ($TIME <= 90*60)
    while $self_hp > 5600 && $self_age <= 5400 { wait(1); }
    clear_bullets_at($self_x, $self_y, 640fx, 0); // 2332
    set_self_int(0, 3);                           // 2333-2335 killAsync(2/3/4)
    spawn card_at2(3);                            // 2336
    spawn card_at3(3);                            // 2337
    spawn card_at4(3);                            // 2338

    // 2339 %F0 = 1.0f is never read inside this card; 2340-2345 330-frame tail.
    var a: int = 10000;
    while a > 0 {
        a = a - 1;
        wait(330);
    }
    loop { wait(1000); } // 2347-2350
}

async sub boss_entry() {
    set_hitbox(25fx);  // Boss() 0030 setHitbox(50,50) circular -> radius 25
    set_hurtbox(28fx); // Boss() 0029 setHurtbox(56,56) circular -> radius 28
    spell_begin(0, 98, boss_card8, TIME_LIMIT - OPENING_BUFFER - 1, 0, 0, 0);
    wait_spell();
}

sub main() {
    // One frame earlier than the old spawn because the phase starts its attack next frame.
    wait(OPENING_BUFFER + 1);
    _ = spawn_enemy(0fx, 128fx, 22400, 0, 0, 0, boss_entry);
    loop { wait(600); }
}
