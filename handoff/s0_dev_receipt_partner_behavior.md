# S0 · 搭子行为改版（WP9.5）开发回执 —— 吹哨软召回 + 松弛跟随带（GLM 回执 58 三裁落地）

日期：2026-12-23　执行：工程执行位（o_000bZHWiXH6）
依据：`handoff\s0_partner_behavior_kickoff_20261223.md`（HEAD `cf543b2`，含 GLM 58 三裁数值落表）+ `档案室\04_审计\58_回执_GLM_吹哨跟随台词三裁.md` + 复核单 59
Commit：`feat(partner): soft whistle recall + slack follow band (GLM receipt 58)`（独立 commit，父 `cf543b2`；本回执与代码/测试/证据同 commit）
证据：**只写** `project/qa/gates/S0_PARTNER_BEHAVIOR_20261223/`（`regress/<name>/`、`wp9_dryrun/`、`wp9_survive3/`）；旧 `S0_WP9_20261222/`、`S0_DATA_SEP_20261223/` 未写。

---

## 〇、开工核对

| 项 | 实况 |
|---|---|
| `git log --oneline -3`（开工前） | `cf543b2 chore(s0): partner-behavior round kickoff + GLM receipt 58 numbers landed ...` ← `b38baef refactor(data-sep): ...` ← `fe94303 ...`（与开工令一致：HEAD 上一笔 = 数据分离 `b38baef`） |
| 落表（随开工令 commit，未改） | `s0_partner.json::partner.follow_band {free_radius_m 10.0, return_to_m 6.0, tight_keep_m 2.5}`；`partner.whistle {merge_window_ms 5000, decision_window_ms 3000, reject_far_m 16.0}`；`event_v0.json::fallback.whistle_reject_text {busy, stamina, far, crisis}`（+ `_note` 注记键） |
| 新增数值 | **全部读表**：`GameTables` 新 6 API（`partner_follow_free_radius_m / partner_follow_return_to_m / partner_follow_tight_keep_m / partner_whistle_merge_window_ms / partner_whistle_decision_window_ms / partner_whistle_reject_far_m`；缺键 → `_miss(...)` + 回退字面量 + `push_warning`），`snapshot()` 增 `follow_band{}` / `whistle{}`。代码内不写 10/6/2.5/5000/3000/16 玩法字面量（白名单仅含 6 个缺键回退值 + `is_slack_following()` 关断哨兵 `1.0`，见 §白名单） |
| 未碰 | `s1_mood.json` / `s1_buildings.json`（GLM 未提交件）、`art/**`、`handoff/art_*`、`contracts/art_*`、`S0_WP*_reviewer/`、旧 `S0_WP9_20261222/regress_final/`（外部进程改动未入本 commit）、MAP1（`world.gd` / `entity_api.gd` / 相机 / `LAYOUT` 未动；`input_map.gd` 只动 `_whistle` 周边 + `reset_state` 2 行 whistle 复位）、WP10、`s0_exec_rules.json` / `s0_status.json` / `pool_sentences.json` |

---

## 一、§决策表（吹哨 = 软召回，0 Token / 不过模型）

`G` → `InputMapLayer._whistle()` → `ai_ops.whistle_recall({"via":"key_G"})`（**同步**，`decision_ms` = 同步实耗，实测 0–1 ms ≪ 3000）。

### 1.1 合并窗（先于决策）

| 条件 | 结果 | 落点 |
|---|---|---|
| `_last_whistle_ms >= 0` 且 `t0 - _last_whistle_ms < whistle.merge_window_ms`（5000） | `result="merged"`、`merged=true`、`merged_count+1`；**不重决策 / 不改宏 / 不打断 / 不重起气泡 / 不重复 `execute_direct` / 不发 `op_done`（不派发 L1）**；`ops_log` 记 `result="merged"`、`merged_count`；`last_command` 记 `kind=whistle` + `merged=true` + `result="merged"`；`_whistle` 反馈「吹哨合并（同一事件…）」；framework_log `evt=input` 遥测 result 记 `ok`（`log_writer.RESULTS` 只允许 ok/reject/timeout/interrupt） | `ai_ops.gd::whistle_recall`（合并分支）；`input_map.gd::_whistle` |
| 新事件 | `_last_whistle_ms = t0`、`_whistle_merged_count = 0`，进入 ①② 步 | 同上 |

### 1.2 200 ms 反应（接受 / 拒绝都先有）

| 步骤 | 内容 | 落点 |
|---|---|---|
| 选应哨池句 | 候选顺序 `whistle → recall → idle`（`pool_sentences.json` 原池，不改）；`_speak_cursor` 轮转；无任一场景 → `R_ENUM_POOL_SCENE` 拒绝（不硬编码） | `ai_ops.gd::whistle_recall`（`WHISTLE_SCENE_CANDIDATES`） |
| 转向玩家 | `d = player.pos - partner.pos; d.length() > 0.5` → `partner.facing = d.normalized()` | 同上 |
| 应哨气泡 | `partner.set_bubble(btxt, WHISTLE_BUBBLE_MS=1800, "whistle:"+scene)`（`bubble_is_override()=true`） | 同上 |
| 实测可见 | 真键 G 后 **0–3 ms**（wall 轮询 `bubble_source` 出现；20/20 ≤ 200 ms，见 §新测试） | `tests/s0_partner_behavior_test.gd::_whistle_g` |

### 1.3 同步决策（优先级定死，自上而下首个命中）

