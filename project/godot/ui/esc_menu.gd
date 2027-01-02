class_name EscMenu
extends CanvasLayer
## S1-A #8：Esc 暂停菜单（独立菜单层）。
## 主菜单页：继续游戏 / 设置；「开发工具」子页：模型配置 / Token 流水；设置页：显示 dev 快捷入口开关（show_dev_shortcut，默认 false）。
## 本菜单自身不绑键盘键：Esc 键开关由主 agent 在 input_map.gd 里调用 esc_menu.toggle()；菜单按钮走鼠标点击，
## 同时暴露 click_* 方法供 headless 测试直接调用。
## 接线 API：configure(hud, model_config_ui, token_ledger_ui) / toggle() / open() / close() / is_open() / get_state()。

const FONT := preload("res://assets/fonts/LXGWWenKai-Regular.ttf")
const LAYER := 5
const PANEL_RECT := Rect2(440, 176, 400, 368)
const COL_TEXT := Color(0.96, 0.92, 0.82)
const COL_DIM := Color(0.72, 0.66, 0.55)
const COL_TITLE := Color(0.98, 0.90, 0.70)
## A-074 S1 HUD 9-slice Kit v1（res://assets/jintu/ui/）；边距取自 kit_manifest.json
const UI_KIT := "res://assets/jintu/ui/"
const KIT_PANEL_PM := {"left": 18, "top": 18, "right": 18, "bottom": 18}
const KIT_PANEL_CM := [16, 14, 16, 14]
const KIT_BTN_PM := {"left": 14, "top": 12, "right": 14, "bottom": 12}
const KIT_BTN_CM := [16, 10, 16, 10]

func _ui_tex(name: String) -> Texture2D:
        return JintuArt.tex(UI_KIT + name)

func _kit_style(tex_name: String, pm: Dictionary, cm: Array) -> StyleBoxTexture:
        var sb := StyleBoxTexture.new()
        sb.texture = _ui_tex(tex_name)
        sb.texture_margin_left = float(pm.get("left", 0.0))
        sb.texture_margin_top = float(pm.get("top", 0.0))
        sb.texture_margin_right = float(pm.get("right", 0.0))
        sb.texture_margin_bottom = float(pm.get("bottom", 0.0))
        if cm.size() == 4:
                sb.content_margin_left = float(cm[0])
                sb.content_margin_top = float(cm[1])
                sb.content_margin_right = float(cm[2])
                sb.content_margin_bottom = float(cm[3])
        return sb

var hud: S0Hud = null
var _model_ui: ModelConfigUi = null
var _ledger_ui: TokenLedgerUi = null
## T-089：搭子预设界面（设置页「搭子预设」再换入口；main 注入，本菜单不持有业务状态）
var preset_ui: PresetUi = null
## 设置页开关：测试期 dev 快捷入口是否在 HUD 上露出（默认关；关=入口只在本菜单「开发工具」子页）
var show_dev_shortcut: bool = false

var _open: bool = false
var _page: String = "main" ## main | settings | dev
var _dim: ColorRect = null
var _panel: Panel = null
var _title_lbl: Label = null
var _main_box: VBoxContainer = null
var _settings_box: VBoxContainer = null
var _dev_box: VBoxContainer = null
var _shortcut_check: CheckBox = null

func _ready() -> void:
        layer = LAYER
        visible = false
        _build()

func configure(p_hud: S0Hud, p_model_ui: ModelConfigUi, p_ledger_ui: TokenLedgerUi) -> void:
        hud = p_hud
        _model_ui = p_model_ui
        _ledger_ui = p_ledger_ui
        _apply_shortcut()

# ---------------------------------------------------------------- 开合 / 状态

func toggle() -> void:
        if is_open():
                close()
        else:
                open()

func open() -> void:
        _open = true
        visible = true
        _page = "main"
        _refresh_page()

func close() -> void:
        _open = false
        visible = false

func is_open() -> bool:
        return _open

