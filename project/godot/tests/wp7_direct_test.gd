extends SceneTree
## S0 WP7 实测：D12 非文字指令三通路（Q 轮盘 / F 指向 / G 吹哨）→ 直连宏（MacroRunner.execute_direct，0 Token、不过网关、src=rule）
## 运行：Godot --headless --path project/godot --script res://tests/wp7_direct_test.gd -- --evidence=<dir>
## 结构：0 装配/键位/短句池校验 → A 静态证据（无硬编码气泡/键位表）→ B 单次通道验证（含 真按键 G、旧 pending 作废、
##       池 scene 优先 whistle→recall→idle、whistle 场景追加不破校验、必需 8 场景仍硬校验）
##       → C 三通路各 20 次采样（随机位置、前置状态 ≥3 种，每条 seq/path/input/pre_state/t0/first_visible/arrived/t_end/fail_reason）
##       → 收尾：到位率断言（各自 ≥16/20）+ 日志核对（evt=action src=rule tok 0/0 违例 0）+ 网关 0 模型调用 + 证据导出
##
## 【WP9.5 口径重校（GLM 回执 58 ①：吹哨 G 改「软召回」）】
##   - 原「吹哨 20/20 硬判据（打断 M_GATHER / 作废旧 pending / 10 s 内到位）」已被 GLM 58 取代，硬判据移至 tests/s0_partner_behavior_test.gd；
##     本测试的吹哨段只保留软召回冒烟口径（following/holding→接受 whistle_soft+tight；gathering/returning→拒 busy；combat→拒 crisis）；
##   - B1 where 断言 whistle → whistle_soft（+ tight 置位）；B2 由「打断 M_GATHER + pending 作废」改为「busy 拒绝：不改宏/不打断/不动 pending/原因句」；
##   - 轮盘 Q / 指向 F 两通路断言未删未改口径（仅 _reset_all 补 partner.reset_follow_state() + ai_ops.reset_whistle_state() 防跨样本串味）。

const ROW_KEYS: Array = ["ts", "tick", "stage", "evt", "actor", "target", "src", "tok_in", "tok_out", "lat_ms", "result"]
const N_SAMPLES := 20
const MIN_ARRIVED := 16
const VIS_LIMIT_MS := 200
const PPM := 32.0
const FOLLOW_LIMIT_PX := 96.0        # 2.5 m + 0.5 m 余量
const HOME_LIMIT_PX := 30.4          # 0.95 m
const GROUND_LIMIT_PX := 16.0        # 0.5 m
const RNG_SEED := 20261222
const HOME := Vector2(520.0, 548.0)
const THREAT01 := Vector2(1060.0, 400.0)

var passes: int = 0
var fails: Array[String] = []
var ev_dir: String = ""
var main: Node = null
var world: GameWorld = null
var api: EntityAPI = null
var partner: PartnerEntity = null
var player: Entity = null
var input_layer: InputMapLayer = null
var wheel: CommandWheel = null
var gw: ModelGateway = null
var runner: MacroRunner = null
var lw: FrameworkLogWriter = null
var ev0: EventV0 = null
var ai_ops: AiOpsChannel = null
var ticker: StatusTicker = null
var tables: GameTables = null
var fb_pool: FallbackPool = null
var log_path: String = ""
var log_before: int = 0
var cmd_log: Array = []
var single: Dictionary = {}
var static_ev: Dictionary = {}
var pool_ev: Dictionary = {}
var rng_seed_used: int = RNG_SEED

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

func win(p: Vector2) -> Vector2:
	return root.get_final_transform() * p

func mouse_move(p: Vector2) -> void:
	var ev := InputEventMouseMotion.new()
	ev.position = win(p)
	ev.global_position = win(p)
	Input.parse_input_event(ev)
	Input.flush_buffered_events()

func mouse_click(p: Vector2, btn: int = MOUSE_BUTTON_LEFT) -> void:
	mouse_move(p)
	for pressed in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.position = win(p)
		ev.global_position = win(p)
		ev.button_index = btn
		ev.pressed = pressed
		Input.parse_input_event(ev)
		Input.flush_buffered_events()

func key_tap(k: int) -> void:
	for pressed in [true, false]:
		var ev := InputEventKey.new()
		ev.physical_keycode = k
		ev.keycode = k
		ev.pressed = pressed
		Input.parse_input_event(ev)
		Input.flush_buffered_events()

func _spawn_obj(id: String, kind: String, sub: String, p: Vector2, remaining: int = 0, hp: float = 0.0) -> WorldObject:
	var o := WorldObject.new()
	world.add_child(o)
	o.setup_entity(id, kind, p)
	o.configure(sub, remaining, hp)
	api.register(o)
	world._objects[id] = o
	return o

func _is_depleted(id: String) -> bool:
	if not api.has_entity(id):
		return true
	var e: Entity = api.get_entity(id)
	if e == null or not is_instance_valid(e):
		return true
	if e.entity_kind == "threat":
		return float(e.get("hp")) <= 0.0
	if e.get("remaining") != null:
		return int(e.get("remaining")) <= 0
	return false

func _find_rec_by_seq(seq: int) -> Dictionary:
	if seq < 0:
		return {}
	for i in range(runner.job_records.size() - 1, -1, -1):
		var r: Dictionary = runner.job_records[i]
		if int(r.get("seq", -1)) == seq:
			return r
	return {}

func _wait_job_seq(seq: int, timeout_ms: int) -> Dictionary:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < timeout_ms:
		var rec := _find_rec_by_seq(seq)
		if not rec.is_empty():
			return rec
		await process_frame
	return _find_rec_by_seq(seq)

func _poll_visible(t0: int, pred: Callable, max_ms: int) -> int:
	while Time.get_ticks_msec() - t0 < max_ms:
		if bool(pred.call()):
			return Time.get_ticks_msec() - t0
		await process_frame
	return -1

func _rec_brief(rec: Dictionary) -> Dictionary:
	if rec.is_empty():
		return {}
	var tags: Array = []
	for c in (rec.get("compensations", []) as Array):
		tags.append(String((c as Dictionary).get("tag", "")))
	return {"seq": int(rec.get("seq", 0)), "intent": String(rec.get("intent", "")), "src": String(rec.get("src", "")), "result": String(rec.get("result", "")), "reason": String(rec.get("reason", "")), "elapsed_ms": int(rec.get("elapsed_ms", -1)), "steady": bool(rec.get("steady", false)), "cycles": int(rec.get("cycles", 0)), "comp_tags": tags}

# ================================================================== 场景重置 / 随机位置

func _clear_temps() -> void:
	for id in (world._objects.keys() as Array):
		var sid := String(id)
		if sid.begins_with("wp7_"):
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
		else:
			var o := WorldObject.new()
			world.add_child(o)
			o.setup_entity(id, kind, p)
			o.configure(sub, rem, hp)
			api.register(o)
			world._objects[id] = o

func _reset_all() -> void:
	if input_layer.is_wheel_open():
		key_tap(KEY_Q)
	if input_layer.get_locked_id() != "":
		key_tap(KEY_TAB)
	player.cancel_move_target()
	player.clear_action()
	runner.abort_direct("test_reset", "test_reset")
	if gw != null:
		gw.clear_pending()
	partner.point_move_active = false
	partner.set_macro("M_FOLLOW")
	partner.clear_bubble()
	partner.silence_pose = ""
	partner.set_keep_override_px(-1.0)
	partner.reset_follow_state()                        # WP9.5：tight 位/滞回状态复位（默认松弛）
	ai_ops.reset_whistle_state()                        # WP9.5：5 s 吹哨合并窗复位（防跨样本 merged）
	partner.facing = Vector2(-1.0, 0.0)
	player.state = tables.status_init()
	partner.state = tables.status_init()
	world.bag["berry"] = 2
	_clear_temps()
	_restore_layout()
	await _frames(2)

func _clamp_rect(p: Vector2, x0: float, x1: float, y0: float, y1: float) -> Vector2:
	return Vector2(clampf(p.x, x0, x1), clampf(p.y, y0, y1))

func _rand_point(rng: RandomNumberGenerator, x0: float, x1: float, y0: float, y1: float) -> Vector2:
	return Vector2(rng.randf_range(x0, x1), rng.randf_range(y0, y1))

func _point_at_dist(rng: RandomNumberGenerator, base: Vector2, dmin: float, dmax: float, x0: float, x1: float, y0: float, y1: float, avoid: Vector2 = Vector2.INF, avoid_min: float = 0.0) -> Vector2:
	for i in 500:
		var ang: float = rng.randf_range(0.0, TAU)
		var d: float = rng.randf_range(dmin, dmax)
		var p: Vector2 = base + Vector2.from_angle(ang) * d
		if p.x < x0 or p.x > x1 or p.y < y0 or p.y > y1:
			continue
		if avoid != Vector2.INF and p.distance_to(avoid) < avoid_min:
			continue
		return p
	return _clamp_rect(base + Vector2(dmax, 0.0), x0, x1, y0, y1)

func _rand_player(rng: RandomNumberGenerator) -> Vector2:
	for i in 400:
		var p := Vector2(rng.randf_range(160.0, 1100.0), rng.randf_range(175.0, 565.0))
		if p.distance_to(THREAT01) < 110.0:
			continue
		return p
	return Vector2(640.0, 400.0)

## 前置状态（调用前 player.pos / partner.pos 已按样本规则摆好）：following / holding / gathering / combat / returning
func _setup_prestate(kind: String, rng: RandomNumberGenerator) -> Dictionary:
	var info := {"state": kind, "player_pos": player.pos, "partner_pos": partner.pos, "pre_job": "", "pre_macro": "", "pre_busy": false}
	match kind:
		"following":
			partner.set_macro("M_FOLLOW")
		"holding":
			ai_ops.macro_execute("M_HOLD", {"src": "rule", "where": "wp7_prestate"})
		"gathering":
			var tp := _point_at_dist(rng, partner.pos, 120.0, 300.0, 60.0, 1220.0, 140.0, 600.0, player.pos, 70.0)
			_spawn_obj("wp7_pre_tree", "resource", "tree", tp, 3, 0.0)
			ai_ops.macro_execute("M_GATHER", {"target": "wp7_pre_tree", "src": "rule", "where": "wp7_prestate"})
		"combat":
			# WP9.5 改前置：威胁放在 120–240 px（< 8 m 追击上限 256 px）内，保证 M_ATTACK 作业真在跑（原 140–320 会触发 chase_limit 8 m 即 COMP_TARGET_GONE）
			var thp := _point_at_dist(rng, partner.pos, 120.0, 240.0, 60.0, 1220.0, 140.0, 600.0, player.pos, 110.0)
			_spawn_obj("wp7_pre_threat", "threat", "threat", thp, 0, 600.0)
			ai_ops.macro_execute("M_ATTACK", {"target": "wp7_pre_threat", "src": "rule", "where": "wp7_prestate"})
		"returning":
			ai_ops.macro_execute("M_RETURN", {"src": "rule", "where": "wp7_prestate"})
		_:
			partner.set_macro("M_FOLLOW")
	await _frames(2)
	info["pre_job"] = runner.active_job_intent()
	info["pre_macro"] = partner.get_macro()
	info["pre_busy"] = (runner.active_job_intent() != "")
	return info

