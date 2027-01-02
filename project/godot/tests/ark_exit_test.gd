extends SceneTree
## S0 · S1P · T-070 #8：退出时 Ark 云端断开用例（纯工程；不打真网、不花 token、不起 llama）
## 运行：Godot --headless --path project/godot --script res://tests/ark_exit_test.gd -- --evidence=<dir>
##   （可选 --token-ledger=<tmp> 仅用于隔离父进程自身网关的默认账本路径；各场景网关都显式 set_path 到 tmp 文件）
## 覆盖：
##   A 进程级退出（OS.execute 子进程 tests/ark_exit_child.gd；mock = 本机回环 127.0.0.1 只收不回，扮演方舟/本地 llama）
##      Ark 档在途 HTTP（timeout_ms=30000）时 quit → _exit_tree → gateway.shutdown()：exit=0 / quit→进程退出 ≤3 s（不被 30 s 超时等死）/
##      shutdown 自测 ≤1.5 s / 线程已 join / 无 Thread·leaked·SCRIPT ERROR 告警 / ledger 1 行 result=error error=cancelled tok=0 /
##      stub 进程管理器 start_calls=0（ark 档不起 llama/python）；local 档切回同样干净（走 proc_manager 端口 + bearer token）
##   B 进程内：回包已进 _results 但主线程还没排空（停 _process 模拟下一帧前退出）→ shutdown drain 仍记 ledger（结果不丢写、照实 ok+tokens）
##   C 进程内：在途 1 条 + 队列 1 条 → shutdown 立即返回（≤1 s）→ 线程 join → ledger 2 行 cancelled（队列里没发出去的也不丢账）
##   D ledger 白名单字段 / 全文件无假 key / 证据无假 key

const FAKE_KEY := "sk-FAKE-exit-test-4c1d9a-DO-NOT-LEAK"
const EXIT_LATENCY_MAX_MS := 3000    # quit() → 进程退出 墙钟上限（修复前 worker 卡在 poll 上会等满 timeout_ms=30000）
const SHUTDOWN_CALL_MAX_MS := 1500   # 进程内 / 子进程内 gateway.shutdown() 上限
const LEDGER_ALLOWED_KEYS := ["ts", "provider", "model", "prompt_tokens", "completion_tokens", "total_tokens", "lat_ms", "result", "usage_missing", "error"]

class StubProc extends ProcManager:
	var start_calls: int = 0
	func start_async() -> void:
		start_calls += 1
	func bearer_token() -> String:
		return "local-test-token"

## 本机回环 mock（工作线程跑，父进程被 OS.execute 阻塞时仍可收包）：
##   reply=false → 只收完整请求后把连接挂住（不回任何字节）＝「云端在途」；reply=true → 回一条带 usage 的最小 chat 响应
class HoldServer extends RefCounted:
	const REPLY_JSON := {"choices": [{"message": {"role": "assistant", "content": "{\"v\":1,\"intent\":\"chat\",\"actions\":[],\"line\":\"我在听。\",\"mood\":\"calm\",\"ttl_ms\":1500}"}}], "usage": {"prompt_tokens": 12, "completion_tokens": 7, "total_tokens": 19}}
	var tcp: TCPServer = null
	var port: int = -1
	var reply: bool = false
	var flag_path: String = ""
	var requests: Array = []
	var _thread: Thread = null
	var _stop: bool = false
	var _mutex: Mutex = Mutex.new()

	func start(flag: String, do_reply: bool = false) -> bool:
		flag_path = flag
		reply = do_reply
		tcp = TCPServer.new()
		if tcp.listen(0, "127.0.0.1") != OK:
			return false
		port = tcp.get_local_port()
		_thread = Thread.new()
		_thread.start(Callable(self, "_loop"))
		return true

	func stop() -> void:
		_mutex.lock()
		_stop = true
		_mutex.unlock()
		if _thread != null:
			_thread.wait_to_finish()
			_thread = null
		if tcp != null:
			tcp.stop()

	func _loop() -> void:
		var held: Array = []
		while true:
			_mutex.lock()
			var st := _stop
			_mutex.unlock()
			if st:
				break
			if tcp.is_connection_available():
				var peer: StreamPeerTCP = tcp.take_connection()
				if peer != null:
					peer.set_no_delay(true)
					var buf := PackedByteArray()
					var head_end := -1
					var content_len := 0
					var deadline := Time.get_ticks_msec() + 4000
					while Time.get_ticks_msec() < deadline:
						peer.poll()
						var n := peer.get_available_bytes()
						if n > 0:
							var g: Array = peer.get_data(n)
							if int(g[0]) == OK:
								buf.append_array(g[1])
						var txt0 := buf.get_string_from_utf8()
						head_end = txt0.find("\r\n\r\n")
						if head_end >= 0:
							for ln in txt0.substr(0, head_end).split("\r\n"):
								if String(ln).to_lower().begins_with("content-length:"):
									content_len = int(String(ln).split(":")[1].strip_edges())
							if buf.size() - (head_end + 4) >= content_len:
								break
						OS.delay_msec(2)
					var txt := buf.get_string_from_utf8()
					_mutex.lock()
					requests.append({"line": String(txt.split("\r\n")[0]), "bytes": buf.size()})
					var k := requests.size()
					_mutex.unlock()
					if flag_path != "":
						var fh := FileAccess.open(flag_path, FileAccess.WRITE)
						if fh != null:
							fh.store_string(str(k))
							fh.close()
					if reply:
						var body_text := JSON.stringify(REPLY_JSON)
						var resp := "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: %d\r\nConnection: close\r\n\r\n%s" % [body_text.to_utf8_buffer().size(), body_text]
						peer.put_data(resp.to_utf8_buffer())
						OS.delay_msec(30)
						peer.disconnect_from_host()
					else:
						held.append(peer)
			else:
				OS.delay_msec(4)
		for p in held:
			if p != null:
				p.disconnect_from_host()

