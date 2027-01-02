# 《烬土》Ashland —— 状态与数值契约（status_values）

> **本文件所有数字以 `src/data/*.json` 为唯一数据源；改数值请直接改 json 并重跑验收（`src\tools\run_acceptance.ps1`）。**
>
> 口径说明：
> - `src/data/*.json` 为数据驱动事实来源；GDScript 只用于补充 json 未定义的运行时逻辑（衰减/恢复公式、阈值判定、回退默认值）。
> - 若脚本与 json 不一致，**以 json 为准**；本文件在「差异/备注」中显式标出。
> - json 中键名语义不明确的字段，照抄键名并标注「语义以 json 键名为准」。
> - 本文不写任何未经核对的推测值；无法确认的项标注「未定义」。
> - 引用路径相对仓库根 `D:\GameDev\project\ashland`。

---

## 1. 五值定义（health / hunger / thirst / stamina / energy）

### 1.1 初值 · 上限 · 每分钟消耗

| 状态键 | 中文标签 | 初值 initial | 上限 max | 每分钟消耗 drain_per_minute | 颜色 | 来源 |
|---|---|---|---|---|---|---|
| health | 生命 | 100 | 100 | 0 | `#e05252` | `src/data/status.json` `stats.health`（第 5 行）；消耗 `drain_per_minute.health`（第 12 行） |
| hunger | 饱食 | 100 | 100 | 10.0 | `#e0a352` | `status.json` `stats.hunger`（第 6 行）；`drain_per_minute.hunger`（第 13 行） |
| thirst | 口渴 | 100 | 100 | 14.3 | `#52a3e0` | `status.json` `stats.thirst`（第 7 行）；`drain_per_minute.thirst`（第 14 行） |
| stamina | 体力 | 100 | 100 | 0 | `#8fd15a` | `status.json` `stats.stamina`（第 8 行）；`drain_per_minute.stamina`（第 15 行） |
| energy | 精力 | 100 | 100 | 5.0 | `#b37fe0` | `status.json` `stats.energy`（第 9 行）；`drain_per_minute.energy`（第 16 行） |

- 状态顺序字段：`order = ["health", "hunger", "thirst", "stamina", "energy"]`（`status.json` 第 3 行）。
- 运行时消耗公式（脚本补充）：每秒扣减 = `drain_per_minute / 60 × delta`；饱食/口渴消耗再乘天赋倍率（hunger_drain_mult / thirst_drain_mult）。来源：`src/scripts/player/player_status.gd` `_step()` 第 622–631 行。

### 1.2 阈值与三档联动（饱食档位）

| 字段 | 数值 | 含义（运行时判定） | 来源 |
|---|---|---|---|
| `thresholds.hunger_low` | 30 | 饱食低档线；低于此值判定为饥饿（is_starving） | `status.json` 第 19 行；判定 `player_status.gd` 第 389–390 行 |
| `thresholds.hunger_mid` | 60 | 饱食中档线；低于此值行动消耗加成生效 | `status.json` 第 20 行；判定 `player_status.gd` 第 366–369 行 |
| `thresholds.low_hunger_stamina_regen_mult` | 0.5 | 饱食处于 30–60 档时体力恢复倍率 | `status.json` 第 21 行；`player_status.gd` 第 346–349 行 |
| `thresholds.low_hunger_action_cost_mult` | 1.2 | 饱食 <60 时行动体力消耗倍率 | `status.json` 第 22 行；`player_status.gd` 第 366–369 行 |
| `thresholds.starving_stamina_cap_ratio` | 0.5 | 饥饿（<30）时体力上限倍率 | `status.json` 第 23 行；`player_status.gd` 第 146–149 行 |

### 1.3 生命恢复规则

| 字段 | 数值 | 来源 |
|---|---|---|
| `m2.health_regen_per_sec` | 0.5 /s | `status.json` 第 28 行；`player_status.gd` 第 710–723 行 |
| `m2.health_regen_delay_sec` | 8.0 s（受伤后延迟） | `status.json` 第 29 行；`player_status.gd` 第 714–716 行 |
| `m2.health_regen_min_hunger` | 60.0（恢复所需最低饱食） | `status.json` 第 30 行；`player_status.gd` 第 717–718 行 |
| `m2.health_regen_min_thirst` | 30.0（恢复所需最低口渴） | `status.json` 第 31 行；`player_status.gd` 第 719–720 行 |

恢复条件（脚本补充，`player_status.gd` 第 710–723 行）：未满血；距上次受伤 ≥8.0 s；饱食 ≥60.0；口渴 ≥30.0；当前无流血、无中毒。任一不满足则不恢复。

### 1.4 体力恢复规则

| 字段 | 数值 | 来源 |
|---|---|---|
| `m2.stamina_regen_per_sec` | 8.0 /s | `status.json` 第 32 行；`player_status.gd` 第 342–355 行 |
| `m2.stamina_regen_idle_delay_sec` | 0.3 s（距上次耗体的空闲延迟） | `status.json` 第 33 行；`player_status.gd` 第 669–671 行 |
| `m2.stamina_regen_starving_mult` | 0.0（饥饿档体力恢复倍率） | `status.json` 第 34 行；`player_status.gd` 第 350–351 行 |

体力恢复倍率（脚本补充）：饱食 ≥60 → ×1.0；30–60 → ×0.5（`low_hunger_stamina_regen_mult`）；<30 → ×0.0；中毒时再 ×0.5（`poison.stamina_regen_mult`，见 §3）。来源：`player_status.gd` 第 342–355 行。

### 1.5 饥饿 / 口渴归零掉血

| 字段 | 数值 | 触发条件 | 来源 |
|---|---|---|---|
| `m2.starving_health_dps` | 1.0 /s | 饱食 ≤ 0 | `status.json` 第 26 行；`player_status.gd` 第 636–637 行 |
| `m2.dehydrated_health_dps` | 1.0 /s | 口渴 ≤ 0 | `status.json` 第 27 行；`player_status.gd` 第 638–639 行 |

两种掉血可叠加（脚本补充）：`player_status.gd` 第 635–639 行。

---

## 2. 体力动作消耗表（`m2.stamina_costs`）

| 动作键 | 消耗 | 计量口径 | 来源 |
|---|---|---|---|
| `run_per_sec` | 6.0 | 每秒（跑步持续耗体） | `status.json` 第 36 行；消费脚本 `src/scripts/player/player.gd` 第 229–237 行 |
| `attack` | 4.0 | 每次挥击 | `status.json` 第 37 行；消费脚本 `src/scripts/combat/combat.gd` 第 163–170 行 |
| `gather_per_sec` | 3.0 | 每秒（采集持续耗体） | `status.json` 第 38 行；消费脚本 `src/scripts/world/resource_node.gd` 第 285–292 行 |
| `build` | 5.0 | 每次放置建筑 | `status.json` 第 39 行；消费脚本 `src/scripts/building/build_mode.gd` 第 83–86 行 |
| `craft` | 3.0 | 每次开始制作 | `status.json` 第 40 行；消费脚本 `src/scripts/ui/crafting_ui.gd` 第 131–137、307–308 行 |
| `cook` | 2.0 | 烹饪（字段已配置；当前脚本未单独读取，语义以 json 键名为准） | `status.json` 第 41 行 |