# ================================================================== 主流程

func _run() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("--evidence="):
			ev_dir = s.split("=")[1]
	if ev_dir == "":
		ev_dir = ProjectSettings.globalize_path("res://").path_join("../qa/gates/S0_WP7_20261222").simplify_path()
	DirAccess.make_dir_recursive_absolute(ev_dir)
	print("== WP7 DIRECT TEST（轮盘/指向/吹哨 → 直连宏）evidence=%s ==" % ev_dir)

	var scene: PackedScene = load("res://scenes/main.tscn")
	main = scene.instantiate()
	root.add_child(main)
	await _frames(3)
	world = main.get_node_or_null("World") as GameWorld
	api = main.get_node_or_null("EntityAPI") as EntityAPI
	partner = main.get_node_or_null("Entities/Partner") as PartnerEntity
	player = main.get_node_or_null("Entities/Player") as Entity
	input_layer = main.get_node_or_null("InputLayer") as InputMapLayer
	wheel = main.get_node_or_null("Wheel/WheelControl") as CommandWheel
	gw = main.get_node_or_null("ModelGateway") as ModelGateway
	runner = main.get_node_or_null("MacroRunner") as MacroRunner
	lw = main.get_node_or_null("LogWriter") as FrameworkLogWriter
	ev0 = main.get_node_or_null("EventV0") as EventV0
	ai_ops = main.get_node_or_null("AiOps") as AiOpsChannel
	ticker = main.get_node_or_null("StatusTicker") as StatusTicker
	tables = main.tables
	fb_pool = main.get_node_or_null("FallbackPool") as FallbackPool
	if world == null or api == null or partner == null or player == null or input_layer == null or wheel == null or gw == null or runner == null or lw == null or ev0 == null or ai_ops == null or ticker == null or tables == null or fb_pool == null:
		check(false, "main.tscn 装配缺节点（world/api/partner/player/input_layer/wheel/gateway/runner/log_writer/event_v0/ai_ops/status_ticker/tables/fallback_pool）")
		quit(1)
		return
	log_path = lw.current_path
	log_before = _read_lines(log_path).size()
	ev0.auto_time = false
	input_layer.command_executed.connect(func(cmd: Dictionary) -> void: cmd_log.append(cmd.duplicate(true)))
	tables.enforce_stamina_costs = true   # 与真实运行一致：体力消耗/阻挡生效（每样本重置 state）

	# ============================================================ 0. 装配 / 键位 / 短句池
	print("")
	print("================ 0. 装配 / 键位 / 短句池 ================")
	check(input_layer.ai_ops == ai_ops, "InputLayer.ai_ops 已接线（Q 轮盘 / F 指向 / G 吹哨 → ai_ops 直连宏）")
	var bind: Dictionary = InputMapLayer.KEY_BINDINGS
	check(int(bind.get("whistle", -1)) == KEY_G and int(bind.get("point", -1)) == KEY_F and int(bind.get("wheel", -1)) == KEY_Q, "KEY_BINDINGS：whistle=KEY_G（GLM《S0 操作规范 v1》）、point=KEY_F、wheel=KEY_Q（原有键位不变）")
	var dup_keys := 0
	var seen_keys: Dictionary = {}
	for a in bind.keys():
		var k: int = int(bind[a])
		if seen_keys.has(k):
			dup_keys += 1
		seen_keys[k] = String(a)
	check(dup_keys == 0 and seen_keys[KEY_G] == "whistle", "键位表无冲突：KEY_G 只属 whistle（%d 个重复键）" % dup_keys)
	var im_has_g := false
	var whist_evs: Array = InputMap.action_get_events("whistle") if InputMap.has_action("whistle") else []
	for ev_g in whist_evs:
		if ev_g is InputEventKey and int((ev_g as InputEventKey).physical_keycode) == KEY_G:
			im_has_g = true
	check(InputMap.has_action("whistle") and im_has_g, "InputMap 已登记动作 whistle ← 物理键 KEY_G（可被真按键事件触发）")
	check(AiOpsChannel.WHISTLE_SCENE_CANDIDATES == ["whistle", "recall", "idle"] and int(AiOpsChannel.WHISTLE_BUBBLE_MS) == 1800, "吹哨气泡候选场景顺序 = whistle→recall→idle（不写死文案）；气泡 1800 ms")
	check(fb_pool.parse_errors.is_empty() and int(fb_pool.validation.get("scene_count", 0)) >= 8 and int(fb_pool.validation.get("required_scene_count", 0)) == 8 and int(fb_pool.validation.get("total_sentences", 0)) == 64 and typeof(fb_pool.validation.get("extra_scenes", null)) == TYPE_DICTIONARY, "FallbackPool 校验：必需 8 场景硬校验通过（%d 条），scene_count=%d，extra_scenes=%s（GLM 追加 whistle 等场景不挂）" % [int(fb_pool.validation.get("total_sentences", 0)), int(fb_pool.validation.get("scene_count", 0)), str((fb_pool.validation.get("extra_scenes", {}) as Dictionary).keys())])
	check(runner.parse_errors.is_empty() and runner.macro_names().size() == 6, "MacroRunner 六宏载入（%s）；轮盘/指向/吹哨 不新增宏" % str(runner.macro_names()))

	# ============================================================ A. 静态证据
	print("")
	print("================ A. 静态证据（无硬编码气泡 / 三通路走 ai_ops）================")
	var src_ops := FileAccess.get_file_as_string("res://systems/ai_ops.gd")
	var src_im := FileAccess.get_file_as_string("res://systems/input_map.gd")
	var src_hud := FileAccess.get_file_as_string("res://ui/hud.gd")
	# 池句字面量扫描：pool_sentences.json 里任一场景的句子都不应出现在代码文件里（含「来了！」这类池句）
	var pool_hits: Array = []
	var pool_sent_total := 0
	for scn in ai_ops.pool_scenes.keys():
		var arr: Variant = ai_ops.pool_scenes[scn]
		if typeof(arr) != TYPE_ARRAY:
			continue
		for s in (arr as Array):
			var sent := String(s)
			if sent == "":
				continue
			pool_sent_total += 1
			if src_ops.find(sent) >= 0 or src_im.find(sent) >= 0 or src_hud.find(sent) >= 0:
				pool_hits.append(sent)
	static_ev = {
		"pool_sentences_scanned": pool_sent_total,
		"pool_sentences_hardcoded_in_code": pool_hits,
		"ai_ops_has_whistle_recall": src_ops.find("func whistle_recall") >= 0,
		"ai_ops_whistle_reads_pool": src_ops.find("pool_scenes.get(String(sc)") >= 0,
		"input_map_uses_ai_ops_macro_execute": src_im.find("ai_ops.macro_execute(") >= 0,
		"input_map_uses_ai_ops_op_execute": src_im.find("ai_ops.op_execute(") >= 0,
		"input_map_uses_whistle_recall": src_im.find("ai_ops.whistle_recall(") >= 0,
		"input_map_key_g_to_whistle": src_im.find("KEY_G") >= 0 and src_im.find("_whistle()") >= 0,
		"hud_hint_has_whistle": src_hud.find("G 吹哨") >= 0,
		"input_map_legacy_fallback_only_else": src_im.count("partner.apply_wheel_choice(") == 1 and src_im.count("partner.apply_point_command(") == 1,
	}
	check(pool_sent_total > 0 and pool_hits.is_empty(), "气泡文案不写死在代码里：池内 %d 条句子在 ai_ops.gd / input_map.gd / hud.gd 中出现 %d 条（whistle 场景 %d 条也只从 pool_sentences.json 取）" % [pool_sent_total, pool_hits.size(), (ai_ops.pool_scenes.get("whistle", []) as Array).size()])
	check(bool(static_ev["ai_ops_has_whistle_recall"]) and bool(static_ev["ai_ops_whistle_reads_pool"]) and bool(static_ev["input_map_uses_ai_ops_macro_execute"]) and bool(static_ev["input_map_uses_ai_ops_op_execute"]) and bool(static_ev["input_map_uses_whistle_recall"]) and bool(static_ev["input_map_key_g_to_whistle"]), "三通路在 input_map.gd 里都走 ai_ops（macro_execute / op_execute / whistle_recall），KEY_G → _whistle()；whistle_recall 从 pool_scenes 取句")
	check(bool(static_ev["hud_hint_has_whistle"]), "HUD 键位提示含「G 吹哨」（KEY_HINTS）")
	check(bool(static_ev["input_map_legacy_fallback_only_else"]) and src_im.count("if ai_ops != null:") >= 3, "input_map.gd 的 partner 旧入口（apply_wheel_choice / apply_point_command）只保留在 ai_ops 未接线的 else 回退分支各 1 处")

	# ============================================================ B. 单次通道验证
	print("")
	print("================ B. 单次通道验证（真按键 G / 中断 + 旧 pending 作废 / 气泡取池 / 池兼容）================")
	await _reset_all()
	# ---- B1 真按键 G（runner 无作业 → 也响应）
	single = {}
	player.pos = Vector2(640.0, 400.0)
	partner.pos = Vector2(900.0, 430.0)
	partner.set_macro("M_HOLD")
	await _frames(2)
	var gw0: Dictionary = gw.stats_snapshot()
	var cmd_n0: int = cmd_log.size()
	var ops_seq0: int = ai_ops._seq
	var dl0: int = runner.direct_log.size()
	var jr0: int = runner.job_records.size()
	var pdir0: Vector2 = (player.pos - partner.pos).normalized()
	var tb1 := Time.get_ticks_msec()
	key_tap(KEY_G)
	var fv1 := await _poll_visible(tb1, func() -> bool: return partner.bubble_is_override() and partner.bubble_source.begins_with("whistle:"), 600)
	var cmd1: Dictionary = input_layer.last_command
	var out1: Dictionary = ai_ops.last_result.duplicate(true)
	var dl1: Dictionary = (runner.direct_log[runner.direct_log.size() - 1] as Dictionary) if runner.direct_log.size() > dl0 else {}
	var dot1: float = partner.facing.dot(pdir0)
	var b_txt1: String = partner.bubble_text
	var b_src1: String = partner.bubble_source
	var sc1: String = String(out1.get("bubble_scene", ""))
	var in_pool1: bool = ai_ops.pool_scenes.has(sc1) and ((ai_ops.pool_scenes[sc1] as Array) as Array).has(b_txt1)
	var gw1: Dictionary = gw.stats_snapshot()
	single["B1_key_g_idle"] = {"cmd": cmd1.duplicate(true), "ai_ops_last": out1, "direct_log_last": dl1.duplicate(true), "first_visible_ms": fv1, "facing_dot": snappedf(dot1, 0.0001), "bubble_text": b_txt1, "bubble_source": b_src1, "bubble_scene": sc1, "in_pool": in_pool1, "cmd_delta": cmd_log.size() - cmd_n0, "ops_seq_delta": ai_ops._seq - ops_seq0, "gw_delta": {"accepted": int(gw1.get("accepted", 0)) - int(gw0.get("accepted", 0)), "execute": int(gw1.get("execute", 0)) - int(gw0.get("execute", 0)), "model_call_rows": int(gw1.get("model_call_rows", 0)) - int(gw0.get("model_call_rows", 0))}}
	check(cmd_log.size() - cmd_n0 == 1 and String(cmd1.get("kind", "")) == "whistle" and String(cmd1.get("via", "")) == "key_G" and bool(cmd1.get("ok", false)) and String(cmd1.get("macro", "")) == "M_FOLLOW", "真按键 G → command_executed：kind=whistle via=key_G macro=M_FOLLOW ok=true")
	check(ai_ops._seq - ops_seq0 == 1 and String(out1.get("op", "")) == "whistle" and String(out1.get("src", "")) == "rule" and bool(out1.get("ok", false)), "G → ai_ops.whistle_recall：op=whistle src=rule ok=true（ops_log +1）")
	check(fv1 >= 0 and fv1 <= VIS_LIMIT_MS and partner.bubble_source.begins_with("whistle:") and in_pool1, "G 后 %d ms 内可见气泡「%s」（source=%s，取自 pool_sentences.json scene=%s ∈ 池）" % [fv1, b_txt1, b_src1, sc1])
	check(dot1 >= 0.98, "G 后搭子转向玩家：facing 点积 = %.4f ≥ 0.98" % dot1)
	check(not dl1.is_empty() and String(dl1.get("op", "")) == "execute_direct" and String(dl1.get("intent", "")) == "M_FOLLOW" and String(dl1.get("src", "")) == "rule" and String(dl1.get("where", "")) == "whistle_soft" and not bool(dl1.get("interrupted", true)), "G → MacroRunner.execute_direct(M_FOLLOW, src=rule, where=whistle_soft)[WP9.5 软召回]，无作业时 interrupted=false")
	check(partner.get_macro() == "M_FOLLOW" and runner.active_job_intent() == "M_FOLLOW" and partner.is_follow_tight(), "G 后：搭子宏 = M_FOLLOW，runner 活动作业 = M_FOLLOW（无任务时也响应）+ 置 tight 跟随（跟随带收紧 2.5 m，WP9.5）")
	var t_lim1 := tb1 + 10000
	var dist1 := 9999.0
	while Time.get_ticks_msec() < t_lim1:
		dist1 = partner.pos.distance_to(player.pos)
		if dist1 <= FOLLOW_LIMIT_PX:
			break
		await process_frame
	single["B1_key_g_idle"]["dist_end_px"] = snappedf(dist1, 0.01)
	single["B1_key_g_idle"]["elapsed_ms"] = Time.get_ticks_msec() - tb1
	check(dist1 <= FOLLOW_LIMIT_PX and Time.get_ticks_msec() - tb1 <= 10000, "G 终态到位：%d ms 内距玩家 %.1f px（%.2f m）≤ 2.5+0.5 m" % [Time.get_ticks_msec() - tb1, dist1, dist1 / PPM])
	check(int(gw1.get("model_call_rows", 0)) == int(gw0.get("model_call_rows", 0)) and int(gw1.get("accepted", 0)) == int(gw0.get("accepted", 0)) and int(gw1.get("execute", 0)) == int(gw0.get("execute", 0)), "G 通路 0 Token / 不过网关：gateway model_call_rows/accepted/execute 计数均不变")

	# ---- B2 真按键 G（采集中 + 旧 pending）→ WP9.5 软召回口径：busy 合法拒绝（不改宏 / 不打断 / 不动 pending / 原因句）
	print("-- B2 真按键 G（M_GATHER 在跑 + 旧 pending 1 条）→ 软召回 busy 拒（GLM 58 ①；旧「打断+作废」口径已被取代，硬判据见 s0_partner_behavior_test）")
	await _reset_all()
	player.pos = Vector2(640.0, 400.0)
	partner.pos = Vector2(600.0, 430.0)
	_spawn_obj("wp7_b_tree", "resource", "tree", Vector2(700.0, 445.0), 3, 0.0)
	await _frames(1)
	var gstart: Dictionary = ai_ops.macro_execute("M_GATHER", {"target": "wp7_b_tree", "src": "rule", "where": "wp7_b_setup"})
	await _frames(2)
	var jr_b2: int = runner.job_records.size()
	var dl_b2: int = runner.direct_log.size()
	var sup_b2: int = runner.superseded_log.size()
	var job_b2: Dictionary = runner.active_job().duplicate(true)
	var gw_b2: Dictionary = gw.stats_snapshot()
	# 造 1 条旧 pending（模型宏包，等 runner 取：此处人为入队，模拟「旧 pending 未执行」）
	gw.pending.append({"packet": {"v": 1, "intent": "M_ATTACK", "actions": [{"verb": "move_to", "target": "threat_01", "arg": {}}], "line": "", "mood": "calm", "ttl_ms": 3000}, "meta": {"src": "macro", "where": "wp7_b_mock_pending"}, "accepted_ms": Time.get_ticks_msec(), "seq": 9001, "fixes": {}})
	var pend_before: int = gw.pending.size()
	var tb2 := Time.get_ticks_msec()
	key_tap(KEY_G)
	await _frames(1)
	var out2: Dictionary = ai_ops.last_result.duplicate(true)
	var cmd2: Dictionary = input_layer.last_command.duplicate(true)
	var ope2: Dictionary = (ai_ops.ops_log[ai_ops.ops_log.size() - 1] as Dictionary) if ai_ops.ops_log.size() > 0 else {}
	var ex2: Dictionary = (out2.get("extra", {}) as Dictionary).duplicate(true)
	var dl2: Dictionary = (runner.direct_log[runner.direct_log.size() - 1] as Dictionary) if runner.direct_log.size() > dl_b2 else {}
	var rec2: Dictionary = (runner.job_records[jr_b2] as Dictionary) if runner.job_records.size() > jr_b2 else {}
	var tr2: Array = rec2.get("trace", []) as Array
	var has_preempt_trace := false
	for e in tr2:
		if String((e as Dictionary).get("kind", "")) == "preempt" and String((e as Dictionary).get("evt", "")) == "whistle":
			has_preempt_trace = true
	var sup_hit := false
	for s in runner.superseded_log:
		if String((s as Dictionary).get("where", "")) == "direct_pending:whistle":
			sup_hit = true
	var pend_row_hit := false
	for r in _action_rows():
		if String((r as Dictionary).get("target", "")) == "M_ATTACK" and String((r as Dictionary).get("result", "")) == "interrupt":
			pend_row_hit = true
	var busy_txt: String = String(ai_ops._whistle_reject_texts.get("busy", ""))
	var gw_b2_after: Dictionary = gw.stats_snapshot()
	single["B2_key_g_busy_reject"] = {"pre_job": String(gstart.get("macro", "")), "active_before": "M_GATHER", "pending_before": pend_before, "pending_after": gw.pending.size(), "result": String(out2.get("result", "")), "reason": String(out2.get("reason", "")), "reason_text_cfg": busy_txt, "bubble_text": partner.bubble_text, "bubble_source": partner.bubble_source, "cmd": cmd2, "ops_last": {"op": String(ope2.get("op", "")), "result": String(ope2.get("result", "")), "reason": String(ope2.get("reason", "")), "reason_text": String(ope2.get("reason_text", ""))}, "direct_log_delta": runner.direct_log.size() - dl_b2, "job_records_delta": runner.job_records.size() - jr_b2, "job_seq_same": int(runner.active_job().get("seq", -1)) == int(job_b2.get("seq", -2)), "active_after": runner.active_job_intent(), "macro_after": partner.get_macro(), "preempt_trace": has_preempt_trace, "superseded_pending_logged": sup_hit, "pending_interrupt_row": pend_row_hit, "elapsed_ms": Time.get_ticks_msec() - tb2}
	check(String(gstart.get("macro", "")) == "M_GATHER" and (not bool(out2.get("ok", true))) and String(out2.get("result", "")) == "reject" and String(out2.get("reason", "")) == "busy", "G busy 软召回：M_GATHER 在跑（active_job_intent 非空）→ 拒 busy（result=reject，ok=false）")
	check(dl2.is_empty() and runner.direct_log.size() == dl_b2 and runner.job_records.size() == jr_b2 and int(runner.active_job().get("seq", -1)) == int(job_b2.get("seq", -2)) and runner.active_job_intent() == "M_GATHER" and partner.get_macro() == "M_GATHER", "busy 拒绝不打断：0 execute_direct（direct_log Δ0）/ 无新作业收尾记录（job_records Δ0）/ 作业 seq 不变 / 宏仍 M_GATHER")
	check(pend_before == 1 and gw.pending.size() == 1 and int(gw.pending[0].get("seq", 0)) == 9001 and not sup_hit and not pend_row_hit and not has_preempt_trace and runner.superseded_log.size() == sup_b2, "busy 拒绝不动 pending：旧 pending 仍 1 条（seq=9001 原样）；无 superseded_log / 无 preempt trace / 无 pending interrupt 行")
	check(partner.bubble_text == busy_txt and busy_txt != "" and partner.bubble_source == "whistle_reject:busy" and String(out2.get("reason_text", "")) == busy_txt, "拒绝气泡 = 原因文本「%s」（source=whistle_reject:busy，禁无原因拒绝）" % busy_txt)
	check(String(cmd2.get("kind", "")) == "whistle" and String(cmd2.get("via", "")) == "key_G" and not bool(cmd2.get("ok", true)) and String(cmd2.get("result", "")) == "reject" and String(cmd2.get("reason", "")) == "busy" and String(cmd2.get("reason_text", "")) == busy_txt and String(cmd2.get("text", "")).find(busy_txt) >= 0, "last_command 记拒绝：kind=whistle via=key_G ok=false result=reject reason=busy reason_text=原因句，text 含原因句")
	check(String(ope2.get("op", "")) == "whistle" and String(ope2.get("src", "")) == "rule" and String(ope2.get("result", "")) == "reject" and String(ope2.get("reason", "")) == "busy" and String(ope2.get("reason_text", "")) == busy_txt and int(gw_b2_after.get("model_call_rows", 0)) == int(gw_b2.get("model_call_rows", 0)) and int(gw_b2_after.get("accepted", 0)) == int(gw_b2.get("accepted", 0)), "ops_log 记 result=reject + reason=busy + reason_text（ops_log 末条）；0 Token / 不过网关（gateway model_call_rows/accepted 不变）")
	single["B2_key_g_busy_reject"]["gw_delta"] = {"accepted": int(gw_b2_after.get("accepted", 0)) - int(gw_b2.get("accepted", 0)), "model_call_rows": int(gw_b2_after.get("model_call_rows", 0)) - int(gw_b2.get("model_call_rows", 0))}

	# ---- B3 气泡取池：whistle 场景存在时优先；无 whistle 则 recall；再退 idle（内存注入，不改 GLM 文件）
	await _reset_all()
	var pool_backup: Dictionary = ai_ops.pool_scenes.duplicate(true)
	var real_has_whistle: bool = pool_backup.has("whistle") and (pool_backup["whistle"] as Array).size() > 0
	ai_ops.reset_whistle_state()   # WP9.5：直调 whistle_recall 前清 5 s 合并窗（否则第 2 次起 merged）
	var out3_real: Dictionary = ai_ops.whistle_recall({"via": "wp7_b3"})
	var b3_real_ok: bool = String(out3_real.get("bubble_scene", "")) == ("whistle" if real_has_whistle else "idle") and (pool_backup[String(out3_real.get("bubble_scene", ""))] as Array).has(String(out3_real.get("bubble_text", ""))) and partner.bubble_source == "whistle:" + String(out3_real.get("bubble_scene", ""))
	ai_ops.macro_execute("M_HOLD", {"src": "rule", "where": "wp7_b3"})
	# 场景 A：池无 whistle、有 recall → 取 recall
	var scenes_a: Dictionary = pool_backup.duplicate(true)
	scenes_a.erase("whistle")
	var sent_recall := "听见了，马上靠过来！"
	scenes_a["recall"] = [sent_recall]
	ai_ops.pool_scenes = scenes_a
	ai_ops.reset_whistle_state()
	var out3a: Dictionary = ai_ops.whistle_recall({"via": "wp7_b3"})
	var b3a_ok: bool = String(out3a.get("bubble_scene", "")) == "recall" and String(out3a.get("bubble_text", "")) == sent_recall and partner.bubble_text == sent_recall and partner.bubble_source == "whistle:recall"
	ai_ops.macro_execute("M_HOLD", {"src": "rule", "where": "wp7_b3"})
	# 场景 B：池里 whistle/recall 都没有 → 走现有 idle 兜底
	var scenes_b: Dictionary = pool_backup.duplicate(true)
	scenes_b.erase("whistle")
	scenes_b.erase("recall")
	ai_ops.pool_scenes = scenes_b
	ai_ops.reset_whistle_state()
	var out3b: Dictionary = ai_ops.whistle_recall({"via": "wp7_b3"})
	var b3b_ok: bool = String(out3b.get("bubble_scene", "")) == "idle" and (pool_backup["idle"] as Array).has(String(out3b.get("bubble_text", ""))) and partner.bubble_source == "whistle:idle"
	# 场景 C：whistle/recall/idle 全无 → 拒绝（不硬编码、不乱说）
	var scenes_c: Dictionary = scenes_b.duplicate(true)
	scenes_c.erase("idle")
	ai_ops.pool_scenes = scenes_c
	ai_ops.reset_whistle_state()
	var out3c: Dictionary = ai_ops.whistle_recall({"via": "wp7_b3"})
	var b3c_ok: bool = (not bool(out3c.get("ok", true))) and String(out3c.get("reason", "")) == "R_ENUM_POOL_SCENE"
	ai_ops.pool_scenes = pool_backup
	single["B3_pool_scene_priority"] = {"real_pool_has_whistle": real_has_whistle, "real": {"scene": String(out3_real.get("bubble_scene", "")), "text": String(out3_real.get("bubble_text", "")), "ok": b3_real_ok}, "with_recall_only": {"scene": String(out3a.get("bubble_scene", "")), "text": String(out3a.get("bubble_text", "")), "ok": b3a_ok}, "fallback_idle": {"scene": String(out3b.get("bubble_scene", "")), "text": String(out3b.get("bubble_text", "")), "ok": b3b_ok}, "all_missing_reject": {"ok": bool(out3c.get("ok", true)), "reason": String(out3c.get("reason", "")), "ok_flag": b3c_ok}, "pool_restored": ai_ops.pool_scenes.keys().size() == pool_backup.keys().size()}
	check(b3_real_ok, "现池（GLM 已有 whistle 场景=%s）→ 吹哨取 scene=%s「%s」（source=whistle:%s）" % [str(real_has_whistle), String(out3_real.get("bubble_scene", "")), String(out3_real.get("bubble_text", "")), String(out3_real.get("bubble_scene", ""))])
	check(b3a_ok, "无 whistle 有 recall → 取 recall（「%s」，source=whistle:recall）" % sent_recall)
	check(b3b_ok, "whistle/recall 都无 → 走池里现有 idle 兜底（「%s」，source=whistle:idle）" % String(out3b.get("bubble_text", "")))
	check(b3c_ok, "whistle/recall/idle 全无 → 拒绝 R_ENUM_POOL_SCENE（不硬编码气泡）；恢复后 pool_scenes %d 场景" % ai_ops.pool_scenes.keys().size())
	await _reset_all()

	# ---- B4 池校验兼容 ≥8 场景（临时配置副本：加 whistle 通过；删必需 idle 仍报错）
	var cfgsrc: String = tables.config_dir
	var _sha_before_pool: String = FileAccess.get_file_as_string(cfgsrc.path_join("pool_sentences.json")).sha256_text()
	var tmp_parent := OS.get_user_data_dir().path_join("wp7_pool_tmp")
	var tmp_ok_dir := tmp_parent.path_join("with_whistle")
	var tmp_bad_dir := tmp_parent.path_join("no_idle")
	# FallbackPool.configure(project_dir) 内部读 <project_dir>/config/*，故副本结构 = tmp/config/<GLM 表>
	var copy_ok := _copy_dir(cfgsrc, tmp_ok_dir.path_join("config")) and _copy_dir(cfgsrc, tmp_bad_dir.path_join("config"))
	var b4 := {"copy_ok": copy_ok, "config_src": cfgsrc, "with_whistle": {}, "no_idle": {}}
	if copy_ok:
		var pool_f_ok := tmp_ok_dir.path_join("config").path_join("pool_sentences.json")
		var pv: Variant = JSON.parse_string(FileAccess.get_file_as_string(pool_f_ok))
		if typeof(pv) == TYPE_DICTIONARY:
			var pvd: Dictionary = pv
			(pvd["scenes"] as Dictionary)["whistle"] = ["来了！我这就回来！"]
			_write_json(pool_f_ok, pvd)
		var pool2 := FallbackPool.new()
		var cfg2: bool = pool2.configure(null, partner, player, world, lw, tmp_ok_dir)
		b4["with_whistle"] = {"configure_ok": cfg2, "parse_errors": pool2.parse_errors.duplicate(), "scene_count": int(pool2.validation.get("scene_count", -1)), "required_scene_count": int(pool2.validation.get("required_scene_count", -1)), "total_sentences": int(pool2.validation.get("total_sentences", -1)), "extra_scenes": (pool2.validation.get("extra_scenes", {}) as Dictionary).duplicate(true)}
		pool2.free()
		var pool_f_bad := tmp_bad_dir.path_join("config").path_join("pool_sentences.json")
		var pvbad: Variant = JSON.parse_string(FileAccess.get_file_as_string(pool_f_bad))
		if typeof(pvbad) == TYPE_DICTIONARY:
			var pvbd: Dictionary = pvbad
			(pvbd["scenes"] as Dictionary).erase("idle")
			_write_json(pool_f_bad, pvbd)
		var pool3 := FallbackPool.new()
		var cfg3: bool = pool3.configure(null, partner, player, world, lw, tmp_bad_dir)
		b4["no_idle"] = {"configure_ok": cfg3, "parse_errors": pool3.parse_errors.duplicate()}
		pool3.free()
		# 只清理临时副本目录；GLM 原表目录（cfgsrc）全程只读未写
		b4["glm_pool_untouched"] = FileAccess.get_file_as_string(cfgsrc.path_join("pool_sentences.json")).sha256_text() == _sha_before_pool
		_rm_dir(tmp_ok_dir.path_join("config"))
		_rm_dir(tmp_ok_dir)
		_rm_dir(tmp_bad_dir.path_join("config"))
		_rm_dir(tmp_bad_dir)
		DirAccess.remove_absolute(tmp_parent)
	check(bool(b4.get("glm_pool_untouched", false)), "GLM 原表目录全程只读（pool_sentences.json sha256 未变；B4 只在临时副本上改）")
	var wok: bool = bool(b4.get("with_whistle", {}).get("configure_ok", false)) and (b4.get("with_whistle", {}).get("parse_errors", []) as Array).is_empty() and int(b4.get("with_whistle", {}).get("scene_count", 0)) == 9 and int(b4.get("with_whistle", {}).get("required_scene_count", 0)) == 8 and int(b4.get("with_whistle", {}).get("total_sentences", 0)) == 64 and bool((b4.get("with_whistle", {}).get("extra_scenes", {}) as Dictionary).get("whistle", {}).get("ok", false))
	check(wok, "临时副本加 whistle 场景：FallbackPool 校验通过（scene_count=9、required=8、total 仍 64、extra_scenes.whistle.ok=true）→ GLM 后补场景不挂")
	check(bool(b4.get("copy_ok", false)) and not bool(b4.get("no_idle", {}).get("configure_ok", true)) and (b4.get("no_idle", {}).get("parse_errors", []) as Array).size() > 0, "必需 8 场景仍硬校验：删掉 idle → 校验失败并报错（%s）" % str(b4.get("no_idle", {}).get("parse_errors", [])))
	single["B4_pool_extra_scene"] = b4

	# ============================================================ C. 三通路各 20 次采样
	print("")
	print("================ C. 三通路采样（各 20 次，随机位置，前置状态 ≥3）================")
	var rng := RandomNumberGenerator.new()
	rng.seed = RNG_SEED
	var gw_before: Dictionary = gw.stats_snapshot()
	var records_w: Array = []
	var records_p: Array = []
	var records_h: Array = []
	for i in N_SAMPLES:
		var rw: Dictionary = await _sample_wheel(i + 1, i, rng)
		records_w.append(rw)
		_print_sample(rw)
	for i in N_SAMPLES:
		var rp: Dictionary = await _sample_point(N_SAMPLES + i + 1, i, rng)
		records_p.append(rp)
		_print_sample(rp)
	for i in N_SAMPLES:
		var rh: Dictionary = await _sample_whistle(2 * N_SAMPLES + i + 1, i, rng)
		records_h.append(rh)
		_print_sample(rh)
	await _reset_all()
	var gw_after: Dictionary = gw.stats_snapshot()

	# ============================================================ 收尾：到位率 + 日志/网关核对 + 证据导出
	print("")
	print("================ 收尾：到位率断言 + 日志/网关核对 + 证据导出 ================")
	var w_ok := _count_arrived(records_w)
	var p_ok := _count_arrived(records_p)
	var h_ok := _count_arrived(records_h)
	var tot_ok := w_ok + p_ok + h_ok
	check(w_ok >= MIN_ARRIVED, "轮盘 Q：到位率 %d/20（≥16/20）" % w_ok)
	check(p_ok >= MIN_ARRIVED, "指向 F：到位率 %d/20（≥16/20）" % p_ok)
	check(h_ok >= MIN_ARRIVED, "吹哨 G（WP9.5 软召回冒烟口径：following/holding→接受到位；gathering/returning→busy 拒；combat→crisis 拒）：到位率 %d/20（≥16/20；原 20/20 硬判据被 GLM 58 取代，移 s0_partner_behavior_test）" % h_ok)
	check(tot_ok >= MIN_ARRIVED * 3, "三条通路合计到位率：%d/60（≥48/60，实取 %.1f%%）" % [tot_ok, float(tot_ok) / 60.0 * 100.0])
	var w_states := _states_of(records_w)
	var p_states := _states_of(records_p)
	var h_states := _states_of(records_h)
	check(w_states.size() >= 3 and p_states.size() >= 3 and h_states.size() >= 3, "各通路前置状态覆盖 ≥3 种：轮盘 %s ｜ 指向 %s ｜ 吹哨 %s" % [str(w_states.keys()), str(p_states.keys()), str(h_states.keys())])
	check(_all_vis_ok(records_w) and _all_vis_ok(records_p) and _all_vis_ok(records_h), "全部 60 条 first_visible_ms ≤ %d ms（首帧可见反应）" % VIS_LIMIT_MS)
	var all_recs: Array = []
	all_recs.append_array(records_w)
	all_recs.append_array(records_p)
	all_recs.append_array(records_h)
	var fields_ok := true
	for r in all_recs:
		for k in ["seq", "path", "input", "pre_state", "t0_ms", "first_visible_ms", "arrived", "t_end_ms", "fail_reason"]:
			if not (r as Dictionary).has(k):
				fields_ok = false
	check(fields_ok, "60 条采样记录 9 字段齐全（seq, path, input, pre_state, t0_ms, first_visible_ms, arrived, t_end_ms, fail_reason）")

	# 日志核对
	var new_rows := _rows()
	var keys_bad := 0
	var tok_bad := 0
	var src_counts: Dictionary = {}
	var rule_rows := 0
	for rr in new_rows:
		var d: Dictionary = rr
		for k in ROW_KEYS:
			if not d.has(k):
				keys_bad += 1
		var ti := int(d.get("tok_in", -1))
		var to := int(d.get("tok_out", -1))
		if ti != 0 or to != 0:
			tok_bad += 1
		if String(d.get("evt", "")) == "action":
			var s := String(d.get("src", ""))
			src_counts[s] = int(src_counts.get(s, 0)) + 1
			if s == "rule":
				rule_rows += 1
	var act_total := _action_rows().size()
	check(keys_bad == 0, "framework_log 本轮新增 %d 行，11 字段全部合法（缺字段 %d）" % [new_rows.size(), keys_bad])
	check(tok_bad == 0, "framework_log 本轮新增行 tok_in=tok_out=0 违例 %d（0 Token）" % tok_bad)
	check(rule_rows >= 60 and int(src_counts.get("macro", 0)) <= 1 and new_rows.size() > 0, "evt=action src=rule 共 %d 条（≥60，三通路 60 次采样每次至少 1 条直连规则行；WP9.5 吹哨拒绝也记 src=rule 行）；src 分布 = %s（macro≤1：WP9.5 软召回后 B2 不再作废旧 pending，实测应为 0）" % [rule_rows, str(src_counts)])
	var model_call_rows := 0
	for rr in new_rows:
		if String((rr as Dictionary).get("evt", "")) == "model_call":
			model_call_rows += 1
	var gw_delta := {"accepted": int(gw_after.get("accepted", 0)) - int(gw_before.get("accepted", 0)), "execute": int(gw_after.get("execute", 0)) - int(gw_before.get("execute", 0)), "model_call_rows": int(gw_after.get("model_call_rows", 0)) - int(gw_before.get("model_call_rows", 0)), "rejected": int(gw_after.get("rejected", 0)) - int(gw_before.get("rejected", 0)), "timeout": int(gw_after.get("timeout", 0)) - int(gw_before.get("timeout", 0))}
	check(model_call_rows == 0 and int(gw_delta["accepted"]) == 0 and int(gw_delta["execute"]) == 0 and int(gw_delta["model_call_rows"]) == 0 and int(gw_after.get("pending", 0)) == 0, "三通路采样期间 0 Token / 不过网关 / 不进模型：model_call 行 0 条，gateway Δaccepted=0 Δexecute=0 Δmodel_call_rows=0，pending=0")

	# 导出证据
	var act_out: Array = []
	for rr in new_rows:
		if String((rr as Dictionary).get("evt", "")) == "action":
			act_out.append(JSON.stringify(rr))
	var f1o := FileAccess.open(ev_dir.path_join("wp7_framework_log_action_rows.jsonl"), FileAccess.WRITE)
	if f1o != null:
		f1o.store_string("\n".join(act_out) + "\n")
		f1o.close()
	var jr_brief: Array = []
	for rec in runner.job_records:
		var rb := _rec_brief(rec)
		rb["trace_kinds"] = _trace_kinds((rec as Dictionary).get("trace", []) as Array)
		jr_brief.append(rb)
	_write_json(ev_dir.path_join("wp7_traces.json"), {
		"rng_seed": rng_seed_used,
		"direct_log": runner.direct_log.duplicate(true),
		"superseded_log": runner.superseded_log.duplicate(true),
		"compensation_log": runner.compensation_log.duplicate(true),
		"job_records": jr_brief,
		"job_records_full": runner.job_records.duplicate(true),
		"ops_log": ai_ops.ops_log.duplicate(true),
		"ops_log_len": ai_ops.ops_log.size(),
		"ops_seq": ai_ops._seq,
		"cmd_log": cmd_log.duplicate(true),
		"bubble_log_tail": partner.bubble_log.slice(maxi(0, partner.bubble_log.size() - 80)),
		"preempt_log": runner.preempt_log.duplicate(true),
	})
	var summary := {
		"pass": passes, "fail": fails.size(), "fails": fails,
		"threshold": {"per_channel_min": MIN_ARRIVED, "n_per_channel": N_SAMPLES, "vis_limit_ms": VIS_LIMIT_MS, "follow_limit_m": 3.0, "return_limit_m": 0.95, "ground_limit_m": 0.5, "chase_limit_m": 8.0},
		"rng_seed": rng_seed_used,
		"channels": {
			"wheel": {"path": "轮盘 Q", "n": records_w.size(), "arrived": w_ok, "rate": snappedf(float(w_ok) / float(maxi(1, records_w.size())), 0.0001), "pre_states": w_states, "samples": records_w},
			"point": {"path": "指向 F", "n": records_p.size(), "arrived": p_ok, "rate": snappedf(float(p_ok) / float(maxi(1, records_p.size())), 0.0001), "pre_states": p_states, "samples": records_p},
			"whistle": {"path": "吹哨 G", "n": records_h.size(), "arrived": h_ok, "rate": snappedf(float(h_ok) / float(maxi(1, records_h.size())), 0.0001), "pre_states": h_states, "samples": records_h},
		},
		"total": {"n": all_recs.size(), "arrived": tot_ok, "rate": snappedf(float(tot_ok) / float(maxi(1, all_recs.size())), 0.0001)},
		"single_checks": single,
		"static": static_ev,
		"pool": {"validation": fb_pool.validation.duplicate(true), "parse_errors": fb_pool.parse_errors.duplicate(), "scenes": fb_pool.scenes.keys()},
		"log": {"rows_new": new_rows.size(), "action_rows": act_total, "rule_rows": rule_rows, "src_counts": src_counts, "keys_bad": keys_bad, "tok_bad": tok_bad, "model_call_rows": model_call_rows},
		"gateway": {"before": gw_before, "after": gw_after, "delta_sampling": gw_delta},
		"runner": {"executed_total": runner.executed_total, "job_records": runner.job_records.size(), "direct_log": runner.direct_log.size(), "superseded_log": runner.superseded_log.size(), "compensation_log": runner.compensation_log.size()},
		"final_state": {"player_pos": [snappedf(player.pos.x, 0.1), snappedf(player.pos.y, 0.1)], "partner_pos": [snappedf(partner.pos.x, 0.1), snappedf(partner.pos.y, 0.1)], "partner_macro": partner.get_macro(), "runner_active": runner.active_job_intent(), "runner_idle": runner.is_idle(), "world_objects": world.object_count(), "bag": world.bag.duplicate(true)},
	}
	_write_json(ev_dir.path_join("wp7_summary.json"), summary)
	print("== WP7 DIRECT TEST: %s（PASS %d / FAIL %d）==" % ["PASS" if fails.is_empty() else "FAIL", passes, fails.size()])
	if not fails.is_empty():
		for f in fails:
			print("   FAILED: " + f)
	quit(0 if fails.is_empty() else 1)

