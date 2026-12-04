// TH17 v1.00b st02bs.ecl Boss2（二面关底第二非符）。源：st02bs.ecl.txt:176-259；
// 攻击子程序 Boss2_at：261-299。源 90+30 前奏后首波于源 t120，源时钟 self timerReset 起
// 计 1800 帧。卡帧 = 120 练习缓冲 + 源帧；phase 计时 1920 = 1800 + 120。
const TIME_LIMIT: int = 1920;
const OPENING_BUFFER: int = 120;
const SOURCE_PREVIEW: int = 120;   // wait(90) + wait(30)
const TH17_RICE: int = 480;        // 源 etSprite type 8 = RICE，色 13

// 每波 10 路各自的反弹排程由「发射前一帧」spawn 的短任务在源发射帧计算并发出
// （新协程出生当帧不跑）。boss2_at 因此比源时钟提前 1 帧进入，并在组内 wait 归还
// 1 帧：每组仍是 220 帧，各波发射帧与原实现一致，不额外延后整组。
const WORKER_LEAD: int = 1;
const GROUP_WAIT: int = 120 - WORKER_LEAD;

// ---- 静态墙反弹配方（TH17 README 附件 stage02/fixed-wall.ecl，已验证 106 条射线）----
// L/R/U/D 掩码 1/2/4/8；源边界判定 L/U 严格小于、R/D 大于等于；同一 tick 两轴只占一次事件。
// 除法前用 HORIZON 约束 towards*(HORIZON-age)，避免近水平/近竖直分量趋零时定点溢出。
const HORIZON: int = 3000;
const NEVER: int = 60000;

xformdef STATIC_REBOUND(t0: int, t1: int, t2: int, t3: int,
                        switch_tick: int, v: fx, walls: int) {
    wait(switch_tick);
    set_speed(v);
next:
    wait(at_effect(
        ($self_age <= t0)*(t0-$self_age) +
        ($self_age > t0 && $self_age <= t1)*(t1-$self_age) +
        ($self_age > t1 && $self_age <= t2)*(t2-$self_age) +
        ($self_age > t2 && $self_age <= t3)*(t3-$self_age)
    ));
    bounce_arm(at_effect(
        (walls%2)*($self_x < -192fx) + 2*(walls/2%2)*($self_x >= 192fx) +
        4*(walls/4%2)*($self_y < 0fx) + 8*(walls/8%2)*($self_y >= 448fx)),
        at_effect((walls%2)*($self_x < -192fx) + (walls/2%2)*($self_x >= 192fx) +
          (walls/4%2)*($self_y < 0fx) + (walls/8%2)*($self_y >= 448fx)));
    wait(1);
    loop(next, 4);
}

