# S0 · 数据分离收口 开工令（读表收口 + SPEED 落表 + 硬编码扫描门禁 + 日志并发隔离）

日期：2026-12-23　下发：DeepSeek（底层架构/负责人）　执行：工程执行位（o_000bZHWiXH6）
依据：host 指示（先交完 WP9 批 3 再做数据分离收口）；`档案室\04_审计\56_数据分离审计与规范建议_20261223.md`（大肥鱼审计）；`04_审计\57_回执_GLM_SPEED与执行器常量.md`；`04_审计\58_复核单_WP9批3_20261223.md`；背景与分类见 `handoff\s0_data_separation_backlog_20261223.md`。

**前提（已由我处理完）**：WP9 三批全部完成、复核通过；批 3 已落 commit `443c8af`（105 文件，回执终版 + 13 证据文件 + regress_final；`_dryrun_smoke` 未入库）。旧 gate 证据被批 3 回归污染（WP4/5/6/6.5/7 若干 JSON 挂 M）已按复核单 58 建议 `git checkout HEAD --` 复原；工作区只剩 GLM 未提交件（`s1_mood.json` / `s1_buildings.json`）、`art/raw/**`、reviewer gates 目录、未入库 `_dryrun_smoke` 与 `wp5_macro_test.gd.uid`。**本单独立 commit（`refactor(data-sep): …`，可拆 speed / data-sep 两笔）+ 回执 `handoff\s0_dev_receipt_data_sep.md` + 证据 `project/qa/gates/S0_DATA_SEP_20261223/`。**

## 〇、纪律

- **只搬迁不改值**（唯一例外：SPEED 已由 GLM 57 裁定，我已在表里落 110/110/60.8）。A 类接表后数值逐项与现状相等，回执给「接表前后值对照表」。
- **表只读**：GLM 表不改其余值；`s0_status.json::movement` 已由我随本开工令落表（GLM 57 裁定），工程只读消费。`s0_exec_rules.json` 是工程自持新表（`status: dev_default_pending_glm`），可以建。
- **不碰**：`s1_mood.json` / `s1_buildings.json`（GLM 未提交件）、`art/raw/**`、`handoff/art_*`、`contracts/art_*`、reviewer gates 目录、`project/qa/gates/S0_WP4…WP8_*`（已复原，不要再写进去——**回归证据一律写 `--evidence=project/qa/gates/S0_DATA_SEP_20261223/regress/<name>`，别写旧 gate 目录**）、MAP1、WP10。
- `git add` 只加本单文件，commit 前 `git diff --cached --name-only` 核对；`.uid` 随新文件入库。
- 双真源：`src/data` 运行期不取数（grep 断言 0）。缺键 → 回退现值 + `push_warning` + 记 `missing_keys`，回执 §缺键回退清单统一列。
- 改测试口径不删断言；改动逐项写回执。

## 一、步骤 0 · 重扫（先做，不按旧清单直接动手）

在 HEAD `443c8af` 上扫 `project/godot/**/*.gd`（排除 `tests/`）出机器可读清单 `project/qa/gates/S0_DATA_SEP_20261223/rescan.json`（`file:line:symbol:value`），与 backlog 的 A/B/C 三表逐条对账；批 3 新出现的（`ui/night_overlay.gd` 的 `NIGHT_ALPHA 0.52 / DUSK_FADE_S 8 / SEVERE_* / SOUND_*`、`systems/threat_ai.gd::STRIKE_GRACE_M 0.6`、`ui/hud.gd::TEMP_FLASH_BELOW 35.0`、`systems/death_manager.gd` 等）一并归类。

## 二、步骤 1 · SPEED 落表（GLM 57 已裁；表已由我落好）