| 序 | 条件（S0 定死） | 结果 | reason | 气泡 / 文本 | 宏 / 作业 / pending | 落点 |
|---|---|---|---|---|---|---|
| ① | **危机**：`event_v0.is_threat_touch_window()`（active evt == `threat_touch`）**或**搭子 `macro == M_ATTACK` 且锁定目标存活威胁（目标取 `runner.active_job_target()` → `partner.get_action_target()` → `partner._point_target`，`api.get_entity(id)` 存活且 `entity_kind=="threat"`） | 拒绝 | `crisis` | 应哨句 → `set_bubble(whistle_reject_text.crisis, 1800, "whistle_reject:crisis")` | 不改宏 / 不打断 / 不动 pending / 0 `execute_direct` | `ai_ops.gd::_crisis_active()` + `whistle_recall`；`event_v0.gd::is_threat_touch_window()` |
| ② | **力竭**：`partner.state.stamina < partner_stop_work_below()`（25，读表） | 拒绝 | `stamina` | `whistle_reject_text.stamina`，source `whistle_reject:stamina` | 同上 | `ai_ops.gd::whistle_recall` |
| ③ | **手上有活**：`partner.get_macro() ∈ WHISTLE_BUSY_MACROS {M_GATHER, M_FEED, M_RETURN}` 且 `runner.active_job_intent() != ""` | 拒绝 | `busy` | `whistle_reject_text.busy`，source `whistle_reject:busy` | 同上（作业 seq 不变 / 无新收尾记录 / 无 preempt trace / pending 原样） | 同上（`WHISTLE_BUSY_MACROS`） |
| ④ | **太远**：`dist(partner, player) > whistle.reject_far_m × PX_PER_M`（16.0×32 = 512 px） | 拒绝 | `far` | `whistle_reject_text.far`，source `whistle_reject:far` | 同上 | 同上 |
| ⑤ | 其余（`M_FOLLOW` 松弛带 / 收紧态、`M_HOLD`、idle…） | **接受** | — | 应哨句（`whistle:<scene>`），随后 `execute_direct("M_FOLLOW", [], {"src":"rule","where":"whistle_soft","preempt_reason":"whistle_accept"})` 成功 → `partner.set_follow_tight(true)`（tight 跟随，keep = `follow_band.tight_keep_m` 2.5 m） | 宏 `M_FOLLOW`，runner 活动作业 `M_FOLLOW` | 同上 |
| — | `scene`/`btxt` 为空 | 拒绝（非成因键） | `R_ENUM_POOL_SCENE` | 原因 = 短语「短句池无 whistle/recall/idle 任一场景 → 不硬编码气泡，拒绝吹哨」（不写气泡） | 不改宏 | 同上（兼容 wp7 B3-C） |
| — | runner 未接线 / runner 接包即补偿 | 拒绝 | `runner_missing` / `runner_reject` | 同上文本 | — | 同上 |

**拒绝公共落点**：`WHISTLE_LEGAL_REASONS := ["crisis","stamina","busy","far"]`；`reason_text = _whistle_reject_texts[reason]`（`event_v0.json::fallback.whistle_reject_text`，configure 时按 4 个合法键装载，缺键进 `parse_errors`），空则回退为 `reason` 兜底（禁无原因拒绝）；`partner.set_bubble(reason_text, 1800, "whistle_reject:"+reason)`；`ops_log` 条目：`op="whistle" result="reject" reason reason_text decision_ms merged=false`；`out = {ok:false, result:"reject", reason, reason_text, decision_ms, merged:false, merged_count:0, tight:<当前>, macro:<未变宏>, extra:{}, text, seq, bubble_text:reason_text, bubble_scene, bubble_ms}`；写 `_write_action_row("M_FOLLOW","rule",decision_ms,"reject","whistle")`（evt=action src=rule，0 Token）；`input_map.last_command`：`kind=whistle via=key_G ok=false result=reject reason reason_text text`（`text` 含「吹哨被拒（reason）：原因句…」）；`hud.set_feedback("✘ 吹哨被拒（reason）「原因句」")`。
**接受公共落点**：`ops_log result="ok" macro="M_FOLLOW" tight=true decision_ms`；`out` 新增 `decision_ms / merged / reason_text / tight`，旧字段 `bubble_text / bubble_scene / bubble_ms` 保留；`last_command` 记 `ok=true result=ok tight=true decision_ms`；`op_done(entry)` 仅在**真实新事件** emit（merged 不发）。

### 1.4 Aliveness（WP8 链路）

| 场景 | reflex_slot | L1 派发 | 落点 |
|---|---|---|---|
| `op=="whistle"` 且 `result=="ok"` | 原路径：`{text:应哨句, source:"whistle:<scene>", ...}` | `dispatch_layer("L1","whistle",...)` +1 | `aliveness.gd::on_op_done`（原 ok 路径保留） |
| `op=="whistle"` 且 `result=="reject"` | `{text:reason_text, source:"whistle_reject:"+reason, reason, ...}`（L0 原因句） | `dispatch_layer("L1","whistle","",_label("whistle"),{"source_op":"whistle","whistle_reason":reason})` +1（照常派发，原因句不被吞） | `aliveness.gd::on_op_done`（拒绝分支） |
| `result=="merged"` | 不触发（无 `op_done`） | 不派发 | `ai_ops.gd`（merged 分支直接 return） |

实测（新测试 §F）：ok → `reflex_slot.source=whistle:whistle`、text=应哨句、rounds +1（layer=L1 kind=whistle）；reject(crisis) → `reflex_slot.source=whistle_reject:crisis`、text=原因句、rounds +1（layer=L1 kind=whistle）。wp8 §7 吹哨真话链路 **155/0 全过**。

---

## 二、松弛跟随带（`follow_tight` 位）

