# S0 · Ark Provider 改造（模型配置 + Token 流水）开发回执

- 日期：2026-12-23
- 仓库：`D:\GameDev\project\ashland`，分支 main
- 开工令：host 66 号排队单（MAP1 复核通过后从 Ark-A1 起手）；排期真源 `handoff/ark_provider_plan_20261223.md`（commit `220b2a4`）；需求来源 `档案室/04_审计/66_需求_Ark模型配置与Token流水_20261223.md`
- 结论：**Ark-A1 内核 / A2 UI / A3 验收 全部落地：A1 `781f750`（tag `s0-ark-a1`）+ A2 `6bfb35b`（tag `s0-ark-a2`）+ 本回执与证据（A3 commit，tag `s0-ark-a3`）。新单测 `model_provider_test` **PASS 108 / FAIL 0**、`model_ui_test` **PASS 64 / FAIL 0**；全回归 **21/21 套全 PASS**（`regress/_regress_result.txt` 21 行 exit=0）；`data_separation_test` PASS 55/0（41 文件 / 1184 命中 / 899 条 whitelist 对账一致）；假 key 在流水/日志/证据/配置 0 命中（仅出现在 tests 的假 key 常量里）。host 实机 5 条（需真 key）待 host 自测。**

## 1. 三个 commit

| 阶段 | 哈希 | 标题 | 主要内容 |
|---|---|---|---|
| A1 内核 | `781f750`（tag `s0-ark-a1`） | S0 Ark-A1 内核: provider 表 + InferenceClient 泛化 + gateway provider/ledger 分支 + TokenLedger + main/proc 分档 + model_provider_test | `project/config/model_providers.json`（新）、`bridge/http_client.gd`、`bridge/model_gateway.gd`、`systems/token_ledger.gd`(+`.uid`)、`main.gd`（先 configure gateway 再按 provider 启 proc）、`tests/model_provider_test.gd`（新）、`tests/data_separation_test.gd`（status 断言容忍 `planner_confirmed`）、`project/config/hardcode_whitelist.json`（+5 engine） |
| A2 UI | `6bfb35b`（tag `s0-ark-a2`） | S0 Ark-A2 UI: 模型配置窗 ModelConfigUi + Token 流水窗 TokenLedgerUi + main 接线 + UI headless 冒烟 + 白名单补录 | `ui/model_config_ui.gd`(+`.uid`，新)、`ui/token_ledger_ui.gd`(+`.uid`，新)、`systems/token_ledger.gd`（+`clear_today()`）、`main.gd`（两 UI 变量/实例化/configure）、`tests/model_ui_test.gd`（新）、`project/qa/tools/build_data_sep_whitelist.py`（FILE_CLASS +2 ui 行）、`project/config/hardcode_whitelist.json`（+30 ui，stats 41/1184/899）、证据 `model_ui_test/` + `regress/{wp1,data_separation,s0_no_memory_gate}` 等 |
| A3 验收 | 本回执所在 commit（tag `s0-ark-a3`） | S0 Ark-A3 验收: 全回归 21 套 + 白名单复扫证据 + 回执 | `handoff/s0_dev_receipt_ark_provider.md`（本文件）、`project/qa/gates/S0_ARK_PROVIDER_20261223/**`（全 21 套 regress + model_provider_test / model_ui_test / rescan_after.json） |

## 2. 交付内容（按文件）

### 2.1 `project/config/model_providers.json`（新，非密钥，进 repo）
- `schema_version: 1`、`default_provider: "local"`、`connection_test: {max_tokens: 8, prompt: "ping"}`。
- `providers.local`：`label`、`base_url http://127.0.0.1`、`port_from: proc_manager`、`path /v1/chat/completions`、`timeout_ms 30000`、`body_extras ["cache_prompt","seed"]`、`supports_response_format true`、`requires_key false`、`models []`。
- `providers.ark`：`label 火山方舟（Ark）`、`base_url https://ark.cn-beijing.volces.com/api/v3`、`path /chat/completions`、`timeout_ms 30000`、`body_extras []`、`supports_response_format true`、`requires_key true`、`models []`（**14 模型空表**，格式 `[{id,label,note}]`，由 host/GLM 填；空表时 UI 走「手填 model id」兜底）。
- 表内**不出现** `api_key` 字段/字面（grep 0 命中）；key 只写 `user://model_provider.json`。

