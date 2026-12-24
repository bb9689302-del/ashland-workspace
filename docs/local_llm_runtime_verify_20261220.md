# 本地 1.5B 模型运行时验证报告（llama.cpp llama-server + Qwen2.5-1.5B-Instruct Q4_K_M）

> 出具：程序（dev）｜2026-12-20｜依据：用户新方向「改用本地嵌入模型，选千问 Qwen2.5-**1.5B**-Instruct Q4 量化版」；对照 `contracts/ai_m5b_local_addendum.md`（`local_inference.engine_release=llama-server`、Q4_K_M、采样参数）与 `handoff/change_order_20261220_local_bridge.md`
> 原则：本报告所有数字均来自本机实跑日志（日志路径见 §9），未实测的项目一律标注「未验证」。

## 0. 一句话结论

**能跑，且推荐路线成立**：`llama.cpp b13548` 的 `llama-server.exe`（纯 CPU 构建，解压 69.4 MB）+ 官方 `qwen2.5-1.5b-instruct-q4_k_m.gguf`（1.04 GiB，SHA256 与 HF 官方一致）在本机 1.2–1.7 s 冷启动到健康，提供 OpenAI 兼容端点 `/v1/chat/completions`；游戏现有 `ByokBridge` 不改代码就能调通 15 动作 `action_schema`（探针 8/8 通过校验）。**但有三处必须处理**：① 紧凑协议 v3（`reply/action宏/mood`）会被现有 `ActionValidator` 判 `schema_failed`，需要变更单里的 LocalBridge 紧凑校验器；② 输出必须开 `response_format=json_schema`（GBNF 约束解码），纯提示词约束只有 5–7/10 合规；③ 本机（i5-1155G7，4 核 8 线程，无独显）单次决策均延 ~1.2–1.7 s，**达不到 L1 验收的「均延<800ms / 目标<500ms」**，需按 §7 取舍。

## 1. 环境与物料

| 项 | 实测值 |
|---|---|
| CPU | 11th Gen Intel Core i5-1155G7 @ 2.50GHz，4 物理核 / 8 逻辑线程 |
| RAM | 16,167 MB（空闲约 5.3–5.5 GB） |
| GPU | Intel Iris Xe Graphics（Vulkan 报告 8083 MiB，可用 7423 MiB） |
| 运行时 | llama.cpp **b13548**（`llama-server --version` → `version: 1.2.0-dev (build 13548, commit 18e1bd7e5)`，Clang 22.1.8 Windows x86_64） |
| 运行时目录 | `D:\GameDev\tools\local-llm\runtime\llama-b13548-cpu\`（69.4 MB，含 llama-server.exe 及全部 dll） |
| Vulkan 构建（对照用） | `D:\GameDev\tools\local-llm\runtime\llama-b13548-vulkan\`（77.4 MB） |
| 模型文件 | `D:\GameDev\tools\local-llm\models\qwen2.5-1.5b-instruct-q4_k_m.gguf`，1,117,320,736 B（1065.6 MiB） |
| 模型 SHA256 | `6a1a2eb6d15622bf3c96857206351ba97e1af16c30d7a74ee38970e434e9407e` —— 与 hf-mirror 元数据 `lfs.oid` 逐位一致 |
| 量化/参数 | Q4_K_M，1.78 B 参数（`llama-bench` 输出：`qwen2 1.5B Q4_K - Medium, 1.04 GiB`） |
| 许可 | 模型 Qwen2.5-1.5B-Instruct 为 Apache-2.0；llama.cpp 为 MIT（可随游戏分发） |

### 下载来源（本机网络实测：直连 GitHub Releases / HuggingFace 不通）

- `github.com` 首页可达，但 `releases/latest`、`api.github.com` 超时/重置；`huggingface.co` 超时；`ollama.com` 200 但 307 跳 GitHub 后超时。
- 实测可用通道：`gh-proxy.org` 代理 GitHub Release 资产（~126 KB/s 起）；`www.modelscope.cn` 的 Qwen 官方 GGUF 仓库（CDN 约 2.4 MB/s）；`hf-mirror.com`（xet 直链约 280 KB/s）；`registry.ollama.ai` 可达但 blob 约 105 KB/s。
- 实际下载：运行时 zip 走 `https://gh-proxy.org/https://github.com/ggml-org/llama.cpp/releases/download/b13548/llama-b13548-bin-win-cpu-x64.zip`（27,731,024 B）；模型走 `https://www.modelscope.cn/models/Qwen/Qwen2.5-1.5B-Instruct-GGUF/resolve/master/qwen2.5-1.5b-instruct-q4_k_m.gguf`（落盘后 SHA256 与 HF 官方一致，见上表）。

