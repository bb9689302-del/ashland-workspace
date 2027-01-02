# 美术交付 · S1-C MAP2 跨缝连接器（渡口/栈道 overlay）v1 — A-077

- 日期：2026-12-23　席位：豆包/art
- 依据：A-076-ART《MAP2 跨块连通复核》（`handoff/art_map2_connectivity_review_20261223.md`）、host 确认方案 A（连续世界，不改核心）、A-075 地块包（commit `b69e31d`，不动）、LAW-1502 S1-C「拼装后全图 walk 连通 100% 营地可达」。
- 性质：**additive overlay 层**——不覆盖/不修改核心 map_v1 与 A-075 的 4 块任何文件；DS 多块查询按 `connector > block walkmask` 合并，渲染作地面 decal。
- 状态：候选包，未拷 `project/godot`、未改代码/配置；接入归 DeepSeek。包根：`art/raw/candidates_v2/20261223_map2_connectors/`，机器契约：包根 `map2_connectors_manifest.json`。

## 1. 三条连接器（世界 ground px，4096×2560 = 128×80m，32 px/m）

| id | 类型 | 世界矩形 rect_px [x,y,w,h] | 缝 | 说明 |
|---|---|---|---|---|
| `conn_east_ferry` | 渡口栈桥（木板+锈铁） | `[1856, 448, 256, 256]` | x=2048 竖缝北段 | 核心东岸浅滩/陆地（x 1856..1920）→ 跨海 → myco_forest 西缘（2048..2112） |
| `conn_south_causeway` | 钙化褐土堤道（夯土+焦壳石板+白菌丝包边） | `[777, 1088, 256, 256]` | y=1280 横缝西段 | 核心南岸（y 1088..1136）→ 跨海 → marsh 北缘（1280..1344） |
| `conn_marsh_scorch_bridge` | 沼泽↔焦壳板桥（厚木板+灰烬岩块+锈钉） | `[1920, 1360, 256, 256]` | x=2048 竖缝南段 | 原可对接仅 1.38m 窄口 → 加宽为 8m 通道（y 1360..1616） |

每条 3 件（`final/art/jintu/map2/connectors/`）：

| 文件 | 规格 |
|---|---|
| `<id>_ground.png` | RGBA 256×256（=8m×8m），LANCZOS 自 1536 原生生成图；外缘 8px alpha 羽化融边 |
| `<id>_walkmask.png` | L 64×64（cell 4px=0.125m），整矩形 255（桥面/堤道满铺，通道宽 8m） |
| `<id>_biome.png` | RGB 64×64，整块 `path` 色 [176,148,112]（id 7，沿用 8 类色板） |

全量 sha256/bytes/尺寸见 `map2_connectors_manifest.json::files`；provenance（seedream_5.5 原生 1536×1536 → 256 + 3 条 output uri）在 manifest。

## 2. 合并口径（DS 实现）

- 世界点 `(x,y)`：若落在某 connector `rect_px` 内 → 取该 connector walkmask cell（`(x-rx)//4, (y-ry)//4`）；**cell ≠ 0 → 覆盖块值（255/128）**；cell = 0 或不在任何矩形内 → 回退 A-075 块 walkmask（缺块同前 `_miss`）。
- biome 同理：connector cell 非 0 覆盖为 path。
- 渲染：connector `_ground.png` 按 `rect_px` 贴世界坐标、压在块地面与缝雾带之上；RGBA 已带 8px 羽化边。
- 玩家/搭子/威胁/掉落/建造合法位/寻路全部走同一合并入口。

## 3. 连通实测（脚本 `scripts/build_map2_connectors.py`，mask 1024×640，cell 0.125m）

| 指标 | 接入前（A-075 裸块） | 接入 connector 后 |
|---|---:|---:|
| 营地可达 walk 格 | 87,104 / 574,906 | **579,399 / 579,399（100.0%）** |
| core 可达 | 87,104 / 91,469 | 91,469 / 91,469 |
| myco_forest 可达 | 0 / 163,840 | 163,840 / 163,840 |
| marsh 可达 | 0 / 160,250 | 160,250 / 160,250 |
| scorch_waste 可达 | 0 / 163,840 | 163,840 / 163,840 |
| 8 新锚点（4 铁 / 3 entry / 1 elite）可达 | 0 / 8 | **8 / 8** |
| 核心原 entry（2）可达 | 2 / 2 | 2 / 2 |

证据：`qa/map2_connectivity_after_connectors.json`（before/after 全量）、`qa/map2_connectivity_after_connectors_1024x640.png`（可达域亮、不可达域压暗；渡口实贴显示）。

## 4. 给 DeepSeek 的接入

1. 拷 `final/art/jintu/map2/connectors/*`（9 个文件）到 `project/godot/assets/jintu/map2/connectors/`，Godot 导入；`asset_sources.json` 登记（group `s1_map2_connectors_v1`，sha256/bytes 取 manifest）。
2. `map2_connectors_manifest.json` 拷为 `project/config/map2_connectors.json`（或并入你的 map2 配置），代码读表不写死。
3. 合并查询 + 测试骨架见上一令（已发）；A-077 真资产到货后跑真实 `map2_connectivity_test`：从营地 (1112,660) flood 合并 walk，断言上表数字与 8/8 锚点可达。
4. 接缝其余段仍用 A-075 的 2m 雾带；雾带渲染层级在 connector decal 之下（不得盖住渡口路面可读性）。

## 5. 边界 / 未做

- 核心 map_v1 与 A-075 块文件均未改动；渡口咬入核心侧的部分是 overlay 覆盖，不改核心 mask 文件。
- connector 矩形取 8m×8m 足尺通道（桥面满铺 255），未做窄桥/单格涉水渐变（128）。
- 未拷工程、未跑 Godot 导入/测试；运行时坐标/节点归 DS。
- 方案 B（雾门区域切换）未采用；如 host/GLM 改选 B，本包 decal 可复用为渡口引导资产。

---

## 6. 增补 A-078（2026-12-24，响应 R-074 host 实机前三件②③）

- **connector biome 改用新 id 8 `connector_deck`**：rgb **[196, 136, 72]**（不再复用 path=7；A-077 的 path 值作废）。三条 connector 的 `*_biome.png` 已重出为整块 [196,136,72]；`map2_connectors_manifest.json::biome_override = {id: 8, rgb: [196,136,72], class: "connector_deck", biome_classes_after: [deep_water, shallow, camp_ground, mycelium_dense_a, mycelium_wet_b, scorched_open, open_transition, path, connector_deck]}`。**DS 侧需**：`s0_map.json` / `s1_map2.json` 的 `biome_classes` 末尾追加 `connector_deck`、`biome_rgb` 追加 `[196,136,72]`（len=9，索引 8）、`_classify`/biome 读取支持 9 类；`biome_tier`/`biome_weights` 里 connector_deck 取默认（0，不刷资源）。
- **connector 矩形 = 禁建红区**：`map2_connectors_manifest.json::no_build_rects = [[1856,448,256,256],[777,1088,256,256],[1920,1360,256,256]]`；世界点落在任一 rect 内 → 建造放置判定非法（0 格可建、红格提示「栈桥/渡口上不能建」），不受已建/拆除影响。**DS 侧需**：建造合法位校验先查 `no_build_rects`（优先于 12m 圈/重叠校验），加进 `s1_base_test`/`s1_wire_test` 断言。
- 连通数字不变：接入后 579,399/579,399 = 100%，8/8 新锚点可达（仅 biome 值变化，walkmask 未动）。