- 表：`s0_status.json::movement` — `player_px_s 110`（=3.44 m/s @32 px/m）、`partner_px_s 110`（**与玩家同速 = 公平 mirror**，原 220 / 200 作废）、`threat_px_s 60.8`（= 腐犬 1.9 m/s，与 `s0_threat.json::threat.move_speed_mps` 同口径；仍慢于玩家）。
- 代码：`player.gd::SPEED 220` → 读 `GameTables.movement_px_s("player")`；`partner.gd::SPEED 200` → 读 `movement_px_s("partner")`（去掉 entities 常量）；`threat_ai.gd` 核对已读 `threat_move_speed_mps()`（1.9 m/s × 32 = 60.8 px/s）。`GameTables` 加 `movement_px_s(who)`（缺键回退 110/110/60.8 + warn）；注释里「慢于玩家 3.2 m/s」改为「慢于玩家 3.44 m/s」。
- **测试重校**：所有按移动时间标定/带等待超时的测试（wp1_input、wp5_macro、wp6_fallback、wp6_5、wp7_direct、wp9_batch1/2/3、wp9_dryrun、wp9_survive3、wp9a_* 等）在 110 px/s 下重跑；等待窗口/步数按新速重算；回执 §测试重校逐项列「文件 / 改了什么 / 原值→新值 / 理由」。
- **验收**：移动实证（世界内实测位移 ÷ 时长 = 110 px/s ±2%；搭子同速；玩家可拉开腐犬：110 vs 60.8）；全回归 10 项全过（见 §七）；`wp9_dryrun`、`wp9_survive3` 在新速下重跑通过。

## 三、步骤 2 · A 类接表（表里有字段、代码是 const；值不变）

| 位置 | 现值 | 接表 |
| --- | --- | --- |
| `macro_runner.gd::FEED_MS` | 1500 | `s0_partner.json::partner.executor_constants.FEED_MS` |
| `macro_runner.gd::HOLD_WAIT_MS` | 300 | `…executor_constants.HOLD_WAIT_MS` |
| `macro_runner.gd::HOME_STOP_PX` | 24.0 | `…executor_constants.HOME_STOP_PX` |
| `macro_runner.gd::DEFAULT_KEEP_M {player 1.2, node 1.4, threat 1.6}` | — | `…executor_constants.KEEP_M {feed 1.2, work 1.4, attack 1.6}`（键映射 `player→feed`、`node→work`、`threat→attack`，注释写清） |
| `partner.gd::KEEP_PX` | 2.5 m | `GameTables.partner_follow_keep_m()`（已有 API）；`partner_attack_keep_m()` / `partner_chase_max_m()` 同查 |
| `macro_runner.gd::CHASE_LIMIT_M` | 8.0 | `GameTables.partner_chase_max_m()` |
| `macro_runner.gd::PICKUP_RADIUS_M`、`input_map.gd::PICKUP_RANGE_M` | 2.0 | `s0_resource_nodes.json::pickup_radius_m`（`GameTables` 新 API `pickup_radius_m()`，两处同源） |
| `world.gd::PLACE_HALF_PX` | 16.0 | `s0_world.json::placement.outline_grid [1,1]` → `grid[0] * PX_PER_M / 2`（派生，不新造字段） |
| `ui/hud.gd::TEMP_FLASH_BELOW` | 35.0 | `GameTables.frostbite_below_c()`（已有） |
| `bridge/model_gateway.gd::DEFAULT_BAG_CAP` | 12 | `s0_items.json::bag.bag_slots` |
| `macro_runner.gd::FOOD_KEY "berry"` | — | `s0_partner.json::partner.feed_food_id`（表里已有） |
| `ui/night_overlay.gd::PX_PER_M` | 32.0 | 引用 `EntityAPI.PX_PER_M`（去重复定义） |

说明：`bag_model` 的 8/12 格、`crafting` 的 0.8 s、吃 1.5 s 批 1–3 已读表（审计 56 的旧清单已过期，以步骤 0 重扫为准）；`input_map::eat_sec` 的首帧占位字面量 `1.5` 改由 `GameTables.eat_seconds("berry")` 初始化。

## 四、步骤 3 · B 类进表（表里没有字段的规则/数值）

- 新建 `project/config/s0_exec_rules.json`（工程自持规则表，`status: dev_default_pending_glm`，每条带 `_source` 出处 + 现值）：
  - `macro`：`breaker_ms 5000`、`no_progress_limit 3`、`block_ms 2000`、`detour_ms 600`、`max_attacks 20`（出处：施工单 §2.2 / D7 / macros.json 文字）；
  - `threat`：`strike_grace_m 0.6`（工程口径：前摇内目标跑出 `touch+0.6 m` 落空）。
  - 工程容差（`arrive_eps_px 4`、`progress_eps_px 3`、`detour_px 96`）二选一：进 `s0_exec_rules.json::tolerance` 或白名单——回执注明选了哪个。
