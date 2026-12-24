# MAP1 开工令 · main 补充口径（工程实施细项，2026-12-23）

配套：`handoff/s0_map1_kickoff_20261223.md`（GLM v1.1，玩法/分批/验收口径，已切到唯一生效包 `20261223_map_v1`）+ `handoff/s0_map_v1_tech_assessment_20261223.md`（DeepSeek 评估 a–d / 风险 / 验收）+ `handoff/art_map_v1_delivery_20261223.md`（豆包美术定稿）。本补充只写**工程落地/证据/纪律**，不重复玩法口径；冲突时以 GLM v1.1 + 评估为准，本条只补缺口。

## 1. 过时项更正（不要重做）

- **SPEED 110 / 110 / 60.8 已在 `b38baef` 落表**（`project/config/s0_status.json::movement`，`game_tables.gd::movement_px_s()` 读表），MAP1 不重落、不改值；GLM 令 §2「SPEED 随批 M1 落」视为已完成。
- 吹哨软召回 + 松弛跟随带已在 `e02cadf`（复核单 60）完成，不属 MAP1。

## 2. `project/config/s0_map.json` 建议结构（config 唯一真源；字段名可微调，语义须齐）

```jsonc
{
  "schema_version": 1,
  "active": "map_v1",
  "profiles": {
    "fixture_wp9": {
      "world_rect": [32, 112, 1216, 520],          // = 现 EntityAPI.PLAY_RECT
      "ground": "沿用 s0_art_ground.json 现值（rect [32,112,1216,520] / wp9a_camp_baked_1216x520.png / single）",
      "walk": null,                                  // 全 rect 可走 = 旧 clamp_to_play_area 行为
      "anchors": { "camp": [520, 548], "player_spawn": [640, 400], "partner_spawn": [590, 432] },
      "layout": "frozen"                             // = 现 world.gd::LAYOUT 22 实体原值，坐标不动
    },
    "map_v1": {
      "world_rect": [0, 0, 2048, 1280], "px_per_m": 32.0,
      "ground": { "mode": "single", "path": "res://assets/jintu/map/map1_ground_baked_2048x1280.png", "rect": [0, 0, 2048, 1280] },
      "walkmask": "res://assets/jintu/map/map1_walkmask_512x320.png", "walkmask_size": [512, 320], "walkmask_cell_px": 4,
      "walk_thresholds": { "land_min": 250, "shallow_min": 64, "shallow_max": 192 },   // 其余 = blocked
      "shallow_speed_mul": 0.6,
      "biome_mask": "res://assets/jintu/map/map1_biome_mask_512x320.png",
      "biome_classes": ["deep_water","shallow","camp_ground","mycelium_dense_a","mycelium_wet_b","scorched_open","open_transition","path"],
      "anchors": { "camp": [1112, 660], "player_spawn": [1112, 576], "partner_spawn": [1076, 596] },
      "safe": { "camp_build_radius_m": 8.0, "camp_settle_radius_m": 12.0, "guarantee_radius_m": 30.0 },
      "spawn": { "status": "pending_glm", "seed": 20261223, "max_nodes_total": 40, "guarantee_items": 8,
                 "per_block": { "myco_tree": [6,8], "myco_grass": [8,10], "scorch_rock": [4,6] },
                 "dense_share": [0.5, 0.7], "weights": { /* per biome class, 55 口径先落，待 GLM 追认 */ } },
      "markers": { "raid_entry_nw": [302, 430], "raid_entry_se": [1826, 842], "elite_scorched_01": [1298, 682] }
    }
  }
}
```

- 档位规则：正式运行取 `active` = `map_v1` 并加断言（正式出口 `profile=="map_v1"`、`active=="map_v1"`，fixture 仅测试/调试可达）；**既有 14 套测试文件一字不改、运行即落 `fixture_wp9`**（建议识别 `-s tests/…` 测试入口默认 fixture，`--map-profile=map_v1` 才进 map_v1；机制自定，满足「既有测试零改动全绿」即可）；新 `map1_*` 带 map_v1。
- 地表 path/rect 读取优先级 **profile > `s0_art_ground.json`**（后者不改，`wp9a_art` 测试照旧）；`s0_world.json` 旧字段不改值（新图配额只进 `s0_map.json`）。
- 与 GLM v1.1 的一处差异：GLM 令写「`s0_world.json` 旧 HOME/SPAWN 字段迁入并指向 s0_map」——**建议不改 `s0_world.json`**（fixture 回归/`s0_world` 消费方零风险），改由 `s0_map.json::fixture_wp9.anchors` 与旧值逐项相等断言守住；如工程确实要迁，必须保证 fixture 档行为零差异且 `s0_world` 相关测试不改。

## 3. 美术件落地与阈值（细节见 `art_map_v1_delivery_20261223.md`）

