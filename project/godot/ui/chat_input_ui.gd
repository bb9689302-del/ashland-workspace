class_name ChatInputUi
extends CanvasLayer
## S1-A D13b · 聊天输入窗 + 历史面板（GLM 回执 A-069-GLM §6；施工单 D13b；LAW-1502 S1-A #6）
##
## 口径（D13a 既有行为保留，除下方明确改动）：
##  - Enter 开/关同键：关闭态 Enter 打开；开启态 Enter 有文字=提交且不关窗；开启态 Enter 为空=关窗；Esc 关窗。
##  - 历史面板：打开时在输入条上方显示最近 history_max 条（玩家/搭子分色气泡）；本会话内存历史；关窗保留，clear_history() 新档清空。
##  - 面板内容只显示：不调用 dialogue_context、不改 aliveness 轮次上下文，绝不进 prompt（观测只接 aliveness 既有 truth_applied / fallback_recorded 信号）。
##  - 等待态：提交后显示 waiting_text；同步沿用现有 aliveness/fallback_pool ack 机制（不另起 ack）；回复到达高亮最新一条搭子气泡；超时灰字 timeout_text。
##  - 超时判定接 aliveness 现成 chat 层 deadline（不另起一套计时）；本窗不自建定时器。
##  - 双击历史条目 = 文本复制进输入框（不直接发送）。
##  - placeholder「跟搭子说点什么…（Enter 发送 / Esc 取消）」；max_length=50，超长截断并提示「最多 50 字」。
##  - 提交唯一入口：aliveness.say_player(text)（L3 chat 同一通道，不直连 gateway）。
##  - 死亡态（death.is_dead()）拒开；输入态游戏键挂起（input_locked），关窗恢复；控件懒建（open() 首次才建）。

signal opened
signal submitted(rec: Dictionary)
signal cancelled(rec: Dictionary)

const FONT := preload("res://assets/fonts/LXGWWenKai-Regular.ttf")
const PLACEHOLDER := "跟搭子说点什么…（Enter 发送 / Esc 取消）"
const MAX_LEN := 50
const TOO_LONG_TIP := "最多 50 字"
const PANEL_W := 560.0
const PANEL_MIN_W := 220.0
const SIDE_MARGIN := 40.0
const PANEL_H := 38.0
const BOTTOM_MARGIN := 96.0
const PAD_X := 10.0
const PAD_Y := 5.0
const TIP_H := 20.0
const TIP_GAP := 4.0
const TIP_MS := 1500
const FONT_SIZE := 15
const TIP_FONT_SIZE := 12
const COL_BG := Color(0.075, 0.065, 0.075, 0.94)
const COL_BORDER := Color(0.72, 0.56, 0.34, 0.95)
const COL_TEXT := Color(0.93, 0.88, 0.78, 1.0)
const COL_DIM := Color(0.72, 0.66, 0.55, 1.0)
const COL_TIMEOUT := Color(0.62, 0.58, 0.60, 1.0)
const COL_TIP := Color(0.98, 0.74, 0.38, 1.0)

## 键位：Enter（GLM A-068-GLM §1.1 已定；0 = 不绑键）
var toggle_keycode: int = KEY_ENTER
var aliveness: Aliveness = null
var event_v0: EventV0 = null
var partner: PartnerEntity = null
var player: PlayerEntity = null
var death: DeathManager = null

## 记账（测试 / 证据）
var open_count: int = 0
var submit_count: int = 0
var cancel_count: int = 0
var empty_submit_count: int = 0
var truncated_count: int = 0
var refuse_count: int = 0
var submitted_log: Array = []
var cancel_log: Array = []
var refuse_log: Array = []
var last_submitted: Dictionary = {}
var tip_text: String = ""

## D13b 历史面板（本会话内存；role: player / partner / waiting / timeout）
## 条目：{role: String, text: String, round: int, highlight: bool}
var history: Array = []

var _open: bool = false
var _built: bool = false
var _panel: Panel = null
var _edit: LineEdit = null
var _tip: Label = null
var _hist_scroll: ScrollContainer = null
var _hist_box: VBoxContainer = null
var _tip_until_ms: int = 0
var _seen_len: int = 0

