// Sub94 的狂暴尾段练习。ex_ins_call(16, 0/1) 以零剩余血量计算发射参数。
const TIME_LIMIT: int = 1200;
const SPELL_ID: int = 130;
const BOSS_HP: int = 9000;
const RICE: int = 64;

xformdef BOUNCE1 { bounce_arm(7, 1); }

async sub pattern() {
    wait(120);
    set_invuln(0);
    sh_reset(0);
    sh_sprite(0, RICE, 6);
    sh_aim(0, 0);
    sh_ring(0, 1);
    sh_count(0, 88, 1);
    sh_speed(0, 2.0fx, 0fx);
    sh_xform(0, BOUNCE1);

    loop {
        // 原作狂暴时的发射矩形宽 320、高 128，中心为场内 (0, 96)。
        var x: fx = 1.25fx * rand(256) - 160fx;
        var y: fx = 0.5fx * rand(256) + 32fx;
        sh_offset(0, x - $self_x, y - $self_y);
        sh_angle(0, rand(65536) as angle, 0deg);
        sh_fire(0);
        wait(41);
    }
}

async sub boss_main() {
    set_invuln(65535);
    set_hitbox(18.67fx);
    set_hurtbox(28fx);             // NC 56×56 受击框按半宽近似为圆。
    spell_begin(0, SPELL_ID, pattern, TIME_LIMIT, 0, 0, 0);
    wait_spell();
    set_invuln(65535);
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0fx, 80fx, BOSS_HP, 0, 0, 1, boss_main);
    loop { wait(600); }
}