| 项 | 实现 | 落点 |
|---|---|---|
| 状态位 | `var follow_tight: bool = false`（默认松弛）；`_slack_returning: bool = false`（滞回）；`set_follow_tight(v)`（true 清 returning）、`is_follow_tight()`、`is_slack_following()`（`macro=="M_FOLLOW" and not follow_tight and keep_override_px == -1.0`）、`reset_follow_state()` | `entities/partner.gd` |
| 距离换算（读表） | `tight_keep_px() = partner_follow_tight_keep_m()×32`（80 px）；`follow_free_radius_px() = partner_follow_free_radius_m()×32`（320 px）；`follow_return_to_px() = partner_follow_return_to_m()×32`（192 px）；`keep_px()` 原样（2.5 m，data_sep A-04 口径保留） | 同上 |
| 松弛态 `M_FOLLOW`（无 override） | `d > free_radius`（320 px）→ `_slack_returning=true` 走回；`d <= return_to`（192 px）→ `_slack_returning=false` 停；走回时 `stop_px = follow_return_to_px() - 2.0`（停稳于 (190,192] px，保证 ≤ 6.0 m）；未进入 returning → `has=false` **原地不动（不主动游走）** | `partner.gd::_physics_process`（M_FOLLOW 分支） |
| 收紧态 `M_FOLLOW` | `stop_px = tight_keep_px()`（80 px = 2.5 m），走法同旧 | 同上 |
| `keep_override_px>=0` | 永远优先（hurt/hp_low 1.2 m = 38.4 px），过期后回当前态（tight/slack） | 同上（override 判据在分支首位） |
| runner 到位判据 | `_step_move` 的 M_FOLLOW 步加 `slack_in_band = partner.is_slack_following() and dist <= follow_free_radius_px()`（松弛带内即算到位，steady）；trace `atom_end` 加 `slack_in_band`；初始化非 M_FOLLOW 步时 `partner.set_follow_tight(false)` | `systems/macro_runner.gd::_step_move` |
| 置位 | Q 轮盘「跟随」→ `apply_wheel_choice` M_FOLLOW → `set_follow_tight(true)`；`ai_ops.macro_execute("M_FOLLOW")` → 成功分支 `set_follow_tight(name=="M_FOLLOW")`；**吹哨接受** → `set_follow_tight(true)` | `partner.gd::apply_wheel_choice`；`ai_ops.gd::macro_execute`；`whistle_recall` |
| 清位 | Q「待命」（M_HOLD）/ Q「回营」（M_RETURN）→ `apply_wheel_choice` 非 M_FOLLOW → `set_follow_tight(false)`；`ai_ops.macro_execute(非 M_FOLLOW)` → `false`；F 指向任务（M_GATHER/M_ATTACK）经 `macro_execute` → false；点地 `move_to` → `op_execute` move_to 分支 `set_follow_tight(false)` + `partner.direct_move_to` 开头、`apply_point_command` 开头亦清 | `partner.gd`（`direct_move_to` / `apply_point_command` / `apply_wheel_choice`）；`ai_ops.gd`（`macro_execute` / `op_execute`） |
| 危机 / 事件落位 | `partner.set_attack_target` / `set_macro` **不碰** `follow_tight`：`M_ATTACK` 反射与事件结束 `_close_active` 落位 `M_FOLLOW` 均保留原值（实测 tight=true → M_ATTACK(true) → M_FOLLOW(true)） | `partner.gd`；`event_v0.gd::_close_active` |
| 重开 / 新档 / 死亡重置 | `DeathManager.restart_new_game`：`set_keep_override_px(-1.0)` 后 `partner.reset_follow_state()`；`InputMapLayer.reset_state`：`ai_ops.reset_whistle_state()`（清 5 s 合并窗与计数）；`ai_ops.configure` 重置 `_last_whistle_ms=-1` 等 | `systems/death_manager.gd`；`systems/input_map.gd::reset_state`；`systems/ai_ops.gd::reset_whistle_state` |
| `M_HOLD` | 原地不动（即使 >10 m；实测 11.00 m 处 0.8 s 位移 0.00 px） | `partner.gd` |

---

## 三、WARP

已核对：S0 代码与六宏无 warp 入口，无动作。（`runner.macro_names()` = `[M_FOLLOW, M_GATHER, M_ATTACK, M_RETURN, M_FEED, M_HOLD]` 六宏，无 `M_WARP`；`InputMapLayer.KEY_BINDINGS` 17 项无 warp 键；`ai_ops.gd` / `macro_runner.gd` / `input_map.gd` 无 warp 分支 — 新测试 §A 静态断言 `warp_macro=false`。）

---

## 四、台词池（只核对，未改 `pool_sentences.json`）

- `pool_sentences.json` **未改**（sha256 `a1812d45…a182c24d`，场景 9 个含 `whistle` 8 条；新测试 §A 记录 `pool_scenes_n=9`）。
- 池句去向未变（GLM 58 ④ 现状即如此）：L0 反射（hurt / hp_low / threat_touch / nightfall / 应哨 whistle→recall→idle）+ L1–L3 超时兜底走 `FallbackPool`；L1–L3 正常走模型（`aliveness.gd` 台词路径未改）。
- 吹哨**拒绝原因文本**（4 条）走 `event_v0.json::fallback.whistle_reject_text`（工程自持，不写进代码、不进池）；`pool_sentences.json` 不动。待 GLM 追认可并入其池（见 §待 GLM 追认）。

---

## 五、§新测试实数字（`project/godot/tests/s0_partner_behavior_test.gd` + `.uid`）

运行：`Godot --headless --path project/godot --script res://tests/s0_partner_behavior_test.gd -- --evidence=project/qa/gates/S0_PARTNER_BEHAVIOR_20261223/regress/s0_partner_behavior_test --log-file=…/framework_log.jsonl`
**结果：PASS 42 / FAIL 0**（ms=55478；errB 仅 6 条预期 `push_warning` 缺键用例；分段断言语 A 7 / B 5 / C 5 / D 4 / E 5 / F 2 / G 3 / H 7 / I 4 = 42/0）。证据：`regress/s0_partner_behavior_test/s0_partner_behavior_test.json`（A 读表+静态 / B 非危机 20 样本表 / C 危机 20 / D 合法拒绝 / E 合并窗 / F aliveness / G 松弛带 / H 收紧·清位·事件保留·重开 / I 随表变+缺键回退）。

