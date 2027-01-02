class_name S2ScreenApi
extends S2UiPage
## API 配置 overlay：居中大面板两栏——左表单（标签列固定右对齐 + 控件列），右 Token 流水；底部固定操作行 + 状态。
## Key 仅写 user://；流水只走 TokenLedger 白名单字段，界面不显示 key 明文。

var _provider_opt: OptionButton
var _base_url: LineEdit
var _key_edit: LineEdit
var _model_opt: OptionButton
var _model_custom: LineEdit
var _timeout: LineEdit
var _status: Label
var _effective: Label
var _ledger_box: VBoxContainer
var _pid: String = ""

func build() -> void:
	var api: S2ApiConfig = shell.api_cfg
	_pid = api.current_provider()

	var dim := ColorRect.new()
	dim.color = tokens.col("bg")
	dim.modulate.a = 0.7
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)

	var pg: Dictionary = tokens.theme_dict("pages.api")
	var panel_w := int(pg.get("panel_w", 1040))
	var panel_h := int(pg.get("panel_h", 640))
	var label_w := int(pg.get("label_col", 96))
	var row_gap := int(pg.get("row_gap", 10))
	var vw := tokens.theme_int("pages.viewport.w", 1280)
	var vh := tokens.theme_int("pages.viewport.h", 720)

	var panel := kit.panel("panel")
	panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	panel.custom_minimum_size = Vector2(panel_w, panel_h)
	panel.position = Vector2((vw - panel_w) / 2.0, (vh - panel_h) / 2.0)

	var root := VBoxContainer.new()
	root.set("spacing", tokens.space("md"))
	root.add_child(kit.heading(tokens.txt("api.title"), "h1"))

	var cols := HBoxContainer.new()
	cols.set("spacing", tokens.space("lg"))

	# ---- 左栏表单 ----
	var form := VBoxContainer.new()
	form.set("spacing", row_gap)
	form.custom_minimum_size = Vector2(panel_w * 0.52, 0)

	_effective = kit.label("", "small", "sec")
	form.add_child(_effective)

	form.add_child(_form_row(label_w, tokens.txt("api.provider"), _provider_row(label_w)))
	_base_url = _field("")
	form.add_child(_form_row(label_w, tokens.txt("api.base_url"), _base_url))

	_key_edit = _field(tokens.txt("api.key_unset"), true)
	_key_edit.custom_minimum_size = Vector2(220, tokens.size("field_h"))
	var key_row := HBoxContainer.new()
	key_row.set("spacing", tokens.space("sm"))
	key_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	key_row.add_child(_key_edit)
	var clear := kit.button(tokens.txt("common.clear_key"), "secondary", "sm")
	clear.pressed.connect(func(): api.clear_api_key(_pid); _refresh_fields())
	key_row.add_child(clear)
	form.add_child(_form_row(label_w, tokens.txt("api.api_key"), key_row))

	_model_opt = kit.option()
	var opt_w := int(tokens.theme_dict("pages.api").get("opt_w", 170))
	var custom_w := int(tokens.theme_dict("pages.api").get("custom_w", 220))
	_model_opt.custom_minimum_size = Vector2(opt_w, tokens.size("field_h"))
	var model_row := HBoxContainer.new()
	model_row.set("spacing", tokens.space("sm"))
	model_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	model_row.add_child(_model_opt)
	_model_custom = _field(tokens.txt("api.model_custom"), false)
	_model_custom.custom_minimum_size = Vector2(custom_w, tokens.size("field_h"))
	model_row.add_child(_model_custom)
	form.add_child(_form_row(label_w, tokens.txt("api.model"), model_row))

	_timeout = _field("")
	form.add_child(_form_row(label_w, tokens.txt("api.timeout_ms"), _timeout))

	form.add_child(kit.label(tokens.txt("api.free_quota_note"), "tiny", "text_dim"))
	form.add_child(kit.label(tokens.txt("api.mask_hint"), "tiny", "text_dim"))
	cols.add_child(form)

	# ---- 右栏流水 ----
	var ledger_panel := kit.inset()
	ledger_panel.custom_minimum_size = Vector2(panel_w * 0.44, 0)
	var ledger_vb := VBoxContainer.new()
	ledger_vb.set("spacing", tokens.space("sm"))
	ledger_vb.add_child(kit.section_strip(tokens.txt("api.ledger_title")))
	_ledger_box = VBoxContainer.new()
	_ledger_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var scroll := kit.scroll()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.add_child(_ledger_box)
	ledger_vb.add_child(scroll)
	ledger_panel.add_child(ledger_vb)
	cols.add_child(ledger_panel)

	root.add_child(cols)

	# ---- 底部操作行 ----
	var action_row := HBoxContainer.new()
	action_row.set("spacing", tokens.space("sm"))
	var save := kit.button(tokens.txt("api.save"), "primary")
	save.pressed.connect(_on_save)
	action_row.add_child(save)
	var test := kit.button(tokens.txt("api.test_conn"), "secondary")
	test.pressed.connect(_on_test)
	action_row.add_child(test)
	var reset := kit.button(tokens.txt("common.reset_defaults"), "secondary")
	reset.pressed.connect(func(): api.reset_defaults(); _refresh_fields())
	action_row.add_child(reset)
	var back := kit.button(tokens.txt("common.back"), "secondary")
	back.pressed.connect(func(): shell.close_page())
	action_row.add_child(back)
	root.add_child(action_row)

	_status = kit.label(tokens.txt("api.status_idle"), "small", "text_dim")
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	root.add_child(_status)

	panel.add_child(root)
	add_child(panel)
	api.test_finished.connect(_on_test_finished)
	_refresh_fields()
	_refresh_ledger()

