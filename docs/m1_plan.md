# 《烬土》M1 开发拆分方案与验收清单

> 对应需求：`docs/requirements_v1.1.md` §M1（原文："空手出生后，能砍树、采石、做石斧、做工作台、做篝火；能进入建造模式放墙、门、床、箱子；昼夜能正常切换，夜里变暗，睡觉能跳到第二天。验收：从开局到在床上睡到第二天，全程无报错。"）+ AI 穿插（MVP 步骤 1：控制器接口占位）
> 引擎：Godot 4.8-stable（`D:\GameDev\tools\Godot\Godot_v4.8-stable_win64_console.exe`）· GDScript · 2D 精灵 + Y-sort
> 工程根目录：`D:\GameDev\project\ashland\`

---

## 1. M1 技术基线（所有子任务必须遵守）

| 项 | 定稿 |
|---|---|
| 渲染 | `gl_compatibility`（OpenGL 3.3，已实测通过），可切换 |
| 窗口 | 1280×720，stretch `canvas_items`，aspect `expand` |
| 逻辑帧 | 固定 60Hz（`_physics_process`），不依赖 `_process` 做游戏逻辑 |
| 格子 | 64×64 px；M1 占位地图 64×64 格（4096×4096 px），四边封闭 |
| 深度排序 | `Node2D.y_sort_enabled = true`（地面层不参与排序，物件/角色层参与） |
| 数据 | `res://data/*.json`，全部数值走配置；`Config` 启动时做 schema 校验，失败显式报错并退出 |
| 美术 | 占位图由 `tools/gen_placeholder_art.py`（Python 3.14 + Pillow）生成到 `res://assets/placeholder/`，不依赖外部付费资源 |
| 第一版 AI | 仅接口占位：`PlayerController` 抽象 + `HumanController` + `AIController`(stub)；**不接任何真实 API** |

## 2. M1 范围

### In（必须做）
1. 工程骨架：`project.godot`、目录、输入映射（WASD / Shift / 鼠标左键 / E / Tab / B / 1–8 / Esc）、碰撞层命名、启动场景 `scenes/main.tscn`
2. 配置层：`data/status.json`、`item.json`、`recipe.json`、`world.json`（M1 子集）+ 启动校验 + `Config` autoload
3. 地图：64×64 占位地图（营地 / 草地 / 树林点 / 岩石点 / 边界），边界不可走出；Y-sort
4. 玩家：`HumanController` 8 向移动、Shift 跑步、镜头平滑跟随；交互探测提示；**空手可砍树采石（慢），持有工具明显加速**
5. 采集：树（木头）、岩石（石头）、草丛/灌木（纤维）——点击/按住采集，产出进背包
6. 背包 + 制作：24 格（8 快捷栏 + 16 扩展），材料堆叠 20，工具不堆叠；M1 配方：木板（木头→木板）、木棍、石斧、工作台、篝火；工作台附近解锁高级配方，未解锁显示"需要工作台"，材料不足标红
7. 建造模式（B）：格子高亮，放置 墙 / 门 / 床 / 箱子 / 工作台 / 篝火；右键拆除返还一半材料；墙按格放置、工作台/床/箱子/篝火任意空地放置
8. 昼夜：白天 7 分钟 / 夜晚 4 分钟；切换前 30 秒提示"天要黑了"；夜晚变暗（CanvasModulate + 暗角遮罩）；篝火照亮周边
9. 睡眠：床 + 附近无怪物（M1 无怪，直接可睡）→ 跳到第二天早上，恢复精力并刷新昼夜状态
10. 最小存档：昼夜切换自动存 + 床前手动存；保存 位置 / 背包 / 建筑 / 时间；schema `version: 1`、原子写入（.tmp → rename）；启动读档
11. HUD 骨架：左下五条状态条（M1 数值静态 100 占位）、底部 8 格快捷栏、右下当前手持物品 + 耐久条、右上时间/昼夜图标
12. AI 控制器接口（MVP 步骤 1）：`scripts/controllers/player_controller.gd`（基类）、`human_controller.gd`、`ai_controller.gd`（stub，可被 `Player.set_controller()` 替换，占位验证在 headless 测试里用 stub 驱动玩家移动）

### Out（M1 不做，别顺手加）
饥饿/口渴/体力/精力的真实消耗、三种负面状态、水壶/水源、怪物与战斗、经验与天赋、死亡与复活、净化装置、联机、BYOK、真实 API、人设卡、正式地图尺寸标定、音效音乐（可选占位静音）

## 3. 目录与文件归属（并行任务边界，避免改到别人的文件）

