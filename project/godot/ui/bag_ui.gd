class_name BagUI
extends CanvasLayer
## S0 WP9 批 1 · B 界面（背包 / 制作）—— S0-04 捡与收
## 口径（开工令 §批 1 5）：
##  - B 开/关（界面开关，不改 D2 键位）；右键 / Esc 关闭（由 InputMapLayer 路由）；界面内左键 = 使用/选中：
##    可食用物（consumable）→ 吃（走 InputMapLayer._start_eat → GameTables.eat_food）；其余 → 选中对应快捷栏槽。
##  - 整理入口 = 界面内 [整理] 按钮（带键位提示；不新增键）→ world.bag_model.sort()（工具/建筑优先占快捷栏，其余按获取时间序填背包）。
##  - 只读展示 BagModel.layout()（8 快捷格 + 12 背包格）；操作全部经 InputMapLayer → 统一 bag 入口。

signal slot_clicked(key: String, area: String, index: int)
signal sort_requested
## 右键关闭请求（界面开着时任意位置右键 → 由 InputMapLayer._on_cancel 统一处理：close + last_command）
signal close_requested
## WP9 批 2 · S0-05：点配方按钮 → 合成（CraftingModel.start）
signal craft_requested(recipe_id: String)

const FONT := preload("res://assets/fonts/LXGWWenKai-Regular.ttf")
const PANEL_RECT := Rect2(250.0, 108.0, 780.0, 492.0)
const COL_BG := Color(0.075, 0.065, 0.075, 0.94)
const COL_BORDER := Color(0.62, 0.48, 0.30, 0.95)
const COL_TEXT := Color(0.93, 0.88, 0.78, 1.0)
const COL_DIM := Color(0.62, 0.58, 0.55, 1.0)
const COL_ACCENT := Color(0.95, 0.76, 0.42, 1.0)
## A-074 S1 HUD 9-slice Kit v1（res://assets/jintu/ui/）；边距取自 kit_manifest.json
const UI_KIT := "res://assets/jintu/ui/"
const KIT_PANEL_PM := {"left": 18, "top": 18, "right": 18, "bottom": 18}
const KIT_PANEL_CM := [16, 14, 16, 14]
const KIT_SLOT_PM := {"left": 14, "top": 12, "right": 14, "bottom": 12}
const KIT_SLOT_CM := [10, 8, 10, 8]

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

var _root_ctrl: Control = null
var _panel: Panel = null
var _title: Label = null
var _hint: Label = null
var _detail: Label = null
var _toast: Label = null
var _sort_btn: Button = null
var _hot_btns: Array = []
var _bag_btns: Array = []
var _model: BagModel = null
var _crafting: CraftingModel = null
var _craft_btns: Array = []
var _craft_status: Label = null
var _open: bool = false
var _detail_key: String = "berry"
var _built: bool = false
## S1-D · S1-03：关键词搜索（名称/拼音首字母，`_crafting.search`）/ 追踪区（缺料「还差 X」）+ 最近 5 条 / 未解锁灰显可点看前置
var _search_edit: LineEdit = null
var _search_q: String = ""
var _track_label: Label = null
var _craft_visible_ids: Array = []
var _track_btn: Button = null
var _track_target: String = ""

func _ready() -> void:
	layer = 6
	_ensure_built()
	visible = false

## 界面开着时：右键（面板内、按钮上、面板外都算）→ 请求关闭（_input 先于 GUI/_unhandled_input，避免被 Panel/Button 吃掉）
func _input(event: InputEvent) -> void:
	if not _open:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_RIGHT:
			get_viewport().set_input_as_handled()
			close_requested.emit()

