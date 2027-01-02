# 烬土 S2.1 · 美术资产清单（2027-01-02）

> 机读明细：`art_inventory.csv` / `art_inventory.json`（`tools/bin/build_art_inventory.py` 生成，逐文件，共 460 条）  
> 总览图：`contacts/`（8 张，按生态/类别拼图，验收看图用；状态颜色：绿=final，橙=temp，蓝=小样 v1 待判，紫=UI/人设，灰=作废）  
> 尺度口径：1 格 = 48×24 px（菱形），高 1 格 = 24 px；玩家/搭子站高 2 格 = 48px（2027-01-02 host/Muse 判过的尺度表）  
> 状态：final=定稿可用｜temp=临时借用/桥接｜小样 v1=2027-01-02 新切待 Muse 判｜作废=待清退，不进新画面｜源板=art/raw 未入游

## 1. 总览（游戏内资产 293 张 + 真源板 167 张）

| 分组 | 张数 | 状态 | 说明 |
|---|---:|---|---|
| `assets/s2_1_props_wl` | 7 | 小样 v1（待判） | WL 真源切片 7 件：岩拱残墙/泵机发电机/枯树/篷布棚屋/皮卡车/石堆/瞭望架（已按尺度表缩放） |
| `assets/s2_1_ground_wl` | 8 | 小样 v1（待判） | WL 地表 48×24：4 base（亮度对齐，差≤1.5%）+ 4 accent |
| `assets/s2_1_props` | 74 | final 48 / temp 26 | S2.1 物件：OA 54 + MU 20；无 WL（WL 另列上两行） |
| `assets/s2_1_decals` | 16 | final | OA decal 16 张；本轮藏（画面不用） |
| `assets/intake20261230` | 41 | 存档 | 切片源存档（与 s2_1 同 sha 副本，不直接引用） |
| `assets/dir8_temp` | 11 | temp | 角色八向桥接/站立单帧（t086 5 + dir8/bridge 5 + player 站立 1）；步6 换真八向 |
| `assets/companion_hud` | 6 | HUD | 搭子情绪头像 6 张（512²），不进世界 |
| `assets/fx_shadow` | 4 | temp | 阴影贴图 4 张 |
| `assets/icons` | 5 | UI | 掉落/资源图标 5 张 |
| `assets/skins` | 14 | UI/设定 | 7 搭子人设页立绘 260×660 + 头像 170×170，不进世界 |
| `assets/ui_s2` | 26 | final（UI） | S2 现用 UI kit 26 张 |
| `assets/jintu/ui` | 29 | UI | 早期 UI 批次 29 张 |
| `assets/tiles_iso_placeholder` | 3 | 作废/占位 | iso 占位地表 3 张（wl/oa/mu） |
| `assets/tiles_legacy` | 5 | 作废 | 旧 48px 正方格地表 5 张（wl/oa/mu + oa/mu 过渡） |
| `assets/legacy_props_s1` | 5 | 作废 | 旧 S1 道具 5 张（tree_a/b/c、grass、rock） |
| `assets/legacy_proto` | 10 | 作废 | 原型占位 10 张 |
| `assets/legacy_sheets` | 6 | 作废 | 旧角色表 6 张（432×440） |
| `assets/legacy_terrain` | 2 | 作废 | 旧 camp 烘焙地表 2 张 |
| `assets/legacy_map` | 21 | 作废 | 旧 MAP 贴图/掩码 21 张（map 3 + map2 9 + connectors 9） |
| `art/raw/ref_gemini_20261229` | 14 | 源板-已切 | 三生态真源板（旧 13 + 总览 + manifest）；切出 s2_1 74 件 + WL 7 件 |
| `art/raw/new_gemini_20261230` | 11 | 源板-已切 | 新批切片真源（产出 s2_1 74 切片） |
| `art/raw/ref_desktop_20261229_night/doubao` | 19 | 源板-未切 | 豆包批次 19 张（OA/MU 灰紫成件/汇编板） |
| `art/raw/ref_desktop_20261229_night/gemini_new` | 21 | 源板-未切 | Gemini 新批 21 张（含 WL 掩体/残骸/矿石采集四状态 3 张 + OA/MU 桥整件等） |
| `art/raw/candidates_v2` | 102 | 候选/工艺样 | wl_ground48x24（地表工艺源）、wl_camp_dusk_v2 旧 mock、旧 iso 候选、hound 旧包等 |