func _trace_kinds(tr: Array) -> Array:
	var out: Array = []
	for e in tr:
		out.append(String((e as Dictionary).get("kind", "")))
	return out

func _count_arrived(recs: Array) -> int:
	var n := 0
	for r in recs:
		if bool((r as Dictionary).get("arrived", false)):
			n += 1
	return n

func _states_of(recs: Array) -> Dictionary:
	var d: Dictionary = {}
	for r in recs:
		var s := String((r as Dictionary).get("pre_state", ""))
		d[s] = int(d.get(s, 0)) + 1
	return d

func _all_vis_ok(recs: Array) -> bool:
	for r in recs:
		var fv := int((r as Dictionary).get("first_visible_ms", -1))
		if fv < 0 or fv > VIS_LIMIT_MS:
			return false
	return true

func _print_sample(r: Dictionary) -> void:
	print("  #%02d [%s] pre=%s ｜ %s ｜ first_visible=%s ms ｜ arrived=%s ｜ t_end=%d ｜ %s" % [int(r.get("seq", 0)), String(r.get("path", "")), String(r.get("pre_state", "")), String(r.get("input", "")), str(r.get("first_visible_ms", -1)), str(r.get("arrived", false)), int(r.get("t_end_ms", 0)), String(r.get("fail_reason", ""))])

