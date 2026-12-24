# 《烬土》Ashland — M2 验收报告

- 里程碑：M2（生存压力 / 战斗·成长·死亡复活 / 存档 v2 / AI 穿插 MVP 步骤 2 / 视觉 v2 增量 / 验收与导出）
- 日期：2026-12-19
- 口径来源：`docs/requirements_v1.1.md` §M2 与 §6/7/8/9/10/13/14/16–18；`docs/m2_plan.md`（§2 数值裁定、§3 接口契约、§5 验收清单）
- 环境：Windows，Godot 4.8.stable.official（`D:\GameDev\tools\Godot\Godot_v4.8-stable_win64_console.exe`），工程根 `D:\GameDev\project\ashland`

---

## 1. 结论总览

| 项 | 结果 |
|---|---|
| `tools/run_acceptance.ps1`（import + acceptance_m1 + acceptance_m2，严格错误门） | **RUN_ACCEPTANCE: PASS**（退出码 0） |
| acceptance_m1（M1 回归） | **ALL PASS（PASS 253 / FAIL 0）** |
| acceptance_m2（M2 硬验收） | **ALL PASS（PASS 347 / FAIL 0）** |
| M2 模块自测（headless） | 生存 110 / 0；战斗 39 / 0；AI 失败 0（74 断言）；UI 30 / 0，四套均 exit 0 且 stderr 0 条 ERROR |
| `--headless --import` | exit 0，无 ERROR / SCRIPT ERROR / Parse Error |
| 截图 `docs/screenshots_m2/` | 6 张 1280×720，已逐张 Read 自检（见 §7） |
| 导出 `build/ashland.exe` | 124,179,400 字节（2026-12-19 04:20:33），导出 exit 0 |
| 导出包 headless 冒烟 `--quit-after 90` | exit 0，stderr 为空 |
| 结论 | M2 范围内全部硬验收通过；遗留问题见 §8（均为 M3 范围或已说明的实现口径） |

---

## 2. 固定命令与真实输出

### 2.1 一键验收

```powershell
cd D:\GameDev\project\ashland
.\tools\run_acceptance.ps1
```

真实输出（本次最终运行，共 664 行输出，节选判定行）：

```
== Step 1: godot --import ==
== Step 2: acceptance_m1.gd ==
== ACCEPTANCE M1: ALL PASS (PASS 253 / FAIL 0) ==
== Step 3: acceptance_m2.gd ==
== ACCEPTANCE M2: ALL PASS (PASS 347 / FAIL 0) ==
RUN_ACCEPTANCE: PASS
```

`run_acceptance.ps1` 判定规则（本次扩展后）：

1. Step 1 `--headless --path <proj> --import`，超时 120s，退出码必须为 0；
2. Step 2 `--headless --script res://tools/acceptance_m1.gd`，超时 180s，输出必须含 `== ACCEPTANCE M1: ALL PASS`；
3. Step 3 `--headless --script res://tools/acceptance_m2.gd`，超时 300s，输出必须含 `== ACCEPTANCE M2: ALL PASS`；
4. 严格错误门：过滤「预期行」后，任何 `SCRIPT ERROR / Parse Error / ERROR: / WARNING:` 都判失败。预期行白名单：
   - `ERROR: [Config] …` 块 与 `[Config] 配置校验失败`（坏数据用例，M1 沿用）；
   - 仅 Step 3：`WARNING: [SaveSystem] 存档缺少 time/player/buildings 或类型不匹配` / `存档 JSON 解析失败…` / `存档版本不支持…`（acceptance_m2「坏档拒绝」用例故意写坏存档触发的推送告警，共 6 条）。

### 2.2 单跑的固定命令（若需单独复核）

```powershell
& .\tools\_g.ps1 300 --headless --path D:\GameDev\project\ashland --script res://tools/acceptance_m2.gd
& .\tools\_g.ps1 200 --headless --path D:\GameDev\project\ashland --script res://tools/_selftest_m2_survival.gd
& .\tools\_g.ps1 200 --headless --path D:\GameDev\project\ashland --script res://tools/_selftest_m2_combat.gd
& .\tools\_g.ps1 200 --headless --path D:\GameDev\project\ashland --script res://tools/_selftest_ai.gd
& .\tools\_g.ps1 200 --headless --path D:\GameDev\project\ashland --script res://tools/_selftest_ui_m2.gd
```

真实输出（最后一行与错误计数）：