- 所有体力消耗在扣减前自动乘 `get_action_cost_mult()`（饱食 <60 时 ×1.2，否则 ×1.0）。来源：`player_status.gd` 第 366–382 行。
- 体力不足：扣体失败、动作拒绝，且不扣已有体力（`player_status.gd` 第 373–382 行）。
- 饥饿（饱食 <30）不能跑步（`can_run()` 判定）：`player_status.gd` 第 385–390 行。
- 饥饿动作减速倍率 `m2.starving_action_slow_mult = 0.6`（`status.json` 第 43 行）；采集时长除法中使用，消费脚本 `resource_node.gd` 第 97–99、255–257 行。

---

## 3. 负面状态（流血 / 中毒 / 生病）

数据源：`status.json` `m2.debuffs`（第 68–102 行）。施加时时长再乘天赋 `debuff_duration_mult`（最低 1.0 s）：`player_status.gd` 第 197–210 行。

| 内部键 | 中文标签 | 时长 duration (s) | 每秒掉血 dot_per_sec | 体力恢复倍率 stamina_regen_mult | 体力上限倍率 stamina_cap_mult | 精力恢复倍率 sleep_energy_mult | 采集速度倍率 gather_speed_mult | 解除方式（json 备注） | 来源 |
|---|---|---|---|---|---|---|---|---|---|
| `bleed` | 流血 | 12.0 | 1.5 | 1.0 | 1.0 | 1.0 | 1.0 | 绷带解除 | `status.json` 第 69–79 行 |
| `poison` | 中毒 | 20.0 | 1.0 | 0.5 | 1.0 | 1.0 | 1.0 | 解毒药解除 | `status.json` 第 80–90 行 |
| `sick` | 生病 | 240.0 | 0.0 | 1.0 | 0.7 | 0.7 | 0.8 | 吃药或在庇护所睡一觉 | `status.json` 第 91–101 行 |

补充规则（脚本）：
- DoT 每秒扣血，倒计时结束自动移除（`player_status.gd` 第 645–656 行）。
- 生病状态下体力上限 = 基础上限 ×0.7；庇护所内床睡眠可驱散生病（`player_status.gd` 第 143–145、541–553、563–564 行）。
- 流血 / 中毒期间不触发生命恢复（`player_status.gd` 第 721–722 行）。
- 图标路径：`res://assets/art/debuff_bleed.png` / `debuff_poison.png` / `debuff_sick.png`（同上各行 `icon` 字段）。

---

## 4. 睡眠 · 庇护所 · 篝火 · 寒冷

### 4.1 精力与强制睡眠

| 字段 | 数值 | 含义 | 来源 |
|---|---|---|---|
| `m2.energy.low_threshold` | 20.0 | 熬夜累计阈值（精力低于此值累计 overtime_exposure） | `status.json` 第 45 行；`player_status.gd` 第 694–707 行 |
| `m2.energy.forced_sleep_seconds` | 30.0 s | 精力归零后强制睡眠时长 | `status.json` 第 46 行；`player_status.gd` 第 526–537 行 |
| `m2.energy.shelter_sleep_ratio` | 1.0 | 庇护所内睡眠精力恢复比例 | `status.json` 第 47 行；`player_status.gd` 第 558–562 行 |
| `m2.energy.wild_sleep_ratio` | 0.5 | 野外睡眠精力恢复比例 | `status.json` 第 48 行；`player_status.gd` 第 558–562 行 |

规则：
- 精力 ≤ 0 → 进入强制睡眠，期间输入全封（零意图、速度 0）；倒计时结束按当前位置结算（庇护所 ×1.0 / 野外 ×0.5）。来源：`player_status.gd` 第 615–619、556–569 行。
- 床睡眠（按 E）结算：庇护所内精力 = 上限 ×1.0（生病再 ×0.7），野外 ×0.5；庇护所内驱散生病；结算后跳到第二天早上。来源：`player_status.gd` 第 541–553 行；`src/scripts/main.gd` 第 603–620 行。

### 4.2 庇护所判定

| 字段 | 数值 | 含义 | 来源 |
|---|---|---|---|
| `m2.shelter.max_cells` | 400 | 洪泛围合允许的最大连通格数；超出判为露天 | `status.json` 第 58 行；`player_status.gd` 第 417–472 行 |
| `m2.shelter.max_distance_to_bed_cells` | 3 | 玩家与床的最大距离（格），超过不算庇护所 | `status.json` 第 59 行；`player_status.gd` 第 475–498 行 |

- 围合判定：以床所在格出发 4 邻扩展，仅 `wall_wood` / `door_wood`（且 `grid_aligned=true`）为阻挡；触到地图边界或连通格 >400 → 露天。来源：`player_status.gd` 第 417–472 行。

### 4.3 寒冷 / 熬夜累计

| 字段 | 数值 | 含义 | 来源 |
|---|---|---|---|
| `m2.cold.chill_seconds_to_sick` | 20.0 s | 夜晚暴露累计到该秒数 → 生病 | `status.json` 第 51 行；`player_status.gd` 第 679–691 行 |
| `m2.cold.recover_rate` | 2.0 /s | 寒冷/熬夜暴露值每秒回落速率 | `status.json` 第 52 行；`player_status.gd` 第 688、704 行 |
| `m2.cold.campfire_warmth_radius_cells` | 3 格 | 篝火取暖半径（格） | `status.json` 第 53 行；建筑定义 `src/data/world.json` `buildings.campfire.warmth_radius_cells` 第 241 行 |
| `m2.cold.overtime_energy_threshold` | 20.0 | 熬夜累计精力阈值（低于此值累计） | `status.json` 第 54 行；`player_status.gd` 第 698–701 行 |
| `m2.cold.overtime_seconds_to_sick` | 60.0 s | 熬夜累计到该秒数 → 生病 | `status.json` 第 55 行；`player_status.gd` 第 699、705–707 行 |

规则：
- 寒冷：夜晚且不在庇护所、不在篝火 3 格内 → 累计 `cold_exposure`；否则以 2.0/s 回落。满 20.0 s 触发生病并清零。
- 熬夜：精力 <20.0 → 累计 `overtime_exposure`；否则以 2.0/s 回落。满 60.0 s 触发生病并清零。

---

## 5. 战斗

### 5.1 玩家近战基础参数（`m2.combat`）

| 字段 | 数值 | 含义 | 来源 |
|---|---|---|---|
| `unarmed_damage` | 6.0 | 空手基础伤害 | `status.json` 第 62 行；`combat.gd` 第 61–68 行 |
| `crit_base_chance` | 0.05（5%） | 暴击基础概率 | `status.json` 第 63 行；`combat.gd` 第 97–105 行；`src/scripts/autoload/progression.gd` 第 216–228 行 |
| `crit_mult` | 1.5 | 暴击伤害倍率 | `status.json` 第 64 行；`combat.gd` 第 92–93 行 |
| `default_attack_cooldown` | 0.5 s | 空手/武器缺省攻击冷却 | `status.json` 第 65 行；`combat.gd` 第 156–158 行 |
| `default_reach` | 72.0 px | 空手/武器缺省攻击距离 | `status.json` 第 66 行；`combat.gd` 第 179–181 行 |

命中判定（脚本补充）：朝向前方 `reach` 半径内、夹角满足 `dot(facing, dir) ≥ -0.17`（约 ±100°）的最近 1 只怪；`combat.gd` 第 112–138 行。

伤害公式（脚本补充）：`(武器伤害 或 unarmed_damage 6.0) × 近战天赋倍率 × (暴击 ? 1.5 : 1)`，结果 round 到整数。来源：`combat.gd` 第 82–94 行。

### 5.2 武器 / 工具数值（`src/data/item.json`）

