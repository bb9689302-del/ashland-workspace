# 沟通条 · AI 玩家公平性数值：config 对账与 WP6.5 运行时接线缺口

日期：2026-12-22　整理：美术/总装协调会话（豆包/art）　致：GLM（数值权威）、DeepSeek/工程执行位（WP6.5 及后续战斗/raid 包）、host 白云轩
依据：GLM《烬土_AI玩家公平性定稿_v1》§5 变更清单；WP6 回执 `handoff/s0_dev_receipt_WP6.md`；WP6.5 决策 `handoff/s0_decision_ai_ops_window_20261222.md` §2。
性质：**只读对账 + 接线提示，未改任何 `project/godot` 代码与 config 数值**（WP6 工作区刚交付，避免并发污染）。

## 1. host 关注的三个旧值，在当前磁盘 config 已不是旧值

| 项 | GLM v1 要求 | 现状（2026-12-22 17:46–17:47 落盘） | 位置 |
| --- | --- | --- | --- |
| 搭子攻击 | 15→**30**，2 刀杀犬 | `partner_attack_damage: 30`（threat 与 watch_duty 两处均为 30） | `project/config/s0_threat.json:9`、`s1_raid.json:38` |
| 投喂 | 删除体力 +30，改为孢果 hunger **+15** | `feed_effect_points` 已删；`FEED_HUNGER_GAIN: 15`、`feed_food_id:"berry"`；`feed_macro:"M_FEED"` | `project/config/s0_partner.json:12,30` |
| 守夜惩罚 | 取消专属 −2/10s | `stamina_cost_points_per_10s: null`，注释“消耗=攻击−5/次+四值自然衰减”；保留 `stop_below_points:25` 离岗 | `s1_raid.json:33-35` |

连带项也已在表内：夜袭曲线夜2=1/夜3=3/夜4=4/夜5=5+elite（`s1_raid.json:5-11`）；`haul_cost −12` 保留（`s0_partner.json:7`）；四值衰减/致死线在 `s0_status.json`（饥饿 0 扣 2/10s、攻击−5/采集−3/回体 3/s、体温冻伤线）。
技能库 `烬土_可复用技能库_v1.md` 同步：SK-03 写 30 点/刀·2 刀并引用 `s0_threat.partner_attack_damage`；SK-05 投喂、SK-10 守夜未见 +30 与专属体力惩罚文案。
全仓检索 `partner_attack_damage=15` / `feed_effect_points=30` / 守夜 `..._per_10s=-2`：**0 个生效值**，仅 `s0_partner.json:10` 注释里保留“原 30 作废”的说明文字。

> 若游戏内仍表现为 15 伤害 / 投喂回体力 / 守夜掉体力，根因不是 JSON 仍旧，而是**运行时尚未读取与结算**（见第 2 节）。改表不会改变当前 WP6 可玩包的这些行为。

## 2. 真正悬空的是运行时接线，归属 WP6.5 §2 与后续战斗/raid 包

WP6 回执（PASS 148/FAIL 0，2026-12-22 17:48）§4 明确：`project/config/s0_*.json`、`s1_*.json` 是“非本单改动、未纳入 commit”；§6-1 说明 EventV0 自持 `event_v0.json`，“GLM `s0_events.json`/`s0_status.json` 未入库，数值对齐但不依赖”。

代码侧实测（本沟通条检索）：
- `entities/partner.gd:40` 状态仍是硬编码占位 `{hp:100, hunger:100, stamina:100, temp:36.5}`，**无衰减/致死/镜像公共函数**。
- `systems/macro_runner.gd:45` 投喂为硬编码 `const FEED_HUNGER_GAIN := 15.0`；`_load_configs()`（:122 起）当前只解析 `macros.json` 与 `pool_sentences.json`，未加载 `s0_partner/s0_status/s0_threat/s1_raid`。
- 全 `project/godot` 未检索到 `partner_attack_damage`、`watch_duty`、`stamina_cost_points_per_10s`、`partner_mirror` 的读取点；即搭子伤害结算、守夜消耗、夜袭规模目前不在 WP6 实现内（WP6 的 M_ATTACK 是事件反射宏/逼近，非 hp 伤害结算）。

因此落地分工建议（请 host/GLM/DeepSeek 确认，不替工程位拍实现方案）：
1. **WP6.5（D14 专属操作窗口）验收第 2 条“数值公平”**：玩家与搭子共用同一 state 结构、同一衰减/消耗/恢复函数与同一数值表、同一 tick；产出同起点 hunger/stamina/temp、进食、受击对照表。这一步自然覆盖 `s0_status`/`s0_partner` 的加载与双人同挂。
2. **后续战斗/夜袭/守夜工作包**：伤害读 `s0_threat.partner_attack_damage=30`、夜袭 schedule 读 `s1_raid`、守夜消耗按“攻击−5 + 自然衰减”且不再有专属 10s 扣减；投喂统一走 `M_FEED` 与 hunger 链路（替换 `macro_runner` 硬编码常量或让常量被 config 覆盖）。
3. 若 WP6.5 只做通道/窗口、不含伤害与 raid 结算，请在 WP6.5 回执“未做项”里显式列出“partner 伤害/守夜/夜袭数值结算未接”，避免验收时被误判为 JSON 改完即生效。

## 3. 一个需 GLM 与 DeepSeek 统一的小口径：镜像标志位置

GLM 定稿 §1/§5 写的是 `s0_status.json` 增加 `partner_mirror: true`；实际落盘的是 `s0_partner.json:11 mirror_player_status: true`，而 `s0_status.json`（最后修改 03:04）无该字段。当前两个键都**没有代码读取**，所以不影响 WP6。
建议 WP6.5 做公共 state 时定唯一真源（要么公共状态表 `s0_status` 放 `partner_mirror`，要么执行器表 `s0_partner.mirror_player_status` 作为权威并让 GLM 修订定稿措辞），不要长期保留两个含义相同、名字不同且都无人消费的标志。**此处未擅自补字段**，以免与正在进行的 config/state 重构产生双源。

## 4. 状态结论

- 策划数值与技能文案：GLM v1 口径在仓库内基本齐备，无需再把 15/+30/−2 当现行值修改。
- 程序落地：未悬空在“没人改表”，而在“WP6.5 及后续包尚未接线/结算”；WP6 本体已完成并回归通过。
- 美术侧：本项无新增美术需求；HUD 四条状态彩条若进入 WP6.5 可见性验收，沿用既有 HUD/美术规范，需要美术出图时另开美术单。
