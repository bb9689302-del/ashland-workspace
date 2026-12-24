# M5-B 底层架构交接 · `handoff/m5b_arch_notes.md`

> 维护：底层架构 Agent｜最新更新：2026-12-19 傍晚（B1 完成）
> 口径：`contracts/ai_m5b_spec.md`（§0/§3/§8/§12/§13/§14.B/§15）、`docs/m5b_plan.md` §2 B1
> 详细实施记录与实测数字：`docs/m5b_b1_report.md`（数字来自 `logs\acceptance_20261219_175241.log`）

---

## 1. B1 产出（已完成，可直接依赖）

| 产出 | 位置 | 一句话 |
|---|---|---|
| autoload `ByokBridge` | `src\scripts\autoload\byok_bridge.gd`（`project.godot [autoload]` 第 7 项，排在 Settings 之后） | 异步 HTTP（HTTPRequest）POST `{base_url}/chat/completions`；超时/重试退避；12 个固定错误码；响应解析 + `ActionValidator.validate_config_action`；session usage 与预算闸门；DPAPI Key 存储；日志脱敏 |
| `LlmDecisionSource` | `src\scripts\ai\llm_decision_source.gd`（新文件，`class_name LlmDecisionSource`；**只经 Bridge 消费**，无 FileAccess/SaveSystem/网络/Key 字样） | `request(messages, callback?, options?) -> rid`；`decision_received(decision, meta)` / `decision_failed(code, message)`；pending 管理；`cancel/cancel_all`；非法输出丢弃计数不覆盖当前动作 |
| 本地 mock | `src\tools\mock_llm_server.py`（纯标准库） | 9 种模式（normal / timeout / rate_limit_429 / server_500 / invalid_json / schema_fail / disconnect / quota / auth_401），`X-Mock-Mode` 头或 `?mode=` 或 `/mock/<mode>/…` 选择；JSONL 日志只记摘要不含 Key |
| 验收自测（runner 第 12 步） | `src\tools\_selftest_m5b_bridge.gd` | 233 断言；判定行 `== M5-B BRIDGE selftest 结束：PASS`；隔离备份/还原 `user://byok_key.dat` 与运行期配置；mock 优雅回收 |
| 配置 | `src\data\ai_config.json` `provider` + `config.gd::_validate_ai_config` | 新增 3 键：`retry_backoff_sec=0.5`、`retry_backoff_mult=2.0`、`retry_backoff_max_sec=4.0`（可选，缺省由 Bridge 取同值默认）；`budget_tokens` 加 `>=0 整数` 校验 |

**红线仍成立**：`scripts\ai\*.gd` 不得出现 `SaveSystem` / `save_game` / `load_game(` / `FileAccess`（含注释；M2 断言 grep 全源码，`acceptance_m2.gd:1837` 一带）。新增的 `llm_decision_source.gd` 已过守卫。HTTP、Key、持久化一律放 `scripts/ai/` 之外。

---

## 2. 接口速查（给 B2 的调用者）

### 2.1 `ByokBridge`（`/root/ByokBridge`，autoload）