### A. 读表断言 + 静态（7/7 PASS）
- 表 API：`follow_band 10.0 / 6.0 / 2.5`；`whistle 5000.0 / 3000.0 / 16.0`；`snapshot()` 含 `follow_band` / `whistle`。
- 表原件 `s0_partner.json::partner.{follow_band,whistle}` 6 字段 = 10/6/2.5/5000/3000/16；`event_v0.json::fallback.whistle_reject_text` 4 条原因文本齐全（busy「手里正干着活，等我收个尾就过去。」/ stamina「我体力见底了，实在走不过来。」/ far「太远了，你先往回走两步再叫我。」/ crisis「正跟它撕咬着呢，腾不出手，你顶住！」）。
- 静态：ai_ops 软召回（`whistle_soft` / `reset_whistle_state` / `_crisis_active` / 表 API）+ partner 松弛带（`is_slack_following` / `free` / `return` / `tight_keep`）+ runner 带内到位；六宏无 `M_WARP`；键位 17 项无 warp；池 9 场景（sha 记录）。

### B. 非危机吹哨真键 G ×20（5 种前置，每种 4 次）：**到位 20/20**（B 段断言语 5/5 PASS），200 ms 可见 20/20，decision_ms ≤ 3000 20/20，execute_direct(where=whistle_soft)+tight 20/20
前置：`hold_idle_far`（M_HOLD 9.38 m）/ `hold_idle_near`（M_HOLD 5.00 m）/ `follow_slack_idle`（M_FOLLOW 松弛 8.44 m 无作业）/ `follow_tight_runner`（M_FOLLOW tight + runner 作业 7.19 m）/ `hold_idle_mid`（M_HOLD 6.32 m）。
判据：`decision_ms ≤ 3000`；200 ms 内可见「转向 + `whistle:` 气泡 ∈ 池」；到位 dist ≤ tight+0.5 m = **3.0 m（96 px）**；耗时 ≤ `decision_ms + dist0/110×1000 + 1500 ms`。实测 decision_ms 0–1 ms，可见 0–3 ms，到位 559–1865 ms（预算 2955–4228 ms），终态 2.95–3.00 m。

| # | 前置 | dist0 m | decision_ms | 可见 ms | 气泡 source | 到位 | 到位 ms | 预算 ms | 终态 m |
|---|---|---|---|---|---|---|---|---|---|
| 1 | hold_idle_far | 9.38 | 1 | 1 | whistle:whistle | ✔ | 1843 | 4228 | 2.96 |
| 2 | hold_idle_near | 5.00 | 0 | 0 | whistle:whistle | ✔ | 566 | 2955 | 2.99 |
| 3 | follow_slack_idle | 8.44 | 1 | 1 | whistle:whistle | ✔ | 1567 | 3956 | 2.99 |
| 4 | follow_tight_runner | 7.13 | 1 | 1 | whistle:whistle | ✔ | 1201 | 3575 | 2.95 |
| 5 | hold_idle_mid | 6.32 | 0 | 1 | whistle:whistle | ✔ | 952 | 3339 | 3.00 |
| 6 | hold_idle_far | 9.38 | 0 | 1 | whistle:whistle | ✔ | 1865 | 4227 | 2.96 |
| 7 | hold_idle_near | 5.00 | 0 | 1 | whistle:whistle | ✔ | 566 | 2955 | 2.99 |
| 8 | follow_slack_idle | 8.44 | 0 | 3 | whistle:whistle | ✔ | 1559 | 3955 | 2.99 |
| 9 | follow_tight_runner | 7.19 | 0 | 0 | whistle:whistle | ✔ | 1215 | 3591 | 2.95 |
| 10 | hold_idle_mid | 6.32 | 0 | 1 | whistle:whistle | ✔ | 959 | 3339 | 3.00 |
| 11 | hold_idle_far | 9.38 | 1 | 1 | whistle:whistle | ✔ | 1843 | 4228 | 2.96 |
| 12 | hold_idle_near | 5.00 | 1 | 3 | whistle:whistle | ✔ | 566 | 2956 | 2.99 |
| 13 | follow_slack_idle | 8.44 | 0 | 3 | whistle:whistle | ✔ | 1561 | 3955 | 2.99 |
| 14 | follow_tight_runner | 7.19 | 0 | 1 | whistle:whistle | ✔ | 1217 | 3591 | 2.95 |
| 15 | hold_idle_mid | 6.32 | 0 | 1 | whistle:whistle | ✔ | 951 | 3339 | 3.00 |
| 16 | hold_idle_far | 9.38 | 0 | 0 | whistle:whistle | ✔ | 1856 | 4227 | 2.96 |
| 17 | hold_idle_near | 5.00 | 0 | 2 | whistle:whistle | ✔ | 559 | 2955 | 2.99 |
| 18 | follow_slack_idle | 8.44 | 0 | 0 | whistle:whistle | ✔ | 1566 | 3955 | 2.99 |
| 19 | follow_tight_runner | 7.19 | 1 | 2 | whistle:whistle | ✔ | 1214 | 3592 | 2.95 |
| 20 | hold_idle_mid | 6.32 | 0 | 0 | whistle:whistle | ✔ | 951 | 3339 | 3.00 |

（每样本另核对：`cmd.kind=whistle / ok=true / result=ok`；`direct_log` 末条 `execute_direct intent=M_FOLLOW where=whistle_soft ok=true`；`macro_after=M_FOLLOW`、`tight_after=true`。）