## 2. WL 小样 v1（本轮新交 15 件，待 Muse 判）

小样审核图：`project/qa/gates/S2.1_wl_asset_sample_20270102/wl_ground_sample.png`（地表 8 张 ×3 倍 + 拼块 QA）、`wl_props_sample.png`（7 件按目标 px 摆进 48×24 菱形网格，含占地/目标高标注 + 48×48 玩家参考）；切图脚本与原生切片在 `art/processed/20270102_s2_1_wl_asset_sample/`。

### 2.1 地表 48×24（`assets/jintu/s2_1/ground/`，8 张）

真源工艺：`candidates_v2/20261230_s2_wl_ground48x24`（Gemini d4318d6c 满铺材质板 → 8 张 48×24 沙地候选 wl01–wl08）。本轮把 wl01–04 的细节（L/L_mean）统一到同一沙色 (178,141,98) 重建成 4 个 base kind，亮度对齐到差值 ≤1.5%；wl05–08 原色留作 accent。

| id | 名称 | 组 | 均值亮度 | 细节 sd | 路径 | 状态 |
|---|---|---|---:|---:|---|---|
| wl01_drift | 风蚀流沙 | base | 147.2 | 1.63 | `assets/jintu/s2_1/ground/wl01_drift.png` | 小样 v1 |
| wl02_packed | 压实沙泥 | base | 145.0 | 2.41 | `assets/jintu/s2_1/ground/wl02_packed.png` | 小样 v1 |
| wl03_gravel | 细砾沙 | base | 146.0 | 3.69 | `assets/jintu/s2_1/ground/wl03_gravel.png` | 小样 v1 |
| wl04_hardpan | 干硬龟壳土 | base | 145.2 | 2.64 | `assets/jintu/s2_1/ground/wl04_hardpan.png` | 小样 v1 |
| wl05_concrete |  | accent | 133.3 | 2.72 | `assets/jintu/s2_1/ground/wl05_concrete.png` | 小样 v1 |
| wl06_scorch |  | accent | 103.3 | 3.29 | `assets/jintu/s2_1/ground/wl06_scorch.png` | 小样 v1 |
| wl07_redrock |  | accent | 120.5 | 2.84 | `assets/jintu/s2_1/ground/wl07_redrock.png` | 小样 v1 |
| wl08_rustsand |  | accent | 129.2 | 2.79 | `assets/jintu/s2_1/ground/wl08_rustsand.png` | 小样 v1 |

### 2.2 道具 7 件（`assets/jintu/s2_1/props/`）

真源：`art/raw/ref_gemini_20261229/Gemini_Generated_Image_97b958403a913c5b.jpeg`（1344×756 WL 板底排 7 件：各带底板菱形与阴影；按暖度+残差去底、补洞、外扩渗色 4px、羽化后裁紧）。切片结果全部 **已按尺度表缩到目标 px**，锚点 = bottom_center（脚底=物件原点）。

| id | 中文 | 路径（assets 下） | 原生 px | 目标 px | 缩放 | 高（格） | 占地 | 状态 |
|---|---|---|---:|---:|---:|---:|---|---|
| wl_ruin_arch_rebar | 岩拱残墙 | `jintu/s2_1/props/wl_ruin_arch_rebar.png` | 170×170 | **72×72**（= 72×72 px @1x） | ×0.423 | 3.0 | 2x2 | 小样 v1 |
| wl_pump_generator | 泵机发电机 | `jintu/s2_1/props/wl_pump_generator.png` | 170×134 | **46×36**（= 46×36 px @1x） | ×0.269 | 1.5 | 1x1 | 小样 v1 |
| wl_dead_tree | 枯树 | `jintu/s2_1/props/wl_dead_tree.png` | 169×195 | **83×96**（= 83×96 px @1x） | ×0.492 | 4.0 | 1x1 | 小样 v1 |
| wl_tarp_shack | 篷布棚屋 | `jintu/s2_1/props/wl_tarp_shack.png` | 171×144 | **114×96**（= 114×96 px @1x） | ×0.667 | 4.0 | 2x2 | 小样 v1 |
| wl_pickup_truck | 皮卡车 | `jintu/s2_1/props/wl_pickup_truck.png` | 170×118 | **69×48**（= 69×48 px @1x） | ×0.407 | 2.0 | 2x1 | 小样 v1 |
| wl_rock_pile | 石堆 | `jintu/s2_1/props/wl_rock_pile.png` | 171×140 | **44×36**（= 44×36 px @1x） | ×0.257 | 1.5 | 1x1 | 小样 v1 |
| wl_watchtower_scaffold | 瞭望架 | `jintu/s2_1/props/wl_watchtower_scaffold.png` | 171×166 | **124×120**（= 124×120 px @1x） | ×0.723 | 5.0 | 2x2 | 小样 v1 |

