class_name S2ScreenTitle
extends S2UiPage
## 标题页：左侧一列托底面板（徽标+标题+副标题+版本 chip+四按钮），世界占位标记在标题页隐藏。

func build() -> void:
	var pg: Dictionary = tokens.theme_dict("pages.title")
	var col_x := int(pg.get("col_x", 96))
	var panel_w := int(pg.get("panel_w", 360))
	var btn_w := int(pg.get("button_w", 360))
	var emblem := int(pg.get("emblem", 120))
	var gap_y := tokens.space("lg")

	var back := kit.panel("panel")
	back.set_anchors_preset(Control.PRESET_FULL_RECT)
	var vw := tokens.theme_int("pages.viewport.w", 1280)
	back.offset_left = 0
	back.offset_right = -(vw - col_x - panel_w - tokens.space("lg"))
	back.modulate.a = 0.92

	var root := VBoxContainer.new()
	root.position = Vector2(col_x, int(pg.get("title_top", 110)))
	root.custom_minimum_size = Vector2(panel_w, 0)
	root.set("spacing", gap_y)
	root.alignment = BoxContainer.ALIGNMENT_BEGIN

	var emblem_box := TextureRect.new()
	emblem_box.custom_minimum_size = Vector2(emblem, emblem)
	emblem_box.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	var tex := tokens.tex("emblem")
	if tex != null:
		emblem_box.texture = tex
	root.add_child(emblem_box)

	var title := kit.heading(tokens.txt("title.title"), "display")
	title.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
	title.add_theme_constant_override("shadow_offset_x", 2)
	title.add_theme_constant_override("shadow_offset_y", 2)
	root.add_child(title)
	root.add_child(kit.label(tokens.txt("title.subtitle"), "body", "text_dim"))
	root.add_child(kit.chip(tokens.txt("title.version_chip"), "neutral"))
	root.add_child(kit.spacer(gap_y))

	var enter := kit.button(tokens.txt("title.btn_enter"), "primary")
	enter.custom_minimum_size = Vector2(btn_w, tokens.size("button_h"))
	enter.pressed.connect(func(): shell.begin_game())
	root.add_child(enter)

	var persona := kit.button(tokens.txt("title.btn_persona"), "secondary")
	persona.custom_minimum_size = Vector2(btn_w, tokens.size("button_h"))
	persona.pressed.connect(func(): shell.open_page("persona"))
	root.add_child(persona)

	var api := kit.button(tokens.txt("title.btn_api"), "secondary")
	api.custom_minimum_size = Vector2(btn_w, tokens.size("button_h"))
	api.pressed.connect(func(): shell.open_page("api"))
	root.add_child(api)

	var quit := kit.button(tokens.txt("title.btn_quit"), "danger")
	quit.custom_minimum_size = Vector2(btn_w, tokens.size("button_h"))
	quit.pressed.connect(func(): get_tree().quit())
	root.add_child(quit)

	back.add_child(root)
	add_child(back)
