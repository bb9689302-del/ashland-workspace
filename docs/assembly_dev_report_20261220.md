# 新版组装 + 试运行 dev 报告（2026-12-20）

仓库：`D:\GameDev\project\ashland`　工程：`src\`　执行：dev·阿码

## 1. 范围与结果

| 项 | 状态 | 证据 |
|---|---|---|
| 美术部署（两批 `-Apply` + 皮肤复制 + import） | 完成 | `art\final_backup\20261220_233737_de_environment`（16）、`20261220_233738_remaining_art`（31）；`art\final\art\skins\` 14 文件；`--headless --import` exit 0 |
| 策划数据接线（monster_anim / companion_skins / ruin_decor） | 完成 | `_selftest_assembly.gd` 100/0；`_selftest_monster_anim.gd` 73/0 |
| warp 同批升级（whitelist 16 + action_schema + 校验器 + 断言） | 完成 | `config.gd` `AI_REQUIRED_ACTIONS` 16；M2 378/0；ASSEMBLY 反例断言 |
| 验收挂新步 + mock 冷启动 2 败 | 完成 | runner 18 步；本轮未复现（见 §5） |
| 导出 + 冒烟 | 完成 | `build\ashland.exe` 127,947,456 B / 2026-12-21 00:14:38 / SHA256 `A6D6B8E7323629FC9BB839D44D1E8F974FE6ED51A9E632E5870A6D096B750B24`；冒烟 exit 0 / stderr 0 |
| 试运行截图 5 项 | 完成 | `screenshots\assembly_20261220\` 8 张，逐张 Read 自检 |
| 本地 1.5B LocalBridge / 内嵌模型 | 按指示暂缓 | `ai_config.local_inference/compact/warp` 仅 Config 校验；ByokBridge B1 三键未动 |
| 交付文档 | 完成 | `handoff\dev_delivery_note_20261220.md`、`handoff\00_current_state.md` §12、本文件 |

## 2. 改动文件清单（本轮，按落盘时间）

新增：

- `src\scripts\ui\companion_skins.gd`（`class_name CompanionSkins`）
- `src\scripts\ui\skin_card.gd`（`class_name SkinCard extends Control`）
- `src\scripts\world\ruin_decor_layer.gd`（`class_name RuinDecorLayer extends Node2D`）
- `src\tools\_selftest_assembly.gd`（100 断言）
- `src\tools\capture_screenshots_assembly.gd`（窗口模式截图脚本，不入验收）

修改：

- `src\scripts\autoload\config.gd`：`AI_REQUIRED_ACTIONS` 16 动作硬校验（含 warp）；`local_inference / compact / warp` 新节校验；`get_monster_anim_config / get_monster_anim_global / get_monster_anim_def / get_companion_skins / resolve_skin_id / get_ruin_decor / get_ruin_decor_z`
- `src\scripts\autoload\event_bus.gd`：新增 `pack_call` 信号（M1 群仇）
- `src\scripts\autoload\game_settings.gd`：`skin_id` 设置项 + `get_skin_id / set_skin_id`
- `src\scripts\ai\companion_manager.gd`：命名 `set_companion_name / get_companion_name / get_companion_display_name`、皮肤覆盖 `set_skin_override / get_skin_override / get_effective_skin_id`、存档字段 `name / skin_id`、`_apply_skin` 挂 `CompanionPortrait`
- `src\scripts\ai\prompt_builder.gd`：搭子名称使用显示名
- `src\scripts\monsters\monster.gd`、`monster_manager.gd`：monster_anim 状态机、帧事件、M1 群仇 / M2 冲撞 / M3 二连、`hitstun`、`knockback_mult`、`pack_call`
- `src\scripts\ui\hud.gd`：`BudgetBarControl`（预算条动态裁剪）+ `set_ai_budget(used, limit)` + `update_ai_status` 接预算
- `src\scripts\ui\settings_panel.gd`：皮肤行 `SkinRow`（`KeybindScroll` 最小高度 150→112）
- `src\scripts\world\world.gd`：`_build_ruin_decor` / `get_ruin_decor_layer()`
- `src\scripts\building\building.gd`：建筑 bbox（床 62×51）碰撞与命中
- `src\data\ai_config.json`：仅 `whitelist` 追加 `warp`（及策划已落盘新节）
- `src\data\action_schema.json`：仅 `action.enum` 追加 `warp`
- `src\tools\acceptance_m2.gd`：白名单 16 断言；poison 等待 75 帧
- `src\tools\run_acceptance.ps1`：新增第 ⑰ `_selftest_monster_anim.gd`（180s）、第 ⑱ `_selftest_assembly.gd`（240s）

未改：`src\scripts\ai\*.gd`（除 companion_manager / prompt_builder 外）、`byok_bridge.gd`（B1 三键未动）、`src\scripts\rules\**`、`contracts\**`、策划/美术 handoff 与分析文档、`art\raw\**`。

## 3. 美术部署实测

- `20261220_de_environment\deploy_to_final.ps1 -Apply`：16 件替换；备份 16。
- `20261220_remaining_art\deploy_to_final.ps1 -Apply`：31 件替换 + 18 件新增；备份 31。
- 关键资源实测尺寸：`menu_bg.png` 1280×720；`ui_budget_bar.png` 192×24（青蓝填充段 x∈[6,117)、y∈[7,18)，x=116 为高亮列，空槽 0x7a603a）；`ui_persona_frame.png` / `ui_persona_selected.png` 256×320；`building_campfire.png` 64×64；`building_bed.png` 64×88（bbox 62×51）；`decor_ruin_column.png` 96×144、`decor_ruin_beam.png` 128×96、`decor_ruin_arc.png` 96×80。
- `player_sheet.png` 432×440 未替换（LastWriteTime 2026-12-19 12:40:27）。

## 4. 关键实现与踩坑

### 4.1 HUD 预算条 `BudgetBarControl`

- 整图原样绘制 → 用 `EMPTY_SLOT_COLOR = Color(122/255, 96/255, 58/255)` 盖平预烘焙的 62% 静态填充 → `draw_texture_rect_region` 按 `ratio` 裁切 `FILL_SRC = Rect2(6, 7, 111, 11)`。
- 踩坑：先取宽 110/高 12 会在 ~65% 处留一条白色竖线（贴图 x=116 高亮列 `d6fbff` 未覆盖）；实测列/行像素后定为 `(6, 7, 111, 11)`（y=7 为高亮顶线，y=18 已为棕色）。
- 截图实测：70000/200000 → row119 青蓝 x 22..60 共 39/111 = 0.351；160000/200000 → x 22..110 共 89/111 = 0.802。

### 4.2 `SkinCard`

- `FRAME_SIZE = 256×320`，`INNER_RECT = Rect2(50, 81, 164, 130)`，标签 y=292，选中字色 `Color(0.40,0.14,0.04)` / 常态 `Color(0.20,0.12,0.06)`（原浅色在羊皮纸上不可读）。
- `CompanionSkins.get_avatar_circle`：概念图非 RGBA8 时先 `duplicate()` + `convert(Image.FORMAT_RGBA8)`，中心裁切 170×170 圆形 + 1.5px 羽化，ImageTexture 缓存。

### 4.3 `RuinDecorLayer`

- 子节点 `RuinDecals`（z −6，holo additive alpha 0.35）、`RuinDecorYSort`（z −4，y_sort）。
- 净空：`RESOURCE_CLEAR_CELLS 1.5` / `SPAWN_CLEAR_CELLS 3.0` / `EDGE_RING_CELLS 3.0`。
- `pollution_edge`：`d > pr and d < pr + EDGE_RING_CELLS`（开区间避浮点边界），环带 50 候选格（32 sand + 18 forest）。
- 同键间距：`min_dist_cells` per-key；DFS 组合搜索 `_dfs_pick`（哈希序，预算 120000）找两两 ≥ min_d 组合，失败则最远点贪心补足 7 件；`occupied` 跨键不同格。
- 低密度保底：`density > 0` 抽样 0 件时取哈希首位合法格投放 1 件（holo 0.004×65 格期望 0.26）。
- 唯一命名：首件 key、其后 `key_2/key_3`（避免 Godot 自动 `@…@` 改名破坏前缀匹配）。
- 最终计数（固定种子）：decal holo 1 / panel 4 / pipe 2；decor column 3 / beam 2 / arc 2。位置：column (55,53)(53,61)(61,51)、arc (57,53)(51,57)、beam (30,12)(35,5)；holo (61,57)；panel (57,55)(57,60)(36,5)(31,6)；pipe (35,11)(55,61)。

### 4.4 `_selftest_assembly.gd` 修复记录

- `Config.get_monster_def` 用 `cfg.call("get_monster_def", …)`；`_validate_ai_config(bad_ai, "ai_config.json(sim-缺warp)")` 2 参。
- 真实 `PlayerStatus` 无 `last_damage` → 改收 `player.status.damaged(amount, source)` 信号验证 M1/M2/M3；M3 出血用 `has_debuff("bleed")`（第一击后 F / 第二击后 T）。
- 帧等待用 `await physics_frame`；床碰撞盒查找遍历 `is CollisionShape2D` 子节点。
- 退出时 `ObjectDB leaked 2`（AudioStreamWAV + AudioStreamPlaybackWAV，来自 `main.sfx_bank` 受击音）→ `_cleanup` 先 `stop()` + `stream = null` 再 `queue_free` main。
- `user://settings.cfg` 做字节级备份/还原，断言前后不改用户设置。
- 断言分组：Config 新节 / warp16 硬校验反例 / 皮肤 / 存档命名隔离 / ruin 计数·区域·净空·间距 / holo additive / HUD 预算条 6 断言 / bed bbox / M1M2M3 运行时。

