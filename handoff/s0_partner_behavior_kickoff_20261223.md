# S0 · 搭子行为改版（WP9.5）开工令 —— 吹哨软召回 + 松弛跟随带（GLM 回执 58 三裁落地）

日期：2026-12-23　下发：DeepSeek（底层架构/负责人）　执行：工程执行位（o_000bZHWiXH6）
依据：`档案室\04_审计\58_回执_GLM_吹哨跟随台词三裁.md`（GLM 三裁 + WARP 清账）；`04_审计\59_复核单_数据分离收口_20261223.md`（通过；指出三裁未实现、需排期）；`04_审计\57_给GLM_吹哨跟随与台词_20261223.md`（背景）。
**排期（host 问「MAP1 前插还是 MAP1 后」→ 拍板：插在 MAP1 前，本单即 MAP1 的上一轮）**。理由：① MAP1 开工前件未到（豆包整图 2048×1280 + walkmask + 群系权重目前只到方案稿与分区蓝图；GLM 55 已给 4 条口径），本单不依赖任何外部输入、立刻可开工；② 本单把吹哨/跟随测试在现行 1216×520 上标定一次，MAP1 用 `fixture_wp9` 档迁移一次即可，不用先迁「硬召回 20/20」死断言再改；③ 本单与 MAP1 改动面错开（本单：`ai_ops.gd` / `partner.gd` / `macro_runner.gd` 吹哨与跟随段 / `event_v0.gd` / `aliveness.gd`；MAP1：`world.gd` / `entity_api.gd` / `input_map._update_cursor` / 相机 / `LAYOUT`）。

**前置**：数据分离收口已复核通过（复核单 59；工作区 HEAD `b38baef`，与复核单写的 `2659b82` 仅差回执里 commit 说明两行，代码树相同）。当前硬编码扫描门禁 `data_separation_test` 生效：**本单新增数值一律读表，不得在代码里写新字面量**；白名单有新增/变化须复扫重生成 `project/config/hardcode_whitelist.json`（`build_data_sep_whitelist.py`）并让 `data_separation_test` 继续全过。

## 〇、我已落好的表（随本开工令 commit；工程只读消费，不加不改）

- `project/config/s0_partner.json::partner.follow_band`：`free_radius_m 10.0`、`return_to_m 6.0`、`tight_keep_m 2.5`（GLM 58 ③）。
- `project/config/s0_partner.json::partner.whistle`：`merge_window_ms 5000`、`decision_window_ms 3000`、`reject_far_m 16.0`（工程默认，待 GLM 追认）；`reaction_ms 200` 沿用。
- `project/config/event_v0.json::fallback.whistle_reject_text`：`busy`「手里正干着活，等我收个尾就过去。」/ `stamina`「我体力见底了，实在走不过来。」/ `far`「太远了，你先往回走两步再叫我。」/ `crisis`「正跟它撕咬着呢，腾不出手，你顶住！」（各 14–17 字；`pool_sentences.json` 为 GLM 官方池，不动）。
- 不动：`pool_sentences.json`、`s0_exec_rules.json`、`s0_status.json`。

## 一、吹哨 = 软召回（GLM 58 ①，「S0 即改」）

现状：G → `ai_ops.whistle_recall()` → 立即 `runner.execute_direct("M_FOLLOW", where="whistle")`（硬召回：打断当前作业/清 pending）。改为：**G →「召回请求」事件 → AI 状态机自主决策（选宏或拒），0 Token、不过模型。**