# ---- 表现层参数（s1_visual.json::chat，缺键回退表内缺省值）
var _history_max: int = 20
var _col_player: Color = Color("#D9E8FF")
var _col_partner: Color = Color("#FFD9A8")
var _waiting_text: String = "搭子正在想…"
var _timeout_text: String = "（它走神了，没接上话）"
var _panel_max_h: float = 260.0
var _row_h: float = 26.0
var _row_gap: float = 4.0

func _ready() -> void:
	layer = 7
	visible = false

func configure(p_aliveness: Aliveness, p_partner: PartnerEntity, p_player: Entity, p_event_v0: EventV0 = null, p_death: DeathManager = null) -> void:
	aliveness = p_aliveness
	partner = p_partner
	player = p_player as PlayerEntity
	event_v0 = p_event_v0
	death = p_death
	# D13b：观测回复到达 / 超时（只接既有信号，不改 aliveness 轮次上下文）
	if aliveness != null and is_instance_valid(aliveness):
		if aliveness.has_signal("truth_applied") and not aliveness.truth_applied.is_connected(_on_alive_truth):
			aliveness.truth_applied.connect(_on_alive_truth)
		if aliveness.has_signal("fallback_recorded") and not aliveness.fallback_recorded.is_connected(_on_alive_fallback):
			aliveness.fallback_recorded.connect(_on_alive_fallback)

func is_open() -> bool:
	return _open

func is_built() -> bool:
	return _built

# ---------------------------------------------------------------- 读表

func _chat_str(key: String, fb: String) -> String:
	return GameTables.get_shared().visual_str(["chat", key], fb)

func _chat_num(key: String, fb: float) -> float:
	return GameTables.get_shared().visual_num(["chat", key], fb)

func _load_chat_cfg() -> void:
	_history_max = maxi(1, int(_chat_num("history_max", 20.0)))
	_waiting_text = _chat_str("waiting_text", "搭子正在想…")
	_timeout_text = _chat_str("timeout_text", "（它走神了，没接上话）")
	_panel_max_h = maxf(0.0, _chat_num("panel_max_h", 260.0))
	_row_h = maxf(16.0, _chat_num("row_h", 26.0))
	_row_gap = maxf(0.0, _chat_num("row_gap", 4.0))
	var p_hex := _chat_str("bubble_player_color", "#D9E8FF")
	var a_hex := _chat_str("bubble_partner_color", "#FFD9A8")
	if Color.html_is_valid(p_hex):
		_col_player = Color.html(p_hex)
	if Color.html_is_valid(a_hex):
		_col_partner = Color.html(a_hex)

func _style(bg: Color, border: Color, bw: int = 1, radius: int = 5) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(bw)
	sb.set_corner_radius_all(radius)
	sb.shadow_color = Color(0.0, 0.0, 0.0, 0.45)
	sb.shadow_size = 6
	return sb

