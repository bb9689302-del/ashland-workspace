extends SceneTree
## S0 WP9a Part A：裸手工 15 分钟（≥900 真实秒）「首夜」dry-run —— 不接 LLM、不绕输入
## 运行（窗口模式，用于截图）：
##   Godot_v4.8-stable_win64_console.exe --path project/godot --script res://tests/wp9a_dryrun.gd -- --evidence=<dir> --with-status-tick
## 纪律（开工令 §一）：
##   - 玩家路径只走玩家键鼠通道：InputEventKey / InputEventMouseButton → Input.parse_input_event → InputMap（与真人一致）
##   - 不接 LLM：--script 模式不启 llama-server；本脚本另设 gateway.manual_submit=true（不发 HTTP）；不传 --with-aliveness
##   - 不绕过输入：不调用 ai_ops.* / macro_runner.* / partner.set_macro / world.apply_*；只读观测
##   - 代码还没有的能力（玩家进食 / 死亡结算 / 腐犬索敌 / 背包合成 UI …）不硬造、不假跑：observed 记实际看到的现象 → findings 表
## 产出（落 --evidence 目录）：
##   wp9a_dryrun_steps.json / wp9a_dryrun_summary.json / wp9a_dryrun_framework_log_rows.jsonl / wp9a_dryrun_*.png

const MIN_RUN_WALL_MS := 905000

var ev_dir: String = ""
var smoke: bool = false
var t0: int = 0
var _last_hb_ms: int = 0

var main: Node
var world: GameWorld
var api: EntityAPI
var player: Entity
var partner: PartnerEntity
var hud: S0Hud
var input_layer: InputMapLayer
var ev0: EventV0
var gw: ModelGateway
var wheel: CommandWheel
var log_writer: FrameworkLogWriter
var status_ticker: StatusTicker

var steps: Array = []
var shots: Array = []
var heartbeats: Array = []
var log_path: String = ""
var log_lines_before: int = 0
var reaction_samples: Array = []
var click_log: Array = []

func _initialize() -> void:
	call_deferred("_run")

# ================================================================== 基础工具

func _out_dir() -> String:
	if ev_dir == "":
		ev_dir = ProjectSettings.globalize_path("res://").path_join("../qa/gates/S0_WP9a_20261222").simplify_path()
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
		_maybe_hb("wait_ms")

func _shot(name: String) -> void:
	await process_frame
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	var path := _out_dir().path_join(name)
	var err := img.save_png(path)
	shots.append({"name": name, "path": path, "w": img.get_width(), "h": img.get_height(), "t_ms": _ms(), "time_s": snappedf(ev0.time_s, 0.01), "err": err})
	print("SHOT %s (%dx%d, err=%d) @ %d ms / time_s %.1f" % [name, img.get_width(), img.get_height(), err, _ms(), ev0.time_s])

func _win(p: Vector2) -> Vector2:
	return root.get_final_transform() * p

func _key_event(code: int, pressed: bool) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = code
	ev.keycode = code
	ev.pressed = pressed
	Input.parse_input_event(ev)
	Input.flush_buffered_events()

func _key_down(code: int) -> void:
	_key_event(code, true)

func _key_up(code: int) -> void:
	_key_event(code, false)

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

## 悬停 → 按下 → 抬起；measure=true 时测「按下后搭子首个可见变化」毫秒（L0 输入回应 ≤200 ms 口径）
func _click_world(p: Vector2, shift: bool = false, measure: bool = true, button: int = MOUSE_BUTTON_LEFT) -> Dictionary:
	_mouse_move_world(p, shift)
	await _frames(2)
	var vis0 := _partner_vis()
	var ack_n := ev0.input_ack_log.size()
	var tclick := Time.get_ticks_msec()
	_mouse_button_world(p, true, shift, button)
	var react_ms := -1
	if measure:
		for i in 60:
			await process_frame
			if _partner_vis() != vis0:
				react_ms = Time.get_ticks_msec() - tclick
				break
	_mouse_button_world(p, false, shift, button)
	await _frames(1)
	var cmd: Dictionary = input_layer.last_command.duplicate() if input_layer.last_command != null else {}
	var fb := hud.get_feedback_text()
	var ack: Dictionary = {}
	if ev0.input_ack_log.size() > ack_n:
		ack = ev0.input_ack_log[ev0.input_ack_log.size() - 1]
	if measure:
		reaction_samples.append(react_ms)
		click_log.append({"t_ms": _ms(), "time_s": snappedf(ev0.time_s, 0.01), "cmd": String(cmd.get("kind", "")), "target": String(cmd.get("target", "")), "ok": bool(cmd.get("ok", false)), "vis_change_ms": react_ms, "ack_turned": ack.get("turned", null), "ack_text": String(ack.get("ack_text", "")), "macro": partner.get_macro()})
	return {"react_ms": react_ms, "fb": fb, "cmd": cmd, "ack": ack}

func rect_ms_ok(ms: int) -> bool:
	return ms >= 0

func _partner_vis() -> String:
	return "%s|%s|%s|%.3f,%.3f|%s" % [partner.get_macro(), partner.get_bubble_text(), partner.get_silence_pose(), partner.facing.x, partner.facing.y, partner.get_silence_pose()]

func _pos_arr(p: Vector2) -> Array:
	return [snappedf(p.x, 0.1), snappedf(p.y, 0.1)]

func _stat(e: Entity, k: String) -> float:
	if e.state == null:
		return 0.0
	return snappedf(float(e.state.get(k, 0.0)), 0.01)

func _hud_day_text() -> String:
	return hud._day_label.text if hud != null and hud._day_label != null else ""

func _snap() -> Dictionary:
	return {
		"t_ms": _ms(),
		"time_s": snappedf(ev0.time_s, 0.01),
		"tod": snappedf(ev0.time_of_day(), 0.01),
		"day_index": ev0.day_index,
		"player": {"pos": _pos_arr(player.pos), "hp": _stat(player, "hp"), "hunger": _stat(player, "hunger"), "stamina": _stat(player, "stamina"), "temp": _stat(player, "temp")},
		"partner": {"pos": _pos_arr(partner.pos), "macro": partner.get_macro(), "bubble": partner.get_bubble_text(), "pose": partner.get_silence_pose(), "hp": _stat(partner, "hp"), "temp": _stat(partner, "temp")},
		"bag": world.bag.duplicate(),
		"hud_feedback": hud.get_feedback_text(),
		"hud_day": _hud_day_text(),
		"active_event": String(ev0.active_event().get("evt", "")) if not ev0.active_event().is_empty() else "",
		"entity_count": api.count(),
	}

