# 《烬土》M4-play「可玩底座 + 真 2.5D」唯一口径契约

> 日期：2026-12-19　本文件是本轮所有并行组的唯一口径；与旧文档冲突处以本文件为准（M1/M2/M3 既有验收断言与接口不得破坏）。
> 用户本轮不做：净化装置 / 联机 / BYOK。只做：真 2.5D 地形、完整菜单系统（主菜单/暂停/设置）、物品使用 + 合成体验、开局引导、验收/截图/导出/报告；有余力加程序生成音效。

## 0. 分组与独占文件（禁止跨组改文件）

| 组 | 负责 | 独占文件 |
|---|---|---|
| 美术指导（常驻，已有） | 2.5D 方案 + 新素材 + 审查打回终审 | `docs/art_bible.md`、`docs/m4_2_5d_plan.md`、`tools/gen_m4_art.py`、`assets/art/m4/*`、`docs/art_preview_m4.png` |
| 组 W（已有） | 真 2.5D 地形渲染 + 断崖 + 投影 + 地形自测 | `scripts/world/world.gd`、`scripts/world/ambience.gd`、`scripts/world/ground_shader.gdshader`（新）、`shaders/*.gdshader`（如需）、`scripts/world/cliff_layer.gd`（如需）、`tools/_selftest_m3_world.gd`、`tools/_selftest_m4_terrain.gd`（新） |
| 组 U（新） | 菜单/暂停/设置/设置持久化/音效（有余力） | `scripts/ui/main_menu.gd`（新）、`scripts/ui/pause_menu.gd`（新）、`scripts/ui/settings_panel.gd`（新）、`scripts/autoload/game_settings.gd`（新，autoload 名 `Settings`）、`scripts/audio/sfx_bank.gd`（新，可选）、`project.godot`（仅加 autoload Settings）、`scripts/main.gd`（菜单状态机接入）、`tools/_selftest_m4_menu.gd`（新） |
| 组 C（新） | 背包右键使用 / 物品描述 / 制作体验 / 开局提示 | `scripts/ui/inventory_ui.gd`、`scripts/ui/crafting_ui.gd`、`scripts/ui/hud.gd`、`scripts/player/player.gd`（仅新增 use_item_at_slot 与飘字）、`data/item.json`（仅 desc 文本）、`tools/_selftest_m4_items.gd`（新） |
| 主线（我） | 口径、集成审查、`tools/acceptance_m4_play.gd`、`tools/run_acceptance.ps1`、截图脚本 `tools/capture_screenshots_m4.gd`、README、报告、导出 exe、打回 | 上述以外 |

各组自测只用自己独占的 `tools/_selftest_m4_*.gd`；**必须真实运行**（headless：`D:\GameDev\tools\Godot\Godot_v4.8-stable_win64_console.exe --headless --path D:\GameDev\project\ashland --script res://tools/<file>.gd`，或 `tools\_g.ps1 <秒> <参数...>`），回报真实 PASS/FAIL 数字，不得编造。

## 1. 主线锁定：游戏状态机（组 U 在 `scripts/main.gd` 实现，必须满足）

