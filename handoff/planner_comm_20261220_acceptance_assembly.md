# 策划沟通文档 2026-12-20（验收+定稿+交组装）

给：host 白云轩 / dev·DeepSeek / 美术·豆包。本文件只作沟通，不进游戏框架。

## 结论先行

1. **美术四批验收通过**（D/E 16 件、剩余 49 件、主角 Q 版、7 职业皮肤 21 件）：尺寸 100% 对单、目检接地/色板/语义合格；报告 docs/art_acceptance_20261220_planner.md。
2. **策划侧数值/机制已全部设定**：M1 群仇/M2 冲撞/M3 二连定稿入 monster_anim.json；companion_skins.json（7 职业纯外观、自由命名、无解锁、provider 映射仅内部）；ruin_decor.json（遗迹纯视觉刷新规则）；status_values.md §5.5/§10.5/§10.7 同步。
3. **已交 dev 组装**：handoff/assembly_handoff_20261220.md（部署顺序、接线表、warp 同批升校验器、验收口径）。
4. 自测实测：规则 **96/0**、怪物时序 **73/0**。

## 需要各位知道的两件事

- **warp 白名单踩坑已回退**：我先加 warp 进 whitelist 触发 Config 15 动作硬校验失败（游戏退出），已回退 15；warp 规则/参数/宏映射就绪，**dev 组装同批加 warp+升校验器+断言**，自测做了 15/16 双态兼容。
- **dev 已归一 warp 键名**（cd_sec/trigger_dist_cells/trigger_player_hp_pct），与 rules_companion 一致，我未再改；自测文件 dev 改版与我的新增节已合流跑通。

## 待 host 拍板（不阻塞）

Gemini 示例名立卡与否（默认不立）、LoRA 训练机显存（需 8G+）、L1–L5 与 M5-A/净化/局域网排期、皮肤是否废土旧化（现按"不大改直接用"）。