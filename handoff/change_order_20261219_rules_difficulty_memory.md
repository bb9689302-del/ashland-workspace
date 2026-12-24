# 变更单 · 难度三档 + 轻量记忆（策划 → 程序）

> 提出：策划·阿策｜2026-12-19｜依据：host 分工令 + 会内存档字段裁决
> 隔离约定：策划只写 `src/scripts/rules/`、`src/data/{difficulty,memory}.json`、`src/tools/_selftest_rules*.gd`；本单涉及的公共文件（Config/SaveSystem/project.godot/主场景）由 dev 代改，全量验收 PASS 才合入。

## 1. 策划已交付（本批，可直接读）
| 件 | 路径 | 说明 |
| --- | --- | --- |
| 难度配置 | `src/data/difficulty.json` | schema_version=1；default=normal；easy/normal/hard 三套倍率（6 键：drain/damage_taken/monster_damage/stamina_cost/health_regen/stamina_regen）；normal 全 1.0 |
| 记忆配置 | `src/data/memory.json` | short_ring=20 / mid_threshold=50 / budget_chars=6000 / keep_forever / local_template 日切模板 / ledger_events 五事件增减 |
| 规则模块 | `src/scripts/rules/rules_difficulty.gd`（class_name RulesDifficulty） | normalize(id)→合法 id 或 normal；profile(profiles,id)→补全 6 键；validate(profiles)→错误列表（供 Config 校验器复用） |
| | `rules_damage.gd`（RulesDamage） | attack_damage(base,melee_mult,is_crit,crit_mult)→round 整数；crit_chance；damage_taken(amount,taken_mult,diff)；monster_damage(base,diff) |
| | `rules_status.gd`（RulesStatus） | drain_per_sec / stamina_cost / stamina_regen_per_sec / stamina_cap / health_regen_per_sec / starving_dps，全部纯函数、入参含 diff |
| | `rules_memory.gd`（RulesMemory） | default_memory / push_short / apply_ledger / day_summary（本地模板）/ compress / export_memory / clear_memory，无 IO |
| 自测 | `src/tools/_selftest_rules.gd` | 实测 **PASS 57 / FAIL 0**（2026-12-19，godot --headless --script）；normal 档与 M1/M2 已验收数值逐位一致 |

## 2. 请 dev 代改（公共文件，按会内承诺）
1. **Config**：`difficulty.json`/`memory.json` 加入加载（可惰性）；`get_difficulty_profile() -> Dictionary`（读当前存档 difficulty，缺省 normal，经 RulesDifficulty.profile 补全）；校验器复用 `RulesDifficulty.validate` + memory.json 范围校验（short_ring≥1、mid_threshold≥1、budget_chars>0）。
2. **SaveSystem**：`SAVE_VERSION 2→3`；存档顶层新增 `difficulty: String ∈ {easy,normal,hard}`（缺省/非法→normal）与 `memory: Dictionary`（结构=RulesMemory.default_memory()，schema:1）；v1/v2 旧档加载自动补默认；memory 读写只经 SaveSystem（rules/ 无 IO，红线不变）。
3. **接线（公式迁移，断言只升不删）**：`player_status.gd` 的 drain/体力/回血/饿渴掉血、`combat.gd` 的 get_attack_damage、怪物对玩家伤害处，改调 rules/ 纯函数并传入 `Config.get_difficulty_profile()`；normal 档结果必须与现行 M2 断言逐位一致（_selftest_rules.gd 已按现行数值锚定）。
4. **难度 UI**：开局/设置页三档单选（dev 建 UI，样式按 contracts/ui_layout.md）；切档即时生效于后续结算。
5. **记忆接线**：companion 事件→RulesMemory.push_short/apply_ledger；日切→day_summary 入 mid_summaries；心跳前 compress；导出/清空按钮接 export_memory/clear_memory（UI 归 dev）。
6. **验收**：把 `_selftest_rules.gd` 挂为 run_acceptance 第 13 步（输出格式已对齐 `== RULES selftest 结束：PASS（PASS n / FAIL 0）==`）。

## 3. 验收方法（下游第一眼）
- `godot --headless --path src --script res://tools/_selftest_rules.gd` → PASS 57/FAIL 0；
- 12 步全量验收基线不降（接线后 normal 档 M2 断言仍全绿）；
- 旧档（v1/v2）加载后 difficulty=normal、memory=默认结构，不崩不丢档。

## 4. 边界
- 天赋成长数值沿用 `talent.json`（M2 已验收 12 天赋），本单不重复落表；
- 难度倍率初值（easy 0.7/0.8/1.3/1.2、hard 1.3/1.2/0.8）为策划首版，host 试玩后可调，调值只改 difficulty.json 不改公式；
- 记忆"不忘记"红线：persona_core/ledger/highlights 永不压缩丢弃（RulesMemory.compress 已锚定断言）。