# M3 视觉换血 + 动态手感 —— 实现契约（唯一口径）

> 起因：用户反馈 M2 画面偏题（绿草松树卡通少年像模板小游戏）、没有动态（滑动平移 / 采集攻击无动作 / 环境死板 / 鼠标完全没用）。
> 本文件固定「美术素材清单与规格」「各脚本职责与公开接口」「验收口径」，美术指导、代码实现与验收都以此为准。
> 数值/玩法逻辑一律不改：资源 id、产出、采集时长、怪物数值、存档结构、AI 行为全部保持 M2 现状。

## 0. 通用

- 工程根 `D:\GameDev\project\ashland`；Godot `D:\GameDev\tools\Godot\Godot_v4.8-stable_win64_console.exe`；运行器 `tools\_g.ps1 <超时秒> <godot参数...>`。
- headless 自测：`tools\_g.ps1 200 --headless --path D:\GameDev\project\ashland --script res://tools/<file>.gd`（输出重定向后检查 `=== exit: 0 ===`、`SCRIPT ERROR|ERROR:` 行）。
- 风格：手绘墨线 + 废土黄沙色板；禁止灰盒/纯色方块；新素材一律 Pillow 程序绘制（`tools/gen_wasteland_art.py`）。
- 每个子任务只写自己「独占文件」清单内的文件；需要别人文件配合时写进回报，不要越界改。
- 改完任何 `.gd` 后若运行报资源缺失，等美术素材落盘并由主线 `--import` 后再跑。
- 自测脚本要求：用 `_g.ps1` headless 跑，退出码 0、无 SCRIPT ERROR / ERROR 行，最后一行打印 `== M3 <领域> selftest 结束：PASS（PASS n / FAIL 0）==`；用真实断言（不编造数字），把真实输出数字写进回报。

## 1. 美术素材清单（美术指导产出）

### 1.1 原地覆盖（保持像素尺寸完全相同，文件名路径不变；旧图可备份到 `assets/_old_m2/`）
| 路径 | 尺寸 | 废土新内容 |
|---|---|---|
| assets/placeholder/tile_grass.png | 64×64 | **黄沙地**（主地表，暖黄沙纹+风纹） |
| assets/placeholder/tile_forest.png | 64×64 | **枯树林地**（暗褐腐土/沙土 + 碎枯枝落叶） |
| assets/placeholder/tile_camp.png | 64×64 | **营地**（踩实龟裂旱地+灰烬沙） |
| assets/placeholder/tile_water.png | 64×64 | **边界**：断崖/裂谷焦黑崖壁（不再是蓝色水环） |
| assets/art/tile_danger.png | 64×64 | **危险区**：暗红褐骨土/焦土 |
| assets/art/tile_pollution.png | 64×64 | **污染区**：病态绿紫异色地表 |
| assets/placeholder/tree.png | 96×144 | **枯树**（扭曲枯枝、灰白树皮、无叶或极少枯叶） |
| assets/placeholder/bush.png | 64×48 | **枯灌木**（干枯荆棘丛） |
| assets/placeholder/rock.png | 88×72 | **裸岩**（风化砂岩） |
| assets/art/res_herb_plant.png | 56×48 | 耐旱草药（灰绿/暗紫花） |
| assets/art/res_berry_bush.png | 56×48 | 沙棘状带红果干灌木 |
| assets/art/res_iron_ore.png | 80×64 | 锈铁矿/废钢残块 |
| assets/art/res_spring.png | 96×64 | 水源点（小水洼/旧管出水） |
| assets/placeholder/building_wall_wood.png | 同现尺寸 | 木桩+锈铁皮围挡 |
| assets/placeholder/building_door_wood.png | 同上 | 废铁框木门 |
| assets/placeholder/building_workbench.png | 同上 | 废铁工作台 |
| assets/placeholder/building_campfire.png | 同上 | 石圈焦木篝火 |
| assets/placeholder/building_bed.png | 同上 | 旧帆布行军床 |
| assets/placeholder/building_chest.png | 同上 | 锈铁箱 |
| assets/placeholder/icon_wood/plank/stick/fiber/stone/stone_axe/workbench/campfire/bed/chest/wall_wood/door_wood.png | 同现尺寸 | 废土质感对应图标重绘（枯木段/废木板/枯枝/干纤维/风化石/锈斧…） |
| assets/art/monster_night_critter.png | 同 data sprite_size | 夜行小兽：衰败野兔/狐变异体（骨刺/多目/黄眼） |
| assets/art/monster_wasteland_dog.png | 同上 | 荒原野犬：掉毛、外露肋骨、红眼 |
| assets/art/monster_poison_sac_bug.png | 同上 | 毒囊虫：甲壳+半透明绿光毒囊 |
| assets/art/monster_armored_beast.png | 同上 | 重甲巨兽：骨甲/锈铁甲片 |
| assets/art/monster_pollution_predator.png | 同上 | 污染区掠食者：多眼/晶簇增生/紫绿脓光 |
| assets/art/companion.png | 48×72 | 阿禾新形象静态图（旧代码兼容用） |

