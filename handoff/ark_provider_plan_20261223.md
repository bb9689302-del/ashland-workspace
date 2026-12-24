# 评估 · AI 搭子走火山方舟 API + 模型配置界面 + Token 消耗流水（main → 工程/GLM/host）

- 日期：2026-12-23　来源：`档案室/04_审计/66_需求_Ark模型配置与Token流水_20261223.md`
- 结论：**落点在 `bridge/http_client.gd` + `bridge/model_gateway.gd`（少量 `main.gd`/`proc_manager` 分支）+ 新增 2 个 UI + 1 个新 config + 1 个 user:// 流水文件**；不改 S0 玩法/数值/`framework_log` 11 字段；**排在 MAP1 尾巴（STEP19 定论 + 15 min 正式 dryrun）之后、WP10 之前**；工程 ≈1–2 人日（A1 内核 0.5–1 + A2 UI 0.5–1），host 实机 0.5–1 h 后复核。

---

## 1. 现状（实查）

| 文件 | 现状 | 对改 Ark 的含义 |
|---|---|---|
| `bridge/http_client.gd`（`InferenceClient`） | 独立工作线程 + 阻塞 `HTTPClient` POST `http://127.0.0.1:{port}/v1/chat/completions`，Bearer 来自 `ProcManager.bearer_token()`；已解析 `choices[0].message.content` 与 `usage.{prompt_tokens,completion_tokens}`（**正好是 Ark/OpenAI 兼容格式**），另取 llama 专属 `timings`/`cached_tokens`；统一返回 `{id, ok, status, raw, error, tok_in, tok_out, lat_ms, timings, meta}` | **唯一需要泛化的一层**：host/port→可配 base_url（含 https + TLSOptions.client()）、path 可配、body 里 llama 专属 `cache_prompt`/`seed` 按 provider 关掉、无 usage 时标 `usage_missing` |
| `bridge/model_gateway.gd` | `_submit_built → inference.submit()`；`_on_response(res) → deliver_model_output / deliver_timeout / deliver_http_error`；已有 `_log_model_call(target, tok_in, tok_out, lat_ms, result)`；`llm_ready()` 现在看 proc_manager；`manual_submit` 供 `--script` 测试（不走线程） | **单点挂 provider 与记账**：`_submit_built` 组 ark 请求、`llm_ready()` 按 provider 分支（ark 不要求 llama 就绪）、`_on_response` 落 ledger 一行；SchemaGate 四步校验/兜底完全不动 |
| `bridge/proc_manager.gd` + `main.gd` | 启动即 `start_async()` 拉 llama-server；`gateway.configure(proc_manager, log_writer, api, partner, world)` | ark 档可**跳过启动 llama**（省 CPU/内存，本机 CPU 负载敏感）；切回 local 再启；local 路径零改动 |
| `ui/ai_ops_window.gd` 等 | 都是 CanvasLayer 面板（HUD/Wheel/BagUI/DeathPanel/AiOpsWindow），不随相机 | 新 UI 走同样 CanvasLayer 风格；入口键位**由 GLM 定**（操作规范归 GLM，不擅自占键） |
| `token_budget.gd` / `runtime_manifest.json` | `token_budget {window 1024, output_max 256, input_hard_cap 668…}`；`runtime_manifest.json` 是本地 llama 清单 | 不动；新增 `model_providers.json` 单独放 provider 参数（非密钥） |

---

## 2. 落点（按文件）

### A. 配置（非密钥，可进 repo）
新建 `project/config/model_providers.json`：
```jsonc
{
  "schema_version": 1,
  "default_provider": "local",
  "providers": {
    "local": { "label": "本地 llama-server", "base_url": "http://127.0.0.1", "port_from": "proc_manager",
               "path": "/v1/chat/completions", "timeout_ms": 30000, "body_extras": ["cache_prompt", "seed"] },
    "ark":   { "label": "火山方舟（Ark）", "base_url": "https://ark.cn-beijing.volces.com/api/v3",
               "path": "/chat/completions", "timeout_ms": 30000, "body_extras": [],
               "models": [ /* 14 个可用 model id + 显示名 + 免费额度提示，由 host 提供或录入；缺省空表 + 手填兜底 */ ] }
  }
}
```
- **密钥不进这里**：provider 选择 / base_url 覆盖 / model 选择 / api_key 写 **`user://model_provider.json`**（key 单独 `user://ark_api_key.txt` 或同文件；`user://` 在 `%APPDATA%/Godot/app_userdata/...`，不入 repo）；优先级 `user:// > config`。日志/证据/流水只记 `provider`/`model`/token/耗时/结果，**永不写 key、url query、Authorization 头**。
- 键位入口：**待 GLM 定**（建议在 S0 操作规范加一个设置键 + AI 窗口里给按钮双入口）；不擅自占键。

