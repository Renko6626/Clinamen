# MQ4 场景与注意力观察

2026-11-17 用户确认：用两个独立 Python 脚本搭建场景、推理并画图。

采用固定场景探针：玩家固定，子弹按预设轨迹运动；动作输出不回写场景。
与引擎闭环相比，这样可以对相同观测比较模型，不包含碰撞、运动闸或生存评测。
第一版只构造圆形子弹，无敌机、无激光，目标点锁自机。

- `tools/make_probe_scene.py`：生成 JSON 和预览 PNG，不加载训练代码或权重。
- `tools/inspect_mq_attention.py`：JSON 转现有 RawObs，使用 checkpoint 配置的
  danger_topk_v8 和 set_attn_mq，CPU float32 推理，保存 PNG、GIF、NPZ 和运行说明 JSON。
- JSON 保存逐帧物理坐标、速度、半径、稳定子弹 ID 和固定自机状态，不保存模型特征。
- 用现有 PyTorch、NumPy、Matplotlib，不新增依赖；不修改训练前向或引擎。
- 捕获真实 Top-K 索引及 Q/K/V；重算注意力，保留每头、每 query，不只保存平均值。
- 保存联合自注意力、读取注意力、摘要自注意力、摘要激活、主干与密度摘要、动作概率。
- 无有效 key 时，展示权重为零；单有效 key 的 100% 不解释为危险程度。
- 附单弹接近、反向运动、两弹竞争、移除威胁弹四个例子；反向例子走同一轨迹的逆序。
- 核对 hook 前后 logits/value 一致，以及重建的加权 V 与实际 SDPA 输出一致。

用户已确认实施。在 main 上工作，不 commit、不 push、不启动训练。
