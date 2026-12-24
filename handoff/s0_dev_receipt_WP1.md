# S0 交付回执 · WP1（输入映射层 · D2 全套键位）

日期：2026-12-21　执行位：工程执行代理（o_000bZHWiXH6）　依据：《烬土_阶段施工单_S0》§1.1 D2、§4 WP1

## 1. 对应条目（D2 逐项）

| 键位 | 实现位置 | 自动化实测（headless，真实 `Input.parse_input_event` 通路） |
| --- | --- | --- |
| WASD 移动 | `PlayerEntity._physics_process` 读 InputMap 动作 `move_up/down/left/right`（W/S/A/D） | 四向 + W+D 斜向位移方向正确；左边界钳制 x=50.0 |
| 悬停预选描边 + 动作图标 | `input_map.gd::_update_cursor` → `ui/hover_outline.gd`（金色环 + 圆形动作徽标 + 目标名/按键提示） | 空地面无预选；tree_01→「采集」；threat_01→「攻击」；item_wood_01→「拾取」；tree_01+Shift→「强攻」 |
| 左键立即执行 | `_on_primary` → `_execute_on`：资源=interact、怪=attack、物品=pickup(≤2m)、空地面=move_to | 点击同调用栈即生效：`命令帧 == 输入帧（6 == 6）`；同帧连点两次执行 2 条命令（无防抖） |
| Shift+左键强制攻击 | `event.shift_pressed` → 跳过资源/物品默认动作，一律 `attack(forced=true)` | 草 2→1→摧毁；野狗 HP 60→30→击杀；命令 `forced=true`；对照普通左键仍走 interact |
| 右键取消 | `_on_cancel`：关轮盘 → 解锁定 → 取消点地移动 + 清 action_slot | 取消 move_to 后玩家停住（Δ=0.0 px）；解锁定；清 action_slot |
| Tab 锁定 | `_toggle_lock`：悬停目标 → 锁定；再按/右键解除；锁定后左键只对锁定目标 | 锁定 rock_01 后点 tree_03 → 实际作用 rock_01（2→1），tree_03 仍 3；空处 Tab → 拒绝 |
| 空格拾取 2 米内 | `_pickup_space`：`EntityAPI.in_radius(player.pos, 2.0×32 px, ["item"])` | 2.19 m 拒绝；恰好 2.00 m（64 px）成功；无物品拒绝并提示 |
| Q 轮盘 | `ui/wheel.gd`（4 扇区：跟随 M_FOLLOW / 待命 M_HOLD / 回营 M_RETURN / 停止 M_HOLD） | Q 开/关；悬停扇区高亮；左键选「待命→M_HOLD」「回营→M_RETURN 并向营地移动」「跟随→M_FOLLOW」「停止→M_HOLD 原地不动」；右键/Q/点空处关闭 |
| F 指向 | `_point_at_cursor` → `PartnerEntity.apply_point_command` + 青色指向线 | 怪→M_ATTACK 目标 threat_01；树→M_GATHER 并走到 1.4 m 内；地面→move_to 并走向该点 |
| 1–8 快捷栏 | `_select_hotbar`（HOTBAR：火把/营火/浆果/木材/草/石块/燧石/空） | 1–8 逐个选中（selected 0..7，HUD 高亮同步，hotbar_changed 8 次） |
| 点击零延迟 / 禁用 0.2 s 防抖 | 全部在 `_unhandled_input` 同步执行；无 Timer / create_timer / debounce | 场景树无 Timer 节点；`input_map.gd` 无 `create_timer/Timer/debounce` 字样 |

## 2. 实机记录 / 证据路径（`D:\GameDev\project\ashland\project\qa\gates\S0_WP1_20261221\`）