## 2. 启动方式与资源占用

启动命令（实测；`--threads 4` 为推荐值，见 §3）：

```
llama-server.exe --model D:\GameDev\tools\local-llm\models\qwen2.5-1.5b-instruct-q4_k_m.gguf ^
  --ctx-size 1024 --host 127.0.0.1 --port 8080 --threads 4 --parallel 1
```

| 指标 | CPU 构建（threads=8） | CPU 构建（threads=4） | Vulkan 构建（Iris Xe） |
|---|---|---|---|
| 进程启动 → `/health` 200 | 1,678 ms | 1,388 ms | 9,770 ms |
| 常驻内存 WorkingSet | 1,679–1,700 MB | 1,647–1,713 MB | 1,439 MB |
| 常驻内存 Private | 848–853 MB | 828–861 MB | 1,466 MB |

- 端点：`GET /health`（200 `{"status":"ok"}`）、`GET /v1/models`（返回 model 字段原样，即模型路径；请求里 `model` 传任意字符串都接受）、`POST /v1/chat/completions`（OpenAI 兼容，支持 `response_format={"type":"json_schema",...}` 约束解码、`stream:true` SSE、`timings`/`usage` 字段）。
- 服务端日志告警：`security: no API key is set and CORS allows all origins` —— 打包时建议只绑 `127.0.0.1` 并加 `--api-key <随机串>`（`ByokBridge` 本来就带 `Authorization: Bearer`，传个占位 Key 即可）；日志另有一条 `control-looking token: 128247 '</s>'...` 属 llama.cpp 对该 GGUF 的常规告警，不影响输出。
- 启动耗时 ~1.4–1.7 s，可在游戏主菜单/首次进入世界时后台预热，避免第一次对话等 1.5 s。

## 3. 速度实测

### 3.1 `llama-bench`（干净对照，pp256 / tg64，各 3 轮）

| 线程数 | pp256（prompt 处理） | tg64（生成） |
|---|---|---|
| `-t 4` | 160.46 ± 14.11 t/s | **25.22 ± 0.18 t/s** |
| `-t 6` | 161.06 ± 0.64 t/s | 25.21 ± 1.50 t/s |
| `-t 8` | 154.85 ± 9.62 t/s | 23.27 ± 1.74 t/s |

结论：4 线程（物理核数）与 6 线程持平、优于 8 线程；推荐 `--threads 4`（还能把 CPU 留给游戏主循环）。

### 3.2 紧凑协议 v3 场景（10 场景 × json_schema 约束，`max_tokens=128`）

| 版本 | 端到端 均/中位/最小/最大 (ms) | 生成 t/s | 未命中缓存 prompt t/s | 流式首 token 均 (ms) |
|---|---|---|---|---|
| CPU threads=8（`bench_cpu.json`） | **1,247.9 / 1,231.8 / 916.8 / 1,506.9** | 25.2 | 172.0 | 686.7（631.6–734.6） |
| CPU threads=4（`bench_cpu4.json`） | 1,476.5 / 1,482.3 / 789.7 / 1,799.5 | 22.4 | 127.9 | 831.4（807.1–850.4） |
| Vulkan（`bench_vulkan.json`） | 1,743.0 / 1,698.2 / 1,376.9 / 2,077.4 | 13.1 | 254.4 | 414.4（378.6–478.0） |