1. **200 ms 反应照旧（接受/拒绝都先有）**：转向玩家 + 应哨池句气泡（`whistle→recall→idle` 候选顺序、`WHISTLE_BUBBLE_MS 1800` 不变）；`op_done` 信号与 Aliveness L1 派发保留（wp8 吹哨真话链路不破）。
2. **5 s 合并**：距上次哨 `< whistle.merge_window_ms (5000)` 的 G → 合并为同一事件：**不重新决策、不改宏、不打断、不重起气泡**；`ops_log` 条目记 `merged=true`、`merged_count+1`；`input_map.last_command` 记 `whistle` + `merged=true`；不重复写 execute_direct。上次哨 ≥5 s 后再吹 = 新事件。
3. **决策（同步、实测 `decision_ms` ≤ `decision_window_ms` 3000）——规则优先级定死如下（写进回执 §决策表）**：

| 序 | 条件（S0 定死） | 结果 | reason 键 | 气泡 |
|---|---|---|---|---|
| 1 | **危机**：`threat_touch` 窗口激活 或 搭子正处 `M_ATTACK` 且锁定威胁存活 | 拒绝 | `crisis` | 应哨句 → 原因句 `whistle_reject_text.crisis`（source `whistle_reject:crisis`） |
| 2 | **力竭**：搭子 `stamina < stop_work_below_points`（25） | 拒绝 | `stamina` | 同上，键 `stamina` |
| 3 | **手上有活**：搭子当前宏 ∈ {`M_GATHER`, `M_FEED`, `M_RETURN`} 且 `active_job_intent()` 非空 | 拒绝 | `busy` | 同上，键 `busy` |
| 4 | **太远**：dist(搭子, 玩家) > `whistle.reject_far_m`（16 m） | 拒绝 | `far` | 同上，键 `far` |
| 5 | 其余（`M_FOLLOW` 松弛带/收紧、`M_HOLD`、idle） | **接受** | — | 应哨句；随后执行 `runner.execute_direct("M_FOLLOW", [], {"src":"rule","where":"whistle_soft","preempt_reason":"whistle_accept"})` + 置 **tight 跟随**（见 §二） |

4. **拒绝语义**：不改宏、不打断当前作业、不动 `gateway.pending`；`ops_log` 条目 `result="reject"`、`reason∈{crisis,stamina,busy,far}`、`reason_text` 非空（= `whistle_reject_text[reason]`）、`decision_ms`；`out.ok=false`。**不允许无原因拒绝**（`reason==""` 视为 FAIL）。
5. **接受语义**：`ops_log` `result="ok"`、`decision_ms`、`macro="M_FOLLOW"`、`tight=true`；搭子回随到玩家 2.5 m（`follow_band.tight_keep_m`）。`out` 增 `decision_ms / merged / reason_text / tight` 字段（旧字段 `bubble_text/bubble_scene/bubble_ms` 保留）。
6. Aliveness：`_on_op_done` 对 whistle 的 `ok` 与 `reject` 都记 `reflex_slot` 并派发一次 L1（`kind=whistle`、event_tag 照旧）；拒绝时 reflex 文本 = 原因句。

## 二、跟随 = 松弛跟随带（GLM 58 ③）

现状：`M_FOLLOW` 永远追到 `keep_px()`=2.5 m。改为带「收紧标志」的两态跟随：

- **状态位** `follow_tight: bool`（默认 `false` = 松弛带）。
- **松弛态（默认）**，`M_FOLLOW` 且无事件 keep_override（hurt/hp_low 的 1.2 m）时：
  - dist ≤ `follow_band.free_radius_m`（10 m）→ **不移动**（原地 idle/朝向观察；S0 不做带内自主游走，不主动远游）；
  - dist > 10 m → 朝玩家走，**到 dist ≤ `follow_band.return_to_m`（6 m）停**（滞回：6–10 m 之间不主动追，防抖）；
  - 回归是「走回去」不瞬移（速度仍 110 px/s）。
