// TH16 v1.00a Stage 5 道中 wave：st05.ecl.txt::MainSub00:990-1051。
// 三组环形编队（中心 (0,128)/(64,128)/(-64,128)），每组 5 只绕半径 64 的 ECir00 + 1 只中心。
// 外壳：validation.md 独立无敌段；源时间从 pattern 的 OPENING_BUFFER 之后起算。

const TIME_LIMIT: int = 774;
const OPENING_BUFFER: int = 120;

// 时间轴（源帧，MainSub00 进入为 0）：
// 环 1: 0,10,20,30,40,50(中心) + wait80 -> 130
// 环 2: 130..180 + wait80 -> 260
// 环 3: 260..310 + wait100 -> 410 返回
// 尾弹：环 3 中心敌 310+60+10+19*10 = 570（Lunatic 最晚一发）。
// 源段估计 650（准备/排程/尾弹），卡时限 120+650+4=774。
async sub pattern() {
    wait(OPENING_BUFFER);

    // 行 993-1011: %C=0, %D=128；角度 -1.5707964, 0.9424778, 3.455752, -0.31415927, 2.1991148。
    spawn_on_ring(0fx, 128fx, -90deg); wait(10);
    spawn_on_ring(0fx, 128fx, 54deg); wait(10);
    spawn_on_ring(0fx, 128fx, 198deg); wait(10);
    spawn_on_ring(0fx, 128fx, -18deg); wait(10);
    spawn_on_ring(0fx, 128fx, 126deg); wait(10);
    spawn_center(0fx, 128fx);
    wait(80);

    // 行 1012-1029: %C=64；角度 -1.5707964, -4.0840707, -6.5973444, -2.8274333, -5.3407073。
    spawn_on_ring(64fx, 128fx, -90deg); wait(10);
    spawn_on_ring(64fx, 128fx, -234deg); wait(10);
    spawn_on_ring(64fx, 128fx, -378deg); wait(10);
    spawn_on_ring(64fx, 128fx, -162deg); wait(10);
    spawn_on_ring(64fx, 128fx, -306deg); wait(10);
    spawn_center(64fx, 128fx);
    wait(80);

    // 行 1031-1049: %C=-64；角度与环 1 相同。
    spawn_on_ring(-64fx, 128fx, -90deg); wait(10);
    spawn_on_ring(-64fx, 128fx, 54deg); wait(10);
    spawn_on_ring(-64fx, 128fx, 198deg); wait(10);
    spawn_on_ring(-64fx, 128fx, -18deg); wait(10);
    spawn_on_ring(-64fx, 128fx, 126deg); wait(10);
    spawn_center(-64fx, 128fx);
    wait(100);
}

async sub control() {
    set_invuln(65535);
    set_enemy_flag(ENEMY_NO_BODY, 1);
    phase_begin(0, pattern, TIME_LIMIT, 0);
    while spell_timer() >= 0 {
        check_deaths();
        wait(1);
    }
    loop { wait(1); }
}

sub main() {
    _ = spawn_enemy(0fx, 0fx, 1000, 0, 0, 0, control);
    loop { wait(600); }
}