## 5. 验收

- 命令：`pwsh -NoProfile -File .\tools\run_acceptance.ps1`（cwd=`src`），18 步约 2.5 分钟。
- 最终实跑：`logs\acceptance_20261221_001122.log` → `RUN_ACCEPTANCE: PASS`，**2138 断言 / 0 失败**。
  - 分项：M1 256 / M2 378 / M3 art 47 / mouse 23 / world 32 / fx 34 / M4 play 149 / menu 80 / items 73 / terrain 109 / BRIDGE 235 / DATA 118 / P2 170 / AGENT 165 / RULES 96 / MONSTER_ANIM 73 / ASSEMBLY 100。
  - 日志中无 `[FAIL]`（唯一命中 "FAIL" 字样的是 PASS 用例名 `invalid_json：failed +1`）。
- stderr：`logs\godot_stderr_20261221_001122.log` 共 515 行，逐 step `exit=0`；未过滤 ERROR/WARNING 0 条，余为白名单预期（step2 402 / step3 49 / step13 18 / step14 28）；step17/18 均 0 行。
- mock 冷启动 2 败：12-19 全量 `acceptance_20261219_184648.log` 的 BRIDGE 2 败，根因是测试同帧 3 次 DPAPI 抬高帧 delta 触发 HTTPRequest 超时（非 mock 冷启动），12-19 P0 已在 `_selftest_m5b_bridge.gd` 以 `_settle_frames/_prewarm_mock` 修复。本轮全量 + bridge 单跑两次均 235/0、exit 0（预热握手 tries=1 attempts=1, 62ms），未复现；本轮未改 B1 生产代码。
- 过程日志（不作 PASS 引用）：`logs\acceptance_20261220_235804.log` 首次全量，仅因 `_selftest_assembly.gd` 退出 ObjectDB 2 泄漏警告判 FAIL（已修）；`logs\acceptance_20261221_000130.log` 与 `export_20261221_0005.log` 对应最终 hud.gd 修正前构建。

