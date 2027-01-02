class_name S2TuningOverlay
extends Control
## S2.1 全局调参面板：FAB 可拖 + 右侧抽屉（宽 440、高=视口-32）；覆写经 TuningOverrides（内存+user://），不改仓库 config。
## debug_only：非 debug 且无 --tuning 不可见；set_debug_visible 供测试。F9 由 shell 转发。

signal param_changed(key: String, value: float, apply: String)
signal apply_requested
signal reset_all

var kit: S2UiKit
var tokens: S2UiTokens
var shell: S2UiShell

var _fab: Button
var _drawer: PanelContainer
var _close_btn: Button
var _list: VBoxContainer
var _rows: Dictionary = {}
var _slider_by_key: Dictionary = {}
var _chip_by_key: Dictionary = {}
var _reset_by_key: Dictionary = {}
var _world_cfg: Dictionary = {}
var _debug_visible: bool = true
var _panel_open: bool = false
var _drag_active: bool = false
var _drag_moved: bool = false
var _drag_offset: Vector2
var _regen_timer: Timer

func setup(p_kit: S2UiKit, p_tokens: S2UiTokens, p_shell: S2UiShell) -> void:
	kit = p_kit
	tokens = p_tokens
	shell = p_shell
	_load_world_defaults()
	set_anchors_preset(Control.PRESET_FULL_RECT)
	# 全屏调参层容器本身不参与命中（否则吞掉下方页面点击）；只有 FAB 与抽屉是可交互子控件。
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build()
	_refresh_debug_visibility()

func _load_world_defaults() -> void:
	var cfg := S2WorldConfig.new()
	_world_cfg = cfg.load_all()

static func _dig(d: Dictionary, path: String) -> Variant:
	var cur: Variant = d
	for part in path.split("."):
		if typeof(cur) != TYPE_DICTIONARY or not (cur as Dictionary).has(part):
			return null
		cur = (cur as Dictionary)[part]
	return cur

static func _num(v: Variant) -> Variant:
	if v == null:
		return null
	if typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT:
		return float(v)
	return null

func _build() -> void:
	var pg: Dictionary = tokens.theme_dict("pages.tuning")
	var dw := int(pg.get("drawer_w", 440))
	var margin := int(pg.get("margin", 16))
	var vw := tokens.theme_int("pages.viewport.w", 1280)
	var vh := tokens.theme_int("pages.viewport.h", 720)

	_fab = kit.fab("fab_ring")
	_fab.position = _fab_default_pos()
	_fab.pressed.connect(_on_fab_pressed)
	_fab.gui_input.connect(_on_fab_input)
	add_child(_fab)

	_drawer = kit.panel("panel")
	_drawer.visible = false
	_drawer.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_drawer.custom_minimum_size = Vector2(dw, vh - margin * 2)
	_drawer.position = Vector2(vw - margin - dw, margin)

	var root := VBoxContainer.new()
	root.set("spacing", tokens.space("sm"))

	var header := HBoxContainer.new()
	header.add_child(kit.heading(tokens.txt("tuning.title"), "h2"))
	header.add_child(kit.spacer(0))
	_close_btn = kit.button(tokens.txt("common.close"), "secondary", "sm")
	_close_btn.pressed.connect(close_panel)
	header.add_child(_close_btn)
	root.add_child(header)

	var hint := kit.label(tokens.txt("tuning.hint"), "small", "text_dim")
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	root.add_child(hint)

	var scroll := kit.scroll()
	_list = VBoxContainer.new()
	_list.set("spacing", tokens.space("sm"))
	scroll.add_child(_list)
	root.add_child(scroll)

	var footer := HBoxContainer.new()
	footer.set("spacing", tokens.space("sm"))
	var reset_all := kit.button(tokens.txt("tuning.reset_all"), "danger")
	reset_all.pressed.connect(_on_reset_all)
	footer.add_child(reset_all)
	var close := kit.button(tokens.txt("tuning.close"), "secondary")
	close.pressed.connect(close_panel)
	footer.add_child(close)
	root.add_child(footer)

	_drawer.add_child(root)
	add_child(_drawer)

	_build_groups(_list)

	_regen_timer = Timer.new()
	_regen_timer.one_shot = true
	_regen_timer.wait_time = 0.15
	_regen_timer.timeout.connect(func(): apply_requested.emit())
	add_child(_regen_timer)

func _build_groups(vb: VBoxContainer) -> void:
	var groups: Array = tokens.tuning_raw().get("groups", [])
	for g in groups:
		vb.add_child(kit.section_strip(tokens.txt(str(g.get("title_key", "")))))
		for item in g.get("items", []):
			_add_row(vb, item)

