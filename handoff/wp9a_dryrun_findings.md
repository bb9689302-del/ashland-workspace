# S0 · WP9a Part A · 裸手工 15 分钟首夜 dry-run —— 问题清单 + S0-01…S0-10 现状对照

日期：2026-12-22　执行位：工程执行代理（o_000bZHWiXH6）
依据：`handoff/s0_wp9a_kickoff_20261222.md`（含 2592cdd 地表修订）§一 Part A
证据目录：`project/qa/gates/S0_WP9a_20261222/`

---

## 0. 这一轮怎么跑的（先说清楚口径）

| 项 | 值 |
| --- | --- |
| 脚本 | `project/godot/tests/wp9a_dryrun.gd`（窗口模式 1280×720，`--script`） |
| 命令 | `Godot_v4.8-stable_win64_console.exe --path project/godot --script res://tests/wp9a_dryrun.gd -- --evidence=project/qa/gates/S0_WP9a_20261222 --with-status-tick` |
| 时长 | **墙钟 905.3 s（≥900 s ✓）**，游戏时钟 904.4 s，day_index 1→2（含第 1 天 nightfall@240 s、入夜@300 s、天亮@480 s、第 2 天 nightfall@720 s） |
| 不接 LLM | `--script` 模式不启 llama-server（`proc_manager.state=idle`、`llama.pid exists=false`）；另设 `gateway.manual_submit=true`（不发 HTTP）；不传 `--with-aliveness`（`aliveness.enabled=false`） |
| 玩家输入通道 | 只有 `InputEventKey / InputEventMouseButton / InputEventMouseMotion → Input.parse_input_event → InputMap._unhandled_input`（与真人一致）。脚本**不调用** `ai_ops.* / macro_runner.* / partner.set_macro / world.apply_*`，只读状态做观测 |
| 状态 tick | `--with-status-tick`（与真实开游戏一致：`status_ticker.enabled=true`、`tables.enforce_stamina_costs=true`） |
| 规模 | 46 步（`wp9a_dryrun_steps.json`）、91 条心跳（`wp9a_dryrun_heartbeats.json`，约 10 s 一条，记 hp/hunger/stamina/temp 与搭子同项）、8 张截图、framework_log 本窗口 77 行（11 字段合法 0 非法） |

**关键数字**：framework_log 77 行 = `input` 40（player/rule/ok）+ `action` 34（player 15 + partner 19（ok 13 / interrupt 5 / timeout 1））+ `nightfall` 2 + `hp_low` 1；无 `hurt`、无 `threat_touch`、无 `model_call`。
`input_ack_log` 41 条 = 转向 8 + ack 气泡 13 + **无新可见反应 20**。
「搭子首个可见变化」测量 22 次 = 17 次点击（13 次 ≤200 ms（8–134 ms）+ 4 次 >200 ms（417 / 436 / 500 / 751 ms，均为「已朝向 + 上一气泡（900 ms）未到期」））+ 4 次按键（空格 84 / G 85 / F 83 / F 83 ms，全 ≤200 ms）+ 1 次 nightfall 等待窗 2000 ms（计时起点误差：事件自身 `lat_ms=0`，剔除）→ **有效 21 次里 17 次 ≤200 ms、4 次 >200 ms**。

---

## 1. 问题清单（喂 WP9）

> 归因四选一：缺功能 / 产品 bug / 口径不清 / 测试侧。截图文件名均在 `project/qa/gates/S0_WP9a_20261222/`。

