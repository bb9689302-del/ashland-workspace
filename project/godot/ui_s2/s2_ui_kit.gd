class_name S2UiKit
extends RefCounted
## S2.1 全新 UI · 组件工厂。按 token + assets/ui_s2 9-slice 出控件；缺贴图回退 StyleBoxFlat，不炸。
## 按钮 hover 微放大/提亮、press 下沉；全部颜色/字号/尺寸取自 tokens，不写死。

var tokens: S2UiTokens

func _init(t: S2UiTokens) -> void:
	tokens = t

func _font(role: String) -> Font:
	var p := str(tokens.theme_raw("fonts.title"))
	if p != "" and ResourceLoader.exists(p):
		return load(p) as Font
	return ThemeDB.fallback_font

func _flat(bg: Color, border: Color, b_w: int, r: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(b_w)
	sb.set_corner_radius_all(r)
	return sb

func _style(name: String, fallback_bg: Color, fallback_border: Color) -> StyleBox:
	var tex := tokens.tex(name)
	if tex != null:
		var sb := StyleBoxTexture.new()
		sb.texture = tex
		var m := tokens.tex_margin(name)
		sb.set_texture_margin_all(m)
		return sb
	return _flat(fallback_bg, fallback_border, 1, tokens.radius("md"))

func panel(kind: String = "panel") -> PanelContainer:
	var p := PanelContainer.new()
	var bg := tokens.col("panel")
	var border := tokens.col("border")
	var tex_key := "panel_frame"
	match kind:
		"slot", "slot_selected":
			tex_key = kind
		"inset":
			tex_key = "panel_inset"
	p.add_theme_stylebox_override("panel", _style(tex_key, bg, border))
	var sb := p.get_theme_stylebox("panel")
	if sb != null:
		sb.set_content_margin_all(10.0)
	return p

func inset() -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _style("panel_inset", tokens.col("inset"), tokens.col("border")))
	return p

func heading(text: String, role: String = "h2") -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", _font(role))
	l.add_theme_font_size_override("font_size", tokens.fs(role))
	l.add_theme_color_override("font_color", tokens.col("text_title"))
	return l

func label(text: String, role: String = "body", color_key: String = "text") -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", tokens.fs(role))
	l.add_theme_color_override("font_color", tokens.col(color_key))
	return l

func _button_feedback(btn: Button, variant: String) -> void:
	var dur := tokens.dur("fast")
	btn.mouse_entered.connect(func():
		var t := btn.create_tween()
		t.tween_property(btn, "scale", Vector2(1.04, 1.04), dur)
	)
	btn.mouse_exited.connect(func():
		var t := btn.create_tween()
		t.tween_property(btn, "scale", Vector2.ONE, dur)
	)
	btn.button_down.connect(func():
		var t := btn.create_tween()
		t.tween_property(btn, "position:y", btn.position.y + 2.0, dur)
	)

func button(text: String, variant: String = "primary", size: String = "md") -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, tokens.size("button_h") if size == "md" else tokens.size("button_h_sm"))
	var normal := "btn_primary_normal"
	match variant:
		"secondary": normal = "btn_secondary_normal"
		"danger": normal = "btn_danger_normal"
	b.add_theme_stylebox_override("normal", _style(normal, tokens.col("panel"), tokens.col("border")))
	b.add_theme_color_override("font_color", tokens.col("text"))
	_button_feedback(b, variant)
	return b

func icon_button(text: String, tip: String) -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip
	b.custom_minimum_size = Vector2(28, 28)
	b.add_theme_stylebox_override("normal", _style("panel_inset", tokens.col("panel_alt"), tokens.col("border")))
	b.add_theme_color_override("font_color", tokens.col("sec"))
	return b

func chip(text: String, variant: String = "neutral") -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _style("chip", tokens.col("panel_alt"), tokens.col("brass")))
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", tokens.fs("tiny"))
	p.add_child(l)
	return p

func tabs(items: Array) -> TabBar:
	var t := TabBar.new()
	for it in items:
		t.add_tab(str(it))
	return t

func line_edit(placeholder: String, secret: bool = false) -> LineEdit:
	var e := LineEdit.new()
	e.placeholder_text = placeholder
	e.secret = secret
	e.custom_minimum_size = Vector2(0, tokens.size("field_h"))
	return e

func option() -> OptionButton:
	return OptionButton.new()

func slider(min: float, max: float, step: float, is_int: bool) -> HSlider:
	var s := HSlider.new()
	s.min_value = min
	s.max_value = max
	s.step = step
	var sw := tokens.theme_int("pages.tuning.slider_w", 150)
	s.custom_minimum_size = Vector2(sw, 24)
	var track := _style("panel_inset", tokens.col("inset"), tokens.col("border"))
	var grabber := _flat(tokens.col("brass"), tokens.col("brass"), 1, tokens.radius("sm"))
	s.add_theme_stylebox_override("slider", track)
	s.add_theme_stylebox_override("grabber", grabber)
	s.add_theme_stylebox_override("grabber_highlight", grabber)
	s.add_theme_stylebox_override("grabber_pressed", grabber)
	s.add_theme_constant_override("grabber_width", 16)
	return s

