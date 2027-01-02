extends SceneTree
## S0 WP9 · 批 2 实机截图（窗口模式 1280×720，不接 LLM）
## 运行：Godot --path project/godot --script res://tests/wp9_batch2_capture.gd -- --evidence=<dir>（不要 --headless）
## 覆盖：B 界面制作区（能做的置顶）/ 合成中 / 合成完成 / 营火红判 / 营火绿判放置即点燃 / 腐犬前摇红圈 / 死亡面板三行
## 证据：wp9_b2_01…07_*.png + wp9_b2_capture.json

var ev_dir: String = ""
var shots: Array = []

func _initialize() -> void:
	call_deferred("_run")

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

func _mouse_move(p: Vector2) -> void:
	var wp := _win(p)
	var mm := InputEventMouseMotion.new()
	mm.position = wp
	mm.global_position = wp
	Input.parse_input_event(mm)
	Input.flush_buffered_events()
	await _frames(1)

func _mouse_click(p: Vector2, btn: int = MOUSE_BUTTON_LEFT) -> void:
	var wp := _win(p)
	var mm := InputEventMouseMotion.new()
	mm.position = wp
	mm.global_position = wp
	Input.parse_input_event(mm)
	Input.flush_buffered_events()
	await _frames(1)
	var down := InputEventMouseButton.new()
	down.button_index = btn
	down.pressed = true
	down.position = wp
	down.global_position = wp
	Input.parse_input_event(down)
	Input.flush_buffered_events()
	await _frames(1)
	var up := InputEventMouseButton.new()
	up.button_index = btn
	up.pressed = false
	up.position = wp
	up.global_position = wp
	Input.parse_input_event(up)
	Input.flush_buffered_events()
	await _frames(1)

func _key(k: int) -> void:
	for pressed in [true, false]:
		var e := InputEventKey.new()
		e.physical_keycode = k
		e.keycode = k
		e.pressed = pressed
		Input.parse_input_event(e)
		Input.flush_buffered_events()
	await _frames(1)

func _set_bag(world: GameWorld, d: Dictionary) -> void:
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

func _shot(name: String, note: String = "") -> void:
	await process_frame
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	var path := _out_dir().path_join(name)
	var err := img.save_png(path)
	print("SHOT %s -> %s (%dx%d, err=%d) %s" % [name, path, img.get_width(), img.get_height(), err, note])
	shots.append({"name": name, "w": img.get_width(), "h": img.get_height(), "err": err, "note": note, "t_ms": Time.get_ticks_msec()})

