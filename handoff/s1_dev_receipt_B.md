# S1-B 世界活性 + 接入豆包已交素材（LAW-1502 批 S1-B）开发回执

- 日期：2026-12-23
- 仓库：`D:\GameDev\project\ashland`，分支 main，基线 `bd27429`（GLM S1 数值与追应收口；其前 `5e53d81` 可读性 v1.0、`3158985` S1-A）
- 依据：`档案室\01_定稿规则\烬土_阶段施工单_S1.md`（LAW-1502 §1 批 S1-B 四条）；`A-069-GLM_S1口径十裁`、`R-070`、`A-070-ART`；美术 `handoff/art_s1a_direction_hud_delivery_20261223.md`（A-073-ART v1.2）、`handoff/art_s1_readability_params_v1_20261223.md`
- 范围：只做 S1-B 四条 + 两条素材接入（A 四向 B1；B HUD 参照）；1 个独立 commit + tag `s1-b`；不碰 S1-C/D；不写「S0 已结项」。
- 结论：**S1-B 四条 + 四向 B1 素材接入全部落地；新测试 `s1_world_test` 47/0；专项 12 套全绿；回归 21 套全绿；白名单重生成（unregistered 0 / stale 0）；证据门禁 `project/qa/gates/S1_B_20261223/`；回执即本文件。**

## 0. commit / tag

- 单个独立 commit（哈希见回传消息），提交后打 tag **`s1-b`**（指向该 commit）。
- 提交文件（仅以下，`.uid` 不入库）：
  - `project/config/s1_world_runtime.json`（新，工程自持 S1-B 运行参数，`status=dev_default_pending_glm`）
  - `project/config/asset_sources.json`（追加 4 条 `s1_directional_b1`，+36 行 0 删除）
  - `project/config/s1_visual.json`（`facing.views.{player,partner}` 接入 `tex_by_facing` / `sheet_ready_by_facing` / `sheet_ready=true`；其余段未动）
  - `project/config/hardcode_whitelist.json`（复扫重生成 1087 entries）
  - `project/godot/systems/world_life.gd`（新）、`project/godot/entities/partner_micro.gd`（新）
  - `project/godot/systems/game_tables.gd`、`systems/world.gd`、`systems/threat_ai.gd`、`systems/jintu_actor_sprite.gd`
  - `project/godot/entities/partner.gd`、`project/godot/main.gd`
  - `project/godot/tests/s1_world_test.gd`（新）、`s1_visual_test.gd`、`map1_profile_test.gd`、`map1_spawn_test.gd`、`s0_partner_behavior_test.gd`、`wp6_fallback_test.gd`
  - `project/godot/assets/jintu/sheets/player_sheet_down.png`、`player_sheet_up.png`、`companion_sheet_down.png`、`companion_sheet_up.png`（各 + 同名 `.import`）
  - `project/qa/tools/build_data_sep_whitelist.py`（FILE_CLASS 增 `systems/world_life.gd`(engine)、`entities/partner_micro.gd`(presentation)）
  - `project/qa/gates/S1_B_20261223/**`（新，全部证据）
  - `handoff/s1_dev_receipt_B.md`（本文件）

**未 add（他人/并行工作树，禁碰）**：`project/qa/gates/S0_WP5/WP6/WP8/WP9_20261222/**` 被回归重写的旧证据文件；`handoff/comm_fairness_config_to_wp65_20261222.md`、`handoff/art_*`、`contracts/art_*`、`art/**`、`*_reviewer/`、`project/build/stage_S0/**`、`project/godot/**/*.uid`、`.godot/`。`project/config/` 其余 GLM json（`s1_world.json` / `s1_raid.json` / `s0_map.json` / `s0_status.json` …）已随 `bd27429` 提交，本单未改。

## 1. S1-B 四条逐条落点