| 脚本 | 退出码 | 结论行 | stderr ERROR 计数 |
|---|---|---|---|
| `_selftest_m2_survival.gd` | 0 | `== M2 survival selftest 结束：PASS（PASS 110 / FAIL 0）==` | 0 |
| `_selftest_m2_combat.gd` | 0 | `== M2b selftest 结束：PASS（PASS 39 / FAIL 0）==` | 0 |
| `_selftest_ai.gd` | 0 | `== AI M2c selftest 结束：PASS（失败 0）==`（74 条断言） | 0 |
| `_selftest_ui_m2.gd` | 0 | `== M2 UI selftest 结束：PASS（断言 30，失败 0）==` | 0 |

### 2.3 导出与冒烟

```powershell
Godot_v4.8-stable_win64_console.exe --headless --path D:\GameDev\project\ashland --export-release "Windows Desktop" D:\GameDev\project\ashland\build\ashland.exe
build\ashland.exe --headless --quit-after 90
```

- 导出：`EXPORT WAITED=True EXIT=0`，`build/ashland.exe` 124,179,400 字节（2026-12-19 04:20:33，为最终代码的导出），stderr 0 条 ERROR/WARNING；导出日志末尾 `[ DONE ] savepack`。
- 冒烟：`SMOKE_EXIT=0`，stderr 0 行。
- 注意：`tools\_g.ps1` 转参时会把带空格的 `"Windows Desktop"` 拆开导致 `Invalid export preset name: Windows`，导出需直接调用 Godot 可执行文件并正确加引号（见上）。

---

## 3. §M2 硬验收逐条对应（acceptance_m2 共 15 节、347 条断言）

各节真实断言数（从最终运行输出统计）：

| 节 | 断言数 |
|---|---|
| 0. 数据层 / 配置加载 | 11 |
| 0b. 主场景装配 | 13 |
| 1. 生存压力（纯 PlayerStatus，advance_for_test 快进） | 33 |
| 2. 物品效果（生肉/熟肉/浆果/水壶/绷带/解毒药/药） | 16 |
| 3. 毒囊虫命中 → 玩家中毒（真实怪物攻击链） | 3 |
| 1b. 体力三档（真实玩家：跑步消耗 / 饥饿只能走） | 5 |
| 1c. 庇护所围合判定 / 篝火取暖 / 强制睡眠 / 床睡眠 / 熬夜 | 31 |
| 8. 战斗与怪物（伤害公式 / 命中 / 追击攻击返回 / 击杀经验掉落 / 昼夜数量 / 重生） | 37 |
| 9. 升级曲线 / 经验损失 / 天赋 12 项效果 / 重置 | 31 |
| 10. 死亡结算 / 死亡锁 / 复活点 / 掉落拾取 / DeathUI | 43 |
| 11. Debuff（流血 / 中毒 / 生病）与 HUD 图标 | 22 |
| 12. 存档 v2（往返 / 新增节 / v1 迁移 / 坏档拒绝） | 40 |
| 14. AI 步骤 2（状态包 / 事件包 / ActionValidator / 本地队友） | 62 |

逐条映射（编号 = `docs/m2_plan.md` §5.1）：

