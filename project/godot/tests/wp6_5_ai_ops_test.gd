extends SceneTree
## S0 WP6.5 实测：D14 ai_ops 通道 · AI 操作窗口 · 只读表（状态 tick 同函数/同 init/体力消耗/进食/受伤）+ 公平性对照 + 读表随动
## 运行：Godot --headless --path project/godot --script res://tests/wp6_5_ai_ops_test.gd -- --evidence=<dir>
## 结构：0 装配与只读表校验 → A 静态 grep → B 零注入运行期 + 玩家真按键对照 → C 窗口开合/不吞键/四块/≥3 类操作回显含 1 宏
##       → F 公平性对照（固定步进 60 s / 吃 / 受击）→ G 读表随动（临时副本，不改 GLM 表）→ 收尾导出

const ROW_KEYS: Array = ["ts", "tick", "stage", "evt", "actor", "target", "src", "tok_in", "tok_out", "lat_ms", "result"]
const TABLE_FILES: Array = ["s0_status.json", "s0_partner.json", "s0_threat.json", "s0_items.json"]

var passes: int = 0
var fails: Array[String] = []
var ev_dir: String = ""
var main: Node = null
var world: GameWorld = null
var api: EntityAPI = null
var partner: PartnerEntity = null
var player: Entity = null
var input_layer: InputMapLayer = null
var gw: ModelGateway = null
var runner: MacroRunner = null
var lw: FrameworkLogWriter = null
var ev0: EventV0 = null
var ai_ops: AiOpsChannel = null
var aio_win: AiOpsWindow = null
var ticker: StatusTicker = null
var tables: GameTables = null
var log_path: String = ""
var log_before: int = 0
var cmd_log: Array = []
var th_test: Entity = null
var static_grep: Dictionary = {}
var zero_inj: Dictionary = {}
var window_ev: Dictionary = {}
var fairness: Dictionary = {}
var read_table: Dictionary = {}
var table_sha_before: Dictionary = {}
var table_sha_after: Dictionary = {}
var ops_log_seen: Array = []
var th_fair: Entity = null
var tmptab_dir: String = ""

func check(cond: bool, name: String) -> void:
	if cond:
		passes += 1
		print("  [PASS] " + name)
	else:
		fails.append(name)
		print("  [FAIL] " + name)

func _initialize() -> void:
	call_deferred("_run")

# ================================================================== 基础工具

func _wait(ms: int) -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < ms:
		await process_frame

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _wait_until(cond: Callable, timeout_ms: int) -> bool:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < timeout_ms:
		if cond.call() == true:
			return true
		await process_frame
	return cond.call() == true

func _read_lines(path: String) -> Array:
	var out: Array = []
	if not FileAccess.file_exists(path):
		return out
	for ln in FileAccess.get_file_as_string(path).split("\n"):
		if String(ln).strip_edges() != "":
			out.append(String(ln))
	return out

func _rows() -> Array:
	var out: Array = []
	var lines := _read_lines(log_path)
	for i in range(log_before, lines.size()):
		var v: Variant = JSON.parse_string(String(lines[i]))
		if typeof(v) == TYPE_DICTIONARY:
			out.append(v)
	return out

func _action_rows() -> Array:
	var out: Array = []
	for r in _rows():
		if String((r as Dictionary).get("evt", "")) == "action":
			out.append(r)
	return out

func _write_json(path: String, data: Variant) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(data, "  ", false))
		f.close()

## 注入坐标换算：view → 窗口事件坐标（同 wp1/wp6：headless 下窗口 64×64，final_transform 缩放）
func win(p: Vector2) -> Vector2:
	return root.get_final_transform() * p

func mouse_move(p: Vector2, shift: bool = false) -> void:
	var ev := InputEventMouseMotion.new()
	ev.position = win(p)
	ev.global_position = win(p)
	ev.shift_pressed = shift
	Input.parse_input_event(ev)
	Input.flush_buffered_events()

func mouse_click(p: Vector2, btn: int = MOUSE_BUTTON_LEFT, shift: bool = false) -> void:
	mouse_move(p, shift)
	var ev := InputEventMouseButton.new()
	ev.position = win(p)
	ev.global_position = win(p)
	ev.button_index = btn
	ev.pressed = true
	ev.shift_pressed = shift
	Input.parse_input_event(ev)
	Input.flush_buffered_events()
	var ev2 := InputEventMouseButton.new()
	ev2.position = win(p)
	ev2.global_position = win(p)
	ev2.button_index = btn
	ev2.pressed = false
	ev2.shift_pressed = shift
	Input.parse_input_event(ev2)
	Input.flush_buffered_events()

func key_tap(k: int) -> void:
	for pressed in [true, false]:
		var ev := InputEventKey.new()
		ev.physical_keycode = k
		ev.keycode = k
		ev.pressed = pressed
		Input.parse_input_event(ev)
		Input.flush_buffered_events()

func key_down(k: int, pressed: bool) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = k
	ev.keycode = k
	ev.pressed = pressed
	Input.parse_input_event(ev)
	Input.flush_buffered_events()

## 真鼠标点击一个窗口/ HUD 按钮（中点，左键按下+抬起）
func click_button(b: Button) -> bool:
	if b == null or not is_instance_valid(b) or not b.is_visible_in_tree():
		return false
	var c: Vector2 = b.get_global_rect().get_center()
	mouse_click(c)
	await _frames(3)
	return true

func _spawn_threat(id: String, p: Vector2, hp: float) -> Entity:
	var o := WorldObject.new()
	world.add_child(o)
	o.setup_entity(id, "threat", p)
	o.configure("threat", 0, hp)
	api.register(o)
	world._objects[id] = o
	return o

func _is_depleted(id: String) -> bool:
	if not api.has_entity(id):
		return true
	var e: Entity = api.get_entity(id)
	if e == null:
		return true
	if e.get("remaining") != null:
		return int(e.get("remaining")) <= 0
	if e.get("hp") != null:
		return float(e.get("hp")) <= 0.0
	return false

func _find_rec(from_idx: int, intent: String, result: String) -> Dictionary:
	for i in range(from_idx, runner.job_records.size()):
		var r: Dictionary = runner.job_records[i]
		if String(r.get("intent", "")) != intent:
			continue
		if result != "" and String(r.get("result", "")) != result:
			continue
		return r
	return {}

func _reset_world() -> void:
	if input_layer.is_wheel_open():
		key_tap(KEY_Q)
	if input_layer.get_locked_id() != "":
		key_tap(KEY_TAB)
	aio_win.close()
	player.cancel_move_target()
	player.clear_action()
	runner.abort_direct("test_reset")
	partner.set_macro("M_FOLLOW")
	partner.clear_bubble()
	partner.silence_pose = ""
	partner.set_keep_override_px(-1.0)
	player.pos = Vector2(640.0, 400.0)
	partner.pos = Vector2(568.0, 412.0)
	partner.facing = Vector2(-1.0, 0.0)
	player.state = tables.status_init()
	partner.state = tables.status_init()
	world.bag["berry"] = 2
	await _frames(3)

func _count_sub(src: String, pat: String) -> int:
	var n := 0
	var idx := src.find(pat)
	while idx >= 0:
		n += 1
		idx = src.find(pat, idx + pat.length())
	return n

## 硬编码扫描：去掉行内注释后匹配「数字.0」常量（15.0 / 30.0）
func _scan_hardcode(path: String) -> Dictionary:
	var hits: Array = []
	var src := FileAccess.get_file_as_string(path)
	var lines := src.split("\n")
	for i in lines.size():
		var ln := String(lines[i])
		var code := ln
		if code.strip_edges().begins_with("#"):
			continue
		var h := code.find("#")
		if h >= 0:
			code = code.substr(0, h)
		for pat in ["15.0", "30.0"]:
			var idx := code.find(pat)
			while idx >= 0:
				hits.append({"line": i + 1, "text": ln.strip_edges()})
				idx = code.find(pat, idx + pat.length())
	return {"path": path, "hits": hits, "count": hits.size()}

func _swap_tables(t: GameTables) -> void:
	t.enforce_stamina_costs = true   # 与真实运行一致：换表后体力消耗/阻挡继续生效
	tables = t
	main.tables = t
	runner.tables = t
	ticker.tables = t
	ai_ops.tables = t
	aio_win.tables = t

func _sha(p: String) -> String:
	return FileAccess.get_file_as_string(p).sha256_text()

# ================================================================== 主流程