```
ashland/
├─ project.godot                     [T1]
├─ docs/                             [主控，只读]
├─ data/{status,item,recipe,world}.json  [T1 建，T3–T6 只能追加字段需在 PR 说明]
├─ scripts/
│  ├─ autoload/config.gd             [T1]
│  ├─ autoload/event_bus.gd          [T1]
│  ├─ autoload/game_time.gd          [T6]
│  ├─ autoload/save_system.gd        [T6]
│  ├─ core/constants.gd              [T1]
│  ├─ controllers/player_controller.gd  [T2]
│  ├─ controllers/human_controller.gd   [T2]
│  ├─ controllers/ai_controller.gd      [T2]
│  ├─ player/player.gd               [T2]
│  ├─ player/interaction_area.gd     [T2]
│  ├─ world/world.gd                 [T3]
│  ├─ world/resource_node.gd         [T3]
│  ├─ items/inventory.gd             [T4]
│  ├─ items/item_instance.gd         [T4]
│  ├─ crafting/crafting.gd           [T4]
│  ├─ building/building.gd           [T5]
│  ├─ building/build_mode.gd         [T5]
│  └─ ui/{hud,inventory_ui,crafting_ui,build_ui}.gd  [T4/T5]
├─ scenes/
│  ├─ main.tscn                      [T3 主场景，T2/T4/T5/T6 挂节点用实例]
│  ├─ player.tscn                    [T2]
│  ├─ world.tscn                     [T3]
│  ├─ resource_node.tscn             [T3]
│  ├─ buildings/*.tscn               [T5]
│  └─ ui/*.tscn                      [T4/T5]
├─ assets/placeholder/*.png          [T7 生成，所有人引用不修改]
└─ tools/
   ├─ gen_placeholder_art.py         [T7]
   ├─ acceptance_m1.gd               [T7]（headless 自动验收）
   └─ run_acceptance.ps1             [T7]
```

## 4. 接口契约（先定死，谁也别改名字）

### 4.1 Autoload（`project.godot` 注册顺序）
- `Config`：`load_all() -> bool`；`items: Dictionary`、`recipes: Array`、`world: Dictionary`、`status: Dictionary`；`get_item(id) -> Dictionary`、`get_recipe(id) -> Dictionary`
- `EventBus`：信号 `inventory_changed`、`hotbar_changed`、`time_warning(seconds_left: int)`、`phase_changed(phase: String)`（"day"/"night"）、`building_placed(id: String)`、`building_removed(id: String)`、`interaction_target_changed(target: Node)`
- `GameTime`：`day_length := 420.0`、`night_length := 240.0`、`elapsed`、`phase`；`is_day() -> bool`、`time_left_in_phase() -> float`、`skip_to_morning()`；`start_paused` 支持测试
- `SaveSystem`：`save_game() -> bool`、`load_game() -> bool`、`has_save() -> bool`、`delete_save() -> bool`；存档路径 `user://save_v1.json`

### 4.2 控制器接口（AI 玩家层的种子，M1 定死）
```gdscript
# scripts/controllers/player_controller.gd
class_name PlayerController
extends RefCounted
# 每个物理帧调用一次，返回意图字典（所有字段必须有默认值处理）
# {"move": Vector2, "run": bool, "interact": bool, "attack": bool, "use_slot": int, "toggle_inventory": bool, "toggle_build": bool}
func poll_intent(actor: Node, delta: float) -> Dictionary: return {}
```
- `HumanController.poll_intent`：读 `Input` 映射
- `AIController.poll_intent`：M1 stub，返回空意图（全 false / 零向量）
- `Player.set_controller(c: PlayerController) -> void`：热替换驱动源
- 验收：headless 测试里把 `HumanController` 换成 stub 的 `AIController`（给它一个"向右走"的测试意图），玩家位置真实发生位移

### 4.3 碰撞层（物理层编号）
| 层 | 名称 | 用途 |
|---|---|---|
| 1 | world | 边界、水面（阻挡） |
| 2 | player | 玩家身体 |
| 3 | resources | 树/石的实体碰撞 |
| 4 | buildings | 墙/门/建筑阻挡 |
| 5 | interact | Area2D 交互探测（不阻挡） |

### 4.4 采集/工具倍率（`data/item.json` 字段）
- 每件工具带 `gather_mult`（如 空手 1.0、石斧 2.5）、`tool_type`（"axe"/"pickaxe"/null）
- 每个资源节点带 `resource_id`、`required_tool`（可空）、`base_gather_seconds`、`yield_item`、`yield_min/max`
- 空手可采一切，但速度慢；不匹配工具类型时不加速

## 5. 任务拆分（供 Organizer 调度）

