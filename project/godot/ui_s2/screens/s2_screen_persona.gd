class_name S2ScreenPersona
extends S2UiPage
## 搭子设定 overlay：6 人设 3×2 网格、7 形象一行、预览、角色名、公平性口径、通道诚实标注；底部操作行固定可见。
## 未确认不落盘：选择只进 pending，confirm_selection 才写存档；保存后 emit saved。

var _sel_persona: String = ""
var _sel_skin: String = ""
var _name_edit: LineEdit
var _persona_cards_box: GridContainer
var _skin_cards_box: HBoxContainer
var _preview: TextureRect
var _preview_name: Label
var _preview_visual: Label
var _preview_persona: Label

func build() -> void:
	var state: Dictionary = shell.companion.get_state()
	_sel_persona = str(state.get("persona_id", shell.companion.default_persona()))
	_sel_skin = str(state.get("skin_id", shell.companion.default_skin()))

	var pg: Dictionary = tokens.theme_dict("pages.persona")
	var panel_w := int(pg.get("panel_w", 1180))
	var panel_h := int(pg.get("panel_h", 660))
	var vw := tokens.theme_int("pages.viewport.w", 1280)
	var vh := tokens.theme_int("pages.viewport.h", 720)

	var dim := ColorRect.new()
	dim.color = tokens.col("bg")
	dim.modulate.a = 0.7
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)

	var panel := kit.panel("panel")
	panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	panel.custom_minimum_size = Vector2(panel_w, panel_h)
	panel.position = Vector2((vw - panel_w) / 2.0, (vh - panel_h) / 2.0)

	var root := VBoxContainer.new()
	root.set("spacing", tokens.space("sm"))
	root.add_child(kit.heading(tokens.txt("persona.title"), "h1"))

	var scroll := kit.scroll()
	var vb := VBoxContainer.new()
	vb.set("spacing", tokens.space("sm"))

	# 核心人设 3 列 × 2 行
	vb.add_child(kit.section_strip(tokens.txt("persona.persona_group")))
	_persona_cards_box = GridContainer.new()
	_persona_cards_box.columns = int(pg.get("persona_cols", 3))
	_persona_cards_box.set("spacing", tokens.space("sm"))
	var pcw := int(pg.get("persona_card_w", 176))
	var pch := int(pg.get("persona_card_h", 104))
	for c in shell.companion.cards():
		var pid := str(c.get("id", ""))
		var card := kit.select_card(str(c.get("display_name", "")), str(c.get("identity", "")), pid == _sel_persona)
		card.custom_minimum_size = Vector2(pcw, pch)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.gui_input.connect(func(ev: InputEvent):
			# 只认鼠标左键按下：滚轮/右键划过卡片不得改选择（真实滚轮验收抓到的缺陷）。
			if ev is InputEventMouseButton and ev.pressed and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
				_sel_persona = pid
				_rebuild_persona_highlight()
				_refresh_preview()
		)
		_persona_cards_box.add_child(card)
	vb.add_child(_persona_cards_box)

	# 形象一行
	vb.add_child(kit.section_strip(tokens.txt("persona.skin_group")))
	_skin_cards_box = HBoxContainer.new()
	_skin_cards_box.set("spacing", tokens.space("sm"))
	var scw := int(pg.get("skin_card_w", 150))
	for s in shell.companion.skins():
		var sid := str(s["id"])
		var av: Texture2D = null
		var av_path := str(s.get("avatar", ""))
		if av_path != "" and ResourceLoader.exists(av_path):
			av = load(av_path) as Texture2D
		var card := kit.select_card(str(s["label"]), str(s["visual"]), sid == _sel_skin, av)
		card.custom_minimum_size = Vector2(scw, pch)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.gui_input.connect(func(ev: InputEvent):
			# 只认鼠标左键按下：滚轮滚过形象卡不得改选择（真实滚轮验收抓到的缺陷）。
			if ev is InputEventMouseButton and ev.pressed and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
				_sel_skin = sid
				_rebuild_skin_highlight()
				_refresh_preview()
		)
		_skin_cards_box.add_child(card)
	vb.add_child(_skin_cards_box)

	# 预览：全身立绘（front）按剩余空间给高，完整不裁
	vb.add_child(kit.section_strip(tokens.txt("persona.preview")))
	var preview_row := HBoxContainer.new()
	preview_row.set("spacing", tokens.space("md"))
	var ph := int(pg.get("preview_h", 200))
	_preview = TextureRect.new()
	_preview.custom_minimum_size = Vector2(ph * 0.36, ph)
	_preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	preview_row.add_child(_preview)
	var pv := VBoxContainer.new()
	pv.set("spacing", tokens.space("xs"))
	_preview_name = kit.label("", "h3", "text_title")
	_preview_visual = kit.label("", "small", "text_dim")
	_preview_persona = kit.label("", "small", "text_dim")
	pv.add_child(_preview_name)
	pv.add_child(_preview_visual)
	pv.add_child(_preview_persona)
	preview_row.add_child(pv)
	vb.add_child(preview_row)

	var name_row := HBoxContainer.new()
	name_row.set("spacing", tokens.space("sm"))
	name_row.add_child(kit.label(tokens.txt("persona.partner_name"), "body", "text"))
	_name_edit = kit.line_edit(tokens.txt("persona.name_placeholder"), false)
	var name_max := tokens.app_int("companion.name_max", 8)
	_name_edit.max_length = name_max
	name_row.add_child(_name_edit)
	vb.add_child(name_row)

	vb.add_child(kit.label(tokens.txt("persona.fairness_body"), "small", "text_dim"))
	vb.add_child(kit.label(tokens.txt("persona.channel_note"), "tiny", "warn"))

	scroll.add_child(vb)
	root.add_child(scroll)

	# 底部固定操作行
	var btn_row := HBoxContainer.new()
	btn_row.set("spacing", tokens.space("sm"))
	var confirm := kit.button(tokens.txt("common.confirm"), "primary")
	confirm.pressed.connect(_on_confirm)
	btn_row.add_child(confirm)
	var back := kit.button(tokens.txt("common.back"), "secondary")
	back.pressed.connect(func(): shell.close_page())
	btn_row.add_child(back)
	root.add_child(btn_row)

	panel.add_child(root)
	add_child(panel)
	_refresh_preview()

