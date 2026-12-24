# MAP1 有限地图 v1 美术候选包交付（art → DeepSeek/大肥鱼/host）

> ⚠️ **已作废 / SUPERSEDED（2026-12-23，host 确认）**：本单对应并行候选包 `art/raw/candidates_v2/20261223_s1_map1_pack/` 的选图、坐标与 mask 规格**均不再生效，请勿接入或引用**。MAP1 唯一生效美术包为 `art/raw/candidates_v2/20261223_map_v1/`，交付说明见 `handoff/art_map_v1_delivery_20261223.md`：camp `(1112,660)`、player_spawn `(1112,576)`、partner_spawn `(1076,596)`、夜袭入口 NW `(302,430)` / SE `(1826,842)`；walkmask `512×320` 三值（0 blocked / 128 shallow×0.6 / 255 land）；biome 8 类。以下正文仅作过程留档。

- 日期：2026-12-23　美术：豆包/art　方向：Gemini《烬土官方美术设计规范》
- 包根：`art/raw/candidates_v2/20261223_s1_map1_pack/`
- 状态：**候选 v1，未拷入 `project/godot`，未覆盖 `art/final`，未改任何代码/配置**。接入归 DeepSeek；host 验收以实机为准。
- 选图结论：5 张 AI 母版中选 `source/map1_refine_a.png`（中央营地开阔完整、绕湖路连续、外环水雾柔、无会与采集精灵重影的大独立实体），已 LANCZOS 导出精确程序尺寸。

---

## 1. 四件交付对照

| host/大肥鱼要求 | 文件 | 说明 |
|---|---|---|
| ① 整图 2048×1280 | `final/art/jintu/map/map1_island_baked_2048x1280.png` | 64×40m @32px/m；含主岛、西南内湖、外环深水/浅滩/多层雾、西北/东南滩意、路径分叉、菌毯密区/焦壳开阔/营地暖土。**只画地面，不画死资源、怪、营火、建筑、角色。** |
| ② 低清 walkmask | `masks/walkmask_256x160.png`（索引）+ `..._rgb.png`（Godot 友好纯色）+ `zones/map1_zones.json` | 8px/格=0.25m。语义：0 深水/雾外不可进，1 陆地，2 浅水可走×0.6，3 湖深不可进，4 营地平整。 |
| ③ 群系/刷怪权重 mask 或 marker | `masks/biome_mask_256x160.png`(+rgb) + `zones/map1_zones.json` | 0 水、1 普通菌毯、2 西北密菌（高）、3 西南湿菌（中高）、4 南湿菌（中）、5 东焦壳开阔（低）、6 营地安全（清零）、7 岸带（低）。**只给相对档位与几何，不替 GLM 定刷新数值。** |
| ④ 湖岸/深水/雾边素材 | `materials/water_deep_tile_1024.png`（AI 深水+周期无缝，色匹配整图）、`materials/ground_shallow_water_512.png`（复用 S1 浅水地表）、`materials/fog_edge_2048x1280.png`（同尺寸边缘雾叠加层）、`materials/fog_puff_512.png`（可平铺雾团）；弯曲湖岸/外环岸线烘焙进整图并由 zones 多边形定义 | MAP1 单图不依赖这些独立材质；弯曲岸线未做会重复穿帮的直 tile，模块化动态岸线留 S1 F1。 |

`candidate_manifest.json` 含全部文件字节数/SHA256/尺寸/来源与口径；`qa/` 有米制网格、walk/biome 叠加、湖岸放大、雾边预览。

---

## 2. 关键坐标（2048 像素 / 米，建议值，非运行时真源）

- 世界：64×40m，`px_per_m=32`，左上角对齐。
- 营地 HOME 建议：`(952,690)` ≈ `(29.75,21.56)m`，8m 建造/平整/无怪圈（半径 256px）。
- 出生建议：`(992,545)` ≈ `(31.0,17.03)m`，在营地北侧路口；30m 保底 8 件材料 + 巨伞孢塔/钙化枯菌。
- 西南内湖：贴合岸线多边形见 `zones.water.lake.deep_polygon_px`，湖岸约 0.6m 浅水环；北岸小水洼按浅水。
- 夜袭方向：**NW / SE**；岸线意象 marker `NW(235,285)`、`SE(1470,1095)`；现 `s1_raid.json` 的 `spawn_dist_from_camp_m=18` 参考环已画进 QA。
- 群系多边形（归一化+像素）见 `zones.biomes`。