### C. 危机吹哨 ×20：**拒 20/20，reason=crisis 20/20，气泡=原因句且 ∈ 原因文本 20/20，0 execute_direct 20/20，ops_log/last_command 记 reject+reason+reason_text 20/20**
- 20 样本：前 10 走 `ai_ops.macro_execute("M_ATTACK", {"target":"pb_crisis_th"})`（M_ATTACK 锁定存活威胁 60 hp），后 10 走 `partner.set_attack_target(th, …)` + `set_macro("M_ATTACK", …)`（模拟 threat_touch 反射落位）；样本 dist0 5.63–7.50 m（逐样本 5.63 / 6.56 / 7.50 轮转），`visible_ms` 0–2 ms，`decision_ms` 0–1 ms，`macro_unchanged=true`、`exec_direct_delta=0`、`bubble_source=whistle_reject:crisis`、`reason_text="正跟它撕咬着呢，腾不出手，你顶住！"`。
- **另 1 次真 `threat_touch` 窗口（事件机路径）**：EventV0 开启、腐犬贴玩家（≤1.2 m）→ active=`threat_touch`、`is_threat_touch_window()=true`、反射落位 `M_ATTACK` → 吹哨：`result=reject reason=crisis`、气泡=原因句 source=`whistle_reject:crisis`、`exec_direct_delta=0`、`macro_before/after=M_ATTACK`；腐犬挪远 → 事件 `closed=true`（`threat_released`）。

### D. 合法拒绝各 ≥1（4/4 PASS）
| 键 | 构造 | 实测 | reason_text | 0 execute_direct | 不改宏/作业 |
|---|---|---|---|---|---|
| `stamina` | stamina=20（< stop_work_below 25），M_HOLD | reject / stamina | 「我体力见底了，实在走不过来。」（source `whistle_reject:stamina`） | ✔ | M_HOLD 保留 |
| `busy` | `ai_ops.macro_execute("M_GATHER",{target:pb_tree})` 在跑 | reject / busy | 「手里正干着活，等我收个尾就过去。」（source `whistle_reject:busy`） | ✔ | job seq 不变 / job_records Δ0 / M_GATHER 保留 |
| `far` | dist=16.88 m（> reject_far_m 16 m） | reject / far | 「太远了，你先往回走两步再叫我。」（source `whistle_reject:far`） | ✔ | M_HOLD 保留 |

三者 `last_command.text` 均含原因句（「吹哨被拒（reason）：原因句 ｜ decision_ms=0」）；`WHISTLE_LEGAL_REASONS` 4 键。

### E. 5 s 合并窗（5/5 PASS）
- 第 1 次吹哨（M_HOLD，4.7 m 外）→ `result=ok`、M_FOLLOW+tight、job_seq=36；
- 窗内第 2/3 次 → `result=merged`，`merged_count` 1→2；`last_command.merged=true`、`result=merged`；`ops_log` 共 2 条 merged 条目（末条 `result=merged, merged_count=2`）；
- 合并期间：`direct_log Δ0`、`job_seq 不变(36)`、`bubble_log Δ0`、`macro/tight 不变`；
- 距首次新事件 **5106 ms**（表值 5000 + 余量）再吹 → 新决策：`result=ok`、`merged=false`、`merged_count=0`、`execute_direct +1`。

### F. Aliveness（2/2 PASS）
| 场景 | out | reflex_slot | L1 派发 |
|---|---|---|---|
| 接受（M_HOLD 4.7 m） | ok | `source=whistle:whistle`，`text=应哨句`（同气泡） | rounds +1（layer=L1 kind=whistle） |
| 拒绝 crisis（M_ATTACK 锁定） | reject/crisis | `source=whistle_reject:crisis`，`text=原因句`，`reason=crisis` | rounds +1（layer=L1 kind=whistle） |

### G. 松弛跟随带（3/3 PASS）
| 项 | 实测 |
|---|---|
| 5 m（带内，M_FOLLOW 松弛）等 **5 s** | 位移 **0.00 px**（<3）；`macro=M_FOLLOW`、`tight=false` |
| 8 m（滞回带 6–10 m）等 1.2 s | 位移 **0.00 px**（不主动游走/不追） |
| 11 m（10.94 m）→ 走回 | 走回 4471 ms（含判定与滞回）→ 停 **5.96 m**（≤6 m，滞回余量内），`moving_at_stop=false`；停后 **3 s** 位移 **0.00 px**（`dist_after_3000ms=5.96 m`） |
| M_HOLD 原地（11.00 m 外） | 0.8 s 位移 **0.00 px**，`macro=M_HOLD` |

### H. 收紧 / 清位 / override / 危机保留 / 重开（7/7 PASS）
| 项 | 实测 |
|---|---|
| Q「跟随」（M_FOLLOW）置 tight | 9.38 m → 收敛停 **2.61 m**（keep 80 px，+4.1 px 余量） |
| `keep_override 1.2 m` 优先 | tight 态下仍收拢到 1.76 m（≤1.2 m+6 px；`tight_still=true`） |
| Q「待命」 | M_HOLD，`tight=false` |
| Q「跟随」→ Q「回营」 | tight true → false（M_RETURN） |
| F 指向任务（M_GATHER） | `tight_after_gather=false` |
| 点地 move_to（`ai_ops.op_execute("move_to",{point})`） | `move_ok=true, point_moving=true, tight_after_move_to=false` |
| 危机反射 + 事件结束落位 | 真 threat_touch：`tight=true → M_ATTACK(tight=true) → closed → M_FOLLOW(tight=true)` 保留原值 |
| 重开一局（`DeathManager.restart_new_game("pb_test_restart")`） | tight=false、macro=M_FOLLOW、`_last_whistle_ms=-1`、`merged_count=0` |

### I. 随表变 + 缺键回退（4/4 PASS）
- 临时 config（`OS.get_user_data_dir()/partner_behavior_tmp`）改 `follow_band 8/5/2.0 + whistle 400/1000/12` → 6 API = 8/5/2/400/1000/12，实体 `follow_free/return/tight_keep px = 256/160/64`；行为随表变：9.5 m（304 px > 256）→ 走回停 **4.97 m**（≈ return_to 5 m = 160 px）。复原 10/6/5000。
- 删 `partner.follow_band` + `partner.whistle` 两节 → 6 API 回退表值 `10.0/6.0/2.5/5000.0/3000.0/16.0`；`missing_keys` 记 6 条（`s0_partner.json::partner.follow_band.free_radius_m（回退 10.0）` … `…whistle.reject_far_m（回退 16.0）`，各配 `push_warning`）；`load_errors=0`。