- `wp1_input_test.log`：末行 `== WP1 INPUT TEST: PASS（PASS 92 / FAIL 0）==`，exit 0，`wp1_input_test.stderr.log` 0 字节。
- `wp1_capture.log` + 13 张窗口实机截图（1280×720，窗口模式真实渲染，逐张 Read 自检）：
  - `01_hover_tree.png`：tree_01 金色预选环 + 徽标「采集」+ 提示「树(tree_01) ｜ 左键采集 ｜ Shift+左键 强攻」
  - `02_click_gather.png`：反馈「采集 树（tree_01），剩 2 次」，树上「采集」动作标
  - `03_hover_shift_force_attack.png`：按住 Shift 悬停草 → 徽标「强攻」
  - `04_force_attack_done.png`：反馈「强攻 草（grass_01），剩 1」
  - `05_tab_lock.png`：rock_01 红色锁定环「已锁定」，HUD 右上「锁定：rock_01」
  - `06_locked_click_other.png`：鼠标在 tree_03、反馈却是「采集 岩石（rock_01），剩 2 次」（锁生效）
  - `07_rightclick_cancel.png`：右键后「取消锁定 rock_01」，HUD 锁定：—
  - `08_space_pickup.png`：空格拾取「拾取 木材（item_wood_01） 背包 木材×1」，快捷栏 4 木材 ×1
  - `09_wheel_open.png`：轮盘 4 扇区 + 顶部「左键选择 ｜ 右键 / Q 取消」，鼠标悬停「回营」高亮
  - `10_wheel_return_chosen.png`：反馈「轮盘：回营 → M_RETURN（直连宏，0 Token）」，搭子气泡「回营」
  - `11_f_point_tree.png`：青色虚线指向 tree_03 + 准星 + «指向：tree_03»，搭子气泡「采集」，HUD「搭子：采集 (M_GATHER)」
  - `12_hotbar_slot4.png`：快捷栏第 4 格金框高亮，反馈「快捷栏 4：木材」
  - `13_click_ground_move.png`：左键点空地面，反馈「移动到 (760, 190)」，玩家 action_slot=move_to
- 复跑命令：`Godot_v4.8-stable_win64_console.exe --headless --path project/godot --script res://tests/wp1_input_test.gd`；窗口截图把 `--headless` 换成 `--path … --script res://tests/wp1_capture.gd`。

## 3. 文件 diff（相对 WP0 提交 684f572）

- 新增：`project/godot/tests/wp1_input_test.gd`、`project/godot/tests/wp1_capture.gd`、`project/qa/gates/S0_WP1_20261221/*`（13 png + 4 log）
- 改动：`project/godot/ui/wheel.gd`（轮盘提示行移到轮盘上方避开反馈条）；`project/godot/systems/input_map.gd`（WP1 逻辑在 WP0 提交时已随骨架落盘，本轮无改动）
- 未越界：无 WP3+ 代码；未动旧 `src/`、`build/ashland.exe`、`art/`。

## 4. 失败样本数量

`project/qa/failures/`：0 条。开发期红测（第一次 30/62 FAIL）为测试脚本口径问题，非产品缺陷：headless 窗口为 64×64（`final_transform` 缩放 0.05），注入坐标需 `final_transform * 视口坐标` 换算；`Input.parse_input_event` 需 `Input.flush_buffered_events()` 才同步派发；另 5 条为断言字符串/时序写法（全角括号、HUD 下一帧刷新、指向地面距离比较基准）。修正测试后 92/0。

## 5. 已知缺陷（含复现步骤）

1. 目标上的「采集/攻击」动作标为"最后一次动作"，不自动消失（如 06 图 grass_01 仍挂"攻击"）：`WorldObject.set_action` 只写不清；复现：强攻任一草后不操作，标签常驻。
2. 轮盘「停止」与「待命」同映射 M_HOLD（六宏表无独立 M_STOP，按施工单 §2.2 写死；仅 target=stop 区分）。复现：Q → 停止，搭子宏=M_HOLD。
3. 搭子对 F 指向 / 轮盘「回营」只做到"切换宏 + 走向目标点（keep 1.4m/1.6m/营地）"，真正的交互/攻击宏执行器在 WP5。
4. headless 下窗口尺寸 64×64：只影响自动化脚本，脚本已按 `root.get_final_transform()` 换算；窗口模式无此问题。
5. 快捷栏仅完成"选中 + HUD 高亮 + 信号/反馈"，道具使用/装备在后续 WP（S0 玩法收口 WP9）。