> 说明：两轮 CPU 测试之间本机有其他桌面进程在跑（瞬时 CPU 负载 15–26%），threads=4 那轮数字偏差；以 3.1 的 llama-bench 与「同负载对照」为准。Vulkan 版 prompt 处理快 1.5 倍（254 vs 172 t/s），但 Iris Xe 核显生成只有 13.1 t/s，**总延迟反而最差，不建议用 Vulkan 构建**（也印证策划「纯 CPU 回退」口径）。
> 冷启动首请求：warmup 266 prompt tokens 未命中缓存，CPU 版 1,666 ms（202.5 prompt t/s + 25.3 t/s），即系统提示词固定后缓存命中很关键。

### 3.3 Prompt 缓存（实测行为）

同一 system prompt 连续请求时，llama-server 自动复用前缀 KV：日志 `timings` 显示 `cache_n=140`（system 全命中）、`prompt_n=29–38`、`prompt_ms≈220–225 ms`；若前缀变动则整段重算（`prompt_n=123`，`prompt_ms=747 ms`）。**要求：system 提示词（人设摘要+格式说明）必须固定且放在最前，状态/玩家话放在最后。**

### 3.4 「50 连话」延迟（对照 L1 验收口径，CPU threads=4，紧凑 v3 + json_schema，`max_tokens=64`）

| 次数 | 成功 | 均值 | 中位 | P95 | 最大 | 最小 | <800ms 次数 | 平均 prompt_n | 平均生成 tokens | 平均 t/s |
|---|---|---|---|---|---|---|---|---|---|---|
| 50 | 50/50 | **1,726.5 ms** | 1,660.8 | 2,047.5 | 2,502.3 | 1,518.2 | **0** | 104.4 | 20.4 | 21.6 |

### 3.5 压缩版 prompt 的最佳情况（短状态 + 短 system，20 次，CPU threads=4，`max_tokens=48`）

20/20 合法；均 **1,229 ms**、中位 1,221、最小 1,082、最大 1,761；平均 `prompt_n=38`、生成 22.1 tokens、22.8 t/s。
→ 即便把非缓存 prompt 压到 38 tokens，生成 ~22 tokens 的 JSON 仍要 ~0.9 s，**本机（4 核低压 i5）下 500 ms 目标不现实，800 ms 也仅在理想条件边缘**。延迟大头是「生成 20+ token 的 JSON」而非 prompt。

## 4. 输出合规性（json_schema / 纯提示词）

| 测试 | 约束 | 合规 | 说明 |
|---|---|---|---|
| 紧凑协议 v3（reply/action/mood） | `response_format json_schema` | **10/10** | 约束解码下格式 100% 合法 |
| 紧凑协议 v3 | 仅提示词，无 response_format | **7/10**（t8 轮）/ **5/10**（t4 轮）/ **4/10**（Vulkan 轮） | 失败形态：缺 `mood` 字段；`action` 输出 `"GATHER_WOOD\|FOLLOW"` 这种非法值 |
| 游戏现有 15 动作 `action_schema.json` | `response_format json_schema` | **3/3**（Python 轮）+ **8/8**（Godot ByokBridge 探针） | 原样 schema 可用（见下方坑 ①） |

**结论：必须用 `response_format=json_schema`（GBNF 约束解码），不能只靠提示词。**

## 5. 与游戏框架对接实测（Godot 4.8 ByokBridge 探针）

探针：`D:\GameDev\tools\local-llm\verify\probe_byok_local.gd`（不写入 `src/tools`，备份并还原 `user://byok_key.dat`），命令：

```
Godot_v4.8-stable_win64_console.exe --headless --path D:\GameDev\project\ashland\src --script D:\GameDev\tools\local-llm\verify\probe_byok_local.gd
```