注意：`data/monster.json` 的 `sprite_size` 与 `data/world.json` 的 `sprite_size` 不改；覆盖图尺寸必须与旧图一致（先用 Pillow `Image.open(...).size` 读旧图尺寸）。

### 1.2 新增目录 `assets/art/wl/`
| 文件 | 尺寸 | 说明 |
|---|---|---|
| player_sheet.png | 432×440（6 列 × 5 行，单帧 72×88） | 主角动画图集（朝右；脚底锚点在单帧 (36, 84)）。行：0=idle 4 帧(列0–3，列4–5 空白)，1=walk 6 帧，2=run 6 帧，3=gather 砍/采动作 5 帧（列0–4：前倾抬手→落手），4=attack 挥击 5 帧（列0–4：蓄力→横斩收势）。每帧必须画出明显不同姿态 |
| companion_sheet.png | 432×440 同规格 | 阿禾：废土拾荒者/行脚医师（防沙围巾+护目镜+旧斗篷+挎包，青绿/赭石调） |
| dust_puff.png | 64×64 | 半透明白灰烟尘团（代码 modulate 上色） |
| dust_small.png | 24×24 | 小尘点 |
| smoke_puff.png | 96×96 | 柔和烟团 |
| chip_wood.png / chip_stone.png / chip_fiber.png / chip_meat.png | 12×12 | 碎屑粒子（木屑/石屑/纤维/肉沫） |
| slash_arc.png | 128×128 | 月牙弧光（白/暖白，代码 modulate） |
| ripple_ring.png | 96×96 | 点击涟漪细环（白） |
| target_ring.png | 96×96 | 目标高亮圈（金/橙外环+四角刻度） |
| shadow_blob.png | 64×32 | 软椭圆脚下阴影 |
| ember.png | 8×8 | 火星亮点 |
| flame_0.png … flame_3.png | 48×64 | 篝火火焰 4 帧循环 |
| leaf_dry.png | 10×8 | 干叶/碎屑（风沙飘物） |
| sand_grain.png | 6×6 | 沙粒 |
| cloud_shadow.png | 512×512 | 柔边云影团（白→alpha，代码调暗色） |
| glow_warm.png | 256×256 | 径向暖光晕 |
| glow_pollution.png | 256×256 | 径向病态绿紫光晕 |
| decal_bones.png | 64×48 | 半埋骸骨装饰 |
| decal_rust_wreck.png | 96×56 | 锈铁残骸装饰 |
| decal_crack.png | 64×48 | 地面裂纹贴花（透明底） |
| grass_tuft_dry.png | 32×24 | 干枯草丛装饰 |
| wl_ground_gravel.png | 64×64 | 砾石荒原地表（沙地变体，偏灰棕+砾石颗粒） |
| wl_ground_oasis.png | 64×64 | 绿洲湿土/短草地表 |
| wl_water_oasis.png | 64×64 | 绿洲水面（基底） |
| wl_water_oasis_b.png | 64×64 | 绿洲水面波光帧 B（代码交替/叠加用） |
| reed_dry.png | 48×64 | 绿洲边芦苇/香蒲（装饰） |