# ================================================================== 采样 1：轮盘 Q

func _sample_wheel(seq: int, i: int, rng: RandomNumberGenerator) -> Dictionary:
	var opt_ids: Array = ["return", "follow", "hold"]
	var opt_id: String = String(opt_ids[i % 3])
	var opt_label := {"return": "回营", "follow": "跟随", "hold": "待命"}[opt_id] as String
	var expected_macro: String = {"return": "M_RETURN", "follow": "M_FOLLOW", "hold": "M_HOLD"}[opt_id]
	var hover_pt := Vector2(640.0, 238.0)
	if opt_id == "hold":
		hover_pt = Vector2(770.0, 368.0)
	elif opt_id == "return":
		hover_pt = Vector2(640.0, 498.0)
	await _reset_all()
	var pre_state := ""
	if opt_id == "return":
		pre_state = String(["holding", "gathering", "combat", "returning"][i % 4])
	elif opt_id == "follow":
		pre_state = String(["holding", "gathering", "combat", "following"][i % 4])
	else:
		pre_state = String(["following", "gathering", "combat", "holding"][i % 4])
	var player_pos := _rand_player(rng)
	var partner_pos := Vector2.ZERO
	if opt_id == "return":
		var dmin := 300.0 if pre_state == "returning" else 150.0
		partner_pos = _point_at_dist(rng, HOME, dmin, 620.0, 60.0, 1220.0, 140.0, 600.0)
	elif opt_id == "follow":
		partner_pos = _point_at_dist(rng, player_pos, 200.0, 520.0, 60.0, 1220.0, 140.0, 600.0)
	else:
		partner_pos = Vector2(rng.randf_range(70.0, 1200.0), rng.randf_range(145.0, 600.0))
	player.pos = player_pos
	partner.pos = partner_pos
	player.state = tables.status_init()
	partner.state = tables.status_init()
	var pre := await _setup_prestate(pre_state, rng)
	var cmd_n0: int = cmd_log.size()
	var dlog0: int = runner.direct_log.size()
	var jr0: int = runner.job_records.size()
	var ops_seq0: int = ai_ops._seq
	key_tap(KEY_Q)
	await _frames(1)
	var wheel_opened: bool = input_layer.is_wheel_open() and wheel.is_open
	mouse_move(hover_pt)
	await _frames(1)
	var hov_idx: int = wheel.hover_index
	var t0 := Time.get_ticks_msec()
	mouse_click(hover_pt)
	var dl: Dictionary = (runner.direct_log[runner.direct_log.size() - 1] as Dictionary) if runner.direct_log.size() > dlog0 else {}
	var ops_entry: Dictionary = (ai_ops.ops_log[ai_ops.ops_log.size() - 1] as Dictionary) if ai_ops.ops_log.size() > 0 else {}
	var fv := await _poll_visible(t0, func() -> bool: return cmd_log.size() > cmd_n0 and String(input_layer.last_command.get("kind", "")) == "wheel" and String(input_layer.last_command.get("verb", "")) == "macro" and bool(input_layer.last_command.get("ok", false)) and String(input_layer.last_command.get("target", "")) == opt_id, 800)
	var cmd: Dictionary = input_layer.last_command
	var vis_ok := fv >= 0 and fv <= VIS_LIMIT_MS
	var run_ok: bool = (not dl.is_empty()) and String(dl.get("op", "")) == "execute_direct" and String(dl.get("intent", "")) == expected_macro and String(dl.get("src", "")) == "rule" and String(dl.get("where", "")) == "wheel" and bool(dl.get("ok", false)) and String(ops_entry.get("op", "")) == expected_macro and String(ops_entry.get("src", "")) == "rule" and String(ops_entry.get("result", "")) == "ok"
	var term_ok := false
	var extra := {}
	if opt_id == "return":
		# M_RETURN = move_to(home_point) + wait(末步=steady_wait：到位后原地待命，作业不结束 → 判稳态 + 距离)
		var t_lim := t0 + 4600
		var dist := 9999.0
		while Time.get_ticks_msec() < t_lim:
			dist = partner.pos.distance_to(HOME)
			if dist <= HOME_LIMIT_PX and runner.active_job_intent() == "M_RETURN" and bool(runner.active_job().get("steady", false)):
				break
			await process_frame
		var aj: Dictionary = runner.active_job()
		term_ok = dist <= HOME_LIMIT_PX and runner.active_job_intent() == "M_RETURN" and bool(aj.get("steady", false)) and partner.get_macro() == "M_RETURN"
		extra = {"dist_px": snappedf(dist, 0.01), "dist_m": snappedf(dist / PPM, 0.001), "steady": bool(aj.get("steady", false)), "active": runner.active_job_intent()}
	elif opt_id == "follow":
		var t_lim := t0 + 8000
		var dist := 9999.0
		while Time.get_ticks_msec() < t_lim:
			dist = partner.pos.distance_to(player.pos)
			if dist <= FOLLOW_LIMIT_PX and runner.active_job_intent() == "M_FOLLOW":
				term_ok = true
				break
			await process_frame
		term_ok = term_ok and partner.get_macro() == "M_FOLLOW"
		extra = {"dist_px": snappedf(dist, 0.01), "dist_m": snappedf(dist / PPM, 0.001), "active": runner.active_job_intent()}
	else:
		await _frames(1)
		var p_hold: Vector2 = partner.pos
		var hold_macro: String = partner.get_macro()
		await _wait(3000)
		var moved: float = partner.pos.distance_to(p_hold)
		var steady: bool = bool(runner.active_job().get("steady", false))
		term_ok = moved <= 1.0 and hold_macro == "M_HOLD" and partner.get_macro() == "M_HOLD" and runner.active_job_intent() == "M_HOLD" and steady
		extra = {"hold_moved_px": snappedf(moved, 0.001), "hold_macro": hold_macro, "steady": steady, "active": runner.active_job_intent()}
	var t_end := Time.get_ticks_msec()
	var reasons: Array = []
	if not wheel_opened or hov_idx != int({"follow": 0, "hold": 1, "return": 2}[opt_id]):
		reasons.append("轮盘未开/悬停项不对(opened=%s hover_idx=%d)" % [str(wheel_opened), hov_idx])
	if not vis_ok:
		reasons.append("可见反应超时/缺失(first_visible=%d ms)" % fv)
	if not run_ok:
		reasons.append("runner 未收到对应宏(expect=%s dl.intent=%s dl.where=%s)" % [expected_macro, String(dl.get("intent", "")), String(dl.get("where", ""))])
	if not term_ok:
		reasons.append("终态未到位(%s)" % str(extra))
	return {
		"seq": seq, "path": "轮盘", "path_id": "wheel", "input": "按 Q 开轮盘 → 悬停(%d,%d) 左键点选「%s」(%s)" % [int(hover_pt.x), int(hover_pt.y), opt_label, opt_id],
		"pre_state": pre_state, "t0_ms": t0, "first_visible_ms": fv, "arrived": (vis_ok and run_ok and term_ok and wheel_opened),
		"t_end_ms": t_end, "fail_reason": "" if (vis_ok and run_ok and term_ok and wheel_opened) else "；".join(reasons),
		"option": opt_id, "expected_macro": expected_macro, "player_pos": [snappedf(player_pos.x, 0.1), snappedf(player_pos.y, 0.1)], "partner_pos": [snappedf(partner_pos.x, 0.1), snappedf(partner_pos.y, 0.1)],
		"pre_job": String(pre.get("pre_job", "")), "pre_macro": String(pre.get("pre_macro", "")), "pre_busy": bool(pre.get("pre_busy", false)),
		"wheel_opened": wheel_opened, "hover_index": hov_idx, "cmd": cmd.duplicate(true), "direct_entry": dl.duplicate(true), "ops_seq_delta": ai_ops._seq - ops_seq0, "terminal": extra,
	}

