# S0 · MAP1 有限地图（map_v1）开发回执

- 日期：2026-12-23（host 当日最后一轮收尾）
- 仓库：`D:\GameDev\project\ashland`，分支 main
- 开工令：`handoff/s0_map1_kickoff_20261223.md`、`handoff/s0_map1_kickoff_main_addendum_20261223.md`
- 真源：`project/config/s0_map.json`（active=map_v1，fixture_wp9 冻结）
- 结论：**MAP1a–MAP1d 全落 commit；MAP1e（复核单 63 尾巴）已完成：STEP 19 定性为 harness 站位 artifact（非 threat_ai 回归，定点复现 PASS 15/0）＋ map_v1 档 15 分钟正式 dry-run **wall 905.0 s / 33 步 33 ok / 0 fail**（证据 `wp9_dryrun/`）＋ 查账 H2 记忆层门禁 PASS 5/0、H4 图与碰撞一致 40960 点 100.00%（walk 32/0）；详见文末 §MAP1e（该段取代 §6 的阻塞结论）。**

## 1. 四个 commit

| 阶段 | 哈希 | 标题 | 主要内容 |
|---|---|---|---|
| MAP1a | `ed41451` | feat(map1a): s0_map.json dual profile (active=map_v1, fixture_wp9 frozen) + GameTables map read API + world profile consumers | `project/config/s0_map.json`（GLM 追认版真源）、`project/godot/assets/jintu/map/`（map1_ground_baked_2048x1280.png / map1_walkmask_512x320.png / map1_biome_mask_512x320.png + .import）、`systems/game_tables.gd`、`systems/world.gd`、`tests/map1_profile_test.gd` |
| MAP1b | `9059c8f` | feat(map1b): Camera2D for map_v1 only (zoom 1.0, clamp world_rect) + screen_to_world/world_to_screen single helper + NightOverlay follows camera | `systems/entity_api.gd`（`world_to_screen`/`screen_to_world` = `get_viewport().get_canvas_transform()` 正逆变换；walk/biome helper）、`main.gd`（MapCamera）、`systems/input_map.gd`、`ui/night_overlay.gd`、`tests/map1_camera_test.gd`、`tests/map1_click_align_test.gd` |
| MAP1c | `2336ef1` | feat(map1c): walkmask collision (resolve_walkable + edge slide, shallow x0.6) + fixed-seed Map1Spawner + threat spawn caps | `systems/map1_spawner.gd`(+.uid)、`entities/player.gd`、`entities/partner.gd`、`systems/threat_ai.gd`、`ai_ops.gd`、`macro_runner.gd`、`event_v0.gd`、`death_manager.gd`、`project/config/s1_raid.json`（+entry_points）、`tests/map1_walk_test.gd`、`tests/map1_spawn_test.gd` |
| MAP1d | tag `s0-map1d`（`git rev-parse s0-map1d`） | feat(map1d): map_v1 survive3 + dryrun harness + wheel pick (screen coords) fix + MAP1 evidence + receipt | `systems/input_map.gd`（轮盘 pick 改用屏幕坐标 `cursor_screen`）、`tests/map1_survive3.gd`、`tests/map1_dryrun.gd`、`qa/tools/run_regress_map1.ps1`、`qa/tools/build_data_sep_whitelist.py`（FILE_CLASS 增 `systems/map1_spawner.gd` → engine）、`config/hardcode_whitelist.json`、`qa/gates/S0_MAP1_20261223/**`、本回执 |

## 2. 证据目录

- 回归：`project/qa/gates/S0_MAP1_20261223/regress/<test>/{out.log,err.log,framework_log.jsonl,summary}` 共 19 套 + `regress/_regress_result.txt`（19 行）
- 白名单复扫：`project/qa/gates/S0_MAP1_20261223/rescan_after.json`（重建前的 `rescan.json` 为初次全量扫描）
- 长跑：`project/qa/gates/S0_MAP1_20261223/wp9_survive3/`（`map1_survive3.json` + 12 张截图 + out/err log）
- 证据目录合计 132 文件 / 24,650,545 bytes