### 1.3 文档
- `docs/art_bible.md`（美术圣经：参考调研结论、废土色板 hex、地表/植被/怪物/建筑/道具/角色设定、素材清单与规格、光照氛围、动画与特效规范、审查清单）
- `docs/art_preview_wasteland.png`（全部新旧素材接触表）
- `tools/gen_wasteland_art.py`（生成器，可重复运行）

## 2. 共享特效接口（归属：生物物件动效组，所有组可调用）

`scripts/fx/fx.gd`：`class_name Fx`（静态工具，`extends RefCounted` 或 Node 均可；**不得**依赖 autoload 标识符）。
FX 节点挂到 `main.get_node_or_null("World/FxLayer")`（不存在则用 `world` 节点；拿不到 main/world 时全部函数直接 return，不报错）。
```gdscript
static func dust(pos: Vector2, scale: float = 1.0, color: Color = Color(1, 1, 1, 1)) -> void
static func smoke(pos: Vector2, scale: float = 1.0) -> void
static func chips(pos: Vector2, kind: String = "wood", count: int = 4) -> void   # kind: wood/stone/fiber/meat/leaf
static func slash(pos: Vector2, dir: Vector2, color: Color = Color(1.0, 0.9, 0.6, 0.95), scale: float = 1.0) -> void
static func float_text(pos: Vector2, text: String, color: Color = Color(1, 1, 1, 1), big: bool = false) -> void
static func ring(pos: Vector2, color: Color = Color(1.0, 0.88, 0.55, 1.0)) -> void
static func get_spawned_count() -> int   # 自测用：自启动以来生成过的 FX 节点总数（累计计数即可）
```
`pos` 一律世界坐标。FX 节点用 `_process` 或 Tween 自走自毁（`queue_free`），不参与碰撞、不阻挡输入（`z_index` 高于实体即可，或放 FxLayer（z_index=50））。

## 3. 各组独占文件与要求

### 3.1 组 P：鼠标点击移动 + 角色动画 + 手感（玩家/队友）
独占：`scripts/controllers/human_controller.gd`、`scripts/player/player.gd`、`scripts/player/player_anim.gd`(新)、`scripts/player/click_marker.gd`(新)、`scripts/ai/companion_manager.gd`（仅改贴图/动画挂载处）、`tools/_selftest_m3_mouse.gd`(新)。
可调用：`scripts/fx/fx.gd`（Fx.dust/slash/float_text…，不存在时脚本内 `has_method` 判空容错，避免依赖顺序）。
要求：
1. HumanController（键鼠混合，《饥荒》式点地移动）：
   - 左键点空地 → 玩家走到落点（400px 内走路；更远可保持走路；到达 12px 内停）；WASD 输入按下时立即取消点击目标；点击新目标覆盖旧目标。
   - 左键点中可交互物（资源节点/掉落包裹/建筑/水源点，命中半径约 28 世界像素）→ 走到可交互距离内自动开始长按交互（资源：采集；水源/建筑：按交互逻辑），完成后停；点中怪物（命中半径约 30px）→ 走到近战距离内持续攻击（朝怪方向）。
   - 左键点空地/怪物时也要让玩家面向点击方向（攻击挥击朝鼠标）。目标死亡/消失 → 自动停止。
   - 右键保持 M2 语义（建造模式右键拆除等），不改。E 键长按/短按交互保持。建造模式（`EventBus.build_mode_active`）下：禁用点击移动与点击攻击（左键留给放置），WASD 仍可动。`EventBus.ui_blocking_input` 为 true 时返回全零意图（现有行为保持）。
   - 可测试：字段 `aim_dir: Vector2 = Vector2.ZERO`；方法 `simulate_click(world_pos: Vector2) -> void`（把一次点击排入待处理，下一帧同真实点击走同一内部 `_handle_click(world_pos)` 路径）；`has_move_target() -> bool`；`get_move_target() -> Vector2`；`cancel_move_target() -> void`。真实鼠标路径：`Input.is_action_just_pressed("attack")` 且未点中 UI（`get_viewport().gui_get_hovered_control()` 为 null 或 mouse_filter==IGNORE）且未处于建造模式时，取 `actor.get_global_mouse_position()` 调 `_handle_click`。
   - `_handle_click` 命中顺序：怪物（group monsters 中存活且在 30px 内最近）→ 可交互节点（优先 group interactable；其次 group buildings 里带交互的建筑；命中判定= 节点贴图 AABB 近似：用节点 global_position + 半径 30px 或取碰撞/贴图矩形均可）→ 空地。存 `goal_node`（弱引用语义：每帧校验 is_instance_valid && is_inside_tree）。
   - 走位意图：朝 goal 的 `KEY_MOVE` 归一化；到达可交互距离（`Constants.INTERACT_RANGE` 内即停，留 8px 余量）后：资源/建筑/掉落 → 置 `KEY_INTERACT=true`（长按）且移动归零（若交互目标是资源且当前 InteractionArea 的 target 非空即可，Player 既有逻辑用自身 interaction_target）；怪物 → 距离 ≤ 48px 时置 `KEY_ATTACK=true` 且给一个朝向怪的移动分量（或配合 aim_dir 让 Player 转向）。
   - **不得**改 PlayerController 的 7+1 个意图键集合（M1/M2 断言依赖 normalize_intent 的键）；额外方向信息用 `aim_dir` 字段传。
