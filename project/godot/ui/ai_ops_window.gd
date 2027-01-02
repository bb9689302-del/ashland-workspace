class_name AiOpsWindow
extends CanvasLayer
## S0 WP6.5 · AI 玩家操作窗口（HUD 可点按钮 + F8 开合；不抢玩家键鼠）
## 四块：① 状态四格（hp/hunger/stamina/temp 读搭子真实 state，同一 tick 函数、彩条同 S0Hud.STAT_DEFS 口径）
##       ② 当前意图/宏（runner.active_job_intent() / 当前宏名 / pending 数）
##       ③ 操作控件（6 宏按钮 + 9 动词按钮 + 目标下拉 + goal 下拉 + 最优路径按钮）
##       ④ 操作流水（最近 12 条 op→结果→耗时 ms，带 src；与 AiOpsChannel.ops_log 同源）
## 不抢键鼠：本窗口只在 _unhandled_input 里消费 F8（且仅 F8）；玩家键位 W/A/S/D/Q/F/1–8/Tab/Space 一律不吞；
##          全部按钮 focus_mode = FOCUS_NONE（点完不会被 Space/Enter 误触发）；窗口关闭时除右上角小按钮外无任何全屏/大控件挡鼠标。

const FONT := preload("res://assets/fonts/LXGWWenKai-Regular.ttf")
const PANEL_POS := Vector2(372, 98)
const PANEL_SIZE := Vector2(536, 500)
const TOGGLE_POS := Vector2(1138, 56)
const TOGGLE_SIZE := Vector2(128, 28)
const FLOW_MAX_LINES := 10
const STATE_KEYS := ["hp", "hunger", "stamina", "temp"]
const GOAL_OPTS := [
	{"id": "gather_nearest", "label": "采最近（resource）"},
	{"id": "water_nearest", "label": "去最近水源"},
	{"id": "return_home", "label": "回营"},
	{"id": "attack_nearest", "label": "打最近 threat"},
	{"id": "feed", "label": "喂食玩家"},
]
const GROUP_COLORS := {"ai_ops": Color(0.62, 0.80, 0.98), "macro": Color(1.0, 0.82, 0.55), "rule": Color(0.86, 0.86, 0.72)}

var ai_ops: AiOpsChannel = null
var runner: MacroRunner = null
var partner: PartnerEntity = null
var player: Entity = null
var api: EntityAPI = null
var tables: GameTables = null

var _panel: Panel = null
var _toggle_btn: Button = null
var _title_lbl: Label = null
var _stat_lbl: Dictionary = {}
var _stat_bars: Dictionary = {}
var _intent_lbl: Label = null
var _macro_btns: Array = []
var _verb_btns: Array = []
var _target_opt: OptionButton = null
var _goal_opt: OptionButton = null
var _plan_btn: Button = null
var _echo_lbl: Label = null
var _flow_lbl: Label = null
var _target_ids: Array = ["", ""]
var _last_update_ms: int = 0
var _flow_lines_shown: Array = []
var _open_count: int = 0
var _toggle_log: Array = []
var _clicks: Array = []

func _ready() -> void:
	layer = 9
	_build_toggle()
	# 面板懒建：首次 open() 才创建（OptionButton 内部 PopupMenu 会自带 Timer 节点；关闭态场景树保持干净，亦不占输入）
	set_process(false)

## 惰性建面板（open() 首次调用）
func _ensure_panel() -> void:
	if _panel != null:
		return
	_build_panel()
	_panel.visible = false
	_rebuild_targets()
	set_process(true)

func configure(p_ai_ops: AiOpsChannel, p_runner: MacroRunner, p_partner: PartnerEntity, p_player: Entity, p_api: EntityAPI, p_tables: GameTables = null) -> void:
	ai_ops = p_ai_ops
	runner = p_runner
	partner = p_partner
	player = p_player
	api = p_api
	tables = p_tables if p_tables != null else GameTables.get_shared()
	_rebuild_targets()
	_refresh(true)