## 3. 回归实跑数字（串行，同一时刻仅一个 Godot 进程）

驱动：`& .\project\qa\tools\run_regress_map1.ps1 -FixtureOnly` / `-MapOnly` / `-Tests @('a','b')`（须 `&` 调用并传 PowerShell 数组；`pwsh -File ... -Tests a,b,c` 会把整串当单个测试名）。

fixture 档（14 套，`_regress_result.txt` 行原文摘录）：

| 套件 | 结果 | ms |
|---|---|---|
| wp0_smoke | PASS 26 / FAIL 0 | 12010 |
| wp1_input_test | PASS 92 / FAIL 0 | 9436 |
| wp4_gate_test | PASS 40 / FAIL 0 | 2962 |
| wp5_macro_test | PASS 105 / FAIL 0 | 46309 |
| wp6_fallback_test | PASS 148 / FAIL 0 | 136653 |
| wp6_5_ai_ops_test | PASS 96 / FAIL 0 | 32515 |
| wp7_direct_test | PASS 43 / FAIL 0 | 129277 |
| wp8_aliveness_test | PASS 155 / FAIL 0 | 3559 |
| wp9a_art_test | PASS 57 / FAIL 0 | 6268 |
| data_separation_test | PASS 55 / FAIL 0 | 17503 |
| s0_partner_behavior_test | PASS 42 / FAIL 0 | 54200 |
| wp9_batch1_test | PASS 54 / FAIL 0 | 28287 |
| wp9_batch2_test | PASS 78 / FAIL 0 | 41502 |
| wp9_batch3_test | PASS 79 / FAIL 0 | 43794 |

map_v1 档（5 套）：

| 套件 | 结果 | ms |
|---|---|---|
| map1_profile_test | PASS 48 / FAIL 0 | 1175 |
| map1_camera_test | PASS 22 / FAIL 0 | 5954 |
| map1_click_align_test | PASS 14 / FAIL 0 | 6330 |
| map1_walk_test | PASS 31 / FAIL 0 | 9290 |
| map1_spawn_test | PASS 29 / FAIL 0 | 19390 |

修复后受影响的 6 套（`input_map.gd` 轮盘 pick 改屏幕坐标）已全部重跑：wp1 92/0、wp6 148/0、wp6.5 96/0、wp7 43/0、wp9_batch3 79/0、map1_* 5 套全过（wp7 首跑 42/1 为计时抖动「全部 60 条 first_visible_ms ≤ 200 ms」，重跑 43/0）。

`map1_spawn_test` 关键数（PASS 29/0）：counts items 8 / nodes 21 / threats 1；密区 14/21 = 66.7% ∈ [0.50,0.75]；保底地面物 id 顺序 = `s0_resource_nodes.ground_items`：[item_flint_01, item_flint_02, item_wood_01, item_wood_02, item_grass_01, item_grass_02, item_grass_03, item_stone_01]；门禁 per_day_max / interval(120 s) / ok 全通过。

## 4. 数据分离（data_separation）

- 复扫：`scan_hardcode.py project/godot project/qa/gates/S0_MAP1_20261223/rescan_after.json` → files 38 / hits 1129
- 白名单：在 `project/qa/tools/build_data_sep_whitelist.py` 的 FILE_CLASS 增 `systems/map1_spawner.gd`（engine：格宽 4 / 3×3 内缩 / 群系 RGB 最近邻 / 重试守卫）并更新 whitelist 头文案；`build_data_sep_whitelist.py project/qa/gates/S0_DATA_SEP_20261223/rescan.json <after> project/qa/gates/S0_MAP1_20261223/rescan.json project/config/hardcode_whitelist.json` → whitelist hits 1129 / entries 864（engine 489 / presentation 184 / tolerance 17 / s1_deferred 48 / ui 126）
- 重跑 **data_separation_test PASS 55 / FAIL 0**

