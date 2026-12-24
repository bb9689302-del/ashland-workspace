# S0 · 「数据分离收口」待办与口径（2026-12-23，待 WP9 批 3 交付后发开工令）

> **2026-12-23 更新（开工令已发）**：WP9 三批已全部复核通过并入库（批 3 commit `443c8af`）。GLM 回执 57 已裁 SPEED：player/partner 110 px/s（3.44 m/s，同速）、threat 60.8 px/s（1.9 m/s）；**落法改为 `s0_status.json::movement` 节点（已由我落表，原 `s0_actors.json` 方案作废）**。正式开工令见 `handoff\s0_data_sep_kickoff_20261223.md`（本文件仅作背景与分类底稿；冲突处以开工令为准）。另：复核单 58 的 `framework_log` 并发隔离已纳入开令步骤 5。
>
> 来源：`档案室\04_审计\56_数据分离审计与规范建议_20261223.md`（大肥鱼审计）+ host 指示：**先交完 WP9 批 3，再做数据分离收口（读表 + 硬编码扫描测试，UI/引擎常量白名单）**。
> 状态：**登记 + 方案，不动代码**（已转开工令 `handoff\s0_data_sep_kickoff_20261223.md`）。

## 〇、开工前先重扫（审计 56 的清单有已过期项）

审计 56 是 00:30 的只读快照；WP9 批 1–3 已顺手接掉三项（实测）：
- `bag_model.configure()` 已读 `s0_items.json::bag.hotbar_slots / bag_slots`（缺键回退 8/12）。
- `crafting.configure()` 已读 `s0_recipes.json::default_craft_seconds`（缺键回退 0.8）。
- `input_map` 吃时长已走 `GameTables.eat_seconds("berry")`（读 `s0_items.items.berry.eat_seconds`）；仅 `var eat_sec := 1.5` 首帧占位字面量还在。

**收口开工第一步 = 在批 3 最终 HEAD 上重扫全库（不按本文件或审计 56 的旧清单直接动手），以实测为准。**

## 一、重扫后仍硬的项（2026-12-23 00:50 实测，按类分）

### A 类 · 表里已有字段、代码是 const（改表不生效，必须接）

| 位置 | 现值 | 应读表 |
| --- | --- | --- |
| `macro_runner.gd::FEED_MS` | 1500 | `s0_partner.json::partner.executor_constants.FEED_MS` |
| `macro_runner.gd::HOLD_WAIT_MS` | 300 | `…executor_constants.HOLD_WAIT_MS` |
| `macro_runner.gd::HOME_STOP_PX` | 24.0 | `…executor_constants.HOME_STOP_PX` |
| `macro_runner.gd::DEFAULT_KEEP_M {player 1.2, node 1.4, threat 1.6}` | — | `…executor_constants.KEEP_M {feed 1.2, work 1.4, attack 1.6}`（键名映射写进注释；`player→feed`、`node→work`、`threat→attack`） |
| `partner.gd::SPEED` | 200.0 | 表无字段 → 见 B 类（新表 `s0_actors.json`，先落现值、标 `planner_pending`） |
| `partner.gd::KEEP_PX` | 2.5 m | `GameTables.partner_follow_keep_m()`（已有 API！）→ 改调用；`attack_keep_m`/`chase_max_m` 同查 |
| `macro_runner.gd::CHASE_LIMIT_M` | 8.0 | `GameTables.partner_chase_max_m()`（已有） |
| `macro_runner.gd::PICKUP_RADIUS_M` | 2.0 | `s0_resource_nodes.json::pickup_radius_m`（需在 GameTables 加 `pickup_radius_m()` 或读 resource 表） |
| `world.gd::PLACE_HALF_PX` | 16.0 | `s0_world.json::placement.outline_grid [1,1]` → `grid[0] * PX_PER_M / 2`（派生，不新造字段） |
| `input_map.gd::PICKUP_RANGE_M` | 2.0 | 同上 `pickup_radius_m`（与 macro 同源） |
| `hud.gd::TEMP_FLASH_BELOW` | 35.0 | `GameTables.frostbite_below_c()`（已有；冻伤闪条阈值） |
| `model_gateway.gd::DEFAULT_BAG_CAP` | 12 | `s0_items.json::bag.bag_slots`（与 BagModel 同源） |
| `macro_runner.gd::FEED_MS` 与 `s0_partner.executor_constants` 双写 | — | 只留表一处 |