func _ensure_built() -> void:
	if _built:
		return
	_built = true
	_root_ctrl = Control.new()
	_root_ctrl.name = "BagRoot"
	_root_ctrl.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root_ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root_ctrl)
	_panel = Panel.new()
	_panel.name = "BagPanel"
	_panel.position = PANEL_RECT.position
	_panel.size = PANEL_RECT.size
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_panel.add_theme_stylebox_override("panel", _kit_style("panel.png", KIT_PANEL_PM, KIT_PANEL_CM))
	_root_ctrl.add_child(_panel)
	_title = _mk_label(_panel, "背包 / 制作　[B 开/关]", Vector2(24, 12), Vector2(700, 26), 19, COL_TEXT)
	_hint = _mk_label(_panel, "界面内左键 = 使用 / 选中　｜　右键 / Esc = 关闭　｜　整理 = 点 [整理] 按钮　｜　B = 开 / 关", Vector2(24, 40), Vector2(730, 20), 13, COL_DIM)
	_mk_label(_panel, "快捷栏（8 格 · 数字 1–8 直选）", Vector2(24, 68), Vector2(400, 22), 15, COL_ACCENT)
	for i in 8:
		var b := _mk_btn(_panel, Vector2(24.0 + i * 93.0, 92.0), Vector2(86.0, 42.0))
		b.pressed.connect(_on_hot_pressed.bind(i))
		_hot_btns.append(b)
	_mk_label(_panel, "背包（12 格 · 同类自动堆叠 ≤ 单格上限，满格开新格）", Vector2(24, 142), Vector2(520, 22), 15, COL_ACCENT)
	for i in 12:
		var col := i % 6
		var row := i / 6
		var bb := _mk_btn(_panel, Vector2(24.0 + col * 93.0, 168.0 + row * 48.0), Vector2(86.0, 42.0))
		bb.pressed.connect(_on_bag_pressed.bind(i))
		_bag_btns.append(bb)
	_detail = _mk_label(_panel, "", Vector2(24, 272), Vector2(730, 24), 16, COL_TEXT)
	_sort_btn = _mk_btn(_panel, Vector2(24, 304), Vector2(220, 36))
	_sort_btn.text = "整理（一键归置）"
	_sort_btn.add_theme_font_size_override("font_size", 15)
	_sort_btn.pressed.connect(_on_sort_pressed)
	_mk_label(_panel, "整理规则：工具 / 建筑优先占快捷栏（火把 / 营火），其余按获取时间序填背包；同类堆叠合并；0 误丢。", Vector2(256, 312), Vector2(510, 22), 13, COL_DIM)
	_toast = _mk_label(_panel, "", Vector2(24, 348), Vector2(730, 22), 14, COL_ACCENT)
	_mk_label(_panel, "制作（合成）　能做的置顶", Vector2(24, 386), Vector2(300, 22), 15, COL_ACCENT)
	# S1-D：8 个合成槽（2 列 × 4 行；S1 全表 25 条 → 搜索/追踪过滤后列出）；未解锁灰显但可点看前置
	for i in 8:
		var ccol := i % 2
		var crow := i / 2
		var cb := _mk_btn(_panel, Vector2(24.0 + ccol * 238.0, 412.0 + crow * 30.0), Vector2(230.0, 28.0))
		cb.add_theme_font_size_override("font_size", 13)
		cb.pressed.connect(_on_craft_pressed.bind(i))
		_craft_btns.append(cb)
	_craft_status = _mk_label(_panel, "", Vector2(500, 412), Vector2(262, 44), 13, COL_TEXT)
	_craft_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_search_edit = LineEdit.new()
	_search_edit.position = Vector2(520, 384)
	_search_edit.size = Vector2(236, 26)
	_search_edit.placeholder_text = "搜索配方（名称 / 拼音首字母）"
	_search_edit.add_theme_font_override("font", FONT)
	_search_edit.add_theme_font_size_override("font_size", 13)
	_search_edit.text_changed.connect(_on_search_changed)
	_search_edit.mouse_filter = Control.MOUSE_FILTER_STOP
	_panel.add_child(_search_edit)
	_track_btn = _mk_btn(_panel, Vector2(520, 460), Vector2(112, 26))
	_track_btn.text = "一键加入追踪"
	_track_btn.add_theme_font_size_override("font_size", 12)
	_track_btn.pressed.connect(_on_track_pressed)
	_track_label = _mk_label(_panel, "", Vector2(636, 458), Vector2(128, 120), 12, COL_ACCENT)
	_track_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

func _mk_label(parent: Node, txt: String, pos: Vector2, sz: Vector2, fs: int, col: Color) -> Label:
	var l := Label.new()
	l.text = txt
	l.position = pos
	l.size = sz
	l.add_theme_font_override("font", FONT)
	l.add_theme_font_size_override("font_size", fs)
	l.add_theme_color_override("font_color", col)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l