func _apply_slot(card: PanelContainer, selected: bool) -> void:
	var sb: StyleBox = kit._style("slot_selected" if selected else "slot", tokens.col("panel"), tokens.col("brass"))
	if sb != null:
		sb.set_content_margin_all(10.0)
	card.add_theme_stylebox_override("panel", sb)

func _rebuild_persona_highlight() -> void:
	for i in range(_persona_cards_box.get_child_count()):
		var card := _persona_cards_box.get_child(i) as PanelContainer
		var c: Dictionary = shell.companion.cards()[i]
		var pid := str(c.get("id", ""))
		_apply_slot(card, pid == _sel_persona)

func _rebuild_skin_highlight() -> void:
	for i in range(_skin_cards_box.get_child_count()):
		var card := _skin_cards_box.get_child(i) as PanelContainer
		var s: Dictionary = shell.companion.skins()[i]
		var sid := str(s["id"])
		_apply_slot(card, sid == _sel_skin)

func _refresh_preview() -> void:
	var skin: Dictionary = {}
	for s in shell.companion.skins():
		if str(s["id"]) == _sel_skin:
			skin = s
	if not skin.is_empty():
		var front := str(skin.get("front", ""))
		if front != "" and ResourceLoader.exists(front):
			_preview.texture = load(front) as Texture2D
		_preview_name.text = str(skin.get("label", ""))
		_preview_visual.text = str(skin.get("visual", ""))
	var persona: Dictionary = {}
	for c in shell.companion.cards():
		if str(c.get("id", "")) == _sel_persona:
			persona = c
	if not persona.is_empty():
		_preview_persona.text = str(persona.get("display_name", "")) + "：" + str(persona.get("identity", ""))

func _on_confirm() -> void:
	shell.companion.set_persona(_sel_persona)
	shell.companion.set_skin(_sel_skin)
	shell.companion.set_partner_name(_name_edit.text.strip_edges())
	var state: Dictionary = shell.companion.confirm_selection()
	shell.persona_saved.emit(state)
	shell.toast(tokens.txt("persona.saved_toast"))
	shell.close_page()
