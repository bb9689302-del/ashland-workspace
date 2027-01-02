# 美术交付 · S1-C MAP2 模块化地块包 v1（4 块新块 + 接缝/锚点契约）

- 日期：2026-12-23　席位：豆包/art
- 依据：LAW-1502 S1-C、A-069-GLM §10、R-073（S1-C 未做 → 现在做：128×80m 模块化拼块，核心块 map_v1 不动，4–6 块 2048×1280 三件套）
- 状态：**候选包，未拷 `project/godot`、未改代码/配置/地图表；接入归 DeepSeek**。核心块 = `20261223_map_v1` 原样，本包不触碰其任何文件。
- 包根：`art/raw/candidates_v2/20261223_map2_blocks/`

## 1. 世界拼法（manifest 为唯一契约）

- 总世界 **4096×2560px = 128×80m**（32 px/m），2×2 块，每块 **2048×1280px = 64×40m**。
- `(col,row)=(0,0)` NW = **核心块 core = map_v1**（`map1_ground_baked_2048x1280 / map1_walkmask_512x320 / map1_biome_mask_512x320`，锚点= `map1_zones.json` 原值，不动）。
- `(1,0)` NE = **myco_forest 菌毯密林**：灰紫厚菌毯 + 巨型伞菌顶视菌盖 + 白菌丝脉络 + 萤光孢点 + 暖土十字小径；全图可行走（walk 255）。
- `(0,1)` SW = **marsh 湖沼湿地**：灰紫泥沼 + 4 处浅水塘（暗青水面、浅色滩缘）+ 钙化枯菌丛 + 焦壳岩墩；水塘按 map_v1 同口径：岸带 2m 浅水 128（可涉水 ×0.6）、塘心深水 0。
- `(1,1)` SE = **scorch_waste 焦壳荒地**：焦黑龟裂焦壳岩 + 裂缝余烬橙微光 + 锈红铁矿脉露头；全图可行走（walk 255）。
- 备用件 **fungal_sea_edge 菌海边缘**（未落格，col/row=null）：左/上为可行走滩岸，右/下为深色菌海；供后续扩块或替换 SE 用，本轮可不接。

## 2. 每块文件（`final/art/jintu/map2/`）

| 文件 | 规格 |
|---|---|
| `<id>_ground_baked_2048x1280.png` | RGB，2048×1280，1× 导入用（LANCZOS 1942×1214→2048×1280） |
| `<id>_ground_master_4096x2560.png` | RGB，2× 母版（LANCZOS + UnsharpMask r2.0/55%/2，非 AI 超分，如实标注） |
| `<id>_walkmask_512x320.png` | RGB 三值：0 阻 / 128 浅水×0.6 / 255 陆（1 cell=4px=0.125m，与 map_v1 同） |
| `<id>_biome_mask_512x320.png` | RGB，沿用 map_v1 的 8 类色板（deep_water[26,32,48] / shallow[58,86,96] / camp_ground / mycelium_dense_a / mycelium_wet_b / scorched_open / open_transition / path） |

完整 sha256/bytes/尺寸见包根 `map2_blocks_manifest.json`（`files[]`）。生成器 `scripts/build_map2_blocks.py` 可复跑；原图在 `source/gen_*.png`。

## 3. 接缝（seam）

- **块本身不烘焙接缝**（核心块不能动）。由引擎在 `x=2048` 与 `y=1280` 两条缝上叠 **64px（2m）渐变雾带**：缝中心 α 峰值 **0.82**，颜色 `[14,12,18]`，向两侧线性衰减到 0；可用 map_v1 材质 `fog_edge_2048x1280.png` 或纯色渐变。
- `map2_blocks_manifest.json::seam = {band_px:64, band_m:2.0, mode:"fog_overlay_centred_on_seam", fog_color:[14,12,18], fog_alpha:0.82}`。
- 示意合成图：`qa/map2_world_preview_1024x640.png`（核心块 + 3 块 + 模拟雾带）。

## 4. 新块锚点（世界坐标 px，= col*2048+local_x / row*1280+local_y；米 = px/32）

- **锈铁矿 ×4**（均落 walk=255）：
  - `iron_node_myco_forest_01` world (2788, 820) = (87.1m, 25.6m)
  - `iron_node_marsh_01` world (676, 1570) = (21.1m, 49.1m)
  - `iron_node_scorch_waste_01` world (2662, 1536) = (83.2m, 48.0m)
  - `iron_node_scorch_waste_02` world (3645, 2330) = (113.9m, 72.8m)
- **夜袭 entry（新增 3 个外缘口，均 walk=255，离营地 ≥18m）**：
  - `entry_ne_myco_top` world (3072, 60)；`entry_sw_marsh_left` world (60, 1980)；`entry_se_scorch_right` world (4036, 1980)
  - 核心块原 entry（`entry_nw_myco_edge` (302,430)、`entry_se_scorch_edge` (1826,842)）保留不动。
- **精英 marker**：`elite_scorch_01` world (3072, 1920)（焦壳荒地中心）。

## 5. 给 DeepSeek 的接入（最终以工程为准）

1. 拷 `final/art/jintu/map2/*`（至少 3 块 1× ground + 2 张 mask）到 `project/godot/assets/jintu/map2/`，跑 Godot 导入出 `.import`/ctex；`asset_sources.json` 追加登记（group `s1_map2_blocks_v1`，实测 sha256/bytes）。
2. 读 `map2_blocks_manifest.json`（拷到 `project/config/map2_blocks.json` 或直接读包内路径由 DS 定）：块表 / 世界尺寸 / 锚点。**代码不写死块数或块 id**；缺块文件 → 该块按不可走 + 雾面填充并 `_miss`，不崩。
3. 世界坐标 → 块：`col=x//2048, row=y//1280`，块内 `x%2048, y%1280`，mask 采样 `(x%2048)//4, (y%1280)//4`；越界不可走。`resolve_walkable` 多块查询。
4. 地面渲染按块 4 张 2048×1280 拼（不重烘焙 4096×2560 整图），雾带按 §3。
5. 新块布点：锈铁矿 4 坐标取 §4；夜袭 entry 读 manifest（缺则回退 map_v1 原 2 口）；精英 marker 取 §4。
6. 既有 map_v1 相关测试（map1_profile / map1_walk / map1_camera / map1_threat / map1_spawn）核心块语义不变应继续通过；新增 map2 测试（跨块移动、多块 walk、越界、缺块回退、雾带）。

## 6. 已知边界 / 未做

- 未做完整程序化区块生成（挂 S2 待 host ADR）。
- 核心块海面/雾边与相邻陆块接缝只靠 2m 雾带过渡，不重画核心块岸线（核心块不动）。
- 备用件 `fungal_sea_edge` 未落格，铁/entry 锚点为空。
- 未出 4K 全景合成母版（QA 预览为 1024×640 示意）。
- `art/raw` 原始 AI 生成图为 1942×1214（seedream_5.5 原生输出），已如实登记于 manifest provenance。