### ① 资源再生上 S1（新换旧：S2 3–5 日作废）
- `systems/game_tables.gd`：ENGINE_FILES 增 `s1_world→s1_world.json`、`s1_raid→s1_raid.json`、`world_runtime→s1_world_runtime.json`；新 vars `s1_world_cfg / s1_raid_cfg / runtime_cfg`；新 API `s1_node_cfg / s1_node_regen_days / s1_node_regen_enabled / s1_node_actions_to_deplete / s1_node_yield`（`s1_world.json::nodes.iron` → `iron_node` 别名）、`s1_regen_window_s()`（= `s1_visual.json::day.dawn_fade_s` 8.0）、`rt_sec / rt_num / rt_int / rt_map_num / rt_map2_num`；常量 `FALLBACK_S1_REGEN_DAYS {tree:1, rock:1, grass:1, iron_node:2}`、`FALLBACK_S1_ACTIONS {tree:3, rock:3, grass:2, iron_node:3}`、`FALLBACK_S1_REGEN_ENABLED=true`、`FALLBACK_RT_REGEN_JITTER=0.3`、`FALLBACK_RT_REGEN_SEED=20261223`；缺键 `_miss` + `push_warning`。
- `systems/world.gd`：`REGEN_SUBKINDS=["tree","rock","grass","iron_node"]`；`regen_enabled=false`（WorldLife.set_enabled 同步；`--script` 默认关，main 实机开）；`_depleted_nodes`、`regen_log`（`op=scheduled/revive`）、`depleted_log`、`_game_day`；`_deplete()` 在 resource 采尽且 `regen_enabled` 时 `_record_depleted`；`on_clock(day, time_s, day_len_s)`（day 变更 → `_dawn_tick` → `update_regen`）、`_dawn_tick()`、`update_regen()`、`_do_revive()`（新 WorldObject 同 id/同位置，`configure(sub, remaining=满次数)`，api.register、`_objects[id]=o`）、`pending_regen()`；`reset_world()` 清空登记/日志、`_game_day=1`；`yield_for` 对 s0 无的节点回退 `s1_node_yield`（iron_node → raw_iron×1）。
- **再生语义/抖动（工程自定，请 GLM 追认）**：`due_day = 采尽当日 _game_day + regen_days`（day1 采尽 → day2 黎明 480 s 起；iron 2 日 → day4 黎明 1440 s 起）。复活延迟 `delay = W × (0.5 + u × ratio)`，`u∈[-1,1]`，`W = s1_visual.json::day.dawn_fade_s = 8 s`，`ratio = s1_world_runtime.json::regen.jitter_ratio = 0.3` → 延迟 ∈ [1.6, 6.4] s（相对黎明 0.5W 中心的偏差 ±2.4 s = **±30%**）；`u` 由 `rng_seed×7919 + 节点 id 字符 hash + due_day×131` 决定（同节点同批可复现），同批节点在黎明渐变窗内错峰弹出而非同帧齐弹。**未采尽节点不登记、保持进度跨黎明不动**。旧 S2「3–5 日」口径作废。

### ② 刷怪上调
- `systems/game_tables.gd`：`map_threat_spawn_base_cfg()`（s0_map 旧 5/3/2 留档）+ `map_threat_spawn_cfg()` 改为合并 = base + `s1_threat_spawn_overrides()`（读 `s1_world.json::threat_spawn_s1` 六键 **wander_max 8 / active_max_screen 4 / per_day_max 4 / same_point_interval_s 120 / min_dist_player_m 15 / camp_keepout_m 12**；缺 → `FALLBACK_S1_THREAT_SPAWN` 同值 + `_miss`；保留 seed / biome_weights，键集不变）。`s1_raid_schedule / s1_raid_count_for_night`（超表沿用末档）、`s1_raid_normal_paused`。
- `systems/threat_ai.gd`：`spawn_gate` 缺省改读 `FALLBACK_S1_THREAT_SPAWN`；新增 `spawner_enabled=true`、`spawner_log`、`spawned_today`、`spawn_day`、`last_spawn_ms`、`spawn_seq`；`spawn_pause_reason(day, night)`：夜 且 `day ≤ 1` → `tutorial_night`（教学夜 0）；夜 且 `s1_raid_normal_paused` 且当夜 raid count>0 → `raid_night_paused`（夜袭夜常规补充暂停）；`spawn_tick(now_ms, day, night, screen_center, half_px)`：日切重置记 `op=day_reset` → pause → gate → `pick_spawn_point(salt=day*100+spawned_today+1)` → 建 WorldObject threat 注册入 `_objects`；**每次 tick 都落 spawner_log**（含 id/pos/dist_player_m/dist_camp_m/spawned_today/living_after/on_screen_after/caps/salt/reason），上限/间隔原因可查（`ok / interval / per_day_max / active_max_screen / wander_max / tutorial_night / raid_night_paused / pick_fail`）；`reset()` 清 spawner 状态。
- 新 `systems/world_life.gd`（`class_name WorldLife extends Node`，main 子节点 `WorldLife`）：`configure(tables, world, api, player, partner, event_v0, threat_ai)`、`set_enabled(v)`（同步 `world.regen_enabled=v`）、`push_clock(t_s, delta_for_spawn)`、`_tick`（day 变更 `life_log op=day` → `world.on_clock` → 按游戏时钟差累计 `_since_spawn_s ≥ tick_interval_s`（`s1_world_runtime.json::spawner.tick_interval_s=10.0`）且 `threat_ai.enabled` → `run_spawn_tick()`）、`screen_view()`（视口 1280×720 / zoom 的一半，中心=player.pos）、`run_spawn_tick(now_ms=-1)`、`snapshot()`、`spawn_tick_count / life_log`。测试可 `manual_clock / manual_time_s / fallback_time_s` 快进。
- 夜间判定：`night = tod ≥ daylight_s`（ev0 cfg 可用即读，否则兜底 480/300/60）。
- Map1Spawner 跑 MAP1 档也按表：`map1_spawn_test` / `map1_threat_test` / `map1_profile_test` 已按 8/4/4 通过。

