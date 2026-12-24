# S0 交付回执 · 数据分离收口（读表收口 + SPEED 落表 + 硬编码扫描门禁 + 日志并发隔离）

- 日期：2026-12-23　执行：工程执行位（o_000bZHWiXH6）
- 开工令：`handoff/s0_data_sep_kickoff_20261223.md`（HEAD `fe94303`）；背景 `handoff/s0_data_separation_backlog_20261223.md`；审计 56 / GLM 回执 57 / 复核单 58
- 本单 commit：本提交 `refactor(data-sep): …`（单 commit；初版 `f8c6455`，仅回填本回执 commit 说明后 amend，代码树不变，最终 hash 以 `git log -1 --format=%h` 为准；`git diff --cached --name-only` 已核对，不含 GLM 未提交件 `s1_mood.json` / `s1_buildings.json`、`art/**`、旧 WP9 regress、`wp5_macro_test.gd.uid`）
- 证据根：`project/qa/gates/S0_DATA_SEP_20261223/`（`rescan.json`、`regress/<name>/`、`concurrency/`、`gate_fail_probe/`、`wp9_survive3/`、`wp9_dryrun/`）

## 0. 一览（结论先行）

| 步骤 | 结果 |
| --- | --- |
| 0 重扫 | `rescan.json`：HEAD `fe94303` 改码前扫 37 个 `.gd`（排除 tests）/ **1056 命中** / 509 个 (file,literal) 去重；分类 **A 23 命中、B 8 命中（+1 条单数字字面量未入扫描口径：`NO_PROGRESS_LIMIT 3`）、C 1025**（engine 527 / presentation 251 / ui 169 / s1_deferred 52 / tolerance 26）。与 backlog/审计 56 过期三处对账：bag 8/12、crafting 0.8 已读表（不改）；eat 1.5 仅 `input_map.eat_sec` 首帧占位字面量 → 列 A；`s0_actors.json` 方案取消 |
| 1 SPEED | `player.speed_px_s()` / `partner.speed_px_s()` / `threat_ai._speed_px()` 读 `s0_status.json::movement`（110 / 110 / 60.8）；`GameTables.movement_px_s(who)` 缺键回退 110/110/60.8 + warn。实测：玩家 **110.00 px/s**（220.00 px / 2.00 s）、搭子 **110.00 px/s**（110.00 px / 1.00 s，同速）、腐犬 **60.78 px/s**（31.46 px / 0.518 s，误差 0.03%，表值 60.8）；玩家/腐犬比值 1.81（表 1.81） |
| 2 A 类 | 全部接表，值逐一与接表前相等（唯一例外 = GLM 57 已裁的 SPEED 110/110）；含 `partner.gd` 的 `_stop_px`/`set_macro` 缺省 24、`apply_point_command` 24/1.6/1.4、`apply_wheel_choice` 1.2 一并接表；`threat_ai._speed_px` 的 `1.9` 字面量回退改读表；`ai_ops.plan_best` 的 `PartnerEntity.SPEED` 改 `movement_px_s("partner")`（SPEED 常量删除的连带） |
| 3 B 类 | 新建 `project/config/s0_exec_rules.json`（`status: dev_default_pending_glm`，11 条每条 `value` + `_source`）；容差三选 **「进表」**（`tolerance.arrive_eps_px 4 / progress_eps_px 3 / detour_px 96`）；原 `s0_actors.json` 方案取消 |
| 4 白名单 + 门禁 | `project/config/hardcode_whitelist.json`（801 条 = 改码后扫描 distinct (file,symbol,value)；engine 425 / presentation 184 / ui 126 / s1_deferred 48 / tolerance 18；**A/B 项 0 条入册**）；新 `tests/data_separation_test.gd` **55 断言全过**；负向探针（插 `const PROBE_LIMIT := 12345`）→ FAIL 且列 `systems/_tmp_gate_probe.gd:2: 12345`（证据 `gate_fail_probe/probe_out.log`）；回归清单 9 → **10 项** |
| 5 日志并发隔离 | 方案①：`systems/log_writer.gd` 新增用户参数 `--log-file=<abs>` / `--log-dir=<abs>`（`log_writer.apply_user_args()`，argv 在 `--` 之后）；无参数时 `log_dir = default_dir()`（`project/logs/framework_log/YYYY-MM-DD.jsonl`）**原样不变**；11 字段/枚举校验/只追加语义未动。并发验收：同时起 `wp6_fallback_test` + `wp9_batch3_test` → **wp6 148/0、wp9_batch3 79/0**，各自 `--log-file` 独立（105 行 / 293 行，wall 137 497 ms），证据 `concurrency/` |
| 全回归 | 10 项全过（见 §9）；同轮 `-Extra` 重跑 wp9_batch1 54/0、wp9_batch2 78/0、wp9_batch3 79/0 |
| 新速重跑 | `wp9_survive3` **PASS 3/3**；`wp9_dryrun` **PASS**（wall 905.0 s，steps 33/33 ok，7 截图，verdict 10/10，log_bad 0） |

## 1. 步骤 0 · 重扫摘要（`rescan.json`）

- 基线：HEAD `fe94303`（`s0_status.json::movement` 已落表，代码尚未接表）；范围 `project/godot/**/*.gd` 排除 `tests/`。
- 扫描口径（离线 `project/qa/tools/scan_hardcode.py` 与门禁 `tests/data_separation_test.gd` 同一实现）：逐行去注释（首个不在字符串内的 `#`）；屏蔽字符串与 `Color(` / `Vector2(` / `Rect2(` / `preload(` / `res://` 片段；数值字面量 = 浮点（含小数点）或 ≥2 位整数，前后不紧邻字母/数字/下划线/点；同行注释含 `whitelist:` 记 `whitelist_mark`；`symbol` = 同行 `const/var` 名，否则当前 `func name()`，顶层 `<top>`。
- 数字：**files_scanned 37 / hits 1056 / distinct(file,literal) 509 / whitelist_mark 0**。
- 分类：**A 23 条、B 8 条（+ 未入扫描口径 1 条：`macro_runner.gd::NO_PROGRESS_LIMIT = 3`，单数字不算字面量）、C 1025 条**。

| 类 | 命中 | 去向 |
| --- | --- | --- |
| A 表里已有 → 接表 | 23 | §3 逐条；改码后全部消失（白名单 0 条） |
| B 表里没有 → 进 `s0_exec_rules.json` | 8（+1 未扫描） | §4 逐条；改码后常量消失，仅存取器内「缺键回退」默认值留在白名单（engine） |
| C 其余 | 1025 | 白名单五类：engine 527 / presentation 251 / ui 169 / s1_deferred 52 / tolerance 26 |

- 改码后（步骤 1–3）复扫：**37 文件 / 1052 命中 / 801 条 distinct(file,symbol,value)** = 白名单条目数（`hardcode_whitelist.json` 即由该扫描生成；`data_separation_test` 门禁扫描结果与 whitelist `stats` 逐数相等）。

### 1.1 与 backlog / 审计 56 对账（过期项）

