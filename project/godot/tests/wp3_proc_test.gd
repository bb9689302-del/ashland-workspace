extends SceneTree
## S0 WP3 自测（D4 子进程管理：校验/启动握手/token/心跳重拉/上限降级/优雅与强杀/孤儿清理/假 pid 不误杀）
## 运行：Godot --headless --path project/godot --script res://tests/wp3_proc_test.gd
## 证据：project/qa/gates/S0_WP3_20261221/wp3_proc_test_evidence.json（+ 本脚本 stdout 日志）
## 反例：project/qa/failures/S0_WP3_*.txt（不许删）

const GATE_REL := "../qa/gates/S0_WP3_20261221"
const FAIL_REL := "../qa/failures"
## 施工单 §2.3 原 9 参数（顺序不变）；WP4 返工起末尾追加资源保护参数 -t max(2, 逻辑核数-2)（见 runtime_manifest.json launch.path_note）
const EXPECT_ARGS := ["--model", "models/qwen2.5-1.5b-q4_k_m.gguf", "--port", "0", "--host", "127.0.0.1", "--ctx-size", "1024", "-ngl", "0", "--no-webui"]
const ISO_RE_S := "^\\d{4}-\\d{2}-\\d{2}T\\d{2}:\\d{2}:\\d{2}\\.\\d{3}Z$"

var passes: int = 0
var fails: Array[String] = []
var ev: Dictionary = {}
var gate_dir: String = ""
var fail_dir: String = ""
var project_dir: String = ""
var python_exe: String = ""
var log_writer: FrameworkLogWriter = null

func check(cond: bool, name: String) -> void:
	if cond:
		passes += 1
		print("  [PASS] " + name)
	else:
		fails.append(name)
		print("  [FAIL] " + name)

func _initialize() -> void:
	call_deferred("_run")

# ------------------------------------------------------------------ 外部探针

func _ps(cmd: String) -> String:
	var out: Array = []
	OS.execute("powershell", PackedStringArray(["-NoProfile", "-Command", cmd]), out)
	if out.size() > 0:
		return String(out[0]).strip_edges()
	return ""

func _probe_tool(rest: Array) -> String:
	var out: Array = []
	var arr := PackedStringArray(["-u", project_dir.path_join("godot/tests/wp3_probe_tools.py")])
	arr.append_array(PackedStringArray(rest))
	OS.execute(python_exe, arr, out)
	if out.size() > 0:
		return String(out[0]).strip_edges()
	return ""

func _ps_int(cmd: String) -> int:
	var s := _ps(cmd)
	var re := RegEx.new()
	re.compile("-?\\d+")
	var m := re.search(s)
	if m == null:
		return -999
	return int(m.get_string())

func _count_llama() -> int:
	return _ps_int("(Get-Process llama-server -ErrorAction SilentlyContinue | Measure-Object).Count")

func _count_supervisors() -> int:
	# 注意：经 OS.execute → powershell -Command 传参时命令行里不要出现转义双引号（会被拆坏），只用单引号
	return _ps_int("(Get-CimInstance Win32_Process | Where-Object { $_.CommandLine -like '*proc_manager.py*' -and $_.Name -like 'python*' } | Measure-Object).Count")

func _cmdline_of(pid: int) -> String:
	return _ps("(Get-CimInstance Win32_Process -Filter 'ProcessId=%d').CommandLine" % pid)

## 外部视角（PowerShell Get-Process）判断进程存活；pythonw 等 GUI 子系统进程用 OS.is_process_running 会误报 false（run3 实测），故 C3 替身用此探针
func _alive_ps(pid: int) -> bool:
	return _ps("if (Get-Process -Id %d -ErrorAction SilentlyContinue) { 'alive' } else { 'dead' }" % pid) == "alive"

func _write_failure(fname: String, lines: Array) -> void:
	var f := FileAccess.open(fail_dir.path_join(fname), FileAccess.WRITE)
	for ln in lines:
		f.store_line(String(ln))
	f.close()

func _new_pm(tag: String) -> ProcManager:
	var pm := ProcManager.new()
	pm.name = "PM_" + tag
	root.add_child(pm)
	pm.configure()
	pm.log_writer = log_writer
	return pm

func _pid_file_text() -> String:
	var p := project_dir.path_join("runtime/llama.pid")
	if not FileAccess.file_exists(p):
		return ""
	return FileAccess.get_file_as_string(p).strip_edges()

# ------------------------------------------------------------------ 主流程

func _run() -> void:
	gate_dir = ProjectSettings.globalize_path("res://").path_join(GATE_REL).simplify_path()
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("--evidence="):
			gate_dir = String(a).split("=")[1]
	fail_dir = ProjectSettings.globalize_path("res://").path_join(FAIL_REL).simplify_path()
	project_dir = ProjectSettings.globalize_path("res://").path_join("..").simplify_path()
	DirAccess.make_dir_recursive_absolute(gate_dir)
	DirAccess.make_dir_recursive_absolute(fail_dir)
	print("== WP3 PROC TEST == project_dir=%s gate=%s" % [project_dir, gate_dir])
	ev["started_at_ticks"] = Time.get_ticks_msec()
	ev["project_dir"] = project_dir

	log_writer = FrameworkLogWriter.new()
	log_writer.name = "LogWriter"
	root.add_child(log_writer)

	# 启动前清场断言
	check(_count_llama() == 0, "测试开始前：无 llama-server 残留（count=%d）" % _count_llama())
	check(_count_supervisors() == 0, "测试开始前：无 proc_manager.py 监督进程残留（count=%d）" % _count_supervisors())
	check(not FileAccess.file_exists(project_dir.path_join("runtime/llama.pid")), "测试开始前：runtime/llama.pid 不存在")

	var pm0 := _new_pm("cfg")
	python_exe = pm0.python_exe
	ev["python_exe"] = python_exe
	ev["ps_version"] = _ps("$PSVersionTable.PSVersion.ToString()")
	root.remove_child(pm0)
	pm0.free()

	_phase_a()
	_phase_b()
	_phase_c_restart_limit()
	_phase_c2_hang_timeout_restart()
	_phase_c3_forced_kill()
	_phase_d_fake_pid_and_orphan()
	_phase_e_summary()

