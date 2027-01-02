# T-092 评估 · 2:1 等距渲染切换（DeepSeek/代码侧，≤1 页）
> 日期 2026-12-29 · 基线 `0264d44`（P0 方格切片保留为管线证据）· 本件只评估+小样，不改生产场景

## 1. 结论：可行（渲染层切换，逻辑内核不动）
小样已真跑通：`TileSet` = `TILE_SHAPE_ISOMETRIC` + `TILE_LAYOUT_DIAMOND_DOWN`，`tile_size` 48×24（并对照 64×32），`TileMapLayer` 铺 44×26=1144 格，`local_to_map(map_to_local(cell))==cell` 全对，真窗口渲染一屏。**建议按 T-082 路线 B 的“渲染壳”切**：逻辑 px（4096×2560、32px/m）、`Entity.pos`、`move_and_slide`+walkmask/props 物理墙、寻路/建造/碰撞判定/测试全部不动；只加投影层 + 渲染子树。

## 2. 关键实测（小样证据 `project/qa/gates/T-092_20261229/`）
- 投影：`iso(logic) = ((x/32 − y/32 + 1)·W/2, (x/32 + y/32 + 1)·H/2)`（1 逻辑格=32px=1m；+1 是 Godot DIAMOND_DOWN 的半格原点偏移，`map_to_local(0,0)=(24,12)`，与公式实测一致）。
- 比例：t086 占位可见高 37px → **48 宽/37 = 1.30**（40px 角色=1.20 ✓）；64 宽/37 = 1.73（要 1.2:1 角色需 ≈53px 高）。**建议先锁 48×24**，P2 真 8 向后按实测复锁。
- 小样内容：三生态带（wl/oa/mu 对应世界竖三带，iso 下成斜带）+ 边界混合列 + 真实 Gemini `mu_decal` 6 件叠 mu 带 + t086 占位角色/树 Y-Sort + 选中菱形高亮；`iso_sample_48x24.png / _closeup.png`、`iso_sample_64x32_*.png`、`iso_sample_*.json`（14/14）。

## 3. 可复用（现有 `s2_tile_map.gd` / `world.gd` 资产）
- 配置驱动骨架（`s2_tiles.json` 读表、缺省回退）、生态查询（`s2_ecos.json::zones.rects` 逻辑坐标不变）、每格哈希选变体、四角 Dual Grid 位序/mask→atlas 规则、scope 切片与“scope 外留 baked”的 `world.gd` 挂钩、`tile_layer_info()`、白名单/FILE_CLASS/测试结构。

## 4. 必改（文件 → 接口）
| 文件 | 改法 |
|---|---|
| `systems/s2_tile_map.gd` + `config/s2_tiles.json` | TileSet 改 ISOMETRIC/DIAMOND_DOWN + `tile_size [48,24]` + `logic_cell_px 32`；格↔渲染用 `map_to_local`/逻辑公式；双网格 atlas 换成 iso 菱形 16 件；scope 用逻辑 rect 换算格范围。 |
| `systems/iso_view.gd`（新，纯函数） | `to_render(logic)` / `to_logic(render)` / `cell_of(logic)` / `world_bbox_iso()`；唯一投影真源，表读 `s2_tiles.json`。 |
| `systems/iso_render.gd`（新，渲染子树） | 逻辑实体（Player/Partner/WorldObject/威胁/建筑/掉落）→ iso 视觉节点，`IsoYSort`（y_sort_enabled）按渲染 y 排序；物理节点留在逻辑树（只关绘制，物理照跑）。 |
| `main.gd` | 相机跟 `to_render(player.pos)`、clamp 改 iso 包围盒；`world_to_screen/screen_to_world` 走 IsoView 复合。 |
| `systems/entity_api.gd` | `screen_to_world` = canvas 逆变换 → `to_logic`；`pick_at`/`walk_status_at`/`resolve_walkable`/`clamp_to_walkable` 不动。 |
| `input_map.gd` / `player.gd` / `partner.gd` / `jintu_actor_sprite.gd` | WASD 屏幕方向转逻辑方向（屏幕↑ = 逻辑(−1,−1)/√2）；朝向→sprite 方向表按屏幕朝向重映射；hover/建造高亮改 iso 菱形；点地目标仍逻辑坐标。 |
| `systems/world.gd` | 接缝雾带/connector/边界带从逻辑轴对齐矩形改渲染空间（iso 带/走 Gemini 石桥木桥贴片）；baked 大图退役；walkmask 物理墙 `_spawn_walkmask_walls` 不动。 |
| `entities/*.gd`、`threat_ai.gd`、`s1_base.gd`、`raid_scheduler.gd`、FX | 自绘标签/气泡/描边/影子/命中闪/预警圈切到视觉节点；FXKit 收渲染坐标（相机震动不变）。 |
| `tests/tile_map_test.gd` | 改 iso 口径（TileSet 形状/步进/往返/双网格）；新增投影往返 + 鼠标拾取测试；逻辑类旧测预期全绿。 |