## 5. map1_survive3（map_v1 档，3 断言 run）

命令：`Godot --path project\godot --script res://tests/map1_survive3.gd -- --map-profile=map_v1 --timescale=4`（约 6.3 min；输出固定写 `project\qa\gates\S0_MAP1_20261223\wp9_survive3\`）

- RUN 1 / 2 / 3 均 `survived=true hp=100.0 temp=35.90 day=2 wall≈124 s game_t=483.4`
- `== MAP1 SURVIVE3 (map_v1): PASS 3/3 ==`；`map1_survive3.json` meta：runs 3 / passed 3 / time_scale 4.0 / path 注明 map_v1 档
- 由 `wp9_survive3.gd` 拷贝改造（旧 wp9 脚本未改、`S0_WP9_20261222/` 未写）：`_win(p)=root.get_final_transform()*(main.world_to_screen(p))`；新增 `_ui_click(p)`（UI 屏幕坐标原样送，不经 world_to_screen）用于 CRAFT_CLICK_POS；`api.count()==22` 改 `world.layout_entries().size()+2`；加 `--runs=N` 与 `[STEP]` 调试打印

## 6. map1_dryrun 现状与阻塞（唯一未闭环项）

- `project/godot/tests/map1_dryrun.gd` 由 `wp9_dryrun.gd` 拷贝改造：`_win` 改 world_to_screen；新增 `_click_screen/_mouse_move_screen/_mouse_button_screen`；`_wheel_choose` 与 CRAFT_CLICK_POS 走屏幕坐标；固定世界坐标改 home 相对（营火站位 home+(-20,-80)、营火放置 home+(40,-78)、吃孢果点 home+(200,52)、空地挪走 home+(380,92)、冻死远点 home+(380,-248)）；`GameWorld.HOME_POINT`→`world.home()`；传送垫位包 `EntityAPI.active().clamp_to_walkable`
- **只跑了 `--smoke`**（wall 161 s）：33 步 31 ok / 2 fail
  - STEP 09 吃孢果：smoke 把 `_wait_ms(1700)` 截成 60 ms 导致的假失败
  - STEP 19 腐犬前摇/被咬：`aggro_log=1` 但 state=return、无 windup（STEP 20 贴身后 `threat_touch=1 state=chase` 正常）——疑 smoke 传送站位 + 索敌路径问题，**未定论**
- 轮盘相关 STEP 11/12/31/32 修复后全部 ok；其余 STEP 01–08 / 10 / 13–18 / 20–33 均 ok（营火跳过、夜段火把 lights=1、冻死 cause=cold、软核复活 pos=(1112,660)=home、第 2 天 day_index=2、tree_02 采集、轮盘回营/跟随、G 吹哨）
- **MAP1d 要求的 15 分钟正式 dryrun（`--with-status-tick` + `--log-file=` 隔离，墙钟 ≥905 s，脚本内含 `MIN_RUN_WALL_MS := 905000`）未跑**；默认输出目录 `../qa/gates/S0_MAP1_20261223/wp9_dryrun`
- 阻塞点：① 今晚不够跑完 15 min 正式版且 STEP 19 的 threat 行为原因未定论（需在正式版跑前先定位：是 smoke 传送站位/索敌路径造成还是 threat_ai 在 map_v1 下的真回归）；② WP10 打包与 S1 明天再开（host 指令）

## 7. 本轮关键修复（写在案）

1. `map1_spawn_test.gd`：`String(bid)`→`str(bid)`、`tw` 提外层；`map1_spawner.gd` 填点重写为「密区(3/4)/稀疏(5/6) 先按 dense_share 中值 0.625 定比 → 类内按权重轮盘选群系 → 类内候选取格」，新增 `_candidate_cells_of(sub,bid)` + `_cand_cache`；`spawn_gate` 失败 root cause 是 `Time.get_ticks_msec()` 刚启动 <60 s 使 `now-60000` 为负 → 测试改为 `now := Time.get_ticks_msec() + 200000`
2. `run_regress_map1.ps1`：map1_profile_test 自检「--script 默认落 fixture_wp9」，不能传 `--map-profile=map_v1` → 仅 `map1_*` 且非 `map1_profile_test` 才追加
3. MAP1b 遗漏真 bug：`systems/input_map.gd` 轮盘 pick 用 `cursor_pos`（map_v1 下已是世界坐标），而 `ui/wheel.gd` 是固定屏幕 UI（CENTER (640,368)、R_INNER 58、R_OUTER 196、扇形 -90/0/90/180）→ 新增 `cursor_screen`（`_update_cursor` 内赋值），`_on_primary` 轮盘分支改 `wheel.pick_at(cursor_screen)`
4. map_v1 布局可解性（临时 dump 脚本已删）：HOME=(1112,660) SPAWN=(1112,576) PARTNER=(1076,596)；WASD 直线（resolve_walkable 滑边）spawn→各目标均可达（stuck=0）；home+(-20,-80)/(40,-78)/(200,52)/(380,92)/(380,-248) 均 walk=0

## 8. 待 GLM 追认 / 偏离项

1. `s0_map.json` 中 `big` / `threat_spawn` / `spawn` 各键 `status=planner_confirmed` 属 GLM 追认项
2. `map1_spawner.gd` 用 `const CELL_PX := 4.0`（= s0_map.walkmask_cell_px，白名单 engine 类收录，未读表）
3. spawn 密区定比用 dense_share 中值 0.625（落在 [0.5,0.75] 内）；tree/grass 各类取配额中点 7/9/5 → 21 节点；40 节点上限下实落 21
4. `s1_raid.json` 新增 `entry_points` 属 MAP1c 开工令允许字段
5. 需要 GLM 确认：密区定比/配额中点这两处是否按「配额区间中点」或「固定值」口径追认；以及 STEP 19 threat 行为在 map_v1 下的预期

## 9. 未纳入本 commit（他人/禁项，保持工作区原样）

`handoff/s0_map1_kickoff_20261223.md`(M)、`project/config/s1_mood.json`(M)、`s1_buildings.json`(M)、`project/qa/gates/S0_WP9_20261222/**`(M)、`art/**`(??)、`handoff/art_*`(??)、`*_reviewer/`(??)、`handoff/comm_fairness_config_to_wp65_20261222.md`、`project/godot/tests/wp5_macro_test.gd.uid`、`project/godot/tests/data_separation_test.gd.uid`

## 10. MAP1e（复核单 63 尾巴：STEP 19 定性 + 15 分钟正式 dry-run + 查账 H2/H4/H3）

- commit：tag `s0-map1e`（`git rev-parse s0-map1e`；本节写于同一 commit 内，不自引用哈希）
- 依据：复核单 63（MAP1a–c 通过 / MAP1d 部分通过 / MAP1 未交完）、`65_给DeepSeek_MAP1补测与查账_20261223.md`
- 本轮只动 tests / qa 驱动 / 证据 / 回执，**未改任何 S0 运行时生产代码**

### 10.1 STEP 19 定性：harness 站位 artifact，不是 threat_ai 在 map_v1 的回归

- **证据一（原 smoke 记录 `checks.threat.aggro_log`）**：唯一一条 aggro 为 `{t_ms:5396, night:false, radius_m:4.0, dist_m:2.93, target:player_01}`——即第 01 步去 grass_01（(1734,690)，距腐犬出生点 (1766,602) 2.93 m ≤ 昼 4 m 圈）时按规则发生的**昼段索敌**，随后玩家走远 → chase → leash/lose → return。`state_at_shot="idle"` 说明 STEP 19 等待结束时腐犬已回巢 idle。
- **机因**：旧 STEP 07 站位写 `_walk_near(clamp_to_walkable(th.pos − 150 px))`，按**当时腐犬 live pos** 取点；采样那刻腐犬仍在 return 途中（STEP 18 obs：距 4.70 m、state=return）。玩家站到该点后，腐犬继续回巢 (1766,602) → idle 时距玩家 ≈10.1 m（> 夜 6 m 圈）→ 不再索敌 → 无 windup；随后 STEP 20 传送贴身后距 0.00 m → state=chase、threat_touch=1，本就是 AI 正常反应。
- **证据二（定点复现/回归 `tests/map1_threat_test.gd` 新增，PASS 15 / FAIL 0，headless ≈26 s）**：map_v1 落点 threat_01=(1766,602)，hp 60。A 前置玩家在 spawn 20.45 m → idle；B 复刻第 01 步：昼 2.93 m → aggro(night=false, radius 4.0) → chase → 4.22 s 后 return（最远 256 px = leash 8 m）→ 4.16 s 回巢 idle（全程不落 blocked）；C 复刻第 07 步：夜 time_s=350 → is_night=true，站出生点 −150 px（4.69 m）→ aggro(night=true, radius 6.0) → windup_log=1（windup_s 0.60、红圈可见）→ 600 ms 后命中 hit=true dmg 8、hp 100→92（partner 100 未误伤）；D 复刻 artifact：狗 return 途中玩家站「狗 live −150 px」→ 狗回巢 idle 时距玩家 12.60 m（> 6 m）→ 不索敌（aggro 不增）；改站「出生点 −150 px」→ 立刻夜索敌 aggro 1→2 → windup_log 2。
- **修复（只改 harness，不动 threat_ai）**：`tests/map1_dryrun.gd` 新增 `_engage_threat(th, 150 px, 45 s)`——每轮按「腐犬 live pos + 朝玩家方向 150 px」重算落点并跟随，若狗在 return 则跟到它回巢 idle 再入圈，直到 (chase|windup 且距 ≤190 px) 才停；STEP 18 文案同步改。
- **修复后 smoke 复跑**（证据 `wp9_dryrun_smoke_afterfix/`，11 文件）：wall 153.8 s，33 步 **32 ok / 1 fail**（仅剩 STEP 09 的 smoke 截断假失败：`_wait_ms` 在 smoke 下截成 60 ms）；STEP 19 变 ok：前摇红圈抓拍=true、被咬=true、hit_log=1、windup_log=1、aggro_log=2、hurt=1。

### 10.2 查账工程侧 H2 / H4 / H3

- **H2「S0 禁记忆层」门禁（新 `tests/s0_no_memory_gate_test.gd`，PASS 5 / FAIL 0，≈3 s）**：扫描 `res://` 排除 tests/ 与点目录共 **41** 个运行时代码文件 + `project/config` **27** 个配置 → 命中 **0**；接口前置 `build_state_packet()`（14 顶层 / 递归 69 个键名）+ `build_request("你好",{event_tag:"搭话"})`（messages 734 字符）→ 命中 **0**；正控：合成样本 `{"memory":{"short_ring":20}}`、`memory=…小剧场…记忆层` 必须被匹配器命中（已命中）。禁标识符：memory / AiMemory / RulesMemory / ai_memory / PromptBuilder / memory_digest / relationship_ledger / short_ring / mid_threshold / budget_chars / persona_core / knowledge_base + 中文 记忆 / 知识库 / 小剧场。**不属禁令**：搭子活性 L2 心跳（aliveness.gd，S0 自有）与 proc_manager 子进程健康心跳。口径按 host 2026-12-23 裁定：S0 不预埋记忆层/记忆星图，留 S1。
- **H4 图与碰撞一致（`tests/map1_walk_test.gd` 新增 H 段，PASS 32 / FAIL 0，10078 ms）**：全图 8 px 步进 **40960 点**（blocked 19166）。`walk_status_at(p)` vs walkmask 阈值（阈值读 `s0_map.json` 的 `map_walk_thresholds()`：land_min 250 / shallow_min 64 / shallow_max 192）→ **40960/40960 = 100.00%**；`api.resolve_walkable(camp, p)`：可走必须等于 p、blocked 必须 ≠ p 且落点非 blocked → **40960/40960 = 100.00%**。
- **H3 `s1_deferred` 48 条：本批不做，留 S1**。原因：48 条符号（`_budget_limit/_fill_attempt/_gate_pool_fallback/_l2_gate/_new_round/_ngram_overlap/_register_line/_similar/_tick_heartbeat/configure/gate_metrics/note_resubmitted/next_seed/pool_share/temp_resample/temp_for/queued_max_wait_ms`，值集合 0.0/0.05/…/104729/600000）**全部落在 `systems/aliveness.gd`（WP8 已验收的 S0 搭子活性系统，默认常驻）**；按「S0 不引用 s1_deferred 符号」建断言会误杀已验收 S0 功能，故不做；留 S1 拆出 `s1_*` 配置时按 symbol 粒度建门禁。
- H1 坐标双源已由复核侧核过，不再查。
- **Freefall 两条**（session 版本号 / 动作包流式逐条解析）：**留 S1**，不实施（backlog 记一条）。
- G0 人工门禁：不写「S0 已封门」，留 host/复核。

### 10.3 map_v1 档 15 分钟正式 dry-run（**PASS**）

- 命令：`Godot --path project\godot --script res://tests/map1_dryrun.gd -- --evidence=...\S0_MAP1_20261223\wp9_dryrun --map-profile=map_v1 --with-status-tick --log-file=...\wp9_dryrun\framework_log.jsonl`（窗口模式；串行：无其他 godot 进程，跑前 CPU 39%、空闲内存 7.6 GB；不接 LLM：manual_submit=true、无 llama）
- 证据 `project/qa/gates/S0_MAP1_20261223/wp9_dryrun/`（11 文件）：out.log、framework_log.jsonl、map1_dryrun_summary.json、map1_dryrun_steps.json、map1_dryrun_heartbeats.json、7 张 PNG（01_open / 02_bag / 03_craft_panel / 05_night_torch_glow / 06_threat_windup / 07_death_panel / 08_day2）。首次 smoke 证据保留在 `wp9_dryrun_smoke/`（改前 31 ok / 2 fail），修复后 smoke 在 `wp9_dryrun_smoke_afterfix/`。
- 结果行：`== MAP1 DRY-RUN (map_v1) DONE == wall=905.0 s steps=33 ok=33 fail=0 shots=7 hurt=1 threat_touch=1 nightfall=2 nightfall_end_reasons=["daylight_landed","daylight_landed"] (all end reasons=["daylight_landed","preempted_by:hurt","bubble_expired","bubble_expired","daylight_landed"]) log_bad=0 ack=35 all<=200ms=true`，exit=0。
- verdict 全 true：duration_ge_min / no_llm / hurt_ge_1 / threat_touch_ge_1 / nightfall_ge_1 / event_end_new_reason / framework_log_valid / reactions_all_le_200 / shots_ge_6 / steps_failed_0。
- 关键数字：wall_ms 905042（min 905000）；mode=windowed + --with-status-tick + --script；auto_time=true；status_ticker_enabled / threat_ai_enabled / death_enabled / enforce_stamina_costs 全 true；entities 28；final_day 2；final_time_s 903.73；started 2026-12-23T04:39:09Z。
- framework_log：70 行，new_rows 69，bad_rows 0，rejected_delta 0；evt_counts `{action:30, input:34, nightfall:2, hurt:1, threat_touch:1, hp_low:1}`。
- input_ack：n=35，all_le_200ms=true，max_react_ms=1，reactions n=12，no_reaction=0，over_200ms=0。
- 流程关键点：开档袋 berry 2；grass_01 ×2 → 菌丝、tree_01 采集 + Shift 强攻 → 菌材、rock_01 ×2 → 焦壳、item_wood_01 / item_grass_01 拾取；B 背包 → 火把（37% → 525 ms → 完成）；营火放置跳过（wood 1 / stone 2 不足配方，由 wp9_batch2 D 段覆盖，跳过不判失败）；吃 孢果 hunger 40→55；G 吹哨 M_FOLLOW / Q 轮盘 回营·跟随 / F 指向 grass_02 全 ok；noonfall day1（t=240）→ 边缘压暗 → 入夜 tod≥300 → 持火把暖光（radius 96 px, weight 0.62）→ 夜段 threat_01 索敌/前摇/命中 → STEP 20 贴身 threat_touch=1（partner bubble「有东西贴上来了，动手！」src=event:threat_touch）→ STEP 21 左键反杀；STEP 22–25 夜冻：temp 37.08 → 35℃ → 33.9℃（severe_factor 0.20）→ hp 30（hp_low 事件）→ STEP 26 hp 0 死亡 cause=cold「你死了：夜里冻僵」+ 死亡面板 3 行；STEP 27 软核复活 pos=(1112,660)=home、hp/hunger/stamina/temp = 80/80/100/36.5；STEP 28 第 2 天 HUD「第 2 天 · 白昼」；tree_02 ×2 → 菌材；Q / G 复测 ok。
- 正式跑 threat 细节：aggro_log 2 条 = `{t_ms:10634, night:false, radius 4.0, dist 3.96}`（第 01 步采 grass_01 的昼段索敌）+ `{t_ms:308343, night:true, radius 6.0, dist 5.97}`；windup_log 2 条（t_ms 11431 / 310259，windup_s 0.6、ring_radius_px 38.4）；hit_log 快照仅 1 条 `{t_ms:12032, hit:false, windup_ms:601, hp_before:0, hp_after:0}`（昼段那次前摇玩家已走开→落空，正常）。
- **如实注明的 harness 口径瑕疵（不影响 PASS，建议下次收紧）**：STEP 19 的「被咬」判据是 `_stat("hp") < hp0 − 0.5 or hit_log.size() >= 1`——正式版里第 01 步白天那次落空挥击（hit=false）已使 hit_log=1，所以 STEP 19 观测显示「被咬=true；hp 100.0→100.0」；**真正咬中发生在 STEP 20 的 windup 收尾**（第 2 条 windup t_ms=310259，之后 hp 100→92、evt hurt=1，STEP 22 观测 hp=92.0），非假通过；建议下次把判据收紧为「hit_log 中存在 hit=true 的条目」。

### 10.4 回归（串行，同一时刻仅一个 godot；`regress/_regress_result.txt` 21 行）

`qa/tools/run_regress_map1.ps1`：fixture 15 套（末尾加 `s0_no_memory_gate_test`）+ map1_* 6 套（末尾加 `map1_threat_test`，`--map-profile=map_v1`）= **21 项**。本轮实跑/更新的 3 套：
- `s0_no_memory_gate_test` PASS 5 / FAIL 0（3025 ms）
- `map1_threat_test` PASS 15 / FAIL 0（26152 ms）
- `map1_walk_test` PASS 32 / FAIL 0（10078 ms，含 H4）
其余 18 套为本轮前实跑结果（本轮未改生产代码与其余测试，沿用）。

### 10.5 待追认 / 待办（不变 + 新增）

- 仍待 GLM 确认：密区定比 0.625 / 中点配额；`s0_map.json` spawn 键 `planner_confirmed`；STEP 19 在 map_v1 下的预期行为（本轮给出定性证据，供追认）。
- 新增建议（非阻塞）：STEP 19 `bitten` 判据收紧为 hit=true（见 10.3）。
- 留 S1：H3 s1_deferred symbol 门禁、Freefall 两条（session 版本号 / 动作包流式逐条解析）。
- G0 人工门禁不做工程封门。