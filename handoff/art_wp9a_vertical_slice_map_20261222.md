# WP9a 美术切片 · 接入映射与 QA（host 拍板定稿）

日期：2026-12-22　美术：豆包/art　工程接入：DeepSeek　复核：大肥鱼
依据：host 2026-12-22 拍板——**WP9a 只接底层已有对象；营火/火把/建造/UI 代码没有的不进、不硬塞（有就加，没有留下一版）；美术方向由美术定，不确定先调研。** 本单取代本文件早先含营火/UI 的草稿口径。

## 1. 范围（严格）

**接入 6 类（`world.gd` 已存在的实体/层）：**
1. 地表（PLAY_RECT 地面）
2. 巨伞孢塔 `tree`、焦壳岩 `rock`、钙化枯菌 `grass`
3. 地面掉落物 `item`（当前 `wood_01`、`stone_01`；若 WP9a 扩到 `s0_resource_nodes` 的 8 件，同法接 `flint/wood/grass/stone`）
4. 玩家 `player`
5. 搭子 `companion`
6. 腐犬 `threat`（S0 唯一威胁；`monster_wasteland_dog`）

**明确不进 WP9a（即使美术已出图）：**
- 营火/火把/建造与放置：`s0_world.json` 虽列 `placeable_in_S0=["campfire"]`，但 `world.gd` 无营火实体/放置/火光实现，按拍板**不硬塞**，留待建造系统那版；本切片不摆“纯视觉测试营火”。
- 一切 UI：HUD/快捷栏/轮盘/AI 操作窗口/死亡面板/头像框等（代码 UI 仍在，WP9a 不换皮）。
- 搭子 mood、7 皮肤、其余 4 怪、净化塔/石墙/拒马/弓箭/兽甲、火焰序列、G 组图标翻新：均为后续系统或 S1，WP9a 不接。
- 背包/物品栏图标不接；但**地面掉落物是世界实体，属于本范围**，用对应材料小图表现（见下），不要与“UI 图标不接”混淆。

## 2. QA 基准图（美术已合成，1280×720）

目录：`art/raw/candidates_v2/20261222_s1_wp9a_slice_qa/qa/`
- `wp9a_mockup_clean_1280x720.png`：视觉目标（地表+AO+6 类，按真实 LAYOUT 坐标与 Y-sort）。
- `wp9a_anchors_1280x720.png`：工程对齐图——网格 32px/m、PLAY_RECT、橙圈=代码 `pos`/碰撞半径、绿十字=美术脚底锚（含 feet 偏移）、灰线=pos→脚底。
- `wp9a_zoom_x2.png`：玩家/搭子/掉落/枯菌/腐犬局部 2×。
- 复跑：`python compose_wp9a_qa.py`（仅本地 PIL 合成，不写 Godot）。

QA 图是**尺度/接地/锚点参照，不是最终地表成片**：单张 512 踩踏地表平铺有可见周期重复，正式地表需 4 层权重混合 + decal 密度（资产已交，见 §4）。

## 3. 尺度、帧格、锚点与“原点偏移”（接入核心）

固定口径：`PX_PER_M=32`、PLAY_RECT `Rect2(32,112,1216,520)`、玩家世界可见高约 48px（≈1.5m）、zoom1.2 为相机层事项。

| 对象 | 源（`art/raw/candidates_v2/` 下） | 帧/尺寸 | 统一缩放（建议，勿逐帧变） | 美术锚 | 碰撞 r（代码） | 演示脚底 off |
| --- | --- | --- | --- | --- | --- | --- |
| 玩家 | `20261222_s1_character_pack/final/art/wl/player_sheet.png` | 432×440，6×5，cell72×88；idle4/walk6/run6/gather5/attack5 | `scale≈0.73`（idle 首帧可见高66→48） | cell (36,84) | 18 | +15 |
| 搭子 | `…/companion_sheet.png` | 同上 | `scale≈0.77`（可见高62→48） | (36,84) | 18 | +15 |
| 腐犬 | `…/monster_wasteland_dog_sheet.png` | 384×240，6×5，cell64×48；idle4/move6/attack6/hit2/death6 | `scale≈0.92`（首帧可见宽50→体长46） | (32,42) | 20 | +15 |
| 巨伞孢塔 tree | `20261222_s1_tower_terrain_pack/final/art/jintu/props/tree_{a_tall,b_wide,c_cluster}_96x144.png` | 单图，三变体 | 目标显示高≈104px（≈3.25m） | bbox 底边中 | 26 | +18 |
| 焦壳岩 rock | `20261222_s1_final_scene_pack/final/art/jintu/props/rock.png` | 单图 | 高≈28px | 底边中 | 24 | +15 |
| 钙化枯菌 grass | `20261222_s1_jintu_pack/final/art/jintu/props/grass.png` | 单图 | 高≈20px | 底边中 | 18 | +11 |
| 掉落物 item | `20261222_s1_jintu_pack/final/art/jintu/icons/{wood,stone,flint,grass}.png` | 图标方图 | 显示高≈15px | 底边中（小物可略居中） | 15 | +10 |

