# 《烬土》Ashland —— UI 布局契约（ui_layout）

> 基准分辨率：1280 × 720（`src/project.godot` L26–27）。
> 本文所有位置 / 尺寸 / 锚点 / 节点名 / 快捷键均来自实际读到的 `.gd` / `.godot` 源码，标注来源文件与行号；截图仅用于核对与对照图呈现，不作为坐标来源。
> 未运行 Godot；未修改任何脚本。

---

## 0. 概述

### 0.1 视口与拉伸策略

| 项 | 值 | 来源 |
|---|---|---|
| 视口宽 | 1280 px | `src/project.godot` L26 `window/size/viewport_width=1280` |
| 视口高 | 720 px | `src/project.godot` L27 `window/size/viewport_height=720` |
| 拉伸模式 | `canvas_items` | `src/project.godot` L28 `window/stretch/mode="canvas_items"` |
| 宽高比 | `expand` | `src/project.godot` L29 `window/stretch/aspect="expand"` |
| 渲染后端 | gl_compatibility | `src/project.godot` L169–170 |
| 物理帧 | 60 Hz | `src/project.godot` L164 `common/physics_ticks_per_second=60` |

### 0.2 锚点策略

- 各 UI 根控件（MainMenu / PauseMenu / SettingsPanel）均 `set_anchors_preset(Control.PRESET_FULL_RECT)` 铺满视口，避免 CanvasLayer 下默认 size=0 导致子节点塌到左上角：
  - 主菜单 `main_menu.gd` L29
  - 设置面板 `settings_panel.gd` L44
  - 暂停菜单 `pause_menu.gd` L20
- 子容器统一采用「anchor 全 0 + offset_left/top/right/bottom」定位；角落锚点（TOP_LEFT / BOTTOM_LEFT / BOTTOM_WIDE / BOTTOM_RIGHT / TOP_RIGHT / CENTER / CENTER_TOP）在 §9 各表中标明。
- 程序生成 UI，`.tscn` 场景仅含根节点 + 脚本（例：`src/scenes/main.tscn` 全文 4 行），布局数字全部在脚本内。

### 0.3 字体与 UIStyle 来源

| 项 | 值 / 路径 | 来源 |
|---|---|---|
| 全局默认字体 | `res://assets/fonts/LXGWWenKai-Regular.ttf`（霞鹜文楷 Regular，含中文字形） | `src/project.godot` L151 `gui/theme/custom_font=...` |
| 字体实体文件 | `src/assets/fonts/LXGWWenKai-Regular.ttf`（25,928,940 字节；`art/final/fonts/` 下另有同名副本） | 实际目录枚举 |
| 统一样式助手 | `src/scripts/ui/ui_style.gd`（`class_name UIStyle`，L1） | 各 UI 脚本 `preload` 引用 |
| 文字样式入口 | `apply_label(lab, size, color, outline)`：字号覆盖 + 文字色 + 深色描边（outline_size / font_outline_color），Label 默认 `mouse_filter=IGNORE` | `ui_style.gd` L64–72 |
| 调色板 | 正文 `#f0e6d2`、次要 `#b9a98d`、不可用 `#8f8068`、标题金 `#f2d48a`、古铜金 `#d8b46a`、高亮 `#ffe9a8`、危险红 `#e2574a`、可制作绿 `#9fd66a`、遮罩 `SHADE` | `ui_style.gd` L10–21 |
| 贴图目录 | `res://assets/art/`（面板 9-slice / 木条 / 卡片 / 状态条 / 徽章 / 分割线 / 槽位） | `ui_style.gd` L25–35 |
| 9-slice 边距（像素） | 面板 96、木条 28、卡片 14、状态框 9、填充条 5 | `ui_style.gd` L39–43 |
| 槽位基准尺寸 | `SLOT_SIZE = 56` | `ui_style.gd` L45 |

### 0.4 层级装配总览（详见 §8）

| 层 | 节点名 | layer | process_mode | 来源 |
|---|---|---|---|---|
| NightLayer | `NightLayer`（含 Vignette） | 1 | 默认 | `main.gd` L474–493 |
| UILayer | `UILayer`（HUD / InventoryUI / BuildUI / TalentUI / DeathUI） | 10 | ALWAYS | `main.gd` L505–515 |
| MenuLayer | `MenuLayer`（MainMenu / PauseMenu / SettingsPanel） | 20 | ALWAYS | `main.gd` L152–169 |

---

## 1. 主菜单（MainMenu）

来源：`src/scripts/ui/main_menu.gd`；装配：`main.gd` L159–161（节点名 `MainMenu`，挂在 `MenuLayer`）。

### 1.1 背景

- 根 Control 全屏 `PRESET_FULL_RECT`（L29）。
- 背景 `Bg`（TextureRect，全屏，`MOUSE_FILTER_IGNORE`）：优先加载 `res://assets/art/m4/menu_bg.png`（路径常量 L9）；不存在时程序渐变兜底（上 `Color(0.18,0.13,0.08)` → 下 `Color(0.05,0.05,0.06)`，L44–52）。

### 1.2 标题区 TitleBox

- `TitleBox`（VBoxContainer）：anchor 全 0；offset L96 / T120 / R620 / B210；`v_separation=12`（L56–67）。推导尺寸 524 × 90。
- 标题文字 `烬土`：字号 54，`TEXT_GOLD`，描边 8（L69）。
- 副标题 `ASHLAND · 废土生存`：字号 18，`TEXT_DIM`，描边 4（L71）。

### 1.3 按钮列 ButtonBox

- `ButtonBox`（VBoxContainer）：anchor 全 0；offset L96 / T320 / R416 / B620；`v_separation=12`（L75–86）。推导尺寸 320 × 300。
- 按钮固定节点名与文案（L88–95）：

| 节点名 | 文案 | 来源 |
|---|---|---|
| `NewGameButton` | 开始新游戏 | `main_menu.gd` L88 |
| `ContinueButton` | 继续游戏 | `main_menu.gd` L89 |
| `SettingsButton` | 设置 | `main_menu.gd` L90 |
| `QuitButton` | 退出游戏 | `main_menu.gd` L91 |

- 按钮工厂 `_make_button`：字号 18；`custom_minimum_size = Vector2(320, 56)`；`size_flags_horizontal = EXPAND_FILL`（L162–169）；卡片按钮样式见 `ui_style.gd` L157–168。

### 1.4 Continue 禁用态

- `refresh_buttons()`（L191–195）：读取 `/root/SaveSystem` 的 `has_save()`；
  - 有存档：`ContinueButton.disabled = false`，文案 `继续游戏`；
  - 无存档：`disabled = true`，文案 `继续游戏（无存档）`。
- 每次 `open()` 调用 `refresh_buttons()`（L174–177）。

### 1.5 确认覆盖弹窗 ConfirmOverlay