| 项 | 审计 56 / backlog | 本次重扫 | 处置 |
| --- | --- | --- | --- |
| `bag_model` 8/12 格 | 旧清单列为硬编码 | 已过期：`bag_model.gd` 无 A/B 命中（格数已读 `s0_items.bag`）；HEAD 扫描仅 10 条排序/容差 → C(engine) | 不改（A/B 清单剔除） |
| `crafting` 0.8 s | 旧清单列为硬编码 | 已过期：`crafting.gd` 无 0.8 命中（`default_craft_seconds` 已读 `s0_recipes.json`）；16 条均为回退/容差 → C(engine) | 不改 |
| `eat` 1.5 s | 旧清单列为硬编码 | 部分过期：`input_map._start_eat` 已 `tbl.eat_seconds(item_key)`；仅 `var eat_sec: float = 1.5` 首帧占位仍是字面量 | 列 A（`GameTables.eat_seconds("berry")` 初始化） |
| `s0_actors.json` 新表 | backlog 方案 | GLM 回执 57 把 movement 落进 `s0_status.json` | 方案取消；B 类改新建 `s0_exec_rules.json` |
| 批 3 新增项 | 审计 56 未覆盖 | `night_overlay.gd` 79 命中（`PX_PER_M 32.0` → **A**（去重复定义）；`DUSK_FADE_S 8 / NIGHT_ALPHA 0.52 / SEVERE_* / SOUND_*` 等 78 条 → C presentation）；`threat_ai.gd::STRIKE_GRACE_M 0.6` → **B**；`hud.gd::TEMP_FLASH_BELOW 35.0` → **A**；`death_manager.gd` 34 条 → C engine | 已全部归类 |

### 1.2 per-file 命中数（HEAD → 改码后）

| 文件 | HEAD | 改码后 | 文件 | HEAD | 改码后 |
| --- | --- | --- | --- | --- | --- |
| systems/game_tables.gd | 128 | 146（+18：缺键回退/新 API） | ui/night_overlay.gd | 79 | 78 |
| entities/partner.gd | 72 | 67 | systems/macro_runner.gd | 72 | 63 |
| systems/event_v0.gd | 58 | 58 | systems/aliveness.gd | 52 | 52 |
| entities/world_object.gd | 50 | 50 | ui/hud.gd | 45 | 44 |
| systems/threat_ai.gd | 43 | 42 | systems/ai_ops.gd | 42 | 42 |
| ui/hover_outline.gd | 36 | 36 | systems/death_manager.gd | 34 | 34 |
| systems/input_map.gd | 33 | 31 | ui/wheel.gd | 33 | 33 |
| ui/ai_ops_window.gd | 32 | 32 | entities/player.gd | 26 | 25 |
| systems/world.gd | 26 | 25 | bridge/model_gateway.gd | 23 | 22 |
| 其余 17 文件（jintu_art 19 / proc_manager 18 / fallback_pool 18 / status_ticker 17 / crafting 16 / jintu_actor_sprite 13 / bag_ui 13 / death_panel 11 / bag_model 10 / token_budget 9 / http_client 8 / schema_gate 6 / entity_api 5 / log_writer 4 / base_entity 2 / dialogue_context 2 / state_packet 1） | 各同 | 同 | **合计** | **1056** | **1052** |

（逐条明细见 `rescan.json::items[]`：`{file,line,col,literal,symbol,class,whitelist_mark}`；`class` ∈ `A` / `B` / `C:ui|engine|tolerance|presentation|s1_deferred`。）

## 2. 步骤 1 · SPEED 落码 + 实证

### 2.1 落码

- `systems/game_tables.gd::movement_px_s(who)`：`player→movement.player_px_s`（缺键回退 110）、`partner→movement.partner_px_s`（回退 110）、`threat→movement.threat_px_s`（回退 60.8）；缺键 → `_miss()`（`push_warning` + `missing_keys` 记账，不改 GLM 表）。
- `entities/player.gd`：`const SPEED := 220.0` 删除 → `func speed_px_s()`（WASD `_step` 与点地移动两处使用点改 `speed_px_s()`）。
- `entities/partner.gd`：`const SPEED := 200.0`、`const KEEP_PX` 删除 → `speed_px_s()`、`keep_px()`（`partner_follow_keep_m() × PX_PER_M`）、`keep_m_px(role)`、`home_stop_px()`；`_stop_px` 初值 `-1.0`（<0 → 读表 `home_stop_px()`）。
- `systems/threat_ai.gd::_speed_px()`：原 `(tables.threat_move_speed_mps() if tables != null else 1.9) * PX_PER_M` → `t.movement_px_s("threat")`（值同为 60.8；`1.9` 字面量回退消失）。
- `systems/ai_ops.gd::plan_best`：`maxf(1.0, PartnerEntity.SPEED)` → `maxf(1.0, tbl.movement_px_s("partner"))`（SPEED 常量删除的连带；ETA 估算随表 200→110）。
- 注释：`threat_ai.gd::_speed_px` 注明「60.8 = 1.9 m/s × 32 px/m，与 s0_threat.json::threat.move_speed_mps 同口径」；全工程已无「慢于玩家 3.2 m/s」旧注释（grep 0）。

### 2.2 SPEED 实证（`tests/data_separation_test.gd §6` → 证据 `regress/data_separation_test/speed_proof.json`）

| 对象 | 方法 | 表值 | 实测 | 误差 |
| --- | --- | --- | --- | --- |
| 玩家 | 按下 D 键（`Input.parse_input_event`）→ `Engine.get_physics_frames()` 计 120 物理帧（= 2.00 s，1/60 固定步长）→ Δx | 110 px/s（3.44 m/s） | Δx **220.00 px** → **110.00 px/s** | 0.00% |
| 搭子 | `M_FOLLOW` 跟随 60 物理帧（= 1.00 s）→ Δx | 110 px/s | Δx **110.00 px** → **110.00 px/s** | 0.00%（与玩家差 0.00） |
| 腐犬 `threat_01` | `threat_ai` 昼索敌（4 m）→ chase 段墙钟 0.518 s 位移 | 60.8 px/s（1.9 m/s） | 31.46 px → **60.78 px/s** | 0.03%（±5% 容差） |
| 玩家 vs 腐犬 | 比值 | 110/60.8 = 1.81 | **1.81** | 玩家可拉开腐犬 |

（数值取自最终回归轮证据 `regress/data_separation_test/speed_proof.json`；此前试跑两次：60.52 px/s（0.46%）、60.80 px/s（0.00%），三次均在容差内。）

- 实测期间腐犬未咬到玩家（`hp=100`，`hit_log=0`）；`movement.threat_px_s 60.8 == s0_threat.move_speed_mps 1.90 × PX_PER_M 32` 对账 PASS。
- 表值：`s0_status.json::movement = {player_px_s:110, partner_px_s:110, threat_px_s:60.8}`（GLM 回执 57 已落表，本单只读消费）。

## 3. 步骤 2 · A 类接表（值不变；逐条「接表前 → 接表后」）

