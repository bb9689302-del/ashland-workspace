---
id: A-123-ART
title: S2.1 全新 UI 框架 + 全局调参面板 + 桌面游戏入口 交付回执（美术线 / 工程线 / 主管汇总）
ver: v1.0
date: 2027-01-02
owner: 豆包/art（主管汇总；美术 UI kit 线 + 工程线）
status: delivered_pending_host_acceptance（已交付待 host 实机验收；无 .git，证据 sha256 见 gate manifest）
judge: host 2027-01-02 新派单（全新 UI 框架 / 全局调参面板 / 更新桌面入口；聊天转派未编号 T）；T-099 纪律；LAW-1301 v2.2 / LAW-1210 / LAW-1702 / LAW-1104 / 56 号数据分离
supersedes: []
superseded_by: null
---

# A-123-ART · S2.1 全新 UI 框架 / 调参面板 / 桌面入口 交付回执（2027-01-02）

> 派单：host 2027-01-02 聊天新派单（三事：全新 UI / 全局调参面板 / 更新桌面入口）＋工程线、美术线并行。纪律：唯一可写源 `D:\Ashland_Full_20261230`；数值文案只进 `project\config\*.json`；新代码零业务数值；不引入 .tres；占位显式标注不冒充；不改 legacy `ui/`、`main.gd`、`scenes\main.tscn`、旧 systems/bridge/旧 config；新 gate `S2.1_ui_20270102` 不覆写旧 gate。

## 1. 结论

- **全新 UI 框架已落地并成为主入口**：`project.godot::run/main_scene` 由 `scenes/main.tscn` 切到 **`res://scenes/s2_app.tscn`**（新启动壳 `s2_app.gd` + 新命名空间 `ui_s2/` 11 个 gd + `systems/s2/` 3 个 gd）；legacy 一件未改，旧测试按路径加载 `main.tscn` 不回归。独立承载 **主界面/HUD（含暂停菜单）｜API 配置｜搭子角色设定** 三界，互不挤一屏。
- **全局调参面板已落地**：右下悬浮钮（可拖动、不挡操作，位置存 `user://`）+ F9 开关，仅调试可见（`OS.is_debug_build()` 或启动参数 `--tuning`）；**32 项**参数分 3 组（世界生成 13 / 实时表现 3 / 步7预留 16），覆写只走 `TuningOverrides`（内存 + `user://`），**不改仓库 config 真源**，带单项还原 + 全部恢复默认。
- **桌面入口已更新并实测**：`C:\Users\86182\Desktop\烬土 Ashland.lnk` 由旧 S1 归档 bat 改为现行 S2.1 入口（Godot exe `--path D:\Ashland_Full_20261230\project\godot -- --tuning`，图标 `project\launcher\ashland.ico`）；双击实测进新 UI 标题页，进程命令行/窗口标题/全屏实拍三证在 gate。**唯一改动项**：桌面仅动这一个 lnk，其余桌面文件未碰。

## 2. 开工前取舍（已按设计契约执行，host 可否决）→ 详见 `handoff\art-design\S2.1_UI框架设计_v1.md`（REC-20270102-UI）

| 取舍 | 采用 | 备选 | 回退 |
|---|---|---|---|
| UI 与旧件关系 | 全新 `ui_s2/`（新主题/组件/路由/页面），legacy `ui/` 一行不改 | 旧件换皮（已否） | 删 `ui_s2/` 等新增件即回 |
| 主入口 | 切 `run/main_scene` → `scenes/s2_app.tscn`；`scenes/main.tscn` 原样保留；`project.godot` 只改这一行 | 启动参数分流（未用） | 还原 gate `_backup\project.godot.pre_ui` |
| 桌面入口形态 | lnk 直指 Godot exe + `--path project\godot -- --tuning`（无控制台闪窗） | 指向 .cmd（保留为兜底 `project\launcher\启动烬土.cmd`） | 按 gate `_backup\desktop_lnk_old.json` 恢复 |

## 3. 交付物（新增 / 改动）

