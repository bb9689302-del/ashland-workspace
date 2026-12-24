# S0 交付回执 · WP5（D7 队列语义 + D8 六条写死宏：MacroRunner 宏执行器 + 六宏原子序列 + 六条失败补偿 + 队首覆写 / 5 s 熔断 / 同宏连续 3 次无进展）

日期：2026-12-22　执行位：工程执行代理（o_000bZHWiXH6）　依据：《烬土_阶段施工单_S0》§1.1 D7/D8、§1.2、§2.2、§2.4、§3、§4、§7；`project/config/macros.json`（GLM 定稿 v2）、`project/config/pool_sentences.json`、`action_schema.json`

```
S0 交付回执（WP5）
- 可玩包路径：build/stage_S0/（属 WP10，本轮未做；运行入口 project/godot，主场景 main.tscn 已挂 MacroRunner）
- 门禁材料：project/qa/gates/S0_WP5_20261222/（wp5 宏执行器实测 PASS 105 / FAIL 0、证据 JSON/JSONL、framework_log 导出行；regress/ 下 wp0 / wp1 / wp4_gate / wp4_async 回归）
- 失败样本：project/qa/failures/（本批新增 2 份；累计 33 份，均不删）
- 文件 diff：新增 33 个 / 改动 6 个（含本回执）；staged 统计 39 files changed, 12296 insertions(+), 4 deletions(-)（相对 HEAD 7e02687）
- 未做项：WP6–WP10 未动（兜底池本体、抢占、危机事件、chat 管线均未做；chat 包留在 pending）；未动 src/、art/、build/；§1.2 禁项 0
- 已知缺陷：11 条（含复现，见 §6）
```

## 1. 对应条目（WP5 完成信号逐条 → 实现位置 → 实测证据）