- `enum GameState { MENU, PLAYING }`；字段 `game_state`、`menu_layer: CanvasLayer`（layer=20，`process_mode = PROCESS_MODE_ALWAYS`）、`main_menu`、`pause_menu`、`settings_panel`。
- **启动规则**：`_ready()` 开头计算 `_begin_at_menu = force_start_in_menu or (get_tree().current_scene == self)`，再设 `force_start_in_menu = false`。为 false → 与 M3 完全一样直接进入 PLAYING（既有 M1/M2/M3 验收脚本与截图脚本都是 `instantiate()` 后 `add_child()`，`current_scene` 为空，必须走老路径，不得回归）。为 true → 进入 MENU：**不装配世界/玩家/怪物/UI**（或装配后隐藏并暂停，但更推荐不装配），只显示 MainMenu（+ 背景插画），`EventBus.ui_blocking_input = true`。
- 测试入口：`var force_start_in_menu: bool = false`（加在 add_child 之前）+ 方法 `open_main_menu() -> void`（任意时刻回到主菜单状态：若在 PLAYING 先自动保存再拆掉会话节点），`start_new_game() -> void`、`continue_game() -> void`、`return_to_main_menu() -> void`、`play_continue_new_game_by_click?` 不要求，但按钮点击必须走真实信号。
- **开始新游戏**：若 `SaveSystem.has_save()` → 弹确认覆盖框（木框羊皮纸风格，文案「已有存档，开始新游戏将覆盖当前进度」，按钮「确认覆盖」「取消」），确认后才 `SaveSystem.delete_save()` 并进入 PLAYING 新开局；无存档直接进入。取消则留在主菜单、存档不动。
- **继续游戏**：有存档才 enabled；点击 → 进入 PLAYING 并读档（等价 M3 启动读档行为，`_loaded_from_save = true`，toast「已读取存档」）。
- **会话重建**：`start_new_game()/continue_game()` 的实现方式自由（推荐：`static var _skip_menu_once := false`；置 true 后 `get_tree().reload_current_scene()`；若 `get_tree().current_scene != self`（headless 测试环境）则退化为 `_reset_session()`：先 `open_main_menu()` 拆旧会话节点，再调用既有 `_build_world/_build_player_and_buildings/_build_monsters_and_ai_world/_build_build_mode/_build_day_night/_build_ui/_connect_signals` 重建，并恢复 `EventBus.reset_ui_blockers()`）。两条路径都必须真实可跑，自测要覆盖。
- **新开局判定**：`_loaded_from_save == false` 且是全新会话（不是 continue）→ 调用 `hud.show_onboarding_hints()`（若 hud 有该方法）。读档进入不显示引导。
- **Esc 层级**（仅 PLAYING 生效）：① 有全屏面板打开（背包/制作 panel、天赋、死亡界面、强制睡眠）→ 由该面板自己处理 Esc 关闭，不弹暂停菜单；② `EventBus.build_mode_active` → 退出建造（BuildMode 自己处理），不弹暂停；③ 否则切换暂停菜单（打开时 `get_tree().paused = true`、`EventBus.set_ui_blocked("pause_menu", true)`；关闭时还原 `paused = false` 与解除阻塞）。死亡状态（`is_player_dead()`）不弹暂停。
- **暂停菜单**：`get_tree().paused = true` 时世界/玩家/怪物/GameTime 全部冻结；`ui_layer` 与 `menu_layer` 的 `process_mode = PROCESS_MODE_ALWAYS`。按钮：继续（关菜单、恢复）、保存游戏（`manual_save()`，toast「已保存」，不关菜单）、设置（打开 SettingsPanel 覆盖在暂停菜单上，返回后回暂停菜单）、返回主菜单（先 `SaveSystem.save_game()` 再 `return_to_main_menu()`）、退出游戏（`get_tree().quit()`）。
- **注意**：M2/M3 里有些既有测试直接用 `main.player` 等字段；保持这些字段名与含义不变。`_on_phase_changed` 等读档自动存档不要因拆会话产生多余写盘错误（`open_main_menu()` 前先 `EventBus.reset_ui_blockers()`、`get_tree().paused = false`）。

## 2. 组 U：设置 + 菜单外观

- **`Settings` autoload**（`scripts/autoload/game_settings.gd`，`project.godot [autoload]` 追加 `Settings="*res://scripts/autoload/game_settings.gd"`）：
  - 文件 `user://settings.cfg`（`ConfigFile`），键与默认：`master_volume=1.0`、`sfx_volume=1.0`、`music_volume=0.6`、`fullscreen=false`、`camera_zoom=1.2`（允许 0.8–1.6，超出 clamp）。缺文件/缺键/坏值一律回默认并重写。
  - API：`SETTINGS_PATH`、`DEFAULTS`、`load_settings() -> void`、`save_settings() -> bool`、`get_value(key) -> Variant`、`set_value(key, value) -> void`（clamp → 应用 → 写盘）、`apply_all()`、`reset_defaults()`、`signal changed(key: String, value: Variant)`。`_ready()` 自动 `load_settings()+apply_all()`。
  - 应用：总线保证存在 `Master`、`SFX`、`Music`（`AudioServer.get_bus_index` 不存在则 `add_bus()` 追加并 `set_bus_send(idx,"Master")`）；音量 `linear_to_db(v)`，v<=0.001 用 `set_bus_mute(true)`。全屏：`DisplayServer.get_name() != "headless"` 时才调 `window_set_mode`（headless 下只记录值不调，避免告警）。镜头缩放：`apply_camera_zoom()` 找 group player 的 `Camera2D` 设 `zoom=Vector2(z,z)`；`main` 在玩家建好后调用一次，`Settings.changed` 时自动重设。