- **设计文档**：`handoff\art-design\S2.1_UI框架设计_v1.md`（结构树/路由/组件/调参表/验收/回退）；`handoff\art-design\S2_UI视觉方向_v1.md`（美术线，≤1 页）；`handoff\engine-arch\交付_S2.1_步1_世界地基_20270102.md` §9（工程线：UI 壳/调参/桌面入口/两轮修复/回退）。
- **config（新 5 张，全 JSON）**：`s2_ui_theme.json`（palette/fonts/字号/间距/圆角/时长/9-slice 边距/各页几何/四值色表）、`s2_ui_text.json`（全部 UI 文案）、`s2_ui_screens.json`（路由表：title/pause/api/persona）、`s2_ui_tuning.json`（32 项调参规格）、`s2_app.json`（窗口/镜头/占位/API/搭子/调参门控）。`hardcode_whitelist.json` 追加新文件条目并重算 stats（备份额）。
- **代码（新）**：
  - `project\godot\ui_s2\`：`s2_ui_tokens.gd`、`s2_ui_kit.gd`、`s2_ui_page.gd`、`s2_ui_router.gd`、`s2_ui_shell.gd`、`s2_hud.gd`、`s2_tuning_overlay.gd`、`screens\s2_screen_{title,pause,api,persona}.gd`（11 件）
  - `project\godot\systems\s2\`：`s2_api_config.gd`（独立轻量 API 配置/连接测试/流水，覆盖写 `user://model_provider.json`）、`s2_companion_state.gd`（6 人设 + 7 形象 + `s2_preset` 存档段）、`s2_world_stage.gd`（三表 + 覆写 → 世界重建 + 占位标记）
  - `project\godot\s2_app.gd` + `scenes\s2_app.tscn`（新启动壳：世界舞台 + Camera2D + S2UiShell + 调参接线）
  - 测试 `tests\s2_ui_framework_test.gd`；抓图 `qa\tools\s2_ui_capture.gd`（位于 `project\godot\qa\tools\`）
- **UI 素材（美术线，程序化 PIL，26 PNG + ico）**：`project\godot\assets\ui_s2\`（9-slice：panel_frame/panel_inset、btn_{primary,secondary,danger} 三态、tab_{active,inactive}、bar_track/bar_fill、slot/slot_selected、chip、header_strip；整图：fab_ring/fab_hover、emblem、glow_soft、vignette）+ `kit_manifest.json`；`project\qa\tools\s2_ui_kit_build.py`；归档 `art\processed\20270102_s2_ui_kit\`（PNG + manifest + README sha256 + `contacts\contact_sheet.jpg`）；`project\launcher\ashland.ico`（16–256 七尺寸）+ `ashland_icon_256.png`。
- **启动器**：`project\launcher\启动烬土.cmd`（兜底）；`project\qa\tools\s2_ui_shortcut.ps1`（幂等改 lnk，只动该 lnk）。
- **工具**：`project\qa\tools\s2_ui_whitelist.py`、`s2_ui_manifest.py`。
- **改动**：`project\godot\project.godot`（仅 `run/main_scene`）；`project\config\hardcode_whitelist.json`；桌面 lnk（用户可见入口，仅此一件）。

## 4. 三个界面 + 调参面板 验收对照

| 项 | 实测 |
|---|---|
| **主界面 / HUD** | 标题页：左列暗色托底（徽标+标题+副标题+版本 chip+等宽 360 四按钮：进入荒原/搭子角色设定/API 配置/退出），右侧透出世界且占位标签隐藏；HUD：左上玩家块、右上搭子块（头像 56²+名字+人设名）各 4 条**同一 S2StatBar 组件同一色表**彩条+`v/100` 数值+「占位数据·步7接四值同表」chip；顶中「第 1 日·时段（占位）」；右上「菜单 Esc」；底部情境提示条；暂停页独立 overlay（继续/搭子角色设定/API 配置/返回主菜单/退出） |
| **API 配置** | 居中 1040×640 两栏：左表单（Provider 下拉、当前生效 provider/model 状态、Base URL、API Key 掩码 secret 输入+清除 Key、模型下拉+手填 id、超时 ms、额度/安全提示）；右 Token 流水（会话/本日汇总 + 明细滚动，双行自适应不裁切）；底部固定操作行（保存并生效/测试连接/恢复默认/返回）+ 状态文案。Key 只入 `user://model_provider.json`，不进仓库 config、日志、流水、状态；掩码只露末 4 位 |
| **搭子角色设定** | 6 核心人设卡（3×2，`slot/slot_selected` 9-slice 托底，选中橙框）+ 7 形象卡一行（头像+中文标签）+ 预览区全身立绘 front + 形象名/visual/人设说明 + 角色名输入 + LAW-1210 公平性口径（同表四值/会饿冷死/不做无敌宠物/双向守护）+ 言行通道诚实标注（`pending_card_prompt`）；点选只改 pending，**确认并保存**才写 `s2_preset`；HUD 头像/名字/人设同步刷新 |
| **调参面板** | 悬浮钮（右下 16 边距、可拖动、点击开合、F9 同开）；抽屉贴右 16、宽 440、高=视口-32，分组滚动 + 固定底部（还原/关闭）；行=标签+滑杆（可见轨道+抓手）+数值+单项还原；覆写行带「覆写」chip；reserved 行带「步7」chip；默认值读真源（种子 20270102 / 64×40 / 半径 0.28·0.26·0.30 / 占比… / 池 24 / 缩放 1.00 / fps）不拿 min 冒充；**实测生效**：`s2_world_grid.seed=777777` + `cols=40` → 重建世界（与默认态明显不同，情境提示「已按覆写参数重建世界」），`s2_app.camera.zoom`、`s2_app.camera.pan_speed`、`s2_app.render.max_fps` 即时；16 项 `reserved_step7` 已绑定旧 `TuningOverrides` 键并明标「步7接线」（当前只入覆写层，不冒充实时）；真源文件字节不变，重置清覆写后回真源 |