### ③ 搭子自主微行为（表现层，不碰资源）
- 新 `entities/partner_micro.gd`（`class_name PartnerMicro extends RefCounted`）：`BEHAVIORS=["pace","turn_observe","crouch","scratch_head"]`；`configure(partner, tables, ev0, world, threat_ai)`、`set_seed(s)`、`tick(delta)`、`force_behavior(b, dur_s=-1)`（测试）、`gate_reason()`、`weight_of(b)`、`get_state()`。
  - **gate**（任一命中即不触发/立即收手）：`no_partner / disabled / macro:<当前宏>（非 M_FOLLOW）/ not_slack_follow / moving_or_task（点击移动、松弛带返回、或非 pace 时 is_moving）/ no_target / crisis_event（ev0.active_event() 非空）/ crisis_threat_touch / crisis_threat_ai（threat_ai.units 有 chase|windup）`。收手记 `end` 日志 `why=gate_closed:<原因>` 或 `done / band_limit / roam_limit`。
  - **节奏**：`next_in_s ∈ [interval_min_s, interval_max_s] = 8–20 s` 随机；行为时长 `∈ [2, 4] s`；玩家进入 `player_near_m=3.0 m` → 结束 pace、facing 朝玩家、记 `face_player`，返回不抽新行为。
  - **池**：`pace`（踱步 ≤ `roam_max_m=1.5 m`，沿 map_v1 `api.resolve_walkable` 采样 12 次；带内约束 `≤ follow_free_radius_px() − band_margin_px(2px)`；速度 = `partner.speed_px_s() × walk_speed_mul(0.45)`，设 `partner.is_moving=true`、facing=dir）、`turn_observe`（转向观察：玩家/营地/最近兴趣点，`interest_radius_m=10`）、`crouch`（蹲看：partner `_process` 内 `_actor.position.y = _actor_base_y + 3.0`）、`scratch_head`（partner `_draw` 头顶「…」）。
  - **权重（禁固定轮播）**：`weight = base_weights {pace .40, turn_observe .25, crouch .20, scratch_head .15} × phase_mul{day,dusk,night} × weather_mul{clear,fog,rain} × affinity_mul{low,mid,high}`（`affinity_bucket`: <0.34 low / <0.67 mid / else high；`weather` 默认 "clear"）；rng 种子 = `partner_micro.seed × …` + 状态签名（`state_sig`：时段/天气/好感激发的重抽差异），`rng` 轮盘抽选。
  - **禁自主采集/拾取/建造**：`partner_micro.gd` 源码不调用 `apply_interact / apply_pickup / place_campfire / apply_attack / build_mode / take_item`；微行为全程 `world.objects / yield_log / depleted_log / pending_regen` 不变（D10 断言）。