- 配置：`configure(overrides: Dictionary)`（覆盖 `protocol/base_url/model/temperature/max_tokens/timeout_sec/max_retries/retry_backoff_sec/retry_backoff_mult/retry_backoff_max_sec/budget_tokens/api_key_env`，不写文件）/ `reset_config()` / `get_config()`。
- 调用：`rid = ByokBridge.chat(messages: Array, options := {})`（`messages` = `[{role, content}, …]`；`options` 可带 `headers`/`timeout_sec`/`max_retries`/`extra`）。绝不阻塞主线程；`request_id` 形如 `req_3`。
- 取消：`ByokBridge.cancel(rid) -> bool`（含退避等待期；回 `chat_failed(rid, "cancelled", …, attempts)`）。
- 信号（7）：`chat_started(rid)`、`retry_scheduled(rid, attempt, delay_sec, code)`（`attempt` = 下一次尝试序号）、`chat_completed(rid, payload)`、`chat_failed(rid, code, message, attempts)`、`usage_updated(usage)`、`budget_exceeded(used, budget)`、`key_state_changed(has_key)`。
- `payload = {content, decision, usage, attempts}`：`content` 为模型原文；`decision` 为通过 Schema 的 action dict；`usage = {prompt_tokens, completion_tokens, total_tokens}`（只取响应真实值，没有就 0，不估算）；`attempts` 为累计 HTTP 尝试次数。
- 门禁（立即 `chat_failed`，`attempts=0`，不发 HTTP）：配置无效/未配 Key → `config_error`；`budget_tokens>0` 且 `get_usage().total_tokens >= budget_tokens` → `budget_exceeded`（同时 `budget_exceeded(used, budget)` 信号）。
- 用量：`get_usage()` 字段 `prompt_tokens/completion_tokens/total_tokens/requests/calls/http_attempts/retries/success/failed/cancelled/rejected_budget/invalid_outputs`；`reset_usage()`。
- 错误码 12 个：`timeout / network / rate_limit / server_error / http_auth / quota_exceeded / invalid_json / schema_failed / budget_exceeded / cancelled / config_error / bad_response`。可重试：`timeout, network, rate_limit, server_error(5xx), invalid_json, schema_failed, bad_response`；不重试：`http_auth(401/403), quota_exceeded(429+insufficient_quota), server_error(其它 4xx), budget_exceeded, config_error, cancelled`。
- Key/就绪：`set_api_key(key) -> bool`、`clear_api_key()`、`has_api_key()`、`is_ready()`（= 配置有效 && 有 Key）、`load_key_from_disk()`、`is_key_persisted()`、`get_key_storage_mode()`（`"dpapi"` / `"memory_only"`）、`get_key_storage_note()`、`key_state_changed(has_key)`（B4 设置页/预算面板接）。Key 只进 `Authorization: Bearer` 请求头——**不要**把 Key 拼进 messages、状态包、人设卡、提示词、存档、日志。
- 观测：`get_pending_count()`、`get_debug_events()`（已脱敏环形缓冲 256 条）、`redact(text)`（自定义打印也请先过它）。Bridge 只 `print`，不 `push_error/push_warning/printerr`（runner 会把未过滤 ERROR/WARNING 判 FAIL）。
- DPAPI 降级：非 Windows / PowerShell 不可用 / ProtectedData 失败 → `storage_mode="memory_only"`，Key 仅内存、**绝不落盘明文**；`get_key_storage_note()` 有原因串。设置页可据此提示"本次会话有效"。

### 2.2 `LlmDecisionSource`（`scripts/ai/llm_decision_source.gd`，`class_name LlmDecisionSource`，RefCounted）

```gdscript
var src := LlmDecisionSource.new()            # 自动找 /root/ByokBridge；也可 new(bridge_node)
src.decision_received.connect(func(decision: Dictionary, meta: Dictionary): ...)
src.decision_failed.connect(func(code: String, message: String): ...)
var rid := src.request(messages, callback, options)   # callback.call(decision_or_null, meta) 可省；options 透传 Bridge.chat
src.cancel(rid) / src.cancel_all() -> int
src.is_busy() / src.get_pending_count()
src.get_current_decision()                     # 最近一次合法动作（非法输出/失败/取消都不覆盖）
src.get_invalid_output_count() / src.get_stats() / src.reset_stats()
```

- `meta = {ok, request_id, attempts, usage, content, code, message}`：成功 `ok=true, code=""`；失败 `ok=false, code=<错误码>`，`decision`（回调首参）为 `null`。
- `invalid_json / schema_failed / bad_response`（及 Bridge payload 缺 decision 的防御分支）计入 `invalid_outputs` 并丢弃，**不覆盖** `_current_decision`；`cancelled` 单独计 `stats.cancelled`。
- `decision_received` 先于回调？实现顺序：先 `callback.call(d, meta)` 再 `decision_received.emit(d, meta)`（失败路径同样先回调再 emit）。调用方二选一即可。

---

## 3. B2 接入点（下一步「人设卡 + 四层提示词 + 决策管线」）

