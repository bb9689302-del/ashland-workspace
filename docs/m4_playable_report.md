# 《烬土》Ashland M4-play「可玩底座 + 真 2.5D」交付报告

> 日期：2026-12-19　工程：Godot 4.8.stable / gl_compatibility / 1280×720 canvas_items+expand
> 口径契约：`docs/m4_playable_spec.md`（唯一口径）；2.5D 方案：`docs/m4_2_5d_plan.md`；美术标准：`docs/art_bible.md` §8；美术两轮终审：`docs/m4_playable_review_r1.md`（§一~§五 r1，§六 r2 终审）
> 本报告只写实测数字与实测现象；数字全部来自 2026-12-19 15:20 之后本机实跑。

## 0. 一句话结论

针对用户对 M3 的四条差评——① 方格地形拼接的像素游戏不是 2.5D；② 没有主菜单/暂停/设置；③ 采集的东西不能用、不能合成；④ 连完整底座都算不上——M4-play 逐条落地：

- **真 2.5D 地表**：整幅地表改由 `canvas_item` shader 按 64×64 群系掩码 + 27 行图集混合渲染（世界连续 UV、两级域扭曲、16 tap 双环、fbm 连续变体加权），全屏无 64px 方格/直线接缝；断崖层重写为「软投影 → 受光岩唇 → 两排错层波浪层理岩壁」；54 个地形 decals、176 个资源软投影、建筑投影；水面 A/B 帧 0.6s 交替 + 轻波扭曲。
- **完整菜单系统**：主菜单（新游戏/继续/设置/退出 + 覆盖存档确认框 + 废土落日背景插画）、暂停菜单（继续/保存/设置/返回主菜单/退出）、设置页（主音量/音效/音乐/镜头缩放滑条、全屏开关、键位说明表、恢复默认/返回），`user://settings.cfg` 持久化，AudioServer Master/SFX/Music 三总线 + 静音阈值，全屏/镜头缩放即时生效，程序生成 4 种音效（click/craft_done/gather/hit）。
- **物品能用、能合成**：背包右键使用消耗品（饱食/口渴/生命/解毒/解流血/解生病）+ 飘字 + toast；tooltip 写清效果与「右键使用 · 左键拿取」；7 个消耗品 `desc` 写清数值效果；真实鼠标左键点「可制作」配方行 → 进度条与百分比 → 完成 toast + 背包数量变化；工作台/篝火范围内站位提示；新开局顶部 5 条操作引导（16s 自动淡出）。
- **全量回归 + 新验收**：`tools/run_acceptance.ps1` 扩为 11 步，最终 `RUN_ACCEPTANCE: PASS`，断言合计 **1150 条全过 0 失败**（M1 256 / M2 347 / M3 art 47 / mouse 23 / world 32 / fx 34 / M4 play 149 / menu 80 / items 73 / terrain 109）；窗口真实鼠标键盘验证 `tools/verify_clicks_m4.gd` **40/0**；窗口实拍 14 张（真实点击走流程）+ 逐张 Read 自检 + 美术 r2 终审「有条件可交付」。
- **导出**：`build\ashland.exe`（124,853,616 字节，2026-12-19）headless 冒烟退出码 0、stderr 空。

## 1. 用户四条差评的逐条回应

| 用户原话 | M3 状态 | M4-play 处置 | 证据 |
|---|---|---|---|
| ①「还是方格地形拼接的像素游戏，不是 2.5D」 | 64px 逐格 draw_texture | 全幅 shader 地表（世界连续 UV / 域扭曲 / 16 tap 混合 / fbm 变体加权 / 水面动画）+ 断崖截面层 + 软长投影 + decals | `06/07/08/09/10` 截图；`_selftest_m4_terrain.gd` 109 断言；美术 §8 终审 |
| ②「没有主菜单/暂停/设置」 | 无 | 主菜单 + 暂停 + 设置页 + settings.cfg + 三音频总线 + 键位表 + 音效 | `01/02/03/04` 截图；`_selftest_m4_menu.gd` 80；`verify_clicks_m4.gd` 真实点击 40/0 |
| ③「采集到的东西不能用、不能合成」 | tooltip 读错字段、无右键使用入口 | 右键使用 + 飘字 + toast；tooltip/desc 写清效果；真实点击配方行 → 进度条 → 完成；站位提示；引导 | `11/12/13/14/05` 截图；`_selftest_m4_items.gd` 73；`verify_clicks_m4.gd` 真实点击 |
| ④「连完整底座都算不上」 | — | 菜单→新开局→移动/采集/战斗/建造/背包/制作→暂停→保存→返回主菜单→继续 全链路真实键鼠走通 | `verify_clicks_m4.gd` 40/0；`capture_screenshots_m4.gd` stdout 全链路 |