| 物品 id | 名称 | 类型 | 伤害 damage | 攻击冷却 attack_cooldown | 攻击距离 reach | 耐久 max_durability | 采集倍率 gather_mult | 来源 |
|---|---|---|---|---|---|---|---|---|
| `spear_wood` | 木矛 | weapon | 12.0 | 0.5 | 84.0 | 40 | — | `item.json` 第 29 行 |
| `spear_stone` | 石矛 | weapon | 18.0 | 0.55 | 88.0 | 50 | — | `item.json` 第 30 行 |
| `iron_knife` | 粗铁刀 | weapon | 26.0 | 0.4 | 76.0 | 25 | — | `item.json` 第 31 行 |
| `stone_axe` | 石斧 | tool（axe） | — | — | — | 60 | 2.5 | `item.json` 第 9 行 |
| `stone_pickaxe` | 石镐 | tool（pickaxe） | — | — | — | 60 | 2.5 | `item.json` 第 27 行 |
| `torch` | 火把 | tool | — | — | — | 120 | 1.0 | `item.json` 第 28 行 |

- 火把光照：`light.texture_scale = 3.2`、`light.energy = 1.0`、`light.color = [1.0, 0.78, 0.5]`（`item.json` 第 28 行；语义以 json 键名为准）。
- 武器/工具每次命中或匹配工具类型采集时耐久 -1；归零报废清槽。来源：`combat.gd` 第 203–229 行；`resource_node.gd` 第 326–337 行；常量 `GATHER_TOOL_DURABILITY_COST = 1`（`src/scripts/core/constants.gd` 第 38 行）。
- 耐久上限受天赋 `durability_mult` 影响：`max_durability() = round(base × durability_mult)`（`src/scripts/items/item_instance.gd` 第 62–70 行）。

### 5.3 怪物数值表（`src/data/monster.json`）

| 类型 id | 名称 | HP | 伤害 damage | 攻击冷却 attack_cooldown (s) | 攻击距离 attack_range (px) | 锁敌格 aggro_cells | 脱战格 leash_cells | 速度 speed | 追击速度 chase_speed | 行为 behavior | 附加效果 effect | 触发概率 effect_chance | 经验 xp | 掉落 | 碰撞半径 collider_radius | 重生秒 respawn_seconds | 来源 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| `night_critter` | 夜行小兽 | 30 | 5 | 1.1 | 44.0 | 6 | 10 | 120.0 | 165.0 | melee | null | 0.0 | 8 | raw_meat 1–1；fiber 0–1 | 14.0 | 45.0 | `monster.json` 第 4–23 行 |
| `wasteland_dog` | 荒原野犬 | 45 | 8 | 1.2 | 46.0 | 8 | 12 | 110.0 | 190.0 | melee | null | 0.0 | 12 | raw_meat 1–1；fiber 1–2 | 17.0 | 60.0 | `monster.json` 第 24–43 行 |
| `poison_sac_bug` | 毒囊虫 | 60 | 6 | 2.0 | 150.0 | 7 | 11 | 90.0 | 110.0 | ranged | poison | 1.0 | 18 | venom_sac 1–1；herb 1–1 | 18.0 | 70.0 | `monster.json` 第 44–65 行 |
| `armored_beast` | 重甲巨兽 | 160 | 18 | 2.0 | 60.0 | 8 | 8 | 55.0 | 65.0 | melee | bleed | 1.0 | 60 | beast_armor 1–2 | 26.0 | 120.0 | `monster.json` 第 66–85 行 |
| `pollution_predator` | 污染区掠食者 | 220 | 22 | 1.3 | 56.0 | 10 | 15 | 150.0 | 230.0 | melee | bleed | 1.0 | 90 | beast_armor 1–1；pure_crystal 1–1 | 26.0 | 150.0 | `monster.json` 第 86–105 行 |

远程怪距离维持字段（毒囊虫）：`keep_distance_min = 90.0`、`keep_distance_max = 170.0`（`monster.json` 第 50–51 行；行为消费 `src/scripts/monsters/monster.gd` 第 244–255 行）。

怪物运行时常量（脚本补充，非 json）：
- 击退速度 `KNOCKBACK_SPEED = 140.0`、击退衰减 `KNOCKBACK_DECAY = 0.12`（`monster.gd` 第 37–38 行）。
- 待机速度 = `speed × 0.35`；返回速度 = `speed × 1.1`（`monster.gd` 第 230、279 行）。
- 近战停手距离 = `attack_range × 0.7`（`monster.gd` 第 258 行）。
- 脱战返回刷新点后回满血、清仇恨（`monster.gd` 第 271–280 行）。
- 重生计时：刷新点可自带 `respawn_seconds`，缺省取怪物 def 的 `respawn_seconds`；`src/scripts/monsters/monster_manager.gd` 第 224–245 行。

### 5.4 刷新点与相位（`monster.json` `spawns`）

- 共 23 个固定刷新点（`monster.json` 第 107–136 行）。
- 相位激活：`phases` 含 `day` / `night`；非当前相位的怪物被移除且不计重生计时。来源：`monster_manager.gd` 第 63–92 行。
- 校验规则：夜晚刷新点数量 ≥ 白天的 2 倍；营地安全半径内不刷怪。来源：`src/scripts/autoload/config.gd` 第 716–755 行。

---

### 5.5 怪物动画与打击感时序（M5-A 动作样板，2026-12-19 策划定稿初值）

数据源 `src/data/monster_anim.json`（schema_version=1，Config 暂未加载，dev 按 `handoff/change_order_20261219_monster_anim.md` 接线）；自测 `tools/_selftest_monster_anim.gd` 实测 PASS 73 / FAIL 0（2026-12-20 复跑）。**攻击三段之和=现行 attack_cooldown，DPS/判定距离/碰撞/掉落不变。**

| 怪 | 阵营/重量级 | 前摇 | 判定 | 后摇 | 硬直 | 击退倍率 | 顿帧档 |
| --- | --- | ---: | ---: | ---: | ---: | ---: | --- |
| night_critter | native/light | 0.35 | 0.15 | 0.60 | 0.18 | 1.0 | light 30ms |
| wasteland_dog | native/medium | 0.45 | 0.15 | 0.60 | 0.22 | 1.0 | medium 45ms |
| poison_sac_bug | blight/light（远程 cast） | 0.80 | 0.20（出手帧=毒投射物） | 1.00 | 0.25 | 0.9 | light 30ms |
| armored_beast | native/heavy | 0.90 | 0.20 | 0.90 | 0.35 | 0.5 | heavy 70ms |
| pollution_predator | blight/heavy | 0.40 | 0.15 | 0.75 | 0.30 | 0.7 | heavy 70ms |

全局：顿帧暴击 ×1.5 封顶 90ms；怪物命中玩家仅重击档 50ms；屏震仅重击、幅度 3px（暴击+1px）、0.12s、设置可关；玩家受击**不锁输入**（硬直 0），仅视觉后仰+轻击退（40/70/120 px/s 按重量级，0.15s）；死亡动画 6 帧@15fps=0.4s，掉落仍在死亡开始时点；移动播放速率=当前移速/巡逻速，步幅 stride_px 36/52/24/40/60 由 dev 联调。双阵营：荒原兽群系（小兽/野犬/巨兽，暖枯系、无发光晶簇）vs 污染畸变系（毒囊虫/掠食者，紫绿病态增生；掠食者晶簇冷青内芯=未被同化的可用纯能，语义例外保留）。绿洲本批无怪；亚种/精英/昼夜变体本批不做（另开需求+变更单）。**每怪差异化动作个性见 monster_anim.json `niche/attack_style/motion_brief`（群居窜跳/追击拉扯/远程风筝/重装碾压/高速连扑，禁止共用动作模板）；生态位核对结论（五席数值各自成立、本批零数值改动）与机制定稿（群仇/冲撞/二连，DPS 不变，host 2026-12-20 批准，见 §10.7）见 `handoff/change_order_20261219_monster_niche_mechanics.md`。**

