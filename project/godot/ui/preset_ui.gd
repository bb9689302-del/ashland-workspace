class_name PresetUi
extends CanvasLayer
## T-089：搭子预设界面（新游戏同一步：6 核心人设 + 7 搭子形象同时选 + 角色名自由命名 → 确认进图）。
##   - 打开时机：主场景启动（非 --script）自动 open("startup")；Esc 菜单「设置」页「搭子预设」可再换更好
##   - 选中态：人设/形象卡高亮（kit primary=选中 / secondary=未选）；打开时选中态=存档值（首局=默认 persona_generic + survivalist）
##   - 确认才生效：click_confirm → persona_state.confirm_selection（写 s2_preset 分节 + HUD 头像/人设名/言行状态随选变化）
##   - 独立性：persona 与 skin 分区独立选择互不影响；角色名留空 → HUD 显示人设卡 display_name
##   - provider 名（ChatGPT/Kimi/…）禁入 UI/角色名/id 文案（s2_preset_test 断言）；形象卡用职业名
##   - 战斗 sprite：7 套 8 向未齐 → 沿用现有 8 向并标注「待换」（本界面只选头像/立绘/名字，不拿静态 front 冒充动效）
##   - 本界面自身不绑键盘：Esc 直关由 input_map 调 close()；按钮/输入走 GUI 通道；click_* 供 headless 测试直调

const FONT := preload("res://assets/fonts/LXGWWenKai-Regular.ttf")
const LAYER := 6
const PANEL_RECT := Rect2(240, 88, 800, 544)
const COL_TEXT := Color(0.96, 0.92, 0.82)
const COL_DIM := Color(0.72, 0.66, 0.55)
const COL_TITLE := Color(0.98, 0.90, 0.70)
## 形象卡职业名（纯 UI 文案，沿用 host T-089 工单口径；真源 id 在 companion_skins.json，本表只做 id → 职业名显示映射）
const SKIN_LABELS := {
	"archivist": "档案/知识管理", "scout": "侦察/搜索", "mechanic": "机械/拆解", "crafter": "制造/后勤",
	"explorer": "探索/探测", "botanist": "采集/种植", "survivalist": "生存/全能",
}
const UI_KIT := "res://assets/jintu/ui/"
const KIT_PANEL_PM := {"left": 18, "top": 18, "right": 18, "bottom": 18}
const KIT_PANEL_CM := [16, 14, 16, 14]
const KIT_BTN_PM := {"left": 14, "top": 12, "right": 14, "bottom": 12}
const KIT_BTN_CM := [16, 10, 16, 10]

var persona_state: PersonaState = null
var hud: S0Hud = null
var _open: bool = false
var _open_source: String = ""
var _pending_persona: String = ""
var _pending_skin: String = ""
var _persona_buttons: Dictionary = {}
var _skin_buttons: Dictionary = {}
var _desc_label: Label = null
var _name_edit: LineEdit = null
var _dim: ColorRect = null
var _panel: Panel = null

func _ready() -> void:
	layer = LAYER
	visible = false

func configure(p_state: PersonaState, p_hud: S0Hud) -> void:
	persona_state = p_state
	hud = p_hud

# ---------------------------------------------------------------- 开合 / 状态

func open(src: String = "") -> void:
	if persona_state == null:
		return
	_open_source = src
	_pending_persona = persona_state.persona_id
	_pending_skin = persona_state.skin_id
	_build_content()
	_refresh_selection()
	_open = true
	visible = true

func close() -> void:
	_open = false
	visible = false

func is_open() -> bool:
	return _open

## Esc 直关（input_map 调）：启动预设允许 Esc 跳过——默认档已生效，未确认的选择不落盘（诚实不假选）
func allow_esc_close() -> bool:
	return true

func get_state() -> Dictionary:
	return {
		"open": _open,
		"open_source": _open_source,
		"pending_persona": _pending_persona,
		"pending_skin": _pending_skin,
		"persona_options": _persona_buttons.keys(),
		"skin_options": _skin_buttons.keys(),
		"has_name_input": _name_edit != null,
		"channel_status": PersonaState.CHANNEL_STATUS,
		"channel_note": PersonaState.CHANNEL_NOTE,
	}

# ---------------------------------------------------------------- 交互（按钮 + headless 直调）

func click_persona(id: String) -> void:
	if not _persona_buttons.has(id):
		return
	_pending_persona = id
	_refresh_selection()

func click_skin(id: String) -> void:
	if not _skin_buttons.has(id):
		return
	_pending_skin = id
	_refresh_selection()