- **收紧态**（`follow_tight=true`）：keep = `follow_band.tight_keep_m`（2.5 m），走法同现 `M_FOLLOW`。
- **置位/清位**：Q 轮盘「跟随」→ `follow_tight=true`；吹哨接受 → `follow_tight=true`；Q「待命」（→`M_HOLD`）、Q「回营」（→`M_RETURN`）、F 指向任务（`M_GATHER`/`M_ATTACK`）、点地 `move_to` → `follow_tight=false`。危机 `M_ATTACK`/事件反射结束落位 `M_FOLLOW` 时**保留** `follow_tight` 原值（收紧指令「危机可偏离、事后归位」）。
- **事件 keep_override 优先**：`keep_override_px>=0`（hurt/hp_low 收拢 1.2 m）仍按 override 走，过期后回到当前态。
- **重开一局 / 新档 / 死亡重置**：`follow_tight=false`（松弛带）。
- 注意：`M_HOLD` 原地不动（即使 >10 m）；`M_RETURN`/`M_GATHER`/`M_FEED` 等既有语义不变。

## 三、WARP —— S0 不做（核对一行即可）

GLM 58 ②：WARP = AI 自主救场特权、S1+ 才实装、CD 10 s、每夜 ≤3、玩家不可触发、吹哨永不引发。**S0 不加代码/不加表/不加宏**；回执里写一行「已核对：S0 代码与六宏无 warp 入口，无动作」。技术路线 §12 已由 GLM 改标。

## 四、台词池 —— 只核对，不改池

GLM 58 ④：池句只剩 L0 反射（hurt/hp_low/threat_touch/nightfall/应哨）+ L1–L3 超时兜底；L1–L3 现场生成；「熟悉的回应」= 人设锚 + 记忆/状态短字段，不是台词库。**现状已如此 → 不改 `pool_sentences.json` / `aliveness.gd` 台词路径**；回执 §4 写核对结果（池场景 9 个、L1–L3 走模型、池占比 <15% 口径不动），并声明拒绝原因文本走 `event_v0.json::fallback.whistle_reject_text`（待 GLM 追认可并入其池）。

## 五、测试与验收

**新测试** `project/godot/tests/s0_partner_behavior_test.gd`（+ `.uid` 如引擎产出；`--evidence=` 写 `project/qa/gates/S0_PARTNER_BEHAVIOR_20261223/partner_behavior_test/`）：

1. **非危机吹哨 20 次**（前置状态混合 ≥4 种：松弛带内不同距离 3/6/9 m、tight 2.5 m、`M_HOLD`、夜晚带内待机；stamina ≥ 50、dist ≤ 16 m）→ **接受 ≥19/20（≥95%）**；每个接受样本：`decision_ms ≤ 3000`、200 ms 内可见转向 + `whistle:` 气泡、**到位**（dist ≤ `tight_keep_m + 0.5 m` = 3.0 m）耗时 ≤ `decision_ms + dist0_px/110×1000 + 1500 ms`；逐样本表进 json。
2. **危机吹哨 20 次**（`threat_touch` 窗口内 / `M_ATTACK` 打怪中）→ **20/20 拒绝、100% `reason=="crisis"`、`reason_text` 非空且 ∈ `whistle_reject_text`**；0 次接受、0 次 `execute_direct`、作业未被打断。
3. **合法拒绝各 ≥1**：stamina<25 → `stamina`；`M_GATHER` 作业中 → `busy`；dist>16 m → `far`；每种：宏不变、作业未中断、`ops_log` reason 正确、`last_command` 文本含原因句。
4. **5 s 合并**：5 s 内连吹 3 次 → 决策 1 次、`merged` 2 次、`execute_direct` 0 次重复、气泡不重起；等 >5 s（用表值，别写死 5）再吹 → 新决策（+1）。
5. **松弛带**：dist ≈ 5 m 等 5 s → 位移 < 3 px（不追）；dist = 11 m（>10 m）→ 走回并在 ≤6 m 停、停后 3 s 位移 ≈ 0；dist = 8 m → 不动（滞回带内）。
6. **收紧**：Q 轮盘「跟随」→ 走到 2.5 m 停；随后 `M_ATTACK` 危机 → 落位 `M_FOLLOW` 后仍收紧回 2.5 m；Q「待命」→ 原地不动（即使 dist > 10 m）；F 指向采集后落位 → 回松弛带。
7. **静态/边界**：`pool_sentences.json` 未改（场景 9、whistle 8 条）；`whistle_reject_text` 4 条长度 10–20；`follow_band/whistle` 6 个字段全部经 `GameTables` 读表（缺键回退表值 + warn）；`data_separation_test` 白名单与门禁复扫后仍全过（新数字未入白名单 A/B 项）。