// 求一条射线的首撞改速帧与至多 4 次折返帧（每帧最多一次事件），出生位置按 ANIM 反退。
sub emit_reflected(x: fx, y: fx, angle0: angle, v0: fx, vr: fx,
                   walls: int, backstep: int) {
    var a: angle = angle0;
    var vx: fx = v0*cos(a);
    var vy: fx = v0*sin(a);
    var px: fx = x-vx*backstep;
    var py: fx = y-vy*backstep;
    var fx0: fx = px;
    var fy0: fx = py;
    var fa0: angle = a;
    var speed0: fx = v0;
    var switch_tick: int = NEVER;
    var t0: int = NEVER;
    var t1: int = NEVER;
    var t2: int = NEVER;
    var t3: int = NEVER;
    var age: int = 0;
    var n: int = 0;
    var scheduled: int = 0;
    var speed_changed: int = 0;

    // 出生即越界时先折回，并在出生帧改速。
    if px <= -192fx || px >= 192fx || py <= 0fx || py >= 448fx {
        speed_changed = 1;
        switch_tick = 0;
        speed0 = vr;
        var reflected: int = 0;
        if walls%2 != 0 && px < -192fx {
            px = -384fx-px; a = 180deg-a; reflected = 1;
        } else if walls/2%2 != 0 && px >= 192fx {
            px = 384fx-px; a = 180deg-a; reflected = 1;
        }
        if walls/4%2 != 0 && py < 0fx {
            py = -py; a = 0deg-a; reflected = 1;
        } else if walls/8%2 != 0 && py >= 448fx {
            py = 896fx-py; a = 0deg-a; reflected = 1;
        }
        fx0 = px; fy0=py; fa0=a;
        vx = vr*cos(a); vy=vr*sin(a);
        if reflected != 0 { n=1; px=px+vx; py=py+vy; age=1; }
    }

    // 至多一次改速事件 + 四次反弹；每轮直接跳到最近的墙接触帧。
    for event in 0..5 {
        if n >= 4 || age >= HORIZON { break; }
        var dt: int = NEVER;
        for axis in 0..4 {
            var dist: fx = px+192fx;
            var towards: fx = -vx;
            var inclusive: int = 0;
            var active: int = walls%2;
            if axis == 1 { dist=192fx-px; towards=vx; inclusive=1; active=walls/2%2; }
            if axis == 2 { dist=py; towards=-vy; active=walls/4%2; }
            if axis == 3 { dist=448fx-py; towards=vy; inclusive=1; active=walls/8%2; }
            if speed_changed == 0 { active=1; inclusive=1; }
            if active != 0 {
                var hit: int = NEVER;
                if dist < 0fx || (dist == 0fx && inclusive != 0) { hit=0; }
                else if towards > 0fx && towards*(HORIZON-age) >= dist {
                    // 除法被 HORIZON 约束，小分量也不溢出。
                    hit = (dist/towards) as int;
                    if inclusive == 0 || towards*hit < dist { hit=hit+1; }
                }
                if hit < dt { dt=hit; }
            }
        }
        if dt > HORIZON-age { break; }
        px=px+vx*dt; py=py+vy*dt; age=age+dt;
        if speed_changed == 0 {
            // 任一墙（含未武装墙）等于/越界即改速，下一轮同帧处理实际折返。
            switch_tick=age; speed_changed=1;
            vx=vr*cos(a); vy=vr*sin(a);
        } else {
            var event_bounced: int = 0;
            if walls%2 != 0 && px < -192fx {
                px=-384fx-px; vx=-vx; event_bounced=1;
            } else if walls/2%2 != 0 && px >= 192fx {
                px=384fx-px; vx=-vx; event_bounced=1;
            }
            if walls/4%2 != 0 && py < 0fx {
                py=-py; vy=-vy; event_bounced=1;
            } else if walls/8%2 != 0 && py >= 448fx {
                py=896fx-py; vy=-vy; event_bounced=1;
            }
            if event_bounced == 0 { break; }
            if scheduled == 0 { t0=age; }
            if scheduled == 1 { t1=age; }
            if scheduled == 2 { t2=age; }
            if scheduled == 3 { t3=age; }
            n=n+1; scheduled=scheduled+1;
            px=px+vx; py=py+vy; age=age+1;
        }
    }
    _ = fire(TH17_RICE, 13, fx0, fy0, speed0, fa0,
             STATIC_REBOUND(t0,t1,t2,t3,switch_tick,vr,walls), none);
}

// 短任务：在源发射帧读取 owner 当前位置与角度后发弹。
async sub emit_ray(bam: int, vr: fx, walls: int) {
    emit_reflected($self_x, $self_y, bam as angle, 1.5fx, vr, walls, 4);
}

// 一波固定方向扇：i=0..9，半扇偏角 mag*12.5°，偶数 i 取正、奇数 i 取负，中心 base。
// 源 etAngle mode1：%B 为组内基准，%A 为逐波增量。
sub fire_fan(base_bam: int, walls: int, rspd: fx) {
    for i in 0..10 {
        var mag: int = (i / 2) * 2 + 1;   // 1,1,3,3,5,5,7,7,9,9
        var off: int = mag * 2276;        // 12.5° ≈ 2276 BAM
        if i % 2 == 1 { off = 0 - off; }
        spawn emit_ray(base_bam + off, rspd, walls);
    }
}

// 源 Boss2_at：10 波，每波 10 发，间隔 wait(10)；%B 自 -90° 每波加 dinc。
// 波由 fire_fan spawn 的短任务在下一帧（源发射帧）实际发出；末尾 wait(1) 归还进入提前量。
sub boss2_at(dinc: int, walls: int, rspd: fx) {
    var base_bam: int = -16384;   // -90deg
    for w in 0..10 {
        fire_fan(base_bam, walls, rspd);
        wait(10);
        base_bam = base_bam + dinc;
    }
    wait(WORKER_LEAD);
}

