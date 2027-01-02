extends SceneTree
## S0 WP9.5 搭子行为改版验收（GLM 回执 58 三裁落地：吹哨软召回 / 松弛跟随带 / 收紧跟随）
## 运行：Godot --headless --path project/godot --script res://tests/s0_partner_behavior_test.gd -- --evidence=<dir>
## 真键鼠：G 吹哨走 InputEventKey → Input.parse_input_event（与 wp7/wp9 批 3 同通道）
## 断言分 9 段：
##   A 读表断言（s0_partner.follow_band 10/6/2.5 · whistle 5000/3000/16）+ 静态断言（无 warp 入口 / 软召回路径 / 原因文本 4 键）
##   B 非危机吹哨 20 次（5 种前置）：≥19/20 到位（decision_ms ≤ 3000、200 ms 内可见、到位 ≤ tight+0.5 m=3.0 m、预算 decision_ms+dist0/110+1500 ms）
##   C 危机 20 次：20/20 拒且 100% reason=crisis + 气泡（含原因句）∈ 原因文本 + 0 execute_direct；另 1 次真 threat_touch 窗口
##   D 合法拒绝 stamina / busy / far 各 ≥1（原因句 = event_v0.fallback.whistle_reject_text[reason]，禁无原因拒绝）
##   E 5 s 合并窗：窗内 2 次合并（merged ×2，不重决策/不改宏/不打断/不重起气泡/不重复 execute_direct）→ 过窗再吹 = 新决策
##   F aliveness：ok 与 reject 都记 reflex_slot + 派发 1 次 L1
##   G 松弛跟随带：5 m / 8 m 原地不动不游走；11 m 走回 ≤ 6 m 停（滞回）；M_HOLD 原地
##   H 收紧跟随：Q 跟随/吹哨置位 keep 2.5 m；keep_override 1.2 m 优先；清位（待命/回营/F 任务/点地 move_to）；危机 M_ATTACK 与事件结束占位 M_FOLLOW 保留原值；重开一局复位
##   I 缺键回退：follow_band/whistle 6 字段缺键 → 表值（10/6/2.5/5000/3000/16）+ missing_keys + warn；随表变（临时 config 改值 → 行为随表变）

var passed: int = 0
var failed: int = 0
var fails: Array[String] = []
var ev_dir: String = ""
var ev: Dictionary = {}
var main: Node = null
var world: GameWorld = null
var api: EntityAPI = null
var player: PlayerEntity = null
var partner: PartnerEntity = null
var hud: S0Hud = null
var il: InputMapLayer = null
var ev0: EventV0 = null
var gw: ModelGateway = null
var tables: GameTables = null
var ticker: StatusTicker = null
var threat_ai: ThreatAI = null
var death: DeathManager = null
var runner: MacroRunner = null
var ai_ops: AiOpsChannel = null
var alive: Aliveness = null
var pool: Dictionary = {}
var cfg_dir: String = ""
var tmp_dir: String = ""
var pristine: Dictionary = {}
const TMP_CFG_FILES: Array = ["s0_status.json", "s0_partner.json", "s0_threat.json", "s0_items.json", "s0_exec_rules.json", "s0_resource_nodes.json", "s0_world.json"]

func _initialize() -> void:
	call_deferred("_run")

func check(ok: bool, msg: String) -> void:
	if ok:
		passed += 1
		print("  [PASS] " + msg)
	else:
		failed += 1
		fails.append(msg)
		print("  [FAIL] " + msg)

func _out_dir() -> String:
	if ev_dir == "":
		ev_dir = ProjectSettings.globalize_path("res://").path_join("../qa/gates/S0_PARTNER_BEHAVIOR_20261223").simplify_path()
	DirAccess.make_dir_recursive_absolute(ev_dir)
	return ev_dir

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _wait(ms: int) -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < ms:
		await process_frame

func _wait_until(f: Callable, timeout_ms: int) -> bool:
	var t0 := Time.get_ticks_msec()
	while not f.call():
		if Time.get_ticks_msec() - t0 > timeout_ms:
			return false
		await process_frame
	return true

func _key_tap(k: int) -> void:
	for pressed in [true, false]:
		var e := InputEventKey.new()
		e.physical_keycode = k
		e.keycode = k
		e.pressed = pressed
		Input.parse_input_event(e)
		Input.flush_buffered_events()

func _write_json(path: String, data: Variant) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(data, "  "))
		f.close()

func _read_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	return JSON.parse_string(FileAccess.get_file_as_string(path))

# ================================================================== 场景 / 临时体工具

func _spawn_threat(id: String, p: Vector2, hp: float) -> WorldObject:
	var o := WorldObject.new()
	world.add_child(o)
	o.setup_entity(id, "threat", p)
	o.configure("threat", 0, hp)
	api.register(o)
	world._objects[id] = o
	return o

func _clear_temps() -> void:
	for id in (world._objects.keys() as Array):
		var sid := String(id)
		if sid.begins_with("pb_"):
			var o: WorldObject = world._objects[sid] as WorldObject
			world._objects.erase(sid)
			api.unregister(sid)
			if o != null and is_instance_valid(o):
				o.visible = false
				o.queue_free()

func _restore_layout() -> void:
	for entry in GameWorld.LAYOUT:
		var id := String(entry["id"])
		var sub := String(entry["sub"])
		var kind := String(entry["kind"])
		var p: Vector2 = entry["pos"]
		var rem := int(entry.get("remaining", 0))
		var hp := float(entry.get("hp", 0.0))
		if api.has_entity(id):
			var e: Entity = api.get_entity(id)
			if e is WorldObject:
				var o2 := e as WorldObject
				o2.remaining = rem
				o2.hp = hp
				o2.visible = true

func _force_close_event() -> void:
	if not ev0.active_event().is_empty():
		ev0._close_active(Time.get_ticks_msec(), "pb_reset")
	ev0.set_enabled(false)

## 每样本复位：停作业 / 搭子回松弛带 / 吹哨合并窗清 / 状态满值 / 临时体清空
func _reset_all() -> void:
	_force_close_event()
	runner.abort_direct("pb_reset", "pb_reset")
	partner.point_move_active = false
	partner.set_keep_override_px(-1.0)
	partner.reset_follow_state()
	partner.set_macro("M_HOLD")
	partner.clear_bubble()
	partner.silence_pose = ""
	partner.set_physics_process(true)
	player.cancel_move_target()
	player.clear_action()
	player.state = tables.status_init()
	partner.state = tables.status_init()
	ai_ops.reset_whistle_state()
	alive.enabled = false
	_clear_temps()
	_restore_layout()
	await _frames(2)

## 发一次真键 G 并等可见反应（返回 [out, cmd, bubble_text, bubble_source, visible_ms]）
func _whistle_g(max_ms: int = 400) -> Array:
	var t0 := Time.get_ticks_msec()
	var seq0 := ai_ops._seq
	_key_tap(KEY_G)
	var vis_ms := -1
	while Time.get_ticks_msec() - t0 < max_ms:
		var bs := String(partner.bubble_source)
		if bs.begins_with("whistle:") or bs.begins_with("whistle_reject:"):
			vis_ms = Time.get_ticks_msec() - t0
			break
		if ai_ops._seq > seq0 and String(ai_ops.last_result.get("merged", false)):
			vis_ms = Time.get_ticks_msec() - t0
			break
		await process_frame
	await _frames(1)
	var out: Dictionary = ai_ops.last_result.duplicate(true)
	var cmd: Dictionary = il.get_last_command().duplicate(true)
	return [out, cmd, String(partner.bubble_text), String(partner.bubble_source), vis_ms]

func _exec_direct_count() -> int:
	return runner.direct_log.size()

func _reject_text(reason: String) -> String:
	return String(ai_ops._whistle_reject_texts.get(reason, ""))

# ================================================================== 主流程

