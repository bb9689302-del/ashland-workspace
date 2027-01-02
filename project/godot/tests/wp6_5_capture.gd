extends SceneTree
## S0 WP6.5 实机截图（窗口模式 1280×720）：AI 操作窗口（F8 开合 / 四格状态 / 6 宏 + 9 动词 + 目标下拉 + 最优路径 / 流水回显）
## 运行：Godot --path project/godot --script res://tests/wp6_5_capture.gd -- --evidence=<dir>
## 证据落盘：wp6_5_cap_01_window_open.png / wp6_5_cap_02_macro_M_GATHER_done.png / wp6_5_cap_03_verb_move_to_done.png /
##           wp6_5_cap_04_verb_interact_feed.png / wp6_5_cap_05_plan_best.png
## stdout（重定向 ai_ops_window.out.log）逐条打印：op / target / result / ms / src / seq / 屏幕耗时

var ev_dir: String = ""

func _initialize() -> void:
	call_deferred("_run")

func _out_dir() -> String:
	if ev_dir == "":
		ev_dir = ProjectSettings.globalize_path("res://").path_join("../qa/gates/S0_WP6_5_20261222").simplify_path()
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

func _wait_until(cond: Callable, timeout_ms: int) -> bool:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < timeout_ms:
		if cond.call() == true:
			return true
		await process_frame
	return cond.call() == true

func win(p: Vector2) -> Vector2:
	return root.get_final_transform() * p

func key_tap(k: int) -> void:
	for pressed in [true, false]:
		var ev := InputEventKey.new()
		ev.physical_keycode = k
		ev.keycode = k
		ev.pressed = pressed
		Input.parse_input_event(ev)
		Input.flush_buffered_events()

func mouse_click(p: Vector2) -> void:
	var mv := InputEventMouseMotion.new()
	mv.position = win(p)
	mv.global_position = win(p)
	Input.parse_input_event(mv)
	Input.flush_buffered_events()
	for pressed in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.position = win(p)
		ev.global_position = win(p)
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = pressed
		Input.parse_input_event(ev)
		Input.flush_buffered_events()

func click_button(b: Button) -> bool:
	if b == null or not is_instance_valid(b) or not b.is_visible_in_tree():
		return false
	mouse_click(b.get_global_rect().get_center())
	await _frames(3)
	return true

