# S0 · WP10（打包 + QA 归档）开发回执

- 日期：2026-12-23
- 仓库：`D:\GameDev\project\ashland`，分支 main（基线 `71619d5`，tag `s0-ark-a3`）
- 开工令：host 开工令「WP10 打包 + QA 归档」（Ark 复核通过后下发；复核单 67：`model_provider_test` 108/0、`model_ui_test` 64/0、repo 无 `sk-` 长串 key）
- 依据：《烬土_阶段施工单_S0》§3（文件落盘结构）/ §4 WP10 / §5（验收步骤 1–8）/ §7；GLM 回执 67 §1（G0-1/G0-6 口径裁定）
- 结论：**WP10-1（base_dir 导出判定 + 内置 python 解析 + 单测 `wp10_pack_test` PASS 35 / FAIL 0）与 WP10-2（`export_presets.cfg` + `build_stage_s0.ps1` → `project/build/stage_S0/` 740 文件 / 1290.8 MB，解压即启动，冷启动×5 + 清理 强杀×3/正常退出×3 全 PASS）已落地。** 本轮实跑：冷启动×5（窗口 1.72–2.46 s / 可操作 3.66–5.45 s / 0 假死）+ 首夜×3（survived=true ×3）+ 非法注入 100 条（executed=0、兜底 hook 100、rejected 94 + timeout 6）+ 静止 200 ms 口径（`wp6_fallback_test` D3 32 触发 静止 0、max 83 ms；`map1_dryrun` 15 分钟跑完 905.0 s、`ack=35 all≤200ms=true`、`max_react_ms=1`）+ 进程清理 6/6 无残留；**输入压力 `wp4_async_test` 3 轮 FAIL（PASS 90 / FAIL 9）＋单轮复测 FAIL（30/3）——如实落失败样本，原因＝宿主机多会话进程占满（CPU avg 97–100 %）下的绝对时序阈值/瞬时网关快照，不写 PASS**。G0-1/G0-6 正式档（5 名陌生人）**挂起待补**，本批只写 `G0-1a / G0-6a 自检档`，**不写「S0 已封门」**。

> 备注（向 host 点一句）：`s0-ark-a3` tag 已存在且指向 `71619d5`，与 `s0-ark-a1 781f750`、`s0-ark-a2 6bfb35b` 一致，**无需重打**。

## 1. commit

| 哈希 | 标题 | 主要内容 |
|---|---|---|
| `本回执所在 commit（哈希见回传消息）` | S0 WP10: 导出模式 base_dir + 内置 python 解析 + stage_S0 打包脚本 + QA 归档 | `project/godot/bridge/{proc_manager,token_budget,schema_gate}.gd`、`project/godot/systems/{crafting,death_manager,game_tables,log_writer,resource_names,world}.gd`（9 文件改）；`project/godot/export_presets.cfg`、`project/godot/tests/wp10_pack_test.gd`、`project/qa/tools/{build_stage_s0.ps1,wp10_stage_smoke.ps1}`（新）；`project/build/stage_S0/{.gitignore,README.md,操作卡_键位.md,启动烬土.bat,sha256_manifest.txt}`（新，大二进制不入 git）；`project/qa/gates/S0_WP10_20261223/**`（新）；`project/qa/failures/S0_WP10_wp4_async_3rounds_host_load_fail_90_9.txt`（新）；`handoff/s0_dev_receipt_WP10.md`（本文件） |

## 2. 交付内容（按文件）

### 2.1 两处已知坑的修复（WP10-1，9 个 `.gd` 改动）

**① 导出/打包模式 base_dir 判定（`bridge/proc_manager.gd`）**
- 新增 `static func is_exported_build() -> bool`：`OS.has_feature("template") and not OS.has_feature("editor")`（editor/`--script`/dev 调试 = false → 走原 `res://..` 逻辑；导出 exe 运行 = true → 走 `OS.get_executable_path().get_base_dir()`）。
- 新增 `static func resolve_base_dir(exported: bool, res_dir: String, exe_dir: String) -> String`：exported → `exe_dir.simplify_path()`；否则 `res_dir.path_join("..").simplify_path()`（原 `res://..` 逻辑等价）。
- `default_project_dir()`：`ASHLAND_PROJECT_DIR` 环境变量优先 → `resolve_base_dir(is_exported_build(), ProjectSettings.globalize_path("res://"), OS.get_executable_path().get_base_dir())`。
- 运行期读 `config/ logs/ ...` 的 9 个文件统一改走 `ProcManager.default_project_dir()`（`bridge/proc_manager.gd`、`bridge/token_budget.gd`、`bridge/schema_gate.gd`（default_config_dir）、`systems/game_tables.gd`（default_config_dir）、`systems/log_writer.gd`（`FrameworkLogWriter.default_dir()` = `…/logs/framework_log`）、`systems/resource_names.gd`（default_path）、`systems/crafting.gd`（新增 `RECIPES_CFG_FILE = "s0_recipes.json"`）、`systems/death_manager.gd`（新增 `PANEL_CFG_FILE = "death_panel.txt"`）、`systems/world.gd`（3 处：`s0_world.json` / `s0_art_ground.json` / `s0_resource_nodes.json`））；运行时代码已无 `ProjectSettings.globalize_path("res://").path_join("..")` 残留。

**② `python_exe` 去硬编码（`bridge/proc_manager.gd`）**
- 删掉 `C:/Users/86182/.../Python314/python.exe` 字面；新增 `static func resolve_python_exe(p_project_dir: String, manifest_python: String = "") -> String`，顺序：`ASHLAND_PYTHON` 环境变量 > `<project_dir>/python/python.exe`（存在即用，导出包内置解释器）> manifest `supervisor.python` > `"python"`（PATH 兜底）。
- `configure()` 里把 manifest 的 `supervisor.python` 收进局部 `manifest_python` 再调 `resolve_python_exe(project_dir, manifest_python)`；原 env 覆盖块删除（已并入解析函数）。
- 实测导出包子进程为 `stage_S0\python\python.exe -u stage_S0/bridge/proc_manager.py`，**不依赖本机用户目录**；`ASHLAND_PYTHON` / `ASHLAND_PROJECT_DIR` 覆盖保留。