func _phase_a() -> void:
	print("---- Phase A: 模型 sha256 校验（真模型通过 / 坏文件拒载）----")
	ev["phase_a"] = {}
	var pm := _new_pm("A")
	ev["phase_a"]["model_path"] = pm.model_path
	ev["phase_a"]["sha_expected"] = pm.model_sha256_expected
	ev["phase_a"]["bytes_expected"] = pm.model_bytes_expected
	check(pm.model_sha256_expected == "6a1a2eb6d15622bf3c96857206351ba97e1af16c30d7a74ee38970e434e9407e", "manifest sha256 期望值 = 6a1a…407e（实际 %s）" % pm.model_sha256_expected)
	check(pm.model_bytes_expected == 1117320736, "manifest bytes 期望值 = 1117320736（实际 %d）" % pm.model_bytes_expected)

	# A1 真模型
	var v1 := pm.verify_model()
	ev["phase_a"]["real"] = v1
	print("  verify(real): %s" % JSON.stringify(v1))
	check(bool(v1["ok"]) and String(v1["actual_sha256"]) == pm.model_sha256_expected and int(v1["actual_bytes"]) == pm.model_bytes_expected, "A1 真模型校验通过：sha256=%s bytes=%d elapsed=%dms" % [String(v1["actual_sha256"]), int(v1["actual_bytes"]), int(v1["elapsed_ms"])])

	# A2 截断坏文件（大小不符）
	var bad_small := gate_dir.path_join("bad_model_truncated.gguf")
	var fs := FileAccess.open(bad_small, FileAccess.WRITE)
	var junk := PackedByteArray()
	junk.resize(4096)
	for i in 4096:
		junk[i] = (i * 37) % 256
	fs.store_buffer(junk)
	fs.close()
	var v2 := pm.verify_model(bad_small, pm.model_sha256_expected, pm.model_bytes_expected)
	ev["phase_a"]["bad_small"] = v2
	print("  verify(truncated): %s" % JSON.stringify(v2))
	check(not bool(v2["ok"]) and String(v2["message"]).contains("大小不符") and String(v2["message"]).contains("拒绝加载"), "A2 截断坏模型（4096 B）校验拒绝：%s" % String(v2["message"]))
	# start_blocking 走拒绝路径（不静默换文件、不拉起任何进程）
	var saved_model := pm.model_path
	pm.model_path = bad_small
	var ok2 := pm.start_blocking()
	var llama_after_small := _count_llama()
	ev["phase_a"]["bad_small_start"] = {"ok": ok2, "state": pm.state, "reject_message": pm.reject_message, "llama_count": llama_after_small, "pidfile_exists": FileAccess.file_exists(pm.pid_file_path)}
	print("  start_blocking(truncated): ok=%s state=%s msg=%s llama_count=%d" % [str(ok2), pm.state, pm.reject_message, llama_after_small])
	check(not ok2 and pm.state == ProcManager.STATE_REJECTED and pm.reject_message.contains("拒绝加载（不静默换文件）"), "A2 start_blocking(截断) → state=rejected，提示含「拒绝加载（不静默换文件）」")
	check(llama_after_small == 0 and not FileAccess.file_exists(pm.pid_file_path), "A2 拒载后未拉起 llama-server（count=0）、无 llama.pid、未静默回退真模型")
	_write_failure("S0_WP3_bad_model_truncated.txt", [
		"# S0 WP3 反例样本：截断坏模型 → sha256/大小校验拒绝加载（不静默换文件）",
		"# 日期：2026-12-21  来源：tests/wp3_proc_test.gd Phase A2",
		"file: " + bad_small,
		"file_bytes: 4096 (期望 1117320736)",
		"verify_model: " + JSON.stringify(v2),
		"start_blocking: ok=false state=" + pm.state,
		"reject_message: " + pm.reject_message,
		"llama-server count after reject: %d ; llama.pid exists: false" % llama_after_small,
		"结论：模型校验失败即拒绝加载并给出明确中文提示，未拉起子进程、未回退/替换为其他文件。",
	])

	# A3 同字节数损坏副本（sha256 不匹配）
	var corrupt_path := project_dir.path_join("runtime/models/_wp3_corrupt_test.gguf")
	var t_cp := Time.get_ticks_msec()
	var src := FileAccess.open(saved_model, FileAccess.READ)
	var dst := FileAccess.open(corrupt_path, FileAccess.WRITE)
	var first := true
	var copied := 0
	while not src.eof_reached():
		var buf: PackedByteArray = src.get_buffer(16 * 1024 * 1024)
		if buf.size() == 0:
			break
		if first:
			buf[0] = buf[0] ^ 0xFF
			first = false
		dst.store_buffer(buf)
		copied += buf.size()
	src.close()
	dst.close()
	print("  corrupt copy: %d bytes in %d ms" % [copied, Time.get_ticks_msec() - t_cp])
	check(copied == pm.model_bytes_expected and FileAccess.file_exists(corrupt_path), "A3 生成同字节数损坏副本 %d B（首字节取反，复制 %d ms）" % [copied, Time.get_ticks_msec() - t_cp])
	var t_h := Time.get_ticks_msec()
	var v3 := pm.verify_model(corrupt_path, pm.model_sha256_expected, pm.model_bytes_expected)
	ev["phase_a"]["bad_corrupt"] = v3
	print("  verify(corrupt): %s" % JSON.stringify(v3))
	check(not bool(v3["ok"]) and String(v3["message"]).contains("sha256 不匹配") and String(v3["message"]).contains("拒绝加载") and int(v3["actual_bytes"]) == pm.model_bytes_expected, "A3 同字节数损坏副本（%d B）sha256 校验拒绝：%s" % [int(v3["actual_bytes"]), String(v3["message"])])
	pm.model_path = corrupt_path
	pm.state = ProcManager.STATE_IDLE
	var ok3 := pm.start_blocking()
	var llama_after_corrupt := _count_llama()
	ev["phase_a"]["bad_corrupt_start"] = {"ok": ok3, "state": pm.state, "reject_message": pm.reject_message, "llama_count": llama_after_corrupt, "pidfile_exists": FileAccess.file_exists(pm.pid_file_path), "verify_ms": pm.verify_ms}
	print("  start_blocking(corrupt): ok=%s state=%s verify_ms=%d msg=%s" % [str(ok3), pm.state, pm.verify_ms, pm.reject_message])
	check(not ok3 and pm.state == ProcManager.STATE_REJECTED and pm.reject_message.contains("sha256 不匹配"), "A3 start_blocking(损坏副本) → state=rejected，提示含「sha256 不匹配」「拒绝加载（不静默换文件）」")
	check(llama_after_corrupt == 0 and not FileAccess.file_exists(pm.pid_file_path), "A3 拒载后未拉起 llama-server（count=0）、无 llama.pid")
	_write_failure("S0_WP3_bad_model_sha256.txt", [
		"# S0 WP3 反例样本：同字节数但内容损坏的模型副本 → sha256 不匹配 → 拒绝加载（不静默换文件）",
		"# 日期：2026-12-21  来源：tests/wp3_proc_test.gd Phase A3",
		"file: " + corrupt_path + "（首字节取反的 1,117,320,736 B 副本，测后已删除）",
		"verify_model: " + JSON.stringify(v3),
		"verify_ms(second full hash): %d" % pm.verify_ms,
		"start_blocking: ok=false state=" + pm.state,
		"reject_message: " + pm.reject_message,
		"llama-server count after reject: %d ; llama.pid exists: false" % llama_after_corrupt,
		"结论：大小一致但 sha256 不一致同样被拒载，未拉起子进程、未回退/替换为其他文件。",
	])
	DirAccess.remove_absolute(corrupt_path)
	check(not FileAccess.file_exists(corrupt_path), "A3 损坏副本已删除（释放 1.1 GB 临时磁盘）")
	ev["phase_a"]["corrupt_deleted"] = not FileAccess.file_exists(corrupt_path)
	root.remove_child(pm)
	pm.free()

