// th18_s4_w07  Stage 4 MainSub04 S:947-1002 + Phantom01 S:1057-1156
// 源/卡对应关系写在相关段旁；源行号均指 st04.ecl.txt。

const TIME_LIMIT: int = 1700;      // 含 120 帧外壳缓冲；源无超时，见 report.md
const TH18_RICE: int = 480;        // type 8, color 6
const TH18_BIG_BALL: int = 640;    // type 18, color 2

// S:1103-1106 ANIM(a=1) 后接 VELTIME 2->0.01(20f)、WAIT120、VELTIME 0.01->2.0(120f)
// ANIM 的 position -= 4*velocity 退位移在 fire 的出生坐标里另行保留。
xformdef PHANTOM_AT_BULLET {
    step_speed(0.01fx, 20);
    wait(20);
    wait(120);
    step_speed(2.0fx, 120);
}

// S:27-66 Cir 式的 at：固定环，rank 决定弹数与轮数。
async sub phantom01_at() {
    var n: int = 30;
    var shots: int = 1;
    if global(GVAR_RANK) == RANK_EASY {
        n = 10;
    }
    if global(GVAR_RANK) == RANK_LUNATIC {
        n = 25;
    }
    if global(GVAR_RANK) == RANK_HARD {
        shots = 2;
    }
    if global(GVAR_RANK) == RANK_LUNATIC {
        shots = 3;
    }
    for s in 0..shots {
        var off: angle = (rand(65536) - 32768) as angle; // S:1110 %RANDRAD
        for i in 0..n {
            var a: angle = off + (((i * 65536) / n) as angle); // etAim(0,3)
            // S:1103 ANIM a=1: 出生位置沿速度方向后退 4*2.5
            var px: fx = $self_x - 10fx * cos(a);
            var py: fx = $self_y - 10fx * sin(a);
            _ = fire(TH18_RICE, 6, px, py, 2.5fx, a, PHANTOM_AT_BULLET, none);
        }
        wait(40);    // S:1112
    }
}

// S:1118-1156 atb：240 帧后启动，etAim(0,3)+单弹，每轮重设 ANGLE_PLAYER。
async sub phantom01_atb() {
    var volleys: int = 6;
    var speed: fx = 2.5fx;
    if global(GVAR_RANK) == RANK_EASY {
        volleys = 0;                 // diffI($A, 0, 6, 6, 6)
    }
    if global(GVAR_RANK) >= RANK_HARD {
        speed = 3.0fx;               // S:1126-1134
    }
    for s in 0..volleys {
        var a: angle = aim_player(); // S:1141 %ANGLE_PLAYER
        // S:1137 ANIM a=1: 出生位置沿速度方向后退 4*speed
        var px: fx = $self_x - 4fx * speed * cos(a);
        var py: fx = $self_y - 4fx * speed * sin(a);
        _ = fire(TH18_BIG_BALL, 2, px, py, speed, a, none, none);
        var interval: int = 60;
        if global(GVAR_RANK) == RANK_LUNATIC {
            interval = 50;           // S:1143-1151
        }
        wait(interval);
    }
}

// S:1057-1082 Phantom01：框 28/16，at 出生即跑；240 帧后 atb、ABS 速度插值与
// REL 椭圆(r20, 1deg/frame, beta=ABS_ANGLE=-90deg, s=0)同时生效。
async sub phantom01() {
    set_hurtbox(14.0fx);             // S:1065 源 28（直径）-> 半径 14
    set_hitbox(8.0fx);               // S:1066 源 16（直径）-> 半径 8
    spawn phantom01_at();            // S:1067
    move_vel(0, -90deg, 0fx, EASE_LINEAR);   // S:1068
    wait(60);                        // S:1069
    wait(180);                       // S:1070
    move_vel(0, -90deg, 0fx, EASE_LINEAR);   // S:1071
    // S:1072 moveVelTime(120,0,-90deg,0.6)：下面手算线性速度斜坡
    spawn phantom01_atb();           // S:1073
    // S:1074 moveEllipseRel(0,1deg,20,0,ABS_ANGLE,0)，beta=-90deg, s=0：
    // 设置当下 x += r*sin(0-beta)*(-sin beta) = +20；此后 REL_x = 20*cos(theta)。
    var cx: fx = $self_x;
    var cy: fx = $self_y;
    var yabs: fx = cy;
    var theta: angle = 0deg;
    var step: int = 0;
    move_vel_xy(0, 20fx, 0fx, EASE_LINEAR);  // 设置当帧的即时 REL 位移
    loop {
        wait(1);
        step = step + 1;
        var spd: fx = 0.6fx;
        if step <= 120 {
            spd = 0.6fx * (step as fx) / 120fx;   // EASE_LINEAR 0->0.6
        }
        yabs = yabs - spd;                       // S:1071-1072 的 ABS 层
        theta = theta + 1deg;
        var tx: fx = cx + 20fx * cos(theta);     // REL 椭圆当前点
        move_vel_xy(0, tx - $self_x, yabs - $self_y, EASE_LINEAR);
    }
}