func _run() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("--evidence="):
			ev_dir = s.split("=")[1]
	if ev_dir == "":
		ev_dir = ProjectSettings.globalize_path("res://").path_join("../qa/gates/S0_WP6_5_20261222").simplify_path()
	DirAccess.make_dir_recursive_absolute(ev_dir)
	print("== WP6.5 AI_OPS TEST evidence=%s ==" % ev_dir)

	var scene: PackedScene = load("res://scenes/main.tscn")
	main = scene.instantiate()
	root.add_child(main)
	await _frames(3)
	world = main.get_node_or_null("World") as GameWorld
	api = main.get_node_or_null("EntityAPI") as EntityAPI
	partner = main.get_node_or_null("Entities/Partner") as PartnerEntity
	player = main.get_node_or_null("Entities/Player") as Entity
	input_layer = main.get_node_or_null("InputLayer") as InputMapLayer
	gw = main.get_node_or_null("ModelGateway") as ModelGateway
	runner = main.get_node_or_null("MacroRunner") as MacroRunner
	lw = main.get_node_or_null("LogWriter") as FrameworkLogWriter
	ev0 = main.get_node_or_null("EventV0") as EventV0
	ai_ops = main.get_node_or_null("AiOps") as AiOpsChannel
	aio_win = main.get_node_or_null("AiOpsWindow") as AiOpsWindow
	ticker = main.get_node_or_null("StatusTicker") as StatusTicker
	tables = main.tables
	if world == null or api == null or partner == null or player == null or input_layer == null or gw == null or runner == null or lw == null or ev0 == null or ai_ops == null or aio_win == null or ticker == null or tables == null:
		check(false, "main.tscn 装配缺节点（world/api/partner/player/input_layer/gateway/runner/log_writer/event_v0/ai_ops/ai_ops_window/status_ticker/tables）")
		quit(1)
		return
	log_path = lw.current_path
	log_before = _read_lines(log_path).size()
	ev0.auto_time = false
	input_layer.command_executed.connect(func(cmd: Dictionary) -> void: cmd_log.append(cmd.duplicate(true)))
	for f in TABLE_FILES:
		table_sha_before[f] = _sha(tables.config_dir.path_join(f))

	# ============================================================ 0. 装配与只读表校验
	print("")
	print("================ 0. 装配与只读表校验 ================")
	check(ai_ops.parse_errors.is_empty(), "AiOpsChannel.configure 校验通过（runner/api/partner/SchemaGate.VERBS=9/pool_sentences）：%s" % str(ai_ops.parse_errors))
	var gate_verbs: Array = (gw.gate.cfg.get("verbs", {}) as Dictionary).keys()
	gate_verbs.sort()
	var const_verbs: Array = SchemaGate.VERBS.duplicate()
	const_verbs.sort()
	check(SchemaGate.VERBS.size() == 9 and gate_verbs == const_verbs, "9 动词白名单 = SchemaGate.VERBS 同一常量 == action_schema.json::verbs 键（%s）" % str(const_verbs))
	check(tables.partner_mirror == true and tables.load_errors.is_empty(), "s0_status.json::partner_mirror = true 且 4 张只读表加载无错：%s" % str(tables.load_errors))
	var init_t: Dictionary = tables.status_init()
	check(is_equal_approx(float(init_t["hp"]), 100.0) and is_equal_approx(float(init_t["hunger"]), 80.0) and is_equal_approx(float(init_t["stamina"]), 100.0) and is_equal_approx(float(init_t["temp"]), 36.5), "共用 init 读表 = hp 100 / hunger 80 / stamina 100 / temp 36.5（实际 %s）" % str(init_t))
	check(float(player.state.get("hp", -1)) == 100.0 and float(player.state.get("hunger", -1)) == 80.0 and float(partner.state.get("hp", -1)) == 100.0 and float(partner.state.get("hunger", -1)) == 80.0 and float(partner.state.get("temp", -1)) == 36.5, "玩家与搭子初值同源同值（player %s / partner %s）" % [str(player.state), str(partner.state)])
	# 全访问器走一遍（缺字段会落 missing_keys）
	var v_feed: float = tables.feed_hunger_gain()
	var v_dmg: float = tables.partner_attack_damage()
	var v_eat: float = tables.eat_effect_hunger("berry")
	var v_cg: float = tables.stamina_cost("gather")
	var v_ca: float = tables.stamina_cost("attack")
	var v_cf: float = tables.stamina_cost("forced_attack")
	var v_blk: float = tables.stamina_block_below()
	check(is_equal_approx(v_feed, 15.0) and is_equal_approx(v_eat, 15.0), "喂食/进食增量读表：FEED_HUNGER_GAIN=%s（s0_partner.executor_constants）｜ berry.use_effect.hunger=%s（s0_items）" % [str(v_feed), str(v_eat)])
	check(is_equal_approx(v_dmg, 30.0), "攻击伤害读表：s0_threat.json::threat.partner_attack_damage=%s（玩家/搭子同源）" % str(v_dmg))
	check(is_equal_approx(v_ca, -5.0) and is_equal_approx(v_cf, -8.0) and is_equal_approx(v_cg, -3.0) and is_equal_approx(v_blk, 25.0), "体力消耗读表：attack=%s / forced_attack=%s / gather=%s，block_below=%s（s0_status.json::stamina）" % [str(v_ca), str(v_cf), str(v_cg), str(v_blk)])
	check(tables.missing_keys.is_empty(), "只读表 0 缺字段（missing_keys=%s）" % str(tables.missing_keys))
	check(ticker.enabled == false and tables.enforce_stamina_costs == false, "脚本模式默认：状态经济关（ticker.enabled=%s / enforce_stamina_costs=%s）；真实运行 main.gd 默认开" % [str(ticker.enabled), str(tables.enforce_stamina_costs)])
	tables.enforce_stamina_costs = true   # 本轮测试打开体力消耗/阻挡（与真实运行一致）
	print("   tables.config_dir=%s ｜ macros=%s ｜ pool scenes=%d" % [tables.config_dir, str(runner.macro_names()), ai_ops.pool_scenes.size()])

	# ============================================================ A. 静态 grep
	print("")
	print("================ A. 静态证据（ai_ops.gd 0 输入引用 / 硬编码扫描）================")
	var src_ops := FileAccess.get_file_as_string("res://systems/ai_ops.gd")
	var pats: Array = ["Input.parse_input_event", "Input.action_press", "InputEventKey", "InputEventMouse", "InputMap", "input_map.gd"]
	var counts: Dictionary = {}
	var total_hits := 0
	for p in pats:
		var c := _count_sub(src_ops, String(p))
		counts[String(p)] = c
		total_hits += c
	static_grep = {"ai_ops_gd": counts, "ai_ops_total_hits": total_hits, "ai_ops_bytes": src_ops.length()}
	check(total_hits == 0, "ai_ops.gd 静态扫描 0 处输入引用（%s）" % str(counts))
	var mr_src := FileAccess.get_file_as_string("res://systems/macro_runner.gd")
	var im_src := FileAccess.get_file_as_string("res://systems/input_map.gd")
	static_grep["macro_runner_uses_GameTables"] = mr_src.contains("GameTables")
	static_grep["input_map_uses_GameTables"] = im_src.contains("GameTables")
	check(static_grep["macro_runner_uses_GameTables"] and static_grep["input_map_uses_GameTables"], "macro_runner.gd / input_map.gd 均经 GameTables 读表（不再自带伤害/喂食常量）")
	var hc_mr := _scan_hardcode("res://systems/macro_runner.gd")
	var hc_im := _scan_hardcode("res://systems/input_map.gd")
	static_grep["hardcode_scan"] = [hc_mr, hc_im]
	check(int(hc_mr["count"]) == 0 and int(hc_im["count"]) == 0, "macro_runner.gd / input_map.gd 无 15.0 / 30.0 硬编码（非注释行命中 %d / %d）" % [int(hc_mr["count"]), int(hc_im["count"])])

	# ============================================================ B. 运行期 0 注入 + ≥10 条 ops_log
	print("")
	print("================ B. 零键鼠注入运行期 + 玩家真按键对照 ================")
	await _reset_world()
	th_test = _spawn_threat("threat_wp65", Vector2(1000.0, 420.0), 60.0)
	await _frames(2)
	await _reset_world()
	cmd_log.clear()
	var lc0: Dictionary = input_layer.last_command.duplicate(true)
	var ops_n0: int = ai_ops.ops_log.size()
	var ops_ok := 0
	var ops_rej := 0
	var r: Dictionary = {}

	r = ai_ops.op_execute("wait", {})
	ops_ok += 1 if bool(r.get("ok", false)) else 0
	ops_rej += 0 if bool(r.get("ok", false)) else 1
	print("  [FLOW] #%d wait→%s %dms src=%s" % [int(r.get("seq", 0)), String(r.get("result", "")), int(r.get("ms", 0)), String(r.get("src", ""))])
	r = ai_ops.op_execute("speak_pool", {"scene": "idle"})
	ops_ok += 1 if bool(r.get("ok", false)) else 0
	ops_rej += 0 if bool(r.get("ok", false)) else 1
	print("  [FLOW] #%d speak_pool→%s %dms src=%s（气泡：%s）" % [int(r.get("seq", 0)), String(r.get("result", "")), int(r.get("ms", 0)), String(r.get("src", "")), partner.get_bubble_text()])
	check(bool(r.get("ok", false)) and partner.get_bubble_text() != "", "op speak_pool：气泡=%s" % partner.get_bubble_text())
	r = ai_ops.op_execute("move_to", {"point": [600.0, 420.0]})
	ops_ok += 1 if bool(r.get("ok", false)) else 0
	print("  [FLOW] #%d move_to(point)→%s %dms src=%s" % [int(r.get("seq", 0)), String(r.get("result", "")), int(r.get("ms", 0)), String(r.get("src", ""))])
	await _wait_until(func() -> bool: return not partner.is_point_moving(), 2000)
	check(not partner.is_point_moving() and partner.pos.distance_to(Vector2(600.0, 420.0)) <= 16.0, "op move_to(point)：搭子到位 (%.1f,%.1f) 距点 %.1f px" % [partner.pos.x, partner.pos.y, partner.pos.distance_to(Vector2(600.0, 420.0))])
	r = ai_ops.op_execute("move_to", {"target": "tree_02"})
	ops_ok += 1 if bool(r.get("ok", false)) else 0
	print("  [FLOW] #%d move_to(tree_02)→%s %dms src=%s" % [int(r.get("seq", 0)), String(r.get("result", "")), int(r.get("ms", 0)), String(r.get("src", ""))])
	await _wait_until(func() -> bool: return not partner.is_point_moving(), 2500)
	r = ai_ops.op_execute("interact", {"target": "tree_02"})
	ops_ok += 1 if bool(r.get("ok", false)) else 0
	print("  [FLOW] #%d interact(tree_02)→%s %dms src=%s（%s）" % [int(r.get("seq", 0)), String(r.get("result", "")), int(r.get("ms", 0)), String(r.get("src", "")), String(r.get("text", ""))])
	check(bool(r.get("ok", false)) and int((api.get_entity("tree_02") as WorldObject).remaining) == 2, "op interact(tree_02)：remaining 3→2（体力 gather -3 → %.1f）" % float(partner.state.get("stamina", 0.0)))
	check(is_equal_approx(float(partner.state.get("stamina", 0.0)), 97.0), "op gather 扣体力读表 -3：97.0（实际 %.1f）" % float(partner.state.get("stamina", 0.0)))
	# 距离/类别/动词/宏 非法拒绝
	r = ai_ops.op_execute("fly", {})
	check(String(r.get("reason", "")) == "R_ENUM_VERB", "op 白名单拒绝 fly → %s" % String(r.get("reason", "")))
	r = ai_ops.op_execute("attack", {"target": "threat_wp65"})
	check(not bool(r.get("ok", true)) and String(r.get("reason", "")) == "R_RULE_TOO_FAR", "op attack 距离校验（>8 m）→ reject %s（%s）" % [String(r.get("reason", "")), String(r.get("text", ""))])
	r = ai_ops.op_execute("attack", {"target": "grass_03"})
	check(String(r.get("reason", "")) == "R_RULE_TARGET_KIND", "op attack 类别校验（resource）→ reject %s" % String(r.get("reason", "")))
	r = ai_ops.op_execute("attack", {"target": "no_such_id"})
	check(String(r.get("reason", "")) == "R_TARGET_NOT_FOUND", "op 目标存在性校验 → reject %s" % String(r.get("reason", "")))
	r = ai_ops.macro_execute("M_FLY", {})
	check(String(r.get("reason", "")) == "R_ENUM_INTENT_UNKNOWN_MACRO", "macro 白名单拒绝 M_FLY → %s" % String(r.get("reason", "")))
	r = ai_ops.op_execute("move_to", {"target": "threat_wp65"})
	ops_ok += 1 if bool(r.get("ok", false)) else 0
	await _wait_until(func() -> bool: return not partner.is_point_moving(), 3500)
	r = ai_ops.op_execute("attack", {"target": "threat_wp65"})
	ops_ok += 1 if bool(r.get("ok", false)) else 0
	print("  [FLOW] #%d attack(threat_wp65)→%s %dms src=%s（%s）" % [int(r.get("seq", 0)), String(r.get("result", "")), int(r.get("ms", 0)), String(r.get("src", "")), String(r.get("text", ""))])
	var th_obj := world._objects["threat_wp65"] as WorldObject
	check(bool(r.get("ok", false)) and is_equal_approx(th_obj.hp, 30.0), "op attack：threat hp 60→%.1f（伤害读表 30；体力 attack -5 → %.1f）" % [th_obj.hp, float(partner.state.get("stamina", 0.0))])
	r = ai_ops.op_execute("attack", {"target": "threat_wp65"})
	ops_ok += 1 if bool(r.get("ok", false)) else 0
	check(bool(r.get("ok", false)) and is_equal_approx(th_obj.hp, 0.0), "op attack 第 2 刀：threat 击杀 hp=%.1f（stamina=%.1f）" % [th_obj.hp, float(partner.state.get("stamina", 0.0))])
	r = ai_ops.op_execute("attack", {"target": "threat_wp65"})
	check(not bool(r.get("ok", true)) and ["R_TARGET_NOT_FOUND", "R_WORLD_REJECT"].has(String(r.get("reason", ""))), "op attack 已击杀目标（世界已移除）→ reject %s" % String(r.get("reason", "")))
	# 宏：M_GATHER（grass_02）
	var rec0 := runner.job_records.size()
	r = ai_ops.macro_execute("M_GATHER", {"target": "grass_02"})
	ops_ok += 1 if bool(r.get("ok", false)) else 0
	print("  [FLOW] #%d M_GATHER(grass_02)→%s %dms src=%s" % [int(r.get("seq", 0)), String(r.get("result", "")), int(r.get("ms", 0)), String(r.get("src", ""))])
	check(bool(r.get("ok", false)) and partner.get_macro() == "M_GATHER" and runner.active_job_intent() == "M_GATHER", "macro_execute M_GATHER：同步起跑（partner 宏=M_GATHER / runner 活跃意图=M_GATHER）")
	await _wait_until(func() -> bool: return runner.is_idle(), 9000)
	var rec_g := _find_rec(rec0, "M_GATHER", "ok")
	check(not rec_g.is_empty() and _is_depleted("grass_02"), "M_GATHER 执行完毕 result=ok，grass_02 采完（世界已移除/remaining≤0）")
	# 宏：M_FEED
	player.state["hunger"] = 60.0
	var bag_b0 := int(world.bag.get("berry", 0))
	r = ai_ops.macro_execute("M_FEED", {})
	ops_ok += 1 if bool(r.get("ok", false)) else 0
	await _wait_until(func() -> bool: return runner.is_idle(), 6000)
	check(is_equal_approx(float(player.state.get("hunger", 0.0)), 75.0) and int(world.bag.get("berry", 0)) == bag_b0 - 1, "macro_execute M_FEED：玩家 hunger 60→%.1f，berry %d→%d" % [float(player.state.get("hunger", 0.0)), bag_b0, int(world.bag.get("berry", 0))])
	# 宏：M_RETURN
	r = ai_ops.macro_execute("M_RETURN", {})
	ops_ok += 1 if bool(r.get("ok", false)) else 0
	await _wait_until(func() -> bool: return runner.is_idle(), 9000)
	var d_home: float = partner.pos.distance_to(GameWorld.HOME_POINT) / EntityAPI.PX_PER_M
	check(bool(r.get("ok", false)) and d_home <= 0.95, "macro_execute M_RETURN：回营到位 距 HOME_POINT %.2f m（≤0.95 m）" % d_home)
	# 宏：M_FOLLOW / M_HOLD
	r = ai_ops.macro_execute("M_FOLLOW", {})
	ops_ok += 1 if bool(r.get("ok", false)) else 0
	check(bool(r.get("ok", false)) and partner.get_macro() == "M_FOLLOW", "macro_execute M_FOLLOW：同步切宏")
	r = ai_ops.macro_execute("M_HOLD", {})
	ops_ok += 1 if bool(r.get("ok", false)) else 0
	check(bool(r.get("ok", false)) and partner.get_macro() == "M_HOLD" and runner.active_job_intent() == "M_HOLD", "macro_execute M_HOLD：同步切宏，runner 活跃意图=M_HOLD")
	# pickup：先远拒再近拾
	r = ai_ops.op_execute("pickup", {"target": "item_wood_01"})
	check(not bool(r.get("ok", true)) and String(r.get("reason", "")) == "R_RULE_TOO_FAR", "op pickup 距离校验（>2 m）→ reject %s" % String(r.get("reason", "")))
	r = ai_ops.op_execute("move_to", {"target": "item_wood_01"})
	ops_ok += 1 if bool(r.get("ok", false)) else 0
	await _wait_until(func() -> bool: return not partner.is_point_moving(), 3000)
	var wood0 := int(world.bag.get("wood", 0))
	r = ai_ops.op_execute("pickup", {"target": "item_wood_01"})
	ops_ok += 1 if bool(r.get("ok", false)) else 0
	print("  [FLOW] #%d pickup(item_wood_01)→%s %dms src=%s（%s）" % [int(r.get("seq", 0)), String(r.get("result", "")), int(r.get("ms", 0)), String(r.get("src", "")), String(r.get("text", ""))])
	check(bool(r.get("ok", false)) and int(world.bag.get("wood", 0)) == wood0 + 1, "op pickup(item_wood_01)：wood %d→%d" % [wood0, int(world.bag.get("wood", 0))])
	r = ai_ops.op_execute("equip", {"target": "item_stone_01"})
	check(not bool(r.get("ok", true)) and String(r.get("reason", "")) == "R_RULE_TOO_FAR", "op equip 距离校验 → reject %s" % String(r.get("reason", "")))
	# 计划：plan_best
	r = ai_ops.plan_best("gather_nearest", {"sub": "any", "execute": false})
	check(bool(r.get("ok", false)) and (r.get("plan", []) as Array).size() == 1 and String(((r.get("plan", []) as Array)[0] as Dictionary).get("macro", "")) == "M_GATHER" and String(r.get("chosen_reason", "")) != "", "plan_best(gather_nearest, execute=false)：1 步 M_GATHER + chosen_reason=%s" % String(r.get("chosen_reason", "")))
	r = ai_ops.plan_best("water_nearest", {"execute": false})
	check(not bool(r.get("ok", true)) and String(r.get("reason", "")) == "no_target", "plan_best(water_nearest)：S0 无水源实体 → 如实 no_target（不造假目标）")
	r = ai_ops.plan_best("return_home", {"execute": false})
	check(bool(r.get("ok", false)) and String(((r.get("plan", []) as Array)[0] as Dictionary).get("macro", "")) == "M_RETURN", "plan_best(return_home)：1 步 M_RETURN，eta=%d ms" % int(((r.get("plan", []) as Array)[0] as Dictionary).get("eta_ms", 0)))
	r = ai_ops.plan_best("attack_nearest", {"execute": false})
	check(bool(r.get("ok", false)) and String(((r.get("plan", []) as Array)[0] as Dictionary).get("macro", "")) == "M_ATTACK" and String(r.get("target", "")) == "threat_01", "plan_best(attack_nearest)：最近存活 threat=世界自带 threat_01 → 1 步 M_ATTACK，eta=%d ms" % int(((r.get("plan", []) as Array)[0] as Dictionary).get("eta_ms", 0)))
	runner.abort_direct("test_reset")
	partner.set_macro("M_FOLLOW")
	await _frames(3)
	var ops_after_ops: int = ai_ops.ops_log.size()
	var req_keys_ok := true
	var seq_ok := true
	var prev_seq := 0
	for e in ai_ops.ops_log:
		var ed: Dictionary = e
		for k in ["seq", "t_ms", "op", "target", "result", "ms", "src"]:
			if not ed.has(k):
				req_keys_ok = false
		if int(ed.get("seq", 0)) <= prev_seq:
			seq_ok = false
		prev_seq = int(ed.get("seq", 0))
	var ops_batch: Array = []
	for i in range(ops_n0, ai_ops.ops_log.size()):
		ops_batch.append(ai_ops.ops_log[i])
	var ok_cnt := 0
	var rej_cnt := 0
	for e in ops_batch:
		if String((e as Dictionary).get("result", "")) == "ok":
			ok_cnt += 1
		else:
			rej_cnt += 1
	ops_ok = ok_cnt
	ops_rej = rej_cnt
	check(ops_after_ops - ops_n0 >= 15 and ok_cnt >= 10 and rej_cnt >= 5, "op/macro/plan 流水 %d 条：ok=%d（≥10）/ reject=%d（≥5，校验生效且拒绝有据）" % [ops_batch.size(), ok_cnt, rej_cnt])
	check(req_keys_ok and seq_ok, "ops_log 每条含 {seq,t_ms,op,target,result,ms,src} 且 seq 严格递增")
	# 运行期 0 注入计数
	var cmd_delta0: int = cmd_log.size()
	var lc_same: bool = input_layer.last_command == lc0
	zero_inj = {"ops_before": ops_n0, "ops_after": ops_after_ops, "cmd_emits_during_ops": cmd_delta0, "last_command_unchanged": lc_same, "last_command_before": lc0, "last_command_after": input_layer.last_command.duplicate(true)}
	check(cmd_delta0 == 0 and lc_same, "运行期 0 键鼠注入：ops %d 条期间 input_layer.command_executed emit=%d、Input 注入=0、last_command 未变=%s" % [ops_after_ops - ops_n0, cmd_delta0, str(lc_same)])
	# 对照 A：玩家真按键 F（指向 tree_01）→ command_executed +1；
	#   WP7 起「F 指向」也统一为规则直连宏（ai_ops.macro_execute("M_GATHER", src="rule")）→ ai_ops.ops_log Δ=1（op=M_GATHER src=rule），
	#   与 AI 窗口同走一条道路规则层通路（WP6.5 时此处旧口径为 Δ=0，WP7 已同步）
	mouse_move(Vector2(300.0, 220.0))
	await _frames(2)
	var ops_n_before_key: int = ai_ops.ops_log.size()
	var cmd_n_before_key: int = cmd_log.size()
	key_tap(KEY_F)
	await _frames(3)
	var cmd_key_delta: int = cmd_log.size() - cmd_n_before_key
	var ops_delta_key: int = ai_ops.ops_log.size() - ops_n_before_key
	var last_cmd: Dictionary = input_layer.last_command
	var f_entry: Dictionary = (ai_ops.ops_log[ai_ops.ops_log.size() - 1] as Dictionary) if ops_delta_key > 0 else {}
	zero_inj["contrast_real_key"] = {"key": "F", "cmd_emits": cmd_key_delta, "ops_log_delta": ops_delta_key, "last_command": last_cmd.duplicate(true), "ai_ops_entry": f_entry.duplicate(true)}
	check(cmd_key_delta == 1 and String(last_cmd.get("kind", "")) == "point", "对照：真按键 F（指向 tree_01）→ command_executed +%d（kind=%s target=%s）" % [cmd_key_delta, String(last_cmd.get("kind", "")), String(last_cmd.get("target", ""))])
	check(ops_delta_key == 1 and String(f_entry.get("op", "")) == "M_GATHER" and String(f_entry.get("src", "")) == "rule", "WP7 口径：真按键 F 指向 → ai_ops 直连宏记 1 条（op=%s src=%s，Δ=%d）" % [String(f_entry.get("op", "")), String(f_entry.get("src", "")), ops_delta_key])
	await _reset_world()
	# 对照 B：玩家真按键 Tab 锁定（纯输入层，不走直连宏）→ command_executed +1 且 ai_ops.ops_log Δ=0（玩家通道与 AI 通道数据互不串）
	mouse_move(Vector2(300.0, 220.0))
	await _frames(2)
	var ops_n_tab: int = ai_ops.ops_log.size()
	var cmd_n_tab: int = cmd_log.size()
	key_tap(KEY_TAB)
	await _frames(2)
	check(cmd_log.size() - cmd_n_tab == 1 and input_layer.get_locked_id() == "tree_01" and ai_ops.ops_log.size() == ops_n_tab, "对照：真按键 Tab 锁定 tree_01 → command_executed +%d，ai_ops.ops_log Δ=%d" % [cmd_log.size() - cmd_n_tab, ai_ops.ops_log.size() - ops_n_tab])
	key_tap(KEY_TAB)
	await _reset_world()
	# 环形缓冲 ≥200：容量 256，灌 300 条 wait
	var seq_before_ring: int = ai_ops._seq
	for i in 300:
		ai_ops.op_execute("wait", {})
	var ring_ok := ai_ops.ops_log.size() == AiOpsChannel.OPS_LOG_CAP and AiOpsChannel.OPS_LOG_CAP >= 200
	var oldest_seq := int((ai_ops.ops_log[0] as Dictionary).get("seq", 0))
	var newest_seq := int((ai_ops.ops_log[ai_ops.ops_log.size() - 1] as Dictionary).get("seq", 0))
	check(ring_ok and oldest_seq == seq_before_ring + 300 - AiOpsChannel.OPS_LOG_CAP + 1 and newest_seq == seq_before_ring + 300, "ops_log 环形缓冲容量 %d（≥200）：灌 300 条后 len=%d，seq %d..%d（最旧已滚出）" % [AiOpsChannel.OPS_LOG_CAP, ai_ops.ops_log.size(), oldest_seq, newest_seq])
	zero_inj["ring"] = {"cap": AiOpsChannel.OPS_LOG_CAP, "len_after_300": ai_ops.ops_log.size(), "oldest_seq": oldest_seq, "newest_seq": newest_seq, "seq_before": seq_before_ring}
	# 日志行核对：evt=action 11 字段合法 / 0 Token / src=macro|rule
	var act_rows := _action_rows()
	var bad_fields := 0
	var bad_tok := 0
	var src_macro := 0
	var src_rule := 0
	for rr in act_rows:
		var rd: Dictionary = rr
		for k in ROW_KEYS:
			if not rd.has(k):
				bad_fields += 1
		if int(rd.get("tok_in", -1)) != 0 or int(rd.get("tok_out", -1)) != 0:
			bad_tok += 1
		if String(rd.get("src", "")) == "macro":
			src_macro += 1
		elif String(rd.get("src", "")) == "rule":
			src_rule += 1
	zero_inj["action_rows"] = {"total": act_rows.size(), "bad_fields": bad_fields, "bad_tok": bad_tok, "src_macro": src_macro, "src_rule": src_rule}
	check(act_rows.size() > 0 and bad_fields == 0, "evt=action 行 %d 条 11 字段全部合法（缺字段 %d）" % [act_rows.size(), bad_fields])
	check(bad_tok == 0, "evt=action 行 tok_in=tok_out=0（0 Token，违例 %d）" % bad_tok)
	check(src_macro > 0 and src_rule > 0, "evt=action 行含 src=macro %d 条（宏类）与 src=rule %d 条（普通操作类）" % [src_macro, src_rule])
	await _reset_world()
	print("   zero_inj=%s" % str(zero_inj))

	# ============================================================ C. 窗口：开合 / 不吞键鼠 / 四块 / 操作回显
	print("")
	print("================ C. AI 操作窗口（F8 + HUD 按钮 / 不吞键鼠 / 四块 / 操作回显）================")
	check(aio_win.is_open() == false and aio_win.toggle_button() != null and aio_win.toggle_button().is_visible_in_tree(), "初始窗口关闭；右上角「AI 窗口 (F8)」按钮可见")
	key_tap(KEY_F8)
	await _frames(3)
	var tl0: Array = aio_win.get_toggle_log()
	check(aio_win.is_open() == true and tl0.size() > 0 and String((tl0[tl0.size() - 1] as Dictionary).get("via", "")) == "key_F8", "F8 真按键 → 窗口打开（toggle_log via=key_F8）")
	check(aio_win.macro_button("M_GATHER") != null and aio_win.macro_button("M_FOLLOW") != null and aio_win.macro_button("M_HOLD") != null and aio_win.macro_button("M_ATTACK") != null and aio_win.macro_button("M_RETURN") != null and aio_win.macro_button("M_FEED") != null, "6 宏按钮齐（%s）" % str(aio_win.snapshot().get("macro_buttons", [])))
	var vb_ok := true
	for opv in SchemaGate.VERBS:
		if aio_win.verb_button(String(opv)) == null:
			vb_ok = false
	check(vb_ok, "9 动词按钮齐（%s）" % str(aio_win.snapshot().get("verb_buttons", [])))
	check(aio_win.target_option() != null and aio_win.goal_option() != null and aio_win.plan_button() != null, "目标下拉 + 最优路径按钮 + goal 下拉齐")
	# ---- 不吞玩家键鼠（窗口打开态下）
	var p_x0: float = player.pos.x
	key_down(KEY_D, true)
	await _wait(240)
	key_down(KEY_D, false)
	await _frames(3)
	check(player.pos.x > p_x0 + 20.0 and aio_win.is_open() == true, "窗口打开时按 D：玩家照常移动（WASD 轮询 x %.1f→%.1f），窗口仍开" % [p_x0, player.pos.x])
	key_tap(KEY_Q)
	await _frames(2)
	var wheel_ok: bool = input_layer.is_wheel_open() and aio_win.is_open()
	key_tap(KEY_Q)
	await _frames(2)
	check(wheel_ok, "窗口打开时按 Q：轮盘照常开（is_wheel_open=true）且窗口仍开")
	mouse_move(Vector2(300.0, 220.0))
	await _frames(2)
	var ops_seq_tab0: int = ai_ops._seq
	key_tap(KEY_TAB)
	await _frames(2)
	var lock_id: String = input_layer.get_locked_id()
	key_tap(KEY_TAB)
	await _frames(2)
	check(lock_id == "tree_01" and ai_ops._seq == ops_seq_tab0, "窗口打开时悬停 tree_01 按 Tab：锁定照常（lock=%s，且不经过 ai_ops seq Δ=%d）" % [lock_id, ai_ops._seq - ops_seq_tab0])
	var cmd_n_f0: int = cmd_log.size()
	var ops_seq_f0: int = ai_ops._seq
	var ops_len_f0: int = ai_ops.ops_log.size()
	key_tap(KEY_F)
	await _frames(3)
	var last_f: Dictionary = input_layer.last_command
	check(cmd_log.size() - cmd_n_f0 == 1 and String(last_f.get("kind", "")) == "point" and String(last_f.get("target", "")) == "tree_01" and aio_win.is_open() == true, "窗口打开时悬停 tree_01 按 F：指向照常（command_executed +%d，kind=%s target=%s）" % [cmd_log.size() - cmd_n_f0, String(last_f.get("kind", "")), String(last_f.get("target", ""))])
	var f_seq_delta: int = ai_ops._seq - ops_seq_f0
	var f_last: Dictionary = (ai_ops.ops_log[ai_ops.ops_log.size() - 1] as Dictionary) if ai_ops.ops_log.size() > 0 else {}
	zero_inj["window_open_f"] = {"seq_delta": f_seq_delta, "len_before": ops_len_f0, "len_after": ai_ops.ops_log.size(), "ai_ops_entry": f_last.duplicate(true)}
	check(f_seq_delta == 1 and String(f_last.get("op", "")) == "M_GATHER" and String(f_last.get("src", "")) == "rule", "窗口打开时按 F：WP7 起走 ai_ops 规则直连（op=%s src=%s，seq Δ=%d）" % [String(f_last.get("op", "")), String(f_last.get("src", "")), f_seq_delta])
	await _reset_world()
	aio_win.open("api")
	await _frames(3)
	# ---- 四格状态读搭子真实 state
	partner.state["hp"] = 77.0
	partner.state["hunger"] = 61.4
	partner.state["stamina"] = 55.0
	partner.state["temp"] = 35.8
	await _wait(220)
	var st_hp: String = aio_win.get_stat_text("hp")
	var st_hg: String = aio_win.get_stat_text("hunger")
	var st_st: String = aio_win.get_stat_text("stamina")
	var st_tp: String = aio_win.get_stat_text("temp")
	check(st_hp.contains("77") and st_hg.contains("61") and st_st.contains("55") and st_tp.contains("35.8"), "①状态四格读搭子真实 state：%s ｜ %s ｜ %s ｜ %s" % [st_hp, st_hg, st_st, st_tp])
	partner.state["hp"] = 42.0
	await _wait(220)
	check(aio_win.get_stat_text("hp").contains("42"), "①状态四格随搭子 state 实时刷新（hp 77→42 → %s）" % aio_win.get_stat_text("hp"))
	await _wait(220)
	var intent_txt: String = aio_win.get_intent_text()
	check(intent_txt.contains("宏 M_FOLLOW") and intent_txt.contains("执行意图") and intent_txt.contains("pending "), "②当前意图/宏块：%s" % intent_txt)
	# ---- ③ 操作：1) 宏 M_GATHER（真点按钮，目标下拉选 tree_02）
	player.pos = Vector2(640.0, 400.0)
	partner.pos = Vector2(600.0, 580.0)
	partner.set_macro("M_HOLD")   # 先站住，别被跟随拖走
	player.state = tables.status_init()
	partner.state = tables.status_init()
	await _frames(3)
	check(aio_win.select_target_id("tree_02") == true and aio_win.snapshot().get("selected_target", "") == "tree_02", "目标下拉可选 tree_02（目标数 %d）" % (aio_win.snapshot().get("targets", []) as Array).size())
	var rec_w0: int = runner.job_records.size()
	var ops_w0: int = ai_ops.ops_log.size()
	var clicked := await click_button(aio_win.macro_button("M_GATHER"))
	var last_op: Dictionary = ai_ops.ops_log[ai_ops.ops_log.size() - 1]
	check(clicked and runner.active_job_intent() == "M_GATHER" and partner.get_macro() == "M_GATHER", "③ 真点「采集」按钮 → runner 立即执行 M_GATHER（active=%s / partner=%s）" % [runner.active_job_intent(), partner.get_macro()])
	check(int(last_op.get("seq", 0)) > ops_w0 and String(last_op.get("op", "")) == "M_GATHER" and String(last_op.get("src", "")) == "macro" and String(last_op.get("result", "")) == "ok", "③ 流水：M_GATHER → ok（%d ms，src=macro）" % int(last_op.get("ms", 0)))
	await _wait(200)
	var flow_has_gather := false
	for ln in aio_win.get_flow_lines():
		if String(ln).contains("M_GATHER→ok"):
			flow_has_gather = true
	check(flow_has_gather and aio_win.get_echo_text().contains("M_GATHER") and aio_win.get_intent_text().contains("M_GATHER"), "④ 窗口流水含「M_GATHER→ok」+ 回显 + ②意见意图=M_GATHER（流水：%s）" % str(aio_win.get_flow_lines()))
	await _wait_until(func() -> bool: return runner.is_idle(), 9000)
	var rec_wg: Dictionary = _find_rec(rec_w0, "M_GATHER", "ok")
	check(not rec_wg.is_empty() and _is_depleted("tree_02"), "③ 窗口宏走完全程 result=ok，tree_02 砍倒（wood=%d）" % int(world.bag.get("wood", 0)))
	# ---- 2) 普通操作 move_to（不选目标 → 到画面中心空地）
	aio_win.select_target_id("")
	var arrived0: int = partner.point_move_arrived
	clicked = await click_button(aio_win.verb_button("move_to"))
	last_op = ai_ops.ops_log[ai_ops.ops_log.size() - 1]
	check(clicked and String(last_op.get("op", "")) == "move_to" and String(last_op.get("src", "")) == "rule" and String(last_op.get("result", "")) == "ok" and partner.is_point_moving(), "③ 真点「move_to」动词按钮 → ok（src=rule），搭子直连移动中")
	await _wait_until(func() -> bool: return not partner.is_point_moving(), 2500)
	await _wait(160)
	check(partner.point_move_arrived == arrived0 + 1 and partner.pos.distance_to(Vector2(640.0, 372.0)) <= 16.0, "③ move_to 到位 ≤0.5 m（实际距 %.1f px = %.2f m）" % [partner.pos.distance_to(Vector2(640.0, 372.0)), partner.pos.distance_to(Vector2(640.0, 372.0)) / EntityAPI.PX_PER_M])
	var flow_has_move := false
	for ln in aio_win.get_flow_lines():
		if String(ln).contains("move_to→ok"):
			flow_has_move = true
	check(flow_has_move and aio_win.get_echo_text().contains("move_to"), "④ 窗口流水含「move_to→ok」+ 回显")
	# ---- 3) 普通操作 interact（投喂 player_01，吃同一 berry +15）
	aio_win.select_target_id("player_01")
	player.state["hunger"] = 40.0
	world.bag["berry"] = 2
	clicked = await click_button(aio_win.verb_button("interact"))
	last_op = ai_ops.ops_log[ai_ops.ops_log.size() - 1]
	check(clicked and String(last_op.get("op", "")) == "interact" and String(last_op.get("result", "")) == "ok" and String(last_op.get("src", "")) == "rule", "③ 真点「interact」动词按钮（目标 player_01=投喂）→ ok（src=rule）")
	check(is_equal_approx(float(player.state.get("hunger", 0.0)), 55.0) and int(world.bag.get("berry", 0)) == 1, "③ 投喂：玩家 hunger 40→%.1f（+15 读表）、berry 2→%d" % [float(player.state.get("hunger", 0.0)), int(world.bag.get("berry", 0))])
	await _wait(160)
	var flow_has_int := false
	for ln in aio_win.get_flow_lines():
		if String(ln).contains("interact→ok"):
			flow_has_int = true
	check(flow_has_int, "④ 窗口流水含「interact→ok」")
	# ---- 4) 最优路径按钮（gather_nearest）
	player.pos = Vector2(640.0, 400.0)
	partner.pos = Vector2(600.0, 580.0)
	partner.set_macro("M_HOLD")
	await _frames(3)
	check(aio_win.select_goal("gather_nearest") == true, "goal 下拉可选 gather_nearest")
	var rec_p0: int = runner.job_records.size()
	clicked = await click_button(aio_win.plan_button())
	var lr: Dictionary = ai_ops.last_result
	var lplan: Array = lr.get("plan", [])
	check(clicked and String(lr.get("goal", "")) == "gather_nearest" and bool(lr.get("ok", false)) and lplan.size() == 1 and String((lplan[0] as Dictionary).get("macro", "")) == "M_GATHER" and int((lplan[0] as Dictionary).get("eta_ms", 0)) > 0, "③ 真点「最优路径」→ plan_best(gather_nearest)：plan=%s ｜ reason=%s" % [str(lplan), String(lr.get("chosen_reason", ""))])
	await _wait_until(func() -> bool: return runner.is_idle(), 9000)
	var rec_p := _find_rec(rec_p0, "M_GATHER", "ok")
	check(not rec_p.is_empty(), "③ 最优路径直接执行完毕 result=ok（目标 %s，steps=%s）" % [String(lr.get("target", "")), str(lr.get("steps_executed", []))])
	await _wait(200)
	var flow_has_plan := false
	for ln in aio_win.get_flow_lines():
		if String(ln).contains("plan_best→ok"):
			flow_has_plan = true
	check(flow_has_plan and aio_win.get_echo_text().contains("plan_best"), "④ 窗口流水含「plan_best→ok」+ 回显（%s）" % aio_win.get_echo_text())
	# ---- 按钮不占键盘焦点（点完按钮后无 focus owner）
	check(root.gui_get_focus_owner() == null, "点过窗口按钮后 gui focus owner = null（按钮 focus_mode=NONE，不会被 Space/Enter 误触发）")
	# ---- HUD 按钮真点击开合
	var was_open: bool = aio_win.is_open()
	clicked = await click_button(aio_win.toggle_button())
	var after_click_open: bool = aio_win.is_open()
	clicked = await click_button(aio_win.toggle_button())
	var after_click_open2: bool = aio_win.is_open()
	check(was_open and after_click_open == false and after_click_open2 == true, "HUD 按钮真点击开合：open=%s → 点击 → %s → 点击 → %s" % [str(was_open), str(after_click_open), str(after_click_open2)])
	key_tap(KEY_F8)
	await _frames(3)
	check(aio_win.is_open() == false, "F8 再按 → 窗口关闭")
	window_ev = aio_win.snapshot()
	window_ev["toggle_log"] = aio_win.get_toggle_log()
	window_ev["clicks"] = aio_win.get_clicks()
	window_ev["partner_state_at_capture"] = partner.state.duplicate(true)

	# ============================================================ F. 公平性对照
	print("")
	print("================ F. 公平性对照（同一函数 / 同一表 / 固定步进）================")
	var dt := 0.05
	var steps := 1200   # 60 s
	var cases: Array = []
	var c1 := {"name": "day_calm_60s", "desc": "白昼静置 60 s（hunger 衰减→hp 回复条件→temp 回温→stamina 上限）", "init": tables.status_init(), "ctx": {"is_night": false, "torch_held": false, "near_campfire": false}}
	var c2 := {"name": "night_starving_cold_60s", "desc": "夜间饥饿归零+低温 60 s（饥饿扣血 / 冻结扣血 / 体温夹到 min_c）", "init": {"hp": 90.0, "hunger": 0.6, "stamina": 12.0, "temp": 35.6}, "ctx": {"is_night": true, "torch_held": false, "near_campfire": false}}
	var c3 := {"name": "night_campfire_torch_60s", "desc": "夜间营火+火把 60 s（回温到 max_c 后 hp 条件回复）", "init": tables.status_init(), "ctx": {"is_night": true, "torch_held": true, "near_campfire": true}}
	cases = [c1, c2, c3]
	var fair_cases: Array = []
	var fair_all_equal := true
	for cc in cases:
		var cd: Dictionary = cc
		var sa: Dictionary = (cd["init"] as Dictionary).duplicate(true)
		var sb: Dictionary = (cd["init"] as Dictionary).duplicate(true)
		var ctxd: Dictionary = cd["ctx"]
		for i in steps:
			tables.tick_state(sa, dt, ctxd)   # 玩家槽
			tables.tick_state(sb, dt, ctxd)   # 搭子槽（同一函数同一表同一 ctx 同一 dt）
		var max_diff := 0.0
		var diffs: Dictionary = {}
		for k in ["hp", "hunger", "stamina", "temp"]:
			var d: float = abs(float(sa[k]) - float(sb[k]))
			diffs[k] = snappedf(d, 0.000001)
			max_diff = maxf(max_diff, d)
		var eq := max_diff <= 1e-3
		if not eq:
			fair_all_equal = false
		fair_cases.append({"name": String(cd["name"]), "desc": String(cd["desc"]), "init": cd["init"], "ctx": cd["ctx"], "dt": dt, "steps": steps, "duration_s": snappedf(dt * steps, 0.01), "player_after": sa, "partner_after": sb, "abs_diff": diffs, "max_abs_diff": snappedf(max_diff, 0.000001), "equal_within_1e-3": eq})
		print("   [%s] %s 玩家=%s 搭子=%s max_diff=%s" % ["PASS" if eq else "FAIL", String(cd["name"]), str(_round4(sa)), str(_round4(sb)), str(max_diff)])
	check(fair_all_equal and fair_cases.size() == 3, "F1 同起点 60 s 固定 dt=0.05 步进 1200 步（3 组 ctx）：玩家/搭子 hp·hunger·stamina·temp 逐项相等（容差 1e-3）")
	var f1: Dictionary = fair_cases[0]
	check(is_equal_approx(float((f1["player_after"] as Dictionary)["hunger"]), 80.0 - 0.0222 * 60.0) and is_equal_approx(float((f1["player_after"] as Dictionary)["temp"]), 37.5), "F1 量级合理：白昼 60 s hunger 80→%.4f（-0.0222×60）、temp→%.1f（回温夹 max_c）" % [float((f1["player_after"] as Dictionary)["hunger"]), float((f1["player_after"] as Dictionary)["temp"])])
	var f2: Dictionary = fair_cases[1]
	var temp_min_c: float = tables.stat_min("temp")
	var want_temp_c: float = clampf(35.6 + tables.night_decay_c_per_s() * 60.0, temp_min_c, tables.stat_max("temp"))
	check(float((f2["player_after"] as Dictionary)["hunger"]) == 0.0 and absf(float((f2["player_after"] as Dictionary)["temp"]) - want_temp_c) <= 0.0002 and float((f2["player_after"] as Dictionary)["hp"]) < 90.0, "F1 夜间饥饿+低温 60 s 真生效：hunger→0、temp→%.2f（表 clamp(35.6+%.3f×60)=%.2f，min_c=%.1f）、hp 90→%.2f" % [float((f2["player_after"] as Dictionary)["temp"]), tables.night_decay_c_per_s(), want_temp_c, temp_min_c, float((f2["player_after"] as Dictionary)["hp"])])
	# F2 吃同一 berry：同恢复
	var sa2 := {"hp": 100.0, "hunger": 50.0, "stamina": 100.0, "temp": 36.5}
	var sb2 := sa2.duplicate(true)
	var bag_a := {"berry": 3}
	var bag_b := {"berry": 3}
	var ea: Dictionary = tables.eat_food(sa2, bag_a, "berry")
	var eb: Dictionary = tables.eat_food(sb2, bag_b, "berry")
	check(bool(ea.get("ok", false)) and bool(eb.get("ok", false)) and is_equal_approx(float(ea.get("gain", 0.0)), 15.0) and is_equal_approx(float(eb.get("gain", 0.0)), 15.0) and float(sa2["hunger"]) == float(sb2["hunger"]) and is_equal_approx(float(sa2["hunger"]), 65.0) and int(bag_a["berry"]) == int(bag_b["berry"]) and int(bag_a["berry"]) == 2, "F2 吃同一 berry：双方 hunger 50→%.1f（+%.0f 读表 s0_items.berry.use_effect.hunger）且 bag 3→%d" % [float(sa2["hunger"]), float(ea.get("gain", 0.0)), int(bag_a["berry"])])
	# F3 吃同一食物被拒/不足：行为一致
	var sa3 := {"hp": 100.0, "hunger": 50.0, "stamina": 100.0, "temp": 36.5}
	var sb3 := sa3.duplicate(true)
	var bag_e: Dictionary = {"berry": 0}
	var bag_f: Dictionary = {"berry": 0}
	var za: Dictionary = tables.eat_food(sa3, bag_e, "berry")
	var zb: Dictionary = tables.eat_food(sb3, bag_f, "berry")
	var same_zero: bool = not bool(za.get("ok", true)) and not bool(zb.get("ok", true)) and String(za.get("reason", "")) == String(zb.get("reason", "")) and String(za.get("reason", "")) == "no_food" and float(sa3["hunger"]) == float(sb3["hunger"]) and float(sa3["hunger"]) == 50.0
	var bag_g: Dictionary = {"berry": 1}
	var bag_h: Dictionary = {"berry": 1}
	var seq_a: Array = []
	var seq_b: Array = []
	for i in 2:
		var xa: Dictionary = tables.eat_food(sa3, bag_g, "berry")
		var xb: Dictionary = tables.eat_food(sb3, bag_h, "berry")
		seq_a.append("%s/%s/%.1f" % [str(xa.get("ok", false)), String(xa.get("reason", "")), float(sa3["hunger"])])
		seq_b.append("%s/%s/%.1f" % [str(xb.get("ok", false)), String(xb.get("reason", "")), float(sb3["hunger"])])
	var same_one: bool = seq_a == seq_b and String(seq_a[1]) == "false/no_food/65.0"
	check(same_zero and same_one, "F3 吃同一食物被拒/不足行为一致：空袋 → 双方 no_food 且饥饿不变（50.0）；仅 1 个 → 双方首吃 ok（→65.0）二吃 no_food（%s vs %s）" % [str(seq_a), str(seq_b)])
	# F4 受同种攻击掉血 −30 相等
	var sa4 := tables.status_init()
	var sb4 := tables.status_init()
	var dmg_read: float = tables.partner_attack_damage()
	var da: Dictionary = tables.apply_damage(sa4, dmg_read)
	var db: Dictionary = tables.apply_damage(sb4, dmg_read)
	check(is_equal_approx(dmg_read, 30.0) and float(sa4["hp"]) == float(sb4["hp"]) and is_equal_approx(float(sa4["hp"]), 70.0) and is_equal_approx(float(da.get("dropped", 0.0)), 30.0) and is_equal_approx(float(db.get("dropped", 0.0)), 30.0), "F4 受同种攻击：双方 hp 100→%.1f（−%.0f，读表 s0_threat.partner_attack_damage）相等" % [float(sa4["hp"]), float(da.get("dropped", 0.0))])
	fairness = {"meta": {"dt": dt, "steps": steps, "duration_s": dt * steps, "tolerance": 0.001, "source_table": "s0_status.json / s0_partner.json / s0_threat.json / s0_items.json（只读）", "shared_fn": "GameTables.tick_state / eat_food / apply_damage / apply_stamina_cost"}, "tick_cases": fair_cases, "eat_berry": {"player": {"result": ea, "state_after": sa2, "bag_after": bag_a}, "partner": {"result": eb, "state_after": sb2, "bag_after": bag_b}, "equal": true}, "eat_reject": {"zero_bag": {"player": za, "partner": zb, "equal": same_zero, "state_after": {"player": sa3, "partner": sb3}}, "one_bag_seq": {"player": seq_a, "partner": seq_b, "equal": same_one}}, "attacked": {"dmg": dmg_read, "player": da, "partner": db, "equal": float(sa4["hp"]) == float(sb4["hp"])}, "read_table_follows": {}}

	# ============================================================ G. 读表随动（临时副本，不改 GLM 表）
	print("")
	print("================ G. 读表随动（临时副本目录 → 组件数值随表变 → 复原）================")
	tmptab_dir = ev_dir.path_join("_tmp_tables_wp65")
	DirAccess.make_dir_recursive_absolute(tmptab_dir)
	for f in TABLE_FILES:
		DirAccess.copy_absolute(tables.config_dir.path_join(f), tmptab_dir.path_join(f))
	# 改临时副本：FEED_HUNGER_GAIN 15→21；partner_attack_damage 30→44；gather -3→-7；hunger decay 0.0222→0.1；day_regen 0.02→0.05；berry.hunger 15→18；hunger.init 80→77
	var sp: String = tmptab_dir.path_join("s0_status.json")
	var sj: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(sp))
	sj["hunger"]["init"] = 77
	sj["hunger"]["decay_points_per_s"] = 0.1
	sj["temp"]["day_regen_c_per_s"] = 0.05
	sj["stamina"]["cost_points"]["gather"] = -7
	var fw1 := FileAccess.open(sp, FileAccess.WRITE)
	fw1.store_string(JSON.stringify(sj, "  "))
	fw1.close()
	var pp2: String = tmptab_dir.path_join("s0_partner.json")
	var pj: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(pp2))
	pj["partner"]["executor_constants"]["FEED_HUNGER_GAIN"] = 21
	var fw2 := FileAccess.open(pp2, FileAccess.WRITE)
	fw2.store_string(JSON.stringify(pj, "  "))
	fw2.close()
	var tp: String = tmptab_dir.path_join("s0_threat.json")
	var tj: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(tp))
	tj["threat"]["partner_attack_damage"] = 44
	var fw3 := FileAccess.open(tp, FileAccess.WRITE)
	fw3.store_string(JSON.stringify(tj, "  "))
	fw3.close()
	var ip: String = tmptab_dir.path_join("s0_items.json")
	var ij: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ip))
	ij["items"]["berry"]["use_effect"]["hunger"] = 18
	var fw4 := FileAccess.open(ip, FileAccess.WRITE)
	fw4.store_string(JSON.stringify(ij, "  "))
	fw4.close()

	var t2: GameTables = GameTables.reload_shared(tmptab_dir)
	_swap_tables(t2)
	var rt: Dictionary = {"tmp_dir": tmptab_dir, "before": {"FEED_HUNGER_GAIN": v_feed, "partner_attack_damage": v_dmg, "stamina_gather": v_cg, "berry_eat": v_eat, "hunger_init": 80.0, "decay": 0.0222, "day_regen": 0.02}}
	rt["after_load"] = {"FEED_HUNGER_GAIN": t2.feed_hunger_gain(), "partner_attack_damage": t2.partner_attack_damage(), "stamina_gather": t2.stamina_cost("gather"), "berry_eat": t2.eat_effect_hunger("berry"), "hunger_init": float(t2.status_init()["hunger"])}
	check(is_equal_approx(t2.feed_hunger_gain(), 21.0) and is_equal_approx(t2.partner_attack_damage(), 44.0) and is_equal_approx(t2.stamina_cost("gather"), -7.0) and is_equal_approx(t2.eat_effect_hunger("berry"), 18.0) and is_equal_approx(float(t2.status_init()["hunger"]), 77.0), "G1 临时副本生效：FEED_HUNGER_GAIN 15→%s ｜ attack_damage 30→%s ｜ gather -3→%s ｜ berry.hunger 15→%s ｜ hunger.init 80→%s" % [str(t2.feed_hunger_gain()), str(t2.partner_attack_damage()), str(t2.stamina_cost("gather")), str(t2.eat_effect_hunger("berry")), str(t2.status_init()["hunger"])])
	# G2 组件随表动：input_map 伤害 / ai_ops attack 伤害 / runner 引用同一表 / tick 衰减 / 吃 berry
	var im_dmg: float = input_layer._attack_damage()
	var sim_tick: Dictionary = t2.tick_state({"hp": 100.0, "hunger": 80.0, "stamina": 100.0, "temp": 36.5}, 10.0, {})
	await _reset_world()
	partner.pos = Vector2(950.0, 430.0)   # 距 player_01 14px、距 grass_03 51px（≤2.5 m）、距 threat 70.7px（<8 m、离玩家>1.8 m 不触发 reflex）
	player.pos = Vector2(960.0, 440.0)
	th_fair = _spawn_threat("threat_wp65_tbl", Vector2(1020.0, 420.0), 100.0)
	await _frames(2)
	partner.state["stamina"] = 80.0
	var r_atk: Dictionary = ai_ops.op_execute("attack", {"target": "threat_wp65_tbl"})
	var st_after_atk: float = float(partner.state.get("stamina", 0.0))   # 80 − 5（attack 随表仍 -5）= 75
	var thf := world._objects["threat_wp65_tbl"] as WorldObject
	player.state["hunger"] = 40.0
	world.bag["berry"] = 1
	var r_eat: Dictionary = ai_ops.op_execute("interact", {"target": "player_01", "item": "berry"})
	var res_gr: Dictionary = ai_ops.op_execute("interact", {"target": "grass_03"})
	# grass_03 在 (900,420)，搭子在 (980,420) → 距 2.5 m 内？80px=2.5m 正好边界 → 先靠近一点确保不因距离被拒
	var grass_res_ok := bool(res_gr.get("ok", false))
	rt["components"] = {"input_map_attack_damage": im_dmg, "runner_tables_is_t2": runner._tbl() == t2, "ai_ops_attack_hp_after": thf.hp, "ai_ops_attack_result": String(r_atk.get("result", "")), "tick_10s": sim_tick.get("after", {}), "feed_after": float(player.state.get("hunger", 0.0)), "eat_res": r_eat, "gather_res_ok": grass_res_ok, "partner_stamina_after_gather": float(partner.state.get("stamina", 0.0))}
	check(is_equal_approx(im_dmg, 44.0) and runner._tbl() == t2, "G2 input_map._attack_damage() 随表 → %s；runner 读同一表实例=%s" % [str(im_dmg), str(runner._tbl() == t2)])
	check(bool(r_atk.get("ok", false)) and is_equal_approx(thf.hp, 56.0), "G2 ai_ops attack 随表：threat 100→%.1f（单刀 44）" % thf.hp)
	check(is_equal_approx(float(sim_tick["after"]["hunger"]), 79.0) and is_equal_approx(float(sim_tick["after"]["temp"]), 37.0), "G2 tick 随表：10 s 后 hunger 80→%.2f（decay 0.1/s）、temp 36.5→%.2f（day_regen 0.05/s）" % [float(sim_tick["after"]["hunger"]), float(sim_tick["after"]["temp"])])
	check(is_equal_approx(float(player.state.get("hunger", 0.0)), 58.0) and int(world.bag.get("berry", 0)) == 0, "G2 进食随表：berry.hunger=18 → 玩家 40→%.1f" % float(player.state.get("hunger", 0.0)))
	check(is_equal_approx(st_after_atk, 75.0), "G2 attack 体力消耗：80 − 5 → %.1f（attack 仍 -5）" % st_after_atk)
	check(grass_res_ok and is_equal_approx(float(partner.state.get("stamina", 0.0)), 68.0), "G2 gather 体力消耗随表：gather -3→-7 → 75→%.1f（ok=%s）" % [float(partner.state.get("stamina", 0.0)), str(grass_res_ok)])
	# 复原
	var t3: GameTables = GameTables.reload_shared()
	_swap_tables(t3)
	var rt_after: Dictionary = {"FEED_HUNGER_GAIN": t3.feed_hunger_gain(), "partner_attack_damage": t3.partner_attack_damage(), "stamina_gather": t3.stamina_cost("gather"), "berry_eat": t3.eat_effect_hunger("berry"), "hunger_init": float(t3.status_init()["hunger"]), "input_map_attack_damage": input_layer._attack_damage()}
	rt["restored"] = rt_after
	check(is_equal_approx(t3.feed_hunger_gain(), 15.0) and is_equal_approx(t3.partner_attack_damage(), 30.0) and is_equal_approx(t3.stamina_cost("gather"), -3.0) and is_equal_approx(t3.eat_effect_hunger("berry"), 15.0) and float(t3.status_init()["hunger"]) == 80.0 and is_equal_approx(input_layer._attack_damage(), 30.0), "G3 复原共享表：15 / 30 / -3 / 15 / 80 / input_map 30（实际 %s）" % str(rt_after))
	# 清理临时副本
	for f in TABLE_FILES:
		DirAccess.remove_absolute(tmptab_dir.path_join(f))
	DirAccess.remove_absolute(tmptab_dir)
	rt["tmp_removed"] = not DirAccess.dir_exists_absolute(tmptab_dir)
	fairness["read_table_follows"] = rt
	read_table = rt
	# GLM 原表 sha256 前后一致
	var sha_same := true
	for f in TABLE_FILES:
		table_sha_after[f] = _sha(tables.config_dir.path_join(f))
		if table_sha_after[f] != table_sha_before[f]:
			sha_same = false
	check(sha_same, "GLM 只读表 4 文件 sha256 前后一致（只读不改）：%s" % str(table_sha_before))
	check(bool(rt.get("tmp_removed", false)), "临时副本目录已清理（%s）" % tmptab_dir)

	# ============================================================ 收尾导出
	print("")
	print("================ 收尾：日志核对 + 证据导出 ================")
	var new_rows := _rows()
	var keys_bad := 0
	for rr in new_rows:
		for k in ROW_KEYS:
			if not (rr as Dictionary).has(k):
				keys_bad += 1
	check(keys_bad == 0, "framework_log 本轮新增 %d 行，11 字段全部合法（缺字段 %d）" % [new_rows.size(), keys_bad])
	var act_out: Array = []
	for rr in new_rows:
		if String((rr as Dictionary).get("evt", "")) == "action":
			act_out.append(JSON.stringify(rr))
	var f1o := FileAccess.open(ev_dir.path_join("wp6_5_framework_log_action_rows.jsonl"), FileAccess.WRITE)
	if f1o != null:
		f1o.store_string("\n".join(act_out) + "\n")
		f1o.close()
	_write_json(ev_dir.path_join("wp6_5_fairness.json"), fairness)
	_write_json(ev_dir.path_join("wp6_5_window.json"), window_ev)
	_write_json(ev_dir.path_join("wp6_5_ops.json"), {"ops_log": ai_ops.ops_log.duplicate(true), "action_rows": ai_ops.action_rows.duplicate(true), "macros": runner.macro_names(), "verbs": SchemaGate.VERBS.duplicate(), "ops_log_cap": AiOpsChannel.OPS_LOG_CAP, "last_result": ai_ops.last_result.duplicate(true)})
	var summary := {
		"pass": passes, "fail": fails.size(), "fails": fails,
		"tables": {"config_dir": tables.config_dir, "partner_mirror": tables.partner_mirror, "missing_keys": tables.missing_keys.duplicate(), "load_errors": tables.load_errors.duplicate(), "status_init": tables.status_init(), "feed_hunger_gain": tables.feed_hunger_gain(), "partner_attack_damage": tables.partner_attack_damage(), "eat_effect_berry": tables.eat_effect_hunger("berry"), "stamina_cost": {"attack": tables.stamina_cost("attack"), "forced_attack": tables.stamina_cost("forced_attack"), "gather": tables.stamina_cost("gather")}, "stamina_block_below": tables.stamina_block_below(), "sha256_before": table_sha_before, "sha256_after": table_sha_after},
		"static_grep": static_grep, "zero_injection": zero_inj, "window": window_ev,
		"fairness_digest": {"tick_cases": fair_cases, "eat_ok": true, "attacked_hp_after": float(sa4["hp"]), "read_table_follows": rt},
		"counts": {"ops_log_len": ai_ops.ops_log.size(), "action_rows_log": act_out.size(), "ai_ops_action_rows": ai_ops.action_rows.size(), "job_records": runner.job_records.size(), "direct_log": runner.direct_log.size()},
		"runner_snapshot": {"executed_total": runner.executed_total, "direct_log": runner.direct_log, "job_records_count": runner.job_records.size()},
		"ticker": ticker.snapshot(),
	}
	_write_json(ev_dir.path_join("wp6_5_summary.json"), summary)
	print("== WP6.5 AI_OPS TEST: %s（PASS %d / FAIL %d）==" % ["PASS" if fails.is_empty() else "FAIL", passes, fails.size()])
	if not fails.is_empty():
		for f in fails:
			print("   FAILED: " + f)
	quit(0 if fails.is_empty() else 1)

func _round4(d: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for k in d.keys():
		out[k] = snappedf(float(d[k]), 0.0001)
	return out