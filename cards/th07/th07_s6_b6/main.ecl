// TH07 v1.00b · Stage 6 · Sub52, implicit Sub53 (EX 17), periodic Sub54.
// The boss keeps time. Only live color-4 butterflies get a private chase task.
const TIME_LIMIT: int = 4020;
const OPENING_BUFFER: int = 120;
const FIRST_RING: int = OPENING_BUFFER + 180;
const DAMAGE_START: int = OPENING_BUFFER + 360;

const TH06_PELLET: int = 192;
const TH06_KUNAI: int = 256; // Radius 2.5. set_sprite only changes appearance.
const TH18_BUTTERFLY: int = 704;
const RING_BALL: int = 48;

const FAN_STAMP: int = 16; // Eight lanes, each recording its EX 16 sampling frame.
const LIVE_STAMP: int = 40; // EX 18 branches only on zero versus nonzero.
const CHASE_STAMP: int = 44;
const CHASE_COUNT: int = 45;
const RELEASE_STAMP: int = 46;
const CLEAR_FRAME: int = 50;
const RELEASE_LANES: int = 56; // Eight slots, indexed by compact spell lane.

xformdef MOTHER_BUTTERFLY(omega: angle) {
    set_sprite(TH18_BUTTERFLY, 4);
    offscreen_keep(301);
    set_ang_vel(omega);
    set_life(169); // 49 flight updates (including birth), then 120 Hermite updates.
    // Sub53 replaces the flying bullet with an 8 px body (radius 8 / 3).
    wait(48);
    size_over(1fx, 1.0666667fx, 1, EASE_LINEAR);
}

xformdef SIDE_BUTTERFLY(color: int, omega: angle) {
    set_sprite(TH18_BUTTERFLY, color);
    offscreen_keep(301);
tick:
    // EX 17 removes the other type-8 colors. A restart via EX 18 leaves them flying.
    set_life(at_effect(1 + (global(CLEAR_FRAME) != $frame)));
    set_ang_vel(at_effect(((omega as int) * ($self_age < 80)) as angle));
    wait(1);
    goto tick;
}

// Sub53 1852–1865. One lock, two normalized Hermite tangents, 120 physical updates.
sub chase() {
    var frame: int = $frame;
    if global(CHASE_STAMP) != frame {
        set_global(CHASE_STAMP, frame);
        set_global(CHASE_COUNT, 0);
    }
    var lane: int = global(CHASE_COUNT);
    set_global(CHASE_COUNT, lane + 1);

    var start_x: fx = $self_x;
    var start_y: fx = $self_y;
    var end_x: fx = $player_x;
    var end_y: fx = $player_y;
    var dir_x: fx = cos($self_angle);
    var dir_y: fx = sin($self_angle);
    var scale: fx = 1fx;
    if global(GVAR_RANK) == RANK_HARD { scale = 1.4fx; }
    if global(GVAR_RANK) == RANK_LUNATIC { scale = 1.8fx; }
    var tangent: fx = 100fx * scale;

    stop_fx(0);
    for step in 1..121 {
        var next_x: fx = end_x;
        var next_y: fx = end_y;
        if step < 120 {
            var t: fx = (step as fx) / 120;
            var remaining: fx = 1fx - t;
            var blend: fx = t * t * (3fx - t * 2);
            var tangent_weight: fx = tangent * t * remaining * (4fx * remaining - t);
            next_x = start_x + (end_x - start_x) * blend + dir_x * tangent_weight;
            next_y = start_y + (end_y - start_y) * blend + dir_y * tangent_weight;
        }
        set_vel(0, next_x - $self_x, next_y - $self_y);
        if step < 120 { wait(1); }
    }

    // Sub53 1865–1878. The last integration lands now, and the pending group begins next frame.
    var release_frame: int = $frame + 1;
    set_global(RELEASE_STAMP, release_frame);
    set_global(RELEASE_LANES + lane, release_frame);
}

async sub first_butterfly() {
    // Angle identifies the initial ring lane even if some other lanes are lost.
    var lane: int = (($self_angle as int + 4096 + 65536) % 65536) / 8192;
    for age in 32..80 {
        if age % 10 == 0 { set_global(FAN_STAMP + lane, $frame); }
        wait(1);
    }
    chase();
}

async sub relay_butterfly() {
    // The slot runs at ages 1..48. Sample only at chase_start + 160/170/180/190.
    // Other frames must not overwrite the stamp before the boss reads it.
    wait(8);
    for i in 0..4 {
        set_global(LIVE_STAMP, $frame);
        wait(10);
    }
    chase();
}

sub start_first_ring() {
    // Sub52 1804–1810. First active update is at age 31, after 8.8v of birth travel.
    for lane in 0..8 {
        var heading: angle = (lane * 8192) as angle;
        var x: fx = $self_x + 4.4fx * cos(heading);
        var y: fx = $self_y + 4.4fx * sin(heading);
        _ = fire(TH06_KUNAI, 4, x, y, 0.5fx, heading, MOTHER_BUTTERFLY(0deg), first_butterfly);
    }
}

sub fire_reverse_fans(speed: fx, age: int) {
    // Before this sampling frame's integration, flag 4 has covered
    // v * (-4 + 0.4 * min(age, 32) + max(0, age - 31)).
    var travel: fx = 0.5fx * (-4fx + 0.4fx * age);
    if age >= 32 { travel = 0.5fx * (8.8fx + ((age - 31) as fx)); }
    for lane in 0..8 {
        // All eight pending mothers exist through age 30. Later samples use live tasks.
        if age < 31 || global(FAN_STAMP + lane) == $frame - 9 {
            var heading: angle = (lane * 8192) as angle;
            var x: fx = $self_x + travel * cos(heading);
            var y: fx = $self_y + travel * sin(heading);
            var center: angle = heading + 180deg;
            for ray in 0..5 {
                var ray_angle: angle = center + ((ray - 2) * 4096) as angle;
                // EX 16's flag-2 slow birth: nine frames from the sampled muzzle.
                _ = fire(TH06_PELLET, 6, x + speed * cos(ray_angle), y + speed * sin(ray_angle),
                         speed, ray_angle, none, none);
            }
        }
    }
}

