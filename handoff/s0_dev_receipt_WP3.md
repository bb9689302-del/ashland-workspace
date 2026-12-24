# S0 交付回执 · WP3（D4 子进程管理 · 启动/握手/心跳重拉/退出强杀/孤儿清理）

日期：2026-12-21　执行位：工程执行代理（o_000bZHWiXH6）　依据：《烬土_阶段施工单_S0》§1.1 D4、§2.3、§3、§5.6、§7；《技术路线 v2.0》§3；《总控表 v3.0》§3

```
S0 交付回执（WP3）
- 可玩包路径：build/stage_S0/（属 WP10，本轮未做；当前运行入口 project/godot，启动命令见 §2）
- 门禁材料：project/qa/gates/S0_WP3_20261221/（单测日志+证据 JSON、退出/强杀 harness 记录与每轮 Godot 日志、import 日志、作废轮归档）
- 失败样本：project/qa/failures/（本批新增 8 份；累计 14 份，均不删）
- 文件 diff：新增 59 个（含本回执）/ 改动 2 个（runtime_manifest.json、main.gd）；staged 统计 61 files changed, 5113 insertions(+), 5 deletions(-)（清单见 §4）
- 未做项：WP4–WP10 未动；未动旧 src/、art/、build/ashland.exe；无 §1.2 禁项
- 已知缺陷：7 条（含复现步骤，见 §6）
```

## 1. 对应条目（5 项完成信号逐条 → 实现位置 → 实测记录）

