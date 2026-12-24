# M5-B · B1「BYOK Bridge 通电（纯本地 mock，不碰真 Key）」实施报告

> 执行：底层架构 Agent｜日期：2026-12-19（傍晚）｜口径：`contracts/ai_m5b_spec.md`（§0/§3/§8/§12/§13/§14.B/§15）、`docs/m5b_plan.md` §2 B1、`handoff/00_current_state.md` §9.3
> 范围：**只做 B1**。不做 B2–B4（`persona.json`、四层提示词组装、心跳/事件/内部驱动、三层记忆、Token 预算面板/三档、降级 UI、人设入口 UI）；不动 `art/final`、manifest、怪物/图集尺寸断言；不改 `scripts/ai/` 既有 5 个 `.gd` 的行为（只新增 1 个文件）；未重构无关文件。
> 所有实测数字只来自本文末尾列出的 `logs\` 日志与命令输出，未沿用旧数冒充新数。

---

## 1. 改动清单

### 1.1 新增文件（4 个代码 + 2 个文档）

| 文件 | 字节 | 行数 | 说明 |
|---|---:|---:|---|
| `src\scripts\autoload\byok_bridge.gd` | 31,716 | 691 | autoload `ByokBridge`：配置读取/覆盖、HTTPRequest 异步 POST、超时重试退避、故障分类、响应解析+Schema 校验、Token 预算、Key 管理（DPAPI）、日志脱敏、信号 |
| `src\scripts\ai\llm_decision_source.gd` | 7,149 | 177 | `class_name LlmDecisionSource`：只经 `/root/ByokBridge` 的 `chat()` 与 `chat_completed`/`chat_failed` 信号消费；pending 管理；非法输出丢弃计数不覆盖当前动作；`decision_received`/`decision_failed` |
| `src\tools\mock_llm_server.py` | 13,571 | 303 | 纯标准库本地 mock（OpenAI 兼容 `/v1/chat/completions`，9 种模式，JSONL 请求日志不含 Key 明文） |
| `src\tools\_selftest_m5b_bridge.gd` | 47,672 | 761 | 第 12 步验收自测（10 节，233 断言） |
| `handoff\m5b_arch_notes.md` | — | — | 底层架构交接（接口 + B2 接入点） |
| `docs\m5b_b1_report.md` | — | — | 本报告 |

附带产物：`src\tools\_selftest_m5b_bridge.gd.uid`（Godot `--import` 自动生成）。

### 1.2 修改文件（4 个，均最小改动）

| 文件 | 改动 | 回归影响 |
|---|---|---|
| `src\project.godot` | `[autoload]` 末尾追加第 7 行 `ByokBridge="*res://scripts/autoload/byok_bridge.gd"`；原 6 项（Config/EventBus/GameTime/SaveSystem/Progression/Settings）顺序与文本不动 | 第 12 步断言 1 项（逐行比对 7 行） |
| `src\data\ai_config.json` | `provider` 仅追加 B1 退避三键：`retry_backoff_sec: 0.5`、`retry_backoff_mult: 2.0`、`retry_backoff_max_sec: 4.0`；其余键与 B2–B4 相关节未动 | M2 中 `whitelist 15 项` / `mode == local` 断言仍过 |
| `src\scripts\autoload\config.gd` | `_validate_ai_config`：原 `provider.max_retries` 校验保留；新增校验（存在才校验，缺省由 Bridge 取默认）`retry_backoff_sec >= 0`、`retry_backoff_mult >= 1`、`retry_backoff_max_sec >= 0 且 >= retry_backoff_sec`、`budget_tokens >= 0` 整数 | 既有校验不删不放宽；`acceptance_m2` 坏数据用例 347 全过 |
| `src\tools\run_acceptance.ps1` | 头部注释补 ⑫ 与判定行；`$m3Steps` 数组追加第 9 项（Step 12：`_selftest_m5b_bridge.gd`，180s，判定行 `== M5-B BRIDGE selftest 结束：PASS`，Label `M5-B BRIDGE`）。既有 11 步逻辑与判定行一字未动；新步走同一 `Invoke-Godot` / `Get-UnexpectedIssues` ERROR/WARNING 门 | 见 §5 |

> 未触碰：`src/scripts/ai/` 既有 5 个 `.gd`（action_validator / bt / companion_agent / companion_manager / world_state_builder）、`art/`、manifest、怪物/图集尺寸断言、`handoff/art_rebuild_v2.md`、其它 Agent 文档。

---

## 2. DPAPI 裁决与实现（Key 安全）

### 2.1 裁决

- **存储位置**：`user://byok_key.dat`（本机实际路径 `C:\Users\86182\AppData\Roaming\Godot\app_userdata\烬土 Ashland\byok_key.dat`）。
- **保护方式**：Windows **DPAPI，`DataProtectionScope.CurrentUser`**（无额外 entropy，绑定当前 Windows 用户；换机/换用户无法解密）。加密由 `powershell.exe`（回退 `pwsh`）调 `[System.Security.Cryptography.ProtectedData]::Protect/Unprotect` 完成。
- **密文文件格式**（JSON 单行，**不含明文**）：`{"v":1,"scheme":"dpapi_currentuser","blob":"<base64 密文>","created_utc":"..."}`。
- **明文不过命令行、不落临时文件**：PowerShell 片段为固定纯 ASCII 文本，经 `-EncodedCommand <base64 UTF-16LE>` 传入（命令行里没有 Key）；Key 明文只经 **stdin** 一行送入子进程（`OS.execute_with_pipe(..., false)` 写入并 flush）；密文以 `OK:<base64>` 从 stdout 取回。无任何明文/密文落盘副本，也无临时文件需要删除。
- **写入前自检**：protect 脚本在同一进程内立刻 `Unprotect` 回比，不一致返回 `ERR:verify` 且不写文件。
- **读取**：`_ready` 时若 `user://byok_key.dat` 存在则自动 `load_key_from_disk()` 解密到内存；解密失败（换机/换用户/损坏）只忽略并记录，**不回写、不落明文**。
- **环境变量路径**：`provider.api_key_env` 指定且该环境变量非空时可直接取用（不落盘）；优先级：内存 Key（`set_api_key` / 已解密）> 环境变量。
- **Key 白名单校验**：`set_api_key` 只接受可打印 ASCII（0x21–0x7E）文本，否则返回 `false` 并只打一条不含 Key 的日志。
- **日志/信号/请求体**：Key 只出现在 `Authorization: Bearer …` 请求头；不写日志、不进信号 payload、不进请求体、不进 config、不进存档；一切打印先过 `redact()`（替换已知 Key 明文 + 正则掩 `sk-…`、`Bearer …`）。