| # | 代码位置（原常量/字面量） | 接表字段 | 接表前 | 接表后（读表值） | 一致 |
| --- | --- | --- | --- | --- | --- |
| A-01 | `player.gd::SPEED 220.0` | `s0_status.json::movement.player_px_s` | 220 px/s | **110 px/s** | GLM 57 裁定（唯一改值） |
| A-02 | `partner.gd::SPEED 200.0` | `…movement.partner_px_s` | 200 px/s | **110 px/s** | 同上（公平 mirror） |
| A-03 | `partner.gd::KEEP_PX 2.5`（m） | `s0_partner.json::partner.follow_keep_m` | 2.5 m = 80 px | 2.5 × 32 = **80 px** | 相等 |
| A-04 | `partner.gd::_stop_px` 初值 24.0、`set_macro(stop_px=24.0)` 缺省参 | `…partner.executor_constants.HOME_STOP_PX` | 24 px | **24 px** | 相等 |
| A-05 | `partner.gd::apply_point_command` 点地停靠 24.0 | 同上 `HOME_STOP_PX` | 24 px | **24 px** | 相等 |
| A-06 | `partner.gd::apply_point_command` 攻敌 1.6 / 采节点 1.4 | `…executor_constants.KEEP_M.attack / .work` | 51.2 / 44.8 px | 1.6 / 1.4 m → **51.2 / 44.8 px** | 相等 |
| A-07 | `partner.gd::apply_wheel_choice` M_FEED keep 1.2 | `…KEEP_M.feed` | 38.4 px | 1.2 m → **38.4 px** | 相等 |
| A-08 | `macro_runner.gd::FEED_MS 1500` | `…executor_constants.FEED_MS` | 1500 ms | **1500** | 相等 |
| A-09 | `macro_runner.gd::HOLD_WAIT_MS 300` | `…executor_constants.HOLD_WAIT_MS` | 300 ms | **300** | 相等 |
| A-10 | `macro_runner.gd::HOME_STOP_PX 24.0` | `…executor_constants.HOME_STOP_PX` | 24 px | **24** | 相等 |
| A-11 | `macro_runner.gd::DEFAULT_KEEP_M {player 1.2, node 1.4, threat 1.6}` | `…KEEP_M {feed 1.2, work 1.4, attack 1.6}`（键映射 `player→feed`、`node→work`、`threat→attack`，注释写明） | 1.2/1.4/1.6 m | **1.2/1.4/1.6 m** | 相等 |
| A-12 | `macro_runner.gd::CHASE_LIMIT_M 8.0` | `s0_partner.json::partner.chase_max_m` | 8.0 m | **8.0** | 相等 |
| A-13 | `macro_runner.gd::PICKUP_RADIUS_M 2.0` | `s0_resource_nodes.json::pickup_radius_m` | 2.0 m | **2.0** | 相等 |
| A-14 | `macro_runner.gd::FOOD_KEY "berry"`（字符串，非数值命中） | `s0_partner.json::partner.feed_food_id` | "berry" | **"berry"** | 相等 |
| A-15 | `world.gd::PLACE_HALF_PX 16.0` | `s0_world.json::placement.outline_grid[0] × PX_PER_M / 2` | 16 px | 1 × 32 / 2 = **16 px** | 相等（派生，不新造字段） |
| A-16 | `input_map.gd::PICKUP_RANGE_M 2.0` | `s0_resource_nodes.json::pickup_radius_m`（与 A-13 同源） | 2.0 m | **2.0** | 相等 |
| A-17 | `input_map.gd::var eat_sec: float = 1.5`（首帧占位） | `GameTables.eat_seconds("berry")` = `s0_items.json::items.berry.eat_seconds` | 1.5 s | **1.5** | 相等 |
| A-18 | `ui/hud.gd::TEMP_FLASH_BELOW 35.0` | `GameTables.frostbite_below_c()`（`s0_status.json::temp.frostbite_below_c`） | 35.0 ℃ | **35.0** | 相等 |
| A-19 | `bridge/model_gateway.gd::DEFAULT_BAG_CAP 12` | `GameTables.bag_slots()`（`s0_items.json::bag.bag_slots`） | 12 | **12** | 相等 |
| A-20 | `ui/night_overlay.gd::PX_PER_M 32.0` | `EntityAPI.PX_PER_M`（去重复定义） | 32 px/m | **32** | 相等 |
| 连带 | `systems/ai_ops.gd:407` `maxf(1.0, PartnerEntity.SPEED)` | `movement_px_s("partner")` | 200 | **110** | SPEED 常量删除连带（ETA 估算随表） |
| 连带 | `systems/threat_ai.gd::_speed_px` 的 `1.9` 回退字面量 | `movement_px_s("threat")` | 60.8 | **60.8** | 相等 |

- 新增 API（`systems/game_tables.gd`）：`ENGINE_FILES`（`s0_exec_rules.json` / `s0_resource_nodes.json` / `s0_world.json` 走 `_read_json_opt`，缺文件/坏 JSON → `{}`，**不计 load_errors**，读取处 `_miss` 回退 + warn）＋ `movement_px_s`、`exec_const_float/feed_ms/hold_wait_ms/home_stop_px/keep_m(role)`、`feed_food_id`、`pickup_radius_m`、`placement_half_px`、`bag_slots`、`exec_rule/exec_rule_int`；`snapshot()` 增加 `movement/exec_consts/pickup_radius_m/placement_half_px/bag_slots/exec_rules_cfg`。
- `macro_runner.gd` 删 14 个 const，新增同名读表存取器（`breaker_ms/no_progress_limit/block_ms/detour_ms/detour_px/arrive_eps_px/progress_eps_px/max_attacks/chase_limit_m/pickup_radius_m/feed_ms/hold_wait_ms/home_stop_px/default_keep_m(role)/food_key`），执行链（`_parse_atom`、`_advance` 熔断、`_step_move`、`_on_blocked`、`_start_detour`、`_step_pickup`、`_step_attack`、`_step_feed`、`_compensate` no_progress、`_has_food`）全部改走存取器（`_tbl()` = `tables` 优先，否则 `get_shared()`）。
- 未接表但同语义的残留（白名单 tolerance，见 §5.3 备注）：`partner.gd::apply_wheel_choice` M_RETURN 28.0、`direct_move_to` 12.0、`_physics_process` 2.0/16.0、`_start_detour` 12.0 + 0.85/0.5、`world.campfire_place_radius_m()` 8.0、`threat_ai._aggro_px` 6.0/4.0、`_reach_px` touch 1.2、`return` 4.0、`ai_ops.plan_best` 1.2/1.6/24.0/1500/900 等（开工令未列；表里已有同值字段）。**待 GLM 追认是否收口**（§12）。

## 4. 步骤 3 · B 类进表（新建 `project/config/s0_exec_rules.json`）

`status: dev_default_pending_glm`，顶层 `_source` + 每条 `{"value":…, "_source":…}`。**工程自持；GLM 追认后可并入她的表**。