func get_state() -> Dictionary:
        return {
                "open": _open,
                "page": _page,
                "show_dev_shortcut": show_dev_shortcut,
                "has_model_ui": _model_ui != null,
                "has_ledger_ui": _ledger_ui != null,
        }

# ---------------------------------------------------------------- 页面切换（按钮 + headless 直调）

func click_continue() -> void:
        close()

func click_settings() -> void:
        _page = "settings"
        _refresh_page()

func click_dev_tab() -> void:
        _page = "dev"
        _refresh_page()

func click_back() -> void:
        _page = "main"
        _refresh_page()

func click_open_model() -> void:
        if _model_ui != null:
                _model_ui.open("esc_menu")

func click_open_ledger() -> void:
        if _ledger_ui != null:
                _ledger_ui.open("esc_menu")

## T-089：设置页再换搭子预设（persona / 形象 / 角色名；确认即生效并落盘 s2_preset 分节）
func click_open_preset() -> void:
        if preset_ui != null:
                preset_ui.open("esc_menu")

func set_show_dev_shortcut(v: bool) -> void:
        show_dev_shortcut = v
        _apply_shortcut()

func toggle_show_dev_shortcut() -> void:
        set_show_dev_shortcut(not show_dev_shortcut)

func _apply_shortcut() -> void:
        if _model_ui != null:
                _model_ui.set_shortcut_visible(show_dev_shortcut)
        if _ledger_ui != null:
                _ledger_ui.set_shortcut_visible(show_dev_shortcut)

func _refresh_page() -> void:
        if _main_box != null:
                _main_box.visible = _page == "main"
        if _settings_box != null:
                _settings_box.visible = _page == "settings"
        if _dev_box != null:
                _dev_box.visible = _page == "dev"
        if _shortcut_check != null:
                _shortcut_check.button_pressed = show_dev_shortcut

# ---------------------------------------------------------------- 构建

func _style(bg: Color, border: Color, bw: int = 1, radius: int = 4) -> StyleBoxFlat:
        var sb := StyleBoxFlat.new()
        sb.bg_color = bg
        sb.border_color = border
        sb.set_border_width_all(bw)
        sb.set_corner_radius_all(radius)
        return sb

func _mk_label(parent: Node, text: String, pos: Vector2, size: Vector2, fs: int, col: Color) -> Label:
        var l := Label.new()
        l.text = text
        l.position = pos
        l.size = size
        l.add_theme_font_override("font", FONT)
        l.add_theme_font_size_override("font_size", fs)
        l.add_theme_color_override("font_color", col)
        l.mouse_filter = Control.MOUSE_FILTER_IGNORE
        parent.add_child(l)
        return l

func _mk_button(parent: Node, text: String, pos: Vector2, size: Vector2, fs: int, variant: String = "secondary") -> Button:
        var b := Button.new()
        b.text = text
        b.position = pos
        b.size = size
        b.focus_mode = Control.FOCUS_NONE
        b.add_theme_font_override("font", FONT)
        b.add_theme_font_size_override("font_size", fs)
        b.add_theme_color_override("font_color", COL_TEXT)
        b.add_theme_color_override("font_hover_color", Color(1.0, 0.95, 0.80))
        b.add_theme_color_override("font_pressed_color", Color(1.0, 0.86, 0.45))
        b.add_theme_stylebox_override("normal", _kit_style("btn_%s_normal.png" % variant, KIT_BTN_PM, KIT_BTN_CM))
        b.add_theme_stylebox_override("hover", _kit_style("btn_%s_hover.png" % variant, KIT_BTN_PM, KIT_BTN_CM))
        b.add_theme_stylebox_override("pressed", _kit_style("btn_%s_pressed.png" % variant, KIT_BTN_PM, KIT_BTN_CM))
        b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
        parent.add_child(b)
        return b

func _mk_box(parent: Node, pos: Vector2, size: Vector2) -> VBoxContainer:
        var box := VBoxContainer.new()
        box.position = pos
        box.size = size
        box.add_theme_constant_override("separation", 10)
        parent.add_child(box)
        return box

