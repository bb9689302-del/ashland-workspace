# S1 收口补丁 RC2（A-078 connector biome id8 + no_build_rects 禁建红区 + map2_v1 默认档）开发回执

- 日期：2026-12-24
- 仓库：`D:\GameDev\project\ashland`，分支 main；基线 `9d38811`（tag `s1`）
- 依据：host 转达 A-078 落地确认（`handoff/art_map2_connectors_delivery_20261223.md` §6 + manifest；`commit 5fff854`）；host RC2 任务单 ①②③；GLM A-074-GLM（V/1–9 + `s1_buildings_runtime.json` 追认）、A-079-GLM（`macros.json` v3 补 `M_REPAIR`，`ebcc406`）
- 证据门禁：`project/qa/gates/S1_RC2_20261224/`（README.md / _result.txt / regress / 7 套专项 / whitelist / stage_smoke_S1 / stage_S1_build.log / residual_processes.txt）

## 0. commit 链

- 前序（他方/已入库）：`5fff854` art A-078 connector biome id 8 + no_build_rects → `ebcc406` config `macros.json` v3（GLM A-079）→ `3db5739` map2 connector v1.1 接入（config + 资产 sha `96bbd02c…`）→ `d06a3de` art manifest 元数据 → `de286ca` art A-081
- **本轮 C1 `e6c829e`**：`s1 RC2 ①②③`——`s0_map.json` active=map2_v1 + map2 profile 补全（spawn/threat_spawn/markers）、`s1_map2.json` 9 类 biome + elite_marker、connector manifest 同步、`game_tables.gd`/`map1_spawner.gd`/`raid_scheduler.gd`/`s1_base.gd`/`macro_runner.gd`、`tests/{map1_profile,map2_world,s1_base,s1_wire,wp6_fallback}_test.gd`、`config/hardcode_whitelist.json`
- **本轮 C2（哈希见回传）**：`project/qa/tools/build_stage_s1.ps1`、`project/qa/gates/S1_RC2_20261224/**`（证据）、`project/build/stage_S1/{README.md,操作卡_键位.md,sha256_manifest.txt}`、本回执
- **未 add**：`art/**`、`handoff/art_*`、`contracts/art_*`、`*_reviewer/`、旧 gate `S0_WP*_20261222/**` 的 M、`**/*.uid`、`.godot/`、`wp6_fallback_test/` 等测试副产物、stage_S1 大二进制与 `build_info.json`（.gitignore 已忽略）

## 1. 三条指令落点

### ① S1 默认档切 MAP2（`s0_map.json active=map2_v1`）
- `s0_map.json`：`active="map2_v1"`；`profiles.map2_v1` 完整——world_rect [0,0,4096,2560]（128×80m）、px_per_m 32、walkmask_cell_px 4、shallow_speed_mul 0.6、biome_classes 9、biome_rgb 9、biome_tier、anchors camp (1112,660) / player_spawn (1112,576) / partner_spawn (1076,596)、safe 8/12/30、camera_zoom 1.2、本轮补 `spawn`（tree/grass/rock biome_weights 加 `"8": 0.0`）与 `threat_spawn`（加 `"connector_deck": 0.0`）、`markers`{raid_entry_nw [302,430], raid_entry_se [1826,842], elite_scorched_01 [3072,1920]}。
- `map_v1` 保留为 `--map-profile=map_v1` 回归档（8 类 biome / 2 夜袭口 / 原 elite 1298,682 在 `profiles.map_v1.markers`）；`fixture_wp9` 冻结不动。
- 锚点消费：`game_tables.raid_entry_points()` 在 map2 时 = 核心 2 口 + manifest `raid_entry_markers_world_px` 3 口去重 = **5 口**（entry_ne_myco_top (3072,60)、entry_sw_marsh_left (60,1980)、entry_se_scorch_right (4036,1980)、entry_nw 302,430、entry_se 1826,842）；`map2_elite_point()` → (3072,1920)，`raid_scheduler._start_raid()` 精英夜袭从该 marker 出生；4 铁锚点由 `world.gd::layout_entries()` = `Map1Spawner.generate` + `map2_iron_nodes()`（2788,820 / 676,1570 / 2662,1536 / 3645,2330，remaining 3）消费；洒点 palette 走 `map1_spawner._active_palette()`（活动档 9 项 `biome_rgb`）。
- `s1_world.json::layout_counts`（tree 8 / rock 6 / grass 8 / iron_node 4 / threat_patrol 2 / ground_items 4）在 128×80m 的分布说明：tree/rock/grass/ground_items/threat 由 `Map1Spawner` 在核心块（map_v1 512×320 mask 网格，64×40m）内按 `profiles.map2_v1.spawn` 权重撒点；iron_node 4 来自 MAP2 manifest 新块锚点；**不改 GLM 表**。
- 测试：`map1_profile_test` 改 A 段断言 active=map2_v1/profiles 三档/map2 9 类/权重 0/s1_map2 9 项，新增 **C2 段 13 条**（map2 默认生效、rect、px_per_m/camera、9 类、块 present×4、connector 3 就位+manifest、no_build 3 条、锚点三件、铁 4、夜袭 5 口、精英 (3072,1920)、threat 有效 8/4/4、spawn 40/8、map_v1 回归档 2 口且 no_build 表恒 3 条）→ **PASS 68 / FAIL 0**。