| 键 | 值 | 代码读点（缺键回退 = 表值 + warn + missing_keys） | 原常量 |
| --- | --- | --- | --- |
| `macro.breaker_ms` | 5000 | `MacroRunner.breaker_ms()`（D7 5 s 熔断） | `BREAKER_MS` |
| `macro.no_progress_limit` | 3 | `no_progress_limit()`（同宏连续无进展上限） | `NO_PROGRESS_LIMIT` |
| `macro.block_ms` | 2000 | `block_ms()`（§2.2 被卡住 N ms） | `BLOCK_MS` |
| `macro.detour_ms` | 600 | `detour_ms()`（绕行一次时长） | `DETOUR_MS` |
| `macro.max_attacks` | 20 | `max_attacks()`（attack xN 兜底刀数） | `MAX_ATTACKS` |
| `threat.strike_grace_m` | 0.6 | `ThreatAI.strike_grace_m()` → `_reach_px() = (touch+0.6)×32` | `STRIKE_GRACE_M` |
| `tolerance.arrive_eps_px` | 4.0 | `arrive_eps_px()`（move_to 到位容差） | `ARRIVE_EPS_PX` |
| `tolerance.progress_eps_px` | 3.0 | `progress_eps_px()`（看门狗「有进展」判定） | `PROGRESS_EPS_PX` |
| `tolerance.detour_px` | 96.0 | `detour_px()`（绕行侧向位移） | `DETOUR_PX` |

- **容差三选「进表」**（`s0_exec_rules.json::tolerance`），未进白名单。
- `data_separation_test §4` 逐项改 tmp 值 → `reload_shared(tmp)` → 存取器随表变 → 复原（B-01..05 macro 6100/5/2300/750/25；B-06 strike_grace 0.85 → `_reach_px()=65.6`；B-07..09 tolerance 5.5/4.5/120；复原 5000/3/2000/600/20/0.6/4/3/96 全 PASS）。

## 5. 步骤 4 · 白名单 + 门禁

### 5.1 `project/config/hardcode_whitelist.json`（由 `project/qa/tools/build_data_sep_whitelist.py` 生成）

- 结构：`{schema_version, task, date, generated_by, scan_basis, scanner_caliber, class_enum:[ui,engine,tolerance,presentation,s1_deferred], stats:{files_scanned:37, hits:1052, entries:801, by_class, by_file}, entries:[{file, symbol, value, class, reason}]}`。
- 统计（801 条）：**engine 425 / presentation 184 / ui 126 / s1_deferred 48 / tolerance 18**。
- 归类口径：`ui/*`（ai_ops_window 23 / hud 37 / wheel 28 / hover_outline 20 / bag_ui 8 / death_panel 10 …）→ `ui`；`night_overlay` 55、`world_object` 40、`partner` 绘制部分、`jintu_art` 15、`jintu_actor_sprite` 10、threat/world 的 `_draw`/pulse → `presentation`；`systems/aliveness.gd` 48 → `s1_deferred`；`game_tables` 113（缺键回退默认值 = 表值）、`event_v0` 48、`macro_runner` 47（缺键回退 + 浮点/轨迹量化）、`ai_ops` 36、`death_manager` 26、`input_map` 19、`model_gateway` 17、`world` 17、`fallback_pool` 16、`proc_manager` 15、`crafting` 12、`status_ticker` 10、`bag_model` 9、`token_budget` 9、`http_client` 8、`schema_gate` 6、`log_writer` 3、其余引擎内部 → `engine`；`partner` 28/12/16/2、`player` MARGIN 18、`macro_runner` `_start_detour` 0.85/0.5/12、`world` 8.0/30 等容差 → `tolerance`。
- **A/B 项 0 条入册**（门禁断言：`AB_MOVED_TABLE` 的 10 个文件 × 21 个符号在 entries 里 0 命中）。改码后仅剩的 A/B 同义字面量是存取器内的**缺键回退默认值**（如 `breaker_ms()` 里的 `5000`、`strike_grace_m()` 里的 `0.6`），按 engine「缺键回退值」入册（与表同值，缺键时兜底 + warn）。

### 5.2 `tests/data_separation_test.gd`（新回归项；**PASS 55 / FAIL 0**，14.1 s）

| 段 | 内容 | 断言数 |
| --- | --- | --- |
| §1 门禁扫描 | 扫 37 个 `.gd`（排除 tests）→ 1052 命中；未入册 0 处（FAIL 必列 `file:line:literal`）；同行 `# whitelist:` 0；白名单失效 0 条（仅 warning）；与 whitelist `stats` 同口径对账（37/1052）；白名单结构（无重复 / class 枚举内 / 字段全非空 / A·B 项不在册） | 9 |
| §2 结构 + 对账 | `s0_exec_rules.json`（可解析、status、11 键齐、每条 value+_source）；`movement_px_s("threat") == threat_move_speed_mps()×32`；表值 110/110 | 7 |
| §3 A 类 | A-01..A-18 每字段 ≥1 条「改 tmp config → `reload_shared(tmp)` → 消费者随表变」：A-01/A-02 行为级实测位移（137 px/s 随表变）、A-05..A-10 走 `runner._parse_atom` 真实解析路径、A-16 走 `input_layer._start_eat` 真实进食入口、A-15 走 `gateway.build_state_packet().bag_cap`、A-18 `night_overlay._torch_radius_px()`；末尾全量复原核对 | 22 |
| §4 B 类 | B-01..09 随表变 + 复原 + A/B 基线现值 | 6 |
| §5 缺键回退 | 缺 `s0_exec_rules.json` + 删 movement/executor_constants/feed_food_id/follow_keep_m/chase_max_m/pickup_radius_m/placement/bag/frostbite_below_c → 全部回退值与表一致（25 项）、`load_errors=0`、`missing_keys=25` 条（含 `s0_exec_rules.json::macro.breaker_ms`） | 4 |
| §6 SPEED 实证 | 见 §2.2 | 6 |
| §7 旧线数据目录 | 全工程 `.gd`（含 tests，排除本脚本自身）：`"src" + "/data"` 等 4 个 token 命中 0（71 文件） | 1 |

### 5.3 负向验证（门禁 FAIL 路径）

- 临时插入 `project/godot/systems/_tmp_gate_probe.gd`：`extends RefCounted` / `const PROBE_LIMIT := 12345` → 门禁输出 `[FAIL] 未入册数值字面量 systems/_tmp_gate_probe.gd:2: 12345（symbol=PROBE_LIMIT）`、`exit=1`、`FAIL（PASS 53 / FAIL 2）`（另一 FAIL = 同口径对账 38/1053 ≠ 37/1052）。探针文件随后已删除；输出留证 `gate_fail_probe/probe_out.log`。
- 门禁与 `project/qa/tools/scan_hardcode.py` 为**同一实现口径**（GDScript 版逐函数移植：`_strip_comment` / `_blank_strings` / `_blank_excl_calls` / 同一正则 `(?<![A-Za-z0-9_.])(\d+\.\d+|\d{2,})(?![A-Za-z0-9_.])` / 同一 symbol 规则），并用「files/hits 与 whitelist stats 相等」做同口径对账断言。
- 附带修正：`tests/data_separation_test.gd` 初版在文案里含旧数据目录 token 字面量，被 `wp9a_art_test` 的旧方向引用扫描命中（57→56/1）；改为 `"src" + "/data"` 拼接（与 wp9a 同做法）后 wp9a_art_test 复跑 **57/0**。