### 2.2 DPAPI 不可用时的降级（明确行为）

| 场景 | 行为 |
|---|---|
| 非 Windows 平台 | `storage_mode = "memory_only"`；`set_api_key` 只存内存，**不落盘**（绝不写明文/半明文），`is_key_persisted() == false` |
| `powershell.exe` / `pwsh` 都拉不起来（`OS.execute_with_pipe` 返回空或超时 15s） | 同上降级为 `memory_only`，`get_key_storage_note()` 给出原因，`_log` 一条提示（无 Key 内容） |
| `Add-Type System.Security` 或 `ProtectedData` 调用抛异常 | 脚本输出 `ERR:<异常消息>` → 降级 `memory_only`，不写文件 |
| 读取时密文解不开（换用户/换机/被改） | 视为无 Key；文件保留原样不被覆盖，不落明文；`storage_mode` 记 `memory_only` + note |

本机实测：DPAPI 可用（`storage=dpapi`，protect/unprotect 往返各约 0.44–0.50 s，仅发生在 `_ready` 读盘与 `set_api_key/clear_api_key`）。

### 2.3 实测安全断言（全部来自 `logs\acceptance_20261219_175241.log` 第 12 步）

- `byok_key.dat` 字节不含明文 Key、不含 Key 的 base64；含 `"dpapi_currentuser"` 与 `"blob"`；`load_key_from_disk()` 解密回内存成功（清空内存 Key 后 `has_api_key()` 由 false → true）。
- `clear_api_key()`：`has_api_key() == false`、`key_state_changed(false)` 已发、`user://byok_key.dat` 被删除。
- 环境变量 Key：`has_api_key() == true` 且无 `byok_key.dat`；清空环境变量后 `false`。
- mock 日志全文不含明文 Key；请求带 `Authorization: Bearer` 头，mock 只记 `has_auth=true` / `auth_scheme="Bearer"` / `auth_len=<"Bearer "+key 的长度>`；请求体 `body_keys` 不含 api_key/authorization/token 等字段。
- Bridge 调试日志缓冲（与 stdout 同源）不含 Key 子串；`redact("Authorization: Bearer <key> key=<key>")` → `Bearer *** key=***`。
- 验收日志全文 grep `sk-ashland-(m5b|env)-selftest`：**0 命中**；测试结束后 `user://byok_key.dat` 不存在（还原到测试前）。

