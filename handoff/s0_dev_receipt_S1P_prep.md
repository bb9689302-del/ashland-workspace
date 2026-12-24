# S0 · S1 起手前两条 prep（S1P-A Ark 12 模型表 + S1P-B T-070 #8 Ark 退出用例）开发回执

- 日期：2026-12-23
- 仓库：`D:\GameDev\project\ashland`，分支 main（基线 `e0e7d5b`）
- 开工令：host 拍板「不重测、直接 S1；主体等 GLM S1 口径/施工单，先做两条无设计依赖的 prep」；依据 `档案室\30_WORK\2026-W52\指令\T-070_首次实机测试_技术拆分_20261223.md` 与 `档案室\03_复盘与试玩\S0_首次实机测试记录_20261223.md`
- 范围：只做两条，独立 commit，不动别的（`build/ashland.exe` 删除与 stage_S0 Enter 行已由 host 提交 `e0e7d5b`）
- 结论：**S1P-A 已落地（`ark.models` 12 条：GLM-5.3-Flash 用 host 实测 id `glm-5-3-flash-260828`，其余 id=label=T-070 名不编日期后缀；`models_note` + `ui/model_config_ui.gd` 兜底文案 14→12）；`model_provider_test` PASS 116/0（原 108/0）、`model_ui_test` PASS 67/0（原 64/0）。S1P-B 已落地（`http_client.gd` 工作线程停机标志 + 队列残留 cancelled 不丢账 + `drain_results()`；`model_gateway.gd::shutdown()` 停线程→drain→逐条记 ledger→in_flight=0，幂等）；新建 `tests/ark_exit_test.gd` + `tests/ark_exit_child.gd`，PASS 59/0（ark 子进程退出 quit→exit 149 ms、shutdown 1 ms；local 123 ms / 3 ms；无 llama/python 残留）。`wp4_gate_test` 40/0、`data_separation_test` 55/0、`chat_input_test` 88/0、`wp5_macro` 105/0、`wp6_fallback` 148/0、`wp8_aliveness` 155/0；白名单复扫 42/1201/915 unreg 0 stale 0。**
- 未复绿/说明项（如实）：`wp4_async_test`（真 llama）3 次均 PASS 32 / FAIL 1，唯一 FAIL = 排空单次最大 drain ≤5 ms（5.934 / 7.690 / 11.318 ms）——**既有问题**（Ark-A1 起 `_record_ledger` 在主线程 drain 计时窗内同步 append；本机单次文件 append ~8–12 ms），WP10 基线同判据同样 FAIL，本次改动未触主线程路径；是否改 TokenLedger 记账方式待 host 定。`wp9_batch3_test` 77/2 FAIL（夜冻 −0.05℃/s、−1/s）系并行工作树里 GLM S1 校准对 `project/config/s0_status.json` 的未提交改动（−0.025 / −0.4），不属本单、不 add。
- 不写「S0 已封门」；G0-1/G0-6 正式档挂起待补。
- 证据门禁：`project/qa/gates/S0_S1P_20261223/`（`README.md`、`_result.txt`、`whitelist_reconcile.json`、`rescan_after.json`、`residual_processes.txt`、`ledger_append_probe.txt/.gd.txt`、各分项目录）。

## 1. commit

单个独立 commit（哈希见回传消息），标题：`S0 S1P prep: Ark 12 模型表 + 退出时 Ark 断开用例（T-070 #8）`

文件（仅以下）：
- `project/config/model_providers.json`（ark.models 12 条 + models_note）
- `project/godot/ui/model_config_ui.gd`（兜底文案 14→12）
- `project/godot/bridge/http_client.gd`、`project/godot/bridge/model_gateway.gd`
- `project/godot/tests/model_provider_test.gd`、`project/godot/tests/model_ui_test.gd`（断言同步）
- `project/godot/tests/ark_exit_test.gd`、`project/godot/tests/ark_exit_child.gd`（新；`.uid` 不入库）
- `project/qa/gates/S0_S1P_20261223/**`（新）
- `handoff/s0_dev_receipt_S1P_prep.md`（本文件）