## 2. 真 2.5D 地形

### 2.1 素材（美术指导，`tools/gen_m4_art.py`，SEED=2026121904，确定性可复现）
- 输出目录 `assets/art/m4/`：49 PNG + `terrain_manifest.json` + `_ART_READY`；接触表 `docs/art_preview_m4.png`。
- 群系地表 7 种（sand / gravel / forest / camp / danger / pollution / oasis_ground）各 3 变体 128×128；水面 A/B 两帧各 3 变体 128×128；断崖三件 `cliff_top`(128×64)/`cliff_wall`(128×128)/`cliff_shadow`(128×32) 各 3；投影 4 种（soft/tree/building/rock）；decals 8 种；`menu_bg.png` 1280×720。
- 自检（美术侧实跑）：M4 **49/49**、M3 回归 **69/69**；`--tilegrid` 平铺模拟无方格阵列/十字接缝/棋盘格；单格亮度差：沙地 4.2% / 砾石 5.7% / 枯林 9.7% / 营地 5.2% / 危险 9.5% / 污染 6.7% / 绿洲湿土 10.8%（≤12%）/ 水面 18.1%（≤30%）。
- r1 终审打回后返工（r2）：`menu_bg.png` 重画（沙丘渐变柔斑、两棵粗干枯树+根脚+长影、锈骸/断轮/旧杆/骨片、错落山脊两面受光、圆顶岩柱、三层落日辉光+薄云、斗篷长矛旅人、左+中上留白）；`cliff_wall` 改波浪层理岩板（去矩形砌块/通高竖条，三变体裂隙走向各异）；`cliff_top` 改岩唇受光窄带+暗侧衔接；`oasis_water` 提饱和提亮（#6FB8A8/#A8D8CC）、`oasis_ground` 压暗半档。

### 2.2 地表 shader（`scripts/world/ground_2_5d.gdshader`）
- 输入：64×64 群系掩码 `ImageTexture`（RGB8，r=id/7，filter_nearest）+ 27 行垂直图集（21 非水变体 + 水 A 3 + 水 B 3）+ `map_pixels/tile_px/grid_cells`。
- 算法：`vertex()` 里用 `v_world = (MODEL_MATRIX * vec4(VERTEX,0,1)).xy` 经 varying 传入 fragment → 两级低频域扭曲（/300 + /110，合计幅度 ≥0.8 格）→ 16 tap 双环（外环半径 1.0 格权 0.6、内环 0.5 格权 0.4、黄金角）采样掩码 → 按群系累计权重 → 每群系按 `fbm(world/430)` 连续加权取 3 变体（无逐格跳变）→ UV 世界连续 `world/256`（`fract` 回绕）→ 细颗粒 + 低频径向暗角；水面：A/B 帧 0.6s 切换 + sin/cos 轻波扭曲，权重保底 0.8 / 周边×0.45 / `water_boost=1.18`。
- 两处关键缺陷（本轮定位并修复，均已留护栏/说明）：
  1. **fragment 里 `VERTEX` 是视口/画布像素坐标而非本地坐标**（探针实测：ColorRect position=(100,50) 时屏幕像素 (110,60) 读到 VERTEX=(110,60)）→ 旧代码 `cell=floor(screen_px/64)` 永远采样掩码左上角且图案锁定屏幕：污染区不紫、绿洲无水、所有图都是同样的 64px 浅/深方块。修复：改用 vertex() varying 世界坐标。`acceptance_m4_play.gd` 加了源码护栏（必须含 `vertex()`+`varying`+`MODEL_MATRIX`，不得再有 `vec2 world = VERTEX`）。
  2. `sample_atlas` 的 UV 用 `clamp(uv,0,1)` 导致世界坐标 >1 时只采到贴图边缘一列 → 水面（权重被稀释后）发灰不显青绿。修复：`fract()` 回绕。
