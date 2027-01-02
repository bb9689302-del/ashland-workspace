# 美术给程序 · S1 可读性参数表 v1.0（亮色勾边，main/art，2026-12-23）

> **supersedes：`handoff/art_s1_readability_params_20261223.md`（v0.9 的深色勾边 `#241F2B` 系不满足 LAW-1502「与 `#3A3342` 明度差 ≥40%」，作废）。**
> 口径：LAW-1502 §1 S1-A 第 2 条 + A-069-GLM §9；`project/config/s1_visual.json::outline/ao` 已按亮色勾边实现（`outline_fx.gd::rel_luma_contrast = (Lmax−Lmin)/(Lmax+Lmin) ≥ 0.40`）。本表与现表值一致，若要微调**只改 `s1_visual.json`，不改代码**。

## 1. 常驻勾边（outline，亮色）

| 实体类 | 勾边色 | 对 `#3A3342` 相对明度差 | 源宽/屏显 | 说明 |
|---|---|---|---|---|
| 玩家 | `#FFE9C4`（暖白） | ≈0.69 ✅ | 常驻 1px / 悬停·选中 2px | 与 `sel_outline_color #FFF3D8` 叠加金环 |
| 搭子 | `#FFB25C`（暖橙） | ≈0.54 ✅ | 同上 | 与玩家区分靠色相 |
| 敌对（腐犬） | `#F2665E`（告警红） | ≈0.45 ✅ | 同上 | 危险主识别仍是剪影 + 荧光青机制标志，红勾边不替代 |
| 可交互资源 | `#E9D48C`（淡金） | ≈0.62 ✅ | 1px（可交互/悬停 2px） | 与现有悬停金环叠加 |
| 建筑 | `#A79BB5`（neutral） | ≈0.48 ✅ | 1px | 不上亮色 |
| 掉落物 | `#E9D48C` | ✅ | 1px | 同资源 |

- **禁纯黑**（`outline_fx.is_pure_black` 校验）；bg_ref = `#3A3342`；`outline_alpha 0.92`、`highlight_alpha 1.0`。
- 描边为纯视觉层，**不得放大点击/拾取/建造命中**（仍 24px 命中半径）。

## 2. rim / 接触 AO（与现表一致，可留待后续调）

- rim：本批不做（不挡验收）；后续若加，玩家左上冷白/右下弱暖、搭子极弱暖橙，alpha ≤0.35，不得霓虹化。
- 接触 AO：`fx/shadow_soft.png`，`height_ratio 0.32`、`y_offset_px 1.0`、`alpha 0.85`；宽按实体类 `width_px`（player/partner/threat 44、tree 92、rock 40、grass 26、item 22、campfire 34、loot_drop 24）；锚点对齐脚底 FEET_OFF，只 setup 定一次（不随逐帧 bbox 抖）。

## 3. 待办（美术侧）

- 同机位 before/after 对照（zoom 1.2、1280×720、密菌/湿菌/焦壳/开阔/路径/营地/夜袭雾）实测后出 `art/raw/candidates_v2/20261223_s1_readability_pack/`，若需微调色/宽只改 `s1_visual.json` 表值并在此表升 v1.1。