---

## 3. ByokBridge 接口速查

### 3.1 配置（`Config.get_ai_config()["provider"]` + 3 个新键）

| 键 | 默认（ai_config.json） | 说明 |
|---|---|---|
| `protocol` | `"openai_compatible"` | 支持 `openai_compatible` / `ollama`（Ollama 同走 `{base_url}/chat/completions`，`base_url` 自带 `/v1`） |
| `base_url` | `""` | 非空且 `http(s)://` 开头才算配置有效 |
| `model` | `""` | 非空 |
| `temperature` / `max_tokens` | `0.7` / `256` | 透传请求体 |
| `timeout_sec` | `10.0` | 单次尝试超时（`HTTPRequest.timeout`） |
| `max_retries` | `2` | 总尝试次数 = 1 + max_retries |
| `retry_backoff_sec` / `retry_backoff_mult` / `retry_backoff_max_sec` | `0.5` / `2.0` / `4.0` | **B1 新增**：第 a 次失败后的等待 = `min(base × mult^(a-1), max)` 秒 |
| `budget_tokens` | `0` | `0` = 不限制；`>0` 且 session 累计 `total_tokens >= budget` 时后续调用直接 `budget_exceeded`，不发 HTTP |
| `api_key_env` | `""` | 指定的环境变量存在即可取用 Key（不落盘） |

运行期覆盖：`configure({...})`（只覆盖传入键，不写文件，支持上述全部键）/ `reset_config()`（还原为 Config 的 provider）/ `get_config()`（副本）。

### 3.2 方法

| 方法 | 说明 |
|---|---|
| `chat(messages: Array, options: Dictionary = {}) -> String` | 发起一次异步请求，立即返回 `request_id`（`req_<n>`）。`messages` 元素为 `{role, content}` 或纯字符串。`options` 可选：`headers`(附加请求头，如 `X-Mock-Mode`)、`timeout_sec`、`max_retries`、`extra`(并入请求体)。立即失败的门禁路径用 `call_deferred` 发 `chat_failed`（保证调用方先拿到 id） |
| `cancel(request_id) -> bool` | 取消在途（含退避等待中）请求 → `chat_failed(id, "cancelled", …, attempts=已尝试次数)` |
| `configure(overrides)` / `reset_config()` / `get_config()` | 运行时配置 |
| `get_usage()` / `reset_usage()` | session 用量（`duplicate` 副本） |
| `set_api_key(key) -> bool` / `clear_api_key()` / `has_api_key()` / `is_ready()` | Key 管理；`is_ready() = 配置有效 && has_api_key()` |
| `load_key_from_disk() -> bool` | 从 `user://byok_key.dat` 解密回内存（`_ready` 自动调用，测试/重连可再调） |
| `is_key_persisted()` / `get_key_storage_mode()` (`"dpapi"`\|`"memory_only"`) / `get_key_storage_note()` | Key 存储状态 |
| `get_pending_count()` / `get_debug_events()` / `redact(text)` | 观测/脱敏 |

### 3.3 信号（只追加）

| 信号 | 时机 |
|---|---|
| `chat_started(request_id)` | 通过门禁、即将发首次 HTTP 尝试 |
| `retry_scheduled(request_id, attempt, delay_sec, code)` | 失败且可重试；`attempt` = **下一次**尝试的序号（首次尝试=1，故重试依次为 2、3…），`code` = 刚失败的原因 |
| `chat_completed(request_id, payload)` | 成功；`payload = {content, decision, usage, attempts}`（+ 隐式 `attempts` 为累计尝试次数） |
| `chat_failed(request_id, code, message, attempts)` | 最终失败（含 `cancelled`、门禁拒绝 `attempts=0`） |
| `usage_updated(usage)` | 每次从响应取到真实 `usage` 后（以及 `reset_usage()`） |
| `budget_exceeded(used, budget)` | 某次 `chat()` 因预算用尽被拒（同次还会发 `chat_failed(..., "budget_exceeded", ..., 0)`） |
| `key_state_changed(has_key)` | `has_api_key()` 结果发生变化时（set / clear / 载入 / 配置变化） |