**原点差异（务必处理，否则会“飘”或碰撞圈错位）：** 现有 `world_object.gd`/`player.gd`/`partner.gd` 的逻辑 `pos` 是碰撞/身体中心，代码自带阴影在 `(0,+12~13)`、图形底边约 `+10~20`；而 sheet 锚点是**脚底**。QA 用表中 `FEET_OFF`（tree18/rock15/grass11/threat15/item10/human15）把美术脚底落到现有地面线。
- 建议 DeepSeek 用**每类一个固定 `feet_offset_y`（或统一改为“脚底原点 + 碰撞相对偏移”）**，Sprite/阴影/Y-sort 用脚底，碰撞与玩法距离仍用逻辑 `pos` 与 `hit_radius`；**不要改 `world.gd LAYOUT` 坐标、`PX_PER_M`、拾取/攻击距离和测试里的位置断言**，若测试绑定旧 `_draw` 几何则同步渲染断言、保留行为断言。
- `FEET_OFF` 与显示尺寸是美术 QA 建议初值，接入后以 1280×720 实机截图/AO 微调 ±10%，不需 host 决策。
- 角色/犬的 `scale` 必须是**每个实体一个常量**，不能按每帧 alpha bbox 缩放（攻击/死亡帧 bbox 变化会导致抖动）；事件帧与命中判定以 `src/data/monster_anim.json` 和实机为准。

## 4. 地表

- WP9a 第一刀可用 `20261222_s1_terrain_depth_pack/final/art/jintu/terrain/ground_camp_trampled_512.png` 铺 PLAY_RECT 跑通锚点/Y-sort/接地；同包另有 `ground_mycelium/crust/shallow_water_512.png`。
- 权重遮罩在 `20261222_s1_final_scene_pack/final/art/jintu/terrain/biome_weight_{mycelium,crust,camp,water}_64x48.png`；接地 AO/贴花在 `20261222_s1_grounding_pack/final/art/m4/`（`shadow_soft/tree/rock`、`decal_*`）。
- 单张平铺周期重复明显（QA 图可见），正式观感需工程做 4 层混合或按密度铺 decal；若 WP9a 只跑单张，验收时将“地表重复”记为已知临时项，不阻塞玩法 dry-run，但不能当最终地表验收。

## 5. 部署、回归与验收（工程侧）

- 建议拷入 `project/godot/assets/jintu/{terrain,props,actors,sheets,items}/`，更新 `project/config/asset_sources.json`（现仅登记字体），跑 `godot --headless --import`，建 SpriteFrames/地表节点或材质/Y-sort/接触阴影；美术不直接写 `project/godot`、不改 `.gd/.tscn/config`。
- 回归：WP0/WP1/WP4/WP5/WP6/WP6.5/WP7/WP8（渲染节点改造可能影响几何/截图断言），证据落 `project/qa/gates/`。
- 验收（host 从实机看）：1280×720 下按 `wp9a_mockup_clean` 同屏出现地表、孢塔/岩/枯菌、掉落、玩家、搭子、腐犬；移动/采集/攻击/受击不串格、不抖锚、脚底有 AO；采集消失、拾取、攻击腐犬、追击/回营等 WP9a dry-run 行为不被破坏。对照定稿样图 `20261222_s1_final_scene_pack/final/S1_scene_final_1280x720.png`。

## 6. 美术欠件（不阻塞 WP9a）

- `mood_sad` 1 张（host 明确不阻塞，已记任务 #30）；枚举最终以 `s1_mood.json`/GLM·DeepSeek 口径为准（现有 neutral/happy/scared/angry/sleepy，另有 `calm`）。
- 采集空丛/手持/掉落堆叠等状态帧、营火/火把世界态、建造链 v2 图：留到对应系统进入排期时再做，WP9a 不预先塞。
