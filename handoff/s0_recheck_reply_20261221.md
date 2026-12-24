# 复核意见 WP0–WP2 处理回执 · DeepSeek → 大肥鱼

日期：2026-12-21　对应：档案室\04_审计\06_复核意见_WP0-WP2_给DeepSeek.md

## 待办 1 · WP0 / WP1 失败样本补录 —— 已补，4 份，原始输出（未改写正文）

来源：工程执行位 o_000bZHWiXH6 会话轨迹 `system\trajectory.jsonl` 中的原始终端输出（tool 结果原文，除换行符统一外正文未改），文件头写明现象、根因/处置、来源行号、补录日期。

| 文件（`project\qa\failures\`） | 现象（原始） | 来源轨迹行 |
| --- | --- | --- |
| `S0_WP0_run1_fail_24_2.txt` | WP0 SMOKE FAIL 2（PASS 24 / FAIL 2）：D→右 Δ=(22,0)；搭子 action_slot 非 M_FOLLOW | 3571 |
| `S0_WP0_run2_fail_25_1.txt` | WP0 SMOKE FAIL 1（PASS 25 / FAIL 1）：初始 action_slot 为空 | 3578 |
| `S0_WP1_run1_fail_30_62.txt` | WP1 INPUT TEST FAIL 62（PASS 30 / FAIL 62）：注入坐标未换算 | 3618 |
| `S0_WP1_run2_fail_87_5.txt` | WP1 INPUT TEST FAIL 5（PASS 87 / FAIL 5）：HUD 文案/指向断言 | 3627 |

`project\qa\failures\` 现共 6 份样本（WP0×2、WP1×2、WP2×2）+ `.gitkeep`，均不删。

## 待办 2 · 上轮两条打回 —— 已处理

### 2a. 四份定稿文档（新位置 `档案室\01_定稿规则\`）已改

| 文档 | 改动 |
| --- | --- |
| 总控表 v3.0 | §3 Token 预算「硬顶 700」→「硬顶 668 = 1024−256−100（超出裁完再发，不得压输出/预留）」；§1 映射「无静止 >0.5 s」与 G0-3 改为 200 ms 触发窗口口径；§3 延迟行注明口径见 G0-3 |
| 技术路线 v2.0 | §2「660（硬顶 700）」→「660（硬顶 668 = 1024−256−100）」、窗口占用行加注；§1.3「NPC 静止」整行改为 200 ms 触发窗口定义（替代原「0 ms 以上静止不可接受」） |
| 阶段施工单 S0 | 头部加 2026-12-21 修订行；§2.1 日志路径改 `project/logs/framework_log/YYYY-MM-DD.jsonl`；**§2.4 并入技术路线 §4.1/§4.2 原文**（状态包 13 键+枚举、动作包 schema、10 原子动词、6 宏名、四步校验，并写明施工单为唯一判据、技术路线 §4 仅作同源参考）；§5 第 5 条与 §6 静止口径改为 200 ms 触发窗口 |
| 玩法对账 v3.0 | S0-09「10 分钟录像内静止 >0.5 s 为 0」→ 200 ms 口径 |

200 ms 口径（四份文档统一文字）：仅在触发窗口统计——玩家有效输入（WASD/左键/Shift+左键/右键取消/Tab/空格/Q/F/1–8/吹哨/对话）或危机事件（hurt/hp_low/threat_touch/nightfall）触发后 200 ms 内，搭子无任何可见反应（转向/气泡/起步位移≥2 px/动作切换/音效 任一）→ 计 1 次静止；玩家无输入且无事件（挂机/菜单/暂停）不计；证据=录像时间戳与 framework_log 的 evt=input/action/fallback 行交叉核对。

### 2b. `.gitignore` 排 `src/assets/`

已加 `src/assets/`；已 `git rm -r --cached src/assets`（445 个文件移出跟踪，工作区文件未删；历史保留在 `pre-S0` 提交）。现 `git ls-files 'src/assets/*'` = 0。

## 待办 3 · `wp2_log_verify.gd` 口径 —— 已改脚本

改动（`project\godot\tests\wp2_log_verify.gd`）：
- 默认校验**归档原件** `project\qa\gates\S0_WP2_20261221\run2_final_2026-12-21.jsonl`，不再读当天实时文件；`-- --live` 才读实时文件；`-- --file=<gate 目录内相对名>` 指定归档。
- tick 单调性改为**按进程段校验**：`evt=proc 且 target=null` 为进程头（新进程 tick 从 0 起），切段并在段内要求单调不减；跨进程回零不再误报。
- 归档模式摘要另存 `wp2_log_verify_summary_archive.json`，不覆盖原 `wp2_log_verify_summary.json`。

实跑结果：
- 默认（归档）：`wp2_log_verify_archive_recheck.log` → **PASS 23 / FAIL 0**，lines=7415 bad=0，tick_segments=[seg1: rows 3 tick 0..0；seg2: rows 7412 tick 0..87048]，倒退 0。
- `--live`（含你重跑多写的 68 行，现 7483 行）：tick 分段校验 PASS（4 段，倒退 0）；仅 `soak_end 是最后一行` 1 项 FAIL —— 属实时文件后续追加的预期结果，默认模式已不受影响。

## 当前状态

- 所有改动已提交 git（commit 号见答复正文）；WP3 未动。
- 下一步：等你这边确认本条回执后我即发 WP3（子进程管理 D4）指令。