## 6. 采集与资源产出（`world.json` `resources`）

| 资源 id | 名称 | 工具类型 tool_type | 基础采集秒 base_gather_seconds | 产出物品 yield_item | 产出数量 yield_min–yield_max | 交互提示 prompt | 来源 |
|---|---|---|---|---|---|---|---|
| `tree` | 枯树 | axe | 6.0 | wood | 2–3 | 砍伐 | `world.json` 第 39–52 行 |
| `rock` | 裸岩 | pickaxe | 6.0 | stone | 2–3 | 采掘 | `world.json` 第 53–66 行 |
| `bush` | 枯灌木 | null | 2.5 | fiber | 2–3 | 采集 | `world.json` 第 67–80 行 |
| `herb_plant` | 耐旱草药 | null | 2.5 | herb | 2–3 | 采集 | `world.json` 第 81–94 行 |
| `berry_bush` | 沙棘丛 | null | 2.5 | berry | 2–3 | 采摘 | `world.json` 第 95–108 行 |
| `iron_ore` | 锈铁矿 | pickaxe | 8.0 | raw_iron | 1–2 | 采掘 | `world.json` 第 109–122 行 |
| `spring` | 水源点 | null（kind=water_source） | 0.0 | waterskin | 1–1 | 灌水壶 | `world.json` 第 123–137 行 |

采集时长公式（脚本补充）：`effective_secs = base_gather_seconds / (工具 gather_mult × 天赋 gather_speed_mult × 生病 gather_speed_mult × 饥饿动作减速倍率)`；任一除数 ≤0 不可采集。来源：`resource_node.gd` 第 221–260 行。

- 水源点：不枯竭，交互把背包内水壶灌满到 `charges_max`；`resource_node.gd` 第 190–216 行。
- 工具类型不匹配 → 采集倍率 0（无法采集）；`required_tool` 字段当前各资源均为 null（`world.json` 各行 `required_tool`）。
- 采集进度松手超过 0.35 s 后按 1.5/s 衰减（脚本常量 `resource_node.gd` 第 26–27、365–370 行）。

### 6.1 消耗品使用效果（`item.json` `use_effect`）

| 物品 id | 名称 | 饱食 hunger | 口渴 thirst | 生命 health | 解除 cure | 其他概率 | 来源 |
|---|---|---|---|---|---|---|---|
| `berry` | 果实 | +12.0 | +4.0 | — | — | — | `item.json` 第 19 行 |
| `raw_meat` | 生肉 | +18.0 | — | — | — | 35% 概率中毒（poison_chance 0.35） | `item.json` 第 20 行 |
| `cooked_meat` | 熟肉 | +35.0 | — | — | — | — | `item.json` 第 21 行 |
| `bandage` | 绷带 | — | — | +8.0 | bleed | — | `item.json` 第 22 行 |
| `antidote` | 解毒药 | — | — | — | poison | — | `item.json` 第 23 行 |
| `medicine` | 药 | — | — | +15.0 | sick | — | `item.json` 第 24 行 |
| `waterskin` | 水壶 | — | +30.0/份 | — | — | 共 `charges_max = 3` 份；水源点灌满 | `item.json` 第 25 行 |

- 背包堆叠上限：材料/消耗品多数 `stack_max = 20`；兽甲/纯能结晶 `stack_max = 10`；工具/武器 `stack_max = 1`（`item.json` 各行；校验规则 `config.gd` 第 438–463 行）。
- `beast_armor` 标记 `keep_on_death = true`，死亡不掉落（`item.json` 第 15 行；掉落过滤 `main.gd` 第 664–667 行）。

---

## 7. 经验 / 升级 / 天赋

### 7.1 等级与经验曲线（`talent.json`）

| 字段 | 数值 | 来源 |
|---|---|---|
| `max_level` | 10 | `talent.json` 第 3 行；`progression.gd` 第 51–53 行 |
| `xp_to_next` | [40, 70, 110, 160, 220, 300, 400, 520, 660]（Lv1→2 … Lv9→10） | `talent.json` 第 4 行；`progression.gd` 第 61–74 行 |
| `points_per_level` | 1（每升 1 级天赋点 +1） | `talent.json` 第 5 行；`progression.gd` 第 56–58、107–116 行 |

- 满级后 xp 置 0；升级连升循环结算（`progression.gd` 第 103–126 行）。
- 死亡只扣当前级进度经验，不跨级、不扣已得点数（`progression.gd` 第 130–141 行）。

### 7.2 天赋表（12 项，每项 1–3 级）

数据源：`talent.json` `lines[].talents[]`。效果计算规则（`progression.gd` 第 192–212 行）：
- `op = "down"`：`max(0, 1 − per_level × lv)`；
- `op = "up"`：`1 + per_level × lv`；
- `op = "add"`：`per_level × lv`。

| 天赋 id | 名称 | 所属线 | 效果键 effect_key | 操作 op | 每级 per_level | 单项满级 max_level | 文案 desc | 来源 |
|---|---|---|---|---|---|---|---|---|
| `hunger_save` | 饥饿消耗 | 生存线 | `hunger_drain_mult` | down | 0.15 | 3 | 饱食消耗 -15%/级 | `talent.json` 第 12 行 |
| `thirst_save` | 口渴消耗 | 生存线 | `thirst_drain_mult` | down | 0.15 | 3 | 口渴消耗 -15%/级 | `talent.json` 第 13 行 |
| `stamina_max` | 体力上限 | 生存线 | `stamina_max_add` | add | 20.0 | 3 | 体力上限 +20/级 | `talent.json` 第 14 行 |
| `debuff_resist` | 负面状态抵抗 | 生存线 | `debuff_duration_mult` | down | 0.30 | 3 | 负面状态持续时间 -30%/级 | `talent.json` 第 15 行 |
| `health_max` | 生命上限 | 战斗线 | `health_max_add` | add | 20.0 | 3 | 生命上限 +20/级 | `talent.json` 第 23 行 |
| `melee_power` | 近战伤害 | 战斗线 | `melee_damage_mult` | up | 0.15 | 3 | 近战伤害 +15%/级 | `talent.json` 第 24 行 |
| `damage_resist` | 受到伤害 | 战斗线 | `damage_taken_mult` | down | 0.10 | 3 | 受到伤害 -10%/级 | `talent.json` 第 25 行 |
| `crit` | 暴击率 | 战斗线 | `crit_chance_add` | add | 0.10 | 3 | 暴击率 +10%/级 | `talent.json` 第 26 行 |
| `gather_speed` | 采集速度 | 工艺线 | `gather_speed_mult` | up | 0.20 | 3 | 采集速度 +20%/级 | `talent.json` 第 34 行 |
| `build_save` | 建造材料 | 工艺线 | `build_cost_mult` | down | 0.10 | 3 | 建造材料 -10%/级 | `talent.json` 第 35 行 |
| `gear_durability` | 装备耐久 | 工艺线 | `durability_mult` | up | 0.25 | 3 | 装备耐久 +25%/级 | `talent.json` 第 36 行 |
| `craft_speed` | 制作速度 | 工艺线 | `craft_speed_mult` | up | 0.30 | 3 | 制作速度 +30%/级 | `talent.json` 第 37 行 |

