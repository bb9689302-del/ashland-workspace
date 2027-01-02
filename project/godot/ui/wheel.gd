class_name CommandWheel
extends Control
## Q 轮盘（D2 / D12 非文字指令通路）：直连宏，0 Token。
## 跟随 → M_FOLLOW；待命 → M_HOLD；回营 → M_RETURN；守夜 → 守夜指派（S1-D，非宏：watch_duty）；停止 → M_HOLD。
## S1-D（LAW-1202 §S1-05）：4 → 5 扇区（跟随/待命/回营/守夜/停止），键位沿用 Q 轮盘，不加新键。

const FONT := preload("res://assets/fonts/LXGWWenKai-Regular.ttf")
const CENTER := Vector2(640.0, 368.0)
const R_INNER := 58.0
const R_OUTER := 196.0
const HALF_SPAN_DEG := 36.0
const PICK_EPS_DEG := 0.01   # 边界浮点容差：恰好落在扇界（如正下 90°）时归前一个扇区（54° 回营），不让 rad_to_deg 的 1e-6 漂移改判

const OPTIONS: Array = [
	{"index": 0, "id": "follow", "label": "跟随", "macro": "M_FOLLOW"},
	{"index": 1, "id": "hold", "label": "待命", "macro": "M_HOLD"},
	{"index": 2, "id": "return", "label": "回营", "macro": "M_RETURN"},
	{"index": 3, "id": "watch", "label": "守夜", "macro": "M_WATCH"},
	{"index": 4, "id": "stop", "label": "停止", "macro": "M_HOLD"},
]
## 五个扇形中心角（屏幕坐标，y 向下）：上=跟随，右上=待命，右下=回营，左下=守夜，左上=停止（均匀 72°）
const SECTOR_CENTER_DEG := [-90.0, -18.0, 54.0, 126.0, 198.0]

var is_open: bool = false
var hover_index: int = -1

func _ready() -> void:
	position = Vector2.ZERO
	size = Vector2(1280.0, 720.0)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false

func open() -> void:
	is_open = true
	hover_index = -1
	visible = true
	queue_redraw()

func close() -> void:
	is_open = false
	hover_index = -1
	visible = false

func set_hover(p: Vector2) -> void:
	var idx := _index_at(p)
	if idx != hover_index:
		hover_index = idx
		queue_redraw()

func _index_at(p: Vector2) -> int:
	var v := p - CENTER
	var d := v.length()
	if d < R_INNER or d > R_OUTER + 12.0:
		return -1
	var ang := rad_to_deg(v.angle())
	for i in SECTOR_CENTER_DEG.size():
		var diff := absf(wrapf(ang - SECTOR_CENTER_DEG[i], -180.0, 180.0))
		if diff <= HALF_SPAN_DEG + PICK_EPS_DEG:
			return i
	return -1

func pick_at(p: Vector2) -> Dictionary:
	var idx := _index_at(p)
	if idx < 0:
		return {}
	return OPTIONS[hover_index_guard(idx)]

func hover_index_guard(idx: int) -> int:
	return clampi(idx, 0, OPTIONS.size() - 1)

func option_count() -> int:
	return OPTIONS.size()

func _draw() -> void:
	if not is_open:
		return
	# 外圈暗化
	draw_circle(CENTER, R_OUTER + 98.0, Color(0.02, 0.02, 0.02, 0.55))
	draw_circle(CENTER, R_OUTER + 28.0, Color(0.07, 0.06, 0.05, 0.92))
	for i in OPTIONS.size():
		var mid_deg: float = SECTOR_CENTER_DEG[i]
		var a0 := deg_to_rad(mid_deg - HALF_SPAN_DEG + 2.0)
		var a1 := deg_to_rad(mid_deg + HALF_SPAN_DEG - 2.0)
		var col := Color(0.30, 0.25, 0.19, 0.96)
		if i == hover_index:
			col = Color(0.72, 0.52, 0.22, 0.98)
		draw_colored_polygon(_sector_poly(a0, a1), col)
		draw_arc(CENTER, R_OUTER, a0, a1, 24, Color(0.90, 0.74, 0.42, 0.85), 2.0)
		draw_arc(CENTER, R_INNER, a0, a1, 16, Color(0.90, 0.74, 0.42, 0.55), 1.5)
		var mid := deg_to_rad(mid_deg)
		var lp := CENTER + Vector2.from_angle(mid) * ((R_INNER + R_OUTER) * 0.5)
		var label := String(OPTIONS[i]["label"])
		var fs := 26
		var tw := FONT.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		draw_string(FONT, lp + Vector2(-tw * 0.5, 6.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1.0, 0.95, 0.82))
		var hint := String(OPTIONS[i]["macro"])
		var fs2 := 13
		var tw2 := FONT.get_string_size(hint, HORIZONTAL_ALIGNMENT_LEFT, -1, fs2).x
		draw_string(FONT, lp + Vector2(-tw2 * 0.5, 26.0), hint, HORIZONTAL_ALIGNMENT_LEFT, -1, fs2, Color(0.95, 0.86, 0.68, 0.85))
	# 中心圆
	draw_circle(CENTER, R_INNER - 4.0, Color(0.11, 0.09, 0.075, 0.98))
	draw_arc(CENTER, R_INNER - 4.0, 0.0, TAU, 32, Color(0.90, 0.74, 0.42, 0.9), 2.0)
	var t1 := "指令"
	var w1 := FONT.get_string_size(t1, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x
	draw_string(FONT, CENTER + Vector2(-w1 * 0.5, -2.0), t1, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(1.0, 0.92, 0.75))
	var t2 := "0 Token"
	var w2 := FONT.get_string_size(t2, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
	draw_string(FONT, CENTER + Vector2(-w2 * 0.5, 18.0), t2, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.80, 0.72, 0.58, 0.9))
	var t3 := "左键选择 ｜ 右键 / Q 取消"
	var w3 := FONT.get_string_size(t3, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
	draw_string(FONT, Vector2(CENTER.x - w3 * 0.5, CENTER.y - R_OUTER - 22.0), t3, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(0.95, 0.90, 0.80, 0.92))

func _sector_poly(a0: float, a1: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var steps := 14
	for i in steps + 1:
		var a := lerpf(a0, a1, float(i) / float(steps))
		pts.append(CENTER + Vector2.from_angle(a) * R_OUTER)
	for i in steps + 1:
		var a2 := lerpf(a1, a0, float(i) / float(steps))
		pts.append(CENTER + Vector2.from_angle(a2) * R_INNER)
	return pts