2. Player：
   - `_ready`：按新图集设置 Sprite（`hframes=6, vframes=5, frame=0, centered=false, offset=Vector2(-36,-84)`，`texture=res://assets/art/wl/player_sheet.png`；若该文件不存在则回退旧玩家贴图逻辑，不崩）。**替换/绕过**旧的 `_fix_sprite_landing`（图集不该用整图 bbox 定位）。
   - `_physics_process`：静止且 `aim_dir` 非零时 `facing = aim_dir.normalized()`（仅当本帧无移动）；其余移动/意图/战斗/交互逻辑与 M2 完全一致（accepted assertions 依赖 `velocity`、`facing`、耗体力、冷却、gather、attack）。**注意** acceptance_m2 的跟随/攻击/采集测试直接给队友/玩家设置 `global_position` 与用 AI 意图驱动，不能被点击逻辑影响（队友用 CompanionAgent，不经过 HumanController）。
   - 每帧把状态喂给 `PlayerAnim`：移动速度比例（0/idle，走=walk 行，跑=run 行）、采集（ResourceNode 正在 hold_interact 时进入 gather 行循环）、攻击（`Combat.player_try_attack` 成功挥击时触发 attack 行播放一次）、受击（`status.damaged` 信号 → 闪红/抖动一下）。
   - 挂 `ClickMarker`（仅 HumanController 的玩家，队友不挂）：加到 `get_parent()`（Entities 层）的独立 Node2D；按鼠标 hover 显示目标高亮圈（target_ring，脉动）+ 名称/操作提示文字（如「左键 砍伐 · 枯树」，用 Label 或 `draw_string`，字体 `assets/fonts/LXGWWenKai-Regular.ttf`）；点击时在落点播 ripple_ring 扩散；有移动目标时在目标点画一个小标记圈。UI 阻塞/建造模式时隐藏。
3. PlayerAnim（`scripts/player/player_anim.gd`，`extends Node`，由 Player 在 `_ready` 里 new 并 add_child）：
   - 图集帧动画：idle 行 0（4 帧，4–6fps 循环）、walk 行 1（6 帧，10fps）、run 行 2（6 帧，14fps）、gather 行 3（5 帧，10fps 循环，可带 1.5px 前倾）、attack 行 4（5 帧，18fps，只播一次回 idle）。
   - 程序化：行走/奔跑时身体倾斜（rotate ±0.04–0.07rad 按速度）与轻微上下 bob（±2px）、缩放挤压（run 时 1.04/0.96 微缩放）；朝左 `flip_h = true`（以 facing.x 判定）；脚下 `shadow_blob` 椭圆阴影（不随翻转/倾斜）。
   - 脚步扬尘：走路每 ~0.28s、跑步每 ~0.16s 在脚下调用 `Fx.dust`（跑时更大/更密）；攻击时调 `Fx.slash`（朝 facing 前方 28px，颜色金/暖白，武器为粗铁刀偏红可用同色）；采集时 `ResourceNode` 负责碎屑，玩家侧只需 gather 动作。
   - 对外：`func play_attack() / play_gather(active: bool) / is_playing_attack() -> bool / get_current_row() -> int / get_frame_index() -> int`（自测读帧/行）。
