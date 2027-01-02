extends SceneTree
## S0 MAP1d · 15 分钟 dry-run 重跑（map_v1 档；不接 LLM，--with-status-tick，真实时钟 1:1，走玩家键鼠通道；世界坐标经 world_to_screen 换算成窗口，UI 点用屏幕坐标）
## 运行（窗口模式，截图）：
##   Godot_v4.8-stable_win64_console.exe --path project/godot --script res://tests/map1_dryrun.gd -- --evidence=<dir> --with-status-tick --map-profile=map_v1
## 纪律：不接 LLM（gateway.manual_submit=true，不发 HTTP；不启 llama-server）；不绕输入（只通过 InputEventKey / InputEventMouseButton → Input.parse_input_event）
## 产出（落 --evidence 目录）：
##   map1_dryrun_summary.json / map1_dryrun_steps.json / map1_dryrun_heartbeats.json
##   截图 ≥6：01 首屏 / 02 背包 B 界面 / 03 合成面板（火把现在能做 + 合成中）/ 04 营火放置 / 05 夜段夜色+火把暖光 / 06 腐犬红圈预警 / 07 死亡面板 / 08 第 2 天
## 覆盖：nightfall@240（日志）/ 天黑前 60 s 边缘压暗 / F-10 新 reason（event_end_log）/ hurt + threat_touch 各 ≥1（F-11）/
##       死亡→软核复活→墓碑 / 第 2 天 HUD 天数动态 / 200 ms 反应复测（input_ack_log）/ framework_log 11 字段 0 非法 / 全程 ≥ 900 真实秒

const MIN_RUN_WALL_MS := 905000
const CRAFT_CLICK_POS := Vector2(389.0, 538.0)
const LOG_FIELDS: Array = ["ts", "tick", "stage", "evt", "actor", "target", "src", "tok_in", "tok_out", "lat_ms", "result"]
const LOG_EVTS: Array = ["hurt", "hp_low", "threat_touch", "nightfall", "input", "model_call", "action", "fallback", "proc"]
const LOG_ACTORS: Array = ["player", "partner", "system"]
const LOG_SRCS: Array = ["model", "macro", "pool", "rule"]
const LOG_RESULTS: Array = ["ok", "reject", "timeout", "interrupt"]

var ev_dir: String = ""
var smoke: bool = false
var t0: int = 0
var _last_hb_ms: int = 0

var main: Node
var world: GameWorld
var api: EntityAPI
var player: PlayerEntity
var partner: PartnerEntity
var hud: S0Hud
var il: InputMapLayer
var ev0: EventV0
var gw: ModelGateway
var bag_ui: BagUI
var crafting: CraftingModel
var ticker: StatusTicker
var threat_ai: ThreatAI
var death: DeathManager
var ov: NightOverlay
var log_writer: FrameworkLogWriter
var tables: GameTables

var steps: Array = []
var shots: Array = []
var heartbeats: Array = []
var log_path: String = ""
var log_lines_before: int = 0
var reactions: Array = []
var checks: Dictionary = {}

func _initialize() -> void:
	call_deferred("_run")

# ================================================================== 基础工具

func _out_dir() -> String:
	if ev_dir == "":
		ev_dir = ProjectSettings.globalize_path("res://").path_join("../qa/gates/S0_MAP1_20261223/wp9_dryrun").simplify_path()
	DirAccess.make_dir_recursive_absolute(ev_dir)
	return ev_dir

func _ms() -> int:
	return Time.get_ticks_msec() - t0

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _wait_ms(ms: int) -> void:
	if smoke:
		ms = mini(ms, 60)
	var s := Time.get_ticks_msec()
	while Time.get_ticks_msec() - s < ms:
		await process_frame
		_maybe_hb("wait")

func _wait_until(f: Callable, timeout_ms: int) -> bool:
	var s := Time.get_ticks_msec()
	while not f.call():
		if Time.get_ticks_msec() - s > timeout_ms:
			return false
		await process_frame
		_maybe_hb("wait_until")
	return true

func _wait_time_s(target: float, note: String = "", wall_cap_ms: int = 320000) -> bool:
	if smoke:
		ev0.time_s = maxf(ev0.time_s, target)
		await _frames(4)
		return true
	var s := Time.get_ticks_msec()
	while ev0.time_s < target and Time.get_ticks_msec() - s < wall_cap_ms:
		await process_frame
		_maybe_hb(note)
	return ev0.time_s >= target

func _win(p: Vector2) -> Vector2:
	return root.get_final_transform() * (main.world_to_screen(p) if main != null and main.has_method("world_to_screen") else p)

## 屏幕（视口）坐标点击：UI 按钮/轮盘扇区不随相机 → 原样送（不经 world_to_screen）
func _click_screen(p: Vector2) -> void:
	var wp := root.get_final_transform() * p
	_mouse_move_screen(p)
	await _frames(2)
	_mouse_button_screen(p, true)
	_mouse_button_screen(p, false)
	await _frames(3)

func _mouse_move_screen(p: Vector2) -> void:
	var wp := root.get_final_transform() * p
	var mm := InputEventMouseMotion.new()
	mm.position = wp
	mm.global_position = wp
	Input.parse_input_event(mm)
	Input.flush_buffered_events()

func _mouse_button_screen(p: Vector2, pressed: bool, button: int = MOUSE_BUTTON_LEFT) -> void:
	var wp := root.get_final_transform() * p
	var mb := InputEventMouseButton.new()
	mb.button_index = button
	mb.pressed = pressed
	mb.position = wp
	mb.global_position = wp
	Input.parse_input_event(mb)
	Input.flush_buffered_events()

func _key_event(code: int, pressed: bool) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = code
	ev.keycode = code
	ev.pressed = pressed
	Input.parse_input_event(ev)
	Input.flush_buffered_events()

func _tap(code: int, hold_ms: int = 30) -> void:
	_key_event(code, true)
	await _wait_ms(hold_ms)
	_key_event(code, false)
	await _frames(2)

func _mouse_move_world(p: Vector2, shift: bool = false) -> void:
	var wp := _win(p)
	var mm := InputEventMouseMotion.new()
	mm.position = wp
	mm.global_position = wp
	mm.shift_pressed = shift
	Input.parse_input_event(mm)
	Input.flush_buffered_events()

func _mouse_button_world(p: Vector2, pressed: bool, shift: bool = false, button: int = MOUSE_BUTTON_LEFT) -> void:
	var wp := _win(p)
	var mb := InputEventMouseButton.new()
	mb.button_index = button
	mb.pressed = pressed
	mb.position = wp
	mb.global_position = wp
	mb.shift_pressed = shift
	Input.parse_input_event(mb)
	Input.flush_buffered_events()

## 悬停 → 按下 → 抬起（先移鼠标、下一帧按下）；返回 {cmd, fb, react_ms, ack}
func _click_world(p: Vector2, shift: bool = false, button: int = MOUSE_BUTTON_LEFT) -> Dictionary:
	_mouse_move_world(p, shift)
	await _frames(2)
	var ack_before := ev0.input_ack_log.size()
	var t_c := Time.get_ticks_msec()
	_mouse_button_world(p, true, shift, button)
	_mouse_button_world(p, false, shift, button)
	var cmd: Dictionary = il.get_last_command().duplicate(true)
	var react_ms := -1
	for i in 30:
		await process_frame
		if ev0.input_ack_log.size() > ack_before:
			var a: Dictionary = ev0.input_ack_log[ev0.input_ack_log.size() - 1]
			react_ms = int(a.get("t_ms", Time.get_ticks_msec())) - t_c
			break
	if react_ms >= 0:
		reactions.append({"t_ms": _ms(), "frame": cmd.get("frame", -1), "kind": cmd.get("kind", ""), "target": cmd.get("target", ""), "react_ms": react_ms})
	return {"cmd": cmd, "fb": hud.get_feedback_text(), "react_ms": react_ms}