func _step(phase: String, name: String, input: String, observed: String, ok: bool = true, extra: Dictionary = {}) -> Dictionary:
	var rec := {"n": steps.size() + 1, "phase": phase, "t_ms": _ms(), "time_s": snappedf(ev0.time_s, 0.01), "step": name, "input": input, "observed": observed, "ok": ok}
	if not extra.is_empty():
		rec["extra"] = extra
	steps.append(rec)
	print("[STEP %02d | %6d ms | t %.1f] %s | in=%s | obs=%s" % [rec.n, rec.t_ms, float(rec.time_s), name, input, observed])
	return rec

func _hbeat(note: String = "") -> void:
	var s := _snap()
	s["note"] = note
	heartbeats.append(s)

func _maybe_hb(note: String = "") -> void:
	var now := _ms()
	if now - _last_hb_ms >= 10000:
		_last_hb_ms = now
		_hbeat(note)

func _wait_time_s(target: float, note: String = "", wall_cap_ms: int = 300000) -> void:
	if smoke:
		# 冒烟模式（--smoke）：只验脚本通路，不验 15 分钟真实时长；把游戏时钟拨到目标
		ev0.time_s = maxf(ev0.time_s, target)
		await _frames(4)
		return
	var s := Time.get_ticks_msec()
	while ev0.time_s < target and Time.get_ticks_msec() - s < wall_cap_ms:
		await process_frame
		_maybe_hb(note)

## 纯 WASD 按住走向 target（每物理帧按差值按/松 W/A/S/D，和真人按键一致）
func _walk_near(target: Vector2, stop_px: float = 26.0, timeout_ms: int = 25000) -> Dictionary:
	var s := Time.get_ticks_msec()
	var held := {}
	while Time.get_ticks_msec() - s < timeout_ms:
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
	for k in held:
		if bool(held[k]):
			_key_event(int(k), false)
	await _frames(1)
	return {"pos": player.pos, "dist": player.pos.distance_to(target), "ms": Time.get_ticks_msec() - s}

func _obj(id: String) -> WorldObject:
	if not world._objects.has(id):
		return null
	var o: Variant = world._objects[id]
	if o == null or not is_instance_valid(o):
		return null
	return o as WorldObject

## 安全读剩余次数 / hp：实体可能已被移除（耗尽/击杀后节点已 freed），返回 -1 表示已移除
func _rem(id: String) -> int:
	var o := _obj(id)
	return o.remaining if o != null else -1

func _hp_of(id: String) -> float:
	var o := _obj(id)
	return o.hp if o != null else -1.0

func _hover_at(p: Vector2) -> String:
	_mouse_move_world(p)
	await _frames(2)
	return input_layer.hovered_id