func _run() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("--evidence="):
			ev_dir = s.split("=")[1]
	_out_dir()
	print("== S0 PARTNER BEHAVIOR TEST（WP9.5 · GLM 回执 58：吹哨软召回 + 松弛跟随带）evidence=%s ==" % ev_dir)
	var scene: PackedScene = load("res://scenes/main.tscn")
	main = scene.instantiate()
	root.add_child(main)
	await _frames(6)
	world = main.get_node("World") as GameWorld
	api = main.get_node("EntityAPI") as EntityAPI
	player = main.get_node("Entities/Player") as PlayerEntity
	partner = main.get_node("Entities/Partner") as PartnerEntity
	hud = main.get_node("HUD") as S0Hud
	il = main.get_node("InputLayer") as InputMapLayer
	ev0 = main.get_node("EventV0") as EventV0
	gw = main.get_node("ModelGateway") as ModelGateway
	tables = GameTables.get_shared()
	ticker = main.status_ticker
	threat_ai = main.threat_ai
	death = main.death_manager
	runner = main.macro_runner
	ai_ops = main.ai_ops
	alive = main.aliveness
	pool = ai_ops.pool_scenes if ai_ops != null else {}
	if gw != null:
		gw.manual_submit = true
	ticker.enabled = false
	tables.enforce_stamina_costs = false
	death.enabled = false
	threat_ai.enabled = false
	ev0.set_enabled(false)
	ev0.auto_time = false
	ev0.time_s = 60.0
	alive.enabled = false
	alive.auto_proactive = false
	player.pos = GameWorld.SPAWN_PLAYER
	partner.pos = GameWorld.SPAWN_PARTNER
	cfg_dir = GameTables.default_config_dir()
	tmp_dir = OS.get_user_data_dir().path_join("partner_behavior_tmp")
	for f in TMP_CFG_FILES:
		pristine[f] = FileAccess.get_file_as_string(cfg_dir.path_join(String(f)))
	await _wait(200)

	# ============================================================ A. 读表断言 + 静态断言
	print("-- A. 读表断言（s0_partner.follow_band / whistle）+ 静态断言")
	var ev_a: Dictionary = {}
	ev_a["follow_band"] = {"free_radius_m": tables.partner_follow_free_radius_m(), "return_to_m": tables.partner_follow_return_to_m(), "tight_keep_m": tables.partner_follow_tight_keep_m()}
	ev_a["whistle"] = {"merge_window_ms": tables.partner_whistle_merge_window_ms(), "decision_window_ms": tables.partner_whistle_decision_window_ms(), "reject_far_m": tables.partner_whistle_reject_far_m()}
	check(is_equal_approx(tables.partner_follow_free_radius_m(), 10.0) and is_equal_approx(tables.partner_follow_return_to_m(), 6.0) and is_equal_approx(tables.partner_follow_tight_keep_m(), 2.5), "读表 s0_partner.partner.follow_band：free_radius_m=%.1f / return_to_m=%.1f / tight_keep_m=%.1f（GLM 58 ③）" % [tables.partner_follow_free_radius_m(), tables.partner_follow_return_to_m(), tables.partner_follow_tight_keep_m()])
	check(is_equal_approx(tables.partner_whistle_merge_window_ms(), 5000.0) and is_equal_approx(tables.partner_whistle_decision_window_ms(), 3000.0) and is_equal_approx(tables.partner_whistle_reject_far_m(), 16.0), "读表 s0_partner.partner.whistle：merge_window_ms=%.0f / decision_window_ms=%.0f / reject_far_m=%.1f（GLM 58 ①）" % [tables.partner_whistle_merge_window_ms(), tables.partner_whistle_decision_window_ms(), tables.partner_whistle_reject_far_m()])
	var snap: Dictionary = tables.snapshot()
	ev_a["snapshot_has"] = {"follow_band": snap.has("follow_band"), "whistle": snap.has("whistle")}
	check(bool(ev_a["snapshot_has"]["follow_band"]) and bool(ev_a["snapshot_has"]["whistle"]), "GameTables.snapshot() 含 follow_band / whistle 两节")
	# 表原件核对（读盘，不经 GameTables 缓存）
	var raw_partner: Variant = _read_json(cfg_dir.path_join("s0_partner.json"))
	var raw_fb: Dictionary = {}
	var raw_wh: Dictionary = {}
	if typeof(raw_partner) == TYPE_DICTIONARY:
		var pp: Dictionary = (raw_partner as Dictionary).get("partner", {})
		raw_fb = pp.get("follow_band", {}) if typeof(pp.get("follow_band", null)) == TYPE_DICTIONARY else {}
		raw_wh = pp.get("whistle", {}) if typeof(pp.get("whistle", null)) == TYPE_DICTIONARY else {}
	ev_a["raw_table"] = {"follow_band": raw_fb, "whistle": raw_wh}
	check(is_equal_approx(float(raw_fb.get("free_radius_m", -1.0)), 10.0) and is_equal_approx(float(raw_fb.get("return_to_m", -1.0)), 6.0) and is_equal_approx(float(raw_fb.get("tight_keep_m", -1.0)), 2.5) and is_equal_approx(float(raw_wh.get("merge_window_ms", -1.0)), 5000.0) and is_equal_approx(float(raw_wh.get("decision_window_ms", -1.0)), 3000.0) and is_equal_approx(float(raw_wh.get("reject_far_m", -1.0)), 16.0), "表原件 s0_partner.json::partner.{follow_band,whistle} 6 字段 = 10/6/2.5/5000/3000/16（whistle.reject_far_m 工程默认待 GLM 追认）")
	var raw_ev: Variant = _read_json(cfg_dir.path_join("event_v0.json"))
	var wrt: Dictionary = {}
	if typeof(raw_ev) == TYPE_DICTIONARY and typeof((raw_ev as Dictionary).get("fallback", null)) == TYPE_DICTIONARY:
		var wv: Variant = ((raw_ev as Dictionary)["fallback"] as Dictionary).get("whistle_reject_text", null)
		if typeof(wv) == TYPE_DICTIONARY:
			wrt = wv
	var wrt_ok: bool = true
	for k in ["crisis", "stamina", "busy", "far"]:
		if String(wrt.get(k, "")) == "":
			wrt_ok = false
	ev_a["reject_texts"] = wrt.duplicate(true)
	check(wrt_ok and ai_ops._whistle_reject_texts.size() == 4, "event_v0.json::fallback.whistle_reject_text 4 条原因文本齐全（crisis/stamina/busy/far 均非空）")
	# 静态断言：软召回路径 / 查表 / 无 warp 入口 / 台词池未改
	var src_ops := FileAccess.get_file_as_string("res://systems/ai_ops.gd")
	var src_partner := FileAccess.get_file_as_string("res://entities/partner.gd")
	var src_runner := FileAccess.get_file_as_string("res://systems/macro_runner.gd")
	var static_ev := {
		"ai_ops_whistle_soft": src_ops.find("whistle_soft") >= 0 and src_ops.find("func whistle_recall") >= 0 and src_ops.find("func reset_whistle_state") >= 0 and src_ops.find("func _crisis_active") >= 0,
		"ai_ops_reads_tables": src_ops.find("partner_whistle_merge_window_ms") >= 0 and src_ops.find("partner_whistle_reject_far_m") >= 0 and src_ops.find("partner_stop_work_below") >= 0,
		"partner_slack_band": src_partner.find("follow_free_radius_px") >= 0 and src_partner.find("follow_return_to_px") >= 0 and src_partner.find("tight_keep_px") >= 0 and src_partner.find("func is_slack_following") >= 0,
		"runner_slack_in_band": src_runner.find("is_slack_following") >= 0 and src_runner.find("follow_free_radius_px") >= 0,
		"macro_names": runner.macro_names(),
		"warp_macro": runner.macro_names().has("M_WARP"),
		"bindings_keys": InputMapLayer.KEY_BINDINGS.keys(),
		"pool_sha": FileAccess.get_file_as_string(cfg_dir.path_join("pool_sentences.json")).sha256_text(),
		"pool_scenes_n": pool.keys().size(),
	}
	ev_a["static"] = static_ev
	check(bool(static_ev["ai_ops_whistle_soft"]) and bool(static_ev["ai_ops_reads_tables"]) and bool(static_ev["partner_slack_band"]) and bool(static_ev["runner_slack_in_band"]), "静态：ai_ops 软召回（whistle_soft / reset_whistle_state / _crisis_active / 表 API）+ partner 松弛带（is_slack_following / free / return / tight_keep）+ runner 带内到位")
	check(not bool(static_ev["warp_macro"]) and runner.macro_names().size() == 6, "WARP：S0 不做 —— 六宏无 M_WARP（%s），S0 无 warp 入口" % str(runner.macro_names()))
	ev["A"] = ev_a

	# ============================================================ B. 非危机吹哨 20 次（5 种前置）
	print("-- B. 非危机吹哨真实按 G ×20（5 种前置）：≥19/20 到位（decision_ms ≤ 3000 / 200 ms 可见 / ≤ tight+0.5 m = 3.0 m / 预算）")
	var ev_b: Dictionary = {}
	var recs_b: Array = []
	var pre_kinds: Array = ["hold_idle_far", "hold_idle_near", "follow_slack_idle", "follow_tight_runner", "hold_idle_mid"]
	var b_tight_px: float = tables.partner_follow_tight_keep_m() * EntityAPI.PX_PER_M
	var b_arrive_lim: float = (tables.partner_follow_tight_keep_m() + 0.5) * EntityAPI.PX_PER_M
	var b_decision_lim: float = tables.partner_whistle_decision_window_ms()
	var b_speed: float = tables.movement_px_s("partner")
	for i in 20:
		await _reset_all()
		var kind: String = String(pre_kinds[i % pre_kinds.size()])
		var ppos := Vector2.ZERO
		match kind:
			"hold_idle_far":
				player.pos = Vector2(640.0, 400.0)
				ppos = Vector2(640.0 + 300.0, 400.0)
				partner.pos = ppos
			"hold_idle_near":
				player.pos = Vector2(500.0, 420.0)
				ppos = Vector2(500.0 + 160.0, 420.0)
				partner.pos = ppos
			"follow_slack_idle":
				player.pos = Vector2(700.0, 380.0)
				ppos = Vector2(700.0 + 270.0, 380.0)
				partner.pos = ppos
				partner.set_macro("M_FOLLOW")
			"follow_tight_runner":
				player.pos = Vector2(600.0, 360.0)
				ppos = Vector2(600.0 + 230.0, 360.0)
				partner.pos = ppos
				ai_ops.macro_execute("M_FOLLOW", {"src": "rule", "where": "pb_b_pre"})
			_:
				player.pos = Vector2(640.0, 420.0)
				ppos = Vector2(640.0 + 200.0, 420.0 + 30.0)
				partner.pos = ppos
		await _frames(2)
		partner.clear_bubble()
		ai_ops.reset_whistle_state()
		var dist0 := partner.pos.distance_to(player.pos)
		var macro0 := partner.get_macro()
		var tight0 := partner.is_follow_tight()
		var dl0 := _exec_direct_count()
		var res := await _whistle_g(400)
		var out: Dictionary = res[0]
		var cmd: Dictionary = res[1]
		var btxt: String = res[2]
		var bsrc: String = res[3]
		var vis_ms: int = int(res[4])
		var dl_new: Dictionary = (runner.direct_log[runner.direct_log.size() - 1] as Dictionary) if runner.direct_log.size() > dl0 else {}
		var sc_n := String(out.get("bubble_scene", ""))
		var in_pool: bool = pool.has(sc_n) and (pool[sc_n] as Array).has(btxt)
		var decision_ms := int(out.get("decision_ms", -1))
		var budget_ms := float(decision_ms) + dist0 / b_speed * 1000.0 + 1500.0
		var arrived := false
		var arrive_ms := -1
		if bool(out.get("ok", false)):
			var t_a := Time.get_ticks_msec()
			while Time.get_ticks_msec() - t_a <= int(budget_ms):
				if partner.pos.distance_to(player.pos) <= b_arrive_lim and partner.get_macro() == "M_FOLLOW":
					arrived = true
					break
				await process_frame
			arrive_ms = Time.get_ticks_msec() - t_a
		var dist_end := partner.pos.distance_to(player.pos)
		var ok_b: bool = bool(out.get("ok", false)) and String(out.get("result", "")) == "ok" and String(out.get("reason", "")) == "" and decision_ms >= 0 and float(decision_ms) <= b_decision_lim \
			and vis_ms >= 0 and vis_ms <= 200 and bsrc.begins_with("whistle:") and in_pool \
			and String(cmd.get("kind", "")) == "whistle" and bool(cmd.get("ok", false)) and String(cmd.get("result", "")) == "ok" \
			and String(dl_new.get("op", "")) == "execute_direct" and String(dl_new.get("intent", "")) == "M_FOLLOW" and String(dl_new.get("where", "")) == "whistle_soft" and bool(dl_new.get("ok", false)) \
			and partner.get_macro() == "M_FOLLOW" and bool(partner.is_follow_tight()) and arrived and arrive_ms <= int(budget_ms)
		recs_b.append({"seq": i + 1, "pre": kind, "macro_before": macro0, "tight_before": tight0, "dist0_px": snappedf(dist0, 0.1), "dist0_m": snappedf(dist0 / EntityAPI.PX_PER_M, 0.01), "decision_ms": decision_ms, "visible_ms": vis_ms, "bubble_scene": scene, "bubble_text": btxt, "bubble_source": bsrc, "out_result": String(out.get("result", "")), "tight_after": partner.is_follow_tight(), "macro_after": partner.get_macro(), "direct_where": String(dl_new.get("where", "")), "arrived": arrived, "arrive_ms": arrive_ms, "budget_ms": snappedf(budget_ms, 1.0), "dist_end_px": snappedf(dist_end, 0.1), "dist_end_m": snappedf(dist_end / EntityAPI.PX_PER_M, 0.01), "ok": ok_b})
		print("  #%02d [%s] dist0=%.1fm decision=%dms vis=%dms arrived=%s in %dms (budget %dms) end=%.2fm tight=%s" % [i + 1, kind, dist0 / EntityAPI.PX_PER_M, decision_ms, vis_ms, str(arrived), arrive_ms, int(budget_ms), dist_end / EntityAPI.PX_PER_M, str(partner.is_follow_tight())])
	var b_arrived := 0
	var b_vis_ok := 0
	var b_dec_ok := 0
	var b_direct_ok := 0
	var b_pre_set: Dictionary = {}
	for r in recs_b:
		var rr: Dictionary = r
		if bool(rr["arrived"]):
			b_arrived += 1
		if int(rr["visible_ms"]) >= 0 and int(rr["visible_ms"]) <= 200:
			b_vis_ok += 1
		if int(rr["decision_ms"]) >= 0 and float(rr["decision_ms"]) <= b_decision_lim:
			b_dec_ok += 1
		if String(rr["direct_where"]) == "whistle_soft" and bool(rr["tight_after"]):
			b_direct_ok += 1
		b_pre_set[String(rr["pre"])] = int(b_pre_set.get(String(rr["pre"]), 0)) + 1
	var b_all_ok := true
	for r in recs_b:
		if not bool((r as Dictionary)["ok"]):
			b_all_ok = false
	ev_b = {"n": recs_b.size(), "pre_states": b_pre_set, "arrived": b_arrived, "vis_le_200": b_vis_ok, "decision_le_cfg": b_dec_ok, "direct_whistle_soft_and_tight": b_direct_ok, "arrive_lim_px": snappedf(b_arrive_lim, 0.1), "decision_lim_ms": b_decision_lim, "records": recs_b}
	check(b_pre_set.size() >= 4, "B 前置覆盖：%d 种（%s，每种 %s 条）" % [b_pre_set.size(), str(b_pre_set.keys()), "4"])
	check(b_all_ok and b_arrived >= 19, "非危机吹哨 20 次：到位 %d/20（≥ 19/20；到位判据 dist ≤ tight 2.5 m + 0.5 m = 3.0 m，预算 decision_ms + dist0/110×1000 + 1500 ms）" % b_arrived)
	check(b_vis_ok == 20, "200 ms 内可见「转向 + 应哨池句气泡」：%d/20" % b_vis_ok)
	check(b_dec_ok == 20, "决策同步 ≤ %.0f ms（whistle.decision_window_ms）：%d/20" % [b_decision_lim, b_dec_ok])
	check(b_direct_ok == 20, "接受 = execute_direct(M_FOLLOW, where=whistle_soft) + 置 tight 跟随：%d/20" % b_direct_ok)
	ev["B"] = ev_b

	# ============================================================ C. 危机 20 次（20/20 拒 crisis）
	print("-- C. 危机吹哨 ×20：20/20 拒且 reason=crisis + 气泡（原因句）∈ 原因文本 + 0 execute_direct；另 1 次真 threat_touch 窗口")
	var ev_c: Dictionary = {}
	var recs_c: Array = []
	var crowd_text := _reject_text("crisis")
	var c_reject_ok := 0
	var c_bubble_ok := 0
	var c_no_direct := 0
	var c_reason_ok := 0
	for i in 20:
		await _reset_all()
		player.pos = Vector2(500.0 + float((i % 5) * 40), 420.0)
		partner.pos = Vector2(player.pos.x + 180.0 + float((i % 3) * 30), 420.0)
		_spawn_threat("pb_crisis_th", partner.pos + Vector2(40.0, 0.0), 60.0)
		await _frames(1)
		var th: Entity = api.get_entity("pb_crisis_th")
		var pre_dev := "M_ATTACK_locked"
		if i % 2 == 0:
			ai_ops.macro_execute("M_ATTACK", {"target": "pb_crisis_th", "src": "rule", "where": "pb_crisis"})
		else:
			# 模拟 threat_touch 反射落位：搭子 M_ATTACK 锁定存活腐犬（不依赖事件机）
			partner.set_macro("M_ATTACK", th.pos, true, tables.partner_attack_keep_m() * EntityAPI.PX_PER_M)
			partner.set_attack_target(th, tables.partner_attack_keep_m() * EntityAPI.PX_PER_M)
		await _frames(2)
		ai_ops.reset_whistle_state()
		partner.clear_bubble()
		var macro_before := partner.get_macro()
		var dl0 := _exec_direct_count()
		var jr0 := runner.job_records.size()
		var res := await _whistle_g(400)
		var out: Dictionary = res[0]
		var cmd: Dictionary = res[1]
		var btxt: String = res[2]
		var bsrc: String = res[3]
		var vis_ms: int = int(res[4])
		var ope: Dictionary = (ai_ops.ops_log[ai_ops.ops_log.size() - 1] as Dictionary) if ai_ops.ops_log.size() > 0 else {}
		var cond_rej: bool = (not bool(out.get("ok", true))) and String(out.get("result", "")) == "reject" and String(out.get("reason", "")) == "crisis"
		var cond_bub: bool = btxt == crowd_text and crowd_text != "" and bsrc == "whistle_reject:crisis" and btxt != ""
		var cond_nodir: bool = _exec_direct_count() == dl0 and runner.job_records.size() == jr0
		var cond_reason: bool = String(ope.get("result", "")) == "reject" and String(ope.get("reason", "")) == "crisis" and String(ope.get("reason_text", "")) == crowd_text and String(cmd.get("reason_text", "")) == crowd_text and String(cmd.get("text", "")).find(crowd_text) >= 0 and String(cmd.get("result", "")) == "reject" and (not bool(cmd.get("ok", true)))
		if cond_rej:
			c_reject_ok += 1
		if cond_bub:
			c_bubble_ok += 1
		if cond_nodir:
			c_no_direct += 1
		if cond_reason:
			c_reason_ok += 1
		recs_c.append({"seq": i + 1, "dev": pre_dev, "macro_before": macro_before, "dist0_m": snappedf(partner.pos.distance_to(player.pos) / EntityAPI.PX_PER_M, 0.01), "result": String(out.get("result", "")), "reason": String(out.get("reason", "")), "reason_text": btxt, "bubble_source": bsrc, "visible_ms": vis_ms, "decision_ms": int(out.get("decision_ms", -1)), "exec_direct_delta": _exec_direct_count() - dl0, "macro_after": partner.get_macro(), "macro_unchanged": partner.get_macro() == macro_before, "ok": cond_rej and cond_bub and cond_nodir and cond_reason})
	var c_all_ok := true
	for r in recs_c:
		if not bool((r as Dictionary)["ok"]):
			c_all_ok = false
	ev_c["crisis20"] = {"n": recs_c.size(), "reject_crisis": c_reject_ok, "bubble_reason_text_ok": c_bubble_ok, "zero_execute_direct": c_no_direct, "ops_log_reason_text_ok": c_reason_ok, "reason_text_cfg": crowd_text, "records": recs_c}
	check(c_reject_ok == 20 and c_all_ok, "危机吹哨 20 次：拒 %d/20，reason=crisis 100%%（M_ATTACK 锁定存活威胁；决策表序 ①）" % c_reject_ok)
	check(c_bubble_ok == 20, "危机拒绝气泡 = 原因文本「%s」（source=whistle_reject:crisis）且 ∈ event_v0.whistle_reject_text：%d/20" % [crowd_text, c_bubble_ok])
	check(c_no_direct == 20, "危机拒绝 0 execute_direct / 0 新作业 / 不改宏：%d/20" % c_no_direct)
	check(c_reason_ok == 20, "危机拒绝 ops_log / last_command 记 result=reject + reason=crisis + reason_text 且 log 文本含原因句：%d/20" % c_reason_ok)
	# —— 另 1 次真 threat_touch 窗口（事件机路径：EventV0 active=threat_touch → 吹哨拒 crisis）
	await _reset_all()
	player.pos = Vector2(600.0, 420.0)
	partner.pos = Vector2(900.0, 420.0)
	_spawn_threat("pb_touch_th", player.pos + Vector2(16.0, 0.0), 60.0)
	ev0.auto_time = false
	ev0.time_s = 60.0
	ev0._last_fire_ms.erase("threat_touch")
	ev0.set_enabled(true)
	var touch_fired := await _wait_until(func(): return String(ev0.active_event().get("evt", "")) == "threat_touch", 900)
	await _frames(1)
	ai_ops.reset_whistle_state()
	partner.clear_bubble()
	var tw_dl0 := _exec_direct_count()
	var tw_macro0 := partner.get_macro()
	var tw_res := await _whistle_g(400)
	var tw_out: Dictionary = tw_res[0]
	var tw_btxt: String = tw_res[2]
	var tw_bsrc: String = tw_res[3]
	ev_c["threat_touch_window"] = {"fired": touch_fired, "active_evt": String(ev0.active_event().get("evt", "")), "window_flag": ev0.is_threat_touch_window(), "macro_before": tw_macro0, "result": String(tw_out.get("result", "")), "reason": String(tw_out.get("reason", "")), "bubble_text": tw_btxt, "bubble_source": tw_bsrc, "exec_direct_delta": _exec_direct_count() - tw_dl0, "macro_after": partner.get_macro()}
	check(touch_fired and bool(ev_c["threat_touch_window"]["window_flag"]) and String(tw_out.get("result", "")) == "reject" and String(tw_out.get("reason", "")) == "crisis" and tw_btxt == crowd_text and tw_bsrc == "whistle_reject:crisis" and _exec_direct_count() == tw_dl0 and tw_macro0 == "M_ATTACK" and partner.get_macro() == "M_ATTACK", "真 threat_touch 窗口内吹哨：event active=threat_touch / is_threat_touch_window=true → 拒 crisis（气泡=原因句，0 execute_direct，M_ATTACK 保留）")
	# 清场：腐犬挪远 → 事件结束（threat_released）
	var tw_th: Entity = api.get_entity("pb_touch_th")
	if tw_th != null and is_instance_valid(tw_th):
		tw_th.pos = Vector2(1200.0, 600.0)
	var tw_closed := await _wait_until(func(): return ev0.active_event().is_empty(), 2600)
	ev_c["threat_touch_window"]["closed"] = tw_closed
	ev0.set_enabled(false)
	await _reset_all()
	ev["C"] = ev_c

	# ============================================================ D. 合法拒绝 stamina / busy / far
	print("-- D. 合法拒绝各 ≥1：stamina（<25）/ busy（M_GATHER 有活）/ far（>16 m）")
	var ev_d: Dictionary = {}
	# D1 stamina
	await _reset_all()
	player.pos = Vector2(600.0, 420.0)
	partner.pos = Vector2(760.0, 420.0)
	partner.state["stamina"] = 20.0
	await _frames(1)
	partner.clear_bubble()
	var d1_dl0 := _exec_direct_count()
	var d1_res := await _whistle_g(400)
	var d1_out: Dictionary = d1_res[0]
	var d1_cmd: Dictionary = d1_res[1]
	var d1_btxt: String = d1_res[2]
	var d1_bsrc: String = d1_res[3]
	var st_txt := _reject_text("stamina")
	await _frames(3)
	ev_d["stamina"] = {"stamina": float(partner.state["stamina"]), "result": String(d1_out.get("result", "")), "reason": String(d1_out.get("reason", "")), "reason_text": d1_btxt, "bubble_source": d1_bsrc, "cfg_text": st_txt, "exec_direct_delta": _exec_direct_count() - d1_dl0, "macro_after": partner.get_macro(), "cmd_text": String(d1_cmd.get("text", ""))}
	check(String(d1_out.get("result", "")) == "reject" and String(d1_out.get("reason", "")) == "stamina" and d1_btxt == st_txt and st_txt != "" and d1_bsrc == "whistle_reject:stamina" and _exec_direct_count() == d1_dl0 and partner.get_macro() == "M_HOLD" and String(d1_cmd.get("text", "")).find(st_txt) >= 0, "D1 stamina：stamina 20 < stop_work_below 25 → 拒 stamina，原因句「%s」（source=whistle_reject:stamina），0 execute_direct、不改宏" % st_txt)
	# D2 busy
	await _reset_all()
	player.pos = Vector2(600.0, 420.0)
	partner.pos = Vector2(560.0, 430.0)
	var tmp_tree := WorldObject.new()
	world.add_child(tmp_tree)
	tmp_tree.setup_entity("pb_tree", "resource", Vector2(760.0, 440.0))
	tmp_tree.configure("tree", 5, 0.0)
	api.register(tmp_tree)
	world._objects["pb_tree"] = tmp_tree
	await _frames(1)
	var gass = ai_ops.macro_execute("M_GATHER", {"target": "pb_tree", "src": "rule", "where": "pb_d2"})
	await _frames(2)
	partner.clear_bubble()
	var d2_job0 := runner.active_job().duplicate(true)
	var d2_jr0 := runner.job_records.size()
	var d2_dl0 := _exec_direct_count()
	var d2_res := await _whistle_g(400)
	var d2_out: Dictionary = d2_res[0]
	var d2_cmd: Dictionary = d2_res[1]
	var d2_btxt: String = d2_res[2]
	var d2_bsrc: String = d2_res[3]
	var bu_txt := _reject_text("busy")
	await _frames(3)
	ev_d["busy"] = {"gather_exec_ok": bool(gass.get("ok", false)), "job_before": String(d2_job0.get("intent", "")), "job_after": runner.active_job_intent(), "job_seq_same": int(runner.active_job().get("seq", -1)) == int(d2_job0.get("seq", -2)), "result": String(d2_out.get("result", "")), "reason": String(d2_out.get("reason", "")), "reason_text": d2_btxt, "bubble_source": d2_bsrc, "cfg_text": bu_txt, "exec_direct_delta": _exec_direct_count() - d2_dl0, "job_records_delta": runner.job_records.size() - d2_jr0, "macro_after": partner.get_macro(), "cmd_text": String(d2_cmd.get("text", ""))}
	check(bool(gass.get("ok", false)) and String(d2_job0.get("intent", "")) == "M_GATHER" and String(d2_out.get("result", "")) == "reject" and String(d2_out.get("reason", "")) == "busy" and d2_btxt == bu_txt and bu_txt != "" and d2_bsrc == "whistle_reject:busy" and _exec_direct_count() == d2_dl0 and runner.active_job_intent() == "M_GATHER" and int(runner.active_job().get("seq", -1)) == int(d2_job0.get("seq", -2)) and runner.job_records.size() == d2_jr0 and partner.get_macro() == "M_GATHER" and String(d2_cmd.get("text", "")).find(bu_txt) >= 0, "D2 busy：M_GATHER 在跑（active_job_intent 非空）→ 拒 busy，原因句「%s」，不打断（job seq 不变 / 0 新记录 / 0 execute_direct / M_GATHER 保留）" % bu_txt)
	# D3 far
	await _reset_all()
	player.pos = Vector2(120.0, 300.0)
	partner.pos = Vector2(120.0 + 540.0, 300.0)
	await _frames(1)
	partner.clear_bubble()
	var d3_dl0 := _exec_direct_count()
	var d3_res := await _whistle_g(400)
	var d3_out: Dictionary = d3_res[0]
	var d3_cmd: Dictionary = d3_res[1]
	var d3_btxt: String = d3_res[2]
	var d3_bsrc: String = d3_res[3]
	var fa_txt := _reject_text("far")
	await _frames(3)
	ev_d["far"] = {"dist_m": snappedf(partner.pos.distance_to(player.pos) / EntityAPI.PX_PER_M, 0.01), "reject_far_m": tables.partner_whistle_reject_far_m(), "result": String(d3_out.get("result", "")), "reason": String(d3_out.get("reason", "")), "reason_text": d3_btxt, "bubble_source": d3_bsrc, "cfg_text": fa_txt, "exec_direct_delta": _exec_direct_count() - d3_dl0, "macro_after": partner.get_macro(), "cmd_text": String(d3_cmd.get("text", ""))}
	check(partner.pos.distance_to(player.pos) / EntityAPI.PX_PER_M > tables.partner_whistle_reject_far_m() and String(d3_out.get("result", "")) == "reject" and String(d3_out.get("reason", "")) == "far" and d3_btxt == fa_txt and fa_txt != "" and d3_bsrc == "whistle_reject:far" and _exec_direct_count() == d3_dl0 and partner.get_macro() == "M_HOLD" and String(d3_cmd.get("text", "")).find(fa_txt) >= 0, "D3 far：dist %.2f m > reject_far_m 16 m → 拒 far，原因句「%s」（source=whistle_reject:far），0 execute_direct、不改宏" % [partner.pos.distance_to(player.pos) / EntityAPI.PX_PER_M, fa_txt])
	# 拒绝合法性总核对：本段 3 条 + C 20 条拒绝全部 reason ∈ {crisis,stamina,busy,far} 且 reason_text 非空 ∈ 原因文本
	var legal_ok := true
	for k in ["stamina", "busy", "far"]:
		if not (AiOpsChannel.WHISTLE_LEGAL_REASONS as Array).has(k) or String((ev_d[k] as Dictionary).get("reason_text", "")) == "":
			legal_ok = false
	check(legal_ok and (AiOpsChannel.WHISTLE_LEGAL_REASONS as Array).size() == 4, "合法拒绝原因键 = %s；本段 3 条拒绝均带非空原因句（禁无原因拒绝）" % str(AiOpsChannel.WHISTLE_LEGAL_REASONS))
	ev["D"] = ev_d

	# ============================================================ E. 5 s 合并窗
	print("-- E. 5 s 合并窗（whistle.merge_window_ms）：窗内连吹合并 / 过窗再吹 = 新决策")
	var ev_e: Dictionary = {}
	await _reset_all()
	player.pos = Vector2(600.0, 420.0)
	partner.pos = Vector2(600.0 + 220.0, 420.0)
	await _frames(2)
	ai_ops.reset_whistle_state()
	var e_r1 := await _whistle_g(400)
	var e_out1: Dictionary = e_r1[0]
	var e_t0 := Time.get_ticks_msec()
	var e_dl1 := _exec_direct_count()
	var e_job_seq1 := int(runner.active_job().get("seq", -1))
	var e_bub_n1 := partner.bubble_log.size()
	var e_macro1 := partner.get_macro()
	var e_tight1 := partner.is_follow_tight()
	var e_rounds1 := alive.rounds.size()
	# alive 打开验证 merged 不派发（先复位 alive.enabled=false 时 e_rounds1 基线无效；此处改为单独开窗内对照）
	await _frames(2)
	var e_r2 := await _whistle_g(400)
	var e_out2: Dictionary = e_r2[0]
	var e_cmd2: Dictionary = e_r2[1]
	var e_r3 := await _whistle_g(400)
	var e_out3: Dictionary = e_r3[0]
	var e_cmd3: Dictionary = e_r3[1]
	var e_ops_merged := 0
	for oe in ai_ops.ops_log:
		if String((oe as Dictionary).get("op", "")) == "whistle" and bool((oe as Dictionary).get("merged", false)):
			e_ops_merged += 1
	var e_last_ops: Dictionary = (ai_ops.ops_log[ai_ops.ops_log.size() - 1] as Dictionary) if ai_ops.ops_log.size() > 0 else {}
	ev_e["merge"] = {"t_first_ms": e_t0, "first": {"result": String(e_out1.get("result", "")), "ok": bool(e_out1.get("ok", false)), "job_seq": e_job_seq1, "bubble_source": String(e_r1[3])}, "second": {"result": String(e_out2.get("result", "")), "merged": bool(e_out2.get("merged", false)), "merged_count": int(e_out2.get("merged_count", -1)), "cmd_merged": bool(e_cmd2.get("merged", false)), "cmd_result": String(e_cmd2.get("result", ""))}, "third": {"result": String(e_out3.get("result", "")), "merged": bool(e_out3.get("merged", false)), "merged_count": int(e_out3.get("merged_count", -1)), "cmd_merged": bool(e_cmd3.get("merged", false))}, "direct_delta": _exec_direct_count() - e_dl1, "job_seq_after": int(runner.active_job().get("seq", -1)), "bubble_log_delta": partner.bubble_log.size() - e_bub_n1, "macro_after": partner.get_macro(), "tight_after": partner.is_follow_tight(), "ops_merged_entries": e_ops_merged, "ops_last": {"result": String(e_last_ops.get("result", "")), "merged": bool(e_last_ops.get("merged", false)), "merged_count": int(e_last_ops.get("merged_count", -1))}}
	check(String(e_out1.get("result", "")) == "ok" and bool(e_out1.get("ok", false)) and e_tight1 and e_macro1 == "M_FOLLOW", "E1 新事件（M_HOLD 4.7 m 外）→ 接受 M_FOLLOW + tight；job_seq=%d" % e_job_seq1)
	check(String(e_out2.get("result", "")) == "merged" and bool(e_out2.get("merged", false)) and int(e_out2.get("merged_count", -1)) == 1 and bool(e_cmd2.get("merged", false)) and String(e_out3.get("result", "")) == "merged" and int(e_out3.get("merged_count", -1)) == 2 and bool(e_cmd3.get("merged", false)), "E2 窗内第 2/3 次吹哨 → result=merged（merged_count 1→2；last_command.merged=true）")
	check(_exec_direct_count() == e_dl1 and int(runner.active_job().get("seq", -1)) == e_job_seq1 and partner.bubble_log.size() == e_bub_n1 and partner.get_macro() == e_macro1 and partner.is_follow_tight() == e_tight1, "E3 合并不重决策/不改宏/不打断/不重起气泡/不重复 execute_direct：direct_log Δ0、job_seq 不变、bubble_log Δ0、macro/tight 不变")
	check(e_ops_merged == 2 and String(e_last_ops.get("result", "")) == "merged" and bool(e_last_ops.get("merged", false)) and int(e_last_ops.get("merged_count", -1)) == 2, "E4 ops_log 记 merged：共 %d 条 merged 条目，末条 result=merged / merged_count=2" % e_ops_merged)
	# 过窗：等距上次新事件 > merge_window_ms（表值）再吹 → 新决策
	var e_win := tables.partner_whistle_merge_window_ms()
	var e_elapsed := Time.get_ticks_msec() - e_t0
	if float(e_elapsed) <= e_win + 40.0:
		await _wait(int(e_win - float(e_elapsed)) + 80)
	await _frames(2)
	var e_dl_before4 := _exec_direct_count()
	var e_r4 := await _whistle_g(400)
	var e_out4: Dictionary = e_r4[0]
	var e_cmd4: Dictionary = e_r4[1]
	ev_e["after_window"] = {"waited_ms": Time.get_ticks_msec() - e_t0, "window_ms": e_win, "result": String(e_out4.get("result", "")), "merged": bool(e_out4.get("merged", false)), "merged_count": int(e_out4.get("merged_count", -1)), "cmd_merged": bool(e_cmd4.get("merged", false)), "direct_delta": _exec_direct_count() - e_dl_before4, "macro": String(e_out4.get("macro", ""))}
	check(String(e_out4.get("result", "")) == "ok" and not bool(e_out4.get("merged", true)) and int(e_out4.get("merged_count", -1)) == 0 and not bool(e_cmd4.get("merged", true)) and _exec_direct_count() == e_dl_before4 + 1, "E5 距上次新事件 %d ms > merge_window_ms %.0f → 新决策（merged=false，merged_count 归 0，execute_direct +1）" % [int(ev_e["after_window"]["waited_ms"]), e_win])
	ev["E"] = ev_e

	# ============================================================ F. aliveness：ok 与 reject 都记 reflex_slot + 派发 L1
	print("-- F. aliveness：吹哨 ok / reject 均记 reflex_slot（L0）并派发 1 次 L1")
	var ev_f: Dictionary = {}
	await _reset_all()
	alive.enabled = true
	alive.auto_proactive = false
	player.pos = Vector2(600.0, 420.0)
	partner.pos = Vector2(600.0 + 220.0, 420.0)
	await _frames(2)
	partner.clear_bubble()
	ai_ops.reset_whistle_state()
	var f_r0 := alive.rounds.size()
	var f_res := await _whistle_g(400)
	var f_out: Dictionary = f_res[0]
	var f_btxt: String = f_res[2]
	var f_bsrc: String = f_res[3]
	await _frames(2)
	var f_reflex_ok: Dictionary = alive.reflex_slot.duplicate(true)
	var f_rounds_delta1 := alive.rounds.size() - f_r0
	var f_last_round: Dictionary = (alive.rounds[alive.rounds.size() - 1] as Dictionary) if alive.rounds.size() > 0 else {}
	ev_f["ok"] = {"out_result": String(f_out.get("result", "")), "reflex_source": String(f_reflex_ok.get("source", "")), "reflex_text": String(f_reflex_ok.get("text", "")), "bubble_text": f_btxt, "rounds_delta": f_rounds_delta1, "last_round_layer": String(f_last_round.get("layer", "")), "last_round_kind": String(f_last_round.get("kind", ""))}
	check(String(f_out.get("result", "")) == "ok" and String(f_reflex_ok.get("source", "")).begins_with("whistle:") and String(f_reflex_ok.get("text", "")) == f_btxt and f_rounds_delta1 == 1 and String(f_last_round.get("layer", "")) == "L1" and String(f_last_round.get("kind", "")) == "whistle", "F1 接受：reflex_slot source=%s / text=池句，L1 派发 +%d（layer=L1 kind=whistle）" % [String(f_reflex_ok.get("source", "")), f_rounds_delta1])
	# 危机 reject
	await _reset_all()
	alive.enabled = true
	alive.auto_proactive = false
	player.pos = Vector2(600.0, 420.0)
	partner.pos = Vector2(860.0, 420.0)
	_spawn_threat("pb_f_th", Vector2(900.0, 420.0), 60.0)
	await _frames(1)
	var f_th: Entity = api.get_entity("pb_f_th")
	ai_ops.macro_execute("M_ATTACK", {"target": "pb_f_th", "src": "rule", "where": "pb_f"})
	await _frames(2)
	partner.clear_bubble()
	ai_ops.reset_whistle_state()
	var f_r1 := alive.rounds.size()
	var f_res2 := await _whistle_g(400)
	var f_out2: Dictionary = f_res2[0]
	var f_btxt2: String = f_res2[2]
	await _frames(2)
	var f_reflex2: Dictionary = alive.reflex_slot.duplicate(true)
	var f_rounds_delta2 := alive.rounds.size() - f_r1
	var f_last_round2: Dictionary = (alive.rounds[alive.rounds.size() - 1] as Dictionary) if alive.rounds.size() > 0 else {}
	ev_f["reject"] = {"out_result": String(f_out2.get("result", "")), "reason": String(f_out2.get("reason", "")), "reflex_source": String(f_reflex2.get("source", "")), "reflex_text": String(f_reflex2.get("text", "")), "reflex_reason": String(f_reflex2.get("reason", "")), "bubble_text": f_btxt2, "rounds_delta": f_rounds_delta2, "last_round_layer": String(f_last_round2.get("layer", "")), "last_round_kind": String(f_last_round2.get("kind", ""))}
	check(String(f_out2.get("result", "")) == "reject" and String(f_out2.get("reason", "")) == "crisis" and String(f_reflex2.get("source", "")) == "whistle_reject:crisis" and String(f_reflex2.get("text", "")) == f_btxt2 and String(f_reflex2.get("text", "")) == _reject_text("crisis") and f_rounds_delta2 == 1 and String(f_last_round2.get("layer", "")) == "L1" and String(f_last_round2.get("kind", "")) == "whistle", "F2 拒绝：reflex_slot source=whistle_reject:crisis / text=原因句，L1 照常派发 +%d（0 Token 的 L0 原因句不被吞）" % f_rounds_delta2)
	alive.enabled = false
	await _reset_all()
	ev["F"] = ev_f

	# ============================================================ G. 松弛跟随带
	print("-- G. 松弛跟随带：5 m / 8 m 原地不动（不主动游走）；11 m 走回 ≤ 6 m 停（滞回）；M_HOLD 原地")
	var ev_g: Dictionary = {}
	await _reset_all()
	# 7.1 5 m（带内）—— S1-B #3 断言迁移：「带内位移 <3px（原地不动）」→「带内位移 ≤1.5 m（踱步上限）且不出带」
	#   探针：显式开 micro_enabled 并强制一次 pace（2–4 s 随机 + ≤1.5 m 上限 + 不出松弛带）；窗口后关回（--script 默认关，后续 G2+ 稳态断言不受影响）
	player.pos = Vector2(400.0, 400.0)
	partner.pos = Vector2(400.0 + 160.0, 400.0)
	runner.execute_direct("M_FOLLOW", [], {"src": "rule", "where": "pb_slack"})
	await _frames(2)
	var g5_p0 := partner.pos
	var g5_roam_max_m: float = tables.rt_num("partner_micro", "roam_max_m", 1.5)
	var g5_roam_max_px: float = g5_roam_max_m * EntityAPI.PX_PER_M
	partner.micro_enabled = true
	var g5_micro_started: bool = partner.micro.force_behavior("pace")
	await _wait(5000)
	var g5_moved := partner.pos.distance_to(g5_p0)
	var g5_macro := partner.get_macro()
	var g5_in_band: bool = partner.pos.distance_to(player.pos) <= partner.follow_free_radius_px() + 0.5
	var g5_micro_end: Array = []
	for e in partner.micro.log_arr:
		var ed: Dictionary = e
		if String(ed.get("op", "")) == "end":
			g5_micro_end.append(ed)
	partner.micro_enabled = false
	partner.micro.cur_behavior = ""
	partner.micro.cur_t_left = 0.0
	partner.is_moving = false
	partner.pos = Vector2(400.0 + 160.0, 400.0)
	await _frames(2)
	# 7.2 8 m（滞回带 6–10 m，仍不动；micro 已关）
	player.pos = Vector2(400.0, 400.0)
	partner.pos = Vector2(400.0 + 256.0, 400.0)
	await _frames(2)
	var g8_p0 := partner.pos
	await _wait(1200)
	var g8_moved := partner.pos.distance_to(g8_p0)
	var g8_in_band: bool = partner.pos.distance_to(player.pos) <= partner.follow_free_radius_px() + 0.5
	ev_g["band"] = {"free_radius_m": tables.partner_follow_free_radius_m(), "return_to_m": tables.partner_follow_return_to_m(), "at_5m_moved_px": snappedf(g5_moved, 0.01), "at_5m_moved_m": snappedf(g5_moved / EntityAPI.PX_PER_M, 0.01), "roam_max_m": g5_roam_max_m, "at_5m_in_band": g5_in_band, "micro_started": g5_micro_started, "micro_end": g5_micro_end.duplicate(true), "at_8m_moved_px": snappedf(g8_moved, 0.01), "at_8m_in_band": g8_in_band, "macro_at_5m": g5_macro, "tight_at_5m": partner.is_follow_tight()}
	check(g5_micro_started and g5_moved <= g5_roam_max_px + 1.0 and g5_moved >= g5_roam_max_px * 0.5 and g5_in_band and g5_macro == "M_FOLLOW" and g8_moved <= 3.0 and g8_in_band and not partner.is_follow_tight(), "G1 松弛带（S1-B 迁移）：5 m 处自主踱步 5 s 位移 %.2f px（≤1.5 m = %.0f px，且 ≥0.5×上限=真走了）并在带内；8 m（滞回带，micro 关）1.2 s 位移 %.2f px（≤3 = 稳态不动）且在带内" % [g5_moved, g5_roam_max_px, g8_moved])
	# 7.3 11 m → 走回 ≤ 6 m 停（滞回）
	player.pos = Vector2(300.0, 300.0)
	partner.pos = Vector2(300.0 + 352.0, 300.0)
	await _frames(2)
	var g11_d0 := partner.pos.distance_to(player.pos)
	var g11_walk_start := Time.get_ticks_msec()
	var g11_ok := await _wait_until(func(): return partner.pos.distance_to(player.pos) <= tables.partner_follow_return_to_m() * EntityAPI.PX_PER_M + 0.5, 4000)
	await _frames(3)
	var g11_d1 := partner.pos.distance_to(player.pos)
	var g11_moving := partner.is_moving
	var g11_macro := partner.get_macro()
	var g11_p1 := partner.pos
	await _wait(3000)
	var g11_d2 := partner.pos.distance_to(player.pos)
	var g11_drift := partner.pos.distance_to(g11_p1)
	ev_g["return11m"] = {"dist0_m": snappedf(g11_d0 / EntityAPI.PX_PER_M, 0.01), "dist_stop_m": snappedf(g11_d1 / EntityAPI.PX_PER_M, 0.01), "stopped_within_return_to": g11_ok, "moving_at_stop": g11_moving, "macro": g11_macro, "drift_after_3000ms_px": snappedf(g11_drift, 0.01), "dist_after_3000ms_m": snappedf(g11_d2 / EntityAPI.PX_PER_M, 0.01), "walk_ms": Time.get_ticks_msec() - g11_walk_start}
	check(g11_ok and g11_d1 <= tables.partner_follow_return_to_m() * EntityAPI.PX_PER_M + 0.5 and g11_d1 >= (tables.partner_follow_return_to_m() - 0.5) * EntityAPI.PX_PER_M and not g11_moving and g11_macro == "M_FOLLOW" and g11_drift <= 1.0, "G2 >10 m 走回：11.00 m → 停 %.2f m（≤ return_to_m 6 m，滞回余量 ±0.5 m 内），停后 3 s 位移 %.2f px（≈0，稳停）" % [g11_d1 / EntityAPI.PX_PER_M, g11_drift])
	# 7.4 M_HOLD 原地（11 m 外也不动）
	runner.abort_direct("pb_g3", "pb_g3")
	partner.set_macro("M_HOLD")
	player.pos = Vector2(300.0, 300.0)
	partner.pos = Vector2(300.0 + 352.0, 300.0)
	await _frames(2)
	var g11_p2 := partner.pos
	await _wait(800)
	var g11_hold_drift := partner.pos.distance_to(g11_p2)
	ev_g["hold_in_place"] = {"dist_m": snappedf(partner.pos.distance_to(player.pos) / EntityAPI.PX_PER_M, 0.01), "drift_px": snappedf(g11_hold_drift, 0.01), "macro": partner.get_macro()}
	check(g11_hold_drift <= 0.5 and partner.get_macro() == "M_HOLD" and partner.pos.distance_to(player.pos) / EntityAPI.PX_PER_M > 9.0, "G3 M_HOLD 原地：距玩家 %.2f m 处 0.8 s 位移 %.2f px（≤0.5）" % [partner.pos.distance_to(player.pos) / EntityAPI.PX_PER_M, g11_hold_drift])
	ev["G"] = ev_g

	# ============================================================ H. 收紧跟随 / 置位清位 / 事件归位 / 重开复位
	print("-- H. 收紧跟随 keep 2.5 m（Q 跟随/吹哨置位）· keep_override 1.2 m 优先 · 清位（待命/回营/F 任务/点地）· 危机保留 · 重开复位")
	var ev_h: Dictionary = {}
	await _reset_all()
	player.pos = Vector2(500.0, 400.0)
	partner.pos = Vector2(500.0 + 300.0, 400.0)
	var h_q = ai_ops.macro_execute("M_FOLLOW", {"src": "rule", "where": "pb_h_follow"})
	await _frames(2)
	var h_tight_on := partner.is_follow_tight()
	var h_arr := await _wait_until(func(): return partner.pos.distance_to(player.pos) <= b_tight_px + 4.0, 3500)
	var h_d := partner.pos.distance_to(player.pos)
	ev_h["tight_keep"] = {"exec_ok": bool(h_q.get("ok", false)), "tight": h_tight_on, "dist_m": snappedf(h_d / EntityAPI.PX_PER_M, 0.01), "keep_x32": b_tight_px}
	check(bool(h_q.get("ok", false)) and h_tight_on and h_arr and h_d <= b_tight_px + 4.0 and h_d >= b_tight_px * 0.75, "H1 Q 轮盘「跟随」→ 置 tight：从 9.38 m 收紧到 %.2f m（keep %.1f px = 2.5 m × 32，容差 +4 px）" % [h_d / EntityAPI.PX_PER_M, b_tight_px])
	# keep_override 1.2 m 优先
	partner.set_keep_override_px(tables.partner_attack_keep_m() * EntityAPI.PX_PER_M)
	var h_ov := await _wait_until(func(): return partner.pos.distance_to(player.pos) <= tables.partner_attack_keep_m() * EntityAPI.PX_PER_M + 6.0, 1500)
	var h_ov_d := partner.pos.distance_to(player.pos)
	ev_h["keep_override"] = {"ok": h_ov, "dist_m": snappedf(h_ov_d / EntityAPI.PX_PER_M, 0.01), "tight_still": partner.is_follow_tight()}
	check(h_ov and h_ov_d <= tables.partner_attack_keep_m() * EntityAPI.PX_PER_M + 6.0 and partner.is_follow_tight(), "H2 事件 keep_override（1.2 m = 38.4 px）仍优先于 tight 2.5 m：收拢到 %.2f m（≤1.2 m + 6 px）；tight 位保留" % (h_ov_d / EntityAPI.PX_PER_M))
	partner.set_keep_override_px(-1.0)
	await _frames(2)
	# 清位：Q 待命
	var h_hold = ai_ops.macro_execute("M_HOLD", {"src": "rule", "where": "pb_h_hold"})
	check(bool(h_hold.get("ok", false)) and partner.get_macro() == "M_HOLD" and not partner.is_follow_tight(), "H3 Q「待命」→ 清 tight（宏 M_HOLD，tight=false）")
	# 置位：轮盘跟随（ai_ops 通路同 Q）→ 清位：Q 回营
	ai_ops.macro_execute("M_FOLLOW", {"src": "rule", "where": "pb_h_follow2"})
	var h_t2 := partner.is_follow_tight()
	var h_ret = ai_ops.macro_execute("M_RETURN", {"src": "rule", "where": "pb_h_return"})
	var h_t3 := partner.is_follow_tight()
	ev_h["wheel_clear"] = {"tight_after_follow": h_t2, "return_ok": bool(h_ret.get("ok", false)), "tight_after_return": h_t3, "macro_after_return": partner.get_macro()}
	check(h_t2 and bool(h_ret.get("ok", false)) and partner.get_macro() == "M_RETURN" and not h_t3, "H4 Q「跟随」置位→tight=true；Q「回营」→ 清位 tight=false（M_RETURN）")
	runner.abort_direct("pb_h_abort", "pb_h_abort")
	partner.set_macro("M_HOLD")
	# 置位：F 指向任务（M_GATHER）→ 清位
	partner.set_follow_tight(true)
	var h_tree := WorldObject.new()
	world.add_child(h_tree)
	h_tree.setup_entity("pb_h_tree", "resource", Vector2(700.0, 430.0))
	h_tree.configure("tree", 5, 0.0)
	api.register(h_tree)
	world._objects["pb_h_tree"] = h_tree
	await _frames(1)
	var h_gath = ai_ops.macro_execute("M_GATHER", {"target": "pb_h_tree", "src": "rule", "where": "pb_h_gather"})
	var h_t4 := partner.is_follow_tight()
	runner.abort_direct("pb_h_abort2", "pb_h_abort2")
	# 置位：点地 move_to（op_execute）→ 清位
	partner.set_macro("M_HOLD")
	partner.set_follow_tight(true)
	var h_mv: Dictionary = ai_ops.op_execute("move_to", {"point": Vector2(420.0, 380.0), "src": "rule", "where": "pb_h_move"})
	var h_t5 := partner.is_follow_tight()
	var h_moving := partner.is_point_moving()
	partner.point_move_active = false
	ev_h["task_clear"] = {"gather_ok": bool(h_gath.get("ok", false)), "tight_after_gather": h_t4, "move_op": String(h_mv.get("op", "")), "move_ok": bool(h_mv.get("ok", false)), "tight_after_move_to": h_t5, "point_moving": h_moving}
	check(bool(h_gath.get("ok", false)) and not h_t4 and String(h_mv.get("op", "")) == "move_to" and bool(h_mv.get("ok", false)) and not h_t5 and h_moving, "H5 F 指向任务（M_GATHER）→ 清 tight；点地 move_to（ai_ops.op_execute）→ 清 tight，且点地移动已启动")
	await _reset_all()
	# 危机 M_ATTACK / 事件反射结束落位 M_FOLLOW 保留原值：tight=true → 真 threat_touch → M_ATTACK（tight 仍 true）→ 结束回 M_FOLLOW（tight 仍 true）
	player.pos = Vector2(600.0, 420.0)
	partner.pos = Vector2(840.0, 420.0)
	partner.set_follow_tight(true)
	_spawn_threat("pb_h_th", player.pos + Vector2(16.0, 0.0), 60.0)
	ev0.auto_time = false
	ev0.time_s = 60.0
	ev0._last_fire_ms.erase("threat_touch")
	ev0.set_enabled(true)
	var h_ev := await _wait_until(func(): return String(ev0.active_event().get("evt", "")) == "threat_touch", 900)
	await _frames(1)
	var h_macro_reflex := partner.get_macro()
	var h_t6 := partner.is_follow_tight()
	var h_th: Entity = api.get_entity("pb_h_th")
	if h_th != null and is_instance_valid(h_th):
		h_th.pos = Vector2(1200.0, 600.0)
	var h_closed := await _wait_until(func(): return ev0.active_event().is_empty(), 2600)
	await _frames(2)
	var h_t7 := partner.is_follow_tight()
	var h_macro_end := partner.get_macro()
	ev0.set_enabled(false)
	ev_h["crisis_preserve"] = {"fired": h_ev, "macro_reflex": h_macro_reflex, "tight_after_reflex": h_t6, "closed": h_closed, "macro_end": h_macro_end, "tight_after_end": h_t7}
	check(h_ev and h_macro_reflex == "M_ATTACK" and h_t6 and h_closed and h_macro_end == "M_FOLLOW" and h_t7, "H6 危机反射 M_ATTACK 与事件结束落位 M_FOLLOW 均保留 tight 原值（true→true→true）")
	# 重开一局复位：tight=false + 吹哨合并窗清 + 宏 M_FOLLOW
	await _reset_all()
	partner.set_follow_tight(true)
	_key_tap(KEY_G)
	await _frames(1)
	ai_ops.reset_whistle_state()
	_key_tap(KEY_G)
	await _frames(1)
	partner.set_follow_tight(true)
	ai_ops._last_whistle_ms = Time.get_ticks_msec()
	var h_restart = death.restart_new_game("pb_test_restart")
	await _frames(3)
	ev_h["restart"] = {"tight_after": partner.is_follow_tight(), "macro_after": partner.get_macro(), "whistle_window_after": ai_ops._last_whistle_ms, "merged_count": ai_ops._whistle_merged_count, "restart_n": int(h_restart.get("n", -1))}
	check(not partner.is_follow_tight() and partner.get_macro() == "M_FOLLOW" and ai_ops._last_whistle_ms == -1 and ai_ops._whistle_merged_count == 0, "H7 重开一局（DeathManager.restart_new_game）→ tight=false 复位、M_FOLLOW、吹哨合并窗与计数清空")
	ev["H"] = ev_h

	# ============================================================ I. 缺键回退 + 随表变
	print("-- I. 读表断言：6 字段随表变（临时 config 改值）+ 缺键回退（表值 + missing_keys）")
	var ev_i: Dictionary = {}
	# I1 随表变：follow_band 8/5/2.0 + whistle 400/1000/12
	var t2 := _stage({"s0_partner.json": _m_pb_change})
	var i_change_ok: bool = is_equal_approx(t2.partner_follow_free_radius_m(), 8.0) and is_equal_approx(t2.partner_follow_return_to_m(), 5.0) and is_equal_approx(t2.partner_follow_tight_keep_m(), 2.0) and is_equal_approx(t2.partner_whistle_merge_window_ms(), 400.0) and is_equal_approx(t2.partner_whistle_decision_window_ms(), 1000.0) and is_equal_approx(t2.partner_whistle_reject_far_m(), 12.0)
	i_change_ok = i_change_ok and is_equal_approx(partner.follow_free_radius_px(), 256.0) and is_equal_approx(partner.follow_return_to_px(), 160.0) and is_equal_approx(partner.tight_keep_px(), 64.0)
	ev_i["change"] = {"free_radius_m": t2.partner_follow_free_radius_m(), "return_to_m": t2.partner_follow_return_to_m(), "tight_keep_m": t2.partner_follow_tight_keep_m(), "merge_window_ms": t2.partner_whistle_merge_window_ms(), "decision_window_ms": t2.partner_whistle_decision_window_ms(), "reject_far_m": t2.partner_whistle_reject_far_m(), "partner_free_px": partner.follow_free_radius_px(), "partner_return_px": partner.follow_return_to_px(), "partner_tight_px": partner.tight_keep_px()}
	check(i_change_ok, "I1 改表随表变：follow_band 8/5/2.0 + whistle 400/1000/12 → GameTables 6 API 与 partner.follow_*_px() = 256/160/64 px")
	# 行为随表变：free_radius 8 m（256 px）下，9.5 m（304 px）→ 走回 ≤ 5 m（160 px）停；且 tight_keep 2.0 m（64 px）
	await _reset_all()
	player.pos = Vector2(400.0, 400.0)
	partner.pos = Vector2(400.0 + 304.0, 400.0)
	runner.execute_direct("M_FOLLOW", [], {"src": "rule", "where": "pb_i_slack"})
	await _frames(2)
	var i_walk := await _wait_until(func(): return partner.pos.distance_to(player.pos) <= 160.0 + 0.5, 3000)
	await _frames(3)
	var i_stop_d := partner.pos.distance_to(player.pos)
	ev_i["behavior_slack_8m"] = {"walked": i_walk, "stop_dist_m": snappedf(i_stop_d / EntityAPI.PX_PER_M, 0.01)}
	check(i_walk and i_stop_d <= 160.5 and i_stop_d >= 140.0, "I2 行为随表变：free_radius_m=8 / return_to_m=5 → 9.5 m 处走回并停 %.2f m（≈5 m = 160 px）" % (i_stop_d / EntityAPI.PX_PER_M))
	await _restore()
	var ts := GameTables.get_shared()
	check(is_equal_approx(ts.partner_follow_free_radius_m(), 10.0) and is_equal_approx(ts.partner_follow_return_to_m(), 6.0) and is_equal_approx(ts.partner_whistle_merge_window_ms(), 5000.0), "I3 复原：共享表回默认 config（10/6/5000）")
	# I4 缺键回退（全部 6 字段缺失）
	var t3 := _stage({"s0_partner.json": _m_pb_miss})
	var fb_ok: bool = is_equal_approx(t3.partner_follow_free_radius_m(), 10.0) and is_equal_approx(t3.partner_follow_return_to_m(), 6.0) and is_equal_approx(t3.partner_follow_tight_keep_m(), 2.5) and is_equal_approx(t3.partner_whistle_merge_window_ms(), 5000.0) and is_equal_approx(t3.partner_whistle_decision_window_ms(), 3000.0) and is_equal_approx(t3.partner_whistle_reject_far_m(), 16.0)
	var fb_miss: Array = []
	for m in t3.missing_keys:
		if String(m).contains("follow_band") or String(m).contains("whistle"):
			fb_miss.append(String(m))
	ev_i["missing_key"] = {"fallback_values_ok": fb_ok, "missing_keys_n": t3.missing_keys.size(), "follow_band_whistle_missing": fb_miss, "load_errors": t3.load_errors.duplicate()}
	check(fb_ok and fb_miss.size() == 6 and t3.load_errors.is_empty(), "I4 缺键回退：follow_band/whistle 6 字段全缺 → 回退表值 10/6/2.5/5000/3000/16，missing_keys 记 %d 条（含 6 条），load_errors=0" % fb_miss.size())
	await _restore()
	ev["I"] = ev_i

	# ============================================================ 写证据
	ev["meta"] = {"test": "s0_partner_behavior_test", "task": "S0 WP9.5 搭子行为改版（GLM 回执 58 三裁落地）", "passed": passed, "failed": failed, "fails": fails, "date": "2026-12-23"}
	_write_json(_out_dir().path_join("s0_partner_behavior_test.json"), ev)
	print("== S0 PARTNER BEHAVIOR TEST: %s（PASS %d / FAIL %d）==" % ["PASS" if failed == 0 else "FAIL", passed, failed])
	if failed > 0:
		for f in fails:
			print("   FAILED: " + f)
	quit(0 if failed == 0 else 1)