## 6. 步骤 5 · framework_log 并发隔离（复核单 58）

- **方案①（回执注明）**：测试/脚本模式经用户参数写独立日志文件；正式默认路径永不变。
- `systems/log_writer.gd`：新增 `fixed_file`、`apply_user_args()`（`_ready()` 调用）、静态 `user_arg(prefix)`（遍历 `OS.get_cmdline_user_args()`，即 `--` 之后的参数）：
  - `--log-file=<abs>`：本次运行只写该绝对路径文件，不按天轮转（`fixed_file`，`configure()` 会清除）；
  - `--log-dir=<abs>`：本次运行写该目录，仍按天 `YYYY-MM-DD.jsonl`；
  - 无参数：`log_dir = default_dir()` = `project/logs/framework_log`（**原样**）。
- **11 字段（`FIELD_ORDER`）/ 枚举校验 / 只追加 / 拒绝计数全未动**；`wp9_dryrun`（未传 `--log-file` 的一次）与 `wp9_survive3`（走默认路径）验证默认出口照常工作。
- 回归统一由串行驱动 `project/qa/tools/run_regress_data_sep.ps1` 跑（每项 `--evidence=<Base>/<name>` + `--log-file=<ev>/framework_log.jsonl`，跑前删旧 log，结果行写 `<Base>/_regress_result.txt`）。
- **并发验收**（证据 `project/qa/gates/S0_DATA_SEP_20261223/concurrency/`）：同时 `Start-Process` 两个进程：
  - `wp6_fallback_test` → `exit=0 :: == WP6 FALLBACK/EVENT TEST: PASS（PASS 148 / FAIL 0）==`，`framework_log.jsonl` 105 行；
  - `wp9_batch3_test` → `exit=0 :: == WP9 BATCH3 TEST: PASS 79 / FAIL 0 ==`，`framework_log.jsonl` 293 行；
  - wall 137 497 ms；`_concurrency_result.txt` 一行一条；两进程 err 0 B。
  - （对照：此前共享 `project/logs/framework_log/*.jsonl` 时 `wp9_batch3_test` 被 `wp6_fallback_test` 的 `model_call` 行污染成 78/1。）

## 7. 缺键回退清单（`data_separation_test §5` → `regress/data_separation_test/missing_key_fallback.json`，共 25 条）

| 缺键 | 回退 | 位置 |
| --- | --- | --- |
| `s0_status.json::movement.player_px_s` | 110 | `GameTables.movement_px_s("player")` |
| `…movement.partner_px_s` | 110 | `…movement_px_s("partner")` |
| `…movement.threat_px_s` | 60.8 | `…movement_px_s("threat")` |
| `s0_partner.json::partner.executor_constants.FEED_MS` | 1500 | `feed_ms()` |
| `…HOLD_WAIT_MS` | 300 | `hold_wait_ms()` |
| `…HOME_STOP_PX` | 24 | `home_stop_px()`（runner & partner） |
| `…KEEP_M.feed / .work / .attack` | 1.2 / 1.4 / 1.6 | `keep_m(role)`（player·feed / node·work / threat·attack） |
| `s0_partner.json::partner.feed_food_id` | "berry" | `feed_food_id()` |
| `s0_resource_nodes.json::pickup_radius_m` | 2.0 | `pickup_radius_m()`（runner & input_map 同源） |
| `s0_world.json::placement.outline_grid` | 1×1 格 → 16 px | `placement_half_px()` |
| `s0_items.json::bag.bag_slots` | 12 | `bag_slots()` |
| `s0_partner.json::partner.follow_keep_m` | 2.5 | `partner_follow_keep_m()`（已有） |
| `s0_partner.json::partner.chase_max_m` | 8.0 | `partner_chase_max_m()`（已有） |
| `s0_status.json::temp.frostbite_below_c` | 35.0 | `frostbite_below_c()`（已有） |
| `s0_exec_rules.json::macro.breaker_ms` | 5000 | `exec_rule_int("macro", …)` |
| `…macro.no_progress_limit` | 3 | 同上 |
| `…macro.block_ms` | 2000 | 同上 |
| `…macro.detour_ms` | 600 | 同上 |
| `…macro.max_attacks` | 20 | 同上 |
| `…threat.strike_grace_m` | 0.6 | `exec_rule("threat", …)` |
| `…tolerance.arrive_eps_px` | 4.0 | `exec_rule("tolerance", …)` |
| `…tolerance.progress_eps_px` | 3.0 | 同上 |
| `…tolerance.detour_px` | 96.0 | 同上 |

- 行为：缺文件/缺键 → `push_warning("GameTables 缺字段（工程侧回退，不改 GLM 表）：…")` + 追加 `GameTables.missing_keys`；**`load_errors` 不计**（`s0_exec_rules.json` / `s0_resource_nodes.json` / `s0_world.json` 为 `_read_json_opt`，缺文件 → `{}`；只有 4 张 GLM 必读表 `s0_status/s0_partner/s0_threat/s0_items` 缺失/坏 JSON 才计 `load_errors`）→ 保住 wp6_5 等只拷 4 张 GLM 表的 tmp config 目录仍可用。

## 8. 测试重校表（改口径不删断言；逐项列）

| 文件 | 改了什么 | 原值 → 新值 | 理由 |
| --- | --- | --- | --- |
| `tests/wp0_smoke.gd` L91 | WASD 四向单键 300 ms 判定 | `delta.dot(dir) > 40.0` → `> 18.0 and < 48.0`（并加注释） | 110 px/s × 0.3 s ≈ 33 px；上限 48 排除旧 220 px/s（66 px） |
| `tests/wp0_smoke.gd` L103 | W+D 斜向 300 ms | `dd.x>30 and dd.y<-30` → `12 < dd.x < 40 and -40 < dd.y < -12` | 斜向每轴 ≈ 110×0.3/√2 ≈ 23 px |
| `tests/wp0_smoke.gd` L124 | 搭子跟随等待上限 | `for i in 240` → `for i in 420` 物理帧 | 520 px 路程（keep 2.5 m=80 px）在 110 px/s 下需 ≈4.0 s=240 帧（原 200 px/s 只需 132 帧）；4.0 s 上限无余量（实测 4009 ms 时 d1=87.7 px 停不下），改 420 帧（7 s） |
| `tests/wp0_smoke.gd` L129/134 | 跟随停靠判据 | `PartnerEntity.KEEP_PX` → `GameTables.get_shared().partner_follow_keep_m() * EntityAPI.PX_PER_M`（2 处） | `KEEP_PX` 常量已删（改 `partner.keep_px()`），断言语义不变（80 px + 2/3 px 容差） |
| `tests/wp1_input_test.gd` L421/427/437 | WASD 四键 250 ms 判定 | D：`> x0+30` → `x0+18 < x < x0+40`；W：`< y0-30` → `y0-40 < y < y0-18`；S：`> y1+30` → `y1+18 < y < y1+40`；A 保留 `< x0+30`（仅改文案） | 110 px/s × 0.25 s ≈ 27.5 px（实测 29.3）；上限排除旧速（55 px） |
| `tests/wp5_macro_test.gd` L569 | C2 熔断路程耗时计算 | `PartnerEntity.SPEED` → `GameTables.get_shared().movement_px_s("partner")` | 常量已删；路程耗时随表（5.58 s → ≈10.5 s，仍 > 5 s 熔断 → 断言仍成立，105/0） |
| `tests/wp9_batch3_test.gd` L741-742 | keep 2.5 m 断言读常量 | `float(partner.KEEP_PX)` → `float(partner.keep_px())`（2 处） | 常量已删；断言值不变（80 px） |
| 其它 11 个脚本（wp4_gate 40 / wp6_fallback 148 / wp6_5 96 / wp7 43 / wp8 155 / wp9a_art 57 / wp9_batch1 54 / wp9_batch2 78 / wp9_batch3 79） | **零改动**即全过 | — | 等待窗口/精确到 px 的断言在新速下仍成立 |