未 add（他人/并行工作树）：`project/config/{event_v0,s0_exec_rules,s0_partner,s1_buildings,s1_mood,s0_map,s0_status,s1_world}.json`、`handoff/s0_map1_kickoff_20261223.md`、`handoff/s0_play_acceptance_defs_v1.md`、`project/qa/gates/S0_WP9_20261222/regress_final/**`、`art/**`、`*_reviewer/`、`tests/*.uid` 等。

## 2. S1P-A：Ark 12 模型表（T-070 清单，host 实测已开通 12 个）

`project/config/model_providers.json::providers.ark.models`（顺序即下拉顺序）：

| # | id | label | note |
|---|---|---|---|
| 0 | Doubao-Seed-2.1-lite | Doubao-Seed-2.1-lite | 免费额度 500,000；Model ID 以方舟控制台为准，带后缀请用『手填 model id』 |
| 1 | Doubao-Seed-2.1-turbo | Doubao-Seed-2.1-turbo | 同上 |
| 2 | Doubao-Seed-2.1-pro | Doubao-Seed-2.1-pro | 同上 |
| 3 | Doubao-Seed-2.0-lite | Doubao-Seed-2.0-lite | 同上 |
| 4 | DeepSeek-V4.1-Flash | DeepSeek-V4.1-Flash | 同上 |
| 5 | DeepSeek-V4.1-Flash 经济版 | DeepSeek-V4.1-Flash 经济版 | 同上 |
| 6 | DeepSeek-V4-Pro 正式版 | DeepSeek-V4-Pro 正式版 | 同上 |
| 7 | DeepSeek-V4-Flash 正式版 | DeepSeek-V4-Flash 正式版 | 同上 |
| 8 | Kimi-K3.1-Pro | Kimi-K3.1-Pro | 同上 |
| 9 | GLM-5.4 | GLM-5.4 | 同上 |
| 10 | **glm-5-3-flash-260828** | GLM-5.3-Flash | 免费额度 500,000（实测 id） |
| 11 | GLM-5.2 | GLM-5.2 | 同上（同 #0） |

- 已知实测 id 来源：host 本机 `user://token_ledger.jsonl` 的 `model` 字段（未读/未抄 `user://model_provider.json` 的 key）。
- 未开通的 20 个不填；缺省空表仍由「手填 model id」兜底（逻辑未删）。
- `models_note` = 「12 个已开通模型（各 500,000 免费额度；host 实机实测 2026-12-23 · T-070；未开通的 20 个不填），格式 [{id,label,note}]；除 GLM-5.3-Flash 填实测 id glm-5-3-flash-260828 外，其余 id 用 T-070 名，Model ID 以方舟控制台为准，带后缀请用『手填 model id』；缺省空表时由手填 model id 兜底」。
- `project/godot/ui/model_config_ui.gd` 兜底文案「14 个模型」→「12 个模型」（唯一改动）。
- 测试同步（属合理修正）：`model_provider_test.gd` 原「ark.models 缺省空表」断言 → 12 模型表 8 条断言（条数/顺序/显示名/id=名不编后缀/GLM-5.3-Flash 行精确匹配/note 含免费额度/非实测行含手填提示/models_note 含 12 不含 14）+ `provider_models("ark")` 12 条 → **116/0**；`model_ui_test.gd` 原「空表→仅手填 1 项」→ 12 模型 + 手填 = 13 项（index10=`glm-5-3-flash-260828`、index11=GLM-5.2、index12 手填）、未选额度行含「手填」「12 个」、选 index10 同步实测 id、选手填清空回提示 → **67/0**。
- 备注：`project/build/stage_S0/` 旧打包内 config 仍是旧表，按 T-070「下次打包带上」，本轮不重打包。

## 3. S1P-B：退出时 Ark 云端断开用例（T-070 #8）