| # | 完成信号（WP5 指令） | 实现位置 | 实测证据（终版第 3 轮 / 3 连跑同为 PASS 105 / FAIL 0） |
| --- | --- | --- | --- |
| 1 | **宏执行器接网关 `pending`**，按 `macros.json` 执行原子序列（唯一来源，代码不另写一套） | `project/godot/systems/macro_runner.gd`（`class_name MacroRunner`，905 行）；`project/godot/scenes/main.tscn`（MacroRunner 节点）+ `main.gd` 装配 `configure(gateway, partner, player, api, world, log_writer, project_dir)`；`model_gateway.gd::note_executed/executed_entries`（`meta.executed` 回写）；`partner.gd::macro_retarget`（改目标点/停靠距，M_ATTACK 时清 `_point_target`） | 头 0 段 `wp5_macro_parse.json` + 测试首 6 项：`configure` 解析 `macros.json` + `pool_sentences.json` 无错（parse_errors=[]）；六宏全部载入 `["M_FOLLOW","M_GATHER","M_ATTACK","M_RETURN","M_FEED","M_HOLD"]`；atoms 条数 2/3/2/2/2/2；解析回读：M_FOLLOW `move_to keep=2.5m + wait 300 ms`、M_GATHER `interact ×2–3 / 0.8 s 每次 / 0.2 s 间隔 + pickup`、M_ATTACK `move_to keep=1.6m + attack 0.9 s/次`。`MacroRunner._load_configs()/_parse_atom()` 只读 `macros.json::macros[].atoms` 字符串（`_defs` 由它生成），代码内无第二套宏表。链路：网关 `deliver_model_output` → 校验通过 `pending.append(entry)` → `packet_accepted` → 执行器 `_process → _take_next → _start_job → _tick_job/_advance` 原子步机 → 结束 `gateway.note_executed(seq)`。终态快照：gateway accepted 23 / rejected 0 / execute 21 / pending 0；runner executed_total 21、job_records 21、compensation_log 10、spoken_log 8、superseded_log 3 |
| 2 | **六条宏原子序列**（move_to / interact / attack / pickup / wait / speak_pool）落实 §2.2 时长、次数、间距、保持距离 | 同上 `_step_move / _step_wait / _step_face_player / _step_interact / _step_pickup / _step_attack / _step_feed`；常量 `DEFAULT_KEEP_M={player:1.2,node:1.4,threat:1.6}`（macros.json 未写 keep 时的缺省）、`PICKUP_RADIUS_M=2.0`、`MAX_ATTACKS=20`、`ARRIVE_EPS_PX=4` | **A 段六宏各 1 条轨迹**（`wp5_traces.json` traces，逐原子步带 t_rel_ms 时间戳/终态；`wp5_test.out.log` A1–A6）：见 §1.1 表。六宏全部 `result=ok` 且 elapsed < 5 s 熔断线 |
| 3 | **六条失败补偿逐条跑通**（speak_pool 取 `pool_sentences.json` 对应键，不自造） | `_compensate()` + `_on_blocked()/_start_detour()`；补偿码 `COMP_STUCK / COMP_NO_TARGET / COMP_TARGET_GONE / COMP_UNREACHABLE / COMP_NO_FOOD`；`COMP_*` 同时写 `framework_log evt=fallback actor=partner src=macro target=COMP_*`；`speak_pool` 文案按场景键（stuck/no_target/no_food）从 `pool_sentences.json::scenes` 原句轮转（`_pool/_dedup_window=3/_speak_cursor`） | **B 段 6 条补偿 + 反例**（B1、B2a/B2b、B3a/B3b、B4、B5、B6，见 §1.2 表）：`spoken_log` 8 条中 3 类场景文案全部逐字等于 `pool_sentences.json` 原句；`evt=fallback` 行 10 条 == `compensation_log` 10 条，分布 `COMP_NO_TARGET=5 / COMP_TARGET_GONE=2 / COMP_STUCK=1 / COMP_UNREACHABLE=1 / COMP_NO_FOOD=1` |
| 4 | **D7 队首覆写**：同意图连来 3 包 → 只执行最新，前两包作废不补执行（log 作废记录） | `_on_packet_accepted()`（新包 accepted 时把 `gateway.pending` 里同 intent 旧包移除 + `_log_superseded(where="pending")`）、`_start_job()` 对正在执行/稳态的同 intent 作业立即作废（`_log_superseded(where="running")`） | C1：同帧连发 3 个 M_HOLD 包（seq 15/16/17，runner 尚未取包）→ `superseded pending seq=[15,16]` + `running superseded seq=[14]`（原本稳态的旧作业立即中断）；只 active 最新 1 包 `packet_seq=17==seq3`；`executed_total +1`（作废两包不补执行）；framework_log 本轮 `interrupt` 行 3 条（1 running + 2 pending）+ `ok` 行 1 条；pending 终态 0 |
| 5 | **D7 5 s 熔断**：单次意图执行超 5 s → 强制中断 + 兜底动作（回安全动作 M_HOLD/wait），log `result=interrupt/timeout`；**口径：5 s 自宏执行器接包开始计，不含模型传输往返**（传输超时归 D5）；另构造下一条正常包证明能恢复 | `BREAKER_MS=5000`；`_start_job` 记 `t_start=now`（取包时刻），`_tick_job` 先判 `now - job.t_start >= BREAKER_MS` → `timeout(root_reason="breaker_5s")` → 强制中断当前原子步 → 兜底 `_start_fallback_macro("M_HOLD")`；log 行 `evt=action actor=partner target=M_GATHER src=macro result=timeout lat=5007` | C2：远距 M_GATHER（→tree_04，直线路程 5.58 s > 5 s）→ 稳态 M_HOLD 让位后开始执行 → `result=timeout reason=breaker_5s` `elapsed=5007 ms ∈ [5000,5400]`（墙钟含首帧 5016 ms，**自接包起算**）→ 轨迹含 timeout 事件 → 兜底动作 `partner.get_macro()=M_HOLD`，中断时未到节点（距 tree_04 5.14 m）→ 日志行 `evt=action actor=partner target=M_GATHER src=macro result=timeout lat=5007` → 下一条正常包 M_FOLLOW accepted 后照常执行：M_FOLLOW 稳态 `ok`，跟随距离 2.50 m ≤ 2.8 m（**恢复成立**） |
| 6 | **D7 同宏连续 3 次无进展 → 中断**，log 留痕 | `NO_PROGRESS_LIMIT=3`、`_no_progress: Dictionary`（intent → 连续失败次数）；失败补偿结束（`ends_job=true`）时 +1，任一 `ok` 清零；达 3 → `reason="no_progress_limit:" + tag`，`interrupt` + 兜底 M_HOLD + 计数复位；轨迹事件 `no_progress_limit`/对应补偿事件 | C3：前置 1 次 M_GATHER(tree_01) `ok`（elapsed 2945 ms）→ 计数清零；冻住搭子（不移动）→ 连发 3 次 M_GATHER(rock_01) 均接包执行、各 2 s blocked 判不可达：补偿 `no_progress_n` 递增 **1→2→3**（实测 [1,2,3]）；第 1、2 次 `result=interrupt`（未熔断，reason=COMP_NO_TARGET）；第 3 次 `result=interrupt reason=no_progress_limit:node_unreachable`、轨迹含 `no_progress_limit` 事件、兜底 `partner.get_macro()=M_HOLD`；之后 `no_progress={"M_GATHER": 0}` 计数复位 |
| 7 | **留证**：六宏轨迹、六条补偿现场、覆写/熔断/3 次无进展各一份；framework_log `evt=action`（actor=partner / src=macro / result=ok\|interrupt\|timeout）行导出 | `tests/wp5_macro_test.gd`（712 行，收尾导出 `wp5_summary.json / wp5_traces.json / wp5_macro_parse.json / wp5_framework_log_{action_rows,fallback_rows,new_rows}.jsonl`）；`FrameworkLogWriter`（11 字段） | 导出 8 文件（§3）；`evt=action` 行 **24 条**，result 分布 `ok=11 / interrupt=12 / timeout=1`，11 字段逐行合法（非法 0）；`evt=fallback` 行 10 条；本轮新增日志行 57 条（24 action + 10 fallback + 23 model_call），拒写 0；gateway `executed_entries` 21 条 == runner executed_total |
| 8 | **回归与隔离**（WP4 只验网关，执行器在 WP4 测试里关掉） | `tests/wp4_gate_test.gd`、`tests/wp4_async_test.gd` 均加 `MacroRunner.set_enabled(false)`（wp4_gate 打印「WP5 MacroRunner 已 set_enabled(false)：D6 只验网关，pending 只入不出」） | `regress/wp0_smoke` PASS 26 / 0；`regress/wp1_input` PASS 92 / 0；`regress/wp4_gate` PASS 40 / 0（`wp4_gate_evidence.json` 已落）；`regress/wp4_async_check`（`--with-llm --rounds=1`）：PASS 33 / FAIL 0（all_pass=true；HTTP 200 50/50；lat min/avg/max=2467/3247.8/3963 ms；burst >16.7 ms 0.03%、idle 0.00%，≥100 ms 0；drain 1.140 ms；burst_wall 162408 ms；负载快照 burst cpu avg 96.0%） |