func _ensure_built() -> void:
	if _built:
		return
	_built = true
	_load_chat_cfg()
	var root := Control.new()
	root.name = "ChatInputRoot"
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	# 历史面板（输入条上方；懒建，与输入条同一 root）
	_hist_scroll = ScrollContainer.new()
	_hist_scroll.name = "ChatHistory"
	_hist_scroll.mouse_filter = Control.MOUSE_FILTER_STOP
	_hist_scroll.visible = false
	root.add_child(_hist_scroll)
	_hist_box = VBoxContainer.new()
	_hist_box.name = "ChatHistoryBox"
	_hist_box.add_theme_constant_override("separation", int(_row_gap))
	_hist_scroll.add_child(_hist_box)
	_tip = Label.new()
	_tip.name = "ChatTip"
	_tip.text = ""
	_tip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tip.add_theme_font_override("font", FONT)
	_tip.add_theme_font_size_override("font_size", TIP_FONT_SIZE)
	_tip.add_theme_color_override("font_color", COL_TIP)
	_tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(_tip)
	_panel = Panel.new()
	_panel.name = "ChatInputBar"
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_panel.add_theme_stylebox_override("panel", _style(COL_BG, COL_BORDER, 2, 6))
	root.add_child(_panel)
	_edit = LineEdit.new()
	_edit.name = "ChatLineEdit"
	_edit.placeholder_text = PLACEHOLDER
	_edit.max_length = MAX_LEN
	_edit.context_menu_enabled = false
	_edit.caret_blink = true
	_edit.select_all_on_focus = false
	# 4.4+ 编辑态（editing）：默认 Enter 提交后会退出编辑态 → 下一次 Enter 只“恢复编辑”不提交（实测会吞键）；
	# 本窗提交/空串后都由自己管理开关，置 true 保持编辑态，避免吞 Enter。
	_edit.keep_editing_on_text_submit = true
	_edit.add_theme_font_override("font", FONT)
	_edit.add_theme_font_size_override("font_size", FONT_SIZE)
	_edit.add_theme_color_override("font_color", COL_TEXT)
	_edit.add_theme_color_override("font_placeholder_color", COL_DIM)
	_edit.add_theme_stylebox_override("normal", _style(Color(0.10, 0.09, 0.09, 0.98), Color(0.42, 0.35, 0.25), 1, 4))
	_edit.add_theme_stylebox_override("focus", _style(Color(0.13, 0.11, 0.09, 0.98), Color(0.95, 0.76, 0.42), 1, 4))
	_edit.text_changed.connect(_on_text_changed)
	_edit.text_submitted.connect(_on_text_submitted)
	_edit.gui_input.connect(_on_edit_gui_input)
	_panel.add_child(_edit)
	_rebuild_panel()

func _layout() -> void:
	var vp := Vector2(1280.0, 720.0)
	if is_inside_tree():
		vp = get_viewport().get_visible_rect().size
	var w: float = minf(PANEL_W, maxf(PANEL_MIN_W, vp.x - SIDE_MARGIN))
	var x: float = (vp.x - w) * 0.5
	var y: float = maxf(0.0, vp.y - BOTTOM_MARGIN - PANEL_H)
	_panel.position = Vector2(x, y)
	_panel.size = Vector2(w, PANEL_H)
	_edit.position = Vector2(PAD_X, PAD_Y)
	_edit.size = Vector2(w - PAD_X * 2.0, PANEL_H - PAD_Y * 2.0)
	# 历史面板高度：按条目行高求和，封顶 panel_max_h
	var n := history.size()
	var hist_h := 0.0
	if n > 0:
		hist_h = minf(_panel_max_h, n * _row_h + maxi(0, n - 1) * _row_gap)
	if _hist_scroll != null:
		_hist_scroll.visible = n > 0
		_hist_scroll.position = Vector2(x, maxf(0.0, y - hist_h - TIP_GAP))
		_hist_scroll.size = Vector2(w, hist_h)
		_hist_box.custom_minimum_size = Vector2(w, 0.0)
		_hist_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if _tip != null:
		var tip_y := y - TIP_H - TIP_GAP
		if n > 0:
			tip_y = maxf(0.0, y - hist_h - TIP_GAP - TIP_H - TIP_GAP)
		_tip.position = Vector2(x, tip_y)
		_tip.size = Vector2(w, TIP_H)

func _show_tip(t: String) -> void:
	tip_text = t
	_tip_until_ms = Time.get_ticks_msec() + TIP_MS
	if _tip != null:
		_tip.text = t

## 长度阈值检测：max_length 让 LineEdit 静默截断（程序性 insert_text_at_caret / text= 不发 text_changed）→ 轮询补「最多 50 字」提示
func _note_len(l: int) -> void:
	if l > _seen_len and l >= MAX_LEN:
		truncated_count += 1
		_show_tip(TOO_LONG_TIP)
	_seen_len = l

func _process(_delta: float) -> void:
	if _open and _edit != null:
		_note_len(_edit.text.length())
	if _open and _tip_until_ms > 0 and Time.get_ticks_msec() >= _tip_until_ms:
		_tip_until_ms = 0
		tip_text = ""
		if _tip != null:
			_tip.text = ""

# ---------------------------------------------------------------- 历史面板