### ② connector biome 新 id 8 `connector_deck` [196,136,72]（A-078）
- 三条 `conn_*_biome.png`（185B，像素全 (196,136,72)，sha256 `96bbd02ca7385bc92b89729f6f36f84abb207d1f03ca0b8b551dfd0ff106f3a9`）在 `project/godot/assets/jintu/map2/connectors/`；`map2_connectors.json` / `map2_connectors_manifest.json` `biome_override {id:8, class:"connector_deck", rgb:[196,136,72]}` + `no_build_rects`；`asset_sources.json` 三条 sha 同步（`3db5739` 已入库，本轮补 manifest 元数据同步）。
- `s0_map.json::profiles.map2_v1` 与 `s1_map2.json` 根级 `biome_classes` 末尾追加 `connector_deck`（len=9）、`biome_rgb` 追加 `[196,136,72]`（len=9）、`biome_tier`/spawn/threat 权重新类取 0；`_classify`/biome 读取支持 9 类；connector 中心 `biome_at()==8` 不再解析成 path 7。
- 时序核实：00:42 美术侧未提交脚本曾写 `causeway (140,106,78)`（sha `06eab5cb…`），00:44 已改回 A-078 口径 196/connector_deck 并删脚本；140 版作废，未入库。
- 测试：`map2_world_test` 新增 I2 段 10 条 → **PASS 52 / FAIL 0**；`map2_connectivity_test` → **PASS 13 / FAIL 0**（全局 579399/579399=100.00%；core 91469 / myco 163840 / marsh 160250 / scorch 163840；8/8 新锚点：4 铁 + 3 entry + 1 精英）。

### ③ `no_build_rects` 禁建红区
- `game_tables.gd`：`map2_no_build_rects()` 解析 manifest `no_build_rects` = `[[1856,448,256,256],[777,1088,256,256],[1920,1360,256,256]]`（三条 connector rect）。
- `s1_base.gd`：`in_no_build_rect(rect)`（仅 map2 档，`Rect2.intersects`）；`can_place()` 在 `unknown_kind` 之后、重叠/12m 圈之前：`{ok:false, reason:"no_build", text:"栈桥/渡口上不能建"}`（优先于 12m 圈/重叠校验）；`place()` 拒绝分支透传 `text`。
- 测试：`s1_base_test` 新增 **M 段 8 条**（红区角格/中心/尾格 can_place+place 全拒；非格对齐 rect [777,1088] 左边界格 (768,1088) 部分相交拒；rect[0] 中心距营地 27.4m>12m 仍报 no_build；place 被拒 buildings 数不变；圈外可建；map_v1 恒 false）→ **PASS 59 / FAIL 0**；`s1_wire_test` 新增 wire 红格断言（`last_command ok=false color=red reason=no_build text="栈桥/渡口上不能建"`）→ **PASS 50 / FAIL 0**。

### 其他（追认状态 + M_REPAIR）
- GLM A-074 已追认 V/1–9 与 `s1_buildings_runtime.json`：`status=planner_confirmed`（`_confirm_note` 写明 A-074-GLM 全表追认；`_pending_glm` 历史列表仍在，代码无引用）；操作卡/README 已去「待 GLM 追认」。
- `M_REPAIR`：GLM A-079 已入 `macros.json` v3（`ebcc406`，`status=planner_official`，7 宏），其 `atoms` 为说明性中文文本。RC2 首轮回归因此有 4 套 FAIL（wp5 2 / wp6 1 / wp7 1 / partner 1，均为旧「六宏」断言 + parse_errors）。已做兼容：`MacroRunner._load_configs()` 对 atoms 不能全部解析的宏记入 `descriptive_macros` + `push_warning`、不注册为 runner 可执行宏、不报 `parse_errors`（`macro_names()` 仍 6 条 S0 宏；`descriptive_macro_names()` 暴露），`wp6_fallback_test` C2 对齐 v3 名单（fb 7 名 = 6 执行 + M_REPAIR 说明性，runner 6 条可执行）；代修执行仍走 `main.order_partner_repair`。复跑 wp5 105/0、wp6 149/0、wp7 43/0、partner 42/0。

## 2. 测试与证据

- **专项 7 套（串行，终态代码，`special_run.log`）**：map2_world 52/0、map2_connectivity 13/0（579399/579399=100%，8/8 锚点）、s1_base 59/0、s1_wire 50/0、s1_close 31/0、s1_hud_kit 40/0、wp10_pack_test 35/0；`map1_profile` 68/0。
- **回归 21 套（`regress/`，全 exit=0，全绿）**：wp0 26、wp1 92、wp4_gate 40、wp5 105、wp6 149、wp6_5 96、wp7 43、wp8 155、wp9a_art 57、data_sep 55、partner 42、wp9_batch1 54、batch2 78、batch3 79、no_memory 5、map1_profile 68、map1_camera 23、map1_click_align 14、map1_walk 32、map1_spawn 29、map1_threat 15。
  - RC2 首轮回归的 4 套 FAIL 已按上文修复后整套复跑，`_regress_result.txt` 为终态结果（非选择性重跑）。