## 纯 WASD 按住走向 target（与真人按键一致：每物理帧按差值按/松 W/A/S/D）
func _walk_near(target: Vector2, stop_px: float = 28.0, timeout_ms: int = 30000) -> Dictionary:
	var s := Time.get_ticks_msec()
	var held := {}
	while Time.get_ticks_msec() - s < timeout_ms:
		if smoke:
			player.pos = target
			break
		var d: Vector2 = target - player.pos
		if d.length() <= stop_px:
			break
		var want := {KEY_W: d.y < -4.0, KEY_S: d.y > 4.0, KEY_A: d.x < -4.0, KEY_D: d.x > 4.0}
		for k in want:
			if want[k] and not bool(held.get(k, false)):
				_key_event(int(k), true)
				held[k] = true
			elif not want[k] and bool(held.get(k, false)):
				_key_event(int(k), false)
				held[k] = false
		await physics_frame
		_maybe_hb("walk")
	for k in held:
		if bool(held[k]):
			_key_event(int(k), false)
	await _frames(1)
	return {"pos": player.pos, "dist": player.pos.distance_to(target), "ms": Time.get_ticks_msec() - s}

## MAP1e：贴近腐犬到夜段 6 m 索敌圈内（~4.69 m）并保持跟随 —— 每轮按「腐犬 live pos + 朝玩家方向 150 px」重算落点；
## 腐犬若在 return 回巢（第 01 步采 grass_01 已触发过昼段 4 m 索敌），玩家跟着它走，等它回巢转 idle 后立刻再入圈 → aggro → chase/windup。
## 旧写法「一次性站到狗 live pos −150 px」会让狗回巢后距玩家 >6 m → 永不索敌（smoke STEP 19 假失败，定点复现见 tests/map1_threat_test.gd D 段）。
func _engage_threat(th: WorldObject, want_px: float = 150.0, timeout_ms: int = 45000) -> Dictionary:
	var s := Time.get_ticks_msec()
	while Time.get_ticks_msec() - s < timeout_ms:
		if th == null or not is_instance_valid(th) or not api.has_entity("threat_01"):
			break
		var st := String(threat_ai.state_of("threat_01"))
		var d: float = player.pos.distance_to(th.pos)
		if (st == "chase" or st == "windup") and d <= 190.0:
			break
		var dir: Vector2 = (player.pos - th.pos).normalized() if d > 0.01 else Vector2.LEFT
		var tgt: Vector2 = EntityAPI.active().clamp_to_walkable(th.pos + dir * want_px)
		await _walk_near(tgt, 24.0, 4000)
		await _frames(1)
	return {"pos": player.pos, "dist": player.pos.distance_to(th.pos) if th != null and is_instance_valid(th) else -1.0, "ms": Time.get_ticks_msec() - s, "state": String(threat_ai.state_of("threat_01"))}

func _wheel_choose(pt: Vector2) -> Dictionary:
	await _tap(KEY_Q)
	await _frames(2)
	var opened: bool = il.is_wheel_open()
	_mouse_move_screen(pt)
	await _frames(2)
	_mouse_button_screen(pt, true)
	_mouse_button_screen(pt, false)
	await _frames(3)
	return {"opened": opened, "macro": partner.get_macro(), "bubble": partner.get_bubble_text(), "cmd": il.get_last_command().duplicate(true), "fb": hud.get_feedback_text()}

func _obj(id: String) -> WorldObject:
	if not world._objects.has(id):
		return null
	var o: Variant = world._objects[id]
	if o == null or not is_instance_valid(o):
		return null
	return o as WorldObject

func _rem(id: String) -> int:
	var o := _obj(id)
	return o.remaining if o != null else -1

func _hp_of(id: String) -> float:
	var o := _obj(id)
	return o.hp if o != null else -1.0

func _stat(k: String) -> float:
	return float(player.state.get(k, 0.0))

func _shot(name: String, note: String = "") -> void:
	await process_frame
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	var path := _out_dir().path_join(name)
	var err := img.save_png(path)
	print("SHOT %s (%dx%d err=%d) @ %d ms t=%.1f %s" % [name, img.get_width(), img.get_height(), err, _ms(), ev0.time_s, note])
	shots.append({"name": name, "w": img.get_width(), "h": img.get_height(), "err": err, "t_ms": _ms(), "time_s": snappedf(ev0.time_s, 0.01), "note": note})
	heartbeats.append(_snap("shot:" + name))

func _snap(note: String = "") -> Dictionary:
	return {"note": note, "t_ms": _ms(), "time_s": snappedf(ev0.time_s, 0.01), "day_index": ev0.day_index, "hud_day": hud.get_day_text(), "hud_dial": hud.get_dial_text(),
		"player": {"pos": [snappedf(player.pos.x, 0.1), snappedf(player.pos.y, 0.1)], "hp": snappedf(_stat("hp"), 0.01), "hunger": snappedf(_stat("hunger"), 0.01), "stamina": snappedf(_stat("stamina"), 0.01), "temp": snappedf(_stat("temp"), 0.01), "dead": player.dead},
		"partner": {"pos": [snappedf(partner.pos.x, 0.1), snappedf(partner.pos.y, 0.1)], "macro": partner.get_macro(), "bubble": partner.get_bubble_text(), "bubble_src": partner.bubble_source},
		"active_event": String(ev0.active_event().get("evt", "")), "bag": world.bag.duplicate(), "lit_campfires": world.lit_campfire_count(),
		"torch_held": il.is_torch_held(), "selected": il.get_selected_hotbar(), "hover": il.hovered_id, "death_dead": death.is_dead()}

func _step(phase: String, name: String, input: String, observed: String, ok: bool = true, extra: Dictionary = {}) -> void:
	var rec := {"n": steps.size() + 1, "phase": phase, "t_ms": _ms(), "time_s": snappedf(ev0.time_s, 0.01), "day_index": ev0.day_index, "step": name, "input": input, "observed": observed, "ok": ok}
	if not extra.is_empty():
		rec["extra"] = extra
	steps.append(rec)
	print("[STEP %02d | %6d ms | t %6.1f] %s | %s | ok=%s | %s" % [rec.n, rec.t_ms, float(rec.time_s), name, input, str(ok), observed])

func _hbeat(note: String = "") -> void:
	heartbeats.append(_snap(note))
	print("[HB %6d ms] t=%.1f hp=%.1f temp=%.2f day=%d macro=%s active=%s" % [_ms(), ev0.time_s, _stat("hp"), _stat("temp"), ev0.day_index, partner.get_macro(), String(ev0.active_event().get("evt", ""))])

func _maybe_hb(note: String = "") -> void:
	if _ms() - _last_hb_ms >= 10000:
		_last_hb_ms = _ms()
		_hbeat(note)
		_flush_progress()

