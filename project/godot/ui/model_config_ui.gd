class_name ModelConfigUi
extends CanvasLayer
## S0 · Ark-A2：模型配置窗（provider 下拉 local/ark · Base URL · API Key 掩码可改可清 · Ark 模型下拉+手填 · 测试连接 · 保存 · 恢复默认）
## 入口：屏幕按钮 [模型配置]（右下角，纯按钮入口）。**键位留口**：toggle_keycode 默认 0（不绑键）——键位由 GLM 在 S0 操作规范定，
## main 在收到 GLM 键位后再赋 toggle_keycode（或调 try_toggle(event)）。不抢玩家键鼠：仅本窗打开时消费自己的输入控件。
## 保存写 user://model_provider.json（gateway.set_provider persist=true）并热生效；key 永不进日志/证据/ledger，界面只显示掩码。

const FONT := preload("res://assets/fonts/LXGWWenKai-Regular.ttf")
const TOGGLE_POS := Vector2(1138, 88)
const TOGGLE_SIZE := Vector2(128, 28)
const PANEL_POS := Vector2(292, 56)
const PANEL_SIZE := Vector2(656, 512)
const LBL_W := 96.0
const FIELD_X := 116.0
const FIELD_W := 524.0
const ROW_H := 30.0
const COL_TEXT := Color(0.96, 0.92, 0.82)
const COL_DIM := Color(0.72, 0.66, 0.55)
const COL_TITLE := Color(0.98, 0.90, 0.70)
const COL_OK := Color(0.62, 0.92, 0.70)
const COL_BAD := Color(0.98, 0.62, 0.56)
const COL_SEC := Color(0.62, 0.80, 0.98)

var gateway: ModelGateway = null
## 键位留口：0 = 未绑定（待 GLM 定 S0 操作规范）；非 0 时 _unhandled_input 里响应该键开合
var toggle_keycode: int = 0
var open_count: int = 0
var last_test_result: Dictionary = {}
var last_status: String = ""

var _panel: Panel = null
var _toggle_btn: Button = null
var _effective_lbl: Label = null
var _provider_opt: OptionButton = null
var _base_url_edit: LineEdit = null
var _api_key_edit: LineEdit = null
var _key_hint_lbl: Label = null
var _model_opt: OptionButton = null
var _model_edit: LineEdit = null
var _timeout_edit: LineEdit = null
var _quota_lbl: Label = null
var _status_lbl: Label = null
var _save_btn: Button = null
var _test_btn: Button = null
var _reset_btn: Button = null
var _clear_key_btn: Button = null
var _close_btn: Button = null
var _provider_ids: Array = []
var _model_ids: Array = []

func _ready() -> void:
	layer = 9
	_build_toggle()

func configure(p_gateway: ModelGateway) -> void:
	gateway = p_gateway
	if gateway != null:
		if not gateway.provider_changed.is_connected(_on_provider_changed):
			gateway.provider_changed.connect(_on_provider_changed)
		if not gateway.connection_test_result.is_connected(_on_connection_test_result):
			gateway.connection_test_result.connect(_on_connection_test_result)
	# 懒建面板：configure 不建控件（OptionButton 内部 PopupMenu 带 Timer 子节点，避免启动即进主场景树；
	# 首次 open() 才建面板并 _refresh()）
	if is_open():
		_refresh()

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
	b.add_theme_stylebox_override("normal", _style(Color(0.13, 0.115, 0.10, 0.96), Color(0.42, 0.35, 0.25), 1, 4))
	b.add_theme_stylebox_override("hover", _style(Color(0.22, 0.18, 0.12, 0.98), Color(0.85, 0.66, 0.30), 1, 4))
	b.add_theme_stylebox_override("pressed", _style(Color(0.34, 0.26, 0.13, 0.98), Color(1.0, 0.84, 0.42), 2, 4))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	parent.add_child(b)
	return b

