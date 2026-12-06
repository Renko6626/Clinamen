// TH17 v1.00b Stage 5 Boss3 (third nonspell), st05bs.ecl.txt:276-337,339-414.
// Entry lifeSet(18300), slot0 threshold 2300, 2400-frame timeout -> BossCard3:
// damageable 16000. Body HP carries this card; phase ends on HP<=0 or timeout.
//
// Timeline: 120-frame practice buffer plus native setInvuln(120) form one contiguous
// protection window (st05bs:278), then source 90+80 prelude (170 frames) before the loop.
// Boss first script frame is 2, so set_invuln(240) protects 2..241 and the first
// damageable frame is 242 = source timerReset frame + 120 (native invuln end).
// TIME_LIMIT 2520 = 120 buffer + 2400 source window.
//
// Boss3 attack (st05bs:319-335): two boss3_at halves per 620-frame cycle.
//   1st half: async slot0 base=player-90deg, wait40, sync slot1 base=player+90deg, wait60.
//   2nd half: async slot1 base=player+90deg, wait40, sync slot0 base=player-90deg, wait60.
// boss3_at (st05bs:339-414): 35 rounds x 2 opportunities, wait(3) after each.
// Each opportunity configures etOffsetRad(F,-160)+etDist160, a fixed 4/5-way fan
// (10deg, speed 2/2/2/2.2, type31/color6), advances F by +/-pi/42, then fires
// (Easy skips firing on odd rounds but still advances the angle). 35*6 = 210 frames.
// ANIM (type2,a=1) 4-frame birth retreat is folded into sh_dist; the animation
// slowdown/no-hit/wait is omitted per the approved simplification.
// Opp1 sets EX index2=ACCEL(60, current angle, r=-0.013-RANDF*0.01); opp2 sets index2=WAIT0
// (no deceleration). Both keep the preceding WAIT35. DECEL replicated with set_gravity.

const TIME_LIMIT: int = 2520;      // 120 buffer + 2400 source window
const OPENING_BUFFER: int = 120;
const NATIVE_INVULN: int = 120;    // st05bs:278 setInvuln(120), counted from buffer end

// moveLimit(0,128,280,96): full width/height 280x96 around (0,128).
const MOVE_CX: fx = 0.0fx;
const MOVE_CY: fx = 128.0fx;
const MOVE_HW: fx = 140.0fx;       // w/2
const MOVE_HH: fx = 48.0fx;        // h/2
const INNER_DX: fx = 70.0fx;       // w/4, direction-pick threshold
const INNER_DY: fx = 24.0fx;       // h/4
// +-pi/2 = +-16384 BAM; 0.05 rad ~ 522 BAM, so band edges are 15862/16906.
const HALF_PI_LO: int = 15862;
const HALF_PI_HI: int = 16906;
const BAM_HALF_PI: int = 16384;

const COLOR: int = 6;
const DD_BAM: int = 780;           // pi/42 rad ~ 780 BAM (per-opportunity angle advance)

const DIST_BASE: fx = 160.0fx;     // source etDist(160)

// st05bs:357,373: opp1 EX index2 = ACCEL(60) along each bullet's current angle,
// magnitude r (negative -> decelerate); stops after 60 frames. Preceded by WAIT35.
xformdef B3_DECEL(r: fx) {
    wait(35);
    set_gravity(at_effect(r * cos($self_angle)), at_effect(r * sin($self_angle)));
    wait(60);
    set_gravity(0fx, 0fx);
}

// st05bs:339-414. slot selects the sign: slot0 -> +1, slot1 -> -1.
sub boss3_at(slot: int, base0: angle) {
    var rank: int = global(GVAR_RANK);
    var ways: int = 4;
    if rank >= 2 { ways = 5; }
    var G: fx = 2.0fx;
    if rank == 3 { G = 2.2fx; }
    var dsign: int = 1;
    if slot == 1 { dsign = -1; }
    var dd: angle = (DD_BAM * dsign) as angle;
    var dist: fx = DIST_BASE - 4.0fx * G;   // etDist 160 minus ANIM 4*v retreat
    var f: angle = base0;

    sh_reset(0);
    sh_sprite(0, TH17_ARROW, COLOR);
    sh_ring(0, 0);                          // fan (mode 1 fixed-direction)
    sh_aim(0, 0);
    sh_count(0, ways, 1);
    sh_speed(0, G, 0fx);

    for k in 0..35 {
        // st05bs:369-372: one RANDF per round; clamp if 60-frame drop >= speed.
        var u: fx = ((rand(65536) - 32768) as fx) / 32768;   // %RANDF in [0,1)
        var rf: fx = (u + 1fx) * 0.5fx;
        var decel: fx = -0.013fx - rf * 0.01fx;
        if (decel * (-60fx)) >= G { decel = G / (-61fx); }

        // st05bs:388: Easy (rank0) fires only on even J; angle advances regardless.
        var fire_ok: int = 1;
        if rank == 0 && (k % 2 != 0) { fire_ok = 0; }

        // opp1: config with f, advance f, fire (ACCEL decel active).
        sh_offset_rad(0, f, -DIST_BASE);
        sh_angle(0, f, 10deg);
        sh_dist(0, dist);
        sh_xform(0, B3_DECEL(decel));
        f = f + dd;
        if fire_ok != 0 { sh_fire(0); }
        wait(3);

        // opp2: index2 WAIT0 (no decel); same WAIT35 tail is inert here.
        sh_offset_rad(0, f, -DIST_BASE);
        sh_angle(0, f, 10deg);
        sh_dist(0, dist);
        sh_xform(0, none);
        f = f + dd;
        if fire_ok != 0 { sh_fire(0); }
        wait(3);
    }
}