func _phase_b() -> void:
	print("---- Phase B: 启动/握手/token/鉴权/心跳/优雅停止（生产默认参数）----")
	ev["phase_b"] = {}
	var pm := _new_pm("B")
	check(pm.heartbeat_ms == 5000 and pm.health_timeout_ms == 2500 and pm.max_restarts == 3 and pm.grace_ms == 3000, "B0 默认策略参数：heartbeat_ms=%d health_timeout_ms=%d max_restarts=%d grace_ms=%d" % [pm.heartbeat_ms, pm.health_timeout_ms, pm.max_restarts, pm.grace_ms])
	var t0 := Time.get_ticks_msec()
	var ok := pm.start_blocking()
	var start_ms := Time.get_ticks_msec() - t0
	ev["phase_b"]["start"] = {"ok": ok, "state": pm.state, "port": pm.port, "llama_pid": pm.llama_pid, "supervisor_pid": pm.supervisor_pid, "verify_ms": pm.verify_ms, "spawn_ms": pm.last_spawn_ms, "total_ms": start_ms}
	check(ok and pm.state == ProcManager.STATE_RUNNING, "B1 start_blocking() → RUNNING（total=%dms verify=%dms spawn+handshake=%dms）" % [start_ms, pm.verify_ms, pm.last_spawn_ms])
	check(pm.port > 0 and pm.llama_pid > 0 and pm.supervisor_pid > 0, "B1 握手取得实际端口 port=%d，llama_pid=%d，supervisor_pid=%d" % [pm.port, pm.llama_pid, pm.supervisor_pid])
	var hs: Dictionary = pm.last_handshake.duplicate(true)
	ev["phase_b"]["handshake"] = hs
	print("  handshake: " + JSON.stringify(hs))
	var hs_cwd := String(hs.get("cwd", ""))
	var hs_exe := String(hs.get("exe", ""))
	var hs_args: Array = hs.get("argv", [])
	check(hs_cwd.replace("\\", "/").to_lower().ends_with("/project/runtime"), "B2 握手 cwd=%s（工作目录 = project/runtime/）" % hs_cwd)
	check(hs_exe.replace("\\", "/").to_lower().ends_with("/runtime/llama-server.exe"), "B2 握手 exe=%s" % hs_exe)
	var args_after_exe: Array = hs_args.slice(1) if hs_args.size() > 0 else []
	# WP4 返工：期望参数 = §2.3 原 9 参数 + ["-t", str(max(2, 本机逻辑核数-2))]（8 核 → -t 6）
	var exp_threads := maxi(2, OS.get_processor_count() - 2)
	var expect_full: Array = []
	expect_full.append_array(EXPECT_ARGS)
	expect_full.append("-t")
	expect_full.append(str(exp_threads))
	var args_match := args_after_exe.size() == expect_full.size()
	if args_match:
		for i in expect_full.size():
			if String(args_after_exe[i]) != String(expect_full[i]):
				args_match = false
	ev["phase_b"]["argv_expect"] = expect_full
	ev["phase_b"]["cpu_count"] = OS.get_processor_count()
	ev["phase_b"]["pm_threads_used"] = pm.threads_used
	check(pm.threads_used == exp_threads and exp_threads >= 2, "B2 限线程参数：-t = max(2, 逻辑核数-2) = %d（逻辑核数 %d，8 核→6）" % [pm.threads_used, OS.get_processor_count()])
	check(args_match, "B2 握手 argv = 施工单 §2.3 原 9 参数（--model models/qwen2.5-1.5b-q4_k_m.gguf --port 0 --host 127.0.0.1 --ctx-size 1024 -ngl 0 --no-webui）+ 末尾追加 -t %d（资源保护，WP4 返工；实际 %s）" % [exp_threads, str(args_after_exe)])
	# WP4 返工：supervisor 拿到 pid 后把 llama-server 优先级设为 BELOW_NORMAL（外部 PowerShell 回读）
	var prio_ps := _ps("(Get-Process -Id %d -ErrorAction SilentlyContinue).PriorityClass" % pm.llama_pid)
	var spawned_prio: Dictionary = pm.last_spawn_report.get("priority", {}) if typeof(pm.last_spawn_report.get("priority", null)) == TYPE_DICTIONARY else {}
	ev["phase_b"]["priority_external"] = prio_ps
	ev["phase_b"]["spawned_priority_event"] = spawned_prio
	check(prio_ps == "BelowNormal" and bool(spawned_prio.get("ok", false)) and String(spawned_prio.get("after_name", "")) == "below_normal", "B2 llama-server 优先级 = BELOW_NORMAL（外部回读 '%s'；supervisor spawned.priority=%s）" % [prio_ps, JSON.stringify(spawned_prio)])
	check(String(hs.get("listen_line", "")).contains("listening on") and String(hs.get("listen_line", "")).contains(str(pm.port)), "B2 stdout/listen_line 解析端口：%s" % String(hs.get("listen_line", "")))

	# token
	var token: String = pm._token
	var fp: Dictionary = pm.token_fingerprint()
	ev["phase_b"]["token"] = {"len": token.length(), "fingerprint": fp, "unique_hex": token.length() == 48}
	check(token.length() == 48 and fp["len"] == 48, "B3 一次性 token 24 字节随机 → 48 hex（指纹 %s…，length=%d，仅存内存）" % [String(fp["sha256_prefix"]), token.length()])
	check(not JSON.stringify(hs_args).contains(token), "B3 argv 不含 token 明文（子进程命令行仅含 §2.3 参数）")

	# pid 文件
	var pft := _pid_file_text()
	var parts := pft.split("|")
	var re := RegEx.new()
	re.compile(ISO_RE_S)
	ev["phase_b"]["pid_file"] = {"text": pft, "parts": parts.size()}
	check(parts.size() == 3 and int(parts[0]) == pm.llama_pid, "B4 llama.pid 三字段：PID|创建时间|可执行路径 → %s" % pft)
	check(parts.size() == 3 and re.search(parts[1]) != null and parts[1] == String(hs.get("create_time", "")), "B4 llama.pid 创建时间字段 = 握手 create_time = %s" % (parts[1] if parts.size() == 3 else "?"))
	check(parts.size() == 3 and parts[2].replace("\\", "/").to_lower() == pm.exe_path.replace("\\", "/").to_lower(), "B4 llama.pid 可执行路径字段 = %s" % (parts[2] if parts.size() == 3 else "?"))

	# 外部进程查询：命令行无 token、无控制台窗口
	var cl := _cmdline_of(pm.llama_pid)
	var sup_cl := _cmdline_of(pm.supervisor_pid)
	ev["phase_b"]["llama_cmdline"] = cl
	ev["phase_b"]["supervisor_cmdline"] = sup_cl
	print("  llama cmdline: " + cl)
	print("  supervisor cmdline: " + sup_cl)
	check(cl != "" and not cl.contains(token) and not cl.contains("--api-key") and not cl.contains("LLAMA_API_KEY"), "B5 外部查询 llama-server 命令行：无 token、无 --api-key（token 仅经环境变量传入子进程）")
	check(sup_cl.contains("proc_manager.py") and not sup_cl.contains(token), "B5 外部查询监督进程命令行：仅 python -u proc_manager.py，无 token")
	var win_info := _ps("$p=Get-Process -Id %d; '{0}|{1}' -f $p.MainWindowHandle, $p.MainWindowTitle.Length" % pm.llama_pid)
	ev["phase_b"]["main_window"] = win_info
	check(win_info == "0|0", "B5 无控制台窗口：MainWindowHandle|MainWindowTitle.Length = %s" % win_info)

	# HTTP 鉴权
	var h_health: Dictionary = pm.http_get("/health", false)
	var h_models_noauth: Dictionary = pm.http_get("/v1/models", false)
	var h_models_auth: Dictionary = pm.http_get("/v1/models", true)
	var h_props_noauth: Dictionary = pm.http_get("/props", false)
	var h_props_auth: Dictionary = pm.http_get("/props", true)
	ev["phase_b"]["http"] = {"health_noauth": {"status": h_health["status"], "body": String(h_health["body"]).substr(0, 120), "ms": h_health["ms"]}, "models_noauth": {"status": h_models_noauth["status"], "body": String(h_models_noauth["body"]).substr(0, 160)}, "models_auth": {"status": h_models_auth["status"], "body": String(h_models_auth["body"]).substr(0, 300)}, "props_noauth": {"status": h_props_noauth["status"]}, "props_auth": {"status": h_props_auth["status"]}}
	print("  GET /health(无鉴权) → %s %s" % [str(h_health["status"]), String(h_health["body"]).substr(0, 80)])
	print("  GET /v1/models(无 token) → %s %s" % [str(h_models_noauth["status"]), String(h_models_noauth["body"]).substr(0, 120)])
	print("  GET /v1/models(带 token)   → %s %s" % [str(h_models_auth["status"]), String(h_models_auth["body"]).substr(0, 260)])
	check(int(h_health["status"]) == 200 and String(h_health["body"]).contains("ok"), "B6 /health 无鉴权 → 200（%s，%d ms）" % [String(h_health["body"]).substr(0, 60), int(h_health["ms"])])
	check(int(h_models_noauth["status"]) == 401, "B6 /v1/models 无 token → 401（客户端鉴权头校验生效）")
	check(int(h_models_auth["status"]) == 200 and String(h_models_auth["body"]).contains("qwen2.5-1.5b-q4_k_m.gguf"), "B6 /v1/models 带 Authorization: Bearer <token> → 200，模型名含 qwen2.5-1.5b-q4_k_m.gguf（同时证明相对 --model 以 cwd=runtime/ 解析成功）")
	check(int(h_props_noauth["status"]) == 401 and int(h_props_auth["status"]) == 200, "B6 /props 无 token → %d，带 token → %d" % [int(h_props_noauth["status"]), int(h_props_auth["status"])])

	# 单次心跳
	var hb: Dictionary = pm.heartbeat_step()
	ev["phase_b"]["heartbeat_step"] = hb
	check(bool(hb["ok"]) and int(hb["status"]) == 200 and pm.hb_ok_total == 1 and pm.hb_fail_streak == 0, "B7 heartbeat_step() 健康 → ok status=200 ms=%d hb_ok_total=%d fail_streak=%d" % [int(hb["ms"]), pm.hb_ok_total, pm.hb_fail_streak])

	# token 不落盘审计（在 token 存活期扫描）
	var live_log := project_dir.path_join("logs/framework_log/2026-12-21.jsonl")
	var live_log_len := FileAccess.get_file_as_string(live_log).length()
	var scan: Dictionary = pm.scan_token_leak([project_dir.path_join("config"), project_dir.path_join("logs/framework_log"), gate_dir, project_dir.path_join("runtime/llama.pid"), project_dir.path_join("handoff")])
	scan["live_log_chars"] = live_log_len
	ev["phase_b"]["token_leak_scan"] = scan
	check(int(scan["scanned"]) > 0 and (scan["hits"] as Array).is_empty(), "B8 token 不落盘：扫描 %d 个文件（config/、logs/framework_log/、gates、handoff/、llama.pid）0 命中" % int(scan["scanned"]))
	var scan_code: Dictionary = pm.scan_token_leak([project_dir.path_join("bridge/proc_manager.py"), project_dir.path_join("godot/bridge/proc_manager.gd"), project_dir.path_join("config/runtime_manifest.json")])
	ev["phase_b"]["token_leak_scan_code"] = scan_code
	check((scan_code["hits"] as Array).is_empty(), "B8 代码/配置（proc_manager.py / proc_manager.gd / runtime_manifest.json）无 token 明文（扫描 %d 个文件 0 命中；token 为运行期随机生成）" % int(scan_code["scanned"]))

	# 优雅停止
	var old_pid := pm.llama_pid
	var old_port := pm.port
	var old_sup_pid := pm.supervisor_pid
	var st: Dictionary = pm.stop_blocking()
	ev["phase_b"]["stop"] = st
	print("  stop: " + JSON.stringify(st))
	check(String(st.get("how", "")) == "graceful", "B9 优雅停止：SIGTERM 等价（taskkill 不带 /F）→ how=%s ms=%s exit_code=%s" % [String(st.get("how", "")), str(st.get("ms", -1)), str(st.get("exit_code", null))])
	check(int(st.get("exit_code", 0)) == 3221225786, "B9 优雅退出码 = 3221225786 (0xC000013A STATUS_CONTROL_C_EXIT)")
	check(pm.state == ProcManager.STATE_STOPPED and pm.port == -1 and pm.llama_pid == -1 and pm._token == "" and pm._stdio == null, "B9 停止后状态清理：state=%s port=%d llama_pid=%d token_cleared=%s" % [pm.state, pm.port, pm.llama_pid, str(pm._token == "")])
	check(not FileAccess.file_exists(pm.pid_file_path), "B9 llama.pid 已删除")
	check(not OS.is_process_running(old_pid), "B9 原 llama-server 进程已退出（OS.is_process_running(%d)=false）" % old_pid)
	var h_after_port: Dictionary = pm.http_get("/health", false)
	check(String(h_after_port["error"]) == "no_port", "B9 停止后 ProcManager 已清端口（http_get → %s）" % String(h_after_port["error"]))
	pm.port = old_port
	var h_after2: Dictionary = pm.http_get("/health", false)
	pm.port = -1
	ev["phase_b"]["health_after_stop"] = {"status": h_after2["status"], "error": h_after2["error"], "ms": h_after2["ms"]}
	check(not bool(h_after2["ok"]) and int(h_after2["status"]) == -1, "B9 停止后端口 %d 无监听（GET /health → %s，%d ms）" % [old_port, String(h_after2["error"]), int(h_after2["ms"])])
	OS.delay_msec(600)
	check(not OS.is_process_running(old_sup_pid), "B9 监督进程随会话退出（supervisor_pid=%d is_process_running=false）" % old_sup_pid)
	check(_count_llama() == 0, "B9 停止后 llama-server 进程数 = %d" % _count_llama())
	ev["phase_b"]["events_log_tail"] = pm.events_log.slice(maxi(0, pm.events_log.size() - 14))
	root.remove_child(pm)
	pm.free()