1. **提示词组装 → 决策请求**：B2 的 prompt builder 产出 `messages: Array[{role, content}]` 后，直接 `src.request(messages, callback)`；不要在 `scripts/ai/` 里写任何 HTTP/Key/文件访问。用户聊天文本必须进"数据区"（契约 §5），不进系统层。
2. **决策落地**：`decision_received.decision` 已是通过 `ActionValidator.validate_config_action` 的 action dict，可直接交给现有 `AIAbilityExecutor`/意图执行层（与本地 BT 产出同构）。`decision_failed(code, msg)` 时按契约"等待期本地行为树续跑上一合法意图"处理；`schema_failed` 的最终失败已含重试，B2 不必再包一层重试。
3. **非法输出丢弃计数**：可直接读 `src.get_invalid_output_count()` / `get_stats()` 供 HUD/日志（"非法输出丢弃计数不覆盖当前动作"验收点）；`ByokBridge.get_usage().invalid_outputs` 是桥视角的同名计数。
4. **模式/降级壳**：`ai_config.mode` 仍是 `local`；何时启用 API 管线（`is_ready()`、`key_state_changed`、离线降级）由 B2 的决策管线/B4 降级逻辑决定。本步未改 `companion_agent.gd` / `companion_manager.gd`，接哪根线由 B2 设计——但注意 §1 红线对 `scripts/ai/` 所有文件生效。
5. **配置**：B2 若要在 `ai_config.json` 加节（persona 等），同步扩展 `config.gd::_validate_ai_config` 并保持既校验不删不放宽；Bridge 只读 `provider` 节，对其它节不敏感。新增 `provider` 键（如心跳/调用间隔上限类）不入 Bridge，除非明确给 Bridge 用。
6. **Key 入口 UI（设置页/队友面板）**：调 `ByokBridge.set_api_key(text)`（返回 false 时提示"仅可打印 ASCII"）、`clear_api_key()`、`has_api_key()`、`is_ready()`、`key_state_changed` 刷状态；不要读回 Key 明文展示（Bridge 不提供明文 getter，只有 `has_api_key()`）。展示时可用 `ByokBridge.get_key_storage_mode()` 区隔"已加密保存/仅本次会话"。
7. **预算/用量 UI（B4）**：`get_usage()` 的真实 tokens 与 `budget_exceeded(used, budget)` 信号直接可用；`budget_tokens` 三档（省钱/标准/狂暴）由 B4 通过 `configure({"budget_tokens": n})` 或改 `ai_config.json` 落实；注意 `configure` 覆盖不写盘、`reset_config()` 会清掉覆盖。
8. **测试约定**：
   - 第 12 步已入 `run_acceptance.ps1`（`$m3Steps` 第 9 项，判定行 `== M5-B BRIDGE selftest 结束：PASS`，180 s）。B2 若加新自测：新开一步（Step 13…）或追加独立脚本，别改既有 12 步的判定行与逻辑。
   - 用 mock 做故障注入：`bridge.configure({"base_url": "http://127.0.0.1:<port>/v1", "model": "mock-model", "retry_backoff_sec": 0.05, ...})` + `options = {"headers": {"X-Mock-Mode": "<mode>"}}`；`_selftest_m5b_bridge.gd` 里的 `_start_mock()/_stop_mock()/_cfg_mock()/_fault_case()` 可作模板。mock 启动用 `OS.create_process(python_abs, [...])`，结束 `POST /__shutdown` → 等退出 → 仍活才 `OS.kill`，别留孤儿。
   - 隔离：动 `user://byok_key.dat`、`provider`/预算、环境变量必须在开测前备份、结束时还原（现无真 Key；测试用合成假 Key，且任何断言消息不打印 Key 明文）。
   - `--script` 单跑时 `--import` 先跑一遍（`class_name LlmDecisionSource` 靠全局类缓存）；Godot 4.8 `--script` 模式实测会自动带 autoload 节点（`/root/ByokBridge`、`/root/Config` 都在），但测试里仍按 `root.has_node(...)` 兜底实例化。
9. **本机环境注意**：Windows 对 loopback 关闭端口不立即回 RST，Godot 表现为 `RESULT_TIMEOUT(13)` → Bridge 归 `timeout`（不是 `network`）；`network` 覆盖 `RESULT_CANT_RESOLVE(3)`（不存在主机名）与 `RESULT_CONNECTION_ERROR(4)`（服务端直接断连）。真实"断网"两种码都可能出现，降级逻辑对二者一视同仁。

---

## 4. 待做（B1 明确没做）

B2：`data/persona.json`（5 原型卡 + 通用默认）、人设入口 UI、四层提示词组装器、决策管线接管 `companion_agent`（等待期本地 BT 续跑）、抗命反馈上 HUD、注入用例验收。
B3：心跳 20 s / 事件冷却 8 s / 内部驱动 / 最小调用间隔 3 s（全进配置）、三层记忆 + 压缩、存档 schema +1 迁移、`data/bark_library.json`、记忆导出/清空。
B4：预算面板（真实 usage）、三档、超限自动降级、降级切换与重连补记忆、一键切纯本地、§14.A/B/C 总验收、真实 Key（方舟/DeepSeek）+ Ollama 实测（未提供 Key 前标"待实测"）。

