// TH17 v1.00b Stage 2 道中第 5 段：MainSub02c1/MainSub02c2 左右对称妖精编队。
// 源 st02.ecl.txt:1028-1056（编队）、750-756 与 425-431（GirlRedA01/GirlBlueA01）、
// 58-104（GirlA01/GirlA01_at）。独立练习从编队调用起算，不携带前段 180 帧间隔与后段清场。

const TIME_LIMIT: int = 1280;
const OPENING_BUFFER: int = 120;
const PAIRS: int = 5;
const GIRL_HP: int = 200;
const SPAWN_X: fx = 224fx;

// GirlA01_at 的 etNew/etAim/etSprite/etCount/etAngle/etSpeed 固定一次，只按难度改
// 次数与速度；etOn 的逐波结果等价于单发自机狙。ANIM(a=1) 的出生反退 4 帧速度按
// 已批准简化保留，动画减速/无判定/等待省略。
sub girl_fire_once(speed: fx) {
    var a: angle = aim_player();
    var bx: fx = $self_x - 4fx * speed * cos(a);
    var by: fx = $self_y - 4fx * speed * sin(a);
    _ = fire(TH17_RICE, 6, bx, by, speed, a, none, none);
}

// wait(60 + RAND%60)；速度 1.5/1.5/2.6/4.0；轮数 1/1/3/100；E 档每次 1/3 概率发射。
sub girl_at() {
    var rank: int = global(GVAR_RANK);
    wait(60 + rand(60));
    var speed: fx = 1.5fx;
    if rank == RANK_HARD { speed = 2.6fx; }
    if rank >= RANK_LUNATIC { speed = 4.0fx; }
    var volleys: int = 1;
    if rank == RANK_HARD { volleys = 3; }
    if rank >= RANK_LUNATIC { volleys = 100; }
    var k: int = 0;
    while k < volleys {
        var shoot: int = 1;
        if rank == RANK_EASY {
            shoot = 0;
            if rand(3) == 0 { shoot = 1; }
        }
        if shoot != 0 { girl_fire_once(speed); }
        wait(30);
        k = k + 1;
    }
}

// GirlA01：24x24 受击、16x16 体碰按内切圆取半边长；30 帧水平（angle 0）1px，
// 再以 120 帧二次入缓动转到 45°、2.5px。右侧 enmCreateM 镜像角度为 180°/135°，两支都朝场内。
async sub girl(mirror: int) {
    set_hurtbox(12fx);
    set_hitbox(8fx);
    var dir: angle = 0deg;
    var turn: angle = 45deg;
    if mirror != 0 {
        dir = 180deg;
        turn = 135deg;
    }
    move_vel(0, dir, 1fx, EASE_LINEAR);
    wait(30);
    move_vel(120, turn, 2.5fx, EASE_QUAD_IN);
    girl_at();
    loop { wait(1000); }
}

// MainSub02c1/c2：5 对 Red/Blue，每 20 帧一只，y=48+signed_random*64 逐只独立抽取。
// side=+1 右侧镜像（enmCreateM），side=-1 左侧（enmCreate）。
async sub formation(side: int) {
    var x: fx = SPAWN_X;
    var mirror: int = 0;
    if side < 0 { x = 0fx - SPAWN_X; }
    if side > 0 { mirror = 1; }
    var i: int = 0;
    while i < PAIRS {
        var r1: int = rand(65536);
        var y1: fx = 48fx + ((r1 - 32768) as fx / 32768) * 64fx;
        _ = spawn_enemy(x, y1, GIRL_HP, 0, 1000, 0, girl(mirror));
        wait(20);
        var r2: int = rand(65536);
        var y2: fx = 48fx + ((r2 - 32768) as fx / 32768) * 64fx;
        _ = spawn_enemy(x, y2, GIRL_HP, 0, 1000, 0, girl(mirror));
        wait(20);
        i = i + 1;
    }
}

async sub pattern() {
    wait(OPENING_BUFFER);
    spawn formation(1);
    spawn formation(-1);
    loop { wait(60); }
}

// 导演：独立免伤、无体碰，只以练习时限结段，不因单只妖精被击破而结束。
async sub control() {
    set_invuln(65535);
    set_enemy_flag(ENEMY_NO_BODY, 1);
    phase_begin(0, pattern, TIME_LIMIT, 0);
    wait_spell();
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0fx, 0fx, 1000, 0, 1000, 0, control);
    loop { wait(600); }
}