func _run() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("--evidence="):
			ev_dir = s.split("=")[1]
	var scene: PackedScene = load("res://scenes/main.tscn")
	var main: Node = scene.instantiate()
	root.add_child(main)
	await _frames(6)
	var world: GameWorld = main.get_node("World") as GameWorld
	var api: EntityAPI = main.get_node("EntityAPI") as EntityAPI
	var player: PlayerEntity = main.get_node("Entities/Player") as PlayerEntity
	var partner: PartnerEntity = main.get_node("Entities/Partner") as PartnerEntity
	var hud: S0Hud = main.get_node("HUD") as S0Hud
	var il: InputMapLayer = main.get_node("InputLayer") as InputMapLayer
	var ev0: EventV0 = main.get_node("EventV0") as EventV0
	var gw: ModelGateway = main.get_node("ModelGateway") as ModelGateway
	var tables: GameTables = GameTables.get_shared()
	var ticker: StatusTicker = main.status_ticker
	var bag_ui: BagUI = main.bag_ui
	var crafting: CraftingModel = main.crafting
	var threat_ai: ThreatAI = main.threat_ai
	var death: DeathManager = main.death_manager
	var panel: DeathPanel = main.death_panel
	if gw != null:
		gw.manual_submit = true
	if ev0 != null:
		ev0.set_enabled(false)
		ev0.auto_time = false
		ev0.time_s = 60.0
	ticker.enabled = false
	tables.enforce_stamina_costs = false
	death.enabled = true
	threat_ai.enabled = false
	player.pos = GameWorld.SPAWN_PLAYER
	partner.pos = GameWorld.SPAWN_PARTNER
	partner.set_macro("M_HOLD")
	await _wait(300)
	var out := {"shots": shots}
	print("== WP9 batch2 CAPTURE window=%s viewport=%s entities=%d bag=%s ==" % [str(DisplayServer.window_get_size()), str(root.get_visible_rect().size), api.count(), str(world.bag)])

	# ---- 01 B 界面制作区（两条都能做 → 都显示「现在能做」）
	_set_bag(world, {"berry": 2, "wood": 3, "grass": 2, "stone": 2})
	await _key(KEY_B)
	await _wait(200)
	await _shot("wp9_b2_01_craft_panel.png", "B 界面制作区：%s" % str(bag_ui.get_state()["craft_texts"]))
	var st1: Dictionary = bag_ui.get_state()

	# ---- 02 真左键点火把配方 → 合成中（0.8 s 窗内）
	await _mouse_click(Vector2(389.0, 538.0))
	await _wait(330)
	var mid: Dictionary = bag_ui.get_state()
	await _shot("wp9_b2_02_crafting_mid.png", "合成中：%s ｜ last_cmd=%s" % [String(mid["craft_status"]), String(il.get_last_command().get("text", ""))])
	var ok_done := await _wait_until(func(): return not crafting.is_crafting(), 3000)
	await _wait(120)
	var st3: Dictionary = bag_ui.get_state()
	await _shot("wp9_b2_03_craft_done.png", "合成完成：torch=%d，制作区=%s，反馈「%s」" % [int(world.bag.get("torch", 0)), str(st3["craft_texts"]), hud.get_feedback_text()])
	out["craft"] = {"panel_both": st1["craft_texts"], "mid_status": mid["craft_status"], "done": ok_done, "after": st3["craft_texts"], "bag": world.bag.duplicate(), "craft_log": crafting.craft_log.duplicate(true), "click_cmd": il.get_last_command().duplicate(true)}
	await _key(KEY_B)
	await _wait(150)

	# ---- 04 营火红判：选中营火，点距营地 >8 m 的空地 (900,250)
	_set_bag(world, {"berry": 2, "campfire": 1})
	await _key(KEY_2)
	await _mouse_move(Vector2(900.0, 250.0))
	await _mouse_click(Vector2(900.0, 250.0))
	await _wait(120)
	await _shot("wp9_b2_04_campfire_red.png", "红判（>8 m）：%s「%s」" % [String(il.get_last_command().get("color", "")), String(il.get_last_command().get("text", ""))])
	var lc_red: Dictionary = il.get_last_command().duplicate(true)

	# ---- 05 营火绿判：真左键点 (560,470) → 落点=点击点，放即点燃（玩家站远一点，避免与玩家重叠被判红）
	player.pos = Vector2(620.0, 545.0)
	await _wait(100)
	await _mouse_move(Vector2(560.0, 470.0))
	await _mouse_click(Vector2(560.0, 470.0))
	await _wait(150)
	var cf: WorldObject = api.get_entity("campfire_01") as WorldObject
	await _shot("wp9_b2_05_campfire_lit.png", "绿判放置即点燃：%s pos=%s lit=%d 反馈「%s」" % [String(il.get_last_command().get("color", "")), (str(cf.pos) if cf != null else "null"), world.lit_campfire_count(), hud.get_feedback_text()])
	out["campfire"] = {"red": lc_red, "green": il.get_last_command().duplicate(true), "lit": world.lit_campfire_count(), "campfire_pos": ([cf.pos.x, cf.pos.y] if cf != null else []), "bag": world.bag.duplicate()}

	# ---- 06 腐犬前摇红圈：夜 + AI 开，玩家贴到 0.94 m → windup 瞬间抓拍（红圈 0.6 s）
	var th: WorldObject = api.get_entity("threat_01") as WorldObject
	ev0.time_s = 350.0
	ev0._nightfall_day = ev0.day_index
	player.state["hp"] = 100.0
	player.state["temp"] = 36.5
	partner.pos = Vector2(300.0, 300.0)
	threat_ai.enabled = true
	threat_ai.reset()
	await _frames(1)
	player.pos = th.pos + Vector2(-30.0, 0.0)
	var ok_w := await _wait_until(func(): return threat_ai.state_of("threat_01") == "windup", 2000)
	await _shot("wp9_b2_06_threat_windup_ring.png", "腐犬前摇红圈（windup=%s）：ring=%s hp=%.0f" % [str(threat_ai.state_of("threat_01")), str(threat_ai.is_ring_visible()), float(player.state["hp"])])
	var ok_h := await _wait_until(func(): return threat_ai.hit_log.size() >= 1, 1500)
	out["threat"] = {"windup_shot_ok": ok_w, "hit": ok_h, "hit_log": threat_ai.hit_log.duplicate(true), "windup_log": threat_ai.windup_log.duplicate(true), "player_hp": float(player.state["hp"])}
	threat_ai.enabled = false

	# ---- 07 死亡面板（hp=0 立即死亡：贴脸在腐犬 3 m 内 + 刚被咬 → threat 死因；三行 + [重开一局]）
	player.pos = th.pos + Vector2(30.0, 0.0)
	await _frames(2)
	player.state["hp"] = 0.0
	var ok_d := await _wait_until(func(): return death.is_dead(), 1500)
	await _wait(80)
	await _shot("wp9_b2_07_death_panel.png", "死亡面板：%s ｜ %s" % [str(death.lines), str(panel.get_state().get("button", ""))])
	out["death"] = {"dead": ok_d, "cause": death.cause, "lines": death.lines, "panel": panel.get_state(), "death_log": death.death_log.duplicate(true)}

	var f := FileAccess.open(_out_dir().path_join("wp9_b2_capture.json"), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(out, "  ", false))
		f.close()
	print("WP9 batch2 CAPTURE DONE -> %s (shots=%d)" % [_out_dir(), shots.size()])
	quit(0)