| 任务 | 负责内容 | 依赖 | 验收产物 |
|---|---|---|---|
| **T1 骨架与配置** | `project.godot`（autoload 顺序、输入映射、渲染设置、窗口）、`constants.gd`、`data/*.json` M1 子集、`Config`（含 schema 校验 + 失败显式报错）、`EventBus` | 无 | headless `--import` 0 错误；校验 4 个 JSON 通过；故意喂坏 JSON 会报错 |
| **T2 控制器与玩家** | `player_controller.gd` / `human_controller.gd` / `ai_controller.gd`(stub)、`player.gd`（8 向移动、Shift 跑、`set_controller`）、`player.tscn`、Camera2D 平滑跟随、`interaction_area.gd` | T1 | headless：stub 控制器能驱动玩家移动；人工：WASD/Shift 手感正常 |
| **T3 地图与采集** | `world.tscn/gd`（64×64 占位图、边界、Y-sort）、`resource_node.gd/tscn`、草丛、采集逻辑（按住 E 或鼠标左键）、产出入背包（调 `Inventory.add_item`） | T1、T2 的 Player 接口、T4 的 `Inventory` 接口 | 空手可砍/采（慢），持石斧砍树加速；边界走不出去 |
| **T4 背包/制作/HUD** | `inventory.gd`（24 格、堆叠 20、工具不堆叠）、`crafting.gd`（配方判定、工作台范围、材料不足）、`hud.tscn/gd`（五条静态状态条、8 格快捷栏、手持物+耐久、时间昼图）、`inventory_ui`、`crafting_ui` | T1 | headless：加物品/堆叠/制作扣料断言通过；人工：Tab 开背包、做石斧/工作台/篝火 |
| **T5 建造** | `build_mode.gd`（B 进入、格子高亮、放置校验、不放人身上）、`building.gd` + `scenes/buildings/*.tscn`（木墙/木门/床/储物箱/工作台/篝火）、右键拆除返还一半材料、`build_ui` | T1、T4（扣料） | 六种建造件可放可拆；返还一半对齐 |
| **T6 昼夜/睡眠/存档** | `game_time.gd`（7/4 分钟、30 秒提示）、`save_system.gd`（schema v1 原子写）、夜晚 CanvasModulate + 暗角、篝火光源（PointLight2D 或 Light2D 占位）、床睡眠→`skip_to_morning()`、昼夜切换自动存 | T1、T2 玩家位置、T4 背包、T5 建筑 | headless：时间推进/跳过断言、存档写读往返一致；人工：夜晚变暗、篝火照亮、睡到第二天 |
| **T7 素材与验收** | `gen_placeholder_art.py` 生成所有占位 PNG（64px 地块、角色、树、石、建筑图标等，统一命名）；`acceptance_m1.gd`（headless 自动验收脚本）；`run_acceptance.ps1`；跑全量验收并出报告 | 全部 | 验收脚本全过 + 人工验收清单逐条打勾 |

**并行纪律**：T1 先落地（其他人等 T1 的 autoload/接口就绪）；T2/T4 可并行；T3/T5/T6 依赖前两者接口，接口按 §4 契约先写桩再填实现；跨任务修改先告知 Organizer。所有代码提交前用 `godot --headless --path D:\GameDev\project\ashland --import` 和 `--check-only`（或对应语法检查）跑一遍，0 报错。

## 6. M1 验收清单（逐条打勾，证据留档）

**自动（headless）**
- [ ] `godot --headless --import` 0 报错 0 警告（或已知警告已说明）
- [ ] `Config.load_all()` 四个 JSON 校验通过；坏数据显式失败
- [ ] stub `AIController` 替换 `HumanController` 后，玩家发生位移（AI 接口占位验证）
- [ ] Inventory：24 格上限、堆叠 20、工具不堆叠；add/remove 断言通过
- [ ] Crafting：材料不足失败、工作台距离判定、扣料正确
- [ ] GameTime：7/4 分钟相位切换、30 秒前告警信号、`skip_to_morning()` 正确
- [ ] SaveSystem：写→读往返一致（位置/背包/建筑/时间）；schema version 存在
- [ ] 全流程脚本：模拟 采集→制作石斧→工作台→篝火→建造墙门床箱→睡到第二天 无错误日志

**人工（真窗口）**
- [ ] 开局在营地出生；WASD 八向移动、Shift 跑步、镜头平滑跟随
- [ ] 空手砍树采石有产出且慢，做出石斧后明显变快
- [ ] Tab 背包 / 24 格 / 拖拽；制作石斧、工作台、篝火；未解锁配方显示"需要工作台"
- [ ] B 模式放墙、门、床、箱子、工作台、篝火；右键拆除返还一半
- [ ] 白天 7 分钟、夜晚 4 分钟；切换前 30 秒提示"天要黑了"；夜晚明显变暗；篝火有光
- [ ] 躺床睡到第二天早上；昼夜状态正确
- [ ] 退出重开：位置/背包/建筑/时间恢复
- [ ] **M1 总验收：从开局到在床上睡到第二天，全程无报错**

## 7. 给验收的固定命令

```powershell
$g = "D:\GameDev\tools\Godot\Godot_v4.8-stable_win64_console.exe"
& $g --headless --path D:\GameDev\project\ashland --import
& $g --headless --path D:\GameDev\project\ashland --script res://tools/acceptance_m1.gd
& $g --path D:\GameDev\project\ashland            # 有窗口人工验收
```