- `entities/partner.gd`：`var micro: PartnerMicro = null`、`var micro_enabled: bool = false`、`get_micro_state()`；`_physics_process` 末尾 `if micro_enabled and micro != null: micro.tick(delta)`；crouch 下沉 3 px；`_draw` 挠头「…」；`reset_follow_state()` 清 micro 当前行为。
- `main.gd`：threat_ai 后建/配 `world_life`（`set_enabled((not script_mode2) or force_status)`）；`partner.micro = PartnerMicro.new(); configure(...); partner.micro_enabled = (not script_mode2) or force_status`（`--script` 回归默认关，实机开）。
- 参数表：`project/config/s1_world_runtime.json::partner_micro`（seed 20261223、8/20/2/4、roam 1.5、near 3.0、speed_mul 0.45、interest 10.0、margin 2.0、三组倍率）。工程自持 `dev_default_pending_glm`。
- 测试迁移：
  - `tests/s0_partner_behavior_test.gd` G1：显式开 `micro_enabled=true` + `force_behavior("pace")`，5 s 后断言 `g5_moved ≤ roam_max(1.5 m=48 px)+1 且 ≥ 0.5×`、**距玩家 ≤ 松弛带半径 + 0.5 且不出带**；随后关 micro 回稳态；8 m 段 micro 关断言 `g8_moved ≤ 3 px` 且带内；`ev_g["band"]` 带出 micro_started/micro_end/roam_max_m/in_band。
  - `tests/wp6_fallback_test.gd`：`_first_visible` 在 `get_micro_state()["behavior"] != ""` 时剔除 diff 中 `facing` / `pos:` 项 → **F-09 静态判据不把自主微行为算「静止消除」**。
  - **200 ms / 800 ms 反应口径不破**：未触碰 `aliveness.gd` / `chat_input_ui.gd` 时序（`chat_input_test` 109/0 复跑确认）。
- 新 `tests/s1_world_test.gd` D 段覆盖：种子不同→序列不同（111 vs 222）；同种子 night≠day、rain≠day、低≠高好感；玩家 3 m 内→转向；危机（event / threat touch / threat_ai chase|windup）与任务/宏（M_HOLD 等）中不触发/立即收手。

### ④ Ark 退出清理
- 已由 S1P 完成（stop flag 早退 + shutdown drain ledger），本批复跑 `tests/ark_exit_test.gd` → **PASS 59 / FAIL 0**（gate `ark_exit_test/`）。

## 2. 素材接入

### A. 四向 B1（player / companion down + up，idle + walk）
- 4 张 432×440 png 拷入 `project/godot/assets/jintu/sheets/`（+ 同名 `.import`，Godot import ctex 已生成）；源=目标哈希一致；取的是美术 v2（无框发光眼）替换后的 final 文件。
- `project/config/asset_sources.json`：assets 末尾追加 4 条（group `s1_directional_b1`，实测全量 sha256 / bytes）：

| 文件 | bytes | sha256 |
|---|---|---|
| player_sheet_down.png | 63862 | `d4b47d117d0264e6603df34fcfb2a0ed0a9434968e57c38d39f010252c6dfdac` |
| player_sheet_up.png | 53962 | `7d0fe0339b82db7a747070b97a447f7946a232122b0cecb02175d4b75010bb15` |
| companion_sheet_down.png | 42633 | `7e2dd3700543d99691622afd41b3e2da1dfed1b445185b92c50933538e3688b9` |
| companion_sheet_up.png | 40350 | `49a4abf170804dd6309208b64cecc4c875ac508de805ec382c0c54daad244751` |

- `project/config/s1_visual.json::facing.views.{player,partner}`：增 `tex_by_facing {down, up, side:""}`、`sheet_ready_by_facing {down: idle/walk true 其余 false, up: 同, side: 原 0–4 全 true}`、`sheet_ready=true`；`rows_by_facing` 扁平整数保留（down/up 仅 idle 0 / walk 1、side 旧 0–4）；`threat` 仍 `sheet_ready=false`；facing 顶层 `dirs / side_ratio / flip_left / default / hold_during_once` 未动；outline / ao / hotbar / hud / chat / day 段未动（LAW-1502 亮色勾边不回退；豆包 v0.9 深色勾边作废）。
- `systems/jintu_actor_sprite.gd`：读 `tex_by_facing` / `sheet_ready_by_facing`，解析「贴图 + 行号」；缺帧 → 回退 base def 旧 6×5 表行号 + 旧贴图（`ready=false`）；base 贴图 / scale / 锚点仍按传入旧 def 计算（`SHEET_PLAYER` cell=(72,88) anchor=(36,84)，`SHEET_COMPANION` 同）；`get_facing_state()` 增 `tex/row/anim/ready/sheet_ready_rows`。
- 行尾：`asset_sources.json` 沿用 CRLF，`s1_visual.json` 与 `.gd` 沿用 LF（最小 diff）。