- **设置页 `SettingsPanel`（`scripts/ui/settings_panel.gd`，可被主菜单与暂停菜单共用，带遮罩）**：木框羊皮纸面板（`UIStyle.panel_nine()` 等，1280×720 居中 ~880×640）；标题「设置」；控件：
  - 主音量 / 音效 / 音乐 三条 `HSlider`（0–100，显示百分比），拖动即时 `Settings.set_value`；
  - 全屏 / 窗口 切换（CheckButton 或按钮，文案「全屏：开/关」）；
  - 镜头缩放 `HSlider`（80–160 → 0.80–1.60，显示两位小数）；
  - 键位说明表（`ScrollContainer`，逐行「键位 → 作用」：左键点地/点资源/点怪、WASD 移动、Shift 跑步、E 采集交互、Q 使用选中物品、背包内右键使用消耗品/丢弃、1–8 快捷栏、Tab 背包与制作、T 天赋、B 建造、G 队友开关、Y 姿态、F 手动存档、Esc 暂停/关闭面板、R/Enter 复活）；
  - 「恢复默认」按钮 + 「返回」按钮（`signal closed`）。
  - 对外接口：`open()`、`close()`、`is_open() -> bool`、`signal closed`；供测试查询控件名：`MasterSlider/SfxSlider/MusicSlider/FullscreenCheck/ZoomSlider/BackButton/ResetButton`（用 `find_child` 能找到）。
- **主菜单 `MainMenu`（`scripts/ui/main_menu.gd`）**：全屏 Control；背景 `assets/art/m4/menu_bg.png`（1280×720，美术指导出；缺失时用程序渐变色兜底不报错）；主标题「烬土」（大字，金字墨线）+ 英文/副标「ASHLAND · 废土生存」；按钮（VBox 居中偏左或偏下，木框按钮 `UIStyle.style_card_button`）：`NewGameButton`「开始新游戏」、`ContinueButton`「继续游戏」（`SaveSystem.has_save()` 为 false 时 disabled + 文案「继续游戏（无存档）」；每次 `open()` 时刷新）、`SettingsButton`「设置」、`QuitButton`「退出游戏」。覆盖确认框：`ConfirmOverlay`（默认不可见；文案 + `ConfirmButton`「确认覆盖」+ `CancelButton`「取消」）。信号：`new_game_requested`、`continue_game_requested`、`settings_requested`、`quit_requested`；方法 `open()`、`close()`、`is_open()`、`refresh_buttons()`。按钮节点名固定（测试用 `find_child` + 真实鼠标点击 rect 中心）。
- **暂停菜单 `PauseMenu`（`scripts/ui/pause_menu.gd`）**：遮罩（暗色 0.55）+ 居中面板「暂停」；按钮 `ResumeButton`「继续」、`SaveButton`「保存游戏」、`SettingsButton`「设置」、`ToMenuButton`「返回主菜单」、`QuitButton`「退出游戏」；底部小字提示「Esc 继续游戏」。信号 `resume_requested / save_requested / settings_requested / to_menu_requested / quit_requested`；方法 `open() / close() / is_open()`。`mouse_filter = STOP` 遮罩吞掉穿透点击（`ui_blocking_input` 同步由 main 置位）。
- **音效（有余力再做，做完必须真实自测）**：`scripts/audio/sfx_bank.gd` 程序生成 `AudioStreamWAV`（16-bit PCM 22050Hz，短音 0.08–0.35s，正弦/噪声包络）：`click`（UI 按钮）、`craft_done`（制作完成）、`gather`（采集一下）、`hit`（受击/挥砍命中），走 `SFX` 总线；挂接点：UILayer 按钮 `pressed` 通用钩子（或各菜单按钮）+ 监听 `EventBus.toast` 文本含「制作成功」→ craft_done + 怪物 `monster_killed`/`player_damaged` → hit + `inventory_changed` 不响。不做背景音乐文件（Music 总线保留给未来）。做完但来不及挂接就只留 API 并在回报里写清。

## 3. 组 C：物品使用 + 合成体验 + 开局引导

