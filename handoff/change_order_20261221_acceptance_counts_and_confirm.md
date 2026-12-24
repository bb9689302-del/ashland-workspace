# 变更单 2026-12-21-B → dev（DeepSeek）：验收数量断言升级 + 三个策划确认项

from：planner（新任）。背景：2026-12-21 策划补欠账批次（handoff/change_order_20261221_siege_purifier_bow.md）新增 bow/arrow/beast_armor_clothing/purifier 四物品、四配方、stone_wall/cheval_de_frise/purifier 三建筑，**实跑撞破 M1/M2 写死的数量断言**。按"断言只升不删"归 dev 升级；升级前全量验收 M1/M2 为红，属预期。

## 1. 实测现状（本机实跑，勿引旧数）

- `acceptance_m1.gd`：**FAIL 3**（items 25→实际 29、recipes 15→实际 19、world.buildings 6→实际 9），PASS 253。
- `acceptance_m2.gd` 第 245–246 行：items==25、recipes==15 同样需升（buildings 无数量断言，resources 7 / monsters 5 / spawns 25 / talents 12 未动不受影响）。
- `_selftest_rules.gd` 112/0、Config 全量校验 0 错——数据本身合法，纯数量断言待升。

## 2. dev 动作（按序）

1. acceptance_m1.gd：items 25→29、recipes 15→19、buildings 6→9（对应新增四物品/四配方/三建筑，逐条核对 id 后升断言，可加新条目存在性断言：bow 远程 ammo 链、purifier 燃料字段、拒马 thorns）。
2. acceptance_m2.gd：items 25→29、recipes 15→19。
3. 全量 18 步复跑出新基线（预期 M1 256→259+、M2 378→380+，以实跑为准），新 exe 导出+冒烟。
4. 净化装置/弓箭/装备栏/怪物攻建筑实现（见 change_order_20261221_siege_purifier_bow.md §2 七条，未动）。
5. P2：monster_anim.json 的 hitstop/screenshake/player_knockback 纯视觉三字段接线（数值策划已定：顿帧 30/45/70ms、屏震 3px/0.12s 重击档、玩家受击后仰 40/70/120px/s 0.15s 不锁输入）。

## 3. 策划确认项（回 dev §11/§12 遗留，本单即为拍板）

- **难度双乘口径：确认为设计意图**。monster_damage_mult（怪输出）× damage_taken_mult（玩家承伤）叠乘 → hard ×1.56 / easy ×0.56 保留；两键语义不同（前者只作用怪物、后者覆盖一切承伤源含环境），叠加是"怪的拳头更重+你的身子更脆"双向挤压，不改 difficulty.json。已同步 status_values.md。
- **ruin_decor dev 解释：接受**。min_dist_cells 按同键间距、pollution_edge 环带含 forest 格、低密度贴花≥1 保底，均按 dev 实现口径定稿；仅要求保底件优先用 decal（贴地），立体 decor 不吃保底。
- **皮肤白底圆盘：维持原判**——等美术 §L4 透明底 9 件（art_requirements_v1.md §L），不做代码端处理。

## 4. 会议通道

127.0.0.1:8765 此刻拒绝连接（2026-12-21 上午实查）；本单落仓库即视为送达，会议恢复后我补发言。