> 断言数无增减：wp0 26、wp1 92、wp4 40、wp5 105、wp6 148、wp6_5 96、wp7 43、wp8 155、wp9a 57、wp9_batch1 54、wp9_batch2 78、wp9_batch3 79（与基线一致）。

## 9. 全回归 10 项实数字（串行驱动 `run_regress_data_sep.ps1 -Extra`，HEAD `fe94303` + 工作区改动；结果文件 `project/qa/gates/S0_DATA_SEP_20261223/regress/_regress_result.txt`）

| # | 项 | 结果 | ms | 证据目录 |
| --- | --- | --- | --- | --- |
| 1 | wp0_smoke | PASS 26 / FAIL 0 | 13537 | `regress/wp0_smoke/` |
| 2 | wp1_input_test | PASS 92 / FAIL 0 | 10516 | `regress/wp1_input_test/` |
| 3 | wp4_gate_test | PASS 40 / FAIL 0 | 4313 | `regress/wp4_gate_test/` |
| 4 | wp5_macro_test | PASS 105 / FAIL 0 | 49187 | `regress/wp5_macro_test/` |
| 5 | wp6_fallback_test | PASS 148 / FAIL 0 | 136559 | `regress/wp6_fallback_test/` |
| 6 | wp6_5_ai_ops_test | PASS 96 / FAIL 0 | 32112 | `regress/wp6_5_ai_ops_test/` |
| 7 | wp7_direct_test | PASS 43 / FAIL 0 | 166459 | `regress/wp7_direct_test/` |
| 8 | wp8_aliveness_test | PASS 155 / FAIL 0 | 3309 | `regress/wp8_aliveness_test/` |
| 9 | wp9a_art_test | PASS 57 / FAIL 0 | 5812（修 token 后复跑） | `regress/wp9a_art_test/` |
| 10 | **data_separation_test**（新） | PASS 55 / FAIL 0 | 14141 | `regress/data_separation_test/`（含 `speed_proof.json` / `missing_key_fallback.json` / `gate_summary.json`） |
| 附 | wp9_batch1_test | PASS 54 / FAIL 0 | 28319 | `regress/wp9_batch1_test/` |
| 附 | wp9_batch2_test | PASS 78 / FAIL 0 | 41351 | `regress/wp9_batch2_test/` |
| 附 | wp9_batch3_test | PASS 79 / FAIL 0 | 43744 | `regress/wp9_batch3_test/` |

- 说明：首轮 `-Extra` 整跑时 `wp9a_art_test` 56/1（原因与修正见 §5.3 附带修正），修后以 `-Tests @('wp9a_art_test','data_separation_test')` 复跑均 0 FAIL，`_regress_result.txt` 已更新为 0 FAIL 行；其余 11 项均为首轮实数字未重跑。`data_separation_test` 的 `err.log`（10984 B）为 §5 缺键回退用例故意触发的 `push_warning` 文本，不是错误。
- 每项证据目录含 `out.log` / `err.log` / `framework_log.jsonl`（经 `--log-file` 独立）。

## 10. `wp9_survive3` / `wp9_dryrun` 新速重跑

### 10.1 `wp9_survive3`（窗口模式，**不传 `--log-file` → 走默认日志出口**，验证正式默认路径不变）

- 命令：`Godot_v4.8-stable_win64_console.exe --path project/godot --script res://tests/wp9_survive3.gd -- --evidence=project/qa/gates/S0_DATA_SEP_20261223/wp9_survive3`
- 结果：**`== WP9 SURVIVE3: PASS 3/3 ==`**，exit 0，err 0 B，证据 `wp9_survive3/`（`wp9_survive3.json` + 12 张截图 `wp9_survive3_run{1,2,3}_{01_open,02_craft_panel,03_night_torch,04_dawn_day2}.png` + `out.log`）
- 3 档逐数（`time_scale=4.0`，真键鼠通道；脚本零改动，新速 110 px/s 下直接通过）：
  - run1：`survived=true hp=100.0 temp=35.90 day=2 wall=122162 ms game_t=483.37`，min_temp 35.7、min_hp 100
  - run2：`survived=true hp=100.0 temp=35.90 day=2 wall=121695 ms game_t=483.35`，min_temp 35.7、min_hp 100
  - run3：`survived=true hp=100.0 temp=35.90 day=2 wall=121765 ms game_t=483.34`，min_temp 35.7、min_hp 100
  - 夜段（run3）：`night_torch` 截图 time_s=310.2，alpha=0.52，火把暖光 radius=96 px，temp=37.40 hp=100，HUD「第 1 天 · 夜晚」→ 天亮「第 2 天 · 白昼」
- 默认日志出口验证：本次运行未带 `--log-file`，`project/logs/framework_log/2026-12-23.jsonl` 在运行期间持续追加（LastWriteTime 2:00:54，1 114 819 B）→ **正式默认路径未变**。

### 10.2 `wp9_dryrun`（15 分钟真实时钟 1:1，`--with-status-tick`，不接 LLM；`--log-file=<ev>/framework_log.jsonl`）