| # | §M2 验收条目 | 覆盖节 | 代表性真实断言输出 |
|---|---|---|---|
| 1 | 不吃饭会掉血（+口渴归零掉血、回血条件） | 1 | `饱食 60s 掉 10 → 90`、`口渴 60s 掉 14.3 → 85.7`、`精力 60s 掉 5 → 95`、`饥饿 10s 掉 10 生命 → 90`、`口渴 10s 掉 10 生命 → 90` |
| 2 | 被毒囊虫打会中毒（体力恢复减半 / 掉血 / 解毒药 / 自然到期） | 3、11 | 节 3 用真实毒囊虫远程命中链：`has_debuff("poison")` 成立、体力恢复减半；节 11：`中毒 10s：1.0/s → 90 → 80`、`中毒期间体力恢复减半（4/s）` |
| 3 | 吃生肉可能中毒（35%）；熟肉不中毒 | 2 | 生肉使用效果 hunger+18 及 35% 中毒统计、熟肉 +35 且不中毒（节 2 共 16 条） |
| 4 | 夜里没有庇护所会着凉生病；庇护所/篝火不累计；生病效应与解除 | 1c、11 | `10s（<20s）未着凉`、`冬夜野外累计 20s → 着凉（sick）`、`着凉后 cold_exposure 清零 | 0.000`、`精力<20 累计 ≥60s → 熬夜生病（sick）`、`生病：庇护所床睡精力 = 100×0.7 = 70`、`庇护所床睡同时治愈生病` |
| 5 | 精力耗尽强制睡眠（冻结输入、30s、100%/50%） | 1、1c | `精力降到 0 自动进入强制睡眠`、`30s 强制睡眠结束`、`野外强制睡眠：精力恢复到 50% | 49.937`、`庇护所内强制睡眠：精力恢复到 100% | 99.981`、`庇护所内强制睡醒驱散生病` |
| 6 | 体力与饱食三档联动；体力归零停手；0 时拒绝采集/攻击/建造 | 1、1b | 节 1 纯逻辑三档（恢复/消耗倍率/上限 ×0.5/禁跑）与体力耗尽拒绝；节 1b 真实玩家：`player_try_attack 挥击成功`（耗体力 4）、饥饿只能走（can_run false） |
| 7 | 庇护所睡眠 100% / 野外 50%；围合判定；拆墙恢复露天 | 1c | `庇护所床睡（无病）：精力恢复到 100% | 99.997`、`main.last_slept_bed == 床坐标`、围合洪泛（含门算阻挡）、拆一段墙 → 露天、篝火 3 格内不累计着凉 |
| 8 | 怪物锁敌/追杀/脱战返回；夜怪明显变多；营地不刷；击杀不立刻重生 | 8 | `返回出生点后回到 idle | state=idle`、`回到出生点附近 | 距 spawn 10.9 px`、`夜晚激活怪物数 == 25`、`白天激活怪物数 == 8`、`nc1 进入重生计时 ≈45s（怪物 def.respawn_seconds）`、`推进 47s 后 nc1 已重新刷出`、营地内无刷新点 |
| 9 | 击杀→经验→升级→天赋点→12 天赋效果→重置 | 8、9 | `击杀 nc1 → +8 经验`、`add_xp(45) → Lv2 xp5 天赋点 1`、`溢出经验 → 封顶 Lv10 xp0 天赋点 9`、`gather_speed Lv1：采集耗时 ÷1.2（2.500s → 2.083s）`、12 项天赋逐项 + 重置（节 9 共 31 条） |
| 10 | 死亡与复活 | 10 | `死亡锁 5.0s`、`死亡锁未结束：respawn_player() 被拒绝`、`死亡锁期间玩家不能移动 | dx=0.000`、`包裹内容 = wood3/stone3/fiber1`、`无床 → 复活于出生点 | 0.00 px`、`有床 → 复活于床旁 (0,+24) 附近 | 5.29 px`、`拾取掉落包裹 → wood 10 / stone 10 / fiber 5`、`拾空后掉落包裹被移除` |
| 11 | 负面状态（流血/中毒/生病；到期移除；抵抗天赋；HUD 图标） | 11 | `流血 10s：1.5/s → 掉 15（90 → 75）`、`流血 11.9s 仍在（剩余 ≈0.1s）`、`满 12s 流血到期自动移除`、`流血解除后满足条件可回血`、`生病采集耗时 ÷0.8`、`饥饿采集耗时 ÷0.6`、HUD debuff 子节点数 = 当前 debuff 数 |
| 12 | 存档 v2（往返 / 新节 / v1 迁移 / 坏档拒绝） | 12 | `version == 2（SAVE_VERSION）`、`player 五值还原 77 / 66 / 55 / 88`、`debuff 还原：中毒仍在`、`monsters 还原：活动怪 dog1 重新出现`、`dog1 血量还原 45-10 = 35`、`v1 合法存档 load_game() 返回 true（自动迁移）`、`v1 迁移：背包恢复 wood5 + stone_axe1`、`v1 迁移：建筑恢复 1 座（workbench）`、`坏档读取失败不改变当前内存状态（day 仍为 3）`（6 类坏档 + 版本 99） |
| 13 | 数据驱动（Config.load_all 通过；计数；坏数据报错） | 0 + acceptance_m1 | 节 0：`items = 25`、`recipes = 15`、`monsters = 5`、`spawns = 25`、`talents = 12`、`resources = 7`、`ai_config.whitelist 15 项`、`action_schema 已加载`；坏数据用例（`[Config] 配置校验失败`）沿用 M1 并在错误门白名单中 |
| 14 | AI 步骤 2（headless） | 14 | `快照含 13 个约定字段`、`world_state 定频产出快照`、`事件包含 monster_killed 与 monster_aggro`、`白名单 15 项与 schema action.enum 完全一致`、`15 个白名单动作的合法示例全部通过校验`、`11 类非法动作全部被 ActionValidator 拒绝`（例：`$.action = set_hp`）、`HUD 队友行在屏幕内有实际尺寸 | size=(340.0, 30.0)`、`跟随：玩家远离 430px → 队友 6s 内跑到身边 | 终距 96.0 px`、`gather 姿态：队友采集到资源（物品数 0 → 2） | 361 帧（6.0s）`、`attack 姿态：队友主动攻击并打伤夜行虫 | 用时 0.2s，hp=24.0`、`retreat 姿态：队友远离威胁（距离 274 → 469 px）`、`cycle 1..5 → follow/gather/attack/retreat/auto`、`ai_action_issued 已发出多次 | 72 次`、`ai_action_issued 全部 ok == true（非法 0）`、`agent._submit(非法 set_hp) 被拒`、`scripts/ai/*.gd 源码不含 SaveSystem / save_game / load_game / FileAccess`、`队友活动全程未触发存档` |