- 兼容：`get_ground_cells()` 仍 4096 格且每格带 M3 原 `tex` 与 `water`；`GroundDraw.shader_active=true` 时旧 `_draw` 路径仅作 manifest 缺失回退；z 层级 Ground(-10) < CliffLayer(-8) < DecalLayer(-6) < Decor(-4) < Entities(0)。

### 2.3 断崖（`scripts/world/cliff_layer.gd`，z=-8）
- 按真实贴图尺寸重建几何（上一版误按 128×128 缩放 top/shadow 导致失真）：由可玩地面侧向外为 崖底软投影（进深 48px，cliff_shadow 128×32）→ 受光岩唇（cliff_top 128×64，进深收窄到 38px）→ 岩壁立面两排错位叠厚（cliff_wall 128×128，每排进深 80px，错缝 80px，沿边步长 96px 搭接，上下排独立按段哈希选变体，wall modulate (1.12,1.08,1.02)）。
- 朝向：上/下/左/右 0°/180°/+90°/-90° 旋转；沿边 128px 瓦片重复 + per-segment flip；崖缘双正弦摆动 ±0.7 格（非直线）；四边+四角闭合。实测 528 个 sprite 子节点、132 个边界采样点、66 个非对齐点。

### 2.4 decals 与投影（`world.gd` / `building_manager.gd`）
- DecalLayer z=-6：54 个地形 decals（车辙/脚印/大裂痕/草丛/碎石堆/骨堆/落叶/灰渍，按群系挑池，无碰撞不参与交互）。
- 资源投影 176 个（z=-1，色 rgba(0.18,0.12,0.08,0.38)）：tree→shadow_tree、rock/iron_ore→shadow_rock、bush/herb/berry/spring→shadow_soft；建筑放置/读档挂 shadow_building 子 Sprite。

### 2.5 实拍观感（主线逐张 Read，15:17 后最新一轮）
- `06_day_terrain.png`：枯林深棕地表与左侧沙地自然曲线过渡，无 64px 方格/直边接缝；枯树带软投影。
- `07_cliff_border.png`：左侧断崖=波浪层理暗岩立面+窄岩唇+压向地面软投影三段可读；崖缘非直线；残块状感（美术 r2「有条件通过」，列入 §9）。
- `08_oasis.png`：中央青绿水面（约 2 格大小池塘）一眼可辨，暗褐湿土自然过渡到沙地。
- `09_pollution_mutants.png`：紫灰污染区大团羽化过渡到沙黄，5 种变异怪在场，右/下断崖可见。
- `10_night_camp.png`：夜景外围冷暗压暗、篝火暖光可知，地表无格状。

## 3. 菜单 / 暂停 / 设置 / 音效