### 3.4 错误码（string 固定枚举）与重试策略

| code | 触发 | 可重试 |
|---|---|---|
| `timeout` | `HTTPRequest.RESULT_TIMEOUT`（无 HTTP 状态码） | 是 |
| `network` | 其余传输失败：`RESULT_CANT_CONNECT/CANT_RESOLVE/CONNECTION_ERROR/NO_RESPONSE/REQUEST_FAILED…`；`http.request()` 返回非 OK | 是 |
| `rate_limit` | HTTP 429 且响应体不含 quota 字样 | 是 |
| `server_error` | HTTP 5xx；或其它非 2xx 4xx/3xx（4xx 其它类归 `server_error` 不可重试） | 5xx 是；其它 4xx 否 |
| `http_auth` | HTTP 401 / 403 | **否**（attempts=1） |
| `quota_exceeded` | HTTP 429 且响应体含 `insufficient_quota`/`quota` | **否**（attempts=1） |
| `invalid_json` | 2xx 响应体不是 JSON 对象，或 `choices[0].message.content` 为空/不是合法 JSON 对象 | 是 |
| `schema_failed` | content 解析成功但 `ActionValidator.validate_config_action(action)` 不过（越界/缺字段/不在白名单） | 是 |
| `bad_response` | 2xx JSON 缺少 `choices[0]` / `choices[0].message.content` 非字符串 | 是 |
| `budget_exceeded` | `budget_tokens>0` 且累计 `total_tokens >= budget`（不发 HTTP，attempts=0） | 否 |
| `cancelled` | `cancel()` 或节点退出清理 | 否 |
| `config_error` | 配置无效（protocol/base_url/model/数值）或未配置 Key（不发 HTTP，attempts=0） | 否 |

> 判定顺序：`response_code <= 0` 先看传输结果（TIMEOUT→`timeout`，其余→`network`）；有状态码时先按状态码分类（401/403→`http_auth`；429→`quota_exceeded`/`rate_limit`；≥500→`server_error`；其它非 2xx→`server_error` 不重试）；2xx 且 `result != RESULT_SUCCESS`→`network`；再解 JSON/信封/content/Schema。
> 重试耗尽后 `chat_failed` 的 `attempts = 1 + max_retries`（可重试类），不可重试类恒为 1。

### 3.5 响应解析与 payload

1. `choices[0].message.content`（模型原文字符串）保留为 `payload.content`；
2. `JSON.parse(content)` 必须是 JSON 对象（否则 `invalid_json`）；
3. 取 action：`parsed["action"]` 若为 dict（包裹形态）取内层，否则取整个 `parsed`（直出形态）→ `ActionValidator.validate_config_action(action_obj)`；不过 = `schema_failed`（丢弃计数）；
4. `payload.decision` = 校验通过的 action dict（副本）；`payload.usage` = 该次响应真实 `usage` 归一为 `{prompt_tokens, completion_tokens, total_tokens}`（响应没有 usage 就记 0，**不估算**）；`payload.attempts` = 累计 HTTP 尝试次数；
5. `usage` 累计：无论该次解析最终成功/失败，只要响应带 `usage` 对象就按响应真实值累加（`schema_failed` 的 3 次响应同样计入真实消耗）；`usage_updated` 同刻发出。

### 3.6 `get_usage()` 字段

`prompt_tokens / completion_tokens / total_tokens / requests(进入管线的 chat 次数) / calls(chat 总调用，含门禁拒绝) / http_attempts(实际发出的 HTTP 尝试) / retries(已排期重试) / success / failed / cancelled / rejected_budget / invalid_outputs(最终以 invalid_json/schema_failed/bad_response 丢弃的次数)`。`reset_usage()` 全部清零并广播 `usage_updated`。

---

## 4. `tools/mock_llm_server.py` 说明

