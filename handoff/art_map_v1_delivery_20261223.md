# 烬土 · MAP1 有限地图 v1 美术输入件交付（art → DeepSeek / 大肥鱼 / host）

- 日期：2026-12-23　美术：豆包/art　方向：Gemini《烬土官方美术设计规范》
- 包根：`art/raw/candidates_v2/20261223_map_v1/`　清单：`map_v1_manifest.json`（24 个文件，含字节数 / SHA256 / 尺寸 / 来源）
- 状态：**候选 v1（美术定稿），未拷入 `project/godot`，未改任何代码/配置。** 接入与实机验收归 DeepSeek / host。
- 依据：`handoff/s0_map_v1_tech_assessment_20261223.md`（开工前输入 ①②③④）、档案室《55_口径单_GLM_地图玩法四裁》、`handoff/art_map_v1_proposal_20261223.md`（方案稿 / 分区蓝图）。
- 口径一句话：**整图 2048×1280 px = 世界 rect = 64×40 m @32 px/m**；岛形陆地 52.6×28.5 m 在 rect 内，外环（浅滩→深水→雾）直接烘在图内，不另扩 rect。

---

## 1. 交付对照（评估清单 ①–④）

| 评估输入件 | 文件（`final/art/jintu/map/` 下） | 规格 |
|---|---|---|
| ① 整图 2048×1280 | `map1_ground_baked_2048x1280.png` | 2048×1280 RGB；`LANCZOS` 自原生 1942×1214（+5.4% 轻微上采样，如实标注）。只画地面 + 岸线 + 烘焙雾；无墙、无角色/怪/树/石/掉落/文字/UI。 |
| ① 2× 母版 | `map1_ground_master_4096x2560.png` | 4096×2560；1× 整图 `LANCZOS ×2 + UnsharpMask(r2.0, 55%, 2)`（**非 AI 超分**，如实标注）。 |
| ② walkmask | `map1_walkmask_512x320.png` | 512×320，1 格 = 4 px = 0.125 m。**三值：0 黑 = blocked / 128 灰 = shallow（可走，速度 ×0.6）/ 255 白 = land（全速）**，与评估「白=可走 / 灰=浅滩 / 黑=水」一致。 |
| ③ 群系权重 | `map1_biome_mask_512x320.png` + `map1_zones.json` | 512×320，8 类 RGB 调色板（见 §3），与 walkmask 同格网、同左上角对齐。 |
| ④ 可选雾片 | `../materials/fog_puff_512.png`、`../materials/fog_edge_2048x1280.png` | 复用并行候选包 `20261223_s1_map1_pack/materials/` 的同名两片（可平铺雾团 / 同尺寸边缘雾叠加层），仅作可选动态雾，不依赖。 |
| 辅助 | `map1_zones.json` | rect / 阈值 / 8 类 palette 与面积 / 锚点 / 地标 / 导引路径折线 / 夜袭与精英 marker。**非运行时真源**，数值迁入 `project/config` 后以配置表为准。 |

路径（相对包根）：

```
art/raw/candidates_v2/20261223_map_v1/
├─ map_v1_manifest.json
├─ final/art/jintu/map/{map1_ground_baked_2048x1280.png, map1_ground_master_4096x2560.png,
│                        map1_walkmask_512x320.png, map1_biome_mask_512x320.png, map1_zones.json}
├─ final/art/jintu/materials/{fog_puff_512.png, fog_edge_2048x1280.png}
├─ qa/{map1_walk_overlay_1024x640.png, map1_anchors_overlay_1024x640.png,
│      map1_masks_side_by_side.png, map1_lake_edge_zoom.png}
├─ source/{map1_gen_native_1942x1214.png, geo_guide_used_as_layout_ref_2048x1280.png}
└─ scripts/{build_map_v1_masks.py（版式导引图几何草稿，已废弃不用）, build_map_v1_masks_from_art.py（终稿掩码/zones/QA 唯一生成器）}
```

---

## 2. walkmask 语义与实测

