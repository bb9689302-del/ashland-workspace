extends SceneTree
## S0 WP6 实测：D11 危机事件 v0（0 Token L0 反射）· D10 肌肉层抢占 · D9 兜底三件套 · 断网/超时 + 静止 200 ms 量测
## 运行：Godot --headless --path project/godot --script res://tests/wp6_fallback_test.gd -- --evidence=<dir>
## 结构：0 配置校验 → A 四类危机事件 → B 四类抢占（含旧回包作废/恢复）→ C D9 三件套 → D 断网/超时/静止量测 → 收尾导出
## 全部走真实键鼠（Input.parse_input_event，与真实输入同一通路）+ 真实网关/执行器/日志写入器；不依赖 LLM。

const SCENES8: Array = ["stuck", "no_target", "no_food", "hurt", "hp_low", "threat_touch", "nightfall", "idle"]
const ROW_KEYS: Array = ["ts", "tick", "stage", "evt", "actor", "target", "src", "tok_in", "tok_out", "lat_ms", "result"]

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
var fb: FallbackPool = null
var ev0: EventV0 = null
var pool_scenes: Dictionary = {}
var log_path: String = ""
var log_before: int = 0
var trace: Dictionary = {}
var static_records: Array = []
var t_seq0: int = 0
var th_d3: Entity = null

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

func _last_row(evt: String, match_kv: String = "") -> Dictionary:
	var rows := _rows()
	for i in range(rows.size() - 1, -1, -1):
		var r: Dictionary = rows[i]
		if String(r.get("evt", "")) != evt:
			continue
		if match_kv != "":
			var kv := match_kv.split("=")
			if kv.size() == 2 and String(r.get(kv[0], "")) != kv[1]:
				continue
		return r
	return {}

func _count_rows(evt: String, src: String = "", result: String = "") -> int:
	var n := 0
	for r in _rows():
		if String((r as Dictionary).get("evt", "")) != evt:
			continue
		if src != "" and String((r as Dictionary).get("src", "")) != src:
			continue
		if result != "" and String((r as Dictionary).get("result", "")) != result:
			continue
		n += 1
	return n

func _write_json(path: String, data: Variant) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(data, "  ", false))
		f.close()

## 注入坐标换算：view → 窗口事件坐标（同 wp1：headless 下窗口 64×64，final_transform 缩放 0.05）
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

# ================================================================== 可见状态快照（静止 200 ms 口径）

func _vis() -> Dictionary:
	return {
		"pos": partner.pos, "facing": partner.facing,
		"macro": partner.get_macro(), "bubble": partner.get_bubble_text(),
		"bubble_override": partner.bubble_is_override(), "pose": partner.get_silence_pose(),
		"verb": String(partner.action_slot.get("verb", "")), "target": String(partner.action_slot.get("target", "")),
	}

## 可见变化判据（任一项成立 = 搭子有可见反应）：宏切换 / 气泡文案 / 沉默姿态 / 朝向变化(1-dot>0.02) / 位移 ≥2 px / 动作槽
func _vis_diff(a: Dictionary, b: Dictionary) -> Array:
	var out: Array = []
	if String(a.get("macro", "")) != String(b.get("macro", "")):
		out.append("macro:%s→%s" % [String(a.get("macro", "")), String(b.get("macro", ""))])
	if String(a.get("bubble", "")) != String(b.get("bubble", "")):
		out.append("bubble")
	if String(a.get("pose", "")) != String(b.get("pose", "")):
		out.append("pose:%s→%s" % [String(a.get("pose", "")), String(b.get("pose", ""))])
	var fa: Vector2 = a.get("facing", Vector2.ZERO)
	var fb2: Vector2 = b.get("facing", Vector2.ZERO)
	if fa.length() > 0.001 and fb2.length() > 0.001 and 1.0 - fa.normalized().dot(fb2.normalized()) > 0.02:
		out.append("facing")
	if (a.get("pos", Vector2.ZERO) as Vector2).distance_to(b.get("pos", Vector2.ZERO)) >= 2.0:
		out.append("pos:%.1fpx" % (a.get("pos", Vector2.ZERO) as Vector2).distance_to(b.get("pos", Vector2.ZERO)))
	if String(a.get("verb", "")) != String(b.get("verb", "")) or String(a.get("target", "")) != String(b.get("target", "")):
		out.append("action_slot")
	return out

## 触发→首个可见变化（逐帧看搭子可见状态；返回 {"ms": 毫秒 或 -1, "diff": [...]}）
## S1-B #3：自主微行为（踱步/转向观察）造成的 pos/facing 变化不算 F-09「有可见反应」——静止判据不把自主微行为当静止消除。
func _first_visible(t0: int, before: Dictionary, timeout_ms: int = 400) -> Dictionary:
	var t_end := Time.get_ticks_msec() + timeout_ms
	var micro0 := String(partner.get_micro_state().get("behavior", ""))
	while Time.get_ticks_msec() < t_end:
		await process_frame
		var d := _vis_diff(before, _vis())
		if micro0 != "" or String(partner.get_micro_state().get("behavior", "")) != "":
			var d2: Array = []
			for s in d:
				var ss := String(s)
				if ss == "facing" or ss.begins_with("pos:"):
					continue
				d2.append(s)
			d = d2
		if d.size() > 0:
			return {"ms": Time.get_ticks_msec() - t0, "diff": d}
	return {"ms": -1, "diff": []}

# ================================================================== 场景工具

func _in_pool(scene: String, text: String) -> bool:
	var arr: Variant = pool_scenes.get(scene, null)
	return typeof(arr) == TYPE_ARRAY and (arr as Array).has(text)

func _last_event(evt: String, result: String = "") -> Dictionary:
	for i in range(ev0.event_log.size() - 1, -1, -1):
		var r: Dictionary = ev0.event_log[i]
		if String(r.get("evt", "")) != evt:
			continue
		if result != "" and String(r.get("result", "")) != result:
			continue
		return r
	return {}

func _count_events(evt: String, result: String = "") -> int:
	var n := 0
	for r in ev0.event_log:
		if String((r as Dictionary).get("evt", "")) != evt:
			continue
		if result != "" and String((r as Dictionary).get("result", "")) != result:
			continue
		n += 1
	return n

func _last_end(evt: String = "") -> Dictionary:
	for i in range(ev0.end_log.size() - 1, -1, -1):
		var r: Dictionary = ev0.end_log[i]
		if evt == "" or String(r.get("evt", "")) == evt:
			return r
	return {}

func _pkt(intent: String, actions: Array, line: String = "好的，我照做。", mood: String = "calm", ttl: int = 2000) -> Dictionary:
	return {"v": 1, "intent": intent, "actions": actions, "line": line, "mood": mood, "ttl_ms": ttl}

func _mv(target: String) -> Dictionary:
	return {"verb": "move_to", "target": target, "arg": {}}

func _wt() -> Dictionary:
	return {"verb": "wait", "target": "", "arg": {}}

func _it(target: String, arg: Dictionary = {}) -> Dictionary:
	return {"verb": "interact", "target": target, "arg": arg}

func _atk(target: String) -> Dictionary:
	return {"verb": "attack", "target": target, "arg": {}}

func _send(pkt: Dictionary, tag: String = "") -> Dictionary:
	var res: Dictionary = gw.deliver_model_output(pkt, {"phase": "wp6:" + tag, "tok_in": 120, "tok_out": 24, "lat_ms": 40})
	if not bool(res.get("ok", false)):
		print("  !! 网关拒绝（%s）：%s %s" % [tag, String(res.get("reason_code", "")), String(res.get("message", ""))])
	return res

func _place(ppos: Vector2, plpos: Vector2) -> void:
	partner.pos = ppos
	player.pos = plpos
	await _frames(2)

## 摆好位置并等搭子走到 M_FOLLOW 静位（≤83 px）停稳
## WP9.5 改前置：M_FOLLOW 默认松弛带（≤10 m 原地不动），此处按旧口径显式置 tight（keep 2.5 m）以等「走到静位」
func _settle(ppos: Vector2, plpos: Vector2) -> void:
	partner.set_follow_tight(true)
	partner.pos = ppos
	player.pos = plpos
	await _wait_until(func(): return partner.pos.distance_to(player.pos) <= 83.0, 1500)
	await _frames(3)

func _spawn_threat(id: String, p: Vector2, hp: float) -> Entity:
	var o := WorldObject.new()
	world.add_child(o)
	o.setup_entity(id, "threat", p)
	o.configure("threat", 0, hp)
	api.register(o)
	world._objects[id] = o
	return o

func _find_rec(from_idx: int, intent: String, result: String, reason_prefix: String) -> Dictionary:
	for i in range(from_idx, runner.job_records.size()):
		var r: Dictionary = runner.job_records[i]
		if String(r.get("intent", "")) != intent:
			continue
		if result != "" and String(r.get("result", "")) != result:
			continue
		if reason_prefix != "" and not String(r.get("reason", "")).begins_with(reason_prefix):
			continue
		return r
	return {}

func _wait_rec(from_idx: int, intent: String, result: String, reason_prefix: String, timeout_ms: int) -> Dictionary:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < timeout_ms:
		var r := _find_rec(from_idx, intent, result, reason_prefix)
		if not r.is_empty():
			return r
		await process_frame
	return _find_rec(from_idx, intent, result, reason_prefix)

func _has_trace_kind(rec: Dictionary, kind: String) -> bool:
	for ev in (rec.get("trace", []) as Array):
		if String((ev as Dictionary).get("kind", "")) == kind:
			return true
	return false

func _has_superseded(prefix: String, from_idx: int) -> bool:
	for i in range(from_idx, runner.superseded_log.size()):
		if String((runner.superseded_log[i] as Dictionary).get("where", "")).begins_with(prefix):
			return true
	return false

## D3 复位：关轮盘/解锁/取消移动/搭子回 M_FOLLOW 静位/hp=100/威胁移远/事件收场
func _reset_phase(settle_ms: int = 0) -> void:
	if input_layer.is_wheel_open():
		key_tap(KEY_Q)
	if input_layer.get_locked_id() != "":
		key_tap(KEY_TAB)
	player.cancel_move_target()
	player.clear_action()
	partner.set_macro("M_FOLLOW")
	partner.set_follow_tight(true)   # WP9.5 改前置：D3 脚本序列按旧收紧跟随口径量「搭子跟随起步/转向」
	partner.clear_bubble()
	partner.silence_pose = ""
	player.pos = Vector2(640.0, 400.0)
	partner.pos = Vector2(568.0, 412.0)
	partner.facing = Vector2(-1.0, 0.0)
	player.state["hp"] = 100.0
	if th_d3 != null and is_instance_valid(th_d3):
		th_d3.pos = Vector2(1240.0, 680.0)
	await _frames(2)
	if not ev0.active_event().is_empty():
		# WP9 批 3 · F-10：nightfall 气泡到期不再结束（三条件先到：天黑落地 t≥300 / 点燃火源 / 进营地 3 m）
		#   → 本测试收场统一走「天黑落地」条件：把 tod 推到 300.4，事件即按 daylight_landed 结束
		var aev := String(ev0.active_event().get("evt", ""))
		if aev == "nightfall":
			var day0 := int(floor(ev0.time_s / 480.0))
			if ev0.time_s - float(day0) * 480.0 < 300.0:
				ev0.time_s = float(day0) * 480.0 + 300.4
		await _wait_until(func(): return ev0.active_event().is_empty(), 3500)
	if settle_ms > 0:
		await _wait(settle_ms)

func _record_static(name: String, kind: String, t0: int, r: Dictionary) -> void:
	var ms := int(r.get("ms", -1))
	var rec := {"seq": static_records.size() + 1, "name": name, "kind": kind, "t_seq_ms": t0 - t_seq0, "first_visible_ms": ms, "diff": r.get("diff", []), "static": (ms < 0 or ms > 200)}
	static_records.append(rec)

# ================================================================== 主流程