### 2.2 `project/godot/export_presets.cfg`（新）
- preset `Windows Desktop`（platform `Windows Desktop`，runnable）；`export_filter="all_resources"`、`exclude_filter="tests/*"`；`export_path="../build/stage_S0/ashland.exe"`；`binary_format/embed_pck=false`（exe + pck 分离）；`debug/export_console_wrapper=1`；`binary_format/architecture="x86_64"`；`application/product_name="烬土 Jintu"`、`application/modify_resources=false`、`codesign/enable=false`、`application/export_angle=0`。主场景沿用 `project.godot` 的 `scenes/main.tscn`。
- 导出命令：`Godot --headless --path project\godot --export-release "Windows Desktop" "..\build\stage_S0\ashland.exe"`（8–12 s，exit 0；Godot 4.8.stable.official.6b1d9928d）。

### 2.3 `project/qa/tools/build_stage_s0.ps1`（新，一键组装包）+ `project/build/stage_S0/`
- 参数：`-Repo/-Stage/-Godot/-PythonSrc/-SkipExport/-SkipRuntime/-SkipPython`。步骤：导出 → `config/` 全量复制（含 **`sk-` 长串泄漏扫描**，命中即中止）→ `runtime/` 复制（排除 `llama.pid`/`.gitignore`，含 `models/*.gguf`）→ `bridge/proc_manager.py` → 内置 python（`python.exe` 106 KB / `python3.dll` / `python314.dll` / `vcruntime140*.dll` / `LICENSE.txt` + `Lib/` 精简（排除 site-packages/test/idlelib/tkinter/turtledemo/ensurepip/venv/pydoc_data/lib2to3/distutils/`__pycache__`/`*.pyc`）+ `DLLs/`）→ 自检 `python.exe -I -c "import ctypes, ctypes.wintypes, json, os, re, subprocess, sys, threading, time, collections, datetime"` 打印 `PY_OK 3.14.10 <stage>\python` → `logs/framework_log/` → 写 `README.md` / `操作卡_键位.md` / `启动烬土.bat` / `.gitignore` → `sha256_manifest.txt` → `build_info.json`（不入 git）。
- **体积/文件（`build_info.json`）**：740 文件（+`build_info.json` 自身 = 741）/ **1353465743 B ≈ 1290.8 MB**：`ashland.exe 99.7 MB`、`ashland.pck 19.9 MB`、`runtime 1134.9 MB`（llama-server.exe + 依赖 dll + `models/qwen2.5-1.5b-q4_k_m.gguf`）、`python 36.0 MB`（内置解释器）、`config 0.3 MB`、`bridge ≈0`；`git_head=71619d5`、`python_probe=PY_OK 3.14.10 …\stage_S0\python`。
- **启动方式**：整个文件夹解压到任意目录（可含中文）→ 双击 `ashland.exe` 或 `启动烬土.bat`；同目录需带 `ashland.pck / config / runtime / python / bridge`（README 已写明）。环境变量 `ASHLAND_PYTHON`、`ASHLAND_PROJECT_DIR` 可覆盖。
- **大二进制不入 git**：`project/build/stage_S0/.gitignore` = `*` + 放行 `!.gitignore !.gitkeep !README.md !操作卡_键位.md !启动烬土.bat !sha256_manifest.txt`（`git status` 仅显 5 个新文本文件；`ashland.exe/pck/config/runtime/python/bridge/logs/build_info.json` 全被忽略）。根目录旧 `build/ashland.exe` 未动、未覆盖；`project/build/stage_S0/.gitkeep` 保留。
- **包内 key 安全**：`config/model_providers.json` 空表（`ark.models=[]`，无 `api_key` 字面）；整包 `grep sk-[A-Za-z0-9_\-]{12,}` → 0 命中（构建脚本自带扫描步骤）。
- **sha256 校验单** `stage_S0/sha256_manifest.txt`（7 文件，`<sha256>  <relpath>`）：
  - `582330ed96d4981bc408e6db5cf2c46033c5e46c43254f229a6ab1ee1711f9eb  ashland.exe`
  - `0f0f265bd44f02e2517b30016c1a5603e198462d328c2889da8482ecf0c099f1  ashland.pck`
  - `0799b5d15d3afb175a0326775774b436ff2f1e7d014726e59fd8270db6733566  bridge/proc_manager.py`
  - `fba22879bc37c536c5fc96e6d6cb1cb5b2a5ff22461d662fa155e625f73ff534  config/model_providers.json`
  - `d718435b892db4ad5b547d12fec61be7baa7faf7a58d857ea58053be24c7a000  python/python.exe`
  - `c2e2e3866b155e9747831aaa19bfd13680b89c3e23436e406ae5ebbb2353a009  runtime/llama-server.exe`
  - `6a1a2eb6d15622bf3c96857206351ba97e1af16c30d7a74ee38970e434e9407e  runtime/models/qwen2.5-1.5b-q4_k_m.gguf`
- 包内 `README.md` / `操作卡_键位.md` / `启动烬土.bat`（`@echo off` + `start "" "%~dp0ashland.exe"`）。

### 2.4 `project/godot/tests/wp10_pack_test.gd`（新，`extends SceneTree`，`--headless`，`--evidence=<dir>`）
- A 段 `resolve_base_dir` 6 项（dev res→`project`；exported exe_dir→exe_dir；`simplify_path` 归一；空/怪路径）；B 段 `is_exported_build()` 真值 + `default_project_dir()` 指向 `project` 根（4 项）；C 段 `ASHLAND_PROJECT_DIR=<tmp>/proj_bundled` 覆盖下 4 个 `default_config_dir` / `FrameworkLogWriter.default_dir()` / `ResourceNames.default_path` 全落到 tmp + 恢复（7 项）；D 段 `resolve_python_exe` 四级（`ASHLAND_PYTHON` > 内置 `<proj>/python/python.exe` > manifest > `"python"`）+ `ProcManager.configure()` 实跑 D7–D11；E 段静态门禁 2 项（运行时代码无 `res://..` 的 `globalize_path` 残留、无写死用户目录 python 字面）。
- 命令：`Godot --headless --path project\godot --script res://tests/wp10_pack_test.gd -- --evidence=<gate>\wp10_pack_test --log-file=<tmp>\wp10_pack_test.jsonl` → **PASS 35 / FAIL 0**；证据 `project/qa/gates/S0_WP10_20261223/wp10_pack_test/wp10_pack_test.json`（`passes 35 / fails []`、`resolve_base_dir {dev: D:/…/project, exported: C:/Games/ashland_stage_S0}`、`runtime_files_using_base` 9 文件、`bad_res_dotdot_files []`）。

