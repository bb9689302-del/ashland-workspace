extends SceneTree
## S0 · S1P · T-070 #8：退出时 Ark / local 在途用例 —— 子进程（由 tests/ark_exit_test.gd 用 OS.execute 拉起）
## 真实走 quit(0) → 场景树 exit_tree → ExitGateway._exit_tree()（= main.gd _exit_tree 的 gateway.shutdown() 同一路径）
## 流程：起网关（ark：回环 mock 扮演方舟；local：StubProc 给端口+token，不拉 llama/python）→ 发 1 条请求 →
##       mock「只收不回」→ 父进程写 flag 文件（请求字节已完全抵达）→ 保持 hold_ms（worker 卡在等响应）→ 写 quit 时间戳 → quit(0)
## 退出收尾：ExitGateway._exit_tree 调 shutdown()（停线程 + drain 记 ledger）并把收尾测量写 hook_out（JSON）。

const FAKE_KEY := "sk-FAKE-exit-test-4c1d9a-DO-NOT-LEAK"

class StubProc extends ProcManager:
	var start_calls: int = 0
	func start_async() -> void:
		start_calls += 1
	func bearer_token() -> String:
		return "local-test-token"

class ExitGateway extends ModelGateway:
	var hook_out: String = ""
	func _exit_tree() -> void:
		var t0 := Time.get_ticks_msec()
		shutdown()
		var el := Time.get_ticks_msec() - t0
		if hook_out != "":
			var inf_ok: bool = inference != null and is_instance_valid(inference)
			var payload := {
				"shutdown_ms": el,
				"drained": shutdown_drained_count,
				"cancelled": shutdown_cancelled_count,
				"in_flight_after": in_flight,
				"inference_running": (inference.is_running() if inf_ok else false),
				"thread_null": (inference._thread == null if inf_ok else false),
				"ledger_rows": (ledger.read_rows(0, false).size() if ledger != null else -1),
			}
			var fh := FileAccess.open(hook_out, FileAccess.WRITE)
			if fh != null:
				fh.store_string(JSON.stringify(payload))
				fh.close()

func _initialize() -> void:
	call_deferred("_run")

func _write_text(p: String, txt: String) -> void:
	var fh := FileAccess.open(p, FileAccess.WRITE)
	if fh != null:
		fh.store_string(txt)
		fh.close()

func _run() -> void:
	var mode := "ark"
	var ov := ""
	var ledger_p := ""
	var hook_out := ""
	var flag_p := ""
	var quit_ts_p := ""
	var mock_port := -1
	var hold_ms := 120
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("--mode="):
			mode = s.split("=", true, 1)[1]
		elif s.begins_with("--user-override="):
			ov = s.split("=", true, 1)[1]
		elif s.begins_with("--token-ledger="):
			ledger_p = s.split("=", true, 1)[1]
		elif s.begins_with("--evidence="):
			hook_out = s.split("=", true, 1)[1]
		elif s.begins_with("--flag="):
			flag_p = s.split("=", true, 1)[1]
		elif s.begins_with("--quit-ts="):
			quit_ts_p = s.split("=", true, 1)[1]
		elif s.begins_with("--mock-port="):
			mock_port = int(s.split("=", true, 1)[1])
		elif s.begins_with("--hold-ms="):
			hold_ms = int(s.split("=", true, 1)[1])
	var project_dir := ProcManager.default_project_dir()
	var stub := StubProc.new()
	stub.state = ProcManager.STATE_IDLE
	stub.port = -1
	if mode == "local":
		stub.state = ProcManager.STATE_RUNNING
		stub.port = mock_port
	var gw := ExitGateway.new()
	gw.hook_out = hook_out
	gw.name = "GwExit"
	root.add_child(gw)
	gw.ignore_user_override_in_script = false
	gw.user_override_path = ov
	gw.configure(stub, null, null, null, null, project_dir)
	gw.ledger.set_path(ledger_p)
	gw.ledger.configure(ledger_p)
	var ready: bool = gw.llm_ready()
	var pv := gw.current_provider()
	var mdl := gw.current_model()
	var rid := gw.submit_text("退出测试", {"event_tag": "日常"}, {"max_tokens": 32})
	# 等父进程 mock 确认已收到完整请求字节（flag 文件）→ 此刻工作线程正卡在等响应头（mock 不回包）
	var t0 := Time.get_ticks_msec()
	while not FileAccess.file_exists(flag_p) and Time.get_ticks_msec() - t0 < 8000:
		await process_frame
	var captured := FileAccess.file_exists(flag_p)
	var t_hold := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t_hold < hold_ms:
		await process_frame
	var state := {
		"mode": mode,
		"provider": pv,
		"model": mdl,
		"ready": ready,
		"req_id": rid,
		"submitted": int(gw.inference.stats.get("submitted", 0)),
		"in_flight": gw.in_flight,
		"inference_running": gw.inference.is_running(),
		"queue_depth": gw.inference.queue_depth(),
		"stub_start_calls": stub.start_calls,
		"ledger_rows_before_quit": gw.ledger.read_rows(0, false).size(),
		"captured": captured,
	}
	_write_text(hook_out + ".state.json", JSON.stringify(state))
	# 收尾前置：StubProc 未进树，退出前 free（worker 此时已过 proc_manager 读取点，不会再用到）
	stub.free()
	if quit_ts_p != "":
		_write_text(quit_ts_p, str(Time.get_unix_time_from_system() * 1000.0))
	print("CHILD_READY_QUIT %s" % JSON.stringify(state))
	quit(0)