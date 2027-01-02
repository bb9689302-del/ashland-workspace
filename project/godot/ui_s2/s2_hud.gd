class_name S2Hud
extends Control
## S2.1 常驻 HUD：玩家块 / 搭子块（同款四值彩条同色表）/ 时段钟 / 情境提示条 / 菜单钮。
## 四值为占位数据（s2_app.json::hud.placeholder_values），显式标注；步7 接同表四值。

signal menu_requested

var kit: S2UiKit
var tokens: S2UiTokens
var shell: S2UiShell

var _player_bars: Dictionary = {}
var _partner_bars: Dictionary = {}
var _player_block: PanelContainer
var _partner_block: PanelContainer
var _partner_avatar: TextureRect
var _partner_name: Label
var _partner_persona: Label
var _clock: Label
var _hint: Label
var _hint_bar: PanelContainer
var _menu: Button
var _game_active: bool = false

func setup(p_kit: S2UiKit, p_tokens: S2UiTokens, p_shell: S2UiShell) -> void:
	kit = p_kit
	tokens = p_tokens
	shell = p_shell
	set_anchors_preset(Control.PRESET_FULL_RECT)
	# HUD 根是全屏节点：自己不参与命中，只有菜单钮等真按钮可点；展示块走 click_through。
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	_build()

func _placeholder_values() -> Dictionary:
	return tokens.app_dict("hud.placeholder_values")

func _bar_label(key: String) -> String:
	return tokens.txt("keys." + key)

func _build_block(title: String, is_partner: bool) -> Dictionary:
	var block := kit.panel("panel")
	var block_w := tokens.theme_int("pages.hud.block_w", 230)
	block.custom_minimum_size = Vector2(block_w, 0)
	var vb := VBoxContainer.new()
	vb.set("spacing", tokens.space("sm"))

	var title_row := HBoxContainer.new()
	title_row.add_child(kit.label(title, "h3", "text_title"))
	title_row.add_child(kit.spacer(0))
	var chip := kit.chip(tokens.txt("common.placeholder_chip"), "neutral")
	title_row.add_child(chip)
	vb.add_child(title_row)

	var bars_box := VBoxContainer.new()
	bars_box.set("spacing", tokens.space("xs"))
	var pv := _placeholder_values()
	var bars: Dictionary = {}
	for key in tokens.theme_raw("stats.keys"):
		var bar := kit.stat_bar(str(key), float(pv.get(key, 0.0)), _bar_label(str(key)), 100.0)
		bars[str(key)] = bar
		bars_box.add_child(bar)
	vb.add_child(bars_box)
	block.add_child(vb)
	return {"block": block, "bars": bars, "vb": vb}

func _build() -> void:
	var md := tokens.space("md")
	var vw := tokens.theme_int("pages.viewport.w", 1280)
	var vh := tokens.theme_int("pages.viewport.h", 720)
	var block_w := tokens.theme_int("pages.hud.block_w", 346)
	var block_h := tokens.theme_int("pages.hud.block_h", 210)
	var btn_h := tokens.size("button_h_sm")

	# 玩家块（左上）
	var p := _build_block(tokens.txt("hud.player"), false)
	_player_block = p["block"]
	_player_bars = p["bars"]
	_player_block.custom_minimum_size = Vector2(block_w, block_h)
	_player_block.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_player_block.position = Vector2(md, md)
	add_child(_player_block)
	S2UiKit.click_through(_player_block)

	# 菜单钮（右上）
	var menu_w := tokens.theme_int("pages.hud.menu_w", 120)
	_menu = kit.button(tokens.txt("common.menu"), "secondary", "sm")
	_menu.custom_minimum_size = Vector2(menu_w, btn_h)
	_menu.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_menu.position = Vector2(vw - md - menu_w, md)
	_menu.pressed.connect(func(): menu_requested.emit())
	add_child(_menu)

	# 搭子块（右上，菜单钮下方）
	var a := _build_block(tokens.txt("hud.partner"), true)
	_partner_block = a["block"]
	_partner_bars = a["bars"]
	_partner_block.custom_minimum_size = Vector2(block_w, block_h)
	_partner_block.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_partner_block.position = Vector2(vw - md - block_w, md + btn_h + tokens.space("sm"))
	var avatar_row := HBoxContainer.new()
	avatar_row.set("spacing", tokens.space("sm"))
	var av := int(tokens.size("avatar"))
	_partner_avatar = TextureRect.new()
	_partner_avatar.custom_minimum_size = Vector2(av, av)
	_partner_avatar.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	avatar_row.add_child(_partner_avatar)
	var name_col := VBoxContainer.new()
	_partner_name = kit.label(tokens.txt("hud.partner"), "h3", "text_title")
	_partner_persona = kit.label("", "small", "text_dim")
	name_col.add_child(_partner_name)
	name_col.add_child(_partner_persona)
	avatar_row.add_child(name_col)
	var pvb: VBoxContainer = a["vb"]
	pvb.add_child(avatar_row)
	pvb.move_child(avatar_row, 1)
	add_child(_partner_block)
	S2UiKit.click_through(_partner_block)

	# 时段钟（顶部居中）
	var clock_w := tokens.theme_int("pages.hud.clock_w", 180)
	var clock_panel := kit.panel("panel")
	clock_panel.custom_minimum_size = Vector2(clock_w, btn_h)
	clock_panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	clock_panel.position = Vector2((vw - clock_w) / 2.0, md)
	_clock = kit.label(_clock_text(), "body", "sec")
	clock_panel.add_child(_clock)
	add_child(clock_panel)
	S2UiKit.click_through(clock_panel)

	# 情境提示条（底部居中，完整可见）
	var hint_w := tokens.theme_int("pages.hud.hint_w", 760)
	var hint_bot := tokens.theme_int("pages.hud.hint_bottom", 20)
	var hint_h := tokens.theme_int("pages.hud.hint_h", 40)
	_hint_bar = kit.panel("panel")
	_hint_bar.custom_minimum_size = Vector2(hint_w, hint_h)
	_hint_bar.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_hint_bar.position = Vector2((vw - hint_w) / 2.0, vh - hint_bot - hint_h)
	_hint = kit.label(tokens.txt("hud.hint_placeholder"), "small", "text_dim")
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint_bar.add_child(_hint)
	add_child(_hint_bar)
	S2UiKit.click_through(_hint_bar)

func _clock_text() -> String:
	var seg := tokens.txt("hud.clock_seg")
	return str(tokens.txt("hud.clock_full")).replace("{day}", "1").replace("{seg}", seg)

func set_game_active(active: bool) -> void:
	_game_active = active
	visible = active
	if active:
		set_hint(tokens.txt("hud.hint_enter"))

func refresh_identity(state: Dictionary) -> void:
	var nm := str(state.get("display_name", ""))
	if nm != "":
		_partner_name.text = nm
	var persona := str(state.get("persona_name", ""))
	if persona != "":
		_partner_persona.text = persona
	var av := str(state.get("skin_avatar", ""))
	if av != "" and ResourceLoader.exists(av):
		_partner_avatar.texture = load(av) as Texture2D

func get_bars() -> Dictionary:
	return {"player": _player_bars, "partner": _partner_bars}

func set_hint(text: String) -> void:
	_hint.text = text

func get_hint() -> String:
	return _hint.text

func is_game_active() -> bool:
	return _game_active
