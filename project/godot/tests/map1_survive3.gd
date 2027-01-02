extends SceneTree
## S0 MAP1d · map1_survive3：map_v1 档 3 次全新档「不看攻略活过首夜」（真键鼠通道；坐标经 api.world_to_screen 换算到窗口）
## 运行（窗口模式，截图）：
##   Godot_v4.8-stable_win64_console.exe --path project/godot --script res://tests/map1_survive3.gd -- --evidence=<dir> --map-profile=map_v1 [--timescale=4]
## 每档路径（全部真键鼠：InputEventKey / InputEventMouseButton → Input.parse_input_event）：
##   全新 main.tscn 实例（新档）→ WASD 走到 tree_01 左键采 wood ×1 → WASD 走到 grass_01 左键采 grass ×2
##   → B 开背包 → 真左键点「火把（现在能做）」合成 → 关 B → 按键 1 选中火把（持握）
##   → 守夜到天亮（tod 走完 480 s；status tick / 体力消耗 / 死亡结算 全开；昼 300 + 夜 180）
##   → 天亮断言 day_index=2、hp>0、未死亡、temp≥35、HUD「第 2 天 · 白昼」+ 截图（夜段带夜色/火光）
## 时间缩放：为压缩 3 档总墙钟，Engine.time_scale=4.0（游戏时钟 480 s/档 → 墙钟 ~120 s/档）；证据 meta.time_scale 注明。

const RUNS := 3
const CRAFT_CLICK_POS := Vector2(389.0, 538.0)   # B 界面制作区第一条「火把（现在能做）」按钮（与 wp9_b2_01 同坐标）

var ev_dir: String = ""
var time_scale: float = 4.0
var runs_out: Array = []
var runs_n: int = RUNS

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
var death: DeathManager
var threat_ai: ThreatAI
var ov: NightOverlay
var tables: GameTables

func _initialize() -> void:
	call_deferred("_run")

func _out_dir() -> String:
	if ev_dir == "":
		ev_dir = ProjectSettings.globalize_path("res://").path_join("../qa/gates/S0_MAP1_20261223/wp9_survive3").simplify_path()
	DirAccess.make_dir_recursive_absolute(ev_dir)
	return ev_dir

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _wait_wall(ms: int) -> void:
	var s := Time.get_ticks_msec()
	while Time.get_ticks_msec() - s < ms:
		await process_frame

func _win(p: Vector2) -> Vector2:
	return root.get_final_transform() * (main.world_to_screen(p) if main != null and main.has_method("world_to_screen") else p)

func _mouse_move(p: Vector2) -> void:
	var wp := _win(p)
	var mm := InputEventMouseMotion.new()
	mm.position = wp
	mm.global_position = wp
	Input.parse_input_event(mm)
	Input.flush_buffered_events()
	await _frames(1)

func _mouse_click(p: Vector2) -> void:
	var wp := _win(p)
	var mm := InputEventMouseMotion.new()
	mm.position = wp
	mm.global_position = wp
	Input.parse_input_event(mm)
	Input.flush_buffered_events()
	await _frames(1)
	for pressed in [true, false]:
		var mb := InputEventMouseButton.new()
		mb.button_index = MOUSE_BUTTON_LEFT
		mb.pressed = pressed
		mb.position = wp
		mb.global_position = wp
		Input.parse_input_event(mb)
		Input.flush_buffered_events()
		await _frames(1)

## UI 点击：p 为屏幕（视口）坐标，原样送事件（不经过 world_to_screen；HUD/面板不随相机）
func _ui_click(p: Vector2) -> void:
	var wp := root.get_final_transform() * p
	var mm := InputEventMouseMotion.new()
	mm.position = wp
	mm.global_position = wp
	Input.parse_input_event(mm)
	Input.flush_buffered_events()
	await _frames(1)
	for pressed in [true, false]:
		var mb := InputEventMouseButton.new()
		mb.button_index = MOUSE_BUTTON_LEFT
		mb.pressed = pressed
		mb.position = wp
		mb.global_position = wp
		Input.parse_input_event(mb)
		Input.flush_buffered_events()
		await _frames(1)