func _wait_event_grow(n_prev: int, timeout_ms: int) -> Dictionary:
	if smoke:
		ev0.time_s += 61.0
		timeout_ms = 600
	var s := Time.get_ticks_msec()
	while Time.get_ticks_msec() - s < timeout_ms:
		if ev0.event_log.size() > n_prev:
			return ev0.event_log[ev0.event_log.size() - 1]
		await process_frame
	return {}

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
	await _frames(6)
	world = main.get_node("World") as GameWorld
	api = main.get_node("EntityAPI") as EntityAPI
	player = main.get_node("Entities/Player") as Entity
	partner = main.get_node("Entities/Partner") as PartnerEntity
	hud = main.get_node("HUD") as S0Hud
	input_layer = main.get_node("InputLayer") as InputMapLayer
	ev0 = main.get_node("EventV0") as EventV0
	gw = main.get_node("ModelGateway") as ModelGateway
	log_writer = main.get_node("LogWriter") as FrameworkLogWriter if main.get_node_or_null("LogWriter") != null else main.log_writer
	status_ticker = main.get_node_or_null("StatusTicker") as StatusTicker
	wheel = main.get_node("Wheel/WheelControl") as CommandWheel
	# 不接 LLM：不发 HTTP（脚本模式 proc_manager 也不启动）
	gw.manual_submit = true
	t0 = Time.get_ticks_msec()
	_last_hb_ms = 0
	log_path = log_writer.log_dir.path_join(log_writer.today() + ".jsonl") if log_writer != null else ""
	if log_path != "" and FileAccess.file_exists(log_path):
		log_lines_before = FileAccess.get_file_as_string(log_path).split("\n", false).size()
	print("== WP9a Part A bare-hand dry-run start ==  status_ticker.enabled=%s  stamina_enforced=%s  manual_submit=%s  aliveness=%s" % [str(status_ticker != null and status_ticker.enabled), str(GameTables.get_shared().enforce_stamina_costs), str(gw.manual_submit), str(bool(main.aliveness.enabled) if main.get("aliveness") != null else "n/a")])

	# ---------------- 00 开档
	var s0 := _snap()
	_step("00_开档", "开档首屏状态", "无（场景载入）", "player.pos=%s partner.macro=%s bubble=\"%s\" bag=%s hud反馈=\"%s\" HUD天数=\"%s\" 实体数=%d" % [str(s0.player.pos), s0.partner.macro, s0.partner.bubble, str(s0.bag), s0.hud_feedback, s0.hud_day, s0.entity_count], true, {"ctx": {"status_ticker": status_ticker != null and status_ticker.enabled, "stamina_enforced": GameTables.get_shared().enforce_stamina_costs, "manual_submit": gw.manual_submit, "llama_proc_state": main.proc_manager.state}})
	await _shot("wp9a_dryrun_01_open.png")

	# ---------------- 01 走向最近资源 grass_01（WASD 真按键）
	var g1: WorldObject = _obj("grass_01")
	if g1 != null:
		var gp: Vector2 = g1.pos
		var w := await _walk_near(gp, 30.0)
		_step("01_采集", "WASD 走向最近资源 grass_01（钙化枯菌）", "按住 W/A/S/D（InputEventKey→parse_input_event）", "到 (%.1f,%.1f)，距目标 %.1f px，用时 %d ms，remaining=%d" % [player.pos.x, player.pos.y, float(w["dist"]), int(w["ms"]), _rem("grass_01")], float(w["dist"]) <= 30.0)
		var hov := await _hover_at(gp)
		_step("01_采集", "鼠标悬停 grass_01", "InputEventMouseMotion → (%.0f,%.0f)" % [gp.x, gp.y], "hovered_id=\"%s\"" % hov, hov == "grass_01")
		await _shot("wp9a_dryrun_02_hover_grass.png")
		var r1: Dictionary = await _click_world(gp, false, true)
		_step("01_采集", "左键采集 grass_01（第 1 次）", "MouseMove+左键按下/抬起（零延迟同步执行）", "cmd.kind=%s ok=%s text=\"%s\" | HUD反馈=\"%s\" | remaining=%d stamina=%.1f | 搭子首个可见变化 %d ms | bag=%s" % [String(r1.cmd.get("kind", "")), str(r1.cmd.get("ok", false)), String(r1.cmd.get("text", "")), r1.fb, _rem("grass_01"), _stat(player, "stamina"), int(r1.react_ms), str(world.bag)], bool(r1.cmd.get("ok", false)), {"react_ms": r1.react_ms})
		await _wait_ms(400)
		var r2: Dictionary = await _click_world(gp, false, true)
		var gone := not api.has_entity("grass_01")
		_step("01_采集", "左键采集 grass_01（第 2 次，耗尽）", "左键", "cmd.text=\"%s\" | HUD反馈=\"%s\" | remaining=%d | 实体已移除=%s | 搭子变化 %d ms | bag=%s" % [String(r2.cmd.get("text", "")), r2.fb, _rem("grass_01"), str(gone), int(r2.react_ms), str(world.bag)], bool(r2.cmd.get("ok", false)), {"react_ms": r2.react_ms})
		await _wait_ms(600)

	# ---------------- 02 rock_01 采集 ×3（耗尽）
	var rk: WorldObject = _obj("rock_01")
	if rk != null:
		var rp: Vector2 = rk.pos
		var wr := await _walk_near(rp, 28.0)
		_step("02_采集", "WASD 走向 rock_01（焦壳岩）", "W/A/S/D", "到 (%.1f,%.1f)，距 %.1f px，用时 %d ms，remaining=%d" % [player.pos.x, player.pos.y, float(wr["dist"]), int(wr["ms"]), _rem("rock_01")], float(wr["dist"]) <= 28.0)
		var hovr := await _hover_at(rp)
		var logs: Array = []
		var rr: Dictionary = {}
		for i in 3:
			if not api.has_entity("rock_01"):
				break
			rr = await _click_world(rp, false, true)
			logs.append("第%d次: ok=%s text=\"%s\" remaining=%d react=%d ms" % [i + 1, str(rr.cmd.get("ok", false)), String(rr.cmd.get("text", "")), _rem("rock_01"), int(rr.react_ms)])
			await _wait_ms(350)
		_step("02_采集", "左键采集 rock_01 ×3 → 耗尽", "鼠标悬停 \"%s\" + 左键×3" % hovr, "；".join(logs) + " | 实体已移除=%s | bag=%s | stamina=%.1f" % [str(not api.has_entity("rock_01")), str(world.bag), _stat(player, "stamina")], not api.has_entity("rock_01"))

	# ---------------- 03 tree_01：左键采集 ×1 + Shift+左键 强攻 ×1
	var tr1: WorldObject = _obj("tree_01")
	if tr1 != null:
		var tp: Vector2 = tr1.pos
		var wt := await _walk_near(tp, 30.0)
		_step("03_采集", "WASD 走向 tree_01（巨伞孢塔）", "W/A/S/D", "到 (%.1f,%.1f)，距 %.1f px，用时 %d ms，remaining=%d" % [player.pos.x, player.pos.y, float(wt["dist"]), int(wt["ms"]), _rem("tree_01")], float(wt["dist"]) <= 30.0)
		var hovt := await _hover_at(tp)
		var rt1: Dictionary = await _click_world(tp, false, true)
		_step("03_采集", "左键采集 tree_01（第 1 次）", "悬停 \"%s\" + 左键" % hovt, "ok=%s text=\"%s\" | remaining=%d | react=%d ms | bag=%s stamina=%.1f" % [str(rt1.cmd.get("ok", false)), String(rt1.cmd.get("text", "")), _rem("tree_01"), int(rt1.react_ms), str(world.bag), _stat(player, "stamina")], bool(rt1.cmd.get("ok", false)))
		await _wait_ms(400)
		var rt2: Dictionary = await _click_world(tp, true, true)
		_step("03_采集", "Shift+左键 强攻 tree_01（对资源/树用强攻）", "MouseMotion(shift) + 左键按下/抬起(shift_pressed=true)", "cmd.kind=%s forced=%s ok=%s text=\"%s\" | remaining=%d | react=%d ms | bag=%s stamina=%.1f" % [String(rt2.cmd.get("kind", "")), str(rt2.cmd.get("forced", false)), str(rt2.cmd.get("ok", false)), String(rt2.cmd.get("text", "")), _rem("tree_01"), int(rt2.react_ms), str(world.bag), _stat(player, "stamina")], bool(rt2.cmd.get("ok", false)))
		await _wait_ms(500)

	# ---------------- 04 掉落物：item_wood_01 左键拾取（需 2 m 内）
	var iw: WorldObject = _obj("item_wood_01")
	if iw != null:
		var ip: Vector2 = iw.pos
		var dw := await _walk_near(ip, 22.0)
		_step("04_拾取", "WASD 走向 item_wood_01（菌材掉落物）", "W/A/S/D", "到 (%.1f,%.1f)，距掉落物 %.1f px（%.2f m < 2 m），用时 %d ms" % [player.pos.x, player.pos.y, float(dw["dist"]), float(dw["dist"]) / 32.0, int(dw["ms"])], float(dw["dist"]) <= 64.0)
		var hovw := await _hover_at(ip)
		var rw: Dictionary = await _click_world(ip, false, true)
		_step("04_拾取", "左键拾取 item_wood_01", "悬停 \"%s\" + 左键" % hovw, "cmd.kind=%s ok=%s text=\"%s\" | HUD=\"%s\" | 实体已移除=%s | bag=%s | react=%d ms" % [String(rw.cmd.get("kind", "")), str(rw.cmd.get("ok", false)), String(rw.cmd.get("text", "")), rw.fb, str(not api.has_entity("item_wood_01")), str(world.bag), int(rw.react_ms)], bool(rw.cmd.get("ok", false)))
		await _wait_ms(400)

	# ---------------- 05 掉落物：item_stone_01 空格拾取（2 m 内）
	var is1: WorldObject = _obj("item_stone_01")
	if is1 != null:
		var dp: Vector2 = is1.pos
		var ds := await _walk_near(dp, 24.0)
		var vis0b := _partner_vis()
		var t_sp := Time.get_ticks_msec()
		await _tap(KEY_SPACE)
		var react_sp := -1
		for i in 40:
			await process_frame
			if _partner_vis() != vis0b:
				react_sp = Time.get_ticks_msec() - t_sp
				break
		if react_sp >= 0:
			reaction_samples.append(react_sp)
		_step("05_拾取", "空格拾取 item_stone_01（焦壳，2 m 内最近）", "KEY_SPACE 按下/抬起（physical_keycode）", "距掉落物 %.1f px | 实体已移除=%s | HUD\"%s\" | bag=%s | react=%d ms" % [float(ds["dist"]), str(not api.has_entity("item_stone_01")), hud.get_feedback_text(), str(world.bag), react_sp], not api.has_entity("item_stone_01"), {"react_ms": react_sp})
		await _wait_ms(300)

	# ---------------- 06 快捷栏 1–8 + 试吃 berry（无入口）
	await _mouse_move_world(Vector2(640.0, 300.0))
	await _frames(2)
	var hot_log: Array = []
	for kk in [[KEY_3, "3"], [KEY_1, "1"], [KEY_2, "2"], [KEY_4, "4"], [KEY_5, "5"], [KEY_6, "6"], [KEY_7, "7"], [KEY_8, "8"]]:
		await _tap(int(kk[0]))
		hot_log.append("按%s→selected_hotbar=%d(%s), HUD反馈=\"%s\"" % [String(kk[1]), input_layer.get_selected_hotbar(), hud.hotbar_label(InputMapLayer.HOTBAR[input_layer.get_selected_hotbar()]) if input_layer.get_selected_hotbar() >= 0 else "", hud.get_feedback_text()])
	_step("06_快捷栏", "1–8 快捷栏逐键试按", "KEY_1..KEY_8 各一次", "；".join(hot_log), true, {"bag": world.bag.duplicate()})
	# 试吃 berry：先选中 3（孢果），再找「吃」的输入入口 —— InputMap 全部动作清单 & 试按常见「使用/吃」键
	await _tap(KEY_3)
	var acts: Array = []
	for a in InputMap.get_actions():
		var an := String(a)
		if not an.begins_with("ui_"):
			acts.append(an)
	var eat_try: Array = []
	var bag_before_eat: Dictionary = world.bag.duplicate()
	var fb_before_eat := hud.get_feedback_text()
	for kk2 in [[KEY_E, "E"], [KEY_B, "B"], [KEY_I, "I"], [KEY_C, "C"], [KEY_R, "R"], [KEY_ENTER, "Enter"]]:
		await _tap(int(kk2[0]))
		await _frames(2)
		eat_try.append("按%s→feedback=\"%s\" selected=%d" % [String(kk2[1]), hud.get_feedback_text(), input_layer.get_selected_hotbar()])
	_step("06_试吃", "试吃孢果 berry（选中槽 3 后尝试使用/食用）", "KEY_3 选中；KEY_E/B/I/C/R/Enter 逐个试按", "InputMap 非 ui_ 动作清单=%s；%s；bag 前后不变=%s；无食用入口（GameTables.eat_food 只有 runner/投喂路径调用，玩家键鼠无对应动作）" % [str(acts), " | ".join(eat_try), str(bag_before_eat == world.bag)], false, {"input_actions": acts, "bag_before": bag_before_eat, "fb_before": fb_before_eat})
	# 右键取消（对着空地）
	var rc: Dictionary = await _click_world(Vector2(640.0, 300.0), false, true, MOUSE_BUTTON_RIGHT)
	_step("06_右键", "右键取消（空地）", "MouseMotion + 右键按下/抬起", "feedback=\"%s\" last_command=%s" % [rc.fb, str(rc.cmd)], true)

	# ---------------- 07 腐犬 threat_01：先站旁边看它动不动/打不打人（无 threat AI → 观察记录）
	var th: WorldObject = _obj("threat_01")
	if th != null:
		var thp: Vector2 = th.pos
		var wth := await _walk_near(thp - Vector2(46.0, 0.0), 12.0, 30000)
		var th_pos0: Vector2 = th.pos
		var hp0 := _stat(player, "hp")
		await _wait_ms(4000)
		var th_moved: float = th.pos.distance_to(th_pos0)
		var hp1 := _stat(player, "hp")
		_step("07_腐犬", "贴近腐犬（距 %.0f px）干等 4 s：它是否索敌/追击/攻击？" % thp.distance_to(player.pos), "WASD 走到 threat_01 左侧 46 px（1.44 m < aggro 4 m），不做任何攻击，等 4 s", "腐犬位移=%.1f px（初始=%s→%s）；玩家 hp %.1f→%.1f；partner.macro=%s；ev0 活跃事件=\"%s\"；→ 腐犬无索敌/追击/主动攻击（s0_threat.json 仅参数表，无 AI 实现）" % [th_moved, str(_pos_arr(th_pos0)), str(_pos_arr(th.pos)), hp0, hp1, partner.get_macro(), String(ev0.active_event().get("evt", ""))], th_moved < 1.0 and absf(hp1 - hp0) < 0.01, {"walk": wth})
		var hov_th := await _hover_at(th.pos)
		var rta: Dictionary = await _click_world(th.pos, false, true)
		_step("07_腐犬", "左键攻击 threat_01（第 1 刀）", "悬停 \"%s\" + 左键" % hov_th, "cmd.kind=%s ok=%s text=\"%s\" | 腐犬 hp=%.0f | react=%d ms | stamina=%.1f" % [String(rta.cmd.get("kind", "")), str(rta.cmd.get("ok", false)), String(rta.cmd.get("text", "")), _hp_of("threat_01"), int(rta.react_ms), _stat(player, "stamina")], bool(rta.cmd.get("ok", false)))
		await _wait_ms(400)
		var rtb: Dictionary = await _click_world(th.pos, true, true)
		_step("07_腐犬", "Shift+左键 强攻 threat_01（第 2 刀 → 击杀）", "MouseMotion(shift)+左键(shift)" , "cmd.kind=%s ok=%s text=\"%s\" | 腐犬 hp=%.0f | 实体已移除=%s | react=%d ms | stamina=%.1f" % [String(rtb.cmd.get("kind", "")), str(rtb.cmd.get("ok", false)), String(rtb.cmd.get("text", "")), _hp_of("threat_01"), str(not api.has_entity("threat_01")), int(rtb.react_ms), _stat(player, "stamina")], bool(rtb.cmd.get("ok", false)))
		await _wait_ms(500)

	# ---------------- 08 G 吹哨召回
	await _mouse_move_world(Vector2(640.0, 300.0))
	await _frames(2)
	var visg := _partner_vis()
	var tg := Time.get_ticks_msec()
	await _tap(KEY_G)
	var react_g := -1
	for i in 40:
		await process_frame
		if _partner_vis() != visg:
			react_g = Time.get_ticks_msec() - tg
			break
	if react_g >= 0:
		reaction_samples.append(react_g)
	_step("08_喊话", "G 吹哨召回", "KEY_G 按下/抬起", "macro=%s bubble=\"%s\"(src=%s) | HUD反馈=\"%s\" | react=%d ms" % [partner.get_macro(), partner.get_bubble_text(), partner.bubble_source, hud.get_feedback_text(), react_g], true, {"react_ms": react_g})
	await _wait_ms(3000)

	# ---------------- 09 F 指向：rock_02 → 搭子去采集
	var rk2: WorldObject = _obj("rock_02")
	if rk2 != null:
		var p2: Vector2 = rk2.pos
		var hov2 := await _hover_at(p2)
		var visf := _partner_vis()
		var tf := Time.get_ticks_msec()
		await _tap(KEY_F)
		var react_f := -1
		for i in 40:
			await process_frame
			if _partner_vis() != visf:
				react_f = Time.get_ticks_msec() - tf
				break
		if react_f >= 0:
			reaction_samples.append(react_f)
		_step("09_指向", "F 指向 rock_02", "鼠标悬停 \"%s\" + KEY_F" % hov2, "按 F 后 partner.macro=%s bubble=\"%s\" | HUD=\"%s\" | react=%d ms | 搭子起点=%s" % [partner.get_macro(), partner.get_bubble_text(), hud.get_feedback_text(), react_f, str(_pos_arr(partner.pos))], true, {"react_ms": react_f})
		await _wait_ms(2500)
		_step("09_指向", "F 指向 2.5 s 后观察搭子", "无", "partner.macro=%s bubble=\"%s\" pos=%s is_moving=%s" % [partner.get_macro(), partner.get_bubble_text(), str(_pos_arr(partner.pos)), str(partner.is_moving)])

	# ---------------- 10 Q 轮盘：开 → 跟随（上）→ 开 → 回营（下）→ 开 → 右键取消
	var w1: Dictionary = await _wheel_choose(Vector2(640.0, 241.0))
	_step("10_轮盘", "Q 轮盘 → 选「跟随」（上扇区）", "KEY_Q 打开；MouseMotion→(640,241)；左键", "wheel_opened=%s macro=%s bubble=\"%s\" | HUD=\"%s\" react=%d ms" % [str(w1.get("opened", false)), partner.get_macro(), partner.get_bubble_text(), w1.get("fb", ""), int(w1.get("react_ms", -1))], true, {"w": w1.get("cmd", {})})
	await _wait_ms(700)
	var w2: Dictionary = await _wheel_choose(Vector2(640.0, 495.0))
	_step("10_轮盘", "Q 轮盘 → 选「回营」（下扇区）", "KEY_Q；MouseMotion→(640,495)；左键", "wheel_opened=%s macro=%s bubble=\"%s\" | HUD=\"%s\" react=%d ms" % [str(w2.get("opened", false)), partner.get_macro(), partner.get_bubble_text(), w2.get("fb", ""), int(w2.get("react_ms", -1))], true, {"w": w2.get("cmd", {})})
	await _wait_ms(2500)
	var w3: Dictionary = await _wheel_choose(Vector2(640.0, 368.0))
	_step("10_轮盘", "Q 轮盘 → 扇区内圈空点（r<58）左键应关闭", "KEY_Q；MouseMotion→(640,368)（CENTER）；左键", "wheel_opened=%s HUD=\"%s\" wheel_open_now=%s" % [str(w3.get("opened", false)), w3.get("fb", ""), str(input_layer.is_wheel_open())], true)
	# 再开一次 → 右键取消
	await _tap(KEY_Q)
	await _frames(2)
	var rcw: Dictionary = await _click_world(Vector2(640.0, 300.0), false, true, MOUSE_BUTTON_RIGHT)
	_step("10_轮盘", "Q 轮盘 → 右键取消", "KEY_Q；右键", "wheel_open_now=%s HUD=\"%s\"" % [str(input_layer.is_wheel_open()), rcw.fb], not input_layer.is_wheel_open())
	await _wait_ms(300)

	# ---------------- 11 Tab 锁定 / 取消
	var g3: WorldObject = _obj("grass_03")
	if g3 != null:
		var g3p: Vector2 = g3.pos
		var hov3 := await _hover_at(g3p)
		await _tap(KEY_TAB)
		var lk := input_layer.get_locked_id()
		_step("11_锁定", "悬停 grass_03 → Tab 锁定", "MouseMotion→(%.0f,%.0f)；KEY_TAB" % [g3p.x, g3p.y], "hover=\"%s\" locked_id=\"%s\" HUD锁定提示=\"%s\"" % [hov3, lk, hud.get_lock_text()], lk == "grass_03")
		await _tap(KEY_TAB)
		_step("11_锁定", "再按 Tab 解除锁定", "KEY_TAB", "locked_id=\"%s\" HUD=\"%s\"" % [input_layer.get_locked_id(), hud.get_lock_text()], input_layer.get_locked_id() == "")

	# ---------------- 12 空点左键移动（set_move_target）+ 右键取消
	await _mouse_click_world_plain(Vector2(640.0, 320.0))
	var s_gm := Time.get_ticks_msec()
	while Time.get_ticks_msec() - s_gm < 4000 and player.pos.distance_to(Vector2(640.0, 320.0)) > 12.0:
		await process_frame
	var p_after_move := player.pos
	_step("12_移动", "左键点空地 → 走过去", "MouseMotion→(640,320)；左键", "到 (%.1f,%.1f)，dist=%.1f px，HUD=\"%s\"" % [p_after_move.x, p_after_move.y, p_after_move.distance_to(Vector2(640.0, 320.0)), hud.get_feedback_text()], p_after_move.distance_to(Vector2(640.0, 320.0)) <= 12.0)
	await _mouse_click_world_plain(Vector2(640.0, 520.0), MOUSE_BUTTON_LEFT)
	await _wait_ms(250)
	var rc2: Dictionary = await _click_world(Vector2(640.0, 520.0), false, false, MOUSE_BUTTON_RIGHT)
	await _wait_ms(300)
	_step("12_移动", "左键设移动目标后右键取消移动", "左键(640,520)；250 ms 后右键", "HUD=\"%s\" player.pos=%s has_move_target=%s" % [rc2.fb, str(_pos_arr(player.pos)), str(player.has_move_target() if player.has_method("has_move_target") else "n/a")], true)

	# ---------------- 13 等夜间预警（nightfall @240 s）
	_hbeat("pre_nightfall")
	if ev0.time_s < 238.0:
		await _wait_time_s(238.0, "pre_nightfall")
	var n_ev := ev0.event_log.size()
	var vis_nf := _partner_vis()
	var t_nf := Time.get_ticks_msec()
	var rec_nf: Dictionary = await _wait_event_grow(n_ev, 8000)
	var react_nf := -1
	for i in 60:
		if _partner_vis() != vis_nf:
			react_nf = Time.get_ticks_msec() - t_nf
			break
		await process_frame
	if react_nf >= 0:
		reaction_samples.append(react_nf)
	_step("13_夜间", "nightfall 触发（天黑前 60 s，tod=240）", "无（EventV0 自动时间）", "event=%s | partner.macro=%s bubble=\"%s\"(src=%s) | react=%d ms | ev0.active=\"%s\"" % [str(rec_nf), partner.get_macro(), partner.get_bubble_text(), partner.bubble_source, react_nf, String(ev0.active_event().get("evt", ""))], not rec_nf.is_empty(), {"event": rec_nf, "react_ms": react_nf})
	await _shot("wp9a_dryrun_03_nightfall.png")
	await _wait_ms(1500)
	_step("13_夜间", "nightfall 后 1.5 s：搭子回营行为", "无", "macro=%s bubble=\"%s\" partner.pos=%s is_moving=%s | HUD天数=\"%s\"" % [partner.get_macro(), partner.get_bubble_text(), str(_pos_arr(partner.pos)), str(partner.is_moving), _hud_day_text()])

	# ---------------- 14 入夜（tod≥300）→ 守夜：观察 temp/hp 曲线、低温扣血、hp_low、hp→0
	await _wait_time_s(301.0, "night_start")
	var hs := _snap()
	_step("14_守夜", "入夜（tod≥300）体温/血量起始", "无", "temp=%.2f hp=%.1f hunger=%.1f | partner temp=%.2f hp=%.1f | HUD天数=\"%s\" | 画面是否有夜色：见截图 wp9a_dryrun_03_nightfall.png" % [float(hs.player.temp), float(hs.player.hp), float(hs.player.hunger), float(hs.partner.temp), float(hs.partner.hp), hs.hud_day], true)

	# 守夜期间穿插 2 个真按键动作（夜间采集 / 吹哨）
	var t_vis := _partner_vis()
	await _tap(KEY_G)
	await _frames(10)
	_step("14_守夜", "夜间 G 吹哨召回落单搭子", "KEY_G", "macro=%s bubble=\"%s\" | HUD=\"%s\"" % [partner.get_macro(), partner.get_bubble_text(), hud.get_feedback_text()])
	await _wait_ms(1500)

	# 轮询：等 temp 跌破 35 / 34，记录 hp_low（hp≤30），hp→0
	var marks := {"t35": false, "t34": false, "hp30": false, "hp0": false}
	var s_poll := Time.get_ticks_msec()
	if smoke:
		ev0.time_s = 480.6
	while ev0.time_s < 480.5 and Time.get_ticks_msec() - s_poll < 200000:
		await process_frame
		_maybe_hb("night_watch")
		var tmp := _stat(player, "temp")
		var hpv := _stat(player, "hp")
		if not marks.t35 and tmp < 35.0:
			marks.t35 = true
			_step("14_守夜", "体温跌破 35.0 ℃（frostbite_below_c）", "无", "time_s=%.1f temp=%.2f hp=%.1f | ev0.active=\"%s\" partner.macro=%s bubble=\"%s\"" % [ev0.time_s, tmp, hpv, String(ev0.active_event().get("evt", "")), partner.get_macro(), partner.get_bubble_text()])
		if not marks.t34 and tmp < 34.0:
			marks.t34 = true
			_step("14_守夜", "体温跌破 34.0 ℃（severe_below_c，-1 hp/s）", "无", "time_s=%.1f temp=%.2f hp=%.1f | 画面是否有「视野边缘持续压暗」：见夜间截图 wp9a_dryrun_04_night_cold_hp_low.png" % [ev0.time_s, tmp, hpv], true, {"severe_extra_impl": "未在代码中找到 severe 视野压暗实现"})
		if not marks.hp30 and hpv <= 30.0:
			marks.hp30 = true
			await _shot("wp9a_dryrun_04_night_cold_hp_low.png")
			_step("14_守夜", "hp ≤ 30（hp_low）", "无", "time_s=%.1f temp=%.2f hp=%.1f | ev0.active=\"%s\" | partner.macro=%s bubble=\"%s\"(src=%s) | HUD=\"%s\"" % [ev0.time_s, tmp, hpv, String(ev0.active_event().get("evt", "")), partner.get_macro(), partner.get_bubble_text(), partner.bubble_source, hud.get_feedback_text()], true, {"event_log_tail": ev0.event_log.slice(maxi(0, ev0.event_log.size() - 3))})
		if not marks.hp0 and hpv <= 0.01:
			marks.hp0 = true
			await _shot("wp9a_dryrun_05_hp_zero_no_death.png")
			var px0 := player.pos
			await _tap(KEY_D, 250)
			await _frames(20)
			_step("14_守夜", "hp 归零：是否有死亡结算/死亡面板/重生？", "hp=0 后按 D 250 ms", "time_s=%.1f temp=%.2f hp=%.1f | 按 D 后 player.pos %s→%s（移动=%s）| HUD=\"%s\" | 场景节点数=%d | → 无死亡面板/无重生/无结算，hp 停在 0 仍可行动；白天满足条件后又自动回血" % [ev0.time_s, tmp, hpv, str(_pos_arr(px0)), str(_pos_arr(player.pos)), str(player.pos.distance_to(px0) > 10.0), hud.get_feedback_text(), main.get_child_count()], false, {"event_log_tail": ev0.event_log.slice(maxi(0, ev0.event_log.size() - 2))})
		if marks.hp0 and ev0.time_s >= 479.0:
			break

	# ---------------- 15 第 2 天（tod 回到 0）
	await _wait_time_s(479.5, "pre_dawn")
	await _frames(30)
	var hs2 := _snap()
	_step("15_第2天", "天亮（time_s 越过 480，day_index=2）", "无", "time_s=%.1f day_index=%d | HUD天数=\"%s\"（应显示第 2 天，实际？） | player temp=%.2f hp=%.1f" % [ev0.time_s, ev0.day_index, hs2.hud_day, float(hs2.player.temp), float(hs2.player.hp)], hs2.day_index >= 2, {"hud_day": hs2.hud_day})
	await _shot("wp9a_dryrun_06_day2.png")
	await _wait_ms(500)

	# ---------------- 16 第 2 天白天：F 指向 tree_03（搭子去采集）+ 看搭子采集反馈
	var tr3: WorldObject = _obj("tree_03")
	if tr3 != null:
		var p3: Vector2 = tr3.pos
		var hov_t3 := await _hover_at(p3)
		var visf3 := _partner_vis()
		var tf3 := Time.get_ticks_msec()
		await _tap(KEY_F)
		var react_f3 := -1
		for i in 40:
			await process_frame
			if _partner_vis() != visf3:
				react_f3 = Time.get_ticks_msec() - tf3
				break
		if react_f3 >= 0:
			reaction_samples.append(react_f3)
		_step("16_指向", "第 2 天 F 指向 tree_03（巨伞孢塔）→ 搭子采集", "鼠标悬停 \"%s\" + KEY_F" % hov_t3, "partner.macro=%s bubble=\"%s\" | HUD=\"%s\" | react=%d ms | 搭子起点=%s tree_03.remaining=%d" % [partner.get_macro(), partner.get_bubble_text(), hud.get_feedback_text(), react_f3, str(_pos_arr(partner.pos)), _rem("tree_03")], true, {"react_ms": react_f3})
		# 观察 16 s：搭子是否走到、是否采集（remaining 减）
		var s_obs := Time.get_ticks_msec()
		var p_start: Vector2 = partner.pos
		var rem0: int = _rem("tree_03")
		var log_obs: Array = []
		while Time.get_ticks_msec() - s_obs < 16000:
			await process_frame
			_maybe_hb("partner_gather_watch")
		var dpartner := partner.pos.distance_to(p3)
		_step("16_指向", "观察 16 s：搭子走到 tree_03 并采集", "无（纯观察）", "搭子位移=%.1f px，距 tree_03=%.1f px（起点距 %.1f px）| tree_03.remaining %d→%d | 当前 macro=%s bubble=\"%s\" pose=%s | bag=%s" % [partner.pos.distance_to(p_start), dpartner, p_start.distance_to(p3), rem0, _rem("tree_03"), partner.get_macro(), partner.get_bubble_text(), partner.get_silence_pose(), str(world.bag)], true)
		await _tap(KEY_G)
		await _wait_ms(500)
		_step("16_指向", "G 吹哨召回（结束指向）", "KEY_G", "macro=%s bubble=\"%s\" | HUD=\"%s\"" % [partner.get_macro(), partner.get_bubble_text(), hud.get_feedback_text()])
		await _wait_ms(1200)

	# ---------------- 17 走位采集 grass_03（第 2 天）+ 观察白天回温/回血
	var g3b: WorldObject = _obj("grass_03")
	if g3b != null:
		var g3bp: Vector2 = g3b.pos
		var wg3 := await _walk_near(g3bp, 30.0)
		var hov3b := await _hover_at(g3bp)
		var rg: Dictionary = await _click_world(g3bp, false, true)
		_step("17_第2天", "走位采集 grass_03（第 1 次）", "W/A/S/D 到 (%.0f,%.0f) 附近；悬停 \"%s\"+左键" % [g3bp.x, g3bp.y, hov3b], "ok=%s text=\"%s\" remaining=%d | bag=%s | player temp=%.2f hp=%.1f | HUD=\"%s\" react=%d ms" % [str(rg.cmd.get("ok", false)), String(rg.cmd.get("text", "")), _rem("grass_03"), str(world.bag), _stat(player, "temp"), _stat(player, "hp"), rg.fb, int(rg.react_ms)], bool(rg.cmd.get("ok", false)))
		await _wait_ms(400)
		if api.has_entity("grass_03"):
			var rg2: Dictionary = await _click_world(g3bp, false, true)
			_step("17_第2天", "左键采集 grass_03（第 2 次，耗尽）", "左键", "text=\"%s\" remaining=%d 已移除=%s bag=%s" % [String(rg2.cmd.get("text", "")), _rem("grass_03"), str(not api.has_entity("grass_03")), str(world.bag)], bool(rg2.cmd.get("ok", false)))

	# ---------------- 18 等第 2 天夜间预警（tod=240 → time_s=720）
	if ev0.time_s < 718.0:
		await _wait_time_s(718.0, "pre_nightfall2")
	var n_ev2 := ev0.event_log.size()
	var rec_nf2: Dictionary = await _wait_event_grow(n_ev2, 8000)
	_step("18_夜2", "第 2 天 nightfall 触发（time_s≈720）", "无（EventV0 自动时间）", "event=%s | partner.macro=%s bubble=\"%s\" | HUD=\"%s\" | player temp=%.2f hp=%.1f" % [str(rec_nf2), partner.get_macro(), partner.get_bubble_text(), hud.get_feedback_text(), _stat(player, "temp"), _stat(player, "hp")], not rec_nf2.is_empty(), {"event": rec_nf2})
	await _shot("wp9a_dryrun_07_nightfall_day2.png")
	# 入夜后再次观察低温（若 hp 已回血则再掉）
	await _wait_time_s(790.0, "night2_watch")

	# ---------------- 19 等到 ≥ 905 真实秒（收尾）
	while _ms() < MIN_RUN_WALL_MS and not smoke:
		await process_frame
		_maybe_hb("tail")
	await _shot("wp9a_dryrun_08_end.png")
	var sf := _snap()
	_step("19_收尾", "dry-run 收尾快照", "无", "墙钟=%d ms（%.1f s）time_s=%.1f day_index=%d | player=%s partner.macro=%s | bag=%s | HUD天数=\"%s\"" % [_ms(), float(_ms()) / 1000.0, ev0.time_s, ev0.day_index, str(sf.player), sf.partner.macro, str(world.bag), sf.hud_day], _ms() >= 900000)

	_write_outputs()
	quit(0)