---

## 4. M1 回归结果与合理扩展

- 结果：`== ACCEPTANCE M1: ALL PASS (PASS 253 / FAIL 0) ==`（M1 原 249 条；新增 4 条来自 v2 存档新节断言）。
- `tools/acceptance_m1.gd` 只做以下「合理扩展」，M1 逻辑断言 0 放宽：
  1. 数据规模随里程碑更新：`items == 25`、`recipes == 15`、`resources == 7`（M1 为 8 / 5 / 3）；结构与校验逻辑断言不变。
  2. 存档版本断言 `version == Constants.SAVE_VERSION`（=2），并追加 v2 新节存在断言（`progression` / `monsters` / `companion` 为 Dictionary，`player.status` 存在）。
  3. 集成段开头调用 `main.monsters.set_spawning_enabled(false)`：排除 M2 新增野怪对 M1 采集/建造固定耗时断言的干扰。
  4. 新增 `_topup_status(player)` 辅助：在 M1 的采集 / 制作 / 建造等固定耗时步骤前把饱食/口渴/体力/精力补满，避免 M2 生存压力（体力耗尽中断采集、饥饿减速）改变 M1 的耗时断言；不改任何断言数值。
- M1 自测脚本 `_selftest_t1..t6.gd` 保留在 `tools/`；本轮以 `acceptance_m1.gd`（253 项）作为回归依据，t1–t6 未逐条重跑（其中与 M2 直接相关的计数/版本断言在集成阶段已同步并在当时通过）。

---

## 5. 数据与口径落地（`data/*.json`）

| 文件 | 落地内容 |
|---|---|
| `status.json` | M1 消耗速率保留；新增 `m2` 节：掉血/回血（starving/dehydrated 1.0 dps、回血 0.5/s 延迟 8s 且饱食≥60 口渴≥30）、体力消耗 `{run_per_sec 6, attack 4, gather_per_sec 3, build 5, craft 3, cook 2}` 与三档阈值（30/60）、`starving_action_slow_mult 0.6`、`energy{low_threshold 20, forced_sleep_seconds 30, shelter_sleep_ratio 1.0, wild_sleep_ratio 0.5}`、`cold{chill 20s, recover 2, warmth_radius_cells 3, overtime_energy_threshold 20, overtime_seconds_to_sick 60}`、`shelter{max_cells 400, max_distance_to_bed_cells 3}`、`combat{unarmed_damage 6, crit_base_chance 0.05, crit_mult 1.5, default_attack_cooldown 0.5, default_reach 72}`、`debuffs{bleed 12s/1.5dps, poison 20s/1.0dps/stamina_regen_mult 0.5, sick 240s/stamina_cap_mult 0.7/sleep_energy_mult 0.7/gather_speed_mult 0.8}`、`death{lock_seconds 5, xp_loss_ratio 0.2, material_drop_ratio 0.3, respawn_stat_ratio 0.5}` |
| `item.json` | 物品 8 → **25**（新增 herb / raw_iron / beast_armor / pure_crystal / venom_sac / berry / raw_meat / cooked_meat / bandage / antidote / medicine / waterskin / stone_pickaxe / torch / spear_wood / spear_stone / iron_knife）；堆叠：材料 20、兽甲/纯能结晶 10、绷带/药 10、建筑物品 5、工具/武器/水壶 1 |
| `recipe.json` | 配方 5 → **15**：原 5 条不动，新增 stone_pickaxe / waterskin / bandage / antidote / medicine（needs_workbench）/ spear_wood / spear_stone / iron_knife（needs_workbench）/ torch / cook_meat（needs_campfire，craft_seconds 1.6）；水壶类配方用 `waterskin_charges` 扣份数不扣整只壶，失败回滚恢复 charges |
| `world.json` | 新增资源种类 3 → 7：herb_plant / berry_bush / iron_ore / spring（水源点，按 E 灌满水壶 charges=3，不枯竭）；地图新增危险区与污染边缘（tile_danger / tile_pollution），营地 (32,32) r=6 不刷怪 |
| `monster.json` | 5 种怪物 × 25 个刷新点（白天激活 8 / 夜晚激活 25）；每只带 `respawn_seconds`（夜行小兽 45s 等）、`xp`、`drops`、`effect/effect_chance`（毒囊虫 100% 中毒、重甲巨兽/污染区掠食者 100% 流血） |
| `talent.json` | 3 线 × 4 项 = **12 天赋**，每项 1–3 级，字段 `id/name/desc/effect_key/op/per_level/max_level/icon` |
| `ai_config.json` | `mode: local`；`whitelist` 15 项；`companion{id companion_ahe, name 阿禾, max_hp 100, follow_distance_px 140, follow_run_distance_px 320, attack_radius_px 300, gather_radius_px 260, pickup_radius_px 220, retreat_hp_ratio 0.3, think_interval_sec 0.2, respawn_seconds 20, eat_hp_ratio 0.6}` |
| `action_schema.json` | draft-07 子集：`action` enum = 白名单 15 项；`params`（≤6 属性：target_id/target_kind/position/item_id/build_id/stance/message/reason/confirm）；顶层 `required: [action, params]`，`additionalProperties: false` |