var passes: int = 0
var fails: Array = []
var ev_dir: String = ""
var tmp_dir: String = ""
var project_dir: String = ""
var ledger_arg: String = ""

func check(cond: bool, name: String) -> void:
	if cond:
		passes += 1
		print("  [PASS] " + name)
	else:
		fails.append(name)
		print("  [FAIL] " + name)

func _initialize() -> void:
	call_deferred("_run")

func _write_text(path: String, txt: String) -> void:
	var fh := FileAccess.open(path, FileAccess.WRITE)
	if fh != null:
		fh.store_string(txt)
		fh.close()

func _rm(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)

func _grep_count(path: String, needle: String) -> int:
	if not FileAccess.file_exists(path):
		return 0
	var txt := FileAccess.get_file_as_string(path)
	var n := 0
	var pos := 0
	while true:
		var i := txt.find(needle, pos)
		if i < 0:
			break
		n += 1
		pos = i + needle.length()
	return n

func _mk_gw(proc: ProcManager, ov: String, ledger_p: String) -> ModelGateway:
	var g := ModelGateway.new()
	g.name = "GwExitInproc"
	root.add_child(g)
	g.ignore_user_override_in_script = false
	g.user_override_path = ov
	g.configure(proc, null, null, null, null, project_dir)
	g.ledger.set_path(ledger_p)
	g.ledger.configure(ledger_p)
	return g

## 校验一个 ledger 文件：每行合法 JSON、键 ∈ 白名单、无假 key。返回 {rows, ok, bad_lines, key_hits, n}
func _audit_ledger(path: String) -> Dictionary:
	var out := {"rows": [], "n": 0, "bad_lines": 0, "key_hits": _grep_count(path, FAKE_KEY), "keys_ok": true}
	if not FileAccess.file_exists(path):
		out["bad_lines"] = -1
		return out
	for ln in FileAccess.get_file_as_string(path).split("\n"):
		var s := String(ln).strip_edges()
		if s == "":
			continue
		var v: Variant = JSON.parse_string(s)
		if typeof(v) != TYPE_DICTIONARY:
			out["bad_lines"] = int(out["bad_lines"]) + 1
			continue
		var row: Dictionary = v
		for k in row.keys():
			if not LEDGER_ALLOWED_KEYS.has(String(k)):
				out["keys_ok"] = false
		out["rows"].append(row)
		out["n"] = int(out["n"]) + 1
	return out