注：目标高 = 格数 × 24 px（3 格=72、1.5 格=36、4 格=96、2 格=48、5 格=120），与尺度表一致；落地前 config 未改（等判过）。

## 3. s2_1 物件 · 其余 74 件（OA 54 / MU 20；final 48 / temp 26）

来源：`intake20261230` 切片（与 `jintu/s2_1/props` 同 sha）。**当前 px 是切片原尺寸，未按新尺度表缩放**；"尺度表目标"一列是按 2027-01-02 尺度表换算的建议值（等比定高：96 / 48 / 24 px），"处置"一列是 2027-01-02 方案已判过的处置（缩放 / 藏 / 留用其中 6 件，其余 temp 全藏 68 件含 final 之外的场景占位）。

### 3.1 处置汇总

- 藏：20 件
- 缩放：48 件
- 留用（替换前临时）：6 件
- 口径：final 48 件保留、按尺度表缩放后供各自生态场景使用（不出现在 WL 出生点一屏）；temp 26 件里 6 件留用（出生点营地借用：mu_glowcap_cyan_cluster、oa_campfire_tripod_pot、oa_crate_backpack_stack、oa_firewood_stack、oa_rusted_signpost、oa_workbench_tools），20 件藏。

### 3.2 逐件（74）

| id | 生态 | 质量状态 | 当前 px | 尺度表目标 | 处置 | 中文/说明 |
|---|---|---|---:|---|---|---|
| mu_cracked_pod | mu | final | 257×198 | 48px 高（2格，1×1）≈ 62×48 | 缩放 | 破囊流液 |
| mu_hollow_stump | mu | final | 257×174 | 24px 高（1格，1×1）≈ 35×24 | 缩放 | 枯桩根座 |
| mu_pod_cluster | mu | final | 256×219 | 48px 高（2格，1×1）≈ 56×48 | 缩放 | 绿菌囊丛 |
| mu_root_bundle | mu | final | 224×183 | 24px 高（1格，1×1）≈ 29×24 | 缩放 | 根须束 |
| mu_sapling_root_hole | mu | final | 256×177 | 24px 高（1格，1×1）≈ 35×24 | 缩放 | 根孔小苗 |
| mu_slime_pod_cluster | mu | final | 211×177 | 24px 高（1格，1×1）≈ 29×24 | 缩放 | 半透孢团 |
| mu_valve_root | mu | final | 240×230 | 48px 高（2格，1×1）≈ 50×48 | 缩放 | 阀门缠根 |
| mu_valve_root_b | mu | final | 235×227 | 48px 高（2格，1×1）≈ 50×48 | 缩放 | 阀门缠根 |
| mu_valve_root_pods | mu | final | 240×224 | 48px 高（2格，1×1）≈ 51×48 | 缩放 | 阀门+菌囊 |
| mu_biomass_mother_bulb | mu | temp_candidate | 491×429 | 96px 高（4格，2×2）≈ 110×96 | 藏 | 12-29 切件实验件；eco 为建议归类、footprint/遮挡为档位建议，待 GLM/DS 复核后再置 final |
| mu_crystal_ore_rock | mu | temp_candidate | 324×272 | 48px 高（2格，1×1）≈ 57×48 | 藏 | 12-29 切件实验件；eco 为建议归类、footprint/遮挡为档位建议，待 GLM/DS 复核后再置 final |
| mu_fungi_log_bundle | mu | temp_candidate | 338×282 | 48px 高（2格，1×1）≈ 58×48 | 藏 | 12-29 切件实验件；eco 为建议归类、footprint/遮挡为档位建议，待 GLM/DS 复核后再置 final |
| mu_glow_mushroom_deadwood | mu | temp_candidate | 284×250 | 24px 高（1格，1×1）≈ 27×24 | 藏 | 12-29 切件实验件；eco 为建议归类、footprint/遮挡为档位建议，待 GLM/DS 复核后再置 final |
| mu_glowcap_cyan_cluster | mu | temp_candidate | 310×274 | 48px 高（2格，1×1）≈ 54×48 | 留用（替换前临时） | 12-29 切件实验件；eco 为建议归类、footprint/遮挡为档位建议，待 GLM/DS 复核后再置 final |
| mu_hollow_stump_shelf_fungi | mu | temp_candidate | 307×285 | 48px 高（2格，1×1）≈ 52×48 | 藏 | 12-29 切件实验件；eco 为建议归类、footprint/遮挡为档位建议，待 GLM/DS 复核后再置 final |
| mu_purple_cap_stump | mu | temp_candidate | 285×254 | 24px 高（1格，1×1）≈ 27×24 | 藏 | 12-29 切件实验件；eco 为建议归类、footprint/遮挡为档位建议，待 GLM/DS 复核后再置 final |
| mu_rock_platform_moss | mu | temp_candidate | 486×440 | 96px 高（4格，2×2）≈ 106×96 | 藏 | 12-29 切件实验件；eco 为建议归类、footprint/遮挡为档位建议，待 GLM/DS 复核后再置 final |
| mu_root_arch_gate | mu | temp_candidate | 489×461 | 96px 高（4格，2×2）≈ 102×96 | 藏 | 12-29 切件实验件；eco 为建议归类、footprint/遮挡为档位建议，待 GLM/DS 复核后再置 final |
| mu_scrap_gantry_wreck | mu | temp_candidate | 495×433 | 96px 高（4格，2×2）≈ 110×96 | 藏 | 12-29 切件实验件；eco 为建议归类、footprint/遮挡为档位建议，待 GLM/DS 复核后再置 final |
| mu_trumpet_mushroom_white | mu | temp_candidate | 260×248 | 24px 高（1格，1×1）≈ 25×24 | 藏 | 12-29 切件实验件；eco 为建议归类、footprint/遮挡为档位建议，待 GLM/DS 复核后再置 final |
| oa_abandoned_enclosure | oa | final | 257×208 | 48px 高（2格，1×1）≈ 59×48 | 缩放 | 笼架废墟 |
| oa_armor_wall_panel | oa | final | 230×213 | 48px 高（2格，1×1）≈ 52×48 | 缩放 | 墙体面板 |
| oa_battery_rack_broken | oa | final | 257×209 | 48px 高（2格，1×1）≈ 59×48 | 缩放 | 倒塌机柜 |
| oa_battery_rack_intact | oa | final | 258×208 | 48px 高（2格，1×1）≈ 60×48 | 缩放 | 电池机柜 |
| oa_blast_door | oa | final | 184×189 | 48px 高（2格，1×1）≈ 47×48 | 缩放 | 墙体门件 |
| oa_broken_fence_root | oa | final | 333×251 | 48px 高（2格，1×1）≈ 64×48 | 缩放 | 破损围栏 |
| oa_broken_leaking_pipe | oa | final | 333×263 | 48px 高（2格，1×1）≈ 61×48 | 缩放 | 破管带绿液 |
| oa_broken_pipe | oa | final | 232×172 | 48px 高（2格，1×1）≈ 65×48 | 缩放 | 废管件 |
| oa_broken_rack_frame | oa | final | 259×182 | 24px 高（1格，1×1）≈ 34×24 | 缩放 | 倒伏框架 |
| oa_cable_junction_box | oa | final | 145×147 | 24px 高（1格，1×1）≈ 24×24 | 缩放 | 线缆盒，左上角带短线残边 |
| oa_collapsed_wall_rubble | oa | final | 330×220 | 48px 高（2格，1×1）≈ 72×48 | 缩放 | 废墟堆 |
| oa_concrete_highway_bridge | oa | final | 485×462 | 96px 高（4格，2×2）≈ 101×96 | 缩放 | 大型结构，断筋外露 |
| oa_corner_wall_panel | oa | final | 232×174 | 48px 高（2格，1×1）≈ 64×48 | 缩放 | L 形转角面板 |
| oa_corrugated_barricade | oa | final | 242×195 | 48px 高（2格，1×1）≈ 60×48 | 缩放 | 沙袋+铁皮 barricade |
| oa_cracked_wall_root | oa | final | 313×234 | 48px 高（2格，1×1）≈ 64×48 | 缩放 | 开裂残墙 |
| oa_crane_work_boat | oa | final | 488×423 | 96px 高（4格，2×2）≈ 111×96 | 缩放 | 半沉驳船，睡莲环绕 |
| oa_damaged_bunker_stilt | oa | final | 451×274 | 96px 高（4格，2×2）≈ 158×96 | 缩放 | 冒烟破损地堡 |
| oa_fence_rubble | oa | final | 332×198 | 24px 高（1格，1×1）≈ 40×24 | 缩放 | 倒伏围栏 |
| oa_hatch_cover | oa | final | 235×153 | 48px 高（2格，1×1）≈ 74×48 | 缩放 | 顶部盖板 |
| oa_low_stone_wall | oa | final | 274×164 | 48px 高（2格，1×1）≈ 80×48 | 缩放 | 残墙 |
| oa_old_wheel_brush | oa | final | 255×167 | 24px 高（1格，1×1）≈ 37×24 | 缩放 | 废弃轮件+草 |
| oa_overgrown_pod_house | oa | final | 490×274 | 96px 高（4格，2×2）≈ 172×96 | 缩放 | 被菌根覆面 |
| oa_pipe_fittings_wire | oa | final | 226×198 | 24px 高（1格，1×1）≈ 27×24 | 缩放 | 接头+电线 |
| oa_pipe_root_bundle | oa | final | 328×225 | 48px 高（2格，1×1）≈ 70×48 | 缩放 | 管道+根须 |
| oa_rock_cliff_broken_rails | oa | final | 490×397 | 96px 高（4格，2×2）≈ 118×96 | 缩放 | 岩崖+废钢轨 |
| oa_rock_cluster | oa | final | 227×190 | 24px 高（1格，1×1）≈ 29×24 | 缩放 | 岩石组 |
| oa_ruined_pump_pipe_building | oa | final | 501×393 | 96px 高（4格，2×2）≈ 122×96 | 缩放 | 被植被吞没的泵房 |
| oa_rusted_plate_scatter | oa | final | 249×157 | 24px 高（1格，1×1）≈ 38×24 | 缩放 | 贴地废板装饰 |
| oa_rusty_ramp_bridge | oa | final | 443×432 | 96px 高（4格，2×2）≈ 98×96 | 缩放 | 坡道引桥 |
| oa_satellite_dish | oa | final | 182×172 | 48px 高（2格，1×1）≈ 51×48 | 缩放 | 通讯件 |
| oa_steel_truss_walkway | oa | final | 426×456 | 96px 高（4格，2×2）≈ 90×96 | 缩放 | 高架步行桥，藤蔓覆面 |
| oa_stilt_house_intact | oa | final | 450×367 | 96px 高（4格，2×2）≈ 118×96 | 缩放 | 水上高脚屋 |
| oa_succulent_banyan_tree | oa | final | 440×461 | 96px 高（4格，2×2）≈ 92×96 | 缩放 | 大型植被，垂蔓 |
| oa_succulent_root_rosette | oa | final | 253×168 | 24px 高（1格，1×1）≈ 36×24 | 缩放 | 贴地植被 |
| oa_unfinished_frame_stilt | oa | final | 461×361 | 96px 高（4格，2×2）≈ 123×96 | 缩放 | 木骨架脚手架 |
| oa_valve_pipe_rubble | oa | final | 334×223 | 48px 高（2格，1×1）≈ 72×48 | 缩放 | 废墟管件 |
| oa_vent_panel | oa | final | 188×213 | 48px 高（2格，1×1）≈ 42×48 | 缩放 | 墙面板件 |
| oa_vine_chainlink_fence | oa | final | 318×257 | 48px 高（2格，1×1）≈ 59×48 | 缩放 | 围栏 |
| oa_vine_wall_segment | oa | final | 312×233 | 48px 高（2格，1×1）≈ 64×48 | 缩放 | 残墙段 |
| oa_campfire_tripod_pot | oa | temp_candidate | 311×316 | 48px 高（2格，1×1）≈ 47×48 | 留用（替换前临时） | 12-29 切件实验件；eco 为建议归类、footprint/遮挡为档位建议，待 GLM/DS 复核后再置 final |
| oa_crate_backpack_stack | oa | temp_candidate | 321×249 | 24px 高（1格，1×1）≈ 31×24 | 留用（替换前临时） | 12-29 切件实验件；eco 为建议归类、footprint/遮挡为档位建议，待 GLM/DS 复核后再置 final |
| oa_deadwood_hollow_log | oa | temp_candidate | 536×407 | 96px 高（4格，2×2）≈ 126×96 | 藏 | 12-29 切件实验件；eco 为建议归类、footprint/遮挡为档位建议，待 GLM/DS 复核后再置 final |
| oa_defense_barricade_scrap_wire | oa | temp_candidate | 355×272 | 48px 高（2格，1×1）≈ 63×48 | 藏 | 12-29 切件实验件；eco 为建议归类、footprint/遮挡为档位建议，待 GLM/DS 复核后再置 final |
| oa_firewood_stack | oa | temp_candidate | 296×228 | 24px 高（1格，1×1）≈ 31×24 | 留用（替换前临时） | 12-29 切件实验件；eco 为建议归类、footprint/遮挡为档位建议，待 GLM/DS 复核后再置 final |
| oa_furnace_generator_rig | oa | temp_candidate | 472×447 | 96px 高（4格，2×2）≈ 101×96 | 藏 | 12-29 切件实验件；eco 为建议归类、footprint/遮挡为档位建议，待 GLM/DS 复核后再置 final |
| oa_gear_pile | oa | temp_candidate | 314×240 | 24px 高（1格，1×1）≈ 31×24 | 藏 | 12-29 切件实验件；eco 为建议归类、footprint/遮挡为档位建议，待 GLM/DS 复核后再置 final |
| oa_grave_cairn_cross | oa | temp_candidate | 301×299 | 48px 高（2格，1×1）≈ 48×48 | 藏 | 12-29 切件实验件；eco 为建议归类、footprint/遮挡为档位建议，待 GLM/DS 复核后再置 final |
| oa_lantern_crate_fuel | oa | temp_candidate | 272×281 | 48px 高（2格，1×1）≈ 46×48 | 藏 | 12-29 切件实验件；eco 为建议归类、footprint/遮挡为档位建议，待 GLM/DS 复核后再置 final |
| oa_rock_scatter_small | oa | temp_candidate | 319×224 | 24px 高（1格，1×1）≈ 34×24 | 藏 | 12-29 切件实验件；eco 为建议归类、footprint/遮挡为档位建议，待 GLM/DS 复核后再置 final |
| oa_rusted_signpost | oa | temp_candidate | 226×283 | 48px 高（2格，1×1）≈ 38×48 | 留用（替换前临时） | 12-29 切件实验件；eco 为建议归类、footprint/遮挡为档位建议，待 GLM/DS 复核后再置 final |
| oa_shelter_tarp_rock | oa | temp_candidate | 509×415 | 96px 高（4格，2×2）≈ 118×96 | 藏 | 12-29 切件实验件；eco 为建议归类、footprint/遮挡为档位建议，待 GLM/DS 复核后再置 final |
| oa_watchtower_scaffold | oa | temp_candidate | 431×507 | 96px 高（4格，2×2）≈ 82×96 | 藏 | 12-29 切件实验件；eco 为建议归类、footprint/遮挡为档位建议，待 GLM/DS 复核后再置 final |
| oa_water_filter_rig | oa | temp_candidate | 300×317 | 48px 高（2格，1×1）≈ 45×48 | 藏 | 12-29 切件实验件；eco 为建议归类、footprint/遮挡为档位建议，待 GLM/DS 复核后再置 final |
| oa_workbench_tools | oa | temp_candidate | 304×270 | 48px 高（2格，1×1）≈ 54×48 | 留用（替换前临时） | 12-29 切件实验件；eco 为建议归类、footprint/遮挡为档位建议，待 GLM/DS 复核后再置 final |