### B 类 · 规则/数值，但表里现在没有字段（需进表）

| 项 | 现值 | 处理建议 | 等待 |
| --- | --- | --- | --- |
| `player.gd::SPEED` | 220.0（=6.88 m/s） | 新建 **`project/config/s0_actors.json`**（工程代拟，`status: planner_pending`）：`player.speed_px_s 220`、`partner.speed_px_s 200`；**先搬迁不改值**，代码读表 | **GLM 裁**：220 px/s vs 设计文档「~3.2 m/s」（=102 px/s）冲突一倍多；定了改表即生效 |
| `partner.gd::SPEED` | 200.0 | 同上 | 同上 |
| `macro_runner.gd` 规则常量：`BREAKER_MS 5000`、`NO_PROGRESS_LIMIT 3`、`BLOCK_MS 2000`、`DETOUR_MS 600`、`MAX_ATTACKS 20` | — | 多数在 `macros.json`/施工单 §2.2 有文字依据（被卡住 2 s、attack 0.9 s/次、不追 8 m）→ 建议新建 **`project/config/s0_exec_rules.json`**（工程自持规则表，`status: dev_default_pending_glm`，每条带 `_source` 出处）或请 GLM 收编进她的表；代码读表、缺键回退现值+warn | GLM 追认（可先按 dev 表落地，不挡） |
| `threat_ai.gd::STRIKE_GRACE_M` | 0.6 | 工程口径（前摇内目标跑出 touch+0.6 落空）→ 进 `s0_exec_rules.json::threat.strike_grace_m` 或白名单 | GLM 追认 |
| `macro_runner.gd::FOOD_KEY "berry"` | — | 读 `s0_partner.json::partner.feed_food_id`（表里已有！） | 无 |

### C 类 · 工程容差 / 表现 / UI / 引擎（进白名单，不归表）

- 工程容差：`ARRIVE_EPS_PX 4`、`PROGRESS_EPS_PX 3`、`DETOUR_PX 96`、`HOVER_TOLERANCE 12`、`player.MARGIN 18`、`PX_PER_M 32`、`schema_gate.PX_PER_M`、`night_overlay.PX_PER_M`（重复定义，可引用 `EntityAPI.PX_PER_M`）。
- UI/表现：wheel 半径/角度、hud 闪烁周期、night_overlay 的 `NIGHT_ALPHA 0.52`/`DUSK/DAWN_FADE_S 8`/`SEVERE_*`/音效频点、`jintu_art` 的 `TARGET_H/TARGET_ACTOR_H/TARGET_HOUND_W/FEET_OFF`、`jintu_actor_sprite.FPS`、`ai_ops_window.FLOW_MAX_LINES`、`ai_ops.OPS_LOG_CAP/WHISTLE_BUBBLE_MS`。
- 引擎/网络/进程：`http_client.*`、`proc_manager.*`、`model_gateway.MSG_WRAPPER_RESERVE_TOKENS`、`NEAR_THREAT_*`（上下文包规则，S1 活性再归表）、`fallback_pool.MIN_PER_SCENE/LEN_MIN/LEN_MAX`（活性系统规范，S1 归表）。
- 产物：`project/config/hardcode_whitelist.json`：每条 `{file, symbol 或 literal, value, class(ui|engine|tolerance|presentation|s1_deferred), reason}`；**新代码新增数字必须进表或进白名单**。

## 二、硬编码扫描门禁（`tests/data_separation_test.gd`，新回归项）