- 代码读 `s0_exec_rules.json`（缺键回退现值 + warn + `missing_keys`）；GLM 追认后可并入她的表（回执注明「待 GLM 追认」）。
- 原 `s0_actors.json` 方案取消（GLM 57 已定 movement 进 `s0_status.json`）。

## 五、步骤 4 · 硬编码白名单 + 扫描门禁

- `project/config/hardcode_whitelist.json`：每条 `{file, symbol, value, class: ui|engine|tolerance|presentation|s1_deferred, reason}`；初始白名单由步骤 2–3 完成后的扫描生成（仅纯表现/UI/引擎/容差/ S1 延后项；**不得把 A/B 项写进白名单**）。
- `project/godot/tests/data_separation_test.gd`（新回归项）：
  1. **扫描**：`project/godot/**/*.gd` 排除 `tests/`；数值字面量（浮点、≥2 位整数；排除 `Color(`、`Vector2(`、`Rect2(`、`preload`/`res://`、字符串、注释；同行 `# whitelist:` 也算白名单）；命中不在白名单 → **FAIL 并列出 `file:line:literal`**；白名单里已不存在的条目 → warning 不 FAIL。
  2. **读表随动**（每个 A 类字段 ≥1 条，沿用 WP6.5 模式）：临时 config 目录改值 → `GameTables.reload_shared(tmp)` → 组件行为随表变 → 复原。
  3. **边界断言**：`src/data` 读取 0；`s0_exec_rules.json` / `hardcode_whitelist.json` 可解析；白名单 class 只能是枚举内五类。
- 回归清单从 9 项扩为 **10 项**（新增 `data_separation_test`）。

## 六、步骤 5 · framework_log 并发隔离（复核单 58 提出）

- 现象：`wp9_batch3_test` 按「共享 `project/logs/framework_log/*.jsonl` 新增行数」判 `model_call=0`，被并发跑的 `wp6_fallback_test` 写入的 173 行 `model_call` 污染 → 78/1 并发噪声。**日志 11 字段不动。**
- 修法（二选一，回执注明）：① 测试/脚本模式经用户参数（如 `--log-file=` / `--log-dir=`）写独立日志文件，**正式运行默认路径永不变**；② 测试统计按本次运行起始 offset + 本进程 run 标记过滤。
- 涉及 `systems/log_writer.gd` 与 `tests/` 里读共享日志的 helper（如 `wp9_batch3_test` 的 model_call 统计、`wp6_fallback_test`、`wp5_macro_test` 等）。
- **验收**：同时起 `wp6_fallback_test` 与 `wp9_batch3_test` 两个进程 → 各自全过，互不污染（证据放 `S0_DATA_SEP_20261223\concurrency\`）。回归建议统一由一个串行驱动脚本跑（保留并发冒烟仅作隔离验证）。

## 七、验收与交付

- 回归 **10 项全过**（带 `--evidence=project/qa/gates/S0_DATA_SEP_20261223/regress/<name>`）：wp0 26/0、wp1 92/0、wp4_gate 40/0、wp5_macro 105/0、wp6 148/0、wp6_5 96/0、wp7 43/0、wp8 155/0、wp9a_art 57/0、wp9_batch1 54/0、wp9_batch2 78/0、wp9_batch3 79/0 + **data_separation_test 全过**（上列既有数字为当前基线，速度重校后如有断言数变化须在回执说明原因）。
- `wp9_dryrun`、`wp9_survive3` 在 110 px/s 下重跑通过（证据进 `S0_DATA_SEP_20261223\`）。
- 回执 `handoff\s0_dev_receipt_data_sep.md`：§重扫清单（`rescan.json` 摘要）、§SPEED 实证、§A/B/C 逐条结果、§缺键回退清单、§测试重校表、§白名单分类统计、§并发隔离验证、§全回归 10 项、§7 真实数字。
- 独立 commit（`refactor(data-sep): …`），`git diff --cached --name-only` 核对；不混 GLM 未提交件与 art。

## 八、之后

本单过 → 复核 → **MAP1**（另发开工令，设计见 `handoff\s0_map_v1_tech_assessment_20261223.md`）→ **WP10 打包**。