func _phase_c_restart_limit() -> void:
	print("---- Phase C: 心跳连续 3 次失败 → 重拉（上限 3 次）→ 第 4 次降级 ----")
	ev["phase_c"] = {"rounds": []}
	var pm := _new_pm("C")
	pm.heartbeat_ms = 1000
	pm.health_timeout_ms = 800
	pm.grace_ms = 300
	var ok := pm.start_blocking()
	check(ok and pm.state == ProcManager.STATE_RUNNING, "C0 启动（fast 参数 hb=1000ms timeout=800ms grace=300ms max_restarts=%d）→ port=%d pid=%d" % [pm.max_restarts, pm.port, pm.llama_pid])
	var cur_pid := pm.llama_pid
	var cur_port := pm.port
	for round_i in range(1, 5):
		var rinfo := {"round": round_i, "killed_pid": cur_pid, "killed_port": cur_port}
		print("  [round %d] 杀 llama-server pid=%d (port=%d) 模拟僵死/崩溃" % [round_i, cur_pid, cur_port])
		var ke: int = OS.kill(cur_pid)
		OS.delay_msec(400)
		rinfo["kill_err"] = ke
		rinfo["dead_confirmed"] = not OS.is_process_running(cur_pid)
		var s1: Dictionary = pm.heartbeat_step()
		var st_after_1 := {"ok": s1["ok"], "status": s1["status"], "error": s1["error"], "ms": s1["ms"], "streak": pm.hb_fail_streak, "state": pm.state, "restarts": pm.restarts}
		var s2: Dictionary = pm.heartbeat_step()
		var st_after_2 := {"ok": s2["ok"], "status": s2["status"], "error": s2["error"], "ms": s2["ms"], "streak": pm.hb_fail_streak, "state": pm.state, "restarts": pm.restarts}
		var t3 := Time.get_ticks_msec()
		var s3: Dictionary = pm.heartbeat_step()
		var ms3 := Time.get_ticks_msec() - t3
		var st_after_3 := {"ok": s3["ok"], "status": s3["status"], "error": s3["error"], "ms": s3["ms"], "took_ms": ms3, "streak": pm.hb_fail_streak, "state": pm.state, "restarts": pm.restarts, "llama_pid": pm.llama_pid, "port": pm.port}
		rinfo["after_fail1"] = st_after_1
		rinfo["after_fail2"] = st_after_2
		rinfo["after_fail3"] = st_after_3
		print("    fail1: ok=%s err=%s streak=%d state=%s restarts=%d" % [str(s1["ok"]), String(s1["error"]), int(st_after_1["streak"]), String(st_after_1["state"]), int(st_after_1["restarts"])])
		print("    fail2: ok=%s err=%s streak=%d state=%s restarts=%d" % [str(s2["ok"]), String(s2["error"]), int(st_after_2["streak"]), String(st_after_2["state"]), int(st_after_2["restarts"])])
		print("    fail3: ok=%s err=%s state=%s restarts=%d new_pid=%d new_port=%d took=%dms" % [str(s3["ok"]), String(s3["error"]), String(st_after_3["state"]), int(st_after_3["restarts"]), int(st_after_3["llama_pid"]), int(st_after_3["port"]), int(st_after_3["took_ms"])])
		check(not bool(s1["ok"]) and int(st_after_1["streak"]) == 1 and String(st_after_1["state"]) == ProcManager.STATE_RUNNING and int(st_after_1["restarts"]) == round_i - 1, "C%d-1 第 1 次心跳失败：streak=1，不立即重拉（state=%s restarts=%d）" % [round_i - 1, String(st_after_1["state"]), int(st_after_1["restarts"])])
		check(not bool(s2["ok"]) and int(st_after_2["streak"]) == 2 and String(st_after_2["state"]) == ProcManager.STATE_RUNNING and int(st_after_2["restarts"]) == round_i - 1, "C%d-2 第 2 次心跳失败：streak=2，仍不重拉（state=%s restarts=%d）" % [round_i - 1, String(st_after_2["state"]), int(st_after_2["restarts"])])
		if round_i <= 3:
			var new_pid := pm.llama_pid
			var new_port := pm.port
			rinfo["new_pid"] = new_pid
			rinfo["new_port"] = new_port
			check(pm.state == ProcManager.STATE_RUNNING and pm.restarts == round_i and new_pid > 0 and new_pid != cur_pid and pm.hb_fail_streak == 0, "C%d-3 第 3 次失败判定僵死 → 重拉 #%d 成功：new_pid=%d new_port=%d，streak 清零（%d）" % [round_i - 1, round_i, new_pid, new_port, pm.hb_fail_streak])
			check(not OS.is_process_running(cur_pid), "C%d-3 旧进程 pid=%d 已不存在" % [round_i - 1, cur_pid])
			var hh: Dictionary = pm.http_get("/health", false)
			check(bool(hh["ok"]) and int(hh["status"]) == 200, "C%d-3 重拉后 /health → 200（port=%d）" % [round_i - 1, new_port])
			var pft := _pid_file_text().split("|")
			check(pft.size() == 3 and int(pft[0]) == new_pid, "C%d-3 llama.pid 已更新为新 PID：%s" % [round_i - 1, _pid_file_text()])
			ev["phase_c"]["rounds"].append(rinfo)
			cur_pid = new_pid
			cur_port = new_port
		else:
			rinfo["degrade_reason"] = pm.degrade_reason
			rinfo["pidfile_exists"] = FileAccess.file_exists(pm.pid_file_path)
			rinfo["llama_count"] = _count_llama()
			rinfo["supervisor_count"] = _count_supervisors()
			check(pm.state == ProcManager.STATE_DEGRADED and pm.restarts == 3, "C3-4 第 4 次触发（restarts=3 已达上限 max_restarts=%d）→ state=%s（不再重拉）" % [pm.max_restarts, pm.state])
			check(pm.degrade_reason.contains("restart_limit_reached") and pm.degrade_reason.contains("上限 3"), "C3-4 降级原因明确：%s" % pm.degrade_reason)
			check(pm.port == -1 and pm.llama_pid == -1 and not FileAccess.file_exists(pm.pid_file_path), "C3-4 降级后已收尾：port=%d llama_pid=%d llama.pid 不存在=%s" % [pm.port, pm.llama_pid, str(not FileAccess.file_exists(pm.pid_file_path))])
			check(_count_llama() == 0 and _count_supervisors() == 0, "C3-4 降级后无残留：llama-server count=%d，proc_manager.py count=%d" % [_count_llama(), _count_supervisors()])
			var s4: Dictionary = pm.heartbeat_step()
			rinfo["extra_step"] = s4
			check(not bool(s4["ok"]) and String(s4["error"]) == "state_degraded" and _count_llama() == 0, "C3-4 降级后再调 heartbeat_step() → 直接返回 %s，不会偷偷拉起（llama count=%d）" % [String(s4["error"]), _count_llama()])
			ev["phase_c"]["rounds"].append(rinfo)
			ev["phase_c"]["degrade_reason"] = pm.degrade_reason
			ev["phase_c"]["hb_fail_total"] = pm.hb_fail_total
			ev["phase_c"]["hb_ok_total"] = pm.hb_ok_total
			check(pm.hb_fail_total == 12, "C3-4 心跳失败累计 hb_fail_total=%d（4 轮 × 3 次）" % pm.hb_fail_total)
	ev["phase_c"]["events_log"] = pm.events_log
	root.remove_child(pm)
	pm.free()

