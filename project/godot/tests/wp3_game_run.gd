extends SceneTree
## WP3 游戏路径实测脚本：实例化 res://scenes/main.tscn（真实 main.gd 装配 ProcManager；--with-llm 触发 start_async 异步启动）
## 用法：Godot --headless --path project/godot --script res://tests/wp3_game_run.gd -- --with-llm --run-sec=30
## 输出：GAME READY pid=<llama> port=<port> supervisor=<pid> …；按 5 s 心跳记录 hb_ok；run-sec 到后 quit(0)（主场景 _exit_tree → shutdown_async → 优雅→3 s→强杀）。

func _wait(ms: int) -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < ms:
		await process_frame

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var run_ms := 30000
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("--run-sec="):
			run_ms = int(float(String(a).split("=")[1]) * 1000.0)
	var scene: PackedScene = load("res://scenes/main.tscn")
	var main := scene.instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	var pm: ProcManager = main.get_node_or_null("ProcManager")
	if pm == null:
		print("GAME FAILED no ProcManager node in main.tscn")
		quit(1)
		return
	pm.state_changed.connect(func(s: String) -> void: print("[GAME] state → %s (t=%d ms)" % [s, Time.get_ticks_msec()]))
	pm.llm_ready.connect(func(p: int) -> void: print("[GAME] signal llm_ready port=%d (t=%d ms)" % [p, Time.get_ticks_msec()]))
	pm.llm_restarted.connect(func(n: int, p: int) -> void: print("[GAME] signal llm_restarted count=%d port=%d" % [n, p]))
	pm.llm_degraded.connect(func(r: String) -> void: print("[GAME] signal llm_degraded reason=%s" % r))
	var t_start := Time.get_ticks_msec()
	var deadline := t_start + 90000
	while pm.state != ProcManager.STATE_RUNNING and pm.state != ProcManager.STATE_REJECTED and pm.state != ProcManager.STATE_FAILED and Time.get_ticks_msec() < deadline:
		await _wait(100)
	if pm.state != ProcManager.STATE_RUNNING:
		print("GAME FAILED state=%s reject=%s err=%s" % [pm.state, pm.reject_message, pm.last_error])
		quit(1)
		return
	var t_ready := Time.get_ticks_msec()
	print("GAME READY pid=%d port=%d supervisor=%d verify_ms=%d spawn_ms=%d startup_ms=%d godot_pid=%d heartbeat_ms=%d max_restarts=%d grace_ms=%d" % [pm.llama_pid, pm.port, pm.supervisor_pid, pm.verify_ms, pm.last_spawn_ms, t_ready - t_start, OS.get_process_id(), pm.heartbeat_ms, pm.max_restarts, pm.grace_ms])
	var last_ok := pm.hb_ok_total
	var last_fail := pm.hb_fail_total
	var last_restarts := pm.restarts
	var last_state := pm.state
	while Time.get_ticks_msec() - t_ready < run_ms:
		if pm.hb_ok_total != last_ok:
			last_ok = pm.hb_ok_total
			print("[GAME] heartbeat ok #%d at t+%d ms (port=%d)" % [last_ok, Time.get_ticks_msec() - t_ready, pm.port])
		if pm.hb_fail_total != last_fail:
			last_fail = pm.hb_fail_total
			print("[GAME] heartbeat fail total=%d at t+%d ms" % [last_fail, Time.get_ticks_msec() - t_ready])
		if pm.restarts != last_restarts:
			last_restarts = pm.restarts
			print("[GAME] restarts → %d at t+%d ms (new pid=%d port=%d)" % [last_restarts, Time.get_ticks_msec() - t_ready, pm.llama_pid, pm.port])
		if pm.state != last_state:
			last_state = pm.state
			print("[GAME] state(fast) → %s at t+%d ms" % [last_state, Time.get_ticks_msec() - t_ready])
		await _wait(50)
	var elapsed := Time.get_ticks_msec() - t_ready
	print("GAME NORMAL_EXIT t+%d ms state=%s llama_pid=%d port=%d hb_ok=%d hb_fail=%d restarts=%d pidfile_exists=%s" % [elapsed, pm.state, pm.llama_pid, pm.port, pm.hb_ok_total, pm.hb_fail_total, pm.restarts, str(FileAccess.file_exists(pm.pid_file_path))])
	quit(0)