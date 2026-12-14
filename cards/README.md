# 卡库

成品按来源放置，训练、评测和预览共用 `stgtrain.cards` 加载器：

```text
cards/
  th06/<卡ID>/       东方红魔乡转写卡
  th07/<卡ID>/       东方妖妖梦转写卡
  th14/<卡ID>/       东方辉针城训练卡
  th15/<卡ID>/       东方绀珠传训练卡
  th16/<卡ID>/       东方天空璋训练卡
  th17/<卡ID>/       东方鬼形兽转写卡
  th18/<卡ID>/       东方虹龙洞转写卡
  synthetic/<卡ID>/ 合成变体与从零设计的练习卡
```

原作卡只包含 `main.ecl`、必要的辅助 `.ecl` 与 `meta.toml`。生产资料与任务日志留在[transcribe](../transcribe/README.md)，不因训练用途再复制卡目录。源码路径改变，卡ID保持不变；评测清单仍按ID引用。

## 分类与选择

来源由 `source` 表示；题材用 `tags`，合成方式用 `generation_mode`，有底子时保留 `base_card`。现有专项卡的 `synthetic_kind`、`family` 继续使用。一般从零合成使用 `source="synthetic"`、`generation_mode="standalone"`，无需伪造原作引用或底子。

`enabled=false` 的卡默认不进入训练、评测或批量预览。要研究暂停卡，可显式读取单卡路径或在Python调用 `discover(path, include_disabled=True)`；不再建quarantine目录。`split="held-out"` 的从零合成卡排除训练起点；其他实验评测划分继续由 `eval/splits*.toml` 指定，已有变体的底子留出规则保留。

```toml
[env]
cards_dir = "cards"
card_pool = "verified"
shooting_enabled = true
card_filter = { sources = ["th06", "synthetic"] }
```

`card_pool = "verified"` 只选择显式 `verified=true` 的卡；`card_pool = "full"` 也开放尚未独立审核的草稿，缺省标记视为未验证。两者均跳过 `enabled=false`。自机射击由 `shooting_enabled` 独立控制（默认 true）；原作 ECL 已统一成可击破版本，纯躲弹配置通过禁射保留原作自身的受击规则。默认配置选择 verified；历史配置或直接调用中显式指定 cards_dir、未写 card_pool 时，保持旧的全池行为，包括自定义卡库与旧打包目录。

| 来源 | 卡数（含暂停） | verified |
|---|---:|---:|
| TH06 | 166 | 166 |
| TH07 | 2 | 2 |
| TH14 | 124 | 0 |
| TH15 | 128 | 0 |
| TH16 | 110 | 0 |
| TH17 | 122 | 122 |
| TH18 | 110 | 6 |
| synthetic | 50 | 50 |

全库 812 张，其中 verified 346 张。扣除 3 张暂停合成卡，verified 启用 343 张，full 启用 809 张。[TH07](../transcribe/th07/README.md) 已收录一面开场编队和六面华灵。TH17 的收录与搁置边界见[本作指南](../transcribe/th17/README.md)。

`card_filter` 可用 `sources`、`tags`、`ids`、`exclude_synthetic_kinds` 四个字符串列表；空列表不限制，tags为全部匹配。只选TH18可写 `sources=["th18"]`；指定tags/ids时须同步选择该卡集合适用的评测清单。旧T2–T4配置用 `exclude_synthetic_kinds=["laser_specialist"]` 保持只加30张变体的范围；T5及后续混合配置包括17张启用的专项卡。默认配置加载整个 verified 池。

旧checkpoint中的已知 `cards` / `cards-synthetic` / `cards-laser-specialist` 配置由配置读取器转换，现行配置使用新路径与筛选项；没有旧路径软链。旧作业有多个输入目录时，复评须提供完整的历史卡树；要明确改用现行脚本，可在评测入口指定 `--cards-dir cards`。直接调用 `discover("cards")` 会发现全部启用卡，读取实验配置时应调用 `configured_cards(cfg["env"])`。`eval_ckpt --cards-dir` 显式覆盖目录时清空原筛选条件。

本轮 `verified` 的初始成员沿用原正式库。TH06 与 TH18 的原独立审核笔记分别保存在各作的 `transcribe/<source>/notes/`；可击破迁移的机器验收范围见[迁移说明](../transcribe/README.md#可击破迁移)。后续新卡通过实射验收后用 `--step collect` 收入 full，同版完成独立审核后用 `--step promote` 升为 verified。见[收卡入口](../transcribe/README.md#检查与结果)。

## 使用与出处

转写/生成结果收进本库后，可用于目标引擎预览、PPO训练和评测。训练输出checkpoint，再导出ONNX供游戏插件使用；游戏插件不直接加载这些卡来替换原作攻击。

原作转写卡只包含按原作数值重写的本引擎脚本与元数据，不包含原作程序、素材或ECL原文。TH06/TH18出处见各卡 `origin` / `source_ref`；原作版权归上海アリス幻樂団 / ZUN。合成变体如实保留底子来源，从零创作不伪称原作。