- `ConfirmOverlay`（ColorRect，`PRESET_FULL_RECT`）：底色 `Color(0.04, 0.028, 0.02, 0.72)`；`MOUSE_FILTER_STOP`；默认 `visible = false`（L103–109）。
- `ConfirmPanel`（NinePatchRect）：anchor 全 0；offset L380 / T230 / R900 / B490（L111–121）。推导尺寸 520 × 260。
- `ConfirmContent`（VBoxContainer）：anchor 全 0；offset L410 / T260 / R870 / B460；`alignment=CENTER`；`v_separation=20`（L123–135）。推导尺寸 460 × 200。
- 提示文案 `已有存档，开始新游戏将覆盖当前进度`：字号 18，居中（L137–139）。
- 底部按钮 HBox：`h_separation=24`，居中（L141–144）：

| 节点名 | 文案 | 字号 | 来源 |
|---|---|---|---|
| `ConfirmButton` | 确认覆盖 | 16 | `main_menu.gd` L146–150 |
| `CancelButton` | 取消 | 16 | `main_menu.gd` L152–156 |

- 触发：有存档时点「开始新游戏」→ `show_confirm_overlay()`（L212–217）；确认后才 `new_game_requested`（L232–234）；取消关闭遮罩（L237–239）。
- 对外信号：`new_game_requested / continue_game_requested / settings_requested / quit_requested`（L11–14）；接口 `open() / close() / is_open() / refresh_buttons()`（L174–195）。

---

## 2. 设置页（SettingsPanel）

来源：`src/scripts/ui/settings_panel.gd`；装配：`main.gd` L167–169（节点名 `SettingsPanel`，挂在 `MenuLayer`）。主菜单与暂停菜单共用。

### 2.1 遮罩与面板

- `Shade`（ColorRect，全屏）：底色 `Color(0.04, 0.028, 0.02, 0.55)`；`MOUSE_FILTER_STOP`（L51–56）。
- `Panel`（NinePatchRect）：anchor 全 0；offset L200 / T40 / R1080 / B680（L59–69）。推导尺寸 880 × 640（注释 L58）。
- `Content`（VBoxContainer）：anchor 全 0；offset L228 / T68 / R1052 / B652；`v_separation=14`（L71–82）。推导尺寸 824 × 584。
- 标题 `设置`：字号 30，`TEXT_GOLD`，居中（L84–86）；分割线 `divider(600, 10)`（L88–89）。

### 2.2 音量 / 缩放 / 全屏行

| 行节点名 | 控件节点名 | 类型 | 标签宽 | 滑条范围 / 步长 | 数值标签宽 / 对齐 | 来源 |
|---|---|---|---|---|---|---|
| `MasterSliderRow` | `MasterSlider` | HSlider | 140 | 0–100，step 1 | 72，右对齐，`100%` | `settings_panel.gd` L91–94、L188–208 |
| `SfxSliderRow` | `SfxSlider` | HSlider | 140 | 0–100，step 1 | 72，右对齐，`100%` | `settings_panel.gd` L96–99、L188–208 |
| `MusicSliderRow` | `MusicSlider` | HSlider | 140 | 0–100，step 1 | 72，右对齐，`100%` | `settings_panel.gd` L101–104、L188–208 |
| `ZoomRow` | `ZoomSlider` | HSlider | 140（`镜头缩放`） | 80–160，step 1（映射 0.80–1.60） | 72，右对齐，`1.20` | `settings_panel.gd` L107–125 |
| `FullscreenRow` | `FullscreenCheck` | CheckButton | 140（`全屏`） | toggle_mode | 文案 `全屏：关 / 全屏：开` | `settings_panel.gd` L128–140、L239–240 |

- 音量行工厂 `_make_volume_row`：滑条 `EXPAND_FILL`；标签 `vertical_alignment=CENTER`（L188–208）。
- 缩放行：`ZoomSlider` min 80 / max 160 / step 1；标签 `镜头缩放` 宽 140；数值标签宽 72 右对齐（L112–124）。
- 全屏行：`FullscreenCheck` 紧贴标签右侧，不甩到行尾（注释 L127）；文案随 `toggled` 切换 `全屏：开 / 全屏：关`（L271–276）。

### 2.3 键位说明表

- `KeybindScroll`（ScrollContainer）：`size_flags_vertical=EXPAND_FILL`；`custom_minimum_size=(0, 150)`（L143–147）。
- `KeybindList`（VBoxContainer，挂在 Scroll 内）：`size_flags_horizontal=EXPAND_FILL`；`v_separation=6`（L148–152）。
- 每行 HBox：`h_separation=14`；键位标签宽 120（`TEXT_GOLD`）；箭头 `→`（`TEXT_DIM`）；作用描述（L153–163）。
- 表内 15 行键位（`KEYBIND_ROWS`，L23–39）：左键 / WASD / Shift / E / Q / 背包内右键 / 1–8 / Tab / T / B / G / Y / F / Esc / R·Enter。

### 2.4 底部按钮行

- `ButtonsRow`（HBoxContainer）：`alignment=CENTER`；`h_separation=24`（L166–170）。

| 节点名 | 文案 | 字号 | 来源 |
|---|---|---|---|
| `ResetButton` | 恢复默认 | 16 | `settings_panel.gd` L172–177 |
| `BackButton` | 返回 | 16 | `settings_panel.gd` L179–184 |

- 对外接口：`open() / close() / is_open()`，信号 `closed`（L213–226）；打开时 `_sync_from_settings()` 回填滑条 / 勾选 / 文案（L231–242）。
- 设置默认值（`game_settings.gd` L14–20）：`master_volume=1.0`、`sfx_volume=1.0`、`music_volume=0.6`、`fullscreen=false`、`camera_zoom=1.2`；缩放区间 `ZOOM_MIN=0.8 / ZOOM_MAX=1.6`（L22–23）。

---

## 3. 暂停菜单（PauseMenu）

来源：`src/scripts/ui/pause_menu.gd`；装配：`main.gd` L163–165（节点名 `PauseMenu`，挂在 `MenuLayer`）。

### 3.1 遮罩与面板

- `Shade`（ColorRect，全屏）：底色 `Color(0.04, 0.028, 0.02, 0.55)`；`MOUSE_FILTER_STOP`（L27–32）。
- `Panel`（NinePatchRect）：anchor 全 0；offset L410 / T110 / R870 / B600（L35–45）。推导尺寸 460 × 490（注释 L34）。
- `Content`（VBoxContainer）：anchor 全 0；offset L438 / T138 / R842 / B572；`v_separation=14`（L47–58）。推导尺寸 404 × 434。
- 标题 `暂停`：字号 30，`TEXT_GOLD`，居中（L60–62）。

### 3.2 按钮

| 节点名 | 文案 | 字号 | 最小尺寸 | 来源 |
|---|---|---|---|---|
| `ResumeButton` | 继续 | 17 | 300 × 46 | `pause_menu.gd` L64、L86–93 |
| `SaveButton` | 保存游戏 | 17 | 300 × 46 | `pause_menu.gd` L65、L86–93 |
| `SettingsButton` | 设置 | 17 | 300 × 46 | `pause_menu.gd` L66、L86–93 |
| `ToMenuButton` | 返回主菜单 | 17 | 300 × 46 | `pause_menu.gd` L67、L86–93 |
| `QuitButton` | 退出游戏 | 17 | 300 × 46 | `pause_menu.gd` L68、L86–93 |

