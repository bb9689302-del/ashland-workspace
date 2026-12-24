# S1 整阶段收口（R-073：S1-C MAP2 多块 + S1-D 入口/渲染缺口 + HUD 9-slice Kit + stage_S1 可玩包）开发回执

- 日期：2026-12-23 / 2026-12-24
- 仓库：`D:\GameDev\project\ashland`，分支 main，基线 `68e691f`（tag `s1-d`）
- 依据：host 复核 R-073（S1 整阶段收口）；`handoff/s1_dev_receipt_D.md`（S1-D 前序）；美术交付单 `handoff/art_map2_blocks_delivery_20261223.md`、`art_map2_connectors_delivery_20261223.md`、`art_map2_connectivity_review_20261223.md`、`art_s1_hud_kit_delivery_20261223.md`
- 范围：① S1-C MAP2 128×80m 模块化拼装（核心块 map_v1 原样 (0,0)+外围 3 块+A-077 connector 叠加层）；② S1-D 玩家入口/渲染缺口（受损清单 UI/8s 进度/搭子代修、nap/purifier E 交互、mood 贴图挂 partner、夜袭预警方向扇形、M_REPAIR、玩家遮挡 α、音效占位）；③ HUD 9-slice Kit 接入（A-074 29 张）；④ stage_S1 可玩包+操作卡（V/1–9 标「待 GLM 追认」），旧 stage_S0 不删；打包后跑 `wp10_pack_test` 等回归。纪律：串行单 godot；白名单重扫 0 unregistered/0 stale；新数字进 config；`art/**` 不入工程 commit；旧 gate S0_WP* 的 M 不提交；`wp4_async` 既有失败不挡；不写「S0 已结项」；`s1_buildings_runtime.json` 待 GLM 追认状态保留。
- 结论：**S1 整阶段收口完成；新增 4 套 126 断言全 PASS（map2_world 42 / map2_connectivity 13 / s1_close 31 / s1_hud_kit 40）；专项 14 套全绿；回归 21 套全绿；wp10_pack_test 35/0；白名单重建（52 文件 / 1854 命中 → 1384 entries，unregistered 0 / stale 0）；stage_S1 已打包（冷启动可操作、正常退出/强杀 0 残留）；证据门禁 `project/qa/gates/S1_CLOSE_20261223/`；commit 后打 tag `s1`。**

## 0. commit / tag

