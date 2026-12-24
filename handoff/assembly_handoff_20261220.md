# 组装交接单 → DeepSeek（dev）2026-12-20

from：planner·阿策。host 指令：美术验收通过→策划数值/机制设定完毕→**交 dev 组装新版**。本单为组装顺序与验收口径；策划只动 rules/、data/、_selftest_*、contracts/docs/handoff 设计件，整合/公共文件/断言归 dev。

## 0. 现状基线（实测，勿引历史数字）

- 自测：`_selftest_rules.gd` **96/0**、`_selftest_monster_anim.gd` **73/0**（2026-12-20 本机 Godot 4.8 headless 复跑）。
- 全量验收 `tools/run_acceptance.ps1` 现 14 步；基线 1383 断言中 2 败为 dev mock 冷启动时序已知项（dev 修）。
- ai_config.whitelist=15（校验器硬校验 15，加 warp 必须同批升校验器+断言，否则 Config 校验失败游戏退出——已实测踩坑）。
- warp 参数键名以 dev 归一版为准：`cd_sec/trigger_dist_cells/trigger_player_hp_pct/offset_cells/invincible/fx`（rules_companion.warp_allowed 消费 trigger_* 两键）。

## 1. 美术部署（host 已批）

1. `art/raw/candidates_v2/20261220_de_environment/deploy_to_final.ps1 -Apply`（16 件同规格替换，自动备份）。
2. `art/raw/candidates_v2/20261220_remaining_art/deploy_to_final.ps1 -Apply`（49 件）。
3. 皮肤裁切复制：concept/companion_skins/<key> 的 avatar/front → `art/final/art/skins/<key>_avatar.png / <key>_front.png`（companion_skins.json 路径已按此）。
4. `--import` 后跑全量验收；截图留档 screenshots/。
5. 注意：player_sheet.png 不替换；床按 bbox≈62×51 判碰撞/Y-sort；预算条动态填充代码做；人设卡框不做纵向 9-slice。

## 2. 策划数据接线（本批新增/定稿）

| 文件 | 内容 | dev 动作 |
|---|---|---|
| data/monster_anim.json | M1 global.pack_aggro（4 格 cap4 共享脱战）；M2 armored_beast.states.charge（0.9+0.5+0.6=2.0，384px/s，伤害×1.0，事件 melee_hit@charge_impact）；M3 predator 二连（0.30+0.10+0.15+0.10+0.65=1.30，split 0.5+0.5，bleed_on=attack_active_2，事件 melee_hit_2） | monster.gd/monster_manager.gd 接状态与帧事件；DPS/判定/碰撞/掉落不变 |
| data/companion_skins.json | 7 职业皮肤三槽+provider 默认映射（可覆盖）+自由命名+无解锁 | 皮肤加载器+设置项 skin_id+存档命名字段；**名称/提供方显示名禁入运行数据** |
| data/ruin_decor.json | 遗迹贴花密度/立体装饰 7 件/z −6/−4/营地净空 | 装饰加载器（纯视觉无碰撞）；manifest 键对齐 |
| data/ai_config.json | warp 节已在；whitelist 仍 15 | **同批加 warp 入 whitelist + action_schema 枚举 + 校验器 + 断言** |
| scripts/rules/rules_companion.gd | 宏映射/warp_allowed/warp_destination | LocalBridge 消费（L1/L2 按 docs/local_llm_runtime_verify_20261220.md） |

## 3. 本地 1.5B 桥接（contracts/ai_m5b_local_addendum.md 为唯一增补口径）

Qwen2.5-1.5B Q4_K_M 默认、BYOK 可选；Ollama 开发/llama-server 打包；采样 0.65/0.9/1.15/max128/ctx1024；Prompt≤300tokens；7 宏↔白名单映射；熔断四件套（JSON 正则兜底→chat+follow、5s 无增益打断、latest_wins、显存<1.5GB CPU 回退）；记忆摘要≤200 字（RulesMemory.prompt_digest）；Token 预算三档仅约束云模式。warp 救场：CD3s/≥8 格或玩家血≤30%/身后 1 格/energy_cyan 粒子/不禁无敌。

## 4. 验收口径（只升不删不放宽）

- 两套自测挂进 run_acceptance（现 96/0、73/0）；warp 断言用 15/16 双态兼容写法已在 _selftest_rules.gd。
- 全量验收 PASS 才合入；2 处 mock 时序失败 dev 修后复跑。
- 截图验收点：主菜单 menu_bg、七职业头像卡、遗迹装饰在地表 z 序、篝火火焰叠层、预算条动态值。

## 5. 遗留（不阻塞组装）

F 地形/A 战斗图集/B3 命名头像/透明底抠图等帧格与 host 点单；Gemini 示例名立卡与否、LoRA 训练机、L1–L5 排期待 host 拍板；遗迹玩法化另开单。