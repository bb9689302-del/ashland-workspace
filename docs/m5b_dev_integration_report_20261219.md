# M5-B · dev 整合开工报告（P0 B1 修复 + P1 数据件 + P2 难度/存档 v3 + P3 AI 快响应与成本控制）

> 角色：dev（程序·阿码）｜日期：2026-12-19 晚｜仓库：`D:\GameDev\project\ashland`｜Godot 工程根 `src\`
> 口径：会议「整合开工」任务单 + `contracts\ai_m5b_spec.md` + `contracts\ai_m5b_data_fields_v1.md` + `handoff\planner_comm_20261219.md`
> 详细分报告：`docs\m5b_b1_report.md`（§8 P0 补记）、`docs\m5b_p3_report.md`（P3 全量）。本报告汇总 P0/P1/P2 与最终验收证据。

---

## 0. 最终验收（全部实跑，数字只取日志）

| 项 | 结果 | 证据 |
|---|---|---|
| 全量验收 `run_acceptance.ps1`（**16 步**） | **PASS**，退出码 0，`RUN_ACCEPTANCE: PASS` | `logs\acceptance_20261219_204836.log`；stderr 归档 `logs\godot_stderr_20261219_204836.log`（未过滤 ERROR/WARNING 0 条） |
| 导出 `build\ashland.exe` | 退出码 0、stderr 空；125,087,984 B；2026-12-19 20:51:14；SHA256 `4E9A11EE949F74DB6FCEB8AD9274E9EDEFDEF2672C2D9A3649842654D22895B2` | 导出命令 `--headless --path src --export-release "Windows Desktop" build\ashland.exe` |
| 冒烟 `ashland.exe --headless --quit-after 90` | **exit 0 / stderr 0 行** | `logs\smoke_20261219_2051_stdout.log`、`logs\smoke_20261219_2051_stderr.log`（stdout 含 `[ByokBridge] ByokBridge 就绪：… key=无 storage=dpapi`） |
| user:// 残留 | 无 `byok_key.dat`、无 `save_v1.json`（仅 `settings.cfg` 与既有 `acceptance_m1_result.json`） | `…\app_userdata\烬土 Ashland\` |

**16 步断言计数（日志原文）**

| # | 步骤 | 断言（失败） | # | 步骤 | 断言（失败） |
|---:|---|---|---:|---|---|
| 1 | import | exit 0 | 9 | M4 menu | 80（0） |
| 2 | acceptance_m1 | 256（0） | 10 | M4 items | 73（0） |
| 3 | acceptance_m2 | **378**（0）（原 347，+31） | 11 | M4 terrain | 109（0） |
| 4 | acceptance_m3_art | 47（0） | 12 | M5-B BRIDGE | **235**（0）（原 233，+2） |
| 5 | M3 mouse | 23（0） | 13 | M5-B DATA（新） | **118**（0） |
| 6 | M3 world | 32（0） | 14 | M5-B P2（新） | **170**（0） |
| 7 | M3 fx | 34（0） | 15 | M5-B AGENT（新） | **165**（0） |
| 8 | acceptance_m4_play | 149（0） | 16 | RULES（新，策划脚本） | **57**（0） |

合计 **1926 断言 / 0 失败**（旧基线 1383 = 1150 + 233；本轮 +31（M2）+2（Bridge）+118+170+165+57 = +543）。
stderr 行数（均属 runner 白名单预期）：step2=402（与 17:52:41 基线相同，`[Config]` 预期报错块）、step3=49（SaveSystem 坏档用例告警）、step13=18（Config 负向用例预期 `[Config]` 块）、step14=28（P2 坏档用例 SaveSystem 告警），其余 12 步 0 行。P2 步骤在 runner 中开了 `-AllowSaveWarnings`（仅该步，白名单与 acceptance_m2 完全同一正则，未放宽任何其它步骤）。

**runner 变更**：`src\tools\run_acceptance.ps1` 在 `$m3Steps` 末尾追加 4 步（⑬ DATA 180s、⑭ P2 180s `AllowSaveWarnings=$true`、⑮ AGENT 240s、⑯ RULES 180s），原 12 步判定行/逻辑/白名单未改一字符。

---

## 1. P0 — 修 B1 时序失败（已完成）

- **失败证据**：`logs\acceptance_20261219_184648.log` 第 12 步 2 败（`[FAIL] payload.attempts == 1`、`[FAIL] get_usage 计数：requests=1 http_attempts=1 success=1 retries=0 failed=0`）；mock 只收到 1 次请求 → 首 attempt 未发出即超时重试。
- **根因**：不是 mock 冷启动；是测试 `_sec_key()` 同帧同步 3 次 DPAPI（PowerShell 子进程 ~0.45–0.5s/次）累计 ≥1.5s → 下一帧 delta ≥ `timeout_sec=1.5` → Godot `HTTPRequest` 内部超时 Timer 首帧归零 → `RESULT_TIMEOUT` → 重试 → attempts=2。
- **修法**（只改测试 `_selftest_m5b_bridge.gd`，`byok_bridge.gd` 零改动）：`_settle_frames()` + `_prewarm_mock()` 预热握手（等 `chat_completed` 且 mock 日志确认收到，结束 reset_config/reset_usage）；`_run()` 顺序 `_start_mock → _sec_key → _settle_frames → _prewarm_mock → 断言 → _sec_normal`；原 2 条断言不放宽（只加实测值 detail）；新增 2 断言（233→235）。
- **实测**：单跑留档 `logs\m5b_p0_bridge_selftest_20261219_200909.log`（235/0、stderr 0 行；预热握手 tries=1 attempts=1 62ms；normal chat 同步 2ms、完成信号 28ms 到达）；全量 `logs\acceptance_20261219_204836.log` 第 12 步 235/0 PASS。
- 报告补记：`docs\m5b_b1_report.md` §8。

---

## 2. P1 — 接策划数据件（Config 新节校验 + 交叉引用断言）

改动 `src\scripts\autoload\config.gd`（只读契约 `/ rules / data` 未动）：

- **新成员**：`persona / bark_library / difficulty / memory_cfg`；常量 `DEFAULT_DIFFICULTY_IDS / DEFAULT_DIFFICULTY_ID / DIFFICULTY_MULT_KEYS / DEFAULT_MEMORY_CONFIG / PERSONA_PROTOTYPE_NAMES / DRIVE_KEYS(7) / DRIVE_EVENTS(7) / DRIVE_THRESHOLD_KEYS(4) / BUDGET_MODE_KEYS(saver/standard/berserk) / PROFANITY_TIERS(3) / BARK_MAX_CHARS=80`。
- **load_all**：必需校验后「可选数据件」段——`ai_config.persona_file / bark_library_file` 非空且存在则读 + `_validate_persona / _validate_bark_library`；`difficulty.json / memory.json` 存在则读 + `_validate_difficulty / _validate_memory`；**不进 `REQUIRED_FILES`**（缺失不报错、旧流程不阻塞）；errors==0 才提交，失败清空。
- **报错原文**：`push_error("[Config] 配置校验失败: " + e)` → `[Config] 配置校验失败: <文件>: <原因>`（runner 既有过滤 `^\[Config\] 配置校验失败` 与 `^ERROR: \[Config\]` 兼容）。
- **`_validate_ai_config` 追加**：`persona_file/bark_library_file`（若在则 string）；`heartbeat.{interval_sec,min_call_interval_sec,event_cooldown_sec}>0`；`drives.{initial 7 键 int 0..100、events 必含 7 事件且无未知键、thresholds 4 键 0..100、mistake_rate_max 0..1}`；`memory` 三键 int≥1；`budget.{modes 必含三档、各 heartbeat_interval_sec>0、event_scope∈{major,all}、summary 同前、berserk 可选 cooldown_mult∈(0,1]、default_mode∈modes、budget_tokens int≥0、degrade_on_exceed bool}`。
- **新校验器**：`_validate_persona`（schema=1、profanity_tiers 固定、cards≥1、id 唯一且 `persona_` 前缀、必填字段非空、language_style 枚举/夹取、flaws/behavior_tendencies/expression_limits 非空 string[]、emotion_initial 四键 0..100、default_card 命中、默认卡 display_name 不得是原型名）；`_validate_bark_library`（events 非空无重复、fallback 命中 persona、persona 键命中、事件键 ∈ events、每条非空且 ≤80 字符）；`_validate_difficulty`（三档齐全、倍率 6 键非负、无未登记档）；`_validate_memory`（schema/三键 int≥1/keep_forever 子集/summary_mode∈{local_template,llm_optional}/模板非空/ledger_events 子键合法）。
- **新 getter**：`get_persona() / get_persona_ids() / get_persona_default_id() / get_persona_card(id := "")`（空/未知→默认卡 `persona_generic`；未加载→{}）、`get_bark_library()`、`get_difficulty_config() / get_difficulty_ids()（未加载回落 easy/normal/hard）/ get_difficulty_default() / get_difficulty_profile(id := "")`（空/未知归一默认档；未加载全 1.0；6 键齐全）、`get_memory_config()`（memory.json ← ai_config.memory ← 默认 {schema_version:1, short_ring:20, mid_threshold:50, budget_chars:6000}）、`get_memory_ledger_events()`、`get_day_summary_template()`。
- **自测**：`src\tools\_selftest_m5b_data.gd` → **118 断言 / 0 失败**（runner 第 13 步）。覆盖 Config 读取接口、persona/bark 数据断言（6 卡 × 8 事件 = 96 条台词，最长 17 字符）、`art_brief.json` 交叉引用（7 entries；5 怪 id 命中 monster.json；companion/player/gameplay_facts 镜像；phases/spawns 并集一致；visual 9 列存在且 main_color/silhouette/sprite_path 为 null）、约 50 条校验器负向用例、load_all 容错（临时目录复制 data + 删/坏可选件）。
- **与字段清单的出入（已在 validator 侧兼容，需策划知悉）**：落盘 `ai_config.json` 的 `budget.modes.berserk` **没有 `summary` 键**，而字段清单表格写了；validator 取「saver/standard 必填，berserk 可缺省（给了则必须合法）」，缺省时不报错；未改数据文件，berserk 档的摘要是否要补 `summary` 键请策划决定。

---

## 3. P2 — 难度 & 存档 v3 槽位（已完成，rules 已落盘并按模块清单接线）

### 3.1 存档 v3（`scripts\core\constants.gd`、`scripts\autoload\save_system.gd`）

- `SAVE_VERSION 2 → 3`；新增 `SAVE_VERSION_V2 = 2`；`DIFFICULTY_IDS_DEFAULT/DEFAULT` 常量。
- **新顶层节**（`save_game` 写入、`load_game` 还原）：
  - `difficulty: "easy"|"normal"|"hard"` — 取 `main.get_difficulty()`；缺省/非法 → `normal`。
  - `memory: {schema:1, short_ring:[], ledger:{favor,grudge,notable:[]}, mid_summaries:[], long_term:{persona_core:"",highlights:[]}, persona_card_id:"persona_generic"}` — 取 `CompanionManager.to_memory_dict()`；缺失/异常 → `RulesMemory.default_memory()`。
- **可测纯函数**：`SaveSystem.normalize_difficulty_id(id)`、`default_difficulty()`、`default_memory()`、`sanitize_memory(d)`（任何缺失/坏类型字段回默认，不出错）、`upgrade_dict_to_v3(dict, from_ver)`。
- **迁移**：接受 version ∈ {1, 2, 3}；v1/v2 合法档（time/player/buildings 合法）自动升 v3：`difficulty=normal`、`memory=默认记忆`，旧数据不动；v3 自身缺节/缺键/非法值同样容错补默认；非 1/2/3、坏 JSON、缺必需字段仍拒绝且不改当前状态。
- **还原调用**：`load_game` 末尾 `main.set_difficulty(...)`（经 group `"main"`，`has_method` 保护）、`companion_manager.apply_memory(...)`（`has_method` 保护——旧实现无此方法不报错）。
- **跨场景 reload 传递新开局难度**：`SaveSystem.pending_difficulty`（`set_pending_difficulty / peek_pending_difficulty / consume_pending_difficulty / clear_pending_difficulty`）。`main.start_new_game(difficulty_id := "")` 写入 → 场景 reload 后 `_build_session()` 消费一次；`continue_game()` 不写 pending，由 `load_game` 还原。

### 3.2 会话与 UI（`scripts\main.gd`、`scripts\ui\main_menu.gd`）

- `main.gd`：`var difficulty: String = "normal"`；`normalize_difficulty_id(id)`、`get_difficulty()`、`set_difficulty(id) -> String`（归一非法值）、`get_difficulty_profile() -> Dictionary`；`_build_session()` 开头消费 pending 难度；`_teardown_session()` 重置默认；`_on_menu_new_game()` 读 `main_menu.get_selected_difficulty()` 传入 `start_new_game(diff)`（既有信号 `new_game_requested` 不变，直接 emit 的旧测试仍走 default）。
- `main_menu.gd` 新增（木框羊皮纸卡片按钮 `UIStyleScript.style_card_button(btn, 14)`，与既有 4 按钮同列 x=96 宽 320）：
  - 节点：`DifficultyBox`（VBox，offset 96/634 → 416/706，位于 `ButtonBox`（底部 620）下方、不超 720 屏高）、`DifficultyLabel`（"难度：一般"）、`DifficultyButtons`（HBox）、`DifficultyEasyButton`（简单）/ `DifficultyNormalButton`（一般）/ `DifficultyHardButton`（困难，toggle_mode，选中高亮+标签同步）。
  - 方法：`get_selected_difficulty() -> String`、`set_selected_difficulty(id)`（非法忽略）、`get_difficulty_ids()`；默认值取 `Config.get_difficulty_default()`。既有 `NewGameButton/ContinueButton/SettingsButton/QuitButton/ConfirmOverlay…` 名称与行为未动。

### 3.3 rules 接线（纯函数调用；`src\scripts\rules\*.gd` 只读未改；normal 档与旧式逐位等价）

| 接线点 | 旧公式 → 新调用 |
|---|---|
| `player_status.gd::get_max("stamina")` | `RulesStatus.stamina_cap(base, hunger, hunger_low, starving_cap_ratio, sick_mult)` |
| `player_status.gd::get_stamina_regen_rate()` | `RulesStatus.stamina_regen_per_sec(hunger, mid, low, base, low_mult, starving_mult, poison_mult, diff)` |
| `player_status.gd::consume_stamina()` | `RulesStatus.stamina_cost("_amount", {"_amount": amount}, hunger, mid, low_cost_mult, diff)` |
| `player_status.gd::_step()` 五值消耗 | `RulesStatus.drain_per_sec(drain_per_minute, hunger_mult, thirst_mult, diff)` |
| `player_status.gd::_step()` 饥饿/口渴归零掉血 | `RulesStatus.starving_dps(hunger, thirst, starving_dps, dehydrated_dps, diff)` |
| `player_status.gd::_tick_health_regen()` | `RulesStatus.health_regen_per_sec(hunger, thirst, min_hunger, min_thirst, has_bleed_or_poison, base, diff)`（延迟 8s 判断仍在原处） |
| `player_status.gd::take_damage()` | `RulesDamage.damage_taken(amount, _eff("damage_taken_mult"), diff)` |
| `combat.gd::get_attack_damage()` | `RulesDamage.attack_damage(base, mult, is_crit, crit_mult)`；`roll_crit()` 回退 `RulesDamage.crit_chance(base, 0.0)` |
| `monster.gd::_do_attack()` | `RulesDamage.monster_damage(float(def.damage), diff)` |

- 难度来源：`PlayerStatus._diff_profile()` / `Monster._diff_profile()` 经 group `"main"` 调 `main.get_difficulty_profile()`；无 main 节点 → 全 1.0（normal）。
- **口径说明（待策划复核，一行）**：怪物打玩家同时吃 `monster_damage_mult`（怪物侧）与 `damage_taken_mult`（玩家侧）：hard = ×1.2××1.3 = ×1.56、easy = ×0.8××0.7 = ×0.56；normal 全 1.0 与旧数值逐位一致（是否只想乘一次，请策划裁决，改一行即可）。
- `get_action_cost_mult()` 保留旧实现供只读查询（`consume_stamina` 已不走它）；`advance_for_test` 等测试接口未改。

### 3.4 测试（断言只增不减）

- `acceptance_m2.gd` §12 由「存档 v2」升级为「存档 v3」：`version == 3`、顶层 keys 加 `difficulty/memory`、hard 难度+自定义记忆往返（保存→破坏内存→读档还原）、v1 迁移（补默认 normal + 默认记忆）、**新增** v2 迁移、v3 非法 difficulty/缺 memory 键容错、v3 缺两节容错、v3 缺 buildings 拒绝；坏档用例保留。M2：347 → **378**（+31）。
- 新 `src\tools\_selftest_m5b_p2.gd` → **170 断言 / 0 失败**（counted from `logs\acceptance_20261219_204836.log` step 14）：前置守卫 1；① Config difficulty/memory 读取接口 16；② Rules 纯函数等价+倍率 44；③ PlayerStatus 运行时（无 main 回退、体力恢复/消耗/五值消耗比/受伤/回血/饥饿掉血 × 三档）26；④ Combat 5；⑤ SaveSystem 纯函数 26；⑥ SaveSystem 集成（假 main/假 companion_manager 往返、v1/v2 迁移、容错、坏档、无 `apply_memory` 的旧 Manager 容错）32；⑦ 主菜单难度 UI 20（节点/默认值/点击切换/非法忽略/布局不重叠）。自测备份并原样还原 `user://save_v1.json`。
- 策划 `_selftest_rules.gd` 已挂 runner 第 16 步：**57（0）**。