- `scripts/autoload/game_settings.gd`（autoload 名 `Settings`，已进 `project.godot [autoload]`）：`user://settings.cfg`；键 `master_volume=1.0 / sfx_volume=1.0 / music_volume=0.6 / fullscreen=false / camera_zoom=1.2`（0.8–1.6 clamp）；`load_settings/save_settings/get_value/set_value/apply_all/reset_defaults` + `signal changed(key,value)`；`set_value` 即时应用并写盘；总线 Master/SFX/Music 保证存在、`linear_to_db`、≤0.001 静音；headless 不调 `window_set_mode` 避免告警；`apply_camera_zoom()` 找玩家组 Camera2D 跟随。
- `scripts/ui/main_menu.gd`：根 Control FULL_RECT；标题「烬土 54px + ASHLAND · 废土生存」x≈96 / y≈120~210，按钮列 x≈96 / y≈320 起宽 320 高 56 间距 12（NewGameButton/ContinueButton/SettingsButton/QuitButton）；ConfirmOverlay 居中 380~900 / 230~490（确认覆盖/取消）；`refresh_buttons()` 无存档时继续禁用。
- `scripts/ui/pause_menu.gd`：460×490 居中，ResumeButton/SaveButton/SettingsButton/ToMenuButton/QuitButton，按钮高 46 间距 14，底部「Esc 继续游戏」留框内。
- `scripts/ui/settings_panel.gd`：880×640 木框羊皮纸；每行 HBox（标签宽 140、滑条余宽、百分比 72 右对齐）；全屏勾选框紧贴标签；节点 MasterSlider/SfxSlider/MusicSlider/FullscreenCheck/ZoomSlider/ResetButton/BackButton/KeybindScroll/KeybindList；键位表滚动区 ≥10 行；信号 closed。
- `scripts/main.gd` 状态机：`enum GameState { MENU, PLAYING }`；`_begin_at_menu = not _skip_menu_once and (force_start_in_menu or current_scene == self)`（既有测试 instantiate+add_child 时 current_scene 为空 → 直接 PLAYING 老路径）；`open_main_menu / start_new_game / continue_game / return_to_main_menu / pause_game / resume_game / is_paused / is_in_menu / get_game_state_name / manual_save`；MENU 不装配世界/玩家/UI；返回主菜单先 `manual_save()` 再拆会话；新开局调 `hud.show_onboarding_hints()`；`pause_game()` 顺手收起引导卡；Esc 层级：设置页 > 暂停开关 > 面板阻塞/建造模式/死亡不弹。
- `scripts/audio/sfx_bank.gd`：程序生成 AudioStreamWAV（22050Hz）click/craft_done/gather/hit 挂 SFX 总线；已接按钮 pressed、「制作成功」toast、玩家受伤、击杀；gather 仅 API 未挂。
- 修复的真实缺陷（主线窗口实跑发现）：**按 Tab 关背包后立刻被重新打开**——`inventory_ui._input` 关面板并 `set_input_as_handled()`，但 `HumanController.poll_intent` 下一物理帧仍读到 `Input.is_action_just_pressed("toggle_inventory")` 再发一次 `toggle_inventory_requested`。修复：`inventory_ui.gd` 新增 `_ignore_toggle_until_frame`，`_input` 关闭前置 `= Engine.get_physics_frames()+2`，`_on_toggle_inventory()` 开头窗口内忽略并复位。

## 4. 物品使用 / 合成体验 / 开局引导

- `scripts/ui/inventory_ui.gd`：
  - tooltip 改读 `desc` 字段（真实缺陷：原读 `description` 不显示描述）+ 按类型加操作行（消耗品「右键使用 · 左键拿取」、水壶水量/空壶提示、耐久）；新增 `get_tooltip_text_for_slot(index)`；
  - `_right_click`：`_picked != null` 忽略；消耗品→满水壶空壶 toast 不丢弃，否则 `use_item_at_slot`；非消耗品丢弃 1 个；`refresh_all()` 隐藏 tooltip；
  - `_input(event)` 处理 Tab 关闭（Esc 仍 `_unhandled_input`）；
  - （主线）`_ignore_toggle_until_frame` 回弹抑制。
- `data/item.json` 7 个消耗品 `desc`：berry「食用：饱食 +12、口渴 +4」/ raw_meat「食用：饱食 +18；35% 概率中毒，篝火旁烤熟更安全」/ cooked_meat「食用：饱食 +35」/ bandage「使用：解除流血，生命 +8」/ antidote「使用：解除中毒」/ medicine「使用：解除生病，生命 +15」/ waterskin「饮用 1 份：口渴 +30（共 3 份）；去水源点按 E 灌满」。
- `scripts/player/player.gd`：新增 `use_item_at_slot(slot)`、`_use_slot_item`；成功时 `Fx.float_text` 飘字（`+饱食 N`/`+口渴 N`/`生命 +N`/`解除流血·中毒·生病`）。
- `scripts/ui/hud.gd`：`get_held_hint_text()`（选中消耗品显示「按 Q 使用：名称（描述前 20 字）」宽≤440px）；开局引导 `show_onboarding_hints()/dismiss_onboarding_hints()/are_onboarding_hints_visible()/get_onboarding_text()`（5 条：左键点地移动·点资源采集·点怪攻击（WASD 也可移动）/ E：采集/交互 Shift：跑步 / Tab：背包与制作（打开后点击「可制作」的配方行）/ Q：使用选中的消耗品（背包里右键也能直接使用）/ B：建造 Esc：暂停菜单 F：快速保存；顶部居中 y56–180 宽 780，`onboarding_seconds=16.0` 最后 0.6s 淡出）；toast 容器 `z_index=50`（在背包/制作/建造面板之上），面板可见（`EventBus.ui_blocking_input`）时移到顶部窄条 y4..44，否则恢复 y70..200；暂停（`get_tree().paused`）时隐藏 `_prompt_label` 与 `_held_hint`，恢复后下一帧自动恢复。
- `scripts/ui/crafting_ui.gd`：`_station_label` + `get_station_text()`（「工作台：范围内 ✓/不在范围内 ✗」「篝火：…」）。

