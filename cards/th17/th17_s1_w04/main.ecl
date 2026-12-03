// TH17 v1.00b st01.ecl MainSub03 → GirlD01（st01.ecl.txt:1067–1071, 577–599）
// 发弹 GirlD01_at（st01.ecl.txt:601–657）：etAim mode 9，逐层反向环，每 60 帧一波。

const TIME_LIMIT: int = 1440;   // 120f 开场缓冲 + 1320f 练习预算（含自然退场与尾弹）
const OPENING_BUFFER: int = 120;

const TH18_RING_BALL: int = 448; // 源 etSprite 类型 6 → RING_BALL
const BULLET_COLOR: int = 2;     // 源色号
const DELTA_BAM: int = 546;      // etAngle 第二参 0.05235988 rad ≈ 3°
const ALPHA_STEP: int = 40503;   // %A 每波 +3.883222 rad

// GirlD01_at：wait(60) 后配置 et 0，之后每 60 帧一波。
// E/N：4/8 路 × 3/5 层，速 1.6→1.4，3/5 波；H/L：12/14 路 × 7 层，速 2.6→1.9，5 波。
async sub girl_shoot() {
    wait(60);
    var rank: int = global(GVAR_RANK);
    var ways: int = 8;
    var layers: int = 5;
    var volleys: int = 5;
    var s0: fx = 1.6fx;
    var s1: fx = 1.4fx;
    if rank == RANK_EASY { ways = 4; layers = 3; volleys = 3; }
    if rank >= RANK_HARD { ways = 12; layers = 7; s0 = 2.6fx; s1 = 1.9fx; }
    if rank == RANK_LUNATIC { ways = 14; }
    var alpha: int = 0;                  // %A = _f(0)
    for v in 0..volleys {
        var aim_i: int = aim_player() as int; // 整波只取一次自机角
        for q in 0..layers {
            // mode 9：速度成对层 k=(q+M%2)&~1，s0..s1 插值
            var k: int = ((q + layers % 2) / 2) * 2;
            var speed: fx = s0;
            if layers > 1 { speed = s0 + (s1 - s0) * k / (layers - 1); }
            // 层偏移 H(M,q)：奇数层 0,δ,δ,…；偶数层 δ/2,δ/2,3δ/2,…
            var h: int = ((q + 1) / 2) * DELTA_BAM;
            if layers % 2 == 0 { h = (q / 2) * DELTA_BAM + DELTA_BAM / 2; }
            // 整层反向只是同一组方向的逆序，目标用整周环逐层发出
            var base_i: int = aim_i + alpha + h;
            if q % 2 != 0 { base_i = aim_i + alpha - h; }
            sh_reset(0);
            sh_sprite(0, TH18_RING_BALL, BULLET_COLOR);
            sh_ring(0, 1);
            sh_count(0, ways, 1);
            sh_angle(0, base_i as angle, 0deg);
            sh_speed(0, speed, 0fx);
            sh_dist(0, -4fx * speed);   // 源 EX type 2(a=1) 出生反退：position -= 4*velocity
            sh_fire(0);
        }
        alpha = alpha + ALPHA_STEP;
        wait(60);
    }
}

// GirlD01：受击 32、体碰 24（取半边长）；无 setInvuln，出生即可伤。
async sub girl_main() {
    set_hurtbox(16fx);
    set_hitbox(12fx);
    move_vel(0, 90deg, 3fx, EASE_LINEAR);      // moveVel(π/2, 3)
    move_vel(60, 90deg, 0fx, EASE_QUAD_IN);    // moveVelTime(60, 1, π/2, 0)
    spawn girl_shoot();
    wait(80);
    move_speed(120, 0.5fx, EASE_QUAD_IN);      // moveSpeedTime(120, 1, 0.5)
    wait(60);
    loop { wait(1000); }                       // 源 1000 帧空转，自然移出屏幕
}

// 导演：段事件载体，120 帧缓冲后创建真实敌。
async sub pattern() {
    wait(OPENING_BUFFER);
    // enmCreate("GirlD01", 0.0f, -24.0f, 2000, 1000, 30)：本引擎道具表仅 0/1 且无本作映射，取 0
    _ = spawn_enemy(0fx, -24fx, 2000, 0, 1000, 0, girl_main);
}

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