# ================================================================== 采样 2：指向 F

func _sample_point(seq: int, i: int, rng: RandomNumberGenerator) -> Dictionary:
	var plan: Array = ["ground", "ground", "ground", "ground", "ground", "ground", "tree", "tree", "tree", "tree", "tree", "grass", "grass", "grass", "rock", "rock", "threat_kill", "threat_kill", "threat_chase", "threat_chase"]
	var kind: String = String(plan[i % plan.size()])
	var pre_state: String = String(["following", "holding", "gathering", "combat", "returning"][i % 5])
	await _reset_all()
	var player_pos := _rand_player(rng)
	var partner_pos := Vector2(rng.randf_range(70.0, 1200.0), rng.randf_range(145.0, 600.0))
	if pre_state == "returning":
		partner_pos = _point_at_dist(rng, HOME, 300.0, 620.0, 60.0, 1220.0, 140.0, 600.0)
	player.pos = player_pos
	partner.pos = partner_pos
	player.state = tables.status_init()
	partner.state = tables.status_init()
	var pre := await _setup_prestate(pre_state, rng)
	# —— 样本目标（在 prestate 之后造，避免 prestate 临时体干扰拾取）
	var tgt_id := ""
	var tgt_pos := Vector2.ZERO
	var click_pt := Vector2.ZERO
	var input_txt := ""
	match kind:
		"ground":
			for tries in 500:
				var p := _point_at_dist(rng, partner.pos, 110.0, 360.0, 110.0, 1170.0, 170.0, 590.0)
				if api.pick_at(p, InputMapLayer.HOVER_TOLERANCE + 6.0, ["resource", "threat", "item"]) == null:
					click_pt = p
					break
			if click_pt == Vector2.ZERO:
				click_pt = Vector2(700.0, 330.0)
			tgt_pos = api.clamp_to_play_area(click_pt)
			input_txt = "鼠标移到地面点(%.0f,%.0f) → 按 F 指向" % [click_pt.x, click_pt.y]
		"tree":
			tgt_id = "wp7_tgt_tree"
			tgt_pos = _point_at_dist(rng, partner.pos, 80.0, 190.0, 70.0, 1210.0, 145.0, 600.0)
			_spawn_obj(tgt_id, "resource", "tree", tgt_pos, 3, 0.0)
			click_pt = tgt_pos
			input_txt = "鼠标悬停临时树 %s(%.0f,%.0f) → 按 F 指向（M_GATHER 砍倒）" % [tgt_id, tgt_pos.x, tgt_pos.y]
		"grass":
			tgt_id = "wp7_tgt_grass"
			tgt_pos = _point_at_dist(rng, partner.pos, 80.0, 190.0, 70.0, 1210.0, 145.0, 600.0)
			_spawn_obj(tgt_id, "resource", "grass", tgt_pos, 2, 0.0)
			click_pt = tgt_pos
			input_txt = "鼠标悬停临时菌丝 %s(%.0f,%.0f) → 按 F 指向（M_GATHER 采完）" % [tgt_id, tgt_pos.x, tgt_pos.y]
		"rock":
			tgt_id = "wp7_tgt_rock"
			tgt_pos = _point_at_dist(rng, partner.pos, 80.0, 190.0, 70.0, 1210.0, 145.0, 600.0)
			_spawn_obj(tgt_id, "resource", "rock", tgt_pos, 3, 0.0)
			click_pt = tgt_pos
			input_txt = "鼠标悬停临时焦岩 %s(%.0f,%.0f) → 按 F 指向（M_GATHER 砍倒）" % [tgt_id, tgt_pos.x, tgt_pos.y]
		"threat_kill":
			tgt_id = "wp7_tgt_threat"
			tgt_pos = _point_at_dist(rng, partner.pos, 100.0, 220.0, 70.0, 1210.0, 145.0, 600.0, player.pos, 90.0)
			_spawn_obj(tgt_id, "threat", "threat", tgt_pos, 0, 60.0)
			click_pt = tgt_pos
			input_txt = "鼠标悬停临时腐犬 %s(距搭子%.0f px) → 按 F 指向（M_ATTACK 击杀）" % [tgt_id, partner.pos.distance_to(tgt_pos)]
		"threat_chase":
			tgt_id = "wp7_tgt_threat"
			tgt_pos = _point_at_dist(rng, partner.pos, 420.0, 620.0, 70.0, 1210.0, 145.0, 600.0, player.pos, 100.0)
			_spawn_obj(tgt_id, "threat", "threat", tgt_pos, 0, 60.0)
			click_pt = tgt_pos
			input_txt = "鼠标悬停远处临时腐犬 %s(距搭子%.0f px > 8 m 上限) → 按 F 指向（M_ATTACK 8 m 停）" % [tgt_id, partner.pos.distance_to(tgt_pos)]
	var cmd_n0: int = cmd_log.size()
	var dlog0: int = runner.direct_log.size()
	var jr0: int = runner.job_records.size()
	var ops_seq0: int = ai_ops._seq
	var pm_a0: int = partner.point_move_arrived
	var pre_macro: String = partner.get_macro()
	mouse_move(click_pt)
	await _frames(2)
	var p0: Vector2 = partner.pos   # 按键瞬间（prestate 作业可能仍在走）的位置基准
	var t0 := Time.get_ticks_msec()
	key_tap(KEY_F)
	var fv := await _poll_visible(t0, func() -> bool: return cmd_log.size() > cmd_n0, 600)
	var cmd: Dictionary = input_layer.last_command
	var direct_entry: Dictionary = (runner.direct_log[runner.direct_log.size() - 1] as Dictionary) if runner.direct_log.size() > dlog0 else {}
	var ops_entry: Dictionary = (ai_ops.ops_log[ai_ops.ops_log.size() - 1] as Dictionary) if ai_ops.ops_log.size() > 0 else {}
	var job_seq: int = int(direct_entry.get("job_seq", -1))
	var to_t: Vector2 = tgt_pos - p0
	var dot := 1.0
	if to_t.length() > 0.5:
		dot = partner.facing.dot(to_t.normalized())
	var facing_ok := dot >= 0.98
	var vis_ok := fv >= 0 and fv <= VIS_LIMIT_MS
	var macro_ok := false
	var term_ok := false
	var extra := {}
	if kind == "ground":
		macro_ok = String(cmd.get("kind", "")) == "point" and bool(cmd.get("ok", false)) and String(cmd.get("verb", "")) == "move_to" and cmd.has("point") and String(ops_entry.get("op", "")) == "move_to" and String(ops_entry.get("src", "")) == "rule" and String(ops_entry.get("result", "")) == "ok" and String(direct_entry.get("op", "")) == "abort_direct"
		var t_lim := t0 + 4300
		while Time.get_ticks_msec() < t_lim:
			if partner.point_move_arrived > pm_a0 or not partner.is_point_moving():
				break
			await process_frame
		var dist := partner.pos.distance_to(tgt_pos)
		term_ok = dist <= GROUND_LIMIT_PX and partner.point_move_arrived > pm_a0 and not partner.is_point_moving()
		extra = {"dist_px": snappedf(dist, 0.01), "dist_m": snappedf(dist / PPM, 0.001), "point_move_arrived_delta": partner.point_move_arrived - pm_a0, "cmd_point": [snappedf((cmd.get("point", Vector2.ZERO) as Vector2).x, 0.1), snappedf((cmd.get("point", Vector2.ZERO) as Vector2).y, 0.1)]}
	elif kind == "threat_chase":
		macro_ok = String(cmd.get("kind", "")) == "point" and bool(cmd.get("ok", false)) and String(cmd.get("macro", "")) == "M_ATTACK" and String(direct_entry.get("op", "")) == "execute_direct" and String(direct_entry.get("intent", "")) == "M_ATTACK" and String(direct_entry.get("src", "")) == "rule" and String(direct_entry.get("where", "")) == "point_f" and bool(direct_entry.get("ok", false))
		var rec := await _wait_job_seq(job_seq, 1500)
		var rb := _rec_brief(rec)
		var displ := partner.pos.distance_to(p0)
		term_ok = job_seq >= 0 and (not rec.is_empty()) and String(rec.get("result", "")) == "interrupt" and String(rec.get("reason", "")) == "COMP_TARGET_GONE" and (rb.get("comp_tags", []) as Array).has("chase_limit_8m_stop_and_wait") and partner.get_macro() == "M_HOLD" and displ <= 2.0 and not _is_depleted(tgt_id)
		extra = {"job_record": rb, "displace_px": snappedf(displ, 0.01), "start_dist_m": snappedf(p0.distance_to(tgt_pos) / PPM, 0.001), "macro_after": partner.get_macro(), "threat_alive": not _is_depleted(tgt_id)}
	else:
		var expect_macro := "M_GATHER" if kind in ["tree", "grass", "rock"] else "M_ATTACK"
		macro_ok = String(cmd.get("kind", "")) == "point" and bool(cmd.get("ok", false)) and String(cmd.get("macro", "")) == expect_macro and String(direct_entry.get("op", "")) == "execute_direct" and String(direct_entry.get("intent", "")) == expect_macro and String(direct_entry.get("src", "")) == "rule" and String(direct_entry.get("where", "")) == "point_f" and bool(direct_entry.get("ok", false)) and String(ops_entry.get("op", "")) == expect_macro and String(ops_entry.get("src", "")) == "rule"
		var rec := await _wait_job_seq(job_seq, 4600)
		var rb := _rec_brief(rec)
		term_ok = job_seq >= 0 and (not rec.is_empty()) and String(rec.get("result", "")) == "ok" and _is_depleted(tgt_id)
		extra = {"job_record": rb, "target_depleted": _is_depleted(tgt_id), "start_dist_px": snappedf(p0.distance_to(tgt_pos), 0.01), "macro_after": partner.get_macro()}
	var t_end := Time.get_ticks_msec()
	var reasons: Array = []
	if not facing_ok:
		reasons.append("facing 点积 %.4f < 0.98" % dot)
	if not vis_ok:
		reasons.append("可见反应超时/缺失(first_visible=%d ms)" % fv)
	if not macro_ok:
		reasons.append("直连宏/动词派发不符(cmd.verb=%s macro=%s direct.op=%s intent=%s ops.op=%s)" % [String(cmd.get("verb", "")), String(cmd.get("macro", "")), String(direct_entry.get("op", "")), String(direct_entry.get("intent", "")), String(ops_entry.get("op", ""))])
	if not term_ok:
		reasons.append("终态未到位(%s)" % str(extra))
	var arrived: bool = facing_ok and vis_ok and macro_ok and term_ok
	return {
		"seq": seq, "path": "指向", "path_id": "point", "input": input_txt, "pre_state": pre_state, "t0_ms": t0, "first_visible_ms": fv,
		"arrived": arrived, "t_end_ms": t_end, "fail_reason": "" if arrived else "；".join(reasons),
		"kind": kind, "target_id": tgt_id, "target_pos": [snappedf(tgt_pos.x, 0.1), snappedf(tgt_pos.y, 0.1)], "player_pos": [snappedf(player_pos.x, 0.1), snappedf(player_pos.y, 0.1)], "partner_pos": [snappedf(partner_pos.x, 0.1), snappedf(partner_pos.y, 0.1)],
		"pre_job": String(pre.get("pre_job", "")), "pre_macro": pre_macro, "pre_busy": bool(pre.get("pre_busy", false)),
		"facing_dot": snappedf(dot, 0.0001), "cmd": cmd.duplicate(true), "direct_entry": direct_entry.duplicate(true), "ops_entry": {"op": String(ops_entry.get("op", "")), "src": String(ops_entry.get("src", "")), "result": String(ops_entry.get("result", "")), "seq": int(ops_entry.get("seq", 0))}, "ops_seq_delta": ai_ops._seq - ops_seq0, "terminal": extra,
	}