### 2.5 `project/qa/tools/wp10_stage_smoke.ps1`（新）
- 对 `stage_S0\ashland.exe` 做：冷启动 N 次（`Start-Process --log-file=<eng> -- --log-file=<fw>` → 轮询窗口出现 + Responding + 挂起计数 → `SetForegroundWindow` + `Send-RealClick`（user32 ClientToScreen/SetCursorPos/mouse_event 点客户区 55%/62%）+ `SendKeys "w"` 直到框架日志出现 `evt=input` → 记 `t_operable_ms` + `CopyFromScreen` 截 `cold_start_0N_operable.png` → 等 `llm_ready`（≤75 s）→ 前 3 次 `CloseMainWindow`（正常退出）/后 3 次 `Stop-Process -Force`（强杀）→ 每轮清点 `llama-server / python / ashland` 残留、`llama.pid` 存在与否、`Get-NetTCPConnection -LocalPort <llama pid>` 是否释放）。
- 参数：`-Stage -OutDir -TotalLaunches 6 -ColdStartN 5 -NormalExitBoots @(1,2,3)`。

### 2.6 QA 归档 `project/qa/gates/S0_WP10_20261223/`（新，未写旧 gate）

- `README.md`：目录 ↔ G0-1…G0-6 映射表、口径、每目录实跑数字、未做/受限说明。
- `G0-1a_self_check_launch/`：`wp10_stage_smoke.json`、`boot1..6_fw.jsonl`、`boot1..6_engine.log`、`cold_start_01..05.png`、`cold_start_01..05_operable.png`。
- `G0-2a_self_check_first_night/survive3_runs/run{1,2,3}/`：`map1_survive3.json`、4 张截图、`framework_log.jsonl`、`out.log`、`err.log`。`survive3/` 为前两次 3-run 连跑被外部中断的留档（非最终证据）。
- `G0-3a_static_200ms/wp6_200ms/`：`wp6_static_200ms.json`、`wp6_summary.json`、`wp6_traces.json`、`wp6_c1_pool_picks.json`、`wp6_framework_log_*.jsonl`、`framework_log.jsonl`。
- `G0-3a_static_200ms/map1_dryrun_15min/`：`map1_dryrun_summary.json`、`map1_dryrun_steps.json`、`map1_dryrun_heartbeats.json`、7 张截图（含 `07_death_panel.png`）、`framework_log.jsonl`、`out.log`、`err.log`。
- `G0-4a_input_stress/`：`wp4_async_summary.json`、`wp4_async_test.out.log`、3 轮 `wp4_async_evidence_run*.json` / `wp4_async_requests_run*.jsonl` / `wp4_async_log_rows_run*.jsonl` / `wp4_async_real_valid_run*.jsonl` / `load_sampler_run*.jsonl`、`framework_log.jsonl`；`retry_rounds1/`（单轮复测）。
- `G0-5a_illegal_inject/`：`wp4_gate_evidence.json`、`wp4_gate_injections.jsonl`、`wp4_gate_legal.jsonl`、`wp4_gate_line.jsonl`、`wp4_gate_log_rows.jsonl`、`framework_log.jsonl`。
- `G0-6a_self_check_death_panel/`：`death_panel_three_lines.txt`、`death_panel_config_原文.txt`、`map1_dryrun_07_death_panel.png`、`G0-6a_host自检回填.md`（host 实机自检用回填单）。
- `wp10_pack_test/`：`wp10_pack_test.json`。
- `wp3_proc_test_regress/`：`wp3_proc_test_evidence.json`（passes=112 result=PASS）、`framework_log.jsonl`（WP3 不在 21 套 runner 里，单独回归留证）。
- `regress/`：`_regress_result.txt` + 21 套各自目录。
- 失败样本：`project/qa/failures/S0_WP10_wp4_async_3rounds_host_load_fail_90_9.txt`（新增 1 个；`qa/failures/` 既有 `.gitkeep` + 48 个，本轮未删任何旧样本）。

## 3. 证据目录（`project/qa/gates/S0_WP10_20261223/`）

见 §2.6。总文件数 `230 个文件 / ≈53 MB`。旧 gate 未改；他人/reviewer 目录未动。

## 4. 实跑数字（串行，同一时刻仅一个 Godot 进程；`--log-file=` 隔离到各自证据目录）

### 4.1 WP10-1 单测 + 受改动影响的直接回归（本轮）
| 套件 | 结果 | 备注 |
|---|---|---|
| `wp10_pack_test`（新） | **PASS 35 / FAIL 0** | 证据 `wp10_pack_test/wp10_pack_test.json` |
| `wp3_proc_test` | **PASS 112 / FAIL 0**（~140 s） | 不在 21 套 runner 内；证据 `wp3_proc_test_regress/`（`python_exe=C:/Users/…/Python314/python.exe`、`project_dir=D:/GameDev/project/ashland/project`，dev 行为不破） |
| `wp1_input_test` | PASS 92 / FAIL 0（9.2 s） | 亦在 regress 内 |
| `data_separation_test` | PASS 55 / FAIL 0（14 s） | 亦在 regress 内 |

### 4.2 §5-1 冷启动×5 + §5-6 进程清理（`G0-1a_self_check_launch/wp10_stage_smoke.json`，6 次启动全 PASS）
| boot | 模式 | 窗口出现 ms | 可操作 ms | llm_ready ms | hang | 退出 ms | 清理完成 ms | 残留 llama/python/ashland | llama.pid 退出后 | 端口释放 | llama 端口 |
|---|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 正常退出 | 2460 | 5454 | 11863 | 0 | 4541 | 4682 | 0/0/0 | false | true | 53074 |
| 2 | 正常退出 | 2303 | 4873 | 12450 | 0 | 7391 | 7527 | 0/0/0 | false | true | 59220 |
| 3 | 正常退出 | 2182 | 4759 | 11807 | 0 | 9320 | 9453 | 0/0/0 | false | true | 52096 |
| 4 | 强杀 | 1992 | 4551 | 10491 | 0 | 147 | 640 | 0/0/0 | false | true | 49679 |
| 5 | 强杀 | 1803 | 4372 | 10092 | 0 | 147 | 634 | 0/0/0 | false | true | 50394 |
| 6 | 强杀 | 1720 | 3657 | 9552 | 0 | 137 | 637 | 0/0/0 | false | true | 64133 |