func _key_event(code: int, pressed: bool) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = code
	ev.keycode = code
	ev.pressed = pressed
	Input.parse_input_event(ev)
	Input.flush_buffered_events()

func _tap(code: int, hold_ms: int = 30) -> void:
	_key_event(code, true)
	await _wait_wall(hold_ms)
	_key_event(code, false)
	await _frames(2)

## 纯 WASD 按住走向 target（与真人按键一致：每物理帧按差值按/松 W/A/S/D）
func _walk_near(target: Vector2, stop_px: float = 30.0, timeout_ms: int = 20000) -> Dictionary:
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

func _shot(name: String, note: String = "") -> Dictionary:
	await process_frame
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	var path := _out_dir().path_join(name)
	var err := img.save_png(path)
	print("SHOT %s (%dx%d err=%d) time_s=%.1f %s" % [name, img.get_width(), img.get_height(), err, ev0.time_s, note])
	var rec_s: Dictionary = {"name": name, "path": path, "w": img.get_width(), "h": img.get_height(), "err": err, "time_s": snappedf(ev0.time_s, 0.01), "note": note}
	return rec_s

func _run() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("--evidence="):
			ev_dir = s.split("=")[1]
		elif s.begins_with("--timescale="):
			time_scale = float(s.split("=")[1])
		elif s.begins_with("--runs="):
			runs_n = int(s.split("=")[1])
	_out_dir()
	Engine.time_scale = time_scale
	tables = GameTables.get_shared()
	var ok_n := 0
	for i in runs_n:
		var r: Dictionary = await _one_run(i + 1)
		runs_out.append(r)
		if bool(r.get("survived", false)):
			ok_n += 1
		for st in r.get("steps", []):
			print("  [STEP] ok=%s | %s | %s" % [str((st as Dictionary).get("ok", false)), str((st as Dictionary).get("step", "")), str((st as Dictionary).get("observed", ""))])
		print("-- map1_survive3 RUN %d/%d: survived=%s hp=%.1f temp=%.2f day=%d wall=%d ms game_t=%.1f" % [i + 1, RUNS, str(r.get("survived", false)), float(r.get("hp", -1.0)), float(r.get("temp", -1.0)), int(r.get("day_index", -1)), int(r.get("wall_ms", -1)), float(r.get("game_t_end", -1.0))])
	Engine.time_scale = 1.0
	var out := {
		"meta": {"test": "map1_survive3", "runs": RUNS, "passed": ok_n, "time_scale": time_scale,
			"time_scale_note": "为压缩 3 档总墙钟，Engine.time_scale=%.1f（游戏时钟 480 s/档 → 墙钟 ~%.0f s/档）；输入通道/状态 tick/死亡结算均与真实运行同一代码路径" % [time_scale, 480.0 / maxf(0.1, time_scale)],
			"path": "map_v1 档（--map-profile=map_v1）：全新 main.tscn 实例 → WASD 至 tree_01（按 id 取世界坐标，经 world_to_screen 换算成窗口点击）左键采 wood×1 → WASD 至 grass_01 左键采 grass×2 → B 开背包 → 真左键点「火把（现在能做）」合成 → 关 B → 按键 1 选中火把 → 守夜到天亮（t≥480，day_index=2）→ 断言 hp>0、未死亡、temp≥35",
			"config": {"status_ticker": true, "enforce_stamina_costs": true, "death_manager": true, "threat_ai": false, "manual_submit": true, "llm": false}},
		"runs": runs_out,
		"summary": "== MAP1 SURVIVE3 (map_v1): PASS %d/%d ==" % [ok_n, RUNS],
	}
	var f := FileAccess.open(_out_dir().path_join("map1_survive3.json"), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(out, "  ", true))
		f.close()
	print("== MAP1 SURVIVE3 (map_v1): PASS %d/%d ==" % [ok_n, RUNS])
	quit(0 if ok_n == RUNS else 1)

