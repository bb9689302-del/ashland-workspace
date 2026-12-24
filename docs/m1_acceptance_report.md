# 《烬土》Ashland — M1 验收报告

- 验收日期：2026-12-19
- 工程根：`D:\GameDev\project\ashland`
- 引擎：Godot 4.8.stable（`D:\GameDev\tools\Godot\Godot_v4.8-stable_win64_console.exe`）
- 输入文档：`docs/requirements_v1.1.md`、`docs/m1_plan.md`、`docs/m1_contract_addendum.md`
- 验收口径：`docs/m1_plan.md` §6「M1 验收清单」+ §7「固定命令」

## 0. 结论总览

| 验收维度 | 结论 | 证据 |
|---|---|---|
| 自动验收（headless，249 断言，10 节） | **PASS 249 / FAIL 0** | `tools/run_acceptance.ps1` → `RUN_ACCEPTANCE: PASS`，exit 0 |
| `--import` 导入 / 类注册 / 解析 | **0 报错 0 警告** | Step 1 exit 0 |
| 模块自测 T1–T6 | **全部 PASS** | 6 个 `_selftest_t*.gd` 复跑通过（见 §4） |
| 真实窗口渲染（1280×720，OpenGL 3.3 Compatibility） | **可正常渲染，窗口模式 240 帧 0 ERROR 0 WARNING** | 4 张截图 + `--quit-after 240` smoke |
| 视觉抽检（4 张截图肉眼核对） | **通过**（抽检中发现 3 处 UI 布局缺陷，均已修复并复验） | `docs/screenshots/*.png`，见 §3 |
| 人工（真窗口键鼠游玩）验收 | **待人工验收**（用户本人跑 `& $g --path D:\GameDev\project\ashland` 逐条确认） | `docs/m1_plan.md` §6 下半部分，见 §6 |

> 本报告只把实际跑过并留下真实输出的项目记为通过；键鼠手感/节奏类项未经真人操作，统一标「待人工验收」。

## 1. 固定命令与真实输出

```powershell
$g = "D:\GameDev\tools\Godot\Godot_v4.8-stable_win64_console.exe"
& $g --headless --path D:\GameDev\project\ashland --import
& $g --headless --path D:\GameDev\project\ashland --script res://tools/acceptance_m1.gd
& $g --path D:\GameDev\project\ashland            # 有窗口人工验收 / 游玩
```

一键端到端（导入 + 验收脚本 + 严格错误门，`[Config]` 坏数据预期噪声块单独过滤）：

```
> D:\GameDev\project\ashland\tools\run_acceptance.ps1
== Step 1: godot --import ==                    # exit 0，无 WARNING / Parse Error
== Step 2: acceptance_m1.gd ==
== ACCEPTANCE M1: ALL PASS (PASS 249 / FAIL 0) ==
RUN_ACCEPTANCE: PASS                            # 退出码 0
```

窗口模式 smoke（真实渲染管线，非 headless）：

```
> tools\_g.ps1 60 --path D:\GameDev\project\ashland --quit-after 240
exit 0，stdout 仅引擎横幅，无 ERROR / WARNING / SCRIPT ERROR
```

窗口模式截图（OpenGL API 3.3.0 - Compatibility - Intel Iris Xe Graphics，输出 4 张 1280×720）：

```
> tools\_g.ps1 90 --path D:\GameDev\project\ashland --script res://tools/capture_screenshots.gd
shot saved: 01_day_hud.png (1280, 720)
shot saved: 02_inventory_crafting.png (1280, 720)
shot saved: 03_build_mode.png (1280, 720)
shot saved: 04_night.png (1280, 720)
exit 0，stderr 空
```

