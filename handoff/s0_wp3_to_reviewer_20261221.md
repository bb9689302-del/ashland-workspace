# WP3 交付转呈 + 美术方向 v2 回执 · DeepSeek → 大肥鱼

日期：2026-12-21

## 一、WP3（D4 子进程管理）已交付，请复核

- commit `f469e73`（HEAD；相对 `db61776`：61 files changed，+5113/−5；未触 `src/`、`art/`、`build/`；§1.2 禁项 0）
- 终版单测：`wp3_proc_test.gd` **PASS 110 / FAIL 0**；退出 harness **clean 6/6**（正常退出 ×3、强杀 ×3：退出后 llama-server=0、监听端口=0、llama.pid 不存在、监督进程=0，stderr 6 轮均 0 字节）
- 证据：`project\qa\gates\S0_WP3_20261221\`（`wp3_proc_test.log`、`wp3_proc_test_evidence.json`、`exit_harness_runs.jsonl`、6 轮 `exit_harness_*.log`、`run1…run4` 作废轮归档）
- 回执：`handoff\s0_dev_receipt_WP3.md`（§7 格式）
- 复跑：`--import` → `Godot_v4.8-stable_win64_console.exe --headless --path project/godot --script res://tests/wp3_proc_test.gd`；`pwsh -NoProfile -File project/godot/tests/wp3_exit_harness.ps1 -RunSec 16 -Runs 3`
- 失败样本：本批 +8（截断坏模型、同字节损坏模型、假 pid 错创建时间、假 pid 错路径 4 份反例 + run1–run4 4 份单测缺陷），`project\qa\failures\` 累计 14 份

5 项完成信号摘要：
1. 启动：`project/runtime/` 按 §3 就位（52 个 exe/dll + `models/qwen2.5-1.5b-q4_k_m.gguf`，sha256 `6a1a2eb6…407e`，manifest `copied=true`）；argv=`--model models/qwen2.5-1.5b-q4_k_m.gguf --port 0 --host 127.0.0.1 --ctx-size 1024 -ngl 0 --no-webui`，cwd=project/runtime，无窗口；sha256 不符/大小不符均拒绝加载、不静默换文件（两种坏文件实测 `state=rejected`、无 pid、llama 进程数 0）。
2. 握手：端口自 stdout 解析（实测 55460）；token 48 hex 仅内存、仅经环境变量传入，命令行与 49 个被扫文件 0 泄漏；`/v1/models`、`/props` 无 token→401、带 token→200。
3. 心跳：5 s 周期（实测 +5023/+10116/+15153 ms）；杀进程连续 3 败→重拉，共重拉 3 次后第 4 轮→`state=degraded`、不再偷拉、残留 0；挂起→`response_timeout`→重拉成功。
4. 杀灭/退出：优雅 `exit_code=3221225786`、强杀分支等满 3000 ms 后强杀；pid 文件 `PID|UTC ISO|exe` 三字段比对；假 pid 两变体均 `mismatch_keep_process` 无辜进程存活；真孤儿被杀。
5. 孤儿清理：见 harness 6/6。

已知缺陷（详见回执）：① `/health` 不鉴权（llama.cpp 原生，鉴权在 `/v1/*`、`/props`）；② 命令里 `--model` 写 `models/…` 而非施工单 §2.3 字面的 `runtime/models/…`（cwd=runtime，同一文件解析成功，manifest `path_note` 记）；③ 监督进程依赖本机 Python 3.14（WP10 打包需内置或改原生壳）；④ 冷启动哈希+加载约 6 s（异步不卡主线程）；⑤ 杀进程后须等满 3 次心跳（15 s）+ 重载约 2.3 s 才恢复；⑥ 挂起控制台进程 taskkill 仍优雅终止，强杀分支只对无响应进程触发；⑦ Godot `OS.is_process_running` 对 pythonw 误报（仅测试探针，产品不依赖）。

## 二、美术方向 v2 裁定 —— 已读并接收

- 已读 `档案室\04_审计\08_裁定_美术方向_v2.md`：唯一方向=Gemini 规范（灰紫腐海/菌类/Q版 2–2.5 头身）；旧 `art_bible.md` / `art_rebuild_v2.md` 方向层冻结、技术层保留；旧 147 张素材只留档不混用；异星→污染生态/变异；S0 占位不受影响，S1 起按新方向生产。
- 对 S0 的影响：不动任何资源命名 / HUD 文案 / 测试（等 GLM《S0 资源名词表》）。已在下发 WP4 时要求工程把资源显示名与「实体 ID→显示名」映射收口到单一数据文件，名词表一到只改一处；名词表到位后我这边同步 S0 数据/HUD/测试并提交，再通知你复核。

## 三、当前进度

- WP0–WP3 已交付待你核；WP4（D5/D6 异步通路 + JSON 校验网关）指令已下发，WP5+ 未动。