- 拷贝：`art/raw/candidates_v2/20261223_map_v1/final/art/jintu/map/*` → `project/godot/assets/jintu/map/`（3 张 PNG）；`map1_zones.json` 数值迁 `s0_map.json`；`map1_ground_master_4096x2560.png` 不拷工程；可选雾片 `materials/fog_puff_512.png`、`fog_edge_2048x1280.png` 用了才拷。`.import` 随 commit（同 wp9a）。
- 掩码：最近邻、关线性过滤；世界 px → 格 `floor(px/4)`，clamp 到 `[0,511]×[0,319]`，越出 `world_rect` = blocked。
- 已知边界（交付文档 §6 已声明）：内湖含湖心小岛整块 blocked；右下小水洼含东南湾口整块 blocked，湖/水洼岸无浅滩灰带；浅滩灰带仅外海岸线外 2.0 m；群系掩码 ±1 格锯齿，撒点贴边做 ±1 格内缩或重试。

## 4. 实施顺序与 commit（评估 a–d ↔ GLM M1–M3）

| 子包 | 内容要点 | commit |
|---|---|---|
| MAP1a（M1 骨架） | `s0_map.json` 双档 + `game_tables` 只读 API + 全消费方改 profile；fixture 14 套零改动全绿 + `map1_profile_test` | 独立 |
| MAP1b（M1 相机） | Camera2D（zoom 1.0 定死，clamp world_rect）+ `screen_to_world/world_to_screen` + `_update_cursor` 单点 + NightOverlay 随相机（夜段整屏夜色）+ HoverOutline/HUD 断言 + `map1_camera_test` / `map1_click_align_test` | 独立 |
| MAP1c（M2/M3） | `resolve_walkable` 全消费方（含 threat_ai 两处、M_RETURN 不穿湖、放置/拾取/点地）+ 浅水 ×0.6 实测 + `map1_walk_test`；固定种子撒点（保底先落 → 权重后落）+ `map1_spawn_test`；腐犬刷怪上限/间隔读表 | 独立 |
| MAP1d（M4 证据） | `wp9_dryrun`/`wp9_survive3` map_v1 档按 id 导航 + world_to_screen 重跑；证据 → `project/qa/gates/S0_MAP1_20261223/`；`run_regress_map1.ps1`；`rescan.json` + 白名单复扫；回执 `handoff/s0_dev_receipt_map1.md` | 独立 |

- **证据只写本批新 gate 目录 `project/qa/gates/S0_MAP1_20261223/`**，不覆写旧 `S0_WP*` / `S0_DATA_SEP_20261223` / `S0_PARTNER_BEHAVIOR_20261223` 目录；dryrun/survive3 日志用 `--log-file=` 隔离并发。
- 数据分离门禁：新数值读表，`.gd` 不写裸数字；新增白名单用 `build_data_sep_whitelist.py` 重生成并复跑 `data_separation_test`（55/0 基线保持）。

## 5. Done checklist（回执逐条给数字）

1. `s0_map.json` 双档就位，`active=="map_v1"`，正式档断言存在，fixture 档值=旧值逐项相等（`map1_profile_test`）。
2. 3 张 PNG 落 `project/godot/assets/jintu/map/`（`.import` 随 commit），掩码最近邻导入。
3. 相机 + `screen_to_world/world_to_screen` 全链路对齐断言（pick / 拾取 / 放置 / F 指向 / 轮盘）；HUD 不随相机；NightOverlay 夜段整屏夜色截图 + 火光斑世界落点。
4. `resolve_walkable` 全消费方接入；浅水速度 = land ×0.6 ±2%；沿边滑动不卡死；搭子/腐犬不穿湖。
5. 撒点：同 seed 两开档逐 id 相等；保底 8 件 + ≥1 巨伞孢塔 + ≥1 钙化枯菌 在 spawn 30 m 内 255 格；营地 12 m 0 节点 0 怪；全图 ≤40；密区占比 50–70%；怪点 ≥15 m 且不在水/营地；节点/怪全 255。
6. fixture 14 套全绿（wp0 26 / wp1 92 / wp4 40 / wp5 105 / wp6 148 / wp6.5 96 / wp7 43 / wp8 155 / wp9a 57 / wp9_batch1 54 / wp9_batch2 78 / wp9_batch3 79 / data_separation 55 / s0_partner_behavior 42，以实跑为准）+ map1_* 全绿 + dryrun PASS + survive3 3/3（map_v1 档）+ map_v1 档采集→合成火把闭环 ≤5 分钟。
7. `S0_MAP1_20261223/` 证据齐 + `rescan.json` + 白名单复扫通过 + `run_regress_map1.ps1` 可一键复跑。
8. 4 个独立 commit + `handoff/s0_dev_receipt_map1.md`（含每项测试数、偏离、待 GLM 追认项）；`git status` 不混入 `art/raw/**`、`handoff/art_*`、临时文件。
9. 完成后交大肥鱼复核（新编号）；复核通过进 WP10 打包。

## 6. 追认项（`status: pending_glm`，不挡开工）

1. `map_v1.spawn` 逐类权重与配额细节（55 已给：密区×2 承载 ~60%、树 6–8、草 8–10、岩 4–6、全图 ≤40、保底 8 件；biome 4 湿区面积小可程序按邻域补权）。
2. 新增刷怪上限/间隔键（同屏 ≤3、游荡 ≤5、≤2/日、≥120 s、≥15 m、营地 12 m 0）。
3. 若 GLM 出「新图布局数」与 `s0_world.layout_counts`（旧单屏 4/3/4/1/8）不同：只调 `s0_map.json::map_v1.spawn`，不动 `s0_world.json`。

—— main（2026-12-23）