## 5. 测试与验收（2026-12-19 最终实跑）

### 5.1 `pwsh -NoProfile -File .\tools\run_acceptance.ps1`（11 步，退出码 0，结尾 `RUN_ACCEPTANCE: PASS`，无未过滤 ERROR/WARNING/SCRIPT ERROR/Parse Error）

| 步 | 脚本 | 结果 |
|---|---|---|
| 1 | `--import` | exit 0 |
| 2 | `acceptance_m1.gd` | ACCEPTANCE M1: ALL PASS（PASS 256 / FAIL 0） |
| 3 | `acceptance_m2.gd` | ACCEPTANCE M2: ALL PASS（PASS 347 / FAIL 0） |
| 4 | `acceptance_m3_art.gd` | ACCEPTANCE M3 ART: ALL PASS（PASS 47 / FAIL 0） |
| 5 | `_selftest_m3_mouse.gd` | PASS 23 / FAIL 0 |
| 6 | `_selftest_m3_world.gd` | PASS 32 / FAIL 0 |
| 7 | `_selftest_m3_fx.gd` | PASS 34 / FAIL 0 |
| 8 | `acceptance_m4_play.gd`（主线新写） | ACCEPTANCE M4 PLAY: ALL PASS（PASS 149 / FAIL 0） |
| 9 | `_selftest_m4_menu.gd` | PASS 80 / FAIL 0 |
| 10 | `_selftest_m4_items.gd` | PASS 73 / FAIL 0 |
| 11 | `_selftest_m4_terrain.gd` | PASS 109 / FAIL 0 |
| — | **合计** | **PASS 1150 / FAIL 0** |

- `acceptance_m4_play.gd` 覆盖：M4 文档与素材清单（manifest、7 群系≥3 变体、水 A/B、断崖三件、4 投影、8 decals、49 PNG、menu_bg 1280×720）；源码护栏（Settings autoload、shader vertex varying + MODEL_MATRIX 根因护栏、item desc 关键词）；Settings API（默认值/往返/clamp/0 音量静音/写盘/读档恢复/reset_defaults）；菜单状态机（force_start_in_menu→MENU 不装配世界→主菜单节点与确认框→设置页节点与键位表→start_new_game→PLAYING→pause/resume→return_to_main_menu→MENU 并拆世界）；PLAYING 装配（atlas 27 行、shader_active、TerrainShader 参数、get_ground_cells 4096 带 tex、水格 2、CliffLayer z=-8 且 sprite≥60 且缘线起伏、DecalLayer z=-6 且 ≥40、投影 ≥120、开局引导 5 条关键词与显隐、熟肉 tooltip 含「饱食」「右键使用」、`use_item_at_slot` 存在、站位提示含 工作台/篝火、音效库 4 种）。
- 既有 M1/M2/M3 断言未删未放宽；M3 三套自测与 art 契约原数保持。