### 1.1 六宏实测明细（A 段，各 1 条执行轨迹 → 原子步 → 时间戳 → 终态）

| 宏 | 指令要点（§2.2 / macros.json） | 终态 | 关键实测（终版第 3 轮；`wp5_traces.json` → `traces`） |
| --- | --- | --- | --- |
| M_FOLLOW（A1） | `move_to(player, keep=2.5m)` → `wait(0.3s)` 循环 | `ok`（进循环稳态，2585 ms） | 到达 keep 距离后记 ok 进稳态；保持距离实测 **2.52 m** ≈ keep 2.5 m（到达容差 +2~4 px，±0.3 m）；keep 2.5 m 由 `partner` 内置 `KEEP_PX=2.5*32` 执行，执行器下 `set_macro("M_FOLLOW")` + wait 0.3 s 节拍 |
| M_GATHER（A2） | `move_to(node)` → `interact(node) ×2–3`（0.8 s/次 + 0.2 s 间隔）→ `pickup` | `ok`（elapsed **2937 ms** < 5000） | 目标 tree_02（remaining=3 → N=clamp(3,2,3)=3）：interact **×3 @0.8 s + 0.2 s 间隔**；原子步 `move_to → interact → pickup` 各收尾（atom_end ×3）；tree_02 采空后从世界移除；pickup 生效 `bag.wood 0→1`、`item_wood_01` 移除；完成后回随 `partner.get_macro()=M_FOLLOW` |
| M_ATTACK（A3） | `move_to(threat, keep=1.6m)` → `attack ×N`（0.9 s/次，N=至 hp≤0） | `ok`（elapsed **2087 ms** < 5000） | 目标 threat_01（hp=60，接包时距 3.45 m ≤ 8 m 上限）：attack **×2 @0.9 s**（60 / 30 伤害 → 2 刀）；threat_01 击杀后从世界移除 |
| M_RETURN（A4） | `move_to(home_point)` → `wait` | `ok`（进稳态 wait） | 落位距 home_point(520,548) **0.76 m ≤ 0.95 m**（停靠 24 px + 容差）；稳态 wait 循环 |
| M_FEED（A5） | `move_to(player)` → `interact(food)` 1.5 s | `ok`（elapsed **1875 ms** < 5000） | 投喂生效：`bag.berry 2→1`、玩家 `hunger 60→75.0`（+15）；`FOOD_KEY="berry"`、`FEED_MS=1500` |
| M_HOLD（A6） | `wait` + `面向玩家`（loop） | `ok`（进循环稳态） | 面向玩家 `facing·to_player = 1.0000`（>0.99）；待命不位移 Δ=0.00 px；`HOLD_WAIT_MS=300` 节拍 |