// ---- 源 233 moveRand(60,4,2.0) + moveLimit(0,128,160,96) 逐帧配方 ----
// 实际限位 x∈[-80,80]、y∈[80,176]；方向内区为 ±w/4、±h/4，即 x±40、y 104..152；
// 速度从 2 线性降到 0。非阻塞，与源 wait(120) 并行。
sub arm_next_step() {
    var k: int = self_int(0) + 1;
    set_self_int(0, k);
    var speed: fx = 0fx;
    if k < 60 { speed = 2fx * ((60 - k) as fx) / 60fx; }
    var nx: fx = $self_x + self_fx(0) * speed;
    var ny: fx = $self_y + self_fx(1) * speed;
    if nx < -80fx { nx = -80fx; }
    if nx > 80fx { nx = 80fx; }
    if ny < 80fx { ny = 80fx; }
    if ny > 176fx { ny = 176fx; }
    move_vel_xy(0, nx - $self_x, ny - $self_y, EASE_LINEAR);
}

sub begin_move_dir(a: angle) {
    set_self_fx(0, cos(a));
    set_self_fx(1, sin(a));
    set_self_int(0, 0);
    arm_next_step();
}

sub move_rand() {
    // 源 233 的方向抽样；下列为未回到 [-32768,32768) 的 BAM 整数。
    var r: int = rand(65536) - 32768;
    var a: int = r / 3;
    if $self_x < -40fx {
        a = r / 3;
    } else if $self_x > 40fx {
        a = r / 3 + 32768;
        if a > 32768 { a = a - 65536; }
    } else {
        a = r / 4;
        var choose: int = rand(65536) % 3;
        if $player_x > $self_x {
            if choose == 0 { a = a + 32768; }
        } else {
            if choose != 0 { a = a + 32768; }
        }
    }
    if $self_y < 104fx {
        if a < 0 { a = -a; }
    } else if $self_y > 152fx {
        if a < 0 { a = -a; }
        a = -a;
    }
    // 原生 ±pi/2 护栏，epsilon 0.05 rad（约 522 BAM）。
    if a > -16906 && a < -15862 {
        if a < -16384 { a = -16906; } else { a = -15862; }
    } else if a > 15862 && a < 16906 {
        if a < 16384 { a = 15862; } else { a = 16906; }
    }
    begin_move_dir(a as angle);
}

sub card_wait(frames: int) {
    for i in 0..frames {
        wait(1);
        arm_next_step();
    }
}

async sub pattern() {
    wait(OPENING_BUFFER);
    // 源入口无上一段残弹，etCancel/etClear 略；moveLimit 由 arm_next_step 逐帧施加。
    wait(SOURCE_PREVIEW - WORKER_LEAD);
    var walls: int = 3;      // Easy: 源 mask 12 = L|R
    var rspd: fx = 2fx;      // E/N 反弹后 2.0
    var dinc: int = 55;      // 0.005236 rad ≈ 55 BAM（E/N）
    var rank: int = global(GVAR_RANK);
    if rank >= 1 { walls = 7; }                // N/H/L: 源 mask 13 = L|R|U
    if rank >= 2 { rspd = 2.4fx; dinc = 73; }  // H 反弹 2.4，0.006981 rad
    if rank == 3 { rspd = 3fx; dinc = 91; }    // L 反弹 3.0，0.008727 rad
    loop {
        boss2_at(dinc, walls, rspd);           // 组 A：%A=+dinc
        move_rand();
        card_wait(GROUP_WAIT);
        boss2_at(0 - dinc, walls, rspd);       // 组 B：%A=-dinc
        move_rand();
        card_wait(GROUP_WAIT);
    }
}

async sub boss_main() {
    // 120 练习缓冲 + 源 setInvuln(120) + 启动余量；缓冲内本体不掉血。
    set_invuln(242);
    // 外围 Boss() 的 setHurtbox(40,40)/setHitbox(48,48)，正方形取内切圆半边长。
    set_hitbox(24fx);
    set_hurtbox(20fx);
    // 源显示 16200、下一线 2200 -> 普通可削 14000；本段到 0 结段。
    phase_begin(0, pattern, TIME_LIMIT, 0);
    wait_spell();
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0fx, 128fx, 14000, 0, 0, 0, boss_main);
    loop { wait(600); }
}