- 6/6：窗口标题「烬土 Ashland S0」、Responding=true、`checks` 全 true（`cold_all_window / cold_all_operable_le_40000 / cold_no_hang / cold_all_responding / cold_window_title_ok / cold_subproc_from_stage / normal_all_clean / force_all_clean`）；子进程均来自 `stage_S0\python\python.exe` 与 `stage_S0\runtime\llama-server.exe`。
- 观感（人工看 `cold_start_01..05.png` + `_operable.png`）：约 1.7–2.5 s 出窗、约 3.7–5.5 s 可操作（HUD 四格表盘/地图/搭子气泡完整无黑屏）；约 9.5–12.5 s 本地模型就绪；无假死。
- boot1 框架日志含 `model_call=1, fallback=1`（导出包首次模型调用 R_TIMEOUT 4500 ms 走兜底，见 §9 已知缺陷 1）。

### 4.3 §5-2 首夜×3（`G0-2a_self_check_first_night/survive3_runs/run{1,2,3}`，`map1_survive3.gd --runs=1 --map-profile=map_v1 --timescale=4`）
| run | 墙钟 ms | survived | hp | temp | day_index | game_t | steps_ok | 截图 |
|---|---|---|---|---|---|---|---|---|
| 1 | 124757 | true | 100 | 35.9 | 2 | 483.38 | true | 4 |
| 2 | 126748 | true | 100 | 35.9 | 2 | 483.37 | true | 4 |
| 3 | 124846 | true | 100 | 35.9 | 2 | 483.39 | true | 4 |

- 每 run：全新档 → WASD 采 wood×1/grass×2 → B 背包真左键点「火把（现在能做）」合成（craft_log op=done）→ 按 1 持火把 → 夜段（night_factor=1.0、alpha=0.52、lights=[torch 96 px]、HUD「第 1 天 · 夜晚」）→ 天亮（「第 2 天 · 白昼」、hp 100、temp 35.9、未死亡）；`nightfall end_macro=M_FOLLOW`。
- 过程如实：`--runs=3` 连跑 2 次在 run2/run1 夜段被**宿主机外部中断**（Godot exit 0、`_exit_tree 完成`、err.log 0 B、无脚本报错）→ 拆 `--runs=1` ×3 目录重跑；`survive3/` 旧目录为两次被中断留档，不作最终证据。
- `--timescale=4` 为压缩墙钟（游戏 480 s → 墙钟 ~125 s；输入通道/状态 tick/死亡结算同一代码路径）。

### 4.4 §5-3 输入压力 50 条（`G0-4a_input_stress/`）——**本轮 FAIL，如实记录**
| 轮 | 负载 | PASS/FAIL | HTTP200 | lat_avg / max ms | burst `>16.7ms` | `>=100ms` / `>=500ms` | maxgap burst ms | 排空单次 max ms | submit 单条 max ms | 网关计数（实得/应 51） | burst 期间 CPU avg |
|---|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 否 | 31 / 2 | 50/50 | 4511 / 6322 | 0.31 % | 0 / 0 | 67.72 | 9.516 | — | 49 | 97.2 % |
| 2 | 是 | 30 / 3 | 50/50 | 8775 / — | 0.42 % | 0 / 0 | 71.10 | 15.250 | 3.218 | 25 | 100.0 % |
| 3 | 否 | 29 / 4 | 50/50 | 5015 / — | 0.59 % | 0 / 0 | 69.16 | 8.255 | 4.084 | 44 | 98.0 % |
| 复测（单轮） | 否 | 30 / 3 | 50/50 | 4739 / 8745 | 0.57 % | 0 / 0 | 63.21 | 14.420 | — | 47 | 97.7 % |

- 帧率主指标（§5-3「波动 <5%」）：burst `>16.7ms` 帧 0.31 % / 0.42 % / 0.59 %，`>=100ms` 0，`>=500ms` 0，maxgap 63–71 ms，HTTP 200 50/50（每轮 50 条全回）→ **不卡帧成立**。
- FAIL 项全部为 WP4 返工定的绝对时序阈值/快照：`排空单次最大 ≤5 ms`、`submit 单条 ≤2 ms`、`burst 全部过网关 counted==51`。当时主机被其它会话进程（DoubaoWork / DSH NEXT / msedge / explorer / 多 pwsh）占满（CPU avg 97–100 %）；空闲机基线 `S0_WP4_20261222_d5_rework`（3 轮 33/0：lat_avg 2945/4084/3082 ms、drain 1.29/1.09/2.12 ms、submit_total 8.5/16.0/6.8 ms）不可比。
- 失败样本：`project/qa/failures/S0_WP10_wp4_async_3rounds_host_load_fail_90_9.txt`（3 轮 + retry 明细 + CPU 快照）。**未写 PASS**；建议空闲机复跑。
- 因果边界：WP10 仅改 `project_dir/config` 定位（同值）与 `resolve_python_exe`，未动 Gateway/InferenceClient/排空 K=4/测试门槛；同机同代码 `wp4_gate_test` 40/0、`wp6_fallback_test` 148/0 与 21 套回归通过（§4.6）。

### 4.5 §5-4 非法注入 100 条（`G0-5a_illegal_inject/`，`wp4_gate_test` PASS 40 / FAIL 0，约 3 s）
- `A_injections`：`total=100`、**`executed=0`**、`execute_count_total=0`、`accepted_delta=0`、`rejected_delta=94`、`timeout_delta=6`、`refused_total=100`、**`fallback_hook_delta=100`**；12 类分布 `enum_intent_bad 8 / fabricated_macro 8 / enum_verb_bad 8 / enum_mood_bad 6 / target_not_found 10 / multi_key 8 / missing_key_or_type 14 / ttl_ms_over 8 / rule_invalid 16 / timeout 6 / line_overlong_closable 4 / line_overlong_unclosable 4`；`B_legal total=12 passed=12`。