- 按钮工厂 `_make_button`：字号 17；`custom_minimum_size=Vector2(300, 46)`；`EXPAND_FILL`（L86–93）。
- 底部提示 `Esc 继续游戏`：字号 13，`TEXT_MUTED`，居中（L81–83）。

### 3.3 暂停时的显隐规则

- 打开暂停：`pause_game()` 先 `dismiss_onboarding_hints()` 收起开局引导卡（`main.gd` L296–297），再 `pause_menu.open()`、`get_tree().paused=true`、置位 `ui_blocked("pause_menu", true)`（`main.gd` L298–300）。
- 暂停期间 HUD 隐藏项：
  - 世界交互提示 `_prompt_label`：`_is_paused()` 时 `visible=false`，不刷新（`hud.gd` L860–864；`_process` 分支 L953–957）；
  - 手持物提示 `_held_hint`：暂停时一并隐藏（`hud.gd` L812–815、L956–957）；
  - 引导卡已在进入暂停前收起（`main.gd` L296–297）。
- 恢复：`resume_game()` 关菜单、`paused=false`、解除阻塞（`main.gd` L303–308）；恢复后下一帧 HUD 自动重算提示显示。
- 对外信号：`resume_requested / save_requested / settings_requested / to_menu_requested / quit_requested`（L9–13）；接口 `open() / close() / is_open()`（L98–109）。

---

## 4. HUD

来源：`src/scripts/ui/hud.gd`；装配：`main.gd` L511（节点名 `HUD`，挂在 `UILayer`）。根控件 `mouse_filter=IGNORE`，不拦截游戏输入（`hud.gd` L136）。

### 4.1 左上：等级 / 经验 / 天赋点 / 负面状态

- 经验框 `box`（VBoxContainer）：`PRESET_TOP_LEFT`；offset L16 / T12 / R260；`v_separation=4`（L172–178）。
  - `_exp_level_label`：`Lv 1`，字号 20，`TEXT_GOLD`（L184–185）。
  - `_exp_bar`（ProgressBar）：`150 × 14`，不显示百分比（L196–199）；`_exp_xp_label` 字号 13（L200–201）。
  - `_points_label`：字号 14，`OK_GREEN`；有天赋点时显示 `天赋点 N（按 T 加点）`（L203–204、L683–687）。
  - `_debuff_box`（HBoxContainer）：`h_separation=10`，挂在经验框下方（L207–209）；每个负面状态图标 40×40 + 秒数标签 13（L703–709）。

### 4.2 左下：五条状态条

- 状态框 `box`（VBoxContainer）：`PRESET_BOTTOM_LEFT`；offset L16 / T-250 / B-14 / R-300；`v_separation=6`（L215–222）。
- 状态顺序来自 `Config.status.order`，逐条读 `Config.status.stats[key]`（L224–230）。每条行内结构：

| 子节点 | 规格 | 来源 |
|---|---|---|
| 徽章 `badge` | `stat_badge(key, 46.0)`（图标按直径 0.60 居中） | `hud.gd` L236；`ui_style.gd` L175–202 |
| 名称 `name_lab` | 字号 13，`TEXT` | `hud.gd` L240 |
| 状态条 `bar` | `150 × 18`，`style_bar` 按状态色；不显示百分比 | `hud.gd` L244–250 |
| 数值 `value_lab` | 宽 56，显示 `cur / max` | `hud.gd` L251–254、L654 |

- 低值警示：比例 < 25% 转 `DANGER` 红（L656–658）。

### 4.3 底部：8 格快捷栏

- 快捷栏 `box`（HBoxContainer）：`PRESET_BOTTOM_WIDE`；offset L16 / R-16 / T-72 / B-14；`h_separation=4`（L273–281）。
- 格数：`Constants.HOTBAR_SIZE = 8`（`core/constants.gd` L32）；每格 `SLOT_SIZE=56`（`hud.gd` L7、L285）。
- 格内结构：背景槽位图 `TEX_SLOT` 全屏；选中态 `TEX_SLOT_SELECTED` 默认隐藏；图标内缩 8（L290–315）；数量标签右下角（offset -26 / -4，右对齐，字号 15，L317–327）；键帽编号左上角（offset 3 / 2，字号 11，L330–336）。

### 4.4 右下：手持物卡片 + 手持提示

- 手持卡片 `panel`（PanelContainer）：`PRESET_BOTTOM_RIGHT`；offset L-196 / T-64 / R-16 / B-16；`custom_minimum_size=196 × 64`（L345–354）。
  - 图标 `_held_icon`：44 × 44（L361）。
  - 右列 `right`：宽 130；名称 `_held_name` 字号 15（L367–371）；耐久条 `_held_dura` `130 × 13`（L372–375）。
- 手持提示行 `_held_hint`（Label）：`PRESET_BOTTOM_RIGHT`；offset L-440 / R-16 / T-104 / B-70；右对齐；默认 `visible=false`（L381–390）。
  - 文案规则：消耗品 `按 Q 使用：名称（desc 前 20 字）`；非消耗品显示 desc 前 20 字（L790–806）；宽度 ≤ 440px，超长截断补 `…`（L805、L822–838）。

### 4.5 右上：昼夜表盘 + 时间文字

- 表盘 `_dial`（自绘 `DayNightDial` Control）：anchor 1,0,1,0；offset L-124 / R-16 / T12 / B120（L396–406）。
  - 内盘天数标签 `day_label`：全屏居中，字号 17，`TEXT_GOLD`（L29–35）；环带宽 11，白天弧 `#e8c35a`、夜晚弧 `#3a4c86`（L47–59）。
- 时间文字 `_time_label`：anchor 1,0,1,0；offset L-200 / R-16 / T128 / B156；右对齐；文案 `白天/夜晚 · 剩余 MM:SS`（L408–418、L853–857）。

### 4.6 Toast / 警告 / 交互提示 / 睡眠遮罩 / 队友行

| 区域 | 节点名 | 锚点预设 | offsets（L,T,R,B） | 规格 / 文案 | 来源 |
|---|---|---|---|---|---|
| Toast 容器 | `_toast_container`（VBox） | anchor 0.5,0,0.5,0 | -240, 70, 240, 200（面板阻塞时 4, 44） | 宽 480 居中；`v_separation=4`；**`z_index=50`**；单条 toast 存活 `TOAST_LIFETIME=2.5s` | `hud.gd` L424–437、L442–452、L8、L887–899 |
| 天黑警告 | `_warning_label`（Label） | `PRESET_TOP_WIDE` | T124, B156 | 居中，字号 23，色 `#ffb066`；`WARNING_LIFETIME=4.0s`；文案 `天要黑了（还有 N 秒）` | `hud.gd` L456–464、L9、L902–907 |
| 交互提示 | `_prompt_label`（Label） | `PRESET_BOTTOM_WIDE` | T-104, B-76 | 居中，字号 18，`TEXT`；暂停时隐藏 | `hud.gd` L466–474、L860–864 |
| 强制睡眠遮罩 | `_sleep_label`（Label） | `PRESET_CENTER` | -320, -40, 320, 40 | 居中，字号 26，色 `#c9b8ff`；文案 `困倦沉睡中… N 秒` | `hud.gd` L477–488、L929–933 |
| 队友状态行 | `_companion_row`（HBox） | `PRESET_BOTTOM_LEFT` | 16, -288, 356, -258 | `h_separation=10`；默认隐藏；名字 `AI 队友` 15、姿态 13、血条 `140 × 14` | `hud.gd` L494–517 |