func _add_row(vb: VBoxContainer, item: Dictionary) -> void:
	var pg: Dictionary = tokens.theme_dict("pages.tuning")
	var key := str(item.get("key", ""))
	var label_w := int(pg.get("label_w", 128))
	var value_w := int(pg.get("value_w", 76))
	var chip_w := int(pg.get("chip_w", 34))
	var reset_sz := int(pg.get("reset", 26))

	var row := HBoxContainer.new()
	row.set("spacing", int(pg.get("row_gap", 6)))

	var lbl := kit.label(str(item.get("label", key)), "small", "text")
	lbl.custom_minimum_size = Vector2(label_w, 0)
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	row.add_child(lbl)

	var slider := kit.slider(float(item.get("min", 0.0)), float(item.get("max", 1.0)), float(item.get("step", 0.1)), bool(item.get("is_int", false)))
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(slider)

	var value_lbl := kit.label("", "num", "sec")
	value_lbl.custom_minimum_size = Vector2(value_w, 0)
	value_lbl.horizontal_alignment = HorizontalAlignment.HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(value_lbl)

	var chip := kit.chip(tokens.txt("tuning.override_chip"), "neutral")
	chip.custom_minimum_size = Vector2(chip_w, 0)
	chip.visible = false
	row.add_child(chip)

	var reserved: bool = str(item.get("apply", "")) == "reserved_step7"
	var res_chip: PanelContainer = null
	if reserved:
		res_chip = kit.chip(tokens.txt("tuning.reserved_chip"), "neutral")
		res_chip.custom_minimum_size = Vector2(chip_w, 0)
		row.add_child(res_chip)

	var row_reset := kit.icon_button(tokens.txt("tuning.row_reset"), tokens.txt("tuning.row_reset"))
	row_reset.text = ""
	row_reset.custom_minimum_size = Vector2(reset_sz, reset_sz)
	row_reset.disabled = true
	row_reset.pressed.connect(func(): _reset_row(key))
	row.add_child(row_reset)

	vb.add_child(row)
	_slider_by_key[key] = slider
	_chip_by_key[key] = chip
	_reset_by_key[key] = row_reset
	_rows[key] = {"item": item, "value_lbl": value_lbl, "row": row, "res_chip": res_chip, "base": _default_value(item)}
	slider.value_changed.connect(func(v: float): _on_slider(key, v))
	_apply_base(key)

func _default_value(item: Dictionary) -> Variant:
	var key := str(item.get("key", ""))
	var apply := str(item.get("apply", ""))
	match apply:
		"regen":
			if key.begins_with("s2_world_grid."):
				return _num(_dig(_world_cfg.get("grid", {}), key.substr("s2_world_grid.".length())))
			if key.begins_with("s2_world_hooks."):
				return _num(_dig(_world_cfg.get("hooks", {}), key.substr("s2_world_hooks.".length())))
			return null
		"live_camera", "live_engine":
			return _num(tokens.app_raw(key.substr("s2_app.".length())))
		"reserved_step7":
			var ov := TuningOverrides.num(key)
			if not is_nan(ov):
				return ov
			return _legacy_default(key)
	return null

func _legacy_default(key: String) -> Variant:
	var gt: GameTables = GameTables.get_shared()
	match key:
		"s0_event.day_cycle.day_length_s":
			return 480.0
		"s0_event.day_cycle.daylight_s":
			return 300.0
		"s0_status.movement.player_px_s":
			return gt.movement_px_s("player")
		"s0_status.movement.partner_px_s":
			return gt.movement_px_s("partner")
		"s0_status.movement.threat_px_s":
			return gt.movement_px_s("threat")
		"s0_threat.threat.player_unarmed_attack":
			return gt.player_unarmed_attack()
		"s0_threat.threat.attack_damage_points":
			return gt.threat_attack_damage()
		"s0_status.hunger.decay_points_per_s":
			return gt._st_float("hunger", "decay_points_per_s", 0.0222)
		"s0_status.stamina.regen_points_per_s":
			return gt.stamina_regen_rate()
		"s0_status.temp.night_decay_c_per_s":
			return gt.night_decay_c_per_s()
		"s1_world.threat_spawn_s1.wander_max":
			return 8.0
		"s1_world.threat_spawn_s1.per_day_max":
			return 4.0
		"s1_world.threat_spawn_s1.same_point_interval_s":
			return 120.0
		"s1_world_runtime.spawner.tick_interval_s":
			return gt.rt_num("spawner", "tick_interval_s", GameTables.FALLBACK_RT_SPAWNER_TICK)
		"s1_raid.raid.pre_warn_s":
			return gt.raid_warn_s()
		"s1_world.nodes.tree.regen_days":
			return float(gt.s1_node_regen_days("tree"))
	return null

func _apply_base(key: String) -> void:
	var rec: Dictionary = _rows.get(key, {})
	if rec.is_empty():
		return
	var item: Dictionary = rec["item"]
	var slider: HSlider = _slider_by_key.get(key)
	var v_lbl: Label = rec["value_lbl"]
	var base: Variant = rec.get("base", null)
	if slider == null:
		return
	if base == null:
		_set_slider_enabled(slider, false)
		v_lbl.text = "—"
		v_lbl.tooltip_text = tokens.txt("tuning.reserved_pending")
		_row_reset_disabled(key, true)
		return
	_set_slider_enabled(slider, true)
	var clamped: float = clampf(float(base), slider.min_value, slider.max_value)
	slider.set_value_no_signal(clamped)
	v_lbl.text = _format_val(item, clamped)
	v_lbl.tooltip_text = ""