func _phase_c2_hang_timeout_restart() -> void:
	print("---- Phase C2: 挂起（僵死无响应）→ 心跳超时 3 连败 → 重拉 ----")
	ev["phase_c2"] = {}
	var pm := _new_pm("C2")
	pm.heartbeat_ms = 1000
	pm.health_timeout_ms = 800
	pm.grace_ms = 300
	var ok := pm.start_blocking()
	check(ok and pm.state == ProcManager.STATE_RUNNING, "C2-0 启动 → port=%d pid=%d" % [pm.port, pm.llama_pid])
	var old_pid := pm.llama_pid
	var old_port := pm.port
	var sus := _probe_tool(["suspend", str(old_pid)])
	ev["phase_c2"]["suspend"] = sus
	print("  suspend(pid=%d): %s" % [old_pid, sus])
	check(sus.begins_with("status=0"), "C2-1 NtSuspendProcess 挂起 llama-server pid=%d → %s（模拟僵死：进程在、端口在、不响应）" % [old_pid, sus])
	var r1: Dictionary = pm.heartbeat_step()
	ev["phase_c2"]["hang_hb1"] = r1
	print("  hang hb1: " + JSON.stringify(r1))
	check(not bool(r1["ok"]) and int(r1["status"]) == -1, "C2-2 挂起后 /health 无响应 → ok=false error=%s ms=%d" % [String(r1["error"]), int(r1["ms"])])
	check(pm.hb_fail_streak == 1 and pm.state == ProcManager.STATE_RUNNING and pm.restarts == 0, "C2-2 1 次超时：streak=1，state=%s restarts=%d" % [pm.state, pm.restarts])
	var r2: Dictionary = pm.heartbeat_step()
	check(not bool(r2["ok"]) and pm.hb_fail_streak == 2 and pm.state == ProcManager.STATE_RUNNING and pm.restarts == 0, "C2-2 2 次超时：streak=2，state=%s restarts=%d" % [pm.state, pm.restarts])
	var t3 := Time.get_ticks_msec()
	var r3: Dictionary = pm.heartbeat_step()
	var ms3 := Time.get_ticks_msec() - t3
	ev["phase_c2"]["hang_hb3"] = r3
	ev["phase_c2"]["hang_hb3_took_ms"] = ms3
	ev["phase_c2"]["events_log"] = pm.events_log.duplicate()
	print("  hang hb3 → took=%dms state=%s restarts=%d new_pid=%d new_port=%d" % [ms3, pm.state, pm.restarts, pm.llama_pid, pm.port])
	check(not bool(r3["ok"]), "C2-3 第 3 次超时触发重拉")
	check(pm.state == ProcManager.STATE_RUNNING and pm.restarts == 1 and pm.llama_pid > 0 and pm.llama_pid != old_pid, "C2-3 僵死重拉成功：state=%s restarts=%d new_pid=%d new_port=%d（took %d ms，含 grace 300ms 等待 + 强杀 + 重加载）" % [pm.state, pm.restarts, pm.llama_pid, pm.port, ms3])
	check(not OS.is_process_running(old_pid), "C2-3 被挂起的旧进程已被强杀（OS.is_process_running(%d)=false）" % old_pid)
	var ev_joined := "\n".join(PackedStringArray(pm.events_log))
	var teardown_lines: Array = []
	for ln in pm.events_log:
		if String(ln).begins_with("teardown:"):
			teardown_lines.append(String(ln))
	ev["phase_c2"]["teardown_lines"] = teardown_lines
	var forced_seen := ev_joined.contains("\"how\":\"forced\"") or ev_joined.contains("\"how\": \"forced\"")
	var graceful_seen := ev_joined.contains("\"how\":\"graceful\"") or ev_joined.contains("\"how\": \"graceful\"")
	check(forced_seen or graceful_seen, "C2-3 旧进程清理走监督进程 stop 路径：teardown=%s（注：taskkill 的控制台终止事件对挂起进程同样生效 → 实测优雅即可终止；强杀分支见 Phase C3）" % str(teardown_lines))
	var hh: Dictionary = pm.http_get("/health", false)
	check(bool(hh["ok"]) and int(hh["status"]) == 200, "C2-3 新进程 /health → 200（port=%d，ms=%d）" % [pm.port, int(hh["ms"])])
	var new_pid := pm.llama_pid
	var st: Dictionary = pm.stop_blocking()
	ev["phase_c2"]["stop"] = st
	check(String(st.get("how", "")) == "graceful" and not OS.is_process_running(new_pid) and not FileAccess.file_exists(pm.pid_file_path) and _count_llama() == 0, "C2-4 收尾：stop how=%s，pid=%d 已退出，llama.pid 不存在，count=%d" % [String(st.get("how", "")), new_pid, _count_llama()])
	root.remove_child(pm)
	pm.free()