func _form_row(label_w: int, label: String, control: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.set("spacing", tokens.space("sm"))
	var l := kit.label(label, "body", "text")
	l.custom_minimum_size = Vector2(label_w, tokens.size("field_h"))
	l.vertical_alignment = VerticalAlignment.VERTICAL_ALIGNMENT_CENTER
	row.add_child(l)
	row.add_child(control)
	return row

func _field(placeholder: String, secret: bool = false) -> LineEdit:
	var e := kit.line_edit(placeholder, secret)
	e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return e

func _provider_row(label_w: int) -> Control:
	_provider_opt = kit.option()
	var opt_w := int(tokens.theme_dict("pages.api").get("opt_w", 170))
	_provider_opt.custom_minimum_size = Vector2(opt_w, tokens.size("field_h"))
	for pid in shell.api_cfg.providers_list():
		var conf: Dictionary = shell.api_cfg.effective_conf(pid)
		_provider_opt.add_item(str(conf.get("label", pid)))
	_provider_opt.select(shell.api_cfg.providers_list().find(_pid))
	_provider_opt.item_selected.connect(_on_provider_changed)
	return _provider_opt

func _current_list() -> Array:
	return shell.api_cfg.providers_list()

func _on_provider_changed(idx: int) -> void:
	var list: Array = _current_list()
	if idx >= 0 and idx < list.size():
		_pid = str(list[idx])
		_refresh_fields()

func _refresh_fields() -> void:
	var api: S2ApiConfig = shell.api_cfg
	var conf: Dictionary = api.effective_conf(_pid)
	_base_url.text = str(conf.get("base_url", ""))
	_timeout.text = str(conf.get("timeout_ms", ""))
	var has_key := str(conf.get("api_key", "")) != ""
	_key_edit.text = api.mask_key(str(conf.get("api_key", ""))) if has_key else ""
	_key_edit.placeholder_text = tokens.txt("api.key_set") if has_key else tokens.txt("api.key_unset")
	_model_opt.clear()
	for m in api.provider_models(_pid):
		_model_opt.add_item(str(m.get("label", m.get("id", ""))))
	var cur_model := str(conf.get("model", ""))
	var models: Array = api.provider_models(_pid)
	var midx := -1
	for i in range(models.size()):
		if str(models[i].get("id", "")) == cur_model:
			midx = i
			break
	_model_opt.select(midx)
	_model_custom.text = cur_model
	_effective.text = str(tokens.txt("api.effective")).replace("{provider}", str(conf.get("label", _pid))).replace("{model}", cur_model)

func _on_save() -> void:
	var api: S2ApiConfig = shell.api_cfg
	var t_str := _timeout.text.strip_edges()
	var t_ms := int(t_str) if t_str.is_valid_int() else 30000
	var opts := {"base_url": _base_url.text.strip_edges(), "model": _selected_model(), "timeout_ms": t_ms}
	if _key_edit.text.strip_edges() != "" and not _key_edit.text.begins_with("••••"):
		opts["api_key"] = _key_edit.text.strip_edges()
	api.save_provider(_pid, opts)
	_status.text = tokens.txt("api.status_ok")
	_status.add_theme_color_override("font_color", tokens.col("ok"))

func _selected_model() -> String:
	var api: S2ApiConfig = shell.api_cfg
	var models: Array = api.provider_models(_pid)
	var idx := _model_opt.selected
	if idx >= 0 and idx < models.size():
		return str(models[idx].get("id", ""))
	return _model_custom.text.strip_edges()

func _on_test() -> void:
	var api: S2ApiConfig = shell.api_cfg
	var r: int = api.test_connection(_pid)
	if r == -1:
		_status.text = tokens.txt("api.status_fail") + api.not_ready_reason(_pid)
		_status.add_theme_color_override("font_color", tokens.col("bad"))

func _on_test_finished(result: Dictionary) -> void:
	if str(result.get("result", "")) == "ok":
		_status.text = tokens.txt("api.status_ok")
		_status.add_theme_color_override("font_color", tokens.col("ok"))
	else:
		_status.text = tokens.txt("api.status_fail") + str(result.get("error", ""))
		_status.add_theme_color_override("font_color", tokens.col("bad"))
	_refresh_ledger()

func _refresh_ledger() -> void:
	for c in _ledger_box.get_children():
		c.queue_free()
	var api: S2ApiConfig = shell.api_cfg
	var sum: Dictionary = api.ledger.summary()
	var sess: Dictionary = sum.get("session", {})
	var today: Dictionary = sum.get("today", {})
	var sum_line := tokens.txt("api.ledger_session") + " calls=%d tok=%d    " % [sess.get("calls", 0), sess.get("total_tokens", 0)]
	sum_line += tokens.txt("api.ledger_today") + " calls=%d tok=%d" % [today.get("calls", 0), today.get("total_tokens", 0)]
	var sum_lbl := kit.label(sum_line, "small", "text")
	sum_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sum_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ledger_box.add_child(sum_lbl)
	var rows: Array = api.ledger.read_rows(8, false)
	if rows.is_empty():
		_ledger_box.add_child(kit.label(tokens.txt("api.ledger_empty"), "tiny", "text_dim"))
		return
	for row in rows:
		var ts := str(row.get("ts", ""))
		if ts.length() > 19:
			ts = ts.substr(0, 19)
		var line1 := "%s · %s · %s · %s" % [
			ts, str(row.get("provider", "")), str(row.get("model", "")), str(row.get("result", ""))]
		var line2 := "in=%d out=%d total=%d · %dms" % [
			int(row.get("prompt_tokens", 0)), int(row.get("completion_tokens", 0)),
			int(row.get("total_tokens", 0)), int(row.get("lat_ms", 0))]
		var entry := VBoxContainer.new()
		entry.set("spacing", 0)
		entry.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var l1 := kit.label(line1, "tiny", "text_dim")
		l1.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var l2 := kit.label(line2, "tiny", "sec")
		l2.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		entry.add_child(l1)
		entry.add_child(l2)
		_ledger_box.add_child(entry)
