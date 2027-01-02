class_name TokenLedgerUi
extends CanvasLayer
## S0 · Ark-A2：Token 消耗流水窗（明细可滚 + 本会话 / 本日汇总 + 清空本日需二次确认）
## 入口：屏幕按钮 [Token 流水]（右下角，纯按钮入口）。键位留口 toggle_keycode=0（待 GLM 定）。
## 数据源：gateway.ledger（TokenLedger → user://token_ledger.jsonl；行内只有 ts/provider/model/tokens/lat_ms/result/usage_missing/error，绝无 key/正文）。

const FONT := preload("res://assets/fonts/LXGWWenKai-Regular.ttf")
const TOGGLE_POS := Vector2(1138, 120)
const TOGGLE_SIZE := Vector2(128, 28)
const PANEL_POS := Vector2(292, 56)
const PANEL_SIZE := Vector2(656, 520)
const MAX_ROWS := 200
const ROWS_H := 330.0
const COL_TEXT := Color(0.96, 0.92, 0.82)
const COL_DIM := Color(0.72, 0.66, 0.55)
const COL_TITLE := Color(0.98, 0.90, 0.70)
const COL_OK := Color(0.62, 0.92, 0.70)
const COL_BAD := Color(0.98, 0.62, 0.56)
const COL_SEC := Color(0.62, 0.80, 0.98)
const COL_WARN := Color(1.0, 0.82, 0.50)

var gateway: ModelGateway = null
var ledger: TokenLedger = null
## 键位留口：0 = 未绑定（待 GLM 定 S0 操作规范）
var toggle_keycode: int = 0
var open_count: int = 0
var _confirm_clear: bool = false

var _panel: Panel = null
var _toggle_btn: Button = null
var _session_lbl: Label = null
var _today_lbl: Label = null
var _scroll: ScrollContainer = null
var _rows_box: VBoxContainer = null
var _status_lbl: Label = null
var _refresh_btn: Button = null
var _clear_btn: Button = null
var _close_btn: Button = null
var rows_shown: int = 0

func _ready() -> void:
	layer = 9
	_build_toggle()

func configure(p_gateway: ModelGateway) -> void:
	gateway = p_gateway
	ledger = p_gateway.ledger if p_gateway != null else null
	# 懒建面板：首次 open() 才建控件并 _refresh()（与 ModelConfigUi 一致，启动不往主场景树塞控件）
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

func _build_toggle() -> void:
	_toggle_btn = _mk_button(self, "Token 流水", TOGGLE_POS, TOGGLE_SIZE, 14)
	_toggle_btn.name = "TokenLedgerToggle"
	# S1-A #8：dev 入口默认不常驻 HUD；仅 EscMenu.show_dev_shortcut=true（测试期快捷入口）时露出
	_toggle_btn.visible = false
	_toggle_btn.pressed.connect(_on_toggle_pressed)

## S1-A #8：由 EscMenu.show_dev_shortcut 控制快捷入口显隐；open()/toggle() 程序化入口不受影响
func set_shortcut_visible(v: bool) -> void:
	if _toggle_btn != null:
		_toggle_btn.visible = v

func _build_panel() -> void:
	_panel = Panel.new()
	_panel.name = "TokenLedgerPanel"
	_panel.position = PANEL_POS
	_panel.size = PANEL_SIZE
	_panel.add_theme_stylebox_override("panel", _style(Color(0.055, 0.050, 0.045, 0.96), Color(0.52, 0.40, 0.24), 2, 6))
	add_child(_panel)
	_mk_label(_panel, "Token 消耗流水（user://token_ledger.jsonl · 绝不含 Key / prompt / 回复正文）", Vector2(12, 8), Vector2(632, 22), 15, COL_TITLE)
	_session_lbl = _mk_label(_panel, "本会话：—", Vector2(12, 34), Vector2(632, 20), 13, COL_SEC)
	_session_lbl.name = "SessionSummaryLabel"
	_today_lbl = _mk_label(_panel, "本日：—", Vector2(12, 56), Vector2(632, 20), 13, COL_WARN)
	_today_lbl.name = "TodaySummaryLabel"
	_scroll = ScrollContainer.new()
	_scroll.name = "LedgerScroll"
	_scroll.position = Vector2(12, 84)
	_scroll.size = Vector2(632, ROWS_H)
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_panel.add_child(_scroll)
	_rows_box = VBoxContainer.new()
	_rows_box.name = "LedgerRows"
	_rows_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_rows_box)
	var y := 84.0 + ROWS_H + 8.0
	_refresh_btn = _mk_button(_panel, "刷新", Vector2(12, y), Vector2(96, 30), 13)
	_refresh_btn.name = "LedgerRefreshButton"
	_refresh_btn.pressed.connect(_on_refresh_pressed)
	_clear_btn = _mk_button(_panel, "清空本日", Vector2(116, y), Vector2(150, 30), 13)
	_clear_btn.name = "LedgerClearButton"
	_clear_btn.pressed.connect(_on_clear_pressed)
	_close_btn = _mk_button(_panel, "关闭", Vector2(560, y), Vector2(84, 30), 13)
	_close_btn.name = "LedgerCloseButton"
	_close_btn.pressed.connect(close)
	y += 38.0
	_status_lbl = _mk_label(_panel, "就绪。", Vector2(12, y), Vector2(632, 20), 12, COL_DIM)
	_status_lbl.name = "LedgerStatusLabel"
	_status_lbl.clip_text = true
	_status_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS

func status_text() -> String:
	return _status_lbl.text if _status_lbl != null else ""

func _ensure_panel() -> void:
	if _panel == null:
		_build_panel()
		_panel.visible = false

func open(via: String = "api") -> void:
	_ensure_panel()
	_panel.visible = true
	open_count += 1
	_confirm_clear = false
	_refresh()
	_set_status("已打开（%s）。" % via, false)

func close() -> void:
	if _panel != null:
		_panel.visible = false
	_confirm_clear = false
	if _clear_btn != null:
		_clear_btn.text = "清空本日"

func is_open() -> bool:
	return _panel != null and _panel.visible

func toggle(via: String = "api") -> void:
	if is_open():
		close()
	else:
		open(via)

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

func _on_refresh_pressed() -> void:
	_refresh()
	_set_status("已刷新。", false)

func _on_clear_pressed() -> void:
	if ledger == null:
		return
	if not _confirm_clear:
		_confirm_clear = true
		_clear_btn.text = "再点一次确认清空"
		_set_status("将删除「本日」的全部流水行（其它日期保留）；再点一次确认。", true)
		return
	_confirm_clear = false
	_clear_btn.text = "清空本日"
	var n := ledger.clear_today()
	_refresh()
	_set_status("已清空本日流水 %d 行。" % n, false)

func _set_status(text: String, bad: bool = false) -> void:
	if _status_lbl != null:
		_status_lbl.text = text
		_status_lbl.add_theme_color_override("font_color", COL_BAD if bad else COL_OK)

static func fmt_agg(tag: String, a: Dictionary) -> String:
	return "%s：调用 %d 次（ok %d / timeout %d / error %d）｜ tokens 入 %d 出 %d 合计 %d｜usage_missing %d｜平均延迟 %d ms / 最大 %d ms" % [
		tag, int(a.get("calls", 0)), int(a.get("ok", 0)), int(a.get("timeout", 0)), int(a.get("error", 0)),
		int(a.get("prompt_tokens", 0)), int(a.get("completion_tokens", 0)), int(a.get("total_tokens", 0)),
		int(a.get("usage_missing", 0)),
		int(int(a.get("lat_ms_sum", 0)) / maxi(1, int(a.get("calls", 0)))), int(a.get("lat_ms_max", 0)),
	]

static func fmt_row(row: Dictionary) -> String:
	var ts := str(row.get("ts", ""))
	var hhmmss := ts.substr(11, 8) if ts.length() >= 19 else ts
	var res := str(row.get("result", ""))
	var flag := ""
	if bool(row.get("usage_missing", false)):
		flag = " ⚠usage_missing"
	var err := str(row.get("error", ""))
	if err != "":
		flag += " [" + err + "]"
	return "%s  %s/%s  in %d out %d tot %d  %d ms  %s%s" % [
		hhmmss, str(row.get("provider", "")), str(row.get("model", "")),
		int(row.get("prompt_tokens", 0)), int(row.get("completion_tokens", 0)), int(row.get("total_tokens", 0)),
		int(row.get("lat_ms", 0)), res, flag,
	]

func _refresh() -> void:
	if ledger == null or _panel == null:
		return
	var s := ledger.summary()
	_session_lbl.text = fmt_agg("本会话", s.get("session", {}))
	_today_lbl.text = fmt_agg("本日(" + str(s.get("today_date", "")) + ")", s.get("today", {}))
	for ch in _rows_box.get_children():
		_rows_box.remove_child(ch)
		ch.queue_free()
	var rows := ledger.read_rows(MAX_ROWS, true)
	rows_shown = rows.size()
	if rows.is_empty():
		var empty_lbl := Label.new()
		empty_lbl.text = "（本日暂无流水：真实推理请求后会在这里出现一行；--script/离线手动模式不产生行）"
		empty_lbl.add_theme_font_override("font", FONT)
		empty_lbl.add_theme_font_size_override("font_size", 12)
		empty_lbl.add_theme_color_override("font_color", COL_DIM)
		_rows_box.add_child(empty_lbl)
		return
	var i := rows.size() - 1
	var shown := 0
	while i >= 0 and shown < MAX_ROWS:
		var row: Dictionary = rows[i]
		var l := Label.new()
		l.text = fmt_row(row)
		l.add_theme_font_override("font", FONT)
		l.add_theme_font_size_override("font_size", 12)
		var col := COL_TEXT
		var res := str(row.get("result", ""))
		if res == "error":
			col = COL_BAD
		elif res == "timeout":
			col = COL_WARN
		elif bool(row.get("usage_missing", false)):
			col = COL_SEC
		l.add_theme_color_override("font_color", col)
		_rows_box.add_child(l)
		i -= 1
		shown += 1