| id | 步骤 | 现象 | 证据（t_ms / 日志 / 截图） | 归因 | 建议归属 |
| --- | --- | --- | --- | --- | --- |
| F-01 | 采集（tree/rock/grass 交互） | **资源节点采集不产出任何物品**：grass_01×2、rock_01×3、tree_01×1、grass_03×2 全采完，`bag.grass/stone/wood` 对应键**始终 0**（`bag` 的 1 份 wood / 1 份 stone 只来自地面掉落物拾取；berry 初始 2）。`world.apply_interact` 只做 `remaining -= amount`，不写 bag。与 `s0_resource_nodes.json::nodes.*.yield_per_action`（tree→wood 1 / rock→stone 1 / grass→grass 1）**不一致** | steps n=04（t 1236 ms）、n=05（1370）、n=07（4436）、n=09（5668）、n=43（499872）、n=44（500359）；`world.gd:93–104`；`s0_resource_nodes.json` | 缺功能 | **WP9 · S0-01**（采集产出）＋ S0-04（入包提示） |
| F-02 | 开档 | **出生 30 m 内保底掉落物只有 2 件（应 8 件）**：`api.count()==16`（4 tree + 3 rock + 4 grass + 1 threat + **2 item** + player + partner）；`s0_resource_nodes.json::ground_items.items` 列 8 件（flint×2 / wood×2 / grass×3 / stone×1）→ 缺 item_flint_01/02、item_wood_02、item_grass_01..03 共 6 件 | steps n=01（t 42 ms，实体数=16，bag 里 flint=0）；`s0_resource_nodes.json::ground_items`、`s0_world.json::layout_counts.ground_items=8`；`world.gd LAYOUT` 只 2 件 item | 缺功能（表已定、world 未落位） | **WP9 · S0-01** |
| F-03 | 试吃 berry | **玩家没有任何「吃/使用物品」入口**：按 3 选中孢果（HUD「▶ 快捷栏 3：孢果」，selected_hotbar=2）后，E / B / I / C / R / Enter 逐个按均无反馈、`bag` 不变；`InputMap` 非 ui_ 动作 20 条里无 use/eat（`GameTables.eat_food` 只有 runner 投喂/自吃路径调用）→ 孢果 2 个全程吃不掉，饥饿 80→59.9 只降不升 | steps n=14（t 10284，1–8 快捷栏逐键）、n=15（10970，试按 6 键+动作清单）；`input_map.gd::KEY_BINDINGS` | 缺功能（缺键位/入口；D2 未定「吃」键） | **WP9 · S0-04/05**（与 B 背包/制作界面一起）＋「吃」键位请 GLM 口径（B 已定背包/制作开关） |
| F-04 | 快捷栏 1/2 | **火把/营火选中无任何效果**：按 1/2 只切 selected_hotbar 与 HUD「▶ 快捷栏 n：火把/营火」，无放置提示、不生成实体、不消耗（bag torch=0 / campfire=0，且无合成入口 → 永远拿不到） | steps n=14（t 10284） | 缺功能（S0-05 合成、S0-08 放置营火未做） | **WP9 · S0-05 / S0-08** |
| F-05 | 面对腐犬 | **腐犬没有 AI**：玩家 WASD 走到 threat_01 左侧 55 px（≈1.72 m，< `aggro_radius_m` 4.0）干等 4 s → 腐犬位移 **0.0 px**、玩家 hp 100→100、无事件；反向玩家 2 刀（左键→HP 60→30；Shift+左键→击杀）能杀它，但**它不会追、不会打人、没有红圈预警**（`s0_threat.json` 只有参数表：aggro 4/6 m、windup 0.6 s、touch 1.2 m、move 1.9 m/s，全无代码消费方） | steps n=17（t 12186 dwell 4 s）、n=18（12283）、n=19（13166）；`s0_threat.json`；world.gd 无 threat 行为逻辑 | 缺功能 | **WP9 · S0-07**（含红圈预警 ≥0.3 s、windup 0.6 s、threat_touch/hurt 事件链） |
| F-06 | 守夜 至 夜段 | **夜间没有任何夜色/光照/压暗表现**：夜段 time_s 438.0（tod 438 ∈ night 300–480，体温 33.0℃、生命 30）时画面与白天首屏观感一致（无暗角/色调/光源变化），`s0_status.json::temp.severe_extra`「视野边缘持续压暗」也未实现 | 截图 `wp9a_dryrun_04_night_cold_hp_low.png`（time_s 438.0）vs `wp9a_dryrun_01_open.png`；`wp9a_dryrun_07_nightfall_day2.png`（tod 300 附近）；steps n=36、n=45 | 缺功能 | **WP9 · S0-06**（昼夜表现） |
| F-07 | 首夜低温 → hp 归零 | **首夜必死且死不了**：无火把/营火 → 入夜后体温 37.5→35.0（350.1 s，frostbite −1 hp/10 s）→34.0（370.1 s，hp 97.9，severe −1 hp/s）→33.0（≈390 s 夹紧 min_c）→ **hp 30 @438.0 s（hp_low 事件，搭子气泡「你血太低，不能再打了。」）→ hp 0 @≈468 s**。**hp=0 后无死亡结算/死亡面板/重生**：按 D 250 ms 仍可移动 95.3 px（x 641.9→737.2），场景节点数 17 不变，HUD 只显示「生命 0」；**白天（630.8 s 起 temp≥36、hunger 66>60）hp 从 0 自动回血 到 36.0（810.8 s）＝「复活」**；第 2 天入夜后又跌回 0（890.9 s） | 心跳曲线（`wp9a_dryrun_heartbeats.json`）：350.9 s temp 34.99 hp 100；370.9 s 33.95 / 97.0；390.9 s 33.00 / 77.0；438.0 s 30.0；470.8 s 0.0；630.8 s 0.2；810.8 s 36.0；860.8 s 23.1；890.9 s 0.0；steps n=35（350209）、n=36（370209）、n=37（438397）、n=38（469125）、n=39（480360）、n=43、n=46；截图 `wp9a_dryrun_05_hp_zero_no_death.png`；`game_tables.gd::tick_state` 只把 hp 夹在 `[death_at=0, max]` | 缺功能（无死亡状态机/面板/重开；且低温在无火源版本里是必死线） | **WP9 · S0-02/S0-03**（死亡结算与重开；`project/config/death_panel.txt` 已备）＋「S0 无火源期是否该触发死亡」请 GLM 确认 |
| F-08 | 第 2 天 / 夜段 HUD | **HUD 顶部「第 1 天 · 白昼」是写死的**：`day_index=2`、tod=438（夜）时仍显示「第 1 天 · 白昼」 | steps n=32、n=33、n=39（`hud_day="第 1 天 · 白昼"` 而 `day_index=2`）、n=46；`hud.gd:91` `_day_label = _mk_label(top, "第 1 天 · 白昼", ...)` 后从不更新 | 产品 bug | **WP9 · S0-06**（HUD 天数/昼夜同步） |
| F-09 | 连续输入（200 ms 口径边界） | **L0 输入回应在「已朝向 + 上一气泡未到期」时没有新可见反应**：`input_ack_log` 41 条里 turned 8、ack 气泡 13、**20 条 turned=false 且 ack_text=""（气泡被上一条 ack 占用）**；17 次点击测量：13 次 ≤200 ms（8–134 ms），4 次 417 / 436 / 500 / 751 ms 全部是这种情况（变化其实是上一条 ack 气泡 900 ms 到期）；按键 4 次全 ≤200 ms（83–85 ms） | `wp9a_dryrun_summary.json::click_log / input_ack_log / reaction_ms`；steps n=07（其中第 2 击 500 ms）、n=10（436）、n=19（417）、n=26（751）；`event_v0.gd::note_input` | 口径不清 / 实现边界 | 复核裁口径：若要求「任一有效输入 ≤200 ms 必有**新**可见反应」→ **WP9 小修**（L0 ack 允许顶替/叠发） |
| F-10 | nightfall 事件时长 | **nightfall 事件只活 1 个气泡时长（≈2.4 s）**：`event_end_log` → nightfall fired 241469 / ended 243885（2416 ms，reason=`bubble_expired`，end_macro=`M_FOLLOW`）；第 2 天同（2418 ms）→ 搭子 M_RETURN 只持续 2.4 s 就回跟随，并没有「回营过夜」 | `wp9a_dryrun_summary.json::event_log / event_end_log`；steps n=31、n=32（pos 已在营地附近）、n=45 | 口径不清 | 复核 + GLM 口径（S0-06「夜归」应持续多久）→ 可能 **WP9** |
| F-11 | 四类危机事件覆盖 | 15 分钟里 EventV0 只触发 **nightfall×2 + hp_low×1**；`hurt`、`threat_touch` **0 次**（无腐犬 AI→无 threat_touch；玩家只被低温慢慢扣血→hp 下降速率 <1 帧阈值不触发 hurt） | framework_log 77 行 by_evt；`wp9a_dryrun_framework_log_rows.jsonl` | 缺功能（同 F-05/F-07 的后果） | **WP9 · S0-07 + S0-02** |
| F-12 | 体力 | **体力机制几乎无感**：gather −3 / attack −5 / forced −8，但 regen +3/s → 实测全程 stamina 最低 89.8，10 s 心跳里 99.2→100 | steps n=04（97.1）、n=19（89.8）；heartbeats t=10.5 s stamina 99.2 | 口径（数值表如此，软观察） | 记给 GLM（不是 bug） |
| F-13 | 存档/重开 | 15 分钟无任何存档入口/存档文件/重开路径（WP9a 范围外，仅登记） | 全库无 S0 存档实现；steps 全程无存档行 | 缺功能 | **WP9 / WP10** |
| F-14 | 搭子采集表现（软观察） | F 指向 rock_02 后 2.5 s 搭子到 (893.1,497.1) 停（is_moving=false，气泡「采集」）；F 指向 tree_03 后 16 s 内把 tree_03 从 3 采到耗尽（−1 移除）；**搭子采集同样不产出 bag（与 F-01 同源，玩家/搭子一致，公平性无偏差）** | steps n=21、n=22、n=40、n=41；bag 全程仅 wood 1 / stone 1 / berry 2 | 软观察（同 F-01 根因） | 随 F-01 一并 |
| F-15 | 腐犬击杀后 | 击杀无掉落（`s0_threat.json` `death_yield` 无）→ 不算 bug，记录口径如此 | steps n=19；`s0_threat.json` | 口径如此 | 无需处理 |