func _phase_c3_forced_kill() -> void:
	print("---- Phase C3: 优雅停止无效的进程 → 等满 grace_ms(3000) → 强杀（how=forced）----")
	ev["phase_c3"] = {}
	var pyw := python_exe.replace("python.exe", "pythonw.exe")
	check(FileAccess.file_exists(pyw), "C3-0 测试替身解释器存在：%s（GUI 子系统，无控制台窗口 → taskkill 不带 /F 无法优雅终止）" % pyw)
	var pm := _new_pm("C3")
	pm.exe_path = pyw
	pm.llama_args = [project_dir.path_join("godot/tests/wp3_stub_ignore_close.py")]
	pm.grace_ms = 3000
	var t_s := Time.get_ticks_msec()
	var ok := pm.start_blocking()
	check(ok and pm.state == ProcManager.STATE_RUNNING, "C3-1 用测试替身走通 start_blocking 全流程（sha256 校验→监督进程→握手 解析 listen 行）→ pid=%d port=%d（%d ms）" % [pm.llama_pid, pm.port, Time.get_ticks_msec() - t_s])
	var stub_pid := pm.llama_pid
	var h0: Dictionary = pm.http_get("/health", false)
	ev["phase_c3"]["stub_pid"] = stub_pid
	ev["phase_c3"]["stub_alive_before_ps"] = _alive_ps(stub_pid)
	ev["phase_c3"]["godot_is_process_running_on_pythonw"] = OS.is_process_running(stub_pid)
	check(_alive_ps(stub_pid), "C3-1 替身进程在跑（外部 Get-Process 查询 pid=%d=alive；/health 探测 → %s，替身不应答属预期；Godot OS.is_process_running 对 GUI 子系统进程返回 %s，故用外部探针）" % [stub_pid, String(h0["error"]) if int(h0["status"]) == -1 else str(h0["status"]), str(OS.is_process_running(stub_pid))])
	var t0 := Time.get_ticks_msec()
	var st: Dictionary = pm.stop_blocking()
	var took := Time.get_ticks_msec() - t0
	ev["phase_c3"]["stop"] = st
	ev["phase_c3"]["took_ms"] = took
	print("  stop(forced 路径): took=%d ms %s" % [took, JSON.stringify(st)])
	check(String(st.get("how", "")) == "forced", "C3-2 优雅终止无效（taskkill 不带 /F 失败）→ 等满 grace_ms=3000 → 强杀：how=%s（took=%d ms）" % [String(st.get("how", "")), took])
	check(took >= 2900 and took <= 6500, "C3-2 强杀时机：等待 ≥ grace_ms(3000) 后执行（took=%d ms）" % took)
	check(int(st.get("grace_detail", {}).get("taskkill_rc", 0)) != 0, "C3-2 监督进程记录 taskkill 优雅失败：rc=%s out=%s" % [str(st.get("grace_detail", {}).get("taskkill_rc", null)), str(st.get("grace_detail", {}).get("taskkill_out", ""))])
	OS.delay_msec(200)
	check(not _alive_ps(stub_pid), "C3-2 替身进程强杀后已退出（外部 Get-Process 查询 pid=%d=dead）" % stub_pid)
	check(not FileAccess.file_exists(pm.pid_file_path) and pm.state == ProcManager.STATE_STOPPED, "C3-2 强杀后同一清理路径：llama.pid 已删除、state=%s" % pm.state)
	ev["phase_c3"]["events_log"] = pm.events_log.duplicate()
	root.remove_child(pm)
	pm.free()

