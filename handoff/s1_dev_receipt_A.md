# S1-A 表现层急救 8 条（LAW-1502 第一批）开发回执

- 日期：2026-12-23
- 仓库：`D:\GameDev\project\ashland`，分支 main，基线 `6c972da`（上轮 S1P prep）
- 依据：`档案室\01_定稿规则\烬土_阶段施工单_S1.md`（LAW-1502：§1 批 S1-A 8 条 / §2 禁项 / §3 验收）；`档案室\30_WORK\2026-W52\回执\A-069-GLM_S1口径十裁_20261223.md`、`复核单\R-070_复核单_S1施工单与十裁_20261223.md`、`回执\A-070-ART_T070美术UI方案与S1素材清单_20261223.md`
- 范围：只做 S1-A 8 条；1 个独立 commit + tag `s1-a`；不碰 S1-B/C/D；不写「S0 已结项」。
- 结论：**S1-A 8 条代码全部落地；新测试 4 套 + 回归 21 套全绿（数据分离白名单已重生成 unreg 0 / stale 0）；证据门禁 `project/qa/gates/S1_A_20261223/`；回执即本文件。**

## 0. commit / tag

- 单个独立 commit（哈希见回传消息），提交后打 tag **`s1-a`**（指向该 commit）。
- 提交文件（仅以下，`.uid` 不入库）：
  - `project/config/s1_visual.json`（新，工程自持 S1-A 表现配置）
  - `project/config/hardcode_whitelist.json`（复扫重生成）
  - `project/godot/systems/game_tables.gd`、`systems/jintu_actor_sprite.gd`、`systems/outline_fx.gd`（新）、`systems/input_map.gd`
  - `project/godot/assets/shaders/actor_outline.gdshader`（新）
  - `project/godot/entities/player.gd`、`entities/partner.gd`、`entities/world_object.gd`
  - `project/godot/ui/hud.gd`、`ui/esc_menu.gd`（新）、`ui/chat_input_ui.gd`、`ui/hover_outline.gd`、`ui/model_config_ui.gd`、`ui/token_ledger_ui.gd`
  - `project/godot/main.gd`
  - `project/godot/tests/s1_visual_test.gd`（新）、`s1_hud_test.gd`（新）、`s1_esc_menu_test.gd`（新）；`chat_input_test.gd`、`map1_camera_test.gd`、`model_ui_test.gd`、`wp0_smoke.gd`、`wp1_input_test.gd`、`wp6_5_ai_ops_test.gd`、`wp9a_art_test.gd`、`wp9_batch2_test.gd`、`wp9_batch3_test.gd`（口径同步）
  - `project/qa/tools/build_data_sep_whitelist.py`（FILE_CLASS 增 `systems/outline_fx.gd`(presentation)、`ui/esc_menu.gd`(ui)）
  - `project/qa/gates/S1_A_20261223/**`（新，全部证据）
  - `handoff/s1_dev_receipt_A.md`（本文件）

**未 add（他人/并行工作树，禁碰）**：`project/config/{s0_map,s0_status,s1_world,event_v0,s0_exec_rules,s0_partner,s1_buildings,s1_mood}.json`（GLM 的 S1 配置，只在工作树）、`handoff/s0_map1_kickoff_20261223.md`、`handoff/s0_play_acceptance_defs_v1.md`、旧 gate `S0_WP5/WP6/WP8/WP9_20261222/**` 被测试重写的数据文件、`art/**`、`handoff/art_*`、`contracts/art_*`、`*_reviewer/`、`project/build/stage_S0/**`、`project/godot/**/*.uid`、`.godot/`。

> ⚠ **请 host / GLM 提交 S1 配置**：本单代码读工作树的 `s0_map.json::profiles.<active>.camera_zoom=1.2` 与 `s0_status.json::temp`（night_decay −0.025 / severe −0.4 / torch_held +0.04 / frostbite_below 35.0 / severe_below 34.0），且对缺键有等价回退（camera_zoom→1.2、night_decay→−0.025、severe→−0.4）；但 **S1 校准值要落库必须由 GLM/host 单独提交那批 M 的 config**，否则换机/新克隆仍只有本单回退值。

## 1. 八条逐条落点