## 5. 风险与对策
1. **双树同步/体感**：逻辑节点与视觉节点每帧同步（physics → 之后 process 同步），FX 用渲染坐标；相机震动仍在渲染相机。
2. **Y-Sort 合并**：地表 z=-1，地表之上必须把角色/树/建筑/掉落放进**同一个** `IsoYSort`（按 `x+y` 排序），不能沿用 World/Entities 两个平级 y-sort，否则树后遮/树前挡穿帮。
3. **鼠标/吸附**：拾取半径、建造占地与环高亮在 iso 下变菱形，`pick_at` 留逻辑坐标 + 屏幕空间命中；A-111-PLAN 口径由 GLM 同步。
4. **物理墙不动**：逻辑树物理照旧（隐藏绘制即可），杜绝把 CharacterBody2D 放进斜切父节点导致物理矩阵失真。
5. **美术缺口（非代码）**：Gemini 地表是厚菱形 slab/羽化 decal，不是无缝 tile——需 48×24（或 64×32）三生态可平铺地表 + 每对 16 件 iso 过渡 + 物件切片/脚底锚点；小样先用现有临时方格投影的 iso tile 占位，真件到后同名换 atlas 即可。
6. **世界尺寸变化**：iso 包围盒 48×24 下约 4992×2496 px（旧 4096×2560），相机 clamp 与雾带位置重算；旧 zoom 1.2 手感接近可保留。

## 6. 工期（按 1 人串行、真件/临时件均可开工）
- E1 投影层+iso 地表切片上屏（一屏真 Gemini 地表/decal + 角色 Y-Sort + 鼠标/行走通）：≈1 天（本小样已证管线，剩接生产逻辑树）。
- E2 全图 iso tile + 接缝/connector/边界带 + 相机/输入/拾取/建造高亮：≈1–1.5 天。
- E3 物件/建筑/掉落/FX 视觉同步 + 回归与取证：≈1–1.5 天。合计 ≈3–4 天，不含美术 tile 生产等待。

## 7. 明确结论
**可行；不推翻逻辑内核，只切渲染/投影/相机/输入映射/Y-Sort/锚点。** 需 host/大肥鱼拍板：①锁定 2:1 等距（48×24 优先，64×32 备选）；②批准按 §4 建 `iso_view.gd` + `iso_render.gd` 并改 `s2_tile_map.gd` 为 iso；③美术侧同步出 48×24 三生态可平铺地表 + iso 过渡件。未拍板前不动生产代码、不回退 48 方格。
---
## 8. 补读修订（读 REC-20261229-ART-01 + 桌面「美术资产」13 件原件后，2026-12-29）
桌面原件已逐组看：97b95840(1).jpeg=绿洲板、97b95840.jpeg=荒漠板、cd3a615c(1).png=4×4 路带 decal、cd3a615c.jpeg=菌区板、cd3a615c.png=4 大件合集、d6587deb.png=4 件菌植/岩、f07c87d6(1).png=9 件营地道具。实测与修订如下：

