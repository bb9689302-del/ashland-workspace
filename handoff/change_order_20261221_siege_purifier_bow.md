# 变更单 2026-12-21 → dev（DeepSeek）：净化装置/弓箭/兽甲衣/石墙拒马/怪物攻建筑

from：planner·阿策。host 点名策划欠账⑤⑥，本单补齐数据+规则；**实现归 dev**，断言只升不删。

## 1. 已落盘（策划侧，自测 112/0 含 Config 校验无错）

- item.json：bow（weapon 远程 14/0.9s/320px/耐久30/ammo_item=arrow/projectile 480）、arrow（material 堆20/ammo_damage_add 4）、beast_armor_clothing（tool 型 equip.slot=armor/damage_taken_mult 0.85/耐久60/keep_on_death）、purifier（building place_id=purifier）。
- recipe.json：bow(木棍2+纤维2)、arrow(木棍1+石头1→4)、beast_armor_clothing(兽甲2+纤维2,工作台)、purifier(兽甲3+结晶1+粗铁10,工作台,3.0s)。
- world.json buildings：stone_wall(石3/hp200/格对齐/工作台)、cheval_de_frise(板2+棍2/hp80/solid/thorns 6)、purifier(hp150/半径15/fuel 1980/cap 1980/debuff×0.5/no_spawn)。
- data/siege.json：block_attack(1.5s/×1.0/毁坏重索敌)、thorns、purifier 运行口径、目标优先序。
- scripts/rules/rules_siege.gd：should_attack_building/building_damage/thorns_reflect/fuel_tick/refuel/purifier_active/in_radius/debuff_accum_mult/spawn_suppressed（纯函数）。
- placeholder/ 9 张纯色临时占位（策划越界一次仅为解锁链路，美术 §L5 覆盖后退役）。

## 2. dev 实现清单（按序）

1. **投射物系统**：bow 攻击生成箭投射物（480px/s、射程 320、命中判定同近战夹角口径改为弹道命中）；耗箭 1/射（背包无箭拒射+提示）；箭附加 4 伤害；耐久照旧。
2. **装备栏**：armor 槽读 equip 字段；兽甲衣减伤叠乘天赋 damage_resist 与难度 damage_taken_mult；耐久归零报废。
3. **净化装置**：放置即满燃料 1980；运行 tick 扣秒（RulesSiege.fuel_tick）；按 E 装填（背包扣 1 结晶→refuel）；燃料 0 停机双效果失效；monster_manager 刷新前查 spawn_suppressed（营地+所有运行中净化装置）；player_status 负面累积（寒冷/熬夜暴露+debuff _tick）乘 debuff_accum_mult；HUD/建筑提示显示燃料剩余（ UI 归 dev）。
4. **怪物攻建筑**：monster.gd 追玩家被 solid 阻挡计时（RulesSiege.should_attack_building）→ 转攻 siege 优先序最近阻挡建筑；伤害 building_damage；building.gd 受击扣耐久、毁坏移除+重索敌；拒马命中反伤 thorns_reflect（反伤致死正常经验/掉落）。
5. **石墙/拒马进建造菜单**（buildings 已含，确认 build UI 遍历无硬编码白名单）。
6. 存档：purifier 燃料/停机态、装备槽、箭堆叠进存档顶层（SAVE_VERSION 迁移归 dev）。
7. 断言增补：净化半径抑刷新、燃料耗尽停机、拒马反伤、阻挡 1.5s 转攻、弓耗箭；挂 run_acceptance。

## 3. 验收口径

需求 M3 验收原文："能造出净化装置并放置，范围内不刷怪、状态变慢、耗燃料后停机；怪物能攻击并破坏建筑，墙、门、拒马有实际作用；完整跑通采集→建造→守夜→升级→净化装置一整轮。" 截图机位：净化装置运行/停机各一、拒马反伤跳字、弓射弹道、石墙被拆。

## 4. 美术依赖（不阻塞数据合入）

§L5 成品覆盖 9 占位；§L3 怪物战斗图集到位后 dev 接 hframes6/vframes5（旧单帧退役同批）。