4. companion_manager：生成队友时把 Sprite 换成 `companion_sheet.png` 图集（同规格）并挂 PlayerAnim（队友也会播 idle/walk/attack 帧）；保留 group/相机/权限等一切 M2 行为。
5. 自测 `tools/_selftest_m3_mouse.gd`（headless，可加载 main.tscn）：
   - 模拟点击空地 → 玩家位移向落点（N 帧后距离明显缩小）、到达后停；模拟点击远处资源（如 bush/tree）→ 位移靠近 → 进入 gather 行且资源 progress>0 或背包数量增加（限时）；模拟点击怪物 → 靠近并造成伤害（怪物 hp 下降或 attack 行被触发）；WASD 输入取消点击目标（`has_move_target()` 变 false 可不强制）；建造模式/UI 阻塞时 simulate_click 不产生移动；PlayerAnim 行号在移动/攻击/采集时变化（读 `get_current_row()`/`get_frame_index()`）；`Fx.get_spawned_count()` 因脚步扬尘/挥砍而增加。

### 3.2 组 W：废土地表 / 氛围 / 世界装饰
独占：`scripts/world/world.gd`、`scripts/world/ambience.gd`(新)、`scripts/world/night_controller.gd`、`data/world.json`、`scripts/core/constants.gd`（仅允许改 `DAY_MODULATE` / `NIGHT_MODULATE` 两个颜色值，不得动其它常量）、`tools/_selftest_m3_world.gd`(新)。
要求：
1. 地表（world.gd）：仍读 `Config.world.regions`；`regions.grass.tile` 改指 `assets/placeholder/tile_grass.png`（美术指导已原地改成黄沙）；新增：
   - `regions.gravel`（砾石荒原）：不写 tile 路径固定值也行，但数据驱动约定：`{"tile":"res://assets/art/wl/wl_ground_gravel.png"??}` —— 注意：砾石地表用 `assets/placeholder/tile_grass.png` 之外新增？→ 采用：**在 `assets/art/wl/` 追加下列由美术指导生成的图**（并入 §1.2 清单）：`wl_ground_gravel.png`(64×64 砾石荒原). 地表分配算法（确定性、无随机源）：边界格→border tile；营地半径→camp；污染区→pollution；危险区→danger；枯树林地（forest centers,r）→forest；**绿洲**：`regions.oasis = {"centers":[[24,36],[40,28]],"radius":2,"ground_tile":"res://assets/art/wl/wl_ground_oasis.png","water_cells":[[24,36],[40,28]]}`：中心格为水面（`wl_water_oasis.png` 交替 `wl_water_oasis_b.png`），半径内其余为绿洲湿土；**砾石荒原**：在非边界/非营地/非其它区域内按确定性哈希 `((x*73856093) ^ (y*19349663) ^ ((x+y)*83492791)) % 100 < 22` → gravel（让地表不单调）；其余→sand（grass.tile）。
   - 数据：`data/world.json`：`regions.grass.tile = res://assets/placeholder/tile_grass.png`（美术已重绘为黄沙）、`regions.gravel = {"tile":"res://assets/art/wl/wl_ground_gravel.png"}`、`regions.oasis = {...}`。**不要**改 spawns / spawn_clusters / resources 的 id/数值；`resources.*.display_name` 与 `prompt` 可以改成废土叫法（tree→「枯树」，bush→「枯灌木」等），id 与 yield 不变。水源点 cluster 的位置保持不变（oasis 中心就放在两个 spring 附近：spring 固定点约 (24,36) 与 (40,27)，绿洲水格取 (24,37) 与 (40,28) 之类，确保与 spring 不重叠、且不在营地 r+1 内；请自行核对 spring 实际 cell）。