### 4.6 §5-5 静止检测（F-09「新或刷新」200 ms 口径，`G0-3a_static_200ms/`）
| 证据 | 命令 | 结果 |
|---|---|---|
| `wp6_200ms/`（`wp6_fallback_test` D3 段） | `--headless --path project\godot --script res://tests/wp6_fallback_test.gd -- --evidence=… --log-file=…`（135 s） | **PASS 148 / FAIL 0**；`seq_duration_ms=67088`（∈[60,120] s）、32 条触发（input 24 + event 8）、**`static_count=0`**、`max_ms=83`、`min_ms=6` |
| `map1_dryrun_15min/`（15 分钟自由游玩，1:1 真实时钟） | `Godot --path project\godot --script res://tests/map1_dryrun.gd -- --evidence=… --with-status-tick --map-profile=map_v1 --log-file=…`（15:14:26→15:29:36，exit 0，910 s） | **DONE：`wall=905.0 s  steps=33 ok=33 fail=0  shots=7  hurt=1 threat_touch=1 nightfall=2  log_bad=0  ack=35 all<=200ms=true`**；`verdict` 10 项全 true；`checks.input_ack`：`n=35, reactions_n=12, all_le_200ms=true, max_react_ms=1, no_reaction=0, over_200ms=0`，`verdicts new=12 / path_bubble=2 / refresh=3 / supersede=18`；`reactions_200ms` 12 条 0–1 ms |

- dryrun 其它：`day2.day_index=2`（「第 2 天 · 白昼」、距天黑 4 分 56 秒）；`death.lines = ["你死了：夜里冻僵","当时缺的：一处火源","下次：天黑前60秒回营地，或先做营火"]`（day1 t=460.58 `death_by_cold`，面板 visible，按钮「重开一局」+「3 秒后在营地复活…」）；`respawn` hp 80 / t=463.45 回营；`event_counts hurt 1 / hp_low 1 / threat_touch 1 / nightfall 2`；`framework_log new_rows=69 bad_rows=0 rejected_delta=0`；7 张截图（01_open/02_bag/03_craft_panel/05_night_torch_glow/06_threat_windup/07_death_panel/08_day2）。
- 「10 分钟静止」＝本轮 15 分钟 dryrun 全程（无输入无事件心跳段按口径不计、逐段在 `map1_dryrun_heartbeats.json`）+ `wp6_200ms` 的 67 s 高密度触发序列，两者静止均 0。

### 4.7 全回归 21 套（`regress/_regress_result.txt`）
`pwsh project\qa\tools\run_regress_map1.ps1 -Base "D:\GameDev\project\ashland\project\qa\gates\S0_WP10_20261223\regress"`（headless，串行）：

| 套件 | 结果 | ms | err(B) |
|---|---|---|---|
| wp0_smoke | == WP0 SMOKE: PASS（PASS 26 / FAIL 0）== | 12929 | 0 |
| wp1_input_test | == WP1 INPUT TEST: PASS（PASS 92 / FAIL 0）== | 9216 | 0 |
| wp4_gate_test | == WP4 GATE TEST: PASS（PASS 40 / FAIL 0）== | 2978 | 0 |
| wp5_macro_test | == WP5 MACRO TEST: PASS（PASS 105 / FAIL 0）== | 46172 | 0 |
| wp6_fallback_test | == WP6 FALLBACK/EVENT TEST: PASS（PASS 148 / FAIL 0）== | 135659 | 0 |
| wp6_5_ai_ops_test | == WP6.5 AI_OPS TEST: PASS（PASS 96 / FAIL 0）== | 32008 | 0 |
| wp7_direct_test | == WP7 DIRECT TEST: PASS（PASS 43 / FAIL 0）== | 129122 | 0 |
| wp8_aliveness_test | == WP8 ALIVENESS TEST: PASS（PASS 155 / FAIL 0）== | 3262 | 0 |
| wp9a_art_test | == WP9a ART TEST: PASS（PASS 57 / FAIL 0）== | 6957 | 0 |
| data_separation_test | == S0 DATA SEPARATION TEST: PASS（PASS 55 / FAIL 0）== | 14429 | 10984 |
| s0_partner_behavior_test | == S0 PARTNER BEHAVIOR TEST: PASS（PASS 42 / FAIL 0）== | 54066 | 3431 |
| wp9_batch1_test | == WP9 BATCH1 TEST: PASS（PASS 54 / FAIL 0）== | 28013 | 0 |
| wp9_batch2_test | == WP9 BATCH2 TEST: PASS 78 / FAIL 0 == | 41237 | 0 |
| wp9_batch3_test | == WP9 BATCH3 TEST: PASS 79 / FAIL 0 == | 43616 | 0 |
| s0_no_memory_gate_test | == MAP1E H2 NO-MEMORY GATE: PASS（PASS 5 / FAIL 0）== | 2607 | 0 |
| map1_profile_test | == MAP1A PROFILE: PASS（PASS 48 / FAIL 0）== | 1095 | 0 |
| map1_camera_test | == MAP1B CAMERA: PASS（PASS 22 / FAIL 0）== | 4263 | 0 |
| map1_click_align_test | == MAP1B CLICK ALIGN: PASS（PASS 14 / FAIL 0）== | 4920 | 0 |
| map1_walk_test | == MAP1C WALK: PASS（PASS 32 / FAIL 0）== | 9298 | 0 |
| map1_spawn_test | == MAP1C SPAWN: PASS（PASS 29 / FAIL 0）== | 14392 | 0 |
| map1_threat_test | == MAP1E THREAT: PASS（PASS 15 / FAIL 0）== | 26028 | 0 |

- 21 行全部 exit=0（21/21 PASS）；驱动 project\qa\tools\run_regress_map1.ps1（headless，串行，证据落 egress/<test>/）。data_separation_test errB=10984、s0_partner_behavior_test errB=3431 为 Godot 告警类 stderr，测试均 PASS 不退。

### 4.8 数据分离白名单复扫
- 命令：python project\qa\tools\scan_hardcode.py project\godot project\qa\gates\S0_WP10_20261223\rescan_after.json → **files 41 / hits 1184**（与 Ark-A3 基线 41 文件 / 1184 命中一致，**WP10 未新增未入册字面量**；本批未改 project/config/hardcode_whitelist.json）。
- 佐证：全回归 data_separation_test PASS 55 / FAIL 0（未入册 0；白名单失效 0；files 41==41 / hits 1184==1184 对账一致）；新单测 wp10_pack_test E 段 2 项静态门禁 PASS。