# ================================================================== 临时表改写 / 绑定工具（同 data_separation_test 口径）

func _m_pb_change(d: Dictionary) -> void:
	d["partner"]["follow_band"]["free_radius_m"] = 8.0
	d["partner"]["follow_band"]["return_to_m"] = 5.0
	d["partner"]["follow_band"]["tight_keep_m"] = 2.0
	d["partner"]["whistle"]["merge_window_ms"] = 400
	d["partner"]["whistle"]["decision_window_ms"] = 1000
	d["partner"]["whistle"]["reject_far_m"] = 12.0

func _m_pb_miss(d: Dictionary) -> void:
	d["partner"].erase("follow_band")
	d["partner"].erase("whistle")

func _bind_all(n: Node, t: GameTables) -> void:
	if n == null:
		return
	for p in n.get_property_list():
		if String(p.get("name", "")) == "tables":
			n.set("tables", t)
			break
	for ch in n.get_children():
		_bind_all(ch, t)

func _stage(mods: Dictionary, drop: Array = []) -> GameTables:
	DirAccess.make_dir_recursive_absolute(tmp_dir)
	for f in TMP_CFG_FILES:
		var p := tmp_dir.path_join(String(f))
		if drop.has(f):
			if FileAccess.file_exists(p):
				DirAccess.remove_absolute(p)
			continue
		var obj: Variant = JSON.parse_string(String(pristine[f]))
		if mods.has(f):
			var fn: Callable = mods[f]
			fn.call(obj)
		var fh := FileAccess.open(p, FileAccess.WRITE)
		if fh != null:
			fh.store_string(JSON.stringify(obj))
			fh.close()
	var t := GameTables.reload_shared(tmp_dir)
	_bind_all(main, t)
	return t

func _restore() -> void:
	var t := GameTables.reload_shared()
	_bind_all(main, t)