## 4. decal / 角色 / UI / 旧件（简表）

| 组 | 路径 | 张数 | 当前尺寸 | 状态 / 验收口径 |
|---|---|---:|---|---|
| decal | `assets/jintu/s2_1/decals/` | 16 | 170–246 宽不等 | final；本轮藏，不用于地表（尺寸目标 平铺 0 格、宽 ≤48px） |
| 角色八向/桥接 | `assets/jintu/dir8/*`、`jintu/t086/` | 11 | 48×384（8 帧 48×48）等 | temp；玩家站立单帧 = `jintu/dir8/player/player_stand_8dir_1f.png`；步6 换真八向 |
| 搭子 HUD 情绪 | `assets/jintu/companion/` | 6 | 512×512 | HUD 用，不进世界 |
| 阴影 | `assets/jintu/fx/` | 4 | 见 csv | temp；随宿主占地宽缩放（1×1→48、2×2→96） |
| 掉落/资源图标 | `assets/jintu/icons/` | 5 | 见 csv | UI 用 |
| 7 搭子人设页 | `assets/art/skins/` | 14 | front 260×660、avatar 170×170 | 设定/对话用，不进世界 |
| UI kit | `assets/ui_s2/`（26）+ `assets/jintu/ui/`（29） | 55 | 见 csv | UI 用原尺寸 |
| 旧件（作废待清退） | `assets/jintu/{tiles,tiles/iso,props,proto,sheets,terrain,map,map2}` | 52 | 见 csv | 作废，不进新画面（详见第 1 节与 `contacts/contact_legacy.png`） |
| 切片源存档 | `assets/jintu/intake20261230/` | 41 | 同 s2_1 | 与 s2_1 同 sha 副本，不直接引用 |