- 纯 Python 3 标准库（`http.server.ThreadingHTTPServer`），只监听 `127.0.0.1`（`--host` 可配），不对外发起任何网络请求。
- 启动：`python mock_llm_server.py --port <p> [--log <jsonl>] [--host 127.0.0.1] [--mode normal] [--hang-sec 20]`；就绪打印 `MOCK_LLM_READY host:port`；`POST /__shutdown` 优雅退出；`GET /health` 健康检查；`SIGTERM`/进程终止也可用。
- 接口：`POST /v1/chat/completions`（`/chat/completions` 也接受）；`POST /mock/<mode>/v1/chat/completions` 路径指定模式。
- 模式选择优先级：请求头 `X-Mock-Mode` > 查询参数 `?mode=` > 路径 `/mock/<mode>/…` > 服务默认 `--mode`。

| 模式 | 行为 |
|---|---|
| `normal` | 200；`content` = 合法 action JSON `{"action":"talk","params":{"target_kind":"none","message":"mock ok"},"reason":"mock_normal","speech":"mock ok"}`；`usage = {40, 20, 60}` |
| `timeout` | 挂住不响应（最多 `--hang-sec` 秒；收到 shutdown 立即放手） |
| `rate_limit_429` | 429 `rate_limit_error`（可重试） |
| `server_500` | 500 `server_error`（可重试） |
| `invalid_json` | 200 但响应体是坏 JSON（`{"choices": [ this is definitely not valid json`） |
| `schema_fail` | 200；`content` = `{"action":"set_hp","params":{"hp":99999}}`（不在白名单/缺必需字段）；`usage = {10, 5, 15}` |
| `disconnect` | 直接 `shutdown+close` 连接，不发任何响应 |
| `quota` | 429 `insufficient_quota`（不可重试） |
| `auth_401` | 401 `invalid_api_key`（不可重试） |

- 日志（`--log`，JSONL）：每请求一行 `{seq, ts, event:"request", method, path, query, mode, has_auth, auth_scheme, auth_len, content_type, body_bytes, body_summary}`；`body_summary = {parse_ok, model, n_messages, roles, content_chars, max_tokens, temperature, stream, body_keys, body_has_key_field}`（**不记消息正文、不记任何 Key 明文/密文**；`Authorization` 只记 bool、scheme、长度）；另有 `server_start / shutdown_request / server_stop` 事件行。访问日志静默（不往 stdout/stderr 打日志）。

---

## 5. 验收与实测数字

### 5.1 全量回归（`logs\acceptance_20261219_175241.log`，`logs\godot_stderr_20261219_175241.log`）

命令：`cd D:\GameDev\project\ashland\src; pwsh -NoProfile -File .\tools\run_acceptance.ps1`（12 步，耗时约 112 s，退出码 0）

```
== Step 1..12 全部 exit=0
== ACCEPTANCE M1: ALL PASS (PASS 256 / FAIL 0) ==
== ACCEPTANCE M2: ALL PASS (PASS 347 / FAIL 0) ==
== ACCEPTANCE M3 ART: ALL PASS (PASS 47 / FAIL 0) ==
== M3 mouse selftest 结束：PASS（PASS 23 / FAIL 0）==
== M3 world selftest 结束：PASS（PASS 32 / FAIL 0）==
== M3 fx selftest 结束：PASS（PASS 34 / FAIL 0）==
== ACCEPTANCE M4 PLAY: ALL PASS (PASS 149 / FAIL 0) ==
== M4 menu selftest 结束：PASS（PASS 80 / FAIL 0）==
== M4 items selftest 结束：PASS（PASS 73 / FAIL 0）==
== M4 terrain selftest 结束：PASS（PASS 109 / FAIL 0）==
== M5-B BRIDGE selftest 断言：233（失败 0）==
== M5-B BRIDGE selftest 结束：PASS ==
RUN_ACCEPTANCE: PASS
```

- 旧 10 步合计 **1150 / 0**（256+347+47+23+32+34+149+80+73+109），与改名前基线（`logs\acceptance_20261219_170449.log`）逐项一致、原数不降；
- 新第 12 步 **233 / 0**；全量合计 **1383 / 0**；
- `godot_stderr_20261219_175241.log`：`== [step12 M5-B BRIDGE] exit=0 stderr_lines=0 ==`；其余 stderr 行仅为既有预期项（step2 402 行 / step3 42 行，与旧日志同型：M1/M2 故意坏数据的 `[Config]` 块与 SaveSystem 三类警告，被 `Get-UnexpectedIssues` 过滤）；未过滤 ERROR/WARNING = 0（runner 门禁通过）。