func _mk_line(parent: Node, name_s: String, pos: Vector2, size: Vector2) -> LineEdit:
	var e := LineEdit.new()
	e.name = name_s
	e.position = pos
	e.size = size
	e.add_theme_font_override("font", FONT)
	e.add_theme_font_size_override("font_size", 13)
	e.add_theme_color_override("font_color", COL_TEXT)
	e.add_theme_stylebox_override("normal", _style(Color(0.10, 0.09, 0.08, 0.98), Color(0.42, 0.35, 0.25), 1, 4))
	e.add_theme_stylebox_override("focus", _style(Color(0.12, 0.11, 0.09, 0.98), Color(0.85, 0.66, 0.30), 1, 4))
	parent.add_child(e)
	return e

func _mk_option(parent: Node, name_s: String, pos: Vector2, size: Vector2) -> OptionButton:
	var o := OptionButton.new()
	o.name = name_s
	o.position = pos
	o.size = size
	o.focus_mode = Control.FOCUS_NONE
	o.add_theme_font_override("font", FONT)
	o.add_theme_font_size_override("font_size", 13)
	o.add_theme_stylebox_override("normal", _style(Color(0.13, 0.115, 0.10, 0.96), Color(0.42, 0.35, 0.25), 1, 4))
	o.add_theme_stylebox_override("hover", _style(Color(0.22, 0.18, 0.12, 0.98), Color(0.85, 0.66, 0.30), 1, 4))
	o.add_theme_stylebox_override("pressed", _style(Color(0.34, 0.26, 0.13, 0.98), Color(1.0, 0.84, 0.42), 2, 4))
	o.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	parent.add_child(o)
	return o

func _build_toggle() -> void:
	_toggle_btn = _mk_button(self, "模型配置", TOGGLE_POS, TOGGLE_SIZE, 14)
	_toggle_btn.name = "ModelConfigToggle"
	# S1-A #8：dev 入口默认不常驻 HUD；仅 EscMenu.show_dev_shortcut=true（测试期快捷入口）时露出
	_toggle_btn.visible = false
	_toggle_btn.pressed.connect(_on_toggle_pressed)

## S1-A #8：由 EscMenu.show_dev_shortcut 控制快捷入口显隐；open()/toggle() 程序化入口不受影响
func set_shortcut_visible(v: bool) -> void:
	if _toggle_btn != null:
		_toggle_btn.visible = v