- 生成方式：**由终稿整图逐格复核分割后美术定稿、固化为 PNG**（`build_map_v1_masks_from_art.py`，一次性生成 + 叠加图人工核对）；运行时只读 PNG，程序不从像素猜碰撞。
- 取值：`255` land（全速）／`128` shallow（可走，速度 ×0.6）／`0` blocked（外海深水、雾带、内湖（含湖心小岛）、右下小水洼）。读取建议：`≥250` land、`64..192` shallow、其余 blocked；导入用最近邻（不插值）。
- **浅滩 = 外海岸线外 2.0 m 灰带**（GLM 55「岸线 2–4 m 过渡带」取下沿 2 m；湖岸 / 水洼沿岸**不设**灰带）。
- 面积：land **1024.5 m²**、shallow **336.5 m²**；陆地 bbox px `[172, 188, 1860, 1104]`（≈ 52.6×28.5 m，即 x 5.4–58.0 m、y 5.9–34.4 m）。
- 自检（脚本输出，全部通过）：
  - 营地 (1112,660) **欧氏 12.0 m 圈严格全 255（无水、无滩涂）**；欧氏 8.0 m 圈全 255；
  - 出生 (1112,576)、搭子 (1076,596) 均 walk=255；
  - 全图 walk>0 格 **100% 从营地四连通可达**（unreachable = 0）；
  - 导引路径 7 条折线全部顶点落在 255；
  - 以营地为心 30 m 圈：land 46.6% / shallow 14.8% / blocked 38.7%（≈1300 m² 可撒点陆面）。

---

## 3. biome mask（8 类，512×320）

| id | 名称 | RGB | 面积 m² | 说明 |
|---|---|---|---|---|
| 0 | deep_water | (26,32,48) | 1198.9 | 外海深水 + 雾带 + 内湖 + 小水洼 = blocked |
| 1 | shallow | (58,86,96) | 336.5 | 外岸 2 m 浅滩带（与 walkmask 的 128 完全同格） |
| 2 | camp_ground | (150,128,104) | 251.2 | 营地踩实暖土（距营地 ≤12 m 且暖土色） |
| 3 | mycelium_dense_a | (84,72,118) | 125.0 | 菌毯密区 A（NW / 北，y<640 px） |
| 4 | mycelium_wet_b | (72,74,112) | 27.2 | 菌毯湿区 B（西南 / 绕湖圈，y≥640 px） |
| 5 | scorched_open | (96,92,88) | 378.6 | 焦壳开阔区（东侧龟裂区） |
| 6 | open_transition | (98,90,100) | 212.4 | 开阔过渡地（非密区非焦壳的其余陆地） |
| 7 | path | (176,148,112) | 30.2 | 暖土路面（营地 12 m 外的亮暖土带，导引路走向） |

- 分区由终稿画面色块归类定稿（一次生成，非运行时分类），精度 ±1 格（0.125 m）。**只给相对分区与权重档，不替 GLM 定刷新数值**；刷点权重、上限、间隔以 GLM 表 + `s0_map.json` 为准。
- 注：画面里菌毯湿区 B 不如密区 A 醒目（紫毯集中在 NW/北 + 绕湖一圈），湿区 B 面积偏小（27.2 m²），属于画面如实；如需放大湿区权重可在程序侧按邻域权重补，不改图。

---

## 4. 锚点与 marker（世界 px；`/32` = 米）

| 项 | px | m | 校验 |
|---|---|---|---|
| 营地 `camp`（home / 营火 hub） | **(1112, 660)** | (34.75, 20.625) | 欧氏 8 m / 12 m 圈全 255 |
| 玩家出生 `player_spawn` | **(1112, 576)** | (34.75, 18.00) | walk=255，营地北 2.6 m |
| 搭子出生 `partner_spawn` | **(1076, 596)** | (33.625, 18.625) | walk=255，营地西北 2.0 m |
| 营地 8 m 建造圈 | r = 256 px | 8.0 m | 全 255、全在烘焙暖土面内 |
| 营地 12 m 踩实安全圈 | r = 384 px | 12.0 m | 全 255（无水）；0 节点 0 主动怪由程序保证 |
| 出生 30 m 保底圈 | r = 960 px | 30.0 m | 程序在 land 格上落 8 件保底 + 巨伞孢塔 / 钙化枯菌 |
| 夜袭入口 NW（S1 预留）`entry_nw_myco_edge` | (302, 430) | (9.44, 13.44) | 菌毯密区 A 西北边缘、可走 |
| 夜袭入口 SE（S1 预留）`entry_se_scorch_edge` | (1826, 842) | (57.06, 26.31) | 焦壳开阔区东南边缘、可走 |
| 精英位 S2 预留 `elite_scorched_01` | (1298, 682) | (40.56, 21.31) | 焦壳区质心附近、可走 |