### #1 四向朝向（down/up/side + 左翻转）
- `systems/jintu_actor_sprite.gd`：`setup(def, target_px, measure, feet_off, p_view_id="")`（第 5 参 view id，旧 4 参兼容）；`set_facing(v)` → `abs(y) >= abs(x) * side_ratio` 判 up/down，否则 side（`flip_left` 且 x<0 → `flip_h`）；once 动作期间只存 `_pending_dir/_pending_flip`（`hold_during_once`），once 到期 `_apply_facing(pending)` → `_set_anim(base_anim)`，**切行不重置 `_t/_frame`**；`_row_for(anim)` 优先 `view_rows[facing_dir][anim]`，否则旧 `rows[anim][0]` 回退；getter `get_facing_dir()/get_facing_state()`。
- 接线：`entities/player.gd`、`entities/partner.gd` 传 `"player"/"partner"` 并在 `_process` 调 `_actor.set_facing(facing)`；`entities/world_object.gd` threat 用 `pos - _last_pos` 位移差定向（静止保持上次朝向）。
- 配置：`s1_visual.json::facing`（dirs [down,up,side]、side_ratio 1.0、flip_left true、hold_during_once true、views.{player,partner,threat}：sheet_ready=false + 旧 6×5 行的 rows_by_facing 占位）。

### #2 轮廓 + AO（可读性）
- 新 `assets/shaders/actor_outline.gdshader`（canvas_item；8 向×两步 clamp 采样，越界乘 0；alpha<0.5 且 ring>0.5 画轮廓色 `outline_color * modulate`；uniforms：outline_color/highlight_color/base_px/hover_px/outline_alpha/highlight_alpha/highlight/tex_size；在当前 Godot 4.8 headless 下无编译报错）。
- 新 `systems/outline_fx.gd`（`class_name OutlineFx`）：`class_of(kind)`、`outline_color_for`、`highlight_color`、`rel_luma_contrast`、`is_pure_black`、`is_enabled`、`apply(sprite, kind, scale_s, zoom, tex_size) -> ShaderMaterial`（屏显 px 除以 `scale*zoom` 换算 texel）、`set_highlight/get_highlight`、`setup_ao(shadow, kind, feet_y, tex_path="")`（`JintuArt.fit_shadow(shadow, tex, w, Vector2(0, feet_y))` + modulate alpha）。
- 配色（`s1_visual.json::outline.colors`，对背景 `#3A3342` 明度差 ≥0.40、非纯黑）：player `#FFE9C4`、partner `#FFB25C`、hostile **`#F2665E`**（原 `#E8564E` 差 0.37 不达标已改）、resource `#E9D48C`、building `#A79BB5`、item `#E9D48C`；悬停/锁定高亮 `#FFF3D8`。kinds 归并：player/partner/threat→hostile、resource、campfire→building、loot_drop/item→item、其余→resource。
- 接线：`entities/{player,partner,world_object}.gd` 建 sprite 后 `OutlineFx.apply(...)`，`_shadow` 上 `OutlineFx.setup_ao(...)`（宽度读 `ao.width_px`：player/partner/threat 44、tree 92、rock 40、grass 26、item 22、campfire 34、loot_drop 24）；`ui/hover_outline.gd::_sync_highlight()` 悬停优先否则 locked，对旧/新实体调 `set_outline_highlight`。
- ⚠ `outline/ao` 数值为工程侧合理默认，**pending_art**：待豆包 `art_readability_delivery` 参数表回来对表（对表只改 `s1_visual.json`，不改代码）。

### #3 相机 zoom 1.2 回归
- `systems/game_tables.gd::map_camera_zoom()` 读 `s0_map.json::profiles.<active>.camera_zoom`（缺键回退 1.2，warning 只记 `_miss`）；`main.gd::_setup_map_camera` 改 `zoom = Vector2(z, z)`。
- `tests/map1_camera_test.gd` 改按 `map_camera_zoom()` 计算可视半宽 `vp*0.5/zoom`、尺寸 `vp/zoom`，并新增 zoom==1.2 断言 → PASS 23 / 0。

### #4 夜寒新数值 + 35℃ HUD 提示
- `systems/game_tables.gd` 增 `night_decay_c_per_s()/day_regen_c_per_s()/torch_held_c_per_s()/frostbite_hp_per_s()/severe_hp_per_s()`；FALLBACK_STATUS temp 与 `tick_state` 的 `_st_float` 缺省回退对齐 S1 校准：night_decay **−0.025**、severe_hp **−0.4**（torch_held +0.04；frostbite_below 35.0 / severe_below 34.0 / min_c 33.0 原值）。
- `ui/hud.gd`：35℃ 发抖提示（`shiver_tip_text`「在发抖，快生火」，一次性 + 冷却 60 s，`get_shiver_tip_count/get_shiver_tip_text/get_shiver_tip_state`）；`show_toast(text,ms=2500)`/`get_toast_text()`。