func _build_panel() -> void:
	_panel = Panel.new()
	_panel.name = "ModelConfigPanel"
	_panel.position = PANEL_POS
	_panel.size = PANEL_SIZE
	_panel.add_theme_stylebox_override("panel", _style(Color(0.055, 0.050, 0.045, 0.96), Color(0.52, 0.40, 0.24), 2, 6))
	add_child(_panel)
	_mk_label(_panel, "模型配置 · Provider / API Key / 模型（Key 只写 user://model_provider.json，不进 repo/日志/流水）", Vector2(12, 8), Vector2(632, 22), 15, COL_TITLE)
	_effective_lbl = _mk_label(_panel, "当前生效：—", Vector2(12, 32), Vector2(632, 20), 12, COL_SEC)
	_effective_lbl.name = "EffectiveLabel"
	# 行 1：Provider
	var y := 60.0
	_mk_label(_panel, "Provider", Vector2(12, y + 4), Vector2(LBL_W, 22), 13, COL_DIM)
	_provider_opt = _mk_option(_panel, "ProviderOption", Vector2(FIELD_X, y), Vector2(300, 28))
	_provider_opt.item_selected.connect(_on_provider_selected)
	y += ROW_H + 4.0
	# 行 2：Base URL
	_mk_label(_panel, "Base URL", Vector2(12, y + 4), Vector2(LBL_W, 22), 13, COL_DIM)
	_base_url_edit = _mk_line(_panel, "BaseUrlEdit", Vector2(FIELD_X, y), Vector2(FIELD_W, 28))
	y += ROW_H + 4.0
	# 行 3：API Key（secret=true 掩码；已存只显示掩码提示）
	_mk_label(_panel, "API Key", Vector2(12, y + 4), Vector2(LBL_W, 22), 13, COL_DIM)
	_api_key_edit = _mk_line(_panel, "ApiKeyEdit", Vector2(FIELD_X, y), Vector2(360, 28))
	_api_key_edit.secret = true
	_api_key_edit.secret_character = "*"
	_clear_key_btn = _mk_button(_panel, "清除 Key", Vector2(FIELD_X + 368.0, y), Vector2(156, 28), 12)
	_clear_key_btn.name = "ClearKeyButton"
	_clear_key_btn.pressed.connect(_on_clear_key_pressed)
	y += ROW_H + 2.0
	_key_hint_lbl = _mk_label(_panel, "已存 Key：—", Vector2(FIELD_X, y), Vector2(FIELD_W, 18), 11, COL_DIM)
	_key_hint_lbl.name = "KeyHintLabel"
	y += 22.0
	# 行 4：模型（下拉 + 手填 id）
	_mk_label(_panel, "模型", Vector2(12, y + 4), Vector2(LBL_W, 22), 13, COL_DIM)
	_model_opt = _mk_option(_panel, "ModelOption", Vector2(FIELD_X, y), Vector2(300, 28))
	_model_opt.item_selected.connect(_on_model_selected)
	_model_edit = _mk_line(_panel, "ModelEdit", Vector2(FIELD_X + 308.0, y), Vector2(216, 28))
	_model_edit.placeholder_text = "手填 model id（Ark 空表时用这个）"
	y += ROW_H + 4.0
	# 行 5：超时 ms
	_mk_label(_panel, "超时(ms)", Vector2(12, y + 4), Vector2(LBL_W, 22), 13, COL_DIM)
	_timeout_edit = _mk_line(_panel, "TimeoutEdit", Vector2(FIELD_X, y), Vector2(140, 28))
	_timeout_edit.placeholder_text = "30000"
	y += ROW_H + 2.0
	_quota_lbl = _mk_label(_panel, "免费额度：—", Vector2(FIELD_X, y), Vector2(FIELD_W, 18), 11, COL_SEC)
	_quota_lbl.name = "QuotaLabel"
	y += 26.0
	# 按钮排
	_save_btn = _mk_button(_panel, "保存并生效", Vector2(12, y), Vector2(132, 30), 13)
	_save_btn.name = "SaveButton"
	_save_btn.pressed.connect(_on_save_pressed)
	_test_btn = _mk_button(_panel, "测试连接", Vector2(150, y), Vector2(120, 30), 13)
	_test_btn.name = "TestButton"
	_test_btn.pressed.connect(_on_test_pressed)
	_reset_btn = _mk_button(_panel, "恢复默认", Vector2(276, y), Vector2(112, 30), 13)
	_reset_btn.name = "ResetButton"
	_reset_btn.pressed.connect(_on_reset_pressed)
	_close_btn = _mk_button(_panel, "关闭", Vector2(560, y), Vector2(84, 30), 13)
	_close_btn.name = "CloseButton"
	_close_btn.pressed.connect(close)
	y += 38.0
	# 一行状态（不弹窗、不刷屏、不换行撑爆面板）
	_status_lbl = _mk_label(_panel, "就绪。", Vector2(12, y), Vector2(632, 20), 12, COL_DIM)
	_status_lbl.name = "StatusLabel"
	_status_lbl.clip_text = true
	_status_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	y += 24.0
	_mk_label(_panel, "说明：Provider 下拉切 local/ark；本地 llama-server 在选 local 保存后按需拉起，选 ark 不启本地进程（省 CPU）。\n入口键位待 GLM 在 S0 操作规范定（当前仅右下角按钮入口；toggle_keycode 留口）。", Vector2(12, y), Vector2(632, 40), 11, COL_DIM)

