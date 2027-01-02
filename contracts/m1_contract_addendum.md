# 《烬土》M1 集成契约增补（Organizer 定稿，子任务必须遵守）

> 基线：`docs/m1_plan.md` + `docs/requirements_v1.1.md`。本文件只做**细化与补漏**，不改变 m1_plan 的任何既有约定；冲突时以 m1_plan §4 为准并立即反馈 Organizer。
> T1 已落地的文件（project.godot / data/*.json / scripts/autoload/config.gd / event_bus.gd / scripts/core/constants.gd / game_time.gd、save_system.gd 桩）就是数据与常量的**唯一事实来源**，动手前先 Read。
> Godot 4.8：`D:\GameDev\tools\Godot\Godot_v4.8-stable_win64_console.exe`，工程根 `D:\GameDev\project\ashland`。

---

## 1. 占位素材清单（T7a 生成到 `res://assets/placeholder/`，其他人只读引用）

| 文件 | 尺寸 | 说明 |
|---|---|---|
| tile_grass.png | 64×64 不透明 | 草地（暗橄榄绿 + 细微噪点） |
| tile_camp.png | 64×64 不透明 | 营地泥土地（暖土黄） |
| tile_forest.png | 64×64 不透明 | 林地深绿地面 |
| tile_water.png | 64×64 不透明 | 边界水面（深蓝青 + 波纹） |
| tree.png | 96×144 透明底 | 树（树干 + 树冠），底部居中为落地点 |
| rock.png | 88×72 透明底 | 岩石堆 |
| bush.png | 64×48 透明底 | 灌木/草丛（纤维来源） |
| player.png | 48×72 透明底 | 幸存者（正面/侧面，头+躯干+腿，配色鲜明），底部居中为脚 |
| building_wall_wood.png | 64×64 透明底 | 木墙块 |
| building_door_wood.png | 64×64 透明底 | 木门（有把手） |
| building_bed.png | 64×88 透明底 | 床（枕头+被子），底部居中 |
| building_chest.png | 56×52 透明底 | 木箱（带锁扣） |
| building_workbench.png | 96×76 透明底 | 工作台（台面+工具） |
| building_campfire.png | 64×64 透明底 | 篝火（石圈+木柴+火焰） |
| fire_light.png | 256×256 | 白色径向渐变，中心不透明→边缘全透明（PointLight2D 纹理） |
| vignette.png | 1280×720 | 黑色径向暗角，中心 alpha 0 → 四角约 0.65 |
| ghost_ok.png | 64×64 | 半透明绿色圆角框（可放置预览） |
| ghost_bad.png | 64×64 | 半透明红色圆角框（不可放置预览） |
| icon_wood.png / icon_stone.png / icon_fiber.png / icon_plank.png / icon_stick.png | 48×48 透明底 | 材料图标 |
| icon_stone_axe.png | 48×48 | 石斧图标 |
| icon_workbench.png / icon_campfire.png / icon_wall_wood.png / icon_door_wood.png / icon_bed.png / icon_chest.png | 48×48 | 建筑/可放置物图标 |
| ui_slot.png | 56×56 | 快捷栏/背包格子底框（深色半透明 + 浅描边圆角） |
| ui_slot_selected.png | 56×56 | 选中格子（金色高亮描边） |

生成脚本 `tools/gen_placeholder_art.py`（Python + Pillow，无网也可重复生成，固定随机种子）。

## 2. 节点树（main.tscn，Organizer 装配）

```
Main (Node2D, scripts/main.gd)
├─ World                (实例 res://scenes/world.tscn；group "world")
│   └─ Entities (Node2D, y_sort_enabled=true)   ← world.get_entity_layer()
│        ├─ (ResourceNode × N, T3 在 world._ready 中生成)
│        ├─ (Player, main.gd 运行时加入 Entities，group "player")
│        └─ (Buildings: BuildingManager, main.gd 运行时加入 Entities，group "building_manager")
├─ BuildMode (Node, scripts/building/build_mode.gd，main.gd 运行时挂到 Main 下)
├─ DayNightModulate (CanvasModulate)
├─ NightLayer (CanvasLayer, layer=1)
│   └─ Vignette (ColorRect, 全屏, vignette 纹理)
├─ NightController (Node, scripts/world/night_controller.gd)  [T6]
└─ UILayer (CanvasLayer, layer=10)
    ├─ HUD              (实例 res://scenes/ui/hud.tscn)
    ├─ InventoryUI      (实例 res://scenes/ui/inventory_ui.tscn，内部可含 CraftingUI 子节点)
    └─ BuildUI          (实例 res://scenes/ui/build_ui.tscn)
```

- 所有可排序物件（资源、玩家、建筑）都必须是 `World/Entities` 的直接子节点（同一 y-sort 容器）。
- 玩家、Buildings 由 `main.gd` 运行时创建并加入 `Entities`；`main.tscn` 不含 Player/Buildings 节点。子任务测试自己的场景时自行实例化。
- 物理层（project.godot 已命名）：1 world、2 player、3 resources、4 buildings、5 interact。
  - Boundary：collision_layer=1, mask=0
  - Player：layer=2, mask=1|3|4 = 13
  - InteractionArea(Area2D)：layer=16, mask=3|4 = 12（只探测资源/建筑实体，不阻挡）
  - ResourceNode(StaticBody2D)：layer=4(bit3), mask=0；Building(StaticBody2D)：layer=8(bit4), mask=0
- `Constants.LAYER_WORLD / LAYER_PLAYER / LAYER_RESOURCES / LAYER_BUILDINGS / LAYER_INTERACT` 为位值（1,2,4,8,16）。

## 3. EventBus（T1 已写入 `scripts/autoload/event_bus.gd`）

既有（m1_plan §4.1，不得改名）：`inventory_changed`、`hotbar_changed`、`time_warning(seconds_left:int)`、`phase_changed(phase:String)`、`building_placed(id:String)`、`building_removed(id:String)`、`interaction_target_changed(target:Node)`。

增补（T1 定稿，所有信号只能追加不能改名/删除）：
- `toggle_inventory_requested`：Player 检测到 Tab 边沿触发 → InventoryUI 开关
- `toggle_build_requested`：Player 检测到 B 边沿触发 → BuildMode 开关
- `build_mode_changed(active: bool)`：BuildMode 进入/退出时发
- `build_selection_changed(build_id: String)`：BuildMode 当前选中建筑变化
- `hotbar_selection_changed(index: int)`：快捷栏选中格变化
- `toast(message: String)`：任意系统 → HUD 浮动提示
- `sleep_requested(actor: Node)`：床被交互（E）时由 Bed 发出；main.gd 统一处理（存档 + 跳早）
- `slept(day: int)`：睡到第二天完成后发
- `game_saved(path: String)` / `game_loaded`
- `day_changed(day: int)`

普通状态变量（非信号）：
- `EventBus.ui_blocking_input: bool`（默认 false）——InventoryUI 可见时置 true；HumanController 读到 true 时返回零意图（不移动、不攻击、不交互）
- `EventBus.build_mode_active: bool`（默认 false）——BuildMode 维护；Player 在该状态为 true 时屏蔽 attack / interact / use_slot / toggle_inventory，但保留移动与 toggle_build

## 4. 数据口径（T1 的 data/*.json）

- 物品 id：`wood` 木头、`stone` 石头、`fiber` 植物纤维、`plank` 木板、`stick` 木棍、`stone_axe` 石斧(tool: tool_type="axe", gather_mult=2.5, max_durability=60, stack_max=1)、`workbench` 工作台(building, place_id="workbench")、`campfire` 篝火(building, place_id="campfire")。材料 stack_max=20。空手采集倍率 = `Constants.HAND_GATHER_MULT`(=1.0)。
- 配方：`plank`(wood×1→plank×2)、`stick`(plank×1→stick×2)、`stone_axe`(stick×1+stone×2→stone_axe×1)、`workbench`(plank×4→workbench×1)、`campfire`(wood×2+stone×2→campfire×1, needs_workbench=true)。
- 资源（`world.resources`）：`tree`(tool_type="axe", 6.0s, →wood 2–3)、`rock`(tool_type="pickaxe", 6.0s, →stone 2–3)、`bush`(tool_type=null, 2.5s, →fiber 2–3)。`required_tool` 均为 null（空手可采）。采集有效时长 = `base_gather_seconds / gather_mult`，其中手=1.0；手持工具 `tool_type` 与资源 `tool_type` 匹配才用 `gather_mult`，不匹配按 1.0。采完节点消失（M1 不重生）。工具每次完成一次采集耐久 -1，归零销毁。
- 建筑（`world.buildings`）：`wall_wood`(plank×2, 按格, 实心)、`door_wood`(plank×2, 按格, needs_workbench, 非实心 M1 可通行)、`bed`(plank×3+fiber×2, 自由, needs_workbench, 实心)、`chest`(plank×3, 自由, needs_workbench, 实心)、`workbench`(plank×4, 自由, 实心, workbench_radius_cells=4)、`campfire`(wood×2+stone×2, 自由, 实心, emits_light=true)。`refund_ratio`=0.5（每项 floor(cost×0.5)）。
  - **放置扣料规则**：建筑 id 若在背包里作为物品存在（如合成的 `workbench`/`campfire` 物品，type=="building" 且 place_id==id），优先扣 1 个该物品；否则按 `def.cost` 扣原材料。两种情况都算合法。
  - **工作台门槛**：`def.needs_workbench == true` 的建筑，放置点必须在任一已放工作台 `workbench_radius_cells × 64 = 256px` 范围内，否则拒绝并 toast「需要靠近工作台」。
  - **拆除**：BuildMode 激活时右键点中建筑 → 移除并返还 `floor(cost×refund_ratio)` 的材料进背包（不返还合成物品本身，按 def.cost 返还）。
- 时间（`world.time`）：day 420s / night 240s / warning 30s。

## 5. 交互协议（T3/T5 实现，T2 调用）

放进 group `"interactable"` 的节点（ResourceNode / Building）按需实现以下方法（鸭子类型，Player 用 `has_method` 判断）：

| 方法 | 含义 |
|---|---|
| `get_interaction_prompt() -> String` | 靠近时提示文本，如「按住 E 砍伐 树木」「按 E 睡觉」 |
| `can_hold_interact() -> bool` | 是否为长按交互（资源节点 true；建筑 false） |
| `hold_interact(actor: Node, delta: float) -> bool` | 每物理帧在长按（E 或左键）且为目标时调用；返回 true 表示正在生效 |
| `on_interact(actor: Node) -> void` | 短按 E 触发一次（床→发 `EventBus.sleep_requested.emit(self)`；储物箱→toast「储物箱将在后续版本开放」） |

- 玩家交互距离：`Constants.INTERACT_RANGE = 96.0` px（Area2D 半径 96，Player 内再校验距离）。
- 资源采集进度条由 ResourceNode 自己在头顶绘制，不改 HUD。
- `EventBus.interaction_target_changed(target)` 由 InteractionArea 在目标变化时发出，Player 收到后存储 `interaction_target`（并同步给 HUD 提示）。

## 6. 各模块公开 API（其他任务只能依赖这些名字）

### T2 — `scripts/controllers/*.gd`、`scripts/player/player.gd`、`scripts/player/interaction_area.gd`
- `PlayerController`（class_name，RefCounted）：`poll_intent(actor: Node, delta: float) -> Dictionary`，意图键：`move:Vector2, run:bool, interact:bool, attack:bool, use_slot:int(-1), toggle_inventory:bool, toggle_build:bool`；缺失键按默认值处理。
- `HumanController`：读 InputMap（move_left/right/up/down、run、interact、attack、toggle_inventory、toggle_build、hotbar_1..8、manual_save）。
- `AIController`（stub）：可配置 `test_intent: Dictionary`（默认空意图）；`poll_intent` 返回它（缺省键补默认）。验收时 `player.set_controller(ai_ctrl)` + `ai_ctrl.test_intent = {"move": Vector2.RIGHT}` → 玩家真实位移。
- `Player`（class_name Player, CharacterBody2D）：`inventory: Inventory`（T4，`preload("res://scripts/items/inventory.gd").new()`）、`controller: PlayerController`、`func set_controller(c: PlayerController) -> void`、`interaction_target: Node`、`global_position`、`get_save_state() -> Dictionary`、`apply_save_state(d: Dictionary) -> void`（位置/背包）、加入 group `"player"`。
- `Player` 每帧：意图归一化 → 移动(run 用 `Constants.RUN_SPEED`，否则 `Constants.WALK_SPEED`) → `move_and_slide()`。Tab 边沿→`EventBus.toggle_inventory_requested.emit()`；B 边沿→`EventBus.toggle_build_requested.emit()`；`use_slot>=0`→设 `inventory.selected_hotbar`；E 边沿→目标 `on_interact(self)`；E/左键按住→目标 `hold_interact(self, delta)`。
- Camera2D 挂在 Player 下：position_smoothing_enabled=true，speed=6.0，zoom=Vector2(1.0,1.0)，enabled=true；limit 由 main.gd 或 Player 按地图像素尺寸设置。
- 断言给 T4 的依赖：`inventory.selected_hotbar`、`inventory.get_selected_item()`、`inventory.get_slot(i)`、`inventory.consume_tool_durability(slot_index)`?——不需要，Player 通过 `inventory.get_selected_item()` 拿 `ItemInstance`，检查 `item.def.tool_type` 与 `item.durability`；耐久消耗由 ResourceNode 调用 `item.use_durability(1)`（T4 在 ItemInstance 上提供，见下）。

### T4 — `scripts/items/*.gd`、`scripts/crafting/crafting.gd`、`scripts/ui/{hud,inventory_ui,crafting_ui}.gd`、`scenes/ui/{hud,inventory_ui}.tscn`
- `ItemInstance`（class_name，RefCounted）：`id:String`、`count:int`、`durability:int`（非工具 -1）、`def:Dictionary`（Config.get_item(id)）、`func max_stack() -> int`、`func is_tool() -> bool`、`func use_durability(n:int=1) -> bool`（归零返回 true 表示报废）、`to_dict()/static from_dict(d)`、`static create(id:String, count:int=1, durability:int=-1) -> ItemInstance`。
- `Inventory`（class_name，RefCounted）：`const SIZE := 24`、`slots: Array`（24 项，null 或 ItemInstance）、`selected_hotbar: int`；
  - `add_item(id: String, count: int = 1, durability: int = -1) -> int`（返回未能放下的剩余数；先叠到同 id 未满堆叠，再找空格；工具不堆叠）
  - `count_item(id: String) -> int`
  - `remove_item(id: String, count: int) -> bool`（不足则整体失败返回 false；按槽位顺序扣）
  - `has_items(cost: Dictionary) -> bool`（cost: {item_id: count}）
  - `consume_items(cost: Dictionary) -> bool`（不足则不改动返回 false）
  - `get_slot(i) -> ItemInstance`（越界/空返回 null）、`set_slot(i, item)`、`swap_slots(a,b)`、`remove_from_slot(i, count=1) -> bool`
  - `get_selected_item() -> ItemInstance`、`select_hotbar(i:int)`
  - `to_dict() -> Dictionary` / `from_dict(d: Dictionary) -> void`
  - 变更时发 `EventBus.inventory_changed.emit()`；快捷栏/选中变化发 `EventBus.hotbar_changed.emit()` / `EventBus.hotbar_selection_changed.emit(index)`。
- `Crafting`（class_name，RefCounted，可静态调用）：`static func can_craft(recipe: Dictionary, inv: Inventory, near_workbench: bool) -> Dictionary`→`{"ok":bool,"reason":String}`（reason: "" / "需要工作台" / "材料不足"）；`static func craft(recipe_id: String, inv: Inventory, near_workbench: bool) -> bool`（成功扣料+产出，添加产出时背包满则失败回滚）；`static func get_recipe(recipe_id) -> Dictionary`（Config.get_recipe）。
- `scenes/ui/hud.tscn`（root Control，HUD）：五条状态条（读 `Config.status`，M1 静态 100）、底部 8 格快捷栏（显示 icon+数量、选中高亮、数字 1–8）、右下当前手持物 + 耐久条、右上时间/昼夜（读 `GameTime`）、toast 队列、`time_warning` 横幅「天要黑了（还有 N 秒）」。全部相对锚点，适配 1280×720 及 expand。
- `scenes/ui/inventory_ui.tscn`（root Control，`inventory_ui.gd`，内含 CraftingUI 子节点 Panel）：Tab 开关（监听 `EventBus.toggle_inventory_requested`，默认隐藏）；24 格网格（前 8 格对应快捷栏，可拖拽换位/合并同 id 堆叠），悬停显示名称/说明/数量；制作列表（读 `Config.recipes`，未解锁灰显「需要工作台」，材料不足标红；点击制作，near_workbench 由 `group "building_manager"` 节点的 `has_workbench_near(player.global_position)` 求得，节点不存在时 false）；可见时置 `EventBus.ui_blocking_input = true`。`crafting_ui.gd` 实现列表自身，可被 inventory_ui.tscn 内嵌为子节点。
- `CraftingUI` 需被 `acceptance` 通过 `Crafting.can_craft/craft` 间接验证，不依赖 UI。

### T5 — `scripts/building/building.gd`、`scripts/building/building_manager.gd`、`scripts/building/build_mode.gd`、`scenes/buildings/*.tscn`、`scripts/ui/build_ui.gd`、`scenes/ui/build_ui.tscn`
- 建筑 .tscn（6 个，统一 root StaticBody2D 挂 `building.gd`，class_name Building）：`scenes/buildings/wall_wood.tscn`、`door_wood.tscn`、`bed.tscn`、`chest.tscn`、`workbench.tscn`、`campfire.tscn`。`Building` 属性：`build_id:String`、`hp:int`、`cell:Vector2i`（自由放置为 (-1,-1)）、`solid:bool`；`setup(build_id: String, cell: Vector2i)`；group `"interactable"` + `"buildings"`；实现 §5 交互协议（bed/chest 有 `on_interact`）；篝火内置 PointLight2D（texture=fire_light.png，energy 约 1.2，texture_scale 约 3.5，color 暖橙，运行时闪烁可选）并加进 group `"campfires"`；`to_dict()/apply_dict(d)`。
- `BuildingManager`（class_name，Node2D，group `"building_manager"`，放在 `World/Entities` 下）：`place_building(build_id: String, world_pos: Vector2, cell: Vector2i = Vector2i(-1,-1)) -> Building`（只创建节点，**不扣料**，扣料在 BuildMode/Crafting 调用方）、`remove_building(b: Node, refund: bool = false) -> void`（refund=true 时返还材料进玩家背包）、`has_workbench_near(world_pos: Vector2, radius_px: float = -1.0) -> bool`（默认半径取 `workbench_radius_cells * Constants.TILE_SIZE`）、`get_buildings() -> Array`、`to_save_array() -> Array`、`load_from_array(arr: Array) -> void`（先清空）、`find_building_at(world_pos: Vector2) -> Building`（命中检测半径 ~half tile，取最近）、`is_area_free(world_pos, radius, ignore_player) -> bool`（或等价校验，T5 自定）。放置位置写入节点 `global_position`（底部落地点）；`building_placed`/`building_removed` 信号带 build_id。
- `BuildMode`（Node，挂 `build_mode.gd`）：监听 `toggle_build_requested`；`is_active() -> bool`、`enter() -> void`、`exit() -> void`、`select_build(build_id: String) -> bool`、`get_selected_build() -> String`、`try_place_at_world(world_pos: Vector2) -> bool`（校验：地图内、非边界、不与人重叠、不与资源/建筑/水体重叠、needs_workbench 门槛、材料/物品足够 → 扣料并放置）、`demolish_at_world(world_pos: Vector2) -> bool`（扣料返还）、`can_place_at_world(world_pos: Vector2) -> bool`（纯校验不扣料）。激活时：`EventBus.build_mode_active = true`；`_physics_process` 更新鼠标世界坐标处 ghost（ghost_ok/ghost_bad，按格吸附/自由）；`_unhandled_input` 处理左键放置、右键拆除、ui_cancel 退出；数字键 1–6 或 BuildUI 按钮选择建筑；进入后默认选中第一个。退出时隐藏 ghost、发 `build_mode_changed(false)`。`BuildMode` 通过 `get_tree().get_first_node_in_group("player")`（取 `global_position`、`inventory`）和 `"building_manager"` 取依赖，缺失时安全返回 false。
- `scenes/ui/build_ui.tscn`（root Control，`build_ui.gd`）：监听 `build_mode_changed`，激活时底部显示 6 个建筑按钮（图标+名称+材料+数字键），点击调用 `BuildMode.select_build`，当前选中高亮；退出隐藏。可见时同样不拦截玩家移动。

### T6 — `scripts/autoload/game_time.gd`、`scripts/autoload/save_system.gd`、`scripts/world/night_controller.gd`
- `GameTime`：`day_length := 420.0`、`night_length := 240.0`、`warning_seconds := 30.0`（从 Config.world.time 读，缺省用默认值）、`elapsed:float`（当前相位内已过秒）、`phase:String`（"day"/"night"）、`day:int`（从 1 起）、`start_paused:bool=false`（true 时不推进，供测试）；`is_day() -> bool`、`time_left_in_phase() -> float`、`skip_to_morning() -> void`（phase→"day"、elapsed→0、day+1、发 `phase_changed("day")` 与 `day_changed(day)`、`slept.emit(day)` 由 main 或此处发均可——统一由 GameTime.skip_to_morning 发 `EventBus.slept.emit(day)`）；`get_save_state()/apply_save_state(d)`。`_physics_process(delta)` 推进 elapsed；每相位在 `time_left_in_phase() <= warning_seconds` 时**仅一次**发 `EventBus.time_warning(int(ceil(left)))`；elapsed 到相位长度 → 切换相位、发 `EventBus.phase_changed(phase)`；白天→夜晚 day 不变，夜晚→白天 day+1、发 `day_changed`。切相位后 `EventBus.phase_changed` 触发 main.gd 自动存档。
- `SaveSystem`：存档路径 `user://save_v1.json`；`save_game() -> bool`、`load_game() -> bool`、`has_save() -> bool`、`delete_save() -> bool`；`get_save_path() -> String`。存档 schema：
```json
{"version": 1, "saved_at": "<ISO时间>", "time": {"phase":"day","elapsed":0.0,"day":1},
 "player": {"pos":[x,y], "inventory": {"slots":[...], "selected_hotbar":0}},
 "buildings": [{"id":"wall_wood","pos":[x,y],"cell":[cx,cy],"hp":100}]}
```
  写入：`FileAccess.open(path + ".tmp", WRITE)` → store_string → flush/close → `DirAccess.rename_absolute(globalize(tmp), globalize(path))`（先删旧文件再 rename，处理 Windows 下 rename 不能覆盖）。读取：解析→校验 version==1 与必需键→依次 `GameTime.apply_save_state`、group "player" 节点 `apply_save_state`、group "building_manager" 节点 `load_from_array`→发 `EventBus.game_loaded`。任一步失败返回 false 并 push_warning（不崩溃）。`save_game()` 成功发 `EventBus.game_saved.emit(path)`。
- `night_controller.gd`（挂 main.tscn 的 NightController 节点）：`_ready` 找 `../DayNightModulate`(CanvasModulate) 与 `../NightLayer/Vignette`(ColorRect)；白天 modulate = Color(1,1,1)，夜晚 modulate = Color(0.30,0.32,0.46)（明显变暗），用 `lerp` 在约 1.5s 内平滑过渡；Vignette 的 modulate.a 白天 0.0、夜晚 1.0；监听 `EventBus.phase_changed` 更新目标。`get_current_modulate() -> Color` 供测试读取。另将篝火光源已由 Building 自带，无需重复。

### main.gd — `scripts/main.gd`（Organizer 所有）
- `_ready`：`world = $World`；在 `world.get_entity_layer()` 下创建 `Player`（`res://scenes/player.tscn` 实例）并放到 `Config.world.spawn` 世界坐标（格中心 = `cell*64 + 32`）；创建 `BuildingManager` 加入 Entities；创建 `BuildMode` 挂到 Main；设置 Camera2D limit 到地图像素尺寸；连接 `EventBus.sleep_requested` → `_on_sleep_requested`（`SaveSystem.save_game()` → `GameTime.skip_to_morning()` → toast「你睡到了第二天早上」）；连接 `EventBus.phase_changed` → `SaveSystem.save_game()`（自动存档）；连接 `manual_save` 输入（F 键）→ `SaveSystem.save_game()` + toast；若 `SaveSystem.has_save()` 则 `SaveSystem.load_game()`（加载会覆盖位置/背包/建筑/时间）。
- 玩家出生点：`Config.world.spawn.cell` 的格中心。`Config.get_spawn_world_pos() -> Vector2` 已提供。

## 8. 波次一落地后的补充事实（T3/T5/T6 必读）

- **main.tscn / scripts/main.gd 已由 Organizer 完成**：main.tscn 只有根节点 Main(Node2D, main.gd)；世界、玩家、Buildings(BuildingManager)、BuildMode、DayNightModulate、NightLayer、NightController、UILayer(HUD/InventoryUI/BuildUI) 都由 main.gd 在 `_ready` 里按 §2 节点树装配。子任务自己的测试**不要实例化 main.tscn**（它依赖所有任务的产物），只实例化自己的场景/脚本；集成由 Organizer 做。
  - main.gd 读取的路径：`res://scenes/world.tscn`（需要 `get_entity_layer() -> Node2D`）、`res://scenes/player.tscn`、`res://scenes/ui/hud.tscn`、`res://scenes/ui/inventory_ui.tscn`、`res://scenes/ui/build_ui.tscn`、`res://scripts/building/building_manager.gd`（`new()` 得到 Node2D，名字 "Buildings" 后 add 到 Entities）、`res://scripts/building/build_mode.gd`（`new()` 得到 Node 后 add 到 Main）、`res://scripts/world/night_controller.gd`（`new()` 得到 Node 后 add 到 Main，名为 "NightController"）。
  - 节点树实际类型：`Main/DayNightModulate` 是 **CanvasModulate**；`Main/NightLayer/Vignette` 是 **TextureRect**（铺满、全屏拉伸、`modulate.a` 控制显隐，初始 0，由 night_controller 驱动）；`Main/NightController` 是 Node。
  - main.gd：`EventBus.sleep_requested` → `SaveSystem.save_game()` → `GameTime.skip_to_morning()` → toast；`EventBus.phase_changed` → `SaveSystem.save_game()`（自动存档）+ toast；`manual_save` 动作（F 键）→ `SaveSystem.save_game()` + toast；启动时若 `SaveSystem.has_save()` 则 `SaveSystem.load_game()`；相机 limit 由 main 设置。
  - `BuildMode` 在 main.gd 里被 add 到 Main（根 Node2D）下，所以 **BuildMode 可以 extends Node2D**（这样 `get_global_mouse_position()` 可用），并请在 `_enter_tree`/`_ready` 里 `add_to_group("build_mode")` 供 BuildUI 查找。
- T2 已落地：`Player` 交互距离判定为 `distance_to(target.global_position) <= Constants.INTERACT_RANGE + 24`（统一 +24）；交互目标必须加入 group `"interactable"`；交互节点坐标以**底部落地点**为原点（target.global_position 是其落地点）。
- T4 已落地：HUD 读 `player.interaction_target` 并调用其 `get_interaction_prompt()`；CraftingUI 调用 `building_manager.has_workbench_near(player.global_position)`（1 个参数）；`Crafting.can_craft/craft` 已实现；`Inventory.add_item/remove_item/count_item/has_items/consume_items/get_slot/set_slot/swap_slots/remove_from_slot/get_selected_item/select_hotbar/to_dict/from_dict` 已可用。
- T3 补充：
  - `world.gd` 根 Node2D 在 `_ready` 加入 group `"world"`（幂等）；地面（草地/营地/林地/边界水）、4 面边界 StaticBody2D（layer=1，覆盖 map.border_cells 宽的边缘环）、按 `world.json.spawn_clusters` 确定性摆放 ResourceNode（`ResourceNode` 为 `World/Entities` 子节点，group `"interactable"`，layer=4，mask=0，落地点为节点原点，Sprite2D `centered=false` + `offset=(-w/2,-h)`）。不要放在营地安全圈（`regions.camp.center/radius`）和边界里，彼此间隔 ≥ 1.5 格，距出生点 ≥ 3 格。
  - ResourceNode 额外提供供测试读取的方法：`effective_gather_seconds(actor: Node) -> float`（`base_gather_seconds / gather_mult`，按 actor 当前选中快捷栏物品判定；不匹配工具类型/空手=1.0）、`get_gather_multiplier(actor) -> float`、`progress_ratio() -> float`。
  - 采集完成：产出随机数量进 `actor.inventory`；若背包放不下（`add_item` 返回剩余>0）→ 撤销本次已加入的部分（`remove_item(yield_item, 已加入数量)`）、`EventBus.toast.emit("背包已满，放不下")`、节点不消失（进度停在快满处），返回 false；成功才置 depleted 并 `queue_free()`。匹配工具类型时每次完成采集消耗 1 点耐久（`item.use_durability(1)`，归零则 `inventory.set_slot(inventory.selected_hotbar, null)` + toast「石斧用坏了」+ `EventBus.hotbar_changed`）。
  - 采集进度显示：ResourceNode 自绘（头顶小进度条），不影响 HUD。
- T5 补充：
  - 6 个 `scenes/buildings/*.tscn` 可极简（root StaticBody2D + script building.gd），视觉与碰撞由 `building.gd` 按 `build_id` 的 def 在 `_ready` 里建；BuildingManager `place_building` 在 `add_child` 前调用 `b.setup(build_id, cell)`。
  - `find_building_at(world_pos)` 命中判定：grid_aligned 建筑按以落点为中心的 64×64 方框；自由建筑按 `[pos.x-w/2, pos.x+w/2] × [pos.y-h, pos.y]`；多个命中取中心最近。`demolish_at_world` 走 `remove_building(b, true)`。
  - 放置扣料：`inventory.count_item(build_id) > 0` 且该物品 `def.type=="building"` 且 `def.place_id==build_id` → `remove_item(build_id, 1)`；否则 `inventory.has_items(def.cost)` → `consume_items(def.cost)`；都不满足 toast「材料不足」。
  - 放置几何校验（BuildMode.can_place_at_world / try_place_at_world 共用）：在地图可玩区域内（离四边 ≥ border_cells 格）、不压玩家（`PLACE_MIN_PLAYER_DISTANCE`=48px，按落点距离）、不与资源节点/已有建筑/水面重叠（资源障碍半径约 36px，建筑按 AABB 间距 > 8px）、`needs_workbench` 建筑必须在工作台 256px 内。
  - `BuildingManager.remove_building(b, refund=true)`：按 `def.cost` 逐项 `floor(count * refund_ratio)` 返还材料（`player.inventory.add_item`），然后 `building_removed` 信号（带 build_id）并 `queue_free()`。
  - BuildUI：`scenes/ui/build_ui.tscn` root Control（默认隐藏，鼠标过滤按需设置），监听 `build_mode_changed`；6 个按钮显示 图标(def.icon)+名称+材料文字+数字键 1–6；点击调 `BuildMode.select_build(id)`；选中高亮监听 `build_selection_changed`；放在底部居中、快捷栏上方（避开 HUD 快捷栏区域）。
- T6 补充：
  - `GameTime.time_warning` **仅在白天相位**（天要黑了）触发一次；夜晚相位不触发。
  - `GameTime.apply_save_state(d)` 只设置 phase/elapsed/day，不发射 phase_changed（HUD / NightController 通过轮询 GameTime.phase 自适应即可，NightController 每帧向目标色 lerp，天然自愈）。
  - 为便于测试，`GameTime` 提供 `advance_for_test(seconds: float) -> void`（同步推进内部计时并触发与 `_physics_process` 相同的相位切换/预警逻辑，不受 start_paused 影响）；`_physics_process(delta)` 在 `start_paused == false` 时调用同一内部 `_advance(delta)`。
  - `SaveSystem.save_game()` 即使在测试场景里缺 group 节点也不崩溃：能取到哪些状态就存哪些（缺 player 时 player 字段仍写默认空结构，缺 building_manager 时 buildings 写 []），但读档到真实 main 场景时必须完整还原。`load_game()` 校验失败返回 false 并 push_warning，不改动现有状态。
  - `night_controller.gd`：`get_current_modulate() -> Color`（当前 CanvasModulate 颜色）与 `get_darkness() -> float`（0=白天 1=夜晚，当前过渡值）供测试断言。
- T3 补充（仅此一处）：
  - `world.gd` 根 Node2D 在 `_ready` 加入 group `"world"`（幂等）；地面（草地/营地/林地/边界水）、4 面边界 StaticBody2D（layer=1，覆盖 map.border_cells 宽的边缘环）、按 `world.json.spawn_clusters` 确定性摆放 ResourceNode（`ResourceNode` 为 `World/Entities` 子节点，group `"interactable"`，layer=4，mask=0，落地点为节点原点，Sprite2D `centered=false` + `offset=(-w/2,-h)`）。不要放在营地安全圈（`regions.camp.center/radius`）和边界里，彼此间隔 ≥ 1.5 格，距出生点 ≥ 3 格。
  - ResourceNode 额外提供供测试读取的方法：`effective_gather_seconds(actor: Node) -> float`（`base_gather_seconds / gather_mult`，按 actor 当前选中快捷栏物品判定；不匹配工具类型/空手=1.0）、`get_gather_multiplier(actor) -> float`、`progress_ratio() -> float`。
  - 采集完成：产出随机数量进 `actor.inventory`；若背包放不下（`add_item` 返回剩余>0）→ 撤销本次已加入的部分（`remove_item(yield_item, 已加入数量)`）、`EventBus.toast.emit("背包已满，放不下")`、节点不消失（进度停在快满处），返回 false；成功才置 depleted 并 `queue_free()`。匹配工具类型时每次完成采集消耗 1 点耐久（`item.use_durability(1)`，归零则 `inventory.set_slot(inventory.selected_hotbar, null)` + toast「石斧用坏了」+ `EventBus.hotbar_changed`）。
  - 采集进度显示：ResourceNode 自绘（头顶小进度条），不影响 HUD。

## 8. 并行纪律
- 只写自己名下的文件；需要给别人追加字段/信号：只能**追加**（信号追加、JSON 追加可选字段），不能改名/删除既有字段，并在交付说明里写明。
- 每组改完必须自测：`& "D:\GameDev\tools\Godot\Godot_v4.8-stable_win64_console.exe" --headless --path D:\GameDev\project\ashland --import` 0 个脚本解析错误，并写一个临时 headless 自测脚本（放到 `res://tools/_selftest_<任务号>.gd`，可保留）跑通自己的验收点。
- headless 脚本两种跑法任选：`--script res://tools/_selftest_x.gd`（`extends SceneTree`，`_initialize()` 里 `await process_frame` 要用 `await process_frame` 或 `_process` 推进；注意 --script 模式下 autoload 可能不存在，可手动 `root.add_child(load("res://scripts/autoload/config.gd").new())` 并 `node.name="Config"` 后测试，或直接测试 `preload` 的类）；或 `--headless --path . res://tools/_selftest_x.tscn`（场景方式，autoload 正常）。**不允许**为了让测试通过而修改别人的契约。
- 交付格式：改动文件清单（绝对路径）、公开接口实现是否与契约一致、自测命令与真实输出摘要、已知问题/待办。禁止编造测试通过。