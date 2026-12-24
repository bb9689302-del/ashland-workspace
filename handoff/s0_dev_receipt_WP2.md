# S0 交付回执 · WP2（framework_log 写入器 · D3）

日期：2026-12-21　执行位：工程执行代理（o_000bZHWiXH6）　依据：《烬土_阶段施工单_S0》§1.1 D3、§2.1、§4 WP2

## 1. 对应条目（D3）

| 完成定义 | 实现位置 | 实测证据 |
| --- | --- | --- |
| 行格式按 §2.1（JSON Lines、11 字段） | `project/godot/systems/log_writer.gd`：`FIELD_ORDER=[ts,tick,stage,evt,actor,target,src,tok_in,tok_out,lat_ms,result]`，`JSON.stringify(row,"",false)` 保序；`stage` 固定 `"S0"`；无目标 `target` 写 JSON `null` | 终版 7415 行逐行校验 11 键顺序/类型/枚举/ISO 正则：bad=0（`wp2_log_verify.log`：「7415 行全部可解析…bad=0」） |
| 枚举合法才写，非法整行拒写 | `EVTS` 9 值 / `ACTORS` 3 值 / `SRCS` 4 值 / `RESULTS` 4 值 校验，非法则 `rejected_rows+=1` + `push_error` + 返回 false | `wp2_writer_test.log`：4 类非法注入（bogus_evt/god/magic/unknown）全拒写、文件行数不变；样例落 `qa/failures/S0_WP2_invalid_row_attempts.txt` |
| 只追加不覆盖 | `_ensure_open()`：文件存在→`READ_WRITE`+`seek_end()`；每次写前再 `seek_end()` | `wp2_log_verify.log`：soak 前 3 行/517 B 的 SHA256 `B5BF9C2AFDDD21DA78688A9899933F7FAA6A0F5E59D78C9B0AE2A552FD631C00` 原样保留在文件头；连跑后 3→7415 行（+7412） |
| 按天轮转 | `today()` 本地日期 → `<dir>/YYYY-MM-DD.jsonl`；`_fd_date` 变化即关旧开新 | `wp2_writer_test.log`：跨天写生成 `2026-12-20.jsonl`(4 行) 与 `2026-12-21.jsonl`(4 行)，写回旧日期追加到旧文件且另一天文件不被触碰 |
| 路径 = `project/logs/framework_log/YYYY-MM-DD.jsonl` | `default_dir()` = `res://` → `../logs/framework_log`（实测 `D:/GameDev/project/ashland/project/logs/framework_log`） | `wp2_writer_test.log` 第 1 条 PASS；终版文件 `2026-12-21.jsonl` 1,239,412 B，SHA256 `472CCC30CBC81FF53939A4586EFDA2239BD972E7472A4FA7390CE0738E8560B2` |
| 每帧关键决策 1 条（埋点） | `main.gd` 启动写 1 条 `proc`；`input_map.gd:_telemetry()` 在 12 处埋点：左键执行（ok：input+action / fail：input reject）、点地移动、右键取消（3 支）、Tab 锁定/解、空格拾取、Q 轮盘开/选（input player + action partner src=macro）、F 指向、快捷栏 1–8 | 连跑 7411 行：`evt={input:5094, action:2317, proc:4}`，`result={ok:6035, reject:1380}`，`src={rule:6951, macro:464}`，`actor={player:6484, partner:927, system:4}` |
| 不参与推理 | 写入器只被 `main.gd`/`input_map.gd`/测试引用；无任何读日志代码路径 | `log_writer.gd` 无读接口（仅 `default_dir/file_exists` 用于打开与测试校验） |
| **连跑 10 分钟：可解析、无断行、无覆盖** | — | run2：`== WP2 SOAK: PASS（cycles=463 rows=7411 elapsed=600.8s bytes=1239412 rejected=0 write_failures=0）==`，stderr 0 行；`== WP2 LOG VERIFY: PASS（PASS 23 / FAIL 0；lines=7415 bad=0 soak_rows=7411 soak_duration=600.8s）==`，exit 0，stderr 0 行 |

写入器细节：`write_row(...)` 每次 `store_line` + `flush()`（逐行落盘，断行风险=单行写入）；`_exit_tree()` 关闭句柄；`tok_in/tok_out/lat_ms` 为 int、缺省 0。

## 2. 可玩包路径 / 复跑命令

- 可玩包：`build/stage_S0/` 打包属 WP10，本轮未做；工程根 `D:\GameDev\project\ashland\project\godot`（`project.godot`），启动：`Godot_v4.8-stable_win64_console.exe --path project/godot`。
- 复跑命令（均 exit 0）：
  - 写入器单测：`Godot…console.exe --headless --path project/godot --script res://tests/wp2_writer_test.gd` → `PASS 19 / FAIL 0`（stderr 20 行 = 4 次非法行 `push_error` 的预期输出）
  - 种子：`… --script res://tests/wp2_seed.gd` → `WP2 SEED: PASS（rows=3）`
  - 连跑：`… --script res://tests/wp2_soak.gd -- --duration=600`（真实 `Input.parse_input_event` 驱动主场景：点地/快捷栏/资源点击/F 指向/Tab 锁定/空格/Q 轮盘/右键取消/WASD，463 cycles）
  - 校验：`… --script res://tests/wp2_log_verify.gd` → `PASS 23 / FAIL 0`

## 3. 实机记录 / 证据路径（`D:\GameDev\project\ashland\project\qa\gates\S0_WP2_20261221\`）