- **tooltip 修复（真实缺陷）**：`data/item.json` 字段名是 `desc`，`inventory_ui.gd` 读的是 `description` → 现在 tooltip 根本不显示描述。改为 `desc`（保留 `description` 回退）。tooltip 行：① 名称（金）② desc ③ 类型/效果行（消耗品：`右键使用 · 左键拿取`；工具/武器：`选中后左键攻击/采集 · 右键丢弃 1 个`；材料：`右键丢弃 1 个`；建筑：`按 B 进入建造放置 · 右键丢弃 1 个`；水壶有 `水量：x/3`，空壶：`空壶 · 去水源点按 E 灌水`）④ 数量 ⑤ 耐久（工具/武器）。全部可用 `_tooltip_label.text` 断言。
- **`data/item.json` 消耗品 desc 改写**（只改 `desc` 文本，其他字段不动；JSON 合法、Config 校验通过）：
  - `berry`：「食用：饱食 +12、口渴 +4」
  - `raw_meat`：「食用：饱食 +18；35% 概率中毒，篝火旁烤熟更安全」
  - `cooked_meat`：「食用：饱食 +35」
  - `bandage`：「使用：解除流血，生命 +8」
  - `antidote`：「使用：解除中毒」
  - `medicine`：「使用：解除生病，生命 +15」
  - `waterskin`：「饮用 1 份：口渴 +30（共 3 份）；去水源点按 E 灌满」
  - 其他非消耗品 desc 如已有清楚说明保持不动（可补「右键丢弃 1 个」不必写进 JSON，由 tooltip 统一追加）。
- **`player.gd` 新增**：`use_item_at_slot(slot: int) -> bool`（封装现有 `_use_slot_item`；成功/失败 toast 保持）。`_use_slot_item` 成功后额外 `Fx.float_text(player.global_position + Vector2(0, -74), 效果文本, 颜色)`：效果文本由 `use_effect` 生成：`hunger`→`+饱食 N`、`thirst`→`+口渴 N`、`health`→`生命 +N`，`cure` 每项→`解除流血/解除中毒/解除生病`；多个用 `、` 连接；颜色：饱食/口渴 `Color(1.0,0.86,0.45)`，生命/解除 `Color(0.62,0.95,0.55)`。不显示「不能使用」的飘字。
- **背包右键（`inventory_ui.gd::_right_click`）**：`type == "consumable"` → 先处理水壶空壶（`charges_max` 且 `charges <= 0` → toast「水壶是空的，去水源点按 E 灌水」，不丢弃、不消耗）否则调 `player.use_item_at_slot(index)`（成功刷新 + 不丢弃）；**消耗品右键不再丢弃**（除非失败且非空壶？失败时仅 toast 不丢弃）。非消耗品右键保持「丢弃 1 个」+ toast「丢弃了 X×1」。`_picked != null`（手上有拿起物品）时右键行为改为放回？——保持简单：有 `_picked` 时不响应右键。
  - 另外新增 `inventory_ui.get_tooltip_text_for_slot(index) -> String`（或等价测试钩子）不强制，测试可以直接触发 `_on_slot_mouse_entered` 后读 `_tooltip_label.text`。
- **HUD 可发现提示（`hud.gd`）**：快捷栏上方（现有 `_held_*` 区域附近）当选中槽位是消耗品时显示一行：`按 Q 使用：熟肉（食用：饱食 +35）`（取 desc 括号前半段或 desc 全文前 20 字，不换行溢出：宽度 ≤ 420px，超长截断加 …）；换成非消耗品时显示该物品 desc 或隐藏。测试：`hud.get_held_hint_text() -> String`。
- **制作面板 `crafting_ui.gd`**：
  - 标题下方新增站点状态行 `_station_label`（文案例：`工作台：范围内 ✓　篝火：不在范围内 ✗（制作台/烤制配方需靠近）`，颜色在范围内 `OK_GREEN`、不在 `TEXT_MUTED`）；每次 refresh 更新。测试钩子：`get_station_text() -> String`。
  - 逐行排查「不能合成」：用真实鼠标点击（不是调 `_on_craft`）验证能完成一次制作。任何修复都要写进回报（若发现是测试环境/材料/体力/站点导致，也写明结论与行代码）。
  - 制作成功 toast 保持「制作成功：X」；完成时若有 `Fx` 且玩家在树里可加 `Fx.ring`/`float_text("+X")`（可选）。