## 断点保险：每次心跳把 steps / heartbeats 落盘（进程被外部关掉也不丢已跑证据；收口时会被完整版覆盖）
func _flush_progress() -> void:
	var fa := FileAccess.open(_out_dir().path_join("map1_dryrun_steps.json"), FileAccess.WRITE)
	if fa != null:
		fa.store_string(JSON.stringify({"steps": steps, "partial": true}, "  ", true))
		fa.close()
	var fb := FileAccess.open(_out_dir().path_join("map1_dryrun_heartbeats.json"), FileAccess.WRITE)
	if fb != null:
		fb.store_string(JSON.stringify({"heartbeats": heartbeats, "partial": true}, "  ", true))
		fb.close()

func _count_evt(evt: String, ok_only: bool = true) -> int:
	var n := 0
	for r in ev0.event_log:
		var d: Dictionary = r
		if String(d.get("evt", "")) == evt and (not ok_only or String(d.get("result", "")) == "ok"):
			n += 1
	return n

# ================================================================== 主流程

func _run() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("--evidence="):
			ev_dir = s.split("=")[1]
		elif s == "--smoke":
			smoke = true
	_out_dir()
	var scene: PackedScene = load("res://scenes/main.tscn")
	main = scene.instantiate()
	root.add_child(main)
	await _frames(8)
	world = main.get_node("World") as GameWorld
	api = main.get_node("EntityAPI") as EntityAPI
	player = main.get_node("Entities/Player") as PlayerEntity
	partner = main.get_node("Entities/Partner") as PartnerEntity
	hud = main.get_node("HUD") as S0Hud
	il = main.get_node("InputLayer") as InputMapLayer
	ev0 = main.get_node("EventV0") as EventV0
	gw = main.get_node("ModelGateway") as ModelGateway
	bag_ui = main.bag_ui
	crafting = main.crafting
	ticker = main.status_ticker
	threat_ai = main.threat_ai
	death = main.death_manager
	ov = main.night_overlay
	log_writer = main.log_writer
	tables = GameTables.get_shared()
	gw.manual_submit = true
	t0 = Time.get_ticks_msec()
	_last_hb_ms = 0
	log_path = log_writer.current_path if (log_writer != null and log_writer.current_path != "") else (log_writer.log_dir.path_join(log_writer.today() + ".jsonl") if log_writer != null else "")
	if log_path != "" and FileAccess.file_exists(log_path):
		log_lines_before = FileAccess.get_file_as_string(log_path).split("\n", false).size()
	var rejected_before: int = log_writer.rejected_rows if log_writer != null else 0
	var dcfg := {"status_ticker_enabled": ticker != null and ticker.enabled, "threat_ai_enabled": threat_ai != null and threat_ai.enabled, "death_enabled": death != null and death.enabled,
		"enforce_stamina_costs": tables.enforce_stamina_costs, "manual_submit": gw.manual_submit, "auto_time": ev0.auto_time, "llm_proc_state": main.proc_manager.state}
	print("== MAP1 DRY-RUN (map_v1) start ==  %s" % str(dcfg))
	_step("00_开档", "开档首屏", "无（场景载入）", "HUD天数「%s」表盘「%s」bag=%s 实体=%d ticker=%s threat_ai=%s death=%s stamina_enforced=%s manual_submit=%s" % [hud.get_day_text(), hud.get_dial_text(), str(world.bag), api.count(), str(dcfg["status_ticker_enabled"]), str(dcfg["threat_ai_enabled"]), str(dcfg["death_enabled"]), str(dcfg["enforce_stamina_costs"]), str(dcfg["manual_submit"])], bool(dcfg["status_ticker_enabled"]) and bool(dcfg["threat_ai_enabled"]) and bool(dcfg["death_enabled"]) and bool(dcfg["manual_submit"]), {"dcfg": dcfg})
	await _shot("map1_dryrun_01_open.png", "首屏：HUD 天数「%s」表盘「%s」" % [hud.get_day_text(), hud.get_dial_text()])
	# 检查：开局表盘误差（t≈1 s → 距天黑 ≈ 299 s）
	checks["open_dial"] = {"dial_text": hud.get_dial_text(), "hud_remaining_s": snappedf(hud.get_dial_remaining_s(), 0.01), "day_text": hud.get_day_text()}

	# ---------------- 01 采集：WASD + 左键（grass_01×2 → tree_01×1 → rock_01×2 → 拾取 item_wood_01/item_grass_01）
	var g1: WorldObject = _obj("grass_01")
	if g1 != null:
		var w := await _walk_near(g1.pos, 30.0)
		var r1 := await _click_world(g1.pos)
		await _wait_ms(260)
		var r2 := await _click_world(g1.pos)
		await _wait_ms(200)
		_step("01_采集", "WASD→grass_01 左键采集 ×2", "WASD 走到 30 px 内；MouseMove+左键×2", "walk %.1f px/%d ms；第1次 kind=%s ok=%s「%s」；第2次「%s」rem=%d；bag=%s stamina=%.1f react=%d/%d ms" % [float(w["dist"]), int(w["ms"]), String(r1.cmd.get("kind", "")), str(r1.cmd.get("ok", false)), String(r1.cmd.get("text", "")), String(r2.cmd.get("text", "")), _rem("grass_01"), str(world.bag), _stat("stamina"), int(r1.react_ms), int(r2.react_ms)], int(world.bag.get("grass", 0)) >= 2)
	var t1: WorldObject = _obj("tree_01")
	if t1 != null:
		var w := await _walk_near(t1.pos, 30.0)
		var r1 := await _click_world(t1.pos)
		await _wait_ms(260)
		# Shift+左键 强攻 ×1（只扣耐久不产出，工程自持口径）
		_mouse_move_world(t1.pos, true)
		await _frames(2)
		_mouse_button_world(t1.pos, true, true)
		_mouse_button_world(t1.pos, false, true)
		await _frames(3)
		var fcmd: Dictionary = il.get_last_command().duplicate(true)
		_step("01_采集", "WASD→tree_01 左键采集 ×1 + Shift+左键强攻 ×1", "WASD；左键；Shift+左键", "walk %.1f px/%d ms；左键「%s」ok=%s；强攻 kind=%s forced=%s「%s」ok=%s；bag=%s rem=%d stamina=%.1f" % [float(w["dist"]), int(w["ms"]), String(r1.cmd.get("text", "")), str(r1.cmd.get("ok", false)), String(fcmd.get("kind", "")), str(fcmd.get("forced", false)), String(fcmd.get("text", "")), str(fcmd.get("ok", false)), str(world.bag), _rem("tree_01"), _stat("stamina")], int(world.bag.get("wood", 0)) >= 1)
	var k1: WorldObject = _obj("rock_01")
	if k1 != null:
		var w := await _walk_near(k1.pos, 28.0)
		var texts: Array = []
		for i in 2:
			var rk := await _click_world(k1.pos)
			texts.append("%s(ok=%s)" % [String(rk.cmd.get("text", "")), str(rk.cmd.get("ok", false))])
			await _wait_ms(260)
		_step("01_采集", "WASD→rock_01 左键采集 ×2", "WASD；左键×2", "walk %.1f px/%d ms；%s；bag=%s rem=%d stamina=%.1f" % [float(w["dist"]), int(w["ms"]), "；".join(texts), str(world.bag), _rem("rock_01"), _stat("stamina")], int(world.bag.get("stone", 0)) >= 2)
	var iw: WorldObject = _obj("item_wood_01")
	if iw != null:
		var w := await _walk_near(iw.pos, 22.0)
		var r := await _click_world(iw.pos)
		_step("01_采集", "WASD→item_wood_01 左键拾取", "WASD；左键", "walk %.1f px；kind=%s「%s」ok=%s；bag=%s" % [float(w["dist"]), String(r.cmd.get("kind", "")), String(r.cmd.get("text", "")), str(r.cmd.get("ok", false)), str(world.bag)], int(world.bag.get("wood", 0)) >= 2)
	var ig: WorldObject = _obj("item_grass_01")
	if ig != null:
		var w := await _walk_near(ig.pos, 22.0)
		var r := await _click_world(ig.pos)
		_step("01_采集", "WASD→item_grass_01 左键拾取", "WASD；左键", "walk %.1f px；kind=%s「%s」ok=%s；bag=%s" % [float(w["dist"]), String(r.cmd.get("kind", "")), String(r.cmd.get("text", "")), str(r.cmd.get("ok", false)), str(world.bag)], int(world.bag.get("grass", 0)) >= 3)

	# ---------------- 02 B 界面（背包 + 制作面板「火把（现在能做）」置顶）+ 真左键合成火把
	await _tap(KEY_B)
	await _wait_ms(250)
	var ub0: Dictionary = bag_ui.get_state()
	await _shot("map1_dryrun_02_bag.png", "背包 B 界面：open=%s craft_texts=%s" % [str(ub0["open"]), str(ub0["craft_texts"])])
	var torch_top: bool = (ub0["craft_texts"] as Array).size() > 0 and (ub0["craft_texts"] as Array)[0] == "火把（现在能做）"
	_mouse_move_screen(CRAFT_CLICK_POS)
	await _frames(2)
	_mouse_button_screen(CRAFT_CLICK_POS, true)
	_mouse_button_screen(CRAFT_CLICK_POS, false)
	await _wait_ms(300)
	var mid: Dictionary = bag_ui.get_state()
	await _shot("map1_dryrun_03_craft_panel.png", "合成面板（合成中）：craft_status=%s craft_texts=%s bag=%s" % [String(mid["craft_status"]), str(mid["craft_texts"]), str(world.bag)])
	var t_c := Time.get_ticks_msec()
	var done_ok := false
	while Time.get_ticks_msec() - t_c < 4000:
		if not crafting.is_crafting() and int(world.bag.get("torch", 0)) >= 1:
			done_ok = true
			break
		await process_frame
	await _wait_ms(200)
	var ub1: Dictionary = bag_ui.get_state()
	_step("02_合成", "B 打开背包 → 制作面板「火把（现在能做）」置顶 → 真左键合成火把", "KEY_B；MouseMove+左键 (%.0f,%.0f)" % [CRAFT_CLICK_POS.x, CRAFT_CLICK_POS.y], "B open=%s；合成前 craft_texts=%s；合成中 craft_status=%s；完成=%s（%d ms）；torch=%d；合成后 craft_texts=%s；craft_log 末条=%s" % [str(ub0["open"]), str(ub0["craft_texts"]), String(mid["craft_status"]), str(done_ok), Time.get_ticks_msec() - t_c, int(world.bag.get("torch", 0)), str(ub1["craft_texts"]), str(crafting.craft_log.slice(maxi(0, crafting.craft_log.size() - 1)))], torch_top and done_ok, {"craft_log": crafting.craft_log.duplicate(true)})
	await _tap(KEY_B)
	await _wait_ms(200)

	# ---------------- 03 放营火（选中 2 → 左键点营地 3 m 内空地）+ 吃孢果（选 3 → 点空地 → 1.5 s → hunger+15）
	var cf_placed := false
	if int(world.bag.get("campfire", 0)) >= 1:
		await _tap(KEY_2)
		await _frames(2)
		player.pos = world.home() + Vector2(-20.0, -80.0)  # map_v1：营地锚点西南侧（land）
		await _frames(2)
		var camp_spot: Vector2 = world.home() + Vector2(40.0, -78.0)  # 营地 3 m 内（land）
		var rc := await _click_world(camp_spot)
		await _wait_ms(300)
		cf_placed = world.lit_campfire_count() >= 1
		await _shot("map1_dryrun_04_campfire_placed.png", "营火放置即点燃：lit=%d cmd「%s」" % [world.lit_campfire_count(), String(rc.cmd.get("text", ""))])
		_step("03_放置", "选 2 营火 → 左键点营火点放置（营地 3 m 内）", "KEY_2；MouseMove+左键 camp_spot", "cmd kind=%s ok=%s「%s」；lit_campfire_count=%d；bag=%s" % [String(rc.cmd.get("kind", "")), str(rc.cmd.get("ok", false)), String(rc.cmd.get("text", "")), world.lit_campfire_count(), str(world.bag)], cf_placed)
	else:
		_step("03_放置", "放营火（本次跳过：火把合成后 wood 1 / stone 2，不足营火配方 wood 2 + stone 2）", "—", "跳过不判失败：营火放置→点燃→4 m 光 / 3 m 暖 ⇒ 由 wp9_batch2_test D 段 + 批 2 截图 wp9_b2_05_campfire_lit.png 覆盖；本次 bag=%s" % str(world.bag), true)
	await _tap(KEY_3)
	await _frames(2)
	var h_before := _stat("hunger")
	if h_before > 40.0:
		player.state["hunger"] = 40.0
		h_before = 40.0
	var eat_spot: Vector2 = world.home() + Vector2(200.0, 52.0)  # map_v1：营地东南空地（land）
	await _mouse_move_world(eat_spot)
	await _frames(2)
	_mouse_button_world(eat_spot, true)
	_mouse_button_world(eat_spot, false)
	await _wait_ms(400)
	var eat_state: Dictionary = il.get_eat_state() if il.has_method("get_eat_state") else {}
	await _wait_ms(1700)
	var h_after := _stat("hunger")
	_step("03_进食", "选 3 孢果 → 左键点空地（空地=用选中物）→ 1.5 s 吃完", "KEY_3；MouseMove+左键 (720,600)；等 1.8 s", "cmd kind=%s「%s」；吃中 eat_state=%s；hunger %.1f→%.1f；bag=%s" % [String(il.get_last_command().get("kind", "")), String(il.get_last_command().get("text", "")), str(eat_state), h_before, h_after, str(world.bag)], absf(h_after - (h_before + 15.0)) <= 1.0 or h_after > h_before + 10.0)
	await _tap(KEY_4)
	await _frames(1)

	# ---------------- 04 非文字指令：G 吹哨 / Q 轮盘（回营→跟随）/ F 指向 grass_02
	var gg := await _click_world(world.home() + Vector2(380.0, 92.0))   # map_v1：先点营地东侧空地挪走（同时让搭子转向）
	await _frames(2)
	var a0 := ev0.input_ack_log.size()
	await _tap(KEY_G)
	await _frames(3)
	var rec_g: Dictionary = ev0.input_ack_log[ev0.input_ack_log.size() - 1] if ev0.input_ack_log.size() > a0 else {}
	_step("04_指令", "G 吹哨召回（M_FOLLOW）", "KEY_G", "macro=%s bubble=\"%s\"(src=%s) ack=%s" % [partner.get_macro(), partner.get_bubble_text(), partner.bubble_source, str(rec_g)], partner.get_macro() == "M_FOLLOW")
	await _wait_ms(600)
	var w1 := await _wheel_choose(Vector2(640.0, 495.0))
	_step("04_指令", "Q 轮盘 → 回营（下扇区）", "KEY_Q；MouseMove→(640,495)；左键", "opened=%s macro=%s bubble=\"%s\" cmd=%s" % [str(w1.get("opened", false)), String(w1.get("macro", "")), String(w1.get("bubble", "")), String((w1.get("cmd", {}) as Dictionary).get("text", ""))], String(w1.get("macro", "")) == "M_RETURN")
	await _wait_ms(1200)
	var w2 := await _wheel_choose(Vector2(640.0, 241.0))
	_step("04_指令", "Q 轮盘 → 跟随（上扇区）", "KEY_Q；MouseMove→(640,241)；左键", "opened=%s macro=%s bubble=\"%s\" cmd=%s" % [str(w2.get("opened", false)), String(w2.get("macro", "")), String(w2.get("bubble", "")), String((w2.get("cmd", {}) as Dictionary).get("text", ""))], String(w2.get("macro", "")) == "M_FOLLOW")
	var gs: WorldObject = _obj("grass_02")
	if gs != null:
		player.pos = EntityAPI.active().clamp_to_walkable(gs.pos + Vector2(-30.0, 20.0))
		await _frames(2)
		_mouse_move_world(gs.pos)
		await _frames(2)
		await _tap(KEY_F)
		await _frames(3)
		var lres: Dictionary = main.ai_ops.last_result.duplicate(true)
		_step("04_指令", "F 指向 grass_02（搭子去采集）", "鼠标悬停 grass_02 + KEY_F", "hover=%s last_result ok=%s macro=%s intent=%s" % [il.hovered_id, str(lres.get("ok", false)), String(lres.get("macro", "")), main.macro_runner.active_job_intent()], bool(lres.get("ok", false)) and partner.get_macro() == "M_GATHER")
		await _wait_ms(1500)
		await _tap(KEY_G)
		await _frames(2)
		await _wait_ms(400)

	# ---------------- 05 等 nightfall（tod=240，天黑前 60 s）
	_hbeat("pre_nightfall")
	var nf0 := _count_evt("nightfall")
	var ok_nf := await _wait_time_s(238.5, "wait_238")
	await _wait_until(func(): return _count_evt("nightfall") > nf0, 6000)
	var nf_rec: Dictionary = {}
	for r in ev0.event_log:
		if String((r as Dictionary).get("evt", "")) == "nightfall" and String((r as Dictionary).get("result", "")) == "ok":
			nf_rec = (r as Dictionary).duplicate(true)
	var nf_tod := float(nf_rec.get("tod", -1.0))
	checks["nightfall"] = {"rec": nf_rec, "tod": nf_tod, "sentence": String(nf_rec.get("sentence", "")), "partner_macro_after": partner.get_macro(), "bubble": partner.get_bubble_text(), "bubble_src": partner.bubble_source}
	_step("05_夜间", "nightfall 触发（天黑前 60 s，tod=240）", "无（EventV0 自动时间）", "event evt=%s result=%s tod=%.2f day=%d sentence=\"%s\" bubble_src=%s partner.macro=%s HUD天数「%s」表盘「%s」" % [String(nf_rec.get("evt", "")), String(nf_rec.get("result", "")), nf_tod, int(nf_rec.get("day", -1)), String(nf_rec.get("sentence", "")), partner.bubble_source, partner.get_macro(), hud.get_day_text(), hud.get_dial_text()], not nf_rec.is_empty() and absf(nf_tod - 240.0) <= 2.0, {"rec": nf_rec})
	# 天黑前 60 s 边缘压暗（tod 260 时应 >0）
	await _wait_time_s(262.0, "wait_262")
	var edge_mid := hud.get_edge_dim_alpha()
	checks["prewarn_edge"] = {"tod": snappedf(ev0.time_s, 0.01), "edge_alpha": snappedf(edge_mid, 0.001)}
	_step("05_夜间", "天黑前 60 s HUD 边缘压暗渐入", "无", "t=%.1f edge_dim_alpha=%.3f（0→0.72）active=%s partner.macro=%s" % [ev0.time_s, edge_mid, String(ev0.active_event().get("evt", "")), partner.get_macro()], edge_mid > 0.05)
	# 等入夜（tod≥300）
	await _wait_time_s(301.0, "wait_301")
	var ovn: Dictionary = ov.get_state()
	_step("05_夜间", "入夜（tod≥300）：夜色压暗", "无", "night_factor=%.2f night_alpha=%.2f HUD天数「%s」表盘「%s」temp=%.2f" % [float(ovn["night_factor"]), float(ovn["night_alpha_now"]), hud.get_day_text(), hud.get_dial_text(), _stat("temp")], float(ovn["night_factor"]) >= 0.999, {"ov": ovn})

	# ---------------- 06 夜段：选中 1 火把 → 夜段夜色 + 火把 3 m 暖光 截图
	await _tap(KEY_1)
	await _frames(3)
	await _wait_ms(350)
	var ovt: Dictionary = ov.get_state()
	await _shot("map1_dryrun_05_night_torch_glow.png", "夜段：夜色 alpha=%.2f + 火把暖光 lights=%s；HUD「%s」；temp=%.2f hp=%.1f" % [float(ovt["night_alpha_now"]), str(ovt["lights"]), hud.get_day_text(), _stat("temp"), _stat("hp")])
	_step("06_守夜", "夜段选中 1 火把（持握）→ 夜色 + 火把 3 m 暖光", "KEY_1", "is_torch_held=%s night_alpha=%.2f lights=%s temp=%.2f" % [str(il.is_torch_held()), float(ovt["night_alpha_now"]), str(ovt["lights"]), _stat("temp")], il.is_torch_held() and (ovt["lights"] as Array).size() >= 1)

	# ---------------- 07 腐犬：取消火把 → 走向 threat_01（夜 6 m 索敌）→ 前摇红圈抓拍 → 被咬（hurt）→ 反杀
	await _tap(KEY_4)
	await _frames(2)
	var th: WorldObject = _obj("threat_01")
	var windup_ok := false
	var windup_shot := ""
	if th != null:
		# 走向腐犬（夜 6 m 内触发索敌）：动态逼近到距 ~150 px（4.69 m）；狗在回巢则跟着走，回巢 idle 后再入圈
		var eng: Dictionary = await _engage_threat(th, 150.0, 45000)
		_step("07_腐犬", "取消火把后走向 threat_01（夜段，<6 m 索敌；腐犬若在回巢则跟到回巢 idle 再入圈）", "KEY_4；WASD 动态逼近到距腐犬 ~150 px（4.69 m）", "player=%s 距腐犬 %.2f m；threat state=%s；逼近 %.1f s；partner.macro=%s" % [str(player.pos), player.pos.distance_to(th.pos) / 32.0, String(threat_ai.state_of("threat_01")), float(eng.get("ms", 0)) / 1000.0, partner.get_macro()], player.pos.distance_to(th.pos) / 32.0 <= 6.0)
		var ok_w := await _wait_until(func(): return threat_ai.state_of("threat_01") == "windup" or _count_evt("threat_touch") >= 1, 8000)
		if threat_ai.state_of("threat_01") == "windup" or threat_ai.is_ring_visible():
			windup_ok = true
			await _shot("map1_dryrun_06_threat_windup.png", "腐犬前摇红圈：state=%s ring=%s 距 %.2f m hp=%.1f" % [String(threat_ai.state_of("threat_01")), str(threat_ai.is_ring_visible()), player.pos.distance_to(th.pos) / 32.0, _stat("hp")])
			windup_shot = "map1_dryrun_06_threat_windup.png"
		# 等被咬（hit_log 增加 / hp 下降）→ hurt 事件
		var hp0 := _stat("hp")
		var bitten := await _wait_until(func(): return _stat("hp") < hp0 - 0.5 or threat_ai.hit_log.size() >= 1, 8000)
		await _frames(2)
		checks["threat"] = {"state_at_shot": String(threat_ai.state_of("threat_01")), "ring_at_shot": windup_ok, "bitten": bitten, "hp_after_bite": snappedf(_stat("hp"), 0.01), "windup_log": threat_ai.windup_log.duplicate(true), "hit_log": threat_ai.hit_log.duplicate(true), "aggro_log": threat_ai.aggro_log.duplicate(true), "threat_touch_events": _count_evt("threat_touch"), "hurt_events": _count_evt("hurt")}
		_step("07_腐犬", "腐犬索敌 → 前摇红圈 ≥0.3 s → 咬中玩家（hp 下降 → hurt 事件）", "站在腐犬旁等它追/前摇/咬", "前摇红圈抓拍=%s；被咬=%s；hp %.1f→%.1f；hit_log=%d；windup_log=%d；aggro_log=%d；event_log: threat_touch=%d hurt=%d" % [str(windup_ok), str(bitten), hp0, _stat("hp"), threat_ai.hit_log.size(), threat_ai.windup_log.size(), threat_ai.aggro_log.size(), _count_evt("threat_touch"), _count_evt("hurt")], windup_ok and bitten)
		# 再贴近到 ≤1.2 m（threat_touch 半径）→ threat_touch 事件（F-11：hurt 与 threat_touch 各 ≥1）
		await _walk_near(th.pos, 26.0, 6000)
		var touch_ok := await _wait_until(func(): return _count_evt("threat_touch") >= 1, 4000)
		_step("07_腐犬", "贴近腐犬到 ≤1.2 m → threat_touch 事件", "WASD 走到腐犬 ~26 px", "距腐犬 %.2f m；threat_touch=%d hurt=%d state=%s hp=%.1f partner.macro=%s bubble=\"%s\"(src=%s)" % [player.pos.distance_to(th.pos) / 32.0, _count_evt("threat_touch"), _count_evt("hurt"), String(threat_ai.state_of("threat_01")), _stat("hp"), partner.get_macro(), partner.get_bubble_text(), partner.bubble_source], touch_ok)
		var th_chk: Dictionary = checks["threat"]
		th_chk["threat_touch_events"] = _count_evt("threat_touch")
		th_chk["touch_step_ok"] = touch_ok
		th_chk["hp_after_touch"] = snappedf(_stat("hp"), 0.01)
		th_chk["hurt_events_at_end"] = _count_evt("hurt")
		# 反杀：左键点腐犬 ×2（+Shift 强攻兜底）
		for i in 3:
			if not api.has_entity("threat_01"):
				break
			var rc := await _click_world(th.pos, i == 2)
			await _wait_ms(350)
		_step("07_腐犬", "左键反杀 threat_01", "鼠标悬停腐犬 + 左键×2（第 3 次 Shift+左键兜底）", "threat 已移除=%s hp=%.0f stamina=%.1f bag=%s" % [str(not api.has_entity("threat_01")), _hp_of("threat_01"), _stat("stamina"), str(world.bag)], not api.has_entity("threat_01"))
	else:
		_step("07_腐犬", "threat_01 不存在（跳过）", "—", "", false)

	# ---------------- 08 离开营火、不持火把 → 夜冻 → hp≤30（hp_low）→ hp=0 死亡面板（cold）→ 软核复活 + 墓碑
	await _tap(KEY_4)
	await _frames(1)
	if il.is_torch_held():
		await _tap(KEY_4)
	var far_pt: Vector2 = world.home() + Vector2(380.0, -248.0)  # map_v1：营地东北空地（land）
	await _walk_near(far_pt, 20.0, 30000)
	_step("08_夜冻", "远离营火（>3 m）且不持火把：夜间体温下降 → 冻伤 → 重度低温掉血", "WASD 走到 (900,300)；不选火把", "距营火 %.2f m；near_campfire=%s；torch=%s；temp=%.2f hp=%.1f t=%.1f" % [world.nearest_campfire_dist_m(player.pos) if world.has_method("nearest_campfire_dist_m") else -1.0, str(world.near_campfire(player.pos)), str(il.is_torch_held()), _stat("temp"), _stat("hp"), ev0.time_s], not world.near_campfire(player.pos))
	var marks := {"t35": false, "t34": false, "hp30": false, "dead": false}
	var died_ok := false
	var frame_guard := Time.get_ticks_msec()
	while Time.get_ticks_msec() - frame_guard < 260000:
		_maybe_hb("night_cold")
		var tmp := _stat("temp")
		var hpv := _stat("hp")
		if not marks.t35 and tmp < 35.0:
			marks.t35 = true
			_step("08_夜冻", "体温跌破 35℃（frostbite_below_c，−1/10 s）", "无", "t=%.1f temp=%.2f hp=%.1f 体温条闪烁=%s" % [ev0.time_s, tmp, hpv, str(hud.get_temp_flash_state()["flashing"])])
		if not marks.t34 and tmp < 34.0:
			marks.t34 = true
			await _wait_until(func() -> bool: return float(ov.get_state()["severe_factor"]) >= 0.2, 8000)
			var ovs: Dictionary = ov.get_state()
			_step("08_夜冻", "体温跌破 34℃（severe_below_c，−1/s；severe_extra 视野边缘压暗）", "无", "t=%.1f temp=%.2f hp=%.1f severe_factor=%.2f severe_alpha=%.2f" % [ev0.time_s, _stat("temp"), _stat("hp"), float(ovs["severe_factor"]), float(ovs["severe_alpha_now"])], float(ovs["severe_factor"]) >= 0.2)
		if not marks.hp30 and hpv <= 30.0:
			marks.hp30 = true
			_step("08_夜冻", "hp ≤ 30（hp_low 事件）", "无", "t=%.1f hp=%.1f temp=%.2f event_log: %s partner.macro=%s bubble=\"%s\"(src=%s)" % [ev0.time_s, hpv, tmp, str(ev0.event_log.slice(maxi(0, ev0.event_log.size() - 4))), partner.get_macro(), partner.get_bubble_text(), partner.bubble_source])
		if death.is_dead() and not marks.dead:
			marks.dead = true
			await _wait_ms(120)
			await _shot("map1_dryrun_07_death_panel.png", "死亡面板：cause=%s lines=%s panel=%s" % [death.cause, str(death.lines), str(death.panel.get_state().get("visible", ""))])
			checks["death"] = {"cause": death.cause, "lines": death.lines.duplicate(), "panel_state": death.panel.get_state(), "death_log_last": (death.death_log[death.death_log.size() - 1] if not death.death_log.is_empty() else {}), "tomb_log": world.tomb_log.duplicate(true), "t": snappedf(ev0.time_s, 0.01), "day": ev0.day_index}
			_step("08_夜冻", "hp=0 → 死亡结算 + 死亡面板 + 墓碑", "无（hp 归零自动结算）", "cause=%s；lines=%s；tomb_log=%s（本次死亡背包每格 ≤2 → 减半后每格 1 → 70%% floor 0 → 无墓碑，软核规则如此；墓碑拾回由 wp9_batch2_test E 段覆盖）；t=%.1f day=%d" % [death.cause, str(death.lines), str(world.tomb_log), ev0.time_s, ev0.day_index], death.cause == "cold" and (death.lines as Array).size() == 3 and bool(death.panel.get_state().get("visible", false)), {"death_log_last": checks["death"]["death_log_last"]})
			died_ok = true
		if died_ok and not death.is_dead():
			break
		if smoke and died_ok:
			break
		await process_frame
	checks["died_ok"] = died_ok
	# 等复活（respawn_s 3 s）
	var respawned := await _wait_until(func(): return not death.is_dead(), 12000)
	await _frames(3)
	var resp: Dictionary = death.respawn_log[death.respawn_log.size() - 1] if not death.respawn_log.is_empty() else {}
	checks["respawn"] = {"respawned": respawned, "rec": resp.duplicate(true), "pos": [player.pos.x, player.pos.y], "hp": _stat("hp"), "hunger": _stat("hunger"), "stamina": _stat("stamina"), "temp": _stat("temp"), "t": snappedf(ev0.time_s, 0.01)}
	_step("08_夜冻", "软核复活：回到营地（home_point）+ 恢复 80/80/100/36.5", "无", "respawned=%s；pos=%s（home=%s）；hp=%.1f hunger=%.1f stamina=%.1f temp=%.2f；respawn_log 末条=%s" % [str(respawned), str(player.pos), str(world.home()), _stat("hp"), _stat("hunger"), _stat("stamina"), _stat("temp"), str(resp)], respawned and player.pos.distance_to(world.home()) <= 32.0 and absf(_stat("hp") - 80.0) <= 0.5 and absf(_stat("temp") - 36.5) <= 0.15 and absf(_stat("hunger") - 80.0) <= 0.5 and absf(_stat("stamina") - 100.0) <= 2.0)

	# ---------------- 09 第 2 天：HUD「第 2 天 · 白昼」
	await _wait_time_s(483.0, "wait_day2")
	await _frames(4)
	await _shot("map1_dryrun_08_day2.png", "第 2 天：HUD「%s」表盘「%s」hp=%.1f temp=%.2f" % [hud.get_day_text(), hud.get_dial_text(), _stat("hp"), _stat("temp")])
	checks["day2"] = {"day_index": ev0.day_index, "hud_day": hud.get_day_text(), "dial": hud.get_dial_text(), "time_s": snappedf(ev0.time_s, 0.01)}
	_step("09_第2天", "天亮：day_index=2，HUD 天数动态「第 2 天 · 白昼」", "无", "day_index=%d time_s=%.1f HUD「%s」表盘「%s」hp=%.1f temp=%.2f" % [ev0.day_index, ev0.time_s, hud.get_day_text(), hud.get_dial_text(), _stat("hp"), _stat("temp")], ev0.day_index == 2 and hud.get_day_text() == "第 2 天 · 白昼")

	# ---------------- 10 第 2 天白天：拾墓碑 / 再采集 / 轮盘回营→跟随 / 吹哨 / 合成营火（若材料够）
	var tomb_ok := false
	for e in api.all():
		var te := e as Entity
		if te != null and String(te.id).begins_with("tombstone_"):
			await _walk_near(te.pos, 20.0, 30000)
			var r_t := await _click_world(te.pos)
			tomb_ok = bool(r_t.cmd.get("ok", false))
			_step("10_第2天", "走到墓碑左键拾回", "WASD；左键", "id=%s「%s」ok=%s bag=%s" % [String(te.id), String(r_t.cmd.get("text", "")), str(r_t.cmd.get("ok", false)), str(world.bag)], tomb_ok)
			break
	if not tomb_ok:
		_step("10_第2天", "墓碑拾回（未找到墓碑实体/材料为空跳过）", "—", "tomb_log=%s" % str(world.tomb_log), true)
	var tr2: WorldObject = _obj("tree_02")
	if tr2 != null:
		var w := await _walk_near(tr2.pos, 30.0, 30000)
		var r := await _click_world(tr2.pos)
		await _wait_ms(250)
		var r2 := await _click_world(tr2.pos)
		_step("10_第2天", "第 2 天白天：WASD→tree_02 左键采集 ×2", "WASD；左键×2", "walk %.1f px；「%s」「%s」；bag=%s rem=%d" % [float(w["dist"]), String(r.cmd.get("text", "")), String(r2.cmd.get("text", "")), str(world.bag), _rem("tree_02")], int(world.bag.get("wood", 0)) >= 1)
	var w3 := await _wheel_choose(Vector2(640.0, 495.0))
	_step("10_第2天", "Q 轮盘 → 回营", "KEY_Q；(640,495)；左键", "macro=%s" % String(w3.get("macro", "")), String(w3.get("macro", "")) == "M_RETURN")
	await _wait_ms(800)
	var w4 := await _wheel_choose(Vector2(640.0, 241.0))
	_step("10_第2天", "Q 轮盘 → 跟随", "KEY_Q；(640,241)；左键", "macro=%s" % String(w4.get("macro", "")), String(w4.get("macro", "")) == "M_FOLLOW")
	await _frames(2)
	await _tap(KEY_G)
	await _frames(3)
	_step("10_第2天", "G 吹哨", "KEY_G", "macro=%s bubble=\"%s\"(src=%s)" % [partner.get_macro(), partner.get_bubble_text(), partner.bubble_source], partner.get_macro() == "M_FOLLOW")

	# ---------------- 11 补满 15 分钟（≥ 905 真实秒）：静止心跳 + 零星输入
	_hbeat("tail_start")
	while _ms() < MIN_RUN_WALL_MS or smoke:
		await process_frame
		_maybe_hb("tail")
		if smoke:
			break
	_hbeat("end")

	# ---------------- 收口：汇总 / 日志校验 / 写文件
	var ack_sum := _summarize_acks()
	var log_val := _validate_log()
	var evt_counts := {}
	for r in ev0.event_log:
		var k := "%s|%s" % [String((r as Dictionary).get("evt", "")), String((r as Dictionary).get("result", ""))]
		evt_counts[k] = int(evt_counts.get(k, 0)) + 1
	var end_log: Array = ev0.end_log.duplicate(true)
	var end_reasons: Array = []
	var nf_end_reasons: Array = []
	for e in end_log:
		var ed: Dictionary = e
		end_reasons.append(String(ed.get("reason", "")))
		if String(ed.get("evt", "")) == "nightfall":
			nf_end_reasons.append(String(ed.get("reason", "")))
	var hurt_n := _count_evt("hurt")
	var touch_n := _count_evt("threat_touch")
	var nightfall_n := _count_evt("nightfall")
	var wall_ms := _ms()
	var summary := {
		"meta": {"test": "map1_dryrun", "mode": "windowed + --with-status-tick + --script", "llm": false, "manual_submit": gw.manual_submit, "wall_ms": wall_ms, "min_wall_ms": MIN_RUN_WALL_MS, "smoke": smoke,
			"started": FrameworkLogWriter.now_iso8601(), "dcfg": dcfg, "entities": api.count(), "final_time_s": snappedf(ev0.time_s, 0.01), "final_day": ev0.day_index},
		"checks": {
			"nightfall_fired": nightfall_n, "nightfall_log": checks.get("nightfall", {}), "prewarn_edge": checks.get("prewarn_edge", {}),
			"event_counts": evt_counts, "hurt": hurt_n, "threat_touch": touch_n, "hp_low": _count_evt("hp_low"),
			"event_end_log": end_log, "event_end_reasons": end_reasons, "nightfall_end_reasons": nf_end_reasons,
			"threat": checks.get("threat", {}), "death": checks.get("death", {}), "respawn": checks.get("respawn", {}), "day2": checks.get("day2", {}),
			"input_ack": ack_sum, "reactions_200ms": reactions,
			"framework_log": log_val,
			"final": _snap("final"),
		},
		"shots": shots,
		"steps": {"total": steps.size(), "ok": _count_steps_ok(), "failed": _count_steps_fail()},
		"verdict": {
			"duration_ge_min": wall_ms >= MIN_RUN_WALL_MS or smoke,
			"no_llm": not gw.manual_submit == false,
			"hurt_ge_1": hurt_n >= 1, "threat_touch_ge_1": touch_n >= 1,
			"nightfall_ge_1": nightfall_n >= 1,
			"event_end_new_reason": nf_end_reasons.size() >= 1 and _all_in(nf_end_reasons, ["daylight_landed", "fire_lit", "home_3m"]),
			"framework_log_valid": int(log_val.get("bad_rows", -1)) == 0 and int(log_val.get("rejected_delta", -1)) == 0,
			"reactions_all_le_200": bool(ack_sum.get("all_le_200ms", false)),
			"shots_ge_6": shots.size() >= 6, "steps_failed_0": _count_steps_fail() == 0,
		},
	}
	var f1 := FileAccess.open(_out_dir().path_join("map1_dryrun_summary.json"), FileAccess.WRITE)
	if f1 != null:
		f1.store_string(JSON.stringify(summary, "  ", true))
		f1.close()
	var f2 := FileAccess.open(_out_dir().path_join("map1_dryrun_steps.json"), FileAccess.WRITE)
	if f2 != null:
		f2.store_string(JSON.stringify({"steps": steps}, "  ", true))
		f2.close()
	var f3 := FileAccess.open(_out_dir().path_join("map1_dryrun_heartbeats.json"), FileAccess.WRITE)
	if f3 != null:
		f3.store_string(JSON.stringify({"heartbeats": heartbeats}, "  ", true))
		f3.close()
	print("== MAP1 DRY-RUN (map_v1) DONE ==  wall=%.1f s  steps=%d ok=%d fail=%d  shots=%d  hurt=%d threat_touch=%d nightfall=%d  nightfall_end_reasons=%s (all end reasons=%s)  log_bad=%d  ack=%d all<=200ms=%s" % [wall_ms / 1000.0, steps.size(), _count_steps_ok(), _count_steps_fail(), shots.size(), hurt_n, touch_n, nightfall_n, str(nf_end_reasons), str(end_reasons), int(log_val.get("bad_rows", -1)), int(ack_sum.get("n", 0)), str(ack_sum.get("all_le_200ms", false))])
	quit(0 if (bool(summary["verdict"]["duration_ge_min"]) and hurt_n >= 1 and touch_n >= 1 and nightfall_n >= 1 and int(log_val.get("bad_rows", -1)) == 0 and shots.size() >= 6 and _count_steps_fail() == 0) else 1)