- C1 `a1f441d`：S1-C 收口 C1（MAP2 多块框架 + A-077 connector 叠加层 + S1-D 入口/渲染缺口）
- C2 `15315cd`：S1 收口 C2（HUD 9-slice Kit 接入 + 受损清单 UI / 夜袭预警方向扇形 + 导出包 pck 掩码与 manifest 回退）
- C3（哈希见回传）：`project/qa/tools/build_stage_s1.ps1`、`project/config/hardcode_whitelist.json`、`project/qa/gates/S1_CLOSE_20261223/**`（证据）、`project/build/stage_S1/`（仅 README.md / 操作卡_键位.md / 启动烬土.bat / sha256_manifest.txt / .gitignore）、`handoff/s1_dev_receipt_S1close.md`（本文件）→ commit 后打 tag **`s1`**
- **未 add**：旧 gate `project/qa/gates/S0_WP*/20261222/**` 的 M；`art/**`；`handoff/art_*`、`contracts/art_*`；`*_reviewer/`；`project/build/stage_S0/**`；**/*.uid、.godot/；`project/godot/wp6_fallback_test/`、根目录 `wp6_fallback_test/` 等历史测试副产物；stage_S1 大二进制（exe/pck/config/runtime/python/bridge/logs，.gitignore 忽略）与 build_info.json。
- `asset_sources.json` 工作区既有 diff 属更早工序，本轮未再触碰（当前 77 条）。

## 1. 三条主线落点

### 1.1 S1-C MAP2 128×80m 多块（核心块原样 + 外围 3 块 + A-077 connector）
- 配置：`project/config/s1_map2.json`（profile `map2_v1`，world_rect [0,0,4096,2560]，tile [2048,1280]，px_per_m 32，核心块 + 三块落格 + 备用件 `fungal_sea_edge`(col/row=null 不接)，seam 64px / fog α0.82 / 色 [14,12,18]，connectors.manifest_path）；`map2_connectors.json`（配置侧审计副本）；`project/config/map2_blocks_manifest.json`（manifest 配置副本，导出包回退用）。
- 资产：`assets/jintu/map2/` 块 9 张（myco_forest / marsh / scorch_waste 各 ground 2048×1280 + walkmask 512×320 + biome 512×320，`map2_blocks_manifest.json`）；`assets/jintu/map2/connectors/` 9 张 + manifest：`conn_east_ferry` [1856,448,256,256]（x=2048 缝）、`conn_south_causeway` [777,1088,256,256]（y=1280 缝）、`conn_marsh_scorch_bridge` [1920,1360,256,256]（x=2048 南段）。均 headless import。
- 合并口径：`walk_status_at(p)` / `biome_at(p)` 先判 connector `rect_px`；命中且 connector cell≠0 → 用 connector 值（255 陆 / 128 浅水），否则回退块 walkmask / biome；玩家/搭子/威胁/掉落/建造合法位/寻路全走同一入口。
- 渲染：块地面 → 64px 接缝雾带 → connector decal；缺块灰紫雾面占位 + `_miss`。不写死块数 / 块 id / connector 数量。
- 导出兼容：`entity_api.gd::_mask_image(path)`（磁盘原图优先，pck 内回退 `load(path).get_image()`）；`game_tables.gd::_map2_open_json/_res_exists`（manifest 依次 res:// → 磁盘 → `config_dir/map2_blocks_manifest.json`、`config_dir/map2_connectors.json`；实测 S0 pck 不含 json）。
- 测试：`tests/map2_world_test.gd` 42/0、`tests/map2_connectivity_test.gd` 13/0（1024×640 格 flood，起点营地 (1112,660)：579399/579399 = 100%；core 91469 / myco 163840 / marsh 160250 / scorch 163840；8 新锚点 8/8 + 核心原 2 入口 2/2）。
- 开关：`s0_map.json active` 仍 `map_v1`（`map1_profile_test` 断言，不能改）；`map2_v1` 需显式 `--map-profile=map2_v1`。

### 1.2 S1-D 入口/渲染缺口
- `entities/partner.gd`：mood Sprite2D 挂点 + `set_mood_art/get_mood_state`；`MACRO_SHORT` 加 `M_REPAIR="代修"`。
- `entities/player.gd`：`apply_occlusion/get_occlusion_state`（被遮 α0.35，保脚环）。
- `systems/input_map.gd`：`event_v0` 字段；`KEY_E → _interact_e()`（bed nap / nap_cancel / nap_reject、purifier_info、no_target / no_entry）。
- `systems/s1_base.gd`：`nap_cancel`。
- 新 `systems/sfx_player.gd`：AudioStreamPlayer 池 2，`stream=null`，`reason=placeholder_no_stream`，表 hum/alert_tone/cheer/low_tone/yawn/pain/raid_warn（只记计数不出声）。
- `main.gd`：Sfx 节点；`input_layer.event_v0=event_v0`；`_s1d_tick` 中 `player.apply_occlusion`；warn 时 `_play_sfx("raid_warn")`；mood→`partner.set_mood_art`（art 变化时）与 mood_sad 接受时播 sfx；`order_partner_repair(id)` + `_repair_job_tick()`（伙伴 1.5m 到位 → `repair_by_partner` → 回 `M_FOLLOW` + cheer；宏被抢占即取消）+ `get_repair_job_state()`；`_play_sfx()`；`hud.partner_repair_requested.connect(order_partner_repair)`；`_s1d_tick` 回喂 `hud.set_partner_repair_state(get_repair_job_state())`。
- 测试：`tests/s1_close_test.gd` 31/0。

### 1.3 HUD 9-slice Kit（A-074 29 张）
- 资产：`assets/jintu/ui/` 29 PNG + `kit_manifest.json` + 29 `.import`（已 headless import）；登记 `resource asset_sources.json` group `s1_hud_kit_v1` 29 条（bytes/sha256 与 manifest 及盘上文件逐张一致）。
- `ui/hud.gd`、`ui/esc_menu.gd`、`ui/bag_ui.gd` StyleBoxTexture 换肤（顶栏 panel、槽 slot_normal/selected、受损清单 panel_inset、Esc panel + btn_primary/secondary、背包 panel+slot、夜袭横幅 banner_warn、四值图标 22×22 TextureRect 前置且保留原 Label 文本与命名、状态条 P0 保留 ColorRect 与 `get_bar_color()`、文字/状态色保留现值）。
- 受损清单 UI：`click_repair(id)`（内部 `s1_base.start_repair(id,"player")` 反馈走 set_feedback）、`move_repair(id, dir)`（-1 上 / +1 下，仅显示序 overlay）、`track_repair(id)`（= `repair_track` 别名，接 `crafting.track(kind)` + 本地高亮）、8s 进度（`repairing_info`）、`set_partner_repair_state`、`get_repair_panel_state`、`select_repair`、`activate_selected_repair`、`move_selected_repair`；信号 `partner_repair_requested(id)`。
- 预警扇形：`get_warn_sector()->{active,deg,arc_deg,label}`；弧宽读 `config/s1_raid.json::raid.warn_arc_deg=56` + `GameTables.raid_warn_arc_deg()`（缺省 56.0）。
- 测试：`tests/s1_hud_kit_test.gd` 40/0；既有 `s1_hud_test` 35/0、`s1_esc_menu_test` 20/0、`s1_visual_test` 98/0、`wp9a_art_test` 57/0 既有断言零改动零回归。

## 2. 证据汇总（`project/qa/gates/S1_CLOSE_20261223/`）

- `_result.txt` 全数字汇总；`README.md` 门禁说明；`whitelist_reconcile.json`；`residual_processes.txt`
- 新增测试：`map2_world_test/` 42/0、`map2_connectivity_test/` 13/0、`s1_close_test/` 31/0、`s1_hud_kit_test/` 40/0
- 专项复跑（终态代码）：`s1_world_test/` 47/0、`s1_base_test/` 51/0、`s1_crafting_test/` 35/0、`s1_raid_test/` 62/0、`s1_mood_bus_test/` 51/0、`s1_wire_test/` 49/0、`s1_hud_test/` 35/0、`chat_input_test/` 109/0（`--manual_submit=true`）、`ark_exit_test/` 59/0、`data_separation_test/` 55/0、`wp10_pack_test/` 35/0；`hud/` 内另有 `s1_esc_menu_test/` 20/0、`s1_visual_test/` 98/0、`wp9a_art_test/` 57/0 与 HUD 子回执 `hud_kit_receipt.md`；`map2/` 内 MAP2 子回执 `S1_CLOSE_map2_receipt.md`
- 回归 21 套（`regress/`，`run_regress_map1.ps1 -Base ...\S1_CLOSE_20261223\regress`）：全 exit=0，`regress/_regress_result.txt`：wp0 26 / wp1 92 / wp4_gate 40 / wp5 105 / wp6 148 / wp6_5 96 / wp7 43 / wp8 155 / wp9a_art 57 / data_sep 55 / partner 42 / wp9_batch1 54 / batch2 78 / batch3 79 / no_memory 5 / map1_profile 50 / map1_camera 23 / map1_click_align 14 / map1_walk 32 / map1_spawn 29 / map1_threat 15
  - 首轮 wp5 / wp6 / wp7 各 FAIL 1 源于旧 `framework_log.jsonl` 被残留句柄占用未能清空（`Remove-Item … being used by another process`），追加断言读到旧行；句柄释放后清空日志逐套重跑，三套均 PASS，`_regress_result.txt` 为终态
- 白名单：`whitelist/rescan_after.json`（52 文件 / 1854 命中）、`rescan_head_annotated.json`（head=s1-d 51/1691）、`hardcode_whitelist.json`（1384 entries：engine 790 / presentation 254 / tolerance 17 / s1_deferred 48 / ui 275）→ 拷 `project/config/hardcode_whitelist.json`（sha256 一致 76eea56c4d2b3d5a…）；`whitelist_reconcile.json`（before 51/1691/1278 → after 52/1854/1384；unregistered 0 / stale 0；生成脚本 `tools/gen_reconcile.py`）
- 工具：`project/qa/tools/build_stage_s1.ps1`（新）、`project/qa/tools/run_regress_map2_s1close.ps1`、`project/qa/tools/build_data_sep_whitelist.py`（FILE_CLASS 增 `systems/sfx_player.gd`）；gate 内 `tools/merge_asset_sources.py`、`tools/gen_build_stage_s1.py`、`tools/gen_reconcile.py`、`tools/run_s1_special.ps1`

## 3. stage_S1 可玩包

- 打包命令：`pwsh -File project\qa\tools\build_stage_s1.ps1`（日志 `project/qa/gates/S1_CLOSE_20261223/stage_S1_build.log`）→ `project/build/stage_S1/`
- 产物：`ashland.exe` 99.7 MB（sha256 `582330ed96d4981bc408e6db5cf2c46033c5e46c43254f229a6ab1ee1711f9eb`）、`ashland.pck` 30.0 MB（sha256 `9788e3fa210d6a3f2c10f424fa2d4f9f9a4cce72d7eb11fb3da67612bb01f22c`）、`config/`（含 `s1_map2.json`、`map2_connectors.json`、`map2_blocks_manifest.json`、`asset_sources.json`，无 sk- 长串）、`runtime/`（llama-server + qwen2.5-1.5b-q4_k_m.gguf 1134.9 MB）、`python/`（内置 3.14.10，自检 PY_OK）、`bridge/proc_manager.py`、`logs/framework_log/`、`README.md`、`操作卡_键位.md`（V 建造 / 1–9 选建筑标「待 GLM 追认」/ Q 轮盘守夜 / E 交互 / Shift+左键整堆 / 拆返 70% / 夜袭预警 / 受损清单 / 小憩净化 / M_REPAIR）、`启动烬土.bat`、`sha256_manifest.txt`（7 项）、`build_info.json`（git_head 15315cd）、`.gitignore`
- 合计 745 文件 / 1301.1 MB。旧 `project/build/stage_S0/` 未删、未动。
- 冒烟（缩减档 `wp10_stage_smoke.ps1 -Stage …\stage_S1 -TotalLaunches 2 -ColdStartN 1 -NormalExitBoots @(1)`，证据 `stage_smoke_S1/wp10_stage_smoke.json` + `cold_start_01.png`）：boot1 冷启动 normal_exit window=3415 ms / operable=6757 ms / hang=0 / exit=3 ms / cleanup=127 ms / residual=0/0/0 / pidfile_after=False / port_released=True；boot2 force_kill window=1988 ms / operable=3924 ms / hang=0 / exit=116 ms / cleanup=232 ms / residual=0/0/0。
  - `cold_subproc_from_stage=False` 与 `cold_all_responding=False` 照实记录：本机 `%APPDATA%\Godot\app_userdata\烬土 Ashland S0\model_provider.json` 用户覆盖 `provider=ark`，按 `main.gd`「ark 档不启本地 llama-server」未拉起 stage python 监督进程（`model_call src=model` 走 Ark 通道），属本机用户覆盖态而非 S1 回归；未在本机改 user 覆盖。
  - 窗口标题仍「烬土 Ashland S0」（`project.godot config/name` 未改；改了会切 user:// 目录影响既有存档/密钥），列已知事项。
- `wp10_pack_test` 35/0（`wp10_pack_test/out.log`）。

## 4. 逐项对账（R-073）

| 项 | 状态 | 证据 |
|---|---|---|
| ① S1-C MAP2 多块 + connector | 完成 | `map2_world_test` 42/0、`map2_connectivity_test` 13/0、`map2/S1_CLOSE_map2_receipt.md` |
| ② S1-D 缺口（受损清单 UI/8s 进度/搭子代修、nap/purifier E、mood 挂 partner、预警扇形、M_REPAIR、玩家遮挡 α、音效占位） | 完成 | `s1_close_test` 31/0、`s1_hud_kit_test` 40/0、`s1_wire_test` 49/0 |
| ③ HUD 9-slice Kit（A-074 29 张） | 完成（P1 遗留见 §5） | `s1_hud_kit_test` 40/0、`hud/hud_kit_receipt.md`、`asset_sources.json` 29 条 |
| ④ stage_S1 + 操作卡；旧 stage_S0 不删 | 完成 | §3、`build_info.json`、`sha256_manifest.txt`、`stage_smoke_S1/` |
| 打包后回归 | 完成 | `wp10_pack_test` 35/0；21 套 regress 全绿 |
| 白名单 0 unregistered / 0 stale | 完成 | `data_separation_test` 55/0、`whitelist_reconcile.json` |
| 新数字进 config | 完成 | `s1_raid.json` warn_arc_deg=56、`s1_map2.json`、`asset_sources.json` 77 条 |
| 打 tag `s1` | 完成 | C3 commit 后打 tag |

## 5. 未闭环 / 需 host・GLM 追认（照实）

1. `s1_buildings_runtime.json` 全表 `dev_default_pending_glm`（GLM A-074 追认见 `a64d2cc`；仍有待追认项照旧）；键位 `V`（建造模式）/`1–9`（选建筑）为工程侧新增，标「待 GLM 追认」。
2. `M_REPAIR` 未入 GLM `macros.json`（仅 `partner.MACRO_SHORT` + `main.order_partner_repair` 执行器），待 GLM 追认入表。
3. 音效占位边界：`sfx_player.gd` 池 2、`stream=null`、`reason=placeholder_no_stream`，只记计数不出声。
4. `s0_map.json active` 仍 `map_v1`（`map1_profile_test` 断言）；`map2_v1` 需 `--map-profile=map2_v1`；stage_S1 启动 bat 未加该参数，是否默认启 MAP2 未定（待 host）。
5. MAP2 完整程序化区块生成挂 S2 待 host ADR；`fungal_sea_edge` 备用件 / 2× 母版未接。
6. HUD P1 遗留（不阻塞）：`bar_track/bar_fill` + modulate 换肤；`icon_fire/icon_cold` 挂冷暖提示；Esc `CheckBox(toggle_on/off)` 与 `tab_active/inactive` 未接；清单行 hp/缺料逐帧文字刷新。
7. G0-1 / G0-6 正式门禁（5 名陌生真人）挂起待补，**未封门**；不写「S0 已结项」。
8. 本机冒烟 `cold_subproc_from_stage=False` 系用户覆盖 `provider=ark`（§3 注）；如需验 local 档监督进程，清 user 覆盖后重跑即可。窗口标题「烬土 Ashland S0」未改（§3）。
9. 回归首轮 wp5/wp6/wp7 的 FAIL 1 为日志句柄占用所致，已重跑清零（§2）；`wp4_async_test` 既有 drain FAIL 不挡，未重跑。