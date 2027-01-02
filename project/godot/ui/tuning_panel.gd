class_name TuningPanel
extends CanvasLayer

## 全局调校面板（host 需求 2026-12-27 A→B→C 之 C）
## · 仅调试模式创建（main.gd：OS.is_debug_build() 或 --tuning），F9 开关，默认隐藏
## · 可调：时间（日长/白天时段）、数值（移速/伤害/饱食/体力/夜寒）、刷新率（再生/刷怪/夜袭节奏）
## · 生效：写 TuningOverrides（内存 + user://），GameTables / EventV0 getter 下一 tick 即读到
## · 一键恢复默认：清覆写 + 删 user:// 文件；不改 config 判据表与 config 真源（数据分离照旧）
## · 缺键不崩：覆写层未命中回落真源；user:// 坏 JSON → 覆写表置空

const LAYER := 90          # whitelist:
const PANEL_W := 440.0     # whitelist:
const PANEL_X := 20.0      # whitelist:
const PANEL_Y := 60.0      # whitelist:
const SCROLL_H := 520.0    # whitelist:
const ROW_H := 24.0        # whitelist:
const SLIDER_W := 200.0    # whitelist:
const LABEL_W := 160.0     # whitelist:
const VAL_W := 110.0       # whitelist:
const TITLE_FS := 15       # whitelist:
const FS := 12             # whitelist:

## main.gd 注入（读默认日长/白天时长用；缺省回落常量）
var day_len_provider: Callable = Callable()
var daylight_provider: Callable = Callable()

var _root: PanelContainer = null
var _rows: Dictionary = {}

func _ready() -> void:
	layer = LAYER
	visible = false

func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.is_pressed() and not event.is_echo():
		if (event as InputEventKey).keycode == KEY_F9:
			visible = not visible
			if visible and _root == null:
				_build_ui()  # 懒构建：首次打开时再取默认值（此时 main 已注入 day_len/daylight provider）

# ================================================== UI

func _build_ui() -> void:
	_root = PanelContainer.new()
	_root.name = "TuningPanelRoot"
	_root.position = Vector2(PANEL_X, PANEL_Y)
	_root.custom_minimum_size = Vector2(PANEL_W, 0)
	add_child(_root)
	var vb := VBoxContainer.new()
	_root.add_child(vb)
	var title := Label.new()
	title.text = "全局调校面板（F9 开关 · 只写 user:// 覆盖，不改 config）"
	title.add_theme_font_size_override("font_size", TITLE_FS)
	vb.add_child(title)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(PANEL_W, SCROLL_H)
	vb.add_child(scroll)
	var list := VBoxContainer.new()
	scroll.add_child(list)
	for s in _specs():
		_add_row(list, s)
	var btn := Button.new()
	btn.text = "一键恢复默认（清覆写 + 删 user://）"
	btn.pressed.connect(_on_reset)
	vb.add_child(btn)

func _add_row(parent: Control, s: Dictionary) -> void:
	var row := HBoxContainer.new()
	row.custom_minimum_size = Vector2(0, ROW_H)
	parent.add_child(row)
	var lb := Label.new()
	lb.text = String(s["label"])
	lb.custom_minimum_size = Vector2(LABEL_W, 0)
	lb.add_theme_font_size_override("font_size", FS)
	row.add_child(lb)
	var sl := HSlider.new()
	sl.min_value = float(s["lo"])
	sl.max_value = float(s["hi"])
	sl.step = float(s["st"])
	sl.value = _current(s)
	sl.custom_minimum_size = Vector2(SLIDER_W, 0)
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(sl)
	var vl := Label.new()
	vl.custom_minimum_size = Vector2(VAL_W, 0)
	vl.add_theme_font_size_override("font_size", FS)
	row.add_child(vl)
	_rows[String(s["key"])] = {"slider": sl, "label": vl, "spec": s}
	sl.value_changed.connect(_on_slide.bind(String(s["key"])))
	_refresh_row(String(s["key"]))

func _on_slide(v: float, key: String) -> void:
	var row: Dictionary = _rows.get(key, {})
	if row.is_empty():
		return
	var s: Dictionary = row["spec"]
	var val := v
	if bool(s["is_int"]):
		val = float(int(round(v)))
	TuningOverrides.set_num(key, val)
	TuningOverrides.save_to_user()
	_refresh_row(key)

func _on_reset() -> void:
	TuningOverrides.reset_all()
	for key in _rows.keys():
		var row: Dictionary = _rows[key]
		var sl: HSlider = row["slider"]
		sl.set_value_no_signal(_current(row["spec"]))
		_refresh_row(String(key))

func _refresh_row(key: String) -> void:
	var row: Dictionary = _rows.get(key, {})
	if row.is_empty():
		return
	var s: Dictionary = row["spec"]
	var vl: Label = row["label"]
	var tag := "（覆写）" if TuningOverrides.has(key) else "（默认）"
	vl.text = "%s%s" % [_fmt(_current(s)), tag]