### 1.2 六条失败补偿现场（B 段，各 1 份；红测/反例同入 `wp5_traces.json → scenarios` 与 `wp5_summary.json`）

| 补偿（§2.2） | 现场构造 | 终态 / 日志 | 关键实测 |
| --- | --- | --- | --- |
| M_FOLLOW 卡住 2 s → 绕行一次 → 仍失败 `speak_pool(stuck)` | B1：把搭子卡住（不可达跟位），连续 blocked | `COMP_STUCK`（no_progress_n=1，ends_job=false 继续尝试）；speak 后作业未结束 | blocked(2 s 无进展) → detour(绕行一次 96 px / 600 ms) → detour_end → compensation，**t+4621 ms**（理论 2.0+0.6+2.0=4.6 s）；detour=1、compensation=1（只绕 1 次）；文案=`这边走不动，我绕一下试试。`（`pool_sentences.json::stuck` 原句）；解冻后恢复 M_FOLLOW 稳态 `ok`，计数清零 |
| M_GATHER 节点消失 → `speak_pool(no_target)` + 回 M_FOLLOW | B2a：tree_03 在搭子途中被采空移除 | `COMP_NO_TARGET`（tag=`target_missing_in_move`）作业 `interrupt` | 文案=`那儿没东西可采，我回来了。`（`pool_sentences.json::no_target` 原句）；补偿后 `partner.get_macro()=M_FOLLOW` |
| M_GATHER 节点不可达（反例） | B2b：tree_04 路径卡死（2 s blocked） | `COMP_NO_TARGET`（tag=`node_unreachable`） | `speak_pool(no_target)` + 回 M_FOLLOW；不可达未误伤节点：tree_04 remaining=3 |
| M_ATTACK 目标消失 → 停手 + wait，不追击超 8 m | B3a：另立 threat_02，接包距离 11.25 m（>8 m 追击上限） | `COMP_TARGET_GONE`（tag=`chase_limit_8m_stop_and_wait`，interrupt） | 轨迹含 `chase_limit`，**0 次 attack**；搭子位移 0.00 px（不追）；停手 + wait → `partner.get_macro()=M_HOLD`；threat_02 未受伤 hp=60 |
| M_ATTACK 目标消失（途中消失反例） | B3b：threat_02 在搭子接近途中消失 | `COMP_TARGET_GONE`（tag=`target_missing_in_move`） | 0 次 attack（停手）；`partner=M_HOLD`；消失后不再追（Δ=0.0 px） |
| M_RETURN 不可达 → 给原因 + 原地待命 | B4：路径卡死 2 s blocked | `COMP_UNREACHABLE`（tag=`path_unreachable_reason_and_hold`） | 给原因=`speak_pool(no_target)` 文案 + 原地待命 `partner.get_macro()=M_HOLD` |
| M_FEED 无食物 → `speak_pool(no_food)`，不假装喂了 | B5：`bag.berry=0` 时接包 | `COMP_NO_FOOD`（tag=`no_food_at_accept`） | 文案=`包里没有吃的，喂不了你。`（`pool_sentences.json::no_food` 原句）；不假装：`bag.berry` 仍 0、玩家 `hunger` 仍 55.0、搭子位移 0.00 px（未白跑）；保持 `M_HOLD` |
| M_HOLD 无补偿 | B6：M_HOLD 稳态运行 | 无补偿 | `compensation_log +0`、`spoken_log +0`；作业内无补偿记录，`partner=M_HOLD` |

