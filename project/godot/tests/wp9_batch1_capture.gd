extends SceneTree
## S0 WP9 · 批 1 实机截图（窗口模式 1280×720，不接 LLM）
## 运行：Godot --path project/godot --script res://tests/wp9_batch1_capture.gd -- --evidence=<dir>（不要 --headless）
## 覆盖：首屏 8 掉落物 / 采集后 HUD 计数 / 8 件全部拾取 / B 界面打开 / 一键整理后 / 选孢果吃（1.5 s）中 / 吃完 hunger 95
## 证据：wp9_b1_01…07_*.png + wp9_b1_capture.json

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

func _key(k: int) -> void:
	for pressed in [true, false]:
		var e := InputEventKey.new()
		e.physical_keycode = k
		e.keycode = k
		e.pressed = pressed
		Input.parse_input_event(e)
		Input.flush_buffered_events()
	await _frames(1)

func _shot(name: String, note: String = "") -> Image:
	await process_frame
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	var path := _out_dir().path_join(name)
	var err := img.save_png(path)
	print("SHOT %s -> %s (%dx%d, err=%d) %s" % [name, path, img.get_width(), img.get_height(), err, note])
	shots.append({"name": name, "w": img.get_width(), "h": img.get_height(), "err": err, "note": note, "t_ms": Time.get_ticks_msec()})
	return img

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
	var bag_before: Dictionary = world.bag.duplicate()
	if gw != null:
		gw.manual_submit = true
	if ev0 != null:
		ev0.set_enabled(false)
		ev0.auto_time = false
		ev0.time_s = 60.0
	ticker.enabled = false
	tables.enforce_stamina_costs = true
	player.pos = GameWorld.SPAWN_PLAYER
	partner.pos = GameWorld.SPAWN_PARTNER
	await _wait(300)
	print("== WP9 batch1 CAPTURE window=%s viewport=%s entities=%d bag=%s ==" % [str(DisplayServer.window_get_size()), str(root.get_visible_rect().size), api.count(), str(world.bag)])

	# ---- 01 开档首屏：8 件保底掉落物 + 树/岩/草/腐犬/玩家/搭子
	await _shot("wp9_b1_01_first_screen_8_items.png", "开档首屏：8 掉落物 %s" % str(_item_positions(api)))

	# ---- 02 采集入包：真左键点 grass_03（900,420）两次 → HUD 快捷栏 5 菌丝 ×2
	player.pos = Vector2(900.0, 450.0)
	await _wait(200)
	await _mouse_move(Vector2(900.0, 420.0))
	await _mouse_click(Vector2(900.0, 420.0))
	await _wait(150)
	await _mouse_click(Vector2(900.0, 420.0))
	await _wait(150)
	await _shot("wp9_b1_02_after_gather_hud.png", "grass_03 采空 ×2；bag=%s；HUD 反馈「%s」" % [str(world.bag), hud.get_feedback_text()])
	var gather_state := {"bag": world.bag.duplicate(), "grass_03_gone": not api.has_entity("grass_03"), "feedback": hud.get_feedback_text(), "yield_log_n": world.yield_log.size()}

	# ---- 03 8 件全部拾取：实走（move_target）到位 + SPACE
	var ids := ["item_flint_01", "item_flint_02", "item_wood_01", "item_wood_02", "item_grass_01", "item_grass_02", "item_grass_03", "item_stone_01"]
	for id in ids:
		var it: WorldObject = api.get_entity(id) as WorldObject
		if it == null:
			continue
		player.set_move_target(api.clamp_to_play_area(it.pos + Vector2(0, 22)))
		var t0 := Time.get_ticks_msec()
		while player.has_move_target() and Time.get_ticks_msec() - t0 < 6000:
			await process_frame
		await _frames(2)
		await _key(KEY_SPACE)
		await _frames(1)
	player.pos = GameWorld.SPAWN_PLAYER
	await _wait(200)
	await _shot("wp9_b1_03_all_8_picked.png", "8 件拾取后 bag=%s；HUD 槽计数 %s" % [str(world.bag), _hud_counts(hud)])
	var pick_state := {"bag": world.bag.duplicate(), "items_left": api.in_radius(GameWorld.SPAWN_PLAYER, 9999.0, ["item"]).size(), "hud": _hud_counts(hud)}

	# ---- 04 B 界面打开
	await _key(KEY_B)
	await _wait(200)
	await _shot("wp9_b1_04_bag_ui_open.png", "B 界面：%s" % str(bag_ui.get_state()["title"]))
	var ui_open := bag_ui.get_state()

	# ---- 05 一键整理：真点击界面内 [整理] 按钮（面板 (250,108)+按钮 (24,304) 220×36 → 中心 (384,430)）
	await _mouse_click(Vector2(384.0, 430.0))
	await _wait(200)
	if String(il.get_last_command().get("kind", "")) != "sort":
		print("NOTE [整理] 真点击未命中 → 直接调用 bag_ui._on_sort_pressed()（回退）")
		bag_ui._on_sort_pressed()
		await _wait(100)
	await _shot("wp9_b1_05_after_sort.png", "整理后：%s" % String(il.get_last_command().get("text", "")))
	var sort_cmd: Dictionary = il.get_last_command().duplicate(true)

	# ---- 06 界面内左键点快捷栏 3「孢果」槽 → 开始吃（1.5 s）：面板 (250,108)+槽 (24+2*93, 92) 86×42 → 中心 (503,221)
	var h0 := float(player.state["hunger"])
	await _mouse_click(Vector2(503.0, 221.0))
	await _wait(350)
	var eat_started: bool = il.is_eating()
	if not eat_started:
		print("NOTE 孢果槽真点击未命中 → 直接调用 bag_ui._on_hot_pressed(2)（回退）")
		bag_ui._on_hot_pressed(2)
		await _wait(200)
	await _shot("wp9_b1_06_berry_eating.png", "选中孢果并开吃：eat_state=%s detail=「%s」" % [str(il.get_eat_state()), String(bag_ui.get_state()["detail_text"])])
	var t_e := Time.get_ticks_msec()
	while il.eat_count < 1 and Time.get_ticks_msec() - t_e < 3000:
		await process_frame
	var eat_ms := Time.get_ticks_msec() - t_e
	# 关掉 B 界面看 HUD 饥饿条（hunger 80 → 95）
	await _key(KEY_B)
	await _wait(120)
	var h1 := float(player.state["hunger"])
	await _shot("wp9_b1_07_after_eat_hunger95.png", "吃完：hunger %.1f→%.1f，berry=%d，反馈「%s」" % [h0, h1, int(world.bag.get("berry", 0)), hud.get_feedback_text()])

	var out := {
		"shots": shots,
		"before": {"bag": bag_before, "hunger": 80.0},
		"gather": gather_state,
		"pick": pick_state,
		"ui_open": {"title": ui_open["title"], "hotbar_texts": ui_open["hotbar_texts"], "bag_texts": ui_open["bag_texts"], "hint": ui_open["hint"], "detail": ui_open["detail_text"]},
		"sort": sort_cmd,
		"eat": {"h0": h0, "h1": h1, "eat_ms_after_first_bite": eat_ms, "eat_count": il.eat_count, "bag": world.bag.duplicate(), "eat_log": il.eat_log.duplicate(true), "feedback": hud.get_feedback_text()},
		"final": {"pos": [player.pos.x, player.pos.y], "stamina": float(player.state["stamina"]), "hunger": float(player.state["hunger"])},
	}
	var f := FileAccess.open(_out_dir().path_join("wp9_b1_capture.json"), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(out, "  ", false))
		f.close()
	print("WP9 batch1 CAPTURE DONE → %s（shots=%d）" % [_out_dir(), shots.size()])
	quit(0)

func _item_positions(api: EntityAPI) -> Array:
	var out: Array = []
	for e in api.all():
		if e.entity_kind == "item":
			out.append(e.id)
	out.sort()
	return out

func _hud_counts(hud: S0Hud) -> Dictionary:
	var d := {}
	for s in hud._hotbar_slots:
		d[String(s["key"])] = (s["count"] as Label).text
	return d