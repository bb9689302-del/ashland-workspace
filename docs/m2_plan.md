# 《烬土》Ashland — M2 里程碑计划（会饿会病会死，怪会追会打 + AI 穿插 MVP 步骤 2）

- 版本：v1（2026-12-19，夜间自主执行轮）｜上游文档：`docs/requirements_v1.1.md` §6/§7/§8/§9/§10/§13/§14/§16–18、§M2 验收
- 基线：M1 已交付（自动验收 249 断言全 PASS、美术换皮 v2、`build/ashland.exe`）。
- 原则：**不改 M1 已验证的接口契约**（信号只追加、`PlayerController` 意图键只追加、`Crafting.can_craft/craft` 位置参数向后兼容、`SaveSystem` 路径不变、`Savant` 类名/方法保留）；M1 的 `acceptance_m1.gd` 只做「合理扩展」（数据计数、存档版本号、集成段暂停刷怪），M1 逻辑断言 0 放宽；新增 `tools/acceptance_m2.gd` 覆盖 §M2 硬验收。

---

## 1. 范围（In / Out）

### 1.1 In（本轮必须做）

| 模块 | 内容 |
|---|---|
| **M2a 生存压力** | 五条状态真实消耗（饱食 10/min、口渴 14.3/min、精力 5/min、体力动作消耗）；不吃饭/不喝水归零掉血；生命恢复条件与速率；**体力↔饱食三档联动**（≥60% 正常 / 30–60% 恢复减半消耗 +20% / <30% 上限压到 50%、跑不动、采集建造变慢）；体力归零停手强制走路；精力只靠睡眠恢复、归零强制睡眠；睡眠恢复：庇护所（床+墙/门围合）100%、野外 50%；三种负面状态：流血（持续掉血，绷带）/ 中毒（持续掉血+体力恢复减半，解毒药或自然到期）/ 生病（夜里无遮蔽着凉 或 熬夜精力长期低位 → 体力上限↓、睡眠恢复↓、采集效率↓，吃药或庇护所内睡一觉）；食物/水壶/药品使用（Q）；新资源点（草药丛/果丛/粗铁矿点/水源点）；烤生肉（篝火旁配方） |
| **M2b 战斗成长死亡** | 5 种怪物（夜行小兽/荒原野犬/毒囊虫/重甲巨兽/污染区掠食者）：固定刷新点、锁敌→追杀→攻击→脱战返回、毒囊虫远程吐毒、夜怪明显变多、营地内不刷怪、清空后不立刻补满（重生计时）；玩家近战攻击（左键，武器伤害/耐久/暴击/受击闪白+击退+跳字+怪物血条）；怪物掉落（掉落包裹，E 拾取）；击杀→经验→升级（1→10 级）→天赋点；12 项天赋 × 3 级 + 重置天赋按钮 + 天赋面板（T 键）；**死亡与复活**：死亡 5 秒不能动 + 死亡界面、当前级经验 -20%、背包 30% 原料掉原地（可拾回）、工具/武器/防具/兽甲保留、最近睡过的床或出生点复活、复活后生命/口渴/饱食 50% |
| **M2c AI 步骤 2** | ① 结构化世界状态包（JSON：玩家/队友状态、附近实体、环境事件、背包、可见资源、威胁列表；事件驱动 + 定频快照）；② 动作白名单 + JSON Schema 文件（`data/action_schema.json`）+ 校验器（非法丢弃→重试→回退）；③ 本地行为树 AI 队友 1 个（"阿禾"）：跟随/采集/战斗/撤退/拾取，走同一 `PlayerController` 意图接口 + 动作接口，不得直改状态/存档；开关 G、姿态 Y；headless 可测；不接任何真实 API |
| **数据驱动** | 全部新数值进 `data/*.json`（`status/item/recipe/world/monster/talent/ai_config/action_schema`），`Config.load_all()` 校验 |
| **存档 v2** | schema version 1→2：新增 status/debuffs/progression（等级/经验/天赋点/天赋）/last_slept_bed/monsters 刷新点状态/companion 简况；**v1 旧档自动迁移**（新字段填默认，不丢 M1 数据） |
| **视觉** | 延续 v2 体系（手绘墨线 + 木框羊皮纸 + 霞鹜文楷）；新增图标/怪物/资源/地块/debuff/天赋图标全部用 Pillow 程序绘制（不退回纯色方块）；HUD 加经验条/等级/天赋点提示/debuff 图标+倒计时；天赋面板、死亡界面同风格 |
| **验收交付** | `tools/run_acceptance.ps1` 依次跑 `acceptance_m1.gd` + `acceptance_m2.gd` 全 PASS；`--headless --import` 0 报错；新截图 `docs/screenshots_m2/`（≥6 张）逐张 Read 自检；`docs/m2_acceptance_report.md`；导出 `build\ashland.exe` |

### 1.2 Out（不做，属后续里程碑）

- 净化装置、纯能结晶用途、怪物攻击建筑/建筑耐久破坏、石墙/拒马、储物箱真实存储（M3）。
- 弓/箭远程武器（需投射物系统，M3）；兽甲衣/护甲装备栏（M3；兽甲作为物品保留在包里，不参与死亡掉落）。
- 正式地图扩容（保持 M1 的 64×64 手绘占位图；新增危险区/污染边缘为图上固定区域，见 §2.1）。
- BYOK/真实 API 调用、记忆层、人设卡入口、Token 面板、安全沙箱完整版（AI 步骤 3–4，M3）；本轮只做"本地可玩离线降级伙伴 + 状态包 + 动作 Schema 校验"。
- 局域网联机（M4）、音效/动画帧、采集/建造动画、飞行器/剧情等（M5+）。

---

## 2. 裁定（清单没写死、本轮补齐的口径；全部落进 `data/*.json`）

> 数值同时写入配置文件；本表为口径来源。`status.json.m2` / `talent.json` / `monster.json` / `ai_config.json` 字段名与数值一致。

### 2.1 世界与区域（`world.json`）

| 项 | 裁定 |
|---|---|
| 地图 | 保持 64×64 格 × 64px（M1 口径不变） |
| 区域 | 安全营地 (32,32) r=6（不刷怪）；4 片森林（资源区，M1 原样）；**新增 危险区** centers `[[32,9],[9,32]]` r=6（`tile_danger.png`，毒囊虫 + 重甲巨兽）；**新增 污染边缘** center `[58,58]` r=5（`tile_pollution.png`，夜间污染区掠食者）；其余草地 |
| 新资源点 | **草药丛** `herb_plant`（yield 草药 2–3，2.5s，林地/资源区随机 14 处）；**果丛** `berry_bush`（果实 2–3，2.5s，8 处）；**粗铁矿点** `iron_ore`（粗铁 1–2，8.0s，需镐才高效，散落矿点 8 处）；**水源点** `spring` 2 处固定点 `(24,36)`、`(40,27)`（`kind:"water_source"`，按 E 灌满水壶，不枯竭） |
| 新建筑 | 无（仍 6 种）。`has_campfire_near(pos)` 默认半径 **3 格=192px**（篝火取暖/可烤制范围） |

