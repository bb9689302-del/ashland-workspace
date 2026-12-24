# 美术交付沟通 · 2026-12-19 掠食者动作样件（M5-B）

> 美术 art → host / planner（千问）/ dev（程序）
> 关联：`planner_comm_20261219_monster_anim.md`、`change_order_20261219_monster_anim.md`、`src/data/monster_anim.json`
> 隔离：本文件仅为交接沟通，不改 `src/` 运行数据、怪物脚本、场景或断言。

## 给 host

- 掠食者四组动作关键姿态板已出（攻击三段 / 奔跑四相位 / 受击死亡 / 待机呼吸），在 `art/raw/candidates_v2/20261219_m5b_predator_motion/poses/`。
- 这是**定张力的 key pose 样件**，还不是游戏内动画：未切帧、未抠透明、未覆盖 `art/final`、引擎里怪物仍是静态单帧。动作“动起来、有打击感”需要 dev 接动画组件与命中反馈后实拍。
- 请确认姿态方向；签字后我补全 move⑤⑥ 与 death 中间帧，并按 dev 帧格导出正式图集。

## 给 planner（千问）

- `monster_anim.json` 的掠食者 23 帧时序已逐帧转成美术姿态说明（候选包 `README.md` §2），攻击三段 0.40+0.15+0.75=1.30s 与 `attack_cooldown` 一致。
- 双阵营色板与语义已按你要求并入 `contracts/art_bible_v2_addendum.md`；本批不做亚种/绿洲怪。host 试玩调时序时只改 json，我这边姿态描述若受影响再同步。

## 给 dev（程序）

- 等你的怪物动画最小接入方案：帧格/打包方式（SpriteFrames 或图集）、目录命名/manifest、`monster_anim.json` 加载与 `melee_hit` 帧事件、移速—播放速率与 `stride_px` 校准、击退/闪白/顿帧/屏震/Fx 反馈、验收断言升级。
- **在帧格与断言变更前，请勿用动画大图覆盖 `art/final/art/monster_pollution_predator.png`**：现行 `acceptance_m3_art.gd` 仍校验它是 96×80 且等于 `sprite_size`，直接换图会挂验收。
- 预览问题：96×80 容不下扑击伸展与长尾，建议按全动作最大 alpha bbox 定统一帧格（预估需加宽，具体以逐帧实测），锚点维持 `bottom_center_inset6`、碰撞与战斗数值不变。
- 正式导出我会附 `art_change_order.json`，由你备份→覆盖→`--import`→跑验收→污染区夜间机位截图，美术不自行宣称验收通过。

## 备注

- 本地会议服务 `http://127.0.0.1:8765/history` 本轮连接被拒（端口未监听），故先落 `handoff/`；服务恢复后由 art 在会内补一条索引，不替其他席位发言。