func _run() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("--evidence="):
			ev_dir = s.split("=")[1]
	if ev_dir == "":
		ev_dir = ProjectSettings.globalize_path("res://").path_join("../qa/gates/S0_WP6_20261222").simplify_path()
	DirAccess.make_dir_recursive_absolute(ev_dir)
	print("== WP6 FALLBACK/EVENT TEST evidence=%s ==" % ev_dir)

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
	fb = main.get_node_or_null("FallbackPool") as FallbackPool
	ev0 = main.get_node_or_null("EventV0") as EventV0
	if world == null or api == null or partner == null or player == null or input_layer == null or gw == null or runner == null or lw == null or fb == null or ev0 == null:
		check(false, "main.tscn 装配缺节点（world/api/partner/player/input_layer/gateway/macro_runner/log_writer/fallback_pool/event_v0）")
		quit(1)
		return
	var pv: Variant = JSON.parse_string(FileAccess.get_file_as_string(runner.project_dir.path_join("config/pool_sentences.json")))
	pool_scenes = (pv as Dictionary).get("scenes", {}) if typeof(pv) == TYPE_DICTIONARY else {}
	log_path = lw.current_path
	log_before = _read_lines(log_path).size()
	ev0.auto_time = false   # 测试确定性：游戏日计时由用例手动推进（产品默认 auto_time=true）

	# ------------------------------------------------------------ 0. 配置校验
	print("-- 0. 配置校验（event_v0.json / pool_sentences.json / macros.json）")
	check(fb.parse_errors.is_empty(), "FallbackPool.configure 校验通过（pool_sentences 8 场景 ≥8 条 × 10–20 字 + 六宏白名单）：%s" % str(fb.parse_errors))
	check(ev0.parse_errors.is_empty(), "EventV0.configure 校验通过（4 类事件阈值/冷却 + 反射宏 ∈ 六宏）：%s" % str(ev0.parse_errors))
	print("   pool 校验：total=%d len=%d..%d dedup_window=%d fallback_macro=%s macros=%s" % [int(fb.validation.get("total_sentences", 0)), int(fb.validation.get("len_min", 0)), int(fb.validation.get("len_max", 0)), fb.dedup_window, fb.fallback_macro, str(fb.macro_names)])
	print("   event_v0 阈值/冷却：hurt cd=%ss min_drop=%s ｜ hp_low ≤%s 复位>%s ｜ threat_touch r=%sm release×%s cd=%ss ｜ nightfall 天黑前%ss 每游戏日1次 ｜ day=%ss daylight=%ss" % [
		str(ev0._ev("hurt").get("cooldown_s", 0)), str(ev0._ev("hurt").get("min_hp_drop", 0)),
		str(ev0._ev("hp_low").get("threshold", 0)), str(ev0._ev("hp_low").get("reset_above", 0)),
		str(ev0._ev("threat_touch").get("radius_m", 0)), str(ev0._ev("threat_touch").get("release_radius_mult", 0)), str(ev0._ev("threat_touch").get("cooldown_s", 0)),
		str(ev0._ev("nightfall").get("pre_warn_s", 0)),
		str(ev0.cfg.get("day_cycle", {}).get("day_length_s", 0)), str(ev0.cfg.get("day_cycle", {}).get("daylight_s", 0))])

	# ============================================================ A. D11 四类危机事件（0 Token L0 反射）
	print("")
	print("================ A. D11 危机事件 v0（4 类）================")
	var evt_rows0 := _count_rows("hurt") + _count_rows("hp_low") + _count_rows("threat_touch") + _count_rows("nightfall")

	# ---- A1 hurt
	print("-- A1 hurt（玩家 hp 100→80；冷却 5 s；每次受伤一次）")
	await _settle(Vector2(560.0, 300.0), Vector2(690.0, 400.0))
	player.state["hp"] = 100.0
	await _frames(2)
	var c_hurt0 := _count_events("hurt", "ok")
	var vis_a1 := _vis()
	var t_a1 := Time.get_ticks_msec()
	player.state["hp"] = 80.0
	var fv_a1 := await _first_visible(t_a1, vis_a1)
	check(int(fv_a1.ms) >= 0 and int(fv_a1.ms) <= 200, "A1 hurt：触发→首个可见变化 %d ms ≤ 200（%s）" % [int(fv_a1.ms), str(fv_a1.diff)])
	var r_a1 := _last_event("hurt", "ok")
	check(not r_a1.is_empty() and int(r_a1.get("lat_ms", 999)) <= 50, "A1 hurt 触发：lat_ms=%d ms（检测→反应，日志行同值）" % int(r_a1.get("lat_ms", -1)))
	check(_in_pool("hurt", String(r_a1.get("sentence", ""))) and partner.get_bubble_text() == String(r_a1.get("sentence", "")), "A1 hurt 气泡 = pool_sentences.json::hurt 原句：%s" % String(r_a1.get("sentence", "")))
	var row_a1 := _last_row("hurt", "result=ok")
	check(String(row_a1.get("actor", "")) == "partner" and String(row_a1.get("target", "")) == "player_01" and String(row_a1.get("src", "")) == "rule" and int(row_a1.get("tok_in", -1)) == 0 and int(row_a1.get("tok_out", -1)) == 0 and int(row_a1.get("lat_ms", 999)) <= 50, "A1 framework_log：evt=hurt actor=partner target=player_01 src=rule tok 0/0 lat_ms=%d result=ok" % int(row_a1.get("lat_ms", -1)))
	check(partner.get_macro() == "M_FOLLOW" and absf(partner.keep_override_px - 1.2 * EntityAPI.PX_PER_M) < 0.01, "A1 hurt 反射：M_FOLLOW 收紧 keep→1.2 m（%.1f px）" % partner.keep_override_px)
	check(partner.facing.dot((player.pos - partner.pos).normalized()) > 0.99, "A1 hurt 反射：搭子正对玩家（facing·to_player=%.3f）" % partner.facing.dot((player.pos - partner.pos).normalized()))
	var d_a1_0 := partner.pos.distance_to(player.pos)
	await _wait(350)
	var d_a1_1 := partner.pos.distance_to(player.pos)
	check(d_a1_1 < d_a1_0 - 20.0, "A1 hurt 反射：立刻收拢（距玩家 %.1f→%.1f px）" % [d_a1_0, d_a1_1])
	var n_ev := ev0.event_log.size()
	player.state["hp"] = 70.0
	await _wait(150)
	check(ev0.event_log.size() == n_ev, "A1 hurt 冷却去抖：5 s 内再次掉血（80→70）不重复触发")
	await _wait_until(func(): return ev0.active_event().is_empty(), 3000)
	check(absf(partner.keep_override_px + 1.0) < 0.01 and partner.get_macro() == "M_FOLLOW", "A1 hurt 事件结束 → keep 复位 + 回安全默认 M_FOLLOW")
	var t_fire_a1 := int(r_a1.get("t_ms", 0))
	await _wait_until(func(): return Time.get_ticks_msec() - t_fire_a1 >= 5150, 6500)
	var c_before_a1b := _count_events("hurt", "ok")
	player.state["hp"] = 55.0
	var ok_a1b := await _wait_until(func(): return _count_events("hurt", "ok") == c_before_a1b + 1, 800)
	check(ok_a1b, "A1 hurt 冷却 5 s 过后再受伤 → 再次触发（每次受伤一次）")
	await _wait_until(func(): return ev0.active_event().is_empty(), 3000)

	# ---- A2 hp_low
	print("-- A2 hp_low（hp 55→25 同帧 hurt+hp_low → hp_low 优先；进入低血态一次；>50 复位）")
	await _wait_until(func(): return Time.get_ticks_msec() - int(_last_event("hurt", "ok").get("t_ms", 0)) >= 5150, 6500)
	await _settle(Vector2(600.0, 380.0), Vector2(640.0, 400.0))
	partner.facing = Vector2(-1.0, 0.0)
	await _frames(1)
	var c_low0 := _count_events("hp_low", "ok")
	var c_hurt_any0 := _count_events("hurt")
	var vis_a2 := _vis()
	var t_a2 := Time.get_ticks_msec()
	player.state["hp"] = 25.0
	var fv_a2 := await _first_visible(t_a2, vis_a2)
	check(int(fv_a2.ms) >= 0 and int(fv_a2.ms) <= 200, "A2 hp_low：触发→首个可见变化 %d ms ≤ 200（%s）" % [int(fv_a2.ms), str(fv_a2.diff)])
	var r_a2 := _last_event("hp_low", "ok")
	check(_in_pool("hp_low", String(r_a2.get("sentence", ""))) and partner.get_bubble_text() == String(r_a2.get("sentence", "")), "A2 hp_low 气泡 = pool::hp_low 原句：%s" % String(r_a2.get("sentence", "")))
	check(int(r_a2.get("lat_ms", 999)) <= 50, "A2 hp_low lat_ms=%d ms" % int(r_a2.get("lat_ms", -1)))
	var row_a2 := _last_row("hp_low", "result=ok")
	check(String(row_a2.get("actor", "")) == "partner" and String(row_a2.get("src", "")) == "rule" and int(row_a2.get("tok_in", -1)) == 0 and int(row_a2.get("tok_out", -1)) == 0, "A2 framework_log：evt=hp_low actor=partner target=player_01 src=rule tok 0/0 result=ok")
	check(_count_events("hp_low", "ok") == c_low0 + 1 and _count_events("hurt") == c_hurt_any0 + 1, "A2 同帧 hurt+hp_low 都进 event_log（hp_low ok + hurt 1 条）")
	var r_a2_loser := _last_event("hurt")
	check(String(r_a2_loser.get("result", "")) == "interrupt" and String(r_a2_loser.get("preempted_by", "")) == "hp_low", "A2 同帧优先级：hurt 记 result=interrupt（被 hp_low 抢占）")
	check(partner.get_macro() == "M_FOLLOW" and absf(partner.keep_override_px - 1.2 * EntityAPI.PX_PER_M) < 0.01 and partner.facing.dot((player.pos - partner.pos).normalized()) > 0.99, "A2 hp_low 反射：收拢 keep→1.2 m + 正对玩家")
	var n_ev2 := ev0.event_log.size()
	player.state["hp"] = 28.0
	await _wait(150)
	check(ev0.event_log.size() == n_ev2, "A2 hp_low 进入低血态只触发一次：仍 ≤30 期间再掉血不重复触发")
	await _wait_until(func(): return ev0.active_event().is_empty(), 3500)
	player.state["hp"] = 55.0
	await _frames(2)
	check(bool(ev0.snapshot().get("low_hp_active", true)) == false, "A2 hp 回升到 >50 → 低血态复位")
	player.state["hp"] = 20.0
	var ok_a2b := await _wait_until(func(): return _count_events("hp_low", "ok") == c_low0 + 2, 800)
	check(ok_a2b, "A2 复位后再进低血 → 可再触发")
	await _wait_until(func(): return ev0.active_event().is_empty(), 3500)
	player.state["hp"] = 100.0
	await _frames(2)

	# ---- A3 threat_touch
	print("-- A3 threat_touch（腐犬贴到玩家 0.78 m；持续接触不刷屏；冷却 5 s；脱离即结束）")
	await _settle(Vector2(560.0, 400.0), Vector2(640.0, 400.0))
	partner.facing = Vector2(-1.0, 0.0)
	await _frames(1)
	var c_t0 := _count_events("threat_touch", "ok")
	var th_a := _spawn_threat("threat_wp6_a", Vector2(660.0, 400.0), 60.0)
	var vis_a3 := _vis()
	var t_a3 := Time.get_ticks_msec()
	var fv_a3 := await _first_visible(t_a3, vis_a3)
	check(int(fv_a3.ms) >= 0 and int(fv_a3.ms) <= 200, "A3 threat_touch：触发→首个可见变化 %d ms ≤ 200（%s）" % [int(fv_a3.ms), str(fv_a3.diff)])
	var r_a3 := _last_event("threat_touch", "ok")
	check(String(r_a3.get("target", "")) == "threat_wp6_a" and _in_pool("threat_touch", String(r_a3.get("sentence", ""))), "A3 threat_touch 触发：target=%s 气泡=pool::threat_touch 原句：%s" % [String(r_a3.get("target", "")), String(r_a3.get("sentence", ""))])
	var row_a3 := _last_row("threat_touch", "result=ok")
	check(String(row_a3.get("actor", "")) == "partner" and String(row_a3.get("target", "")) == "threat_wp6_a" and String(row_a3.get("src", "")) == "rule" and int(row_a3.get("tok_in", -1)) == 0 and int(row_a3.get("tok_out", -1)) == 0, "A3 framework_log：evt=threat_touch actor=partner target=threat_wp6_a src=rule tok 0/0 result=ok")
	check(partner.get_macro() == "M_ATTACK" and String(partner.action_slot.get("target", "")) == "threat_wp6_a", "A3 threat_touch 反射：立刻迎战 M_ATTACK 锁定 threat_wp6_a")
	check(partner.facing.dot((th_a.pos - partner.pos).normalized()) > 0.99, "A3 threat_touch 反射：转向腐犬")
	var dt0 := partner.pos.distance_to(th_a.pos)
	await _wait(250)
	var dt1 := partner.pos.distance_to(th_a.pos)
	check(dt1 < dt0 - 4.0, "A3 threat_touch 反射：朝腐犬逼近（距 %.1f→%.1f px）" % [dt0, dt1])
	var t_fire_a3 := int(r_a3.get("t_ms", 0))
	# 持续接触 1.9 s 不刷屏（同一次接触只 1 条）
	await _wait_until(func(): return Time.get_ticks_msec() - t_fire_a3 >= 1900, 2500)
	check(_count_events("threat_touch", "ok") == c_t0 + 1, "A3 threat_touch 持续接触 1.9 s 不刷屏（同一次接触只 1 条）")
	# 脱离 → 事件结束 → 回 M_FOLLOW
	th_a.pos = Vector2(1240.0, 680.0)
	await _wait_until(func(): return ev0.active_event().is_empty(), 2500)
	var end_a3 := _last_end("threat_touch")
	check(String(end_a3.get("reason", "")) == "threat_released" and partner.get_macro() == "M_FOLLOW", "A3 威胁脱离 → 事件结束（%s）→ 回安全默认 M_FOLLOW" % String(end_a3.get("reason", "")))
	# 冷却 5 s 内（距上次触发 < 5000 ms）再贴 → 不触发（去抖/冷却）
	th_a.pos = Vector2(658.0, 400.0)
	await _wait(180)
	var since_fire_a3 := Time.get_ticks_msec() - t_fire_a3
	check(_count_events("threat_touch", "ok") == c_t0 + 1, "A3 threat_touch 冷却 5 s 内再贴（距上次触发 %.0f ms < 5000）不重复触发" % float(since_fire_a3))
	th_a.pos = Vector2(1240.0, 680.0)
	await _wait(120)
	# 冷却过后再贴 → 触发第 2 次；继续贴着 5.2 s 不刷屏
	await _wait_until(func(): return Time.get_ticks_msec() - t_fire_a3 >= 5200, 3000)
	th_a.pos = Vector2(656.0, 402.0)
	var ok_a3b := await _wait_until(func(): return _count_events("threat_touch", "ok") == c_t0 + 2, 800)
	check(ok_a3b, "A3 threat_touch 冷却过后再贴 → 触发第 2 次")
	await _wait(5200)
	check(_count_events("threat_touch", "ok") == c_t0 + 2, "A3 threat_touch 第 2 次持续接触 5.2 s 仍不刷屏（仍 %d 条）" % (_count_events("threat_touch", "ok")))
	th_a.pos = Vector2(1240.0, 680.0)
	await _wait_until(func(): return ev0.active_event().is_empty(), 2500)
	check(partner.get_macro() == "M_FOLLOW", "A3 第 2 次脱离 → 回 M_FOLLOW")

	# ---- A4 nightfall
	print("-- A4 nightfall（游戏日计时到 240 s = 天黑前 60 s；每游戏日一次；提醒回营）")
	await _settle(Vector2(360.0, 300.0), Vector2(640.0, 400.0))
	partner.facing = Vector2(-1.0, 0.0)
	ev0.time_s = 238.5
	await _frames(3)
	check(ev0.day_index == 1, "A4 前置：time_s=238.5 → day_index=1")
	var c_n0 := _count_events("nightfall", "ok")
	var vis_a4 := _vis()
	var t_a4 := Time.get_ticks_msec()
	ev0.time_s = 240.5
	var fv_a4 := await _first_visible(t_a4, vis_a4)
	check(int(fv_a4.ms) >= 0 and int(fv_a4.ms) <= 200, "A4 nightfall：触发→首个可见变化 %d ms ≤ 200（%s）" % [int(fv_a4.ms), str(fv_a4.diff)])
	var r_a4 := _last_event("nightfall", "ok")
	var row_a4 := _last_row("nightfall", "result=ok")
	check(_in_pool("nightfall", String(r_a4.get("sentence", ""))) and partner.get_bubble_text() == String(r_a4.get("sentence", "")), "A4 nightfall 气泡 = pool::nightfall 原句：%s" % String(r_a4.get("sentence", "")))
	check(String(row_a4.get("actor", "")) == "partner" and String(row_a4.get("target", "")) == "home_point" and String(row_a4.get("src", "")) == "rule" and int(row_a4.get("tok_in", -1)) == 0 and int(row_a4.get("tok_out", -1)) == 0, "A4 framework_log：evt=nightfall actor=partner target=home_point src=rule tok 0/0 result=ok")
	check(partner.get_macro() == "M_RETURN" and partner.facing.dot((ev0._home_pos - partner.pos).normalized()) > 0.99, "A4 nightfall 反射：提醒回营 M_RETURN，转向 home_point(520,548)")
	var h0 := partner.pos.distance_to(ev0._home_pos)
	await _wait(450)
	var h1 := partner.pos.distance_to(ev0._home_pos)
	check(h1 < h0 - 10.0, "A4 nightfall 反射：朝营地起步（距 home %.1f→%.1f px）" % [h0, h1])
	var n_n0 := _count_events("nightfall")
	ev0.time_s = 260.0
	await _wait(150)
	check(_count_events("nightfall") == n_n0, "A4 nightfall 每游戏日一次：同日 260 s 不再触发")
	# WP9 批 3 · F-10 修订：气泡到期（nightfall 2400 ms）不再结束；三条件先到（此处走「天黑落地」t≥300）
	await _wait(2600)
	var a4_still := not ev0.active_event().is_empty() and String(ev0.active_event().get("evt", "")) == "nightfall"
	ev0.time_s = 300.4
	var ok_a4e := await _wait_until(func(): return ev0.active_event().is_empty(), 800)
	var last_end_a4: Dictionary = ev0.end_log[ev0.end_log.size() - 1] if ev0.end_log.size() > 0 else {}
	check(partner.get_macro() == "M_FOLLOW" and a4_still and ok_a4e and String(last_end_a4.get("evt", "")) == "nightfall" and String(last_end_a4.get("reason", "")) == "daylight_landed", "A4 nightfall（F-10）：气泡到期 >2.4 s 不再结束（仍 active=%s、evt=nightfall）→ 天黑落地 t≥300 结束 reason=%s → 回安全默认 %s" % [str(a4_still), String(last_end_a4.get("reason", "")), partner.get_macro()])
	ev0.time_s = 480.0 + 239.2
	await _wait(150)
	check(_count_events("nightfall") == n_n0, "A4 次日（day 2）239.2 s 未到 240 s 不触发")
	ev0.time_s = 480.0 + 240.5
	var ok_a4b := await _wait_until(func(): return _count_events("nightfall") == n_n0 + 1, 800)
	check(ok_a4b and ev0.day_index == 2, "A4 次日 240.5 s → 触发（day_index=%d，每日一次）" % ev0.day_index)
	ev0.time_s = 480.0 + 300.4
	await _wait_until(func(): return ev0.active_event().is_empty(), 800)
	check(partner.get_macro() == "M_FOLLOW", "A4 次日事件结束（daylight_landed）→ 回 M_FOLLOW")
	player.state["hp"] = 100.0
	await _frames(2)
	check(_count_rows("hurt") + _count_rows("hp_low") + _count_rows("threat_touch") + _count_rows("nightfall") > evt_rows0, "A 段四类事件 framework_log 行已落盘（新增 %d 行）" % ((_count_rows("hurt") + _count_rows("hp_low") + _count_rows("threat_touch") + _count_rows("nightfall")) - evt_rows0))

	# ============================================================ B. D10 肌肉层抢占（4 类事件各一份）
	print("")
	print("================ B. D10 肌肉层抢占（4 类事件各一份）================")
	var pre_log0 := runner.preempt_log.size()
	var pre_gw0 := gw.preempt_count
	var stale0 := gw.stale_dropped_count

	# ---- B1 hurt 抢占
	print("-- B1 hurt：M_GATHER(tree_01) 走到一半 → 玩家受伤")
	await _settle(Vector2(600.0, 420.0), Vector2(640.0, 400.0))
	var rec_b1 := runner.job_records.size()
	var sup_b1 := runner.superseded_log.size()
	var ex_b1 := runner.executed_total
	_send(_pkt("M_GATHER", [_mv("tree_01"), _it("tree_01")], "去采那根菌材。"), "B1")
	var ok_run1 := await _wait_until(func(): return runner.active_job_intent() == "M_GATHER", 500)
	await _wait(350)
	check(ok_run1 and runner.active_job_intent() == "M_GATHER", "B1 前置：M_GATHER 作业运行中（obsolete? no：%s）" % runner.active_job_intent())
	_send(_pkt("M_HOLD", [_wt()], "我在这儿待命。"), "B1-pending")
	await _wait(50)
	check(gw.pending.size() == 1, "B1 前置：旧 pending 1 条（M_HOLD）")
	var ep_b1 := gw.epoch
	var vis_b1 := _vis()
	var t_b1 := Time.get_ticks_msec()
	player.state["hp"] = 70.0
	var fv_b1 := await _first_visible(t_b1, vis_b1)
	check(int(fv_b1.ms) >= 0 and int(fv_b1.ms) <= 200, "B1 抢占：触发→搭子首个可见变化 %d ms ≤ 200（%s）" % [int(fv_b1.ms), str(fv_b1.diff)])
	var ev_b1 := _last_event("hurt", "ok")
	check(_in_pool("hurt", String(ev_b1.get("sentence", ""))) and partner.get_bubble_text() == String(ev_b1.get("sentence", "")), "B1 ① 当前动作被抢：气泡立即换 hurt 预置短句：%s" % String(ev_b1.get("sentence", "")))
	var jr_b1 := await _wait_rec(rec_b1, "M_GATHER", "interrupt", "preempted_by_event:hurt", 600)
	check(not jr_b1.is_empty() and _has_trace_kind(jr_b1, "preempt"), "B1 ② 旧宏中断：M_GATHER job interrupt reason=%s（trace 含 preempt）" % String(jr_b1.get("reason", "")))
	check(gw.pending.is_empty() and _has_superseded("preempted_pending:hurt", sup_b1), "B1 ③ 旧 pending 丢弃不补执行：pending=0，superseded_log 记 preempted_pending:hurt")
	var pre_b1: Dictionary = runner.preempt_log[runner.preempt_log.size() - 1]
	var dp_b1: Array = pre_b1.get("dropped_pending", [])
	check(dp_b1.size() == 1 and String((dp_b1[0] as Dictionary).get("intent", "")) == "M_HOLD", "B1 抢占摘要：dropped_pending=[M_HOLD×1]，interrupted_job.intent=%s" % String((pre_b1.get("interrupted_job", {}) as Dictionary).get("intent", "")))
	var ex_b1_after := runner.executed_total
	check(ex_b1_after == ex_b1 + 1, "B1 ④ 旧 pending 0 执行：executed_total 只 +1（仅被抢占的那个 M_GATHER）")
	var sres_b1 := gw.deliver_model_output(_pkt("M_HOLD", [_wt()], "我在这儿待命。"), {"phase": "B1:stale_late_packet", "epoch": ep_b1, "tok_in": 120, "tok_out": 24, "lat_ms": 320})
	check(not bool(sres_b1.get("ok", false)) and String(sres_b1.get("stage", "")) == "stale" and String(sres_b1.get("reason_code", "")) == "R_STALE_AFTER_EVENT", "B1 ⑤ 事件前提交的旧回包晚到 → epoch 过期作废（stage=%s %s）" % [String(sres_b1.get("stage", "")), String(sres_b1.get("reason_code", ""))])
	check(gw.pending.is_empty() and runner.executed_total == ex_b1_after, "B1 旧回包不复燃：pending=0、executed_total 不增")
	await _wait_until(func(): return ev0.active_event().is_empty(), 3000)
	await _wait(300)
	check(partner.get_macro() == "M_FOLLOW" and gw.pending.is_empty() and runner.executed_total == ex_b1_after, "B1 ⑥ 事件结束 → 回安全默认 M_FOLLOW；旧包 0 执行、pending 0")
	var rres_b1 := gw.deliver_model_output(_pkt("M_FOLLOW", [_mv("player_01"), _wt()], "跟着你，别跑远。"), {"phase": "B1:recover", "epoch": gw.epoch, "tok_in": 120, "tok_out": 24, "lat_ms": 40})
	await _wait(400)
	check(bool(rres_b1.get("ok", false)) and runner.active_job_intent() == "M_FOLLOW" and partner.get_macro() == "M_FOLLOW", "B1 ⑦ 下一条正常包（当前 epoch）恢复：M_FOLLOW 稳态接手")

	# ---- B2 hp_low 抢占
	print("-- B2 hp_low：M_GATHER(tree_03) 走到一半 → 玩家 hp 25")
	await _settle(Vector2(600.0, 420.0), Vector2(640.0, 400.0))
	var rec_b2 := runner.job_records.size()
	var sup_b2 := runner.superseded_log.size()
	var ex_b2 := runner.executed_total
	_send(_pkt("M_GATHER", [_mv("tree_03"), _it("tree_03")], "去采那根菌材。"), "B2")
	var ok_run2 := await _wait_until(func(): return runner.active_job_intent() == "M_GATHER", 500)
	await _wait(350)
	check(ok_run2, "B2 前置：M_GATHER 作业运行中")
	_send(_pkt("M_HOLD", [_wt()], "我在这儿待命。"), "B2-pending")
	await _wait(50)
	var ep_b2 := gw.epoch
	var vis_b2 := _vis()
	var t_b2 := Time.get_ticks_msec()
	player.state["hp"] = 25.0
	var fv_b2 := await _first_visible(t_b2, vis_b2)
	check(int(fv_b2.ms) >= 0 and int(fv_b2.ms) <= 200, "B2 抢占：触发→搭子首个可见变化 %d ms ≤ 200（%s）" % [int(fv_b2.ms), str(fv_b2.diff)])
	var ev_b2 := _last_event("hp_low", "ok")
	check(_in_pool("hp_low", String(ev_b2.get("sentence", ""))) and partner.get_bubble_text() == String(ev_b2.get("sentence", "")), "B2 气泡立即换 hp_low 预置短句：%s" % String(ev_b2.get("sentence", "")))
	var jr_b2 := await _wait_rec(rec_b2, "M_GATHER", "interrupt", "preempted_by_event:hp_low", 600)
	check(not jr_b2.is_empty() and _has_trace_kind(jr_b2, "preempt"), "B2 旧宏中断：M_GATHER interrupt reason=%s" % String(jr_b2.get("reason", "")))
	check(gw.pending.is_empty() and _has_superseded("preempted_pending:hp_low", sup_b2), "B2 旧 pending 丢弃不补执行：pending=0，superseded_log 记 preempted_pending:hp_low")
	var ex_b2_after := runner.executed_total
	check(ex_b2_after == ex_b2 + 1, "B2 旧 pending 0 执行：executed_total 只 +1")
	var sres_b2 := gw.deliver_model_output(_pkt("M_HOLD", [_wt()], "我在这儿待命。"), {"phase": "B2:stale_late_packet", "epoch": ep_b2, "tok_in": 120, "tok_out": 24, "lat_ms": 320})
	check(String(sres_b2.get("stage", "")) == "stale" and gw.pending.is_empty() and runner.executed_total == ex_b2_after, "B2 旧回包晚到 → stale 作废不复燃")
	check(absf(partner.keep_override_px - 1.2 * EntityAPI.PX_PER_M) < 0.01, "B2 反射动作：收拢 keep→1.2 m + M_FOLLOW（%s）" % partner.get_macro())
	await _wait_until(func(): return ev0.active_event().is_empty(), 3500)
	player.state["hp"] = 100.0
	await _frames(2)
	var rres_b2 := gw.deliver_model_output(_pkt("M_FOLLOW", [_mv("player_01"), _wt()], "跟着你，别跑远。"), {"phase": "B2:recover", "epoch": gw.epoch, "tok_in": 120, "tok_out": 24, "lat_ms": 40})
	await _wait(400)
	check(bool(rres_b2.get("ok", false)) and runner.active_job_intent() == "M_FOLLOW" and partner.get_macro() == "M_FOLLOW", "B2 下一条正常包恢复：M_FOLLOW 稳态接手")

	# ---- B3 threat_touch 抢占
	print("-- B3 threat_touch：M_GATHER(tree_04) 走到一半 → 腐犬贴到玩家身边")
	await _settle(Vector2(600.0, 420.0), Vector2(640.0, 400.0))
	var rec_b3 := runner.job_records.size()
	var sup_b3 := runner.superseded_log.size()
	var ex_b3 := runner.executed_total
	_send(_pkt("M_GATHER", [_mv("tree_04"), _it("tree_04")], "去采那根菌材。"), "B3")
	var ok_run3 := await _wait_until(func(): return runner.active_job_intent() == "M_GATHER", 500)
	await _wait(350)
	check(ok_run3, "B3 前置：M_GATHER 作业运行中")
	_send(_pkt("M_HOLD", [_wt()], "我在这儿待命。"), "B3-pending")
	await _wait(50)
	var ep_b3 := gw.epoch
	var vis_b3 := _vis()
	var t_b3 := Time.get_ticks_msec()
	var th_b3 := _spawn_threat("threat_wp6_b3", Vector2(662.0, 412.0), 60.0)
	var fv_b3 := await _first_visible(t_b3, vis_b3)
	check(int(fv_b3.ms) >= 0 and int(fv_b3.ms) <= 200, "B3 抢占：触发→搭子首个可见变化 %d ms ≤ 200（%s）" % [int(fv_b3.ms), str(fv_b3.diff)])
	var ev_b3 := _last_event("threat_touch", "ok")
	check(_in_pool("threat_touch", String(ev_b3.get("sentence", ""))) and partner.get_bubble_text() == String(ev_b3.get("sentence", "")), "B3 气泡立即换 threat_touch 预置短句：%s" % String(ev_b3.get("sentence", "")))
	var jr_b3 := await _wait_rec(rec_b3, "M_GATHER", "interrupt", "preempted_by_event:threat_touch", 600)
	check(not jr_b3.is_empty() and _has_trace_kind(jr_b3, "preempt"), "B3 旧宏中断：M_GATHER interrupt reason=%s" % String(jr_b3.get("reason", "")))
	check(gw.pending.is_empty() and _has_superseded("preempted_pending:threat_touch", sup_b3), "B3 旧 pending 丢弃不补执行：pending=0")
	var ex_b3_after := runner.executed_total
	check(ex_b3_after == ex_b3 + 1, "B3 旧 pending 0 执行：executed_total 只 +1")
	var sres_b3 := gw.deliver_model_output(_pkt("M_HOLD", [_wt()], "我在这儿待命。"), {"phase": "B3:stale_late_packet", "epoch": ep_b3, "tok_in": 120, "tok_out": 24, "lat_ms": 320})
	check(String(sres_b3.get("stage", "")) == "stale" and gw.pending.is_empty() and runner.executed_total == ex_b3_after, "B3 旧回包晚到 → stale 作废不复燃")
	check(partner.get_macro() == "M_ATTACK" and String(partner.action_slot.get("target", "")) == "threat_wp6_b3", "B3 反射动作：立刻迎战 M_ATTACK 锁定 threat_wp6_b3（护住玩家）")
	await _wait(400)
	th_b3.pos = Vector2(1240.0, 680.0)
	await _wait_until(func(): return ev0.active_event().is_empty(), 3000)
	check(partner.get_macro() == "M_FOLLOW", "B3 威胁脱离 → 事件结束 → 回安全默认 M_FOLLOW")
	var rres_b3 := gw.deliver_model_output(_pkt("M_FOLLOW", [_mv("player_01"), _wt()], "跟着你，别跑远。"), {"phase": "B3:recover", "epoch": gw.epoch, "tok_in": 120, "tok_out": 24, "lat_ms": 40})
	await _wait(400)
	check(bool(rres_b3.get("ok", false)) and runner.active_job_intent() == "M_FOLLOW" and partner.get_macro() == "M_FOLLOW", "B3 下一条正常包恢复：M_FOLLOW 稳态接手")

	# ---- B4 nightfall 抢占
	print("-- B4 nightfall：M_ATTACK(threat_wp6_b4) 走到一半 → 天黑前 60 s")
	await _settle(Vector2(560.0, 320.0), Vector2(640.0, 400.0))
	var th_b4 := _spawn_threat("threat_wp6_b4", Vector2(780.0, 300.0), 60.0)
	var rec_b4 := runner.job_records.size()
	var sup_b4 := runner.superseded_log.size()
	var ex_b4 := runner.executed_total
	var res_b4p := _send(_pkt("M_ATTACK", [_mv("threat_wp6_b4"), _atk("threat_wp6_b4")], "腐犬来了，迎战！", "alert"), "B4")
	var ok_run4 := await _wait_until(func(): return runner.active_job_intent() == "M_ATTACK", 500)
	await _wait(350)
	check(ok_run4, "B4 前置：M_ATTACK 作业运行中（包被接受=%s）" % str(bool(res_b4p.get("ok", false))))
	_send(_pkt("M_HOLD", [_wt()], "我在这儿待命。"), "B4-pending")
	await _wait(50)
	ev0.time_s = 480.0 * 2.0 + 238.8
	await _frames(3)
	check(ev0.day_index == 3, "B4 前置：time_s 跳到 day 3（238.8 s）day_index=%d" % ev0.day_index)
	var ep_b4 := gw.epoch
	var vis_b4 := _vis()
	var t_b4 := Time.get_ticks_msec()
	ev0.time_s = 480.0 * 2.0 + 240.5
	var fv_b4 := await _first_visible(t_b4, vis_b4)
	check(int(fv_b4.ms) >= 0 and int(fv_b4.ms) <= 200, "B4 抢占：触发→搭子首个可见变化 %d ms ≤ 200（%s）" % [int(fv_b4.ms), str(fv_b4.diff)])
	var ev_b4 := _last_event("nightfall", "ok")
	check(_in_pool("nightfall", String(ev_b4.get("sentence", ""))) and partner.get_bubble_text() == String(ev_b4.get("sentence", "")), "B4 气泡立即换 nightfall 预置短句：%s" % String(ev_b4.get("sentence", "")))
	var jr_b4 := await _wait_rec(rec_b4, "M_ATTACK", "interrupt", "preempted_by_event:nightfall", 600)
	check(not jr_b4.is_empty() and _has_trace_kind(jr_b4, "preempt"), "B4 旧宏中断：M_ATTACK interrupt reason=%s" % String(jr_b4.get("reason", "")))
	check(gw.pending.is_empty() and _has_superseded("preempted_pending:nightfall", sup_b4), "B4 旧 pending 丢弃不补执行：pending=0")
	var ex_b4_after := runner.executed_total
	check(ex_b4_after == ex_b4 + 1, "B4 旧 pending 0 执行：executed_total 只 +1")
	var sres_b4 := gw.deliver_model_output(_pkt("M_HOLD", [_wt()], "我在这儿待命。"), {"phase": "B4:stale_late_packet", "epoch": ep_b4, "tok_in": 120, "tok_out": 24, "lat_ms": 320})
	check(String(sres_b4.get("stage", "")) == "stale" and gw.pending.is_empty() and runner.executed_total == ex_b4_after, "B4 旧回包晚到 → stale 作废不复燃")
	check(partner.get_macro() == "M_RETURN", "B4 反射动作：提醒回营 M_RETURN（%s）" % partner.get_macro())
	# WP9 批 3 · F-10：气泡到期不再结束 nightfall → 用「点燃火源」条件收场（此处直接调 world.place_campfire 需 campfire 物品，改用 time→daylight 更稳）
	ev0.time_s = 480.0 * 2.0 + 300.4
	await _wait_until(func(): return ev0.active_event().is_empty(), 800)
	th_b4.pos = Vector2(1240.0, 680.0)
	await _wait(200)
	check(partner.get_macro() == "M_FOLLOW" and gw.pending.is_empty() and runner.executed_total == ex_b4_after, "B4 事件结束 → 回安全默认 M_FOLLOW；旧包 0 执行、pending 0")
	var rres_b4 := gw.deliver_model_output(_pkt("M_FOLLOW", [_mv("player_01"), _wt()], "跟着你，别跑远。"), {"phase": "B4:recover", "epoch": gw.epoch, "tok_in": 120, "tok_out": 24, "lat_ms": 40})
	await _wait(400)
	check(bool(rres_b4.get("ok", false)) and runner.active_job_intent() == "M_FOLLOW" and partner.get_macro() == "M_FOLLOW", "B4 下一条正常包恢复：M_FOLLOW 稳态接手")
	check(runner.preempt_log.size() - pre_log0 == 4 and gw.preempt_count - pre_gw0 == 4, "D10 抢占总计：4 类事件各 1 次（runner.preempt_log +%d / gateway.preempt_count +%d）" % [runner.preempt_log.size() - pre_log0, gw.preempt_count - pre_gw0])
	check(gw.stale_dropped_count - stale0 == 4, "D10 旧回包作废共 4 条（每类事件 1 条 stale epoch 回包，stale_dropped +%d）" % (gw.stale_dropped_count - stale0))

	# ============================================================ C. D9 兜底三件套
	print("")
	print("================ C. D9 兜底三件套 ================")
	print("-- C1 短句池：pool_sentences.json 驱动（8 场景 ≥8 条、10–20 字、dedup_window=3 去重）")
	check(fb.parse_errors.is_empty(), "C1 FallbackPool 校验无错")
	check(int(fb.validation.get("total_sentences", 0)) == 64, "C1 pool_sentences.json 8 场景 ×8 = 64 条（实测 total=%d）" % int(fb.validation.get("total_sentences", 0)))
	var all_sc_ok := true
	for sc in SCENES8:
		var v: Dictionary = (fb.validation.get("scenes", {}) as Dictionary).get(String(sc), {})
		if not bool(v.get("ok", false)) or int(v.get("count", 0)) < 8:
			all_sc_ok = false
	check(all_sc_ok, "C1 8 场景各 ≥8 条且全部 10–20 字（含标点）：len %d..%d" % [int(fb.validation.get("len_min", 0)), int(fb.validation.get("len_max", 0))])
	check(fb.dedup_window == 3, "C1 dedup_window=%d（防连续重复）" % fb.dedup_window)
	var data_ok := true
	var len_ok := true
	var dedup_ok := true
	var c1_dump: Dictionary = {}
	for sc in SCENES8:
		var arr: Array = pool_scenes.get(String(sc), [])
		var picks: Array = []
		for i in arr.size() + 4:
			picks.append(fb.say(String(sc), "C1:selftest"))
		for i in picks.size():
			if not arr.has(picks[i]):
				data_ok = false
			if String(picks[i]).length() < 10 or String(picks[i]).length() > 20:
				len_ok = false
			for k in range(maxi(0, i - 3), i):
				if String(picks[k]) == String(picks[i]):
					dedup_ok = false
		c1_dump[String(sc)] = picks
	check(data_ok, "C1 选句 100% 来自 pool_sentences.json 对应场景（非自造）")
	check(len_ok, "C1 抽到的每条 10–20 字（含标点）")
	check(dedup_ok, "C1 dedup_window=3：最近 3 条内不重复（每场景连抽 12 条）")

	print("-- C2 写死宏：兜底只允许 macros.json 六宏（S1 RC2：macros.json v3 追加说明性宏 M_REPAIR，runner 不执行、兜底白名单只多它一名）")
	check(runner.macro_names().size() == 6 and runner.descriptive_macro_names() == ["M_REPAIR"] and fb.macro_names.size() == 7 and fb.macro_names.has("M_REPAIR"), "C2 兜底池名单 == macros.json 7 宏（六写死宏 + 说明性 M_REPAIR）；MacroRunner.macro_names() 仍 6 条可执行（说明性=[%s]）：fb=%s / runner=%s" % [str(runner.descriptive_macro_names()), str(fb.macro_names), str(runner.macro_names())])
	var six_in_fb := true
	for m in runner.macro_names():
		if not fb.macro_names.has(String(m)):
			six_in_fb = false
	check(six_in_fb, "C2 MacroRunner.macro_names() ⊆ 兜底池白名单（macros.json 唯一来源）")
	var allowed_all := true
	for m in runner.macro_names():
		if not fb.allowed_macro(String(m)):
			allowed_all = false
	check(allowed_all, "C2 六条写死宏全部允许兜底")
	check(not fb.allowed_macro("M_FLY") and not fb.allowed_macro("move_to") and not fb.allowed_macro("M_GATHER2"), "C2 非六宏（M_FLY / move_to / M_GATHER2）一律不允许")
	check(fb.macro_names.has(fb.fallback_macro) and fb.fallback_macro == "M_FOLLOW", "C2 兜底宏 = %s（∈ 六宏）" % fb.fallback_macro)

	print("-- C3 沉默动作：歪头 tilt / 叹气 sigh / 继续干活 work（partner 真的摆姿态）")
	await _settle(Vector2(600.0, 420.0), Vector2(640.0, 400.0))
	partner.clear_bubble()
	partner.silence_pose = ""
	await _frames(1)
	# ① 拒包 → 歪头（tilt）+ 池 idle 句 + 兜底宏
	var fr0 := fb.fallback_records.size()
	var sil0 := fb.silence_log.size()
	var vis_c3 := _vis()
	var t_c3 := Time.get_ticks_msec()
	var rbad := gw.deliver_model_output({"v": 1, "intent": "M_FLY", "actions": [], "line": "x", "mood": "calm", "ttl_ms": 1000}, {"phase": "wp6:C3:reject", "submitted_ms": t_c3 - 30})
	var fv_c3 := await _first_visible(t_c3, vis_c3, 250)
	check(not bool(rbad.get("ok", false)), "C3 前置：非法包被网关拒（%s）" % String(rbad.get("reason_code", "")))
	check(int(fv_c3.ms) >= 0 and int(fv_c3.ms) <= 200, "C3 拒包兜底：触发→首个可见变化 %d ms ≤ 200（%s）" % [int(fv_c3.ms), str(fv_c3.diff)])
	var frc: Dictionary = fb.fallback_records[fb.fallback_records.size() - 1]
	check(fb.fallback_records.size() == fr0 + 1 and String(frc.get("result", "")) == "reject" and String(frc.get("first_pose", "")) == "tilt" and String(frc.get("scene", "")) == "idle", "C3 拒包 → 兜底记录：scene=idle result=reject first_pose=tilt")
	check(_in_pool("idle", String(frc.get("sentence", ""))) and partner.get_bubble_text() == String(frc.get("sentence", "")), "C3 拒包气泡 = 池 idle 句：%s" % String(frc.get("sentence", "")))
	check(partner.get_silence_pose() == "tilt", "C3 沉默动作① 歪头 tilt：partner.get_silence_pose()=tilt")
	check(partner.get_macro() == fb.fallback_macro, "C3 兜底宏 = %s（写死宏）" % fb.fallback_macro)
	var row_c3 := _last_row("fallback")
	check(String(row_c3.get("evt", "")) == "fallback" and String(row_c3.get("actor", "")) == "partner" and String(row_c3.get("src", "")) == "pool" and int(row_c3.get("tok_in", -1)) == 0 and int(row_c3.get("tok_out", -1)) == 0 and String(row_c3.get("result", "")) == "reject" and String(row_c3.get("target", "")) == String(rbad.get("reason_code", "")), "C3 framework_log：evt=fallback actor=partner target=%s src=pool tok 0/0 result=reject lat_ms=%d" % [String(row_c3.get("target", "")), int(row_c3.get("lat_ms", -1))])
	var ok_work1 := await _wait_until(func(): return partner.get_silence_pose() == "work", 900)
	check(ok_work1, "C3 沉默动作③ 继续干活 work：歪头后自动接上（t+%d ms，partner.get_silence_pose()=work）" % (Time.get_ticks_msec() - t_c3))
	await _wait_until(func(): return partner.get_silence_pose() == "", 2000)
	check(partner.get_silence_pose() == "", "C3 work 1200 ms 后姿态收场")
	# ② 超时 → 叹气（sigh）+ 池 idle 句 → 继续干活
	partner.clear_bubble()
	await _frames(1)
	var fr1 := fb.fallback_records.size()
	var vis_to := _vis()
	var t_to := Time.get_ticks_msec()
	gw.deliver_timeout({"phase": "wp6:C3:timeout", "submitted_ms": t_to - 400, "lat_ms": 400})
	var fv_to := await _first_visible(t_to, vis_to, 250)
	check(int(fv_to.ms) >= 0 and int(fv_to.ms) <= 200, "C3 超时兜底：触发→首个可见变化 %d ms ≤ 200（%s）" % [int(fv_to.ms), str(fv_to.diff)])
	var frt: Dictionary = fb.fallback_records[fb.fallback_records.size() - 1]
	check(fb.fallback_records.size() == fr1 + 1 and String(frt.get("result", "")) == "timeout" and String(frt.get("first_pose", "")) == "sigh", "C3 超时 → 兜底记录：result=timeout first_pose=sigh lat_ms=%d" % int(frt.get("lat_ms", -1)))
	check(partner.get_silence_pose() == "sigh", "C3 沉默动作② 叹气 sigh：partner.get_silence_pose()=sigh")
	check(_in_pool("idle", String(frt.get("sentence", ""))) and partner.get_bubble_text() == String(frt.get("sentence", "")), "C3 超时气泡 = 池 idle 句：%s" % String(frt.get("sentence", "")))
	var row_to := _last_row("fallback")
	check(String(row_to.get("target", "")) == "R_TIMEOUT" and String(row_to.get("src", "")) == "pool" and String(row_to.get("result", "")) == "timeout", "C3 framework_log：evt=fallback actor=partner target=R_TIMEOUT src=pool result=timeout")
	var ok_work2 := await _wait_until(func(): return partner.get_silence_pose() == "work", 1100)
	check(ok_work2, "C3 超时兜底后自动接「继续干活 work」")
	await _wait_until(func(): return partner.get_silence_pose() == "", 2000)
	var poses_seen := {}
	for i in range(sil0, fb.silence_log.size()):
		poses_seen[String((fb.silence_log[i] as Dictionary).get("pose", ""))] = true
	check(poses_seen.has("tilt") and poses_seen.has("sigh") and poses_seen.has("work"), "C3 三类沉默动作各实测 ≥1 次：silence_log=%s" % str(poses_seen.keys()))

	# ============================================================ D. 断网 / 超时 / 静止 200 ms
	print("")
	print("================ D. 断网·超时·静止 200 ms ================")
	var orig_pm: ProcManager = gw.inference.proc_manager
	var orig_to: int = gw.inference.request_timeout_ms
	var stub := ProcManager.new()
	stub.name = "WP6ProcStub"
	main.add_child(stub)
	var srv_dead := TCPServer.new()
	var listen_dead := srv_dead.listen(0, "127.0.0.1")
	var dead_port := srv_dead.get_local_port()
	srv_dead.stop()
	stub.port = dead_port
	stub.state = "degraded"
	gw.inference.proc_manager = stub
	gw.inference.request_timeout_ms = 400
	gw.request_timeout_ms = 400
	var d_dump: Dictionary = {}

	# ---- D1 断网（对端掐断：本地哑服务器接住连接后立即断开 → HTTPClient 无响应 → R_HTTP_ERROR）
	print("-- D1 断网（本地哑服务器接住请求后立刻断开，模拟 llama-server 被杀）：玩家发指令「快过来帮我！」")
	await _settle(Vector2(580.0, 430.0), Vector2(640.0, 400.0))
	partner.facing = Vector2(1.0, 0.0)
	partner.clear_bubble()
	await _frames(1)
	var srv_drop := TCPServer.new()
	var drop_ok := srv_drop.listen(0, "127.0.0.1")
	var drop_port := srv_drop.get_local_port()
	stub.port = drop_port
	check(drop_ok == OK and drop_port > 0, "D1 前置：本地哑服务器监听 127.0.0.1:%d（接住即掐断）" % drop_port)
	var fr_d1 := fb.fallback_records.size()
	var ack_d1 := fb.ack_records.size()
	var vis_d1 := _vis()
	var t_d1 := Time.get_ticks_msec()
	var rid1 := gw.submit_text("快过来帮我！", {"phase": "wp6:D1:disconnect"})
	var fv_d1 := await _first_visible(t_d1, vis_d1, 250)
	check(int(fv_d1.ms) >= 0 and int(fv_d1.ms) <= 200, "D1 断网：玩家发指令 → 搭子 %d ms 内有首个可见变化（≤200：%s）" % [int(fv_d1.ms), str(fv_d1.diff)])
	var ack1: Dictionary = fb.ack_records[fb.ack_records.size() - 1]
	check(fb.ack_records.size() == ack_d1 + 1 and int(ack1.get("req_id", -1)) == rid1 and int(ack1.get("lat_ms", 999)) <= 50, "D1 L0 立回：提交即回（req_id=%d lat_ms=%d，0 Token 不过网关校验）" % [rid1, int(ack1.get("lat_ms", -1))])
	check(_in_pool("idle", String(ack1.get("text", ""))) and partner.get_silence_pose() == "tilt", "D1 立回：气泡=池 idle 句「%s」+ 歪头 tilt + 面向玩家" % String(ack1.get("text", "")))
	# 泵哑服务器：接住连接立刻 disconnect_from_host（模拟服务被杀），等兜底记录出现
	var got_d1 := false
	var pump1 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - pump1 < 1500:
		while srv_drop.is_connection_available():
			var dead_peer: StreamPeerTCP = srv_drop.take_connection()
			dead_peer.disconnect_from_host()
		if fb.fallback_records.size() > fr_d1:
			got_d1 = true
			break
		await process_frame
	srv_drop.stop()
	check(got_d1, "D1 断网失败回包到达网关（HTTPClient no_response → deliver_http_error → FallbackPool）")
	var frd1: Dictionary = fb.fallback_records[fb.fallback_records.size() - 1] if got_d1 else {}
	check(String(frd1.get("reason_code", "")) == "R_HTTP_ERROR" and String(frd1.get("result", "")) == "reject" and String(frd1.get("scene", "")) == "idle", "D1 断网 → 兜底：reason=R_HTTP_ERROR result=reject scene=idle（%s）" % String(frd1.get("reason_code", "")))
	check(_in_pool("idle", String(frd1.get("sentence", ""))) and partner.get_macro() == fb.fallback_macro, "D1 兜底气泡=池句「%s」+ 兜底宏 %s" % [String(frd1.get("sentence", "")), fb.fallback_macro])
	check(String(frd1.get("first_pose", "")) == "tilt", "D1 断网（R_HTTP_ERROR → result=reject）沉默动作第一拍=歪头 tilt（超时才是叹气 sigh，见 D2）")
	var row_d1 := _last_row("fallback")
	check(String(row_d1.get("target", "")) == "R_HTTP_ERROR" and String(row_d1.get("src", "")) == "pool" and String(row_d1.get("result", "")) == "reject" and String(row_d1.get("actor", "")) == "partner", "D1 framework_log：evt=fallback actor=partner target=R_HTTP_ERROR src=pool result=reject lat_ms=%d" % int(row_d1.get("lat_ms", -1)))
	var ok_w1 := await _wait_until(func(): return partner.get_silence_pose() == "work", 1500)
	check(ok_w1, "D1 断网兜底后自动接「继续干活 work」")
	await _wait_until(func(): return partner.get_silence_pose() == "", 2200)
	d_dump["D1_peer_drop"] = {"phase": "wp6:D1:disconnect", "drop_port": drop_port, "submit_to_first_visible_ms": int(fv_d1.ms), "diff": fv_d1.diff, "ack": ack1, "fallback": frd1, "log_row": row_d1}

	# ---- D1b degraded（port=-1 / no_port）
	print("-- D1b ProcManager degraded（port=-1，no_port）：玩家再发指令「你还在吗？」")
	stub.port = -1
	partner.clear_bubble()
	partner.facing = Vector2(1.0, 0.0)
	await _frames(1)
	var fr_d1b := fb.fallback_records.size()
	var vis_d1b := _vis()
	var t_d1b := Time.get_ticks_msec()
	gw.submit_text("你还在吗？", {"phase": "wp6:D1b:no_port"})
	var fv_d1b := await _first_visible(t_d1b, vis_d1b, 250)
	check(int(fv_d1b.ms) >= 0 and int(fv_d1b.ms) <= 200, "D1b degraded：发指令 → %d ms 首个可见变化 ≤ 200（%s）" % [int(fv_d1b.ms), str(fv_d1b.diff)])
	var got_d1b := await _wait_until(func(): return fb.fallback_records.size() > fr_d1b, 1200)
	var frd1b: Dictionary = fb.fallback_records[fb.fallback_records.size() - 1] if got_d1b else {}
	check(got_d1b and String(frd1b.get("reason_code", "")) == "R_HTTP_ERROR", "D1b degraded(no_port) → R_HTTP_ERROR → 兜底池接管：%s" % String(frd1b.get("sentence", "")))
	check(got_d1b and partner.get_macro() == fb.fallback_macro, "D1b 兜底宏 %s + 兜底气泡" % fb.fallback_macro)
	d_dump["D1b_no_port"] = {"phase": "wp6:D1b:no_port", "submit_to_first_visible_ms": int(fv_d1b.ms), "diff": fv_d1b.diff, "fallback": frd1b}
	await _wait_until(func(): return partner.get_silence_pose() == "", 2500)

	# ---- D1c 端口无人监听（连接被拒）：本机 Windows Godot HTTPClient 平台行为 = 连接停在 CONNECTING 直到客户端超时 → R_TIMEOUT
	print("-- D1c 端口无人监听（127.0.0.1:%d，连接被拒）：Godot Windows HTTPClient 停在 CONNECTING → 客户端 400 ms 超时 → R_TIMEOUT 兜底" % dead_port)
	stub.port = dead_port
	partner.clear_bubble()
	partner.facing = Vector2(1.0, 0.0)
	await _frames(1)
	var fr_d1c := fb.fallback_records.size()
	var vis_d1c := _vis()
	var t_d1c := Time.get_ticks_msec()
	gw.submit_text("你在哪儿？", {"phase": "wp6:D1c:refused_timeout"})
	var fv_d1c := await _first_visible(t_d1c, vis_d1c, 250)
	check(int(fv_d1c.ms) >= 0 and int(fv_d1c.ms) <= 200, "D1c 连接被拒：发指令 → %d ms 首个可见变化 ≤ 200（%s）" % [int(fv_d1c.ms), str(fv_d1c.diff)])
	var got_d1c := await _wait_until(func(): return fb.fallback_records.size() > fr_d1c, 2000)
	var frd1c: Dictionary = fb.fallback_records[fb.fallback_records.size() - 1] if got_d1c else {}
	check(got_d1c and String(frd1c.get("reason_code", "")) == "R_TIMEOUT" and _in_pool("idle", String(frd1c.get("sentence", ""))), "D1c 连接被拒（Windows HTTPClient 表现=超时）→ 400 ms 后 R_TIMEOUT 兜底池接管：%s" % String(frd1c.get("sentence", "")))
	d_dump["D1c_refused_timeout"] = {"phase": "wp6:D1c:refused_timeout", "dead_port": dead_port, "submit_to_first_visible_ms": int(fv_d1c.ms), "diff": fv_d1c.diff, "fallback": frd1c}
	await _wait_until(func(): return partner.get_silence_pose() == "", 2500)

	# ---- D2 请求超时（本地哑服务器接住连接不回包）
	print("-- D2 请求超时（本地哑服务器接住连接不回包 → 客户端 400 ms 超时）")
	var srv := TCPServer.new()
	var listen_ok := srv.listen(0, "127.0.0.1")
	var tport := srv.get_local_port()
	var peers: Array = []
	stub.port = tport
	check(listen_ok == OK and tport > 0, "D2 前置：本地哑服务器监听 127.0.0.1:%d（不回包）" % tport)
	var fr_d2 := fb.fallback_records.size()
	partner.clear_bubble()
	partner.facing = Vector2(1.0, 0.0)
	await _frames(1)
	var vis_d2 := _vis()
	var t_d2 := Time.get_ticks_msec()
	gw.submit_text("帮我看看那边", {"phase": "wp6:D2:timeout"})
	var fv_d2 := await _first_visible(t_d2, vis_d2, 250)
	check(int(fv_d2.ms) >= 0 and int(fv_d2.ms) <= 200, "D2 超时场景：发指令 → %d ms 内首个可见变化（L0 立回，≤200：%s）" % [int(fv_d2.ms), str(fv_d2.diff)])
	var tw0 := Time.get_ticks_msec()
	var got_d2 := false
	var pump := true
	while pump and Time.get_ticks_msec() - tw0 < 2500:
		while srv.is_connection_available():
			peers.append(srv.take_connection())
		if fb.fallback_records.size() > fr_d2:
			got_d2 = true
			break
		await process_frame
	check(got_d2, "D2 请求超时 → 网关 deliver_timeout → 兜底池接管")
	var frd2: Dictionary = fb.fallback_records[fb.fallback_records.size() - 1] if got_d2 else {}
	check(String(frd2.get("reason_code", "")) == "R_TIMEOUT" and String(frd2.get("result", "")) == "timeout" and String(frd2.get("scene", "")) == "idle", "D2 超时 → 兜底：reason=R_TIMEOUT result=timeout scene=idle")
	check(int(frd2.get("lat_ms", -1)) >= 380 and int(frd2.get("lat_ms", -1)) <= 1200, "D2 兜底 lat_ms=%d ≈ 客户端超时 400 ms（提交→兜底气泡）" % int(frd2.get("lat_ms", -1)))
	check(String(frd2.get("first_pose", "")) == "sigh" and _in_pool("idle", String(frd2.get("sentence", ""))), "D2 超时沉默动作=叹气 sigh；气泡=池句「%s」" % String(frd2.get("sentence", "")))
	var row_d2 := _last_row("fallback")
	check(String(row_d2.get("target", "")) == "R_TIMEOUT" and String(row_d2.get("result", "")) == "timeout" and String(row_d2.get("src", "")) == "pool", "D2 framework_log：evt=fallback actor=partner target=R_TIMEOUT src=pool result=timeout lat_ms=%d" % int(row_d2.get("lat_ms", -1)))
	check(partner.get_macro() == fb.fallback_macro, "D2 兜底宏 %s" % fb.fallback_macro)
	var ok_w2 := await _wait_until(func(): return partner.get_silence_pose() == "work", 1500)
	check(ok_w2, "D2 超时兜底后自动接「继续干活 work」")
	await _wait_until(func(): return partner.get_silence_pose() == "", 2200)
	d_dump["D2_timeout"] = {"phase": "wp6:D2:timeout", "dummy_port": tport, "timeout_ms": 400, "submit_to_first_visible_ms": int(fv_d2.ms), "diff": fv_d2.diff, "fallback": frd2, "log_row": row_d2}
	for p in peers:
		(p as StreamPeerTCP).disconnect_from_host()
	srv.stop()
	# 恢复真实 ProcManager；D3 继续用「连接被拒」替身让对话请求快速失败（确定性）
	stub.port = dead_port
	gw.inference.request_timeout_ms = orig_to

	# ---- D3 静止口径量测（200 ms）：~75 s 脚本注入序列（有效输入 + 4 类事件混合）
	print("-- D3 静止口径量测（200 ms）：连续脚本注入序列（有效输入 + 4 类事件混合）")
	th_d3 = _spawn_threat("threat_wp6_d3", Vector2(1240.0, 680.0), 60.0)
	await _reset_phase(300)
	await _wait_until(func(): return Time.get_ticks_msec() - int(_last_event("hurt", "ok").get("t_ms", 0)) >= 5200, 6500)
	t_seq0 = Time.get_ticks_msec()

	# 1) WASD 右移 → 搭子跟随起步
	await _reset_phase(300)
	partner.pos = Vector2(567.0, 400.0)
	partner.facing = Vector2(-1.0, 0.0)
	await _frames(1)
	var v0 := _vis()
	var s0 := Time.get_ticks_msec()
	key_down(KEY_D, true)
	var r1 := await _first_visible(s0, v0, 250)
	_record_static("WASD 右移（D 按住 0.32 s，搭子跟随起步）", "input", s0, r1)
	await _wait(320)
	key_down(KEY_D, false)

	# 2) 左键点地面
	await _reset_phase(1800)
	partner.facing = Vector2(-1.0, 0.0)
	await _frames(1)
	v0 = _vis()
	s0 = Time.get_ticks_msec()
	mouse_click(Vector2(900.0, 300.0))
	r1 = await _first_visible(s0, v0, 250)
	_record_static("左键点地面（玩家起步指令，搭子转向）", "input", s0, r1)

	# 3) 左键点物资（拾取木材）
	await _reset_phase(1800)
	partner.facing = Vector2(-1.0, 0.0)
	await _frames(1)
	v0 = _vis()
	s0 = Time.get_ticks_msec()
	mouse_click(Vector2(664.0, 412.0))
	r1 = await _first_visible(s0, v0, 250)
	_record_static("左键点物资 item_wood_01（拾取，搭子转向）", "input", s0, r1)

	# 4) Shift+左键 强制攻击资源 grass_01
	await _reset_phase(1800)
	partner.facing = Vector2(-1.0, 0.0)
	await _frames(1)
	v0 = _vis()
	s0 = Time.get_ticks_msec()
	mouse_click(Vector2(520.0, 300.0), MOUSE_BUTTON_LEFT, true)
	r1 = await _first_visible(s0, v0, 250)
	_record_static("Shift+左键 强攻 grass_01（搭子转向）", "input", s0, r1)

	# 5) 右键取消
	await _reset_phase(1800)
	partner.facing = Vector2(-1.0, 0.0)
	await _frames(1)
	v0 = _vis()
	s0 = Time.get_ticks_msec()
	mouse_click(Vector2(900.0, 300.0), MOUSE_BUTTON_RIGHT)
	r1 = await _first_visible(s0, v0, 250)
	_record_static("右键取消（搭子转向）", "input", s0, r1)

	# 6) Tab 锁定（悬停 grass_02）+ 7) Tab 解锁
	await _reset_phase(1800)
	mouse_move(Vector2(760.0, 500.0))
	partner.facing = Vector2(-1.0, 0.0)
	await _frames(1)
	v0 = _vis()
	s0 = Time.get_ticks_msec()
	key_tap(KEY_TAB)
	r1 = await _first_visible(s0, v0, 250)
	_record_static("Tab 锁定 grass_02（搭子转向目标）", "input", s0, r1)
	await _reset_phase(1800)
	v0 = _vis()
	s0 = Time.get_ticks_msec()
	key_tap(KEY_TAB)
	r1 = await _first_visible(s0, v0, 250)
	_record_static("Tab 解除锁定（搭子转向）", "input", s0, r1)

	# 8) 空格拾取（先走到 item_stone_01 附近）
	await _reset_phase(1800)
	player.pos = Vector2(820.0, 350.0)
	partner.pos = Vector2(790.0, 365.0)
	partner.facing = Vector2(-1.0, 0.0)
	await _frames(2)
	v0 = _vis()
	s0 = Time.get_ticks_msec()
	key_tap(KEY_SPACE)
	r1 = await _first_visible(s0, v0, 250)
	_record_static("空格拾取 2 m 内物资 item_stone_01（搭子转向）", "input", s0, r1)

	# 9) Q 轮盘开 → 10) 轮盘选「回营」
	await _reset_phase(1800)
	partner.facing = Vector2(-1.0, 0.0)
	await _frames(1)
	v0 = _vis()
	s0 = Time.get_ticks_msec()
	key_tap(KEY_Q)
	r1 = await _first_visible(s0, v0, 250)
	_record_static("Q 打开指令轮盘（搭子转向）", "input", s0, r1)
	await _wait(600)
	v0 = _vis()
	s0 = Time.get_ticks_msec()
	mouse_click(Vector2(640.0, 488.0))
	r1 = await _first_visible(s0, v0, 250)
	_record_static("Q 轮盘点选「回营」（搭子切 M_RETURN，直连宏）", "input", s0, r1)
	d_dump["wheel_after_return_macro"] = partner.get_macro()

	# 11) F 指向 grass_03（先移玩家/搭子到它附近，保证指向的是资源）
	await _reset_phase(1800)
	player.pos = Vector2(900.0, 400.0)
	partner.pos = Vector2(870.0, 415.0)
	mouse_move(Vector2(900.0, 420.0))
	partner.facing = Vector2(-1.0, 0.0)
	await _frames(2)
	v0 = _vis()
	s0 = Time.get_ticks_msec()
	key_tap(KEY_F)
	r1 = await _first_visible(s0, v0, 250)
	_record_static("F 指向 grass_03（搭子切 M_GATHER + 气泡）", "input", s0, r1)
	d_dump["point_after_f_macro"] = partner.get_macro()

	# 12) 快捷栏 4
	await _reset_phase(1800)
	partner.facing = Vector2(-1.0, 0.0)
	await _frames(1)
	v0 = _vis()
	s0 = Time.get_ticks_msec()
	key_tap(KEY_4)
	r1 = await _first_visible(s0, v0, 250)
	_record_static("快捷栏 4（搭子转向）", "input", s0, r1)

	# 13) 对话/指令提交（LLM 不可达）
	await _reset_phase(1800)
	partner.facing = Vector2(-1.0, 0.0)
	await _frames(1)
	v0 = _vis()
	s0 = Time.get_ticks_msec()
	gw.submit_text("跟我来", {"phase": "wp6:D3:dialog1"})
	r1 = await _first_visible(s0, v0, 250)
	_record_static("对话/指令提交「跟我来」（LLM 不可达，L0 立回：歪头+池句）", "input", s0, r1)

	# 14) hurt
	await _reset_phase(1700)
	v0 = _vis()
	s0 = Time.get_ticks_msec()
	player.state["hp"] = 72.0
	r1 = await _first_visible(s0, v0, 250)
	_record_static("事件 hurt（hp 100→72）", "event", s0, r1)

	# 15) hp_low
	await _reset_phase(1700)
	v0 = _vis()
	s0 = Time.get_ticks_msec()
	player.state["hp"] = 25.0
	r1 = await _first_visible(s0, v0, 250)
	_record_static("事件 hp_low（hp 72→25 同帧 hurt 被抢占）", "event", s0, r1)

	# 16) threat_touch
	await _reset_phase(1700)
	v0 = _vis()
	s0 = Time.get_ticks_msec()
	th_d3.pos = Vector2(660.0, 404.0)
	r1 = await _first_visible(s0, v0, 250)
	_record_static("事件 threat_touch（腐犬贴到玩家 0.67 m）", "event", s0, r1)

	# 17) nightfall（day 4）
	await _reset_phase(1700)
	ev0.time_s = 480.0 * 3.0 + 238.8
	await _frames(2)
	v0 = _vis()
	s0 = Time.get_ticks_msec()
	ev0.time_s = 480.0 * 3.0 + 240.5
	r1 = await _first_visible(s0, v0, 250)
	_record_static("事件 nightfall（day 4 天黑前 60 s）", "event", s0, r1)

	# 18) WASD 左移
	await _reset_phase(1700)
	partner.facing = Vector2(1.0, 0.0)
	player.pos = Vector2(640.0, 400.0)
	partner.pos = Vector2(713.0, 400.0)
	await _frames(2)
	v0 = _vis()
	s0 = Time.get_ticks_msec()
	key_down(KEY_A, true)
	r1 = await _first_visible(s0, v0, 250)
	_record_static("WASD 左移（A 按住 0.32 s，搭子跟随起步）", "input", s0, r1)
	await _wait(320)
	key_down(KEY_A, false)

	# 19) 左键点地面
	await _reset_phase(1700)
	partner.facing = Vector2(-1.0, 0.0)
	await _frames(1)
	v0 = _vis()
	s0 = Time.get_ticks_msec()
	mouse_click(Vector2(500.0, 420.0))
	r1 = await _first_visible(s0, v0, 250)
	_record_static("左键点地面 (500,420)（搭子转向）", "input", s0, r1)

	# 20) Tab 锁定
	await _reset_phase(1700)
	mouse_move(Vector2(980.0, 250.0))
	partner.facing = Vector2(-1.0, 0.0)
	await _frames(1)
	v0 = _vis()
	s0 = Time.get_ticks_msec()
	key_tap(KEY_TAB)
	r1 = await _first_visible(s0, v0, 250)
	_record_static("Tab 锁定 tree_03（搭子转向目标）", "input", s0, r1)

	# 21) Q 轮盘选「跟随」
	await _reset_phase(1700)
	key_tap(KEY_Q)
	await _wait(200)
	v0 = _vis()
	s0 = Time.get_ticks_msec()
	mouse_click(Vector2(640.0, 248.0))
	r1 = await _first_visible(s0, v0, 250)
	_record_static("Q 轮盘点选「跟随」（搭子切 M_FOLLOW）", "input", s0, r1)

	# 22) F 指向
	await _reset_phase(1700)
	player.pos = Vector2(540.0, 320.0)
	partner.pos = Vector2(570.0, 330.0)
	mouse_move(Vector2(520.0, 300.0))
	partner.facing = Vector2(-1.0, 0.0)
	await _frames(2)
	v0 = _vis()
	s0 = Time.get_ticks_msec()
	key_tap(KEY_F)
	r1 = await _first_visible(s0, v0, 250)
	_record_static("F 指向 grass_01（搭子切 M_GATHER）", "input", s0, r1)

	# 23) 快捷栏 1
	await _reset_phase(1700)
	partner.facing = Vector2(-1.0, 0.0)
	await _frames(1)
	v0 = _vis()
	s0 = Time.get_ticks_msec()
	key_tap(KEY_1)
	r1 = await _first_visible(s0, v0, 250)
	_record_static("快捷栏 1（搭子转向）", "input", s0, r1)

	# 24) 对话/指令提交（第 2 次）
	await _reset_phase(1700)
	partner.facing = Vector2(-1.0, 0.0)
	await _frames(1)
	v0 = _vis()
	s0 = Time.get_ticks_msec()
	gw.submit_text("看看周围有危险吗", {"phase": "wp6:D3:dialog2"})
	r1 = await _first_visible(s0, v0, 250)
	_record_static("对话/指令提交「看看周围有危险吗」（第 2 次）", "input", s0, r1)

	# 25) hurt（第 2 次）
	await _reset_phase(1700)
	await _wait_until(func(): return Time.get_ticks_msec() - int(_last_event("hurt", "ok").get("t_ms", 0)) >= 5200, 6500)
	v0 = _vis()
	s0 = Time.get_ticks_msec()
	player.state["hp"] = 68.0
	r1 = await _first_visible(s0, v0, 250)
	_record_static("事件 hurt（第 2 次，hp 100→68）", "event", s0, r1)

	# 26) threat_touch（第 2 次）
	await _reset_phase(1700)
	v0 = _vis()
	s0 = Time.get_ticks_msec()
	th_d3.pos = Vector2(658.0, 402.0)
	r1 = await _first_visible(s0, v0, 250)
	_record_static("事件 threat_touch（第 2 次）", "event", s0, r1)

	# 27) 空格拾取（2 m 内已无物资 → 反例输入，搭子仍转向玩家）
	await _reset_phase(1700)
	partner.facing = Vector2(-1.0, 0.0)
	await _frames(1)
	v0 = _vis()
	s0 = Time.get_ticks_msec()
	key_tap(KEY_SPACE)
	r1 = await _first_visible(s0, v0, 250)
	_record_static("空格拾取（2 m 内无物资 → 输入被拒，搭子仍转向玩家）", "input", s0, r1)

	# 28) WASD 下移
	await _reset_phase(1700)
	partner.pos = Vector2(640.0, 327.0)
	partner.facing = Vector2(-1.0, 0.0)
	await _frames(1)
	v0 = _vis()
	s0 = Time.get_ticks_msec()
	key_down(KEY_S, true)
	r1 = await _first_visible(s0, v0, 250)
	_record_static("WASD 下移（S 按住 0.32 s，搭子跟随起步）", "input", s0, r1)
	await _wait(320)
	key_down(KEY_S, false)

	# 29) hp_low（第 2 次：先复位 hp=60 再掉到 25）
	await _reset_phase(1700)
	await _wait_until(func(): return Time.get_ticks_msec() - int(_last_event("hurt", "ok").get("t_ms", 0)) >= 5200, 6500)
	player.state["hp"] = 60.0
	await _frames(2)
	v0 = _vis()
	s0 = Time.get_ticks_msec()
	player.state["hp"] = 25.0
	r1 = await _first_visible(s0, v0, 250)
	_record_static("事件 hp_low（第 2 次：复位到 60 后再进低血）", "event", s0, r1)

	# 30) nightfall（next day：day 5）
	await _reset_phase(1700)
	ev0.time_s = 480.0 * 4.0 + 238.8
	await _frames(2)
	v0 = _vis()
	s0 = Time.get_ticks_msec()
	ev0.time_s = 480.0 * 4.0 + 240.5
	r1 = await _first_visible(s0, v0, 250)
	_record_static("事件 nightfall（day 5 天黑前 60 s）", "event", s0, r1)

	# 31) 右键取消
	await _reset_phase(1700)
	partner.facing = Vector2(-1.0, 0.0)
	await _frames(1)
	v0 = _vis()
	s0 = Time.get_ticks_msec()
	mouse_click(Vector2(700.0, 300.0), MOUSE_BUTTON_RIGHT)
	r1 = await _first_visible(s0, v0, 250)
	_record_static("右键取消（搭子转向）", "input", s0, r1)

	# 32) Q 轮盘选「待命」
	await _reset_phase(1700)
	key_tap(KEY_Q)
	await _wait(200)
	v0 = _vis()
	s0 = Time.get_ticks_msec()
	mouse_click(Vector2(760.0, 368.0))
	r1 = await _first_visible(s0, v0, 250)
	_record_static("Q 轮盘点选「待命」（搭子切 M_HOLD）", "input", s0, r1)

	await _reset_phase(0)
	var seq_dur := Time.get_ticks_msec() - t_seq0
	var static_n := 0
	var max_ms := 0
	var min_ms := 99999
	var sum_ms := 0
	for r in static_records:
		var rec: Dictionary = r
		if bool(rec.get("static", false)):
			static_n += 1
		var ms := int(rec.get("first_visible_ms", -1))
		if ms >= 0:
			max_ms = maxi(max_ms, ms)
			min_ms = mini(min_ms, ms)
			sum_ms += ms
	check(static_n == 0, "D3 静止口径 200 ms：%d 条触发中静止 %d 次（须为 0）" % [static_records.size(), static_n])
	check(max_ms <= 200, "D3 触发→首个可见变化 最大 %d ms ≤ 200（min=%d avg=%.1f ms）" % [max_ms, min_ms, float(sum_ms) / maxf(1.0, float(static_records.size()))])
	check(seq_dur >= 60000 and seq_dur <= 120000, "D3 脚本注入序列时长 %d ms ∈ [60 s, 120 s]" % seq_dur)

	# ---- 收尾：恢复替身
	gw.inference.proc_manager = orig_pm
	gw.inference.request_timeout_ms = orig_to
	stub.queue_free()

	# ============================================================ 收尾导出
	print("")
	print("================ 收尾：日志核对 + 证据导出 ================")
	var new_rows := _rows()
	var keys_bad := 0
	for r in new_rows:
		for k in ROW_KEYS:
			if not (r as Dictionary).has(k):
				keys_bad += 1
	check(keys_bad == 0, "framework_log 本轮新增 %d 行，11 字段全部合法（缺字段 %d）" % [new_rows.size(), keys_bad])
	var fb_rule_rows := 0
	var fb_pool_rows := 0
	var evt_rule_rows := 0
	var evt_srcs := {}
	for r in new_rows:
		var d: Dictionary = r
		if String(d.get("evt", "")) == "fallback":
			if String(d.get("src", "")) == "rule":
				fb_rule_rows += 1
			elif String(d.get("src", "")) == "pool":
				fb_pool_rows += 1
		if ["hurt", "hp_low", "threat_touch", "nightfall"].has(String(d.get("evt", ""))):
			evt_rule_rows += 1
			evt_srcs[String(d.get("src", ""))] = int(evt_srcs.get(String(d.get("src", "")), 0)) + 1
	check(fb_pool_rows > 0 and fb_rule_rows == 0, "D9 兜底行全部 src=pool（%d 行），无 src=rule 兜底行（%d 行）" % [fb_pool_rows, fb_rule_rows])
	check(evt_rule_rows == ev0.row_mirror.size() and int(evt_srcs.get("rule", 0)) == evt_rule_rows, "D11 四类事件行 %d 条全部 src=rule == event_v0.row_mirror（%d）" % [evt_rule_rows, ev0.row_mirror.size()])
	var tok_bad := 0
	for r in new_rows:
		var d2: Dictionary = r
		if ["hurt", "hp_low", "threat_touch", "nightfall"].has(String(d2.get("evt", ""))) and (int(d2.get("tok_in", -1)) != 0 or int(d2.get("tok_out", -1)) != 0):
			tok_bad += 1
	check(tok_bad == 0, "D11 四类事件 0 Token：tok_in=tok_out=0 全部成立（违例 %d）" % tok_bad)

	var evt_rows_out: Array = []
	for r in new_rows:
		var d3: Dictionary = r
		if ["hurt", "hp_low", "threat_touch", "nightfall", "fallback", "action"].has(String(d3.get("evt", ""))):
			evt_rows_out.append(JSON.stringify(d3))
	var f1 := FileAccess.open(ev_dir.path_join("wp6_framework_log_evt_rows.jsonl"), FileAccess.WRITE)
	if f1 != null:
		f1.store_string("\n".join(evt_rows_out) + "\n")
		f1.close()
	var new_out: Array = []
	for r in new_rows:
		new_out.append(JSON.stringify(r))
	var f2 := FileAccess.open(ev_dir.path_join("wp6_framework_log_new_rows.jsonl"), FileAccess.WRITE)
	if f2 != null:
		f2.store_string("\n".join(new_out) + "\n")
		f2.close()

	var summary := {
		"pass": passes, "fail": fails.size(), "fails": fails,
		"config": {"event_v0": ev0.cfg.duplicate(true), "pool_validation": fb.validation.duplicate(true), "fallback": fb.cfg.duplicate(true)},
		"counts": {
			"events_ok": {"hurt": _count_events("hurt", "ok"), "hp_low": _count_events("hp_low", "ok"), "threat_touch": _count_events("threat_touch", "ok"), "nightfall": _count_events("nightfall", "ok")},
			"events_interrupt_priority": _count_events("hurt", "interrupt") + _count_events("hp_low", "interrupt") + _count_events("threat_touch", "interrupt") + _count_events("nightfall", "interrupt"),
			"preempt_total": runner.preempt_log.size(), "gateway_preempt": gw.preempt_count, "stale_dropped": gw.stale_dropped_count,
			"fallback_records": fb.fallback_records.size(), "ack_records": fb.ack_records.size(), "silence_log": fb.silence_log.size(),
			"new_log_rows": new_rows.size(), "fallback_src_pool_rows": fb_pool_rows, "fallback_src_rule_rows": fb_rule_rows, "evt_rule_rows": evt_rule_rows,
		},
		"gateway_snapshot": gw.stats_snapshot(),
		"runner_snapshot": {"executed_total": runner.executed_total, "preempt_log": runner.preempt_log, "job_records_count": runner.job_records.size(), "superseded_count": runner.superseded_log.size(), "no_progress": runner.no_progress_snapshot()},
		"static_200ms": {"total": static_records.size(), "static_count": static_n, "max_ms": max_ms, "min_ms": min_ms, "avg_ms": snappedf(float(sum_ms) / maxf(1.0, float(static_records.size())), 0.01), "seq_duration_ms": seq_dur, "records": static_records},
	}
	_write_json(ev_dir.path_join("wp6_summary.json"), summary)
	_write_json(ev_dir.path_join("wp6_static_200ms.json"), {"seq_duration_ms": seq_dur, "static_count": static_n, "max_ms": max_ms, "min_ms": min_ms, "records": static_records})
	trace = {
		"event_log": ev0.event_log, "end_log": ev0.end_log, "event_row_mirror": ev0.row_mirror,
		"preempt_summary_log": ev0.preempt_summary_log, "input_ack_log": ev0.input_ack_log,
		"preempt_log": runner.preempt_log, "job_records": runner.job_records, "superseded_log": runner.superseded_log,
		"fallback_records": fb.fallback_records, "ack_records": fb.ack_records, "silence_log": fb.silence_log,
		"spoken_log": fb.spoken_log, "fallback_row_mirror": fb.fallback_row_mirror,
		"bubble_log": partner.bubble_log, "partner_silence_log": partner.silence_log,
		"D": d_dump, "C1_picks": c1_dump,
	}
	_write_json(ev_dir.path_join("wp6_traces.json"), trace)
	_write_json(ev_dir.path_join("wp6_c1_pool_picks.json"), c1_dump)

	print("== WP6 FALLBACK/EVENT TEST: %s（PASS %d / FAIL %d）==" % ["PASS" if fails.is_empty() else "FAIL", passes, fails.size()])
	if not fails.is_empty():
		for f in fails:
			print("   FAILED: " + f)
	quit(0 if fails.is_empty() else 1)