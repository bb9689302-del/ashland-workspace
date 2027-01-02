---
id: A-126-ENG
title: S2.1步1_WL缺件小样_v1_资产清单与联系表_时间承诺
ver: v1
date: 2027-01-02
owner: 豆包
status: active
judge: 待 Muse / host 判 WL 缺件小样（小样判过才进场景）
stage: S2.1
supersedes: []
superseded_by: null
---

# A-126-ENG · S2.1 步1：WL 缺件小样 v1 + 资产清单/联系表/缺件清单 + 时间承诺

（回应外部复核 Muse 2027-01-02「方案有条件通过 + 三条件 + host 要求把现有美术资产整理进 GitHub」；按 LAW-1801 同步）

## 0. 时间承诺（写进回执）

| 交付 | 承诺时间 | 状态 |
|---|---|---|
| ① 缺件小样 v1（WL 地表 8 张 + 7 件切片 + 尺度标注小样图）+ 资产清单 + 联系表 + 缺件清单，同步 GitHub | **2027-01-02 23:59（CST）前** | 本回执即随本次提交进仓（2027-01-02 约 23:0x 前完成，tag `v20270102_s2.1_wl_asset_sample`，commit 见 §6） |
| ② 出生点一屏整屏（1280×720 真跑截图 + 同步 GitHub） | **小样判过后 24 小时内**（预计 2027-01-03 内，以 Muse 判过时刻起算） | 等小样判决；步2 停 |

## 1. 口径遵守

- 本轮**没写任何新玩法代码、没改 config**（`s2_world_grid.json` / `s2_world_objects.json` 仍是 draft）；步2 停。
- 只新增：WL 小样 15 张（`assets/jintu/s2_1/ground/wl01..wl08`、`assets/jintu/s2_1/props/wl_*` 7 张）、切图脚本与原生切片（`art/processed/20270102_s2_1_wl_asset_sample/`）、小样审核图（`project/qa/gates/S2.1_wl_asset_sample_20270102/`）、资产台账（`docs/art_inventory/`）、补进的真源板 40 张（`art/raw/ref_desktop_20261229_night/`）。
- 尺度表（2027-01-02 已判）：1 格 = 48×24 px 菱形，高 1 格 = 24 px，角色站高 2 格 = 48px。7 件道具全部按此缩放后再出小样。

## 2. 缺件小样 v1（条件 1：先补缺件再拼屏）

审核图（随仓）：
- `project/qa/gates/S2.1_wl_asset_sample_20270102/wl_ground_sample.png` —— 8 张地表 ×3 倍 + 拼块 QA（18×14 格、base 成簇）+ 4 条说明
- `project/qa/gates/S2.1_wl_asset_sample_20270102/wl_props_sample.png` —— 7 件按目标 px 1:1 摆进 48×24 菱形网格，蓝菱形=占地、橙字=目标高、标切片尺寸→目标尺寸 + 48×48 玩家参考 + 尺度表对照条
- `_qa_patch_2x.png` —— 地表拼块 QA 原图

### 2.1 WL 地表 48×24（8 张：4 base + 4 accent）

真源：`art/raw/candidates_v2/20261230_s2_wl_ground48x24`（Gemini d4318d6c 满铺材质板工艺样，wl01–wl08）。本轮用 wl01–04 的细节（L/L_mean）统一到同一沙色 (178,141,98) 重建成 4 个 base kind，**base 亮度 147.2 / 145.0 / 146.0 / 145.2，相邻差 ≤1.5%**，sd 1.63–3.69；wl05–08 原色留 accent（133.3 / 103.3 / 120.5 / 129.2）。拼块 QA 读成一片连续沙地，无棋盘噪点。

### 2.2 WL 道具 7 件（真源板 `ref_gemini_20261229/Gemini_Generated_Image_97b958403a913c5b.jpeg` 底排切出）