## 追加一条历史（超 history_max 丢最旧；waiting 不计入持久条数上限）
func _append_entry(entry: Dictionary) -> void:
	history.append(entry)
	var persistent := 0
	for e in history:
		if String((e as Dictionary).get("role", "")) != "waiting":
			persistent += 1
	while persistent > _history_max:
		for i in range(history.size()):
			if String((history[i] as Dictionary).get("role", "")) != "waiting":
				history.pop_front()
				persistent -= 1
				break
		if history.is_empty():
			break

func _remove_waiting() -> void:
	for i in range(history.size() - 1, -1, -1):
		if String((history[i] as Dictionary).get("role", "")) == "waiting":
			history.remove_at(i)

func _last_partner_index() -> int:
	for i in range(history.size() - 1, -1, -1):
		if String((history[i] as Dictionary).get("role", "")) == "partner":
			return i
	return -1

func _rebuild_panel() -> void:
	if _hist_box == null:
		return
	for c in _hist_box.get_children():
		c.queue_free()
	var last_p := _last_partner_index()
	for i in range(history.size()):
		var e: Dictionary = history[i]
		var role := String(e.get("role", ""))
		var row := Label.new()
		row.text = String(e.get("text", ""))
		row.custom_minimum_size = Vector2(0, _row_h)
		row.autowrap_mode = TextServer.AUTOWRAP_OFF
		row.clip_text = true
		row.mouse_filter = Control.MOUSE_FILTER_STOP
		row.add_theme_font_override("font", FONT)
		row.add_theme_font_size_override("font_size", FONT_SIZE)
		var col := COL_DIM
		match role:
			"player":
				col = _col_player
				row.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			"partner":
				var hl := bool(e.get("highlight", false)) or i == last_p
				col = _col_partner if hl else _col_partner.darkened(0.55)
				row.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
			"waiting":
				col = COL_DIM
				row.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
			"timeout":
				col = COL_TIMEOUT
				row.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		row.add_theme_color_override("font_color", col)
		var entry_copy := e.duplicate(true)
		row.set_meta("chat_entry", entry_copy)
		row.gui_input.connect(_on_row_gui_input.bind(entry_copy))
		_hist_box.add_child(row)
	_layout()

## 双击历史条目：文本复制进输入框（不直接发送）
func _on_row_gui_input(event: InputEvent, entry: Dictionary) -> void:
	if not _open:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.double_click and mb.pressed:
			if _edit != null:
				_edit.text = String(entry.get("text", ""))
				_edit.caret_column = _edit.text.length()
				_edit.grab_focus()

func _is_chat_round(rec: Dictionary) -> bool:
	return String(rec.get("layer", "")) == "L3" and String(rec.get("kind", "")) == "chat"

## 观测搭子真话回复（L3 chat）：替换等待行 → 追加搭子气泡并高亮最新
func _on_alive_truth(rec: Dictionary) -> void:
	if not _is_chat_round(rec):
		return
	var line := String(rec.get("text", ""))
	if line == "":
		return
	_remove_waiting()
	_append_entry({"role": "partner", "text": line, "round": int(rec.get("round", -1)), "highlight": true})
	_rebuild_panel()

## 观测兜底 / 超时（L3 chat）：R_TIMEOUT → 灰字超时行；其余兜底句按搭子气泡入面板
func _on_alive_fallback(rec: Dictionary) -> void:
	if not _is_chat_round(rec):
		return
	var reason := String(rec.get("reason", rec.get("reason_code", "")))
	_remove_waiting()
	if reason == "R_TIMEOUT":
		_append_entry({"role": "timeout", "text": _timeout_text, "round": int(rec.get("round", -1)), "highlight": false})
	else:
		var sent := String(rec.get("fallback_sentence", ""))
		if sent != "":
			_append_entry({"role": "partner", "text": sent, "round": int(rec.get("round", -1)), "highlight": false})
	_rebuild_panel()

## 新档 / 重开一局由 main 调用：清空本会话内存历史并重建面板
func clear_history() -> void:
	history.clear()
	_rebuild_panel()

## 测试 / 证据用：历史副本（不含内部控件）
func get_history() -> Array:
	return history.duplicate(true)

func get_history_panel() -> ScrollContainer:
	return _hist_scroll

# ---------------------------------------------------------------- 开关 / 提交

