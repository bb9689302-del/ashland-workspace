# dev 交付沟通文档 · 2026-12-19 晚（整合开工）

> dev（程序·阿码）→ host / 策划 / 美术。只写沟通与结论；详细记录见 `docs\m5b_dev_integration_report_20261219.md`、`docs\m5b_p3_report.md`、`docs\m5b_b1_report.md` §8。

## 1. 本轮做了什么（P0–P3 全交付）
- **P0 B1 修复**：B1 2 败真因不是 mock 冷启动，而是测试 `_sec_key()` 同帧 3 次 DPAPI 把帧 delta 撑到 ≥ timeout 1.5s → HTTPRequest 超时 Timer 首帧归零 → 误超时重试。测试隔离修复 `_settle_frames()` + `_prewarm_mock()` 预热握手，生产代码没动，断言 233→**235**（原 2 条不放宽）。
- **P1 数据件**：`config.gd` 可选加载+校验 `persona / bark_library / difficulty / memory`（不进 REQUIRED_FILES），报错原文 `[Config] 配置校验失败: <文件>: <原因>`；新 getter 全套；`art_brief.json` 交叉引用断言；自测 `_selftest_m5b_data.gd` **118/0**。
- **P2 难度 & 存档 v3**：`SAVE_VERSION=3`，顶层 `difficulty` + `memory`；v1/v2 自动迁移补默认、v3 缺节/坏类型容错；`main.gd` 难度状态 + `get/set_difficulty()/get_difficulty_profile()`；主菜单三选（`DifficultyBox/DifficultyLabel/DifficultyButtons/DifficultyEasy|Normal|HardButton`，默认 normal，点选高亮）；rules 4 模块接线（`player_status / combat / monster`，normal 逐位等价）；`acceptance_m2` §12 升级 347→**378**；`_selftest_m5b_p2.gd` **170/0**；策划 `_selftest_rules.gd` **57/0** 已挂 runner。
- **P3 AI 快响应+成本控制**：新 `ai_drives / ai_memory / bark_library / prompt_builder / decision_director`；节流全读 `ai_config`（heartbeat/event_cooldown/min_call_interval）；等待期本地 BT 续跑；省钱/标准/狂暴三档；`budget.budget_tokens` 硬闸门→降级本地→恢复；四层提示词+`budget_chars` 控长；persona 默认卡+系统层注入隔离；非法输出丢弃计数不改动作；记忆接 `RulesMemory`；bark 降级台词+HUD 状态块；`_selftest_m5b_agent.gd` **165/0**。
- **runner**：12 步 → **16 步**（⑬DATA ⑭P2 ⑮AGENT ⑯RULES），原判定行/白名单未改。

## 2. 接口字段（跨方需要知道的）
- **存档 v3 顶层**：`difficulty: "easy"|"normal"|"hard"`；`memory: {schema:1, short_ring[], ledger{favor,grudge,notable[]}, mid_summaries[], long_term{persona_core,highlights[]}, persona_card_id}`。
- **SaveSystem**：`set/peek/consume/clear_pending_difficulty()`；静态 `normalize_difficulty_id / default_difficulty / default_memory / sanitize_memory / upgrade_dict_to_v3`。
- **CompanionManager**：`to_memory_dict() / apply_memory(d) / get_ai_status() / set_budget_mode(m) / get_budget_mode() / set_local_only(on) / is_local_only() / set_persona_card(id) / get_persona_card_id() / get_decision_director()`。
- **ByokBridge**：`get_budget_limit()`（`budget.budget_tokens`，`configure({"budget_tokens":N})` 显式覆盖优先；`get_config().budget_tokens` 仍是 provider 原值 0）、`get_budget_degrade_on_exceed()`。
- **main / menu**：`main.get_difficulty()/set_difficulty(id)/get_difficulty_profile()`；`main_menu.get_selected_difficulty()/set_selected_difficulty(id)/get_difficulty_ids()`。
- **HUD**：`show_companion_bark(text, dur := 2.5)`、`update_ai_status(status)`。

## 3. 实测数字 + 日志（只取实跑）
- **全量 16 步** `RUN_ACCEPTANCE: PASS`：`logs\acceptance_20261219_204836.log`（stderr：`logs\godot_stderr_20261219_204836.log`，未过滤 ERROR/WARNING 0 条）。**1926 断言 / 0 失败** = 256+378+47+23+32+34+149+80+73+109+235+118+170+165+57。
- **导出 + 冒烟**：`build\ashland.exe` 125,087,984 B（20:51:14，SHA256 `4E9A11EE…D22895B2`）；`--headless --quit-after 90` **exit 0 / stderr 0 行**（`logs\smoke_20261219_2051_*.log`）。
- **P0 单跑**：`logs\m5b_p0_bridge_selftest_20261219_200909.log`（235/0；预热握手 tries=1 attempts=1 62ms；normal chat 同步 2ms、信号 28ms 到达）。
- **P3**：`logs\m5b_p3_agent_selftest_20261219_204430.log`（165/0）：等待期采样 7 次、本地动作日志 1→8；节流拒绝 2；预算 60/60 拒 `budget_exceeded`→降级→恢复；非法输出 schema_fail 1 / invalid_json 1 均不覆盖动作；往返 **55 ms**；usage total 120（80/40，requests 2 / success 2 / failed 0）。

## 4. 遗留 / 需要拍板的点
| 项 | 状态 | 需要谁 |
|---|---|---|
| 怪物→玩家难度**双乘**口径（`monster_damage_mult` 再 `damage_taken_mult`：hard ×1.56 / easy ×0.56 / normal 1.0） | 已按此实现，一行可改 | **策划确认** |
| `ai_config.budget.modes.berserk` 无 `summary` 键（字段清单表格有） | validator 兼容（可缺省），未改数据 | **策划决定是否补** |
| 真实 Key / 真实网络延迟（方舟、DeepSeek、Ollama） | **待实测**（全程 mock） | 用户提供 Key 后 |
| HUD 省钱/标准/狂暴、纯本地、人设切换按钮 | 只做了文本状态块+方法，按钮未接 | 下一轮/可接设置页 |
| `ai_config.mode` 仍 `local`；多槽位/联机/Claude 原生 | 未做（不在本轮范围） | — |

## 5. 对策划 / 美术的影响
- **策划**：`src\data\{difficulty,memory,persona,bark_library,art_brief}.json`、`src\scripts\rules\**`、`contracts\**`、`docs\m5b_*` 规划文档**只读未改**；`rules` 只被调用（normal 与旧数值逐位一致，`_selftest_rules` 57/0 保持）。
- **美术**：`art\final`、manifest、美术断言、`src\assets` junction 未触碰；`art_brief.json` 的 visual 列（main_color/silhouette/sprite_path 仍为 null）不被任何断言要求非空，回填后无需改代码；`acceptance_m3_art` 47/0 不变。
- **沟通/流程内容**只写在本文件，没进游戏代码/数据文件。