### 1.3 D7 三项（C 段）

| 项 | 现场 | 结果 |
| --- | --- | --- |
| 队首覆写 | C1：同帧连发 3 个 M_HOLD 包 seq 15/16/17 | `superseded pending seq=[15,16]`、`running superseded seq=[14]`；只执行最新 `active packet_seq=17`；`executed_total +1`（前两包不补执行）；framework_log `interrupt=3`（1 running + 2 pending 作废）+ `ok=1`；pending 终态 0 |
| 5 s 熔断 | C2：远距 M_GATHER→tree_04（直线 5.58 s） | `result=timeout reason=breaker_5s`，`elapsed=5007 ms`（自接包起算，∈[5000,5400]；墙钟 5016 ms）；兜底 `partner=M_HOLD`；中断时距节点 5.14 m（未到）；日志 `evt=action actor=partner target=M_GATHER src=macro result=timeout lat=5007`；下一条正常包 M_FOLLOW 恢复稳态 ok 且 ≤2.8 m（2.50 m） |
| 同宏 3 次无进展 | C3：先 1 次 GATHER(tree_01) ok 清零 → 冻住搭子 → 3 次 M_GATHER(rock_01) | `no_progress_n` 1→2→3；第 1、2 次 `result=interrupt`（未熔断）；第 3 次 `result=interrupt reason=no_progress_limit:node_unreachable`，轨迹含 `no_progress_limit`；兜底 `M_HOLD`；计数复位 `{"M_GATHER":0}` |

### 1.4 framework_log 导出核对（`project/logs/framework_log/2026-12-22.jsonl`）

- 本轮新增 57 行：`evt=action` 24 行（`ok=11 / interrupt=12 / timeout=1`；actor=partner、src=macro、11 字段全合法）、`evt=fallback` 10 行（`src=macro, target=COMP_*`，== `compensation_log` 10 条）、其余 23 行为网关 `evt=model_call`。
- 导出行文件：`wp5_framework_log_action_rows.jsonl`（24 行）、`wp5_framework_log_fallback_rows.jsonl`（10 行）、`wp5_framework_log_new_rows.jsonl`（57 行）；非法枚举拒写 `rejected_rows=0`。

## 2. 可玩包路径 / 复跑命令

- 可玩包：`build/stage_S0/` 属 WP10，本轮未做；工程入口 `project/godot`（`project.godot`，主场景 `scenes/main.tscn` 已挂 `MacroRunner`）。
- 复跑命令（均 exit 0；新增 `class_name` 后先 `--import`/`--editor --quit` 刷缓存，已做）：
  - 导入：`Godot_v4.8-stable_win64_console.exe --headless --path project/godot --import`
  - **WP5 宏执行器实测**（不依赖 LLM，约 1–1.5 分钟）：`Godot…console.exe --headless --path project/godot --script res://tests/wp5_macro_test.gd -- --evidence=D:\GameDev\project\ashland\project\qa\gates\S0_WP5_20261222` → `== WP5 MACRO TEST: PASS（PASS 105 / FAIL 0）==`（默认 evidence 即 `../qa/gates/S0_WP5_20261222`）
  - 回归：`wp0_smoke.gd`（PASS 26/0）、`wp1_input_test.gd`（PASS 92/0）、`wp4_gate_test.gd -- --evidence=…\regress\wp4_gate`（PASS 40/0）、`wp4_async_test.gd -- --with-llm --rounds=1 --evidence=…\regress\wp4_async_check`

## 3. 证据路径（`D:\GameDev\project\ashland\project\qa\gates\S0_WP5_20261222\`）