2. 世界装饰（world.gd 或 ambience.gd）：确定性摆放**非碰撞**纯装饰（不进 group interactable、不挡路、不影响 `get_resource_nodes()`）：在沙地/枯林地随机（哈希）放 `decal_bones`、`decal_rust_wreck`、`decal_crack`、`grass_tuft_dry`、`leaf_dry`；绿洲边放 `reed_dry`；密度适中（全图 ~120–180 个），透明度略低融入地面；玩家营地内别放（避免遮挡），距资源/出生点保持净空；画在地面之上、实体之下（y_sort 或 z_index=-5 的独立 Node2D）。
3. 氛围 `scripts/world/ambience.gd`（world 在 `_ready` 里 new 并 add_child，名字 `Ambience`；自绘/节点自管；headless 无报错）：
   - 风沙粒子：屏幕视野内飘动的沙粒（`sand_grain.png`）+ 少量干叶（`leaf_dry.png`），风向自左→右略向下，速度 ~（120–260, 20–60）px/s，越界回绕；用固定种子随机初始位置，数量 ~40 沙粒 + 10 干叶；跟随相机（以玩家/相机中心为参考范围 1400×820）。
   - 云影：2–3 片 `cloud_shadow.png` 大软影（scale 2.5–4，深色低 alpha 0.10–0.16）自左向右缓慢漂移（20–35px/s），回绕；白天可见，夜晚淡出（读 GameTime.phase 或 night_controller 的 darkness）。
   - 污染区光晕：在污染区中心（(58,58) 格中心）或边缘放 2 个 `glow_pollution.png`（additive 混合、alpha 呼吸脉动 sin），在夜间更亮。
   - 全部只读时间/相机，不改任何游戏状态。
4. 光照：`night_controller.gd` + Constants：白天 = 暖黄烈日（如 `Color(1.0, 0.93, 0.80)` 附近，注意 M1 断言只要求夜晚比白天暗），夜晚 = 冷蓝紫雾（如 `Color(0.42, 0.46, 0.72)` 附近，保持夜晚明显更暗）；夜晚暗角沿用。若需要可给夜晚加一层极淡蓝紫 CanvasLayer 雾（不必）。
5. 自测 `tools/_selftest_m3_world.gd`（headless）：加载 main 后断言：`tile_grass`/`tile_forest`/`tile_water` 像素主色已非绿色（读 `Image` 平均 G 不显著大于 R/B，且与旧 M2 绿色差异明显——直接断言「平均 G <= max(R,B)+10」类可信启发式）；oasis 水格存在（检查 ground cells 里引用了 `wl_water_oasis`，或提供 `get_ground_cells()` 查询接口）；ambience 节点存在、`get_sand_count()`/`get_cloud_count()` ≥ 阈值；装饰节点数量在 100–200 区间；`get_resource_nodes()` 数量仍 = M2 的确定值（先跑 acceptance_m1/m2 为准确认；一般 130 个 + 新增点）；昼/夜 modulate 颜色满足上述方向。