func _phase_d_fake_pid_and_orphan() -> void:
	print("---- Phase D: 假 llama.pid 不误杀（错创建时间 / 错路径）+ 真孤儿清理 ----")
	ev["phase_d"] = {}
	# D1: 无关活进程 + 假 pid 文件（错创建时间）
	var innocent1 := OS.create_process(python_exe, PackedStringArray(["-c", "import time; time.sleep(240)"]))
	OS.delay_msec(500)
	check(innocent1 > 0 and OS.is_process_running(innocent1), "D0 起一个无关活进程 innocent1 pid=%d（python sleep）" % innocent1)
	var pm := _new_pm("D1")
	# 先由 pm 清理一次历史 pidfile 状态（确保路径存在但用假内容覆盖）
	var fake1 := "%d|1999-01-01T00:00:00.000Z|%s" % [innocent1, pm.exe_path]
	var f1 := FileAccess.open(pm.pid_file_path, FileAccess.WRITE)
	f1.store_string(fake1)
	f1.close()
	print("  fake pidfile D1: " + fake1)
	var ok1 := pm.start_blocking()
	var or1: Dictionary = pm.last_orphan_report.duplicate(true)
	ev["phase_d"]["d1_wrong_ctime"] = {"fake_pidfile": fake1, "orphan_report": or1, "innocent_pid": innocent1, "innocent_alive": OS.is_process_running(innocent1), "start_ok": ok1, "llama_pid": pm.llama_pid}
	print("  orphan_cleanup(D1): " + JSON.stringify(or1))
	check(ok1 and pm.state == ProcManager.STATE_RUNNING, "D1 start_blocking() 正常完成（新 llama pid=%d port=%d）" % [pm.llama_pid, pm.port])
	check(String(or1.get("action", "")) == "mismatch_keep_process" and int(or1.get("pid", -1)) == innocent1, "D1 假 pid 文件（创建时间不符：1999-01-01 vs 真实）→ action=%s pid=%d" % [String(or1.get("action", "")), int(or1.get("pid", -1))])
	check(OS.is_process_running(innocent1), "D1 无辜进程 innocent1 pid=%d 未被误杀（仍存活）" % innocent1)
	_write_failure("S0_WP3_fake_pidfile_wrong_ctime.txt", [
		"# S0 WP3 反例样本：伪造 llama.pid（PID=无关活进程，创建时间不符）→ 三项比对不通过 → 不杀该进程",
		"# 日期：2026-12-21  来源：tests/wp3_proc_test.gd Phase D1",
		"fake llama.pid: " + fake1,
		"orphan_cleanup 事件: " + JSON.stringify(or1),
		"无辜进程存活: " + str(OS.is_process_running(innocent1)),
		"同时起的新 llama-server: ok=" + str(ok1) + " pid=" + str(pm.llama_pid) + " port=" + str(pm.port),
		"结论：PID 存在且同名 exe 路径，但创建时间不符 → mismatch_keep_process，未误杀无辜进程；新 llama-server 正常拉起。",
	])
	var st1: Dictionary = pm.stop_blocking()
	check(String(st1.get("how", "")) == "graceful" and OS.is_process_running(innocent1), "D1 停止后 innocent1 仍存活（未受正常停机清理影响）")
	root.remove_child(pm)
	pm.free()

	# D2: 无关活进程 + 假 pid 文件（创建时间真实、可执行路径不符）
	var innocent2 := OS.create_process(python_exe, PackedStringArray(["-c", "import time; time.sleep(240)"]))
	OS.delay_msec(500)
	var real_ct := _probe_tool(["ctime", str(innocent2)])
	var pm2 := _new_pm("D2")
	var fake2 := "%d|%s|%s" % [innocent2, real_ct, "D:\\Fake\\not_llama-server.exe"]
	var f2 := FileAccess.open(pm2.pid_file_path, FileAccess.WRITE)
	f2.store_string(fake2)
	f2.close()
	print("  fake pidfile D2: " + fake2)
	var ok2 := pm2.start_blocking()
	var or2: Dictionary = pm2.last_orphan_report.duplicate(true)
	ev["phase_d"]["d2_wrong_path"] = {"fake_pidfile": fake2, "orphan_report": or2, "innocent_pid": innocent2, "innocent_alive": OS.is_process_running(innocent2), "start_ok": ok2, "llama_pid": pm2.llama_pid}
	print("  orphan_cleanup(D2): " + JSON.stringify(or2))
	check(ok2 and pm2.state == ProcManager.STATE_RUNNING, "D2 start_blocking() 正常完成（新 llama pid=%d port=%d）" % [pm2.llama_pid, pm2.port])
	check(String(or2.get("action", "")) == "mismatch_keep_process" and int(or2.get("pid", -1)) == innocent2, "D2 假 pid 文件（创建时间真实=%s，路径不符）→ action=%s" % [real_ct, String(or2.get("action", ""))])
	check(OS.is_process_running(innocent2), "D2 无辜进程 innocent2 pid=%d 未被误杀（仍存活）" % innocent2)
	_write_failure("S0_WP3_fake_pidfile_wrong_path.txt", [
		"# S0 WP3 反例样本：伪造 llama.pid（PID=无关活进程，创建时间真实，但可执行路径不符）→ 三项比对不通过 → 不杀该进程",
		"# 日期：2026-12-21  来源：tests/wp3_proc_test.gd Phase D2",
		"fake llama.pid: " + fake2,
		"orphan_cleanup 事件: " + JSON.stringify(or2),
		"无辜进程存活: " + str(OS.is_process_running(innocent2)),
		"同时起的新 llama-server: ok=" + str(ok2) + " pid=" + str(pm2.llama_pid) + " port=" + str(pm2.port),
		"结论：PID 与创建时间都吻合，但可执行路径不符 → mismatch_keep_process，未误杀无辜进程；新 llama-server 正常拉起。",
	])
	var st2: Dictionary = pm2.stop_blocking()
	check(String(st2.get("how", "")) == "graceful" and OS.is_process_running(innocent2), "D2 停止后 innocent2 仍存活")
	root.remove_child(pm2)
	pm2.free()
	# 测试用无辜进程收尾（测试代码自己起的，用完杀掉）
	OS.kill(innocent1)
	OS.kill(innocent2)
	OS.delay_msec(300)
	check(not OS.is_process_running(innocent1) and not OS.is_process_running(innocent2), "D0 测试用无辜进程已由测试脚本收尾（innocent1/2 均退出）")

	# D3: 真孤儿（非监督进程拉起的 llama-server + 对应 llama.pid）
	var pm3 := _new_pm("D3")
	var abs_model := pm3.runtime_dir.path_join("models/qwen2.5-1.5b-q4_k_m.gguf")
	var orphan_pid := OS.create_process(pm3.exe_path, PackedStringArray(["--model", abs_model, "--port", "0", "--host", "127.0.0.1", "--ctx-size", "1024", "-ngl", "0", "--no-webui"]))
	var waited := 0
	while not OS.is_process_running(orphan_pid) and waited < 5000:
		OS.delay_msec(100)
		waited += 100
	check(orphan_pid > 0 and OS.is_process_running(orphan_pid), "D3 以非监督进程方式直接拉起孤儿 llama-server pid=%d（模拟上次游戏被强杀后的残留）" % orphan_pid)
	var oct := _probe_tool(["ctime", str(orphan_pid)])
	var oimg := _probe_tool(["image", str(orphan_pid)])
	var fake3 := "%d|%s|%s" % [orphan_pid, oct, oimg]
	var f3 := FileAccess.open(pm3.pid_file_path, FileAccess.WRITE)
	f3.store_string(fake3)
	f3.close()
	print("  orphan pidfile D3: " + fake3)
	var ok3 := pm3.start_blocking()
	var or3: Dictionary = pm3.last_orphan_report.duplicate(true)
	OS.delay_msec(300)
	ev["phase_d"]["d3_real_orphan"] = {"pidfile": fake3, "orphan_report": or3, "orphan_pid": orphan_pid, "orphan_alive_after": OS.is_process_running(orphan_pid), "start_ok": ok3, "new_llama_pid": pm3.llama_pid, "new_port": pm3.port}
	print("  orphan_cleanup(D3): " + JSON.stringify(or3))
	check(ok3 and pm3.state == ProcManager.STATE_RUNNING and pm3.llama_pid != orphan_pid, "D3 启动时清理真孤儿并拉起新 llama-server：new_pid=%d port=%d" % [pm3.llama_pid, pm3.port])
	check(String(or3.get("action", "")) == "killed_orphan" and int(or3.get("pid", -1)) == orphan_pid, "D3 孤儿清理：action=%s pid=%d（PID/创建时间/可执行路径三项吻合 → 终止）" % [String(or3.get("action", "")), int(or3.get("pid", -1))])
	check(not OS.is_process_running(orphan_pid), "D3 孤儿进程 pid=%d 已被终止（is_process_running=false）" % orphan_pid)
	var pft := _pid_file_text().split("|")
	check(pft.size() == 3 and int(pft[0]) == pm3.llama_pid, "D3 llama.pid 已重写为新 llama 的 PID：%s" % _pid_file_text())
	var st3: Dictionary = pm3.stop_blocking()
	check(String(st3.get("how", "")) == "graceful" and not FileAccess.file_exists(pm3.pid_file_path) and _count_llama() == 0, "D3 收尾：stop how=%s，llama.pid 不存在，llama count=%d" % [String(st3.get("how", "")), _count_llama()])
	root.remove_child(pm3)
	pm3.free()