### 5.2 第 12 步分节断言数（同日志，`[PASS]` 计数 / `[FAIL]` 0）

| 节 | 内容 | 断言数 |
|---|---|---:|
| 1 | 静态 / 接线守卫（project.godot 7 项 autoload、错误码 12 个、信号 7 个、`scripts/ai/*.gd` 禁词守卫含新文件、LlmDecisionSource 无直接网络/Key、mock 脚本存在） | 11 |
| 2 | 配置 / 就绪门禁（provider 9 键 + 退避三键、configure/reset_config、无 Key → config_error、非法 base_url → config_error、未发 HTTP） | 15 |
| 3 | Key 安全（DPAPI 落盘/无明文/无 base64/可回解、非 ASCII 拒绝、clear 删除 + key_state_changed、api_key_env 不落盘） | 20 |
| 4 | normal 全链路（chat_started / chat_completed / decision.schema / usage 40-20-60 真实累计 / attempts=1 / mock 日志 has_auth+auth_len+body 摘要无 Key / 调试日志无 Key / redact） | 26 |
| 5 | 故障路径（7 条 + 附加 4 条：auth_401、disconnect、max_retries=0、closed_port 不可达端口；含重试次数/attempt 序号/退避码/delay>0/耗时窗口/mock 计数/usage 变化/恢复 normal） | 111 |
| 6 | cancel（在途、退避等待期、重复/未知 id、无迟到信号） | 11 |
| 7 | Token 预算（预算内成功、用尽 → budget_exceeded attempts=0 不发 HTTP、budget_exceeded(60,60) 信号、置 0 恢复、reset_usage） | 9 |
| 8 | LlmDecisionSource（normal → decision_received/meta/callback/current_decision；schema_fail 与 invalid_json → decision_failed + invalid_outputs=2 且不覆盖当前动作；cancel → cancelled；stats） | 22 |
| 9 | 节点退出清理（独立实例在途 pending=1 → free 无报错；清理探针可能写的 byok_key.dat） | 3 |
| 10 | 收尾（reset_config/reset_usage、byok_key.dat 还原到测试前状态、mock 优雅回收无孤儿进程、临时日志清理） | 5 |

### 5.3 分路径实测（同日志第 12 步的 `[PASS]` 行）

| 路径 | 期望 code | attempts（含首次） | retry_scheduled | 失败总耗时（实测） | mock 实收请求 |
|---|---|---:|---:|---:|---:|
| timeout（单次 0.3s，退避 0.05→0.10） | `timeout` | 3 | 2（delay 0.05 / 0.10） | 1041 ms | 3 |
| rate_limit_429 | `rate_limit` | 3 | 2 | 257 ms | 3 |
| server_500 | `server_error` | 3 | 2 | 245 ms | 3 |
| invalid_json | `invalid_json` | 3 | 2 | 252 ms | 3（usage 不增长、invalid_outputs +1） |
| schema_fail（真 usage 15/次） | `schema_failed` | 3 | 2 | 245 ms | 3（usage +30/+15/+45） |
| network_unresolvable（DNS 解析失败主机名） | `network` | 3 | 2 | 445 ms | 0 |
| closed_port（127.0.0.1 无监听空闲端口，max_retries=1） | `timeout`（见 §7 说明） | 2 | 1 | 571 ms | 0 |
| quota（429 insufficient_quota） | `quota_exceeded` | 1 | 0 | 24 ms | 1 |
| auth_401 | `http_auth` | 1 | 0 | 29 ms | 1 |
| disconnect（服务端直接断连） | `network` | 3 | 2 | 245 ms | 3 |
| server_500 + max_retries=0 | `server_error` | 1 | 0 | 30 ms | 1 |
| normal（恢复） | `chat_completed` | 1 | 0 | — | 1 |
| normal 同步耗时证据 | `chat()` 同步返回 **3 ms**，完成信号在发起后 **29 ms** 到达 | | | | |
| cancel 同步耗时证据 | `cancel(rid)` 返回 true 耗时 **1 ms**；取消后 0.45 s 观察窗无迟到信号 | | | | |

### 5.4 导出与冒烟

