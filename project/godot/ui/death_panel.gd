class_name DeathPanel
extends CanvasLayer
## S0 WP9 批 2 · S0-03 死亡面板（三行读 project/config/death_panel.txt 键名不改；F-13「重开一局」入口）
## 显示：死亡瞬间弹出（hp=0 立即死亡态），三行：死因 / 当时缺的 / 下次；底部倒计时「X 秒后在营地复活」+ [重开一局] 按钮。
## 键名（death_panel.txt 原键名不改）：line1_death_cause / line2_missing / line3_advice；映射行 death_by_threat / death_by_cold / death_by_hunger。

signal restart_requested

const PANEL_RECT := Rect2(400.0, 168.0, 480.0, 372.0)

var visible_state: bool = false
var cause_key: String = ""
var _layer: Control = null
var _panel: Panel = null
var _line1: Label = null
var _line2: Label = null
var _line3: Label = null
var _respawn: Label = null
var _btn: Button = null
var _cause_tag: Label = null

func _ready() -> void:
	layer = 8
	visible = false
	_layer = Control.new()
	_layer.name = "DeathRoot"
	_layer.position = Vector2.ZERO
	_layer.size = Vector2(1280.0, 720.0)
	_layer.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_layer)
	var dim := ColorRect.new()
	dim.color = Color(0.07, 0.03, 0.05, 0.66)
	dim.position = Vector2.ZERO
	dim.size = Vector2(1280.0, 720.0)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_layer.add_child(dim)
	_panel = Panel.new()
	_panel.position = PANEL_RECT.position
	_panel.size = PANEL_RECT.size
	_layer.add_child(_panel)
	_cause_tag = _mk_label("死亡结算", Vector2(28.0, 18.0), Vector2(300.0, 22.0), 15, Color(0.72, 0.66, 0.60))
	_line1 = _mk_label("", Vector2(28.0, 56.0), Vector2(424.0, 44.0), 26, Color(0.96, 0.42, 0.36))
	_line2 = _mk_label("", Vector2(28.0, 120.0), Vector2(424.0, 34.0), 19, Color(0.92, 0.88, 0.80))
	_line3 = _mk_label("", Vector2(28.0, 168.0), Vector2(424.0, 72.0), 16, Color(0.86, 0.80, 0.66))
	_line3.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_respawn = _mk_label("", Vector2(28.0, 250.0), Vector2(424.0, 28.0), 15, Color(0.72, 0.76, 0.72))
	_btn = Button.new()
	_btn.name = "RestartBtn"
	_btn.text = "重开一局"
	_btn.position = Vector2(28.0, 292.0)
	_btn.size = Vector2(200.0, 44.0)
	_btn.add_theme_font_size_override("font_size", 18)
	_btn.pressed.connect(func(): restart_requested.emit())
	_panel.add_child(_btn)
	_mk_label("（新档：第 1 天 0 秒，实体 22，背包 孢果×2）", Vector2(244.0, 304.0), Vector2(230.0, 24.0), 12, Color(0.62, 0.60, 0.58))

func _mk_label(text: String, pos: Vector2, sz: Vector2, fs: int, col: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.position = pos
	l.size = sz
	l.add_theme_font_size_override("font_size", fs)
	l.add_theme_color_override("font_color", col)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_child(l)
	return l

func show_panel(lines: Array, p_cause_key: String = "") -> void:
	cause_key = p_cause_key
	_line1.text = String(lines[0]) if lines.size() > 0 else ""
	_line2.text = String(lines[1]) if lines.size() > 1 else ""
	_line3.text = String(lines[2]) if lines.size() > 2 else ""
	visible_state = true
	visible = true

func hide_panel() -> void:
	visible_state = false
	visible = false

func set_respawn_text(t: String) -> void:
	if _respawn != null:
		_respawn.text = t

func press_restart() -> void:
	restart_requested.emit()

func get_state() -> Dictionary:
	return {"visible": visible_state, "cause_key": cause_key, "line1": _line1.text if _line1 != null else "", "line2": _line2.text if _line2 != null else "",
		"line3": _line3.text if _line3 != null else "", "respawn": _respawn.text if _respawn != null else "", "button": _btn.text if _btn != null else "",
		"button_rect": [PANEL_RECT.position.x + 28.0 + 100.0, PANEL_RECT.position.y + 292.0 + 22.0] if _btn != null else [0, 0], "lines": [_line1.text if _line1 != null else "", _line2.text if _line2 != null else "", _line3.text if _line3 != null else ""]}