### 4.7 开局引导卡（Onboarding）

- `_onboarding_card`（PanelContainer）：`PRESET_CENTER_TOP`；offset L-390 / R390 / T56 / B180（L523–530）；卡片底色 `card_style(false, 0.88)`；`MOUSE_FILTER_IGNORE`。
- `_onboarding_label`：字号 15，垂直居中，自动换行（L531–535）。
- 显示时长：`onboarding_seconds = 16.0` 秒（L121）；最后 0.6s 渐隐，可被 `dismiss_onboarding_hints()` 提前关闭（L972–981）。
- 5 条文案（`ONBOARDING_LINES`，L123–129）：
  1. `左键点地移动 · 点资源采集 · 点怪攻击（WASD 也可移动）`
  2. `E：采集 / 交互　Shift：跑步`
  3. `Tab：背包与制作（打开后点击「可制作」的配方行）`
  4. `Q：使用选中的消耗品（背包里右键也能直接使用）`
  5. `B：建造　Esc：暂停菜单　F：快速保存`

### 4.8 暂停时隐藏项汇总

- `_prompt_label`（世界交互提示）、`_held_hint`（手持物提示）：暂停时隐藏，恢复后下一帧自动重算（`hud.gd` L812–815、L860–864、L953–957）。
- 引导卡在进入暂停前由 `main.gd` L296–297 收起。
- HUD 根控件与子节点均 `MOUSE_FILTER_IGNORE`，不抢输入。

---

## 5. 背包 + 制作面板（InventoryUI / CraftingUI）

来源：`src/scripts/ui/inventory_ui.gd`、`src/scripts/ui/crafting_ui.gd`；装配：`main.gd` L512（节点名 `InventoryUI`，挂在 `UILayer`）。

### 5.1 遮罩与大面板

- 背景 `bg`（ColorRect，全屏）：底色 `Color(0.04, 0.028, 0.02, 0.55)`；`MOUSE_FILTER_STOP`（`inventory_ui.gd` L47–51）。
- `Panel`（NinePatchRect）：anchor 全 0；offset L120 / T42 / R1160 / B678（L54–64）。推导尺寸 1040 × 636（注释 L53）。
- `Content`（VBoxContainer）：anchor 全 0；offset L132 / T66 / R1148 / B654；`v_separation=12`（L67–78）。推导尺寸 1016 × 588。
- 标题 `背包 / 制作`：字号 30，`TEXT_GOLD`，居中（L80–82）；分割线 `divider(776, 10)`（L84–85）。

### 5.2 左侧：物品栏网格

- 左栏 `left`（VBoxContainer）：`SIZE_EXPAND_FILL`；`v_separation=8`（L92–95）。
- 提示行 `hint`：`物品栏（前 8 格对应快捷栏 1–8）`，字号 14，`TEXT_DIM`（L97–98）。
- 网格 `grid`（GridContainer）：`columns=6`；`h_separation=v_separation=SLOT_GAP=6`；`SIZE_EXPAND_FILL`（L100–105；`SLOT_GAP` 常量 L11）。
- 格数：`Inventory.SIZE = Constants.INVENTORY_SIZE = 24`（`items/inventory.gd` L8；`core/constants.gd` L31）；6 列 × 4 行。
- 每格 `SLOT_SIZE=56`（L10、L133），槽位子节点：

| 子节点名 | 规格 | 来源 |
|---|---|---|
| `SlotBg` | 全屏，槽位底图 `TEX_SLOT` | `inventory_ui.gd` L135–140 |
| `SlotIcon` | 内缩 7（offset L7/T7/R-7/B-7），等比居中 | `inventory_ui.gd` L142–151 |
| `SlotCount` | 右下角（offset L-30/T-18），字号 15；容器水 `max/max`，否则堆叠数 | `inventory_ui.gd` L153–159、L227–232 |
| 键帽编号（前 8 格） | 左上角（offset L4/T2），字号 11，`TEXT_DIM` | `inventory_ui.gd` L161–167 |

### 5.3 右侧：制作列（CraftingUI 子控件）

- 右栏 `right_wrap`（VBoxContainer）：`SIZE_SHRINK_BEGIN`；`custom_minimum_size=400 × 0`（L111–114）。
- `_crafting_ui`（CraftingUIScript 实例）：`custom_minimum_size=400 × 380`（L115–118）。
- 制作列内部（`crafting_ui.gd`）：
  - 标题 `制作`：字号 22，`TEXT_GOLD`（L22–23）；站点状态行 `_station_label`：字号 14，`TEXT_MUTED`（L25–26）；分割线 `divider(392, 10)`（L28–29）。
  - 滚动区 `scroll`（ScrollContainer）：`custom_minimum_size=392 × 348`；横向滚动禁用；`SIZE_EXPAND_FILL`（L31–35）；列表 `_list`（VBox）：`SIZE_EXPAND_FILL`，`v_separation=6`（L37–40）。
  - 配方行 `row`（Button）：`custom_minimum_size=392 × 66`；左对齐；字号 14（L182–185）。行内：输出图标 44×44（L202）；名称字号 18（L216）；材料标签字号 13（L244）；状态标签字号 14（L252）；进度条 `150 × 12`，默认隐藏（L257–262）。
  - 状态文案（L247–251）：`可制作`（金）/ `需要工作台` / `需要篝火`（灰 `TEXT_MUTED`）/ `材料不足` / `体力不足`（红 `DANGER`）。
  - 定时制作：开始即扣体力；制作中状态文案 `制作中… N%`，进度条可见、按钮禁用（L304–312、L387–395）；离开工作台 / 篝火范围或关闭面板即取消（L369–381）。

### 5.4 Tooltip 行为

- `_tooltip`（PanelContainer）：卡片选中态 `card_style(true)`；`_tooltip_label` 字号 14，描边 2（L121–125）；最后添加，保证绘制在面板最上层（L120、L127–128）；默认 `visible=false`。
- 触发：槽位 `mouse_entered` 显示，`mouse_exited` 隐藏（L170–171、L414–425、L474–477）。
- 位置：鼠标全局坐标 + `Vector2(16, 16)`；右侧 / 底部越界时回退到距视口边 8px（`_place_tooltip`，L480–487）。
- 文案行规则（`_build_tooltip_text`，L439–471）：① 名称（金）② desc（兼容旧字段 `description`）③ 类型行：
  - 消耗品：`右键使用 · 左键拿取`；
  - 工具 / 武器：`选中后左键攻击/采集 · 右键丢弃 1 个`；
  - 建筑：`按 B 进入建造放置 · 右键丢弃 1 个`；
  - 其他：`右键丢弃 1 个`；
  - 水壶：`水量：x/3`；空壶追加 `空壶 · 去水源点按 E 灌水`；④ 数量；⑤ 耐久（工具 / 武器）。