**调参项全表**（键 = config 点路径；`s2_ui_tuning.json` 为准）：
- 世界生成 `regen`（13）：`s2_world_grid.seed｜cols｜rows`、`zones.{oa,mu,wl}.radius`、`kind_weights.{wl,oa,mu}.{shallow_frac,blocked_frac}`、`s2_world_hooks.object_pool.max_active_per_key` —— 滑杆松手/应用→重建世界（改的是内存副本）。
- 实时表现（3）：`s2_app.camera.zoom`｜`s2_app.camera.pan_speed`（`live_camera`，即时改 Camera2D）、`s2_app.render.max_fps`（`live_engine`，即时改 `Engine.max_fps`）。
- 步7预留 `reserved_step7`（16）：`s0_event.day_cycle.{day_length_s,daylight_s}`、`s0_status.movement.{player,partner,threat}_px_s`、`s0_threat.threat.{player_unarmed_attack,attack_damage_points}`、`s0_status.hunger.decay_points_per_s`、`s0_status.stamina.regen_points_per_s`、`s0_status.temp.night_decay_c_per_s`、`s1_world.threat_spawn_s1.{wander_max,per_day_max,same_point_interval_s}`、`s1_world_runtime.spawner.tick_interval_s`、`s1_raid.raid.pre_warn_s`、`s1_world.nodes.tree.regen_days`。

## 5. 验证证据（gate `project\qa\gates\S2.1_ui_20270102\`）