func _last_op(ai_ops: AiOpsChannel) -> Dictionary:
	if ai_ops.ops_log.is_empty():
		return {}
	return ai_ops.ops_log[ai_ops.ops_log.size() - 1]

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
	var aio_win: AiOpsWindow = main.get_node("AiOpsWindow") as AiOpsWindow
	ev0.auto_time = false
	player.pos = Vector2(640.0, 400.0)
	partner.pos = Vector2(590.0, 432.0)
	await _wait(300)
	print("== WP6.5 CAPTURE window=%s viewport=%s table_enforce=%s ==" % [str(DisplayServer.window_get_size()), str(root.get_visible_rect().size), str(main.tables.enforce_stamina_costs)])

	# ---- ① F8 真按键开窗（初始关闭态 → 打开）
	var t0 := Time.get_ticks_msec()
	key_tap(KEY_F8)
	await _wait(260)
	await _shot("wp6_5_cap_01_window_open.png")
	print("CAP01 F8 开窗：is_open=%s via=%s 耗时 %d ms ｜ 四格：%s / %s / %s / %s" % [str(aio_win.is_open()), str((aio_win.get_toggle_log()[aio_win.get_toggle_log().size() - 1] as Dictionary).get("via", "")), Time.get_ticks_msec() - t0, aio_win.get_stat_text("hp"), aio_win.get_stat_text("hunger"), aio_win.get_stat_text("stamina"), aio_win.get_stat_text("temp")])

	# ---- ② 点 1 次宏 M_GATHER（目标下拉选 tree_02）→ 走完回显
	aio_win.select_target_id("tree_02")
	await _frames(2)
	player.pos = Vector2(640.0, 400.0)
	partner.pos = Vector2(600.0, 470.0)
	await _frames(2)
	var w0 := Time.get_ticks_msec()
	var clicked := await click_button(aio_win.macro_button("M_GATHER"))
	var op_g := _last_op(ai_ops)
	var done_g := await _wait_until(func() -> bool: return runner.is_idle(), 12000)
	await _wait(260)
	await _shot("wp6_5_cap_02_macro_M_GATHER_done.png")
	var rec_g: Dictionary = {}
	for i in range(runner.job_records.size() - 1, -1, -1):
		if String((runner.job_records[i] as Dictionary).get("intent", "")) == "M_GATHER":
			rec_g = runner.job_records[i]
			break
	print("CAP02 点「采集」：clicked=%s seq=%d op=%s target=%s result=%s ms=%d src=%s ｜ job=%s rec_result=%s 总耗时 %d ms ｜ 回显=%s ｜ 流水尾=%s ｜ wood=%d" % [str(clicked), int(op_g.get("seq", 0)), String(op_g.get("op", "")), String(op_g.get("target", "")), String(op_g.get("result", "")), int(op_g.get("ms", 0)), String(op_g.get("src", "")), str(done_g), String(rec_g.get("result", "")), Time.get_ticks_msec() - w0, aio_win.get_echo_text(), str(aio_win.get_flow_lines()[aio_win.get_flow_lines().size() - 1]) if aio_win.get_flow_lines().size() > 0 else "", int(world.bag.get("wood", 0))])

	# ---- ③ 点 1 次普通操作 move_to（不选目标 → 画面中心空地）
	aio_win.select_target_id("")
	await _frames(2)
	var w1 := Time.get_ticks_msec()
	clicked = await click_button(aio_win.verb_button("move_to"))
	var op_m := _last_op(ai_ops)
	var done_m := await _wait_until(func() -> bool: return not partner.is_point_moving(), 4000)
	await _wait(260)
	await _shot("wp6_5_cap_03_verb_move_to_done.png")
	print("CAP03 点「move_to」：clicked=%s seq=%d op=%s result=%s ms=%d src=%s ｜ 到位=%s 距目标 %.1f px（%.2f m）总耗时 %d ms ｜ 回显=%s ｜ 流水尾=%s" % [str(clicked), int(op_m.get("seq", 0)), String(op_m.get("op", "")), String(op_m.get("result", "")), int(op_m.get("ms", 0)), String(op_m.get("src", "")), str(done_m), partner.pos.distance_to(Vector2(640.0, 372.0)), partner.pos.distance_to(Vector2(640.0, 372.0)) / EntityAPI.PX_PER_M, Time.get_ticks_msec() - w1, aio_win.get_echo_text(), str(aio_win.get_flow_lines()[aio_win.get_flow_lines().size() - 1]) if aio_win.get_flow_lines().size() > 0 else ""])

	# ---- ④ 点 1 次普通操作 interact（投喂 player_01，吃 1 颗 berry +15）
	aio_win.select_target_id("player_01")
	player.state["hunger"] = 40.0
	world.bag["berry"] = 2
	await _frames(2)
	var w2 := Time.get_ticks_msec()
	clicked = await click_button(aio_win.verb_button("interact"))
	var op_i := _last_op(ai_ops)
	await _wait(280)
	await _shot("wp6_5_cap_04_verb_interact_feed.png")
	print("CAP04 点「interact」(player_01=投喂)：clicked=%s seq=%d op=%s target=%s result=%s ms=%d src=%s ｜ 玩家 hunger 40→%.1f ｜ berry 2→%d ｜ 总耗时 %d ms ｜ 回显=%s ｜ 流水尾=%s" % [str(clicked), int(op_i.get("seq", 0)), String(op_i.get("op", "")), String(op_i.get("target", "")), String(op_i.get("result", "")), int(op_i.get("ms", 0)), String(op_i.get("src", "")), float(player.state.get("hunger", 0.0)), int(world.bag.get("berry", 0)), Time.get_ticks_msec() - w2, aio_win.get_echo_text(), str(aio_win.get_flow_lines()[aio_win.get_flow_lines().size() - 1]) if aio_win.get_flow_lines().size() > 0 else ""])

	# ---- ⑤ 最优路径按钮（goal=gather_nearest → 1 步 M_GATHER）
	aio_win.select_target_id("")
	await _frames(2)
	var w3 := Time.get_ticks_msec()
	clicked = await click_button(aio_win.plan_button())
	var op_p := _last_op(ai_ops)
	var done_p := await _wait_until(func() -> bool: return runner.is_idle() and not partner.is_point_moving(), 12000)
	await _wait(260)
	await _shot("wp6_5_cap_05_plan_best.png")
	print("CAP05 点「最优路径」：clicked=%s seq=%d op=%s target=%s result=%s ms=%d src=%s ｜ 走完=%s 总耗时 %d ms ｜ 回显=%s ｜ 流水尾=%s ｜ 背包=%s" % [str(clicked), int(op_p.get("seq", 0)), String(op_p.get("op", "")), String(op_p.get("target", "")), String(op_p.get("result", "")), int(op_p.get("ms", 0)), String(op_p.get("src", "")), str(done_p), Time.get_ticks_msec() - w3, aio_win.get_echo_text(), str(aio_win.get_flow_lines()[aio_win.get_flow_lines().size() - 1]) if aio_win.get_flow_lines().size() > 0 else "", str(world.bag)])

	print("WP6.5 CAPTURE DONE → %s" % _out_dir())
	quit(0)