- **开局引导（`hud.gd`）**：`show_onboarding_hints()` / `dismiss_onboarding_hints()` / `are_onboarding_hints_visible() -> bool` / `get_onboarding_text() -> String`。视觉：屏幕上方居中偏下（经验条下方 y≈64–170，或屏幕下部快捷栏上方）一块半透明深色羊皮纸条（`PanelContainer` + `UIStyle.card_style`，宽 ≤ 760px，`mouse_filter = IGNORE`），5 条短句（每条前带键帽感文字）：① `左键点地移动 · 点资源采集 · 点怪攻击（WASD 也可移动）` ② `E：采集 / 交互　Shift：跑步` ③ `Tab：背包与制作（打开后点击「可制作」的配方行）` ④ `Q：使用选中的消耗品（背包里右键也能直接使用）` ⑤ `B：建造　Esc：暂停菜单　F：快速保存`。显示 16 秒后自动淡出（`onboarding_seconds=16.0`）或按任意移动/交互键后 3 秒内淡出；`queue_free` 或隐藏。引导不得遮挡玩家与 HUD 关键区域（无需阻塞输入）。

## 4. 组 W：真 2.5D 地形渲染（等美术指导 `docs/m4_2_5d_plan.md` + `assets/art/m4/` 就绪后开工）

**硬性观感目标（用户原话）**：彻底去掉方格拼接感——全屏截图不得看到 64px 方格阵列或接缝；地形边界不得是直线/方块；同地形 ≥3 变体；沙地→龟裂/枯林→污染→绿洲湿土/水面过渡自然；世界边界是断崖/崖壁（有高度截面与投影）不是方块边；统一光照方向 + 软投影/长影；枯树、建筑、角色、岩石有立面厚度；地面有光影层次（云影、暗角、车辙/裂痕 decals）；镜头有纵深。

**实现要求（必须保持的兼容接口，M3 验收依赖）**：
- `world.get_ground_cells()` 仍返回逐格数组，每项至少含 `"tex"`（M3 原贴图：沙地 `tile_grass.png`、枯林 `tile_forest.png`、营地 `tile_camp.png`、危险 `tile_danger.png`、污染 `tile_pollution.png`、砾石 `wl_ground_gravel.png`、绿洲湿土 `wl_ground_oasis.png`、水面 `wl_water_oasis(_b).png`、边界 `tile_water.png`）与 `"water": bool`；`_classify_cell` 结果与数量不变（水格 2、绿洲湿土 24、砾石 499、边界 >400）。实际画面渲染改用新方案（shader / 新变体），不再逐格 `draw_texture_rect` 铺方块。
- `Ground` 节点仍叫 `Ground` 且 `z_index = -10`；装饰 `Decor` z=-4；`Entities` z=0；`Ambience` 子节点 z 层级不变（云影 -1、光晕 2、沙粒/干叶 8）。
- `GroundDraw.get_water_cell_count()` 仍返回 2；水面波光动画保留（shader `TIME` 或帧切换均可）。
- 推荐方案（美术指导方案为准）：单张全图地表 shader（CanvasItem shader 挂在一个覆盖 4096×4096 的 Sprite2D/ColorRect 上，位于 `Ground` 内 z=-10）：① CPU 生成 64×64 生物群系 ID 贴图（`ImageTexture`，NEAREST）传入 shader；② shader 内用域扭曲噪声采样 8–16 个偏移，按各群系权重混合各群系的 ≥3 个变体（每格按坐标哈希随机选变体 + 随机 90° 旋转/翻转 + 变体 UV 偏移）；③ 边界崖壁：CPU 生成边界掩码，shader 内画崖壁（或在边界外沿放断崖贴图节点带高度截面）；④ `world` 在 `_build_ground` 创建材质并传参；贴图缺失时回退旧 `_draw` 逻辑不报错。GL Compatibility 下 canvas shader 可用；headless 下不要求编译成功但不得产生 SCRIPT ERROR。
- **断崖/崖壁**：地图四周边界（BORDER_CELLS=2 圈）不再显示方块格：外沿是不规则崖壁立面（`assets/art/m4/cliff_*` 由美术出：崖顶边、崖壁截面、崖底软阴影/投影），可走区域边缘为自然曲线（非直线方格），越界仍由 `_boundary` 物理阻挡（`_add_boundary_shape` 仍保留，碰撞范围可仍为原矩形边界，视觉与碰撞允许有 ≤1 格误差但玩家不可走出可走区）。可走区边缘与崖壁之间用崖顶/崖沿贴图过渡。
- **2.5D 光影**：统一光照方向（建议左上 → 右下投影）。给枯树 / 裸岩 / 建筑 / 怪物 / 角色 / 资源点加「软投影 / 长影」精灵（新贴图 `assets/art/m4/shadow_soft.png`、`shadow_tree.png`、`shadow_building.png` 等由美术出或着色 `modulate.a`），z 在地表之上、实体之下；枯树/岩石/建筑/角色立面厚度的素材升级由美术指导完成（同尺寸替换，不得破坏 M3 验收尺寸/色板断言）。地面再加：大范围暗角（vignette 已有，可加地面级暗角贴花）、车辙/裂痕 decals（`assets/art/m4/decal_rut_*.png` 等，散布 40–80 个，不参与交互、无碰撞、z 在 -6..-4）。
- **性能**：1280×720/GL 兼容至少 30fps；不要在 `_process` 里每帧重建图像。
- 自测 `tools/_selftest_m4_terrain.gd`（新增，≥ 15 断言）：变体清单存在且每群系 ≥3 张（读 `assets/art/m4/terrain_manifest.json`）；`Ground` 节点使用 ShaderMaterial 或新渲染节点；manifest 中每张变体尺寸/不透明/平均色非绿且与群系色系相符；`get_ground_cells()` 数量断言；断崖层节点与崖壁贴图存在；投影节点计数 ≥ N（树/岩/建筑）；decal 40–80；`_ART_READY`（m4）存在；旧 `_selftest_m3_world.gd` 32 条继续全过（若因新渲染有调整需保持 ≥32 条且全 PASS）；`acceptance_m3_art.gd` 47 条继续全过。