### 5.5 右键使用 / 丢弃

- `_right_click`（L357–390）：手上正拿着拿起的物品（`_picked != null`）时不响应右键（L359–360）。
- 消耗品：空水壶（`charges_max` 且 `charges <= 0`）→ toast `水壶是空的，去水源点按 E 灌水`，不丢弃、不消耗（L373–377）；否则调 `player.use_item_at_slot(index)`，成功刷新、本体不被右键丢弃（L378–383）。
- 非消耗品：右键丢弃 1 个，toast `丢弃了 名称×1`（L385–390）。

### 5.6 关闭方式与防回弹逻辑

- **Tab 关闭**：在 `_input` 内抢在 GUI 焦点导航之前拦截 Tab（`KEY_TAB` 或 `physical_keycode==KEY_TAB`，或 `toggle_inventory` 动作）；命中后 `_ignore_toggle_until_frame = Engine.get_physics_frames() + 2`，`_close_panel()`，并 `set_input_as_handled()`（L274–289）。
- **防回弹**：关闭后 2 个物理帧内忽略回弹的 `toggle_inventory` 信号（L240–246）；覆盖 headless 自测总线信号重开的窗口不受影响。
- **Esc 关闭**：`_unhandled_input` 识别 `ui_cancel` / `KEY_ESCAPE` → `_close_panel()` + `accept_event()`（L292–302）。
- 关闭时 `_return_picked()` 把手上物品放回背包（L257–259、L399–409）；`ui_blocking_input` 同步置 false（L260–262、L265–268）。

---

## 6. 建造栏 / 死亡界面 / 天赋面板

### 6.1 建造栏（BuildUI）

来源：`src/scripts/ui/build_ui.gd`；装配：`main.gd` L513（节点名 `BuildUI`，挂在 `UILayer`）。根控件 `MOUSE_FILTER_IGNORE`，按钮仅在自身区域响应（L23、L69）。

- `BuildBar`（Control）：anchor 0.5,1,0.5,1；offset L-280 / T-220 / R280 / B-104（L39–49）。推导尺寸 560 × 116，水平居中、贴底。
- `BarBg`：木条 9-slice `wood_bar_nine()`，全屏（L51–54）；`BarBox`（HBoxContainer）：全屏居中，`h_separation=8`（L56–61）。
- 按钮数与顺序：恰好 6 个 Button，顺序 = `Constants.BUILD_ALL_IDS`（L64–65）；按钮 `BUTTON_SIZE = Vector2(80, 100)`（L8、L68）；`focus_mode=FOCUS_NONE`（L70）。
- 按钮内 VBox：名称标签字号 15 居中（L78–80）；图标 42×42（L83）；成本标签字号 12，宽 72×26，自动换行，每种材料独占一行（L92–97、L104–117）。
- 显隐：`build_mode_changed` 驱动 `visible=active`；选中态卡片金边 + 金文字（L128–155）。

### 6.2 死亡界面（DeathUI）

来源：`src/scripts/ui/death_ui.gd`；装配：`main.gd` L515（节点名 `DeathUI`，挂在 `UILayer`）。

- `Bg`（ColorRect，全屏）：底色 `Color(0.03, 0.012, 0.012, 0.78)`；`MOUSE_FILTER_STOP`（L48–53）。
- `RedTint`（ColorRect，全屏）：暗红晕染 `Color(0.45, 0.06, 0.05, 0.20)`；`MOUSE_FILTER_IGNORE`（L56–61）。
- `Card`（PanelContainer）：`PRESET_CENTER`；offset L-310 / T-220 / R310 / B220（L64–73）。推导尺寸 620 × 440。
- 卡片内 VBox：`v_separation=12`（L75–78）：

| 子节点 | 文案 / 规格 | 来源 |
|---|---|---|
| `_title_label` | `你死了`，字号 44，`DANGER`，居中 | `death_ui.gd` L80–82 |
| `_subtitle_label` | `意识沉入灰烬……`，字号 18，`TEXT_DIM`，居中 | `death_ui.gd` L84–86 |
| `_loss_box`（VBox） | 损失清单：损失经验 / 掉落原地 / 保留说明；`SIZE_EXPAND_FILL` | `death_ui.gd` L88–92、L161–197 |
| `_countdown_label` | `N 秒后可重生`，字号 24，`TEXT_GOLD`；结束后 `可以重生了` | `death_ui.gd` L94–96、L204–211 |
| `_respawn_btn` | 文案 `在床旁醒来 / 在出生点醒来`；字号 18；默认 `disabled=true`；`FOCUS_NONE` | `death_ui.gd` L98–104、L199–201、L208–211 |

- 死亡锁时长：`DEFAULT_LOCK_SECONDS=5.0`（L10）；优先采用 main 侧结算剩余时间，拿不到则内部自减（L250–261）。
- 复活入口：按钮点击；倒计时结束后 `R` / `Enter`（`ui_accept`）等价触发（L228–247）；复活后 `hide_death()`（L224–225）。
- 阻塞：显示时 `set_ui_blocked("death", true)`，隐藏时 false（L136–149）。

### 6.3 天赋面板（TalentUI）

来源：`src/scripts/ui/talent_ui.gd`；装配：`main.gd` L514（节点名 `TalentUI`，挂在 `UILayer`）。

- `Bg`（ColorRect，全屏）：底色 `Color(0.04, 0.028, 0.02, 0.62)`；`MOUSE_FILTER_STOP`（L47–52）。
- `Panel`（NinePatchRect）：anchor 全 0；offset L80 / T56 / R1200 / B664（L55–65）。推导尺寸 1120 × 600（注释 L54）。
- `Content`（VBoxContainer）：`PRESET_FULL_RECT`；offset L24 / T22 / R-24 / B-22；`v_separation=10`（L67–75）。
- 头部 `_header`（HBoxContainer）：`h_separation=16`（L78–80）：

| 子节点 | 文案 / 规格 | 来源 |
|---|---|---|
| 标题 | `天赋 · 成长`，字号 30，`TEXT_GOLD` | `talent_ui.gd` L82–83 |
| `_level_label` | `Lv N`，字号 20，`TEXT` | `talent_ui.gd` L87–88 |
| `_xp_label` | `xp / next`，字号 15，`TEXT_DIM`；满级 `MAX` | `talent_ui.gd` L90–91、L309–312 |
| `_points_label` | `可用天赋点 N`，字号 17，`OK_GREEN` | `talent_ui.gd` L93–94、L313 |
| `_reset_btn` | `重置天赋`，字号 15 | `talent_ui.gd` L96–100 |
| 关闭按钮 `close_btn` | `×`，`38 × 38`，字号 20；`PRESET_TOP_RIGHT`，offset R-10 / T10 | `talent_ui.gd` L103–111 |