结果（`probe_byok_local.log`，**PASS 6 / 0**）：

1. **段1（B1 ByokBridge 直连 llama-server，15 动作 `action_schema` + json_schema 约束，8 连话）**：`configure({"protocol":"openai_compatible","base_url":"http://127.0.0.1:8080/v1","model":"...gguf","temperature":0.65,"max_tokens":128,"timeout_sec":15,"max_retries":1})` + `set_api_key(占位串)` → **8/8 通过 `ActionValidator`**，`chat_completed` 全部到达；端到端（含 Godot HTTPRequest 与信号）均 **1,796.8 ms**（1,283–2,499）；usage：calls 8 / http_attempts 8 / success 8 / prompt_tokens 586 / completion_tokens 267 / total 853 / retries 0 / failed 0。→ **现有 B1 桥只改配置即可对接本地方案（云/本地共用同一 OpenAI 兼容协议）。**
2. **段2（紧凑协议 v3 `{reply, action:宏, mood}` 直接走现有 ByokBridge）**：**3/3 `schema_failed`**（报错原文：`缺少必需属性：$.params；取值不在枚举内：$.action = GATHER_WOOD；出现未声明属性：$.mood、$.reply；action 不在白名单`）。→ 证实 `handoff/change_order_20261220_local_bridge.md` 第 2 条必须做：**LocalBridge 需要独立的紧凑 v3 校验器**（reply≤25 字 / action∈7 宏 / mood∈5 枚举），再用 `RulesCompanion.macro_to_action` 映射到白名单，不能直接复用 `ActionValidator.validate_config_action`。
3. **段3（`timeout_sec=0.4` 短超时）**：稳定返回 `code=timeout`（407 ms 触发），无崩溃；说明本地 1.0–1.5 s 延迟下 `timeout_sec` 默认 10 s 足够，不建议低于 3 s。
4. 隔离校验：`user://byok_key.dat` 已还原（测试前不存在 → 测试后不存在）。

### 对接时必须注意的三个坑（均已实测复现）

1. **Godot 的 JSON 数字是 float，会打崩 llama-server 的 json_schema→GBNF 转换**：`JSON.parse_string` 读出的 `maxLength: 32` 再 `JSON.stringify` 变成 `32.0`，服务端直接 HTTP 400：`JSON schema error at #/properties/params/properties/build_id: maxLength must be a non-negative integer`。修法：发请求前把 schema 里整数值的 float 递归转 int（探针 `_intify()` 已实现并验证 8/8 通过），或直接内嵌清洗过的 schema 常量字符串。云 API 对此宽容，本地 llama-server 不宽容。
2. **`base_url` 要带 `/v1`**：ByokBridge 只拼 `/chat/completions`，所以本地要写 `http://127.0.0.1:<port>/v1`；`ai_config.local_inference.base_url` 现在是 `http://127.0.0.1:11434`（Ollama REST 口径，无 `/v1`），接 llama-server 时要么改配置要么在 LocalBridge 里拼端口/路径。另 llama-server 默认端口 8080，不是 11434。
3. **紧凑 v3 不能用 `ActionValidator.validate_config_action`**（见段2），需要按变更单给 LocalBridge 写单独校验器；同时若「warp」入白名单，`config.gd` 的「action.enum 数量与 whitelist 一致」校验（`config.gd:1367`）也要同步改 schema/whitelist，否则 Config 加载报错。

## 6. 1.5B 基座模型的质量观察（未 LoRA 阶段，必须如实告知）

实测原样输出（seed 固定 11 / 探针 15 动作）：