### 2.2 五条状态（`status.json`）

| 项 | 裁定（`status.json.m2` 对应键） |
|---|---|
| 饱食消耗 | 10/min（M1 原值）；天赋每级 ×0.85 |
| 口渴消耗 | 14.3/min（M1 原值）；天赋每级 ×0.85 |
| 精力消耗 | 清醒时 5/min（M1 原值），只在未死亡/未睡眠时消耗 |
| **不吃饭掉血** | 饱食 = 0 时 `starving_health_dps = 1.0` /s（约 100s 流干一条命） |
| **口渴归零后果** | 口渴 = 0 时 `dehydrated_health_dps = 1.0` /s；与饥饿掉血可叠加 |
| **生命恢复条件与速率** | 仅在：未死亡 且 `距上次受伤(怪物/环境伤害) ≥ health_regen_delay_sec = 8.0s` 且 饱食 ≥ 60 且 口渴 ≥ 30 且 无流血/中毒 → 生命 +`health_regen_per_sec = 0.5` /s；饱食/口渴不足或负面状态期间不回血 |
| **体力上限** | 基础 100 + 天赋 `+20/级`；饱食 < 30% 时 **×0.5**；生病时 **×0.7**（可叠乘），当前体力超上限立即压到上限 |
| **体力消耗（基准，`stamina_costs`）** | 跑步 6.0/s；攻击 4.0/次；采集 3.0/s；建造 5.0/次；制作 3.0/次（烤制 2.0/次） |
| **饱食三档联动（`thresholds`）** | 饱食 ≥60%：体力恢复 ×1.0、行动消耗 ×1.0、可跑；30–60%：体力恢复 **×0.5**、行动消耗 **×1.2**、可跑；<30%：**体力上限 ×0.5、禁止跑步（强制走路）、采集速度 ×0.6（变慢）、建造/制作/攻击体力消耗 ×1.2**；体力恢复 0（<30% 时） |
| 体力恢复 | 未在消耗体力的动作中（距上次耗体 ≥ 0.3s）时：`stamina_regen_per_sec = 8.0` /s × 饱食档位系数；中毒时额外 ×0.5；<30% 饱食时为 0；睡眠/强制睡眠后回满 |
| 体力归零 | 正在跑步/采集/攻击/建造/制作立即中断：跑步降为走路；采集 `hold_interact` 返回 false 停手；攻击/建造/制作 拒绝并 toast「体力不足」；等体力 > 0 恢复 |
| 精力恢复 | 只靠睡眠（普通床睡眠或强制睡眠）；吃东西/吃药不补精力；白天不自然回复 |
| **精力归零强制睡眠** | 精力 ≤ 0 → 进入强制睡眠 `forced_sleep_seconds = 30.0` 秒（现实秒，物理帧计时）：期间输入全封（零意图、速度 0）、显示提示；结束后按当时位置结算：在庇护所内精力回 100%，否则回 50%（`max` 的 50%）；不跳天（`GameTime` 不变）；醒后发信号 + toast |
| **睡眠恢复比例** | 床睡眠（按 E）：`in_shelter ? 1.0 : 0.5` → 精力 = 上限 × 比例；强制睡眠同口径（`shelter_sleep_ratio=1.0`、`wild_sleep_ratio=0.5`） |
| **庇护所判定** | 「有床，且床所在格四周被墙/门围合，且玩家在该床 3 格（192px）内」：从床所在格出发对 4 邻格做洪泛，**墙（wall_wood）与门（door_wood）都算围合阻挡**；若洪泛触到地图边界或连通格数 > `shelter_max_cells = 400` → 判为露天；否则围合成立 = 在庇护所内。床不存在 / 距离床 > 3 格 → 不在庇护所（睡觉时以所交互的床判定） |
| 睡眠其他 | 床睡眠仍 `GameTime.skip_to_morning()`（M1 行为）；若在庇护所内睡觉 → 驱散「生病」；体力回满；强制睡眠不驱散生病（除非所在位置是庇护所内，同"在庇护所内睡一觉"口径：是 → 驱散） |
| **生病触发条件（`cold` / `overtime`）** | ① 着凉：夜晚（phase=night）且 不在庇护所内 且 不在篝火 3 格内 → `cold_exposure += 1.0`/s，累计达 `chill_seconds_to_sick = 20.0` → 生病并清零累计；在庇护所/篝火旁时累计按 2.0/s 衰减；② 熬夜：精力 < 20 时 `overtime_exposure += 1.0`/s，达 `overtime_seconds_to_sick = 60.0` → 生病；精力 ≥ 20 时累计 2.0/s 衰减 |
| **负面状态效应（`debuffs`）** | **流血 bleed**：持续 `12.0s`，`dot_per_sec = 1.5`，绷带解除、自然到期解除；**中毒 poison**：持续 `20.0s`，`dot_per_sec = 1.0`，**体力恢复 ×0.5**，解毒药解除、自然到期；**生病 sick**：持续 `240.0s`，**体力上限 ×0.7、睡眠恢复精力 ×0.7、采集速度 ×0.8**，药解除 / 庇护所内睡一觉解除 / 到期解除。负面状态自然到期与解除都发 `debuff_changed(name,false)` |
| 天赋「负面状态持续时间 -30%/级」 | 所有 debuff 施加时 `duration × (1 − 0.30×等级)`（最低 1.0s） |
| 死亡期间 | 死亡时清空强制睡眠状态；不再结算消耗 |

### 2.3 物品 / 配方 / 使用效果（`item.json` / `recipe.json`）

**新增物品**（`ITEM_TYPES` 扩为 `material / tool / weapon / consumable / building`）：

| id | 名称 | 类型 | 关键字段 |
|---|---|---|---|
| herb | 草药 | material | — |
| raw_iron | 粗铁 | material | — |
| beast_armor | 兽甲 | material | `keep_on_death: true`（不参与死亡掉落；防具类材料） |
| pure_crystal | 纯能结晶 | material | — |
| venom_sac | 毒囊 | material | 毒囊虫掉落的解毒材料 |
| berry | 果实 | consumable | use_effect: `{hunger:+12, thirst:+4}` |
| raw_meat | 生肉 | consumable | use_effect: `{hunger:+18, poison_chance:0.35}`（吃生肉 35% 概率中毒） |
| cooked_meat | 熟肉 | consumable | use_effect: `{hunger:+35}`（篝火烤熟，安全） |
| bandage | 绷带 | consumable | use_effect: `{cure:["bleed"], health:+8}` |
| antidote | 解毒药 | consumable | use_effect: `{cure:["poison"]}` |
| medicine | 药 | consumable | use_effect: `{cure:["sick"], health:+15}` |
| waterskin | 水壶 | consumable | `charges_max:3`（`use_effect:{thirst:+30}`；按 Q 喝 1 份、消耗 1 点份数；空壶保留） |
| stone_pickaxe | 石镐 | tool | tool_type `pickaxe`，gather_mult 2.5，durability 60 |
| torch | 火把 | tool | tool_type null，gather_mult 1.0，durability 120；**快捷栏选中时玩家挂 PointLight2D 照亮**（暖光 3.2 格） |
| spear_wood | 木矛 | weapon | damage 12，attack_cooldown 0.50，durability 40，reach 84 |
| spear_stone | 石矛 | weapon | damage 18，attack_cooldown 0.55，durability 50，reach 88 |
| iron_knife | 粗铁刀 | weapon | damage 26，attack_cooldown 0.40，durability 25，reach 76（攻高耐久低） |