- 分割线 `divider(1040, 10)`（L113–114）；三列容器 `_cols_box`（HBox）：`SIZE_EXPAND_FILL`，`h_separation=16`（L117–120）。
- 三列 = 生存 / 战斗 / 工艺（`Config.get_talent_lines()`，L136–152）；每列 `VBox`：`SIZE_EXPAND_FILL`，`v_separation=10`（L140–142）。
- 天赋卡 `card`（Button）：`custom_minimum_size=300 × 108`；左对齐；字号 14；`FOCUS_NONE`（L156–160）。卡内：图标 48×48（L168）；名称字号 17（L177）；等级圆点 `pips_label` 字号 14（L180）；效果 `effect_label` 字号 13 自动换行（L183–185）；加点按钮 `add_btn` `40 × 40`，字号 20（L187–191）。
- 开关契约：`T` 键 `toggle()`；打开时若其它面板已阻塞则不打开（L252–255）；`ui_blocked("talent", true/false)`（L258–270）；`Esc` / `ui_cancel` 关闭（L285–287）；对外 `open() / close() / toggle() / is_open()`（L245–277）。

---

## 7. 按键映射总表

> 动作名 → 物理按键 / 鼠标；来源 `src/project.godot` `[input]` 段；复活键另见 `main.gd` L560、`death_ui.gd` L243–245。设置页键位表为其镜像（`settings_panel.gd` L23–39）。

| 动作名（InputMap） | 按键 / 鼠标 | 物理键码 | 用途 | 来源 |
|---|---|---|---|---|
| `move_left` | A | 65 | 左移 | `project.godot` L33–37 |
| `move_right` | D | 68 | 右移 | `project.godot` L38–42 |
| `move_up` | W | 87 | 上移 | `project.godot` L43–47 |
| `move_down` | S | 83 | 下移 | `project.godot` L48–52 |
| `run` | Shift | 4194325 | 跑步 | `project.godot` L53–57 |
| `attack` | 鼠标左键 | button_index 1 | 点地移动 / 采集 / 攻击 | `project.godot` L58–62 |
| `secondary` | 鼠标右键 | button_index 2 | 背包内右键使用 / 丢弃 | `project.godot` L63–67 |
| `interact` | E | 69 | 采集 / 交互 | `project.godot` L68–72 |
| `toggle_inventory` | Tab | 4194306 | 背包与制作 | `project.godot` L73–77 |
| `toggle_build` | B | 66 | 建造模式 | `project.godot` L78–82 |
| `manual_save` | F | 70 | 手动存档 | `project.godot` L83–87 |
| `hotbar_1` … `hotbar_8` | 1 … 8 | 49 … 56 | 快捷栏 1–8 | `project.godot` L88–127 |
| `use_item` | Q | 81 | 使用选中消耗品 | `project.godot` L128–132 |
| `toggle_talent` | T | 84 | 天赋面板 | `project.godot` L133–137 |
| `toggle_companion` | G | 71 | 队友开关 | `project.godot` L138–142 |
| `cycle_stance` | Y | 89 | 切换姿态 | `project.godot` L143–147 |
| （无动作名） | Esc | KEY_ESCAPE | 暂停 / 关闭面板；Esc 层级见 §8.3 | `project.godot` L576；`main.gd` L570–588 |
| （无动作名） | R / Enter | KEY_R / ui_accept | 死亡锁结束后复活 | `main.gd` L558–561；`death_ui.gd` L239–247 |

---

## 8. 层级与遮挡顺序

### 8.1 CanvasLayer 层级（自下而上）

| 顺序 | 层节点 | layer | 挂载节点 | process_mode | 来源 |
|---|---|---|---|---|---|
| 1 | `NightLayer` | 1 | `Vignette`（TextureRect，全屏，modulate 白天 0） | 默认 | `main.gd` L474–493 |
| 2 | `UILayer` | 10 | `HUD` / `InventoryUI` / `BuildUI` / `TalentUI` / `DeathUI` | ALWAYS | `main.gd` L505–515 |
| 3 | `MenuLayer` | 20 | `MainMenu` / `PauseMenu` / `SettingsPanel` / `SfxBank` | ALWAYS | `main.gd` L152–175 |

### 8.2 层内遮挡规则

- UILayer 内：`_toast_container` 显式 `z_index=50`，压在背包 / 制作 / 建造等面板之上（`hud.gd` L435–437）；面板打开时 toast 移到顶部窄条避开标题 / 配方行（`hud.gd` L440–452）。
- 背包面板内：`_tooltip` 最后添加，保证绘制在槽位与制作列最上层（`inventory_ui.gd` L120–128）。
- 主菜单内：`ConfirmOverlay` 添加在 `ButtonBox` 之后，遮罩覆盖按钮列（`main_menu.gd` L86、L103–109）。
- MenuLayer 内：`SettingsPanel` 覆盖在 `PauseMenu` 之上（暂停菜单点「设置」打开设置，返回后回暂停菜单；`main.gd` L349–350；`settings_panel.gd` L2、L357–359）。

### 8.3 Esc 层级（仅 PLAYING 生效，`main.gd` L570–588）

1. 全屏面板（背包 / 制作、天赋、死亡界面、强制睡眠）自己处理 Esc 关闭；
2. `EventBus.build_mode_active` → 退出建造（BuildMode 自己处理），不弹暂停；
3. 设置面板优先关闭；
4. 否则切换暂停菜单；死亡状态（`is_player_dead()`）不弹暂停。

### 8.4 输入阻塞标记（EventBus）

| 阻塞名 | 置位 / 清除位置 | 来源 |
|---|---|---|
| `main_menu` | 进菜单阻塞 true；会话装配后 false | `main.gd` L121、L203 |
| `pause_menu` | 暂停 true；恢复 false | `main.gd` L300、L308 |
| 背包面板（`ui_blocking_input`） | 打开 true；关闭 false | `inventory_ui.gd` L253、L262、L268 |
| `talent` | 天赋打开 true；关闭 false | `talent_ui.gd` L259、L270 |
| `death` | 死亡显示 true；隐藏 false | `death_ui.gd` L138、L149 |

---

## 9. 分区布局表（节点名 / 锚点 / 位置 / 尺寸 / 来源）

> 尺寸由 offsets 推导（宽 = right − left，高 = bottom − top）；anchor 全 0 表示「左上角锚点 + offset 定位」。

### 9.1 主菜单 `MainMenu`（`main_menu.gd`）