- 导出：`& $g --headless --path D:\GameDev\project\ashland\src --export-release "Windows Desktop" D:\GameDev\project\ashland\build\ashland.exe` → 退出码 0，stderr 空。
- 产物：`build\ashland.exe` **124,917,832 字节**，2026-12-19 17:54:59，SHA256 `B040F70B4EB55EC872C1F876BCE584EE9E22BE6B1BD45D7BE52FAD1F612EA09A`（较上版 124,854,240 字节增大 ~63.6 KB：新增 autoload/自测/mock 脚本等进包）。
- 冒烟：`build\ashland.exe --headless --quit-after 90` → **exit 0**，stderr **0 行**；stdout 2 行（引擎横幅 + `[ByokBridge] ByokBridge 就绪：config=… base_url_set=否 model_set=否 timeout=10.00 max_retries=2 backoff=0.500/2.000x4.000 budget=0 key=无 storage=dpapi`）。

### 5.5 其它核对

- `config.gd` 新键校验探针（临时脚本，已删）：`retry_backoff_sec=-1` / `mult=0.5` / `max=-0.1` / `max<sec` / `budget_tokens=-5` 均 `load_all() == false` 并给出对应中文错误；原文件与三键缺省的旧文件均 `true`。
- 自测隔离：开测前备份 `user://byok_key.dat`（本机原本不存在）→ 结束核对文件不存在；`bridge.reset_config()/reset_usage()`、环境变量清空；mock 进程 PID 记踪 → `POST /__shutdown` 优雅退出（日志中 `优雅退出=true`）→ 结束后系统 `python` 进程数 0（无孤儿）。
- 自测在过程中（17:50 左右）单跑 2 次定位问题后定稿，正式数字只取 17:52:41 runner 这份 log。

---

## 6. 遗留 / 未做（明确）

1. **只到 B1**：B2–B4 全部未做（`persona.json`、四层提示词组装器、决策管线接管 `companion_agent`、心跳/事件/内部驱动、三层记忆与压缩、存档 schema 迁移、台词库、预算面板与省钱/标准/狂暴三档、降级 UI/重连补记忆、人设入口 UI/设置页接线）。`LlmDecisionSource` 目前没有人调用（`companion_agent` 未接，按任务边界）。
2. **真实 Key / 真实服务未实测**：本步"不碰真 Key"，`base_url`/`model` 为空、`mode` 仍为 `local`；火山方舟 / DeepSeek / Ollama 的真实连通性与超时参数需 B4（用户提供 Key 后）实测，届时标"待实测"的项逐条转正。
3. **`mode` 开关未接**：`ai_config.mode == "local"` 未改；"何时从本地行为树切到 API、失败如何回退本地"属 B2/B4 管线职责。
4. **`HTTPRequest.timeout` 只能给出 `RESULT_TIMEOUT`**：本机 Windows 对 loopback 关闭端口不立刻回 RST（裸 TCP 实测 `STATUS_CONNECTING` 挂住），Godot 表现为 `RESULT_TIMEOUT(13)` → 归类 `timeout`；在会立刻回 RST 的机器上为 `RESULT_CANT_CONNECT(2)` → `network`。两种都属"不可达 → 重试后降级"，B4 降级到本地行为树时二者同等处理。
5. **DPAPI 依赖 PowerShell 子进程**：`set_api_key` 与本机存在密文时的 `_ready` 解密为同步等待（约 0.5 s，主线程阻塞仅用于 Key 读写，不在 chat 路径上）；若目标机被策略禁止起 PowerShell 会降级为"仅内存 Key（本次会话有效）"，需在设置页提示（B4 UI 项）。
6. **`_run_powershell` 用 `OS.delay_msec(10)` 轮询**：仅 Key 操作用；未做异步化，避免为低频路径引入复杂度。
7. **`bad_response` 分支**在 selftest 中只通过 `LlmDecisionSource` 的防御分支与代码审阅覆盖，mock 未提供对应模式（7 条要求故障路径不含此码）。
8. **多槽位 / 多 Key**：契约 §0.5 的 4 槽位预留未做，Bridge 仅单 Key 单配置（覆盖式 `configure`）。

---

## 7. 证据文件索引

| 文件 | 内容 |
|---|---|
| `logs\acceptance_20261219_175241.log` | 12 步全量验收输出，`RUN_ACCEPTANCE: PASS`，1383/0（旧 1150 + 新 233） |
| `logs\godot_stderr_20261219_175241.log` | 各步 stderr 归档；step12 `exit=0 stderr_lines=0` |
| `logs\acceptance_20261219_170449.log` | B1 之前基线（1150/0，用于比对原数不降） |
| `build\ashland.exe` | 重导出（124,917,832 B，17:54:59） |
---