- 终版实测（3 连跑 PASS 105 / FAIL 0，第 3 轮落盘）：`wp5_test.out.log`（49,145 B）、`wp5_test.err.log`（0 B）、`wp5_summary.json`（100,053 B：pass/fail/fails/runner_snapshot/gateway_snapshot/gateway_executed_entries）、`wp5_traces.json`（81,585 B：六宏 traces + 补偿/覆写/熔断/无进展 scenarios）、`wp5_macro_parse.json`（1,945 B：macros.json 解析回读）
- 日志导出：`wp5_framework_log_action_rows.jsonl`（24 行，4,300 B）、`wp5_framework_log_fallback_rows.jsonl`（10 行，1,882 B）、`wp5_framework_log_new_rows.jsonl`（57 行，10,349 B）
- 回归：`regress\wp0_smoke.out.log/.err.log`、`regress\wp1_input.out.log/.err.log`、`regress\wp4_gate\*`（7 文件：out/err 日志 + `wp4_gate_evidence.json` 30,367 B + injections/legal/line/log_rows）、`regress\wp4_async_check\*`（out/err 日志 + `wp4_async_summary.json`（2,204 B）+ `wp4_async_evidence_run1.json`（14,784 B）+ `wp4_async_requests_run1.jsonl`（50 行）+ `wp4_async_real_valid_run1.jsonl` + `wp4_async_log_rows_run1.jsonl` + `load_sampler_run1.jsonl`）
- 失败样本：`project\qa\failures\S0_WP5_run1_testside_red.txt`（红测 1–5 原文 + 根因 + 修复 + 复现）、`project\qa\failures\S0_WP5_run1_A2_gather_moved_away.txt`（首跑 A2 偶发）

## 4. 文件 diff（相对 HEAD 7e02687）

staged：`39 files changed, 12296 insertions(+), 4 deletions(-)`（含本回执：新增 33 文件 / 改动 6 文件）。

- 改动（6）：`project/godot/bridge/model_gateway.gd`（+`note_executed/executed_entries`，meta.executed 回写）；`project/godot/entities/partner.gd`（+`macro_retarget`）；`project/godot/main.gd`（MacroRunner 装配 + configure）；`project/godot/scenes/main.tscn`（MacroRunner 节点）；`project/godot/tests/wp4_async_test.gd`（`MacroRunner.set_enabled(false)` 隔离）；`project/godot/tests/wp4_gate_test.gd`（同 + 打印说明）
- 新增代码：`project/godot/systems/macro_runner.gd`（905 行）+ `macro_runner.gd.uid`、`project/godot/tests/wp5_macro_test.gd`（712 行）
- 新增证据/样本/回执：`project/qa/gates/S0_WP5_20261222/**`（27 文件，含 regress）、`project/qa/failures/S0_WP5_*`（2 份，见 §5）、`handoff/s0_dev_receipt_WP5.md`（本文件）
- 未越界：未做 WP6+（兜底池本体、抢占、危机事件、chat 管线）；未动 `src/`、`art/`、`build/`；`project/logs/framework_log/` 仍被根 `.gitignore` 排除；§1.2 禁项 0
- 工作区另有**非本单改动**（未触碰、未纳入 commit ②）：`art/raw/**`、`handoff/art_delivery_20261222_*.md`、`contracts/art_s1_render_pipeline_addendum_20261222.md`、`project/config/s0_*.json`/`s1_*.json`、`project/qa/gates/S0_WP4_20261222_d5_reviewer/`
- 本轮两个 commit 分开：① `7e02687`（`fix(wp4): with-load 轮 host_loaded 判据改判干净基线…`，10 files changed, 2512 insertions(+), 38 deletions(-)，见 WP4 回执 §8.8 第 10 条）；② 本单（WP5）

## 5. 失败样本数量

`project/qa/failures/` 累计 **33 份**（WP0 2 + WP1 2 + WP2 2 + WP3 8 + WP4 7 + 名词表 9 + WP5 新增 2 + 其它 1；均不删）。本批新增 2 份：