接口（按 `docs/m2_plan.md` §3 落地）：`PlayerStatus`（§3.4 全量字段/方法/信号 + `get_save_state/apply_save_state` + 仅 group `player` 的实例镜像 EventBus）；`Progression` autoload；`Combat` / `Monster` / `MonsterManager` / `LootDrop`；`ActionValidator` / `WorldStateBuilder` / `CompanionAgent`（extends PlayerController）/ `CompanionManager` / `bt.gd`；`TalentUI`（T）/ `DeathUI`；新输入 `use_item`(Q) / `toggle_talent`(T) / `toggle_companion`(G) / `cycle_stance`(Y)。

存档：路径仍 `user://save_v1.json`，`version = 2`；顶层 `version / saved_at / time / player{pos,inventory,status,last_slept_bed} / buildings / progression / monsters{spawns} / companion`；物品槽新增可选 `charges`（缺省 -1，向后兼容 M1 存档）；v1 旧档自动迁移（新字段默认值，不丢 M1 数据）；坏档 / 版本非 1/2 拒绝并保持内存状态不变。

AI 步骤 2 实现口径说明（与计划命名的对应）：计划 §2.7 中的「`AIDirector.submit_action` 校验→重试（2 次）→回退 `idle`」与「`AIActionExecutor` 语义校验」实际落在 `CompanionAgent._submit()`（`ActionValidator.validate_config_action` + 语义校验 `_semantic_ok`；失败记 `invalid_count`、不覆盖 `current_action`、不发 `ai_action_issued(ok=true)`；`action_log` 环形 ≤64 条）；快照/事件包由 `WorldStateBuilder` 提供（快照 1.0s、事件包 0.25s、`max_events=32`、13 个顶层字段，示例见 `docs/ai_state_packet_example.json`）。

---

## 6. 缺陷修复记录（集成与验收期间发现并修复的真实缺陷）