func _ensure_panel() -> void:
	if _panel == null:
		_build_panel()
		_panel.visible = false

func open(via: String = "api") -> void:
	_ensure_panel()
	_panel.visible = true
	open_count += 1
	_refresh()
	set_status("已打开（%s）。" % via, false)

func close() -> void:
	if _panel != null:
		_panel.visible = false

func is_open() -> bool:
	return _panel != null and _panel.visible

func toggle(via: String = "api") -> void:
	if is_open():
		close()
	else:
		open(via)

## 键位留口：main 在 GLM 定键后赋值 toggle_keycode；返回 true 表示本窗消费了该键
func try_toggle(event: InputEvent) -> bool:
	if toggle_keycode == 0 or not (event is InputEventKey):
		return false
	var ke := event as InputEventKey
	if ke.pressed and not ke.echo and ke.keycode == toggle_keycode:
		toggle("key")
		return true
	return false

func _unhandled_input(event: InputEvent) -> void:
	if try_toggle(event):
		get_viewport().set_input_as_handled()

func _on_toggle_pressed() -> void:
	toggle("btn")

func _on_provider_changed(_pid: String, _model: String) -> void:
	if is_open():
		_refresh()

## 下拉切换 Provider（仅载入该 provider 的当前有效配置到表单，不落盘；点保存/测试才生效）
func _on_provider_selected(idx: int) -> void:
	if gateway == null or idx < 0 or idx >= _provider_ids.size():
		return
	var pid := String(_provider_ids[idx])
	var conf := gateway.effective_conf(pid)
	_base_url_edit.text = str(conf.get("base_url", ""))
	_api_key_edit.text = ""
	var key := str(conf.get("api_key", ""))
	_api_key_edit.placeholder_text = ("已存 %s（留空=不改；输入新 key 保存即替换）" % mask_key(key)) if key != "" else "未设置（仅 user:// 本地保存）"
	_key_hint_lbl.text = ("已存 Key：%s（掩码显示）" % mask_key(key)) if key != "" else "已存 Key：未设置"
	_rebuild_models(pid, str(conf.get("model", "")))
	_timeout_edit.text = str(int(conf.get("timeout_ms", gateway.request_timeout_ms)))
	_update_quota_for_model(pid, str(conf.get("model", "")))

func _on_model_selected(idx: int) -> void:
	if idx >= 0 and idx < _model_ids.size():
		var mid := String(_model_ids[idx])
		if mid != "":
			_model_edit.text = mid
		_update_quota_lbl(idx)

static func mask_key(k: String) -> String:
	if k == "":
		return ""
	if k.length() <= 4:
		return "****"
	return "sk-****" + k.substr(k.length() - 4)

## 从网关重载表单（key 框留空，只显示掩码提示）
func _refresh() -> void:
	if gateway == null or _panel == null:
		return
	var pid := gateway.current_provider()
	var conf := gateway.effective_conf(pid)
	var provs := gateway.providers_list()
	_provider_ids = []
	_provider_opt.clear()
	for i in provs.size():
		var pd: Dictionary = provs[i]
		_provider_ids.append(String(pd["id"]))
		_provider_opt.add_item(String(pd["label"]), i)
		if String(pd["id"]) == pid:
			_provider_opt.select(i)
	_base_url_edit.text = str(conf.get("base_url", ""))
	_api_key_edit.text = ""
	var key := str(conf.get("api_key", ""))
	_api_key_edit.placeholder_text = "已存 %s（留空=不改；输入新 key 保存即替换）" % mask_key(key) if key != "" else "未设置（仅 user:// 本地保存）"
	_key_hint_lbl.text = ("已存 Key：%s（掩码显示）" % mask_key(key)) if key != "" else "已存 Key：未设置"
	_rebuild_models(pid, str(conf.get("model", "")))
	_timeout_edit.text = str(int(conf.get("timeout_ms", gateway.request_timeout_ms)))
	_refresh_effective()
	_update_quota_for_model(pid, str(conf.get("model", "")))