空手伤害 `unarmed_damage = 6`（`status.json.m2.combat`）；暴击基础 `crit_base_chance = 0.05`、暴击倍率 `crit_mult = 1.5`。

**配方（`recipe.json`，共 15 条）**：M1 原 5 条不动；新增 10 条：
- `stone_pickaxe` 石镐 = `stick×1 + stone×3`（无需工作台）
- `waterskin` 水壶（空）= `fiber×2 + wood×1`
- `bandage` 绷带 = `fiber×2 + herb×1`
- `antidote` 解毒药 = `herb×1 + waterskin×1`，`waterskin_charges: 1`（无需工作台；"水"由水壶份数承载，合成扣水壶 1 份水）
- `medicine` 药 = `herb×2 + waterskin×1`，`waterskin_charges: 1`，**`needs_workbench: true`**（任务建议口径：草药×2 + 水×1，需工作台）
- `spear_wood` 木矛 = `stick×2 + fiber×2`
- `spear_stone` 石矛 = `stick×2 + stone×2 + fiber×2`
- `iron_knife` 粗铁刀 = `stick×1 + raw_iron×2`，`needs_workbench: true`
- `torch` 火把 = `stick×1 + fiber×1`
- `cook_meat` 烤肉 = `raw_meat×1 → cooked_meat×1`，**`needs_campfire: true`**（需站在篝火 3 格内；制作面板里显示「需要篝火」）

新增字段：`needs_campfire`(bool, 默认 false)、`waterskin_charges`(int, 默认 0)、`craft_seconds`(float, 缺省取 `recipe.json.default_craft_seconds = 0.8`；`cook_meat = 1.6`)。`Crafting.can_craft(recipe, inv, near_workbench, near_campfire := false)` / `craft(...)` 追加可选参数，旧的 3 参调用不变。

**水壶**：`waterskin` 物品实例带 `charges`（0..3）字段；空壶（charges=0）可由配方产出；对水源点按 E → charges=3（TOAST「水壶灌满了」）；按 Q 使用 → charges-1、口渴 +30；再对水源按 E 可重复灌满。`ItemInstance` 新增 `charges: int = -1`（非水壶为 -1），存档读写兼容（缺省 -1）。

**「原始材料」定义（死亡掉落 30% 用）**：`type == "material"` 且 `keep_on_death != true` → wood/stone/fiber/plank/stick/herb/raw_iron/venom_sac/pure_crystal；**不掉**：兽甲（keep_on_death）、所有工具/武器/消耗品/建筑物品。每格掉落 `floor(count × 0.30)`（≥1 才掉），生成 1 个掉落包裹在原地。

**使用道具**：新输入动作 `use_item`（**Q**）= 使用当前快捷栏选中物品；`Player.use_selected_item()` 走 `PlayerStatus.apply_item_effect(item)`；`consumable` 或带 `use_effect` 的物品才可用；否则 toast「这个物品不能直接使用」。

### 2.4 怪物（`monster.json`）与战斗

| id | 名 | HP | 伤害 | 冷却 | 攻距 | 锁敌格 | 脱战格 | 速度/追速 | 特性 | 经验 | 掉落 | 刷新点 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| night_critter | 夜行小兽 | 30 | 5 | 1.1s | 44 | 6 | 10 | 120/165 | 近战群聚 | 8 | 生肉×1、纤维 0–1 | 营地外环 8 处（**仅夜**） |
| wasteland_dog | 荒原野犬 | 45 | 8 | 1.2s | 46 | 8 | 12 | 110/190 | 近战 | 12 | 生肉×1、纤维 1–2 | 4 处（昼+夜）+ 6 处（**仅夜**） |
| poison_sac_bug | 毒囊虫 | 60 | 6 | 2.0s | 150 | 7 | 11 | 90/110 | **远程**吐毒液：保持 90–170px，命中 100% **中毒** | 18 | 毒囊×1、草药×1 | 2 处（昼+夜，危险区） |
| armored_beast | 重甲巨兽 | 160 | 18 | 2.0s | 60 | 8 | 8 | 55/65 | 慢、血厚、追不远，命中 100% **流血** | 60 | 兽甲×1–2 | 2 处（昼+夜，危险区固定点） |
| pollution_predator | 污染区掠食者 | 220 | 22 | 1.3s | 56 | 10 | 15 | 150/230 | 快、血厚，命中 100% **流血** | 90 | 兽甲×1、纯能结晶×1 | 3 处（**仅夜**，污染边缘） |

- **刷新规则**：固定刷新点（`monster.json.spawns[]`，每项 `{id,type,cell,phases}`）；`phases` 含 `"day"` → 昼+夜都激活，仅 `["night"]` → 只夜里激活。**白天 9 只（狗 4+虫 2+兽 2 → 8，按表合计 8+? 以配置为准），夜晚 ≥ 25 只（≥2.5×）**→ 夜怪明显变多。
- 营地半径 6 格内不设刷新点；刷新点全部校验在可玩区（远离边界 ≥2 格）与营地外。
- 怪物被击杀后该刷新点进入重生计时 `respawn_seconds`（45–150s，仅在该相位激活时计时）；**不会立刻补满**；相位切换只激活/停用对应槽位（停用槽位上的怪移除，死亡计时保留在存档）。
- **状态机**：`idle`（刷新点附近小范围游荡）→ `chase`（玩家/队友进入锁敌格 & 存活）→ `attack`（进入攻距，冷却到点出伤害；远程怪在 `keep_distance_max` 内开火、距离 < `keep_distance_min` 后退）→ `return`（玩家死亡或 玩家距刷新点 > 脱战格 → 返回刷新点并回满血、清仇恨）；`dead`。
- 目标选择：距离最近的在世 `player` 或 `companion`（组 `player`/`companion`）且存活、在锁敌半径内。
- **玩家攻击**：`attack` 意图（左键）在无交互目标时触发近战：冷却 = 手持武器 `attack_cooldown`（空手 0.5s）；命中判定 = 朝向前方 `reach` 半径内、夹角 ≤ 100°（`dot(facing, dir) ≥ -0.17`）的最近 1 只怪；伤害 = (`weapon.damage` 或 `unarmed_damage`) × (1+0.15×近战天赋级) × 暴击(1.5，概率 5%+10%×级)；扣怪物 HP、**闪白 0.12s + 击退 18px + 飘字（伤害/暴击）**；武器每次命中耐久 -1，归零报废（toast「XX 用坏了」并清槽）；每次挥击耗体力 `attack`（4.0×倍率）；体力 ≤ 0 无法攻击。
- **怪物攻击**：对目标调用 `PlayerStatus.take_damage(dmg, "monster:<type>", effect, chance)`；受击方受伤系数 `damage_taken_mult`（天赋 -10%/级）在 `take_damage` 内生效。
- **掉落**：击杀 → 按 `drops` 掷骰生成 `LootDrop`（掉落包裹，Area2D，group `interactable`，layer=LAYER_RESOURCES，不挡路）在怪物死亡位置；按 E 拾取（背包满则剩余留在包裹里）。同时 `Progression.add_xp(xp)`。