- 暴击率汇总：`clamp(基础 crit_base_chance 0.05 + crit_chance_add, 0, 1)`（`progression.gd` 第 216–224 行）。
- 建造折后成本：逐项 `effective = max(1, floor(base × build_cost_mult))`（`building_manager.gd` 第 143–162 行）。
- 制作时长：`base_seconds / craft_speed_mult`，倍率下限 0.05（`progression.gd` 第 232–234 行；UI 消费 `crafting_ui.gd` 第 314–316 行）。

---

## 8. 合成与建造耗时

### 8.1 配方表（`recipe.json`）

缺省制作时长 `default_craft_seconds = 0.8` s（`recipe.json` 第 3 行；缺省回退 `config.gd` 第 143–150 行）。

| 配方 id | 名称 | 产出 output | 数量 count | 材料 ingredients | 需要工作台 needs_workbench | 需要篝火 needs_campfire | 制作秒 craft_seconds | 备注 | 来源 |
|---|---|---|---|---|---|---|---|---|---|
| `plank` | 木板 | plank | 2 | wood ×1 | false | false | 0.8 | — | `recipe.json` 第 5 行 |
| `stick` | 木棍 | stick | 2 | plank ×1 | false | false | 0.8 | — | `recipe.json` 第 6 行 |
| `stone_axe` | 石斧 | stone_axe | 1 | stick ×1、stone ×2 | false | false | 0.8 | — | `recipe.json` 第 7 行 |
| `workbench` | 工作台 | workbench | 1 | plank ×4 | false | false | 0.8 | — | `recipe.json` 第 8 行 |
| `campfire` | 篝火 | campfire | 1 | wood ×2、stone ×2 | true | false | 0.8 | — | `recipe.json` 第 9 行 |
| `stone_pickaxe` | 石镐 | stone_pickaxe | 1 | stick ×1、stone ×3 | false | false | 0.8 | — | `recipe.json` 第 11 行 |
| `waterskin` | 水壶（空） | waterskin | 1 | fiber ×2、wood ×1 | false | false | 0.8 | — | `recipe.json` 第 12 行 |
| `bandage` | 绷带 | bandage | 1 | fiber ×2、herb ×1 | false | false | 0.8 | — | `recipe.json` 第 13 行 |
| `antidote` | 解毒药 | antidote | 1 | herb ×1、waterskin ×1 | false | false | 0.8 | `waterskin_charges = 1`；水壶只扣 1 份 charges，不消耗整只壶 | `recipe.json` 第 14 行 |
| `medicine` | 药 | medicine | 1 | herb ×2、waterskin ×1 | true | false | 0.8 | `waterskin_charges = 1` | `recipe.json` 第 15 行 |
| `spear_wood` | 木矛 | spear_wood | 1 | stick ×2、fiber ×2 | false | false | 0.8 | — | `recipe.json` 第 16 行 |
| `spear_stone` | 石矛 | spear_stone | 1 | stick ×2、stone ×2、fiber ×2 | false | false | 0.8 | — | `recipe.json` 第 17 行 |
| `iron_knife` | 粗铁刀 | iron_knife | 1 | stick ×1、raw_iron ×2 | true | false | 0.8 | — | `recipe.json` 第 18 行 |
| `torch` | 火把 | torch | 1 | stick ×1、fiber ×1 | false | false | 0.8 | — | `recipe.json` 第 19 行 |
| `cook_meat` | 烤肉 | cooked_meat | 1 | raw_meat ×1 | false | true | 1.6 | 篝火旁烤制 | `recipe.json` 第 20 行 |

- 制作开始即校验体力（craft 成本，不足拒绝）；完成后重新校验材料并扣料出货；背包放不下则回滚返还材料。来源：`src/scripts/crafting/crafting.gd` 第 40–104 行；`crafting_ui.gd` 第 168–181、283–355 行。
- 水壶口径：含 `waterskin_charges > 0` 的配方中，`waterskin` 只是持有容器检查项，不从背包移除整只水壶，制作只扣对应份数 charges；空壶留在包里。来源：`crafting.gd` 第 7–9、77–88 行。

### 8.2 建筑表（`world.json` `buildings`）

| 建筑 id | 名称 | 成本 cost | 最大耐久 max_hp | 阻挡 solid | 拆除返还 refund_ratio | 网格对齐 grid_aligned | 额外参数 | 来源 |
|---|---|---|---|---|---|---|---|---|
| `wall_wood` | 木墙 | plank ×2 | 100 | true | 0.5 | true | 可围合成庇护所 | `world.json` 第 166–178 行 |
| `door_wood` | 木门 | plank ×2 | 80 | false | 0.5 | true | 可通行；围合庇护所时与木墙同效 | `world.json` 第 179–191 行 |
| `bed` | 床 | plank ×3、fiber ×2 | 60 | true | 0.5 | false | 按 E 睡觉；庇护所内恢复 100% 精力，露天 50% | `world.json` 第 192–204 行 |
| `chest` | 储物箱 | plank ×3 | 80 | true | 0.5 | false | M1 仅占位展示 | `world.json` 第 205–217 行 |
| `workbench` | 工作台 | plank ×4 | 120 | true | 0.5 | false | `workbench_radius_cells = 4`（4 格内解锁需工作台配方/建筑） | `world.json` 第 218–231 行 |
| `campfire` | 篝火 | wood ×2、stone ×2 | 50 | true | 0.5 | false | `warmth_radius_cells = 3`；夜晚照明、3 格内取暖并可烤制生肉 | `world.json` 第 232–246 行 |

- 建筑放置所需距玩家最小距离：`PLACE_MIN_PLAYER_DISTANCE = 48.0`（脚本常量 `constants.gd` 第 45 行）。
- 工作台半径缺省 4 格（`WORKBENCH_RADIUS_DEFAULT_CELLS = 4`，`constants.gd` 第 44 行）。
- 拆除返还按折后成本 `floor(effective × refund_ratio)`；返还比例缺省 0.5（`REFUND_RATIO_DEFAULT = 0.5`，`constants.gd` 第 41 行；`building_manager.gd` 第 143–162 行）。

---

## 9. 死亡惩罚与复活

数据源：`status.json` `m2.death`（第 103–108 行）。

| 字段 | 数值 | 含义 | 消费脚本 |
|---|---|---|---|
| `lock_seconds` | 5.0 s | 死亡锁定时长；倒计时结束前复活按钮禁用、按键无效 | `main.gd` 第 643、677 行；`src/scripts/ui/death_ui.gd` 第 10、125–133 行 |
| `xp_loss_ratio` | 0.2（20%） | 死亡损失当前级进度经验比例（向下取整，不跨级） | `main.gd` 第 644、650–653 行；`progression.gd` 第 130–141 行 |
| `material_drop_ratio` | 0.3（30%） | 背包中 material 类型物品按比例掉原地（`keep_on_death=true` 的保留） | `main.gd` 第 645、655–675 行 |
| `respawn_stat_ratio` | 0.5（50%） | 复活后生命 = 上限 × 该比例 | `player_status.gd` 第 583–587 行 |

复活结算（脚本补充，`player_status.gd` 第 574–592 行）：
- 生命 = 生命上限 × `respawn_stat_ratio`（0.5）；
- 口渴 = 50.0、饱食 = 50.0（脚本硬编码值，json 未单列字段）；
- 体力 = 体力上限；精力不变（契约 §2.6：复活后精力保留）；
- 全部 debuff 驱散；寒冷/熬夜暴露值清零。

复活点（脚本补充，`main.gd` 第 690–706 行）：最近一次成功睡觉且仍在世界中、距记录 ≤48 px 的床旁 `(0, +24)`；否则出生点（`world.json` `spawn.cell = [32, 32]`，第 10–11 行）。

