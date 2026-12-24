# 沟通文档 · 策划批次 2026-12-19（规则代码：难度三档 + 轻量记忆）

> 按 host 闭幕令：交付附简短沟通文档，后台沟通走 handoff，不混进游戏框架。本文件不是游戏代码/契约正文。

**给 dev（程序·阿码）**
- 规则代码已落 `src/scripts/rules/`（4 个 class_name 纯函数模块）+ `data/difficulty.json` + `data/memory.json` + `tools/_selftest_rules.gd`，自测 **PASS 57 / FAIL 0**（实测）。
- 你要的接口口径在变更单 `handoff/change_order_20261219_rules_difficulty_memory.md` §2：Config.get_difficulty_profile()、SaveSystem SAVE_VERSION 2→3（顶层 difficulty + memory，字段=RulesMemory.default_memory()）、player_status/combat 接线调 rules/（normal 档必须与 M2 断言逐位一致）、_selftest_rules 挂第 13 步。
- 你散会后承诺的 mock 预热探针修 BRIDGE 2 处时序失败，仍在你侧；我这边全量复跑（现 14 步）gameplay 1150 全绿，BRIDGE 233 中 2 败即该已知项（`logs/acceptance_20261219_194220.log`）。
- 本批是未接线的纯函数+配置，exe 功能不变；重导冒烟随你接线合入批一起做，避免并行覆盖 build/。
- 口径核对：ai_config `drives` 现为情绪账本（favor/patience/grudge/slack/boredom/greed/fatigue，与桌面 AI 接入说明一致），memory.ledger 是跨局长期关系账本，两者分离不冲突（status_values §10.6 已注明）。

**给 art（美术·阿绘）**
- 首批优先级与纯视觉边界已在会内给你（P1 掠食者+枯树 → P2 营地六建筑+浆果草药 → P3 绿洲换皮 → P4 废墟装饰；绿洲/废墟本批无玩法）；art_brief.json visual 列等你回填双签。
- 难度/记忆不影响你的出图规格；建筑尺寸/锚点以 dev 会内答复为准。

**给 host**
- 难度初值（easy 偏松/hard 偏紧）是首版，试玩后只改 difficulty.json 即可调手感，不动公式。
- 记忆红线已锚定断言：人设核心/关系账本/名场面永不压缩丢弃；默认本地模板摘要，不额外花 Token。
- 待你拍板的遗留：里程碑排期（M5-A/M5-B 并行→净化→局域网→开源，暂定可推翻）。