# ================================================================== 采样 3：吹哨 G

func _sample_whistle(seq: int, i: int, rng: RandomNumberGenerator) -> Dictionary:
	# WP9.5 软召回口径（GLM 回执 58 ①）：following/holding→接受(whistle_soft+tight+到位)；gathering/returning→busy 拒；combat(M_ATTACK 锁存活威胁)→crisis 拒
	var pre_state: String = String(["following", "gathering", "combat", "holding", "returning"][i % 5])
	await _reset_all()
	var player_pos := _rand_player(rng)
	var partner_pos := _point_at_dist(rng, player_pos, 260.0, 480.0, 60.0, 1220.0, 140.0, 600.0)
	if pre_state == "returning":
		# 离营火 380–460 px（保证 M_RETURN 作业在吹哨时仍在跑），且距玩家 180–480 px（不落入 far >16 m）
		var pick := Vector2.INF
		for _t in 500:
			var cand := _point_at_dist(rng, HOME, 380.0, 460.0, 60.0, 1220.0, 140.0, 600.0)
			var dp := cand.distance_to(player_pos)
			if dp >= 180.0 and dp <= 480.0:
				pick = cand
				break
		if pick != Vector2.INF:
			partner_pos = pick
	player.pos = player_pos
	partner.pos = partner_pos
	player.state = tables.status_init()
	partner.state = tables.status_init()
	var pre := await _setup_prestate(pre_state, rng)
	ai_ops.reset_whistle_state()
	var jr0: int = runner.job_records.size()
	var dlog0: int = runner.direct_log.size()
	var sup0: int = runner.superseded_log.size()
	var cmd_n0: int = cmd_log.size()
	var ops_seq0: int = ai_ops._seq
	var job0: Dictionary = runner.active_job().duplicate(true)
	var pend0: int = gw.pending.size()
	var dist0: float = partner.pos.distance_to(player.pos)
	var pdir0: Vector2 = (player.pos - partner.pos).normalized() if dist0 > 0.5 else Vector2.ZERO
	var expect := "accept"
	if pre_state == "gathering" or pre_state == "returning":
		expect = "busy"
	elif pre_state == "combat":
		expect = "crisis"
	var exp_txt: String = String(ai_ops._whistle_reject_texts.get(expect, "")) if expect != "accept" else ""
	var t0 := Time.get_ticks_msec()
	key_tap(KEY_G)
	var fv := await _poll_visible(t0, func() -> bool: return (partner.bubble_is_override() and partner.bubble_source.begins_with("whistle:")) if expect == "accept" else partner.bubble_source == "whistle_reject:" + expect, 800)
	var cmd: Dictionary = input_layer.last_command
	var dl: Dictionary = (runner.direct_log[runner.direct_log.size() - 1] as Dictionary) if runner.direct_log.size() > dlog0 else {}
	var ope: Dictionary = (ai_ops.ops_log[ai_ops.ops_log.size() - 1] as Dictionary) if ai_ops.ops_log.size() > 0 else {}
	var b_txt: String = partner.bubble_text
	var b_src: String = partner.bubble_source
	var b_scene: String = b_src.split(":")[1] if b_src.find(":") >= 0 else ""
	var dist_end := partner.pos.distance_to(player.pos)
	var t_end := Time.get_ticks_msec()
	var out_reason := String(ope.get("reason", ""))
	var vis_ok := false
	var dot := 1.0
	if pdir0 != Vector2.ZERO:
		dot = partner.facing.dot(pdir0)
	var run_ok := false
	var state_ok := false
	var term_ok := false
	var extra: Dictionary = {"expect": expect}
	if expect == "accept":
		var b_in_pool: bool = ai_ops.pool_scenes.has(b_scene) and (ai_ops.pool_scenes[b_scene] as Array).has(b_txt)
		vis_ok = fv >= 0 and fv <= VIS_LIMIT_MS and b_src == "whistle:" + b_scene and b_in_pool
		run_ok = (not dl.is_empty()) and String(dl.get("op", "")) == "execute_direct" and String(dl.get("intent", "")) == "M_FOLLOW" and String(dl.get("src", "")) == "rule" and String(dl.get("where", "")) == "whistle_soft" and bool(dl.get("ok", false)) and String(ope.get("op", "")) == "whistle" and String(ope.get("src", "")) == "rule" and String(ope.get("result", "")) == "ok" and runner.job_records.size() - jr0 <= 1
		state_ok = partner.get_macro() == "M_FOLLOW" and partner.is_follow_tight() and runner.active_job_intent() == "M_FOLLOW" and gw.pending.size() == pend0 and String(cmd.get("kind", "")) == "whistle" and String(cmd.get("via", "")) == "key_G" and bool(cmd.get("ok", false)) and String(cmd.get("result", "")) == "ok" and cmd_log.size() > cmd_n0
		var t_lim := t0 + 10000
		while Time.get_ticks_msec() < t_lim:
			dist_end = partner.pos.distance_to(player.pos)
			if dist_end <= FOLLOW_LIMIT_PX and partner.get_macro() == "M_FOLLOW" and runner.active_job_intent() == "M_FOLLOW":
				term_ok = true
				break
			await process_frame
		t_end = Time.get_ticks_msec()
		if t_end - t0 > 10000:
			term_ok = false
		extra["direct_where"] = String(dl.get("where", ""))
		extra["bubble_scene"] = b_scene
		extra["tight"] = partner.is_follow_tight()
		extra["decision_ms"] = int(ope.get("ms", -1))
	else:
		vis_ok = fv >= 0 and fv <= VIS_LIMIT_MS and b_src == "whistle_reject:" + expect and b_txt == exp_txt and exp_txt != ""
		run_ok = dl.is_empty() and runner.direct_log.size() == dlog0 and String(ope.get("op", "")) == "whistle" and String(ope.get("src", "")) == "rule" and String(ope.get("result", "")) == "reject" and String(ope.get("reason", "")) == expect and String(ope.get("reason_text", "")) == exp_txt
		state_ok = partner.get_macro() == String(pre.get("pre_macro", "")) and runner.active_job_intent() == String(pre.get("pre_job", "")) and int(runner.active_job().get("seq", -1)) == int(job0.get("seq", -2)) and runner.job_records.size() == jr0 and runner.superseded_log.size() == sup0 and gw.pending.size() == pend0 and String(cmd.get("kind", "")) == "whistle" and String(cmd.get("via", "")) == "key_G" and (not bool(cmd.get("ok", true))) and String(cmd.get("result", "")) == "reject" and String(cmd.get("reason", "")) == expect and String(cmd.get("reason_text", "")) == exp_txt and String(cmd.get("text", "")).find(exp_txt) >= 0 and cmd_log.size() > cmd_n0
		term_ok = true
		extra["reason_text_cfg"] = exp_txt
		extra["macro_after"] = partner.get_macro()
		extra["job_after"] = runner.active_job_intent()
		extra["job_seq_same"] = int(runner.active_job().get("seq", -1)) == int(job0.get("seq", -2))
		extra["decision_ms"] = int(ope.get("ms", -1))
	var reasons: Array = []
	if not vis_ok:
		reasons.append("200ms 内无可见气泡/气泡不符(first_visible=%d ms, src=%s, text=%s, expect=%s)" % [fv, b_src, b_txt, expect])
	if expect == "accept" and dot < 0.98:
		reasons.append("转向不达标(dot=%.4f)" % dot)
	if not run_ok:
		reasons.append("直连/日志不符(expect=%s dl.op=%s dl.intent=%s where=%s ops.result=%s ops.reason=%s)" % [expect, String(dl.get("op", "")), String(dl.get("intent", "")), String(dl.get("where", "")), String(ope.get("result", "")), String(ope.get("reason", ""))])
	if not state_ok:
		reasons.append("终态/不变性不符(expect=%s macro=%s active=%s cmd.ok=%s)" % [expect, partner.get_macro(), runner.active_job_intent(), str(cmd.get("ok", ""))])
	if not term_ok:
		reasons.append("10 s 内未到位(dist=%.1f px=%.2f m)" % [dist_end, dist_end / PPM])
	var arrived: bool = vis_ok and state_ok and run_ok and term_ok and (dot >= 0.98 or expect != "accept")
	return {
		"seq": seq, "path": "吹哨", "path_id": "whistle", "input": "按 G 吹哨（软召回：%s）" % ("接受" if expect == "accept" else ("拒 " + expect)), "pre_state": pre_state, "t0_ms": t0, "first_visible_ms": fv,
		"arrived": arrived, "t_end_ms": t_end, "fail_reason": "" if arrived else "；".join(reasons),
		"expect": expect, "out_reason": out_reason, "decision_ms": int(extra.get("decision_ms", -1)),
		"player_pos": [snappedf(player_pos.x, 0.1), snappedf(player_pos.y, 0.1)], "partner_pos": [snappedf(partner_pos.x, 0.1), snappedf(partner_pos.y, 0.1)],
		"pre_job": String(pre.get("pre_job", "")), "pre_macro": String(pre.get("pre_macro", "")), "pre_busy": bool(pre.get("pre_busy", false)), "had_job": String(pre.get("pre_job", "")) != "",
		"dist0_px": snappedf(dist0, 0.01), "dist_end_px": snappedf(dist_end, 0.01), "dist_end_m": snappedf(dist_end / PPM, 0.001),
		"facing_dot": snappedf(dot, 0.0001), "bubble_text": b_txt, "bubble_source": b_src, "bubble_scene": b_scene, "pool_checked": expect == "accept",
		"cmd": cmd.duplicate(true), "direct_entry": dl.duplicate(true), "ops_seq_delta": ai_ops._seq - ops_seq0, "terminal": extra,
	}


# ================================================================== 临时目录工具（B4 池校验副本）

func _copy_dir(src: String, dst: String) -> bool:
	DirAccess.make_dir_recursive_absolute(dst)
	var da := DirAccess.open(src)
	if da == null:
		return false
	for fn in da.get_files():
		var s := FileAccess.get_file_as_string(src.path_join(String(fn)))
		var f := FileAccess.open(dst.path_join(String(fn)), FileAccess.WRITE)
		if f == null:
			return false
		f.store_string(s)
		f.close()
	return true

func _rm_dir(dir: String) -> void:
	var da := DirAccess.open(dir)
	if da == null:
		return
	for fn in da.get_files():
		DirAccess.remove_absolute(dir.path_join(String(fn)))
	DirAccess.remove_absolute(dir)