- 终版（run2，通过）：`wp2_writer_test.log/.stderr.log`、`wp2_seed.log/.stderr.log`、`wp2_soak.log/.stderr.log`、`soak_pid.txt`(3092)、`pre_soak_state.txt`（lines=3 / bytes=517 / sha256 / first）、`wp2_log_verify.log/.stderr.log`、`wp2_log_verify_summary.json`、`run2_final_2026-12-21.jsonl`（终版日志归档，1,239,412 B，SHA256 同实盘文件）、`rotate_test/2026-12-20.jsonl`+`2026-12-21.jsonl`、`S0_WP2_20261221_import.out/.err.log`。
- 首轮（run1，soak PASS 但 verify FAIL 4 项，已定位并修复）：原样保留在 `run1_failed_verify/`（含 `2026-12-21.jsonl` 原件 1,250,094 B、`wp2_soak.log`、`wp2_log_verify.log`、`wp2_log_verify_summary.json`、`pre_soak_state.txt`、`S0_WP2_20261221_import.out/.err.log`）。
- run1 → run2 的两次修复：
  1. **产品缺陷（已修）**：`now_iso8601()` 原先两次读时钟（`get_datetime_dict_from_system(true)` 取秒 + `get_unix_time_from_system()` 取毫秒），run1 第 5649→5650 行出现 `12:41:43.917Z → 12:41:43.000Z`（tick 65489→65501）的 1 次回退。改为单次 `get_unix_time_from_system()` 再拆秒/毫秒（`get_datetime_dict_from_unix_time`）+ `static _last_unix` 钳制；`wp2_writer_test.gd` 新增「连续 3000 次单调不减且格式合法」回归断言（run2 回退 0）。
  2. 测试脚本 + 清场：run1 文件头 67 行是修 `sort_keys=false` 前旧版写入器留下的字母序键，导致整文件字段序校验 bad=67；verify 对 `pre_soak_state.txt` 首行前缀 `pre-soak state: ` 解析失败。修正 verify 解析并新增「soak 前 N 字节 SHA256 原样保留」校验；run1 日志归档、实盘清空后由最终版写入器写 3 行种子再连跑。

## 4. 文件 diff（相对 WP1 提交 eabc5fa）

- 改动（3）：`project/godot/main.gd`（+10/−1：建 LogWriter、注入 `input_layer.telemetry`、启动写 1 条 proc）；`project/godot/systems/input_map.gd`（+28：`telemetry` 字段与 12 处埋点）；`project/qa/gates/S0_WP1_20261221/wp1_input_test.log`（埋点接线后重跑 WP1 测试，仍 PASS 92/0，仅帧号/耗时数字变化）。
- 新增：`project/godot/systems/log_writer.gd`(+.uid)、`project/godot/tests/{wp2_writer_test,wp2_soak,wp2_log_verify,wp2_seed}.gd`(+.uid)、`project/godot/tests/{wp0_smoke,wp0_capture,wp1_input_test,wp1_capture}.gd.uid`（Godot 4.8 import 生成）、`project/qa/gates/S0_WP2_20261221/**`、`project/qa/failures/S0_WP2_invalid_row_attempts.txt`、`project/qa/failures/S0_WP2_run1_ts_regression.txt`。
- 未越界：无 WP3+ 代码；未动旧 `src/`、`build/ashland.exe`、`art/`；日志目录 `project/logs/framework_log/` 被 `.gitignore` 排除（运行期产物不入库，终版归档件在 gates 目录）。

## 5. 失败样本数量

`project/qa/failures/`：**2 份**（均不删）
1. `S0_WP2_invalid_row_attempts.txt`：4 次非法行写入（evt/actor/src/result 各 1）被拒写，文件行数不增。
2. `S0_WP2_run1_ts_regression.txt`：run1 verify FAIL 4 项的现场、根因、修复与重跑结论（run1 原件在 `run1_failed_verify/`）。

## 6. 已知缺陷（含复现步骤）

1. `tok_in/tok_out/lat_ms` 目前恒 0：尚无模型调用（WP4 才接），埋点只写 rule/macro 行。复现：看任一 `evt=action` 行，三字段均为 0。
2. 已发事件仅 `input/action/proc` 三类：`hurt/hp_low/threat_touch/nightfall/model_call/fallback` 未产生（危机事件 WP6、模型 WP4）。复现：连跑日志 evt 直方图只有这 3 键。
3. 逐行 `flush()`：每行一次落盘调用（run2 约 12.3 行/s 无压力）；若 WP4 后写频大幅上升，需改批量刷盘。复现：读 `log_writer.gd::write_row` 尾部 `_fd.flush()`。
4. 句柄以 Godot `FileAccess` 打开时独占共享模式：Windows 下其他进程用 `FileShare.Read` 打不开（PowerShell `[IO.File]::ReadAllLines` 报被占用；`Get-Content` 共享读可读）。复现：soak 运行中用 `[IO.File]::ReadAllLines` 读该 jsonl。
5. `ts` 取系统墙钟（UTC ISO8601，毫秒 3 位）；若系统时间被回拨，`_last_unix` 只保证单进程内不回退，不修正跨进程时间。复现：不可在本次实测中重现（run2 单调性 0 回退）。
6. 10 分钟连跑由 `wp2_soak.gd` 经 `Input.parse_input_event` 注入真实输入事件驱动主场景（463 cycles，非人手操作）；人手 10 分钟录屏属 G0 后续门禁材料。