func _row_brief(rows: Array) -> Array:
	var o: Array = []
	for r in rows:
		var d: Dictionary = r
		o.append({"provider": String(d.get("provider", "")), "model": String(d.get("model", "")), "result": String(d.get("result", "")), "error": String(d.get("error", "")), "prompt_tokens": int(d.get("prompt_tokens", 0)), "completion_tokens": int(d.get("completion_tokens", 0)), "total_tokens": int(d.get("total_tokens", 0)), "lat_ms": int(d.get("lat_ms", 0))})
	return o

func _run() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("--evidence="):
			ev_dir = s.split("=", true, 1)[1]
		if s.begins_with("--token-ledger="):
			ledger_arg = s.split("=", true, 1)[1]
	project_dir = ProcManager.default_project_dir()
	tmp_dir = OS.get_temp_dir().path_join("ashland_ark_exit_test")
	DirAccess.make_dir_recursive_absolute(tmp_dir)
	var godot_exe := OS.get_executable_path()
	var ev := {"test": "ark_exit_test", "ticket": "T-070 #8", "exit_latency_max_ms": EXIT_LATENCY_MAX_MS, "shutdown_call_max_ms": SHUTDOWN_CALL_MAX_MS, "process_level": {}, "inproc": {}, "ledgers": {}}
	print("== ARK EXIT TEST（T-070 #8）== ")
	print("  godot=%s project=%s tmp=%s" % [godot_exe, project_dir, tmp_dir])

	# ============================================================ A. 进程级退出（ark / local 两档）
	for mode in ["ark", "local"]:
		print("-- A[%s] 进程级：在途 HTTP 时 quit → _exit_tree → gateway.shutdown()" % mode)
		var srv := HoldServer.new()
		var flag := tmp_dir.path_join("captured_%s.flag" % mode)
		_rm(flag)
		var ok_srv := srv.start(flag, false)
		check(ok_srv and srv.port > 0, "A[%s] mock 只收不回 TCP 监听 127.0.0.1:%d" % [mode, srv.port])
		var ov := tmp_dir.path_join("ov_%s.json" % mode)
		var ledger_p := tmp_dir.path_join("ledger_%s.jsonl" % mode)
		_write_text(ledger_p, "")
		if mode == "ark":
			_write_text(ov, JSON.stringify({"provider": "ark", "providers": {"ark": {"api_key": FAKE_KEY, "model": "Doubao-Seed-2.1-lite", "base_url": "http://127.0.0.1:%d/api/v3" % srv.port, "timeout_ms": 30000}}}))
		else:
			_write_text(ov, JSON.stringify({"provider": "local"}))
		var hook_out := tmp_dir.path_join("hook_%s.json" % mode)
		var state_p := hook_out + ".state.json"
		var quit_ts_p := tmp_dir.path_join("quit_ts_%s.txt" % mode)
		_rm(hook_out)
		_rm(state_p)
		_rm(quit_ts_p)
		var timeline_p := tmp_dir.path_join("timeline_%s.txt" % mode)
		_rm(timeline_p)
		var args := PackedStringArray(["--headless", "--path", project_dir.path_join("godot"), "--script", "res://tests/ark_exit_child.gd", "--", "--mode=" + String(mode), "--user-override=" + ov, "--token-ledger=" + ledger_p, "--evidence=" + hook_out, "--flag=" + flag, "--quit-ts=" + quit_ts_p, "--mock-port=%d" % srv.port, "--hold-ms=120"])
		# 额外给子进程一个「退出时间线」参数不可行；改为：父进程测 ①spawn→exit 总墙钟 ②quit_ts→exit 退出延迟（子进程 quit 前写时间戳）
		var out: Array = []
		var wall0 := Time.get_ticks_msec()
		var code := OS.execute(godot_exe, args, out, true)
		var wall_ms := Time.get_ticks_msec() - wall0
		var exit_epoch_ms := Time.get_unix_time_from_system() * 1000.0
		var child_out := ""
		for o in out:
			child_out += String(o)
		_write_text(tmp_dir.path_join("child_%s_out.txt" % mode), child_out)
		srv.stop()
		var state_d: Dictionary = {}
		if FileAccess.file_exists(state_p):
			var sv: Variant = JSON.parse_string(FileAccess.get_file_as_string(state_p))
			if typeof(sv) == TYPE_DICTIONARY:
				state_d = sv
		var hook_d: Dictionary = {}
		if FileAccess.file_exists(hook_out):
			var hv: Variant = JSON.parse_string(FileAccess.get_file_as_string(hook_out))
			if typeof(hv) == TYPE_DICTIONARY:
				hook_d = hv
		var quit_ts_ms := -1.0
		if FileAccess.file_exists(quit_ts_p):
			quit_ts_ms = float(FileAccess.get_file_as_string(quit_ts_p).strip_edges())
		var exit_lat_ms := int(exit_epoch_ms - quit_ts_ms) if quit_ts_ms > 0.0 else -1
		var low_out := child_out.to_lower()
		var warn_thread := child_out.contains("Thread") or low_out.contains("still in use") or low_out.contains("was not joined")
		var warn_leak := low_out.contains("leaked")
		var script_err := child_out.contains("SCRIPT ERROR") or child_out.contains("ERROR:")
		# ---- 断言
		check(code == 0, "A[%s] 子进程 exit=0（实际 %d；spawn→exit 总墙钟 %d ms）" % [mode, code, wall_ms])
		check(exit_lat_ms >= 0 and exit_lat_ms <= EXIT_LATENCY_MAX_MS, "A[%s] quit()→进程退出 %d ms ≤ %d ms（timeout_ms=30000 未被等死）" % [mode, exit_lat_ms, EXIT_LATENCY_MAX_MS])
		check(child_out.contains("CHILD_READY_QUIT"), "A[%s] 子进程打印 CHILD_READY_QUIT（确实走到 quit 前哨）" % mode)
		check(not warn_thread, "A[%s] 无未收线程告警（Thread / still in use / was not joined 均未出现）" % mode)
		check(not warn_leak and not script_err, "A[%s] 无 leaked / SCRIPT ERROR / ERROR: 输出（退出不崩）" % mode)
		check(bool(state_d.get("captured", false)) == true, "A[%s] mock 已收到完整请求字节（退出瞬间 HTTP 确在途）" % mode)
		check(String(state_d.get("provider", "")) == String(mode) and bool(state_d.get("ready", false)) == true, "A[%s] 子进程网关：provider=%s / llm_ready=true" % [mode, String(state_d.get("provider", ""))])
		check(int(state_d.get("submitted", -1)) == 1 and int(state_d.get("in_flight", -1)) == 1 and bool(state_d.get("inference_running", false)) == true, "A[%s] quit 前：submitted=1 / in_flight=1 / 工作线程在跑" % mode)
		check(int(state_d.get("ledger_rows_before_quit", -1)) == 0, "A[%s] quit 前 ledger 0 行（结果只能来自退出收尾 drain）" % mode)
		check(int(state_d.get("stub_start_calls", -1)) == 0, "A[%s] ark 档不起 llama：proc_manager.start_async 调用 0 次（local 档亦未主动拉起）" % mode)
		var reqs: Array = srv.requests
		var req_line := String((reqs[0] as Dictionary).get("line", "")) if reqs.size() > 0 else ""
		var want_line := "POST /api/v3/chat/completions HTTP/1." if mode == "ark" else "POST /v1/chat/completions HTTP/1."
		check(reqs.size() == 1 and req_line.begins_with(want_line), "A[%s] mock 收到的请求行：%s（期望前缀 %s）" % [mode, req_line, want_line])
		check(int(hook_d.get("drained", -1)) == 1 and int(hook_d.get("cancelled", -1)) == 1, "A[%s] 退出收尾 drain=1 / cancelled=1（在途 1 条被停机 abort，未丢账）" % mode)
		check(int(hook_d.get("shutdown_ms", 99999)) <= SHUTDOWN_CALL_MAX_MS, "A[%s] 子进程内 gateway.shutdown() 耗时 %d ms ≤ %d ms" % [mode, int(hook_d.get("shutdown_ms", -1)), SHUTDOWN_CALL_MAX_MS])
		check(bool(hook_d.get("inference_running", true)) == false and bool(hook_d.get("thread_null", false)) == true and int(hook_d.get("in_flight_after", -1)) == 0, "A[%s] 退出后：is_running=false / _thread 已 join 置空 / in_flight=0" % mode)
		check(int(hook_d.get("ledger_rows", -1)) == 1, "A[%s] 退出收尾 ledger 1 行（drain 记入成功）" % mode)
		var led_a := _audit_ledger(ledger_p)
		check(int(led_a["n"]) == 1 and int(led_a["bad_lines"]) == 0 and bool(led_a["keys_ok"]) == true and int(led_a["key_hits"]) == 0, "A[%s] ledger 文件：1 行合法 JSON / 键白名单 / 无假 key" % mode)
		var ra: Dictionary = (led_a["rows"] as Array)[0] if (led_a["rows"] as Array).size() > 0 else {}
		var want_model := "Doubao-Seed-2.1-lite" if mode == "ark" else ""
		check(String(ra.get("provider", "")) == String(mode) and String(ra.get("model", "")) == want_model and String(ra.get("result", "")) == "error" and String(ra.get("error", "")) == "cancelled" and int(ra.get("total_tokens", -1)) == 0, "A[%s] ledger 行：provider=%s / model=%s / result=error / error=cancelled / tok=0（不写假 ok）" % [mode, String(ra.get("provider", "")), String(ra.get("model", ""))])
		check(_grep_count(tmp_dir.path_join("child_%s_out.txt" % mode), FAKE_KEY) == 0 and _grep_count(hook_out, FAKE_KEY) == 0 and _grep_count(state_p, FAKE_KEY) == 0, "A[%s] 子进程输出 / hook / state 文件 grep 假 key：0 命中" % mode)
		ev["process_level"][String(mode)] = {
			"exit_code": code, "wall_ms": wall_ms, "exit_latency_ms": exit_lat_ms,
			"child_state": state_d, "hook": hook_d, "request_line": req_line,
			"warn_thread": warn_thread, "warn_leak": warn_leak, "script_err": script_err,
			"ledger_rows": _row_brief(led_a["rows"]), "child_out_len": child_out.length(),
		}

	# ============================================================ B. 进程内：回包已到 _results 但主线程未排空 → shutdown drain 仍记 ledger（结果不丢写）
	print("-- B 进程内：已回包未排空 → shutdown drain 仍记 ledger（结果不丢写）")
	var srv_b := HoldServer.new()
	var flag_b := tmp_dir.path_join("captured_b.flag")
	_rm(flag_b)
	var ok_srv_b := srv_b.start(flag_b, true)
	check(ok_srv_b and srv_b.port > 0, "B mock（会回包）监听 127.0.0.1:%d" % srv_b.port)
	var ov_b := tmp_dir.path_join("ov_b.json")
	_write_text(ov_b, JSON.stringify({"provider": "ark", "providers": {"ark": {"api_key": FAKE_KEY, "model": "Doubao-Seed-2.1-lite", "base_url": "http://127.0.0.1:%d/api/v3" % srv_b.port, "timeout_ms": 30000}}}))
	var led_b := tmp_dir.path_join("ledger_b.jsonl")
	_write_text(led_b, "")
	var stub_b := StubProc.new()
	var gw_b := _mk_gw(stub_b, ov_b, led_b)
	gw_b.inference.set_process(false)   # 停主线程排空：模拟「回包已到 _results，但进程在下一帧 _process 前就退出」
	gw_b.submit_text("已回包未排空", {"event_tag": "日常"}, {"max_tokens": 32})
	var tb0 := Time.get_ticks_msec()
	while gw_b.inference._results.size() < 1 and Time.get_ticks_msec() - tb0 < 6000:
		await process_frame
	check(gw_b.inference._results.size() == 1, "B 回包已进 _results（等待 %d ms；主线程排空被停）" % (Time.get_ticks_msec() - tb0))
	check(gw_b.inference.is_running() == true and int(gw_b.inference._results.size()) == 1, "B shutdown 前 _results 里压着 1 条未排空结果")
	var tb1 := Time.get_ticks_msec()
	gw_b.shutdown()
	var el_b := Time.get_ticks_msec() - tb1
	var led_b_a := _audit_ledger(led_b)
	var rows_b: Array = led_b_a["rows"]
	var rb: Dictionary = rows_b[0] if rows_b.size() > 0 else {}
	check(rows_b.size() == 1 and int(led_b_a["bad_lines"]) == 0, "B shutdown drain → ledger 1 行（不丢账；此前无任何行）")
	check(String(rb.get("result", "")) == "ok" and int(rb.get("prompt_tokens", -1)) == 12 and int(rb.get("completion_tokens", -1)) == 7 and int(rb.get("total_tokens", -1)) == 19, "B 已回包照实记：result=ok / tokens 12+7=19（与 usage 一致，不写假账）")
	check(String(rb.get("provider", "")) == "ark" and String(rb.get("model", "")) == "Doubao-Seed-2.1-lite", "B 行 provider=ark / model=Doubao-Seed-2.1-lite")
	check(gw_b.shutdown_drained_count == 1 and gw_b.shutdown_cancelled_count == 0 and gw_b.in_flight == 0 and gw_b.inference.is_running() == false, "B drain=1 / cancelled=0 / in_flight=0 / 线程已停")
	check(el_b <= SHUTDOWN_CALL_MAX_MS, "B shutdown 耗时 %d ms ≤ %d ms" % [el_b, SHUTDOWN_CALL_MAX_MS])
	srv_b.stop()
	ev["inproc"]["drain_after_reply"] = {"shutdown_ms": el_b, "drained": gw_b.shutdown_drained_count, "cancelled": gw_b.shutdown_cancelled_count, "in_flight_after": gw_b.in_flight, "rows": _row_brief(rows_b)}
	gw_b.queue_free()
	gw_b = null
	stub_b.free()
	await process_frame

	# ============================================================ C. 进程内：在途 1 + 队列 1 → shutdown 立即返回 + 2 行 cancelled
	print("-- C 进程内：在途 1 条 + 队列 1 条 → shutdown 立即返回（timeout_ms=30000 不等死）+ 2 行 cancelled")
	var srv_c := HoldServer.new()
	var flag_c := tmp_dir.path_join("captured_c.flag")
	_rm(flag_c)
	var ok_srv_c := srv_c.start(flag_c, false)
	check(ok_srv_c and srv_c.port > 0, "C mock（只收不回）监听 127.0.0.1:%d" % srv_c.port)
	var ov_c := tmp_dir.path_join("ov_c.json")
	_write_text(ov_c, JSON.stringify({"provider": "ark", "providers": {"ark": {"api_key": FAKE_KEY, "model": "GLM-5.3-Flash", "base_url": "http://127.0.0.1:%d/api/v3" % srv_c.port, "timeout_ms": 30000}}}))
	var led_c := tmp_dir.path_join("ledger_c.jsonl")
	_write_text(led_c, "")
	var stub_c := StubProc.new()
	var gw_c := _mk_gw(stub_c, ov_c, led_c)
	var rid_c1 := gw_c.submit_text("在途一条", {"event_tag": "日常"}, {"max_tokens": 32})
	var tc0 := Time.get_ticks_msec()
	while not FileAccess.file_exists(flag_c) and Time.get_ticks_msec() - tc0 < 6000:
		await process_frame
	check(FileAccess.file_exists(flag_c), "C mock 收到第 1 条请求（worker 卡在等响应头）")
	check(gw_c.current_model() == "GLM-5.3-Flash" and gw_c.request_timeout_ms == 30000, "C 网关：provider=ark / model=GLM-5.3-Flash / timeout_ms=30000")
	var rid_c2 := gw_c.submit_text("排在队列里的一条", {"event_tag": "日常"}, {"max_tokens": 32})
	check(rid_c1 > 0 and rid_c2 > rid_c1 and gw_c.in_flight == 2 and gw_c.inference.queue_depth() == 1, "C 在途 1 + 队列 1（in_flight=%d / queue_depth=%d）" % [gw_c.in_flight, gw_c.inference.queue_depth()])
	var tc1 := Time.get_ticks_msec()
	gw_c.shutdown()
	var el_c := Time.get_ticks_msec() - tc1
	check(el_c <= SHUTDOWN_CALL_MAX_MS, "C shutdown 耗时 %d ms ≤ %d ms（timeout_ms=30000 未被等死）" % [el_c, SHUTDOWN_CALL_MAX_MS])
	check(gw_c.inference.is_running() == false and gw_c.inference._thread == null, "C 工作线程已 join（is_running=false / _thread=null）")
	var led_c_a := _audit_ledger(led_c)
	var rows_c: Array = led_c_a["rows"]
	check(rows_c.size() == 2 and int(led_c_a["bad_lines"]) == 0 and bool(led_c_a["keys_ok"]) == true and int(led_c_a["key_hits"]) == 0, "C shutdown drain → ledger 2 行合法 JSON/白名单/无 key（在途 + 队列各 1，都记账未丢）")
	var c_ok := rows_c.size() == 2
	if c_ok:
		for rr in rows_c:
			if String((rr as Dictionary).get("result", "")) != "error" or String((rr as Dictionary).get("error", "")) != "cancelled" or int((rr as Dictionary).get("total_tokens", -1)) != 0 or String((rr as Dictionary).get("model", "")) != "GLM-5.3-Flash":
				c_ok = false
	check(c_ok, "C 两行均为 provider=ark / model=GLM-5.3-Flash / result=error / error=cancelled / tok=0（被停机 abort 不写假 ok）")
	check(gw_c.shutdown_drained_count == 2 and gw_c.shutdown_cancelled_count == 2 and gw_c.in_flight == 0, "C drain=2 / cancelled=2 / in_flight=0")
	var tc2 := Time.get_ticks_msec()
	gw_c.shutdown()   # 幂等：再调一次不重复记账、不报错
	check(gw_c.shutdown_drained_count == 2 and _audit_ledger(led_c)["n"] == 2, "C shutdown 幂等：二次调用不重复写 ledger（仍 2 行；二次耗时 %d ms）" % (Time.get_ticks_msec() - tc2))
	srv_c.stop()
	ev["inproc"]["inflight_plus_queue"] = {"shutdown_ms": el_c, "drained": gw_c.shutdown_drained_count, "cancelled": gw_c.shutdown_cancelled_count, "in_flight_after": gw_c.in_flight, "queue_depth_before": 1, "rows": _row_brief(rows_c)}
	gw_c.queue_free()
	gw_c = null
	stub_c.free()
	await process_frame

	# ============================================================ D. ledger 汇总审计 / 证据无 key
	print("-- D ledger 审计 / 证据无 key")
	ev["ledgers"] = {}
	var all_ok := true
	for nm in ["ledger_ark.jsonl", "ledger_local.jsonl", "ledger_b.jsonl", "ledger_c.jsonl"]:
		var a := _audit_ledger(tmp_dir.path_join(nm))
		ev["ledgers"][nm] = {"n": a["n"], "bad_lines": a["bad_lines"], "keys_ok": a["keys_ok"], "key_hits": a["key_hits"], "rows": _row_brief(a["rows"])}
		if int(a["bad_lines"]) != 0 or bool(a["keys_ok"]) != true or int(a["key_hits"]) != 0:
			all_ok = false
	check(all_ok, "D 4 个 ledger 文件：无坏行 / 键全白名单 / 假 key 0 命中")
	check(_grep_count(tmp_dir.path_join("child_ark_out.txt"), FAKE_KEY) == 0 and _grep_count(tmp_dir.path_join("child_local_out.txt"), FAKE_KEY) == 0, "D 子进程输出 grep 假 key：0 命中")

	ev["passes"] = passes
	ev["fails"] = fails.duplicate()
	if ev_dir != "":
		DirAccess.make_dir_recursive_absolute(ev_dir)
		var ev_path := ev_dir.path_join("ark_exit_test.json")
		_write_text(ev_path, JSON.stringify(ev, "  "))
		check(_grep_count(ev_path, FAKE_KEY) == 0, "D 证据文件 ark_exit_test.json grep 假 key：0 命中")
		ev["passes"] = passes
		ev["fails"] = fails.duplicate()
		_write_text(ev_path, JSON.stringify(ev, "  "))
		for f in ["child_ark_out.txt", "child_local_out.txt", "hook_ark.json", "hook_local.json", "hook_ark.json.state.json", "hook_local.json.state.json"]:
			var src := tmp_dir.path_join(f)
			if FileAccess.file_exists(src) and _grep_count(src, FAKE_KEY) == 0:
				_write_text(ev_dir.path_join(f), FileAccess.get_file_as_string(src))

	print("== ARK EXIT TEST: %s（PASS %d / FAIL %d）==" % ["PASS" if fails.is_empty() else "FAIL", passes, fails.size()])
	if not fails.is_empty():
		for f in fails:
			print("  [FAILED] " + String(f))
	quit(0 if fails.is_empty() else 1)