死亡掉落规则：仅 `type = material` 且非 `keep_on_death` 的物品按 `floor(count × 0.3)` 掉包裹；工具/武器/防具/兽甲保留。来源：`main.gd` 第 655–675 行；`item.json` 第 15 行。

---

## 10. 时间 / 昼夜 / 存档版本

### 10.1 昼夜时长（`world.json` `time`）

| 字段 | 数值 | 含义 | 来源 |
|---|---|---|---|
| `day_length` | 420.0 s | 白天相位长度 | `world.json` 第 13 行；`src/scripts/autoload/game_time.gd` 第 6、26–27 行 |
| `night_length` | 240.0 s | 夜晚相位长度 | `world.json` 第 14 行；`game_time.gd` 第 7、28–29 行 |
| `warning_seconds` | 30.0 s | 天黑预警提前秒数（仅白天相位，每相位一次） | `world.json` 第 15 行；`game_time.gd` 第 8、30–31、69–71 行 |

- 地图：`width = 64`、`height = 64`、`tile_size = 64`、`border_cells = 2`（`world.json` 第 4–7 行；常量 `constants.gd` 第 6–9 行）。
- 出生点：`spawn.cell = [32, 32]`（`world.json` 第 10–11 行）。
- 床睡眠跳到第二天早上；相位切换自动存档。来源：`game_time.gd` 第 90–97 行；`main.gd` 第 603–629 行。

### 10.2 存档版本与路径（`constants.gd` / `save_system.gd`）

| 项 | 值 | 来源 |
|---|---|---|
| 当前存档版本 `SAVE_VERSION` | 2 | `constants.gd` 第 95 行 |
| 兼容旧版 `SAVE_VERSION_M1` | 1（v1 旧档自动迁移，新节取默认值，不丢 M1 数据） | `constants.gd` 第 96 行；`save_system.gd` 第 155、177–197 行 |
| 存档路径 `SAVE_PATH` | `user://save_v1.json` | `constants.gd` 第 97 行；`save_system.gd` 第 10–11 行 |
| 写入方式 | 原子写 `.tmp` → rename 覆盖 | `save_system.gd` 第 59–77 行 |

存档顶层节（`save_system.gd` 第 48–57 行）：`version`、`saved_at`、`time`、`player`、`buildings`、`progression`、`monsters`、`companion`。

### 10.3 AI 队友与状态包参数（`ai_config.json`）

队友（companion）：

| 字段 | 数值 | 来源 |
|---|---|---|
| `id` / `name` | `companion_local` / AI 队友 | `ai_config.json` 第 28–29 行（2026-12-19 裁决：清除未经批准的硬编码人设「阿禾」，见 `ai_m5b_spec.md` §0） |
| `max_hp` | 100 | `ai_config.json` 第 27 行 |
| `follow_distance_px` | 140.0 | `ai_config.json` 第 28 行 |
| `follow_run_distance_px` | 320.0 | `ai_config.json` 第 29 行 |
| `attack_radius_px` | 300.0 | `ai_config.json` 第 30 行 |
| `gather_radius_px` | 260.0 | `ai_config.json` 第 31 行 |
| `pickup_radius_px` | 220.0 | `ai_config.json` 第 32 行 |
| `retreat_hp_ratio` | 0.3（血量比例低于此值撤退） | `ai_config.json` 第 33 行 |
| `think_interval_sec` | 0.2 s | `ai_config.json` 第 34 行 |
| `respawn_seconds` | 20.0 s | `ai_config.json` 第 35 行 |
| `eat_hp_ratio` | 0.6（语义以 json 键名为准） | `ai_config.json` 第 36 行 |

状态包（state_packet）：

| 字段 | 数值 | 来源 |
|---|---|---|
| `snapshot_interval_sec` | 1.0 s（定频快照） | `ai_config.json` 第 17 行 |
| `event_flush_interval_sec` | 0.25 s（事件包 flush） | `ai_config.json` 第 18 行 |
| `max_events` | 32（环形事件缓冲上限） | `ai_config.json` 第 19 行 |
| `entity_radius_px` | 420.0 | `ai_config.json` 第 20 行 |
| `visible_radius_px` | 640.0 | `ai_config.json` 第 21 行 |
| `threat_radius_px` | 520.0 | `ai_config.json` 第 22 行 |

模型提供方（provider，`ai_config.json` 第 5–15 行）：`protocol = openai_compatible`；`temperature = 0.7`；`max_tokens = 256`；`timeout_sec = 10.0`；`max_retries = 2`；`budget_tokens = 0`；`base_url / model / api_key_env` 均为空串（未配置）。

动作白名单（15 个）：`move, follow, attack, defend, gather, pickup, eat, use_item, build, retreat, wander, idle, talk, refuse, request_confirm`（`ai_config.json` 第 38–54 行；Schema 枚举 `src/data/action_schema.json` 第 12–29 行）。

### 10.4 M5-B 新增配置节（2026-12-19 策划落盘，设计初值；Config 校验器待 dev 增补）

数据源：`ai_config.json` 新增节 + `persona.json` / `bark_library.json`（新文件，Config 暂未加载，B2 接线）。口径契约：`ai_m5b_spec.md` §4/§7/§8/§9/§10/§15。

| 节 | 字段与初值 | 说明 |
|---|---|---|
| `persona_file` | `res://data/persona.json` | 人设卡库：6 卡（通用默认 + 损友/暴躁老兵/摆烂王/毒舌军师/疯鱼），`default_card = persona_generic` |
| `bark_library_file` | `res://data/bark_library.json` | 台词库：6 人设 × 8 事件（idle/ordered/refused/rescued/betrayed/loot/combat/degrade）× 2 条，`fallback_persona = persona_generic` |
| `heartbeat` | `interval_sec = 20.0`；`min_call_interval_sec = 3.0`；`event_cooldown_sec = 8.0` | 心跳/节流/事件冷却（契约 §7） |
| `drives.initial` | favor 50 / patience 60 / grudge 0 / slack 30 / boredom 20 / greed 40 / fatigue 10 | 情绪账本初值 0–100，游戏侧事件更新，模型只读（契约 §8） |
| `drives.events` | rescued{favor+8,grudge-4}；betrayed{grudge+12,favor-6}；ordered_repeat{patience-5,slack+4}；idle_long{boredom+10}；loot_gained{greed-8,favor+2}；insulted{patience-6,grudge+5}；player_death{favor+3,fatigue+5} | 事件增减初值 |
| `drives.thresholds` | boredom_high 70 / patience_low 25 / grudge_high 60 / slack_high 70 | 越阈触发 LLM |
| `drives.mistake_rate_max` | 0.15 | 本地下饭失误上限 |
| `memory` | short_ring 20 / mid_threshold 50 / budget_chars 6000 | 三层记忆与压缩（契约 §9） |
| `budget` | default_mode standard；saver{60s,major,local_template}；standard{20s,all,llm_optional}；berserk{10s,all,cooldown×0.5}；budget_tokens 200000；degrade_on_exceed true | Token 预算三档（契约 §10） |

状态包 v2 追加字段示例：`contracts/ai_state_packet_example_v2.json`（v1 字段只追加不改名；新增 `persona_digest / relationship_ledger / drives / memory_digest / recent_barks`）。

### 10.5 难度三档（M5-B 规则批次，2026-12-19 策划交付）

数据源 `src/data/difficulty.json`（schema_version=1，default=normal）；规则模块 `src/scripts/rules/`（class_name RulesDifficulty / RulesDamage / RulesStatus / RulesMemory，纯函数无 IO，不碰存档/场景树）。