地标（`zones.landmarks`，供参考）：内湖 centroid (559,838) bbox [404,736,732,940] 面积 31.5 m²；右下小水洼（含东南湾口，rect 统计）centroid (1673,926) bbox [1524,828,1812,1012] 40.8 m²。

---

## 5. 对 GLM《55 口径单》逐条对账

| 55 口径 | 本包落法 | 状态 |
|---|---|---|
| 主岛 64×40 m，外环三层（浅水/深水/雾，无墙） | 整图 = 64×40 m；外环浅滩（2 m 灰带）→ 深水 → 烘焙紫灰雾，无硬边 | ✅ |
| 营地 8 m 建造圈全陆、踩实区 ≥12 m 内无节点/无水/0 主动怪 | 锚点移到 (1112,660)，欧氏 12 m 圈全 255；8 m 圈全陆；节点/刷怪 0 由程序按半径执行 | ✅（锚点较导引移动，见 §6） |
| 出生 30 m 保底 8 件 + ≥1 巨伞孢塔 + ≥1 钙化枯菌、不落水/雾 | 30 m 圈内陆地 ≈1300 m²；程序按 walkmask 只落 255 格 | ✅（撒点归工程） |
| 密区×2 承载约 60% 节点（树 6–8/区块、草 8–10/区块）、焦壳岩 4–6/区块、全图 ≤40 | biome mask 提供 2 密区 + 焦壳分区与面积；数值由程序表按 55 落 | ✅（分区就绪） |
| 主湖西南确认、东焦壳小水洼确认、全部水域不可取水、深水+湖面不可进 | 内湖（西南，含绕湖岔路）× 小水洼（东南焦壳侧）均 blocked；湖岸无浅滩灰带、无任何交互 | ✅ |
| 浅水滩涂可走 ×0.6，滩涂 = 岸线 2–4 m 过渡带 | 外岸线外 2.0 m 灰带（取下沿），walk=128 | ✅ |
| S0 刷怪 = 腐犬 only；同屏 ≤3、游荡 ≤5、补充 ≤2/日、同点 ≥120 s、距玩家 ≥15 m、营地 12 m/水域/雾带 0 刷怪 | 仅提供分区与 blocked 判定依据；阈值全部落 `project/config`（程序执行） | ✅（分区就绪） |
| 夜袭入口 2 处对角（NW 菌毯密区边缘 + SE 焦壳边缘）、S2 精英 marker 1 个 | `zones.raid_entry_markers_s1` / `zones.elite_marker_s2` 各给 1 点，均落在 255 | ✅ |

---

## 6. 与导引稿 / 评估的差异与如实声明（不掩盖）