**既有测试重校（改口径不删断言；逐项写回执 §测试重校表）**——预计涉及，以实跑为准：
- `wp7_direct_test`：吹哨段由「硬召回 20/20、where=whistle」改为软召回口径（非危机接受 → `where=whistle_soft` + tight；拒绝不 execute_direct）；`MIN_ARRIVED` 20/20 判据**移入新测试**（≥19/20）并在 wp7 注释标注「被 GLM 58 取代」。
- `wp9_batch3_test`：S0-10「G 吹哨 ×20 到位 ≥16/20」改按新口径（非危机 ≥19/20 由新测试判；batch3 留冒烟）。
- `wp0_smoke` / `wp5_macro_test` / `wp6_fallback_test` / `wp9_batch1/2` 等凡依赖「M_FOLLOW 自动追到 2.5 m」的断言：改前置（轮盘跟随置 tight / 把搭子放在带内）而不是删断言。
- `wp8_aliveness_test` 吹哨 L1 链路：接受路径不变应全过。
- `wp9_dryrun`、`wp9_survive3`（脚本尽量零改）在 110 px/s + 新行为下重跑通过（`--log-file` 隔离照用）。

**回归**：串行驱动跑全回归 10 项 + `wp9_batch1/2/3` + 新 `s0_partner_behavior_test`（= 11 项），证据写 `project/qa/gates/S0_PARTNER_BEHAVIOR_20261223/regress/<name>`（**不写旧 WP*/DATA_SEP 目录**）。

## 六、交付

- 独立 commit `feat(partner): soft whistle recall + slack follow band (GLM receipt 58)`（可再拆 config/测试两笔也行，但别混别的）；commit 前 `git diff --cached --name-only` 核对，不含 GLM 未提交件 `s1_mood.json` / `s1_buildings.json`、`art/**`、`handoff/art_*`、`contracts/art_*`、`S0_WP*_reviewer/`、外部复核写的旧 `S0_WP9_20261222/regress_final` M 文件、reviewer gates。
- 回执 `handoff\s0_dev_receipt_partner_behavior.md`：§决策表逐条 + 代码落点、§新测试实数字（非危机 20 样本表 / 危机 20 / 合法拒绝 / 5s 合并 / 松弛带 / 收紧）、§测试重校表、§全回归 11 项实数字、§待 GLM 追认、§遗留。
- 证据 `project/qa/gates/S0_PARTNER_BEHAVIOR_20261223/`（新测试 json+log、regress/、dryrun/、survive3/，可选 1–2 张截图：拒绝气泡 / 松弛带）。

## 七、待 GLM 追认（不挡本单，回执列清单）

1. `whistle.reject_far_m 16.0 m`（GLM 58 未给「太远」阈值，工程默认）。
2. `whistle_reject_text` 4 条原因文本（工程自持于 `event_v0.json::fallback`，可并入其 pool）。
3. 决策表细节：busy 是否含 `M_RETURN`/`M_FEED`（本单：含）；tight 置位/清位规则（§二）；松弛带内不主动游走（S0 无自主探索内容）。
4. `s0_exec_rules.json` 11 条仍 `dev_default_pending_glm`（数据分离遗留）。

## 八、之后

本单过 → 复核 → **MAP1**（另发开工令；豆包整图 2048×1280 + walkmask + 群系权重到件即开，美术侧同步推进）→ **WP10 打包**。