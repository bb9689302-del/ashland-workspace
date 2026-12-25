---
id: A-087-ART
title: ART 回执｜腐犬 down 包 QA + side 朝向基线确认 + 美术源包清单
ver: v1.0
date: 2026-12-25
owner: 画师/art
status: active
judge: 大肥鱼复核；全栈(A-082-ENG)按此接入；host 知悉
supersedes: none
superseded_by: none
related: A-081-ART / A-082-ENG / A-086-PLAY / project/config/s1_visual.json / project/config/asset_sources.json
---

# A-087-ART（2026-12-25）

> 响应 host 2026-12-25 派单：① A-081 腐犬 down 包 QA；② side 朝向基线确认；③ 美术源包清单（哪些要入仓/怎么取）。
> 本件只读拆解 + 复核结论，未改任何工程文件/配置/资产。

## 1. A-081 腐犬 down 包 QA

### 1.1 现状实查（先说清我拿到了什么）

- 工程 `project/godot/assets/jintu/sheets/` **无** `monster_wasteland_dog_sheet_down.png`（符合 A-081 §3 约定：拷贝由接入方走，尚未拷入）。
- 薄仓无 `art/` 目录，A-081 所述源包 `art/raw/candidates_v2/20261224_s1_hound_dirs_pack/` **不在薄仓**。
- 因此本 QA 无法做像素级复验（sha16 `887947cbd4ffeff8`、18722 B、投影分帧 4/6 复验），**该项待源件/接入件到位后补验**（见 §4 待裁事项①）。

### 1.2 回执 ↔ 工程约束一致性核对（本轮可做部分，全部通过）

| QA 项 | A-081 自述 | 工程约束实查 | 结论 |
|---|---|---|---|
| 尺寸/格网 | 384×240，与旧表同格网 | 旧表实测 384×240；`jintu_actor_sprite.gd::_apply_frame` L173-174 直接用 `sheet_def["cell"]`（64×48）切 region，同格网才可复用同一 sheet_def | ✅ |
| 行序/帧数 | 行0 idle×4、行1 move×6，行2-4 透明 | 旧表 base 行序 idle4/move6（帧数 n=4/6）；视角行只改行号不改帧数（`_process` L187-188 仍用 base rows 的 n），down 行0/1 帧数与 base 一致，不会越界/错位 | ✅ |
| 锚点 | (32,42) | 符合锚规则（cell.x/2=32，flip 以脚底中心为轴，L8/L11 注释与实现一致） | ✅ |
| 接入 JSON | §3 三键增量配置 | 与 `_resolve`（L137-154）判定链逐项对上，见 §2 | ✅ |

## 2. 关键技术发现（供 A-082-ENG 接入方案直接引用）

### 2.1 顶层 `views.threat.sheet_ready` 是死字段

`jintu_actor_sprite.gd` 全文实查：`sheet_ready` 只出现在注释（L9），代码只读 `sheet_ready_by_facing`（L79 `d.get("sheet_ready_by_facing")`）。`_load_facing_cfg` 加载 `rows_by_facing` 不受顶层 `sheet_ready` 短路。

- 含义：**当前 `threat.sheet_ready=false` 不会阻止 down 两动作接入生效**。A-081 §3 的增量 JSON（rows_by_facing 仅 down 两行 + tex_by_facing.down + sheet_ready_by_facing.down）三元组齐备即按 `_resolve` 链生效：`view_rows.has(dir)` → `has(anim)` → ready 未显式 false → `tex_by_facing` 非空。
- 未列 up/side/attack/hit/death：`view_rows.has("up")`/`has("attack")` 为 false → 自动回退 base 旧 6×5 表，行为正确。
- ⚠️ L9 注释「sheet_ready=false 时行表=旧 6×5 行」是 S1-B 演进前的过时描述，会误导接入者以为要先置 true。建议随 ENG patch 顺手改这一行注释（零行为变更），并把"顶层 sheet_ready 为死字段"写进经验沉淀（LAW-1601 承接）。

### 2.2 side 朝向基线确认结论（推翻 A-081 caveat）

A-081 §2/§3 两处 caveat 称「旧表犬头朝画面左，需核对默认镜像基线」。**本岗对工程内旧表逐帧放大复验（idle 4 帧 + move 6 帧）：尾左、吻部/青色眼在右，犬头朝画面右。**