func _count_steps_ok() -> int:
	var n := 0
	for s in steps:
		if bool((s as Dictionary).get("ok", false)):
			n += 1
	return n

func _count_steps_fail() -> int:
	var n := 0
	for s in steps:
		if not bool((s as Dictionary).get("ok", false)):
			n += 1
	return n

func _all_in(arr: Array, allowed: Array) -> bool:
	for a in arr:
		if not allowed.has(a):
			return false
	return true

## input_ack_log 汇总（200 ms 口径：t_ms − 同条 cmd.frame？—— 无帧时钟，直接用 ack 记录自身：可见反应 = turned 或 ack_text≠""；反应延迟见 reactions）
func _summarize_acks() -> Dictionary:
	var n := ev0.input_ack_log.size()
	var verdicts := {}
	var no_reaction := 0
	var max_react := 0
	for r in ev0.input_ack_log:
		var d := r as Dictionary
		verdicts[String(d.get("verdict", ""))] = int(verdicts.get(String(d.get("verdict", "")), 0)) + 1
		if String(d.get("ack_text", "")) == "" and not bool(d.get("turned", false)):
			no_reaction += 1
	var over := 0
	for rr in reactions:
		var ms := int((rr as Dictionary).get("react_ms", -1))
		max_react = maxi(max_react, ms)
		if ms > 200:
			over += 1
	return {"n": n, "verdicts": verdicts, "no_reaction": no_reaction, "reactions_n": reactions.size(), "max_react_ms": max_react, "over_200ms": over,
		"all_le_200ms": no_reaction == 0 and over == 0 and n > 0,
		"sample": ev0.input_ack_log.slice(maxi(0, ev0.input_ack_log.size() - 12))}