async sub boss3_at_spawn(slot: int, base0: angle) {
    boss3_at(slot, base0);
}

// st05bs:412 moveRand(200,0,0.3): pick a direction per native 412, then drift
// 200 frames, speed 0.3*(1-k/200), clamped to moveLimit bounds.
async sub boss_drift(dir: angle, frames: int, speed0: fx) {
    for k in 1..(frames + 1) {
        var sp: fx = speed0 * ((frames - k) as fx) / (frames as fx);
        var nx: fx = $self_x + sp * cos(dir);
        var ny: fx = $self_y + sp * sin(dir);
        if nx < MOVE_CX - MOVE_HW { nx = MOVE_CX - MOVE_HW; }
        if nx > MOVE_CX + MOVE_HW { nx = MOVE_CX + MOVE_HW; }
        if ny < MOVE_CY - MOVE_HH { ny = MOVE_CY - MOVE_HH; }
        if ny > MOVE_CY + MOVE_HH { ny = MOVE_CY + MOVE_HH; }
        move_vel_xy(0, nx - $self_x, ny - $self_y, EASE_LINEAR);
        wait(1);
    }
}

sub boss_move_rand() {
    var r: int = rand(65536) - 32768;   // signed R in BAM units, ~[-pi,pi)
    var dir: int = 0;
    if $self_x < MOVE_CX - INNER_DX {
        dir = r / 3;
    } else if $self_x > MOVE_CX + INNER_DX {
        dir = r / 3 + 32768;
        if dir > 32768 { dir = dir - 65536; }
    } else {
        dir = r / 4;
        var c: int = rand(65536) % 3;
        if $player_x > $self_x {
            if c == 0 { dir = dir + 32768; }
        } else {
            if c != 0 { dir = dir + 32768; }
        }
    }
    if $self_y < MOVE_CY - INNER_DY {
        if dir < 0 { dir = -dir; }
    } else if $self_y > MOVE_CY + INNER_DY {
        if dir < 0 { dir = -dir; }
        dir = -dir;
    }
    if dir > -HALF_PI_HI && dir < -HALF_PI_LO {
        if dir < -BAM_HALF_PI { dir = -HALF_PI_HI; } else { dir = -HALF_PI_LO; }
    } else if dir > HALF_PI_LO && dir < HALF_PI_HI {
        if dir < BAM_HALF_PI { dir = HALF_PI_LO; } else { dir = HALF_PI_HI; }
    }
    spawn boss_drift(dir as angle, 200, 0.3fx);
}

// st05bs:313-318: source wait(90)+wait(80) before Boss3_1200. The practice buffer and
// native setInvuln(120) are armed once in boss3_boss; no second seam here.
async sub boss3_pattern() {
    wait(OPENING_BUFFER - 1);
    wait(90);
    wait(80);
    loop {
        boss_move_rand();
        spawn boss3_at_spawn(0, aim_player() - 90deg);
        wait(40);
        boss3_at(1, aim_player() + 90deg);
        wait(60);
        boss_move_rand();
        spawn boss3_at_spawn(1, aim_player() + 90deg);
        wait(40);
        boss3_at(0, aim_player() - 90deg);
        wait(60);
    }
}

async sub boss3_boss() {
    // Single contiguous window: 120 practice buffer + 120 native invuln (st05bs:278).
    // Splitting it across the spawned pattern left the buffer/native seam frame damageable.
    set_invuln(OPENING_BUFFER + NATIVE_INVULN);
    set_hurtbox(20.0fx);   // hurtbox 40x40 -> radius 20
    set_hitbox(24.0fx);    // body 48x48 -> radius 24
    phase_begin(0, boss3_pattern, TIME_LIMIT, 0);
    wait_spell();
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0.0fx, 128.0fx, 16000, 0, 0, 0, boss3_boss);
    loop { wait(1); }
}