## 5. key 安全核查
- `stage_S0/config/model_providers.json`：`api_key` 字面 0 命中（空表），整包 `sk-[A-Za-z0-9_\-]{12,}` 0 命中（`build_stage_s0.ps1` 组装时扫）。
- 仓库 / gate 证据 / framework_log / 失败样本：无真 key；假 key 常量只在 tests（`sk-FAKE-…-DO-NOT-LEAK`）。
- `stage_S0` 二进制不入 git；`sha256_manifest.txt` 可在包内 `Get-FileHash` 复核。

## 6. 文件 diff 与 D1–D16 对账

- `git diff --stat pre-S0..HEAD`（HEAD=`71619d5`，未含本 commit）：**1948 files changed, 699718 insertions(+), 8920 deletions(-)**（S0 开工到 Ark-A3 全部；含旧 `src/` 删除与新工程）。
- 本 commit 改动（9 个运行期 `.gd`；`git diff --stat -- project/godot` 见 commit）：`proc_manager.gd` | 42+ / 其余 8 文件各 2–6 行；新增（文本，入 git）：`export_presets.cfg`、`tests/wp10_pack_test.gd`、`qa/tools/build_stage_s0.ps1`、`qa/tools/wp10_stage_smoke.ps1`、`build/stage_S0/{.gitignore,README.md,操作卡_键位.md,启动烬土.bat,sha256_manifest.txt}`、`qa/gates/S0_WP10_20261223/**`、`qa/failures/S0_WP10_*.txt`、`handoff/s0_dev_receipt_WP10.md`；**未 add**：`stage_S0` 大二进制、`tests/*.uid`、他人/禁项文件（`handoff/s0_map1_kickoff_20261223.md`、`handoff/s0_play_acceptance_defs_v1.md`、`project/config/{event_v0,s0_exec_rules,s0_partner,s1_buildings,s1_mood}.json`、`handoff/art_*`、`contracts/art_*`、`art/**`、`*_reviewer/`、`S0_WP9_20261222/regress_final/*`、`project/godot/wp6_fallback_test/`）；`project/qa/failures/S0_WP3_*.txt` 4 文件在提交前已 `git checkout --` 还原（回归重写仅路径/耗时差异）。

**D1–D16 对账（施工单 §1.1 D1–D14 + §1.2 注记 D15/D16；本轮 WP10 只动打包/路径层，不新增玩法项）**

| 条目 | 内容 | S0 状态 | 本轮 WP10 相关/证据 |
|---|---|---|---|
| D1 | Godot 4 工程骨架 + Entity 接口 + 主场景（玩家+搭子） | 已交付（WP0；主场景 `scenes/main.tscn` 被导出进 pck） | §4.2 冷启动 6 次；§4.3 survive3 3 次；§4.6 dryrun |
| D2 | 输入映射层全套键位 | 已交付（WP1；`wp1_input_test` 92/0） | §4.6 regress；`G0-1a` boot fw 有 `evt=input` |
| D3 | `framework_log` | 已交付（WP2；只追加按天轮转，导出包落 `<exe同目录>/logs/framework_log/`） | `G0-1a/boot*_fw.jsonl`、dryrun `framework_log.jsonl`（`bad_rows=0`） |
| D4 | 子进程管理 | 已交付（WP3；本轮去硬编码 python + stage 内置解释器/runtime） | `wp3_proc_test` 112/0；`G0-1a` 子进程来自 stage 且 6/6 清理 |
| D5 | 异步推理通路 | 已交付（WP4；`wp4_async_test` 本轮受宿主机负载 FAIL，如实记录） | §4.4（失败样本） |
| D6 | JSON 校验网关 | 已交付（WP4；`wp4_gate_test` 40/0） | §4.5 100 注入 0 执行 |
| D7 | 队列与熔断 | 已交付（WP5；`wp5_macro_test`） | §4.6 regress |
| D8 | 六条写死宏 | 已交付（WP5） | §4.6 regress（`wp5_macro_test`/`wp6_fallback_test`） |
| D9 | 兜底三件套 | 已交付（WP6） | `wp6_fallback_test` 148/0（§4.6） |
| D10 | 肌肉层抢占 | 已交付（WP6） | 同上；dryrun `event_end_log` 含 `preempted_by:hurt` |
| D11 | 危机事件 v0 | 已交付（WP6） | dryrun `event_counts hurt/hp_low/threat_touch/nightfall` |
| D12 | 非文字指令通路（Q/F/G） | 已交付（WP7；`wp7_direct_test` 43/0） | §4.6 regress |
| D13 | 上下文与人设 | 已交付（WP8；`wp8_aliveness_test` 155/0） | §4.6 regress |
| D14 | AI 玩家专属操作窗口 | 已交付（WP6.5；`wp6_5_ai_ops_test` 96/0） | §4.6 regress；导出包 HUD 右缘可见 `[AI 窗口 (F8)] / [模型配置] / [Token 流水]` 按钮（`cold_start_*_operable.png`） |
| D15 | Ark provider（测试基建，host 拍板开放） | 已交付（Ark-A1 `781f750`，tag `s0-ark-a1`） | `config/model_providers.json` 空表随包；导出包可切 `ark` |
| D16 | 模型配置 UI + Token 流水（测试基建） | 已交付（Ark-A2 `6bfb35b`） | 同上；`[模型配置] [Token 流水]` 按钮进导出包 |

## 7. 未做项 / 受限（如实）
1. **G0-1 / G0-6 正式档（5 名陌生人）未做**：挂起待补（GLM 回执 67 §1：判据不改）；本批只 `G0-1a / G0-6a 自检档`。**不写「S0 已封门」**。
2. **§5-3 输入压力 `wp4_async_test` 本轮 FAIL**（3 轮 90/9 + 单轮 30/3）：宿主机被多会话进程占满（CPU 97–100 %），非空闲机复跑；未在空闲机复验 → 不写 PASS、落失败样本。
3. **首夜×3 用 `--timescale=4`**（游戏 480 s ↔ 墙钟 ~125 s）＋ `map1_survive3` 固定动作脚本，不是 3 名真人手工"不查攻略"记录；真人手玩属 G0-1/G0-2 正式档（host 实机）。
4. **§5-5「10 分钟录像时间戳」**：无屏幕录像文件；以 15 分钟 dryrun + 67 s 密集触发序列的 `framework_log` + `input_ack_log`/`heartbeats` + 7 张截图佐证（施工单允许交叉核对口径）。
5. **21 套 runner 未含** `wp10_pack_test`、`wp3_proc_test`、`model_provider_test`、`model_ui_test`：`wp10_pack_test`/`wp3` 已单独跑并留证（§4.1）；Ark 两套随 A3 回执（108/0、64/0）。
6. **stage 包体积 1290.8 MB**：主要是 `runtime` 1134.9 MB（gguf + llama-server 依赖 dll）；未做压缩（zip 也需 host 侧解压）；未做 exe 图标/版本资源（`modify_resources=false`）、未签名（`codesign/enable=false`）。