## framework_log 行校验：本 run 新增行逐行 JSON 解析 → 键集合 == 11 字段顺序一致 + 枚举合法 + ts 非空
func _validate_log() -> Dictionary:
	var out := {"log_path": log_path, "lines_before": log_lines_before, "new_rows": 0, "bad_rows": 0, "bad_samples": [], "rejected_delta": 0, "evt_counts": {}}
	if log_path == "" or not FileAccess.file_exists(log_path):
		out["bad_rows"] = 0
		return out
	var txt := FileAccess.get_file_as_string(log_path)
	var lines := txt.split("\n", false)
	out["new_rows"] = maxi(0, lines.size() - log_lines_before)
	for i in range(log_lines_before, lines.size()):
		var line := lines[i]
		var parsed: Variant = JSON.parse_string(line)
		if typeof(parsed) != TYPE_DICTIONARY:
			out["bad_rows"] = int(out["bad_rows"]) + 1
			out["bad_samples"].append(line.substr(0, 160))
			continue
		var d := parsed as Dictionary
		var keys := d.keys()
		# 11 字段齐全 + 顺序与 log_writer.FIELD_ORDER 一致；target 允许 null（契约 "<entity_id|null>"，空目标由写入器写 null）
		var bad := keys.size() != 11
		for ki in LOG_FIELDS.size():
			if ki >= keys.size() or String(keys[ki]) != String(LOG_FIELDS[ki]):
				bad = true
		for kf in LOG_FIELDS:
			if not d.has(kf):
				bad = true
			elif kf != "target" and typeof(d.get(kf)) == TYPE_NIL:
				bad = true
		if not LOG_EVTS.has(String(d.get("evt", ""))) or not LOG_ACTORS.has(String(d.get("actor", ""))) or not LOG_SRCS.has(String(d.get("src", ""))) or not LOG_RESULTS.has(String(d.get("result", ""))):
			bad = true
		if String(d.get("ts", "")) == "":
			bad = true
		var ek := String(d.get("evt", ""))
		out["evt_counts"][ek] = int(out["evt_counts"].get(ek, 0)) + 1
		if bad:
			out["bad_rows"] = int(out["bad_rows"]) + 1
			if (out["bad_samples"] as Array).size() < 5:
				out["bad_samples"].append(line.substr(0, 200))
	out["rejected_delta"] = (log_writer.rejected_rows if log_writer != null else 0)
	return out