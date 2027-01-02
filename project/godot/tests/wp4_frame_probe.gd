extends SceneTree
## WP4 帧时间归因探针（诊断用，非门禁）：--with-llm 拉起真 llama-server 后测三个窗口的帧间隔
##   W0：LLM 空闲（无请求，worker 线程只 4 ms 轮询）
##   W1：单条请求在途（llama-server CPU 推理满载）
## 用于判断「连发期间帧间隔抖动」来自主线程阻塞还是 llama-server CPU 抢占。
## 用法：Godot --headless --path project/godot --script res://tests/wp4_frame_probe.gd -- --with-llm --evidence=<dir>

var ev_dir: String = ""

func _initialize() -> void:
	call_deferred("_run")

func _wait(ms: int) -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < ms:
		await process_frame

func _measure_window(ms: int) -> Dictionary:
	var frames := 0
	var gaps: Array = []
	var last_us := Time.get_ticks_usec()
	var t0 := Time.get_ticks_msec()
	var gt16 := 0
	var max_g := 0.0
	while Time.get_ticks_msec() - t0 < ms:
		await process_frame
		var now_us := Time.get_ticks_usec()
		var g := float(now_us - last_us) / 1000.0
		last_us = now_us
		frames += 1
		gaps.append(g)
		if g > max_g:
			max_g = g
		if g > 16.7:
			gt16 += 1
	var sum_g := 0.0
	for x in gaps:
		sum_g += float(x)
	gaps.sort()
	var p50 := float(gaps[int(floor(gaps.size() * 0.5))]) if gaps.size() > 0 else 0.0
	var p99 := float(gaps[mini(gaps.size() - 1, int(floor(gaps.size() * 0.99)))]) if gaps.size() > 0 else 0.0
	return {"frames": frames, "avg_ms": sum_g / float(maxi(1, frames)), "p50_ms": p50, "p99_ms": p99, "max_ms": max_g, "gt_16_7": gt16}

func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("--evidence="):
			ev_dir = String(a).split("=")[1]
	if ev_dir == "":
		ev_dir = ProjectSettings.globalize_path("res://").path_join("../qa/gates/S0_WP4_20261221").simplify_path()
	DirAccess.make_dir_recursive_absolute(ev_dir)
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	var pm: ProcManager = main.get_node("ProcManager") as ProcManager
	var gw: ModelGateway = main.get_node("ModelGateway") as ModelGateway
	var deadline := Time.get_ticks_msec() + 120000
	while pm.state != ProcManager.STATE_RUNNING and pm.state != ProcManager.STATE_FAILED and pm.state != ProcManager.STATE_REJECTED and Time.get_ticks_msec() < deadline:
		await _wait(100)
	if pm.state != ProcManager.STATE_RUNNING:
		print("PROBE FAILED state=%s" % pm.state)
		quit(1)
		return
	await _wait(300)
	var w0 := await _measure_window(2500)
	print("W0 llm_idle(no request): %s" % JSON.stringify(w0, "", false))
	var got := {"done": false, "tok_in": 0, "tok_out": 0, "lat_ms": 0}
	gw.inference.response_received.connect(func(r: Dictionary) -> void:
		got["done"] = true
		got["tok_in"] = int(r.get("tok_in", 0))
		got["tok_out"] = int(r.get("tok_out", 0))
		got["lat_ms"] = int(r.get("lat_ms", 0))
	)
	gw.submit_text("跟我走。", {"phase": "probe"}, {"max_tokens": 16})
	var w1 := await _measure_window(4000)
	print("W1 one_request_inflight(4s window): %s resp=%s" % [JSON.stringify(w1, "", false), JSON.stringify(got, "", false)])
	# W2：连发 10 条（max_tokens=8），测帧间隔 + 主线程回调占用（定位长帧来源）
	await _wait(1500)
	var got2 := {"n": 0}
	gw.inference.response_received.connect(func(_r: Dictionary) -> void: got2["n"] = int(got2["n"]) + 1)
	var cb0: int = gw.main_thread_callback_usec_max
	var w2_start := Time.get_ticks_msec()
	var frames2 := 0
	var gt16_2 := 0
	var max2 := 0.0
	var over_detail: Array = []
	var last_us2 := Time.get_ticks_usec()
	for i in 10:
		gw.submit_text("跟我走。", {"phase": "probe_burst10", "idx": i}, {"max_tokens": 8})
	while int(got2["n"]) < 11 and Time.get_ticks_msec() - w2_start < 60000:
		await process_frame
		var now_us := Time.get_ticks_usec()
		var g := float(now_us - last_us2) / 1000.0
		last_us2 = now_us
		frames2 += 1
		if g > max2:
			max2 = g
		if g > 16.7:
			gt16_2 += 1
			over_detail.append({"t_ms": Time.get_ticks_msec() - w2_start, "gap_ms": snappedf(g, 0.001), "cb_max_us_so_far": gw.main_thread_callback_usec_max})
	var w2 := {"frames": frames2, "max_ms": max2, "gt_16_7": gt16_2, "wall_ms": Time.get_ticks_msec() - w2_start, "cb_usec_max": gw.main_thread_callback_usec_max, "cb_usec_max_before": cb0, "cb_usec_total": gw.main_thread_callback_usec_total, "drain_usec_max": int(gw.inference.stats.get("drain_usec_max", 0)), "over_detail": over_detail}
	print("W2 burst10: %s" % JSON.stringify(w2, "", false))
	var out := {"run_at": FrameworkLogWriter.now_iso8601(), "cpu_count": OS.get_processor_count(), "W0_llm_idle": w0, "W1_one_request_inflight": w1, "W2_burst10": w2, "resp": got}
	var f := FileAccess.open(ev_dir.path_join("wp4_frame_probe.json"), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(out, "  ", false))
		f.close()
	print("PROBE DONE cpu_count=%d" % OS.get_processor_count())
	quit(0)