## 5. 真源板 art/raw（167 张）

| 批 | 路径（art/raw 下） | 张数 | 状态 | 内容 |
|---|---|---:|---|---|
| ref_gemini_20261229 | `ref_gemini_20261229` | 14 | 源板-已切 | 三生态真源板（旧 13 + 总览 + manifest）；切出 s2_1 74 件 + WL 7 件 |
| new_gemini_20261230 | `new_gemini_20261230` | 11 | 源板-已切 | 新批切片真源（产出 s2_1 74 切片） |
| ref_desktop_20261229_night/doubao | `ref_desktop_20261229_night/doubao` | 19 | 源板-未切 | 豆包批次 19 张（OA/MU 灰紫成件/汇编板） |
| ref_desktop_20261229_night/gemini_new | `ref_desktop_20261229_night/gemini_new` | 21 | 源板-未切 | Gemini 新批 21 张（含 WL 掩体/残骸/矿石采集四状态 3 张 + OA/MU 桥整件等） |
| candidates_v2 | `candidates_v2` | 102 | 候选/工艺样 | wl_ground48x24（地表工艺源）、wl_camp_dusk_v2 旧 mock、旧 iso 候选、hound 旧包等 |

### 5.1 本轮补进工作区的 40 张（`ref_desktop_20261229_night/`，原只在旧工作区）