| # | 完成信号（WP3 指令） | 实现位置 | 实测证据（终版 run5 / harness 终版） |
| --- | --- | --- | --- |
| 1 | **启动**：exe+模型按 §3 结构拷入 `project/runtime/`（模型改名 `qwen2.5-1.5b-q4_k_m.gguf`，manifest `copied=true` + sha256 `6a1a…407e`）；严格按 §2.3 参数拉起；无控制台窗口、cwd=runtime/；sha256 不匹配 → 拒绝加载 + 明确提示（人造坏文件实测，不静默换文件） | `project/runtime/`（52 个 exe/dll + `models/qwen2.5-1.5b-q4_k_m.gguf` + `.gitignore`）；`project/config/runtime_manifest.json`（model.copied=true、verified_sha256/bytes、server.*、launch.args_rel_runtime/path_note）；`project/godot/bridge/proc_manager.gd::verify_model/_spawn_and_handshake/_fail_spawn`；`project/bridge/proc_manager.py::cmd_start`（CREATE_NEW_CONSOLE+SW_HIDE、cwd、env `LLAMA_API_KEY`） | `wp3_proc_test.log`：A1 真模型 `ok=true sha256=6a1a…407e bytes=1117320736 elapsed=4542ms`；A2 截断坏文件（4096 B）`大小不符：期望 1117320736 字节，实际 4096 字节…→ 拒绝加载（不静默换文件）` → `state=rejected`，`llama_count=0`、无 llama.pid；A3 同字节数损坏副本（首字节取反，1117320736 B）`sha256 不匹配：期望 6a1a… 实际 30d5…→ 拒绝加载` → `state=rejected`，`llama_count=0`（副本测后已删）；B2 握手 `cwd=D:/GameDev/project/ashland/project/runtime`、`argv=[--model models/qwen2.5-1.5b-q4_k_m.gguf --port 0 --host 127.0.0.1 --ctx-size 1024 -ngl 0 --no-webui]`、`listen_line=… listening on http://localhost:55460`；B5 `MainWindowHandle|MainWindowTitle.Length = 0|0`；B6 `/v1/models` 带 token 200 且返回模型名 `models/qwen2.5-1.5b-q4_k_m.gguf`（相对 `--model` 以 cwd=runtime/ 解析成功）。反例落盘：`qa/failures/S0_WP3_bad_model_truncated.txt`、`S0_WP3_bad_model_sha256.txt` |
| 2 | **握手**：stdout 解析实际端口；一次性随机 token 仅内存生成并传子进程；客户端请求头校验；token 不落盘（代码/配置/日志无明文） | `proc_manager.py::_pump`（LISTEN_RE 解析 `listening on http://…:PORT` → `handshake` 事件）；`proc_manager.gd::_gen_token`（Crypto 24 字节 → 48 hex，`_token` 仅内存，经 stdin JSON 交监督进程 → 只经环境变量 `LLAMA_API_KEY` 进子进程，不进 argv）；`http_get`（`Authorization: Bearer <_token>`）；`token_fingerprint/scan_token_leak` | `wp3_proc_test.log`：B1 `port=55460 llama_pid=19076 supervisor_pid=21480`（握手 1537 ms）；B3 token len=48、指纹 `745b14fb…`、握手 argv 不含 token；B5 外部查询 llama 命令行无 token / 无 `--api-key` / 无 `LLAMA_API_KEY`；B6 `/v1/models` 无 token→**401** `Invalid API Key`、带 token→**200**；`/props` 无 token 401 / 带 token 200；`/health` 200；B8 `scan_token_leak` 扫 49 个文件（config/、logs/framework_log/（当刻 1,277,696 字符）、gates、handoff/、llama.pid）**0 命中**，代码/配置 3 文件 0 命中 |
| 3 | **心跳**：/health 每 5 s；连续 3 次失败判僵死 → 重拉（全生命周期上限 3 次）；超上限降级。实测：杀进程/断开触发重拉，记录重拉次数与上限行为 | `proc_manager.gd::heartbeat_once/heartbeat_step/_on_heartbeat_dead`；`DEFAULT_HEARTBEAT_MS=5000`、`DEFAULT_HEALTH_TIMEOUT_MS=2500`、`DEFAULT_MAX_RESTARTS=3`；`start_async/_worker_loop`（主循环外工作线程每 5 s 一次）；降级 `state=degraded` + `degrade_reason` + `llm_degraded` 信号 | **5 s 周期**：`exit_harness_normal_1.log`：`heartbeat ok #1 at t+5023 ms / #2 at t+10116 ms / #3 at t+15153 ms`（默认 heartbeat_ms=5000）。**杀进程触发重拉（单测 Phase C，fast 参数 hb=1000ms/timeout=800ms/grace=300ms）**：r1 杀 pid 6936→fail1 streak=1（仍 running、restarts=0）→fail2 streak=2（不重拉）→fail3 触发重拉 #1 成功 new_pid=2456 port=63713（2337 ms），旧进程不存在，新端口 /health 200，llama.pid 已更新；r2→restarts=2（new 3552/63720）；r3→restarts=3（new 22280/60409）；**r4 第 4 次 3 连败 → `state=degraded`，`restarts=3`，`degrade_reason=restart_limit_reached：已重拉 3 次（上限 3），连续 3 次心跳失败 → 降级停用推理子进程`**，port=-1/llama_pid=-1、llama.pid 已删、llama-server 与监督进程计数均 0，再调 `heartbeat_step()` 直接返回 `state_degraded` 不偷拉；`hb_fail_total=12`（4 轮×3）。**挂起（NtSuspendProcess，模拟无响应）**：/health `response_timeout 811 ms`→3 连败→重拉成功（took 2690 ms）。证据：`wp3_proc_test.log` Phase C / C2、`wp3_proc_test_evidence.json` |
| 4 | **杀灭/退出**：SIGTERM → 等 3 s → 强杀；正常退出与崩溃退出同一清理路径；`llama.pid` 写 `PID\|创建时间\|可执行路径`，启动时三项比对防 PID 复用误杀（假 pid 文件验证不误杀别的进程） | `proc_manager.py::cmd_stop/_graceful_stop/abort_all/_remove_pid_file/cleanup_orphan`（优雅=`taskkill /PID <pid>` 不带 /F，等 grace_ms；未退 → `TerminateProcess`；Job Object `KILL_ON_JOB_CLOSE`；stdin EOF→`abort_all`）；`proc_manager.gd::stop_blocking/_teardown/_exit_tree/shutdown_async`；`main.gd::_exit_tree`；`llama.pid` 由监督进程写/删 | **优雅**：B9 `how=graceful ms=407 exit_code=3221225786 (0xC000013A)`，`taskkill_out=成功: 给进程发送了终止信号`，pid 退出、llama.pid 删、端口无监听（GET /health→connect_timeout）、监督进程退出（is_process_running=false）。**强杀分支**（Phase C3：GUI 子系统 `pythonw.exe` 测试替身 → taskkill 报 rc=1 无法优雅终止）：`how=forced`，`grace_detail={taskkill_rc:1, waited_ms:3194}`，`ms=3232`（等满 grace_ms=3000 后强杀），替身 dead、llama.pid 删。**同一清理路径**：正常退出（harness normal ×3：`_exit_tree → shutdown_async`）与强杀（harness hardkill ×3：无 `_exit_tree`，监督进程 stdin EOF→`abort_all`+Job Object）后检查结果完全一致（见 #5）。**pid 文件**：B4 `19076|2026-12-21T13:48:12.850Z|D:\…\runtime\llama-server.exe`（创建时间=握手 create_time，路径=真实映像路径）。**假 pid 不误杀**：D1 无关活进程 8356+假 pid 文件（创建时间 1999-01-01 不符）→ `orphan_cleanup.action=mismatch_keep_process`、`ct_match=false`，无辜进程仍存活，新 llama 正常拉起；D2 无关活进程 2044+假 pid 文件（创建时间真实、路径 `D:\Fake\not_llama-server.exe` 不符）→ `mismatch_keep_process`、`ct_match=true exe_match=false`，无辜进程仍存活；D3 真孤儿（非监督进程方式起的 llama-server pid 11324 + 对应 pid 文件）→ `killed_orphan`、`killed=true`、孤儿已终止、pid 文件重写为新进程。反例落盘：`qa/failures/S0_WP3_fake_pidfile_wrong_ctime.txt`、`S0_WP3_fake_pidfile_wrong_path.txt` |
| 5 | **孤儿清理**：强杀游戏进程 ×3、正常退出 ×3 后，任务管理器无 llama-server 残留、端口无监听、llama.pid 已清理（记下端口检查命令与输出） | `project/godot/tests/wp3_exit_harness.ps1`（真实主场景 `res://scenes/main.tscn` + `-- --with-llm` → `main.gd` 装配 ProcManager → `start_async`）；`project/godot/tests/wp3_game_run.gd`（打印 `GAME READY pid=… port=… godot_pid=…`；run-sec 到后 quit） | `exit_harness_console.log`：`== WP3 EXIT HARNESS: PASS（clean 6/6）==`；`exit_harness_runs.jsonl` 每轮：退出前 `alive=true listen=1 pidfile=true sup=1`（netstat 行如 `TCP 127.0.0.1:59754 0.0.0.0:0 LISTENING 5272`）→ 退出后 `llama_pid_alive=false llama_server_total=0 netstat_listening_cnt=0 pidfile_exists=false supervisor_py_cnt=0`。逐轮：normal#1 port 59754/pid 5272；#2 54453/15132；#3 55280/19020；hardkill#1 57276/10328；#2 64026/22096；#3 51126/12312（强杀=`Stop-Process -Id <GAME READY 的 godot_pid> -Force`，杀前 `game_alive_before_kill=true`）。端口检查命令固定为 `netstat -ano | findstr :<port>`（输出原文存 `netstat_all_lines`，退出后为空数组）+ `Get-Process llama-server` 计数 0 + `Test-Path project/runtime/llama.pid` false。6 轮 Godot stderr 均 0 字节；harness 结束时全局 `Get-Process llama-server`=0、`proc_manager.py` 进程=0、llama.pid 不存在 |