### 5.2 窗口真实鼠标/键盘验证（headless 下 Viewport 不派发 GUI 点击，故单独窗口跑）
- `tools/verify_clicks_m4.gd`：**PASS 40 / FAIL 0**，exit 0，stderr 空。覆盖：无存档时「继续」禁用→点设置→真实点缩放滑条值变化→返回→点开始新游戏→引导可见→Tab 开背包→悬停槽位 tooltip→右键熟肉（饱食 +35、数量 -1）→左键点木板行→进度条→制作成功 toast + 背包变化→Tab 关→Esc 暂停→点继续→Esc→点设置→返回→Esc→点返回主菜单（自动存档）→主菜单点继续游戏→玩家位置一致。脚本结束时还原 Settings 快照（避免污染 settings.cfg）。
- `tools/capture_screenshots_m4.gd`（真实点击走全链并截图）：stdout 记录 `menu open=true game_state=MENU` → 点 Settings `settings open after click=true` → Back `settings closed=true` → 点 NewGame `state=PLAYING player=true onboarding=true` → 06 tree=(1056,1184) → 07 cliff player=(416,1056) → 08 oasis player=(1632,2464) → 09 mutants=5 → 10 night dark=1.0 → inventory visible=true meat_slot=6 → tooltip「熟肉 / 食用：饱食 +35 / 右键使用 · 左键拿取 / 数量：2」→ 右键 `hunger=84.86 count=1 toasts=["用了熟肉：饱食 +35"]` → 左键木板行 `wood 12 -> 11 plank=6 toasts=[..., "制作成功：木板"]` → Tab 关 `inventory visible=false` → Esc `pause open=true paused=true`；stderr 空，exit 0。
- 主线另修测试隔离问题：`verify_clicks_m4.gd` 点缩放滑条会把 `camera_zoom≈1.43` 写入 `user://settings.cfg`，导致后续 `_selftest_m4_menu.gd`「镜头缩放默认 1.2」失败 → verify 结束还原 Settings 快照；`_selftest_m4_menu.gd` 默认值小节开头先 `reset_defaults()` 再断言，不依赖外部 cfg 状态。

### 5.3 已知离散/偶发
- `acceptance_m1.gd` 在 headless 下曾偶发 1–4 条读档位置/重建时序抖动（首次 252/4、C 见 255/1），单独重跑均 256/0；组 U 已把 main.gd 退化会话重建改为同步 `_teardown_session()→_build_session()`（旧节点 `remove_child`+`free()`），之后连跑 6 次与最终 4 次全量 runner 均未复现。

## 6. 截图（`docs/screenshots_m4_playable/`，1280×720，14 张，窗口实拍）

| 文件 | 内容 | 主线 Read 自检 | 美术 r2 终审 |
|---|---|---|---|
| 01_main_menu.png | 主菜单（新背景+标题+4 按钮，继续禁用灰显） | 标题左上、按钮列下方、无重叠 | 通过（r1 打回项 A 已改善） |
| 02_settings.png | 设置页（4 滑条+百分比、全屏开关、键位表、两按钮） | 标签/滑条/百分比分栏不重叠 | 合格（r1） |
| 03_confirm_overwrite.png | 覆盖存档确认框居中 | 居中、双按钮、无裁切 | 合格 |
| 04_pause_menu.png | 暂停菜单（5 按钮、Esc 提示、引导卡已收、底部提示已隐、顶部 toast 可见） | 无裁切无遮挡 | 通过（打回项 D 已修） |
| 05_onboarding_hints.png | 新开局 5 条引导 | 5 行可读不挡角色 | 合格 |
| 06_day_terrain.png | 白天枯林→沙地过渡 | 无方格/直边，曲线过渡 | 合格（8.1 通过） |
| 07_cliff_border.png | 左侧断崖（软投影+岩唇+两排层理岩壁） | 三层可读、缘线非直线；残块状感 | 有条件通过 |
| 08_oasis.png | 绿洲（青绿水面+暗褐湿土+沙地过渡，变异怪） | 水面一眼可辨 | 有条件通过（偏灰绿但够用） |
| 09_pollution_mutants.png | 污染区紫灰大团+5 变种怪+断崖 | 紫灰清晰、自然过渡 | 合格 |
| 10_night_camp.png | 夜晚营地（篝火暖光、建筑、地表） | 夜景更暗、无格状 | 合格 |
| 11_inventory_tooltip.png | 背包 tooltip（熟肉 / 食用：饱食 +35 / 右键使用 · 左键拿取 / 数量：2）+ 站位提示 | 可读 | 合格 |
| 12_inventory_rightclick_use.png | 右键使用熟肉 → toast「用了熟肉：饱食 +35」，饱食 50→85，数量 2→1 | toast 在面板上方可读 | 合格 |
| 13_crafting_progress.png | 左键点木板行 → 「制作中… 39%」进度条 | 进度条+百分比 | 合格 |
| 14_crafting_done.png | 制作完成 toast「制作成功：木板」，木 12→11、木板 4→6 | 两条 toast 可见不压标题 | 合格 |