---

## 六、§测试重校表（改口径不删断言）

| 测试文件 | 改动（前置/口径） | 结果 |
|---|---|---|
| `tests/wp0_smoke.gd` | 跟随断言（「搭子跟随停在 keep=2.5m 内」「玩家走开时搭子继续跟随」）依赖旧「M_FOLLOW 自动追到 2.5 m」→ 摆位后加 `partner.set_follow_tight(true)` 前置（注释 WP9.5），断言 0 改 0 删 | PASS 26 / FAIL 0 |
| `tests/wp5_macro_test.gd` | A1「保持距离 ≈ keep 2.5 m」、C2「恢复后保持跟随距离 ≤2.8 m」两处加 `partner.set_follow_tight(true)` 前置；断言不变 | PASS 105 / FAIL 0 |
| `tests/wp6_fallback_test.gd` | `_settle()`（等搭子走到 M_FOLLOW 静位 ≤83 px）与 `_reset_phase()`（D3 静止 200 ms 脚本序列 WASD 跟随起步）各加 `partner.set_follow_tight(true)` 前置（改前置，断言不变；D3 从 147/1 → 148/0） | PASS 148 / FAIL 0 |
| `tests/wp7_direct_test.gd` | ① 顶部注释标「吹哨 20/20 硬判据被 GLM 58 取代 → 移 s0_partner_behavior_test」；② `_reset_all` 加 `partner.reset_follow_state()` + `ai_ops.reset_whistle_state()`；③ B1 `where` 断言 `whistle`→`whistle_soft` + 「置 tight」并入断言；④ B2 整段改软召回 busy 拒口径（6 断言：拒 busy / 0 execute_direct+不改宏不打断 / 旧 pending 原样 1 条无 preempt 无 superseded / 气泡=原因句 source whistle_reject:busy / last_command 记原因句 / ops_log 记 reject+reason+reason_text 且 gateway 0 变化）；⑤ B3 4 次直调 `ai_ops.whistle_recall` 前各加 `ai_ops.reset_whistle_state()`（防 5 s 合并）；⑥ `_sample_whistle`（§C 吹哨 ×20）改软召回口径：following/holding→接受(`where=whistle_soft`+tight+到位≤96 px)、gathering/returning→busy 拒、combat→crisis 拒；断言 `h_ok ≥ 16` / `tot_ok ≥ 48` / `rule_rows ≥ 60` / `src_counts.macro ≤ 1` 全保留，仅改文案（rule_rows 实测 229、src_counts macro=1）；⑦ `_setup_prestate` "combat" 威胁摆位 140–320 px → 120–240 px（< chase 8 m=256 px，改前置：原摆位会触发 chase_limit_8_m COMP_TARGET_GONE 让 M_ATTACK 作业瞬间结束，危机前置不成立）；⑧ 吹哨样本 partner 摆位 260–560 → 260–480 px、returning 选点限 180–480 px（< far 16 m=512 px 改前置） | PASS 43 / FAIL 0（轮盘 20/20、指向 20/20、吹哨 20/20；合计 60/60） |
| `tests/wp9_batch3_test.gd` | ① 顶部注释 WP9.5 重校；② F 段「keep 2.5 m 行为」`partner.set_macro("M_FOLLOW")` 后加 `partner.set_follow_tight(true)` 前置（量的是收紧态 keep 2.5 m）；③ G 段吹哨 ×20 每轮 `partner.set_macro("M_HOLD")` 后加 `partner.reset_follow_state()` + `ai_ops.reset_whistle_state()`（清合并窗）；断言不变，文案改「冒烟口径（软召回硬判据在 s0_partner_behavior_test）」；Q/F 两段 0 改 | PASS 79 / FAIL 0（Q 20/20 · F 20/20 · G 20/20 冒烟） |
| `tests/wp8_aliveness_test.gd` | 0 改（接受路径不变） | PASS 155 / FAIL 0 |
| `tests/wp6_5_ai_ops_test.gd` / `wp1_input_test.gd` / `wp4_gate_test.gd` / `wp9a_art_test.gd` / `wp9_batch1_test.gd` / `wp9_batch2_test.gd` | 0 改（M_FOLLOW 经 `macro_execute` 置 tight 不与断言冲突；restart 复位不冲突） | 96/0 · 92/0 · 40/0 · 57/0 · 54/0 · 78/0 |
| `tests/wp9_dryrun.gd` / `tests/wp9_survive3.gd` | 0 改（脚本零改重跑；`--log-file` 隔离照用） | 见 §七 |
| `tests/data_separation_test.gd` | 0 改；白名单复扫重生成后仍 55/0 | PASS 55 / FAIL 0 |
| 新增 `tests/s0_partner_behavior_test.gd` (+ `.uid`) | 新测试（见 §五） | PASS 42 / FAIL 0 |
| `qa/tools/run_regress_partner_behavior.ps1`（新增） | 串行回归驱动：11 项（原 10 + s0_partner_behavior_test）；`-Extra` 加 wp9_batch1/2/3；证据 Base=`project/qa/gates/S0_PARTNER_BEHAVIOR_20261223/regress`，每项 `--evidence` + `--log-file` | — |

（`wp7_direct_test.gd` 的吹哨硬判据 20/20 已标「被 GLM 58 取代」并移入 `s0_partner_behavior_test`；`wp9_batch3` S0-10 吹哨保留冒烟 ≥16/20。）

---

## 七、§全回归实数字（串行驱动 `run_regress_partner_behavior.ps1 -Extra`，证据 `project/qa/gates/S0_PARTNER_BEHAVIOR_20261223/regress/<name>/`）