> 现 `world.gd` 的 `HOME=(520,548)`、`SPAWN=(640,400)` 与 `PLAY_RECT=1216×520` 属旧 38×16m 单屏布局。美术**未改**这些常量、`s0_world.json`、`s1_raid.json`；是否迁移、相机跟随与固定坐标测试如何解耦，由 DeepSeek/GLM 定。

---

## 3. 给 DeepSeek 的接入建议（美术拍板的最省路径）

1. **MAP1 初版用单张整图 Sprite 贴 2048×1280 世界**，沿用 WP9a `mode=single` 的可换底图思路，不要回到平铺；地表上的树/岩/草/掉落/角色仍按既有映射与 Y-sort 单叠，资源由固定种子按节点上限生成（全图≤40），不要用 AI 底图里的贴地白斑当可采集实体。
2. **碰撞/减速优先读 `zones` 多边形与圆，mask 做网格查询兜底**：湖多边形+外岛包络做不可进深水，岸环/湖岸环/小水洼给 `speed_mul=0.6`，营地圆关闭刷怪并允许建造。mask 与整图左上角对齐，查询 `世界像素/8`；导入用最近邻、关闭线性过滤，避免颜色插值。
3. **刷怪分区读 biome**：密区高档、焦壳/岸带低档、营地与水清零；S0 只刷腐犬，同屏≤3、全图≤5。具体权重/间隔/夜袭 NW·SE 的 spawn 点与方位字段以 GLM 表和程序扩展为准（`s1_raid.json` 现无方位字段）。
4. **柔边界**：外环深水 + `fog_edge`（可整体调透明度）/`fog_puff` 做迷雾，不做空气墙硬边。
5. 相机跟随、大于单屏的世界 rect、水岸多边形阻挡、浅水减速、出生/保底撒点、夜袭入口是本图落地的硬程序成本；WP0–WP9a 固定屏坐标测试需同步迁移或隔离。

**72×48m 雾缓冲口径（默认拍板）**：v1 把外环水+雾烘焙在 64×40m 图四边，不另扩世界坐标；若 DeepSeek 相机/margin 确实要 72×48m（2304×1536），美术可基于现母版外扩一张，不影响岛内坐标。

---

## 4. 精度声明与已知项（不掩盖）

- 外岛岸线为低精人工包络（约 1m 级误差），湖岸为放大描点；水色与暗紫菌毯/雾在 HSV 上高度重叠（V 0.16–0.33、色相 225–300），**未采用会误伤菌毯的自动阈值碰撞**。最终碰撞请在引擎按贴图+角色半径校准，`zones` 多边形可直接编辑。
- 群系 tier 是美术相对密度建议，不是 GLM 刷新数值；S0 不存在湿区专属怪，biome 只影响腐犬密度与后续扩展。
- 路径在中央偏多、局部有环叉，属“聚落岔路”而非规则转盘；如实机判定某岔路绕路/挡建造，可定点弱化路面，不必整图返工。
- 湖中心有一处偏亮反光，已较候选版压暗；若实机仍像可交互光点，下版继续压。
- 深水独立材质为 AI 生成后周期无缝化的备用 tile（`materials/water_deep_tile_1024.png`，2×2 平铺无明显接缝）；弯曲湖岸/外环岸线未做可拼接直 tile（与本图自然岸形不符且会重复），MAP1 岸线以烘焙整图 + `zones` 多边形为准，模块化动态岸线留 S1 F1。
- 历史欠件 `mood_sad` 1 张、G 组旧图标翻新不在本包，不阻塞 MAP1。

## 5. QA 与复现

- 叠加核对：`qa/map1_walk_overlay.png`、`qa/map1_biome_overlay.png`、`qa/map1_fog_edge_preview.png`、`qa/map1_water_tile_2x2.png`、`qa/map1_grid_2048x1280.png`、`qa/map1_lake_zoom.png`。
- 脚本（包内）：`prepare_map1.py`（导出+网格）、`build_masks.py`（mask/zones/叠加）、`make_fog_edge.py`（边缘雾）、`make_materials.py`（雾团）、`process_water.py`（深水无缝化）、`gen_manifest.py`（哈希清单）。
- 选定母版：`source/map1_refine_a.png`（1942×1214 原生）；同批 `cand1-3`、`refine_b` 留档。
