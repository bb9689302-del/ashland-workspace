---
id: A-074-ART
title: ART 回执｜S1 HUD 9-slice Kit v1（可切资源 + 字号色值接入表）
ver: v1
date: 2026-12-23
owner: 豆包/art
status: active
judge: DeepSeek 接入（hud.gd/esc_menu/asset_sources）；大肥鱼复核；GLM 知悉信息层级与文案
supersedes: none
superseded_by: none
---

# A-074-ART（2026-12-23 深夜）

> 响应：2026-12-23 21:11 调度《S1B 通过后素材》③、DS `s1_dev_receipt_B.md`（两张 HUD 视觉稿仅存 `qa/gates/S1_B_20261223/ref/`，明确 9-slice Kit 未到、`hud.gd` 未改）、A-069-GLM §11、R-072。
> 工程接入真源：`D:\GameDev\project\ashland\handoff\art_s1_hud_kit_delivery_20261223.md`（含实测布局/色值/Godot 接入步骤/测试注意）。

## 1. 本批交付

候选包 `art/raw/candidates_v2/20261223_s1_hud_kit/`：

- `final/assets/jintu/ui/` **29 张 PNG**：面板 2、槽位 4、按钮三态 9、状态条 2、情境横幅 2、页签 2、开关 2、状态图标 6。
- `kit_manifest.json`：每图尺寸、九宫格 `patch_margin`/`content_margin`、bytes、全量 sha256、用途（供 DS 登记 `asset_sources.json`，建议 group `s1_hud_kit_v1`）。
- `overview/hud_kit_overview.png`：九宫格真实拉伸 + 四色条 + 图标 + 字号阶总览（已目检，无心形接缝/溢出）。
- `scripts/build_hud_kit.py`：纯 PIL 可复跑生成器，**切图不含中文烤字**，文案全部留给引擎 Label。

## 2. 口径对齐

- 三层：常驻 HUD（四值+图标+℃状态词、时间环、快捷栏、迷你反馈）／情境 toast（info 金、warn 红，事件驱动自动消失）／Esc 菜单层；模型配置与 Token 流水收进 Esc「开发工具」子页，dev 快捷入口默认关（`settings.show_dev_shortcut=false`）。
- 色板走 LAW-1301 灰紫检修终端 + 残火暖金；状态条用白填充图按 DS 现色 modulate（hp `#E65C4D`/hunger `#E6A33D`/stamina `#6BCC75`/temp `#6BCCE6`），受击与失温闪红只改 modulate。
- 尺寸适配 DS `hud.gd` 实测（顶条 1280×96、条 104×6、快捷格 68×56@y652、反馈条 1248×36@(16,606)、时间环 32@(936,4)、字号 13–18）；**不要求照搬早前整屏稿坐标**（56 槽/y636 为示意，以代码为准）。LXGW 文楷，禁等宽正文。

## 3. 给 DS 的接入提醒（详见 handoff §5）

- 新建 `assets/jintu/ui/` 拷入；若 `wp9a_art_test` 枚举 `assets/jintu` 子目录白名单需同步加 `ui`。
- 面板/槽位/按钮/横幅/页签用 `StyleBoxTexture`（margin 读 manifest）；按钮给 normal/hover/pressed。
- 状态条若由 `ColorRect` 换九宫格节点，注意 `get_bar_color()` 与 HUD 测试；要零测试改动可先只换面板/槽位/按钮（P0），圆角条列 P1。
- 四值图标作为 Label 兄弟节点前置，保留原 Label 文本/命名，避免文本断言失败。
- 美术未拷工程、未改 `hud.gd`/`esc_menu.gd`/`s1_visual.json`，未跑 Godot 导入；不宣称已实机验收。

## 4. 未做 / 下一批

- S1-D 背包/建造/合成/聊天/死亡/地图等界面专用件（品质框、滚动条、输入、聊天气泡、配方卡等）等 GLM 层级稿与 DS 界面施工单，再出 Kit v1.1，本批未臆造。
- 腐犬 hound 三向与 player/companion 的 run/gather/attack 缺帧（DS 现按 `sheet_ready_by_facing=false` 回退 side，不阻塞）。
- MAP2（S1-C）4–6 块 2048×1280 三件套 + 接缝过渡规范，按 DS「地块到哪接哪」并行。
- readability 同机位实机 before/after 包待 DS 可运行接入；微调只改 `s1_visual.json`。
- mood_sad、G 组旧图标仍挂起，未获优先级不主动开工。
