extends SceneTree
## S0 WP8 实机截图（窗口模式 1280×720）：双槽 L0 反射池气泡 → L1 模型真话顶替 → L2 主动台词
## 运行：Godot --path project/godot --script res://tests/wp8_capture.gd -- --evidence=<dir>
## 手法：与离线测试一致 —— gateway.manual_submit=true（无 llama-server）+ 脚本扮演模型 deliver_model_output；
##       `--script` 下 Aliveness 默认关，本脚本显式 set_enabled(true, false)（不开自动心跳，L2 手动派发）。
## 证据落盘：wp8_cap_01_reflex_l0.png / wp8_cap_02_truth_override.png / wp8_cap_03_proactive_l2.png

var ev_dir: String = ""

func _initialize() -> void:
	call_deferred("_run")

func _out_dir() -> String:
	if ev_dir == "":
		ev_dir = ProjectSettings.globalize_path("res://").path_join("../qa/gates/S0_WP8_20261222").simplify_path()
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

func _raw_line(line: String, mood: String = "calm") -> String:
	return JSON.stringify({"v": 1, "intent": "chat", "actions": [], "line": line, "mood": mood, "ttl_ms": 1500})

func _answer(gw: ModelGateway, line: String, mood: String = "calm") -> Dictionary:
	var e: Dictionary = gw.submitted_log[gw.submitted_log.size() - 1]
	var meta: Dictionary = (e.get("meta", {}) as Dictionary).duplicate(true)
	meta["tok_in"] = 430
	meta["tok_out"] = 12
	meta["lat_ms"] = 780
	meta["timings"] = {"prompt_ms": 60, "predicted_ms": 720, "cached_tokens": 384, "cache_n": 384, "prompt_n": 430}
	return gw.deliver_model_output(_raw_line(line, mood), meta)

func _run() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("--evidence="):
			ev_dir = s.split("=")[1]
	var scene: PackedScene = load("res://scenes/main.tscn")
	var main: Node = scene.instantiate()
	root.add_child(main)
	await _frames(4)
	var partner: PartnerEntity = main.get_node("Entities/Partner") as PartnerEntity
	var player: Entity = main.get_node("Entities/Player") as Entity
	var ev0: EventV0 = main.get_node("EventV0") as EventV0
	var gw: ModelGateway = main.get_node("ModelGateway") as ModelGateway
	var alive: Aliveness = main.get_node("Aliveness") as Aliveness
	ev0.set_enabled(false)
	ev0.auto_time = false
	gw.manual_submit = true
	alive.set_enabled(true, false)
	player.pos = Vector2(640.0, 400.0)
	partner.pos = Vector2(590.0, 432.0)
	partner.set_macro("M_FOLLOW")
	await _wait(400)
	print("== WP8 CAPTURE window=%s viewport=%s prefix_est=%d prefix_sha256=%s ==" % [str(DisplayServer.window_get_size()), str(root.get_visible_rect().size), gw.prefix_est, gw.prefix_sha256.substr(0, 16)])

	# ---- ③ 先拍 L2 主动（此时无危机冷却干扰）
	alive._last_proactive_ms = -1
	alive._last_crisis_ms = -1
	alive.auto_proactive = true
	var r_l2: int = alive.dispatch_layer("L2", "chatter", "", "日常")
	alive.auto_proactive = false
	await _frames(2)
	var m_l2: Dictionary = (gw.submitted_log[gw.submitted_log.size() - 1].get("meta", {}) as Dictionary).duplicate(true)
	var res_l2: Dictionary = _answer(gw, "你包里还有孢果")
	await _wait(120)
	await _shot("wp8_cap_03_proactive_l2.png")
	print("CAP03 L2 主动（r%d）：提交 layer=%s kind=%s temp=%.2f seed=%s est=%s ｜ 真话「%s」source=%s ｜ 气泡「%s」" % [r_l2, String(m_l2.get("layer", "")), String(m_l2.get("kind", "")), float(m_l2.get("temperature", 0.0)), str(m_l2.get("seed", "")), str((m_l2.get("prompt_metrics", {}) as Dictionary).get("est_tokens", "")), String(alive.truth_slot.get("text", "")), partner.bubble_source, partner.bubble_text])
	await _wait(2200)

	# ---- ① 事件 L0 反射池气泡（hurt：池句 0 ms 出）
	partner.clear_bubble()
	await _frames(2)
	ev0._fire({"evt": "hurt", "target": String(player.id)}, Time.get_ticks_msec(), Time.get_ticks_usec())
	await _wait(140)
	await _shot("wp8_cap_01_reflex_l0.png")
	var m_l1: Dictionary = (gw.submitted_log[gw.submitted_log.size() - 1].get("meta", {}) as Dictionary).duplicate(true)
	print("CAP01 事件 hurt L0 反射：气泡「%s」source=%s ｜ L1 已提交 layer=%s event_tag=%s no_ack=%s est=%s" % [partner.bubble_text, partner.bubble_source, String(m_l1.get("layer", "")), String(m_l1.get("event_tag", "")), str(bool(m_l1.get("no_ack", false))), str((m_l1.get("prompt_metrics", {}) as Dictionary).get("est_tokens", ""))])

	# ---- ② 真话顶替（L1 模型台词覆盖反射槽）
	var res_l1: Dictionary = _answer(gw, "先退营火边。")
	await _wait(120)
	await _shot("wp8_cap_02_truth_override.png")
	await _frames(1)
	print("CAP02 真话顶替：气泡「%s」source=%s ｜ replaced_reflex=%s reflex_to_truth_ms=%d ｜ reflex_text=「%s」reflex_source=%s" % [partner.bubble_text, partner.bubble_source, str(bool(alive.truth_slot.get("replaced_reflex", false))), int(alive.truth_slot.get("reflex_to_truth_ms", -1)), String(alive.truth_slot.get("reflex_text", "")), String(alive.truth_slot.get("reflex_source", ""))])

	print("WP8 CAPTURE DONE → %s" % _out_dir())
	quit(0)