### 2.2 `bridge/http_client.gd`（InferenceClient 泛化）
- `submit()` 把 `options.endpoint`（duplicate）与 `options.model` 带进 req；`_do_request` 按 endpoint：`scheme == "https"` → `http.connect_to_host(host, port, TLSOptions.client())`；http 原样；headers 带 `Authorization: Bearer <token>` + `ep.headers`；`endpoint` 空或 `use_proc_manager=true` → 旧 local 行为（host 127.0.0.1、port/token 现取 `proc_manager`），**local 零差异**。
- payload：`messages / max_tokens / temperature / stream:false` + `model`（非空才带）；`cache_prompt` 仅 `body_extras` 含它才带；`seed>=0` 且 `body_extras` 含 `"seed"` 才带；`response_format` 按 `send_response_format`。**ark 不带 `cache_prompt`/`seed`**。
- 响应：`choices[0].message.content`；`usage` 缺/空 → `usage_missing=true` 且 tok 全 0（**不自估**）；`total_tokens` 取 `usage.total_tokens`，缺则 in+out；`timings` 逻辑不变。返回 dict 旧字段名不变，新增 `provider/model/usage_missing/total_tok`。

### 2.3 `bridge/model_gateway.gd`（provider 分支 + 单点记账）
- 常量：`CFG_PROVIDERS="model_providers.json"`、`DEFAULT_USER_OVERRIDE="user://model_provider.json"`、`PROVIDER_LOCAL/ARK`、`DEFAULT_HTTP_PORT 80`、`DEFAULT_HTTPS_PORT 443`。
- 读表 + `user://` 覆盖（优先级 **user > config**；`--script` 模式默认忽略覆盖保回归确定性，user args `--use-user-provider` 可开）；`effective_conf(id)`（base_url/model/timeout_ms/path 非空才覆盖；`api_key` 可用空串清）。
- API：`providers_list()`、`provider_models(pid)`、`current_provider()`、`current_model()`、`set_provider(p_id, opts, persist=true)` 热切换（写 user:// + `_apply_provider` + `provider_changed` 信号）、`reset_provider_defaults()`、`save_user_override()`、`llm_not_ready_reason(pid)`（local 旧逻辑；ark：缺少 API Key / 未选择模型 / 缺少 Base URL）、`static parse_base_url(u)`、`_build_endpoint(conf,pid)`、`request_connection_test(pid)`（max_tokens 读 `connection_test.max_tokens`、temperature 0.0、单条 user prompt、`meta.kind="connection_test"`）、`llm_ready()` 分支（manual 恒 true；非 local 看 `llm_not_ready_reason()==""`；local 旧逻辑）。
- `_submit_built`：manual 旧路不变；非 local 删 `cache_prompt/seed`，带 `endpoint` + `model`；`inference.request_timeout_ms` 取 provider `timeout_ms`。
- `_on_response` 顶部**单点记账**：`in_flight--` 后立即 `_record_ledger(res)`（ok / timeout / error / 迟到回包都记；失败 tok=0）；`meta.kind=="connection_test"` → emit `connection_test_result(_connection_test_summary(res))` 后 return（不进 SchemaGate/搭子输出）。
- `main.gd` 联动：先 `gateway.configure(...)` 再 `gateway.auto_start_proc = (not script_mode) or force_llm; if gateway.should_start_proc(script_mode, force_llm): proc_manager.start_async()` → **ark 档不启 llama-server，local 档旧行为不变**；`set_provider` 切回 local 且 state ∈ {IDLE, STOPPED} 时按需 `start_async()`。
- `stats_snapshot()` 增 `provider/model/provider_switches/ledger_path`；SchemaGate / fallback / framework_log 11 字段**原样未动**。

### 2.4 `systems/token_ledger.gd`（新，`class_name TokenLedger extends RefCounted`）
- 文件：`user://token_ledger.jsonl`（append 一行一 JSON）；测试可用 `--token-ledger=<path>` / `set_path()` 隔离到 tmp。
- 行字段**白名单**：`ts, provider, model, prompt_tokens, completion_tokens, total_tokens, lat_ms, result, usage_missing[, error≤60]`；多余字段丢弃 → **绝不含 key / prompt / 回复正文**。
- `summary()` → `{path, today_date, session, today, write_error}`（session = 内存累计；today = 启动读当日行聚合 + 每次追加同步）；`read_rows(limit, today_only)`；`clear_today()`（重写文件剔除当日行、本日归零、返回删除行数，保留其它日期）；`today_str()` / `ERROR_MAX_CHARS 60` / `MIN_PER_HOUR 60`。