### 2.5 成长与天赋（`talent.json`）

- **等级上限 10**；`xp_to_next`（1→10 级，9 段）：`[40, 70, 110, 160, 220, 300, 400, 520, 660]`（升到下一级所需；10 级封顶，经验恒 0，不再获得天赋点）。每升 1 级 `+1` 天赋点（共 9 点）；`xp` 溢出结转，可连升。
- **12 项天赋 × 每项 1–3 级**（每级 1 点），数值 = 每级叠加（即 Lv3 = 3×）。`talent.json` 存 `lines[].talents[]`：`{id, name, desc, effect_key, per_level, max_level:3, icon}`；效果计算：**加算类**（`stamina_max_add` / `health_max_add` / `crit_chance_add`）= `base + per_level×lv`；**乘算增益**（`melee_damage_mult` / `gather_speed_mult` / `durability_mult` / `craft_speed_mult`）= `1 + per_level×lv`；**乘算减益**（`hunger_drain_mult` / `thirst_drain_mult` / `debuff_duration_mult` / `damage_taken_mult` / `build_cost_mult`）= `max(0, 1 − per_level×lv)`：

| 线 | id | 名称 | 每级效果 | effect_key |
|---|---|---|---|---|
| 生存 | hunger_save | 饥饿消耗 | 饱食消耗 −15%/级 | hunger_drain_mult (per 0.15) |
| 生存 | thirst_save | 口渴消耗 | 口渴消耗 −15%/级 | thirst_drain_mult (0.15) |
| 生存 | stamina_max | 体力上限 | 体力上限 +20/级 | stamina_max_add (20) |
| 生存 | debuff_resist | 负面状态抵抗 | 负面状态持续时间 −30%/级 | debuff_duration_mult (0.30) |
| 战斗 | health_max | 生命上限 | 生命上限 +20/级 | health_max_add (20) |
| 战斗 | melee_power | 近战伤害 | 近战伤害 +15%/级 | melee_damage_mult (0.15) |
| 战斗 | damage_resist | 受到伤害 | 受到伤害 −10%/级 | damage_taken_mult (0.10) |
| 战斗 | crit | 暴击率 | 暴击率 +10%/级 | crit_chance_add (0.10) |
| 工艺 | gather_speed | 采集速度 | 采集速度 +20%/级（耗时 ÷(1+0.2×lv)） | gather_speed_mult (0.20) |
| 工艺 | build_save | 建造材料 | 建造材料 −10%/级 | build_cost_mult (0.10) |
| 工艺 | gear_durability | 装备耐久 | 装备耐久上限 +25%/级 | durability_mult (0.25) |
| 工艺 | craft_speed | 制作速度 | 制作速度 +30%/级（耗时 ÷(1+0.3×lv)） | craft_speed_mult (0.30) |

- **建造材料折扣口径**：逐项 `effective = max(1, floor(base × (1 − 0.10×lv)))`（因单项数量只有 2–4，向下取整使低阶条目实际降幅 >10%，属可接受口径，便于直观看到省料）；拆除返还按**实际折后成本** `floor(effective × refund_ratio)`。
- **装备耐久**：工具/武器/火把的 `max_durability()` = `round(base × (1 + 0.25×lv))`；新建实例的初始耐久取该值（M1 老档已存在的物品保留原耐久数值）。
- **制作速度**：制作面板改为**定时制作**：点击配方 → 进度 `craft_seconds / (1 + 0.30×lv)` 秒（按钮显示「制作中…」），完成后调 `Crafting.craft` 扣料出货；制作开始即校验体力（不足则拒绝）。`Crafting.craft/craft_recipe` 静态逻辑仍即时（M1 测试/脚本不变）。
- **重置天赋**：天赋面板「重置天赋」→ 清空全部天赋等级，天赋点恢复为 `level−1`（已用点数全部退回）；发 `talents_reset`。
- **天赋界面入口**：**T 键**开关天赋面板（Esc 关闭；打开时 `ui_blocking_input=true`，与背包一致）。HUD 左上角显示等级 + 经验条 + 可用天赋点时提示「T 天赋」。

### 2.6 死亡与复活（`status.json.m2.death`）

- 生命 ≤ 0 → `dead=true`：立即冻结操作（零意图/速度 0），弹出**死亡界面**（`DeathUI`），`ui_blocking_input=true`，`death_lock_seconds = 5.0` 秒倒计时（物理帧计），倒计时结束前「复活」按钮禁用、按键无效。
- 死亡瞬间结算（只结算一次）：
  1. **当前等级进度经验 −20%**：`xp = floor(xp × 0.80)`（不跨级回退、不扣天赋点）；
  2. **背包 30% 原始材料**（§2.3 定义）`floor(count×0.30)` 掉在原地（死亡坐标）生成 1 个掉落包裹，可回去按 E 拾回；工具/武器/防具/兽甲/食物/药品/建筑物品全部保留；
  3. 记录损失明细 `death_loss_info` 供死亡界面显示（经验损失值、掉落清单）。
- **复活**：倒计时结束后点击「复活」（或按 R/Enter）→ 复活点：**最近一次成功睡觉的床**（仍在世界中、距记录坐标 ≤48px）→ 复活在床旁（床坐标 + (0, 24)）；没有床/床被拆 → 出生点；`PlayerStatus.reset_after_respawn()`：生命 = 50% 上限、口渴 = 50、饱食 = 50、清空 debuffs/暴露累计/强制睡眠、体力回满、`dead=false`、`last_damage_time` 重置；精力不变；发 `player_revived` + toast；主场景 `Main.respawn_player()` 为唯一入口（AI/UI 不直接改 status）。
- 死亡期间 `GameTime` 继续走（不暂停世界）；`死亡界面` 上「死亡」期间怪物不再以死者为目标。

### 2.7 AI 步骤 2（`data/ai_config.json` + `data/action_schema.json`）