### 8.1 实测数（PIL 量板）
- 荒漠板中央 3×3 厚板：外框 532×~308 px → 单格 ≈177×103，菱形宽高比 ≈1.72–1.83:1（绿洲板 ≈1.94:1）；**Gemini 板是 ≈1.8:1 等距，不是严格 2:1** → 引擎用 Godot DIAMOND_DOWN 2:1（差 <10%，可接受，不改公式）。
- 板内角色高 ≈134px，单格宽 177 → **tile 宽 : 角色高 ≈1.32:1**，与 t086 占位 37px→48/37=1.30 互证 → **锁定 48×24**（P2 真 8 向若 40px 即 1.20:1）。
- 平台外缘厚度 ≈18–22px（≈0.2×格高）→ 48×24 下南缘 lip ≈5–6px，**只在整块平台/水岸外缘出现**。
- **发现：菌区展示图（cd3a615c.jpeg，1344×756）是正交方格俯视 patchwork，不是 2:1 等距**（wl/oa 板=2×3 秒级 2:1 等距）→ 真源内部视角不统一，mu 地表需按 2:1 重出（美术缺口，已报 host）。

### 8.2 对底层写法的修订（相对 §4）
1. **地表 atlas 只画顶面菱形、格间无厚度无描边**：首版小样给每格画了 slab 厚度明暗，出现明显网格线，与 Gemini 板内观感不符 → 改 flat（顶面硬边、无明暗）；改后仍有格子感是因为 A-112 临时贴图本身带「每格中心花纹」，证真美术地表必须局部均质、无逐格 motif，花纹全交给 decal。`edge_lip` 行只用于世界南缘/水岸外缘。
2. **每生态是多品种 patchwork，不是 4 个噪点变体**：荒漠板 8 种（波纹沙/沙石路/裂纹石板/废墟碎石/干裂土/卵石土/沙丘/深裂石），绿洲板 8 种（草地/泥径/石板/浮萍水面/溪岸石滩/水洼草/沙地/腐木草地）。→ `s2_tiles.json` 每生态扩 `kinds`（atlas 行），哈希混铺；Dual Grid 过渡只做「生态↔生态」16 件 + 水岸/石↔土重点对，其余靠 decal 破界。
3. **物件系（树/菌/岩/建筑/道具/桥）是独立精灵自带羽化落影、无底座、无格锁**（d6587/f07c PNG 为 3/4 俯视透明物体）：**不做 tile 的 veg/rock/big 格**；在 `IsoYSort` 里按 `to_render(逻辑 pos)` 自由摆放、脚底锚点、复用 shadow_soft 接触 AO；切件统一 PPU（按底座接触宽≈逻辑碰撞半径×2 标定）。wl/oa 板上物件「带底座台」只是展示板摆法，立绘件不带台。
4. **decal**：mu 4×4 是路带 kit（直/弯/岔/十字+斑块），iso 下只用沿两等距轴方向的带（斜向 05/06/09/11 等）或旋转裁切，斑块直接散布；decal 层 = `IsoYSort` 之下普通 Sprite2D，独立于 TileSet（`s2_tiles.json` 加 `decal_sets`）。
5. **水**=oa 地表 kinds 之一，通行由 walkmask 决定（不动）；水岸过渡属重点对。
6. **世界外缘**：板是深色底上漂浮厚板 diorama → 背景取 LAW 暗底（#2B2933 类），世界外缘南向 lip+厚度带，相机 clamp 到 iso 包围盒；无大背景 baked 矩形。connector 改 Gemini 石桥/木栈桥精灵（d6587 有）。

### 8.3 结论不变 + 美术缺口清单（更新）
渲染壳方案（逻辑内核不动）不变；小样多了 flat 版对照（`iso_sample_48x24_flat.png`，14/14）。待美术：①mu 2:1 等距地表（现为方格俯视）；②三生态 48×24 无缝菱形地表（每生态约 8 kinds，局部均质）；③iso 过渡 16 件×（wl↔oa、oa↔mu）+ 水岸；④物件切件/PPU/脚底锚点（d6587/f07c/cd3a 大件）；⑤南缘 lip/世界厚重边。代码侧待拍板即开 E1。