---

## 4. P3 — AI 快响应 + 成本控制（已完成 P3-1 + P3-2 主体，详见 `docs\m5b_p3_report.md`）

- **新文件**：`scripts\ai\{ai_drives,ai_memory,bark_library,prompt_builder,decision_director}.gd`、`src\tools\_selftest_m5b_agent.gd`；**扩展**：`companion_manager.gd`（懒加载 Director + 存档/状态/档位/纯本地/人设接口）、`byok_bridge.gd`（预算闸门读 `budget` 节 + `get_budget_limit()/get_budget_degrade_on_exceed()`）、`hud.gd`（AI 状态块 + `show_companion_bark()/update_ai_status()`，headless 安全）。`companion_agent.gd / bt.gd / world_state_builder.gd / action_validator.gd / llm_decision_source.gd` 未改；`project.godot [autoload]` 仍 7 项；`scripts\ai\*.gd` 禁词 0 命中。
- **CompanionManager 新接口（SaveSystem v3 按名调用，签名已对齐）**：`to_memory_dict() -> Dictionary`、`apply_memory(d: Dictionary) -> void`、`get_ai_status() -> Dictionary`、`set_budget_mode(mode) -> bool`、`get_budget_mode() -> String`、`set_local_only(on: bool) -> void`、`is_local_only() -> bool`、`set_persona_card(id) -> bool`、`get_persona_card_id() -> String`、`get_decision_director() -> DecisionDirector`。
- **预算两个 `budget_tokens` 的优先级**：`budget.budget_tokens`（200000）= 闸门上限；`provider.budget_tokens`（0）不再单独作闸门；运行期 `configure({"budget_tokens": N})` 显式覆盖优先（B1 自测 60 预算用例保持通过）。
- **实测（`logs\m5b_p3_agent_selftest_20261219_204430.log`，runner 第 15 步同 165/0）**：等待期本地续跑采样 7 次、等待期本地动作日志 1→8、决策到达后采纳 `talk`；节流拒绝 2（事件冷却 1 + 最小调用间隔 1）；预算闸门 60/60 拒 `budget_exceeded`、降级→恢复；非法输出 `schema_fail` 1 / `invalid_json` 1 均不覆盖当前动作；驱动好感 50→58、夹取 0..100、boredom_high+patience_low 命中；记忆短期环 25→20、账本/名场面永不丢；测速往返 55 ms；usage 真实累计 total 120（prompt 80 / completion 40，requests 2 / success 2 / failed 0）。
- **未做**：HUD 切换按钮（省钱/标准/狂暴、纯本地开关、人设选择）未接线，仅文本状态块 + 方法接口；真实 Key/真实网络延迟待实测。