| # | 项 | exit | ms | errB | 结果 |
|---|---|---|---|---|---|
| 1 | wp0_smoke | 0 | 13484 | 0 | PASS 26 / FAIL 0 |
| 2 | wp1_input_test | 0 | 11040 | 0 | PASS 92 / FAIL 0 |
| 3 | wp4_gate_test | 0 | 4967 | 0 | PASS 40 / FAIL 0 |
| 4 | wp5_macro_test | 0 | 46833 | 0 | PASS 105 / FAIL 0 |
| 5 | wp6_fallback_test | 0 | 135781 | 0 | PASS 148 / FAIL 0 |
| 6 | wp6_5_ai_ops_test | 0 | 32391 | 0 | PASS 96 / FAIL 0 |
| 7 | wp7_direct_test | 0 | 129204 | 0 | PASS 43 / FAIL 0 |
| 8 | wp8_aliveness_test | 0 | 3481 | 0 | PASS 155 / FAIL 0 |
| 9 | wp9a_art_test | 0 | 6054 | 0 | PASS 57 / FAIL 0 |
| 10 | data_separation_test | 0 | 14628 | 10984* | PASS 55 / FAIL 0 |
| 11 | s0_partner_behavior_test（新） | 0 | 55478 | 3431* | PASS 42 / FAIL 0 |
| E1 | wp9_batch1_test | 0 | 28409 | 0 | PASS 54 / FAIL 0 |
| E2 | wp9_batch2_test | 0 | 41529 | 0 | PASS 78 / FAIL 0 |
| E3 | wp9_batch3_test | 0 | 44926 | 0 | PASS 79 / FAIL 0 |

\* errB 为预期 `push_warning`（data_sep 缺键用例 10984 B；新测试 I4 六条缺键回退 warn 3431 B），非报错。
**11 项全过（11/11）+ wp9_batch1/2/3 全过**。

### dryrun / survive3（窗口模式，脚本零改，证据在 `S0_PARTNER_BEHAVIOR_20261223/wp9_dryrun/`、`wp9_survive3/`）

| 运行 | 结果 | 关键实数字 | 证据 |
|---|---|---|---|
| `wp9_dryrun.gd`（窗口模式 `--with-status-tick --log-file`，脚本零改） | **exit=0，PASS**（`DRYRUN exit=0 ms=911524`） | `== WP9 DRY-RUN DONE == wall=905.0 s steps=33 ok=33 fail=0 shots=7 hurt=1 threat_touch=1 nightfall=2 log_bad=0 ack=35 all<=200ms=true`；summary verdict 10 项全 True（`duration_ge_min / steps_failed_0 / shots_ge_6 / reactions_all_le_200 / no_llm / framework_log_valid / hurt_ge_1 / threat_touch_ge_1 / nightfall_ge_1 / event_end_new_reason`）；framework_log `new_rows=70 / bad_rows=0 / rejected_delta=0`，evt_counts `{action 31, input 34, hurt 1, hp_low 1, threat_touch 1, nightfall 2}`；G 吹哨（input seq 35）气泡「来了来了，别吹了，我这就到。」`reaction=path_bubble`、`macro_after=M_FOLLOW`；STEP 10/11/12/13（G 吹哨 / 回营 / 轮盘跟随 / F 指向）全 ok；event_end_reasons `["daylight_landed", "preempted_by:threat_touch", "threat_released", "bubble_expired", "home_3m"]` | `wp9_dryrun/wp9_dryrun_summary.json`、`wp9_dryrun_steps.json`、`wp9_dryrun_heartbeats.json`、`wp9_dryrun.out.log` / `.err.log`、`framework_log.jsonl`、7 截图 |
| `wp9_survive3.gd`（窗口模式 `--log-file`，脚本零改） | **exit=0，PASS 3/3**（`SURVIVE3 exit=0 ms=368910`，`== WP9 SURVIVE3: PASS 3/3 ==`） | 3 局全新实例各 `survived=true hp=100.0 temp=35.90 day=2`；wall 122155 / 121546 / 121499 ms（游戏内 t≈483.2–483.4 s 到第 2 天白昼）；12 张截图 err=0；err.log 0 B | `wp9_survive3/wp9_survive3.json`、`wp9_survive3.out.log` / `.err.log`、`framework_log.jsonl`、12 截图 |

（两项结果文件：`_dryrun_result.txt` = `DRYRUN exit=0 ms=911524`；`_survive3_result.txt` = `SURVIVE3 exit=0 ms=368910`。窗口模式跑 dryrun/survive3 期间未向旧 `S0_WP9_20261222/` 写任何文件。）

---

## 八、缺键回退 + 白名单复扫

- 缺键回退（新测试 §I 实测）：删 `partner.follow_band` / `partner.whistle` 两节 → `partner_follow_free_radius_m()=10.0`、`partner_follow_return_to_m()=6.0`、`partner_follow_tight_keep_m()=2.5`、`partner_whistle_merge_window_ms()=5000.0`、`partner_whistle_decision_window_ms()=3000.0`、`partner_whistle_reject_far_m()=16.0`；`missing_keys` 6 条（`s0_partner.json::partner.<sub>.<key>（回退 X）`）+ `push_warning`；`load_errors=0`。`event_v0.json::fallback.whistle_reject_text` 缺失某合法键 → `ai_ops.parse_errors` 记「缺原因文本：<reason>」。
- 白名单复扫：`python project\qa\tools\scan_hardcode.py project\godot <out.json>; python project\qa\tools\build_data_sep_whitelist.py project\qa\gates\S0_DATA_SEP_20261223\rescan.json <after.json> <out.json> project\config\hardcode_whitelist.json`
  - 结果：37 files / **1060 hits** / **808 entries**（原 801）；by_class：engine 432 / presentation 184 / ui 126 / s1_deferred 48 / tolerance 18。
  - 新增 7 条（全为 engine = 缺键回退字面量/哨兵，**无 A/B 项新数字进白名单**）：`systems/game_tables.gd` ×6 `partner_follow_free_radius_m() 10.0`、`partner_follow_return_to_m() 6.0`、`partner_follow_tight_keep_m() 2.5`、`partner_whistle_decision_window_ms() 3000.0`、`partner_whistle_merge_window_ms() 5000.0`、`partner_whistle_reject_far_m() 16.0`；`entities/partner.gd` ×1 `is_slack_following() 1.0`（keep_override 关断哨兵 -1.0 → 绝对/比较常量；`build_data_sep_whitelist.py` `SYMBOL_OVERRIDE` 加该条为 engine）。
  - `data_separation_test` 复扫后 **55 / 0**（门禁生效）。
  - 其它改动文件（ai_ops / input_map / macro_runner / aliveness / event_v0 / death_manager / main）无新增白名单条目（原条目数不变：ai_ops 36、input_map 19、macro_runner 47、aliveness 48、event_v0 48、death_manager 26）。