## 8. 已知缺陷（含复现步骤）
1. **导出包首次模型调用 R_TIMEOUT 走兜底**：`stage_S0\ashland.exe` 冷启动后第一次 `model_call` 在 4500 ms 超时（`R_TIMEOUT`）→ `fallback`（`boot1_fw.jsonl` 见 `fallback=1`；其后 `llm_ready` 约 9.5–12.5 s 才到，首位请求发起时 llama 尚未 warm）。复现：解压 stage → 双击 `ashland.exe` → 开局立即触发一次对话/吹哨 → 看 `logs/framework_log/YYYY-MM-DD.jsonl` 出现 `evt=model_call result=timeout` + `evt=fallback src=pool`。影响：仅首次回复走池句，无崩溃、无卡顿；后续请求正常。建议（未做，属 WP4/WP3 既有机理）：`llm_ready` 前不发真请求或首次超时放宽。
2. **`wp4_async_test` 在繁忙宿主机上的绝对时序阈值失败**（见 §4.4）：`排空单次最大 ≤5 ms`、`submit 单条 ≤2 ms`、网关计数快照 `==51`。复现：宿主机 CPU 被其它程序占 95 %+ 时 `--headless --path project\godot --script res://tests/wp4_async_test.gd -- --with-llm --rounds=3 --load-rounds=2 --evidence=<dir> --log-file=<dir>\framework_log.jsonl`。影响：仅测试判据，不影响玩法；空闲机复跑通过（旧基线 33/0）。
3. **宿主机外部关闭窗口导致窗口化测试偶发静默退出**（非产品缺陷）：同机 `map1_survive3`（`--runs=3` 连跑 2 次在夜段 exit 0、`_exit_tree 完成`、err.log 0 B）与 cargo smoke 未再复现；`--runs=1` 拆跑后 run3 曾 1 次同现象、自动重试第 1 次即 PASS。复现：在本机多会话交互桌面跑窗口模式 Godot 长测，若窗口被外部程序关闭即干净退出（Godot 默认 auto_accept_quit）。影响：仅本机测试环境，不影响 stage 包。
4. **导出包 `os.get_name`/DPR 等无异常**；唯一肉眼观感：`cold_start_*_operable.png` 桌面右侧有一大蓝发女仆立绘叠层（宿主机桌面宠物/其它会话窗口，`CopyFromScreen` 全屏抓取带入），**不是游戏内容**。
5. **G0-1a 首夜截图** 第 1 次（`survive3/` 留档）与最终证据不混用；`survive3/` 内的半套文件保留但不作证据（README 已注）。