## 8. P0 补记（2026-12-19 晚）：B1 mock 首请求时序失败修复（测试隔离修复）

**失败证据**：`logs\acceptance_20261219_184648.log` —— M5-B BRIDGE 233 断言行 2 败：`[FAIL] payload.attempts == 1`、`[FAIL] get_usage 计数：requests=1 http_attempts=1 success=1 retries=0 failed=0`；同一份日志显示 `req_4 失败 code=timeout，0.050s 后重试`，且 mock 请求日志里只收到 **1 次**请求（首 attempt 根本没发出去）。

**根因（二分探针定位，非猜测）**：**不是** mock 首请求冷启动慢。真因是测试自身在同一帧里同步调了 3 次 `_sec_key()`（每次 `set_api_key`/`clear_api_key` 的 DPAPI 走 PowerShell 子进程约 0.45–0.5 s，3 次累计 ≥1.5 s）→ 下一次 `_process` 的帧间隔 delta ≥ 首条请求的 `timeout_sec=1.5` → Godot `HTTPRequest` 内部超时 Timer（`timer->start(timeout)`，每帧扣 `get_process_delta_time()`）在第一帧就被扣到归零 → 直接 `RESULT_TIMEOUT` → 自动重试 → `attempts=2`。属窗口边缘（负载/时序稍变即触发；17:52:41 那份全量通过是没踩进窗口）。

**修法（只改测试 `src\tools\_selftest_m5b_bridge.gd`，生产代码 `byok_bridge.gd` 零改动；断言只增不减、原断言不放宽）**：
- 新增 `_settle_frames(n=3, wait_sec=0.08)`：`await create_timer(wait_sec)` + 若干 `process_frame`，把 DPAPI 造成的大帧 delta 吃掉。
- 新增 `_prewarm_mock()`：`reset_config()/reset_usage()` → 内存假 Key（`bridge.set("_api_key", TEST_KEY)`）→ `configure({timeout: 4.0, max_retries: 0})` → 最多 4 次 `chat()` normal 预热并等 `chat_completed` 到达（每轮先 `_settle_frames(2, 0.02)`），收尾再 `reset_usage()+reset_config()`；返回 `{ok, attempts, tries, ms, last}`。
- `_run()` 顺序改为：`_start_mock → _sec_key() → _settle_frames() → _prewarm_mock() → 断言 → _sec_normal()`；`_sec_normal()` 开头追加 `await _settle_frames(1, 0.02)`。
- 新断言 2 条（233 → **235**）：① 预热握手完成（`chat_completed` 到达）② mock 侧已真实收到预热请求（count=1）。
- 两条原 FAIL 断言**一字未放宽**，只在 detail 里追加实测值：`payload.attempts == 1（实测 1）`、`get_usage 计数：requests=1 http_attempts=1 success=1 retries=0 failed=0（实测 requests=1 http_attempts=1 success=1 retries=0 failed=0）`。

**实测（真实数字来自日志）**：
- 单跑留档：`logs\m5b_p0_bridge_selftest_20261219_200909.log`（exit 0、stderr 0 行）——`[INFO] mock 预热握手：完成（tries=1 attempts=1 耗时 62ms）`；`[INFO] normal 完成：chat 同步 2ms，完成信号在发起后 28ms 到达`；`payload.attempts == 1（实测 1）`；`get_usage 计数：requests=1 http_attempts=1 success=1 retries=0 failed=0（实测 …）`；`== M5-B BRIDGE selftest 断言：235（失败 0）==`；`== M5-B BRIDGE selftest 结束：PASS ==`。
- 全量回归：`logs\acceptance_20261219_204836.log` → `RUN_ACCEPTANCE: PASS`（16 步：旧 11 步 1150 + M5-B BRIDGE 235 + 新 4 步 DATA 118 / P2 170 / AGENT 165 / RULES 57 = **1926 断言 / 0 失败**）；第 12 步 M5-B BRIDGE `235（失败 0）PASS`、stderr 0 行（`logs\godot_stderr_20261219_204836.log`）。详见 `docs\m5b_dev_integration_report_20261219.md` §0。