func _fmt(v: float) -> String:
	return "%.3f" if absf(v) < 1.0 else "%.1f"  # whitelist:

# ================================================== 数值源

func _spec(key: String, label: String, lo: float, hi: float, st: float, is_int: bool, def: float) -> Dictionary:
	return {"key": key, "label": label, "lo": lo, "hi": hi, "st": st, "is_int": is_int, "def": def}

func _current(s: Dictionary) -> float:
	var key := String(s["key"])
	if TuningOverrides.has(key):
		return TuningOverrides.num(key)
	return float(s["def"])

func _def_day_len() -> float:
	if day_len_provider.is_valid():
		return maxf(1.0, float(day_len_provider.call()))  # whitelist:
	return 480.0  # whitelist:

func _def_daylight() -> float:
	if daylight_provider.is_valid():
		return maxf(1.0, float(daylight_provider.call()))  # whitelist:
	return 300.0  # whitelist:

func _specs() -> Array:
	var t := GameTables.get_shared()
	var sp := t.map_threat_spawn_cfg()
	var out: Array = []
	# —— 时间 ——
	out.append(_spec("s0_event.day_cycle.day_length_s", "日长（秒）", 60.0, 1800.0, 10.0, false, _def_day_len()))  # whitelist:
	out.append(_spec("s0_event.day_cycle.daylight_s", "白天时长（秒）", 30.0, 1200.0, 10.0, false, _def_daylight()))  # whitelist:
	# —— 数值 ——
	out.append(_spec("s0_status.movement.player_px_s", "玩家移速", 30.0, 300.0, 5.0, false, t.movement_px_s("player")))  # whitelist:
	out.append(_spec("s0_status.movement.partner_px_s", "搭子移速", 30.0, 300.0, 5.0, false, t.movement_px_s("partner")))  # whitelist:
	out.append(_spec("s0_status.movement.threat_px_s", "威胁移速", 10.0, 300.0, 5.0, false, t.movement_px_s("threat")))  # whitelist:
	out.append(_spec("s0_threat.threat.player_unarmed_attack", "玩家徒手伤害", 1.0, 100.0, 1.0, false, t.player_unarmed_attack()))  # whitelist:
	out.append(_spec("s0_threat.threat.attack_damage_points", "威胁攻击伤害", 1.0, 100.0, 1.0, false, t.threat_attack_damage()))  # whitelist:
	out.append(_spec("s0_status.hunger.decay_points_per_s", "饱食衰减/秒", 0.0, 0.2, 0.005, false, t._st_float("hunger", "decay_points_per_s", 0.0222)))  # whitelist:
	out.append(_spec("s0_status.stamina.regen_points_per_s", "体力回复/秒", 0.0, 10.0, 0.5, false, t.stamina_regen_rate()))  # whitelist:
	out.append(_spec("s0_status.temp.night_decay_c_per_s", "夜寒（℃/秒）", -0.2, 0.1, 0.005, false, t.night_decay_c_per_s()))  # whitelist:
	# —— 刷新率 ——
	out.append(_spec("s1_world.nodes.tree.regen_days", "再生：树（天）", 1.0, 10.0, 1.0, true, float(t.s1_node_regen_days("tree"))))  # whitelist:
	out.append(_spec("s1_world.nodes.rock.regen_days", "再生：石（天）", 1.0, 10.0, 1.0, true, float(t.s1_node_regen_days("rock"))))  # whitelist:
	out.append(_spec("s1_world.nodes.grass.regen_days", "再生：草（天）", 1.0, 10.0, 1.0, true, float(t.s1_node_regen_days("grass"))))  # whitelist:
	out.append(_spec("s1_world.nodes.iron_node.regen_days", "再生：铁矿（天）", 1.0, 10.0, 1.0, true, float(t.s1_node_regen_days("iron_node"))))  # whitelist:
	out.append(_spec("s1_world.threat_spawn_s1.wander_max", "刷怪：漫游上限", 0.0, 30.0, 1.0, true, float(int(sp.get("wander_max", 8)))))  # whitelist:
	out.append(_spec("s1_world.threat_spawn_s1.per_day_max", "刷怪：每日上限", 0.0, 30.0, 1.0, true, float(int(sp.get("per_day_max", 4)))))  # whitelist:
	out.append(_spec("s1_world.threat_spawn_s1.same_point_interval_s", "刷怪：同点间隔（秒）", 0.0, 600.0, 10.0, false, float(sp.get("same_point_interval_s", 120))))  # whitelist:
	out.append(_spec("s1_world_runtime.spawner.tick_interval_s", "刷怪器 tick（秒）", 1.0, 60.0, 1.0, false, t.rt_num("spawner", "tick_interval_s", GameTables.FALLBACK_RT_SPAWNER_TICK)))  # whitelist:
	out.append(_spec("s1_raid.raid.pre_warn_s", "夜袭预警（秒）", 0.0, 300.0, 5.0, false, t.raid_warn_s()))  # whitelist:
	return out