### 1.1 首夜体温/生命曲线（心跳摘录，`wp9a_dryrun_heartbeats.json`）

```
time_s  day  hp     temp   hunger  partner(hp/temp)  备注
  0.3    1   100.0  36.50   80.0   100.0/36.50       开档
 50.8    1   100.0  37.50   78.9   100.0/37.50       体温封顶 37.5（白天 +0.02/s）
240.0    1   100.0  37.50   74.5   100.0/37.50       nightfall（气泡「天要黑了，六十秒内回营地。」→ M_RETURN）
300.9    1   100.0  37.46   73.3   100.0/37.46       入夜（300 s）→ 夜降 −0.05/s
350.1    1   100.0  34.99   72.1   100.0/34.99       跌破 35.0 → frostbite（−1 hp/10 s）
370.1    1    97.9  33.99   71.8    97.9/33.99       跌破 34.0 → severe（−1 hp/s）
390.9    1    77.0  33.00   71.3    77.0/33.00       temp 夹到 min_c=33.0
438.0    1    30.0  33.00   70.5    30.0/33.00       hp_low 事件（搭子气泡「你血太低，不能再打了。」）
468.8    1     0.0  33.00   69.6     0.0/33.00       hp 归零：无死亡结算；按 D 仍能走 95.3 px
480.0    1/2   0.0  33.00   69.5     0.0/33.00       天亮 day_index=2（HUD 仍写「第 1 天 · 白昼」）
500.7    2     0.0  33.41   68.9     0.0/33.41       白天回温 +0.02/s（人已「死」，照常采集）
630.8    2     0.2  36.02   66.0     0.2/36.02       temp≥36 且 hunger>60 → hp 从 0 自动回血（+1/5 s）
720.0    2    18.1  37.50   64.0    18.1/37.50       第 2 天 nightfall
810.8    2    36.0  35.96   62.0    36.0/35.96       回血顶点（36.0）
890.9    2     0.0  33.00   60.2     0.0/33.00       第 2 夜再次跌到 0
904.4    2     0.0  33.00   59.9     0.0/33.00       收尾（墙钟 905.3 s）
```