---

## 5. 与策划 / 美术文件的冲突与等待点处理

| 项 | 处理 |
|---|---|
| `difficulty.json / memory.json / persona.json / bark_library.json / art_brief.json` | 均已在开工前落盘 → 全部按 `contracts\ai_m5b_data_fields_v1.md` 接入（可选加载 + 校验）；未改任何 `src\data\*.json` |
| `src\scripts\rules\*.gd` | 已落盘 → 按 4 模块清单完成接线（只调不改）；`_selftest_rules.gd` 挂第 16 步 |
| `berserk` 无 `summary` 键 | validator 兼容（berserk 可缺省）；未改数据；已写入本报告 §2 与交付沟通文档 |
| `art_brief.json` | 非运行数据不进 Config；交叉引用断言放在 `_selftest_m5b_data.gd`（id 命中 monster/companion/player；visual 列待美术回填，不报警） |
| `art\final`、manifest、美术断言、`src\assets` junction | 未触碰；`acceptance_m3_art` 47/0 不变 |
| `contracts\**`、`docs\m5b_*`（策划版） | 只读未改；本报告的 `docs\m5b_p3_report.md`、`docs\m5b_dev_integration_report_20261219.md` 为新增 dev 文档 |
| 并发运行验收导致的 `_selftest_m3_mouse.gd` 1 败（19:50 那次） | 单跑 23/0 PASS，判为并发负载下 flaky（测试只等 1 帧）；未改该 M3 测试，本轮全量 16 步 23/0 PASS |
| 沟通内容（流程/等待/待办） | 只进 `handoff\dev_delivery_note_20261219.md`，未写进游戏代码/数据 |