- 英文跑偏：玩家 `你是谁啊，我怎么老记不住` → `{"reply":"I'm just here to help.","action":"FOLLOW","mood":"neutral"}`
- 复读指令/答非所问：`砍点木头去` → `{"reply":"砍点木头去","action":"GATHER_WOOD",...}`；首轮甚至只回 `"ok"`
- 动作选错：`先挖矿，别管那只虫子` → `action:"GATHER_WOOD"`（应为 GATHER_ORE / FOLLOW）
- 占位符回声：prompt 里写 `"≤25字中文口语"`，模型原样输出 `{"reply":"<=25字中文口语",...}` → **提示词示例必须写具体例句（如 "走，砍树去"），不要写占位描述**
- 15 动作 schema 下 `params` 自由发挥：`{"direction":"forward"}`、`{"enemy_type":"unknown","position_offset":2}` —— schema 里 `params` 是 `additionalProperties: true`，游戏侧执行器仍需语义白名单容错

→ 1.5B 基座能保证**格式**（靠 GBNF），保证不了**人设与决策质量**；策划提的 L3 LoRA（1500–2000 样本）和固定 system 提示词模板是必需的，不是锦上添花。

## 7. 与 L1 验收口径的差距与建议

| 验收项（addendum §6 / 变更单 §1.7） | 本机实测 | 判定 |
|---|---|---|
| 均延 < 800 ms（目标 < 500 ms） | 1,229–1,727 ms（CPU 4 核） | ❌ 未达 |
| 50 连话 | 50/50 成功，均 1,726.5 ms，P95 2,047.5 ms | 可用但超时延线 |
| 50 连话帧率波动 < 5% | 未验证（探针为 headless，未跑游戏主场景） | ⚠️ 待游戏内实测 |
| 显存 < 1.5 GB 纯 CPU 回退 | CPU 构建零显存占用；Vulkan 版反而更慢 | ✅ CPU 构建即回退态 |
| JSON 合法率 > 98% | json_schema 约束下 10/10、50/50、8/8 = 100%；纯提示词 40–70% | ✅（仅限约束解码） |

**建议（按性价比排序）**：
1. 接受「均延 ~1.2–1.5 s + 0.01 s 思考气泡」的体验设计，把 L1 验收线按本机硬件改为均延 < 1.8 s / P95 < 2.5 s，或注明「目标线需 6 核以上 / 有独显机型」。
2. 压缩输出：协议键名缩写（`r/a/m`）、`reply` 限 12 字、`max_tokens=48`，每少 5 个 token ≈ 省 0.2 s；固定 system 前缀吃满 prompt 缓存（已省 ~0.5 s）。
3. 生成与对话解耦（本就是快慢双系统）：等待/采集/战斗走本地行为树，只有玩家说话/关键事件才调模型；1.2–1.7 s 的慢系统延迟被肌肉层吸收。
4. 若必须 500 ms：需要更高算力（≥8 核桌面 U 或独显 CUDA/Vulkan）或换更小模型/更激进量化（未验证，需另测）。

## 8. 嵌入打包建议（L4 方向，可行性已由本次实测支撑）

- **随游戏分发**：`runtime\llama-server\`（69.4 MB，纯 CPU 版足够；只需保留 `llama-server.exe` + 同目录 dll，`llama-cli`/`llama-bench` 等 20 多个 exe 可裁掉，未做逐文件裁剪验证）+ `models\qwen2.5-1.5b-instruct-q4_k_m.gguf`（1.04 GiB）。合计约 **1.1 GB**。放 `build\` 旁或安装目录，不要进 `src\assets`（美术 junction）。
- **游戏拉起**（Godot）：`OS.create_process(exe, ["--model", model, "--ctx-size","1024","--host","127.0.0.1","--port","<空闲端口>","--threads","4","--parallel","1","--api-key","<随机串>"])` → 轮询 `GET /health` 直到 200（实测 1.4–1.7 s）→ 把 `http://127.0.0.1:<port>/v1` 填给 LocalBridge/ByokBridge → 退出时 `OS.kill(pid)`。
  - 注意：Windows 没有 POSIX SIGTERM，契约里的「退出 SIGTERM」在 Windows 上即 `OS.kill`（TerminateProcess）或 `taskkill`；llama-server 不落盘状态，强行结束无损。
  - 控制台窗口：`llama-server.exe` 是控制台程序，`OS.create_process` 会弹黑窗；需要隐藏窗口时用 `cmd /c start /b` 或 `CREATE_NO_WINDOW` 包装（未实测，打包前要验证）。
  - 端口不要写死 8080（玩家可能占用），每次启动选空闲端口；`--api-key` 随机串防止本机其他进程白嫖/串扰。