（玩家与搭子 `hp/temp` 逐点相等 = `partner_mirror:true` 公平性口径成立。）

---

## 2. S0-01…S0-10 现状对照表（按 GLM 的 WP9 范围）

> **定义缺口（必须说明）**：仓库里**没有** S0-01…S0-10 的正式逐条定义文本。全库 grep `S0-0[1-9]|S0-10` 只命中年份/编号的零散引用：`death_panel.txt`（S0-03 验收线）、`s0_threat.json`（S0-07 红圈预警 ≥0.3 s）、`s0_backlog_host_yinjian_20261222.md`（S0-04/05＝背包/制作界面，B 键位）、`s0_wp9a_kickoff_20261222.md`（S0-05 合成 / S0-08 放置营火）、`s0_recheck_reply_20261221.md`（S0-09＝200 ms 口径）、`s0_resource_nodes.json`（「总控表 S0 第 1 条」保底物资）。**下表「条目定义」一列凡未注来源者均为按线索反推，必须由 GLM 在 WP9 开工令里补全正式定义**；「现状」一列全部来自本次 15 分钟 dry-run + 现有代码/测试。判级：✅ 已具备 / ◐ 半（有代码没闭环）/ ✘ 缺。

| 编号 | 条目定义（来源） | 现状（dry-run + 代码实测） | 判级 |
| --- | --- | --- | --- |
| S0-01 | 开局资源/保底物资（推断：`s0_resource_nodes.json` 注「总控表 S0 第 1 条」） | 资源节点 4 tree/3 rock/4 grass 可采集、次数正确、耗尽即消失 ✅；**采集不产出物品（F-01）**、**保底掉落物 8 件只落 2 件（F-02）** | ◐ |
| S0-02 | （定义缺失；疑似与死亡/受击链相关） | 受击链 `hurt`/`threat_touch` 15 分钟内 0 触发（无 AI、无攻击源）；hp 只在低温下扣；无死亡状态机（F-07/F-11） | ✘ |
| S0-03 | 死亡面板 + 对策行（`project/config/death_panel.txt` 已备，验收线「5 名没玩过的人 ≥4 人能说出下次该做什么」） | **`death_panel.txt` 文字表存在但代码未消费**：hp=0 无面板、无重生、无结算，仍可行动并在白天自动回血（F-07，截图 `wp9a_dryrun_05_hp_zero_no_death.png`） | ✘ |
| S0-04 | 背包界面（`s0_backlog_host_yinjian`：与 S0-05 一起走 B 键位） | 无界面：按 B 无反应（F-03）；只有 HUD 底部 8 格快捷栏（5 个材料图标已接，WP9a Part B）+ 2 个计数（wood 1 / stone 1） | ✘ |
| S0-05 | 合成（含火把＝1 菌材 2 菌丝、营火＝2 菌材 2 焦壳，见 `cheatsheet`） | 无合成入口：按 1/2 只切选中态，火把/营火永远 0（F-04）；`s0_recipes.json` 表在，无消费代码 | ✘ |
| S0-06 | 昼夜表现 / 夜归（推断；与 `event_v0` nightfall + `s0_status` 夜降耦合） | nightfall 事件 + 搭子气泡 + M_RETURN 工作 ✅（lat_ms 0–1 ms）；**夜色/光照无、HUD 天数写死「第 1 天 · 白昼」、sever 「视野边缘压暗」无、M_RETURN 只持续 2.4 s（F-06/F-08/F-10）** | ◐ |
| S0-07 | 腐犬（`s0_threat.json`：`_warning_note` 红圈预警 ≥0.3 s 定 0.6 s；`s0_recheck_reply` 对账 S0-07） | 只有参数表与「两刀被打死」（hp 60→30→0）+ 受击闪白（WP9a Part B）；**无索敌/追击/攻击/红圈预警/threat_touch**（F-05） | ◐（仅能挨打） |
| S0-08 | 放置营火（`s0_world.json::placement.placeable_in_S0=["campfire"]`） | 无放置入口（F-04）；快捷键 2=营火只切选中；`s0_world.json` 有 placement 规则表但无消费代码 | ✘ |
| S0-09 | 200 ms 口径（`s0_recheck_reply`：「10 分钟录像内静止 >0.5 s 为 0」→ 200 ms） | 按键（空格/G/F）与 13/17 次点击 ≤200 ms（8–134 ms）有可见反应 ✅；**41 条 L0 输入里 20 条无新可见反应（连续输入 + 已朝向 + 上一气泡未到期），4 次点击 417–751 ms（F-09）** | ◐ |
| S0-10 | （定义缺失，全库无任何线索） | 无法对照；本轮 15 分钟观察到的未归类项：无存档/重开（F-13）、体力机制无感（F-12）、夜间无威胁/夜袭、玩家无受击来源 | ？待 GLM 补定义 |

