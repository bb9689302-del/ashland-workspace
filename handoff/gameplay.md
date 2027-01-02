# 「玩法 / 系统」角色交接（gameplay）

> 接手玩法代码前，先读 `handoff\00_current_state.md` §3、§7 与本文件。
> 数值口径：五值与生存规则以 `data\status.json`、`docs\m2_plan.md` §2 为准；玩法功能口径以 `contracts\m4_playable_spec.md`、`contracts\m3_visual_spec.md`、`contracts\m1_contract_addendum.md` 为准。
> 本文 API 名称均从源码 `src\scripts\` 下对应脚本核对；改代码后如改了公开方法名，必须同步更新本文件。

## 1. 模块地图（`src\scripts\`）

### 1.1 五值 / 生存
- `player\player_status.gd`：五值（health / hunger / thirst / stamina / energy）消耗、回血条件与速率、体力↔饱食三档联动、debuff（流血/中毒/生病）、强制睡眠、精力恢复；信号 `stats_changed` / `debuff_changed(name, active)` / `died` / `forced_sleep_started(duration)` / `forced_sleep_ended(ratio)` / `damaged(amount, source)`。
- `data\status.json`：`order`、`stats`、`drain_per_minute`、`thresholds`、`m2` 节；消耗速率/阈值/三档联动数值全部在此。

### 1.2 战斗 / 怪物
- `combat\combat.gd`（`class_name Combat`，静态工具）：武器定义、攻击伤害、暴击、行动体力消耗；`get_weapon_def(player)` / `get_attack_damage(player, is_crit)` / `roll_crit()` 等静态方法。
- `monsters\monster.gd`：单怪状态（锁敌/追杀/攻击/脱战返回、受击闪白、血量、死亡消散）。
- `monsters\monster_manager.gd`：刷新点、昼夜刷怪数量、重生计时、清场/重置。
- `data\monster.json`：`monsters`（含 `sprite_size`、效果、伤害、HP、重生秒数）与 `spawns`（刷新点）。

### 1.3 成长 / 天赋
- `autoload\progression.gd`：经验、等级、天赋点、天赋效果；`add_xp(amount) -> Dictionary`、`xp_to_next(cur_level)`、`get_talent_def(id)`、`get_talent_defs()`、`get_talent_lines()`、`max_level()`；信号 `progress_changed`。
- `data\talent.json`：`max_level`、`xp_to_next` 曲线、`points_per_level`、`lines`（12 项天赋 × 等级 × 效果键）。

### 1.4 死亡 / 复活
- `main.gd`：死亡判定、死亡锁、复活点（床记录或出生点）、当前级经验 -20%、原料 30% 掉原地、复活后生命/饱食/口渴 50%；公开方法见 §3.4。
- `ui\death_ui.gd`：死亡界面展示与 `is_showing()` 状态；死亡时 `ui_blocking_input=true`。

### 1.5 AI 队友（本地行为树，未接真 API）
- `ai\companion_manager.gd`：队友开关、生成/回收、姿态（auto/follow/gather/attack/retreat）、与玩家/世界状态装配、存档往返；`toggle()` / `spawn_companion()` / `despawn_companion()` / `cycle_stance()` / `set_stance(s)` / `to_save_dict()`。
- `ai\companion_agent.gd`：队友决策与行为树执行；`setup(actor, world_state)`、`tick(delta)`、`_think()`、`_build_bt()`、`_decide(snapshot)`；动作合法性由校验器兜底。
- `ai\bt.gd`：行为树节点（Selector 等）。
- `ai\world_state_builder.gd`：结构化世界状态包（玩家/队友状态、附近实体、环境事件、背包、可见资源、威胁、任务），事件驱动 + 定频快照。
- `ai\action_validator.gd`：动作白名单 + Schema 校验，非法动作丢弃并计数，不覆盖当前动作。
- `data\ai_config.json`：`mode`（local/api）、`provider`、`state_packet`、`companion`、`whitelist`；`data\action_schema.json`：动作 JSON Schema。
- 约束：AI 脚本不得直改状态/存档；`scripts\ai\*.gd` 源码不得出现 `SaveSystem` / `save_game` / `load_game` / `FileAccess`（M2 断言兜底）。
- **M5-B 口径（2026-12-19 起）**：队友为通用槽位（`companion_local` / 显示名「AI 队友」），无硬编码人设；真 API 接入、人设卡、心跳/记忆/预算/降级见 `contracts/ai_m5b_spec.md` 与 `docs/m5b_plan.md`。Bridge/Key/持久化必须放 `scripts/ai/` 之外（契约 §3、§13）。

### 1.6 建造
- `building\build_mode.gd`：建造模式进入/退出、选择建造物、落点预览。
- `building\building_manager.gd`：放置/拆除、建筑投影、近邻查询（工作台/篝火）、存档往返；`place_building(build_id, world_pos, p_cell)` / `remove_building(b, refund)` / `get_buildings()` / `has_workbench_near(pos, radius)` / `has_campfire_near(pos, radius)` / `find_building_at(pos)` / `check_placement(build_id, pos)` / `to_save_array()` / `load_from_array(arr)` / `clear_all()`。
- `building\building.gd`：单座建筑（含篝火 PointLight2D 子节点等）。
- `ui\build_ui.gd`：建造栏 UI；`data\recipe.json`：`default_craft_seconds` 与 `recipes`（材料/站点要求/产出/耗时）。

### 1.7 昼夜 / 时间 / 存档
- `world\night_controller.gd`：昼夜 modulate、暗角、明暗过渡；`get_current_modulate()` / `get_darkness()`。
- `autoload\game_time.gd`：白天/夜晚相位推进、时长、跳过到早上；`is_day()` / `get_phase_length()` / `time_left_in_phase()` / `skip_to_morning()` / `get_save_state()` / `apply_save_state(d)` / `set_phase_for_test(phase, elapsed)` / `advance_for_test(seconds)`。
- `autoload\save_system.gd`：存档原子写、版本迁移（v1→v2）、坏档拒绝、玩家/建筑/进度/怪物/队友状态收集；`get_save_path()` / `has_save()` / `delete_save()` / `save_game() -> bool` / `load_game() -> bool`。
- `world\world.gd`：世界装配、群系掩码、地表/断崖/decals/投影/资源节点挂接。

### 1.8 物品 / 背包 / 合成
- `items\inventory.gd`：24 格背包、堆叠/工具不堆叠、耐久、选中项；`add_item(id, count, durability)` / `remove_item(id, count)` / `count_item(id)` / `has_items(cost)` / `consume_items(cost)` / `get_slot(i)` / `set_slot(i, item)` / `swap_slots(a, b)` / `remove_from_slot(i, count)` / `clear()` / `get_selected_item()`；信号 `changed`。
- `items\item_instance.gd`：物品实例（id/数量/耐久/charges）。
- `crafting\crafting.gd`（`class_name Crafting`，静态）：配方查询、可制作判定、合成执行；`get_recipe(id)` / `can_craft(recipe, inv, near_workbench, near_campfire)` / `craft(recipe_id, inv, near_workbench, near_campfire)` / `craft_recipe(...)`。
- `ui\inventory_ui.gd`：背包格子、tooltip、左键拿取/右键使用/丢弃、Tab 开关与回弹抑制；`ui\crafting_ui.gd`：配方行、进度条、站点提示。
- `data\item.json`：`items`（类型/堆叠/耐久/消耗品效果/`desc` 文案）。

### 1.9 控制器 / 玩家 / 世界表现 / 特效 / 音频
- `controllers\player_controller.gd`：玩家控制器接口（人类/AI 共用意图键）。
- `controllers\human_controller.gd`：键鼠混合控制（点地移动 + WASD 取消点击目标）。
- `controllers\ai_controller.gd`：AI 控制器接入。
- `player\player.gd`（`class_name Player`）：角色装配、控制器切换、道具使用入口；`set_controller(c)` / `use_item_at_slot(slot) -> bool`。
- `player\player_anim.gd`：图集翻帧（idle/walk/run/gather/attack 行）、朝向 flip。
- `player\interaction_area.gd`、`player\click_marker.gd`：交互区与点击标记。
- `world\ground_2_5d.gdshader`：真 2.5D 地表 shader（群系掩码 + 图集混合 + 水面动画）。
- `world\cliff_layer.gd`：断崖三层结构（软投影/岩唇/层理岩壁）。
- `world\ambience.gd`：沙粒/干叶/云影等氛围飘物。
- `world\loot_drop.gd`：掉落包裹。
- `world\resource_node.gd`：资源点（采集进度/耗尽/产出）。
- `fx\fx.gd`：飘字、闪白、脚步扬尘、火焰、尘烟火星等特效节点。
- `audio\sfx_bank.gd`：程序生成 AudioStreamWAV（click / craft_done / gather / hit），挂 SFX 总线。

### 1.10 UI 层（`ui\`）
- `hud.gd`：五值条/经验/debuff 栏/快捷栏/手持提示/时间/ toast/队友行/开局引导。
- `main_menu.gd`：主菜单（新游戏/继续/设置/退出 + 覆盖存档确认框 + 背景插画）。
- `pause_menu.gd`：暂停菜单（继续/保存/设置/返回主菜单/退出）。
- `settings_panel.gd`：设置页（音量/全屏/镜头缩放/键位表/恢复默认）。
- `talent_ui.gd`：天赋面板（T 键开关）。
- `death_ui.gd`：死亡界面。
- `ui_style.gd`：UI 样式辅助。

## 2. 数据驱动文件（`src\data\`）

| 文件 | 顶层键 | 用途 |
|---|---|---|
| `status.json` | `schema_version` / `order` / `stats` / `drain_per_minute` / `thresholds` / `m2` | 五值初始、消耗速率、回血与体力阈值、M2 生存规则 |
| `item.json` | `schema_version` / `items` | 物品定义、类型、耐久、消耗品效果与 `desc` |
| `recipe.json` | `schema_version` / `default_craft_seconds` / `recipes` | 配方材料、站点要求、产出、耗时 |
| `monster.json` | `schema_version` / `monsters` / `spawns` | 五怪属性/贴图尺寸/效果/重生与刷新点 |
| `talent.json` | `schema_version` / `max_level` / `xp_to_next` / `points_per_level` / `lines` | 升级曲线、天赋点、天赋线与效果 |
| `world.json` | `schema_version` / `map` / `spawn` / `time` / `regions` / `resources` / `spawn_clusters` / `buildings` | 地图、昼夜时长、区域、资源簇、建筑配置 |
| `ai_config.json` | `schema_version` / `schema_file` / `mode` / `provider` / `state_packet` / `companion` / `whitelist` | AI 模式、Provider、状态包、队友、动作白名单 |
| `action_schema.json` | JSON Schema（`$schema` / `properties` / `required` / ...） | 动作参数校验契约 |

> 加载入口：autoload `Config`（`config.gd`）`load_all("res://data")` 做 schema 校验，失败显式报错并退出；代码侧数值从 `Config` 读，不在脚本里写死（引擎常量除外）。
> 五值专项口径速查见 `contracts\status_values.md`（已落盘，逐项标注 json 字段/行号与消费脚本）；数据源仍是 `src\data\status.json`，设计背景见 `docs\m2_plan.md` §2。

## 3. 关键 API 速查（已核对源码）

### 3.1 Autoload（`project.godot [autoload]` 注册）
- **Config**（`config.gd`）：`load_all(dir := "res://data") -> bool`；`get_item(id) -> Dictionary`；`has_item(id) -> bool`；`get_recipe(id) -> Dictionary`；`get_recipes() -> Array`；`get_recipe_craft_seconds(recipe)`；`get_default_craft_seconds()`。信号 `loaded`。
- **EventBus**（`event_bus.gd`）信号：`inventory_changed`、`hotbar_changed`、`time_warning(seconds_left: int)`、`phase_changed(phase: String)`、`building_placed(id: String)`、`building_removed(id: String)`、`interaction_target_changed(target: Node)`、`toggle_inventory_requested`、`toggle_build_requested`、`build_mode_changed(active: bool)`、`build_selection_changed(build_id: String)`、`hotbar_selection_changed(index: int)`、`toast(message: String)`、`sleep_requested(actor: Node)`、`slept(day: int)`、`game_saved(path: String)`。
- **Settings**（`game_settings.gd`，autoload 名 `Settings`）：`load_settings()`；`save_settings() -> bool`；`get_value(key) -> Variant`；`set_value(key, value)`（即时应用并写盘）；`reset_defaults()`；`apply_all()`；`apply_camera_zoom()`。信号 `changed(key: String, value: Variant)`。键：`master_volume` / `sfx_volume` / `music_volume` / `fullscreen` / `camera_zoom`（缩放 clamp 0.8–1.6）。
- **GameTime**（`game_time.gd`）：`is_day()`；`get_phase_length()`；`time_left_in_phase()`；`skip_to_morning()`；`get_save_state()`；`apply_save_state(d)`；`set_phase_for_test(phase_name, elapsed)`；`advance_for_test(seconds)`。
- **SaveSystem**（`save_system.gd`）：`get_save_path()`；`has_save()`；`delete_save()`；`save_game() -> bool`；`load_game() -> bool`。
- **Progression**（`progression.gd`）：`max_level()`；`xp_to_next(cur_level := -1)`；`get_talent_def(talent_id)`；`get_talent_defs()`；`get_talent_lines()`；`add_xp(amount) -> Dictionary`。信号 `progress_changed`。
- **Config · M5-B 追加**（2026-12-19 晚 dev）：`get_persona()`；`get_persona_ids()`；`get_persona_default_id()`；`get_persona_card(id := "")`（空/未知 → 默认卡 `persona_generic`）；`get_bark_library()`；`get_difficulty_config()`；`get_difficulty_ids()`（未加载回退 easy/normal/hard）；`get_difficulty_default()`；`get_difficulty_profile(id := "")`（6 键倍率；空/未知 → 默认档；未加载全 1.0）；`get_memory_config()`；`get_memory_ledger_events()`；`get_day_summary_template()`。校验失败报错原文 `[Config] 配置校验失败: <文件>: <原因>`。persona/bark/difficulty/memory 为可选件（缺失不阻塞）。
- **SaveSystem · 存档 v3 追加**（2026-12-19 晚 dev）：`SAVE_VERSION = 3`；顶层新增 `difficulty`（easy/normal/hard，缺省 normal）与 `memory`（`RulesMemory.default_memory()` 结构）；v1/v2 合法档自动迁移补默认。新 API：`set_pending_difficulty(id)` / `peek_pending_difficulty()` / `consume_pending_difficulty()` / `clear_pending_difficulty()`（新开局难度跨 reload 传递）；静态 `normalize_difficulty_id(id)` / `default_difficulty()` / `default_memory()` / `sanitize_memory(d)` / `upgrade_dict_to_v3(dict, from_ver)`。

### 3.2 主状态机（`main.gd`）
- 会话/菜单：`open_main_menu()`；`start_new_game()`；`continue_game()`；`return_to_main_menu()`；`pause_game()`；`resume_game()`；`is_paused() -> bool`；`is_in_menu() -> bool`；`get_game_state_name() -> String`；`manual_save() -> bool`。
- 死亡/复活：`is_player_dead() -> bool`；`can_respawn_now() -> bool`；`respawn_player() -> bool`；`get_respawn_point() -> Vector2`；`get_death_lock_remaining() -> float`；`get_death_loss_info() -> Dictionary`。
- 状态枚举：`enum GameState { MENU, PLAYING }`；MENU 不装配世界/玩家/UI；返回主菜单先 `manual_save()` 再拆会话。

### 3.3 HUD / 背包 / 合成 UI
- **HUD**（`hud.gd`）：`show_onboarding_hints()`；`dismiss_onboarding_hints()`；`are_onboarding_hints_visible() -> bool`；`get_onboarding_text() -> String`；`get_held_hint_text() -> String`；`refresh_all()`。
- **InventoryUI**（`inventory_ui.gd`）：`get_tooltip_text_for_slot(index) -> String`；`refresh_all()`；`_on_toggle_inventory()`（内部开关入口）。右键使用/丢弃、左键拿取为槽位 GUI 输入回调；Tab 关闭带回弹抑制窗口。
- **CraftingUI**（`crafting_ui.gd`）：`get_station_text() -> String`（工作台/篝火范围内提示）；`refresh()`。
- 合成链路：配方行可点击 → `Crafting.can_craft` 判定 → 进度条与百分比 → 完成 toast + 背包数量变化；材料不足行 disabled，点击不进入制作。

### 3.4 玩家 / 背包 / 队友 / 建筑管理器
- **Player**（`player.gd`）：`set_controller(c)`；`use_item_at_slot(slot: int) -> bool`。
- **Inventory**（`inventory.gd`）：见 §1.8 方法清单。
- **CompanionManager**（`companion_manager.gd`）：`setup(p_player, p_world_state)`；`toggle()`；`spawn_companion(pos_override := null)`；`despawn_companion()`；`cycle_stance()`；`set_stance(s)`；`to_save_dict()`。
- **BuildingManager**（`building_manager.gd`）：见 §1.6 方法清单。
- **Combat**（静态）：`get_weapon_def(player)`；`get_attack_damage(player, is_crit)`；`roll_crit()`。
- **Crafting**（静态）：`get_recipe(recipe_id)`；`can_craft(recipe, inv, near_workbench, near_campfire := false)`；`craft(recipe_id, inv, near_workbench, near_campfire := false)`；`craft_recipe(recipe, inv, near_workbench, near_campfire := false)`。

## 4. 已知未验证 / 注意项

- **`talent_ui.gd` 的 T 键关闭**：仍在 `_unhandled_input` 处理；未确认有 bug、本轮未改。改天赋面板时顺带复核关闭路径与 Esc 层级。
- **`sfx_bank.gather` 仅 API**：采集音效未挂接采集事件；click / craft_done / hit 已接按钮、制作成功、受伤、击杀。
- **`acceptance_m1.gd` 偶发读档时序**：headless 下曾偶发 1–4 条读档位置/重建时序抖动，单独重跑均通过；会话重建已改同步 `_teardown_session() → _build_session()`，连跑未复现。再出现先判时序，不得直接放宽断言。
- **AI 模式 = local**：未接真实 API；`ai_config.json` 的 api/provider 配置为预留，真实 Key 实测属 M5-B 步骤 B4（`docs\m5b_plan.md`；需求 `docs\requirements_v1.1.md` 附 B）。
- **联机与第二端实测**：尚未做；单机 1 人类 + 最多 3 AI 的槽位设计见需求文档。
- **代码侧回归护栏**：M4 地表 shader 有源码护栏（必须含 `vertex()` + `varying` + `MODEL_MATRIX`，不得再用 fragment `VERTEX` 当世界坐标；UV 用 `fract()` 回绕，不得 `clamp` 到 0..1）；改动 shader 时不要破坏这条护栏。

## 5. 改动建议路径

1. 先定位模块（§1）与对应数据文件（§2），确认数值从哪来。
2. 公开方法改动后同步 §3 速查表；信号只追加、不改名（M1 接口契约向后兼容）。
3. 跑全量验收（`handoff\00_current_state.md` §4.1）；涉及 UI 表现的改动按 `supervisor.md` 重拍截图并逐张 Read 自检。