1. **扫描面**：`project/godot/**/*.gd` 排除 `tests/`。
2. **扫什么**：`const/vars` 初始化与语句中的数值字面量（浮点、≥2 位整数；排除 `Color(`、`Vector2(`、`Rect2(`、`preload/res://`、字符串、注释；带 `# whitelist:` 同行标注的按白名单走）。
3. **判据**：扫描结果与 `hardcode_whitelist.json` 逐条比对——**不在白名单的新字面量 → FAIL 并列出 file:line:literal**；白名单条目失效（代码里已没有）→ 只记 warning 不 FAIL（防白名单纯膨胀）。
4. **读表随动断言**（沿用 WP6.5 模式，每个 A 类字段 ≥1 条）：临时配置目录改值 → `GameTables.reload_shared(tmp)` → 组件实际行为随表变（`FEED_MS`、`HOLD_WAIT_MS`、`HOME_STOP_PX`、`KEEP_M`、`partner_follow_keep_m`、`chase_max_m`、`pickup_radius_m`、`outline_grid`、`bag_slots`、`craft_seconds`、`eat_seconds`、`frostbite_below_c`…）；改回原值复原。
5. **缺键回退**：表缺键 → 回退现值 + `push_warning` + `missing_keys`，统一列回执 §缺键回退清单（与 `GameTables` 现有做法一致，不改 GLM 表）。
6. **回归**：`wp0…wp9_batch3、wp9a_art、wp9_dryrun、wp9_survive3` 全过；新增 `data_separation_test` 记入后续回执与回归清单（回归清单从 9 项变 10 项）。

## 三、纪律与边界

- **只搬迁不改值**：A 类接表后数值与现在逐项相等（回执给「接表前后值对照表」）；B 类进新表也先落现值，经 GLM 确认后才改值（改表时 status 按规矩置 `planner_pending`）。
- 不改 GLM 表值；不引入 `.tres`（JSON 路线）；不把表现/UI/引擎常量硬塞进 GLM 玩法表。
- 独立 commit（`refactor(wp9.x): data separation …` 或按 host 命名）+ 回执 `handoff/s0_dev_receipt_data_sep.md` + 证据 `project/qa/gates/S0_DATA_SEP_20261223/`。
- 数据方案落档：`project/config/` 全表 + 本文件 + `hardcode_whitelist.json`（给 AI 协作「四步法」当规则文件用）。

## 四、给 GLM 的三问（可并行，不挡工程搬迁）

1. **玩家移速**：`player.gd` 现值 220 px/s = 6.875 m/s，与设计文档「玩家 ~3.2 m/s」（≈102 px/s）冲突一倍多——定一版（影响 64×40 m 地图「10 分钟体验」节奏与腐犬 1.9 m/s 的相对速度）。
2. **`s0_actors.json` 归属**：player/partner 移速进新表（工程代拟 `planner_pending`）还是并入她的表？
3. **执行器规则常量**（`BREAKER_MS 5000 / NO_PROGRESS_LIMIT 3 / BLOCK_MS 2000 / DETOUR_MS 600 / MAX_ATTACKS 20 / STRIKE_GRACE_M 0.6`）：收编进她的表，还是留给工程自持表 `s0_exec_rules.json`（现按 dev 表落地，不挡）。

## 五、排期（不进 WP9，批 3 复核完开）

- 步骤 1：在批 3 最终 HEAD 重扫 + 出精确清单（约 1–2 h，含把本文件 A/B/C 三表对齐实测）
- 步骤 2：A 类接表 + B 类落新表（`s0_actors.json`、`s0_exec_rules.json` 标 pending）+ 缺键回退（约 0.5–1 人日）
- 步骤 3：`hardcode_whitelist.json` + `data_separation_test.gd` 门禁 + 读表随动断言（约 0.5 人日）
- 步骤 4：全回归 + 证据 + 回执+复核（约 0.5 人日）
- 合计 **1.5–2.5 人日**；MAP1 排在其后（`handoff\s0_map_v1_tech_assessment_20261223.md`），两者不并行改 `world.gd`/`input_map.gd`。