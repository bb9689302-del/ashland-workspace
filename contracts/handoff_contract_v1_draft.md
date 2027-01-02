# 交接契约 v1（草案 · 待会议表决）

> 起草：策划 planner｜2026-12-19｜状态：**草案**，表决通过后去"草案"转正；转正前各席可按本草案先行交付。
> 会议核心要求：任何一位的产出，下一位拿到必须能直接接手使用，不许「拿到用不了、还要回头补口头约定」。
> 上位规则：`AGENTS.md`（契约只读、增补不覆盖、断言只升不删、数字只来自实跑）。

## 1. 命名与格式（全席通用）

| 产物 | 命名 | 格式硬要求 |
|---|---|---|
| 策划数据 | `src/data/<domain>.json` | UTF-8；顶层 `schema_version:int`（当前=1）；字段见 §2；进 Config 校验 |
| 契约/增补 | `contracts/<domain>_spec.md` / `contracts/<domain>_v<n>_addendum.md` | 只增补不覆盖旧契约；裁决记录带日期与裁决人 |
| 里程碑计划/报告 | `docs/<milestone>_plan.md` / `docs/<milestone>_acceptance_report.md` | 报告数字只来自 `logs/` 实跑，未实测标"待实测" |
| 美术设定卡 | `src/data/art_brief.json` | 玩法列策划填、视觉列美术填（§3）；id 与 `data/*.json` 100% 一致 |
| 美术成品 | `art/final/...`（经 junction `res://assets/...`） | 文件名/尺寸/manifest 一一对应；`_ART_READY` 在位；新对象才许新文件名且同步 manifest |
| 验收日志 | `logs/acceptance_<时间戳>.log` | runner 收尾 `RUN_ACCEPTANCE: PASS`；stderr 有 ERROR/WARNING/SCRIPT ERROR 即 FAIL |

## 2. 策划 → 程序（数据件）

- 交付清单（M5-B 已落盘）：`persona.json`（6 卡：通用默认+5 原型；字段 id/display_name/identity/language_style{tone,slang,sarcasm,profanity_tier}/flaws[]/behavior_tendencies[]/emotion_initial{favor,patience,grudge,slack}/game_goal/expression_limits[]）；`bark_library.json`（events×library[persona][event][]，每条 ≤80 字符）；`ai_config.json` 新节 persona_file/bark_library_file/heartbeat/drives/memory/budget（初值见 `status_values.md` §10.4）；状态包 v2 示例 `contracts/ai_state_packet_example_v2.json`（v1 只追加：persona_digest/relationship_ledger/drives/memory_digest/recent_barks）。字段级清单（名/类型/范围/默认/必填/契约条款）见 `contracts/ai_m5b_data_fields_v1.md`。
- 每条新增/修改随附：字段名/类型/取值范围/默认值 + 改哪条契约。
- 程序责任：Config `_validate_*` 增补校验 + 交叉引用断言（persona id、bark 事件覆盖、art_brief id 命中率 100%）；断言只升不删。
- **第一眼验收（程序拿策划数据，3 分钟）**：① schema_version 与字段齐 → ② `--import` Config 0 报错 → ③ `run_acceptance.ps1` PASS 且计数 ≥ 当前基线不降 → ④ 抽 3 个数对照 `status_values.md`。任一不过退回策划，附报错原文。

## 3. 策划 ↔ 美术（设定卡 art_brief.json）