---

## 九、§待 GLM 追认（不挡本单）

1. **`whistle.reject_far_m = 16.0 m`**（GLM 58 未给「太远」阈值，工程默认；新测试 §D3 以 16.88 m > 16 m 判 far）。
2. **`event_v0.json::fallback.whistle_reject_text` 4 条原因文本**（工程自持，「手里正干着活，等我收个尾就过去。」/「我体力见底了，实在走不过来。」/「太远了，你先往回走两步再叫我。」/「正跟它撕咬着呢，腾不出手，你顶住！」；各 14–17 字；可并入 GLM 官方 `pool_sentences.json`，本单不动池）。
3. **决策表细节**：`busy` 是否含 `M_RETURN` / `M_FEED`（本单：**含** — `WHISTLE_BUSY_MACROS = [M_GATHER, M_FEED, M_RETURN]` 且 `active_job_intent() != ""`）；`crisis` 的「M_ATTACK 锁定威胁存活」以 `event_v0.is_threat_touch_window()` 或 搭子 macro==M_ATTACK 且目标为存活 threat 为准（不依赖 `threat_touch` 冷却）；tight 置位/清位规则（§二）；松弛带内不主动游走（S0 不提供带内自主探索）；吹哨接受时若原作业为 `M_HOLD`/`M_FOLLOW` 会打断旧 HOLD 作业（`execute_direct` 语义，旧 HOLD 记录 interrupt）。
4. **`s0_exec_rules.json` 11 条仍 `dev_default_pending_glm`**（数据分离遗留，未动）。
5. 拒绝原因文本在 `aliveness` 记为 `reflex_slot.source="whistle_reject:<reason>"` 并照常派发 L1（kind=whistle）——事件标签是否需 GLM 另定。

---

## 十、§遗留

1. **白名单 +7 条**（见 §八）：均为缺键回退值（不可去除的默认字面量）+ 1 个哨兵；后续若要「零缺键字面量」需改成表驱动默认或容忍。
2. **merged 不派发 L1**：合并窗内重复吹哨不发 `op_done`（不重决策/不重起气泡），故 Aliveness 不重复派发 L1（符合「同一事件」语义）；若 GLM 希望合并也刷新 L1 可另议。
3. **`wp5_macro_test.gd.uid`**（2026-12-22 17:15 生成，此前未入 git）仍为 untracked，非本单产物，未加入本 commit（需要的话单独 `git add`）。新测试 `.uid` 已建（`tests/s0_partner_behavior_test.gd.uid` = `uid://cp95prtner7k2m`；headless `--script` 不产出 uid，手写同格式）。
4. **`s0_partner.json` 的 `whistle.reaction_ms 200`** 沿用旧常量 `WHISTLE_BUBBLE_MS / VIS_LIMIT_MS`，未引表（旧字段，不在本单 6 新字段内）。
5. **`wp6_fallback_test` 时长** 135.8 s（`_settle` 每次等 tight 收敛；原 ~139 s，无退化）。
6. **`src_counts.macro = 1`**（wp7）：软召回后 B2 不再作废旧 pending，但仍有 1 条 `src=macro` 行（来自 wp7 轮盘 A 段等其它用例），`≤1` 断言保留通过。
7. 外部复核进程在旧 `S0_WP9_20261222/regress_final/` 的工作树改动与各 `*_reviewer/` 目录未入本 commit（非本单）。
8. dryrun / survive3 详情见 §七。

---

## 十一、改动文件清单（commit 范围，`git diff --cached --name-only` 核对）

代码（9）：`project/godot/systems/game_tables.gd`、`entities/partner.gd`、`systems/macro_runner.gd`、`systems/ai_ops.gd`、`systems/input_map.gd`、`systems/event_v0.gd`、`systems/aliveness.gd`、`systems/death_manager.gd`、`main.gd`
配置/工具（3）：`project/config/hardcode_whitelist.json`、`project/qa/tools/build_data_sep_whitelist.py`、`project/qa/tools/run_regress_partner_behavior.ps1`（新）
测试（6）：`project/godot/tests/s0_partner_behavior_test.gd` + `.uid`（新）、`tests/wp0_smoke.gd`、`tests/wp5_macro_test.gd`、`tests/wp6_fallback_test.gd`、`tests/wp7_direct_test.gd`、`tests/wp9_batch3_test.gd`
证据：`project/qa/gates/S0_PARTNER_BEHAVIOR_20261223/**`（regress 11 项 + batch1/2/3、wp9_dryrun、wp9_survive3）
回执：`handoff/s0_dev_receipt_partner_behavior.md`

**不入**：`s1_mood.json`、`s1_buildings.json`、`art/**`、`handoff/art_*`、`contracts/art_*`、`S0_WP*_reviewer/**`、旧 `S0_WP9_20261222/**` 改动、`wp5_macro_test.gd.uid`。