| # | 现象（验收/自测暴露） | 根因 | 修法 | 位置 |
|---|---|---|---|---|
| 1 | 运行刷 154 条 `The object does not have any 'meta' values with the key 'X'` | `_gv` 对 Object 调 `get_meta(key, null)`（`get_meta` 只有 1 参，缺键即报错） | `if v == null and obj is Object and (obj as Object).has_meta(key): v = obj.get_meta(key)` | `scripts/ai/world_state_builder.gd` |
| 2 | 「命中后武器耐久 40 → 39」FAIL；`_durability_tick` SCRIPT ERROR | `item.get("durability", Constants.NO_DURABILITY)` 双参调用（Object.get 只收 1 参，返回 null） | 改 1 参 `item.get("durability")` + null 判断 | `scripts/combat/combat.gd` |
| 3 | 存档 monsters 节 `{"spawns":{}}`，读档 dog1 消失 | `main` 未把 `MonsterManager` 加入 `group monster_manager`，`save_system` 取不到 | `_build_monsters_and_ai_world` 补 `monsters.add_to_group(Constants.GROUP_MONSTER_MANAGER)` | `scripts/main.gd` |
| 4 | 收起队友后 HUD 队友行仍显示 | `despawn_companion` 先 `queue_free` 后发信号，HUD 刷新时节点仍在 `companion` 组 | 先 `remove_from_group(GROUP_COMPANION)` 再 `queue_free` | `scripts/ai/companion_manager.gd` |
| 5 | nc1 重生计时 60s（应 45s）；推进 46s 未重刷 | `on_monster_died` 从刷新点条目读 `respawn_seconds`，该字段实际在怪物 def 里，缺失时兜底 60 | 刷新点无则回落 `cfg.get_monster_def(type_id).respawn_seconds`，再兜底 60 | `scripts/monsters/monster_manager.gd` |
| 6 | 清理怪物节点后报 `Invalid type in function '_is_target_valid' …(previously freed)`；`Trying to assign invalid previously freed instance`（hud） | `interaction_target` 持有已释放节点，形参声明为 `Node` / 直接赋给 `Node` 变量 | 形参/局部改 `Variant` + `is_instance_valid()` + `is Node` 判定 | `scripts/player/player.gd::_is_target_valid`、`scripts/ui/hud.gd::_refresh_prompt` |
| 7 | **截图自检发现**：05 截图里 HUD 没有「阿禾」状态行 | `_companion_row` 只设了 `offset_bottom=-88`、`offset_right=-300`，没设 `offset_top`（bottom-left 预设下 top=0 → 整行落到屏幕底边外且宽度为负） | `offset_left=16, offset_top=-288, offset_bottom=-258, offset_right=356`（贴在 5 行状态条上方）；acceptance_m2 增补断言 `size.x >= 150 且 size.y >= 16`（实测 `(340.0, 30.0)`） | `scripts/ui/hud.gd::_build_companion_row`、`tools/acceptance_m2.gd` |
| 8 | **截图自检发现**：姿态已切到「战斗」，HUD 仍显示「自动」 | HUD 读的是队友角色节点上的 `stance` 字段（spawn 时的快照），`set_stance` 只更新 `CompanionManager.stance` 与 `agent.stance` | HUD 改为优先读 `group companion_manager` 的 `stance`，并把内部键映射为中文（自动/跟随/采集/战斗/撤退） | `scripts/ui/hud.gd::_refresh_companion` |
| 9 | **截图自检发现**：营地内「战斗」姿态的队友站在野犬旁不挥击（野犬 hp 保持 45） | 队友的 `attack` 意图在 `_process_interaction` 中与玩家同权：附近有建筑/交互目标时被 `hold_interact` 劫持，走不到 `Combat.player_try_attack` | `group companion` 的 `attack` 意图只走「近战（`ai_attack_only`）」，不再兼职长按交互；队友采集/拾取走的是 `interact` 意图。修复后复测野犬 45 → 35，攻击日志正常 | `scripts/player/player.gd::_process_interaction` |
| 10 | `_selftest_m2_survival.gd` 两条 `String formatting error: unsupported format character`（断言仍 PASS 但 stderr 有 ERROR） | 格式串里 `50%（` / `100%（` 的 `%（` 被当作格式符 | 改为 `50%%（` / `100%%（` | `tools/_selftest_m2_survival.gd`（_t7_forced_sleep） |
| 11 | acceptance_m2 首轮 18 条 FAIL（脚本自身场景/期望错误） | ① nc1 只在夜晚激活，测试切相位没同步管理器 `_phase` 导致重生计时不推进；② 读档后调用 `set_spawning_enabled(false)` 会清空全部场上怪，把刚还原的 dog1 也清了；③ 庇护所拆墙角点时 4 邻域洪泛内外不连通，并未形成缺口；④ 带病在庇护所床睡实际回 100×0.7=70（原期望写 100）；⑤ 流血 10s 后剩余 2.0s 直接快进 2.49s 已到期；⑥ 有床复活实测距目标 5.29px（碰撞退挤，容差 1.5 过紧）；⑦ 存档还原 hp 含 2 帧自然回血 +0.1（容差 0.05 过紧）；⑧ 撤退场景最初把玩家放在队友与怪之间，撤退会朝玩家方向回跑导致距离不变小 | 逐条修正测试场景/期望：切夜相位（直接写 `mm._phase` 避免 `_sync_phase` 刷出 24 只干扰计数）；读档后只写 `spawning_enabled=false` 不清场；改拆非角点墙 `cs+(2,0)`；带病床睡期望 70 并治愈；流血改为 1.9s 仍在 + 0.35s 到期；容差放宽到 10px / 0.8；撤退场景把玩家放到威胁另一侧 900px 处（`safe+(900,0)`） | `tools/acceptance_m2.gd` |
| 12 | 收尾核对发现：计划 §2.6 的「倒计时结束后按 R/Enter 也可复活」未实现（只有按钮点击） | DeathUI 没有键盘兜底 | 增补 `DeathUI._unhandled_input`：显示中且按钮已启用时 KEY_R / `ui_accept` 走同一 `_on_respawn_pressed` 入口；补后复跑 `_selftest_ui_m2`（30/0）与 `run_acceptance.ps1`（253 + 347 全 PASS），并重新导出 exe | `scripts/ui/death_ui.gd` |

---

## 7. 截图自检（`docs/screenshots_m2/`，6 张，1280×720）

截图脚本：`tools/capture_screenshots_m2.gd`（窗口模式；运行时注入演示建筑/背包/状态，先删档、结尾再删档）。