| 节点名 | 锚点预设 | offsets（L, T, R, B） | 推导尺寸 | 来源行号 |
|---|---|---|---|---|
| `MainMenu`（根 Control） | `PRESET_FULL_RECT` | 0, 0, 0, 0 | 1280 × 720 | L29 |
| `Bg` | `PRESET_FULL_RECT` | 0, 0, 0, 0 | 1280 × 720 | L36–39 |
| `TitleBox` | anchor 0,0,0,0 | 96, 120, 620, 210 | 524 × 90 | L56–67 |
| `ButtonBox` | anchor 0,0,0,0 | 96, 320, 416, 620 | 320 × 300 | L75–86 |
| `NewGameButton` | Button（VBox 内） | — | 最小 320 × 56 | L88、L162–169 |
| `ContinueButton` | Button（VBox 内） | — | 最小 320 × 56；无存档禁用 | L89、L167、L191–195 |
| `SettingsButton` | Button（VBox 内） | — | 最小 320 × 56 | L90、L167 |
| `QuitButton` | Button（VBox 内） | — | 最小 320 × 56 | L91、L167 |
| `ConfirmOverlay` | `PRESET_FULL_RECT` | 0, 0, 0, 0 | 1280 × 720（遮罩 0.72） | L103–109 |
| `ConfirmPanel` | anchor 0,0,0,0 | 380, 230, 900, 490 | 520 × 260 | L111–121 |
| `ConfirmContent` | anchor 0,0,0,0 | 410, 260, 870, 460 | 460 × 200 | L123–135 |
| `ConfirmButton` | Button（HBox 内） | — | 卡片按钮，字号 16 | L146–150 |
| `CancelButton` | Button（HBox 内） | — | 卡片按钮，字号 16 | L152–156 |

### 9.2 设置页 `SettingsPanel`（`settings_panel.gd`）

| 节点名 | 锚点预设 | offsets（L, T, R, B） | 推导尺寸 | 来源行号 |
|---|---|---|---|---|
| `SettingsPanel`（根 Control） | `PRESET_FULL_RECT` | 0, 0, 0, 0 | 1280 × 720 | L44 |
| `Shade` | `PRESET_FULL_RECT` | 0, 0, 0, 0 | 1280 × 720（遮罩 0.55） | L51–56 |
| `Panel` | anchor 0,0,0,0 | 200, 40, 1080, 680 | 880 × 640 | L59–69 |
| `Content` | anchor 0,0,0,0 | 228, 68, 1052, 652 | 824 × 584 | L71–82 |
| `MasterSliderRow` / `MasterSlider` | HBox（VBox 内）；HSlider 行内 | 标签宽 140；滑条 EXPAND；数值宽 72 | 行内布局 | L91–94、L188–208 |
| `SfxSliderRow` / `SfxSlider` | HBox；HSlider | 同上 | 同上 | L96–99、L188–208 |
| `MusicSliderRow` / `MusicSlider` | HBox；HSlider | 同上 | 同上 | L101–104、L188–208 |
| `ZoomRow` / `ZoomSlider` | HBox；HSlider | 标签宽 140；滑条 80–160；数值宽 72 | 行内布局 | L107–125 |
| `FullscreenRow` / `FullscreenCheck` | HBox；CheckButton | 标签宽 140；勾选框紧随 | 行内布局 | L128–140 |
| `KeybindScroll` | ScrollContainer（VBox 内） | 最小高 150；纵向 EXPAND | 行内布局 | L143–147 |
| `KeybindList` | VBox（Scroll 内） | 横向 EXPAND；`v_separation=6` | 行内布局 | L148–152 |
| `ButtonsRow` | HBox（VBox 内） | 居中；`h_separation=24` | 行内布局 | L166–170 |
| `ResetButton` | Button（HBox 内） | — | 卡片按钮，字号 16 | L172–177 |
| `BackButton` | Button（HBox 内） | — | 卡片按钮，字号 16 | L179–184 |

### 9.3 暂停菜单 `PauseMenu`（`pause_menu.gd`）

| 节点名 | 锚点预设 | offsets（L, T, R, B） | 推导尺寸 | 来源行号 |
|---|---|---|---|---|
| `PauseMenu`（根 Control） | `PRESET_FULL_RECT` | 0, 0, 0, 0 | 1280 × 720 | L20 |
| `Shade` | `PRESET_FULL_RECT` | 0, 0, 0, 0 | 1280 × 720（遮罩 0.55） | L27–32 |
| `Panel` | anchor 0,0,0,0 | 410, 110, 870, 600 | 460 × 490 | L35–45 |
| `Content` | anchor 0,0,0,0 | 438, 138, 842, 572 | 404 × 434 | L47–58 |
| `ResumeButton` | Button（VBox 内） | — | 最小 300 × 46 | L64、L86–93 |
| `SaveButton` | Button（VBox 内） | — | 最小 300 × 46 | L65、L86–93 |
| `SettingsButton` | Button（VBox 内） | — | 最小 300 × 46 | L66、L86–93 |
| `ToMenuButton` | Button（VBox 内） | — | 最小 300 × 46 | L67、L86–93 |
| `QuitButton` | Button（VBox 内） | — | 最小 300 × 46 | L68、L86–93 |
| 提示 Label `Esc 继续游戏` | Label（VBox 内） | — | 字号 13，居中 | L81–83 |

### 9.4 HUD（`hud.gd`）

| 区域 / 节点名 | 锚点预设 | offsets（L, T, R, B） | 规格 / 推导尺寸 | 来源行号 |
|---|---|---|---|---|
| 经验框 `box` | `PRESET_TOP_LEFT` | 16, 12, 260, — | 宽 244；`v_separation=4` | L172–178 |
| `_exp_level_label` | Label（VBox 内） | — | 字号 20 | L184 |
| `_exp_bar` | ProgressBar（行内） | — | 150 × 14 | L197 |
| `_exp_xp_label` | Label（行内） | — | 字号 13 | L200 |
| `_points_label` | Label（VBox 内） | — | 字号 14 | L203 |
| `_debuff_box` | HBox（经验框下） | — | `h_separation=10`；图标 40×40 | L207–209、L706 |
| 状态框 `box` | `PRESET_BOTTOM_LEFT` | 16, -250, -300, -14 | 宽 284；`v_separation=6` | L215–222 |
| 状态行徽章 `badge` | Control（HBox 内） | — | 直径 46 | L236；`ui_style.gd` L175–202 |
| 状态行 `bar` | ProgressBar（行内） | — | 150 × 18 | L247 |
| 状态数值 `value_lab` | Label（行内） | — | 宽 56 | L252 |
| 快捷栏 `box` | `PRESET_BOTTOM_WIDE` | 16, -72, -16, -14 | 宽 1248；`h_separation=4`；8 格 × 56 | L273–285；`constants.gd` L32 |
| 手持卡片 `panel` | `PRESET_BOTTOM_RIGHT` | -196, -64, -16, -16 | 196 × 64 | L345–354 |
| `_held_icon` | TextureRect（HBox 内） | — | 44 × 44 | L361 |
| `_held_name` | Label（VBox 内） | — | 字号 15 | L371 |
| `_held_dura` | ProgressBar（VBox 内） | — | 130 × 13 | L374 |
| `_held_hint` | `PRESET_BOTTOM_RIGHT` | -440, -104, -16, -70 | 宽 424；右对齐；默认隐藏 | L381–390 |
| 昼夜表盘 `_dial` | anchor 1,0,1,0 | -124, 12, -16, 120 | 108 × 108 | L396–406 |
| `_time_label` | anchor 1,0,1,0 | -200, 128, -16, 156 | 宽 184；右对齐 | L408–418 |
| `_toast_container` | anchor 0.5,0,0.5,0 | -240, 70, 240, 200（阻塞 4, 44） | 宽 480；`z_index=50` | L424–437、L447–452 |
| `_warning_label` | `PRESET_TOP_WIDE` | —, 124, —, 156 | 居中；字号 23 | L456–464 |
| `_prompt_label` | `PRESET_BOTTOM_WIDE` | —, -104, —, -76 | 居中；字号 18 | L466–474 |
| `_sleep_label` | `PRESET_CENTER` | -320, -40, 320, 40 | 宽 640；居中；字号 26 | L477–488 |
| `_companion_row` | `PRESET_BOTTOM_LEFT` | 16, -288, 356, -258 | 宽 340；默认隐藏 | L494–504 |
| `_companion_name` | Label（HBox 内） | — | 字号 15 | L506 |
| `_companion_stance` | Label（HBox 内） | — | 字号 13 | L509 |
| `_companion_bar` | ProgressBar（HBox 内） | — | 140 × 14 | L514 |
| `_onboarding_card` | `PRESET_CENTER_TOP` | -390, 56, 390, 180 | 宽 780 × 124 | L523–530 |
| `_onboarding_label` | Label（卡片内） | — | 字号 15；自动换行 | L531–535 |