1. `S0_WP5_run1_testside_red.txt`：首跑 PASS 19 / FAIL 34 的 5 个测试脚本侧缺陷（产品代码未改）——① M_ATTACK 包 mood 用 `"angry"` → 网关 R_ENUM_MOOD 拒包（schema moods = calm/alert/happy/sad/tired/hurt）→ 改 `"alert"`；② 等待条件 lambda 漏 `return` → `bool(null)` 报 `Nonexistent 'bool' constructor` → `_wait_until` 改 `cond.call()==true` 并补 `return`；③ `runner.job_records` 同时收「作业终态」与「稳态宏让位 yield_to:new_intent」两类记录，按索引取记录取到旧 M_FOLLOW/M_HOLD 让位记录（C2、C3 priming、B2a 错位）→ 新增 `_find_rec/_wait_rec` 按 (intent,result,reason 前缀) 取；④ A3 击杀唯一 threat_01 后 B3a/B3b 仍引用它 → `_spawn_threat(threat_02)` 测试侧另立目标（不改世界层）；⑤ C2 恢复包玩家点在 25 m 外 → 改 `player.pos = partner.pos + Vector2(100,60)`。另记：`_run` 协程抛错后进程不退出，需手动 Kill 残留 Godot 进程。
2. `S0_WP5_run1_A2_gather_moved_away.txt`：首跑 A2 M_GATHER 接包位置 (502.4,537.6)、目标 tree_02 (430,560) 只需走 31 px，2 s 内却朝反向 (0.967,-0.255)（与指向目标方向点积 -0.999）漂 65.5 px → 2 s 看门狗 blocked → COMP_NO_TARGET(node_unreachable)（补偿行为本身按宏表正确）。之后 3 轮 105/0 与隔离诊断脚本（122 ms 到位，interact ×3@0.8+0.2 s，pickup note 无掉落）均未复现；未改产品代码（见 §6-10）。

## 6. 已知缺陷 / 口径约定（含复现）