---

## 6. 遗留（明确）

1. 真实 Key / 真实网络（方舟、DeepSeek、Ollama）未实测 → 待用户提供 Key 后按 `docs\m5b_p3_report.md` §6 待实测项转正。
2. HUD 的档位/纯本地/人设切换按钮未接线（方法就绪）；`ai_config.mode` 仍为 `local`（是否默认启用 API 由后续/设置页决定）。
3. 怪物→玩家难度双乘口径（×monster_damage_mult 再 ×damage_taken_mult）待策划确认。
4. 难度目前只做新开局三选（主菜单）；游戏内切难度、难度的其它表现（平衡复核）不在本轮。
5. 多 AI 槽位、联机、Claude 原生、美术不在本轮范围。

---

## 7. 证据索引

| 文件 | 内容 |
|---|---|
| `logs\acceptance_20261219_204836.log` | **最终全量 16 步验收**，`RUN_ACCEPTANCE: PASS`，1926 断言 / 0 失败 |
| `logs\godot_stderr_20261219_204836.log` | 各步 stderr 归档（12 步 0 行；其余为白名单预期） |
| `logs\acceptance_20261219_184648.log` | P0 失败证据（2 败原文） |
| `logs\m5b_p0_bridge_selftest_20261219_200909.log` | P0 修复后 B1 单跑 235/0、预热 62ms、normal 2ms/28ms |
| `logs\m5b_p3_agent_selftest_20261219_204430.log` | P3 自测 165/0 与实测数字（另 `.stderr` 0 B） |
| `logs\m5b_p3_regress__selftest_ai.gd.20261219_204023.log` / `…_selftest_m5b_bridge.gd.20261219_204031.log` | P3 回归单跑（AI M2c PASS；BRIDGE 235/0） |
| `logs\smoke_20261219_2051_stdout.log` / `_stderr.log` | 导出 exe 冒烟 exit 0 / stderr 0 行 |
| `build\ashland.exe` | 125,087,984 B，2026-12-19 20:51:14，SHA256 `4E9A11EE…D22895B2` |