### #5 快捷栏同键 300 ms 二次使用
- `systems/input_map.gd::_select_hotbar`：同槽位 300 ms（`s1_visual.json::hotbar.double_press_ms`）内二次按 → `_use_hotbar_on_self`：有 `use_effect` 的食物 → `_start_eat`；`torch` → `hold`（文案「火把已持握」）；其余 reject「这个不能直接用」；空槽「包里没有 X」；记录 `hotbar_self_use_log`，`get_hotbar_self_use_log()`；`reset_state` 清 `_last_hotbar_slot/_last_hotbar_ms/hotbar_self_use_log`。食物判定 `gt.item_def(key).has("use_effect")`（s0_items 仅 berry 有）。

### #6 聊天窗 D13b
- `ui/chat_input_ui.gd`：输入条上方 ScrollContainer+VBox 历史面板（最近 `history_max=20` 条，玩家 `#D9E8FF` / 搭子 `#FFD9A8` 分色，参数经 `GameTables.visual_str/visual_num` 读 `s1_visual.json::chat`）；提交后等待行「搭子正在想…」；`truth_applied` → 等待行替换为高亮搭子气泡；`fallback_recorded` 且 `R_TIMEOUT` → 灰字「（它走神了，没接上话）」；ack 沿用既有 `aliveness._ack_chat_now` → `FallbackPool.ack_chat`；超时判定接 aliveness 现成 deadline，本窗不自建定时器；提交后**不自动关窗**（清输入、保留焦点，可连续聊）；Esc 关窗；Enter 同键（关→开；开+有字→提交不关；开+空→关）；双击历史条目→回填输入框并抢焦点**不直发**；保留 D13a（50 字上限、死亡拒开、`say_player` 唯一入口、控件懒建、`input_locked` 挂起）。
- 新 API：`clear_history()`、`get_history() -> Array`、`get_history_panel() -> ScrollContainer`、`var history`；`get_state()` 增 `history_count/history/last_partner/waiting_visible/chat_cfg`。**`systems/aliveness.gd` 未改**（复用既有信号）。
- **新档/重开一局清历史**：`systems/input_map.gd::reset_state` 现调 `chat_ui.close("restart")`（若开）并 `chat_ui.clear_history()`。

### #7 8 s 渐变 + HUD 时段 mm:ss 进度环
- `ui/night_overlay.gd` 既有 `DUSK_FADE_S/DAWN_FADE_S` 已是 8.0，未改；`s1_visual.json::day` 记 `dusk_fade_s 8 / dawn_fade_s 8 / day_len_s 480` 留档。
- `ui/hud.gd`：`get_dial_text()` 改「白昼 04:00 / 夜晚 02:10」（时段 + mm:ss）；时段颜色 `dial_color_{day,night}` `#F4E2B0/#9FB0D8`；进度环 `ring_color_{day,night}` `#F0C878/#7C8FC4`、`ring_radius 14 / ring_width 3`、`get_dial_period()`→"day"/"night"、`get_dial_color()`、`get_ring_fraction()`。旧 `get_day_text/get_dial_remaining_s/get_edge_dim_alpha/get_stat_color/get_bar_color/get_temp_flash_state` 保留。

### #8 UI 三层 + dev 入口收进 Esc 菜单
- 新 `ui/esc_menu.gd`（`class_name EscMenu extends CanvasLayer`，layer 5）：`configure(hud, model_ui, ledger_ui)`；`toggle/open/close/is_open/get_state()`（{open,page,show_dev_shortcut,has_model_ui,has_ledger_ui}）；`click_continue/click_settings/click_dev_tab/click_back/click_open_model/click_open_ledger/set_show_dev_shortcut/toggle_show_dev_shortcut`；页：main（继续/设置/开发工具）/settings/dev；`show_dev_shortcut` 默认 **false**（设置页开关才显示 dev 页快捷入口）；不绑键盘（由 input_map 接线）。
- `main.gd`：`var esc_menu: EscMenu`，在 `token_ledger_ui.configure` 后建、`configure(hud, model_config_ui, token_ledger_ui)`、注入 `input_layer.esc_menu`。
- `systems/input_map.gd`：`var esc_menu`；`_unhandled_input` 在 chat 之后「esc_menu 打开时拦截世界键鼠，Esc 关闭」；`_on_key` KEY_ESCAPE：背包开→先关背包，否则 `esc_menu.toggle()` + feedback「打开菜单（Esc）/关闭菜单（Esc）」。
- `ui/model_config_ui.gd` / `ui/token_ledger_ui.gd`：原常驻按钮**保留但默认隐藏**（收进 Esc 菜单 dev 页），`tests/model_ui_test.gd` 两条断言同步（67/0）。