### B. HUD pack（仅 2 张 1280×720 视觉稿，非 9-slice Kit）
- 仅作参照存 `project/qa/gates/S1_B_20261223/ref/hud_s1a_main_1280x720.png`、`ref/hud_s1a_esc_dev_1280x720.png`。
- **不整图贴屏、不改 `hud.gd` / `esc_menu.gd`、不改 GLM 文案**。是否吸收表值（字号/色值/面板底色/布局）= 待 host 后续批带 9-slice Kit 时定（本单不擅改）。

### C. 可读性 v1.0 对表（追加核对，无需改表）
- `handoff/art_s1_readability_params_v1_20261223.md` 与 `project/config/s1_visual.json` 现表值逐项一致：亮五色 `#FFE9C4 / #FFB25C / #F2665E / #E9D48C / #A79BB5`、sel_outline `#FFF3D8`、bg_ref `#3A3342`、min_luma_contrast 0.4、base_px 1.0 / hover_px 2.0、outline_alpha 0.92、highlight_alpha 1.0；AO height_ratio 0.32 / y_offset 1.0 / alpha 0.85 / widths 44/44/44/92/40/26/22/34/24。→ **未改表**。

## 3. 测试实跑（串行单 godot；`D:\GameDev\tools\Godot\Godot_v4.8-stable_win64_console.exe`；证据 `project/qa/gates/S1_B_20261223/`）

| 套件 | 结果 | 证据 |
|---|---|---|
| `s1_world_test`（新） | **PASS 47 / FAIL 0** | `s1_world/` |
| `s1_visual_test`（`--map-profile=map_v1`，61→98） | **PASS 98 / FAIL 0** | `s1_visual_final/`（`s1_visual/` 为子代理首轮 98/0 留档） |
| `s1_hud_test` | **PASS 35 / FAIL 0** | `s1_hud_test/` |
| `s1_esc_menu_test` | **PASS 20 / FAIL 0** | `s1_esc_menu_test/` |
| `chat_input_test`（`--manual_submit=true`） | **PASS 109 / FAIL 0** | `chat_input_test/` |
| `ark_exit_test` | **PASS 59 / FAIL 0** | `ark_exit_test/` |
| `map1_profile_test`（不传 profile） | **PASS 50 / FAIL 0** | `map1_profile_test/` |
| `map1_spawn_test` | **PASS 29 / FAIL 0** | `map1_spawn_test/` |
| `map1_threat_test` | **PASS 15 / FAIL 0** | `map1_threat_test/` |
| `s0_partner_behavior_test` | **PASS 42 / FAIL 0** | `s0_partner_behavior_test/` |
| `wp6_fallback_test` | **PASS 148 / FAIL 0** | `wp6_fallback_test/` |
| `data_separation_test` | **PASS 55 / FAIL 0** | `data_separation_test/` |
| 回归 21 套（`regress/`，`run_regress_map1.ps1 -Base ...\S1_B_20261223\regress`） | **21/21 全绿** | `regress/_regress_result.txt` |

回归 21 套明细：wp0_smoke 26/0、wp1_input_test 92/0、wp4_gate_test 40/0、wp5_macro_test 105/0、wp6_fallback_test 148/0、wp6_5_ai_ops_test 96/0、wp7_direct_test 43/0、wp8_aliveness_test 155/0、wp9a_art_test 57/0、data_separation_test 55/0、s0_partner_behavior_test 42/0、wp9_batch1_test 54/0、wp9_batch2_test 78/0、wp9_batch3_test 79/0、s0_no_memory_gate_test 5/0、map1_profile_test 50/0、map1_camera_test 23/0、map1_click_align_test 14/0、map1_walk_test 32/0、map1_spawn_test 29/0、map1_threat_test 15/0。

