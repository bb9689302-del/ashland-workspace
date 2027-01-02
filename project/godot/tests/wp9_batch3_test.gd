extends SceneTree
## S0 WP9 · 批 3 验收测试（S0-01 光与夜 F-06/F-08/F-10 · S0-02 数值可见 · S0-06+F-09 · S0-09 搭子 · S0-10 批量复测）
## 运行：Godot --headless --path project/godot --script res://tests/wp9_batch3_test.gd -- --evidence=<dir>
## 全部输入走真键鼠：InputEventKey / InputEventMouseButton → Input.parse_input_event（与批 1/批 2 同通道）
## 断言分 7 段：A 表盘/天黑前 60 s/天数动态 · B F-06 夜色+≥34℃ 晕影+火把 3 m/营火 4 m 暖光 · C F-10 三结束条件+打断
##              D S0-02 四彩条/孢果 tooltip/<35℃ 闪烁/曲线对表 · E S0-06+F-09 200 ms「新或刷新」+ 20 次混合点击误引怪
##              F S0-09 三格边界/keep/投喂/力竭拒单给原因/复岗 · G S0-10 Q/F/G 各 20 次到位率 + 六宏 0 Token
## 【WP9.5 重校（GLM 回执 58 ①③）】F 的「keep 2.5 m 行为」显式置 partner.set_follow_tight(true)（默认已改松弛带 10/6 m）；
##   G 的吹哨 ×20 改冒烟口径（每轮 reset_follow_state + reset_whistle_state 清 5 s 合并窗；软召回硬判据在 tests/s0_partner_behavior_test.gd）

var passed: int = 0
var failed: int = 0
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
var bag_ui: BagUI = null
var crafting: CraftingModel = null
var threat_ai: ThreatAI = null
var death: DeathManager = null
var runner: MacroRunner = null
var ai_ops: AiOpsChannel = null
var ov: NightOverlay = null
var pool: Dictionary = {}

func _initialize() -> void:
	call_deferred("_run")

func check(ok: bool, msg: String) -> void:
	if ok:
		passed += 1
		print("  [PASS] " + msg)
	else:
		failed += 1
		print("  [FAIL] " + msg)

func _out_dir() -> String:
	if ev_dir == "":
		ev_dir = ProjectSettings.globalize_path("res://").path_join("../qa/gates/S0_WP9_20261222").simplify_path()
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

func _win(p: Vector2) -> Vector2:
	return root.get_final_transform() * p

func _mouse_move(p: Vector2, shift: bool = false) -> void:
	var wp := _win(p)
	var mm := InputEventMouseMotion.new()
	mm.position = wp
	mm.global_position = wp
	mm.shift_pressed = shift
	Input.parse_input_event(mm)
	Input.flush_buffered_events()
	await _frames(1)

func _mouse_click(p: Vector2, btn: int = MOUSE_BUTTON_LEFT, shift: bool = false) -> void:
	var wp := _win(p)
	var mm := InputEventMouseMotion.new()
	mm.position = wp
	mm.global_position = wp
	mm.shift_pressed = shift
	Input.parse_input_event(mm)
	Input.flush_buffered_events()
	await _frames(1)
	var down := InputEventMouseButton.new()
	down.button_index = btn
	down.pressed = true
	down.position = wp
	down.global_position = wp
	down.shift_pressed = shift
	Input.parse_input_event(down)
	Input.flush_buffered_events()
	await _frames(1)
	var up := InputEventMouseButton.new()
	up.button_index = btn
	up.pressed = false
	up.position = wp
	up.global_position = wp
	up.shift_pressed = shift
	Input.parse_input_event(up)
	Input.flush_buffered_events()
	await _frames(1)

## 同步点击（不 await）：用于「游戏执行同帧零延迟」判定
func _sync_click(p: Vector2) -> Dictionary:
	var wp := _win(p)
	var mm := InputEventMouseMotion.new()
	mm.position = wp
	mm.global_position = wp
	Input.parse_input_event(mm)
	Input.flush_buffered_events()
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.pressed = true
	down.position = wp
	down.global_position = wp
	Input.parse_input_event(down)
	Input.flush_buffered_events()
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.pressed = false
	up.position = wp
	up.global_position = wp
	Input.parse_input_event(up)
	Input.flush_buffered_events()
	return il.get_last_command()

func _key_tap(k: int) -> void:
	for pressed in [true, false]:
		var e := InputEventKey.new()
		e.physical_keycode = k
		e.keycode = k
		e.pressed = pressed
		Input.parse_input_event(e)
		Input.flush_buffered_events()
	await _frames(1)

func _set_bag(d: Dictionary) -> void:
	for k in world.bag.keys():
		world.bag[k] = 0
	for k in d.keys():
		world.bag[String(k)] = int(d[k])
		if int(d[k]) > 0 and not world.bag_model.bag_order.has(String(k)):
			world.bag_model.bag_order.append(String(k))
	world.bag_model.acquired = {}
	world.bag_model.seq = 0
	for k in d.keys():
		if int(d[k]) > 0:
			world.bag_model.seq += 1
			world.bag_model.acquired[String(k)] = world.bag_model.seq

func _obj(id: String) -> WorldObject:
	return api.get_entity(id) as WorldObject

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

func _pool_has(scene: String, text: String) -> bool:
	return pool.has(scene) and (pool[scene] as Array).has(text)

func _nightfall_fired_count(day: int = -1) -> int:
	var n := 0
	for r in ev0.event_log:
		var d: Dictionary = r
		if String(d.get("evt", "")) != "nightfall" or String(d.get("result", "")) != "ok":
			continue
		if day < 0 or int(d.get("day", -1)) == day:
			n += 1
	return n

func _last_nightfall(intent_only: bool = true) -> Dictionary:
	for i in range(ev0.event_log.size() - 1, -1, -1):
		var d: Dictionary = ev0.event_log[i]
		if String(d.get("evt", "")) == "nightfall" and String(d.get("result", "")) == "ok":
			return d
	return {}

func _last_end(evt: String = "") -> Dictionary:
	for i in range(ev0.end_log.size() - 1, -1, -1):
		var d: Dictionary = ev0.end_log[i]
		if evt == "" or String(d.get("evt", "")) == evt:
			return d
	return {}

func _wheel_pos(idx: int) -> Vector2:
	var degs: Array = [-90.0, 0.0, 90.0, 180.0]
	return Vector2(640.0, 368.0) + Vector2.from_angle(deg_to_rad(float(degs[idx]))) * 127.0

## framework_log 当前文件里 evt=model_call 的行数（文件不存在 / 未开写 → -1）
func _count_log_model_calls() -> int:
	if main == null or main.log_writer == null:
		return -1
	var p := String(main.log_writer.current_path)
	if p == "" or not FileAccess.file_exists(p):
		return -1
	var f := FileAccess.open(p, FileAccess.READ)
	if f == null:
		return -1
	var n := 0
	while not f.eof_reached():
		var line := f.get_line()
		if line.find("\"model_call\"") >= 0:
			n += 1
	f.close()
	return n