美术 r2 终审（`docs/m4_playable_review_r1.md` §六）：§8 最终勾选——8.1 消除方格拼接感 **通过**；8.2 群系过渡与世界边界 有条件通过（断崖立面残留块状石墙感）；8.3 光照/投影/厚度 **通过**；8.4 纵深与氛围 **通过**；8.5 兼容回归 **通过**（M3 69/69、M4 49/49、manifest 一致、`_ART_READY` 在位）。**交付判定：有条件可交付**（无致命穿帮/丑图阻塞项）。

## 7. 导出

- `godot --headless --path D:\GameDev\project\ashland --export-release "Windows Desktop" D:\GameDev\project\ashland\build\ashland.exe` → exit 0；`build\ashland.exe` 124,853,616 字节（2026-12-19）。
- 冒烟：`build\ashland.exe --headless --quit-after 90` → exit 0，stderr 空。
- （工程目录重组后已按新路径重新导入、重跑全量验收、重新导出并冒烟，见 §9 与根 README。）

## 8. 新增/修改文件一览（M4-play）

- 新增脚本：`scripts/autoload/game_settings.gd`、`scripts/ui/settings_panel.gd`、`scripts/ui/main_menu.gd`、`scripts/ui/pause_menu.gd`、`scripts/audio/sfx_bank.gd`、`scripts/world/ground_2_5d.gdshader`、`scripts/world/cliff_layer.gd`
- 修改脚本：`scripts/main.gd`（状态机/暂停/返回主菜单/拆除同步化）、`project.godot`（仅 +autoload Settings）、`scripts/ui/inventory_ui.gd`（tooltip/右键/Tab `_input`/回弹抑制）、`scripts/ui/crafting_ui.gd`（站位提示）、`scripts/ui/hud.gd`（手持提示/开局引导/toast 置顶与窄条/暂停隐藏提示与手持提示）、`scripts/player/player.gd`（`use_item_at_slot` + 飘字）、`scripts/world/world.gd`（shader 地表/decals/投影/断崖装配）、`scripts/building/building_manager.gd`（建筑投影/`fit` 类型修复）、`data/item.json`（7 消耗品 desc）
- 新增测试/工具：`tools/acceptance_m4_play.gd`、`tools/_selftest_m4_menu.gd`（80）、`tools/_selftest_m4_items.gd`（73）、`tools/_selftest_m4_terrain.gd`（109）、`tools/verify_clicks_m4.gd`（40）、`tools/capture_screenshots_m4.gd`、`tools/gen_m4_art.py`
- 修改测试/工具：`tools/run_acceptance.ps1`（扩到 11 步）、`tools/_selftest_m4_menu.gd`（默认值小节先 reset_defaults 隔离外部 cfg）
- 文档：`docs/m4_playable_spec.md`、`docs/m4_2_5d_plan.md`、`docs/art_bible.md` §8、`docs/art_preview_m4.png`、`docs/m4_playable_review_r1.md`、`docs/m4_playable_report.md`（本文件）
- 素材：`assets/art/m4/`（49 PNG + `terrain_manifest.json` + `_ART_READY`）

## 9. 已知遗留 / 下一轮建议（不阻塞本轮交付）

1. **断崖块状感**（§9 美术为主）：`cliff_wall` 叠厚处仍残留块状石墙感、个别竖裂略板条；下一轮柔化块边界、加大斜向裂隙、压短近竖裂，组侧可再压一档 wall 对比。尺寸/文件名/manifest 不变。
2. **绿洲水面偏灰绿**：可再提半档饱和/提亮或调 `water_boost`。
3. **§9 立面厚度升级未做**（枯树树干竖条感、裸岩/建筑/角色立面）：同尺寸替换，先过 M3 断言（图集帧格/怪物尺寸/色板）。
4. 设置页遮罩 alpha 0.55 下主菜单仍隐约透底（与旧版一致，未加深）。
5. `sfx_bank` 的 gather 音效仅 API 未挂接采集事件。
6. `talent_ui.gd` 的 T 键关闭仍在 `_unhandled_input`（未确认有 bug，未改）。
7. 空气透视偏弱、夜景细节偏少（美术附记）。