- **内存预算**：常驻 WorkingSet ≈ 1.7 GB（其中模型文件 1.07 GB 为 mmap 共享页，Private ≈ 0.85 GB）。16 GB 机器完全放得下；8 GB 机器建议实测（未测）。

## 9. 未验证项 / 风险

- **Ollama 未安装未测试**：`ai_config.local_inference.engine_dev=ollama`、变更单第 1 条的 Ollama REST（`127.0.0.1:11434/api/generate`）本轮未验证；仅确认 `registry.ollama.ai` 可达（manifest 200，blob ~105 KB/s 偏慢）与 `ollama.com` 首页可达（安装包跳 GitHub 后超时，需走 gh-proxy）。提醒：Ollama REST 与 llama-server 的 OpenAI 端点**不是同一套 API**，LocalBridge 若要同时兼容两者要写适配分支，或开发期直接用 llama-server 统一。
- **游戏内帧率波动**未测（headless 探针不含渲染与主循环；`--threads 4` 留 4 线程给游戏是保守做法）。
- 本机为 4 核低压 i5 + 核显，速度数字不可外推到其他配置。
- 速度测试期间本机有其他桌面进程活动（瞬时 CPU 负载 15–26%），threads=4/8 两轮有 ±20% 波动，以 llama-bench 三轮均值与量级为准。
- 运行期下载源曾出现 GitHub/ HuggingFace 直连不通，后续换机/CI 复现需备镜像或预先放好物料。

## 10. 复现命令与日志清单

物料根：`D:\GameDev\tools\local-llm\`

- 启动（CPU，推荐）：见 §2 命令
- 基准 + 合规：`python D:\GameDev\tools\local-llm\verify\bench_local_llm.py --base-url http://127.0.0.1:8080 --tag cpu4 --out logs\bench_cpu4.json`
- 50 连话：`python D:\GameDev\tools\local-llm\verify\bench_50_calls.py --base-url http://127.0.0.1:8080 --out logs\bench_50_cpu4.json`
- 游戏桥探针：见 §5 命令
- 日志（均在本机 `D:\GameDev\tools\local-llm\logs\`）：
  - `bench_cpu.json` / `bench_cpu4.json` / `bench_vulkan.json`（含逐条输出样本、timings）
  - `bench_50_cpu4.json`（50 次逐条延迟）
  - `bench_lean_cpu4.log`（压缩 prompt 最佳情况）
  - `probe_byok_local.log`（Godot ByokBridge 探针 6/0 PASS）
  - `server_cpu_err.log` / `server_cpu4_err.log` / `server_vulkan_err.log`（服务端日志）
- 脚本：`verify\bench_local_llm.py`、`verify\bench_50_calls.py`、`verify\probe_byok_local.gd`

## 11. 建议下一步（待 host 拍板）

1. 让 dev 按 `handoff/change_order_20261220_local_bridge.md` 落 LocalBridge：紧凑 v3 校验器 + `response_format json_schema`（schema 整数化）+ 空闲端口拉起 `llama-server.exe` + `/health` 预热 + `OS.kill` 退出 + HUD 思考气泡；开发期与打包期**统一用 llama-server 的 OpenAI 端点**最省事（省掉 Ollama REST 适配）。
2. L1 验收时延线按 §7 调整或注明硬件前提。
3. L3 LoRA 排在提示词模板定稿之后（先解决占位符回声、英文跑偏、动作误选三类问题）。