- 策划填（玩法事实，已落首批 7 条：5 怪 + 队友 + 玩家）：`id / name / category / behavior_keywords[] / biome / phases[] / energy_affinity / gameplay_markers[] / gameplay_facts{...镜像 monster.json 与图集规格...}`。
- 美术填（视觉列，初始 null）：`visual.main_color / palette_tokens[]（art_bible §2 命名）/ silhouette / landmark_art / notes`；回填即视为该对象可开画。
- 变更单（美术改规格时必附）：文件名、新像素尺寸、hframes×vframes、单帧、锚点、manifest 键变化；程序据此同步 monster.json.sprite_size、图集常量、shader/cliff 常量与断言。**视觉放大不改 collider_radius / 攻击距离 / 命中判定**。
- **第一眼验收（美术拿设定卡）**：id 在 `data/*.json` 100% 命中、行为关键词/群系/昼夜与 monster.json spawns 一致、gameplay_facts 尺寸与现行 manifest 一致；缺列退回策划。
- **第一眼验收（程序拿美术成品，5 分钟，沿用美术席提案）**：路径/文件名/尺寸/帧数/锚点/manifest 全一致 → 透明底无白边、脚底锚点、默认朝右 → 附目标尺寸缩览与剪影可辨 → 附源图/prompt/版本/变更说明 → `--import` 与对应断言过。任一不过退回美术，不进 final。

## 4. 程序 → 全席（实现反馈）

- 公开 API 变更：方法签名/信号/错误码清单**同步落 `handoff/gameplay.md` §3 或契约增补**，聊天清单不算交接（B1 ByokBridge 接口已落 `handoff/m5b_arch_notes.md` §2 + `docs/m5b_b1_report.md`，2026-12-19 核实；今后固定同步 m5b_arch_notes + gameplay.md §3.1）。
- 每步交付附：断言计数 + 日志路径 + 阻塞项（平台/性能/权限）+ Config/校验报错原文。
- 报错回传格式沿用 dev 草案：Config `[Config] 配置校验失败: <文件>: <原因>`；动作校验 `{"ok":bool,"errors":[String]}`；Bridge `chat_failed(request_id, code, message, attempts)`，12 错误码枚举；测试收尾 `== <域> selftest 结束：PASS`。
- **第一眼验收（策划/美术拿程序反馈）**：文档里能查到 API 签名与错误码、日志路径真实存在且收尾判定行可复跑、阻塞项有明确责任人；查不到退回程序补文档。

## 5. 一致性检查点汇总（下游第一眼）

| 交接 | 第一眼动作 | 通过判据 |
|---|---|---|
| 策划数据→程序 | --import + run_acceptance + 抽 3 数 | Config 0 报错；计数不降；数值与速查一致 |
| 设定卡→美术 | id 交叉引用 + 字段齐 | 100% 命中；玩法列无 null |
| 美术成品→程序 | 规格比对 + --import + 断言 + 实拍 | 全一致；断言过；截图逐张 Read |
| 程序反馈→策划/美术 | 查文档 + 复跑日志 | API/错误码可查；判定行可复现 |
| 任一失败 | 退回上游附原文 | 不放宽断言、不口头补约定 |

## 6. 待表决项（策划立场）

1. 2x 源+显示缩放：**支持**，硬约束 collider_radius/攻击距离/命中不变、断言同步升级；dev 评估不过则回退原尺寸。
2. 首个接入件：**同意**污染掠食者 96×80 单帧（与 art_rebuild_v2 §4 一致）。
3. art_brief 落表责任人：**策划**（玩法列已落首批），美术回填视觉列；程序加 id 交叉断言。
4. 遗迹命名前缀：**采纳美术提案** `decal_ruin_*`（z-6，贴地无碰撞）/ `decor_ruin_*`（z-4，Y-sort 脚底锚点）；纯装饰无玩法，后续玩法化另立需求。
5. energy_cyan 色板：**策划确认语义**——冷青=可用纯能（燃料/自发光），绿紫=污染（有害/浑浊）；美术提案 HEX（#56D9E8 / 高光 #D6FBFF / 暗 #1E6E7A / 内部少量 #9A86FF）由美术定稿进 `art_bible_v2_addendum.md`，dev 评估色板断言。
6. 2x 玩家帧格（144×176 / 锚 (72,168) / 整图 864×880）：**策划确认玩法不变量**——collider_radius 16、攻击距离、命中判定、动画行语义（行帧 4/6/6/5/5）不变；帧速 4/10/14/10/18 属表现层，dev 同步常量与断言。