1. **5 s 熔断计时口径与适用范围**：`t_start` 取宏执行器取到包的时刻（`_start_job`），不含模型传输往返（传输超时归 D5/网关 `result=timeout` 那条线）。只对单次作业宏（M_GATHER/M_ATTACK/M_RETURN/M_FEED）生效；M_FOLLOW/M_HOLD 是 `loop=true` 稳态宏（到稳态即记 `ok` 并常驻），不受 5 s 熔断约束，由「同意图新包让位（C1）」+「同宏连续 3 次无进展（C3）」+「M_FOLLOW 卡住补偿（B1）」约束。复现：`wp5_macro_test.gd` C2/C3、B1。
2. **macros.json 未给出的 dev 缺省常量**（`macro_runner.gd` 顶部，待策划数值表收口）：`FEED_MS=1500`、`FEED_HUNGER_GAIN=15.0`（1 孢果 → hunger +15，S0 占位）、`HOLD_WAIT_MS=300`（M_HOLD 裸 wait 节拍，与 M_FOLLOW wait 0.3 s 同）、`HOME_STOP_PX=24.0`（M_RETURN 停靠，对齐 partner 回营 28 px）、`DEFAULT_KEEP_M={player:1.2,node:1.4,threat:1.6}`（macros.json 未写 keep 的 move_to 缺省，对齐 partner 既有停靠；M_FOLLOW/M_ATTACK 的 2.5 m / 1.6 m 读 macros.json）、`BLOCK_MS=2000`、`DETOUR_MS=600`、`DETOUR_PX=96`、`ARRIVE_EPS_PX=4`、`PROGRESS_EPS_PX=3`、`PICKUP_RADIUS_M=2.0`（对齐 action_schema verbs.pickup.max_dist_m）、`MAX_ATTACKS=20`（attack xN 兜底防死循环）。改这些只动常量。
3. **ATTACK_DAMAGE=30.0**（口径缺口）：技能库 SK-03 写「暂按 15 点」，但世界层 `world.apply_attack` 默认 30 与 `InputMapLayer.ATTACK_DAMAGE=30` 一致，威胁 hp=60 → 2 刀（A3 实测 attack ×2）。宏执行器取 30 与世界层一致不另造；若策划定 15 点，只改数值表（威胁 hp / 世界层伤害），执行器 `ATTACK_DAMAGE` 随同一处取值。复现：A3。
4. **M_FOLLOW keep 2.5 m 归 partner 物理**：`partner._physics_process` 对 M_FOLLOW 用 `follow_target + KEEP_PX=2.5*32`；宏执行器只 `set_macro("M_FOLLOW")` + wait 0.3 s 循环并检测到位（到位记 ok 进稳态）。复现：A1。
5. **补偿码归类**：M_GATHER 节点不可达（2 s blocked）→ `COMP_NO_TARGET`（tag=`node_unreachable`，与「节点消失」同码，文案同 `no_target`）；M_ATTACK 不可达/超 8 m → `COMP_TARGET_GONE`（tag=`chase_limit_8m_stop_and_wait`，不追、不出手、转 M_HOLD）；M_RETURN 不可达「给原因」用 `speak_pool(no_target)` 文案（`pool_sentences.json` 只有 stuck/no_target/no_food 三类场景键，无 unreachable 键，不自造）；M_FEED 够不着玩家走 `COMP_UNREACHABLE`（同 M_RETURN 兜底）。复现：B2b/B3a/B4。
6. **M_FEED 无食物在接包时即判**：`bag.berry==0` → 接包即 `COMP_NO_FOOD`（tag=`no_food_at_accept`），不移动、不扣食物、不改饥饿（B5 实测：位移 0.00 px、berry 0、hunger 55.0 不变），文案取 `pool_sentences.json::no_food`。复现：B5。
7. **`job_records` 含稳态让位记录（接口口径）**：`job_records` 同时收「作业终态（ok/interrupt/timeout）」与「稳态宏让位（`reason` 带 `yield_to:new_intent`，如 M_FOLLOW/M_HOLD 被新包替换）」。下游/复核按索引取记录会取到旧的让位记录，请按 `(intent,result,reason 前缀)` 取（测试里 `_find_rec/_wait_rec` 即此口径）。复现：C2、C3 priming、B2a。
8. **队首覆写只做「同意图」**：新包 accepted 时把 `gateway.pending` 中同 intent 旧包作废（记 `result=interrupt` 行，log/`superseded_log` 留痕）并立即中断正在执行/稳态的同 intent 作业改跑新包；**不同 intent 不抢占**，按 FIFO 排队（「抢占」属 WP6+，本轮未做）。实测 C1 同帧 3 包：`superseded pending [15,16]` + `running [14]`、只执行最新 17、`interrupt=3 / ok=1`。
9. **chat 等非宏 intent 不进执行器**：留在 `gateway.pending`，交给 WP6 兜底池 / chat 管线；本轮 `pending` 里有 chat 包时执行器不消费（`wp5_macro_test.gd` 只发六宏包；gateway `pending` 终态 0）。复现：看 `macro_runner.gd` 头注释第 6 条与 `_take_next()` 只挑宏 intent。
10. **首跑 A2 偶发（未复现，产品未改）**：见 §5-2（M_GATHER 接包后 2 s 内反向漂 65.5 px 触发 blocked → COMP_NO_TARGET）；3 连跑 105/0 与隔离诊断未复现。若再复现，在 `_step_move` 的 atom_begin/blocked trace 补 `partner._goal/_stop_px/_has_goal/_macro` 快照定位。
11. **WP4 测试隔离 + 回执小修 + `--with-load` 轮口径**：wp4_gate/wp4_async 测试内 `MacroRunner.set_enabled(false)`（D6 只验网关 pending 只入不出）；`regress/wp4_async_check` 为 `--with-llm --rounds=1` 回归：PASS 33 / FAIL 0（all_pass=true；HTTP 200 50/50；lat min/avg/max=2467/3247.8/3963 ms；burst >16.7 ms 0.03%、idle 0.00%，≥100 ms 0；drain 1.140 ms；burst_wall 162408 ms；负载快照 burst cpu avg 96.0%）。另：`--with-load` 轮 host_loaded 判据小修已单独 commit `7e02687`（改判 burner 未启的干净基线 ≥5 s，>1% 才 FAIL；burner 期 `loaded_control` 只记录不计分；证据 `S0_WP4_20261222_d5_rework\host_loaded_fix_withload\`）；该验证轮整体 FAIL 14 条源自主机被其它程序占满（Weixin 116.3%、DSH NEXT ×2 ~31%、DoubaoWork 28.3%、explorer 26.1%，burst 600 s 硬顶、HTTP 200 46/50、accepted 0 rejected 47），与 host_loaded 判据 PASS（干净基线 >16.7 ms 0.8168%）是两回事，需空闲机重跑销账。详见 `handoff/s0_dev_receipt_WP4.md` §8.8 第 10 条。