// S:947-1002 MainSub04：局部 60..620 的 28 次 Phantom01 创建，返回 640。
async sub phantom_wave() {
    wait(120);                   // 外壳缓冲：激活本攻击前 120 帧
    wait(60);                    // S:951
    _ = spawn_enemy(128fx, 224fx, 380, 0, 0, 0, phantom01);    // S:952
    _ = spawn_enemy(-128fx, 224fx, 380, 0, 0, 0, phantom01);   // S:953
    wait(20);                    // S:954
    _ = spawn_enemy(160fx, 128fx, 380, 0, 0, 0, phantom01);    // S:955
    _ = spawn_enemy(-160fx, 128fx, 380, 0, 0, 0, phantom01);   // S:956
    wait(20);                    // S:957
    wait(60);                    // S:958
    _ = spawn_enemy(144fx, 192fx, 380, 0, 0, 0, phantom01);    // S:959
    _ = spawn_enemy(-144fx, 192fx, 380, 0, 0, 0, phantom01);   // S:960
    wait(20);                    // S:961
    _ = spawn_enemy(64fx, 192fx, 380, 0, 0, 0, phantom01);     // S:962
    _ = spawn_enemy(-64fx, 192fx, 380, 0, 0, 0, phantom01);    // S:963
    wait(20);                    // S:964
    wait(60);                    // S:965
    var ax: fx = 180fx;          // S:966
    var by: fx = 64fx;           // S:967
    for k in 0..6 {              // S:968-976，局部 260..360
        _ = spawn_enemy(ax, by, 380, 0, 0, 0, phantom01);
        ax = ax - 72fx;          // S:972
        by = by + 25.6fx;        // S:973
        wait(20);                // S:974
    }
    ax = -180fx;                 // S:977
    by = 64fx;                   // S:978
    for k2 in 0..6 {             // S:979-987，局部 380..480
        _ = spawn_enemy(ax, by, 380, 0, 0, 0, phantom01);
        ax = ax + 72fx;          // S:983
        by = by + 25.6fx;        // S:984
        wait(20);                // S:985
    }
    wait(60);                    // S:988 -> 560
    _ = spawn_enemy(128fx, 224fx, 300, 0, 0, 0, phantom01);    // S:989
    _ = spawn_enemy(-128fx, 224fx, 300, 0, 0, 0, phantom01);   // S:990
    wait(20);                    // S:991 -> 580
    _ = spawn_enemy(64fx, 128fx, 300, 0, 0, 0, phantom01);     // S:992
    _ = spawn_enemy(-64fx, 128fx, 300, 0, 0, 0, phantom01);    // S:993
    wait(20);                    // S:994 -> 600
    _ = spawn_enemy(144fx, 192fx, 300, 0, 0, 0, phantom01);    // S:995
    _ = spawn_enemy(-144fx, 192fx, 300, 0, 0, 0, phantom01);   // S:996
    wait(20);                    // S:997 -> 620
    _ = spawn_enemy(64fx, 192fx, 300, 0, 0, 0, phantom01);     // S:998
    _ = spawn_enemy(-64fx, 192fx, 300, 0, 0, 0, phantom01);    // S:999
    wait(20);                    // S:1000 -> 640
    loop { wait(1000); }         // 排程返回后波内敌/弹继续
}

// 控制敌固定在 (0,0)、关闭体碰、全程无敌；真实 Phantom01 保留源判定。
async sub stage_control() {
    set_invuln(65535);
    set_enemy_flag(ENEMY_NO_BODY, 1);
    phase_begin(0, phantom_wave, TIME_LIMIT, 500);
    wait_spell();
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0fx, 0fx, 1000, 0, 0, 0, stage_control);
    loop { wait(1); }
}