## 6. 导出 + 冒烟

- `Godot_v4.8-stable_win64_console.exe --headless --path src --export-release '"Windows Desktop"' build\ashland.exe` → exit 0，`logs\export_20261221_0014.log`、`logs\export_20261221_0014_stderr.log`（0 B）。
- `build\ashland.exe`：**127,947,456 字节**，2026-12-21 00:14:38，SHA256 `A6D6B8E7323629FC9BB839D44D1E8F974FE6ED51A9E632E5870A6D096B750B24`。
- 冒烟 `build\ashland.exe --headless --quit-after 90` → **exit 0**，`logs\smoke_20261221_0014_stdout.log` 257 B / `logs\smoke_20261221_0014_stderr.log` 0 B；stdout 含 `[ByokBridge] ByokBridge 就绪：… key=无 storage=dpapi`。

## 7. 截图（`screenshots\assembly_20261220\`，8 张，逐张 Read 自检）

脚本 `src\tools\capture_screenshots_assembly.gd`（窗口模式；`force_start_in_menu` → 点 NewGameButton → dismiss onboarding → 暂停时间/清怪 → 置态 → 截图 → 清档 + 还原 settings.cfg）。

| 文件 | 验收点 | 自检结论 |
|---|---|---|
| `01_menu_bg.png` | 主菜单新背景 | 1280×720 新背景正常，左上留白无文字 |
| `02_skin_cards_7class.png` | 七职业头像卡 | 7 张 SkinCard 4+3 网格，256×320 框不拉伸，头像圆居中，深墨棕标签可读 |
| `03_ruin_decor_zorder.png` | 遗迹装饰 z 序 | 玩家位于弧壳前，column/arc/decal/holo 可见，z 序正确 |
| `04_campfire_flame_layers.png` | 篝火火焰叠层 | 石圈 + 代码火焰层清晰、玩家不遮挡 |
| `05_budget_bar_dynamic.png` (+ `_closeup.png`) | 预算条动态值 35% | 填充 39/111 px = 0.351，无残留白线 |
| `05b_budget_bar_dynamic_80.png` (+ `_closeup.png`) | 预算条动态值 80% | 填充 89/111 px = 0.802，两态明显区分 |

closeup 由 Pillow 13 从 05/05b 裁 (0,84,360,148) 3× LANCZOS 生成。

## 8. 遗留 / 待确认

1. monster_anim 的 `hitstop / screenshake / player_knockback` 纯视觉字段未接（数据保留）。
2. ruin_decor 口径：`min_dist_cells` 按同键最小间距实现；`pollution_edge` 环带含 forest 格；低密度贴花加「≥1 件保底」（均未改策划数据）——需策划确认口径。
3. 皮肤概念图非透明底（白底圆盘），待美术透明底另开单。
4. `settings_panel` 皮肤行加了后未单独截图目检设置页（自测通过）。
5. `SkinCard.INNER_RECT` 为像素估算值，02 截图目检居中。
6. LocalBridge / 1.5B 按 host 指示暂缓；`ai_config.mode` 仍 `local`；`local_inference/compact/warp` 仅 Config 校验；ByokBridge B1 三键未动。