func _phase_e_summary() -> void:
	print("---- Phase E: 收尾清场检查 ----")
	OS.delay_msec(500)
	var c_llama := _count_llama()
	var c_sup := _count_supervisors()
	ev["final"] = {"llama_count": c_llama, "supervisor_count": c_sup, "pidfile_exists": FileAccess.file_exists(project_dir.path_join("runtime/llama.pid")), "verify_ms_real_model": int(ev["phase_b"]["start"]["verify_ms"])}
	check(c_llama == 0, "E1 结束时无 llama-server 残留（count=%d）" % c_llama)
	check(c_sup == 0, "E2 结束时无 proc_manager.py 监督进程残留（count=%d）" % c_sup)
	check(not FileAccess.file_exists(project_dir.path_join("runtime/llama.pid")), "E3 结束时 runtime/llama.pid 不存在")
	ev["passes"] = passes
	ev["fails"] = fails
	ev["result"] = "PASS" if fails.is_empty() else "FAIL"
	ev["ended_at_ticks"] = Time.get_ticks_msec()
	var f := FileAccess.open(gate_dir.path_join("wp3_proc_test_evidence.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(ev, "  "))
	f.close()
	print("== WP3 PROC TEST: %s（PASS %d / FAIL %d）==" % ["PASS" if fails.is_empty() else "FAIL", passes, fails.size()])
	if not fails.is_empty():
		print("FAILED: " + ", ".join(fails))
	quit(0 if fails.is_empty() else 1)