func _rebuild_models(pid: String, cur_model: String) -> void:
	_model_opt.clear()
	_model_ids = []
	var ms := gateway.provider_models(pid)
	for i in ms.size():
		var md: Dictionary = ms[i]
		_model_ids.append(String(md["id"]))
		var lbl := String(md["label"]) if String(md["label"]) != "" else String(md["id"])
		_model_opt.add_item(lbl, i)
		if String(md["id"]) == cur_model:
			_model_opt.select(i)
	_model_ids.append("")
	_model_opt.add_item("（手填 model id →）", ms.size())
	_model_edit.text = cur_model
	if ms.is_empty():
		_model_opt.select(0)

func _update_quota_lbl(idx: int) -> void:
	if idx < 0 or idx >= _model_ids.size() or gateway == null:
		return
	var pid := _selected_provider()
	var ms := gateway.provider_models(pid)
	if idx < ms.size():
		var note := String((ms[idx] as Dictionary).get("note", ""))
		_quota_lbl.text = ("免费额度：" + note) if note != "" else "免费额度：—（模型表 note 未填）"
		return
	_update_quota_for_model(pid, "")

func _update_quota_for_model(pid: String, cur_model: String) -> void:
	if gateway == null:
		return
	var ms := gateway.provider_models(pid)
	for m in ms:
		if String((m as Dictionary)["id"]) == cur_model:
			var note := String((m as Dictionary).get("note", ""))
			_quota_lbl.text = ("免费额度：" + note) if note != "" else "免费额度：—（模型表 note 未填）"
			return
	if pid == gateway.PROVIDER_ARK:
		_quota_lbl.text = "免费额度：—（Ark 模型表缺省空，待 host 填 12 个 model id + 额度提示；当前手填 id）"
	else:
		_quota_lbl.text = "免费额度：—（本地 llama-server 不计费）"

func _refresh_effective() -> void:
	if gateway == null:
		return
	var pid := gateway.current_provider()
	var model := gateway.current_model()
	var ready := gateway.llm_ready()
	var why := gateway.llm_not_ready_reason()
	var st := "就绪" if ready else ("未就绪：" + why)
	_effective_lbl.text = "当前生效：%s / %s ｜ %s" % [pid, (model if model != "" else "（未选模型）"), st]

func _selected_provider() -> String:
	if _provider_opt == null or _provider_ids.is_empty():
		return ""
	var idx := _provider_opt.get_selected_id()
	if idx < 0 or idx >= _provider_ids.size():
		idx = 0
	return String(_provider_ids[idx])

## 收集表单 → opts（base_url 只有与 config 表值不同才写；api_key 留空=不改；timeout 非法则忽略）
func collect_opts() -> Dictionary:
	var pid := _selected_provider()
	var opts: Dictionary = {}
	if gateway == null or pid == "":
		return opts
	var conf := gateway.effective_conf(pid)
	var cfg_base: Dictionary = ((gateway.providers_cfg.get("providers", {}) as Dictionary).get(pid, {}) as Dictionary) if typeof(gateway.providers_cfg.get("providers", null)) == TYPE_DICTIONARY else {}
	var bu := _base_url_edit.text.strip_edges()
	if bu != "" and bu != str(cfg_base.get("base_url", "")):
		opts["base_url"] = bu
	elif bu == "":
		opts["base_url"] = str(cfg_base.get("base_url", ""))
	var md := _model_edit.text.strip_edges()
	if md != "":
		opts["model"] = md
	var k := _api_key_edit.text.strip_edges()
	if k != "":
		opts["api_key"] = k
	var ts := _timeout_edit.text.strip_edges()
	if ts.is_valid_int() and int(ts) > 0:
		opts["timeout_ms"] = int(ts)
	return opts

func set_status(text: String, bad: bool = false) -> void:
	last_status = text
	if _status_lbl != null:
		_status_lbl.text = text
		_status_lbl.add_theme_color_override("font_color", COL_BAD if bad else COL_OK)