### 9.5 背包 + 制作（`inventory_ui.gd` / `crafting_ui.gd`）

| 节点名 | 锚点预设 | offsets（L, T, R, B） | 规格 / 推导尺寸 | 来源行号 |
|---|---|---|---|---|
| `InventoryUI`（根 Control） | 默认隐藏（L23） | — | — | `inventory_ui.gd` L22–26 |
| `bg` | `PRESET_FULL_RECT` | 0, 0, 0, 0 | 1280 × 720（遮罩 0.55） | L47–51 |
| `Panel` | anchor 0,0,0,0 | 120, 42, 1160, 678 | 1040 × 636 | L54–64 |
| `Content` | anchor 0,0,0,0 | 132, 66, 1148, 654 | 1016 × 588 | L67–78 |
| 左栏 `left` | VBox（HBox 内） | — | 横向 EXPAND；`v_separation=8` | L92–95 |
| 提示 `hint` | Label（VBox 内） | — | 字号 14 | L97 |
| 网格 `grid` | GridContainer（VBox 内） | — | 6 列；间距 6；24 格 × 56 | L100–107；`constants.gd` L31 |
| 槽位 `SlotBg` / `SlotIcon` / `SlotCount` | Control（格内） | 图标内缩 7；计数右下 -30/-18 | 56 × 56 | L131–159 |
| 右栏 `right_wrap` | VBox（HBox 内） | — | 最小宽 400；SHRINK_BEGIN | L111–114 |
| `_crafting_ui` | Control（右栏内） | — | 最小 400 × 380 | L115–118 |
| 制作标题 / 站点行 / 分割线 | 制作列 VBox 内 | — | 标题 22；站点 14；线 392×10 | `crafting_ui.gd` L22–29 |
| `scroll` | ScrollContainer（制作列内） | — | 最小 392 × 348；横向禁用 | L31–35 |
| `_list` | VBox（Scroll 内） | — | 横向 EXPAND；`v_separation=6` | L37–40 |
| 配方行 `row` | Button（列表内） | — | 最小 392 × 66；字号 14 | L182–185 |
| 配方进度条 `progress_bar` | ProgressBar（行内） | — | 150 × 12；默认隐藏 | L257–262 |
| `_tooltip` | PanelContainer（根下最后添加） | 鼠标 +16,+16，越界回退 8px | 卡片选中态；字号 14 | `inventory_ui.gd` L121–128、L480–487 |

### 9.6 建造栏 / 死亡 / 天赋

| 区域 | 节点名 | 锚点预设 | offsets（L, T, R, B） | 规格 / 推导尺寸 | 来源行号 |
|---|---|---|---|---|---|
| 建造栏 | `BuildBar` | anchor 0.5,1,0.5,1 | -280, -220, 280, -104 | 560 × 116 | `build_ui.gd` L39–49 |
| 建造栏背景 | `BarBg` | `PRESET_FULL_RECT`（Bar 内） | 0, 0, 0, 0 | 木条 9-slice 全屏 | L51–54 |
| 建造按钮组 | `BarBox` | `PRESET_FULL_RECT`（Bar 内） | 0, 0, 0, 0 | 居中；`h_separation=8`；6 按钮 × 80×100 | L56–68 |
| 死亡遮罩 | `Bg` | `PRESET_FULL_RECT` | 0, 0, 0, 0 | 1280 × 720（遮罩 0.78） | `death_ui.gd` L48–53 |
| 红晕染 | `RedTint` | `PRESET_FULL_RECT` | 0, 0, 0, 0 | 1280 × 720（0.20） | L56–61 |
| 死亡卡片 | `Card` | `PRESET_CENTER` | -310, -220, 310, 220 | 620 × 440 | L64–73 |
| 天赋遮罩 | `Bg` | `PRESET_FULL_RECT` | 0, 0, 0, 0 | 1280 × 720（遮罩 0.62） | `talent_ui.gd` L47–52 |
| 天赋面板 | `Panel` | anchor 0,0,0,0 | 80, 56, 1200, 664 | 1120 × 600 | L55–65 |
| 天赋内容 | `Content` | `PRESET_FULL_RECT` | 24, 22, -24, -22 | 内缩 24/22 | L67–75 |
| 天赋头部 | `_header` | HBox（Content 内） | — | `h_separation=16` | L78–80 |
| 关闭按钮 | `close_btn` | `PRESET_TOP_RIGHT` | —, 10, -10, — | 38 × 38 | L103–111 |
| 三列容器 | `_cols_box` | HBox（Content 内） | — | 纵向 EXPAND；`h_separation=16` | L117–120 |
| 天赋卡 `card` | Button（列内） | — | 最小 300 × 108；字号 14 | L156–159 |
| 加点按钮 `add_btn` | Button（卡内） | — | 40 × 40 | L187–191 |

---

## 附：对照图清单（`contracts/ui_layout.png`）

海报为 2×2 标注布局，子图对应本文章节：

1. 主菜单（§1）—— 截图 `screenshots/screenshots_m4_playable/01_main_menu.png`
2. 设置页（§2）—— 截图 `screenshots/screenshots_m4_playable/02_settings.png`
3. 暂停菜单（§3）—— 截图 `screenshots/screenshots_m4_playable/04_pause_menu.png`
4. 背包 + 制作（§5）—— 截图 `screenshots/screenshots_m4_playable/11_inventory_tooltip.png`