| 倍率键 | easy | normal | hard | 作用点 |
| --- | ---: | ---: | ---: | --- |
| drain_mult | 0.7 | 1.0 | 1.3 | 饱食/口渴/精力消耗、饿渴归零掉血 |
| damage_taken_mult | 0.7 | 1.0 | 1.3 | 玩家承受伤害（叠乘天赋减伤） |
| monster_damage_mult | 0.8 | 1.0 | 1.2 | 怪物面板伤害 |
| stamina_cost_mult | 0.8 | 1.0 | 1.2 | 动作体力消耗 |
| health_regen_mult | 1.3 | 1.0 | 0.8 | 生命恢复 |
| stamina_regen_mult | 1.2 | 1.0 | 0.8 | 体力恢复 |

normal 全 1.0，与 M1/M2 已验收数值逐位一致（`tools/_selftest_rules.gd` 2026-12-20 复跑实测 PASS 96 / FAIL 0）。存档顶层 `difficulty ∈ {easy,normal,hard}`，缺省/非法归一 normal；`SAVE_VERSION 2→3` 迁移与 Config.get_difficulty_profile() 由 dev 按变更单 `handoff/change_order_20261219_rules_difficulty_memory.md` 实施。难度初值为首版，host 试玩后只改 difficulty.json 调手感，不动公式。

### 10.6 轻量记忆（M5-B 规则批次）

数据源 `src/data/memory.json`；存档顶层 `memory`（schema:1）：`short_ring[]`（环形 20）/ `mid_summaries[]`（阈值 50）/ `long_term{persona_core,highlights[]}` / `ledger{favor,grudge,notable[]}`（0..100 夹取）/ `persona_card_id`。压缩默认本地模板日切摘要（不调模型、不花 Token）；**persona_core / ledger / highlights 永不压缩丢弃**（host 红线，已锚定断言）；导出/清空走 RulesMemory.export_memory / clear_memory。memory.json `ledger_events` 五事件（favor/grudge）：rescued +8/-4、betrayed -6/+12、killsteal -2/+6、shared_loot +3/0、insulted -3/+5；与 ai_config `drives` 情绪账本（§10.4）分离：drives 管即时情绪触发，memory.ledger 管跨局长期关系。

### 10.7 机制定稿 / 搭子皮肤 / 遗迹装饰（2026-12-20 策划定稿，host 批准组装）

**机制定稿（monster_anim.json，DPS 不变）**：
- M1 群居仇恨 `global.pack_aggro`：night_critter 任一入战 → 4 格内同种同步入战，上限 4，共享脱战。
- M2 巨兽冲撞 `armored_beast.states.charge`：2–5 格触发替代普通攻击周期；0.9 蓄力+0.5 冲撞（384px/s≈3 格）+0.6 收势=2.0=冷却；命中=面板 18 不加倍，落空无伤害；事件 melee_hit 在 charge_impact。
- M3 掠食者二连 `pollution_predator.states`：0.30 前摇+0.10 一击(×0.5)+0.15 间隙+0.10 二击(×0.5)+0.65 后摇=1.30=冷却；11+11=22/周期 DPS 不变；出血只在二击（bleed_on=attack_active_2，事件 melee_hit_2）。
- 自测 `tools/_selftest_monster_anim.gd` 73/0 覆盖三段和/冲撞周期/伤害_split/群仇参数。

**搭子皮肤 `src/data/companion_skins.json`**：7 职业中性 key（archivist/scout/mechanic/crafter/explorer/botanist/survivalist）=纯外观槽 avatar/front/sprite(null)，无数值差异；provider→默认皮肤映射仅内部可覆盖（local/ollama→survivalist），**不存角色名/提供方显示名**；玩家自由命名存存档；v1 无解锁条件；persona 管言行、skin 管外观独立不硬绑定。源裁切 art/raw/concept/companion_skins/，组装复制到 art/final/art/skins/。

**遗迹装饰 `src/data/ruin_decor.json`**：纯视觉无碰撞无玩法；贴花 3 件按群系密度（panel 0.015/pipe 0.01 于 pollution+danger；holo 0.004 仅 pollution、additive α0.35）；立体装饰固定 7 件（column×3/arc×2 于 pollution_edge、beam×2 于 danger，最小间距 6/8 格）；z 序 decal −6 / decor −4（地表之上实体之下），decor 参与 Y-sort；营地安全区与资源/出生点净空不投放；玩法化另开单。

**warp 白名单状态**：ai_config.whitelist 仍 15（dev 校验器硬校验 15）；warp 规则/参数/宏映射已就绪（§10.4 增补节 + rules_companion），**dev 组装同批把 warp 入白名单并升校验器与断言**，自测已做 15/16 双态兼容断言。（2026-12-21 更新：dev 已升 16 含 warp，白名单实测 16。）

### 10.8 净化装置 / 弓箭 / 兽甲衣 / 石墙拒马 / 怪物攻建筑（2026-12-21 策划补欠账定稿）

数据源：`item.json`（bow/arrow/beast_armor_clothing/purifier）、`recipe.json`（bow/arrow/beast_armor_clothing/purifier 四配方）、`world.json buildings`（stone_wall/cheval_de_frise/purifier）、`src/data/siege.json`；规则模块 `scripts/rules/rules_siege.gd`（纯函数）。自测 `_selftest_rules.gd` 2026-12-21 实测 **112/0**（含 Config 全量校验无错）。

| 项 | 数值 | 来源/口径 |
|---|---|---|
| 弓 bow | weapon 远程：伤害 14、冷却 0.9s、射程 320px(5 格)、耐久 30、耗箭 1/射、弹速 480px/s | item.json；需求 §8"弓+箭：木棍+纤维"；投射物系统 dev 接 |
| 箭 arrow | material 堆 20、ammo_damage_add 4 → 单发 18（=石矛单发，远程税在冷却与耗箭）；配方 木棍1+石头1→4 支 | item.json/recipe.json |
| 兽甲衣 | tool 型装备槽 armor：damage_taken_mult 0.85（受伤−15%）、耐久 60、keep_on_death；配方 兽甲2+纤维2 需工作台 | item.json/recipe.json；装备栏 dev 接 |
| 净化装置 purifier | 配方=需求原文 兽甲3+纯能结晶1+粗铁10（需工作台，3.0s）；建筑 max_hp 150、半径 15 格不刷怪、负面累积×0.5、燃料 1980s=3×(420+240)、上限 1980、按 E 装填 1 结晶=满燃料、停机双效果失效 | world.json buildings.purifier；需求 §11 逐条 |
| 石墙 stone_wall | 石头×3、耐久 200=木墙×2、格对齐、需工作台 | world.json；需求 §8 |
| 拒马 cheval_de_frise | 木板2+木棍2、耐久 80、solid 阻挡、thorns_damage 6（怪物每命中反伤 6，可致死正常给经验掉落） | world.json + siege.json thorns |
| 怪物攻建筑 | 追玩家路径被 solid 阻挡累计 1.5s 转攻最近阻挡建筑；伤害=面板×1.0；毁坏即重新索敌；脱战返回不攻建筑；同距目标序 拒马→木墙→石墙→木门→床→箱→工作台→篝火→净化装置 | siege.json block_attack/building_target_priority |
| 刷新抑制 | 营地安全区 或 运行中净化装置 15 格内不刷新增；半径内已有怪不驱逐 | siege.json purifier.spawn_suppress_only_active |
| 难度双乘（2026-12-21 策划拍板） | 怪→玩家伤害 = monster_damage_mult × damage_taken_mult 叠乘（hard 1.2×1.3=1.56 / easy 0.8×0.7=0.56 / normal 1.0），确认为设计意图不改值 | rules_difficulty × rules_damage 现行接线；两键语义不同（前者只作用怪物输出、后者覆盖一切承伤源） |