func set_name_input(text: String) -> void:
	if _name_edit != null:
		_name_edit.text = text

func click_confirm() -> bool:
	if persona_state == null:
		return false
	var pname: String = _name_edit.text if _name_edit != null else ""
	var ok := persona_state.confirm_selection(_pending_persona, _pending_skin, pname)
	if ok:
		if hud != null:
			persona_state.apply_to_hud(hud)
			if hud.has_method("set_feedback"):
				hud.set_feedback("▶ 预设已生效：人设 %s ／ 形象 %s ／ 名字 %s ／ %s" % [persona_state.persona_id, persona_state.skin_id, persona_state.display_name(), PersonaState.CHANNEL_NOTE])
		close()
	return ok

# ---------------------------------------------------------------- 构建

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

func _mk_button(parent: Node, text: String, pos: Vector2, size: Vector2, fs: int) -> Button:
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
	parent.add_child(b)
	return b

func _build_content() -> void:
	if _panel != null:
		_panel.queue_free()
		_panel = null
	_dim = ColorRect.new()
	_dim.name = "PresetDim"
	_dim.position = Vector2(0, 0)
	_dim.size = Vector2(1280, 720)
	_dim.color = Color(0.02, 0.02, 0.03, 0.62)
	_dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_dim)

	_panel = Panel.new()
	_panel.name = "PresetPanel"
	_panel.position = PANEL_RECT.position
	_panel.size = PANEL_RECT.size
	_panel.add_theme_stylebox_override("panel", _kit_style("panel.png", KIT_PANEL_PM, KIT_PANEL_CM))
	add_child(_panel)

	var tbl := GameTables.get_shared()
	_mk_label(_panel, "搭子预设 · 开局一步选好", Vector2(20, 12), Vector2(760, 28), 18, COL_TITLE)

	# ---- 核心人设（6 卡，3 列 × 2 行）：言行/情绪基调，与形象独立 ----
	_mk_label(_panel, "核心人设（言行 / 情绪）", Vector2(20, 46), Vector2(400, 22), 14, COL_DIM)
	var p_ids: Array = tbl.persona_cards().map(func(c): return String((c as Dictionary).get("id", "")))
	for i in p_ids.size():
		var pid: String = String(p_ids[i])
		var col := i % 3
		@warning_ignore("integer_division")
		var row := i / 3
		var b := _mk_button(_panel, persona_card_label(tbl, pid), Vector2(20 + col * 252, 72 + row * 50), Vector2(240, 42), 14)
		b.name = "PersonaCard_" + pid
		b.pressed.connect(click_persona.bind(pid))
		_persona_buttons[pid] = b

	# 人设卡描述（选中卡 identity，autowrap）
	_desc_label = _mk_label(_panel, "", Vector2(20, 178), Vector2(760, 34), 12, COL_DIM)
	_desc_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	# ---- 搭子形象（7 套一行）：纯外观槽，avatar 头像 + 职业名；battle sprite 待换 ----
	_mk_label(_panel, "搭子形象（纯外观 · 不绑数值）", Vector2(20, 222), Vector2(400, 22), 14, COL_DIM)
	var s_ids: Array = tbl.skin_ids()
	for i in s_ids.size():
		var sid: String = String(s_ids[i])
		var card := _mk_button(_panel, "", Vector2(20 + i * 108, 248), Vector2(100, 86), 12)
		card.name = "SkinCard_" + sid
		card.pressed.connect(click_skin.bind(sid))
		var av := TextureRect.new()
		av.name = "Avatar"
		av.texture = JintuArt.tex(String(tbl.skin(sid).get("avatar", "")))
		av.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		av.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		av.position = Vector2(22, 4)
		av.size = Vector2(56, 56)
		av.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(av)
		var lbl := _mk_label(card, skin_label(sid), Vector2(0, 62), Vector2(100, 20), 12, COL_TEXT)
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_skin_buttons[sid] = card

	# ---- 角色名（玩家自由命名；留空 → 人设卡 display_name）----
	_mk_label(_panel, "角色名", Vector2(20, 350), Vector2(90, 26), 14, COL_TEXT)
	_name_edit = LineEdit.new()
	_name_edit.name = "PartnerNameEdit"
	_name_edit.position = Vector2(110, 348)
	_name_edit.size = Vector2(400, 30)
	_name_edit.max_length = 12
	_name_edit.placeholder_text = "给搭子起个名字（可留空）"
	_name_edit.add_theme_font_override("font", FONT)
	_name_edit.add_theme_font_size_override("font_size", 14)
	_panel.add_child(_name_edit)
	if persona_state != null and persona_state.partner_name != "":
		_name_edit.text = persona_state.partner_name

	# ---- 诚实口径标注：言行通道 + 战斗 sprite 待换 ----
	_mk_label(_panel, PersonaState.CHANNEL_NOTE, Vector2(20, 392), Vector2(760, 20), 12, COL_DIM)
	_mk_label(_panel, "8 向桥接：player + 7 形象已接 8 向表（temp t086，真帧到后同名替换）；确认后 HUD/世界内同步", Vector2(20, 414), Vector2(760, 20), 12, COL_DIM)

	# ---- 确认进图 ----
	var confirm := _mk_button(_panel, "确认进图", Vector2(280, 456), Vector2(240, 46), 16)
	confirm.name = "ConfirmButton"
	confirm.add_theme_stylebox_override("normal", _kit_style("btn_primary_normal.png", KIT_BTN_PM, KIT_BTN_CM))
	confirm.add_theme_stylebox_override("hover", _kit_style("btn_primary_hover.png", KIT_BTN_PM, KIT_BTN_CM))
	confirm.add_theme_stylebox_override("pressed", _kit_style("btn_primary_pressed.png", KIT_BTN_PM, KIT_BTN_CM))
	confirm.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	confirm.pressed.connect(click_confirm)