**给 WP9 开工令的两句话**：① 请 GLM 补 **S0-01…S0-10 逐条正式定义**（当前仓库只有 6 条线索）；② 首夜「低温必死 + 无死亡结算」和「腐犬无 AI + 采集无产出 + 无火把/营火合成」是同一根链条上的洞 —— 只要 S0-05/08（火把/营火）不做，首夜 15 分钟必然走到 hp=0（F-07），所以 WP9 的 S0-05/07/08/03 建议同批做。

---

## 3. 已跑通 / 已验证的（不是问题，记为「现状 OK」）

- WASD 走位（`_walk_near` 用真 Key press/release）：去 grass_01 / rock_01 / tree_01 / item_wood_01 / item_stone_01 / threat_01 / grass_03 全部到位，PLAY_RECT 夹边正常。
- 悬停预选 + 左键零延迟同步执行：grass_01（2 次耗尽）、rock_01（3 次耗尽）、tree_01（1 次采集 + 1 次 Shift 强攻）、item_wood_01 左键拾取（0.60 m）、item_stone_01 空格拾取（0.73 m）——HUD feedback 文案与 remaining/移除一致。
- Shift+左键 强攻：对资源=扣耐久（「强攻 巨伞孢塔（tree_01），剩 1」）；对腐犬=击杀（HP 60→30→击杀）。
- G 吹哨：气泡「听到了，这就过来，等我两秒。」（src=whistle:whistle）+ HUD「▶ 吹哨召回 → 搭子 M_FOLLOW「…」」；夜间吹哨同。
- F 指向（rock_02→M_GATHER、tree_03→M_GATHER 并 16 s 采完 tree_03）；Q 轮盘 4 扇区（上 跟随 / 右 hold? / 下 回营 / 左 stop）+ 内圈左键关闭 + 右键取消；Tab 锁定/解锁 `grass_03`；左键点地 set_move_target 走到目标 10.3 px 内；右键取消指令「▶ 已取消当前指令」。
- 事件：nightfall×2（sentence「天要黑了，六十秒内回营地。」/「太阳快落了，别再走远。」，lat_ms 0）、hp_low×1（「你血太低，不能再打了。」lat_ms 1），气泡时长 2400/1800 ms，到期回 M_FOLLOW。
- 15 分钟全程 frame 正常、无脚本报错（`wp9a_dryrun.err.log` 0 B，exit 0），framework_log 77 行 11 字段顺序合法（`wp9a_dryrun_framework_log_rows.jsonl` 为日志原样行）。