- **白名单**：复扫 52 文件 / 1860 命中 → 1386 entries（engine 792 / presentation 254 / tolerance 17 / s1_deferred 48 / ui 275）；before=S1_CLOSE 终态 1384 → +2 entries（`game_tables.gd::map2_elite_point()` 0.0、`raid_entry_points()` 1.0）；unregistered 0 / stale 0（data_separation_test 55/0）；`project/config/hardcode_whitelist.json` 与 gate 副本 sha256 一致 `e0971e88a940446d543e34cbd169e605afb1e5c5d7c0f487911de34f437b2ece`；`whitelist_reconcile.json`。
- **stage_S1 重打**：`build_stage_s1.ps1` → 746 文件 / 1301.1 MB；built_at 2026-12-24 01:18:39；git_head `de286ca`（工作树含未提交 RC2 改动）；python PY_OK 3.14.10；
  - ashland.exe 99.7 MB sha256 `582330ed96d4981bc408e6db5cf2c46033c5e46c43254f229a6ab1ee1711f9eb`（未变）
  - **ashland.pck 30.0 MB sha256 `43dcda9cbd1a25d961cae36bb68086b4265e26c57be4b7a5e2c65bd99f8683dc`**（旧 `2d43505c0c3375664989c43aef4c99aa79883fa49de44c72edb0275590a1364f`）
  - 其余 5 项（bridge/proc_manager.py、config/model_providers.json、python/python.exe、runtime/llama-server.exe、runtime/models/qwen2.5-1.5b-q4_k_m.gguf）sha 未变；`sha256_manifest.txt` 7 项。
  - stage/config 抽检：s0_map active=map2_v1 / map2 biome 9 / whitelist 1386 entries / map2_connectors biome_override 8 connector_deck + no_build 3 条。
- **冒烟**（`wp10_stage_smoke.ps1 -Stage …\stage_S1 -OutDir …\stage_smoke_S1 -TotalLaunches 2 -ColdStartN 1 -NormalExitBoots @(1)`）：
  - boot1 冷启动 normal_exit：window 5177ms / operable 8537ms / hang 0 / exit 259ms / cleanup 397ms / residual 0/0/0 / pidfile_after False / port_released True / fw 11 行
  - boot2 force_kill：window 1823ms / operable 3742ms / hang 0 / exit 127ms / cleanup 263ms / residual 0/0/0 / fw 11 行
  - checks：cold_all_window / operable≤40000 / no_hang / all_responding / window_title_ok / normal_all_clean / force_all_clean 均 True；`cold_subproc_from_stage=False`（本机 user override `provider=ark`，ark 档不启 llama-server；脚本据此 exit=1，与 S1_CLOSE 同口径，非回归）；窗口标题仍「烬土 Ashland S0」。
- **残留进程**：godot 0 / ashland 0 / llama-server 0 / stage python 0（`residual_processes.txt`）。

## 3. 未闭环 / 需 host·GLM 追认（照实）

1. `M_REPAIR` 的 `atoms` 为说明性文本（GLM A-079）；当前 MacroRunner 归 `descriptive_macros` 不执行，执行走 `main.order_partner_repair`；如需 runner 真解析 atoms 待 GLM 改 atom 文法，不挡本轮。
2. 资产内 `map2_connectors_manifest.json` 键名 `no_build_note`，`project/config/map2_connectors.json` 为 `no_build_rule`（语义同）；`biome_override`/`no_build_rects` 一致。
3. `s1_raid.json::raid.entry_points` 表内仍 2 口（GLM 表未改）；map2 5 口由 `raid_entry_points()` 追加 manifest 3 口，map_v1/`fixture_wp9` 仍 2 口。
4. `s1_world.json::layout_counts` 为文档性（代码/测试无引用）；分布说明见 §1①，不改 GLM 表。
5. 音效占位（stream=null 只记计数）；HUD P1 遗留同 S1_CLOSE；MAP2 完整程序化区块生成挂 S2 待 host ADR；`fungal_sea_edge` 备用件 / 2× 母版未接。
6. G0-1 / G0-6 正式门禁（5 名陌生真人）**挂起待补，未封门**；不写「S0 已结项」。
7. 冒烟 `cold_subproc_from_stage=False` 系本机 `provider=ark` 用户覆盖；窗口标题「烬土 Ashland S0」未改（改会换 user:// 目录）。
8. `project/build/stage_S1/build_info.json` 的 git_head 为打包时 HEAD `de286ca`（C1 `e6c829e` 在其后提交，源码一致，pck sha 以 `sha256_manifest.txt` 为准）。