## 2. 测试实跑（串行单 godot；`D:\GameDev\tools\Godot\Godot_v4.8-stable_win64_console.exe`；证据 `project/qa/gates/S1_A_20261223/`）

| 套件 | 结果 | 证据 |
|---|---|---|
| `s1_visual_test`（新；--map-profile=map_v1） | **PASS 61 / FAIL 0** | `s1_visual_test/` |
| `s1_hud_test`（新） | **PASS 35 / FAIL 0** | `s1_hud_test/` |
| `s1_esc_menu_test`（新） | **PASS 20 / FAIL 0** | `s1_esc_menu_test/` |
| `chat_input_test`（--manual_submit=true） | **PASS 109 / FAIL 0** | `chat_input_test/` |
| `map1_camera_test`（--map-profile=map_v1） | **PASS 23 / FAIL 0** | `map1_camera_test/` |
| `model_ui_test` | **PASS 67 / FAIL 0** | `model_ui_test/` |
| `model_provider_test`（--token-ledger=<tmp>） | **PASS 116 / FAIL 0** | `model_provider_test/` |
| `ark_exit_test` | **PASS 59 / FAIL 0** | `ark_exit_test/` |
| `data_separation_test` | **PASS 55 / FAIL 0** | `data_separation_test/` |
| 回归 21 套（`regress/`，`run_regress_map1.ps1`；见 `regress/_regress_result.txt`） | **全绿** | `regress/<suite>/` |

回归 21 套明细：wp0_smoke 26/0、wp1_input_test 92/0、wp4_gate_test 40/0、wp5_macro_test 105/0、wp6_fallback_test 148/0、wp6_5_ai_ops_test 96/0、wp7_direct_test 43/0、wp8_aliveness_test 155/0、wp9a_art_test 57/0、data_separation_test 55/0、s0_partner_behavior_test 42/0、wp9_batch1_test 54/0、wp9_batch2_test 78/0、wp9_batch3_test 79/0、s0_no_memory_gate_test 5/0、map1_profile_test 48/0、map1_camera_test 23/0、map1_click_align_test 14/0、map1_walk_test 32/0、map1_spawn_test 29/0、map1_threat_test 15/0。

### 2.1 白名单（已重生成）
- `scan_hardcode.py project/godot → rescan_after.json`：files 44 / hits 1283。
- `build_data_sep_whitelist.py`（head=`S0_DATA_SEP_20261223/rescan.json`，after=`rescan_after.json`）→ `whitelist_reconcile.json`：
  - before 42 / 1201 / 915（engine 494, presentation 184, tolerance 17, s1_deferred 48, ui 172）
  - after **44 / 1283 / 987**（engine 505, presentation 206, tolerance 17, s1_deferred 48, ui 211）
  - 增：`systems/outline_fx.gd`（presentation, 17）、`ui/esc_menu.gd`（ui, 10）；增量主要来自 game_tables(+10)、jintu_actor_sprite(+6)、chat_input_ui(+13)、hud(+16)、input_map(+1)；world_object(−1)。
  - **unregistered 0 / stale 0**；`project/config/hardcode_whitelist.json` 已用新表替换；`data_separation_test` PASS 55 / 0。

### 2.2 既有测试口径修正（均因 S1-A 口径变更）
- `wp9_batch2_test.gd`：夜温三条与营火断言改读 `GameTables` accessors（`night_decay + torch_held`、`night_decay`、`night_decay + campfire_temp_c_per_s`）。
- `wp9_batch3_test.gd`：夜冻两断言改读表（night_decay/frostbite_hp_per_s/severe_hp_per_s）；表盘正则改 `^(白昼|夜晚) (\d{2}):(\d{2})$`（group2 mm、group3 ss）；期望「白昼 04:00」「夜晚 02:10」「夜晚 02:40」。
- `wp6_5_ai_ops_test.gd`：F1 夜寒 60 s 断言改读表 `clampf(35.6 + night_decay*60, min_c, max_c)`（S1 曲线下 34.10℃ 未夹到 33.0，旧断言写死 `<=33.0` 是旧 −0.05 曲线口径）。
- `wp0_smoke.gd`：HUD 文案 `contains("跟随") and not contains("(M_")`；`wp1_input_test.gd`：`== "锁定：焦壳岩" and not contains("rock_01")`、`contains("待命") / contains("迎战") and not contains("(M_")`。
- `wp9a_art_test.gd`：`res://assets/` 目录断言 `["fonts","jintu"]` → `["fonts","jintu","shaders"]`（S1-A 轮廓 shader 目录；旧方向素材目录仍禁）。
- `map1_camera_test.gd`：按 `map_camera_zoom()`（1.2）换算 + 新增 zoom 1.2 断言。
- `chat_input_test.gd`：D13b 新口径（109 项）；配置基准改经 `GameTables.visual_cfg`（不再 `res://../config/s1_visual.json`，data_separation §7「旧线数据目录读取 0」要求）。
- `model_ui_test.gd`：2 条断言（常驻按钮存在但默认隐藏）。