核对方法：对旧工作区 `D:\GameDev\project\ashland-s2\art\raw\ref_desktop_20261229_night` 的 41 个文件（40 图 + manifest.csv）与当前工作区全量图片做 sha1 比对，**仅 1 张相同，39 张只在旧工作区**；已整批复制进 `art/raw/ref_desktop_20261229_night/`（41/41 sha1 校验一致），随本次同步进仓。联系表：`contacts/src_20261229_doubao.png`、`contacts/src_20261229_gemini_new.png`。

其中对 WL 有用的板（已目视确认）：

| 文件（gemini_new/） | 尺寸 | 内容 | 状态 |
|---|---|---|---|
| `Gemini_Generated_Image_5eecb604cdc78e91.png` | 1024×1024 | **WL 掩体/据点板**：掩体四状态（完好/施工中/破损燃烧/半埋沙中）+ 墙/转角墙/窗墙/门/沙袋围栏/地基板/吊臂/卫星天线/电缆箱 零件 | 未切片 |
| `Gemini_Generated_Image_5eecb604cdc78e91 (1).png` | 1024×1024 | **WL 残骸屏障板**：沙袋墙、铁丝网围栏、管道 各 3 状态（完好/破损/废墟）+ 断柱/砖堆/车轮/铁板 小件 | 未切片 |
| `Gemini_Generated_Image_5eecb604cdc78e91.jpeg` | 1024×1024 | **WL 采集物四状态板**：半埋合金残骸矿 / 砂岩铁矿脉 / 半埋废弃机电核心（各 4 状态）+ 采集掉落物切图 4 类（装甲板/齿轮连杆/铜绞线/铁矿石碎块） | 未切片 |
| `Gemini_Generated_Image_5eecb604cdc78e91 (2).png` | 1024×1024 | 6 件废土工具/武器（斧锤、镐、砍刀、鱼叉、钩、链锯） | 未切片（装备/UI 概念） |
| `Gemini_Generated_Image_5b3c8db8e855687f.jpeg` | 1344×756 | OA×菌混合板：8 格方贴图 + 中央 3×3 示例 + 底排 7 件 | 未切片 |
| `Gemini_Generated_Image_d4318d6c40265155 (1).png` | 1344×756 | 3 件 OA 桥/断桥/坡道 透明整件 | 未切片 |
| `Gemini_Generated_Image_746d1e4b2e48dcec (1).png` | 1344×756 | 3 件 MU 菌化桥 透明整件 | 未切片 |
| 其余 14 张（2637ebed / 6afe5e94 / 746d1e4b / d4318d6c / d93f18d3 各版本） | 1024²/1344×756 | OA/MU 零件板、地块片、菌植/生物概念 | 未切片（见联系表） |