### 3.1 `bridge/http_client.gd`（最小修：停机不再等阻塞 HTTP）
- 新增 `_stop_now()`（加锁读 `_stop_requested`）与 `drain_results()`（一次取回 `_results` 并清空，不 emit）。
- `_do_request()` 入口及三个 poll 循环（RESOLVING/CONNECTING、REQUESTING、BODY）每轮查 `_stop_now()` → `http.close()` 并返回 `_mk_res(..., "cancelled", ...)`；BODY 循环新增 `aborted` 标志优先于 `timeout`。
- `_worker_loop()` 停机分支：先把 `_queue` 剩余请求统一生成 `cancelled` 结果追加进 `_results`（不丢账）再 break。
- 结果：`stop_thread()` 不再卡在阻塞 HTTP/等待超时上；`cancelled` 走既有 `_record_ledger` 映射 → TokenLedger `result=error, error=cancelled, tok=0`（TokenLedger 本身未改）。

### 3.2 `bridge/model_gateway.gd`
- 新增 `shutdown_drained_count` / `shutdown_cancelled_count`，`stats_snapshot()` 暴露 `shutdown_drained` / `shutdown_cancelled`。
- `shutdown()`：`inference.stop_thread()` → `drain_results()` 逐条 `_record_ledger(res)`（不走 SchemaGate/兜底/气泡）→ `in_flight = 0`；幂等（二次调用不再记账）。
- 主线程 `_process` / `_on_response` 路径零改动。

### 3.3 测试（`tests/ark_exit_test.gd` 父进程 + `tests/ark_exit_child.gd` 子进程，headless，本机回环 mock）
- 父进程 `HoldServer`：`Thread`+`TCPServer` 127.0.0.1 临时端口；`reply=false` 只收不回（在途 HTTP），`reply=true` 回最小 `usage 12/7/19` 响应；记录 request line（不含 header/key）。
- 子进程：内部类 `ExitGateway extends ModelGateway`，`_exit_tree()` 调 `shutdown()`（模拟 `main.gd` `_exit_tree`）并把 `{shutdown_ms,drained,cancelled,in_flight_after,inference_running,thread_null,ledger_rows}` 写 hook 文件；`OS.execute` 实测 quit→exit 延迟。
- 断言（59 项）：
  - **A[ark]/A[local] 子进程退出**：exit=0；quit→exit 149 / 123 ms（≤3000）；gateway.shutdown 1 / 3 ms（≤1500）；drain=1、cancelled=1；ledger 1 行 `result=error, error=cancelled`；无 Thread/leaked/SCRIPT ERROR；`in_flight=1 captured=true`、`stub_start_calls=0`（ark 档/本地档均不起 llama/python）；request line `POST /api/v3/chat/completions` / `POST /v1/chat/completions`；grep 假 key 0。
  - **B 进程内（已回包未排空）**：停 `inference.set_process(false)` → 回包入 `_results` 未排空 → `shutdown()`（2 ms）→ ledger 1 行 `result=ok` tokens 12+7=19（结果不丢写，不写脏）。
  - **C 进程内（在途 1 + 队列 1，timeout_ms=30000）**：`shutdown()` 10 ms → 线程 join（`_thread==null`）→ ledger 2 行 `cancelled`；二次 `shutdown()` 幂等不重复记账。
  - **D**：4 个 ledger 文件白名单/JSON/无 key 审计；证据目录无 key。

## 4. 测试实跑（串行单 godot，`D:\GameDev\tools\Godot\Godot_v4.8-stable_win64_console.exe`）

| 套件 | 结果 | 证据 |
|---|---|---|
| `model_provider_test` | PASS 116 / FAIL 0 | `project/qa/gates/S0_S1P_20261223/model_provider_test/` |
| `model_ui_test` | PASS 67 / FAIL 0 | `.../model_ui_test/` |
| `ark_exit_test` | PASS 59 / FAIL 0 | `.../ark_exit_test/` |
| `wp4_gate_test` | PASS 40 / FAIL 0 | `.../wp4_gate_test/` |
| `data_separation_test` | PASS 55 / FAIL 0 | `.../data_separation_test/` |
| `chat_input_test` | PASS 88 / FAIL 0 | `.../chat_input_test/` |
| `wp5_macro_test` | PASS 105 / FAIL 0 | `.../regress/wp5_macro_test/` |
| `wp6_fallback_test` | PASS 148 / FAIL 0 | `.../regress/wp6_fallback_test/` |
| `wp8_aliveness_test` | PASS 155 / FAIL 0 | `.../regress/wp8_aliveness_test/` |
| `wp9_batch3_test` | PASS 77 / FAIL 2（并行未提交 config，见 §5.2） | `.../regress/wp9_batch3_test/` |
| `wp4_async_test`（真 llama，`--rounds=1 --load-rounds=0`） | FAIL 32 / 1（既有问题，见 §5.1） | `.../wp4_async_test/`、`retry1/`、`retry2_isolated_ledger/` |
| 白名单复扫 | files=42 hits=1201 entries=915，unreg 0 stale 0（whitelist 未改） | `.../rescan_after.json`、`whitelist_reconcile.json` |