| id | 中文 | 原生 px | 目标 px | 缩放 | 目标高（格） | 占地 |
|---|---|---:|---:|---:|---:|---|
| wl_tarp_shack | 篷布棚屋 | 171×144 | **114×96** | ×0.667 | 4.0（96px） | 2×2 |
| wl_pump_generator | 泵机发电机 | 170×134 | **46×36** | ×0.269 | 1.5（36px） | 1×1 |
| wl_dead_tree | 枯树 | 169×195 | **83×96** | ×0.492 | 4.0（96px） | 1×1（冠可溢 2×2） |
| wl_rock_pile | 石堆 | 171×140 | **44×36** | ×0.257 | 1.5（36px） | 1×1 |
| wl_watchtower_scaffold | 瞭望架 | 171×166 | **124×120** | ×0.723 | 5.0（120px） | 2×2 |
| wl_ruin_arch_rebar | 岩拱残墙 | 170×170 | **72×72** | ×0.424 | 3.0（72px） | 2×2 |
| wl_pickup_truck | 皮卡（板底排第 5 件，本屏可不进） | 170×118 | **69×48** | ×0.407 | 2.0（48px） | 2×1 |

工艺：4 阶二维多项式拟合板底渐变 → 残差+暖度出 mask → 中值滤波 → 底排连通域 7 件 → 补洞 → 前景色外扩 4px 渗色 → 灰度羽化 → 裁紧 → LANCZOS 缩到目标 px。锚点 = bottom_center（脚底=物件原点）。脚本 `art/processed/20270102_s2_1_wl_asset_sample/tools/cut_wl_props.py`、`build_sample_sheets.py`；原生切片在 `props_native/`、`ground_native/`，清单 `manifest_props.json`、`manifest_ground.json`。

## 3. 现有美术资产整理进 GitHub（host 要求 a/b/c）

全部在 `docs/art_inventory/`，随本次同步进仓：

- **a) 资产清单** —— `docs/art_inventory/README.md`（主文）+ `art_inventory.csv` / `art_inventory.json`（逐文件 460 条：游戏内资产 293 + 真源板 167；每条含路径、生态、状态 final/temp/小样/作废/源板、当前 px、尺度表目标 px）。
  - 生成器 `tools/bin/build_art_inventory.py`、`build_art_inventory_readme.py`（可复算）。
  - 核心结论：s2_1 物件 74 件（OA 54 / MU 20；final 48 / temp 26）+ WL 小样 15 件；角色世界贴图只有 48×48 临时帧；旧件 52 张作废待清退；decal 16 张（OA）本轮藏。
- **b) 缺件清单** —— `docs/art_inventory/missing_assets.md`（逐件：缺什么 / 打算从哪切或怎么生成 / 切不出来怎么替代；见 §4）。
- **c) 联系表（8 张，`docs/art_inventory/contacts/`）**：
  - `contact_wl.png`（WL 地表 8 + 道具 7 + 旧 WL 件 + WL 真源板）
  - `contact_oa.png`（OA final 39 / temp 15 / decal 16 / 旧 OA 地表）
  - `contact_mu.png`（MU final 9 / temp 11 / 旧 MU 占位）
  - `contact_chars.png`（八向 temp 11、人设 14、HUD 情绪 6、阴影 4、图标 5）
  - `contact_ui.png`（ui_s2 26 + jintu/ui 29）
  - `contact_legacy.png`（旧 S1 道具 / proto / sheets / 旧 MAP / intake 存档）
  - `src_20261229_doubao.png`、`src_20261229_gemini_new.png`（本轮补进的 40 张真源板）

### 3.1 只在 host 电脑其它目录、没进工作区的资产（单列）