1. **原生尺寸**：`image_edit` 请求 2048×1280 实际输出 1942×1214；1× 导入图为 LANCZOS 上采样 +5.4%，2× 母版 4096×2560 为插值放大（非 AI 超分）。zoom 1.0 下视口 1280×720 取源 1280×720 像素，清晰度足够；若后期要真 4K 母版，需单开超分/重生成。
2. **世界 rect 口径**：整图 2048×1280 = 世界 rect（64×40 m），外环水雾烘在图内，**未另扩 72×48 m**；与评估稿「主岛 64×40 + 外环 ≈72×48」的表述差异以本口径为准（与 `art_map1_delivery` 并行包同口径）。
3. **岛形比导引稿小**：终稿陆地 52.6×28.5 m（1024.5 m²），导引草稿约 55×30.6 m（1280 m²）；岸线、湖、水洼、路网位置以终稿画面为准，掩码按终稿画面重新定稿（非沿用导引草稿掩码）。
4. **营地锚点移动**：(1010,775) → **(1112,660)**。原因：导引位置距湖岸仅 8.4 m，无法满足 55「12 m 踩实区无水」；终稿 (1112,660) 在画面暖土空地内且欧氏 12 m 圈全为陆地。出生 / 搭子锚点随之改为 (1112,576) / (1076,596)。
5. **内湖湖心小岛**：终稿画面内湖中有一块露出的小洲（观感）。碰撞与撒点按整块 blocked 处理（湖 + 洲一并不可进、不撒点），已在 `map1_lake_edge_zoom.png` 核对。
6. **右下小水洼**：与东南海湾相通（画面），整块 blocked，沿岸不留浅滩灰带。
7. **营地视觉土面**：烘焙暖土约 9–10 m 半径；12 m 安全圈东侧压到焦壳边缘（逻辑安全圈按半径执行，不按色块）。
8. **群系分类精度**：按终稿画面色块归类（±1 格 = 0.125 m）；过渡边缘为锯齿像素级，撒点如贴边，程序应做 ±1 格腐蚀或半径重试，避免点落水边。
9. **并行包声明**：同目录另有并行产出的候选包 `art/raw/candidates_v2/20261223_s1_map1_pack/` 及 `handoff/art_map1_delivery_20261223.md`（另一版选图 `map1_refine_a`、256×160 五值 walkmask、营地 (952,690) 等不同口径，未进入任何 commit、未被任何文档引用）。**本包（`20261223_map_v1`）为 MAP1 唯一生效交付**；并行包仅复用 `materials/fog_puff_512.png`、`fog_edge_2048x1280.png` 两片雾素材。两者并存时，以本交付与 `map1_zones.json` 为准。
10. **没做的**：动态水面 / 可拼岸线 tile（v1 不做，MAP2+）、可平铺雾片仅作可选素材未烘焙进程序、取水交互（S0 无，不做假 affordance）。

---

## 7. QA 与复现

- 叠加核对（`qa/`）：`map1_walk_overlay_1024x640.png`（红=陆地边界，青=浅滩边界）、`map1_anchors_overlay_1024x640.png`（8/12/30 m 圈 + 锚点 + marker）、`map1_masks_side_by_side.png`（walkmask | biome）、`map1_lake_edge_zoom.png`（湖岸放大）。
- 复现：`python scripts/build_map_v1_masks_from_art.py`（输入 `work/gen_raw_01.png`，输出 `work/` 与 `final/` 的全部掩码/zones/QA；纯 PIL+numpy，无 scipy/cv2）。`work/` 下 `_*.npy`、`_*.png` 为脚本临时文件，不入交付。
- 生成来源（`map_v1_manifest.json::provenance`）：`image_edit` seedream_5.5；参考 3 张（版式导引图 `https://aka.doubaocdn.com/s/koFyhiQWND`、画风参考 `https://aka.doubaocdn.com/s/JU3hEeWQ51`、分区色块 `https://aka.doubaocdn.com/s/KuaFyvSWUW`）；原生输出 `https://aka.doubaocdn.com/s/FpaibGRwX1`。

## 8. 给 DeepSeek 的接入要点（细节见 `handoff/s0_map1_kickoff_20261223.md`）

1. `final/art/jintu/map/*.png` 拷入 `project/godot/assets/jintu/map/`，`map1_zones.json` 的数值迁入 `project/config/s0_map.json::map_v1`（config 为唯一真源）；地表沿用 `mode=single` 可换底图接口（`rect [0,0,2048,1280]`），不回平铺。
2. 碰撞/减速唯一入口 `resolve_walkable(from,to)` 读 `map1_walkmask_512x320.png`（世界 px → 格 `floor(px/4)`）：255 全速、128 浅水 ×0.6、0 阻挡（沿边滑动）；放置/拾取/点地/AI 全走同一入口。
3. 撒点先落保底（30 m 圈内 8 件 + 物种保底）再撒权重（biome mask 8 类）；营地 12 m 0 节点 0 刷怪、8 m 圈全陆；同 seed 同布局；全图节点 ≤40。
4. 双档解耦：`fixture_wp9` 冻结（既有回归一字不改）+ `map_v1` 正式唯一档；`map1_*` 新套件 + `wp9_dryrun`/`wp9_survive3` 在 map_v1 档按 id 导航重跑，证据写 `S0_MAP1_20261223/`。