## 打开输入条（死亡态拒开；返回是否已打开）
func open(via: String = "key") -> bool:
	if _open:
		return true
	if death != null and is_instance_valid(death) and death.is_dead():
		refuse_count += 1
		refuse_log.append({"ts": FrameworkLogWriter.now_iso8601(), "t_ms": Time.get_ticks_msec(), "via": via, "reason": "dead"})
		return false
	_ensure_built()
	_layout()
	_open = true
	visible = true
	open_count += 1
	# 输入时角色静止（WASD 直读 Input，必须挂起玩家走位；世界不暂停：搭子照常干活、时间照走）
	if player != null and is_instance_valid(player):
		player.cancel_move_target()
		player.input_locked = true
	_edit.text = ""
	_edit.caret_column = 0
	_seen_len = 0
	tip_text = ""
	_tip_until_ms = 0
	_tip.text = ""
	_edit.grab_focus()
	if _edit.is_inside_tree() and _edit.has_method("edit"):
		_edit.edit()
	if _edit != null and not _edit.has_focus() and is_inside_tree():
		# 极端帧（同一帧内刚失焦）兜底：下一帧再抢一次
		_edit.call_deferred("grab_focus")
	opened.emit()
	return true

func close(via: String = "api") -> void:
	_open = false
	visible = false
	_tip_until_ms = 0
	tip_text = ""
	_seen_len = 0
	if _tip != null:
		_tip.text = ""
	if _edit != null:
		_edit.release_focus()
		_edit.text = ""
	# 关窗恢复玩家走位（死亡/重开也走 close → 复位锁；死亡态禁操作由 InputMapLayer/PlayerEntity.dead 各自拦）
	if player != null and is_instance_valid(player):
		player.input_locked = false

## 取消（Esc）：关窗、清空、不提交
func cancel(via: String = "esc") -> void:
	if not _open:
		return
	cancel_count += 1
	var rec := {"ts": FrameworkLogWriter.now_iso8601(), "t_ms": Time.get_ticks_msec(), "via": via, "text": String(_edit.text) if _edit != null else ""}
	cancel_log.append(rec)
	cancelled.emit(rec)
	close(via)

## 键位入口：Enter（含小键盘 Enter）开输入条；返回 true = 本键已被本窗消费
func try_toggle(event: InputEvent) -> bool:
	if toggle_keycode == 0 or not (event is InputEventKey):
		return false
	var ke := event as InputEventKey
	if not ke.pressed or ke.echo:
		return false
	var kc := ke.keycode if ke.keycode != 0 else ke.physical_keycode
	var pk := ke.physical_keycode
	var hit: bool = kc == toggle_keycode or pk == toggle_keycode or ((kc == KEY_KP_ENTER or pk == KEY_KP_ENTER) and toggle_keycode == KEY_ENTER)
	if not hit:
		return false
	if _open:
		# 已开：Enter 由 LineEdit.text_submitted 负责提交；落这里只兜底抢回焦点
		if _edit != null and not _edit.has_focus():
			_edit.grab_focus()
		return false
	open("key")
	return true

func _unhandled_input(event: InputEvent) -> void:
	if not _open:
		return
	if event is InputEventKey:
		var ke := event as InputEventKey
		if not ke.pressed or ke.echo:
			return
		var kc := ke.keycode if ke.keycode != 0 else ke.physical_keycode
		if kc == KEY_ESCAPE or ke.physical_keycode == KEY_ESCAPE:
			get_viewport().set_input_as_handled()
			cancel("esc")
		elif toggle_keycode != 0 and (kc == toggle_keycode or ke.physical_keycode == toggle_keycode or kc == KEY_KP_ENTER):
			get_viewport().set_input_as_handled()
			_on_text_submitted(_edit.text if _edit != null else "")