## 10. 工程目录重组（收尾附带执行）

用户新指令要求把工程重组为「docs / contracts / src / art / screenshots / handoff / logs / build + README / AGENTS」的新结构。M4-play 全部交付确认后已执行（本节为实际落地结果）：

- Godot 工程根迁到 `src\`（project.godot、scenes、scripts、data、tools、.godot、export_presets.cfg 迁入）；成品素材物理迁到 `art\final\`（placeholder、art、fonts），`src\assets` 为 NTFS junction → `..\art\final`，`res://assets/...` 路径不变（`--headless --path src --import` 退出码 0、stderr 空，全量验收通过）。
- `art\raw\`：`_art_raw`（34）、`_old_m2`（96，含 `.gdignore`）、`generators\`（7 个 Pillow 生成器 .py 移入并改写路径常量：`GEN_DIR/RAW_ROOT/REPO_ROOT/ART_FINAL/PREVIEW_DIR`；成品→`art/final`，接触表→`screenshots/_art_previews`，平铺自检图→`art/raw`）。（原 `docs\_review`、`_tilegrid_m4_*` 临时自检图已由美术指导在 r2 终审时清理，不存在。）
- `screenshots\`：原 docs 下 5 套截图目录各成子目录（screenshots 4 / screenshots_v2 4 / screenshots_m2 6 / screenshots_m3_art 25 / screenshots_m4_playable 14）+ `_art_previews\`（art_preview.png、art_preview_m4.png、art_preview_wasteland.png、m2_art_preview.png）。
- `contracts\`：`art_bible.md`、`m3_visual_spec.md`、`m1_contract_addendum.md`、`m4_playable_spec.md`、`m4_2_5d_plan.md`、`m4_playable_review_r1.md`、`ai_state_packet_example.json` + 新写 `ui_layout.md`（含标注图 `ui_layout.png`）、`status_values.md`。
- `docs\`：需求清单、计划、各里程碑报告（requirements_v1.1 / m1_plan / m2_plan / m1_acceptance_report / m2_acceptance_report / art_rework_report / m4_playable_report）；`docs\.gdignore` 已删。
- `handoff\`：`README.md`、`00_current_state.md`、`art_director.md`、`gameplay.md`、`supervisor.md`；根新增 `AGENTS.md`，`README.md` 重写为总入口。
- `logs\`：`run_acceptance.ps1` 每次运行写 `logs\acceptance_<时间戳>.log` 与 `logs\godot_stderr_<时间戳>.log`；`build\ashland.exe` 保持在根。
- 脚本路径更新：`src\tools\*.gd` 头部 `--path` 指向 `...\ashland\src`；4 个截图脚本 `OUT_DIR` 指向 `...\ashland\screenshots\screenshots_*`；`acceptance_m3_art.gd` / `acceptance_m4_play.gd` 新增 `_repo()` 读仓库根下 `contracts/`、`screenshots/_art_previews/`、`art/raw/`；`_selftest_ai.gd` 示例包写 `contracts/ai_state_packet_example.json`。
- 重组后复验（真实数字）：`logs\acceptance_20261219_153221.log` → `RUN_ACCEPTANCE: PASS`（M1 256/0、M2 347/0、M3 art 47/0、mouse 23/0、world 32/0、fx 34/0、M4 play 149/0、menu 80/0、items 73/0、terrain 109/0；合计 1150/0；退出码 0）；`verify_clicks_m4.gd` 窗口复跑 40/0、exit 0、stderr 空、settings.cfg 保持默认；重新导出 `build\ashland.exe` 124,854,224 字节（2026-12-19 15:35:41）；冒烟 `--headless --quit-after 90` exit 0、stderr 空。