## 9. host 实机待办
1. **解压即启动验收**：把 `D:\GameDev\project\ashland\project\build\stage_S0\` 整文件夹拷到另一台/另一目录 → 双击 `ashland.exe`（或 `启动烬土.bat`）→ 约 2 s 出窗、约 5 s 可操作、约 10–12 s 本地模型就绪；`Get-FileHash` 对照 `sha256_manifest.txt`。
2. **G0-1 正式档**：1 名未接触过本项目的陌生人从双击开始原生操作 ≥1 次，记录观感（截图/录像）。
3. **G0-6 正式档**：5 名未接触过本项目的陌生人各开一次 → 看死亡面板三行 → 记录原话「ta 说下一步该做什么」→ ≥4/5 算过。可先用 `G0-6a_host自检回填.md` 自检并回填。
4. **Ark 实机 5 条**（沿用 Ark 回执 §7）：`[模型配置]` 填真 key + 选/手填 14 模型之一 → `[测试连接]` → 实机一次真调用 → `[Token 流水]` 对账 → 断网/错 key 兜底 → 切回 local；14 模型表仍空（`ark.models=[]`），需 host/GLM 填 `[{id,label,note}]`；两 UI 入口键位仍留口（`toggle_keycode=0`，按钮入口在 HUD 右缘）。
5. **空闲机复跑 `wp4_async_test`**（3 轮 + 负载轮，口径同 `S0_WP4_20261222_d5_rework`）以替换本轮 FAIL 证据。
6. **备注**：`s0-ark-a3` tag 已存在指向 `71619d5`（与 `s0-ark-a1 781f750`、`s0-ark-a2 6bfb35b` 一致），**无需重打**。

## 10. 不做（与本单无关，未动）
不动 S0 玩法/数值/`pool_sentences`/`framework_log` 11 字段；不改 MAP1 `map_v1` 逻辑；不动 `build/ashland.exe`（根目录 M5-B 旧件）；不动 `project/build/stage_S0/.gitkeep`；不把大二进制/`tests/*.uid` 加进 git；不修改/不 add 他人与禁项文件；不把 `qa/failures/` 旧样本删除；不在旧 gate 目录写文件；不写「S0 已封门」。

—— 工程执行代理（o_000bZHWiXH6），2026-12-23
## 11. 追加段（2026-12-23 · D13a 最小聊天窗合入后重打 WP10 包）

- 触发：GLM 裁定 `A-068-GLM` 的 D13a（最小聊天输入窗 + 提交即 200 ms ack）已合入 commit `05ab94c`（tag `s0-d13a`，基线 `da14175`）；本段记录**重打后的新包与验收实跑**。D13a 细节见 `handoff/s0_dev_receipt_D13a.md`；重打包证据 `project/qa/gates/S0_D13a_20261223/repack/`（`README.md` + `wp10_pack_test/` + `G0-1a_self_check_launch/` + `G0-2a_self_check_first_night/survive3_runs/run{1,2,3}/`）。本段之后的 commit 为「WP10 repack」独立 commit（不改 D13a tag）。
- 重打命令：`pwsh project/qa/tools/build_stage_s0.ps1`（全量：导出 `Windows Desktop` release → config 复制+`sk-` 扫描 → runtime → bridge → 内置 python + 自检 → 日志目录/文本壳 → sha256_manifest → build_info.json），日志：`导出完成 8s`、`python 自检 PY_OK 3.14.10 …`、`stage 总计：741 个文件，1290.8 MB`、`DONE`。

### 11.1 新包（`project/build/stage_S0/`）

| 项 | 旧包（da14175） | 新包（**05ab94c / tag s0-d13a**） |
|---|---|---|
| 路径 | `D:\GameDev\project\ashland\project\build\stage_S0\` | 同路径（原地重打） |
| 文件数 / 字节 | 741（含 `build_info.json`）/ 1,353,466,277 B ≈ 1290.8 MB | **741（含 `build_info.json`：top 9 + bridge 1 + config 28 + python 649 + runtime 54）/ 1,353,482,751 B ≈ 1290.8 MB**（δ +16,474 B） |
| `ashland.exe` | `582330ed96d4981bc408e6db5cf2c46033c5e46c43254f229a6ab1ee1711f9eb` | 同左（不变） |
| `ashland.pck` | `0f0f265b…0c99f1` | **`bf1ad55bc6806aa1f1f2945c863e0c595952f771b8ba8b052974807458991415`**（20852572 B；pck 内 `chat_input_ui` / `ChatInputUi` / `chat_input_ui.gd` 命中 = 含 D13a 聊天输入窗） |
| 其余 5 项 sha256（`sha256_manifest.txt` 7 项内） | — | 不变：`bridge/proc_manager.py 0799b5d1…6733566`、`config/model_providers.json fba22879…ff534`、`python/python.exe d718435b…c7a000`、`runtime/llama-server.exe c2e2e386…3a009`、`runtime/models/qwen2.5-1.5b-q4_k_m.gguf 6a1a2eb6…e9407e` |
| 包内 config | 无 key、14 模型表空 | 同（`model_providers.json` 无 key 字段；构建脚本 `sk-` 扫描 0 命中；`default_provider=local`） |
| `build_info.json` | — | `built_at 2026-12-23 17:03:58`、`files 741`、`total_bytes 1353482751`、`git_head 05ab94c`、`python_probe PY_OK 3.14.10` |
| git | 5 文本壳 | 仅 `sha256_manifest.txt`（pck 行）变化；`README.md / 操作卡_键位.md / 启动烬土.bat / .gitignore / .gitkeep` 未变；`ashland.exe/pck/config/runtime/python/bridge/logs/build_info.json` 仍被 `.gitignore` 忽略不入 git |

### 11.2 验收实跑（串行；证据 `project/qa/gates/S0_D13a_20261223/repack/`）

1. **`wp10_pack_test`：PASS 35 / FAIL 0**（exit 0，err.log 0 B；`repack/wp10_pack_test/wp10_pack_test.json`）——base_dir 判定 / `ASHLAND_PROJECT_DIR` 覆盖 / `resolve_python_exe` 四级 / `configure()` 实跑 / 9 文件静态门禁全过。
2. **冷启动×5 + 进程清理×6**（`wp10_stage_smoke.ps1 -OutDir …\repack\G0-1a_self_check_launch`）：窗口 1580–4249 ms、可操作 3513–7247 ms、llm_ready 8448–13982 ms、hang 0；`checks` 8 项全 true（`cold_all_window / cold_all_operable_le_40000 / cold_no_hang / cold_all_responding / cold_window_title_ok / cold_subproc_from_stage / normal_all_clean / force_all_clean`）；正常退出×3（boot1–3，exit 4342/6086/4931 ms）+ 强杀×3（boot4–6，exit 133/140/133 ms）每次 `residual(llama/python/ashland)=0/0/0`、`runtime/llama.pid` 已删、端口已释放；`cold_start_0{1..5}.png` + `_operable.png`。
   - `boot1_fw.jsonl` 仍见旧已知缺陷（首次 `model_call` R_TIMEOUT 4500 ms → fallback 1 条；`llm_ready` 13.98 s），其后正常；`boot3_fw.jsonl` evt：proc=4 / input=1 / action=1。
3. **新档首夜×3**（`map1_survive3.gd --runs=1 --map-profile=map_v1 --timescale=4`，`repack/G0-2a_self_check_first_night/survive3_runs/run{1,2,3}/`）：**3/3 survived=true、steps_ok=true**，hp=100.0、temp=35.90、hunger=69.29、day_index=2、game_t=483.39/483.39/483.34、wall=124.5/124.3/124.5 s、err.log 0 B；每次 4 张截图（01_open/02_craft_panel/03_night_torch/04_dawn_day2）+ `map1_survive3.json` + `framework_log.jsonl`。
   - 注：`--runs=1` 时脚本 `quit(0 if ok_n==RUNS else 1)`（RUNS=3 常量）恒 exit=1、日志行 `PASS 1/3` —— 与 WP10 同口径，判据取 `runs[0].survived/steps_ok==true`，非失败。
4. **D13a 门禁**（同目录 `S0_D13a_20261223/`）：`chat_input_test` PASS 88 / FAIL 0；全量回归 21/21 PASS；白名单复扫 unreg 0 / stale 0（42 文件 / 1201 命中 / 915 条）——详见 `handoff/s0_dev_receipt_D13a.md` 与 `S0_D13a_20261223/README.md`。

### 11.3 未做 / 口径（沿用 §7）
- **不写「S0 已封门」**：G0-1 / G0-6 正式档（5 名陌生人）仍挂起待补；D13a 不进 S0 十条、不新增 S0-11；STT 归 S3 本轮不做。
- `wp4_async_test` 输入压力未在空闲机复跑（沿用 §4.4 失败样本 `qa/failures/S0_WP10_wp4_async_3rounds_host_load_fail_90_9.txt`；本轮未改其路径代码）；旧 gate `S0_WP10_20261223/**` 未动。
- 包内聊天窗的按键手感（Enter 开条 → 输入 → Enter 发送）在导出包实机由 host 开测；工程侧确定性证据为 `chat_input_test`（88/0）+ pck 内含 ChatInputUi。

—— 工程执行代理（o_000bZHWiXH6），2026-12-23（D13a 重打包追加段）