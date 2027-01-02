extends SceneTree
## S0 WP7 实机截图（窗口模式 1280×720）：Q 轮盘 / F 指向（孢塔·地面）/ G 吹哨（气泡 + 召回到位）
## 运行：Godot --path project/godot --script res://tests/wp7_capture.gd -- --evidence=<dir>
## 证据落盘：wp7_cap_01_wheel_open.png / wp7_cap_02_wheel_pick_return.png / wp7_cap_03_point_gather.png /
##           wp7_cap_04_point_ground.png / wp7_cap_05_whistle_bubble.png / wp7_cap_06_whistle_follow.png
## stdout（重定向 wp7_capture.out.log）逐条打印：通路 / 耗时 / 宏 / src / 距离 / 气泡

var ev_dir: String = ""

func _initialize() -> void:
	call_deferred("_run")

func _out_dir() -> String:
	if ev_dir == "":
		ev_dir = ProjectSettings.globalize_path("res://").path_join("../qa/gates/S0_WP7_20261222").simplify_path()
	DirAccess.make_dir_recursive_absolute(ev_dir)
	return ev_dir

func _shot(name: String) -> void:
	await process_frame
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	var path := _out_dir().path_join(name)
	var err := img.save_png(path)
	print("SHOT %s -> %s (%dx%d, err=%d)" % [name, path, img.get_width(), img.get_height(), err])

func _wait(ms: int) -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < ms:
		await process_frame

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func win(p: Vector2) -> Vector2:
	return root.get_final_transform() * p

func mouse_move(p: Vector2) -> void:
	var mv := InputEventMouseMotion.new()
	mv.position = win(p)
	mv.global_position = win(p)
	Input.parse_input_event(mv)
	Input.flush_buffered_events()

func mouse_click(p: Vector2) -> void:
	mouse_move(p)
	for pressed in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.position = win(p)
		ev.global_position = win(p)
		ev.button_index = MOUSE_BUTTON_LEFT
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