### 3.1 白名单（已重生成）
- `scan_hardcode.py project/godot → rescan_after.json`：files 46 / hits 1409。
- `build_data_sep_whitelist.py`（head=`S1_A_20261223/rescan_after.json`，after=`rescan_after.json`）→ `whitelist_reconcile.json`：
  - before 44 / 1283 / 987（engine 505, presentation 206, tolerance 17, s1_deferred 48, ui 211）
  - after **46 / 1409 / 1087**（engine 565, presentation 246, tolerance 17, s1_deferred 48, ui 211）
  - 新增白名单文件：`systems/world_life.gd`（engine, 24）、`entities/partner_micro.gd`（presentation, 38）；增量：game_tables +15、world +16、threat_ai +5、partner +2
  - **unregistered 0 / stale 0**；`project/config/hardcode_whitelist.json` 已替换（与 gate 副本 sha256 一致）；`data_separation_test` PASS 55/0。

### 3.2 既有测试口径修正（均因 S1-B 口径变更）
- `map1_profile_test`（48→50）：threat_spawn 断言改 8/4/4，新增「s0_map 基底仍 5/3/2」「合并保留 seed/biome_weights」。
- `map1_spawn_test`（29 条）：E 段改 8/4/4、per_day 拒用第 4。
- `s0_partner_behavior_test`（42 条）：G1 迁移（见 §1-③）。
- `wp6_fallback_test`（148 条）：F-09 静态判据剔除微行为 pos/facing（见 §1-③）。
- `s1_visual_test`（61→98）：+37 条（配置 11、素材契约 6、player 纯单元 12、companion 纯单元 6、main 场景 2）。

## 4. 未闭环 / 提醒

1. **`s1_world_runtime.json` 为工程自持（`status=dev_default_pending_glm`）**：抖动系数 0.3 / 种子 20261223、spawner 扫描周期 10 s、微行为全部权重与倍率系数均为工程默认；请 GLM 追认或后续迁入策划表（改表不改码；缺键有同值回退 + `_miss`）。
2. **再生抖动语义为工程自定**：`delay = W × (0.5 + u × ratio)`（W=8 s → 1.6–6.4 s 错峰；`jitter_s ∈ ±2.4 s = ±30%`），如 GLM 口径不同只改 `s1_world_runtime.json::regen` / `s1_visual.json::day.dawn_fade_s`。
3. **HUD pack 2 张只作参照**（`ref/`）：未接 hud；9-slice Kit 未到；表值（字号/色值/面板底色）是否吸收待 host 后续批。
4. **`direction_manifest.json`** 内 companion down/up 的旧短 hash / bytes 是 v2 替换前的值，未改（属 `art/raw` 未跟踪包）；`asset_sources.json` 登记的是替换后实测全量 sha256 / bytes。
5. `wp4_async_test`（真 llama）既有 drain FAIL 不挡、本轮未重跑；`project/build/stage_S0/` 旧包未重打（待 WP10 下次打包带上 S1-B 代码 + `s1_world_runtime.json` + 新白名单 + 4 张 sheet）。
6. 回归期间旧 gate `S0_WP5/WP6/WP8/WP9_20261222/**` 个别证据文件被测试重写（一贯副产物），不随本单提交。
7. `err.log` 仅有既有 warning（如 fixture_wp9 档缺 `camera_zoom` 回退 1.2），无新增 SCRIPT ERROR；测试过场中两次 SCRIPT ERROR（子代理 `s1_visual_test` 的 Vector2/Vector2i 混比）已修并重跑，收尾 `Get-Process Godot*` 为空（`residual_processes.txt`）。
8. 不写「S0 已结项」；G0-1/G0-6 正式档（5 名陌生人）仍挂起待补。

## 5. 结论

- S1-B 四条 + 四向 B1 素材接入全部完成并验证；证据门禁 `project/qa/gates/S1_B_20261223/`（`README.md`、`_result.txt`、`whitelist_reconcile.json`、`residual_processes.txt`、各分项 out.log/JSON、`regress/`、`ref/`）。
- 不写「S0 已结项」；不碰 S1-C/D（留待后续批次开工令）。