- 命令：`Godot_v4.8-stable_win64_console.exe --path project/godot --script res://tests/wp9_dryrun.gd -- "--evidence=project/qa/gates/S0_DATA_SEP_20261223/wp9_dryrun" "--with-status-tick" "--log-file=<ev>\framework_log.jsonl" > out.log 2> err.log`
- 结果：**exit 0，`== WP9 DRY-RUN DONE ==  wall=905.0 s  steps=33 ok=33 fail=0  shots=7  hurt=1 threat_touch=1 nightfall=2  log_bad=0  ack=35 all<=200ms=true`**；err.log 0 B；证据 `wp9_dryrun/`（`wp9_dryrun_summary.json` + `wp9_dryrun_steps.json` + `wp9_dryrun_heartbeats.json` + `framework_log.jsonl` 75 行 + 7 张截图 `wp9_dryrun_{01_open,02_bag,03_craft_panel,05_night_torch_glow,06_threat_windup,07_death_panel,08_day2}.png` + `out.log`）。脚本零改动，新速 110 px/s 下直接通过。
- verdict 10 项全 true：`duration_ge_min`、`steps_failed_0`、`shots_ge_6`、`nightfall_ge_1`（2 次）、`event_end_new_reason`、`hurt_ge_1`、`threat_touch_ge_1`、`reactions_all_le_200`、`framework_log_valid`、`no_llm`。
- 关卡逐段：STEP 2–6 采集/拾取全 ok（walk 29.1 / 28.3 / 26.8 / 21.4 / 21.6 px，WASD 实测位移较旧速约减半、动作仍达成）；STEP 7 合成火把（961 ms）；STEP 9 吃孢果 1.5 s（`eat_state.seconds=1.5` 读表）；STEP 10–13 G/Q/F 指令；STEP 14 nightfall ×2（`end_reasons = daylight_landed / home_3m`，首轮 60 s 到期后；另含 preempted_by:threat_touch、threat_released、bubble_expired 全量 5 种结束原因见 summary `event_end_reasons`）；STEP 16–17 入夜 alpha 0.52 + 火把暖光 96 px；STEP 18–21 腐犬索敌→前摇 0.733 s（`windup_s_cfg=0.6`，读 `strike_grace_m`）→咬中 hp 100→92→`threat_touch` 1 次→反杀；STEP 22–25 夜冻 temp 35.00→33.90→33.00、hp→30（`hp_low` 1 次）；STEP 26–27 死亡 `cause=cold`（无墓碑：背包每格 ≤2，软核规则）→ 3.0 s 复活回营地（80/80/100/36.5）；STEP 28–33 第 2 天（`day_index=2`，HUD「第 2 天 · 白昼」）采集/轮盘/吹哨全 ok。
- 终帧（t=904.17 s，day 2 夜晚）：hp 43.82 / hunger 70.21 / stamina 100.0 / temp 33.0，`lit_campfires=0`，`torch_held=false`，player=(459.6, 557.1)，partner macro=`M_FOLLOW`。
- 日志隔离：`--log-file` 指向 `wp9_dryrun/framework_log.jsonl`；`framework_log` 校验 `lines_before=1 → new_rows=74`、`bad_rows=0`、`rejected_delta=0`，evt 计数 action 35 / input 34 / hp_low 1 / hurt 1 / nightfall 2 / threat_touch 1。
- 反应时：`input_ack` n=35，`max_react_ms=1`，`over_200ms=0`，`no_reaction=0`，`reactions_n=12`（verdicts：new 10 / refresh 4 / supersede 18 / path_bubble 3）。

## 11. 文件 diff / commit

### 11.1 改动文件（相对 HEAD `fe94303`；`git diff --cached --name-only` 已核对）

**修改（16 个，+362 / −98）**

| 文件 | +/− | 内容 |
| --- | --- | --- |
| `project/godot/systems/game_tables.gd` | +153 / −0 | `ENGINE_FILES` + `_read_json_opt` + 新 API（`movement_px_s` / `exec_const_*` / `exec_rule*` / `pickup_radius_m` / `placement_half_px` / `bag_slots` / `feed_food_id` / `keep_m`）+ `snapshot()` 扩展 |
| `project/godot/systems/macro_runner.gd` | +97 / −44 | 14 个 const → 读表存取器；执行链全改走存取器（A 类 + B 类） |
| `project/godot/entities/partner.gd` | +27 / −11 | `SPEED`/`KEEP_PX` 删除 → `speed_px_s/keep_px/keep_m_px/home_stop_px`；`_stop_px` 缺省 -1 → 读表；点地/轮盘接表 |
| `project/godot/systems/log_writer.gd` | +30 / −5 | 步骤 5：`--log-file=` / `--log-dir=`（`apply_user_args` / `user_arg` / `fixed_file`），默认路径不变，11 字段未动 |
| `project/godot/systems/input_map.gd` | +9 / −6 | `PICKUP_RANGE_M` → `pickup_range_m()`（4 处）；`eat_sec` 占位读表 |
| `project/godot/systems/threat_ai.gd` | +8 / −3 | `STRIKE_GRACE_M` → `strike_grace_m()`；`_speed_px()` → `movement_px_s("threat")` |
| `project/godot/entities/player.gd` | +7 / −4 | `SPEED` 删除 → `speed_px_s()`（2 处） |
| `project/godot/ui/hud.gd` | +7 / −4 | `TEMP_FLASH_BELOW` → `temp_flash_below()`（2 处） |
| `project/godot/tests/wp0_smoke.gd` | +6 / −5 | 测试重校 4 处（§8） |
| `project/godot/systems/world.gd` | +4 / −2 | `PLACE_HALF_PX` → `place_half_px()` |
| `project/godot/tests/wp1_input_test.gd` | +4 / −4 | 测试重校（§8） |
| `project/godot/tests/wp9_batch3_test.gd` | +2 / −2 | `partner.KEEP_PX` → `partner.keep_px()` |
| `project/godot/systems/ai_ops.gd` | +3 / −1 | `PartnerEntity.SPEED` → `movement_px_s("partner")` |
| `project/godot/ui/night_overlay.gd` | +3 / −4 | `PX_PER_M` 删除 → `EntityAPI.PX_PER_M`（2 处） |
| `project/godot/bridge/model_gateway.gd` | +1 / −2 | `DEFAULT_BAG_CAP` → `bag_slots()` |
| `project/godot/tests/wp5_macro_test.gd` | +1 / −1 | `PartnerEntity.SPEED` → `movement_px_s("partner")` |

**新增**

| 文件 | 内容 |
| --- | --- |
| `project/config/s0_exec_rules.json` | B 类工程自持规则表（status `dev_default_pending_glm`，11 条 value+`_source`，2 297 B） |
| `project/config/hardcode_whitelist.json` | 白名单 801 条（class enum + stats，177 495 B，5673 行） |
| `project/godot/tests/data_separation_test.gd`（+ `.uid` 若随笔生成） | 新门禁 + 读表随动 + SPEED 实证（740 行，55 断言） |
| `project/qa/tools/scan_hardcode.py` | 离线重扫器（168 行；门禁同口径） |
| `project/qa/tools/build_data_sep_whitelist.py` | `rescan.json` + `hardcode_whitelist.json` 生成器（229 行） |
| `project/qa/tools/run_regress_data_sep.ps1` | 串行回归驱动（47 行；10 项 + `-Extra` 追加 wp9_batch1/2/3） |
| `project/qa/gates/S0_DATA_SEP_20261223/**` | 证据（`rescan.json`、`regress/` 13 项、`concurrency/`、`gate_fail_probe/`、`wp9_survive3/`、`wp9_dryrun/`、`_regress_result.txt`、`_regress_driver.log`） |
| `handoff/s0_dev_receipt_data_sep.md` | 本回执 |