func _one_run(idx: int) -> Dictionary:
	var wall0 := Time.get_ticks_msec()
	var steps: Array = []
	var shots: Array = []
	var rec := {"run": idx, "steps": steps, "shots": shots}
	# ---- 全新档：全新 main.tscn 实例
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
	death = main.death_manager
	threat_ai = main.threat_ai
	ov = main.night_overlay
	gw.manual_submit = true
	ticker.enabled = true
	death.enabled = true
	threat_ai.enabled = false
	tables.enforce_stamina_costs = true
	await _frames(3)
	var fresh: Dictionary = {
		"day_index": ev0.day_index, "time_s": snappedf(ev0.time_s, 0.01), "bag": world.bag.duplicate(),
		"entities": api.count(), "player_pos": [player.pos.x, player.pos.y], "hp": float(player.state["hp"]), "temp": float(player.state["temp"]),
		"auto_time": ev0.auto_time, "ticker_enabled": ticker.enabled, "death_enabled": death.enabled,
	}
	rec["fresh"] = fresh
	var fresh_ok: bool = ev0.day_index == 1 and ev0.time_s < 12.0 and int(world.bag.get("berry", 0)) == 2 and int(world.bag.get("wood", 0)) == 0 and int(world.bag.get("torch", 0)) == 0 and api.count() == world.layout_entries().size() + 2 and is_equal_approx(float(player.state["hp"]), 100.0)
	steps.append({"step": "全新档", "ok": fresh_ok, "observed": "day_index=%d time_s=%.1f bag=%s entities=%d hp=%.0f temp=%.2f auto_time=%s" % [ev0.day_index, ev0.time_s, str(world.bag), api.count(), float(player.state["hp"]), float(player.state["temp"]), str(ev0.auto_time)], "t_game": snappedf(ev0.time_s, 0.01)})
	shots.append(await _shot("map1_survive3_run%d_01_open.png" % idx, "全新档首屏（表盘「%s」/天数「%s」）" % [hud.get_dial_text(), hud.get_day_text()]))
	# ---- 采 wood ×1：WASD 到 tree_01 → 悬停 → 左键
	var tree01: WorldObject = api.get_entity("tree_01") as WorldObject
	var w1 := await _walk_near(tree01.pos, 30.0)
	await _mouse_move(tree01.pos)
	await _frames(1)
	var wood0 := int(world.bag.get("wood", 0))
	await _mouse_click(tree01.pos)
	await _frames(2)
	var wood1 := int(world.bag.get("wood", 0))
	var cmd_t: Dictionary = il.get_last_command().duplicate(true)
	steps.append({"step": "WASD 到 tree_01 + 左键采 wood", "ok": wood1 >= wood0 + 1 and float(w1["dist"]) <= 34.0, "observed": "walk dist=%.1f px / %d ms；hover=%s cmd.kind=%s ok=%s text=\"%s\"；wood %d→%d；tree_01 remaining=%d；stamina=%.1f" % [float(w1["dist"]), int(w1["ms"]), _hover_id(), String(cmd_t.get("kind", "")), str(cmd_t.get("ok", false)), String(cmd_t.get("text", "")), wood0, wood1, (api.get_entity("tree_01") as WorldObject).remaining if api.has_entity("tree_01") else -1, float(player.state["stamina"])], "t_game": snappedf(ev0.time_s, 0.01)})
	rec["cmd_tree"] = cmd_t
	# ---- 采 grass ×2：WASD 到 grass_01 → 左键 ×2（grass_01 remaining=2）
	var grass01: WorldObject = api.get_entity("grass_01") as WorldObject
	var w2 := await _walk_near(grass01.pos, 30.0)
	await _mouse_move(grass01.pos)
	await _frames(1)
	var g0 := int(world.bag.get("grass", 0))
	var g_cmds: Array = []
	for k in 2:
		await _mouse_click(grass01.pos)
		g_cmds.append(String(il.get_last_command().get("text", "")))
		await _wait_wall(250)
	await _frames(2)
	var g1 := int(world.bag.get("grass", 0))
	steps.append({"step": "WASD 到 grass_01 + 左键采 grass ×2", "ok": g1 >= g0 + 2 and float(w2["dist"]) <= 34.0, "observed": "walk dist=%.1f px / %d ms；两次左键：%s；grass %d→%d；bag=%s；stamina=%.1f" % [float(w2["dist"]), int(w2["ms"]), str(g_cmds), g0, g1, str(world.bag), float(player.state["stamina"])], "t_game": snappedf(ev0.time_s, 0.01)})
	# ---- B 开背包 → 火把「现在能做」置顶 → 真左键合成
	await _tap(KEY_B)
	await _wait_wall(150)
	var ui0: Dictionary = bag_ui.get_state()
	var panel_ok: bool = bool(ui0["open"]) and (ui0["craft_texts"] as Array)[0] == "火把（现在能做）"
	shots.append(await _shot("map1_survive3_run%d_02_craft_panel.png" % idx, "B 界面制作区：%s（bag=%s）" % [str(ui0["craft_texts"]), str(world.bag)]))
	await _ui_click(CRAFT_CLICK_POS)  # UI 按钮坐标 = 屏幕坐标，不经 world_to_screen（map_v1 相机下必须原样点）
	var tc0 := Time.get_ticks_msec()
	var done_ok := false
	while Time.get_ticks_msec() - tc0 < 4000:
		if not crafting.is_crafting() and int(world.bag.get("torch", 0)) >= 1:
			done_ok = true
			break
		await process_frame
	await _wait_wall(120)
	var ui1: Dictionary = bag_ui.get_state()
	var torch_n := int(world.bag.get("torch", 0))
	steps.append({"step": "B 开背包 → 真左键点「火把（现在能做）」→ 合成得火把", "ok": panel_ok and done_ok and torch_n >= 1, "observed": "B 开=%s；合成前制作区=%s；点击 (%.0f,%.0f)；合成中→完成 %s（%d ms）；torch=%d；合成后制作区=%s；craft_log=%s" % [str(ui0["open"]), str(ui0["craft_texts"]), CRAFT_CLICK_POS.x, CRAFT_CLICK_POS.y, str(done_ok), Time.get_ticks_msec() - tc0, torch_n, str(ui1["craft_texts"]), str(crafting.craft_log.slice(maxi(0, crafting.craft_log.size() - 1)))], "t_game": snappedf(ev0.time_s, 0.01)})
	rec["craft"] = {"panel_ok": panel_ok, "done": done_ok, "ms": Time.get_ticks_msec() - tc0, "torch": torch_n, "craft_texts_before": ui0["craft_texts"], "craft_texts_after": ui1["craft_texts"]}
	await _tap(KEY_B)
	await _wait_wall(120)
	# ---- 按键 1 选中火把（持握）
	await _tap(KEY_1)
	await _frames(2)
	var held_ok: bool = il.is_torch_held() and il.get_selected_hotbar() == 0
	steps.append({"step": "按 1 选中火把（持握）", "ok": held_ok, "observed": "is_torch_held=%s selected=%d HUD天数=\"%s\" 表盘=\"%s\"" % [str(il.is_torch_held()), il.get_selected_hotbar(), hud.get_day_text(), hud.get_dial_text()], "t_game": snappedf(ev0.time_s, 0.01)})
	# ---- 守夜到天亮（游戏时钟走完 480 s）：夜段中途截图（夜色 + 火把暖光）
	var night_shot: Dictionary = {}
	var midnight_snap: Dictionary = {}
	var temp_trace: Array = []
	var min_temp := 99.0
	var min_hp := 999.0
	var ok_dawn := false
	var wall_guard := Time.get_ticks_msec()
	while Time.get_ticks_msec() - wall_guard < 200000:
		var ts := ev0.time_s
		var hpv := float(player.state["hp"])
		var tmp := float(player.state["temp"])
		min_temp = minf(min_temp, tmp)
		min_hp = minf(min_hp, hpv)
		if int(temp_trace.size()) < 12 and fmod(ts, 48.0) < 1.0:
			if temp_trace.is_empty() or absf(float((temp_trace[temp_trace.size() - 1] as Dictionary).get("t", -99.0)) - ts) > 8.0:
				temp_trace.append({"t": snappedf(ts, 0.01), "temp": snappedf(tmp, 0.01), "hp": snappedf(hpv, 0.01)})
		if midnight_snap.is_empty() and ts >= 310.0:
			var st_ov: Dictionary = ov.get_state()
			var lights: Array = st_ov["lights"] as Array
			midnight_snap = {"t": snappedf(ts, 0.01), "night_factor": float(st_ov["night_factor"]), "night_alpha_now": float(st_ov["night_alpha_now"]), "lights": lights.duplicate(true)}
			night_shot = await _shot("map1_survive3_run%d_03_night_torch.png" % idx, "夜段：夜色压暗 alpha=%.2f + 火把暖光（lights=%d，torch radius=%.0f px）｜temp=%.2f hp=%.1f HUD=\"%s\"" % [float(st_ov["night_alpha_now"]), lights.size(), float(st_ov["torch_radius_px"]), tmp, hpv, hud.get_day_text()])
			shots.append(night_shot)
			steps.append({"step": "夜段截图（夜色 + 火把暖光）", "ok": float(st_ov["night_factor"]) >= 0.999 and lights.size() == 1, "observed": "t=%.1f night_factor=%.2f alpha=%.2f lights=%s HUD=\"%s\" is_torch_held=%s" % [ts, float(st_ov["night_factor"]), float(st_ov["night_alpha_now"]), str(lights), hud.get_day_text(), str(il.is_torch_held())], "t_game": snappedf(ts, 0.01)})
		if ev0.day_index >= 2 and ts >= 483.0:
			ok_dawn = true
			break
		if death.is_dead():
			break
		await process_frame
	rec["midnight"] = midnight_snap
	# ---- 天亮断言
	await _frames(3)
	var dawn_shot: Dictionary = await _shot("map1_survive3_run%d_04_dawn_day2.png" % idx, "天亮 day_index=%d time_s=%.1f hp=%.1f temp=%.2f HUD=\"%s\"" % [ev0.day_index, ev0.time_s, float(player.state["hp"]), float(player.state["temp"]), hud.get_day_text()])
	shots.append(dawn_shot)
	var hp_end := float(player.state["hp"])
	var temp_end := float(player.state["temp"])
	var survived: bool = ok_dawn and hp_end > 0.0 and not death.is_dead() and temp_end >= 35.0 and ev0.day_index >= 2
	var nf_ends: Array = []
	for e in ev0.end_log:
		if String((e as Dictionary).get("evt", "")) == "nightfall":
			nf_ends.append((e as Dictionary).duplicate(true))
	steps.append({"step": "天亮存活判定", "ok": survived, "observed": "day_index=%d time_s=%.1f hp=%.1f temp=%.2f hunger=%.1f stamina=%.1f 未死亡=%s HUD=\"%s\" nightfall结束=%s" % [ev0.day_index, ev0.time_s, hp_end, temp_end, float(player.state["hunger"]), float(player.state["stamina"]), str(not death.is_dead()), hud.get_day_text(), str(nf_ends)], "t_game": snappedf(ev0.time_s, 0.01)})
	var steps_ok := true
	for s in steps:
		if not bool((s as Dictionary).get("ok", false)):
			steps_ok = false
	rec["steps_ok"] = steps_ok
	rec["survived"] = survived
	rec["hp"] = snappedf(hp_end, 0.01)
	rec["temp"] = snappedf(temp_end, 0.01)
	rec["hunger"] = snappedf(float(player.state["hunger"]), 0.01)
	rec["stamina"] = snappedf(float(player.state["stamina"]), 0.01)
	rec["day_index"] = ev0.day_index
	rec["game_t_end"] = snappedf(ev0.time_s, 0.01)
	rec["min_temp"] = snappedf(min_temp, 0.01)
	rec["min_hp"] = snappedf(min_hp, 0.01)
	rec["temp_trace"] = temp_trace
	rec["hud_day"] = hud.get_day_text()
	rec["nightfall_event_log"] = ev0.event_log.duplicate(true)
	rec["nightfall_end_log"] = nf_ends
	rec["death_log"] = death.death_log.duplicate(true)
	rec["wall_ms"] = Time.get_ticks_msec() - wall0
	main.queue_free()
	await _frames(4)
	return rec

func _hover_id() -> String:
	return String(il.hovered_id) if il.get("hovered_id") != null else ""