### 2.5 `ui/model_config_ui.gd`（新，`class_name ModelConfigUi extends CanvasLayer`）
- 入口：右下角屏幕按钮 `[模型配置]`（`ModelConfigToggle`，pos 1138,88）。**键位留口**：`toggle_keycode=0`（不占键，待 GLM 在 S0 操作规范定）；`try_toggle(event)` 供 main 收到 GLM 键位后赋值即可用。
- 面板（首次 `open()` 懒建）：Provider 下拉（local / ark）、Base URL、**API Key**（`LineEdit.secret=true` 掩码输入；已存只显示 `sk-****末4` 占位 + `KeyHintLabel`；「清除 Key」→ `set_provider(pid,{api_key:""})`）、模型下拉（表有 models 时列 `label`；表空时仅「（手填 model id →）」项）+ 手填 `ModelEdit`、超时 ms、**免费额度提示**（`models[].note`；空表显示「待 host 填 14 个 model id + 额度提示；当前手填 id」）、`保存并生效` / `测试连接` / `恢复默认` / `关闭`、「当前生效：provider / model ｜ 就绪/未就绪：缘由」、**一行状态**（`clip_text`，不弹窗不刷屏）。
- 行为：保存/测试前先 `collect_opts()` 落盘并热生效（`set_provider(pid, opts, true)` → `user://model_provider.json`）；保存后 key 输入框清空；测试连接走 `request_connection_test(pid)` → `connection_test_result` 信号 → `✓ 连接成功 … lat/tokens` 或 `✗ 连接失败：humanize_error(401/403/404/429/timeout/connect_err/no_port/bad_json)`；manual_submit / 缺 key 时不发真请求，只给一行 ✗ 提示。
- **懒建面板**：`configure()` 不建控件（OptionButton 的 PopupMenu 自带 Timer 子节点，若启动即建会进主场景树、踩 `wp1_input_test`「场景树无 Timer」门禁）；首次 `open()` 才建 + `_refresh()`。

### 2.6 `ui/token_ledger_ui.gd`（新，`class_name TokenLedgerUi extends CanvasLayer`）
- 入口：右下角屏幕按钮 `[Token 流水]`（`TokenLedgerToggle`，pos 1138,120）；`toggle_keycode=0` 同上留口。
- 面板：本会话 / 本日两行汇总（调用次数、ok/timeout/error、tokens 入/出/合计、usage_missing、平均/最大延迟）+ `ScrollContainer` 明细（最新在上，最多 200 行，每行 `HH:MM:SS provider/model in/out/tot ms result [error] ⚠usage_missing`；空态一行提示）+ `刷新` / `清空本日`（**二次确认**：首点按钮变「再点一次确认清空」→ 再点 `clear_today()`）/ `关闭`。

### 2.7 测试
- `tests/model_provider_test.gd`（A1 新，headless，本机回环 `TCPServer 127.0.0.1:0` mock，**不打真网**）：§1 读表 / §2 覆盖优先级、llm_ready、`--token-ledger` 隔离 / §3 热切换、恢复默认、auto_start、script 忽略覆盖 / §4 `parse_base_url` / `_build_endpoint` / §5 mock 回环（ark 请求行 `POST /api/v3/chat/completions`、Bearer、payload.model、无 cache_prompt/seed、usage 12/7/19→ledger 行；无 usage→usage_missing+tok0；401→error 行 + fallback；timeout→timeout 行；connection_test 信号不进 gate；local no_port 失败行）/ §6 TokenLedger 白名单、汇总、新实例 today 聚合、截断 60、grep / §7 manual_submit 旧路径（id 900001、不产 ledger 行、`_mk_res` 旧字段名保留）/ §8 key grep（ledger/submitted_log/stats/证据 0 命中）。
- `tests/model_ui_test.gd`（A2 新，headless，`manual_submit=true`，tmp 隔离 override/ledger）：UI 开关/键位留口、Provider 切换、Base URL、掩码 secret、保存热生效、手填/下拉 model、免费额度提示、恢复默认、清除 Key、测试连接 manual/缺 key 提示 + 模拟 `connection_test_result` ✓/✗ 文案、一行状态、流水明细/汇总/清空二次确认、静态格式化、证据 grep 假 key 0 命中。

## 3. 证据目录（`project/qa/gates/S0_ARK_PROVIDER_20261223/`，117 文件）

- `regress/_regress_result.txt`（21 行，全 exit=0）+ `regress/<test>/{out.log,err.log(+可能空),framework_log.jsonl,<summary>.json}` × 21
- `model_provider_test/{out.log, model_provider_test.json}`
- `model_ui_test/{out.log, model_ui_test.json}`
- `rescan_after.json`（`scan_hardcode.py project\godot` 最终复扫：41 文件 / 1184 命中）

## 4. 实跑数字（串行，同一时刻仅一个 Godot 进程；`--log-file=` 隔离）