**明确未动**（按纪律）：`project/config/s1_mood.json`、`project/config/s1_buildings.json`（GLM 未提交件）、`art/raw/**`、`handoff/art_*`、`contracts/art_*`、`project/qa/gates/S0_WP*_reviewer/`、`project/qa/gates/S0_WP9_20261222/regress_final/`（外部复核进程写入的 M/未跟踪文件，未 add 未提交）、`project/godot/tests/wp5_macro_test.gd.uid`、MAP1、WP10、旧 `S0_WP4…WP8` 目录。

### 11.2 commit

- `refactor(data-sep): …`（单 commit，149 files / +91332 −98；初版 `f8c6455`，回执 commit 说明回填后 amend，最终 hash 见 `git log -1`；`git add` 仅显式列上表路径；`git diff --cached --name-only` 输出与上表一致，无 GLM 未提交件 / art / 旧 WP9 / WP*_reviewer）。

## 12. 待 GLM 追认 / 遗留

### 12.1 待 GLM 追认

1. **`s0_exec_rules.json` 全部 11 条**（`status: dev_default_pending_glm`）：`macro.breaker_ms 5000 / no_progress_limit 3 / block_ms 2000 / detour_ms 600 / max_attacks 20`、`threat.strike_grace_m 0.6`、`tolerance.arrive_eps_px 4 / progress_eps_px 3 / detour_px 96`（容差选「进表」）。均为 2026-12-23 前代码常量现值（只搬迁不改值）。追认后可并入 GLM 表（代码只改 `GameTables.ENGINE_FILES` / `exec_rule` 读点）。
2. **同值/近义字面量残留（开工令未列，按白名单 tolerance / engine 缺键回退登记，未改值）**——建议 GLM 裁「是否收口进表」：
   - `partner.gd::apply_wheel_choice` M_RETURN 回营停靠 **28.0 px**（与 `executor_constants.HOME_STOP_PX 24` 两套口径并存）；
   - `partner.gd::direct_move_to` 默认停靠 12.0 px；`_physics_process` 停靠滞回 2.0 px、游玩区边界内缩 16.0 px；
   - `macro_runner.gd::_start_detour` 借道停靠 12.0 px + 侧向向量配比 0.85 / 0.5；
   - `world.gd::campfire_place_radius_m()` 8.0 m（与 `s0_world.json::placement.legal_rule` 文案「≤ 8 m」同值，未字段化）；`world.apply_attack` 缺省 30.0（调用方显式传 `partner_attack_damage()`）；
   - `threat_ai.gd::_aggro_px` 6.0 / 4.0 回退（表值同）、`_reach_px` touch 1.2 回退、`return` 到家判定 4.0 px；
   - `ai_ops.gd::plan_best` ETA 估算里的 1.2 / 1.6 / 24.0 / 1500 / 900 等（表里已有同值字段，属估算启发式）；
   - `player.gd::MARGIN 18.0`（与 `entity_api.clamp_to_play_area` 的 18.0 重复）。
3. **`s0_status.json::movement`**：GLM 57 已裁 110 / 110 / 60.8；本单只读消费，未改表。

### 12.2 遗留 / 备注

- `systems/aliveness.gd` 48 条白名单 class=`s1_deferred`（S1 活性系统，S0 不启用；S1 再收口）。
- 白名单是「改码后扫描全量快照」（801 条），新加任何字面量都需复扫重生成（`build_data_sep_whitelist.py`）；门禁有 files/hits 同口径对账断言，漂移会 FAIL。
- `data_separation_test` 的 `err.log`（10 984 B）是缺键回退用例故意触发的 `push_warning`（25 条），非错误。
- 首轮 `-Extra` 整跑 `wp9a_art_test` 56/1 系本单新测试文案含旧数据目录 token 字面量所致（非产品缺陷），已改为 `"src" + "/data"` 拼接并复跑 57/0（§5.3）。
- `.uid`：`data_separation_test.gd` 运行期未生成 `.gd.uid`（headless `--script` 不产 uid；若后续编辑器导入生成请随新文件入库）。
- 外部复核进程在 `project/qa/gates/S0_WP9_20261222/regress_final/` 的写入未触碰、未提交。

### 12.3 §7' 关键真实数字（无占位符）

- 重扫（HEAD）：37 文件 / **1056** 命中 / 509 distinct(file,literal)；A 23、B 8（+1 未入扫描口径）、C 1025（engine 527 / presentation 251 / ui 169 / s1_deferred 52 / tolerance 26）。
- 改码后：37 文件 / **1052** 命中 / **801** 白名单条目（engine 425 / presentation 184 / ui 126 / s1_deferred 48 / tolerance 18）；未入册 0；白名单失效 0；A/B 入册 0。
- SPEED 实证：玩家 **110.00 px/s**（Δx 220.00 px / 2.00 s）、搭子 **110.00 px/s**（Δx 110.00 px / 1.00 s）、腐犬 **60.78 px/s**（31.46 px / 0.518 s，err 0.03%）、比值 1.81。
- `data_separation_test`：**PASS 55 / FAIL 0**（14 141 ms）。
- 全回归 10 项：wp0 26/0、wp1 92/0、wp4 40/0、wp5 105/0、wp6 148/0、wp6_5 96/0、wp7 43/0、wp8 155/0、wp9a 57/0、data_sep 55/0；附 wp9_batch1 54/0、batch2 78/0、batch3 79/0。
- 并发：wp6 148/0 + wp9_batch3 79/0，日志 105 行 / 293 行，wall 137 497 ms。
- 缺键回退：25 条，`load_errors=0`。
- `wp9_survive3`：3/3（wall 122162 / 121695 / 121765 ms，hp 100，min_temp 35.7，day 2）。
- `wp9_dryrun`：PASS（wall 905.0 s / 905032 ms，steps 33/33 ok、fail 0，shots 7，verdict 10/10，hurt 1、threat_touch 1、nightfall 2，ack 35 条 max 1 ms（≤200 ms），framework_log 新增 74 行 / bad_rows 0 / rejected_delta 0，终帧 day 2 t=904.17 s hp 43.82 temp 33.0）。

## 13. 复跑命令（PowerShell）

```powershell
# 全回归 10 项 + WP9 批 1/2/3（串行；证据落 S0_DATA_SEP_20261223\regress\<name>，日志 --log-file 独立）
& 'D:\GameDev\project\ashland\project\qa\tools\run_regress_data_sep.ps1' -Extra
# 单项
& 'D:\GameDev\project\ashland\project\qa\tools\run_regress_data_sep.ps1' -Tests @('data_separation_test')
# 重扫 + 重生成白名单（离线，只读扫描/写 rescan 与 whitelist）
python project\qa\tools\scan_hardcode.py project\godot after.json
python project\qa\tools\build_data_sep_whitelist.py head.json project\qa\gates\S0_DATA_SEP_20261223\rescan.json
```
（`scan_hardcode.py` 原始 HEAD 扫描为临时文件；`rescan.json` 已含全部明细，无需重跑即可复核。）