### B. `bridge/http_client.gd`（`InferenceClient`）泛化
- `submit()` 的 req 增 `endpoint`：`{host, port, scheme("http"/"https"), path, auth_headers[], body_extras{}}`；worker `_do_request` 按 `scheme` 走 `http.connect_to_host(host, port, TLSOptions.client())`（https 需 TLS，校验证书；连接失败映射 `connect_err_*`）。
- `payload`：`model`（ark 必带，来自 provider 配置）、`messages`、`max_tokens`、`temperature`、`stream:false`、`response_format`；`cache_prompt`/`seed` 只在 `body_extras` 允许时加（ark 不加，避免未知字段风险）。
- 响应：`choices[0].message.content` + `usage.{prompt_tokens,completion_tokens,total_tokens}`（Ark 有 `total_tokens`，取它；无 `usage` 时 tok=0 且置 `usage_missing=true`，不估算）；`timings`/`cached_tokens` 仅 local 有，ark 置空。错误文本截断 ≤400 字符（不把请求头写进 raw）。
- 返回 dict 增 `provider`、`model`、`usage_missing`（不改既有字段名，旧测试不受影响）。

### C. `bridge/model_gateway.gd`
- `configure(...)` 后读 `model_providers.json` + `user://` 覆盖：`current_provider()`、`current_model()`、`set_provider(p, opts)`（热切换，无需重启；写 user:// 由 UI 调）、`profile_test_connection()`。
- `_submit_built`：按 provider 改 `opts`（ark 去掉 `cache_prompt`/`seed`）并带 `endpoint`；`request_timeout_ms` 取 provider 的 `timeout_ms`。
- `llm_ready()`：`provider == "local"` → 原逻辑；`ark` → true（不需要 llama 就绪；key 为空/模型为空 → false + 缘由）。
- `_on_response`：**单点记账**——每次请求一行（成功/超时/http 错误都记）写 `TokenLedger`；`_log_model_call` 保持既有 11 字段框架日志不动（可只读使用）；ledger 不混入 framework_log。
- 兜底不改：`deliver_timeout` / `deliver_http_error` → `fallback_pool` 原样。

### D. `main.gd`（极小改动）
- 按当前 provider 决定是否 `proc_manager.start_async()`（ark 档不启 llama；`local` 档保持现行为，零差异）；UI 关闭/切回 local 后按需启。
- 挂两个新 UI（CanvasLayer）：`ModelConfigUi`、`TokenLedgerUi`（或合成一个带两 Tab 的 `ModelPanelUi`）。

### E. 新 UI（`ui/`）
1. `ui/model_config_ui.gd`：字段——provider 下拉（本地 llama-server / 火山方舟 Ark）、Base URL、**API Key（`LineEdit.secret=true` 掩码；已存 key 只显示 `sk-****1234`；可改可清）**、模型选择（Ark 下拉 14 个 + 手填 model id）、超时（选配）、**测试连接**（发一条 `max_tokens=8` 最小请求：显示 ✓/✗ + 原因 + 延迟 + tokens）、**保存**、**恢复默认**；顶部一行「当前生效：provider / model」；免费额度提示（来自 models 表）；错误只显示一行状态（限频、不弹窗刷屏、不崩）。
2. `ui/token_ledger_ui.gd`：①明细（最近 N 条，可滚动：时间｜provider/model｜prompt｜completion｜total｜延迟 ms｜结果 ok/timeout/error/usage_missing）②汇总（本会话 / 本日：调用次数、累计 in/out/total、失败数）③清空本日（可选，需确认）。

### F. Token 流水（`systems/token_ledger.gd` 新，RefCounted/Node）
- 文件：**`user://token_ledger.jsonl`**（append 一行一 JSON；只用于实机看账；**绝不含 key/prompt 正文/响应正文**）。
- 行格式：`{"ts":"2026-12-23T12:40:01+08:00","provider":"ark","model":"...","prompt_tokens":123,"completion_tokens":45,"total_tokens":168,"lat_ms":1820,"result":"ok","usage_missing":false}`；失败：`result:"timeout"|"error"`，tokens=0，`error:"http_401"` 等短码（截 60 字）。
- 汇总：本会话 = 内存累计；本日 = 启动时读当日行聚合 + 每次追加同步；提供 `summary()` 字典。
- 测试隔离：单测用 `--token-ledger=<tmp>` 或 `TokenLedger.set_path()` 指向临时 user:// 文件，**不污染 host 真账**；`--script`/manual_submit 测试不走 InferenceClient → 不产生行。

