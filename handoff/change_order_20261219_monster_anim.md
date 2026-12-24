# 变更单 · 怪物动画与打击感接入（策划 → 程序）

> 提出：策划·阿策｜2026-12-19｜回应：`handoff/monster_style_motion_v1.md`（美术提案）§4 给 planner 四项
> 隔离约定：策划本批只写 `src/data/monster_anim.json` + `src/tools/_selftest_monster_anim.gd` + 契约/交接文档；怪物脚本/场景/断言/公共文件由 dev 代改，全量验收 PASS 才合入。

## 1. 策划已定稿（可直接读）
- `src/data/monster_anim.json`：双阵营归属、每怪状态集（idle/move/attack 三段或 cast 三段/hit/death）、帧数/帧速/步幅、前摇/判定/后摇秒数、硬直、击退倍率、顿帧分级、屏震、玩家击退、死亡时长。
- 自测 `_selftest_monster_anim.gd` 实测 **PASS 68 / FAIL 0**：攻击三段和=monster.json attack_cooldown（DPS 不变）、远程虫 cast 出手帧事件、阵营恰好覆盖 5 怪无虚构、死亡帧/fps 自洽、玩家不锁输入。
- `contracts/status_values.md` §5.5 已同步速查表。

## 2. 对美术提案四项的裁决
1. **状态集与时序**：按 monster_anim.json 定稿（初值，host 试玩后可调，调值只改 json）。判定只在 attack_active / cast_release 事件帧开启，距离对齐现行 attack_range。
2. **重量级分级**：做。light（小兽/虫）/medium（野犬）/heavy（巨兽/掠食者）；顿帧 30/45/70ms、暴击×1.5 封顶 90ms；击退倍率 1.0/1.0/0.9/0.5/0.7；屏震仅重击 3px/0.12s 设置可关。
3. **亚种/精英/昼夜变体**：本批不做（variants_this_batch=false）。未来立项走新怪物 id + 刷新/数值/掉落差异 + 变更单，不混入 P1 样板。
4. **阵营与绿洲边界**：确认。native=小兽/野犬/巨兽（暖枯系、无发光晶簇脓泡）；blight=毒囊虫/掠食者（紫绿病态增生）；掠食者晶簇冷青内芯例外保留（掉落 pure_crystal 的语义）。绿洲本批不新增怪。

## 3. 请 dev 出最小接入方案（提案 §3 第 2 步）
1. 怪物静态 Sprite2D → AnimatedSprite2D/SpriteFrames（或图集+AnimationPlayer），帧格/目录/manifest 约定由 dev 定；锚点沿用 bottom_center_inset6，朝左 scale.x 翻转，Y-sort 与 shadow_blob 不随帧漂移。
2. 动画事件：melee_hit / projectile_spawn_poison 帧事件驱动判定与投射物（毒 effect_chance=1.0 不变）；移动播放速率=当前移速/speed，stride_px 联调防平移滑步；idle↔move 短过渡不硬切；受击暂停移动循环播 hit，位移走击退曲线（KNOCKBACK_SPEED 140 基线×knockback_mult）。
3. 命中反馈组件：闪白 modulate、顿帧、击退、硬直、飘字、Fx/音效、可选屏震（设置项）；玩家受击不锁输入。
4. Config 加载 monster_anim.json + 校验器（可复用自测判据）；断言升级只升不删不放宽；_selftest_monster_anim.gd 挂验收新步骤。
5. 排期：P1 掠食者动作样板先实拍达标（host 签字），再批量到其余四怪；P2 静态单帧可先按双阵营色板推进。

## 4. 不变量（硬门）
collider_radius 14/17/18/26/26、attack_range、attack_cooldown 总周期、damage、drops、respawn、aggro/leash 全部不变；本单只加"手感层"，不改战斗数值。