```powershell
& .\tools\_g.ps1 150 --path D:\GameDev\project\ashland --script res://tools/capture_screenshots_m2.gd
```

运行输出（节选）：6 张均 `shot saved: … (1280, 720)`，无 ERROR / WARNING；`[capture_m2] death: hp 51.0 -> 0.0 dead=true loss={ "xp_lost": 33, "items_dropped": [wood 5, stone 4, fiber 1, plank 3, stick 1], "lock_seconds": 5.0, "remaining": 4.63, "at_bed": false, "respawn_point": (2080.0, 2080.0) }`；`[capture_m2] fight: comp=(2187,2073) dog=(2233,2061) dist=47 dog_hp=45 log_tail=[pickup, attack, attack]`；`[capture_m2] crafting scroll -> 698 / max 698`。

逐张 Read 自检结论：

| 文件 | 自检结果 |
|---|---|
| `01_survival_hud.png` | ✅ 白天营地：左上「Lv 3 + 经验条 25/110」、病 debuff 图标带「240s」倒计时、左下 5 条状态（生命 72/120、饱食 38/100、口渴 30/100、体力 70/84（病上限 84=120×0.7）、精力 55/100）、底部 8 格快捷栏含 M2 新道具（熟肉、水壶）选中石斧、右下手持面板（石斧+耐久条）、右上昼夜表盘「第 1 天 · 白天 · 剩余 06:59」、篝火/工作台/木墙/木门/床/箱布置自然；无破图、无重叠错位 |
| `02_talent_panel.png` | ✅ 木框羊皮纸大面板：标题「天赋 · 成长」，头部「Lv 6 135/300 可用天赋点 0 + 重置天赋」，三列（生存线/战斗线/工艺线）12 张卡片各带图标、等级 0/3–1/3、圆点 ●○○、当前效果文字与「+」按钮；已加点项（生命上限 1/3、体力上限 1/3、近战伤害 1/3、采集速度 1/3、暴击率 1/3）文字正确；半透明压暗遮罩正常；无溢出/截断 |
| `03_combat_night.png` | ✅ 夜晚（CanvasModulate 变暗 + 篝火暖光范围 + 暗角），夜行小兽（黄眼，带红色血条）与荒原野犬（红眼）贴身玩家，玩家朝向怪物挥击（体力 116/120 已扣一次攻击 4），HUD 生命 59/120 显示受击掉血，表盘「夜晚 · 剩余 03:30」；无穿帮 |
| `04_death_ui.png` | ✅ 全屏暗红压暗遮罩 + 居中木框面板：「你死了」红字、副题「意识沉入灰烬……」、损失明细「损失经验：-33 / 掉落原地：木材 ×5、石头 ×4、纤维 ×1、木板 ×3、木棍 ×1 / 工具、武器、防具、兽甲与建筑保留」、「5 秒后可重生」倒计时与灰色不可用按钮「在出生点醒来」；背景 HUD 被压暗可见；底部提示「按 E 拾取遗留物资」；文字全部可读无溢出 |
| `05_companion_ai.png` | ✅ 夜晚营地：队友「阿禾」（青绿上衣）在篝火旁迎击荒原野犬（相距 47px，不重叠、y-sort 正确）；左下出现 HUD 队友行「阿禾 战斗 [绿色生命条]」（位于 5 行状态条上方，不与状态条重叠）；toast 依次显示「你在出生点醒来」「阿禾加入了队伍（G 收起）」「拾取了 木材 ×5、石头 ×4、纤维 ×1、木板 ×3、木棍 ×1」「阿禾姿态：战斗」；首次自检发现的两个 HUD 缺陷（行不可见、姿态不刷新）已修复并复拍确认 |
| `06_crafting_m2.png` | ✅ 背包/制作面板（木框羊皮纸）：左侧 24 格含 M2 新物品图标（草药、果实、生肉、粗铁、毒囊、兽甲等）；右侧配方列表已滚到底，展示 M2 新配方「木矛 / 石矛 / 粗铁刀 / 火把 / 烤肉」及各自材料需求与「可制作」状态；滚动条可见；无溢出 |

临时裁图（`_tmp_crop_05.png`、`_tmp_crop_06.png`）复核后已删除。

---

## 8. 遗留问题与已知边界（如实列出）