## 3. 未闭环 / 提醒

1. **GLM S1 配置未提交（不在本 commit）**：`s0_map.json`（camera_zoom 1.2）、`s0_status.json`（temp 校准）、`s1_world.json`、`event_v0/s0_exec_rules/s0_partner/s1_buildings/s1_mood.json` 等他人 M 留工作树。请 host/GLM 提交；本单代码有等价回退，但**表落库才算 S1 校准生效**。
2. **`s1_visual.json` 新表 + outline/ao 参数 pending_art**：工程自持合理默认（含 hostile `#F2665E` 改色，对 `#3A3342` 明度差 ≥0.40、禁纯黑——依 LAW-1502 验收）；待豆包 `art_readability_delivery` 参数表对表，改表不改码。
   - **注意（对表差异，待 host/美术拍板）**：HEAD `11ea9fa` 新增的 `handoff/art_s1_readability_params_20261223.md`（美术 S1 可读性参数表 v0.9，自标 pending_art_qa，v1.0 待实测）与 LAW-1502 / 本单现行口径存在冲突：v0.9 给的是**深色勾边**（player `#241F2B` / partner `#2B2231` / 敌对 `#2A1A22` / 建筑 `#5A4642`，源纹理 2 px ≈ 屏显 1.2–1.6 px，悬停源 4 px）+ 定向 rim + AO（宽=屏显宽×0.9、高=宽×0.32、中心 alpha 0.45）；而 LAW-1502 §验收要求「勾边色与背景 `#3A3342` 明度差 ≥0.40、禁纯黑」，深色勾边对 `#3A3342` 明度差远不足 0.40（`#241F2B` 对 `#3A3342` 相对明度差 ≈0.02）。本单按 LAW-1502 验收口径取**高亮勾边色**（player `#FFE9C4` / partner `#FFB25C` / hostile `#F2665E` / resource `#E9D48C` / building `#A79BB5` / item `#E9D48C`）+ base 1.0 px 屏显 / hover 2.0 px 屏显；rim 未做（v0.9 的 §2 属 S1-A-2 可选项）。是否切到 v0.9 深色勾边 + rim，需 host/美术出 v1.0 定稿后**只改 `s1_visual.json`**（代码读表），本单不改。
3. **四向素材 B1 未到**：`facing.views.*.sheet_ready=false` 占位；旧 6×5 行号回退，朝向状态机/flip/once 保持已生效且有测试。
4. **`s0_events.json::day_cycle.dial_display` 旧口径留档**；HUD 已是「时段 mm:ss」。
5. **`wp4_async_test`（真 llama）未重跑**：既有 drain ≤5 ms FAIL（32/1，见 S1P 回执 §5.1）；本单未触主线程 `_on_response` 路径。
6. **`project/build/stage_S0/` 旧包未重打**：下次 WP10 打包带上 S1-A 代码 + `s1_visual.json` + 新白名单。
7. **不写「S0 已结项」**；G0-1/G0-6 正式档（5 名陌生人）仍挂起待补。
8. 测试过程记录：`wp9_batch2_test` 首次运行因本 agent 同步测试时笔误 `tables.campfire_c_per_s()`（应为 `campfire_temp_c_per_s()`）出 SCRIPT ERROR、协程中断进程挂起，已手工结束并修正重跑（PASS 78/0）；`residual_processes.txt` 已记。
9. 环境侧：新建 `class_name`（OutlineFx/EscMenu）在 headless `--script` 下需先 `Godot --headless --path project\godot --import` 刷新 `.godot/global_script_class_cache.cfg`（缓存，不入库）。

## 4. 结论

- S1-A 8 条全部完成并验证；证据门禁 `project/qa/gates/S1_A_20261223/`（README、`_result.txt`、`whitelist_reconcile.json`、`residual_processes.txt`、各分项 out.log/JSON、`regress/`）。
- 不写「S0 已结项」；不碰 S1-B/C/D（留待后续批次开工令）。