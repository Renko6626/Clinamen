// TH17 v1.00b Stage 3 道中 MainSub10（th17_s3_w12）
// 源：st03.ecl.txt:1248-1267（MainSub10 编队）、248-321（GirlA03 / GirlA03_at）、
//     487-493 与 794-800（GirlBlue/RedA03 入口，仅 ANM 不同，行为同一 GirlA03）。

const TIME_LIMIT: int = 1470;
const OPENING_BUFFER: int = 120;
const ROUNDS: int = 8;
const GIRL_HP: int = 120;

// GirlA03 + GirlA03_at：按难度取齐射参数。默认 Normal（5 路 / 15° / 2.0）。
async sub girl_a03(move_angle: angle) {
    set_hurtbox(12fx);              // 源 setHurtbox(24,24)：正方形取半边长
    set_hitbox(8fx);                // 源 setHitbox(16,16)：正方形取半边长
    move_vel(0, 90deg, 0.8fx, EASE_LINEAR);
    wait(60);
    move_vel(120, move_angle, 1.2fx, EASE_QUAD_IN);   // moveVelTime 模式 1 = 二次入
    wait(60);                       // GirlA03_at 的首个 wait(60)

    var rank: int = global(GVAR_RANK);
    var n: int = 5;
    var delta: angle = 15deg;
    var speed: fx = 2.0fx;
    var rounds: int = 1;
    var gap: int = 60;
    if rank == RANK_EASY {
        n = 3;
        delta = 30deg;
    }
    if rank == RANK_HARD {
        n = 7;
        speed = 2.5fx;
        rounds = 2;
    }
    if rank == RANK_LUNATIC {
        n = 9;
        delta = 12deg;
        speed = 3.0fx;
        rounds = 3;
        gap = 40;
    }

    var delta_bam: int = delta as int;
    var half: int = (n - 1) / 2;
    for r in 0..rounds {
        var volley: int = 1;
        if rank == RANK_EASY {
            if rand(3) != 0 { volley = 0; }   // 源：E 档 1/3 概率开火
        }
        if volley == 1 {
            var aim: angle = aim_player();
            for i in 0..n {
                var a: angle = aim + (((i - half) * delta_bam) as angle);
                // ANIM a=1：出生位置 -4×速度，保留反退（动画减速/无判定已批准省略）
                _ = fire(TH17_RICE, 6,
                         $self_x - 4fx * speed * cos(a),
                         $self_y - 4fx * speed * sin(a),
                         speed, a, none, none);
            }
        }
        wait(gap);
    }
    loop { wait(1000); }
}

async sub pattern() {
    wait(OPENING_BUFFER);
    for r in 0..ROUNDS {
        // 首批；右侧由 enmCreateM 镜像（角度 135°）
        _ = spawn_enemy(-64fx, -24fx, GIRL_HP, 0, 0, 0, girl_a03(45deg));
        _ = spawn_enemy(64fx, -24fx, GIRL_HP, 0, 0, 0, girl_a03(135deg));
        _ = spawn_enemy(-144fx, -24fx, GIRL_HP, 0, 0, 0, girl_a03(45deg));
        _ = spawn_enemy(144fx, -24fx, GIRL_HP, 0, 0, 0, girl_a03(135deg));
        wait(40);
        // 第二批；左右红蓝互换只改 ANM，战斗行为与首批相同
        _ = spawn_enemy(-64fx, -24fx, GIRL_HP, 0, 0, 0, girl_a03(45deg));
        _ = spawn_enemy(64fx, -24fx, GIRL_HP, 0, 0, 0, girl_a03(135deg));
        _ = spawn_enemy(-144fx, -24fx, GIRL_HP, 0, 0, 0, girl_a03(45deg));
        _ = spawn_enemy(144fx, -24fx, GIRL_HP, 0, 0, 0, girl_a03(135deg));
        wait(40);
    }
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
    loop { wait(1); }
}