func _run() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("--evidence="):
			ev_dir = s.split("=")[1]
	var scene: PackedScene = load("res://scenes/main.tscn")
	var main: Node = scene.instantiate()
	root.add_child(main)
	await _frames(4)
	var world: GameWorld = main.get_node("World") as GameWorld
	var partner: PartnerEntity = main.get_node("Entities/Partner") as PartnerEntity
	var player: Entity = main.get_node("Entities/Player") as Entity
	var runner: MacroRunner = main.get_node("MacroRunner") as MacroRunner
	var ev0: EventV0 = main.get_node("EventV0") as EventV0
	var ai_ops: AiOpsChannel = main.get_node("AiOps") as AiOpsChannel
	var input_layer: InputMapLayer = main.get_node("InputLayer") as InputMapLayer
	ev0.auto_time = false
	player.pos = Vector2(640.0, 400.0)
	partner.pos = Vector2(590.0, 432.0)
	await _wait(300)
	print("== WP7 CAPTURE window=%s viewport=%s enforce=%s ticker=%s ==" % [str(DisplayServer.window_get_size()), str(root.get_visible_rect().size), str(main.tables.enforce_stamina_costs), str(main.status_ticker.enabled)])

	# ---- ① Q 打开轮盘（悬停「回营」高亮）
	player.pos = Vector2(640.0, 400.0)
	partner.pos = Vector2(900.0, 300.0)
	partner.set_macro("M_FOLLOW")
	await _frames(2)
	key_tap(KEY_Q)
	await _frames(2)
	mouse_move(Vector2(640.0, 498.0))
	await _wait(200)
	await _shot("wp7_cap_01_wheel_open.png")
	print("CAP01 Q 打开轮盘：is_wheel_open=%s wheel.is_open=%s hover_index=%d（2=回营）" % [str(input_layer.is_wheel_open()), str(partner != null and input_layer.wheel != null and input_layer.wheel.is_open), int(input_layer.wheel.hover_index if input_layer.wheel != null else -1)])

	# ---- ② 左键点选「回营」→ 直连 M_RETURN（0 Token）
	var d0: int = runner.direct_log.size()
	var t1 := Time.get_ticks_msec()
	mouse_click(Vector2(640.0, 498.0))
	var dl: Dictionary = (runner.direct_log[runner.direct_log.size() - 1] as Dictionary) if runner.direct_log.size() > d0 else {}
	await _wait(240)
	await _shot("wp7_cap_02_wheel_pick_return.png")
	var dist_home := partner.pos.distance_to(world.HOME_POINT)
	var dur := Time.get_ticks_msec() - t1
	print("CAP02 轮盘点选「回营」：last_command=%s ｜ direct_log=%s ｜ 240 ms 时 macro=%s 距 HOME %.1f px(%.2f m)" % [str(input_layer.last_command), str(dl), partner.get_macro(), dist_home, dist_home / EntityAPI.PX_PER_M])
	var t_home := Time.get_ticks_msec()
	var arrived := false
	while Time.get_ticks_msec() - t_home < 6000:
		dist_home = partner.pos.distance_to(world.HOME_POINT)
		if dist_home <= 0.95 * EntityAPI.PX_PER_M:
			arrived = true
			break
		await process_frame
	print("CAP02 回营到位：%s ｜ 距 HOME %.1f px(%.3f m) ｜ 总耗时 %d ms ｜ macro=%s active=%s steady=%s" % [str(arrived), dist_home, dist_home / EntityAPI.PX_PER_M, Time.get_ticks_msec() - t1, partner.get_macro(), runner.active_job_intent(), str(runner.active_job().get("steady", false))])

	# ---- ③ F 指向孢塔（树 tree_02 → M_GATHER 砍倒）
	runner.abort_direct("capture_reset", "capture_reset")
	partner.set_macro("M_FOLLOW")
	partner.clear_bubble()
	player.pos = Vector2(700.0, 430.0)
	partner.pos = Vector2(520.0, 520.0)
	await _frames(3)
	mouse_move(Vector2(430.0, 560.0))
	await _frames(2)
	var t3 := Time.get_ticks_msec()
	key_tap(KEY_F)
	await _wait(200)
	await _shot("wp7_cap_03_point_gather.png")
	print("CAP03 指向 tree_02 按 F：last_command=%s ｜ 200 ms 时 macro=%s active=%s 距 tree_02 %.1f px ｜ facing·to_tree=%.4f" % [str(input_layer.last_command), partner.get_macro(), runner.active_job_intent(), partner.pos.distance_to(Vector2(430.0, 560.0)), partner.facing.dot((Vector2(430.0, 560.0) - partner.pos).normalized())])
	var done_g := false
	while Time.get_ticks_msec() - t3 < 10000:
		if not world._objects.has("tree_02"):
			done_g = true
			break
		await process_frame
	print("CAP03 M_GATHER 砍倒 tree_02：%s ｜ 总耗时 %d ms ｜ 作业结束 macro=%s active=%s ｜ 最近作业=%s" % [str(done_g), Time.get_ticks_msec() - t3, partner.get_macro(), runner.active_job_intent(), str(runner.job_records[runner.job_records.size() - 1]) if runner.job_records.size() > 0 else "{}"])

	# ---- ④ F 指向地面点 → move_to 动词直连到位（≤0.5 m）
	runner.abort_direct("capture_reset", "capture_reset")
	partner.set_macro("M_FOLLOW")
	partner.clear_bubble()
	player.pos = Vector2(700.0, 430.0)
	partner.pos = Vector2(560.0, 480.0)
	await _frames(3)
	mouse_move(Vector2(800.0, 300.0))
	await _frames(2)
	var t4 := Time.get_ticks_msec()
	key_tap(KEY_F)
	await _wait(180)
	await _shot("wp7_cap_04_point_ground.png")
	print("CAP04 指向地面 (800,300) 按 F：last_command=%s ｜ 180 ms 时 macro=%s point_move_active=%s" % [str(input_layer.last_command), partner.get_macro(), str(partner.is_point_moving())])
	var pm_ok := false
	while Time.get_ticks_msec() - t4 < 4500:
		if not partner.is_point_moving():
			pm_ok = true
			break
		await process_frame
	var dist_g := partner.pos.distance_to(Vector2(800.0, 300.0))
	print("CAP04 move_to 到位：%s ｜ 距目标 %.1f px(%.3f m) ｜ 总耗时 %d ms ｜ macro=%s（不新增宏）" % [str(pm_ok), dist_g, dist_g / EntityAPI.PX_PER_M, Time.get_ticks_msec() - t4, partner.get_macro()])

	# ---- ⑤ G 吹哨（采集中 → 打断 + 池句气泡 + 转向玩家/起步）
	runner.abort_direct("capture_reset", "capture_reset")
	partner.set_macro("M_FOLLOW")
	partner.clear_bubble()
	player.pos = Vector2(560.0, 460.0)
	partner.pos = Vector2(900.0, 300.0)
	await _frames(3)
	var gs: Dictionary = ai_ops.macro_execute("M_GATHER", {"target": "tree_03", "src": "rule", "where": "capture_prestate"})
	await _frames(2)
	var pre_intent: String = runner.active_job_intent()
	var t5 := Time.get_ticks_msec()
	key_tap(KEY_G)
	await _wait(140)
	await _shot("wp7_cap_05_whistle_bubble.png")
	print("CAP05 吹哨 G（前置作业=%s，已打断=%s）：last_command=%s ｜ 140 ms 时 macro=%s active=%s ｜ 气泡「%s」source=%s ｜ facing·to_player=%.4f ｜ 距玩家 %.1f px" % [pre_intent, str(bool(gs.get("ok", false))), str(input_layer.last_command), partner.get_macro(), runner.active_job_intent(), partner.bubble_text, partner.bubble_source, partner.facing.dot((player.pos - partner.pos).normalized()), partner.pos.distance_to(player.pos)])
	var t6 := Time.get_ticks_msec()
	var h_ok := false
	var dist_p := 9999.0
	while Time.get_ticks_msec() - t6 < 10000:
		dist_p = partner.pos.distance_to(player.pos)
		if dist_p <= 3.0 * EntityAPI.PX_PER_M:
			h_ok = true
			break
		await process_frame
	await _shot("wp7_cap_06_whistle_follow.png")
	print("CAP06 吹哨到位：%s ｜ 距玩家 %.1f px(%.2f m) ｜ 总耗时 %d ms ｜ macro=%s active=%s ｜ 最近作业=%s" % [str(h_ok), dist_p, dist_p / EntityAPI.PX_PER_M, Time.get_ticks_msec() - t5, partner.get_macro(), runner.active_job_intent(), str(runner.job_records[runner.job_records.size() - 1]) if runner.job_records.size() > 0 else "{}"])

	print("WP7 CAPTURE DONE → %s" % _out_dir())
	quit(0)