func toggle(text: String) -> CheckBox:
	var c := CheckBox.new()
	c.text = text
	return c

func section_strip(text: String) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _style("header_strip", tokens.col("panel_alt"), tokens.col("brass")))
	p.add_child(heading(text, "h3"))
	return p

func divider() -> HSeparator:
	return HSeparator.new()

func scroll() -> ScrollContainer:
	var s := ScrollContainer.new()
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return s

func spacer(h: int) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c

## 只读展示区块的整棵子树设为不参与命中（子控件仍照常渲染）；BaseButton 一律保留可点，不向下穿透。
static func click_through(node: Control) -> void:
	if not (node is BaseButton):
		node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for ch in node.get_children():
		if ch is Control:
			click_through(ch as Control)

func fab(tex_name: String) -> Button:
	var sz := tokens.size("fab")
	var b := Button.new()
	b.custom_minimum_size = Vector2(sz, sz)
	b.size = Vector2(sz, sz)
	b.clip_contents = true
	var tr := TextureRect.new()
	tr.set_anchors_preset(Control.PRESET_FULL_RECT)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	var tex := tokens.tex(tex_name)
	if tex != null:
		tr.texture = tex
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(tr)
	return b

# ---- 四值彩条（玩家/搭子同款同色表）----
class S2StatBar:
	extends HBoxContainer
	var kit: S2UiKit
	var key: String
	var bar_w: int
	var bar_h: int
	var track: ColorRect
	var fill: ColorRect
	var label: Label
	var value: Label
	var value_max: float = 100.0
	var cur: float = 0.0

	func _init(k: S2UiKit, p_key: String, p_label: String, p_w: int, p_h: int) -> void:
		kit = k
		key = p_key
		bar_w = p_w
		bar_h = p_h
		set("spacing", kit.tokens.space("sm"))
		label = kit.label(p_label, "small", "text_dim")
		label.custom_minimum_size = Vector2(64, 0)
		add_child(label)
		var track_box := Control.new()
		track_box.custom_minimum_size = Vector2(bar_w, bar_h)
		track_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		track = ColorRect.new()
		track.color = kit.tokens.col("inset")
		track.anchor_right = 1.0
		track.anchor_bottom = 1.0
		track.mouse_filter = Control.MOUSE_FILTER_IGNORE
		track_box.add_child(track)
		fill = ColorRect.new()
		var ck: String = str(kit.tokens.theme_raw("stats.color." + key))
		fill.color = kit.tokens.col(ck)
		fill.anchor_bottom = 1.0
		fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
		track_box.add_child(fill)
		add_child(track_box)
		value = kit.label("0/100", "num", "text")
		value.custom_minimum_size = Vector2(52, 0)
		add_child(value)

	func set_value(v: float, vmax: float) -> void:
		value_max = vmax
		cur = v
		var f := clampf(v / maxf(vmax, 1.0), 0.0, 1.0)
		# fill 的 anchor_bottom=1、左右 anchor 相等：宽度只能改 offset_right，直接写 size 会被 anchors 回退并告警。
		fill.offset_right = bar_w * f
		var shown = int(round(v)) if vmax > 10.0 else v
		value.text = str(shown) + "/" + str(int(round(vmax)))

	func current_value() -> float:
		return cur

func stat_bar(key: String, value: float, label_text: String = "", vmax: float = 100.0) -> S2StatBar:
	var st: Dictionary = tokens.theme_dict("stats")
	var w := int(st.get("bar_w", 200))
	var h := int(st.get("bar_h", 14))
	var bar := S2StatBar.new(self, key, label_text, w, h)
	bar.set_value(value, vmax)
	return bar

func select_card(title: String, sub: String, selected: bool, avatar: Texture2D = null) -> PanelContainer:
	var p := panel("slot_selected" if selected else "slot")
	var inner := VBoxContainer.new()
	inner.set("spacing", tokens.space("xs"))
	inner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var head := HBoxContainer.new()
	head.set("spacing", tokens.space("sm"))
	head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if avatar != null:
		var av := TextureRect.new()
		av.custom_minimum_size = Vector2(44, 44)
		av.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		av.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		av.texture = avatar
		head.add_child(av)
	var text_col := VBoxContainer.new()
	text_col.set("spacing", tokens.space("xs"))
	text_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var tl := heading(title, "h3")
	tl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sl := label(sub, "small", "text_dim")
	sl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_col.add_child(tl)
	text_col.add_child(sl)
	head.add_child(text_col)
	inner.add_child(head)
	p.add_child(inner)
	return p

func toast(text: String) -> PanelContainer:
	var p := panel("panel")
	p.add_child(label(text, "body", "text"))
	return p