func _build() -> void:
        var tbl := GameTables.get_shared()
        _dim = ColorRect.new()
        _dim.name = "EscMenuDim"
        _dim.position = Vector2(0, 0)
        _dim.size = Vector2(1280, 720)
        _dim.color = Color(0.02, 0.02, 0.03, 0.55)
        _dim.mouse_filter = Control.MOUSE_FILTER_STOP
        add_child(_dim)

        _panel = Panel.new()
        _panel.name = "EscMenuPanel"
        _panel.position = PANEL_RECT.position
        _panel.size = PANEL_RECT.size
        _panel.add_theme_stylebox_override("panel", _kit_style("panel.png", KIT_PANEL_PM, KIT_PANEL_CM))
        add_child(_panel)

        _title_lbl = _mk_label(_panel, tbl.visual_str(["hud", "esc_menu_title"], "暂停 / 菜单"), Vector2(16, 14), Vector2(368, 28), 18, COL_TITLE)

        # 主菜单页
        _main_box = _mk_box(_panel, Vector2(40, 64), Vector2(320, 200))
        var btn_continue := _mk_button(_main_box, "继续游戏", Vector2.ZERO, Vector2(320, 36), 15, "primary")
        btn_continue.name = "ContinueButton"
        btn_continue.pressed.connect(click_continue)
        var btn_settings := _mk_button(_main_box, "设置", Vector2.ZERO, Vector2(320, 36), 15)
        btn_settings.name = "SettingsButton"
        btn_settings.pressed.connect(click_settings)
        var btn_dev := _mk_button(_main_box, tbl.visual_str(["hud", "esc_menu_dev_tab"], "开发工具"), Vector2.ZERO, Vector2(320, 36), 15)
        btn_dev.name = "DevTabButton"
        btn_dev.pressed.connect(click_dev_tab)

        # 设置页
        _settings_box = _mk_box(_panel, Vector2(40, 64), Vector2(320, 260))
        _shortcut_check = CheckBox.new()
        _shortcut_check.name = "ShortcutCheck"
        _shortcut_check.text = tbl.visual_str(["hud", "esc_menu_settings_show_dev"], "显示 dev 快捷入口")
        _shortcut_check.add_theme_font_override("font", FONT)
        _shortcut_check.add_theme_font_size_override("font_size", 14)
        _shortcut_check.add_theme_color_override("font_color", COL_TEXT)
        _shortcut_check.button_pressed = show_dev_shortcut
        _shortcut_check.toggled.connect(_on_shortcut_toggled)
        _settings_box.add_child(_shortcut_check)
        # T-089：搭子预设再换入口（打开 PresetUi；确认即生效并落盘 s2_preset 分节）
        var btn_preset := _mk_button(_settings_box, "搭子预设", Vector2.ZERO, Vector2(320, 36), 15)
        btn_preset.name = "OpenPresetButton"
        btn_preset.pressed.connect(click_open_preset)
        var btn_back1 := _mk_button(_settings_box, "返回", Vector2.ZERO, Vector2(320, 36), 15)
        btn_back1.name = "BackFromSettingsButton"
        btn_back1.pressed.connect(click_back)

        # 开发工具子页
        _dev_box = _mk_box(_panel, Vector2(40, 64), Vector2(320, 200))
        var btn_model := _mk_button(_dev_box, "模型配置", Vector2.ZERO, Vector2(320, 36), 15)
        btn_model.name = "OpenModelButton"
        btn_model.pressed.connect(click_open_model)
        var btn_ledger := _mk_button(_dev_box, "Token 流水", Vector2.ZERO, Vector2(320, 36), 15)
        btn_ledger.name = "OpenLedgerButton"
        btn_ledger.pressed.connect(click_open_ledger)
        var btn_back2 := _mk_button(_dev_box, "返回", Vector2.ZERO, Vector2(320, 36), 15)
        btn_back2.name = "BackFromDevButton"
        btn_back2.pressed.connect(click_back)

        _refresh_page()

func _on_shortcut_toggled(pressed: bool) -> void:
        set_show_dev_shortcut(pressed)
