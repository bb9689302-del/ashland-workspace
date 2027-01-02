# M5-B 数据件字段清单 v1（策划 → 程序，供 _validate_* 与断言使用）

> 2026-12-19｜策划 planner｜配套文件已落盘：`src/data/persona.json`、`src/data/bark_library.json`、`src/data/art_brief.json`、`src/data/ai_config.json` 新节、`contracts/ai_state_packet_example_v2.json`。
> 口径契约：`ai_m5b_spec.md`（条款号下表引用）。所有数值为**设计初值**，可调；改值走 json + `status_values.md` §10.4 同步。
> 加载策略（采纳 dev 提案）：persona/bark_library **不进 Config.REQUIRED_FILES**，"存在则加载+校验并报错"；art_brief Config 不加载（策划+美术双签件）；ai_config 新节追加、schema_version 保持 1（策划确认，只追加节，无需旧档兼容）。provider 区 B1 三键 retry_backoff_sec=0.5 / retry_backoff_mult=2.0 / retry_backoff_max_sec=4.0 未动。

## 1. persona.json（契约 §4）

顶层：`schema_version:int=1`（必填）；`default_card:string`（必填，须命中 cards[].id，当前 persona_generic）；`profanity_tiers:string[]`（必填，固定 ["文明","损友","疯鱼"]）；`cards:object[]`（必填，≥1）。

cards[] 每项：

| 字段 | 类型 | 范围/约束 | 默认 | 必填 |
|---|---|---|---|---|
| id | string | 非空、全表唯一、`persona_` 前缀 | — | 是 |
| display_name | string | 非空 | — | 是 |
| identity | string | 非空 | — | 是 |
| language_style | object | 含下列 4 键 | — | 是 |
| language_style.tone | string | 非空 | — | 是 |
| language_style.slang | bool | — | — | 是 |
| language_style.sarcasm | number | 0..1 | — | 是 |
| language_style.profanity_tier | string | ∈ profanity_tiers | — | 是 |
| flaws | string[] | 非空数组 | — | 是 |
| behavior_tendencies | string[] | 非空数组 | — | 是 |
| emotion_initial | object | 含 favor/patience/grudge/slack 四键 | — | 是 |
| emotion_initial.* | int | 0..100 | — | 是 |
| game_goal | string | 非空 | — | 是 |
| expression_limits | string[] | 非空数组 | — | 是 |

断言建议：default_card 命中；id 唯一；profanity_tier 合法；emotion_initial 四键 0..100；通用卡 display_name 不得为具名角色（§0.1 防回归）。

## 2. bark_library.json（契约 §11）

顶层：`schema_version:int=1`；`events:string[]`（非空，当前 8：idle/ordered/refused/rescued/betrayed/loot/combat/degrade）；`fallback_persona:string`（须命中 persona.cards[].id）；`library:object`（三层封顶：library → persona_id → event → string[]）。

| 字段 | 类型 | 范围/约束 | 必填 |
|---|---|---|---|
| library.<persona_id> | object | 键须命中 persona.cards[].id | 是 |
| library.<persona_id>.<event> | string[] | 键须 ∈ events；数组 ≥1 | 是 |
| 每条台词 | string | 非空、≤80 字符（与 action_schema talk.message maxLength 一致） | 是 |

断言建议：events 全覆盖（每个人设 × 每个事件都有 ≥1 条）；台词长度 ≤80；fallback 命中；人设 id 交叉 persona.json 100%。

## 3. ai_config.json 新节（契约 §7/§8/§9/§10/§15；初值见 status_values §10.4）

| 字段 | 类型 | 范围 | 默认（设计初值） | 必填 |
|---|---|---|---|---|
| persona_file | string | res:// 路径，存在则校验文件 | res://data/persona.json | 否（缺省=不启用） |
| bark_library_file | string | 同上 | res://data/bark_library.json | 否 |
| heartbeat.interval_sec | number | >0 | 20.0 | 节存在则必填 |
| heartbeat.min_call_interval_sec | number | >0 | 3.0 | 同上 |
| heartbeat.event_cooldown_sec | number | >0 | 8.0 | 同上 |
| drives.initial | object | 7 键 favor/patience/grudge/slack/boredom/greed/fatigue，各 int 0..100 | 50/60/0/30/20/40/10 | 节存在则必填 |
| drives.events | object | 键=事件名（rescued/betrayed/ordered_repeat/idle_long/loot_gained/insulted/player_death），值=object，子键 ∈ drives.initial 七键，值=int（可负），累加后夹取 0..100 | 见 json | 同上 |
| drives.thresholds | object | boredom_high/patience_low/grudge_high/slack_high，int 0..100 | 70/25/60/70 | 同上 |
| drives.mistake_rate_max | number | 0..1 | 0.15 | 同上 |
| memory.short_ring | int | ≥1 | 20 | 节存在则必填 |
| memory.mid_threshold | int | ≥1 | 50 | 同上 |
| memory.budget_chars | int | ≥1 | 6000 | 同上 |
| budget.default_mode | string | ∈ modes 键 | standard | 节存在则必填 |
| budget.modes | object | 键 saver/standard/berserk；值含 heartbeat_interval_sec>0、event_scope ∈ {major,all}、summary ∈ {local_template,llm_optional}；berserk 可含 cooldown_mult ∈ (0,1] | 见 json | 同上 |
| budget.budget_tokens | int | ≥0（0=不限） | 200000 | 同上 |
| budget.degrade_on_exceed | bool | — | true | 同上 |

## 4. art_brief.json（交接契约草案 §3；Config 不加载）

顶层：`schema_version:int=1`；`owner:string="planner"`；`visual_columns_owner:string="art"`；`id_rule:string`；`entries:object[]`。

entries[]：`id`（怪物=monster.json monsters 键；队友=ai_config.companion.id；玩家="player"）、`name`、`category ∈ {monster,companion,player}`、`behavior_keywords:string[]`、`biome:string`、`phases:string[] ⊆ {day,night}`、`energy_affinity:string`、`gameplay_markers:string[]`、`gameplay_facts:object`（镜像 monster.json / 图集规格，策划填）、`visual:object`（美术填：main_color/palette_tokens[]/silhouette/landmark_art/sprite_path/sprite_size/anchor/anchor_type/notes，初始 null）。

断言建议（dev 加）：entries[].id 在对应 json 100% 命中；怪物 gameplay_facts.sprite_size/collider_radius 与 monster.json 一致；phases 与 spawns 一致。双签：策划玩法列 + 美术视觉列回填后视为可开画。

## 5. 状态包 v2 追加字段（契约 §6；示例 contracts/ai_state_packet_example_v2.json）

v1 字段只追加不改名（schema_version 保持 1）。新增顶层：

| 字段 | 类型 | 结构 |
|---|---|---|
| persona_digest | object | card_id/display_name/identity/expression_limits[]（进提示词人设层） |
| relationship_ledger | object | favor:int 0..100 / grudge:int 0..100 / notable:string[]（进记忆层） |
| drives | object | 七键 int 0..100（当前情绪账本快照） |
| memory_digest | string | 中期摘要（进记忆层） |
| recent_barks | string[] | 最近台词（防复读，每条 ≤80） |

注入分区：persona_digest/relationship_ledger/drives/memory_digest 进提示词记忆/人设层；世界状态与玩家聊天仍进不可信数据区（§5.1）。