- **状态包**（`WorldStateBuilder.build_snapshot()`）顶层字段：
  `schema_version=1, packet_type("snapshot"|"events"), seq, t(unix 秒), game_time{day,phase,elapsed,time_left}, players[{id,pos,hp,max_hp,hunger,thirst,stamina,energy,level,xp,debuffs[],selected_item,in_shelter}], companions[{id,name,pos,hp,state,stance,action,enabled}], nearby_entities[{id,kind,name,pos,distance}], environment_events[{seq,t,type,data}], inventory{slots[{slot,id,count}],selected_hotbar}, visible_resources[{id,resource,name,pos,distance,depleted}], threats[{id,type,name,pos,distance,hp,damage,aggro}], tasks[]`。
  节奏：**定频快照** `snapshot_interval_sec = 1.0`（真实秒）；**事件驱动**：EventBus 事件（phase_changed/building_placed/building_removed/monster_killed/monster_aggro/player_damaged/player_died/player_revived/level_up/debuff_changed/xp_changed/slept）进入环形事件缓冲（`max_events=32`），事件包每 `event_flush_interval_sec = 0.25`s 或达 `max_events` 立即发；公开 `last_snapshot`、`packets_log`、`get_latest_snapshot()`。
- **动作白名单**（`ai_config.whitelist`，与 `action_schema.json.action.enum` 一致）：
  `move, follow, attack, defend, gather, pickup, eat, use_item, build, retreat, wander, idle, talk, refuse, request_confirm`（玩法同权、含拒绝/自作主张口吻的 `talk/refuse`；不支持的动作如 `set_hp`、`save_game`、`exec` 一律非法）。
- **动作 JSON Schema**（`data/action_schema.json`，draft-07 子集）：`{type:"object", required:["action","params"], additionalProperties:false, properties:{action:{type:"string",enum:[...whitelist]}, params:{type:"object", maxProperties:6, properties:{target_id:string, target_kind:enum[...], position:{type:array,items:number,minItems:2,maxItems:2}, item_id:string, build_id:string, stance:enum[auto,follow,gather,attack,retreat], message:string(maxLength 80), reason:string(maxLength 80), confirm:boolean}}, reason:string(maxLength 60), speech:string(maxLength 80)}`。
- **校验器** `ActionValidator`（`scripts/ai/action_validator.gd`）：自实现 JSON Schema 子集校验（支持 `type/properties/required/additionalProperties/enum/items/minItems/maxItems/minimum/maximum/minLength/maxLength/pattern/maxProperties`）+ 白名单检查；返回 `{ok:bool, errors:[String]}`。**非法丢弃 → 重试 → 回退**：`AIDirector.submit_action(raw, ctx)` 校验不过 → 记日志、丢弃、按 `max_retries=2` 重试（本地模式重新决策）→ 仍失败回退 `{"action":"idle","params":{}}`；第二层 `AIActionExecutor` 做语义校验（目标不存在/超距/动作当前不可用 → 拒绝）。任何非法动作不改变任何游戏状态。
- **本地行为树 AI 队友「阿禾」**（1 个；默认关闭，**G 键**开关；**Y 键**切换姿态：自动→跟随→采集→战斗→撤退；`ai_config.companion`）：实体是第 2 个 `Player` 实例（同场景同物理同意图接口；`_ready` 后移出 `player` 组、加入 `companion` 组，禁用其 Camera2D 并改色调），驾驶其的 `CompanionAgent extends PlayerController`：
  - 每 `think_interval_sec = 0.2` 决策一次：读最新状态包 → 行为树（Selector/Sequence/Condition/Action，`scripts/ai/bt.gd`）→ 产出动作 dict → `ActionValidator` + 语义校验 → 合法才写 `current_action`；每物理帧把 `current_action` 映射成 `poll_intent` 的意图字典（move/run/attack/interact/use_item）。
  - 行为树优先级（自动姿态）：自身/玩家死亡 → idle；自身生命 < 30% → **retreat**（远离威胁并跑向玩家）；威胁列表有怪进入 `attack_radius_px=300` → **attack**（最近威胁）；附近有掉落包裹 → **pickup**；玩家距离 > `follow_distance_px=140`（>1.5× 时跑步）→ **follow**；附近有可见资源（非枯竭，≤`gather_radius_px=260`）且玩家在附近 → **gather**；否则 follow/idle。低血且包里有熟肉/绷带 → **eat**。
  - 权限：只能通过 `Player` 的公开意图/方法（移动、攻击、交互、`use_selected_item`）行动，**不得直接改 `PlayerStatus`/`Inventory` 内部字段、不得读写存档**。
  - 队友死亡：血量 ≤ 0 → 倒地隐藏，20s 后在玩家附近以 50% 血量重生（`companion_respawn_seconds: 20.0`）。
  - 队友存档：存 `enabled / pos / stance / hp`（简况）；读档恢复开关与位置。

### 2.8 存档 v2（`scripts/autoload/save_system.gd`，路径仍 `user://save_v1.json`）

```json
{
  "version": 2,
  "saved_at": "...",
  "time": {"phase": "...", "elapsed": 0.0, "day": 1},
  "player": {
    "pos": [x, y],
    "inventory": {"slots": [...], "selected_hotbar": 0},   // 物品槽新增可选 "charges"
    "status": {"stats": {...5}, "debuffs": {"poison": 12.3}, "cold_exposure": 0, "overtime_exposure": 0, "forced_sleep": false},
    "last_slept_bed": [x, y] | null
  },
  "buildings": [...],
  "progression": {"level": 1, "xp": 0, "talent_points": 0, "talents": {"crit": 1}},
  "monsters": {"spawns": {"<spawn_id>": {"alive": true, "hp": 45, "respawn": 0.0}}},
  "companion": {"enabled": false, "pos": [x, y], "hp": 100, "stance": "auto"}
}
```
- **v1 迁移**：`version == 1` 且 `time/player/buildings` 合法 → 接受并按默认值补齐新节（status 初始 100、progression Lv1、monsters 空=全刷新、companion 关）；`version` 非 1/2 或缺必需字段/坏 JSON → 拒绝（`load_game()` 返回 false + push_warning，以新开局继续，与 M1 行为一致）。缺新节但 `version==2` → 容错默认。
- 保存仍为原子写 `.tmp → rename`；`get_save_path()` / `has_save()` / `delete_save()` 不变。

---

## 3. 接口契约（新增 / 改动一览）

### 3.1 常量（`scripts/core/constants.gd`）

新增：`LAYER_MONSTERS=32`、`MASK_MONSTER=LAYER_WORLD|LAYER_BUILDINGS|LAYER_PLAYER(11)`、`GROUP_COMPANION="companion"`、`GROUP_MONSTERS="monsters"`、`GROUP_LOOT="loot_drops"`、`GROUP_MONSTER_MANAGER="monster_manager"`、`SAVE_VERSION=2`、`SAVE_VERSION_M1=1`、`TEX paths`（火把光等）。既有常量不改名/不改值。

### 3.2 EventBus（只追加）

```gdscript
signal stats_changed                       # PlayerStatus 任意数值/上限变化
signal debuff_changed(name: String, active: bool)
signal player_damaged(amount: float, source: String)
signal player_died
signal player_revived(respawn_pos: Vector2)
signal forced_sleep_started(duration: float)
signal forced_sleep_ended(ratio: float)
signal xp_changed(level: int, xp: int, xp_next: int)
signal level_up(level: int, talent_points: int)
signal talent_changed(talent_id: String, level: int)
signal talents_reset
signal monster_killed(monster_type: String, xp: int, pos: Vector2)
signal monster_aggro(monster_type: String)
signal ai_action_issued(action: Dictionary, ok: bool, note: String)
signal companion_toggled(active: bool)
signal companion_stance_changed(stance: String)
```