| 位置 | 内容 | 处理 |
|---|---|---|
| 旧工作区 `D:\GameDev\project\ashland-s2\art\raw\ref_desktop_20261229_night\`（豆包 19 + gemini_new 21 + manifest.csv） | 40 张 12-29 夜 host 批次真源板 | **本轮已由我补进工作区** `art/raw/ref_desktop_20261229_night/`（sha1 逐张校验 41/41 一致），随本次入仓，不再需要 host 动手。其中 3 张是 WL 缺的料：`5eecb604.png` WL 掩体/据点板（掩体四状态+墙/门/地基/吊臂/天线/电缆箱）、`5eecb604 (1).png` WL 残骸屏障板（沙袋墙/铁丝网/管道 各 3 状态+小件）、`5eecb604.jpeg` WL 采集物四状态板（合金残骸矿/砂岩铁矿脉/机电核心 + 4 类掉落物）。另含 OA 桥整件 `d4318d6c (1).png`、MU 菌化桥整件 `746d1e4b (1).png`。**均未切片**，状态=源板未切。 |
| `C:\Users\86182\Desktop\待清理区_20261231\` | 17 个弃件子目录 + 台账.csv（旧占位 A112 包、intake 否决件、重复副本、旧智谱批、S1 旧怪物腐犬等） | 未入仓（弃件区，按 2026-12-31 口径不补）；host 指名某件再补 |
| `D:\GameDev\project\ashland-s2\art\raw\candidates_v2\20261228_s2_p0_wl_oa_slice\` | 49 张 A112 旧 P0 占位试验包 | 未入仓（已判不作为美术） |
| `C:\Users\86182\Desktop\新增美术资产\` | 空目录（0 文件） | 未入仓；host 放图后提示一句即补 |

## 4. 缺件里「切不出来、要 host 补资产」的（回答 host 先回的问题）

1. **wl↔oa、wl↔mu 过渡带 tile（4–8 张 48×24）** —— 全库真源都是单生态/整件，**无任何过渡带源，切不出来**。请 host 拍板：补 Gemini 过渡带图（沙→旧工业灰紫水泥 / 沙→菌毯），或允许程序化混铺。**不影响出生点一屏**（纯 wl 局部）。
2. **搭子世界站立贴图（48×48，高 2 格）** —— 只有 260×660 人设页立绘与 512² HUD 情绪头像，缩到 48px 会糊，**切不出来**。本屏临时用 `t086/partner_walk_8dir_8x8` 首帧（temp）。请 host 补搭子世界真源，或确认步6 一起出。
3. **WL 专属营地小件 5 件（篝火锅架 / 工作台 / 柴堆 / 箱堆 / 路牌）** —— 新补进的 WL 掩体板/残骸板能切墙、围栏、管道、掩体，但**没有这 5 件**。本屏先借 OA temp 件（缩到 24–36px 高 + 暖色 tint，方案已判）。请 host 补一张 WL 沙色营地小件板，或确认继续借件。
4. **WL 土路 tile（2–3 张 48×24）** —— 真源板顶排第 2 块有「土路」色样但不是可铺 tile；我先按色样工艺试做（小样判时一并给看），不行再请 host 补。

（其余如玩家/搭子真八向、15 种怪物属步6/后续，不在本屏。）

## 5. 未决 / 等判

- WL 地表 8 张 + 道具 7 件小样：待 Muse 判（判过才改 config、切场景、动 74 件缩放/藏）。
- 过渡带方案、搭子世界贴图、WL 营地小件（§4 的 1/2/3）：等 host 回。

## 6. 同步记录

- 仓库 `https://github.com/bb9689302-del/ashland-workspace`（LAW-1801；`tools\bin\sync_github.ps1`，不 force-push 主干）
- 本次 tag：`v20270102_s2.1_wl_asset_sample`；首次提交 `e551958`（94 files：WL 小样 15 + `art/raw/ref_desktop_20261229_night/` 41 + `art/processed/20270102_s2_1_wl_asset_sample/` + `project/qa/gates/S2.1_wl_asset_sample_20270102/` + `docs/art_inventory/` + 回执 A-126 + id_registry）；本文件回填后再提交一次，tag 重新指向最终提交。
- 复核入口（Muse 云电脑拉最新 main 后）：`git pull` → 看 `docs/art_inventory/README.md`、`docs/art_inventory/contacts/*.png`、`project/qa/gates/S2.1_wl_asset_sample_20270102/*.png`、本回执。