### 4.1 新单测
| 套件 | 命令要点 | 结果 |
|---|---|---|
| model_provider_test | `--headless --path project\godot --script res://tests/model_provider_test.gd -- --token-ledger=<tmp>\ledger_mp.jsonl --evidence=<gate>\model_provider_test` | **PASS 108 / FAIL 0**，exit 0 |
| model_ui_test | `--headless --path project\godot --script res://tests/model_ui_test.gd -- --token-ledger=<tmp>\ledger.jsonl --evidence=<gate>\model_ui_test` | **PASS 64 / FAIL 0**，exit 0 |

> 说明：两份证据 JSON 的 `passes` 为**写证据时点**的计数（A1 json 106 / A2 json 63），写 json 之后还有 2 条 / 1 条终检断言（含「证据文件 grep 假 key 0 命中」）；**以 `out.log` 末行 `PASS 108 / FAIL 0`、`PASS 64 / FAIL 0` 为准**。

### 4.2 全回归 21 套（`regress/_regress_result.txt` 行原文）
| 套件 | 结果 | ms |
|---|---|---|
| wp0_smoke | PASS 26 / FAIL 0 | 13427 |
| wp1_input_test | PASS 92 / FAIL 0 | 11046 |
| wp4_gate_test | PASS 40 / FAIL 0 | 3730 |
| wp5_macro_test | PASS 105 / FAIL 0 | 46439 |
| wp6_fallback_test | PASS 148 / FAIL 0 | 135477 |
| wp6_5_ai_ops_test | PASS 96 / FAIL 0 | 33112 |
| wp7_direct_test | PASS 43 / FAIL 0 | 130189 |
| wp8_aliveness_test | PASS 155 / FAIL 0 | 3584 |
| wp9a_art_test | PASS 57 / FAIL 0 | 6760 |
| data_separation_test | PASS 55 / FAIL 0 | 17623 |
| s0_partner_behavior_test | PASS 42 / FAIL 0 | 55478 |
| wp9_batch1_test | PASS 54 / FAIL 0 | 28744 |
| wp9_batch2_test | PASS 78 / FAIL 0 | 42804 |
| wp9_batch3_test | PASS 79 / FAIL 0 | 45575 |
| s0_no_memory_gate_test | PASS 5 / FAIL 0 | 3031 |
| map1_profile_test | PASS 48 / FAIL 0 | 1128 |
| map1_camera_test | PASS 22 / FAIL 0 | 6318 |
| map1_click_align_test | PASS 14 / FAIL 0 | 6718 |
| map1_walk_test | PASS 32 / FAIL 0 | 11675 |
| map1_spawn_test | PASS 29 / FAIL 0 | 20606 |
| map1_threat_test | PASS 15 / FAIL 0 | 27574 |

- 驱动：`& .\project\qa\tools\run_regress_map1.ps1 -Base "D:\GameDev\project\ashland\project\qa\gates\S0_ARK_PROVIDER_20261223\regress"`（21 行全 exit=0）。
- 过程中发现并修掉的回归：**A2 首版 `configure()` 立即建面板** → `ModelConfigUi` 的 OptionButton 内部 PopupMenu 带 Timer 子节点进主场景树 → `wp1_input_test` 「场景树内无 Timer 节点」FAIL（91/1）；改为**首次 `open()` 懒建面板** 后 wp1 复绿 92/0，并已 amend 进 A2 commit `6bfb35b`。

## 5. 数据分离白名单复扫

- `python project\qa\tools\scan_hardcode.py project\godot ...\rescan_after.json` → **files 41 / hits 1184**。
- 白名单新增：A1 5 条 engine（gateway `DEFAULT_HTTP_PORT 80` / `DEFAULT_HTTPS_PORT 443` / `request_connection_test() 0.0`；token_ledger `ERROR_MAX_CHARS 60` / `MIN_PER_HOUR 60`）；A2 30 条 ui（`ui/model_config_ui.gd` 18 + `ui/token_ledger_ui.gd` 12；UI 布局/字号/坐标，去重后 30 个 file|symbol|value 键）；`build_data_sep_whitelist.py` FILE_CLASS 增两行（ui）。
- stats：**files_scanned 41 / hits 1184 / entries 899**，by_class `{engine 494, ui 156, presentation 184, s1_deferred 48, tolerance 17}`。
- `data_separation_test`：**PASS 55 / FAIL 0**（未入册 0；白名单失效 0；files 41==41 / hits 1184==1184 对账一致）。
- 另：`tests/data_separation_test.gd` 对 `project/config/s0_exec_rules.json` 的 `status` 断言改为容忍 `["dev_default_pending_glm", "planner_confirmed"]`（GLM 回执 65 把该未提交文件改成 `planner_confirmed`，属他人改动，工程不代改）。