- **UI framework 测试**：**PASS 58 / FAIL 0**（`s2_ui_framework_test.json`；含配置缺键=0、分层/路由、HUD 8 条同组件同色表、API 掩码/只写 user:// 临时覆盖/真源字节不变/假 key 不进流水与证据、搭子 6+7/默认/非法拒绝/确认才落盘/重读一致、调参覆写生效与还原/真源不变/debug 门控、main_scene 切换且 legacy `main.tscn` 仍可实例化、kit 26 PNG 全可 load、无新增 .tres、**逐页视口拟合断言**）。主管已独立复跑：58/0。
- **数据分离**：**55 / 0**（`data_separation_test_result.json`；86 文件 / 2445 命中 / 1850 白名单条目，`unregistered=[]`，stale 20 条仅行号漂移 warning）；主管已独立复跑：55/0。
- **兼容回归**（`regress_summary.json`）：foundation 38/0、model_ui 67/0、s2_preset 52/0、s1_esc_menu 20/0、s1_hud 35/0、s1_wire 50/0；`tuning_panel_test` 20/2 为 **legacy S0/S1 基线遗留**（`fixture_wp9` 无 threat_spawn 表），非本批引入，未改任何 legacy 文件。
- **`--import`**：0 ERROR / 0 SCRIPT ERROR（`import_log.txt`）；**manifest**：files=31、evidence=69、`missing=[]`（`manifest.json`，主管已重生成）。
- **实机截图 1280×720（主管已逐张目检）**：`ui_title.png`、`ui_hud.png`、`ui_pause.png`、`ui_api.png`、`ui_persona.png`、`ui_tuning.png`（默认真源值）、`ui_tuning_regen.png`（seed 777777/cols 40 覆写重建，与 hud 明显不同）、`ui_toast.png`；每张 `fit_checks.ok=true / out_of_bounds=[]`，`hud_bars._count=8`，26 纹理加载；逐图状态 `ui_*.state.json` + `s2_ui_capture.json`。
- **桌面入口实测**（`desktop_launch.json` + `desktop_launch.png`，1920×1080 全屏实拍）：lnk Target/Arguments/WorkingDirectory/Icon/Description 已更新；`Start-Process` 启动后进程命令行=`"...Godot_v4.8-stable_win64.exe" --path "D:\Ashland_Full_20261230\project\godot" -- --tuning`（含 `project\godot`），`MainWindowTitle=烬土 Ashland · S2.1 (DEBUG)`（`(DEBUG)` 为引擎后缀），实拍窗口完整居中显示新标题页；测后已关该进程。lnk 旧值备份 `_backup\desktop_lnk_old.json`；`project.godot`/`hardcode_whitelist.json` 旧值备份在 `_backup\`。

## 6. 缺件 / 遗留 / 待 host 拍板

- **占位（不冒充）**：三生态地表仍程序色块；HUD 四值为占位（`s2_app.json::hud.placeholder_values`，标「占位数据·步7接四值同表」）；玩家/搭子为菱形占位标记（步6/7 替换）。
- **16 项 `reserved_step7` 调参**：已写覆写层，真正生效待步7 接 GameTables/威胁/日夜表。
- **API 测试连接**：`S2ApiConfig` 未满足条件（缺 key/model/base_url、local 未启动）返回 -1 不发请求；未接真实 provider 成功路径联调（步7 接 AI 时验）；默认 provider 仍按 T-099 #10 现为 `local`（步7 切 ark）。
- **待 host 拍板**：① 是否接受「切 `run/main_scene`」为新主入口（旧 main.tscn 保留可在 `project.godot` 一行改回）；② 桌面 lnk 直指 Godot exe + `--tuning` 形态是否认可（或改为 .cmd / 将来导出 exe）；③ 调参 `reserved_step7` 16 项范围是否合意、是否要加/减项；④ 窗口默认 1280×720 + 小屏自适应（fit_to_screen）是否合意；⑤ 旧 `ui/` 旧件（hud/esc_menu/model_config_ui/preset_ui/tuning_panel 等）后续清退时机（本单未动、未裸删）。
- **已知小遗留**：调参滚轮/滑杆数值标签余量可后续微调；API 页右栏下半留白；persona 形象卡文字 2–3 行略紧；`tuning_panel_test` 2 项 legacy 遗留（S0/S1 基线问题）。

## 7. 档案室同步（本单已做）

- 本回执 `30_WORK\2026-W52\回执\A-123-ART…`；`00_META\id_registry.md` A 号段 → 下一号 A-124；`00_META\进度对账表.md` 增「S2.1-UI」行；`00_META\stage_board.md` 进行中/待验证/时间线追加；`00_INDEX.md` §1 进展 + §3 最新回执指针更新。旧阶段已下沉 `80_ARCHIVE\S0_S1_failed_20270101\` 未动。

## 8. 回退

按 `handoff\art-design\S2.1_UI框架设计_v1.md` §7：还原 `_backup\project.godot.pre_ui` 与 `_backup\hardcode_whitelist.json`；删新增 `ui_s2/`、`systems\s2\s2_{api_config,companion_state,world_stage}.gd`、`s2_app.gd`、`scenes\s2_app.tscn`、新 5 张 config、新 tests/tools、`assets\ui_s2\`、`project\launcher\`；按 `_backup\desktop_lnk_old.json` 恢复 lnk。