---

## 5. 关键文件与证据

- 代码：`src\scripts\autoload\byok_bridge.gd`、`src\scripts\ai\llm_decision_source.gd`、`src\tools\mock_llm_server.py`、`src\tools\_selftest_m5b_bridge.gd`
- 配置/脚本：`src\project.godot`（autoload 第 7 项）、`src\data\ai_config.json`（provider 退避三键）、`src\scripts\autoload\config.gd`（`_validate_ai_config` 扩展）、`src\tools\run_acceptance.ps1`（Step 12）
- 文档：`docs\m5b_b1_report.md`、`handoff\00_current_state.md` §10
- 证据：`logs\acceptance_20261219_175241.log`（`RUN_ACCEPTANCE: PASS`，1383/0 = 旧 1150 + 新 233）、`logs\godot_stderr_20261219_175241.log`（step12 stderr 0 行）、`build\ashland.exe`（124,917,832 B，17:54:59，冒烟 exit 0）
---

## 6. 整合开工（2026-12-19 晚，dev·阿码）：P0 B1 修复 + P1 数据件 + P2 难度/存档 v3 + P3 AI 快响应与成本控制

> 详细数字与日志：`docs\m5b_dev_integration_report_20261219.md`（P0/P1/P2）、`docs\m5b_p3_report.md`（P3）、`docs\m5b_b1_report.md` §8（P0 补记）。
> 最终证据：`logs\acceptance_20261219_204836.log` → `RUN_ACCEPTANCE: PASS`，16 步 **1926 断言 / 0 失败**（BRIDGE 235 / DATA 118 / P2 170 / AGENT 165 / RULES 57 为新加或升级步）；`logs\godot_stderr_20261219_204836.log`；导出 `build\ashland.exe` 125,087,984 B（20:51:14，SHA256 `4E9A11EE…D22895B2`），`--headless --quit-after 90` exit 0 / stderr 0 行（`logs\smoke_20261219_2051_*.log`）。

### 6.1 P0 — B1 时序失败（测试隔离修复，生产代码零改动）
- 根因：`_selftest_m5b_bridge.gd::_sec_key()` 同帧 3 次 DPAPI（PowerShell ~0.45–0.5 s/次）→ 帧 delta ≥ 1.5 s → Godot `HTTPRequest` 内部超时 Timer 首帧归零 → `RESULT_TIMEOUT` → 重试 → attempts=2（不是 mock 冷启动）。
- 修法：`_settle_frames()` + `_prewarm_mock()`（等 `chat_completed` 到达 + mock 日志确认收到，后 reset_config/reset_usage）；原 2 断言不放宽（加实测 detail）；+2 断言 → 235。

### 6.2 P1 — Config（`scripts\autoload\config.gd`，只读 data/rules）
- 可选件加载（非 `REQUIRED_FILES`）：`persona.json` / `bark_library.json`（经 `ai_config.persona_file/bark_library_file`）、`difficulty.json`、`memory.json`；坏件时 `push_error("[Config] 配置校验失败: <文件>: <原因>")` 且不提交。
- 新 getter：`get_persona() / get_persona_ids() / get_persona_default_id() / get_persona_card(id := "")`、`get_bark_library()`、`get_difficulty_config() / get_difficulty_ids() / get_difficulty_default() / get_difficulty_profile(id := "")`（6 键；未加载全 1.0）、`get_memory_config() / get_memory_ledger_events() / get_day_summary_template()`。
- `budget.modes.berserk` 在落盘数据里无 `summary` 键 → validator 允许缺省（saver/standard 必填）。