### G. 测试与门禁
- 新 `tests/model_provider_test.gd`（headless、不打真网）：provider 读表与 user:// 覆盖优先级；切 provider 热生效；`llm_ready()` 分支（ark 无 key→false 且不崩）；`usage_missing` 标记；ledger 行字段/追加/汇总/失败行 tok=0；**key 不出现在 ledger / 框架日志 / 证据**（写一条带 key 的模拟调用后 grep 0 命中）；`--script`/manual_submit 旧路径零变化。
- 旧回归 19 套（fixture 14 + map1 5）+ `data_separation_test` 白名单复扫（新增数值读表；UI 常量按 ui 类白名单）。
- 证据目录：**`project/qa/gates/S0_ARK_PROVIDER_20261223/`**（新目录，不写旧 gate）；回执 `handoff/s0_dev_receipt_ark_provider.md`。
- host 实机（他亲自做）：填 key → 测试连接 → 实机一次真调用（截图）→ 流水/汇总与接口 usage 一致 → 断网/错 key/超时 提示与兜底 → 切回 local 仍可跑 → **grep 证明 key 不在 repo/config/日志/证据**。

---

## 3. 排期（顺序与依赖）

| 序 | 批次 | 内容 | 估时 | 前置 |
|---|---|---|---|---|
| 0（进行中） | MAP1 尾巴 | ① STEP19 定论 ② map_v1 15 min 正式 dryrun（≥905 s） | — | 已完成；等复核单 63 改判「MAP1 通过」 |
| 1 | **Ark-A1 内核** | `model_providers.json` + `InferenceClient` 泛化 + `ModelGateway` provider/ledger 分支 + `main/proc` 分支 + `TokenLedger` + `model_provider_test`（mock，不花 token） | 0.5–1 人日 | MAP1 尾巴 commit 完成（不挡复核） |
| 2 | **Ark-A2 UI** | `ModelConfigUi` + `TokenLedgerUi` + 入口（键位按 GLM 口径；未到先做按钮入口 + 键位待定） + 保存/恢复/测试连接/掩码/错误不刷屏 | 0.5–1 人日 | A1 |
| 3 | **Ark-A3 验收** | 全回归 19 套 + 白名单复扫 + 证据 `S0_ARK_PROVIDER_20261223/` + 回执；host 实机 5 条（需真 key，host 自测）；大肥鱼复核 | 0.5 天（含 host） | A2 |
| 之后 | WP10 打包 | 等 MAP1 复核改判通过 | — | — |

- 可与 MAP1 复核并行：Ark 不改 map_v1 逻辑与 S0 数值，回归风险低；但**代码先不动 MAP1 尾巴在改的文件**，A1 从 `bridge/` 起手（MAP1 尾巴只动 tests/证据/回执，不冲突）。
- 不做：不改 S0 玩法/数值/`pool_sentences`；不动 `framework_log` 11 字段；不把 key 写进 repo/config/证据；不上流式（SSE）；不做多 provider 插件体系；Freefall（session 版本号/流式逐条解析）留 S1；G0 人工门禁不归工程。

## 4. 风险与注意（开工前钉死）

1. **TLS**：Godot `HTTPClient` 对 https 要 `TLSOptions.client()`；域名为系统 CA；失败要映射成 `connect_err_*`/`timeout` 走兜底，不能崩主线程（全在工作线程）。
2. **Ark 请求兼容**：不发送 `cache_prompt`/`seed`（Ark 未知字段容忍度未知）；`response_format` 仅在模型支持时用（不支持 → 让模型自由输出，SchemaGate 四步校验拒包走兜底，同本地）；`model` 必须是 Ark 的 model id/endpoint id（host 提供的 14 个之一）。
3. **14 模型清单**：`model_providers.json::ark.models` 由 host/GLM 提供（缺省空表 + 手填 model id 兜底，不阻塞 A1/A2）；Ark 的 `/models` 列表接口不依赖。
4. **记账单点**：ledger 只在 gateway `_on_response`（主线程）写，不跨线程写文件；失败/超时也记、tok=0；`usage_missing` 不当 0 成功。
5. **key 安全**：只存 `user://`；UI `secret=true` 掩码；日志/ledger/证据 grep 0 命中；错误 raw 截断且不回显请求头；测试用假 key。
6. **llm_ready/进度**：ark 档不启 llama-server（省 CPU，避免与前几轮 CPU 负载问题叠加）；`local` 行为零差异（旧测试不动）。
7. **键位**：入口键**待 GLM 定**（S0 操作规范归 GLM）；先做窗口内按钮入口。
8. **数值读表**：timeout 等走 `model_providers.json`；UI 尺寸/颜色走既有 UI 白名单；`data_separation_test` 复扫。

—— main（2026-12-23）