func _set_slider_enabled(slider: HSlider, v: bool) -> void:
	slider.mouse_filter = Control.MOUSE_FILTER_STOP if v else Control.MOUSE_FILTER_IGNORE
	slider.modulate = Color.WHITE if v else Color(1, 1, 1, 0.45)

func _fab_default_pos() -> Vector2:
	var sz := tokens.size("fab")
	var vw := tokens.theme_int("pages.viewport.w", 1280)
	var vh := tokens.theme_int("pages.viewport.h", 720)
	var margin := int(tokens.theme_dict("pages.tuning").get("margin", 16))
	return Vector2(vw - sz - margin, vh - sz - margin)

func _refresh_debug_visibility() -> void:
	var gate_pass := true
	if bool(tokens.app_raw("tuning.debug_only")):
		var has_arg := false
		for a in OS.get_cmdline_user_args():
			if String(a) == "--tuning":
				has_arg = true
		gate_pass = OS.is_debug_build() or has_arg
	var allow := _debug_visible and gate_pass
	_fab.visible = allow
	if not allow:
		_drawer.visible = false
		_panel_open = false

func set_debug_visible(v: bool) -> void:
	_debug_visible = v
	_refresh_debug_visibility()

func is_panel_open() -> bool:
	return _panel_open

func open_panel() -> void:
	_panel_open = true
	_drawer.visible = true

func close_panel() -> void:
	_panel_open = false
	_drawer.visible = false

func toggle_panel() -> void:
	if _panel_open:
		close_panel()
	else:
		open_panel()

func params() -> Array:
	var out: Array = []
	for key in _rows.keys():
		out.append(_rows[key]["item"])
	return out

func param_value(key: String) -> float:
	var slider: HSlider = _slider_by_key.get(key)
	return slider.value if slider != null else 0.0

func row_state(key: String) -> Dictionary:
	var chip: PanelContainer = _chip_by_key.get(key)
	return {"value": param_value(key), "overridden": chip != null and chip.visible}

func set_param_value(key: String, v: float) -> void:
	var slider: HSlider = _slider_by_key.get(key)
	if slider == null:
		return
	slider.set_value(v)
	_apply_override(key, v)

func _on_slider(key: String, v: float) -> void:
	_apply_override(key, v)
	var item: Dictionary = _rows[key]["item"]
	var apply := str(item.get("apply", ""))
	if apply == "regen":
		_regen_timer.start()

func _row_reset_disabled(key: String, v: bool) -> void:
	var reset_btn: Button = _reset_by_key.get(key)
	if reset_btn != null:
		reset_btn.disabled = v

func _apply_override(key: String, v: float) -> void:
	TuningOverrides.set_num(key, v)
	TuningOverrides.save_to_user()
	var chip: PanelContainer = _chip_by_key.get(key)
	if chip != null:
		chip.visible = true
	var rec: Dictionary = _rows.get(key, {})
	if rec.get("base", null) != null:
		_row_reset_disabled(key, false)
	if rec.has("value_lbl"):
		var item: Dictionary = rec["item"]
		var v_lbl: Label = rec["value_lbl"]
		v_lbl.text = _format_val(item, v)
	var item: Dictionary = _rows[key]["item"]
	param_changed.emit(key, v, str(item.get("apply", "")))

func _reset_row(key: String) -> void:
	TuningOverrides.get_shared().overrides.erase(key)
	TuningOverrides.save_to_user()
	var chip: PanelContainer = _chip_by_key.get(key)
	if chip != null:
		chip.visible = false
	_row_reset_disabled(key, true)
	_apply_base(key)
	_regen_timer.start()

func _format_val(item: Dictionary, v: float) -> String:
	return str(int(v)) if bool(item.get("is_int", false)) else "%.2f" % v

func _on_reset_all() -> void:
	TuningOverrides.reset_all()
	for key in _chip_by_key.keys():
		_chip_by_key[key].visible = false
	for key in _reset_by_key.keys():
		_reset_by_key[key].disabled = true
	for key in _rows.keys():
		var rec: Dictionary = _rows[key]
		rec["base"] = _default_value(rec["item"])
		_apply_base(key)
	reset_all.emit()
	_regen_timer.start()

func _on_fab_pressed() -> void:
	if not _drag_moved:
		toggle_panel()

func _on_fab_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		_drag_active = true
		_drag_moved = false
		_drag_offset = _fab.position - event.position
	elif event is InputEventMouseMotion and _drag_active:
		if (event.position - _drag_offset).distance_to(_fab.position) > 4.0:
			_drag_moved = true
		_fab.position = event.position + _drag_offset
	elif event is InputEventMouseButton and not event.pressed:
		_drag_active = false
