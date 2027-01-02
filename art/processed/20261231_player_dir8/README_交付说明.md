# 玩家八向静态切片交付说明（2026-12-31）

## 交付清单

- 源（只读）：`deliveries_refs/dir8_player_20261231_holopix/player_dir8_sheet_2048.png`（2048×2048 RGBA，alpha 全 255，黑底不透明）；`player_dir8_walk_preview_1440_24fps.mp4`（1440×1440，24fps，124 帧，黑底，8 向同屏原地步行预览）。
- 成品切片：`slices/<dir>.png`，共 8 件，透明底 RGBA，脚底居中、留 10px 边；manifest 见 `manifest.json`。
- QA 证据：`../20261231_player_dir8_qa/`（方向标注联系表、深底抠底合成、基线对照、MP4 抽帧与周期分析）。

## 方向映射（row_order 口径，引擎按此映射，不依赖格位）

| dir | 格位 | 朝向 | dir | 格位 | 朝向 |
|---|---|---|---|---|---|
| s | top-center | 正面(南) | n | bot-center | 背面(北) |
| sw | top-left | 左前(西南) | ne | bot-right | 右后(东北) |
| w | mid-left | 左侧(西) | e | mid-right | 右侧(东) |
| nw | bot-left | 左后(西北) | se | top-right | 右前(东南) |

镜像对：w↔e、sw↔se、nw↔ne；四角为真 3/4 视角，无假斜向、无错向。

## 判定结论

- **静态 8 帧：质量通过（可作 idle/待机帧与 walk 帧0）**。身份与立绘源一致：护目镜帽、卷铺盖背包（残火暖光小灯）、蓝工装、棕靴、工具腰带/腰包；头身约 2.2 Q 版；lum 阈值羽化抠底 + 半透明边去黑溢色，深/浅底合成未见黑边/白边/残底/纯黑描边。manifest 暂 `final=false`，待 DS 实机确认后置位。
- **不可冒充 walk 多帧动画**：每向仅 1 帧；walk 需 6–8 帧/向 @12fps（`project/config/s2_actor_dir8.json` 口径）。
- **MP4 不能作 walk 帧来源**（详见验收文档 `handoff/art-design/验收_player八向_20261231.md`）：无严格无缝循环、h264 柔化/振铃、8 向同屏需逐帧抠底对齐；仅留作动作参考。

## 接入建议（DS 复核，不改配置前不入库）

- 切片按 `target_h_px=40` 等比缩放，脚底锚点 `[24,48]`（anchor_norm 0.5,1.0）；整 bbox 身高差来自迈步腿姿与视角，按躯干/脚底对齐即可，不必按整 bbox 齐高。
- 当前 `s2_actor_dir8.json` 仍为 `bridge_t086 / final=false`；真帧替换由 DS 改 profile tex/frames/row_order 后复跑 `s2_actor_dir8_test.gd`。

## 缺件

1. 逐向 walk 序列 6–8 帧/向 @12fps，可无缝循环，透明底或干净可抠纯色底，8 向齐全。
2. （可选）idle 呼吸/微动 1–2 帧；当前静态帧可先顶替。
3. attack/gather/hit 序列本批源交付未含，仍沿用桥接占位。