补充口径（已实测）：`llm_*` framework_log 行保持 11 字段顺序不变（`evt=proc, actor=system, src=rule, target∈{llm_model_verified, llm_model_reject, llm_ready, llm_heartbeat_fail, llm_heartbeat_dead, llm_restarted_<n>, llm_degraded, llm_stop}`）；心跳成功不写行（只累计 `hb_ok_total`），失败/僵死/重拉/降级/停止才写。

## 2. 可玩包路径 / 复跑命令

- 可玩包：`build/stage_S0/` 属 WP10，本轮未做；工程入口 `project/godot`（`project.godot`）。正常启动（非 `--script`）`main.gd` 自动 `start_async()`；`--script` 测试模式下默认不抢跑（需 `-- --with-llm`）。
- 复跑命令（均 exit 0；新增 class_name 后先 `--import`）：
  - `--import`：`Godot_v4.8-stable_win64_console.exe --headless --path project/godot --import`
  - 单测（校验/启动握手/token/鉴权/心跳重拉/上限降级/挂起重拉/强杀/假 pid/真孤儿）：`Godot…console.exe --headless --path project/godot --script res://tests/wp3_proc_test.gd` → `== WP3 PROC TEST: PASS（PASS 110 / FAIL 0）==`（stderr 仅 2 条预期 `push_error`：截断/损坏模型拒载）
  - 退出/孤儿清理 harness（正常退出 ×3 + 强杀 ×3）：`pwsh -NoProfile -File project/godot/tests/wp3_exit_harness.ps1 -RunSec 16 -Runs 3` → `== WP3 EXIT HARNESS: PASS（clean 6/6）==`
  - 单轮游戏路径：`Godot…console.exe --headless --path project/godot --script res://tests/wp3_game_run.gd -- --with-llm --run-sec=16`

## 3. 实机记录 / 证据路径（`D:\GameDev\project\ashland\project\qa\gates\S0_WP3_20261221\`）

