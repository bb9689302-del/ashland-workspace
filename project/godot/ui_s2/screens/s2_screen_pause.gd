class_name S2ScreenPause
extends S2UiPage
## 暂停菜单 overlay：继续 / 搭子设定 / API 配置 / 返回主菜单 / 退出。

func build() -> void:
	var dim := ColorRect.new()
	dim.color = tokens.col("bg")
	dim.modulate.a = 0.7
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)

	var pg: Dictionary = tokens.theme_dict("pages.pause")
	var panel_w := int(pg.get("panel_w", 340))
	var panel_h := int(pg.get("panel_h", 300))
	var menu_gap := int(pg.get("menu_gap", 10))
	var vw := tokens.theme_int("pages.viewport.w", 1280)
	var vh := tokens.theme_int("pages.viewport.h", 720)

	var panel := kit.panel("panel")
	panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	panel.custom_minimum_size = Vector2(panel_w, panel_h)
	panel.position = Vector2((vw - panel_w) / 2.0, (vh - panel_h) / 2.0)
	var vb := VBoxContainer.new()
	vb.set("spacing", menu_gap)
	vb.add_child(kit.heading(tokens.txt("pause.title"), "h1"))
	vb.add_child(kit.spacer(menu_gap))

	var resume := kit.button(tokens.txt("pause.continue"), "primary")
	resume.pressed.connect(func(): shell.close_page())
	vb.add_child(resume)

	var persona := kit.button(tokens.txt("pause.persona"), "secondary")
	persona.pressed.connect(func(): shell.open_page("persona"))
	vb.add_child(persona)

	var api := kit.button(tokens.txt("pause.api"), "secondary")
	api.pressed.connect(func(): shell.open_page("api"))
	vb.add_child(api)

	var home := kit.button(tokens.txt("pause.back_to_menu"), "secondary")
	home.pressed.connect(func():
		shell.close_all()
		shell.show_title()
	)
	vb.add_child(home)

	var quit := kit.button(tokens.txt("pause.quit"), "danger")
	quit.pressed.connect(func(): get_tree().quit())
	vb.add_child(quit)

	panel.add_child(vb)
	add_child(panel)