验收明细 JSON：`user://acceptance_m1_result.json`（249 条断言逐条记录；`%APPDATA%\Godot\app_userdata\烬土 Ashland\`）。验收脚本首尾 `delete_save()`，运行后不残留玩家存档。

## 2. 自动验收（249 断言）分节结论

| 节 | 覆盖内容 | 关键断言（摘自验收脚本真实输出口径） | 结论 |
|---|---|---|---|
| 1 | Config 配置层 | `load_all()`=true、errors=0；items 8 / recipes 5 / resources 3 / buildings 6；把 `item.json` 改成坏 JSON 后 `load_all()`=false、errors 非空（24 条预期 `[Config]` 错误，runner 单列过滤）；恢复后重新 true | PASS |
| 2 | 启动干净 | 删档后实例化 `main.tscn` 3 物理帧无崩溃；节点齐备：World、Entities(y_sort)、玩家（在 Entities、位置≈出生点 (2080,2080)）、Buildings、BuildMode、CanvasModulate、NightLayer、Vignette、NightController、HUD、InventoryUI(隐藏)、BuildUI(隐藏)；资源节点 130 > 60 | PASS |
| 3 | AI 控制器接口占位 | 默认 HumanController；替换为 stub AI 后 走路 dx=110（±25%）、跑步 dx=190（±25%）；`ui_blocking_input=true` 时 dx≈0；恢复 HumanController 与原位 | PASS |
| 4 | Inventory | 24 格初始全空；wood×25 占 2 格（堆叠 20）；石斧×2 不堆叠、耐久 60；wood×1000 剩余 = 请求 − 容纳；remove 不足返回 false 且不变；has/consume 成功失败分支；swap_slots；序列化往返（含耐久） | PASS |
| 5 | Crafting | 空背包「材料不足」；plank 扣 wood×1 产 plank×2；篝火在无工作台时提示「需要工作台」且材料不变；工作台旁合成成功；石斧耐久 60；满背包 craft 回滚、wood 不变 | PASS |
| 6 | GameTime | 白天 420 / 夜晚 240 / 告警 30 秒；389s 无告警 → 30s 告警 1 次不重复 → 29s 切 night（day 不变）→ 夜晚不告警 → 140s 切 day（day+1、`day_changed`）→ 新一天第 2 次告警；`skip_to_morning`：night/day=5 → day=6 白天 elapsed=0，保存数据含 slept 标记 | PASS |
| 7 | 夜晚变暗 | 进 night 110 帧后 darkness≥0.99、`modulate.r`≤0.35、vignette.a≥0.99；回 day 110 帧后反向达标 | PASS |
| 8 | 全流程 | 采 wood12 / stone5 / fiber4（产出在 yield_min..max、耗时≈有效时长 ±0.35s）→ 合成 plank×8、stick×1、石斧、工作台 → 石斧砍树有效 2.4s（实测 2.4±0.25s、wood+2..3、耐久 60→59）→ 未放工作台时篝火门槛生效 → 放置 工作台/篝火（PointLight2D+campfires 组）/木墙/木门（非实心可通行）/床/储物箱 共 6 栋、各×1、距玩家≥48px、`building_placed` 发出 6 次 → 放身上失败、边界 (10,10) 失败 → 额外木墙拆除返还 plank 净 −1、建筑回到 6、`building_removed` → 睡觉到 day+1、白天、elapsed<1.0、`slept`、toast → `exit()` 后 `build_mode_active=false` | PASS |
| 9 | SaveSystem 往返 | 存档 version=1，time/player/buildings 齐全、建筑 6；篡改内存后 `load_game()` 还原时间/位置/物品/石斧耐久/建筑 id 与位置（±0.5px），发出 `game_loaded` | PASS |
| 10 | 退出重开 | 新 `main.tscn` 实例的 玩家位置 / wood / plank / 石斧耐久 / 建筑数 / day / phase 与快照一致（elapsed 容差 1.5s）；收尾删档、恢复 GameTime | PASS |

对照 `docs/m1_plan.md` §6「自动（headless）」8 条清单：**全部满足**（逐条对应上表 1、4、5、6、9、3、8 节；`--import` 0 报错 0 警告由 Step 1 与窗口 smoke 共同印证）。

## 3. 视觉抽检与测试期间发现并修复的缺陷

### 3.1 截图抽检（4 张 1280×720，肉眼核对）

| 截图 | 抽检结论 |
|---|---|
| `docs/screenshots/01_day_hud.png` | 营地土地/草地/灌木/岩石可见，玩家居中；左下五条状态条（生命/饱食/口渴/体力/精力 100%）；底部 8 格快捷栏（1 号格选中高亮）；右下「空手」；右上「第 1 天 · 白天 · 剩余 07:00」。无建造栏残留 |
| `docs/screenshots/02_inventory_crafting.png` | 半透明遮罩 + 居中面板（800×520）：左 6×4=24 格网格；右侧「制作」5 条：木板/木棍/石斧/工作台（红字「材料不足」）、篝火（灰显「需要工作台」）；无裁切、无溢出 |
| `docs/screenshots/03_build_mode.png` | 建造栏 6 按钮（1 木墙 / 2 木门 / 3 床 / 4 储物箱 / 5 工作台 / 6 篝火）横排居中于底部快捷栏上方，图标+名称+材料完整在按钮框内（床、篝火两行材料）；与快捷栏、左下状态条无重叠；首按钮选中态高亮 |
| `docs/screenshots/04_night.png` | 夜晚明显变暗（CanvasModulate + 四周暗角遮罩），HUD 不受压暗；右上显示「第 1 天 · 夜晚 · 剩余 04:00」 |

### 3.2 缺陷与修复记录（全部已复验）

| # | 发现阶段 | 现象 / 根因 | 修复 | 复验 |
|---|---|---|---|---|
| 1 | 首次全量验收（真实 main 场景集成） | stderr 6 条 `SCRIPT ERROR: Nonexistent function 'is_in_tree'`：`scripts/player/interaction_area.gd:51`、`scripts/player/player.gd:111/118` 误用 Godot 3 写法 | 改为 `is_inside_tree()` | 全量验收 0 脚本错误；T2 自测复跑 PASS |
| 2 | 同上 | 6 条 `queued_for_deletion` 属性访问错误：`interaction_area.gd:51` 应为方法调用 | 改为 `is_queued_for_deletion()` | `run_acceptance.ps1` → `RUN_ACCEPTANCE: PASS` |
| 3 | 截图抽检 | 背包/制作面板 `PRESET_CENTER` + min_size 但 offsets 全 0 → 面板从屏幕中心向右下生长 (640,360)–(1440,880)，制作列表整块在屏外；且右侧 CraftingUI 根 Control 最小宽为 0 被挤成 0 宽，制作行溢出 | `inventory_ui.gd`：锚点 0.5 + 显式 offsets（±400/±260，800×520 居中）；右侧容器 `custom_minimum_size=296`、CraftingUI `280×340` | T4 自测 28/28；布局探针全部在面板内；截图 02 肉眼确认 |
| 4 | 截图抽检 | 建造栏根 Control 无 anchors/offsets，`size=(0,0)` → 6 按钮 HBox 画在屏幕外 (−240,−182)，真实游戏里建造栏不可见（原 T5 自测只查 visible 未查坐标） | `build_ui.tscn` 根节点补全屏锚点 + `mouse_filter=IGNORE`；`build_ui.gd._ready()` 防御性 `PRESET_FULL_RECT` | T5 自测 40/40；截图 03 肉眼确认建造栏可见、位置正确 |
| 5 | 截图放大核对 | 建造栏材料文字比 76px 按钮宽：床「木板×3 植物纤维×2」串到按钮 4 上，篝火「木头×2 石头×2」被裁 | 按钮 76×96、材料每种独占一行自动换行、字号 9、图标 26；bar 上移（offset −210..−110） | T5 自测 40/40；截图 03 + 放大裁图确认 6 按钮材料全在框内、不压快捷栏 |

> 说明：`_selftest_t5.gd` 不创建真实 `InteractionArea`（`PlayerScript.new()` 不带子节点），所以缺陷 1/2 此前未暴露，由真实 `main.tscn` 集成的验收脚本顶出；缺陷 4 同理，由真实窗口截图顶出。两处问题均已修复并回归。

## 4. 模块自测汇总（复跑，headless）

| 脚本 | 结果 |
|---|---|
| `tools/_selftest_t1.gd`（配置层/输入映射） | PASS（失败 0） |
| `tools/_selftest_t2.gd`（控制器/玩家/交互） | PASS（失败 0），缺陷 1/2 修复后复跑 |
| `tools/_selftest_t3.gd`（地图/资源节点） | PASS（PASS 31 / FAIL 0） |
| `tools/_selftest_t4.gd`（Inventory/Crafting/UI） | PASS 28 / FAIL 0，面板修复后复跑 |
| `tools/_selftest_t5.gd`（建造系统/建造 UI） | PASS（40 断言，失败 0），UI 两轮修复后复跑 |
| `tools/_selftest_t6.gd`（GameTime/SaveSystem/夜晚） | PASS（失败 0） |

## 5. 与契约偏差（均为环境兼容性处理，行为一致）

1. **autoload 运行时取值**：多数脚本以静态助手 `_al(name)` 从 `root` 取 `Config`/`EventBus`/`GameTime`/`SaveSystem`，而非在脚本顶层直接写裸标识符——`--script` 主脚本解析期裸标识符不稳定（实测 `Identifier not found: Config`）；正常游戏模式行为完全一致。
2. **拆除命中矩形外扩 1px**：Godot 4 `Rect2.has_point` 为半开区间，自由建筑落点（底边中心）原本命中不到拆除；`BuildingManager.find_building_at` 对命中矩形 `grow(1.0)` 后再判定，`get_hit_rect()` 口径不变。
3. **资源节点重叠校验**走 group `interactable` 鸭子类型（非 Building 且含交互方法），T3 资源节点落地后自动生效。

## 6. 人工（真窗口）验收清单 —— 全部「待人工验收」

> 以下 8 条需要用户本人用键鼠在真实窗口逐条体验确认；自动化与截图抽检只能证明对应状态/画面存在，**不能替代操作手感与时序体验的确认**。命令：
> `& "D:\GameDev\tools\Godot\Godot_v4.8-stable_win64_console.exe" --path D:\GameDev\project\ashland`

- [ ] **待人工验收** 开局在营地出生；WASD 八向移动、Shift 跑步、跟随镜头平滑（自动验收已证位移速度：走 220 / 跑 380 px/s） 
- [ ] **待人工验收** 空手砍树采石有产出且慢（6.0s），做出石斧后明显变快（×2.5，自动验收已证 2.4s） 
- [ ] **待人工验收** Tab 背包 / 24 格 / 拖拽交换合并丢弃；制作石斧、工作台、篝火；未解锁显示「需要工作台」（截图 02 已确认面板静态呈现：红字「材料不足」、灰显「需要工作台」）
- [ ] **待人工验收** B 模式放 木墙/木门/床/储物箱/工作台/篝火；右键拆除返还一半；木门可通行、储物箱占位提示（截图 03 已确认 6 按钮栏可见且布局正常；自动验收已证放置/扣料/返还口径）
- [ ] **待人工验收** 白天 7 分钟、夜晚 4 分钟；切换前 30 秒「天要黑了」提示；夜晚明显变暗；篝火光照（截图 04 已确认夜晚变暗+暗角；`campfires` 组与 PointLight2D 由自动验收确认）
- [ ] **待人工验收** 走到床边按 E 睡到第二天早上；昼夜状态正确（自动验收已证 skip_to_morning 口径）
- [ ] **待人工验收** 退出重开：位置/背包/建筑/时间恢复（自动验收已证存档往返与重开实例恢复）
- [ ] **待人工验收** M1 总验收：从开局到在床上睡到第二天，全程无报错

## 7. M1 边界声明（Out，未做属预期，不算缺陷）

饥饿/口渴/体力/精力的真实消耗与负面状态、水壶、怪物与战斗、升级天赋、死亡复活、净化装置、联机、BYOK/真实 AI API（AI 控制器为 stub 占位）、音频与正式动画/美术；资源节点不重生；储物箱仅占位 toast；木门为可通行占位；手持物无持握姿态；状态条数值静态 100 占位。存档损坏/版本迁移、音频触发、联机未在 M1 验收范围。

## 8. 已知局限与占位

1. **美术**：32 张程序生成纯色/几何占位 PNG（`tools/gen_placeholder_art.py` 可复现，资产口径见 `docs/m1_contract_addendum.md` §1）；无正式美术、无音效。
2. **采集节奏测试用固定 delta 累加**（headless 无真实帧计时），不代表真机帧率表现。
3. **资源不重生**：130 个节点采完即止，长时游玩会耗尽。
4. **木门** M1 占位可通行（非实心、layer 0）；**储物箱** 交互仅 toast「储物箱将在后续版本开放」。
5. **建造 UI 选中态** 用按钮亮度区分（modulate），无自定义 StyleBox；材料字号较小（灰盒阶段可接受）。
6. **存档**：原子写 `.tmp → rename`；坏档拒绝读取并告警、以新开局继续；无多存档位/版本迁移。
7. **验收脚本自身局限**：放置候选点固定为出生点 ±5 格网格（若未来资源刷进营地内需调整）；随机产出按 yield 区间断言（当前 130 节点余量充足，多次跑批均通过）。
8. **`headless --script` 下根视口为方形 1280×1280** 属引擎环境现象，真实窗口 1280×720 已由截图确认坐标。

## 9. 交付物索引

- 工程配置与数据：`project.godot`、`data/{status,item,recipe,world}.json`
- 核心脚本：`scripts/core/constants.gd`、`scripts/autoload/{config,event_bus,game_time,save_system}.gd`、`scripts/main.gd`
- 玩法脚本：`scripts/controllers/*`、`scripts/player/*`、`scripts/items/*`、`scripts/crafting/*`、`scripts/world/*`、`scripts/building/*`、`scripts/ui/*`
- 场景：`scenes/main.tscn`、`player.tscn`、`world.tscn`、`resource_node.tscn`、`buildings/*.tscn`(6)、`ui/{hud,inventory_ui,build_ui}.tscn`
- 素材：`assets/placeholder/*.png`(32) + `tools/gen_placeholder_art.py`
- 验收：`tools/acceptance_m1.gd`(249 断言)、`tools/run_acceptance.ps1`、`tools/capture_screenshots.gd`、`tools/_selftest_t1..t6.gd`、`tools/_g.ps1`
- 文档：`docs/requirements_v1.1.md`、`docs/m1_plan.md`、`docs/m1_contract_addendum.md`、`docs/m1_acceptance_report.md`（本文件）、`docs/screenshots/*.png`(4)、`README.md`
- 运行期产物：`user://acceptance_m1_result.json`（验收明细）、`user://save_v1.json`（游玩时生成；验收/截图脚本运行后已清理）

## 10. 美术换皮与 UI 重做（v2，2026-12-19 第二轮）

> 范围：仅视觉 / UI / 布局 / 素材层重做，**不改玩法逻辑、数据（`data/*.json`）、数值与自动验收逻辑断言**。旧灰盒版截图留档于 `docs/screenshots/`，本节起为 v2 结论。

### 10.1 改动清单

| 层 | 文件 | 改动摘要 |
|---|---|---|
| 工程 | `project.godot` | 新增 `[gui] theme/custom_font="res://assets/fonts/LXGWWenKai-Regular.ttf"` 全局默认楷体（OFL） |
| 工程 | `assets/_art_raw/.gdignore` | 原始大图目录不导入、不打包 |
| 派生贴图 | `tools/gen_ui_extra_art.py`（新）→ `assets/art/` | `ui_panel_9s.png`（原木框羊皮纸缩 384² + 烘焙深褐色调，9-slice 边距 96）、`ui_wood_bar.png`（160×72 深木条+金边，边距 28）、`ui_card_bg/sel.png`（64² 暗卡片/金边选中，边距 14）、`bar_frame.png`（48×24）、`bar_fill.png`（32×18 灰阶，边距 5）、`stat_badge.png`（72² 暗圆底+古铜金环）、`ui_divider.png`（256×10 古铜渐隐线+菱形）；`assets/placeholder/ghost_ok.png`、`ghost_bad.png` 重画为 64² 半透明手绘圆角绿/红框+四角括记 |
| UI 基础 | `scripts/ui/ui_style.gd`（新，`class_name UIStyle`） | 只读共享样式助手：调色板（TEXT #f0e6d2 / TEXT_GOLD #f2d48a / DANGER #e2574a / OUTLINE …）、9-slice 面板/木条/卡片/分割线、进度条、状态徽章、图标框、统一文字描边 |
| HUD | `scripts/ui/hud.gd`（重写；`hud.tscn` 未改） | 左下 5 条状态 = 46px 圆形徽章 + 木框进度条 + 数值「100 / 100」（14px TEXT 描边 4，与条间距 8px；整块 265×246，x16/底 14）；底部 8 格 56² 快捷栏（图标 40²、数量右下 15px 描边、键位 1–8 左上 #d9c8a6 描边 3、选中金框+提亮+上浮 4px，保留 `_hotbar_slots[*]["icon"]` 契约）；右上自绘 `DayNightDial` 108²（黄弧 7/11 白天 + 深蓝弧 4/11 夜晚 + 12 刻度 + 外圈箭头指针 0.50R→0.84R 按全天进度 + 中心「第 N 天」17px 金，圆心留空不压字）；右下手持面板（暗卡底 + 44px 图标 + 名称 + 耐久细条绿/金/红）；toast 18px 金字半透明卡片 2.5s；「天要黑了（还有 %d 秒）」23px 暖橙金置顶 y124；交互提示 18px 置 hotbar 上方 y616..644；信号/公开方法/文案格式全部保持 |
| 面板 | `scripts/ui/inventory_ui.gd`、`crafting_ui.gd`、`build_ui.gd`（重写；tscn 未改） | 背包：全屏黑褐 0.55 遮罩 + 居中 1040×636 `ui_panel_9s` 木框羊皮纸面板（内容内缩 x132..1148,y66..654），24 格 56² 间距 6 图标 42px、前 8 格键位角标、悬停换 `ui_slot_selected`、tooltip 跟随鼠标 +16px 并 clamp 视口；制作：标题 22px 金+divider，ScrollContainer 392×348 内 5 行暗卡片按钮（44px 产物图标 + 名称 18px + 逐项材料着色 够 TEXT_DIM / 不足 DANGER / 需工作台 MUTED + 状态字 可制作金/材料不足红/需要工作台灰），材料不足可点弹 toast、需工作台 disabled，接 `building_placed/removed` 刷新；建造栏：居中 `ui_wood_bar` 560×116，6 张 80×100 卡片（序号+名称 15px+42px 图标+逐行材料 12px），选中金边+金字；保留子树恰 6 Button、首按钮 wall_wood 契约 |
| 世界画面 | `scripts/world/world.gd`、`resource_node.gd`、`scripts/building/building.gd`、`building_manager.gd`、`build_mode.gd`、`scripts/player/player.gd`、`scenes/player.tscn` | ① Sprite 落地：按 `Image.get_used_rect()` 将内容底边中心对齐节点原点（仅改 `Sprite.offset`，碰撞/坐标语义不变；tree -48,-142 / rock -43.5,-70 / bush -32,-46 / player -24,-70 / bed -32,-86 / campfire -32,-62 / chest -28,-52 / door -32,-62 / wall -32,-62 / workbench -48,-74），实测底边误差 1–2px、水平 ≤1px；② Y-sort：`BuildingManager._ready` 置 `y_sort_enabled=true` 且 `place_building` 把建筑直接挂到 `Entities`，修复建筑原为孙节点被折叠无法与玩家/资源交错遮挡的问题；③ 篝火 PointLight2D：energy 1.1 / texture_scale 3.2 / color (1.0,0.74,0.45) / position (0,-30) 对齐新火焰中心，白天压至 0.25 微暖晕、夜晚全亮并保留闪烁与 `campfires` 组；④ Camera2D `zoom=(1.2,1.2)`；⑤ 地面非水域格按坐标哈希确定性水平翻转打破重复（水环不翻）；⑥ 建造 ghost 按 footprint 缩放（bed 1.0×1.375 / chest 0.875×0.8125 / workbench 1.5×1.1875，64² 保持 1.0） |
| 截图脚本 | `tools/capture_screenshots.gd`（升级） | 输出改为 `docs/screenshots_v2/`；演示背包（wood12/stone8/fiber6/plank10/stick4/stone_axe(耐久52)/workbench1/campfire1，选格 6 石斧）、经 `BuildingManager.place_building` 摆 6 种建筑、建造模式 `warp_mouse(920,430)` 落空地显示绿色 ghost、夜晚 `apply_save_state({night, elapsed 30, day 1})`；收尾 `delete_save()` |

未触碰：`data/*.json`、`scripts/core/constants.gd`、`scripts/autoload/*`、`scripts/main.gd`、`tools/acceptance_m1.gd`、`tools/_selftest_t1..t6.gd`（逻辑断言 0 放宽）、`scripts/world/night_controller.gd`、`assets/placeholder` 除了两张 ghost、`tools/gen_placeholder_art.py`（旧灰盒生成器，已弃用勿重跑）。

### 10.2 最终验证（全部在最终文件树上真实执行）

| 项 | 命令 | 结果 |
|---|---|---|
| 导入 / 解析 | `Godot_v4.8-stable_win64_console.exe --headless --path D:\GameDev\project\ashland --import` | exit 0，无 SCRIPT ERROR / Parse Error / WARNING |
| 全量自动验收 | `D:\GameDev\project\ashland\tools\run_acceptance.ps1` | `== ACCEPTANCE M1: ALL PASS (PASS 249 / FAIL 0) ==`，`RUN_ACCEPTANCE: PASS`，exit 0 |
| 模块自测 T1–T6 | 6 个 `--headless --script res://tools/_selftest_tN.gd` | T1 PASS(0) / T2 PASS(0) / T3 PASS 31 / T4 PASS(0) / T5 PASS(0) / T6 PASS(0)，全部 exit 0 |
| 窗口截图 | `tools\_g.ps1 150 --path D:\GameDev\project\ashland --script res://tools/capture_screenshots.gd` | exit 0，stderr 空；`shot saved: 01_day_hud.png (1280, 720)` / `02_inventory_crafting.png` / `03_build_mode.png` / `04_night.png` |
| 导出可运行版 | 确认无 ashland/godot 进程后 `--headless --path D:\GameDev\project\ashland --export-release "Windows Desktop" "D:\GameDev\project\ashland\build\ashland.exe"` | exit 0，`[ DONE ] savepack`；`build\ashland.exe` **123,715,144 字节（≈118 MB，embed_pck）**，2026-12-19 02:55:41 |
| 导出产物冒烟 | `build\ashland.exe --headless --quit-after 90` | exit 0，stdout 仅引擎横幅，stderr 空（打包资源/字体/脚本加载正常） |

### 10.3 截图抽检（`docs/screenshots_v2/`，4 张 1280×720，逐张 Read 肉眼核对 + 局部 3–4× 放大复核）

| 截图 | 抽检结论 |
|---|---|
| `01_day_hud.png` | 玩家居中立于营地，手绘墨线 sprite 落地不浮空不陷地，四角草丛/岩石/营地 tile 翻转后无明显接缝；左下 5 条状态徽章/木框条/明亮「100 / 100」清晰不裁切；底部 8 格快捷栏图标 40px、数量 12/8/6/10/4 描边可读、键位 1–8 可辨、6 号石斧格金框+上浮；右上表盘黄 7/11 + 蓝 4/11、箭头指针竖直向上、中心「第 1 天」完整无遮挡，下方「白天 · 剩余 07:00」；右下手持「石斧」图标+名称+≈87% 绿耐久条 |
| `02_inventory_crafting.png` | 全屏压暗 + 木框羊皮纸面板 1040×636 居中，标题「背包 / 制作」+ 分割线；左侧 24 格前 12 格有演示物品、图标/数量/键位角标正常；右侧 5 条配方（木板×2/木棍×2/石斧/工作台「可制作」金、篝火灰显「需要工作台」+ 材料逐项着色）；无裁切溢出，HUD 在遮罩下不与面板冲突 |
| `03_build_mode.png` | 营地摆出 6 种建筑（两段木墙、木门、工作台、篝火、床、储物箱）遮挡关系正确（玩家 y 序正确）；底部居中木条建造栏 6 张卡片（序号/名称/图标/材料，床与篝火两行材料全在框内），1 木墙卡片金边金字选中；鼠标空地落点显示绿色手绘圆角 ghost 框（墙 64²）；与快捷栏、左下状态块、右上表盘无重叠 |
| `04_night.png` | 夜晚明显压暗 + 四周暗角，HUD 不被压暗；篝火暖光以火焰为中心、范围覆盖周边地面不偏心不过曝；建筑/玩家/资源夜晚仍可辨；表盘箭头指向左下（约 7–8 点，对应 450/660 全天进度）、中心「第 1 天」清晰、「夜晚 · 剩余 03:30」 |

### 10.4 过程中发现并修复的问题（v2，全部已复验）

| # | 现象 / 根因 | 修复 | 复验 |
|---|---|---|---|
| 1 | `assets/_art_raw/` 50MB 原始大图会被当资源导入并打进包 | 加 `.gdignore`，删其 `*.import` | 导出包体积正常，import 干净 |
| 2 | HUD 槽位图标撑成 48×70 压住数量字：TextureRect 默认 EXPAND_KEEP_SIZE 按自然尺寸撑开 | 图标与手持图标显式 `EXPAND_IGNORE_SIZE` + 固定内缩矩形 | T4 28/28；裁图图标 40×42 居中，数量在右下 |
| 3 | 表盘/toast 容器 0 高、手持面板右侧被压成 30px：`anchor_bottom=1` 时 `offset_bottom` 符号写反、VBox min 宽缺失 | 改显式四锚点 + 固定 offsets；手持右栏 `custom_minimum_size=130` | 探针实测表盘 108×108、toast 480×130、面板正常 |
| 4 | `ui_slot_selected.png` 中心不透明米色盖住槽内图标 | 脚本层把选中框放到图标下层（未改素材） | 截图选中格图标完整+金框可见 |
| 5 | 表盘指针从圆心画起压在「第 N 天」的 N 上；状态数值暗且贴条；键位角标暗 | 指针改外圈段 0.50R→0.84R+外端小箭头、圆心留空、标签 17px；数值改 14px TEXT 描边 4 间距 8px；键位 #d9c8a6 | 4× 放大复核：天数完整、白天箭头向上/夜晚指向左下；数值明亮有间距；键位可辨 |
| 6 | Godot 4 y-sort 只排直接子节点，建筑原为 Entities 孙节点被折叠，无法与玩家交错遮挡 | `BuildingManager._ready` 开 y-sort，`place_building` 直接挂到 Entities（取不到回退自身） | 探针：6 栋建筑均为 Entities 直接子节点，玩家在墙上下遮挡关系正确；截图 03/04 遮挡正常 |
| 7 | 新美术底部留白 1–3px 导致 sprite 轻微浮空；篝火旧灯位压石圈 | 运行时按 used_rect 修 `Sprite.offset`；灯 energy 1.1 / scale 3.2 / pos (0,-30)，白天 0.25 系数 | PIL 量 bbox 底边误差 1–2px；截图 01/04 目检落地、暖光居中 |
| 8 | `CraftingUI` 直连 `building_placed/removed` 信号带参导致 0 参 `refresh` 报错 | 接 `_on_buildings_changed(_arg)` 刷新 | 验收 249 PASS，无脚本错误 |
| 9 | 建造 ghost 固定 64×64 与 bed/chest/workbench 新图比例不符 | ghost 按 footprint 缩放（bed 1.0×1.375 / chest 0.875×0.8125 / workbench 1.5×1.1875） | 探针实测尺寸；截图 03 ghost 正常 |

### 10.5 v2 遗留问题（非阻塞）

1. **营地 tile 玫瑰花结母题**本身每 64px 重复，代码侧逐格确定性翻转只打破排列规律、母题仍在（素材层级，需重画 tile 才能彻底消除）。
2. **toast / 「天要黑了」警告 / 交互提示** 为瞬态控件，几何与信号已由探针/验收验证（含睡眠 toast 用例），静态截图未单独捕捉。
3. **状态条仍为静态 100 / 100**（M1 既定边界，本轮未改玩法/数据）。
4. **篝火白天保留 0.25 系数微暖晕**；若后续想白天完全无光晕，可在 `night_controller.gd` 相位系数上继续压（本轮未改该文件）。
5. **人工（真窗口键鼠）游玩验收**：与 §6 一致，仍「待人工验收」；本轮为美术/UI 换皮，未改变交互逻辑，建议用户直接运行 `build\ashland.exe` 逐条体验确认。
6. 导出的 `build\ashland.exe` 为 embed_pck 单文件（≈118 MB），含调整后的楷体字体与手绘素材；未做代码签名/图标定制。