- 终版（run5 + harness 终版，通过）：
  - `wp3_proc_test.log`（PASS 110/0 全文）、`wp3_proc_test.stderr.log`（仅 2 条预期 push_error）、`wp3_proc_test_evidence.json`（全部探针原始值：握手/pid 文件/HTTP/token 指纹/泄漏扫描/每轮重拉/降级/强杀/orphan_cleanup）
  - `exit_harness_console.log`、`exit_harness_runs.jsonl`（6 轮 before/after/netstat/clean）、`exit_harness_{normal,hardkill}_{1,2,3}.log/.stderr.log`
  - `S0_WP3_20261221_import.out/.err.log`、`bad_model_truncated.gguf`（4096 B 截断坏文件原件，反例 A2 用）
- 作废轮归档（保留原样，供复核对照失败样本）：
  - `run1_failed_http_api/`：首轮，`http_get` 用 `get_response_status()`（Godot 4 应为 `get_response_code()`）→ 成功响应分支运行期报错
  - `run2_aborted_ps_quoting/`：测试探针 PowerShell 命令转义双引号被拆坏 → 监督进程计数 -1232
  - `run3_is_process_running_pythonw/`：PASS 109/FAIL 1，仅因 `OS.is_process_running` 对 pythonw 替身误报 false（探针问题）
  - `run4_worker_thread_emit/`：单测 PASS 110/0，但游戏路径 harness 暴露产品缺陷——工作线程直接 `llm_ready.emit()` 被 Godot 拒绝（stderr 457 B），已改 `_pending_ready_emit` + `_process` 主线程发射，终版 harness 6 轮 stderr 0 B 且日志有 `[GAME] signal llm_ready port=…`

## 4. 文件 diff（相对 db61776）

staged：`61 files changed, 5113 insertions(+), 5 deletions(-)`（含本回执：新增 59 文件 / 改动 2 文件）。

- 改动（2）：`project/config/runtime_manifest.json`（model.copied/verified_sha256/bytes、server.*、launch.actual_argv_with_cwd/args_rel_runtime/path_note/ngl_reason/console、supervisor.*）；`project/godot/main.gd`（+22：建 `ProcManager` 子节点、`configure()`、注入 `log_writer`、非脚本模式或 `--with-llm` 时 `start_async()`；`_exit_tree` 调 `shutdown_async()` 并打印收尾状态）
- 新增代码/配置（10 文件）：`project/bridge/proc_manager.py`（监督进程，Python 3 stdlib+ctypes Win32，JSON Lines 协议）；`project/godot/bridge/proc_manager.gd`(+`.uid`)（`class_name ProcManager`）；`project/godot/tests/wp3_proc_test.gd`、`wp3_game_run.gd`、`wp3_exit_harness.ps1`、`wp3_probe_tools.py`、`wp3_stub_ignore_close.py`；`project/runtime/.gitignore`（忽略 `*.exe *.dll models/*.gguf llama.pid`）、`project/runtime/LICENSE-LLVM-OpenMP`（随 libomp 拷入的许可证文本）
- 新增证据/样本：`project/qa/gates/S0_WP3_20261221/**`（50 个文件：终版 + 4 个作废轮归档）、`project/qa/failures/S0_WP3_*.txt`（8 份，见 §5）、`handoff/s0_dev_receipt_WP3.md`（本文件）
- 未入库（按设计）：`project/runtime/*.exe`、`*.dll`、`models/qwen2.5-1.5b-q4_k_m.gguf`（1,117,320,736 B）、`llama.pid` 由 `project/runtime/.gitignore` 忽略（`git check-ignore -v` 已核对：`project/runtime/.gitignore:3 *.exe`、`:5 models/*.gguf`、`:6 llama.pid`）
- 未越界：无 WP4+ 代码；未动旧 `src/`、`art/`、`build/ashland.exe`；日志目录 `project/logs/framework_log/` 仍被根 `.gitignore` 排除（运行期产物不入库）

## 5. 失败样本数量