## 5. 美术指导：方案先行

1. 先写 `docs/m4_2_5d_plan.md`（≤150 行）：选型（shader 混合 / autotile / 大块地片，给出理由与取舍）、各群系 ≥3 变体的像素规格与清单（文件名、尺寸）、崖壁构成（崖顶/崖壁/崖底影，可平铺方向）、光照方向与投影规范（角度、长度、透明度、颜色）、菜单背景插画构图（1280×720：废土荒原 + 枯树剪影 + 远处断崖 + 落日光 + 色调与 HUD 一致，无文字）、给组 W 的接口清单（manifest JSON 结构）。
2. 把「2.5D 验收标准」写进 `docs/art_bible.md` 新章节（§8）：逐条可勾选（无 64px 方格/接缝、非直线边界、≥3 变体、过渡自然、崖壁高度截面与投影、统一光照、立面厚度、地面光影层次、镜头纵深）。
3. 生成新素材到 `assets/art/m4/`：`menu_bg.png`（1280×720）、各地表变体（沙/砾石/枯林/营地/危险/污染/绿洲湿土/水面 A·B 各 ≥3；64×64 或 128×128 由方案定，需可无缝平铺）、崖壁件、投影件、车辙/裂痕 decals、`terrain_manifest.json`、`docs/art_preview_m4.png` 接触表、`_ART_READY` 标记。生成器 `tools/gen_m4_art.py`（确定性种子，含自检脚本可跑）。同尺寸升级枯树/裸岩/建筑/角色立面厚度时不得破坏 M3 断言（5 怪 sprite_size、6 地表 64×64 与色板、图集 432×440 等）。
4. 新截图出来后按 §8 逐张审并给终审结论（不合格打回，写清现象 + 归属）。

## 6. 验收与交付（主线）

- `tools/run_acceptance.ps1` 追加：Step `acceptance_m4_play.gd`（主线新写，断言：文档/素材存在、菜单节点与设置 API、物品 desc、右键使用与合成点击自测由下面各脚本负责）、`_selftest_m4_menu.gd`、`_selftest_m4_items.gd`、`_selftest_m4_terrain.gd`。
- 全量回归：M1 256/0、M2 347/0、M3 art 47/0、mouse 23/0、world 32/0、fx 34/0 必须继续 PASS。
- 截图 `docs/screenshots_m4_playable/`（1280×720）：主菜单、设置页、暂停菜单、新 2.5D 地形（白天、绿洲、污染区、断崖）、背包右键使用、合成进度、开局引导、另有夜间营地与新氛围。
- 导出 `build\ashland.exe` + headless 冒烟；`docs/m4_playable_report.md`；`README.md` 更新。