func _mk_btn(parent: Node, pos: Vector2, sz: Vector2) -> Button:
	var b := Button.new()
	b.position = pos
	b.size = sz
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_override("font", FONT)
	b.add_theme_font_size_override("font_size", 13)
	b.add_theme_color_override("font_color", COL_TEXT)
	b.add_theme_color_override("font_pressed_color", COL_ACCENT)
	b.add_theme_color_override("font_hover_color", COL_ACCENT)
	b.add_theme_stylebox_override("normal", _kit_style("slot_normal.png", KIT_SLOT_PM, KIT_SLOT_CM))
	b.add_theme_stylebox_override("hover", _kit_style("slot_hover.png", KIT_SLOT_PM, KIT_SLOT_CM))
	b.add_theme_stylebox_override("pressed", _kit_style("slot_selected.png", KIT_SLOT_PM, KIT_SLOT_CM))
	parent.add_child(b)
	return b

func configure(model: BagModel, crafting: CraftingModel = null) -> void:
	_ensure_built()
	_model = model
	_crafting = crafting
	refresh()

func is_open() -> bool:
	return _open

func open() -> void:
	_ensure_built()
	_open = true
	visible = true
	refresh()

func close() -> void:
	_open = false
	visible = false

func toggle() -> void:
	if _open:
		close()
	else:
		open()

func set_toast(t: String) -> void:
	_toast.text = t

func set_detail(key: String) -> void:
	_detail_key = key
	refresh()

func _item_desc(key: String) -> String:
	if _model == null or key == "":
		return ""
	var it: Dictionary = _model._item(key)
	return String(it.get("desc", ""))

func refresh() -> void:
	if not _built or _model == null:
		return
	var lay: Dictionary = _model.layout()
	var hot: Array = lay["hotbar"]
	for i in _hot_btns.size():
		var s: Dictionary = hot[i]
		var b: Button = _hot_btns[i]
		if bool(s.get("empty", true)):
			b.text = "%d %s" % [i + 1, String(s.get("name", "")) if String(s.get("key", "")) != "" else "空"]
		else:
			b.text = "%d %s ×%d" % [i + 1, String(s["name"]), int(s["count"])]
	var bag: Array = lay["bag"]
	for i in _bag_btns.size():
		var s2: Dictionary = bag[i]
		var b2: Button = _bag_btns[i]
		if bool(s2.get("empty", true)):
			b2.text = "—"
		else:
			b2.text = "%s ×%d" % [String(s2["name"]), int(s2["count"])]
	var nm := ResourceNames.display(_detail_key)
	var desc := _item_desc(_detail_key)
	_detail.text = ("%s：%s" % [nm, desc]) if desc != "" else nm
	_title.text = "背包 / 制作　[B 开/关]　%d/%d 格" % [int(_model.slots_used()), int(_model.capacity())]
	refresh_craft()

## 名称显示：S1 新物品优先 s1_item_name，再 ResourceNames（S1 表未载入时同旧行为）
func _disp_name(key: String) -> String:
	var n: String = GameTables.get_shared().s1_item_name(key)
	if n != "":
		return n
	return ResourceNames.display(key)

## S1-D 搜索：输入即过滤（q 为空 → 全表；S0 未启用 s1 → 原 2 条）
func _on_search_changed(q: String) -> void:
	_search_q = q
	refresh_craft()

func set_search(q: String) -> Array:
	_search_q = q
	if _search_edit != null and _search_edit.text != q:
		_search_edit.text = q
	refresh_craft()
	return _craft_visible_ids.duplicate()

func get_search_q() -> String:
	return _search_q

## 当前显示列表：搜索非空且 S1 生效 → 按 search(q) 顺序；否则 ordered()
func _craft_list() -> Array:
	if _crafting == null:
		return []
	var ord: Array = _crafting.ordered()
	var q := _search_q.strip_edges()
	if q != "" and bool(_crafting.s1_enabled):
		var ids: Array = _crafting.search(q)
		var out: Array = []
		for rid in ids:
			for e in ord:
				if String((e as Dictionary).get("id", "")) == String(rid):
					out.append(e)
					break
		return out
	return ord

func _on_track_pressed() -> void:
	if _crafting == null or _track_target == "":
		return
	var r: Dictionary = _crafting.track_missing(_track_target)
	set_toast(String(r.get("hint", "")) if bool(r.get("ok", false)) else ("追踪失败：%s" % String(r.get("reason", ""))))
	refresh_craft()