func persona_card_label(tbl: GameTables, pid: String) -> String:
	var c := tbl.persona_card(pid)
	return String(c.get("display_name", pid)) if not c.is_empty() else pid

func skin_label(sid: String) -> String:
	return String(SKIN_LABELS.get(sid, sid))

## 选中态刷新：primary=选中 / secondary=未选；desc 同步选中人设 identity
func _refresh_selection() -> void:
	var tbl := GameTables.get_shared()
	for pid in _persona_buttons.keys():
		var b: Button = _persona_buttons[pid]
		if String(pid) == _pending_persona:
			b.add_theme_stylebox_override("normal", _kit_style("btn_primary_normal.png", KIT_BTN_PM, KIT_BTN_CM))
			b.add_theme_stylebox_override("hover", _kit_style("btn_primary_hover.png", KIT_BTN_PM, KIT_BTN_CM))
			b.add_theme_stylebox_override("pressed", _kit_style("btn_primary_pressed.png", KIT_BTN_PM, KIT_BTN_CM))
			b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
		else:
			b.add_theme_stylebox_override("normal", _kit_style("btn_secondary_normal.png", KIT_BTN_PM, KIT_BTN_CM))
			b.add_theme_stylebox_override("hover", _kit_style("btn_secondary_hover.png", KIT_BTN_PM, KIT_BTN_CM))
			b.add_theme_stylebox_override("pressed", _kit_style("btn_secondary_pressed.png", KIT_BTN_PM, KIT_BTN_CM))
			b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	for sid in _skin_buttons.keys():
		var c: Button = _skin_buttons[sid]
		if String(sid) == _pending_skin:
			c.add_theme_stylebox_override("normal", _kit_style("btn_primary_normal.png", KIT_BTN_PM, KIT_BTN_CM))
			c.add_theme_stylebox_override("hover", _kit_style("btn_primary_hover.png", KIT_BTN_PM, KIT_BTN_CM))
			c.add_theme_stylebox_override("pressed", _kit_style("btn_primary_pressed.png", KIT_BTN_PM, KIT_BTN_CM))
			c.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
		else:
			c.add_theme_stylebox_override("normal", _kit_style("btn_secondary_normal.png", KIT_BTN_PM, KIT_BTN_CM))
			c.add_theme_stylebox_override("hover", _kit_style("btn_secondary_hover.png", KIT_BTN_PM, KIT_BTN_CM))
			c.add_theme_stylebox_override("pressed", _kit_style("btn_secondary_pressed.png", KIT_BTN_PM, KIT_BTN_CM))
			c.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	if _desc_label != null:
		var c2 := tbl.persona_card(_pending_persona)
		if c2.is_empty():
			_desc_label.text = ""
		else:
			var ident := String(c2.get("identity", ""))
			var tend: Variant = c2.get("behavior_tendencies", [])
			var tend_s := "；倾向：" + "、".join(PackedStringArray(tend.map(func(x): return String(x)))) if typeof(tend) == TYPE_ARRAY and (tend as Array).size() > 0 else ""
			_desc_label.text = ident + tend_s