## 6. key 安全核查

- `project/config/model_providers.json`：`api_key` 字面 **0 命中**。
- 证据目录 `project/qa/gates/S0_ARK_PROVIDER_20261223/**`：`sk-FAKE` **0 命中**（117 文件）。
- 流水 `user://token_ledger.jsonl`（测试用 tmp 隔离）：行字段仅白名单 10 键，`model_provider_test` §6/§8 已断言 ledger / submitted_log / stats / 证据 grep 假 key 0 命中。
- 仓库内 `sk-FAKE` 仅出现在两份 **tests 的假 key 常量**（`tests/model_provider_test.gd`、`tests/model_ui_test.gd`，`sk-FAKE-…-DO-NOT-LEAK`，非真 key）；真 key 不进 repo / config / 日志 / 证据。
- 本机 host 真账 `user://token_ledger.jsonl` 未被测试写入（测试用 `--token-ledger=<tmp>` / `set_path`）。

## 7. host 实机待办（需真 key，host 自测 5 条）

1. 启动游戏（`local` 默认档）→ 右下角点 `[模型配置]` → Provider 选 `火山方舟（Ark）` → 粘贴自己的 API Key → 模型下拉选 14 模型之一或**手填 model id**（`模型` 右侧输入框）→ 点 `保存并生效`（写 `user://model_provider.json`，key 框清空，已存只显 `sk-****末4`）。
2. 点 `测试连接` → 期望一行 `✓ 连接成功 ark / <model> · <ms> ms · tokens 8+x=y`（或 `usage 缺失（tokens 未计）`）。
3. 实机跑一次真实推理（AI 搭子说话/吹哨宏）→ 点 `[Token 流水]` 看明细 1 行 + 本日汇总 tokens 与方舟控制台接口 usage 对账一致；`user://token_ledger.jsonl` 一行一 JSON（无 key / 正文）。
4. 兜底演练：断网 / 换错 key / 把超时压到很小 → 期望一行 `✗ 连接失败：连不上 / 鉴权失败（http_401）/ 超时`，**不弹窗不崩**，主流程走 fallback_pool；流水记 `error/timeout` 行 tokens=0。
5. 切回 `local` 保存 → 后台按需拉起本地 llama-server，旧 local 路径照常可跑（`[模型配置]` 当前生效显示 `local / … ｜ 就绪`）；再 grep 确认真 key 不在 repo/config/日志/证据。
6. （可选）把 14 个 Ark model id + 显示名 + 免费额度提示按 `models: [{id,label,note}]` 填进 `project/config/model_providers.json::providers.ark.models` 后，模型下拉与 `免费额度：…` 行自动显示，无需改代码。

## 8. 未决 / 留口（如实）

- **Ark 14 模型表**：`model_providers.json::ark.models` 仍为空表（host/GLM 未给 id/显示名/额度提示）；当前用「手填 model id」兜底，UI 免费额度显示「待 host 填」。
- **入口键位**：`toggle_keycode = 0`（不占键），两 UI 仅右下角按钮入口；待 GLM 在 S0 操作规范定键后 main 赋值即可（`try_toggle(event)` 已备）。
- **https/TLS**：`TLSOptions.client()` 路径仅**代码级**实现 + headless 无法真打 https 网；mock 用 `http://127.0.0.1` 回环。真 TLS 握手/证书校验留 host 实机第 2 步验证。
- **SSE 流式 / 多 provider 插件 / Freefall 两条**：按排期**不做**（SSE、Freefall 留 S1）。
- **证据 JSON passes 计数**：见 §4.1 说明（以 out.log 末行为准）。
- 未提交他人/禁项文件未混入本批 commit（`handoff/s0_map1_kickoff_*`、`s0_play_acceptance_defs_v1.md`、`project/config/{event_v0,s0_exec_rules,s0_partner,s1_buildings,s1_mood}.json`、`art/**`、`handoff/art_*`、`*_reviewer/`、`tests/*.uid`）。

## 9. 不做（与本单无关，未动）

不改 S0 玩法/数值/`pool_sentences`；不动 `framework_log` 11 字段；不把 key 写进 repo/config/证据；不上 SSE 流式；不做多 provider 插件体系；不动 MAP1 map_v1 逻辑；`project/config/s0_exec_rules.json` 等他人未提交改动不代改不 add。

—— 程序/底层架构（DeepSeek），2026-12-23