`project/qa/failures/` 累计 **14 份**（WP0 2 + WP1 2 + WP2 2 + **WP3 新增 8**，均不删）。本批 8 份：
1. `S0_WP3_bad_model_truncated.txt`：截断坏模型 4096 B → 大小不符拒载，未拉起子进程；反例（A2）
2. `S0_WP3_bad_model_sha256.txt`：同字节数但首字节取反的 1.1 GB 副本 → sha256 不匹配拒载，未拉起子进程；反例（A3）
3. `S0_WP3_fake_pidfile_wrong_ctime.txt`：假 llama.pid（无关活进程 PID + 错创建时间）→ `mismatch_keep_process`，无辜进程未被误杀；反例（D1）
4. `S0_WP3_fake_pidfile_wrong_path.txt`：假 llama.pid（无关活进程 PID + 真创建时间 + 错可执行路径）→ `mismatch_keep_process`，无辜进程未被误杀；反例（D2）
5. `S0_WP3_run1_http_get_api.txt`：产品代码缺陷（`HTTPClient.get_response_status()` 不存在 → 改 `get_response_code()`），run1 作废
6. `S0_WP3_run2_ps_quoting.txt`：测试探针缺陷（PowerShell 命令转义双引号被拆坏 → 计数 -1232），run2 作废
7. `S0_WP3_run3_is_process_running_pythonw.txt`：测试断言缺陷（`OS.is_process_running` 对 pythonw 替身误报 false），run3 作废
8. `S0_WP3_run4_worker_thread_emit.txt`：产品代码缺陷（工作线程 `llm_ready.emit()` 被 Godot 拒绝），run4 单测有效但游戏路径 harness 带 ERROR → 修复后全量重跑

## 6. 已知缺陷（含复现步骤）

1. **`/health` 不鉴权**（llama.cpp 原生行为，非本层可改）：`/health` 无 token 也返回 200 `{"status":"ok"}`；鉴权生效在 `/v1/*` 与 `/props`（无 token 401，带 `Authorization: Bearer <token>` 200）。`/health` 仅暴露存活状态，不含推理/元数据。复现：单测 Phase B6（`wp3_proc_test.log`）。
2. **§2.3 `--model runtime/models/…` 与 cwd=runtime 的路径口径**：按 cwd=`project/runtime/` 拉起时 argv 的 `--model` 取相对 runtime 的 `models/qwen2.5-1.5b-q4_k_m.gguf`（同一文件；其余参数与顺序与 §2.3 完全一致），已在 `runtime_manifest.json` 的 `launch.path_note` 写明。复现：看 `wp3_proc_test_evidence.json` 的 `handshake.argv/cwd`。
3. **监督进程依赖本机 Python 3**（`manifest.supervisor.python`，本机 3.14.10；可用环境变量 `ASHLAND_PYTHON` 覆盖）：WP10 打包 `build/stage_S0/` 需内置解释器或改原生壳，否则解压即启动环境无 Python 时 `start_blocking` 会在 `SUPERVISOR_READY_TIMEOUT_MS(10 s)` 超时 → `state=failed`。复现：把 `ASHLAND_PYTHON` 指到不存在路径再跑 `wp3_game_run.gd`（本轮未做该反例实测）。
4. **启动同步哈希约 4.4–4.7 s + 模型加载约 1.5 s**：`start_async()`（游戏主路径）在工作线程完成不卡主线程（`GAME READY startup_ms=6010–6659 ms`），期间 `state=verifying/starting`；若调用方直接同步调 `start_blocking()` 会阻塞调用线程约 6 s。复现：`wp3_game_run.gd` 日志 `startup_ms`；单测 B1 `total_ms=5990`。
5. **杀进程后要等满 3 次心跳才重拉（生产 15 s）**：`child_exit` 事件只记录不立即重拉（口径：重拉只由心跳 3 连败驱动）；生产参数下 llama-server 崩溃后最长约 15 s + 2.3 s 重载 ≈ 17–18 s 不可用。复现：单测 Phase C 把 `heartbeat_ms/health_timeout_ms/grace_ms` 缩小为 1000/800/300 复现同一逻辑（fail1 streak=1 → fail2 streak=2 → fail3 重拉）。
6. **`taskkill`（优雅）对挂起的控制台进程同样生效**：用 `NtSuspendProcess` 挂起 llama-server 后 `/health` 已 `response_timeout`，但 stop 仍以 `how=graceful`（~400 ms）结束而非等 3 s 强杀——强杀分支只在进程对 `taskkill` 无响应时触发（如 GUI 子系统进程），已用 `pythonw` 替身实测 `how=forced ms=3232 waited_ms=3194`。复现：单测 Phase C2（挂起）与 C3（替身）。
7. **Godot `OS.is_process_running` 对 GUI 子系统进程（pythonw.exe）返回 false**（Godot 4.8 实测，run3）：产品代码不依赖它判存活（监督进程用 Win32 API 判创建时间/路径/存活；llama-server 为控制台子系统，各断言均正常）。复现：见 `qa/failures/S0_WP3_run3_is_process_running_pythonw.txt`。