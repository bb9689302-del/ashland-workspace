extends SceneTree
## S0 WP6 实机截图（窗口模式）：D9 沉默动作三件套（歪头 tilt / 叹气 sigh / 继续干活 work）+ D11/D10 危机事件气泡与抢占现场
## 运行：Godot --path project/godot --script res://tests/wp6_capture.gd -- --evidence=<dir>
## 证据落盘：wp6_cap_01_silence_tilt.png / wp6_cap_02_silence_work.png / wp6_cap_03_silence_sigh.png /
##           wp6_cap_04_before_preempt_M_GATHER.png / wp6_cap_05_event_hurt_preempt.png /
##           wp6_cap_06_event_threat_touch.png / wp6_cap_07_event_nightfall.png

var ev_dir: String = ""

func _initialize() -> void:
	call_deferred("_run")

func _out_dir() -> String:
	if ev_dir == "":
		ev_dir = ProjectSettings.globalize_path("res://").path_join("../qa/gates/S0_WP6_20261222").simplify_path()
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
	var api: EntityAPI = main.get_node("EntityAPI") as EntityAPI
	var partner: PartnerEntity = main.get_node("Entities/Partner") as PartnerEntity
	var player: Entity = main.get_node("Entities/Player") as Entity
	var gw: ModelGateway = main.get_node("ModelGateway") as ModelGateway
	var ev0: EventV0 = main.get_node("EventV0") as EventV0
	ev0.auto_time = false
	player.pos = Vector2(640.0, 400.0)
	partner.pos = Vector2(590.0, 412.0)
	partner.facing = Vector2(1.0, 0.0)
	await _wait(300)

	# ---- ① 拒包 → 歪头 tilt（气泡 = 池 idle 句，兜底宏 M_FOLLOW）
	gw.deliver_model_output({"v": 1, "intent": "M_FLY", "actions": [], "line": "x", "mood": "calm", "ttl_ms": 1000}, {"phase": "wp6_cap:reject"})
	await _wait(120)
	await _shot("wp6_cap_01_silence_tilt.png")
	print("01 tilt: pose=%s bubble=%s macro=%s" % [partner.get_silence_pose(), partner.get_bubble_text(), partner.get_macro()])

	# ---- ② 继续干活 work（歪头 600 ms 后自动接上）
	await _wait_until(func(): return partner.get_silence_pose() == "work", 1000)
	await _wait(200)
	await _shot("wp6_cap_02_silence_work.png")
	print("02 work: pose=%s bubble=%s macro=%s" % [partner.get_silence_pose(), partner.get_bubble_text(), partner.get_macro()])
	await _wait_until(func(): return partner.get_silence_pose() == "", 2200)

	# ---- ③ 超时 → 叹气 sigh
	player.pos = Vector2(640.0, 400.0)
	partner.pos = Vector2(590.0, 412.0)
	partner.facing = Vector2(1.0, 0.0)
	await _frames(2)
	gw.deliver_timeout({"phase": "wp6_cap:timeout", "submitted_ms": Time.get_ticks_msec() - 400, "lat_ms": 400})
	await _wait(120)
	await _shot("wp6_cap_03_silence_sigh.png")
	print("03 sigh: pose=%s bubble=%s macro=%s" % [partner.get_silence_pose(), partner.get_bubble_text(), partner.get_macro()])
	await _wait_until(func(): return partner.get_silence_pose() == "", 2500)

	# ---- ④ D10 抢占现场：M_GATHER(tree_01) 运行中 → hurt 触发
	player.pos = Vector2(640.0, 400.0)
	partner.pos = Vector2(600.0, 412.0)
	player.state["hp"] = 100.0
	await _frames(3)
	gw.deliver_model_output({"v": 1, "intent": "M_GATHER", "actions": [{"verb": "move_to", "target": "tree_01", "arg": {}}, {"verb": "interact", "target": "tree_01", "arg": {}}], "line": "去采那根菌材。", "mood": "calm", "ttl_ms": 2000}, {"phase": "wp6_cap:gather"})
	await _wait(420)
	await _shot("wp6_cap_04_before_preempt_M_GATHER.png")
	print("04 before preempt: macro=%s bubble=%s" % [partner.get_macro(), partner.get_bubble_text()])
	var t_h := Time.get_ticks_msec()
	player.state["hp"] = 70.0
	var fv := -1
	var vis0 := partner.get_bubble_text() + "|" + partner.get_macro()
	while Time.get_ticks_msec() - t_h < 400:
		await process_frame
		if partner.get_bubble_text() + "|" + partner.get_macro() != vis0:
			fv = Time.get_ticks_msec() - t_h
			break
	await _wait(100)
	await _shot("wp6_cap_05_event_hurt_preempt.png")
	print("05 hurt preempt: first_visible=%d ms macro=%s bubble=%s keep_px=%.1f" % [fv, partner.get_macro(), partner.get_bubble_text(), partner.keep_override_px])
	await _wait_until(func(): return ev0.active_event().is_empty(), 3500)

	# ---- ⑤ threat_touch：腐犬贴到玩家身边 → 立刻迎战 M_ATTACK
	var th := WorldObject.new()
	world.add_child(th)
	th.setup_entity("threat_wp6_cap", "threat", Vector2(668.0, 404.0))
	th.configure("threat", 0, 60.0)
	api.register(th)
	world._objects["threat_wp6_cap"] = th
	var t_t := Time.get_ticks_msec()
	var vis_t := partner.get_bubble_text() + "|" + partner.get_macro()
	var fv_t := -1
	while Time.get_ticks_msec() - t_t < 400:
		await process_frame
		if partner.get_bubble_text() + "|" + partner.get_macro() != vis_t:
			fv_t = Time.get_ticks_msec() - t_t
			break
	await _wait(160)
	await _shot("wp6_cap_06_event_threat_touch.png")
	print("06 threat_touch: first_visible=%d ms macro=%s bubble=%s target=%s" % [fv_t, partner.get_macro(), partner.get_bubble_text(), String(partner.action_slot.get("target", ""))])
	th.pos = Vector2(1240.0, 680.0)
	await _wait_until(func(): return ev0.active_event().is_empty(), 2500)

	# ---- ⑥ nightfall：天黑前 60 s → 提醒回营 M_RETURN
	player.pos = Vector2(640.0, 400.0)
	partner.pos = Vector2(600.0, 430.0)
	await _frames(3)
	ev0.time_s = 238.8
	await _frames(2)
	var t_n := Time.get_ticks_msec()
	var vis_n := partner.get_bubble_text() + "|" + partner.get_macro()
	ev0.time_s = 240.5
	var fv_n := -1
	while Time.get_ticks_msec() - t_n < 400:
		await process_frame
		if partner.get_bubble_text() + "|" + partner.get_macro() != vis_n:
			fv_n = Time.get_ticks_msec() - t_n
			break
	await _wait(200)
	await _shot("wp6_cap_07_event_nightfall.png")
	print("07 nightfall: first_visible=%d ms macro=%s bubble=%s" % [fv_n, partner.get_macro(), partner.get_bubble_text()])
	await _wait_until(func(): return ev0.active_event().is_empty(), 3500)
	print("WP6 CAPTURE DONE → %s" % _out_dir())
	quit(0)