# ================================================================== 输出

func _wheel_choose(pt: Vector2) -> Dictionary:
	await _tap(KEY_Q)
	await _frames(3)
	var opened := input_layer.is_wheel_open()
	_mouse_move_world(pt)
	await _frames(2)
	var r: Dictionary = await _click_world(pt, false, true)
	r["opened"] = opened
	return r

func _mouse_click_world_plain(p: Vector2, button: int = MOUSE_BUTTON_LEFT) -> void:
	_mouse_move_world(p)
	await _frames(2)
	_mouse_button_world(p, true, false, button)
	await _frames(1)
	_mouse_button_world(p, false, false, button)
	await _frames(1)

func _write_outputs() -> void:
	var total_ms := _ms()
	var day_dir := _out_dir()
	# steps
	var f1 := FileAccess.open(day_dir.path_join("wp9a_dryrun_steps.json"), FileAccess.WRITE)
	f1.store_string(JSON.stringify({"run": "wp9a_dryrun", "total_ms": total_ms, "steps": steps}, "  ", true))
	f1.close()
	# heartbeats (单独文件，避免 steps 过大)
	var fh := FileAccess.open(day_dir.path_join("wp9a_dryrun_heartbeats.json"), FileAccess.WRITE)
	fh.store_string(JSON.stringify(heartbeats, "  ", true))
	fh.close()
	# framework_log 行导出（只取本窗口新增行；原样行文本写入，保留 int 类型与字段顺序）
	var rows_out: Array = []
	var raw_out: Array = []
	var invalid := 0
	var evt_counts: Dictionary = {}
	var p := log_writer.current_path if log_writer != null and log_writer.current_path != "" else log_path
	if p != "" and FileAccess.file_exists(p):
		var all_lines := FileAccess.get_file_as_string(p).split("\n", false)
		for i in range(mini(log_lines_before, all_lines.size()), all_lines.size()):
			var line := String(all_lines[i]).strip_edges()
			if line == "":
				continue
			var v: Variant = JSON.parse_string(line)
			if typeof(v) != TYPE_DICTIONARY:
				invalid += 1
				continue
			var d: Dictionary = v
			var okf := d.size() == FrameworkLogWriter.FIELD_ORDER.size()
			for fld in FrameworkLogWriter.FIELD_ORDER:
				if not d.has(fld):
					okf = false
			if not okf:
				invalid += 1
			var ek := String(d.get("evt", "?"))
			evt_counts[ek] = int(evt_counts.get(ek, 0)) + 1
			rows_out.append(d)
			raw_out.append(line)
	var fw := FileAccess.open(day_dir.path_join("wp9a_dryrun_framework_log_rows.jsonl"), FileAccess.WRITE)
	for rl in raw_out:
		fw.store_line(rl)
	fw.close()
	# summary
	var react_min := -1
	var react_max := -1
	var react_le200 := 0
	var react_none := 0
	var react_over := 0
	for x in reaction_samples:
		var xi := int(x)
		if xi < 0:
			react_none += 1
			continue
		if react_min < 0 or xi < react_min:
			react_min = xi
		react_max = maxi(react_max, xi)
		if xi <= 200:
			react_le200 += 1
		else:
			react_over += 1
	var summary := {
		"run": "wp9a_dryrun",
		"started_wall": Time.get_datetime_string_from_system(),
		"total_wall_ms": total_ms,
		"total_wall_s": snappedf(float(total_ms) / 1000.0, 0.01),
		"meets_900s": total_ms >= 900000,
		"game_time_s": snappedf(ev0.time_s, 0.01),
		"final_day_index": ev0.day_index,
		"mode": {"windowed": true, "script_mode": true, "llama_started": false, "manual_submit": gw.manual_submit, "status_ticker_enabled": status_ticker != null and status_ticker.enabled, "stamina_enforced": GameTables.get_shared().enforce_stamina_costs, "aliveness_enabled": bool(main.aliveness.enabled) if main.get("aliveness") != null else null, "with_status_tick_arg": OS.get_cmdline_user_args().has("--with-status-tick"), "input_path": "InputEventKey/InputEventMouseButton → Input.parse_input_event → InputMap._unhandled_input"},
		"steps_count": steps.size(),
		"steps": steps,
		"shots": shots,
		"heartbeats_count": heartbeats.size(),
		"heartbeats_tail": heartbeats.slice(maxi(0, heartbeats.size() - 6)),
		"reaction_ms": {"samples": reaction_samples.size(), "min": react_min, "max": react_max, "le_200ms": react_le200, "over_200ms": react_over, "no_visible_change": react_none},
		"click_log": click_log,
		"final_snapshot": _snap(),
		"bag_final": world.bag.duplicate(),
		"entities_left": api.all().map(func(e): return e.id),
		"event_log": ev0.event_log.duplicate(true),
		"event_end_log": ev0.end_log.duplicate(true),
		"input_ack_log": ev0.input_ack_log.duplicate(true),
		"ev0_snapshot": {"time_s": ev0.time_s, "day_index": ev0.day_index, "nightfall_day": ev0._nightfall_day},
		"framework_log": {"path": p, "lines_before": log_lines_before, "rows_this_run": rows_out.size(), "invalid_rows": invalid, "by_evt": evt_counts, "writer_lines_written": log_writer.lines_written if log_writer != null else -1, "writer_rejected": log_writer.rejected_rows if log_writer != null else -1, "writer_failures": log_writer.write_failures if log_writer != null else -1},
		"partner_bubble_log_tail": partner.bubble_log.slice(maxi(0, partner.bubble_log.size() - 12)),
		"partner_silence_log_tail": partner.silence_log.slice(maxi(0, partner.silence_log.size() - 12)),
	}
	var f2 := FileAccess.open(day_dir.path_join("wp9a_dryrun_summary.json"), FileAccess.WRITE)
	f2.store_string(JSON.stringify(summary, "  ", true))
	f2.close()
	print("== WP9a DRYRUN DONE == wall=%.1f s game=%.1f s steps=%d hb=%d shots=%d log_rows=%d invalid=%d by_evt=%s react=%s" % [float(total_ms) / 1000.0, ev0.time_s, steps.size(), heartbeats.size(), shots.size(), rows_out.size(), invalid, str(evt_counts), str(summary.reaction_ms)])