## 焦点不在 LineEdit 时 Esc / Enter 兜底走 gui_input（LineEdit 自己会用掉 text_submitted）
func _on_edit_gui_input(event: InputEvent) -> void:
	if not _open or not (event is InputEventKey):
		return
	var ke := event as InputEventKey
	if not ke.pressed or ke.echo:
		return
	var kc := ke.keycode if ke.keycode != 0 else ke.physical_keycode
	if kc == KEY_ESCAPE or ke.physical_keycode == KEY_ESCAPE:
		_edit.accept_event()
		cancel("esc")
		return
	# 已达上限还继续敲字：LineEdit 自带 max_length 截断但不改文本 → 这里补提示「最多 50 字」
	if ke.unicode >= 32 and _edit.text.length() >= MAX_LEN and _edit.get_selected_text() == "":
		_edit.accept_event()
		truncated_count += 1
		_show_tip(TOO_LONG_TIP)

func _on_text_changed(new_text: String) -> void:
	if _edit == null:
		return
	if new_text.length() > MAX_LEN:
		var cut := new_text.substr(0, MAX_LEN)
		_seen_len = cut.length()
		_edit.set_text(cut)
		_edit.caret_column = cut.length()
		truncated_count += 1
		_show_tip(TOO_LONG_TIP)
		return
	_note_len(new_text.length())

## Enter 提交：trim 后空串 → 关窗（D13b §3：开启态 Enter 且为空=关窗）；非空 → aliveness.say_player(text) → 清空保留焦点不关窗
func _on_text_submitted(text: String) -> void:
	if not _open:
		return
	var t := text
	if t.length() > MAX_LEN:
		t = t.substr(0, MAX_LEN)
		truncated_count += 1
		_show_tip(TOO_LONG_TIP)
	var s := t.strip_edges()
	if s == "":
		empty_submit_count += 1
		close("submit_empty")
		return
	_do_submit(s, "enter")

func _do_submit(s: String, via: String) -> void:
	var round_no := 0
	if aliveness != null and is_instance_valid(aliveness):
		round_no = aliveness.say_player(s)
	var rec := {"ts": FrameworkLogWriter.now_iso8601(), "t_ms": Time.get_ticks_msec(), "text": s, "len": s.length(), "via": via, "round": round_no}
	submit_count += 1
	last_submitted = rec
	submitted_log.append(rec)
	submitted.emit(rec)
	# D13b：玩家气泡入历史；有在途轮次则挂等待行（回复/超时由信号观测替换）
	_append_entry({"role": "player", "text": s, "round": round_no, "highlight": false})
	if round_no > 0:
		_append_entry({"role": "waiting", "text": _waiting_text, "round": round_no, "highlight": false})
	_rebuild_panel()
	# 发送后不自动关：清空输入框、保留焦点，可连续聊
	if _edit != null:
		_edit.text = ""
		_edit.grab_focus()

## 测试 / 证据用
func get_line_edit() -> LineEdit:
	return _edit

func get_panel() -> Panel:
	return _panel

func get_state() -> Dictionary:
	var last_partner := ""
	for i in range(history.size() - 1, -1, -1):
		if String((history[i] as Dictionary).get("role", "")) == "partner":
			last_partner = String((history[i] as Dictionary).get("text", ""))
			break
	return {
		"open": _open, "visible": visible, "built": _built,
		"placeholder": _edit.placeholder_text if _edit != null else "",
		"max_length": _edit.max_length if _edit != null else -1,
		"text": _edit.text if _edit != null else "",
		"has_focus": _edit.has_focus() if _edit != null else false,
		"tip": tip_text, "tip_label": _tip.text if _tip != null else "",
		"toggle_keycode": toggle_keycode,
		"open_count": open_count, "submit_count": submit_count, "cancel_count": cancel_count,
		"empty_submit_count": empty_submit_count, "truncated_count": truncated_count, "refuse_count": refuse_count,
		"history_count": history.size(),
		"history": history.duplicate(true),
		"last_partner": last_partner,
		"waiting_visible": history.any(func(e): return String((e as Dictionary).get("role", "")) == "waiting"),
		"chat_cfg": {"history_max": _history_max, "player_color": "#" + _col_player.to_html().substr(0, 6).to_lower(), "partner_color": "#" + _col_partner.to_html().substr(0, 6).to_lower(),
			"waiting_text": _waiting_text, "timeout_text": _timeout_text, "panel_max_h": _panel_max_h, "row_h": _row_h, "row_gap": _row_gap},
	}