### 3.3 组 M：生物 / 物件 / 反馈动效
独占：`scripts/fx/fx.gd`(新)、`scripts/world/resource_node.gd`、`scripts/monsters/monster.gd`、`scripts/monsters/monster_manager.gd`（仅视觉相关，如不改最好）、`scripts/world/loot_drop.gd`、`scripts/building/building.gd`、`scripts/building/building_manager.gd`（仅视觉相关）、`tools/_selftest_m3_fx.gd`(新)。
要求：
1. `scripts/fx/fx.gd`：按 §2 接口实现；节点放 `World/FxLayer`（world 下自动建，`z_index=50`）；粒子/精灵用 `_process` 手写动画（位置、缩放、alpha、旋转），生命周期 0.25–0.9s；用 `assets/art/wl/` 贴图；累计 `get_spawned_count()`。
2. ResourceNode：`hold_interact` 每次生效（无论是 `_gather_tick` 还是 progress 推进的同一入口）触发：贴图摇晃（rotation ±0.04–0.08 rad 衰减，或 offset 抖动）+ `Fx.chips(pos, kind)`（tree→wood, rock/iron_ore→stone, bush/herb/berry→fiber）+ 少量 `Fx.dust`；枯竭消失时 `Fx.dust` + 碎裂感（可 scale 缩小 0.1s 后 free，但**保持原有被采空后立即 `remove_from_group(INTERACTABLE); queue_free()` 的行为契约**——现有实现被 acceptance 依赖，可在 `_depleted` 里先播 0.12s 动画再 free？不行：验收断言采空后节点被移除。→ 方案：采空时先 `Fx.dust` + `Fx.chips` 大量再把自身 queue_free，保持原逻辑）。采集完成/进度变化不得改数值与时长。
   - 建筑类水源/箱子等不在 ResourceNode。
3. Monster：精灵新贴图（美术覆盖，代码不改路径）；视觉：出场淡入+缩放弹入 0.18s；idle 呼吸 bob（±1.5px，sin）；追击时轻微左右摆动；攻击前摇扑击（朝目标方向快速位移 6px 回弹，不改变逻辑伤害时点/数值）；受击：闪白强化（modulate 亮白 0.08s，已有 flash_timer 可复用）+ 顿帧感（小缩放抖动）；死亡：0.35s 内缩小 + 淡出 + `Fx.dust`/`Fx.chips`（按怪种：虫/兽），然后照旧走原死亡逻辑；对玩家造成的受击保持现状。不得改任何战斗数值/状态机/计时（acceptance_m2 §8 的时序断言依赖 `_physics_process`）。
4. LootDrop：待机上下轻浮（±2px）、微光；`on_interact` 拾取成功时播放「飞向拾取者」：把剩余要消失的包裹节点用 0.18s 缩放/位移动画送向 actor 后 queue_free（注意现有断言：拾空后包裹节点被移除——动画结束后 queue_free 仍成立，但验收在 `E` 后立刻 `await _frames(1)` 就检查包裹不存在 → 所以**包裹逻辑节点必须立即完成拾取与移除契约**：做法是逻辑节点照旧立即 queue_free，视觉上的「吸附飞行」换成 `Fx` 生成一个纯视觉飞行动画（用 loot_drop 贴图/物品图标）即可）+ `Fx.float_text(actor.global_position + up, "+木材×2")`。
5. Building：`place`/落地完成后弹入动画（scale 0.7→1.08→1.0，0.22s）+ `Fx.dust` 尘烟；拆除时 `Fx.dust` + `Fx.smoke`；篝火（campfire）节点增加火焰子精灵 4 帧循环（flame_0..3，~10fps，上下轻摆 + `Fx` 少量火星 `ember` 由篝火定时器周期性生成或自管粒子）+ 头顶 `glow_warm` additive 呼吸。注意 `BuildingManager.get_buildings()`、`buildings` 组、拆除逻辑、成本等不动。
6. 自测 `tools/_selftest_m3_fx.gd`（headless 加载 main）：调用 `Fx.dust/slash/chips/float_text/ring/smoke` 后 `Fx.get_spawned_count()` 增加；FxLayer 存在；生成资源并模拟采集若干帧 → 资源 Sprite 的 rotation/offset 有变化（摇晃）且 spawned 增加；生成怪物 `take_hit` → 怪物 sprite modulate/scale 变化、飘字存在（读 `_floaters`），击杀后 0.5s 内怪物被移除且 spawned 增加；建造 campfire → 火焰子节点存在且 `frame` 在 N 帧内变化；拆除 → spawned 增加；LootDrop 拾取后节点被移除且 spawned 增加。

## 4. 主线（我）负责
`tools/acceptance_m3_art.gd`/`tools/capture_screenshots_m3_art.gd`、`docs/art_rework_report.md`、`README.md`、`tools/run_acceptance.ps1` 扩展、导出 exe、最终整合与修复。