残留进程：`llama-server / ashland / Godot*` 0；python 5 个均为宿主基础设施（pre-existing），非本单测试所起（`residual_processes.txt`）。

## 5. 未复绿两项说明

### 5.1 `wp4_async_test` 32/33 · 唯一 FAIL = 排空单次最大 drain ≤5 ms（既有问题，非本次改码引入）
- 3 次实跑（`wp4_async_test/` 默认 user:// 账本、`retry1/` 同、`retry2_isolated_ledger/` 用 `--token-ledger` 隔离）：drain 分别 5.934 / 7.690 / 11.318 ms（cb 2.695 / 0.808 / 1.032 ms）；其余 32 项全 PASS（HTTP 200 50/50、帧时间 >16.7 ms 0.2–0.3%、>=100 ms 0、submit ≤50 ms、网关回调 ≤5 ms、55 条 model_call 11 字段、teardown llama 已退）。
- 基线对照（本次改码前）：`project/qa/gates/S0_WP10_20261223/G0-4a_input_stress/wp4_async_summary.json` drain 9.516 / 15.250 / 8.255 / 14.420 ms 同判据 FAIL；失败样本 `project/qa/failures/S0_WP10_wp4_async_3rounds_host_load_fail_90_9.txt`。WP4 返工（2026-12-22）通过时 drain 1.1–2.1 ms 是当时尚无 ledger 写入（Ark-A1 2026-12-23 才加）。
- 根因实测（`ledger_append_probe.txt`）：本机单次文件 append 即 ~8–12 ms（Godot `FileAccess` append tmp avg 8115 us / `TokenLedger.append` avg 10046 us / PowerShell `Add-Content` avg 9.23 ms）——OS 级；Ark-A1 起 `gateway._on_response` 顶部 `_record_ledger(res)` 在主线程 drain 计时窗内同步 append（每次 open→seek→store_line→close）→ 单条回包 drain ≈8–20 ms > 5 ms。
- 本次对 `http_client.gd`/`model_gateway.gd` 的改动只在工作线程轮询停机标志与 shutdown 收尾，主线程 `_process/_on_response` 路径零改动 → 非回归。
- 处置建议（待 host 定，本轮未改 TokenLedger）：ledger 句柄常驻 + flush / 帧末或 shutdown 批量落盘 / 把 ledger 记账挪出 drain 计时窗。

### 5.2 `wp9_batch3_test` 77/2
- FAIL：夜冻曲线 −0.05℃/s（实测 Δ−0.0250）、<34℃ −1/s（实测 Δ−0.400）。原因：工作树 `project/config/s0_status.json` 已被 GLM S1 校准（night_decay −0.05→−0.025、severe −1→−0.4；未提交、不属本单、不 add）。本单未触任何状态/夜冻代码；D13a 时该套 79/0。

## 6. 既有测试副作用说明
- `wp4_async_test` 前两次默认账本为 host 真实 `user://token_ledger.jsonl`（`C:\Users\86182\AppData\Roaming\Godot\app_userdata\烬土 Ashland S0\token_ledger.jsonl`），测试自带行为向其追加了 local ok 行（总账 449 行 / 81543 B），未删改；第 3 次用 `--token-ledger` 隔离未写。临时探针 `tests/_dbg_ledger.gd` 已删。
- `pwsh run_regress_map1.ps1 -Tests @(...)` 的 `_regress_result.txt` 仅保留 fixture15+map6 名单，故 model_* / ark_exit 用直接 Start-Process 跑并写 `_result_part1.txt` / `_result.txt`。