- 旧 threat side 表视觉基线 = **默认朝右**，与 player/partner side 基线及 `s1_visual.json::facing` 约定（side 默认朝右、`facing.x<0 且 flip_left=true → flip_h`）**完全一致**。
- 接入结论：threat.side 复用旧 `monster_wasteland_dog_sheet.png` + 现有 flip_h 逻辑即可，**无需任何镜像补偿，无需重绘**。A-081 §4-2「side 必要时单独重绘」一项建议关闭。
- ⚠️ 风险提示：接入时**不要**按 A-081 caveat 描述去加反向处理，否则向左行走时犬会朝反方向跑。

## 3. 美术源包清单（哪些要入仓 / 怎么取）

### 3.1 底账现状（以 `project/config/asset_sources.json` 为权威）

- 已登记 45 件：18 件 wp9a_v2_whitelist/早期件（无 sha256 字段）+ 27 件带 sha256（s1_directional_b1 ×4、s1_d_mood ×6、map2_blocks ×9、connectors ×6、s1_hud_kit_v1 ×22 中已拷部分、terrain_baked ×1）。
- 现行机制：host 主仓 `art/raw/candidates_v2/<日期>_<包名>/final/` 白名单件**单向拷入**工程 → asset_sources.json 登记 target/source/purpose/group/copied/bytes/sha256 → `.import` 由 Godot 首次导入生成；母版/源条/cutouts/build 不入薄仓（薄仓只放活跃 final，与 host 对 qa/gates 的 40_EVIDENCE 说明同口径）。

### 3.2 待入仓（按优先级）

| 优先级 | 件 | 状态 | 入仓方式 |
|---|---|---|---|
| P0 | `monster_wasteland_dog_sheet_down.png`（A-081，1 件） | 已产出、未入仓 | **随 A-082-ENG 接入 patch 一并拷入** `project/godot/assets/jintu/sheets/`，asset_sources.json 补登记（group 建议 `s1_hound_dirs_b1`，sha256 以接入实测为准，与回执 sha16 `887947cbd4ffeff8` 对账） |
| P1 | hound `up` idle/move；down/up 的 attack/hit/death；player/companion down/up 的 run/gather/attack 缺帧（A-081 §4-1/4-3） | 未产出 | 产出后走同一机制，分批交回执 |
| — | mood 6 图、map2 三地块、connector ×6、HUD kit | 已入仓 | 无积压。火花 A-086 提的「mood_sad 台账欠件」资产侧实际已收口，剩台账 §三补账，归 host |

### 3.3 怎么取（薄仓读者视角）

薄仓没有 art/raw，源件在 host 主仓。QA 对账口径 = 回执 sha16（art 源）+ 接入后工程实测 sha256（asset_sources.json），双段对账闭环。若 host 能把 hound down 包 final 件临时挂进薄仓（或并入 ENG patch），我可在落盘前补 §1.1 欠的像素级 QA。

## 4. 待大肥鱼裁断

1. **down 包源件放置**：host 直挂薄仓 / 并入 ENG patch / 维持 sha16 记账三选一（影响我能否补像素级 QA 时点）。
2. **side 重绘遗留项（A-081 §4-2）关闭与否**：我建议关闭（§2.2 已实证无需）。
3. **L9 过时注释**：随 ENG patch 顺手改（一行注释、零行为变更）还是单独立单。
4. down 表若 QA 复验通过，建议 s1_visual.json 的 threat down 接入由 A-082-ENG 按本件 §2.1 三元组方案落 patch，host 统一落盘。

## 5. 关联

- A-081-ART（down 包交付）、A-082-ENG（down 接入方案 / 窗口标题 / 证据说明）、A-086-PLAY（mood 台账发现）。
- 代码依据：`project/godot/systems/jintu_actor_sprite.gd` L79/L137-154/L173-188；`project/config/s1_visual.json` facing 段；`project/config/asset_sources.json` 全量。
- 本岗复验截图存于本地工作区（dog_row0_idle_x3.png / dog_row1_move_x3.png / dog_move_f1_x6.png），未入仓；需要可另发群。

> 注：部分内容可能由AI生成