func _style(bg: Color, border: Color, bw: int = 1, radius: int = 4) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(bw)
	sb.set_corner_radius_all(radius)
	return sb

func _mk_label(parent: Node, text: String, pos: Vector2, size: Vector2, fs: int, col: Color, align: int = HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := Label.new()
	l.text = text
	l.position = pos
	l.size = size
	l.add_theme_font_override("font", FONT)
	l.add_theme_font_size_override("font_size", fs)
	l.add_theme_color_override("font_color", col)
	l.horizontal_alignment = align
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l

func _mk_button(parent: Node, text: String, pos: Vector2, size: Vector2, fs: int) -> Button:
	var b := Button.new()
	b.text = text
	b.position = pos
	b.size = size
	b.focus_mode = Control.FOCUS_NONE   # 不吃 Space/Enter/Tab 焦点
	b.add_theme_font_override("font", FONT)
	b.add_theme_font_size_override("font_size", fs)
	b.add_theme_color_override("font_color", Color(0.96, 0.92, 0.82))
	b.add_theme_color_override("font_hover_color", Color(1.0, 0.95, 0.80))
	b.add_theme_color_override("font_pressed_color", Color(1.0, 0.86, 0.45))
	b.add_theme_stylebox_override("normal", _style(Color(0.13, 0.115, 0.10, 0.96), Color(0.42, 0.35, 0.25), 1, 4))
	b.add_theme_stylebox_override("hover", _style(Color(0.22, 0.18, 0.12, 0.98), Color(0.85, 0.66, 0.30), 1, 4))
	b.add_theme_stylebox_override("pressed", _style(Color(0.34, 0.26, 0.13, 0.98), Color(1.0, 0.84, 0.42), 2, 4))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	parent.add_child(b)
	return b

func _build_toggle() -> void:
	_toggle_btn = _mk_button(self, "AI 窗口 (F8)", TOGGLE_POS, TOGGLE_SIZE, 14)
	_toggle_btn.name = "AiOpsToggle"
	_toggle_btn.pressed.connect(_on_toggle_pressed)

func _build_panel() -> void:
	_panel = Panel.new()
	_panel.position = PANEL_POS
	_panel.size = PANEL_SIZE
	_panel.name = "AiOpsPanel"
	_panel.add_theme_stylebox_override("panel", _style(Color(0.055, 0.050, 0.045, 0.95), Color(0.52, 0.40, 0.24), 2, 6))
	add_child(_panel)
	_title_lbl = _mk_label(_panel, "AI 玩家 · 操作窗口（ai_ops 通道 · 0 Token · 不抢键鼠）", Vector2(12, 6), Vector2(512, 22), 15, Color(0.98, 0.90, 0.70))
	_mk_label(_panel, "F8 / 右上「AI 窗口」开合 ｜ 玩家 WASD/Q/F/1–8/空格/左键 照常生效（窗口不吞键）", Vector2(12, 27), Vector2(512, 18), 11, Color(0.72, 0.66, 0.55))
	_mk_label(_panel, "① 搭子状态（s0_status.json 同一 tick 函数 · 同 init · partner_mirror）", Vector2(12, 48), Vector2(512, 16), 11, Color(0.62, 0.80, 0.98))
	for i in STATE_KEYS.size():
		var k: String = STATE_KEYS[i]
		var d: Dictionary = _stat_def(k)
		var x := 12.0 + i * 129.0
		_stat_lbl[k] = _mk_label(_panel, "%s —" % d["label"], Vector2(x, 66), Vector2(124, 20), 14, Color(0.95, 0.90, 0.80))
		var bg := ColorRect.new()
		bg.position = Vector2(x, 88)
		bg.size = Vector2(120, 7)
		bg.color = Color(0.16, 0.14, 0.12)
		bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_panel.add_child(bg)
		var bar := ColorRect.new()
		bar.position = Vector2(x, 88)
		bar.size = Vector2(120, 7)
		bar.color = d["color"]
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_panel.add_child(bar)
		_stat_bars[k] = bar
	_mk_label(_panel, "② 当前意图 / 宏", Vector2(12, 104), Vector2(512, 16), 11, Color(0.62, 0.80, 0.98))
	_intent_lbl = _mk_label(_panel, "宏 — ｜ 执行意图 — ｜ pending 0", Vector2(12, 121), Vector2(512, 20), 13, Color(1.0, 0.86, 0.60))
	_mk_label(_panel, "③ 操作控件：6 宏 → MacroRunner.execute_direct（等价接包，不过网关）｜ 9 动词 → SchemaGate.VERBS 白名单", Vector2(12, 145), Vector2(512, 16), 11, Color(0.62, 0.80, 0.98))
	var macros: Array = runner.macro_names() if runner != null else []
	# 按 macros.json 顺序排 6 宏按钮
	for i in macros.size():
		var m := String(macros[i])
		var b := _mk_button(_panel, String(S0Hud.MACRO_SHORT.get(m, m)), Vector2(12 + i * 84.0, 164), Vector2(80, 28), 13)
		b.name = "Macro_" + m
		b.tooltip_text = m
		b.pressed.connect(_on_macro_pressed.bind(m))
		_macro_btns.append({"name": m, "btn": b})
	for i in SchemaGate.VERBS.size():
		var op := String(SchemaGate.VERBS[i])
		# 9 动词分两排（5 + 4），按钮宽 96 容得下 speak_pool，不出面板右边
		var vb := _mk_button(_panel, op, Vector2(14.0 + float(i % 5) * 100.0, 218.0 + float(int(i / 5)) * 30.0), Vector2(96, 26), 11)
		vb.name = "Verb_" + op
		vb.pressed.connect(_on_verb_pressed.bind(op))
		_verb_btns.append({"op": op, "btn": vb})
	_mk_label(_panel, "目标", Vector2(14, 285), Vector2(36, 22), 12, Color(0.86, 0.82, 0.70))
	_target_opt = OptionButton.new()
	_target_opt.name = "TargetOption"
	_target_opt.position = Vector2(52, 282)
	_target_opt.size = Vector2(188, 28)
	_target_opt.focus_mode = Control.FOCUS_NONE
	_target_opt.add_theme_font_override("font", FONT)
	_target_opt.add_theme_font_size_override("font_size", 12)
	_target_opt.add_theme_stylebox_override("normal", _style(Color(0.13, 0.115, 0.10, 0.96), Color(0.42, 0.35, 0.25), 1, 4))
	_target_opt.add_theme_stylebox_override("hover", _style(Color(0.22, 0.18, 0.12, 0.98), Color(0.85, 0.66, 0.30), 1, 4))
	_target_opt.add_theme_stylebox_override("pressed", _style(Color(0.34, 0.26, 0.13, 0.98), Color(1.0, 0.84, 0.42), 2, 4))
	_target_opt.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	_target_opt.add_item("（无目标）", 0)
	_panel.add_child(_target_opt)
	_goal_opt = OptionButton.new()
	_goal_opt.name = "GoalOption"
	_goal_opt.position = Vector2(246, 282)
	_goal_opt.size = Vector2(154, 28)
	_goal_opt.focus_mode = Control.FOCUS_NONE
	_goal_opt.add_theme_font_override("font", FONT)
	_goal_opt.add_theme_font_size_override("font_size", 12)
	_goal_opt.add_theme_stylebox_override("normal", _style(Color(0.13, 0.115, 0.10, 0.96), Color(0.42, 0.35, 0.25), 1, 4))
	_goal_opt.add_theme_stylebox_override("hover", _style(Color(0.22, 0.18, 0.12, 0.98), Color(0.85, 0.66, 0.30), 1, 4))
	_goal_opt.add_theme_stylebox_override("pressed", _style(Color(0.34, 0.26, 0.13, 0.98), Color(1.0, 0.84, 0.42), 2, 4))
	_goal_opt.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	for i in GOAL_OPTS.size():
		_goal_opt.add_item(String((GOAL_OPTS[i] as Dictionary)["label"]), i)
	_panel.add_child(_goal_opt)
	_plan_btn = _mk_button(_panel, "最优路径", Vector2(406, 282), Vector2(116, 28), 13)
	_plan_btn.name = "PlanBestButton"
	_plan_btn.pressed.connect(_on_plan_pressed)
	_echo_lbl = _mk_label(_panel, "上次：—", Vector2(12, 313), Vector2(512, 20), 12, Color(0.92, 0.88, 0.76))
	_mk_label(_panel, "④ 操作流水（最近 %d 条 · op → 结果 → 耗时 ms · 带 src）" % FLOW_MAX_LINES, Vector2(12, 335), Vector2(512, 16), 11, Color(0.62, 0.80, 0.98))
	_flow_lbl = _mk_label(_panel, "", Vector2(12, 353), Vector2(512, 142), 10, Color(0.88, 0.86, 0.78))
	_flow_lbl.vertical_alignment = VERTICAL_ALIGNMENT_TOP

func _stat_def(key: String) -> Dictionary:
	for d in S0Hud.STAT_DEFS:
		if String((d as Dictionary)["key"]) == key:
			return d
	return {"key": key, "label": key, "color": Color.WHITE, "max": 100.0}

# ---------------------------------------------------------------- 开合

func is_open() -> bool:
	return _panel != null and _panel.visible

func open(via: String = "api") -> void:
	_ensure_panel()
	if _panel.visible:
		return
	_panel.visible = true
	_open_count += 1
	_toggle_log.append({"t_ms": Time.get_ticks_msec(), "open": true, "via": via})
	_rebuild_targets()
	_refresh(true)

func close(via: String = "api") -> void:
	if _panel == null or not _panel.visible:
		return
	_panel.visible = false
	_toggle_log.append({"t_ms": Time.get_ticks_msec(), "open": false, "via": via})

func toggle(via: String = "api") -> void:
	if is_open():
		close(via)
	else:
		open(via)

func _on_toggle_pressed() -> void:
	toggle("button")

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var k: InputEventKey = event
		var key: int = k.physical_keycode if k.physical_keycode != 0 else k.keycode
		if key == KEY_F8:
			toggle("key_F8")
			get_viewport().set_input_as_handled()   # 只消费 F8；其余按键不拦、不吞

# ---------------------------------------------------------------- 控件动作

func _selected_target_id() -> String:
	if _target_opt == null:
		return ""
	var idx := _target_opt.selected
	if _target_ids.is_empty() or idx < 0 or idx >= _target_ids.size():
		return ""
	return String(_target_ids[idx])

func select_target_id(tid: String) -> bool:
	_rebuild_targets()
	for i in _target_ids.size():
		if String(_target_ids[i]) == tid:
			_target_opt.select(i)
			return true
	return false

func select_goal(goal: String) -> bool:
	for i in GOAL_OPTS.size():
		if String((GOAL_OPTS[i] as Dictionary)["id"]) == goal:
			_goal_opt.select(i)
			return true
	return false

func _selected_goal() -> String:
	var idx := _goal_opt.selected if _goal_opt != null else 0
	if idx < 0 or idx >= GOAL_OPTS.size():
		idx = 0
	return String((GOAL_OPTS[idx] as Dictionary)["id"])

func macro_button(name: String) -> Button:
	for d in _macro_btns:
		if String((d as Dictionary)["name"]) == name:
			return (d as Dictionary)["btn"] as Button
	return null

func verb_button(op: String) -> Button:
	for d in _verb_btns:
		if String((d as Dictionary)["op"]) == op:
			return (d as Dictionary)["btn"] as Button
	return null

func toggle_button() -> Button:
	return _toggle_btn

func plan_button() -> Button:
	return _plan_btn

func target_option() -> OptionButton:
	return _target_opt

func goal_option() -> OptionButton:
	return _goal_opt

func _on_macro_pressed(macro_name: String) -> void:
	if ai_ops == null:
		return
	var args := {"src": "macro", "where": "window_macro"}
	var tid := _selected_target_id()
	if macro_name == "M_GATHER" or macro_name == "M_ATTACK":
		args["target"] = tid
	var r: Dictionary = ai_ops.macro_execute(macro_name, args)
	_clicks.append({"t_ms": Time.get_ticks_msec(), "kind": "macro", "name": macro_name, "target": tid, "ok": bool(r.get("ok", false)), "result": String(r.get("result", "")), "text": String(r.get("text", ""))})
	_refresh(true)

func _on_verb_pressed(op: String) -> void:
	if ai_ops == null:
		return
	var args := {"from": "window"}
	var tid := _selected_target_id()
	match op:
		"move_to":
			if tid != "":
				args["target"] = tid
			else:
				args["point"] = [640.0, 372.0]   # 无目标时：直连到画面中心空地
		"interact":
			if tid != "":
				args["target"] = tid
			if tid == "" or tid == "player_01":
				args["item"] = "berry"
		"attack", "pickup", "equip", "place", "drop":
			args["target"] = tid
		"wait":
			pass
		"speak_pool":
			args["scene"] = "idle"
		_:
			args["target"] = tid
	var r: Dictionary = ai_ops.op_execute(op, args)
	_clicks.append({"t_ms": Time.get_ticks_msec(), "kind": "op", "name": op, "target": tid, "ok": bool(r.get("ok", false)), "result": String(r.get("result", "")), "text": String(r.get("text", ""))})
	_refresh(true)

func _on_plan_pressed() -> void:
	if ai_ops == null:
		return
	var g := _selected_goal()
	var args := {}
	if g == "gather_nearest":
		args["sub"] = "any"
	var r: Dictionary = ai_ops.plan_best(g, args)
	_clicks.append({"t_ms": Time.get_ticks_msec(), "kind": "plan_best", "name": g, "target": String(r.get("target", "")), "ok": bool(r.get("ok", false)), "result": String(r.get("result", "")), "text": String(r.get("chosen_reason", r.get("text", "")))})
	_refresh(true)

# ---------------------------------------------------------------- 刷新

func _process(_delta: float) -> void:
	if _panel != null and _panel.visible:
		_refresh(false)

func _rebuild_targets() -> void:
	if _target_opt == null:
		return
	var keep := _selected_target_id()
	var ids: Array = [""]
	var texts: Array = ["（无目标）"]
	if api != null:
		var all: Array = []
		for e in api.all():
			if e != null and is_instance_valid(e):
				all.append(String(e.id))
		all.sort()
		for id in all:
			var e2: Entity = api.get_entity(id)
			if e2 == null:
				continue
			var disp: String = String(id)
			if e2.is_in_group("player") or e2.get("entity_kind") == "player":
				disp = "玩家 %s" % id
			elif e2.get("entity_kind") == "partner":
				disp = "搭子 %s" % id
			elif e2.get("subkind") != null:
				disp = "%s · %s" % [id, ResourceNames.entity_label(id, String(e2.get("subkind")))]
			ids.append(id)
			texts.append(disp)
	_target_ids = ids
	_target_opt.clear()
	for i in ids.size():
		_target_opt.add_item(String(texts[i]), i)
	var sel := 0
	for i in ids.size():
		if String(ids[i]) == keep:
			sel = i
			break
	_target_opt.select(sel)

func _refresh(force: bool) -> void:
	if _panel == null:
		return
	var now := Time.get_ticks_msec()
	if not force and now - _last_update_ms < 120:
		return
	_last_update_ms = now
	# ① 状态四格：读搭子真实 state（与玩家同一 tick 函数、同一 init、同一张表）
	if partner != null and is_instance_valid(partner):
		var st: Dictionary = partner.state
		for k in STATE_KEYS:
			var v := float(st.get(k, 0.0))
			var d: Dictionary = _stat_def(k)
			var txt := ""
			if k == "temp":
				txt = "%s %.1f℃" % [d["label"], v]
			else:
				txt = "%s %d/%d" % [d["label"], int(round(v)), int(round(tables.stat_max(k)))]
			var l: Label = _stat_lbl[k]
			if l != null and l.text != txt:
				l.text = txt
			var bar: ColorRect = _stat_bars[k]
			if bar != null:
				var ratio := clampf(v / maxf(0.01, float(d["max"])), 0.0, 1.0)
				bar.size.x = maxf(2.0, 120.0 * ratio)
	# ② 当前意图/宏
	var macro_name := partner.get_macro() if partner != null and is_instance_valid(partner) else "—"
	var active_intent := runner.active_job_intent() if runner != null else ""
	var pending_n := 0
	if runner != null and runner.gateway != null:
		pending_n = runner.gateway.pending.size()
	var itxt := "宏 %s（%s）｜ 执行意图 %s ｜ pending %d" % [macro_name, String(S0Hud.MACRO_SHORT.get(macro_name, "—")), (active_intent if active_intent != "" else "（空闲）"), pending_n]
	if _intent_lbl != null and _intent_lbl.text != itxt:
		_intent_lbl.text = itxt
	# ④ 操作流水最近 12 条（与 ops_log 同源）
	var lines: Array = []
	if ai_ops != null:
		var recent: Array = ai_ops.ops_log_recent(FLOW_MAX_LINES)
		for e in recent:
			var ed: Dictionary = e
			lines.append("#%d %s→%s %dms  %s  %s" % [int(ed.get("seq", 0)), String(ed.get("op", "")), String(ed.get("result", "")), int(ed.get("ms", 0)), String(ed.get("src", "")), String(ed.get("target", ""))])
	_flow_lines_shown = lines
	if _flow_lbl != null:
		var t := "\n".join(lines)
		if _flow_lbl.text != t:
			_flow_lbl.text = t
	# 回显
	if _echo_lbl != null and ai_ops != null and not ai_ops.last_result.is_empty():
		var lr: Dictionary = ai_ops.last_result
		var head := "上次：%s → %s（%d ms · src=%s）%s" % [String(lr.get("op", lr.get("macro", "plan_best"))), String(lr.get("result", "")), int(lr.get("ms", 0)), String(lr.get("src", "")), (" ｜ " + String(lr.get("text", "")))]
		if head.length() > 68:
			head = head.substr(0, 68) + "…"
		if _echo_lbl.text != head:
			_echo_lbl.text = head

# ---------------------------------------------------------------- 测试/证据接口

func get_stat_text(key: String) -> String:
	var l: Label = _stat_lbl.get(key, null)
	return l.text if l != null else ""

func get_intent_text() -> String:
	return _intent_lbl.text if _intent_lbl != null else ""

func get_echo_text() -> String:
	return _echo_lbl.text if _echo_lbl != null else ""

func get_flow_lines() -> Array:
	return _flow_lines_shown.duplicate()

func get_toggle_log() -> Array:
	return _toggle_log.duplicate(true)

func get_clicks() -> Array:
	return _clicks.duplicate(true)

func snapshot() -> Dictionary:
	return {
		"open": is_open(), "open_count": _open_count, "toggle_log": _toggle_log.duplicate(true), "clicks": _clicks.duplicate(true),
		"stat_text": {"hp": get_stat_text("hp"), "hunger": get_stat_text("hunger"), "stamina": get_stat_text("stamina"), "temp": get_stat_text("temp")},
		"intent_text": get_intent_text(), "echo_text": get_echo_text(), "flow_lines": _flow_lines_shown.duplicate(),
		"panel_visible": _panel.visible if _panel != null else false, "panel_built": _panel != null, "toggle_button_visible": _toggle_btn.visible if _toggle_btn != null else false,
		"macro_buttons": _macro_btns.map(func(d: Dictionary) -> String: return String(d["name"])),
		"verb_buttons": _verb_btns.map(func(d: Dictionary) -> String: return String(d["op"])),
		"targets": _target_ids.duplicate(), "selected_target": _selected_target_id(), "selected_goal": _selected_goal(),
	}