**按计划属 M3 或本里程碑 Out（未做属预期）：**
1. 怪物无寻路：直线追击，墙体可挡但不会绕路；怪物不攻击建筑（无建筑耐久破坏）。
2. `Monsters` 节点挂在 `World` 下，未与 `Entities` 共用同一 y-sort 容器（怪物与个别建筑/角色的前后遮挡靠坐标近似，不影响玩法）。
3. 远程武器（弓/箭）、防具装备栏（兽甲仅作为 `keep_on_death` 材料进背包）、储物箱真实存储、木门可通行占位（M1 遗留）、净化装置/纯能结晶用途。
4. AI 只实现 `mode: local`（本地行为树 + 状态包 + Schema 校验 + 白名单），未接任何真实 API/BYOK/记忆层/人设卡/Token 面板（AI 步骤 3–4，M3）。
5. 状态包 `tasks` 字段当前恒为空数组；`nearby_entities` 等字段按最终实现输出（示例见 `docs/ai_state_packet_example.json`）。
6. AI 的「重试 2 次→回退 idle」与语义校验落在 `CompanionAgent._submit`，而不是计划里暂拟的独立 `AIDirector` / `AIActionExecutor` 类（对外接口与验收行为一致）；`action_log` 上限 64 条。
7. 队友与玩家共用 `Progression` 天赋效果（`get_attack_damage` 等读全局天赋），属共享成长口径。

**实现细节/边界：**
8. 队友在「攻击」意图之外的其它意图下仍可能与营地设施交互（如自动姿态顺手碰到资源点）；这是同权意图接口的预期表现，非缺陷。
9. 玩家 `apply_save_state` 在 `Progression` 尚未恢复时会先按当时上限 clamp 五值（仅当存档生命 > 当时上限的极端情况会出现压值，读档顺序下正常流程不触发）。
10. 验收错误门对 `[SaveSystem]` 的三类坏档告警做了 Step 3 白名单（验收脚本「坏档拒绝」用例故意触发）；对 `[Config]` 坏数据告警沿用 M1 白名单。
11. 美术小瑕疵：`raw_meat` 图标的骨棒末端略偏蘑菇形（不影响识别，后续可重绘）；`docs/m2_art_preview.png` 为 46 张新图接触表。
12. 未做真机人工长时间试玩；以 headless 自动验收（347+253 条断言）+ 窗口模式 6 张截图 + 导出 exe headless 冒烟作为验证手段；无音效、无采集/建造/攻击帧动画（M5+）。
13. M1 自测 `_selftest_t1..t6.gd` 本轮未逐条复跑（回归以 `acceptance_m1.gd` 253 项为准）。

---

## 9. 交付物索引

**文档**
- `docs/m2_plan.md`（计划 / 数值裁定 / 接口契约 / 验收清单）
- `docs/m2_acceptance_report.md`（本文件）
- `docs/ai_state_packet_example.json`（状态包示例）
- `docs/m2_art_preview.png`（M2 新美术接触表）
- `docs/screenshots_m2/01..06 *.png`（6 张）
- `README.md`（已更新 M2 键位 / 口径 / AI 步骤 2 / 截图路径）

**数据**：`data/{status,item,recipe,world,monster,talent,ai_config,action_schema}.json`

**脚本**
- 核心/autoload：`scripts/core/constants.gd`、`scripts/autoload/{config,event_bus,progression,save_system,game_time}.gd`
- 玩家/生存：`scripts/player/{player,player_status,interaction_area}.gd`、`scripts/controllers/{player_controller,human_controller}.gd`
- 战斗/怪物：`scripts/combat/combat.gd`、`scripts/monsters/{monster,monster_manager}.gd`、`scripts/world/loot_drop.gd`
- 物品/制作/世界/建造：`scripts/items/item_instance.gd`、`scripts/crafting/crafting.gd`、`scripts/world/{world,resource_node}.gd`、`scripts/building/{building_manager,build_mode}.gd`
- AI：`scripts/ai/{action_validator,bt,world_state_builder,companion_agent,companion_manager}.gd`
- UI：`scripts/ui/{hud,crafting_ui,build_ui,inventory_ui,talent_ui,death_ui}.gd`、`scenes/ui/{talent_ui,death_ui}.tscn`
- 主装配：`scripts/main.gd`

**美术**：`tools/gen_m2_art.py` + `assets/art/*`（46 张新图）

**测试/工具**
- `tools/run_acceptance.ps1`（Step1 import + Step2 acceptance_m1 + Step3 acceptance_m2 + 严格错误门）
- `tools/acceptance_m1.gd`（253）、`tools/acceptance_m2.gd`（347）
- `tools/_selftest_m2_survival.gd`（110）、`_selftest_m2_combat.gd`（39）、`_selftest_ai.gd`（74）、`_selftest_ui_m2.gd`（30）、`_selftest_t1..t6.gd`
- `tools/capture_screenshots_m2.gd`、`tools/capture_screenshots.gd`、`tools/gen_m2_art.py`、`tools/_g.ps1`

**可执行产物**：`build/ashland.exe`（124,179,400 字节，2026-12-19 04:20:33，最终代码导出并 headless 冒烟 exit 0）