新增全局标志（普通变量）：`ui_blocking_input` 保持（多面板时由各面板自己维护，关闭时仅在无其它面板打开时置 false — 各面板用 `EventBus.set_ui_blocked(name, bool)`? 简化：保持单个 bool，同一时刻只开一个面板：InventoryUI 关闭时才置 false；TalentUI 打开时若背包开着先关（或直接各管各：TalentUI 只在 `visible` 时置 true，关闭时若 inventory_ui 不可见才置 false）。实现见 UI。）

### 3.3 新增 autoload：`Progression`（`scripts/autoload/progression.gd`）

```gdscript
var level: int = 1
var xp: int = 0
var talent_points: int = 0
var talents: Dictionary = {}          # talent_id -> 等级(1..3)

func add_xp(amount: int) -> Dictionary        # {"levels_gained": int, "level": int}; 处理连升/封顶
func lose_xp_ratio(ratio: float) -> int       # 当前级进度经验 ×(1-ratio) 向下取整，返回损失值（死亡用；不改等级/点数）
func spend_talent(talent_id: String) -> bool  # 有点数且 lv<3 → 扣 1 点 +1 级；发信号
func reset_talents() -> void                  # 清空天赋，talent_points = level - 1
func get_talent_level(talent_id: String) -> int
func effect(key: String) -> float             # 按 talent.json 的 op 汇总：mult→(1±per*lv) / add→per*lv；无则返回中性值(1.0 或 0.0)
func xp_to_next(cur_level: int = -1) -> int   # 到下一级所需；10 级返回 0
func get_talent_def(talent_id: String) -> Dictionary
func get_talent_defs() -> Array               # 扁平行列表（带 line 信息）
func get_spent_points() -> int
func get_save_state() -> Dictionary
func apply_save_state(d: Dictionary) -> void  # 容错
func reset_all() -> void                      # 新开局/测试用
```
`effect` 汇总规则：每个 effect_key 由该天赋 `per_level` 决定：`hunger_drain_mult / thirst_drain_mult / debuff_duration_mult / damage_taken_mult / build_cost_mult` → `max(0.0, 1.0 - per_level×lv)`；`melee_damage_mult / gather_speed_mult / durability_mult / craft_speed_mult` → `1.0 + per_level×lv`；`stamina_max_add / health_max_add / crit_chance_add` → `per_level×lv`（无对应天赋时 add 类返回 0.0，mult 类返回 1.0）。

### 3.4 `PlayerStatus`（`scripts/player/player_status.gd`，`class_name PlayerStatus extends Node`）

- 挂在 `Player/Status`（`Player._ready` 自动补建：`if get_node_or_null("Status")==null → new PlayerStatus() name="Status" add_child`）；`Player.status: PlayerStatus` getter。
- 字段：`stats{health,hunger,thirst,stamina,energy}`（float，0..max）、`debuffs{name: remaining_sec}`、`forced_sleep: bool`、`dead: bool`、`cold_exposure`、`overtime_exposure`、`last_damage_time_ms`。
- 方法（完整签名见文件头注释，S1 交付）：
  `get_stat(key)->float`、`get_max(key)->float`、`get_ratio(key)->float`、`set_stat(key,v)`、`add_stat(key,delta)`、`get_debuffs_snapshot()->Dictionary`、`has_debuff(name)->bool`、`get_debuff_time(name)->float`、`apply_debuff(name, duration:=-1.0)->bool`、`cure_debuff(name)->bool`、`take_damage(amount, source:="", effect:="", effect_chance:=1.0)->float`、`heal(amount)->void`、`apply_item_effect(item: ItemInstance)->Dictionary`（返回 `{ok, consumed:int, message:String, mutated:bool}`；consume 数由 Player 扣：普通物品扣 1 个，水壶扣 1 份 charges）、`consume_stamina(amount)->bool`（够则扣并返回 true；扣后为 0 可接受；不够返回 false 且不扣）、`regen_stamina_tick(delta)`、`get_stamina_regen_rate()->float`、`get_action_cost_mult()->float`、`get_stamina_cap_applied()`（内部）、`can_run()->bool`、`is_starving()->bool`、`is_in_shelter()->bool`（玩家自身位置 + 最近床 ≤ 3 格 + 床围合）、`is_near_campfire()->bool`、`start_forced_sleep(duration:=-1.0)->void`、`finish_bed_sleep(in_shelter: bool)->Dictionary`（返回 `{ratio, cured_sick}`）、`reset_after_respawn()->void`、`reset_to_initial()->void`、`advance_for_test(seconds: float)->void`（测试用：以 0.25s 步长推进 `_step`，含强制睡眠倒计时）、静态 `is_bed_sheltered(bed: Node2D)->bool`（洪泛围合判定，基于 group `buildings` 的 grid_aligned 建筑与 cell）。
- 信号：`stats_changed`、`debuff_changed(name, active)`、`died`、`forced_sleep_started(duration)`、`forced_sleep_ended(ratio)`、`damaged(amount, source)`；同时镜像发到 `EventBus` 同名/对应信号（`stats_changed`/`debuff_changed`/`player_damaged`/`player_died`/`forced_sleep_started`/`forced_sleep_ended`）。
- `_physics_process(delta)` 调 `_step(delta)`；`dead` 或父级暂停? 不依赖 GameTime.start_paused（测试方便）；`forced_sleep` 期间只推进睡眠倒计时。
- 与 Player 的分工：**Player** 每帧把移动状态喂给 status（`status.notify_running(delta)`/`status.notify_action_stamina(...)` 或 Player 直接调 `status.consume_stamina`），Player 负责 `use_selected_item()` 的库存扣减与 UI toast。

### 3.5 战斗模块（`scripts/combat/combat.gd`，S2）

```gdscript
class_name Combat
static func player_try_attack(player: Node, delta: float) -> bool   # 冷却/体力/命中/扣耐久/暴击/击退/飘字；返回是否挥击
static func get_weapon_def(player: Node) -> Dictionary               # 手持武器 def 或 {}
static func get_attack_damage(player: Node, is_crit: bool) -> float
static func roll_crit() -> bool                                      # randf() < 0.05 + 0.10*lv
```
`Player._physics_process`：若 `attack` 意图 && 无有效交互目标（`interaction_target` 无效或超距）&& `Combat.player_try_attack(self, delta)` 调用顺序；若交互目标有效则维持 M1 的「按住采集」。

### 3.6 怪物（S2）

