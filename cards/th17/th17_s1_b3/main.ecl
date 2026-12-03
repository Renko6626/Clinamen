// TH17 v1.00b st01bs.ecl Boss2（关底第二非符）。源：st01bs.ecl.txt:168-234，
// 攻击子程序 Boss2_at：236-290。源入口映射到卡帧约 123（120 帧练习缓冲 + 源自身
// 90+30+60 帧前奏）；phase 计时 1920 = 源 1800 + 缓冲 120。
const TIME_LIMIT: int = 1920;
const OPENING_BUFFER: int = 120;
const SOURCE_PREAMBLE: int = 180;
const TH18_SHARD: int = 512;

// 源 EX ACCEL(0x4)：a=120，r=0.05 px/帧²，角参数 -999999 取当前弹角。
// 前面的 EX WAIT(0x80000000) 让效果链先停 100/100/60/40 帧。
// ANIM(0x2) 出生反退 position -= 4*velocity 已并入 sh_dist，其余出生表现省略。
xformdef SHARD_MOTION(accel_delay: int) {
    wait(accel_delay);
    @120 set_accel(0.05fx);
    set_accel(0fx);
}

// 源 Boss2_at：每帧发一波 N 路固定环（etAim mode 3），基角 %A 每帧减
// 0.16676648 rad（约 1739 BAM），共 $I0 帧。etSprite 类型 10 → 目标 SHARD，色 6。
async sub shot_wave(base: angle, frames: int, ways: int, speed: fx, accel_delay: int) {
    sh_reset(0);
    sh_sprite(0, TH18_SHARD, 6);
    sh_ring(0, 1);
    sh_aim(0, 0);
    sh_count(0, ways, 1);
    sh_speed(0, speed, 0fx);
    sh_offset(0, 0fx, -16fx);
    sh_dist(0, 16fx - 4fx * speed);
    sh_xform(0, SHARD_MOTION(accel_delay));
    var a: angle = base;
    for i in 0..frames {
        sh_angle(0, a, 0deg);
        sh_fire(0);
        a = a - 1739bam;
        wait(1);
    }
}

// 源 412 moveRand(60,4,1.0) 的逐帧配方，限位来自 moveLimit(0,128,280,96)：
// 实际位置 x∈[-140,140]、y∈[80,176]，方向分区使用 ±w/4、±h/4。
// int 槽 0 存步数，fx 槽 0/1 存逻辑单位方向。目标移动在 ECL 之后积分，
// 所以提前武装下一源运动 tick 的位移。
sub arm_next_step() {
    var k: int = self_int(0) + 1;
    set_self_int(0, k);
    var speed: fx = 0fx;
    if k < 60 { speed = (60 - k) as fx / 60fx; }
    var nx: fx = $self_x + self_fx(0) * speed;
    var ny: fx = $self_y + self_fx(1) * speed;
    if nx < -140fx { nx = -140fx; }
    if nx > 140fx { nx = 140fx; }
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
    // 源 412 的方向抽样；下列为未回到 [-32768,32768) 的 BAM 整数。
    var r: int = rand(65536) - 32768;
    var a: int = r / 3;
    if $self_x < -70fx {
        a = r / 3;
    } else if $self_x > 70fx {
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

sub move_wait(frames: int) {
    for i in 0..frames {
        wait(1);
        arm_next_step();
    }
}

async sub pattern() {
    wait(OPENING_BUFFER);
    // 源 Boss2 入口以 etClear 路径清上一段弹（动物灵掉落已批准省略，不产生道具）。
    clear_bullets_at($self_x, $self_y, 640fx, 0);
    // 源 90 + 30 + 60 帧动画/音效前奏：保留等待，动画与音效省略。
    wait(SOURCE_PREAMBLE);

    var count: int = 60;
    var inc: int = 10;
    var limit: int = 200;
    var ways: int = 1;
    var speed: fx = 1.5fx;
    var accel_delay: int = 100;
    var rank: int = global(GVAR_RANK);
    if rank == 1 {
        count = 200; inc = 20; limit = 300;
    }
    if rank == 2 {
        count = 200; inc = 20; limit = 300; ways = 2; speed = 2.5fx; accel_delay = 60;
    }
    if rank == 3 {
        count = 200; inc = 20; limit = 300; ways = 3; speed = 3.0fx; accel_delay = 40;
    }

    loop {
        // 源：(%ANGLE_PLAYER - pi/6) + %RANDF2 * (pi/45)，RANDF2∈[-1,1]。
        var jitter: int = (rand(65536) - 32768) * 728 / 32768;
        var base: angle = atan2($player_y - $self_y, $player_x - $self_x) - 30deg
            + (jitter as angle);
        spawn shot_wave(base, count, ways, speed, accel_delay);
        wait(120);
        move_rand();
        move_wait(60);
        if count <= limit { count = count + inc; }
    }
}

async sub boss_main() {
    // 120 帧练习缓冲 + 源 setInvuln(120) + 启动偏移；缓冲期内 Boss 不能被提前削血。
    set_invuln(242);
    // 外围 Boss() 的 setHurtbox(40,40)/setHitbox(48,48)，正方形取内切圆半边长。
    set_hitbox(24fx);
    set_hurtbox(20fx);
    // 普通可削 12000 = 源显示 14400 − 下一线 2400。
    phase_begin(0, pattern, TIME_LIMIT, 0);
    wait_spell();
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0fx, 128fx, 12000, 0, 0, 0, boss_main);
    loop { wait(600); }
}