func _run() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("--evidence="):
			ev_dir = s.split("=")[1]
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
	bag_ui = main.bag_ui
	crafting = main.crafting
	threat_ai = main.threat_ai
	death = main.death_manager
	runner = main.macro_runner
	ai_ops = main.ai_ops
	ov = main.night_overlay
	pool = ai_ops.pool_scenes if ai_ops != null else {}
	if gw != null:
		gw.manual_submit = true
	ticker.enabled = false
	tables.enforce_stamina_costs = false
	death.enabled = false
	threat_ai.enabled = false
	ev0.set_enabled(true)
	ev0.auto_time = false
	ev0.time_s = 60.0
	player.pos = GameWorld.SPAWN_PLAYER
	partner.pos = GameWorld.SPAWN_PARTNER
	var gw_stats0: Dictionary = {"model_call_rows": gw.model_call_rows if gw != null else 0}
	var mc_lines0 := _count_log_model_calls()
	await _wait(200)
	print("== WP9 BATCH3 TEST == entities=%d bag=%s overlay=%s" % [api.count(), str(world.bag), str(ov != null)])

	# ============================================================ A. S0-01 表盘 / 天黑前 60 s / F-08
	print("-- A. S0-01 光与夜：表盘「时段 mm:ss」（S1-A #7；旧「距天黑 X 分 X 秒」口径停用）/ 天黑前 60 s（HUD 压暗+音效+搭子提醒+制作置顶）/ F-08 天数动态")
	var ev_a: Dictionary = {}
	var ecfg: Variant = JSON.parse_string(FileAccess.get_file_as_string(tables.config_dir.path_join("s0_events.json")))
	ev_a["dial_display_cfg"] = String(((ecfg as Dictionary)["day_cycle"] as Dictionary).get("dial_display", "")) if typeof(ecfg) == TYPE_DICTIONARY else ""
	check(ev_a["dial_display_cfg"] != "", "s0_events.json::day_cycle.dial_display 旧口径留档「%s」（S1-A #7 起 HUD 表盘改「时段 mm:ss」+ 进度环，读 s1_visual.json::hud）" % String(ev_a["dial_display_cfg"]))
	var dial_re := RegEx.new()
	dial_re.compile("^(白昼|夜晚) (\\d{2}):(\\d{2})$")
	var dial_pts: Array = []
	# 点 1/2：tod=100（剩 200 s）/ tod=235（剩 65 s，未到 240 未触发）
	for pair in [[100.0, 200.0], [235.0, 65.0]]:
		ev0.time_s = float(pair[0])
		await _frames(3)
		var rem := hud.get_dial_remaining_s()
		var txt := hud.get_dial_text()
		var mm := dial_re.search(txt)
		var parsed := -1.0
		if mm != null:
			parsed = float(int(mm.get_string(2))) * 60.0 + float(int(mm.get_string(3)))
		dial_pts.append({"tod": float(pair[0]), "expected_s": float(pair[1]), "hud_remaining_s": snappedf(rem, 0.01), "dial_text": txt, "parsed_s": parsed, "err_s": snappedf(absf(rem - float(pair[1])), 0.01)})
		check(absf(rem - float(pair[1])) <= 10.0 and mm != null and absf(parsed - rem) <= 1.5, "表盘 tod=%.0f s（应剩 %.0f s）：HUD 显示「%s」→ 剩余 %.1f s，误差 %.1f s ≤ 10 s" % [float(pair[0]), float(pair[1]), txt, rem, absf(rem - float(pair[1]))])
	# 天黑前 60 s 之前：无压暗 / 无音效
	check(hud.get_edge_dim_alpha() == 0.0 and ov.get_state()["pre_dark_factor"] == 0.0 and (ov.get_state()["sound_log"] as Array).is_empty(), "tod=235（天黑前 65 s）：HUD 边缘压暗 %.3f=0 / overlay pre_dark=%.3f=0 / 音效 0 次" % [hud.get_edge_dim_alpha(), float(ov.get_state()["pre_dark_factor"])])
	check(ev0.event_log.is_empty() and (ev0.active_event()).is_empty(), "tod=235 未触发 nightfall（事件 0 条）")
	# 制作面板：包里有 wood1+grass2 → 火把可做 → 置顶「火把（现在能做）」
	_set_bag({"berry": 2, "wood": 1, "grass": 2})
	await _key_tap(KEY_B)
	await _frames(2)
	var ui_pre: Dictionary = bag_ui.get_state()
	check(bool(ui_pre["open"]) and (ui_pre["craft_texts"] as Array)[0] == "火把（现在能做）", "制作面板置顶「%s」（craft_texts=%s）" % [String((ui_pre["craft_texts"] as Array)[0]), str(ui_pre["craft_texts"])])
	await _key_tap(KEY_B)
	await _frames(1)
	# 触发 nightfall（t=240 天黑前 60 s）
	ev0.time_s = 239.6
	await _frames(3)
	check(_nightfall_fired_count() == 0, "tod=239.6 未到 240 不触发 nightfall")
	var nf0 := _nightfall_fired_count()
	ev0.time_s = 240.6
	var fired_ok := await _wait_until(func(): return _nightfall_fired_count() == nf0 + 1, 800)
	var nf_rec := _last_nightfall()
	var nf_sentence := String(nf_rec.get("sentence", ""))
	ev_a["nightfall_fire"] = {"ok": fired_ok, "rec": nf_rec.duplicate(true), "tod": float(nf_rec.get("tod", -1.0)), "day": int(nf_rec.get("day", -1))}
	check(fired_ok and absf(float(nf_rec.get("tod", -1.0)) - 240.6) <= 1.2, "nightfall 触发：日志 t=%.2f s（应 240 = 天黑前 60 s）day=%d" % [float(nf_rec.get("tod", -1.0)), int(nf_rec.get("day", -1))])
	check(_pool_has("nightfall", nf_sentence) and partner.get_bubble_text() == nf_sentence and String(partner.bubble_source) == "event:nightfall", "搭子提前一句：「%s」（取自 pool_sentences.nightfall，气泡即时显示）" % nf_sentence)
	check(partner.get_macro() == "M_RETURN" and partner.facing.dot((ev0._home_pos - partner.pos).normalized()) > 0.99, "nightfall 反射：M_RETURN 转向营地（facing·home=%.4f）" % partner.facing.dot((ev0._home_pos - partner.pos).normalized()))
	# 天黑前 60 s：HUD 边缘压暗渐入 + 音效一次
	await _frames(3)
	var edge_early := hud.get_edge_dim_alpha()
	var st_early: Dictionary = ov.get_state()
	var sound_n1: int = (st_early["sound_log"] as Array).size()
	ev0.time_s = 299.0
	await _frames(3)
	var edge_late := hud.get_edge_dim_alpha()
	var st_late: Dictionary = ov.get_state()
	var sound_n2: int = (st_late["sound_log"] as Array).size()
	ev_a["prewarn"] = {"edge_alpha_at_240_6": snappedf(edge_early, 0.001), "edge_alpha_at_299": snappedf(edge_late, 0.001), "pre_dark_at_299": float(st_late["pre_dark_factor"]), "sound_n1": sound_n1, "sound_n2": sound_n2, "sound_log": st_late["sound_log"], "state_log": st_late["state_log"]}
	check(edge_early > 0.0 and edge_late >= 0.62 and edge_late > edge_early, "天黑前 60 s HUD 边缘压暗渐入：tod 240.6 → %.3f ／ 299 → %.3f（0→0.72）" % [edge_early, edge_late])
	check(absf(float(st_late["pre_dark_factor"]) - 59.0 / 60.0) <= 0.05, "overlay pre_dark_factor（tod=299）= %.3f ≈ 0.983" % float(st_late["pre_dark_factor"]))
	check(sound_n1 == 1 and sound_n2 == 1 and int(((st_late["sound_log"] as Array)[0] as Dictionary).get("day", -1)) == 1, "天黑前 60 s 音效：day1 播 1 次（freq=%s dur=%.2f s），同日内不重复" % [str((((st_late["sound_log"] as Array)[0] as Dictionary).get("freq", []))), float(((st_late["sound_log"] as Array)[0] as Dictionary).get("dur_s", 0.0))])
	check((ev0.active_event()).get("evt", "") == "nightfall", "tod=299：nightfall 事件仍 active（等三条件之一才结束）")
	# 表盘点 3：tod=270（事件 active 中，剩 30 s）
	ev0.time_s = 270.0
	await _frames(3)
	var rem3 := hud.get_dial_remaining_s()
	var txt3 := hud.get_dial_text()
	var mm3 := dial_re.search(txt3)
	var parsed3 := (float(int(mm3.get_string(2))) * 60.0 + float(int(mm3.get_string(3)))) if mm3 != null else -1.0
	dial_pts.append({"tod": 270.0, "expected_s": 30.0, "hud_remaining_s": snappedf(rem3, 0.01), "dial_text": txt3, "parsed_s": parsed3, "err_s": snappedf(absf(rem3 - 30.0), 0.01)})
	check(absf(rem3 - 30.0) <= 10.0 and mm3 != null and absf(parsed3 - rem3) <= 1.5, "表盘 tod=270 s（应剩 30 s）：HUD 显示「%s」→ 剩余 %.1f s，误差 %.1f s ≤ 10 s" % [txt3, rem3, absf(rem3 - 30.0)])
	ev_a["dial_points"] = dial_pts
	check(dial_pts.size() == 3, "表盘抽 3 点（100 / 235 / 270 s）误差各 ≤ 10 s")
	# 收 day1 事件（天黑落地）
	ev0.time_s = 300.4
	var e1_ok := await _wait_until(func(): return (ev0.active_event()).is_empty(), 800)
	var e1 := _last_end("nightfall")
	check(e1_ok and String(e1.get("reason", "")) == "daylight_landed", "nightfall 结束 reason=%s（daylight_landed，天黑落地 tod≥300）" % String(e1.get("reason", "")))
	# F-08 HUD 天数动态：day2 夜段 → 「第 2 天 · 夜晚」
	ev0.time_s = 480.0 + 320.0
	await _frames(4)
	var day2_night := hud.get_day_text()
	var dial2 := hud.get_dial_text()
	ev_a["f08"] = {"day2_night_text": day2_night, "dial": dial2, "day_index": ev0.day_index}
	check(day2_night == "第 2 天 · 夜晚" and ev0.day_index == 2, "F-08 HUD 天数动态（day2 夜段 tod=320）：「%s」（day_index=%d）" % [day2_night, ev0.day_index])
	check(dial2 == "夜晚 02:40", "day2 tod=320（夜晚）表盘：「%s」（当前夜晚时段剩 160 s = 480-320）" % dial2)
	# 收 day2 夜事件（三条件之一 daylight_landed），再验 day2 白昼文案
	ev0.time_s = 480.0 + 300.4
	await _wait_until(func(): return (ev0.active_event()).is_empty(), 800)
	ev0.time_s = 480.0 + 60.0
	await _frames(4)
	check(hud.get_day_text() == "第 2 天 · 白昼", "F-08 HUD 天数动态（day2 tod=60）：「%s」" % hud.get_day_text())
	ev["A"] = ev_a

	# ============================================================ B. F-06 夜色 / 严寒晕影 / 暖光
	print("-- B. F-06 光与夜：夜段压暗 + <34℃ severe_extra 视野边缘压暗 + 火把 3 m / 营火 4 m 暖光（不破单图地表与 20 物件）")
	var ev_b: Dictionary = {}
	check(ov != null and ov is Node2D and (ov as Node).get_parent() == main and not world._objects.has("NightOverlay"), "NightOverlay 独立 Node2D（main 子节点，z=%d），不进 world._objects" % (ov.z_index if ov != null else -1))
	check(hud is CanvasLayer and (hud as CanvasLayer).layer == 1 and bag_ui is CanvasLayer and (bag_ui as CanvasLayer).layer > 1 and main.death_panel is CanvasLayer and (main.death_panel as CanvasLayer).layer > 1, "HUD/BagUI/DeathPanel 为 CanvasLayer（layer %d/%d/%d）→ 位于夜色覆盖层（默认 canvas 层）之上" % [(hud as CanvasLayer).layer, (bag_ui as CanvasLayer).layer, (main.death_panel as CanvasLayer).layer])
	var gdi: Dictionary = world.ground_draw_info()
	ev_b["ground"] = {"mode": gdi["mode"], "tile": gdi["tile"], "tex": gdi["tex"], "texture_repeat": gdi["texture_repeat"], "object_count": world.object_count(), "api_count": api.count()}
	check(String(gdi["mode"]) == "single" and not bool(gdi["tile"]) and world.object_count() == 20 and api.count() == 22, "地表单图接口不破：mode=%s、tile=%s、texture_repeat=%d；世界物件 %d（20）/ 实体 %d（22）" % [String(gdi["mode"]), str(gdi["tile"]), int(gdi["texture_repeat"]), world.object_count(), api.count()])
	# 白天（day2 tod=120）：无夜色 / 无晕影 / 无暖光
	player.pos = GameWorld.SPAWN_PLAYER
	partner.pos = GameWorld.SPAWN_PARTNER
	player.state["temp"] = 36.5
	await _key_tap(KEY_3)   # 选孢果（非火把）
	ev0.time_s = 480.0 + 120.0
	await _frames(4)
	var s_day: Dictionary = ov.get_state()
	check(float(s_day["night_factor"]) == 0.0 and float(s_day["severe_factor"]) == 0.0 and (s_day["lights"] as Array).is_empty(), "白天 tod=120：night_factor=0 / severe_factor=0 / 暖光 0 盏")
	# 夜段（day2 tod=310）：night_factor=1，夜色 alpha 0.52
	ev0.time_s = 480.0 + 310.0
	await _frames(4)
	var s_night: Dictionary = ov.get_state()
	ev_b["night"] = s_night.duplicate(true)
	check(float(s_night["night_factor"]) >= 0.999 and absf(float(s_night["night_alpha_now"]) - 0.52) <= 0.01, "夜段 tod=310：night_factor=%.2f、夜色压暗 alpha=%.2f（0.52）" % [float(s_night["night_factor"]), float(s_night["night_alpha_now"])])
	# 严寒：temp<34 → severe_extra 晕影；回升 ≥34 → 退
	player.state["temp"] = 33.6
	await _frames(3)
	var s_sev: Dictionary = ov.get_state()
	player.state["temp"] = 35.2
	await _frames(3)
	var s_sev0: Dictionary = ov.get_state()
	player.state["temp"] = 36.5
	await _frames(2)
	ev_b["severe"] = {"at_33_6": {"severe_factor": float(s_sev["severe_factor"]), "severe_alpha_now": float(s_sev["severe_alpha_now"])}, "at_35_2": float(s_sev0["severe_factor"])}
	check(float(s_sev["severe_factor"]) >= 0.8 and float(s_sev["severe_alpha_now"]) >= 0.44, "temp=33.6℃ < 34℃：severe_factor=%.2f、视野边缘压暗 alpha=%.2f（SEVERE_ALPHA 0.56）" % [float(s_sev["severe_factor"]), float(s_sev["severe_alpha_now"])])
	check(float(s_sev0["severe_factor"]) == 0.0, "temp=35.2℃（≥34℃）：severe_factor=0（晕影退）")
	# 火把 3 m 暖光（选中即持握）
	_set_bag({"berry": 2, "torch": 1, "wood": 1, "grass": 2, "campfire": 1})
	await _key_tap(KEY_1)
	await _frames(3)
	var torch_ok: bool = il.is_torch_held()
	var s_torch: Dictionary = ov.get_state()
	var l_torch: Dictionary = {}
	for l in (s_torch["lights"] as Array):
		if String((l as Dictionary).get("kind", "")) == "torch":
			l_torch = l
	check(torch_ok and not l_torch.is_empty() and absf(float(l_torch.get("radius_px", 0.0)) - 96.0) <= 0.01 and float(l_torch.get("weight", 0.0)) > 0.0, "火把暖光：选中即持握=%s → 灯 kind=torch radius=%.1f px（=3 m×32）、weight=%.2f，跟随玩家 %s" % [str(torch_ok), float(l_torch.get("radius_px", 0.0)), float(l_torch.get("weight", 0.0)), str(l_torch.get("pos", Vector2.ZERO))])
	# 营火 4 m 暖光
	var cpos := Vector2.INF
	for c in [Vector2(620.0, 520.0), Vector2(640.0, 540.0), Vector2(660.0, 500.0), Vector2(600.0, 540.0)]:
		if bool((world.evaluate_campfire(c) as Dictionary).get("ok", false)):
			cpos = c
			break
	var placed: Dictionary = world.place_campfire(cpos, "player") if cpos != Vector2.INF else {"ok": false}
	await _frames(3)
	var s_fire: Dictionary = ov.get_state()
	var l_fire: Dictionary = {}
	for l in (s_fire["lights"] as Array):
		if String((l as Dictionary).get("kind", "")) == "campfire":
			l_fire = l
	ev_b["lights"] = {"torch": l_torch, "campfire": l_fire, "place_ok": bool(placed.get("ok", false)), "place_pos": [snappedf(cpos.x, 0.1), snappedf(cpos.y, 0.1)]}
	check(bool(placed.get("ok", false)) and not l_fire.is_empty() and absf(float(l_fire.get("radius_px", 0.0)) - 128.0) <= 0.01, "营火暖光：落点 %s → 灯 kind=campfire radius=%.1f px（=4 m×32）、weight=%.2f（lit=%d）" % [str(cpos), float(l_fire.get("radius_px", 0.0)), float(l_fire.get("weight", 0.0)), world.lit_campfire_count()])
	check((s_fire["lights"] as Array).size() == 2, "夜段同时亮：火把 + 营火 = %d 盏（半径读表 %s/%s m）" % [(s_fire["lights"] as Array).size(), str(tables.torch_light_radius_m()), str(tables.campfire_light_radius_m())])
	# 清理：取消火把选中 + 拆营火
	await _key_tap(KEY_3)
	var cids: Array = world.campfire_ids()
	if cids.size() > 0:
		world.dismantle_campfire(String(cids[0]), "player")
	await _frames(2)
	var s_clean: Dictionary = ov.get_state()
	check(not il.is_torch_held() and world.lit_campfire_count() == 0 and (s_clean["lights"] as Array).is_empty(), "清理后：未持火把 / 营火 0 / 暖光 0 盏")
	# 收掉 day2 夜事件（若已触发）再验 day2 天黑前 60 s 音效：tod=260 进 pre-warn 窗（每游戏日播一次）
	ev0.time_s = 480.0 + 300.4
	await _wait_until(func(): return (ev0.active_event()).is_empty(), 800)
	ev0.time_s = 480.0 + 260.0
	await _frames(3)
	var s_d2: Dictionary = ov.get_state()
	ev_b["sound_day2"] = (s_d2["sound_log"] as Array).duplicate(true)
	check((s_d2["sound_log"] as Array).size() == 2 and int(((s_d2["sound_log"] as Array)[1] as Dictionary).get("day", -1)) == 2 and absf(float(s_d2["pre_dark_factor"]) - 20.0 / 60.0) <= 0.05, "day2 天黑前 60 s：音效累计 %d 次（第 2 次 day=2 tod=%.1f），pre_dark=%.3f ≈ 0.333" % [(s_d2["sound_log"] as Array).size(), float(((s_d2["sound_log"] as Array)[1] as Dictionary).get("tod", -1.0)), float(s_d2["pre_dark_factor"])])
	ev["B"] = ev_b

	# ============================================================ C. F-10 nightfall 三结束条件 + 打断
	print("-- C. F-10 nightfall 修订：三条件先到（daylight_landed / fire_lit / home_3m）+ 气泡到期不再结束 + 期内打断一次")
	var ev_c: Dictionary = {}
	# C1 daylight_landed（day3）
	var c1_base := _nightfall_fired_count()
	ev0.time_s = 480.0 * 2.0 + 239.7
	await _frames(3)
	var c1_n0 := _nightfall_fired_count()
	check(c1_n0 == c1_base, "day3 tod=239.7 不触发（每游戏日一次 / 240 前）")
	ev0.time_s = 480.0 * 2.0 + 240.5
	await _wait_until(func(): return _nightfall_fired_count() == c1_n0 + 1, 800)
	var c1_active0 := String((ev0.active_event()).get("evt", ""))
	await _wait(2600)
	var c1_after_wait := String((ev0.active_event()).get("evt", ""))
	ev_c["c1"] = {"active_after_fire": c1_active0, "active_after_2600ms": c1_after_wait}
	check(c1_active0 == "nightfall" and c1_after_wait == "nightfall", "C1 daylight_landed：触发后 active=nightfall；等 2600 ms（>气泡 2400 ms）仍 active → 气泡到期不再结束")
	ev0.time_s = 480.0 * 2.0 + 300.3
	var c1_closed := await _wait_until(func(): return (ev0.active_event()).is_empty(), 800)
	var c1_end := _last_end("nightfall")
	ev_c["c1"]["end"] = c1_end.duplicate(true)
	check(c1_closed and String(c1_end.get("reason", "")) == "daylight_landed" and String(c1_end.get("evt", "")) == "nightfall", "C1 daylight_landed：tod=300.3 ≥ 300 → 结束 end_log.reason=%s" % String(c1_end.get("reason", "")))
	check(partner.get_macro() == "M_FOLLOW", "C1 结束后回安全默认 M_FOLLOW")
	# C2 fire_lit（day4，快捷栏选中火把 → 持握 = 点燃火源）
	ev0.time_s = 480.0 * 3.0 + 239.7
	await _frames(3)
	var c2_n0 := _nightfall_fired_count()
	ev0.time_s = 480.0 * 3.0 + 240.5
	await _wait_until(func(): return _nightfall_fired_count() == c2_n0 + 1, 800)
	var c2_macro := partner.get_macro()
	await _frames(3)
	var c2_active_before_torch := String((ev0.active_event()).get("evt", ""))
	await _key_tap(KEY_1)
	var c2_closed := await _wait_until(func(): return (ev0.active_event()).is_empty(), 800)
	var c2_end := _last_end("nightfall")
	ev_c["c2"] = {"macro_at_fire": c2_macro, "active_before_torch": c2_active_before_torch, "torch_held": il.is_torch_held(), "end": c2_end.duplicate(true)}
	check(c2_macro == "M_RETURN" and c2_active_before_torch == "nightfall" and bool(ev_c["c2"]["torch_held"]), "C2 fire_lit：触发 → M_RETURN；未点火前 active=nightfall；按键 1 选中火把（选中即持握）")
	check(c2_closed and String(c2_end.get("reason", "")) == "fire_lit", "C2 fire_lit：点燃火源 → 结束 end_log.reason=%s" % String(c2_end.get("reason", "")))
	await _key_tap(KEY_3)
	await _frames(1)
	# C3 home_3m（day5，玩家进营地 3 m 内）
	ev0.time_s = 480.0 * 4.0 + 239.7
	await _frames(3)
	var c3_n0 := _nightfall_fired_count()
	ev0.time_s = 480.0 * 4.0 + 240.5
	await _wait_until(func(): return _nightfall_fired_count() == c3_n0 + 1, 800)
	player.pos = GameWorld.SPAWN_PLAYER
	await _frames(3)
	var c3_far_dist := player.pos.distance_to(ev0._home_pos) / EntityAPI.PX_PER_M
	var c3_still := String((ev0.active_event()).get("evt", ""))
	player.pos = ev0._home_pos + Vector2(60.0, 0.0)
	var c3_closed := await _wait_until(func(): return (ev0.active_event()).is_empty(), 800)
	var c3_end := _last_end("nightfall")
	var c3_tod := float(c3_end.get("duration_ms", -1))
	ev_c["c3"] = {"dist_at_spawn_m": snappedf(c3_far_dist, 0.01), "active_when_far": c3_still, "home_dist_m": snappedf(60.0 / EntityAPI.PX_PER_M, 0.01), "end": c3_end.duplicate(true)}
	check(c3_far_dist > 3.0 and c3_still == "nightfall", "C3 home_3m：出生点距营地 %.2f m > 3 m → 仍 active" % c3_far_dist)
	check(c3_closed and String(c3_end.get("reason", "")) == "home_3m", "C3 home_3m：玩家进营地 1.88 m（≤ 3 m）→ 结束 end_log.reason=%s" % String(c3_end.get("reason", "")))
	player.pos = GameWorld.SPAWN_PLAYER
	await _frames(1)
	# C4 打断：M_RETURN 一次 + 任意玩家输入打断一次（day6）
	ev0.time_s = 480.0 * 5.0 + 239.7
	await _frames(3)
	var c4_n0 := _nightfall_fired_count()
	ev0.time_s = 480.0 * 5.0 + 240.5
	await _wait_until(func(): return _nightfall_fired_count() == c4_n0 + 1, 800)
	var c4_macro0 := partner.get_macro()
	var c4_int0 := ev0.nightfall_interrupt_log.size()
	await _key_tap(KEY_3)   # 快捷栏选孢果（真实输入 → command_executed → note_input）
	await _frames(2)
	var c4_macro1 := partner.get_macro()
	var c4_int1 := ev0.nightfall_interrupt_log.size()
	var c4_int_rec: Dictionary = ev0.nightfall_interrupt_log[c4_int1 - 1] if c4_int1 > 0 else {}
	var c4_still := String((ev0.active_event()).get("evt", ""))
	await _key_tap(KEY_4)   # 第二次输入 → 不再记打断
	await _frames(2)
	var c4_int2 := ev0.nightfall_interrupt_log.size()
	ev_c["c4"] = {"macro_at_fire": c4_macro0, "int_before": c4_int0, "macro_after_input": c4_macro1, "int_after_1": c4_int1, "int_after_2": c4_int2, "interrupt_rec": c4_int_rec.duplicate(true), "active_after_input": c4_still, "nightfall_fired_day6": _nightfall_fired_count(6)}
	check(c4_macro0 == "M_RETURN" and c4_int1 == c4_int0 + 1, "C4 打断：触发时 M_RETURN、打断前记录 %d → 期内只给一次回营建议" % c4_int0)
	check(c4_int1 == c4_int0 + 1 and String(c4_int_rec.get("interrupted_by", "")) == "player_input" and c4_macro1 == "M_FOLLOW", "C4 打断：玩家任意输入（选快捷栏）→ M_RETURN 让位回 M_FOLLOW、interrupt_log +1（一次）")
	check(c4_int2 == c4_int0 + 1 and c4_still == "nightfall", "C4 中断后事件仍 active=nightfall（续到三条件之一）；再次输入不重复记打断（仍 +1）")
	ev0.time_s = 480.0 * 5.0 + 300.3
	var c4_closed := await _wait_until(func(): return (ev0.active_event()).is_empty(), 800)
	check(c4_closed and _nightfall_fired_count(6) == 1, "C4 打断后事件按 daylight_landed 收场；day6 nightfall 仅触发 1 次（期内提醒一次）")
	ev["C"] = ev_c

	# ============================================================ D. S0-02 数值可见
	print("-- D. S0-02 数值可见：四彩条 + 孢果 tooltip + <35℃ 体温条闪烁 + 曲线对表（进食 +15 / 夜冻 / 体力 regen）")
	var ev_d: Dictionary = {}
	var c_hp := hud.get_stat_color("hp")
	var c_hun := hud.get_stat_color("hunger")
	var c_sta := hud.get_stat_color("stamina")
	var c_tmp := hud.get_stat_color("temp")
	ev_d["colors"] = {"hp": [c_hp.r, c_hp.g, c_hp.b], "hunger": [c_hun.r, c_hun.g, c_hun.b], "stamina": [c_sta.r, c_sta.g, c_sta.b], "temp": [c_tmp.r, c_tmp.g, c_tmp.b]}
	check(c_hp.r > 0.8 and c_hp.g < 0.5 and c_hp.b < 0.4, "四彩条·生命红 (%.2f,%.2f,%.2f)" % [c_hp.r, c_hp.g, c_hp.b])
	check(c_hun.r > 0.8 and c_hun.g > 0.55 and c_hun.b < 0.35, "四彩条·饥饿黄 (%.2f,%.2f,%.2f)" % [c_hun.r, c_hun.g, c_hun.b])
	check(c_sta.g > c_sta.r and c_sta.g > c_sta.b and c_sta.g > 0.7, "四彩条·体力绿 (%.2f,%.2f,%.2f)（原蓝已换绿）" % [c_sta.r, c_sta.g, c_sta.b])
	check(c_tmp.b >= 0.85 and c_tmp.g >= 0.75 and c_tmp.r < 0.55, "四彩条·体温青 (%.2f,%.2f,%.2f)（原绿已换青）" % [c_tmp.r, c_tmp.g, c_tmp.b])
	# <35℃ 体温条闪烁
	player.state["temp"] = 34.4
	await _frames(2)
	var fl0: Dictionary = hud.get_temp_flash_state()
	var cols: Array = []
	for i in 8:
		await _wait(70)
		var st_fl: Dictionary = hud.get_temp_flash_state()
		cols.append([snappedf((st_fl["color"] as Color).r, 0.001), snappedf((st_fl["color"] as Color).g, 0.001)])
	var distinct := {}
	var max_r := 0.0
	for c in cols:
		distinct[str(c)] = true
		max_r = maxf(max_r, float(c[0]))
	ev_d["temp_flash"] = {"flashing_at_34_4": bool(fl0["flashing"]), "below": float(fl0["below"]), "distinct_colors": distinct.size(), "max_r": max_r, "samples": cols}
	check(bool(fl0["flashing"]) and float(fl0["below"]) == 35.0 and distinct.size() >= 3 and max_r >= 0.75, "temp=34.4℃ < 35℃：体温条闪烁（%d 个采样 %d 种颜色，红分量峰值 %.2f → 青↔红周期 0.6 s）" % [cols.size(), distinct.size(), max_r])
	player.state["temp"] = 36.5
	await _frames(2)
	var fl1: Dictionary = hud.get_temp_flash_state()
	check(not bool(fl1["flashing"]) and (fl1["color"] as Color).is_equal_approx(c_tmp), "temp=36.5℃ ≥ 35℃：体温条停闪、恢复青色")
	# 孢果 tooltip
	check(String(tables.item_def("berry").get("desc", "")) == "食用：饱食 +15", "s0_items.berry.desc =「%s」" % String(tables.item_def("berry").get("desc", "")))
	await _key_tap(KEY_B)
	await _frames(2)
	bag_ui.set_detail("berry")
	await _frames(1)
	var ui_d: Dictionary = bag_ui.get_state()
	check(String(ui_d["detail_text"]) == "孢果：食用：饱食 +15", "B 界面孢果 tooltip：「%s」" % String(ui_d["detail_text"]))
	await _key_tap(KEY_B)
	await _frames(1)
	# 曲线：进食 +15
	_set_bag({"berry": 1})
	player.state["hunger"] = 40.0
	var eat_r: Dictionary = tables.eat_food(player.state, world.bag, "berry")
	check(bool(eat_r.get("ok", false)) and is_equal_approx(float(eat_r.get("gain", 0.0)), 15.0) and is_equal_approx(float(player.state["hunger"]), 55.0), "进食曲线：hunger 40 + 孢果 → %.1f（+%.1f = use_effect.hunger 15）" % [float(player.state["hunger"]), float(eat_r.get("gain", 0.0))])
	# 夜冻曲线（tick_state 直接对表）
	var s1: Dictionary = tables.status_init()
	s1["temp"] = 36.5
	tables.tick_state(s1, 1.0, {"is_night": true})
	var d_night := float(s1["temp"]) - 36.5
	var s2: Dictionary = tables.status_init()
	s2["temp"] = 34.5
	s2["hp"] = 100.0
	tables.tick_state(s2, 1.0, {"is_night": true})
	var d_frost := float(s2["hp"]) - 100.0
	var s3: Dictionary = tables.status_init()
	s3["temp"] = 33.8
	s3["hp"] = 100.0
	tables.tick_state(s3, 1.0, {"is_night": true})
	var d_sev := float(s3["hp"]) - 100.0
	ev_d["curves"] = {"night_dtemp_per_s": snappedf(d_night, 0.0001), "frost_dhp_per_s": snappedf(d_frost, 0.0001), "severe_dhp_per_s": snappedf(d_sev, 0.0001)}
	check(absf(d_night - tables.night_decay_c_per_s()) <= 0.0001, "夜冻曲线·体温：夜段 %.3f℃/s 读 s0_status.json::temp（1 s Δ=%.4f）" % [tables.night_decay_c_per_s(), d_night])
	check(absf(d_frost - tables.frostbite_hp_per_s()) <= 0.0001 and absf(d_sev - tables.severe_hp_per_s()) <= 0.0001, "夜冻曲线·掉血：<35℃ %.2f/10s（1 s Δhp=%.3f）／<34℃ %.1f/s（1 s Δhp=%.3f）读表" % [tables.frostbite_hp_per_s() * 10.0, d_frost, tables.severe_hp_per_s(), d_sev])
	# 体力新 regen：脱战 2 s 延迟 + 1.5/s
	var s4: Dictionary = tables.status_init()
	s4["stamina"] = 50.0
	tables.tick_state(s4, 1.0, {"stamina_idle_s": 0.0})
	var st_idle0 := float(s4["stamina"])
	tables.tick_state(s4, 1.0, {"stamina_idle_s": 2.0})
	var st_regen := float(s4["stamina"]) - 50.0
	ev_d["curves"]["stamina_regen"] = {"idle_0_after_1s": st_idle0, "delta_after_idle_2s_tick1s": snappedf(st_regen, 0.0001), "rate": tables.stamina_regen_rate(), "delay": tables.stamina_regen_delay()}
	check(is_equal_approx(st_idle0, 50.0) and absf(st_regen - 1.5) <= 0.0001, "体力新 regen：脱战 0 s 不回（%.1f）；脱战 ≥2 s 后 +1.5/s（1 s → +%.3f）" % [st_idle0, st_regen])
	ev["D"] = ev_d

	# ============================================================ E. S0-06 + F-09
	print("-- E. S0-06 + F-09：200 ms「新或刷新」L0 ack 顶替+叠发 · 同款 800 ms 合并窗只作用反应层 · 混合点击误引怪")
	var ev_e: Dictionary = {}
	ev0.restart()
	ev0.time_s = 60.0
	ev0.set_enabled(true)
	await _frames(2)
	runner.abort_direct("e_reset", "e_reset")
	partner.set_macro("M_FOLLOW")
	partner.clear_bubble()
	player.pos = Vector2(600.0, 420.0)
	partner.pos = Vector2(560.0, 440.0)
	partner.facing = Vector2(1.0, 0.0)
	await _frames(2)
	# E1 新 ack（不同款 → new/supersede；≤200 ms）
	var a0 := ev0.input_ack_log.size()
	var t_e1 := Time.get_ticks_msec()
	await _mouse_click(Vector2(700.0, 560.0))
	var rec_e1: Dictionary = ev0.input_ack_log[a0] if ev0.input_ack_log.size() > a0 else {}
	var lat_e1 := int(rec_e1.get("t_ms", 0)) - t_e1
	var bu1 := partner.bubble_until_ms
	ev_e["e1"] = rec_e1.duplicate(true)
	ev_e["e1"]["lat_from_click_ms"] = lat_e1
	check(not rec_e1.is_empty() and String(rec_e1.get("kind", "")) == "move_to" and String(rec_e1.get("verdict", "")) in ["new", "supersede"] and String(rec_e1.get("ack_text", "")) != "" and lat_e1 >= 0 and lat_e1 <= 200, "E1 点地面 → L0 ack（verdict=%s，≤200 ms：%d ms）「%s」（reaction=%s）" % [String(rec_e1.get("verdict", "")), lat_e1, String(rec_e1.get("ack_text", "")), String(rec_e1.get("reaction", ""))])
	var cmd_e1: Dictionary = il.get_last_command()
	# E2 同款（kind+target 相同）800 ms 内再点 → refresh（只刷反应层计时，不新起句；游戏仍执行）
	var a1 := ev0.input_ack_log.size()
	await _mouse_click(Vector2(700.0, 560.0))
	var rec_e2: Dictionary = ev0.input_ack_log[a1] if ev0.input_ack_log.size() > a1 else {}
	var bu2 := partner.bubble_until_ms
	ev_e["e2"] = rec_e2.duplicate(true)
	ev_e["e2"]["bubble_until_extended"] = bu2 - bu1
	ev_e["e2"]["game_frame_prev"] = int(cmd_e1.get("frame", -1))
	ev_e["e2"]["game_frame_now"] = int(il.get_last_command().get("frame", -1))
	check(not rec_e2.is_empty() and bool(rec_e2.get("same_window", false)) and String(rec_e2.get("verdict", "")) == "refresh" and bool(rec_e2.get("bubble_refreshed", false)) and String(rec_e2.get("ack_text", "")) == String(rec_e1.get("ack_text", "")), "E2 同款 800 ms 内：same_window=true verdict=refresh（不新起句：同一句「%s」，刷新 ack 气泡计时 +%d ms）" % [String(rec_e2.get("ack_text", "")), bu2 - bu1])
	check(bu2 > bu1 and int(il.get_last_command().get("frame", -1)) > int(cmd_e1.get("frame", -1)), "E2 合并窗只作用反应层：游戏执行帧 %d→%d（同款二次点击仍同帧执行，未防抖）" % [int(cmd_e1.get("frame", -1)), int(il.get_last_command().get("frame", -1))])
	# E3 不同款（B 界面）→ supersede：覆盖上一 ack 气泡（记录 superseded_source）
	var a2 := ev0.input_ack_log.size()
	await _key_tap(KEY_B)
	await _frames(1)
	var rec_e3: Dictionary = ev0.input_ack_log[a2] if ev0.input_ack_log.size() > a2 else {}
	ev_e["e3"] = rec_e3.duplicate(true)
	check(not rec_e3.is_empty() and String(rec_e3.get("kind", "")) == "bag_ui" and String(rec_e3.get("verdict", "")) == "supersede" and String(rec_e3.get("superseded_source", "")) == "input_ack" and String(rec_e3.get("superseded_text", "")) == String(rec_e1.get("ack_text", "")) and String(rec_e3.get("ack_text", "")) != String(rec_e1.get("ack_text", "")), "E3 不同款（B 界面）→ 顶替：supersede（覆盖 input_ack 气泡「%s」，新句「%s」）" % [String(rec_e3.get("superseded_text", "")), String(rec_e3.get("ack_text", ""))])
	await _key_tap(KEY_B)
	await _frames(1)
	await _wait(850)
	# E4 事件气泡被 ack 顶替（叠发）：先挂一个事件气泡，再输入 → supersede event:test
	partner.set_bubble("这是事件气泡", 3000, "event:test")
	var a3 := ev0.input_ack_log.size()
	await _key_tap(KEY_4)
	var rec_e4: Dictionary = ev0.input_ack_log[a3] if ev0.input_ack_log.size() > a3 else {}
	ev_e["e4"] = rec_e4.duplicate(true)
	ev_e["e4"]["bubble_source_after"] = String(partner.bubble_source)
	ev_e["e4"]["bubble_text_after"] = String(partner.bubble_text)
	check(not rec_e4.is_empty() and String(rec_e4.get("verdict", "")) == "supersede" and String(rec_e4.get("superseded_source", "")) == "event:test" and String(rec_e4.get("superseded_text", "")) == "这是事件气泡" and String(partner.bubble_source) == "input_ack" and String(partner.bubble_text) == String(rec_e4.get("ack_text", "")), "E4 事件气泡在显示时输入 → supersede（superseded_source=event:test，气泡换为 ack「%s」）" % String(rec_e4.get("ack_text", "")))
	# E5 游戏执行同帧零延迟（同步点击，无 await）
	await _wait(300)
	var f_before := Engine.get_process_frames()
	var a_before := ev0.input_ack_log.size()
	var cmd_sync: Dictionary = _sync_click(Vector2(560.0, 560.0))
	ev_e["e5"] = {"frame_before": f_before, "cmd_frame": int(cmd_sync.get("frame", -1)), "kind": String(cmd_sync.get("kind", "")), "ack_delta": ev0.input_ack_log.size() - a_before}
	check(int(cmd_sync.get("frame", -1)) == f_before and String(cmd_sync.get("kind", "")) == "move_to" and ev0.input_ack_log.size() == a_before + 1, "E5 游戏执行同帧零帧延迟：同步点击在帧 %d 内即执行（命令 frame=%d），L0 ack 同帧写入（+%d）" % [f_before, int(cmd_sync.get("frame", -1)), ev0.input_ack_log.size() - a_before])
	# E6 全量 ack 记录：每条都有可见反应（turn 或 ack 气泡），无反应 0 条
	var no_reaction := 0
	for r in ev0.input_ack_log:
		var d: Dictionary = r
		if String(d.get("ack_text", "")) == "" and not bool(d.get("turned", false)):
			no_reaction += 1
	ev_e["ack_total"] = ev0.input_ack_log.size()
	ev_e["no_reaction"] = no_reaction
	check(ev0.input_ack_log.size() >= 5 and no_reaction == 0, "E6 本段 %d 条 ack 记录：无反应 %d 条（须 0；每条 turned 或 ack 气泡至少其一）" % [ev0.input_ack_log.size(), no_reaction])
	# E7 20 次混合点击误引怪率 < 5%（threat 在昼间 4 m 外；混合点：资源/地面/掉落）
	_restore_layout()
	ev0.set_enabled(false)
	threat_ai.reset()
	threat_ai.manual_is_night = false
	threat_ai.enabled = true
	threat_ai.manual_is_night = false
	player.pos = Vector2(460.0, 420.0)
	partner.pos = Vector2(400.0, 440.0)
	threat_ai.reset()
	await _frames(3)
	var aggro0: int = threat_ai.aggro_log.size()
	var mixed_targets: Array = [
		["res", "tree_01"], ["ground", Vector2(700.0, 560.0)], ["res", "rock_01"], ["ground", Vector2(640.0, 520.0)], ["item", "item_wood_01"],
		["res", "grass_01"], ["ground", Vector2(600.0, 560.0)], ["item", "item_grass_01"], ["res", "tree_02"], ["ground", Vector2(720.0, 500.0)],
		["res", "grass_04"], ["ground", Vector2(560.0, 500.0)], ["item", "item_wood_02"], ["ground", Vector2(660.0, 460.0)], ["res", "rock_03"],
		["ground", Vector2(760.0, 540.0)], ["item", "item_flint_01"], ["res", "tree_03"], ["ground", Vector2(500.0, 560.0)], ["item", "item_stone_01"],
	]
	var mixed_ok_n := 0
	var mixed_kinds: Dictionary = {}
	for mt in mixed_targets:
		var kind_s := String(mt[0])
		var click_pt := Vector2.ZERO
		if kind_s == "ground":
			click_pt = mt[1]
		else:
			var eo: Entity = api.get_entity(String(mt[1]))
			if eo != null and is_instance_valid(eo):
				click_pt = eo.pos
		player.pos = Vector2(460.0, 420.0)
		await _mouse_move(click_pt)
		await _mouse_click(click_pt)
		await _frames(1)
		var cmd_m: Dictionary = il.get_last_command()
		var kk := String(cmd_m.get("kind", ""))
		mixed_kinds[kk] = int(mixed_kinds.get(kk, 0)) + 1
		if bool(cmd_m.get("ok", false)) or kk in ["pickup", "interact", "gather"]:
			mixed_ok_n += 1
	await _frames(3)
	var aggro_delta: int = threat_ai.aggro_log.size() - aggro0
	ev_e["e7"] = {"clicks": mixed_targets.size(), "aggro_delta": aggro_delta, "aggro_rate": snappedf(float(aggro_delta) / float(mixed_targets.size()), 0.001), "cmd_kinds": mixed_kinds, "ok_n": mixed_ok_n, "aggro_log": threat_ai.aggro_log.duplicate(true)}
	check(aggro_delta == 0 and float(aggro_delta) / float(mixed_targets.size()) < 0.05, "E7 20 次混合点击误引怪：aggro +%d → 误引怪率 %.1f%% < 5%%（命令分布 %s）" % [aggro_delta, float(aggro_delta) / float(mixed_targets.size()) * 100.0, str(mixed_kinds)])
	threat_ai.enabled = false
	threat_ai.reset()
	ev["E"] = ev_e

	# ============================================================ F. S0-09 搭子
	print("-- F. S0-09 搭子：三格边界 50/25/0 · keep 2.5/攻击 1.6/不追 8 m · 代搬 −12 · <25 停工 · 投喂 +15 · 干不了给原因 · 复岗")
	var ev_f: Dictionary = {}
	var bands: Dictionary = {}
	for v in [100.0, 50.0, 49.99, 25.0, 24.99, 0.0]:
		bands[str(v)] = tables.partner_band(v)
	ev_f["bands"] = bands
	check(bands["100.0"] == "充沛" and bands["50.0"] == "充沛" and bands["49.99"] == "疲态" and bands["25.0"] == "疲态" and bands["24.99"] == "力竭" and bands["0.0"] == "力竭", "三格边界（边界归左档）：100=%s 50=%s 49.99=%s 25=%s 24.99=%s 0=%s" % [bands["100.0"], bands["50.0"], bands["49.99"], bands["25.0"], bands["24.99"], bands["0.0"]])
	check(is_equal_approx(tables.partner_follow_keep_m(), 2.5) and is_equal_approx(tables.partner_attack_keep_m(), 1.6) and is_equal_approx(tables.partner_chase_max_m(), 8.0) and is_equal_approx(tables.haul_cost_points(), -12.0) and is_equal_approx(tables.partner_stop_work_below(), 25.0) and is_equal_approx(tables.feed_hunger_gain(), 15.0), "读表 s0_partner：keep 2.5 m / attack 1.6 m / chase_max 8 m / 代搬 −12 / 停工<25 / 投喂 +15")
	# keep 2.5 行为：M_FOLLOW 从 220 px 外收敛到 80 px（2.5 m）附近
	# WP9.5 改前置：M_FOLLOW 默认松弛带（≤10 m 原地），此处显式置 tight（Q「跟随」/吹哨接受同款收紧态）再量 keep 2.5 m
	runner.abort_direct("f_reset", "f_reset")
	partner.set_keep_override_px(-1.0)
	player.cancel_move_target()
	player.pos = Vector2(600.0, 420.0)
	partner.pos = Vector2(380.0, 420.0)
	partner.set_macro("M_FOLLOW")
	partner.set_follow_tight(true)
	var follow_ok := await _wait_until(func(): return partner.pos.distance_to(player.pos) <= 90.0, 3000)
	var d_follow := partner.pos.distance_to(player.pos)
	ev_f["follow_keep"] = {"dist_px": snappedf(d_follow, 0.1), "dist_m": snappedf(d_follow / EntityAPI.PX_PER_M, 0.01), "partner_KEEP_PX": float(partner.keep_px()), "tight": partner.is_follow_tight()}
	check(follow_ok and absf(d_follow - 80.0) <= 10.0 and is_equal_approx(float(partner.keep_px()), 80.0), "keep 2.5 m（tight 收紧态）：M_FOLLOW 220 px 外收敛停靠 %.1f px（%.2f m，KEEP_PX=%.0f px）" % [d_follow, d_follow / EntityAPI.PX_PER_M, float(partner.keep_px())])
	# 攻击 keep 1.6 m：M_ATTACK 直连 → partner._stop_px = 51.2 px
	_restore_layout()
	runner.abort_direct("f_reset2", "f_reset2")
	player.pos = Vector2(600.0, 400.0)
	partner.pos = (api.get_entity("threat_01") as Entity).pos + Vector2(-120.0, 0.0)
	await _frames(2)
	var atk_res: Dictionary = ai_ops.macro_execute("M_ATTACK", {"target": "threat_01", "src": "rule", "where": "wp9_b3_s009"})
	await _frames(2)
	ev_f["attack_keep"] = {"ok": bool(atk_res.get("ok", false)), "stop_px": snappedf(float(partner._stop_px), 0.1), "macro": partner.get_macro()}
	check(bool(atk_res.get("ok", false)) and partner.get_macro() == "M_ATTACK" and absf(float(partner._stop_px) - 51.2) <= 0.2, "攻击 keep 1.6 m：M_ATTACK 接令 → stop_px=%.1f px（=1.6 m×32）" % float(partner._stop_px))
	runner.abort_direct("f_reset3", "f_reset3")
	# 不追 8 m：目标距接包位置 > 8 m → 不移动 + COMP_TARGET_GONE（chase_limit_8m_stop_and_wait）
	var th_obj: WorldObject = _obj("threat_01")
	th_obj.pos = Vector2(1200.0, 600.0)
	partner.pos = Vector2(300.0, 500.0)
	await _frames(2)
	var comp_before_chase := runner.compensation_log.size()
	var p_pos_before := partner.pos
	var atk_far: Dictionary = ai_ops.macro_execute("M_ATTACK", {"target": "threat_01", "src": "rule", "where": "wp9_b3_s009_far"})
	await _frames(4)
	var comp_chase: Dictionary = runner.compensation_log[runner.compensation_log.size() - 1] if runner.compensation_log.size() > comp_before_chase else {}
	ev_f["chase_max"] = {"ok": bool(atk_far.get("ok", true)), "comp": comp_chase.duplicate(true), "moved_px": snappedf(partner.pos.distance_to(p_pos_before), 0.1), "origin_to_target_m": snappedf(p_pos_before.distance_to(th_obj.pos) / EntityAPI.PX_PER_M, 0.01), "partner_moved": partner.pos.distance_to(p_pos_before)}
	check(comp_chase.get("code", "") == "COMP_TARGET_GONE" and String(comp_chase.get("tag", "")) == "chase_limit_8m_stop_and_wait" and partner.pos.distance_to(p_pos_before) <= 1.0, "不追 8 m：接包点→目标 %.1f m > 8 m → 不移动（位移 %.1f px）+ COMP_TARGET_GONE tag=%s" % [p_pos_before.distance_to(th_obj.pos) / EntityAPI.PX_PER_M, partner.pos.distance_to(p_pos_before), String(comp_chase.get("tag", ""))])
	_restore_layout()
	th_obj = _obj("threat_01")
	# 力竭：stamina 20 (<25) → F 指向树 → 拒单 M_HOLD + 给原因（exhausted_text）+ COMP_NO_STAMINA
	tables.enforce_stamina_costs = true
	runner.abort_direct("f_reset4", "f_reset4")
	player.pos = Vector2(360.0, 300.0)
	partner.pos = Vector2(400.0, 320.0)
	partner.state["stamina"] = 20.0
	partner.set_macro("M_FOLLOW")
	partner.clear_bubble()
	ticker._sync_last_stamina()
	await _frames(2)
	var tree01: WorldObject = _obj("tree_01")
	await _mouse_move(tree01.pos)
	await _frames(1)
	var comp0 := runner.compensation_log.size()
	await _key_tap(KEY_F)
	await _frames(2)
	var comp_f: Dictionary = runner.compensation_log[runner.compensation_log.size() - 1] if runner.compensation_log.size() > comp0 else {}
	var exhausted_text := String(((ev0.cfg.get("fallback", {}) as Dictionary) as Dictionary).get("exhausted_text", ""))
	ev_f["exhausted"] = {"stamina": float(partner.state["stamina"]), "comp": comp_f.duplicate(true), "macro": partner.get_macro(), "bubble_text": partner.bubble_text, "bubble_source": partner.bubble_source, "exhausted_text_cfg": exhausted_text, "f_last": il.get_last_command().duplicate(true)}
	check(String(comp_f.get("code", "")) == "COMP_NO_STAMINA" and String(comp_f.get("tag", "")) == "partner_exhausted_at_accept" and String(comp_f.get("sentence", "")) == exhausted_text and exhausted_text != "", "力竭（stamina 20 < 25）→ F 指向 tree_01 被拒：COMP_NO_STAMINA / partner_exhausted_at_accept，原因句「%s」" % exhausted_text)
	check(partner.get_macro() == "M_HOLD" and String(partner.bubble_source) == "stamina_exhausted" and partner.get_bubble_text() == exhausted_text, "干不了给原因：搭子气泡「%s」（source=stamina_exhausted）+ M_HOLD 待命" % partner.get_bubble_text())
	# 投喂 +15（吃/投喂同函数同表）
	_set_bag({"berry": 2})
	partner.state["hunger"] = 60.0
	var feed_r: Dictionary = tables.eat_food(partner.state, world.bag, "berry")
	ev_f["feed"] = feed_r.duplicate(true)
	check(bool(feed_r.get("ok", false)) and is_equal_approx(float(feed_r.get("gain", 0.0)), 15.0) and is_equal_approx(float(partner.state["hunger"]), 75.0) and int(world.bag["berry"]) == 1, "投喂：孢果 ×1 → 搭子 hunger 60→%.1f（+%.1f），包 berry 2→%d" % [float(partner.state["hunger"]), float(feed_r.get("gain", 0.0)), int(world.bag["berry"])])
	# 体力回升：脱战 2 s 后 +1.5/s（tick_once 0.5 s × 12 = 6 s 模拟）→ ≥25 可复岗
	var st_boundary_hit := false
	for i in 12:
		ticker.tick_once(0.5)
		if not st_boundary_hit and float(partner.state["stamina"]) >= 25.0:
			st_boundary_hit = true
	var st_after := float(partner.state["stamina"])
	ev_f["regen"] = {"stamina_after": snappedf(st_after, 0.01), "exhausted_now": tables.partner_exhausted(partner.state), "band": tables.partner_band(st_after)}
	check(st_after >= 25.0 and not tables.partner_exhausted(partner.state) and tables.partner_band(st_after) == "疲态", "体力回 ≥25：stamina 20→%.1f（脱战 2 s 后 +1.5/s），不再力竭（band=%s）" % [st_after, tables.partner_band(st_after)])
	# 复岗：再 F 指向 tree_01 → M_GATHER 接令并进作业
	await _mouse_move(tree01.pos)
	await _frames(1)
	await _key_tap(KEY_F)
	await _frames(2)
	var last_out: Dictionary = ai_ops.last_result.duplicate(true)
	var job_target := String(runner._job.get("entity_target", "")) if not runner._job.is_empty() else ""
	ev_f["resume"] = {"ok": bool(last_out.get("ok", false)), "macro": partner.get_macro(), "intent": runner.active_job_intent(), "job_target": job_target, "stamina": snappedf(float(partner.state["stamina"]), 0.01)}
	check(bool(last_out.get("ok", false)) and partner.get_macro() == "M_GATHER" and runner.active_job_intent() == "M_GATHER" and job_target == "tree_01", "复岗（力竭→投喂→复岗）：F 指向 tree_01 → 接令 M_GATHER（intent=%s job_target=%s）" % [runner.active_job_intent(), job_target])
	# 代搬 −12/轮（端到端）：搭子体力 80 → F 指向 tree_01 → 打完一轮 M_GATHER 作业 ok 收尾 → _finish_job → apply_partner_haul_cost 扣 −12
	await _key_tap(KEY_G)
	await _frames(2)
	runner.abort_direct("f_haul_reset", "f_haul_reset")
	_restore_layout()
	var t01_haul: WorldObject = _obj("tree_01")
	t01_haul.remaining = 1
	partner.pos = t01_haul.pos + Vector2(-40.0, 20.0)
	partner.state["stamina"] = 80.0
	partner.set_macro("M_FOLLOW")
	partner.clear_bubble()
	ticker._sync_last_stamina()
	await _frames(2)
	await _mouse_move(t01_haul.pos)
	await _frames(1)
	var jr0 := runner.job_records.size()
	await _key_tap(KEY_F)
	await _frames(2)
	var haul_ended := await _wait_until(func(): return runner._job.is_empty() and runner.job_records.size() > jr0, 20000)
	var haul_rec: Dictionary = {}
	for k in range(runner.job_records.size() - 1, -1, -1):
		if String((runner.job_records[k] as Dictionary).get("intent", "")) == "M_GATHER":
			haul_rec = runner.job_records[k]
			break
	var haul_tr: Dictionary = {}
	for te in (haul_rec.get("trace", []) as Array):
		if String((te as Dictionary).get("kind", "")) == "haul_cost":
			haul_tr = te
	ev_f["haul"] = {"ended": haul_ended, "result": String(haul_rec.get("result", "")), "reason": String(haul_rec.get("reason", "")), "trace": haul_tr.duplicate(true), "stamina_now": snappedf(float(partner.state["stamina"]), 0.01)}
	check(haul_ended and String(haul_rec.get("result", "")) == "ok" and is_equal_approx(float(haul_tr.get("cost", 0.0)), -12.0) and is_equal_approx(float(haul_tr.get("stamina_before", 0.0)) - float(haul_tr.get("stamina_after", 0.0)), 12.0), "代搬 −12/轮（端到端）：M_GATHER 作业 ok 收尾 → 搭子体力 %.2f→%.2f（Δ −%.1f，cost=%.1f）" % [float(haul_tr.get("stamina_before", 0.0)), float(haul_tr.get("stamina_after", 0.0)), float(haul_tr.get("stamina_before", 0.0)) - float(haul_tr.get("stamina_after", 0.0)), float(haul_tr.get("cost", 0.0))])
	runner.abort_direct("f_end", "f_end")
	tables.enforce_stamina_costs = false
	ev["F"] = ev_f

	# ============================================================ G. S0-10 批量复测：Q/F/G 各 20 次 + 六宏 0 Token
	print("-- G. S0-10 批量复测：Q 轮盘 / F 指向 / G 吹哨 各 20 次到位率 ≥ 80%；六宏 0 Token")
	var ev_g: Dictionary = {}
	ev0.set_enabled(false)
	threat_ai.enabled = false
	runner.abort_direct("g_reset", "g_reset")
	_set_bag({"berry": 2})
	var recs_q: Array = []
	var recs_f: Array = []
	var recs_g: Array = []
	# —— Q 轮盘 ×20（4 选项轮转：跟随 / 待命 / 回营 / 停止）
	var q_opts: Array = ["follow", "hold", "return", "stop"]
	var q_macros: Array = ["M_FOLLOW", "M_HOLD", "M_RETURN", "M_HOLD"]
	for i in 20:
		runner.abort_direct("g_q_reset", "g_q_reset")
		partner.point_move_active = false
		partner.set_macro("M_HOLD")
		partner.clear_bubble()
		player.pos = Vector2(640.0, 420.0)
		partner.pos = Vector2(640.0 + (60.0 if i % 2 == 0 else 120.0), 420.0)
		await _mouse_move(Vector2(900.0, 360.0))
		await _frames(1)
		var oi := i % 4
		var dl0 := runner.direct_log.size()
		var t0 := Time.get_ticks_msec()
		await _key_tap(KEY_Q)
		await _frames(1)
		var wopen := il.is_wheel_open()
		if not wopen:
			await _key_tap(KEY_Q)
			await _frames(1)
			wopen = il.is_wheel_open()
		await _mouse_click(_wheel_pos(oi))
		await _frames(1)
		var cmd_q: Dictionary = il.get_last_command()
		var dl_new: Dictionary = runner.direct_log[runner.direct_log.size() - 1] if runner.direct_log.size() > dl0 else {}
		var macro_now := partner.get_macro()
		var arr_ok := false
		var note := ""
		if String(q_macros[oi]) == "M_FOLLOW":
			arr_ok = await _wait_until(func(): return partner.pos.distance_to(player.pos) <= 96.0, 3000)
			note = "dist=%.1f" % partner.pos.distance_to(player.pos)
		elif String(q_macros[oi]) == "M_RETURN":
			var d0 := partner.pos.distance_to(world.HOME_POINT)
			await _wait_until(func(): return partner.pos.distance_to(world.HOME_POINT) <= 30.0, 4000)
			var d1 := partner.pos.distance_to(world.HOME_POINT)
			arr_ok = d1 <= 30.0 or (d0 - d1) >= 60.0
			note = "dhome %.0f→%.0f" % [d0, d1]
		else:
			await _frames(2)
			arr_ok = macro_now == "M_HOLD" and not partner.is_moving
			note = "hold"
		var hit_ok: bool = String(cmd_q.get("kind", "")) == "wheel" and String(cmd_q.get("target", "")) == q_opts[oi] and bool(cmd_q.get("ok", false)) and macro_now == String(q_macros[oi])
		recs_q.append({"seq": i + 1, "path": "Q", "option": q_opts[oi], "expected_macro": q_macros[oi], "macro_after": macro_now, "cmd_ok": hit_ok, "arrived": bool(hit_ok and arr_ok), "note": note, "ms": Time.get_ticks_msec() - t0, "direct_last": String(dl_new.get("intent", ""))})
		if il.is_wheel_open():
			await _key_tap(KEY_Q)
	# —— F 指向 ×20（11 个资源节点轮转）
	var f_nodes: Array = ["tree_01", "tree_02", "tree_03", "tree_04", "rock_01", "rock_02", "rock_03", "grass_01", "grass_02", "grass_03", "grass_04"]
	for i in 20:
		runner.abort_direct("g_f_reset", "g_f_reset")
		_restore_layout()
		partner.point_move_active = false
		partner.clear_bubble()
		partner.set_keep_override_px(-1.0)
		var nid := String(f_nodes[i % f_nodes.size()])
		var nobj: WorldObject = _obj(nid)
		var target_pos := nobj.pos
		partner.pos = Vector2(clampf(target_pos.x - 96.0, 48.0, 1232.0), clampf(target_pos.y + 24.0, 128.0, 616.0))
		player.pos = Vector2(clampf(partner.pos.x + 24.0, 48.0, 1232.0), clampf(partner.pos.y + 24.0, 128.0, 616.0))
		await _frames(1)
		await _mouse_move(target_pos)
		await _frames(1)
		var t_f := Time.get_ticks_msec()
		await _key_tap(KEY_F)
		await _frames(1)
		var cmd_f: Dictionary = il.get_last_command()
		var out_f: Dictionary = ai_ops.last_result.duplicate(true)
		var hold: bool = String(out_f.get("macro", "")) == "M_GATHER" and bool(out_f.get("ok", false)) and String(cmd_f.get("kind", "")) == "point" and String(cmd_f.get("target", "")) == nid and partner.get_macro() == "M_GATHER" and runner.active_job_intent() == "M_GATHER" and String(runner._job.get("entity_target", "")) == nid
		var arrived_f := await _wait_until(func(): return partner.pos.distance_to(target_pos) <= 57.0, 2500)
		recs_f.append({"seq": i + 1, "path": "F", "target": nid, "cmd_target": String(cmd_f.get("target", "")), "macro_after": partner.get_macro(), "hold_ok": hold, "arrived": bool(hold and arrived_f), "dist_px": snappedf(partner.pos.distance_to(target_pos), 0.1), "ms": Time.get_ticks_msec() - t_f})
	# —— G 吹哨 ×20
	for i in 20:
		runner.abort_direct("g_g_reset", "g_g_reset")
		partner.point_move_active = false
		partner.set_macro("M_HOLD")
		partner.reset_follow_state()        # WP9.5：tight/滞回复位（每轮独立）
		ai_ops.reset_whistle_state()        # WP9.5：清 5 s 合并窗（否则第 2 轮起 merged）
		partner.clear_bubble()
		partner.set_keep_override_px(-1.0)
		player.pos = Vector2(640.0, 420.0)
		partner.pos = Vector2(640.0 + (150.0 if i % 2 == 0 else 200.0), 420.0 + (i % 3) * 10.0)
		await _frames(1)
		var t_g := Time.get_ticks_msec()
		await _key_tap(KEY_G)
		await _frames(1)
		var cmd_g: Dictionary = il.get_last_command()
		var hold_g := String(cmd_g.get("kind", "")) == "whistle" and partner.get_macro() == "M_FOLLOW" and bool(partner.bubble_source.begins_with("whistle:"))
		var arrived_g := await _wait_until(func(): return partner.pos.distance_to(player.pos) <= 96.0, 4000)
		recs_g.append({"seq": i + 1, "path": "G", "macro_after": partner.get_macro(), "bubble_source": partner.bubble_source, "hold_ok": hold_g, "arrived": bool(hold_g and arrived_g), "dist_px": snappedf(partner.pos.distance_to(player.pos), 0.1), "ms": Time.get_ticks_msec() - t_g})
	runner.abort_direct("g_end", "g_end")
	var q_ok := 0
	for r in recs_q:
		if bool((r as Dictionary).get("arrived", false)):
			q_ok += 1
	var f_ok := 0
	for r in recs_f:
		if bool((r as Dictionary).get("arrived", false)):
			f_ok += 1
	var g_ok := 0
	for r in recs_g:
		if bool((r as Dictionary).get("arrived", false)):
			g_ok += 1
	ev_g["q"] = {"n": recs_q.size(), "arrived": q_ok, "rate": snappedf(float(q_ok) / 20.0, 0.001), "records": recs_q}
	ev_g["f"] = {"n": recs_f.size(), "arrived": f_ok, "rate": snappedf(float(f_ok) / 20.0, 0.001), "records": recs_f}
	ev_g["g"] = {"n": recs_g.size(), "arrived": g_ok, "rate": snappedf(float(g_ok) / 20.0, 0.001), "records": recs_g}
	check(q_ok >= 16, "S0-10 批量复测·轮盘 Q：到位 %d/20（≥ 16/20 = 80%%）" % q_ok)
	check(f_ok >= 16, "S0-10 批量复测·指向 F：到位 %d/20（≥ 16/20 = 80%%）" % f_ok)
	check(g_ok >= 16, "S0-10 批量复测·吹哨 G（WP9.5 冒烟口径：M_HOLD 150/200 px 非危机 → 软召回接受 + tight 到位；硬判据在 s0_partner_behavior_test）：到位 %d/20（≥ 16/20 = 80%%）" % g_ok)
	# —— 六宏 0 Token（日志无 model_call；全 src=rule tok 0/0）
	var dl_before := runner.direct_log.size()
	_restore_layout()
	var six_macro_res: Dictionary = {}
	for m in ["M_FOLLOW", "M_GATHER", "M_ATTACK", "M_RETURN", "M_FEED", "M_HOLD"]:
		var args := {"src": "rule", "where": "wp9_b3_s010_six"}
		if m == "M_GATHER":
			args["target"] = "tree_01"
		elif m == "M_ATTACK":
			args["target"] = "threat_01"
		var rr6: Dictionary = ai_ops.macro_execute(m, args)
		six_macro_res[m] = {"ok": bool(rr6.get("ok", false)), "result": String(rr6.get("result", "")), "src": String(rr6.get("src", ""))}
		await _frames(1)
		runner.abort_direct("g_six_next", "g_six_next")
		await _frames(1)
	var six_ok := six_macro_res.size() == 6
	for k in six_macro_res.keys():
		if not bool((six_macro_res[k] as Dictionary).get("ok", false)):
			six_ok = false
	var six_rule := true
	for j in range(dl_before, runner.direct_log.size()):
		var d := runner.direct_log[j] as Dictionary
		if String(d.get("src", "")) != "rule":
			six_rule = false
	var gw_stats1: Dictionary = {"model_call_rows": gw.model_call_rows if gw != null else 0}
	var mc_delta := int(gw_stats1.get("model_call_rows", 0)) - int(gw_stats0.get("model_call_rows", 0))
	var mc_lines1 := _count_log_model_calls()
	var log_model_calls: int = (mc_lines1 - mc_lines0) if (mc_lines1 >= 0 and mc_lines0 >= 0) else -1
	ev_g["six_macros"] = {"results": six_macro_res, "all_ok": six_ok, "all_src_rule": six_rule, "direct_log_n": runner.direct_log.size() - dl_before, "gw_model_call_rows_delta": mc_delta, "framework_log_model_call_lines_delta": log_model_calls, "framework_log_path": (main.log_writer.current_path if main.log_writer != null else "")}
	check(six_ok and six_rule and mc_delta == 0 and log_model_calls == 0, "六宏 0 Token：M_FOLLOW/M_GATHER/M_ATTACK/M_RETURN/M_FEED/M_HOLD 全部 ok=true、src=rule、gateway model_call_rows +%d（0）、framework_log 新增 model_call 行 %d（0）" % [mc_delta, log_model_calls])
	ev["G"] = ev_g

	# ============================================================ 写证据
	ev["meta"] = {"test": "wp9_batch3_test", "passed": passed, "failed": failed, "entities": api.count(), "overlay_configured": ov != null, "hud_day_text": hud.get_day_text(), "hud_dial_text": hud.get_dial_text()}
	var f := FileAccess.open(_out_dir().path_join("wp9_batch3_test.json"), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(ev, "  ", true))
		f.close()
	print("== WP9 BATCH3 TEST: PASS %d / FAIL %d ==" % [passed, failed])
	quit(0 if failed == 0 else 1)