临时占位：2026-12-21 策划在 placeholder/ 放 9 张纯色占位（3 建筑+6 图标）解锁数据链路，美术 §L5 成品同路径覆盖后退役。美术缺件增补批见 `contracts/art_requirements_v1.md` §L（P0-2）。

---

## 11. 数据来源总表（字段 → json 路径/行号 → 消费脚本）

| 数值/字段 | json 路径（行号） | 消费脚本（函数/行号） | 备注 |
|---|---|---|---|
| 五值初值/上限/颜色 | `status.json` `stats.*`（第 5–9 行） | `player_status.gd` `reset_to_initial` 第 111–128 行；`_base_max` 第 154–160 行 | — |
| 每分钟消耗 | `status.json` `drain_per_minute.*`（第 11–17 行） | `player_status.gd` `_step` 第 622–631 行 | 每秒 = 每分钟/60×delta |
| 饱食阈值三档 | `status.json` `thresholds.*`（第 18–24 行） | `player_status.gd` 第 342–390 行 | — |
| 生命恢复参数 | `status.json` `m2.health_regen_*`（第 28–31 行） | `player_status.gd` `_tick_health_regen` 第 710–723 行 | — |
| 体力恢复参数 | `status.json` `m2.stamina_regen_*`（第 32–34 行） | `player_status.gd` 第 342–362、669–671 行 | — |
| 饥饿/口渴掉血 | `status.json` `m2.starving_health_dps` / `dehydrated_health_dps`（第 26–27 行） | `player_status.gd` 第 636–639 行 | 可叠加 |
| 体力动作消耗 | `status.json` `m2.stamina_costs.*`（第 35–42 行） | `player.gd` 第 229–237 行；`combat.gd` 第 163–170 行；`resource_node.gd` 第 285–292 行；`build_mode.gd` 第 83–86 行；`crafting_ui.gd` 第 131–137、307–308 行 | `cook` 当前脚本未单独读取 |
| 饥饿动作减速 | `status.json` `m2.starving_action_slow_mult`（第 43 行） | `resource_node.gd` 第 97–99、255–257 行 | — |
| 精力/强制睡眠 | `status.json` `m2.energy.*`（第 44–49 行） | `player_status.gd` 第 526–569 行 | — |
| 寒冷/熬夜 | `status.json` `m2.cold.*`（第 50–56 行） | `player_status.gd` 第 679–707 行 | — |
| 庇护所参数 | `status.json` `m2.shelter.*`（第 57–60 行） | `player_status.gd` 第 417–503 行 | — |
| 战斗基础参数 | `status.json` `m2.combat.*`（第 61–67 行） | `combat.gd` 第 61–105、145–199 行 | — |
| 负面状态 | `status.json` `m2.debuffs.*`（第 68–102 行） | `player_status.gd` 第 197–220、645–656 行；`resource_node.gd` 第 89–95、249–257 行 | — |
| 死亡惩罚 | `status.json` `m2.death.*`（第 103–108 行） | `main.gd` 第 635–685、724–742 行；`player_status.gd` 第 574–592 行；`progression.gd` 第 130–141 行 | — |
| 怪物定义 | `monster.json` `monsters.*`（第 3–106 行） | `monster.gd` `setup` 第 64–88 行；`monster_manager.gd` 第 48–131 行 | — |
| 刷新点 | `monster.json` `spawns[]`（第 107–136 行） | `monster_manager.gd` 第 63–109、262–287 行 | — |
| 资源产出 | `world.json` `resources.*`（第 38–137 行） | `resource_node.gd` 第 104–118、244–350 行 | — |
| 建筑定义 | `world.json` `buildings.*`（第 165–247 行） | `building_manager.gd` 第 126–177 行；`building.gd`（建筑实体） | — |
| 昼夜时长 | `world.json` `time.*`（第 12–16 行） | `game_time.gd` 第 18–31、60–97 行 | — |
| 地图/出生点 | `world.json` `map.*`、`spawn.cell`（第 3–11 行） | `config.gd` 第 244–266 行；`constants.gd` 第 6–10 行 | — |
| 物品/武器/消耗品 | `item.json` `items.*`（第 3–31 行） | `item_instance.gd` 第 28–70 行；`player_status.gd` 第 261–331 行；`combat.gd` 第 44–58 行 | — |
| 配方 | `recipe.json` `recipes[]`（第 4–21 行） | `crafting.gd` 第 40–104 行；`crafting_ui.gd` 第 168–181、283–355 行；`config.gd` 第 130–150 行 | — |
| 等级/经验曲线 | `talent.json` `max_level` / `xp_to_next` / `points_per_level`（第 3–5 行） | `progression.gd` 第 51–74、103–126 行 | — |
| 天赋效果 | `talent.json` `lines[].talents[]`（第 6–40 行） | `progression.gd` 第 146–212 行；各消费脚本见 §7 | — |
| AI 队友/状态包 | `ai_config.json` `companion.*` / `state_packet.*` / `provider.*`（第 5–37 行） | `src/scripts/ai/companion_agent.gd`、`companion_manager.gd`、`world_state_builder.gd` | 动作枚举校验 `config.gd` 第 824–892 行 |
| 动作 Schema | `action_schema.json` 全文（第 1–48 行） | `src/scripts/ai/action_validator.gd`；`config.gd` 第 871–892 行 | 白名单一致性校验 |
| 存档版本/路径 | `constants.gd` `SAVE_VERSION` / `SAVE_VERSION_M1` / `SAVE_PATH`（第 95–97 行） | `save_system.gd` 第 10–24、114–199 行 | v1 自动迁移 |

### 附：脚本内硬编码常量（非 json 数据源，改动需同步评估）

| 常量 | 值 | 位置 |
|---|---|---|
| 行走速度 WALK_SPEED | 220.0 | `constants.gd` 第 25 行 |
| 跑步速度 RUN_SPEED | 380.0 | `constants.gd` 第 26 行 |
| 交互距离 INTERACT_RANGE | 96.0 | `constants.gd` 第 27 行 |
| 玩家碰撞半径 PLAYER_COLLISION_RADIUS | 16.0 | `constants.gd` 第 28 行 |
| 背包格数 INVENTORY_SIZE | 24 | `constants.gd` 第 31 行 |
| 快捷栏格数 HOTBAR_SIZE | 8 | `constants.gd` 第 32 行 |
| 缺省堆叠上限 DEFAULT_STACK_MAX | 20 | `constants.gd` 第 33 行 |
| 徒手采集倍率 HAND_GATHER_MULT | 1.0 | `constants.gd` 第 37 行 |
| 工具每次采集耐久消耗 | 1 | `constants.gd` 第 38 行 |
| 拾取包裹半径 LOOT_PICKUP_RADIUS | 22.0 | `constants.gd` 第 77 行；`loot_drop.gd` 第 66–67 行 |
| 复活口渴/饱食 | 50.0（脚本硬编码，json 未单列） | `player_status.gd` 第 588–589 行 |
| 床记录有效距离 | 48.0 px | `main.gd` 第 697 行 |

> 差异提示：`docs/m2_plan.md` §2.4 文字描述怪物击退「18px」，但运行时常量为 `KNOCKBACK_SPEED = 140.0`（`monster.gd` 第 37 行）；以脚本常量为准。除上述已标注项外，未发现脚本与 json 数值冲突。