### 6.3 P2 — 存档 v3 + 难度
- `Constants.SAVE_VERSION = 3`、`SAVE_VERSION_V2 = 2`。存档顶层新增 `difficulty`（easy/normal/hard，缺省/非法 → normal）与 `memory`（`RulesMemory.default_memory()` 结构）。v1/v2 合法档自动迁移补默认；v3 缺节/坏类型容错；版本非 1/2/3 / 坏 JSON / 缺 time,player,buildings 仍拒绝且不改状态。
- `SaveSystem` 新 API：`normalize_difficulty_id(id)`、`default_difficulty()`、`default_memory()`、`sanitize_memory(d)`、`upgrade_dict_to_v3(dict, from_ver)`（均 static）；pending 难度 `set_pending_difficulty(id) / peek_pending_difficulty() / consume_pending_difficulty() / clear_pending_difficulty()`（`main.start_new_game(diff)` 写入 → 场景 reload 后 `_build_session()` 消费一次）。
- 读档还原：`main.set_difficulty(...)`（group `"main"`，has_method 保护）；`companion_manager.apply_memory(...)`（has_method 保护，旧实现不报错）。
- `main.gd`：`var difficulty`；`get_difficulty()`、`set_difficulty(id) -> String`（归一）、`get_difficulty_profile() -> Dictionary`、`normalize_difficulty_id(id)`；`_on_menu_new_game()` 读 `main_menu.get_selected_difficulty()`。
- `main_menu.gd` 新节点：`DifficultyBox`（96,634→416,706）/`DifficultyLabel`/`DifficultyButtons`/`DifficultyEasyButton`/`DifficultyNormalButton`/`DifficultyHardButton`；方法 `get_selected_difficulty() / set_selected_difficulty(id) / get_difficulty_ids()`。默认 `normal`。
- rules 接线（`RulesDifficulty/RulesStatus/RulesDamage`，只调不改；normal 逐位等价）：`player_status.gd`（体力上限/恢复/消耗、五值消耗、饥饿口渴掉血、生命恢复、`take_damage`）、`combat.gd`（`get_attack_damage`/`roll_crit` 回退）、`monster.gd`（`_do_attack` 走 `monster_damage`）。难度经 group `"main"` 的 `get_difficulty_profile()` 动态读取，无 main 节点 → 全 1.0。
- **口径待策划确认**：怪物→玩家同时乘 `monster_damage_mult` 与 `damage_taken_mult`（hard ×1.56 / easy ×0.56；normal 1.0）。

### 6.4 P3 — AI 快响应 + 成本控制（新文件 `scripts\ai\{ai_drives,ai_memory,bark_library,prompt_builder,decision_director}.gd`）
- `CompanionManager` 新接口（存档 v3 / HUD 按名调用）：`to_memory_dict() -> Dictionary`、`apply_memory(d: Dictionary) -> void`、`get_ai_status() -> Dictionary`、`set_budget_mode(mode) -> bool`、`get_budget_mode() -> String`、`set_local_only(on: bool) -> void`、`is_local_only() -> bool`、`set_persona_card(id) -> bool`、`get_persona_card_id() -> String`、`get_decision_director() -> DecisionDirector`。
- `ByokBridge` 新增：`get_budget_limit() -> int`（0=不限；取 `budget.budget_tokens`，`configure({"budget_tokens": N})` 显式覆盖优先；`get_config().budget_tokens` 仍返回 provider 原值 0）、`get_budget_degrade_on_exceed() -> bool`。
- `DecisionDirector`：节流（heartbeat/event_cooldown/min_call_interval 全读 Config）、双层执行（等待期本地 BT 续跑）、三档（saver/standard/berserk）、预算降级与恢复、四层提示词 + `memory.budget_chars` 控长、persona 卡（默认 `persona_generic`）+ 系统层注入隔离、非法输出丢弃计数不改动作、记忆（RulesMemory）、驱动（drives）、bark 台词；信号 `decision_adopted / bark_requested / status_changed / degraded_changed`（完整清单见 `docs\m5b_p3_report.md` §3.2）。
- `hud.gd` 新增：`show_companion_bark(text, dur := 2.5)`、`update_ai_status(status)`（headless 安全；切换按钮未接线）。
- 约束保持：`project.godot [autoload]` 仍 7 项；`scripts\ai\*.gd` 禁词 0 命中；`companion_agent.gd / bt.gd / world_state_builder.gd / action_validator.gd / llm_decision_source.gd` 未改。

### 6.5 runner 步骤（`src\tools\run_acceptance.ps1`，16 步）
⑬ `_selftest_m5b_data.gd` 118（`== M5-B DATA selftest 结束：PASS`）；⑭ `_selftest_m5b_p2.gd` 170（`== M5-B P2 selftest 结束：PASS`，该步 `-AllowSaveWarnings`）；⑮ `_selftest_m5b_agent.gd` 165（`== M5-B AGENT selftest 结束：PASS`，240 s）；⑯ `_selftest_rules.gd` 57（策划脚本，`== RULES selftest 结束：PASS`）。原 12 步判定行与白名单未改。

### 6.6 遗留
真实 Key/网络延迟待实测；HUD 档位/纯本地/人设切换按钮未接线（方法就绪）；`ai_config.mode` 仍 `local`；难度双乘口径待策划确认；多槽位/联机/Claude 原生不在本轮。