- `scripts/monsters/monster.gd`：`class_name Monster extends CharacterBody2D`；`setup(type_id: String, spawn_id: String, spawn_pos: Vector2)`；字段 `monster_id/type_id/spawn_id/hp/max_hp/state/target`；`take_hit(amount, crit, from_pos, kind:="melee")->void`（扣血/闪白/击退/飘字/死亡→掉落+经验+通知 manager）；`get_hp_ratio()`；组 `monsters`、layer `LAYER_MONSTERS`、mask `MASK_MONSTER`；`_physics_process` 状态机（依赖 `GameTime`、`Config.monster_config`、`Progression`、`get_tree().get_nodes_in_group("player"/"companion")`）。
- `scripts/monsters/monster_manager.gd`：`class_name MonsterManager extends Node2D`（main 添加为子节点名 `Monsters`，组 `monster_manager`）：`setup_spawns()`, `set_spawning_enabled(bool)`（M1 回归测试用）/`is_spawning_enabled()`, `get_monsters()->Array`, `get_active_count()->int`, `spawn_at(type_id, pos, spawn_id:="debug")->Monster`（测试/调试用，非刷新点）, `to_save_dict()/from_save_dict(d)`, `on_monster_died(m)`, 跟随 `phase_changed` 激活/停用槽位 & `_physics_process` 推进重生计时；`get_day_spawn_count()/get_night_spawn_count()`（配置统计，验收用）。
- `scripts/world/loot_drop.gd`：`class_name LootDrop extends Area2D`；`setup(items: Array)`（`[{id,count,durability?}]`），`spawn_drop(items, pos)` 辅助（挂到 World/Entities）；`get_interaction_prompt() -> "按 E 拾取遗留物资"`、`can_hold_interact()->false`、`hold_interact()->false`、`on_interact(actor)` 拾取；`items` 清空后 `queue_free`；group `interactable`、layer `LAYER_RESOURCES`、mask 0、`monitoring=false`、`monitorable=true`；碰撞 `CircleShape2D(22)`。`InteractionArea` 追加检测 `get_overlapping_areas()`（我改）。
- 注意：`Player._ready` 的交互信号改为只接自己的 `InteractionArea.target_changed`（`InteractionArea` 追加本地信号 `target_changed(target)`，同时继续发 `EventBus.interaction_target_changed` 保持 M1 契约）。

### 3.7 新增输入动作（`project.godot`）

`use_item` = Q(81)；`toggle_talent` = T(84)；`toggle_companion` = G(71)；`cycle_stance` = Y(89)。`PlayerController`/`Player` 意图新增 `KEY_USE_ITEM="use_item"`（`normalize_intent` 追加该键，旧键不变）。

### 3.8 Main 公开方法（集成后）

`main.monsters: MonsterManager`、`main.world_state: WorldStateBuilder`、`main.companion_manager: CompanionManager`、`main.talent_ui`、`main.death_ui`；
`main.respawn_player() -> bool`、`main.get_respawn_point() -> Vector2`、`main.can_respawn_now() -> bool`、`main.get_death_loss_info() -> Dictionary`、`main.last_slept_bed: Variant(Vector2|null)`。

---

## 4. 任务拆分与文件所有权

| 波次 | 任务 | 负责 | 文件（独占写入） |
|---|---|---|---|
| 0 | 计划 + 数据 + Config 校验 + Constants + EventBus + `progression.gd` + project.godot（输入/autoload） | 主线 | `docs/m2_plan.md`、`data/*.json`、`scripts/autoload/config.gd`、`scripts/autoload/event_bus.gd`、`scripts/autoload/progression.gd`、`scripts/core/constants.gd`、`project.godot` |
| 0 | 新美术 Pillow 生成器 + import | 子 Agent（美术） | `tools/gen_m2_art.py`、`assets/art/*`（新文件） |
| 1 | **S1 生存系统** | 子 Agent | `scripts/player/player_status.gd`(新)、`scripts/world/resource_node.gd`、`scripts/crafting/crafting.gd`、`scripts/items/item_instance.gd`（charges / max_durability 天赋倍率） |
| 1 | **S2 战斗/怪物/掉落** | 子 Agent | `scripts/combat/combat.gd`(新)、`scripts/monsters/monster.gd`(新)、`scripts/monsters/monster_manager.gd`(新)、`scripts/world/loot_drop.gd`(新) |
| 1 | **S3 AI 步骤 2** | 子 Agent | `scripts/ai/action_validator.gd`、`world_state_builder.gd`、`bt.gd`、`companion_agent.gd`、`companion_manager.gd`（新）、`tools/_selftest_ai.gd`（新） |
| 2 | **S4 UI** | 子 Agent | `scripts/ui/hud.gd`、`scripts/ui/talent_ui.gd`(新)+`scenes/ui/talent_ui.tscn`、`scripts/ui/death_ui.gd`(新)+tscn、`scripts/ui/crafting_ui.gd`、`scripts/ui/build_ui.gd` |
| 2 | 集成 | 主线 | `scripts/player/player.gd`、`scripts/player/interaction_area.gd`、`scripts/main.gd`、`scripts/autoload/save_system.gd`、`scripts/building/building_manager.gd`、`scripts/building/build_mode.gd` |
| 3 | 验收 / 截图 / 报告 / 导出 | 主线（可拆子 Agent 写 acceptance_m2 草稿） | `tools/acceptance_m1.gd`(合理扩展)、`tools/acceptance_m2.gd`(新)、`tools/run_acceptance.ps1`、`tools/capture_screenshots_m2.gd`、`docs/m2_acceptance_report.md`、`docs/screenshots_m2/*`、`build/ashland.exe` |

---

## 5. 验收清单

### 5.1 §M2 硬验收（`tools/acceptance_m2.gd` 必须覆盖，全 PASS）