## S1-03 追踪区：追踪中（≤5）逐条「名：还差 X / 现在能做」+ 最近 5 条
func _refresh_track_label() -> void:
	if _track_label == null or _crafting == null:
		return
	var lines: Array = []
	var tids: Array = _crafting.tracked_ids()
	if not tids.is_empty():
		lines.append("追踪中 %d/%d：" % [tids.size(), _crafting.track_cap()])
		for rid in tids:
			var mt: String = _crafting.missing_text(String(rid))
			lines.append("· %s：%s" % [_disp_name(String(rid)), mt if mt != "" else "材料齐"])
	var rc: Array = _crafting.recent
	if not rc.is_empty():
		var rn: Array = []
		for rid in rc:
			rn.append(_disp_name(String(rid)))
		lines.append("最近：" + " / ".join(rn))
	_track_label.text = "\n".join(lines)

## S1-D 制作区：能做的置顶（label =「火把（现在能做）」）；缺料「火把：还差 2 焦壳」；未解锁灰显（可点看前置）；合成中显示进度
func refresh_craft() -> void:
	if _crafting == null:
		return
	var ord: Array = _craft_list()
	_craft_visible_ids = []
	for i in _craft_btns.size():
		var b: Button = _craft_btns[i]
		if i < ord.size():
			b.visible = true
			var e: Dictionary = ord[i]
			_craft_visible_ids.append(String(e.get("id", "")))
			var t := String(e.get("label", ""))
			if b.text != t:
				b.text = t
			var locked := bool(e.get("locked", false))
			# 未解锁：灰显但仍可点（点 → craft_requested → start 返回 需工作台/需营火 → 反馈看前置）
			b.add_theme_color_override("font_color", COL_DIM if locked else COL_TEXT)
			var ing_txt := ""
			for ing in e.get("ingredients", []):
				if ing_txt != "":
					ing_txt += " + "
				ing_txt += "%s×%d" % [_disp_name(String((ing as Dictionary)["key"])), int((ing as Dictionary)["need"])]
			b.tooltip_text = ing_txt + ("（前置：%s）" % String(e.get("lock_text", "")) if locked else "")
		else:
			b.visible = false
		# 搜索非空但无命中 → 全部隐藏并提示
	if _craft_status != null:
		var st := ""
		if _crafting.is_crafting():
			var j: Dictionary = _crafting.job
			st = "合成中：%s  %d%%" % [_disp_name(String(j.get("out", ""))), int(round(_crafting.craft_progress() * 100.0))]
		elif _search_q.strip_edges() != "" and _craft_visible_ids.is_empty():
			st = "没有匹配「%s」的配方" % _search_q.strip_edges()
		elif not _crafting.craft_log.is_empty():
			var last: Dictionary = _crafting.craft_log[_crafting.craft_log.size() - 1]
			st = String(last.get("text", ""))
		if _craft_status.text != st:
			_craft_status.text = st
	_refresh_track_label()

func _process(_delta: float) -> void:
	if _open and _crafting != null and _crafting.is_crafting():
		refresh_craft()

func _on_craft_pressed(i: int) -> void:
	if _crafting == null:
		return
	var ord: Array = _crafting.ordered()
	if i < 0 or i >= ord.size():
		return
	craft_requested.emit(String((ord[i] as Dictionary).get("id", "")))

func _press(area: String, idx: int) -> void:
	if _model == null:
		return
	var lay: Dictionary = _model.layout()
	var s: Dictionary = lay["hotbar"][idx] if area == "hot" else lay["bag"][idx]
	var key := String(s.get("key", ""))
	if key == "" or int(s.get("count", 0)) <= 0:
		return
	_detail_key = key
	refresh()
	slot_clicked.emit(key, area, idx)

func _on_hot_pressed(i: int) -> void:
	_press("hot", i)

func _on_bag_pressed(i: int) -> void:
	_press("bag", i)

func _on_sort_pressed() -> void:
	sort_requested.emit()

## 测试 / 证据用
func get_state() -> Dictionary:
	var lay: Dictionary = _model.layout() if _model != null else {}
	return {"open": _open, "visible": visible, "detail_text": _detail.text if _detail != null else "", "toast": _toast.text if _toast != null else "",
		"hotbar_texts": _hot_btns.map(func(b): return b.text), "bag_texts": _bag_btns.map(func(b): return b.text), "layout": lay,
		"hint": _hint.text if _hint != null else "", "title": _title.text if _title != null else "",
		"craft_texts": _craft_btns.map(func(b): return b.text if b.visible else ""), "craft_status": _craft_status.text if _craft_status != null else ""}