豆包 19 张（`doubao/`，2508×1672×6 + 2048²×13）：OA/MU 灰紫旧工业×菌 成件/汇编板（建筑、设备、菌植、矿石等），见 `contacts/src_20261229_doubao.png`；未切片。

## 6. 未进工作区（只在 host 电脑其它目录）

| 位置 | 内容 | 是否入仓 | 说明 |
|---|---|---|---|
| `C:\Users\86182\Desktop\待清理区_20261231\` | 17 个弃件子目录 + `台账.csv`（含 04_美术QA可再生帧、05_旧占位试验包_A112_p0_wl_oa_slice、06_重复副本_ref_desktop_20261229_night、07_intake否决件_残边不达标、08_intake中间分块_raw、09_gemini_cuts重复副本、11_智谱旧批次×3、17_S1旧怪物素材_腐犬 等） | **否** | 2026-12-31 清洗弃件区，按口径不补进；若 host 指名其中某件（如 07 否决件 / 17 腐犬做参考），我再补进工作区 |
| `D:\GameDev\project\ashland-s2\art\raw\candidates_v2\20261228_s2_p0_wl_oa_slice\` | 49 张（38 地表 tile + 4 props + 7 QA） | **否** | A112 旧 P0 占位试验包，已判不作为美术；留旧工作区 |
| `C:\Users\86182\Desktop\新增美术资产\` | 空目录（0 文件） | 否 | host 若往这里放新图，请在交付时提示一句，我补进 `art/raw/` 并重算清单 |
| `C:\Users\86182\Desktop\美术资产` | —（本机已无此路径） | — | 2026-12-29 原件路径；现有副本在 `art/raw/ref_gemini_20261229` 与 `ref_desktop_20261229_night` |
| 旧工作区 `D:\GameDev\project\ashland-s2\art\` 其余（processed/cleanup/refs/tools） | 旧过程件/脚本 | 否 | 过程件不入仓，真源已按上表补进 |

非美术目录（档案室、记忆星图、个人知识库_附件、项目\ 等）不在本清单范围。

## 7. 备注

- 本轮**未改 config、未动任何现有资产文件**（只新增 WL 小样 15 张、`art/raw/ref_desktop_20261229_night/` 40 张、`art/processed/20270102_s2_1_wl_asset_sample/` 小样产物、`docs/art_inventory/` 本目录）。
- 74 件 s2_1 物件的 96/48/24 目标与缩放/藏处置均来自 2027-01-02 已判方案；等 WL 小样判过、进场景时一起执行。
- 缺件与"切不出来需 host 补"的逐件清单见 `docs/art_inventory/missing_assets.md`。