1. **不吃饭会掉血**：饱食耗尽 → 饱食=0 持续 → 生命按 `starving_health_dps` 下降（同时验证口渴=0 掉血、健康恢复条件：饱食≥60 且 8s 未受伤时生命回升）。
2. **被毒囊虫打会中毒**：毒囊虫对玩家造成伤害后 `has_debuff("poison")`，体力恢复减半、持续掉血；解毒药解除；自然到期解除。
3. **吃生肉可能中毒**：`raw_meat` 使用 → 有概率（35%）中毒、饥饿 +18；`cooked_meat` 不中毒、饥饿 +35。
4. **夜里没有庇护所会着凉生病**：夜晚、野外、远离篝火 → 累计暴露达阈值 → `sick`；在「床+墙/门围合」庇护所内 或 篝火 3 格内 不累计；生病使体力上限 ×0.7、庇护所睡一觉/吃药解除。
5. **精力耗尽会强制睡眠**：精力归零 → `forced_sleep=true`、输入被冻结（AI 意图驱动位移 = 0）、持续 `forced_sleep_seconds` 后自动醒来并按庇护所/野外恢复 100%/50%。
6. **体力与饱食度三档联动**：≥60 / 30–60 / <30 三档下体力恢复速率、行动消耗倍率、体力上限（×0.5）、能否跑步（<30 强制走路）分别验证；体力归零停手；体力 0 时采集/攻击/建造被拒。
7. **庇护所睡眠 100% / 野外 50%**：空地上床 + 睡觉 → 精力 50%；用墙（含木门）围合床 → `is_in_shelter()`、`is_bed_sheltered(bed)` 为真 → 睡觉精力 100% 且驱散生病；拆掉一段墙 → 恢复为露天。
8. **怪物锁敌/追杀/脱战返回 + 夜怪明显变多**：怪物对进入锁敌半径的玩家 `state=chase`、追近并攻击（玩家生命下降）；玩家跑出脱战格 → `state=return` 回刷新点并回满；白天激活数 vs 夜晚激活数 ≥ 2.5×（且夜间 ≥25）；营地半径内无刷新点；击杀后不立刻重生。
9. **击杀→经验→升级→天赋点→效果可见**：击杀怪物 → `xp` 增加 → 达阈值升级（连升/封顶 10 级）→ `talent_points` +1 → `spend_talent` → 12 项天赋逐项验证 `Progression.effect()` 数值（含生命上限、体力上限、近战伤害倍率、暴击率、受伤减免、采集耗时、建造折后成本、耐久上限、制作耗时、消耗速率、负面状态时长）；重置天赋 → 点数全退；效果落到实际对象（例：点 `health_max` 后 `status.get_max("health")==120`；点 `gather_speed` 后 `effective_gather_seconds` 缩短 1/1.2；点 `build_save` 后墙成本 2→1；点 `gear_durability` 后新造石斧耐久 75）。
10. **死亡与复活**：生命归零 → 5 秒内不能操作（位移 0、ui_blocking_input=true、死亡界面可见）、当前级经验 -20%、背包 30% 原料掉落原地（掉落包裹含正确数量，非原料/兽甲/工具武器保留）、倒计时后可复活 → 最近睡过的床旁（无床 → 出生点）、复活后生命/口渴/饱食 = 50%、掉落的包裹可拾回。
11. **负面状态**：流血（怪物带流血击中 → 持续掉血 → 绷带解除）；中毒（同上）；生病（同上）；倒计时随时间递减、到期自动解除；天赋「负面状态抵抗」缩短时长；HUD debuff 图标/倒计时节点反映状态。
12. **存档 v2**：保存后 version==2，含 progression/status/monsters/companion/last_slept_bed；往返恢复（等级/经验/天赋/状态值/debuff/死亡过/床记录/怪物刷新点）；**v1 旧档迁移**：手写 version=1 存档（M1 格式）→ `load_game()` 成功、玩家/背包/建筑/时间恢复且新字段为默认；坏档/版本 999 → 拒绝。
13. **数据驱动**：`Config.load_all()` true、errors 0；坏数据失败；新怪物/天赋/配方引用校验（坏引用报错）。
14. **AI 步骤 2（headless）**：状态包含全部要求字段（players/companions/nearby_entities/environment_events/inventory/visible_resources/threats/tasks）且定频快照（≥1/s）+ 事件驱动（发 `phase_changed`/`monster_killed` 等后事件包出现对应事件）；`ActionValidator` 校验合法/非法（未知动作 `set_hp`、缺 params、多余字段、类型错、超长 message、不在白名单）→ 非法丢弃；`AIDirector` 重试/回退 `idle`；白名单 15 项与 schema enum 一致；队友：G 开关生成 1 个（组 `companion`、不占 `player` 组、无 Camera2D 激活）、跟随（玩家远离 → 队友靠近到 follow_distance 内）、战斗（生成怪物 → 队友攻击 → 怪物掉血）、采集（无威胁时靠近灌木 → 采得 fiber 入队友背包）、撤退（低血/高威胁 → 远离怪物）、姿态 Y 切换、`ai_action_issued` 日志只含 schema 校验通过的动作；队友不直接改玩家状态/存档（校验代码路径 & 存档文件 mtime）。

### 5.2 M1 回归（保持通过或合理扩展）

- `tools/acceptance_m1.gd` 249 条仍全 PASS，仅做以下**合理扩展**（每一项都在报告里列明）：
  - 数据计数断言改为 M2 后的真实值（items/recipes/resources 数量；或按 `Config` 表长度断言且打印明细）。
  - 存档 `version==1` → `version == Constants.SAVE_VERSION(2)`；`saved.has("time"/"player"/"buildings")` 保留并追加新节存在断言。
  - `_section_integration` 开头 `main.monsters.set_spawning_enabled(false)`（排除新增怪物对 M1 既有时序断言的干扰；M2 的怪物行为由 acceptance_m2 覆盖）。
  - 坏数据准备写入全部 M2 必需文件。
- `_selftest_t1.gd` 的计数断言同步；`_selftest_t6.gd` 的 `version==1` 断言同步为 `Constants.SAVE_VERSION`。
- `tools/run_acceptance.ps1`：Step 2 跑 `acceptance_m1.gd`（判定 `== ACCEPTANCE M1: ALL PASS`）→ Step 3 跑 `acceptance_m2.gd`（判定 `== ACCEPTANCE M2: ALL PASS`），错误门同 M1；输出含 `RUN_ACCEPTANCE: PASS`。

### 5.3 交付物

- `docs/m2_acceptance_report.md`（结论总览表、固定命令真实输出、§M2 硬验收逐条对应、M1 回归结果、数据字段说明、缺陷修复记录、遗留问题、交付物索引）。
- `docs/screenshots_m2/`（1280×720，≥6 张，逐张 Read 自检）：`01_survival_hud.png`（白天 HUD 带真实状态/经验条/debuff）、`02_talent_panel.png`（天赋面板，已加点）、`03_combat_night.png`（夜晚战斗：怪物/血条/跳字/火光）、`04_death_ui.png`（死亡界面损失说明+复活倒计时）、`05_companion_ai.png`（AI 队友跟随/采集）、`06_crafting_m2.png`（制作面板含新配方/需篝火/需工作台）。
- `--headless --import` 0 报错；`build\ashland.exe` 重新导出（embed_pck）并 headless 冒烟；`README.md` 更新（新键位 Q/T/G/Y、M2 内容口径、AI 步骤 2 说明、截图路径）。
- 清理所有临时探针/裁图；`tools/` 只留验收/自测/生成器/截图脚本。

---

## 6. 风险与对策

| 风险 | 对策 |
|---|---|
| M1 集成测试受新怪物/状态消耗干扰 | acceptance_m1 集成段暂停刷怪；状态消耗速率在 ~60s 内不足以触发死亡（饥饿 10/min）；如出现偶发，可在集成段给玩家 `status.reset_to_initial()`（不改断言） |
| 多 Agent 改同一文件冲突 | 按 §4 文件所有权独占；Player/Main/SaveSystem 由主线统一改；子 Agent 不改列表外文件 |
| 子 Agent 无法跑整套集成 | 各自提供 headless 单测/探针；主线集成后统一跑两套验收并修问题 |
| GDScript 4.8 坑 | `:=` 推断 Variant 报错要显式类型；`--script` 模式不裸写 autoload 名（用 `_al(name)` 或 `root.get_node`）；`Rect2.has_point` 半开；lambda 捕获不回写；`TextureRect` 用 `EXPAND_IGNORE_SIZE` |
| 数值口径不一致 | 本文件 §2 为唯一口径；子 Agent 只从 `Config` 读，不写死数字（除明确的引擎常量） |