sub fire_side(x: fx, y: fx, heading: angle, speed: fx, color: int, omega: angle) {
    var offset: fx = 8.8fx * speed;
    _ = fire(TH06_KUNAI, color, x + offset * cos(heading), y + offset * sin(heading),
             speed, heading, SIDE_BUTTERFLY(color, omega), none);
}

sub fire_relay(x: fx, y: fx) {
    for lane in 0..8 {
        if global(RELEASE_LANES + lane) == $frame - 31 {
            var heading: angle = ((lane - 4) * 8192) as angle;
            var offset: fx = 8.8fx * 0.8fx;
            _ = fire(TH06_KUNAI, 4, x + offset * cos(heading), y + offset * sin(heading),
                     0.8fx, heading, MOTHER_BUTTERFLY(4.5deg), relay_butterfly);
            fire_side(x, y, heading, 1.46fx, 3, -4.5deg);
            fire_side(x, y, heading - 5.625deg, 2.4fx, 2, 936bam);
            fire_side(x, y, heading + 5.625deg, 2.4fx, 2, 936bam);
            fire_side(x, y, heading - 5.625deg, 3.2fx, 1, -936bam);
            fire_side(x, y, heading + 5.625deg, 3.2fx, 1, -936bam);
        }
    }
}

sub configure_periodic_ring() {
    // Sub54: exact ring division and layer offset, source speed divisor = layer count.
    var rank: int = global(GVAR_RANK);
    var ways: int = 18;
    var layers: int = 2;
    var speed: fx = 2.5fx;
    if rank == RANK_EASY {
        ways = 12;
        layers = 1;
        speed = 1.5fx;
    }
    if rank == RANK_NORMAL { speed = 2fx; }
    if rank == RANK_LUNATIC { layers = 3; }
    sh_reset(0);
    sh_sprite(0, RING_BALL, 3);
    sh_ring(0, 1);
    sh_count(0, ways, layers);
    sh_speed(0, speed, (0.8fx - speed) / layers);
}

async sub boss() {
    set_hitbox(16fx);
    set_hurtbox(24fx);
    // 120 practice + 120 declaration + 240 protected. Both parallel lanes do zero here.
    set_invuln(DAMAGE_START + 1);
    spell_begin(0, 101 + global(GVAR_RANK), none, TIME_LIMIT, 0, 0, 0);
    configure_periodic_ring();

    var start: int = $frame;
    var first_ring: int = start + FIRST_RING;
    var chase_start: int = first_ring + 80;
    var first_round: int = 1;
    var fan_speed: fx = 0.6fx;
    var ring_due: int = -1;
    var ring_period: int = 60;
    var ring_origin: angle = 0deg;
    var ring_repeats: int = 0;
    var lock_x: fx = 0fx;
    var lock_y: fx = 0fx;

    while spell_timer() >= 0 {
        var now: int = $frame;
        if now == start + DAMAGE_START { set_invuln(0); }

        // Sub52 1811–1813 / 1832–1835: process a due callback before any reload.
        if now == ring_due {
            sh_angle(0, ring_origin + ((ring_repeats * 65536) / 240) as angle, 11.25deg);
            sh_fire(0);
            ring_due = now + ring_period;
            ring_repeats = ring_repeats + 1;
        }

        // End the side butterflies after the last update before EX 17, including after a restart.
        if now == chase_start - 1 || now == chase_start + 199 { set_global(CLEAR_FRAME, now); }
        if now == chase_start + 200 { chase_start = now; }
        if now == chase_start {
            lock_x = $player_x;
            lock_y = $player_y;
            if first_round == 1 {
                ring_origin = rand(65536) as angle;
                ring_period = 60;
                ring_due = now + ring_period;
                ring_repeats = 0;
                fan_speed = 0.75fx;
                first_round = 0;
            } else {
                if ring_period > 40 {
                    ring_period = ring_period - 4;
                    ring_due = now + ring_period;
                    ring_repeats = 0;
                }
            }
        }

        var chase_age: int = now - chase_start;
        if chase_age == 120 && fan_speed < 2fx { fan_speed = fan_speed + 0.25fx; }
        if chase_age == 151 { fire_relay(lock_x, lock_y); }

        // EX 18: read the completed sample frame, independent of task order.
        if chase_age >= 121 && chase_age <= 191 && chase_age % 10 == 1 {
            var sample: int = now - 1;
            var live: int = global(LIVE_STAMP) == sample;
            if chase_age <= 151 { live = global(RELEASE_STAMP) == chase_start + 120; }
            if live == 0 {
                first_ring = sample;
                chase_start = first_ring + 80;
                first_round = 1;
            }
        }
        var first_age: int = now - first_ring;
        if first_age == 31 { start_first_ring(); }
        if first_age >= 9 && first_age < 80 && first_age % 10 == 9 {
            fire_reverse_fans(fan_speed, first_age - 9);
        }
        wait(1);
    }
}

sub main() {
    // Sub36 leaves 3000 HP. Native 30/60 shot damage becomes 4/8 under spell defense.
    _ = spawn_enemy(0fx, 112fx, 22500, 0, 0, 147, boss);
    loop { wait(600); }
}