func _on_save_pressed() -> void:
	if gateway == null:
		return
	var pid := _selected_provider()
	var opts := collect_opts()
	var ok := gateway.set_provider(pid, opts, true)
	_api_key_edit.text = ""
	_refresh()
	if ok:
		set_status("已保存并生效：%s / %s（写 user://model_provider.json）" % [gateway.current_provider(), (gateway.current_model() if gateway.current_model() != "" else "（未选模型）")], false)
	else:
		set_status("保存失败：未知 provider（%s）" % pid, true)

func _on_reset_pressed() -> void:
	if gateway == null:
		return
	gateway.reset_provider_defaults()
	_refresh()
	set_status("已恢复默认：user:// 覆盖已清空，当前生效 %s / %s" % [gateway.current_provider(), (gateway.current_model() if gateway.current_model() != "" else "（未选模型）")], false)

func _on_clear_key_pressed() -> void:
	if gateway == null:
		return
	var pid := _selected_provider()
	gateway.set_provider(pid, {"api_key": ""}, true)
	_refresh()
	set_status("已清除 %s 的已存 Key。" % pid, false)

func _on_test_pressed() -> void:
	if gateway == null:
		return
	var pid := _selected_provider()
	# 测试连接前先按表单落盘并热生效（否则测的是旧 key/旧 model）
	var ok_save := gateway.set_provider(pid, collect_opts(), true)
	_api_key_edit.text = ""
	_refresh()
	if not ok_save:
		set_status("测试失败：未知 provider（%s）" % pid, true)
		return
	var why := gateway.llm_not_ready_reason(pid)
	if why != "":
		set_status("✗ 未就绪：%s" % why, true)
		return
	if gateway.manual_submit or gateway.inference == null:
		set_status("✗ 当前为离线/manual 模式，不发真实请求。", true)
		return
	var rid := gateway.request_connection_test(pid)
	if rid < 0:
		set_status("✗ 测试请求未能提交（离线模式）。", true)
		return
	_test_btn.disabled = true
	set_status("测试中…（%s / %s）" % [pid, gateway.current_model()], false)

func _on_connection_test_result(res: Dictionary) -> void:
	_test_btn.disabled = false
	last_test_result = res.duplicate(true)
	var ok := bool(res.get("ok", false))
	var prov := str(res.get("provider", ""))
	var model := str(res.get("model", ""))
	if ok:
		var extra := ""
		if bool(res.get("usage_missing", false)):
			extra = " · usage 缺失（tokens 未计）"
		set_status("✓ 连接成功 %s / %s · %d ms · tokens %d+%d=%d%s" % [prov, model, int(res.get("lat_ms", 0)), int(res.get("tok_in", 0)), int(res.get("tok_out", 0)), int(res.get("tok_in", 0)) + int(res.get("tok_out", 0)), extra], false)
	else:
		var err := str(res.get("error", ""))
		set_status("✗ 连接失败：%s · %d ms" % [humanize_error(err), int(res.get("lat_ms", 0))], true)

static func humanize_error(err: String) -> String:
	if err.begins_with("http_401") or err.begins_with("http_403"):
		return "鉴权失败（%s，API Key 无效或无权限）" % err
	if err.begins_with("http_404"):
		return "地址/模型不存在（%s，检查 Base URL 与 model id）" % err
	if err.begins_with("http_429"):
		return "限频/额度不足（%s）" % err
	if err.begins_with("http_"):
		return "服务端错误（%s）" % err
	if err == "timeout":
		return "超时（网络慢或服务无响应）"
	if err.begins_with("connect_err") or err.begins_with("not_connected"):
		return "连不上（断网/地址错/TLS 失败：%s）" % err
	if err == "no_port":
		return "本地模型未启动（no_port）"
	if err == "bad_json" or err == "no_choices":
		return "响应格式异常（%s）" % err
	return err if err != "" else "未知错误"