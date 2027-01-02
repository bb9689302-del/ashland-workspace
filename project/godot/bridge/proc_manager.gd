class_name ProcManager
extends Node
## 烬土 S0 · WP3 / D4 —— 子进程管理（Godot 侧策略层）
##
## 职责（施工单 §2.3 / 技术路线 §3）：
##   1. 启动：按 project/config/runtime_manifest.json 校验模型 sha256（流式 HashingContext；不匹配 → 拒绝加载 + 明确提示，不静默换文件）；
##      通过 OS.execute_with_pipe 拉起监督进程 project/bridge/proc_manager.py，由它用隐藏控制台 + cwd=runtime/ 拉起 llama-server.exe。
##   2. 握手：一次性随机 token（Crypto，24 字节 → 48 hex）仅存内存 `_token`，经 stdin JSON 交监督进程，
##      监督进程只经子进程环境变量 LLAMA_API_KEY 传入（不进 argv、不落盘、不回显）；客户端请求头带 Authorization: Bearer <token>。
##      端口从监督进程解析出的 "listening on http://…:PORT" 行取得（握手事件 handshake）。
##   3. 心跳：每 5 s GET /health；连续 3 次失败判定僵死 → 重拉（全生命周期上限 3 次）→ 超上限降级（state=degraded）。
##   4. 杀灭/退出：优雅（监督进程 taskkill 不带 /F）→ 等 grace_ms(3000) → 仍存活则强杀（TerminateProcess）。
##   5. 孤儿清理：intree/停止由监督进程写/删 runtime/llama.pid（PID|创建时间|可执行路径）；启动时三项比对，命中才清孤儿，不误杀 PID 复用进程。
##
## 线程模型：阻塞步骤（哈希/管道等待/心跳 HTTP/停止等待）全部由调用线程执行（start_blocking / heartbeat_step / stop_blocking），
## 主线程可用 start_async() 交给内部工作线程跑；状态变化经 _process 在主线程发信号。
## 本文件不实现 WP4（推理请求异步通路 / 网关），只做进程管理。

signal state_changed(state: String)
signal llm_ready(port: int)
signal llm_restarted(count: int, port: int)
signal llm_degraded(reason: String)

const STATE_IDLE := "idle"
const STATE_VERIFYING := "verifying"
const STATE_STARTING := "starting"
const STATE_RUNNING := "running"
const STATE_RESTARTING := "restarting"
const STATE_STOPPING := "stopping"
const STATE_STOPPED := "stopped"
const STATE_DEGRADED := "degraded"
const STATE_REJECTED := "rejected"
const STATE_FAILED := "failed"

const DEFAULT_HEARTBEAT_MS := 5000
const DEFAULT_HEALTH_TIMEOUT_MS := 2500
const DEFAULT_MAX_RESTARTS := 3
const DEFAULT_GRACE_MS := 3000
const HANDSHAKE_TIMEOUT_MS := 60000
const SUPERVISOR_READY_TIMEOUT_MS := 10000
const HASH_CHUNK := 4 * 1024 * 1024
const HTTP_POLL_MS := 10

# ---- 配置（configure() 从 manifest 读入）
var project_dir: String = ""
var runtime_dir: String = ""
var exe_path: String = ""
var model_path: String = ""
var pid_file_path: String = ""
var model_sha256_expected: String = ""
var model_bytes_expected: int = 0
var python_exe: String = ""
var supervisor_script: String = ""
var llama_args: Array = []          # 相对 cwd=runtime 的参数表（与施工单 §2.3 一致，--model 取相对 runtime 的路径）
var threads_flag: String = "-t"     # WP4 返工：CPU 线程数参数（-t max(2, 逻辑核数-2)，8 核→6；§2.3 未禁资源保护参数）
var threads_used: int = 0           # 本次 configure() 算出的 -t 值（证据/回执用）
var log_writer: FrameworkLogWriter = null

# ---- 策略参数（测试可改小加速；生产用默认值）
var heartbeat_ms: int = DEFAULT_HEARTBEAT_MS
var health_timeout_ms: int = DEFAULT_HEALTH_TIMEOUT_MS
var max_restarts: int = DEFAULT_MAX_RESTARTS
var grace_ms: int = DEFAULT_GRACE_MS
var handshake_timeout_ms: int = HANDSHAKE_TIMEOUT_MS

# ---- 运行态
var state: String = STATE_IDLE
var port: int = -1
var llama_pid: int = -1
var supervisor_pid: int = -1
var restarts: int = 0
var hb_fail_streak: int = 0
var hb_ok_total: int = 0
var hb_fail_total: int = 0
var degrade_reason: String = ""
var reject_message: String = ""
var last_error: String = ""
var verify_ms: int = -1
var last_spawn_ms: int = -1
var last_handshake: Dictionary = {}
var last_spawn_report: Dictionary = {}   # supervisor 的 spawned 事件（含 priority：BELOW_NORMAL 设置结果，WP4 返工）
var last_orphan_report: Dictionary = {}
var last_stop_report: Dictionary = {}
var events_log: Array = []

var _token: String = ""             # 一次性随机 token，仅内存；不进日志/不落盘
var _stdio: FileAccess = null
var _reader_thread: Thread = null
var _reader_stop: bool = false
var _events: Array = []
var _events_mutex := Mutex.new()
var _worker_thread: Thread = null
var _stop_requested: bool = false
var _next_hb_ms: int = 0
var _state_events: Array = []
var _state_mutex := Mutex.new()
var _pending_ready_emit: int = -1
var _pending_restart_emit: int = -1
var _pending_degrade_emit: String = ""

# ------------------------------------------------------------------ 配置

## WP10：导出/打包模式判定（编辑器 / --path 调试 → res://..；导出 exe(template) → exe 同目录）
static func is_exported_build() -> bool:
	return OS.has_feature("template") and not OS.has_feature("editor")

## WP10：base_dir 纯函数判定（便于单测覆盖两种判定）
##   exported=true  → exe 同目录（<stage>/ashland.exe → <stage>；config/ runtime/ bridge/ logs/ python/ 都在这里）
##   exported=false → res:// 的上一级（project/godot → project）
static func resolve_base_dir(exported: bool, res_dir: String, exe_dir: String) -> String:
	if exported:
		return exe_dir.simplify_path()
	return res_dir.path_join("..").simplify_path()

static func default_project_dir() -> String:
	# WP10：环境变量覆盖（测试/特殊部署）；空串 = 正常判定（导出包不看 res://，看 exe 同目录）
	var ov := OS.get_environment("ASHLAND_PROJECT_DIR").strip_edges()
	if ov != "":
		return ov.simplify_path()
	return resolve_base_dir(is_exported_build(), ProjectSettings.globalize_path("res://"), OS.get_executable_path().get_base_dir())

## WP10：监督进程 Python 解析（不依赖本机用户目录；导出包用自带解释器 <project_dir>/python/python.exe）
##   顺序：ASHLAND_PYTHON > <project_dir>/python/python.exe（WP10 内置）> manifest.supervisor.python（开发机）> "python"（PATH 兜底）
static func resolve_python_exe(p_project_dir: String, manifest_python: String = "") -> String:
	var env_py := OS.get_environment("ASHLAND_PYTHON").strip_edges()
	if env_py != "":
		return env_py
	if p_project_dir != "":
		var bundled := p_project_dir.path_join("python").path_join("python.exe")
		if FileAccess.file_exists(bundled):
			return bundled
	if manifest_python != "":
		return manifest_python
	return "python"

func configure(p_project_dir: String = "") -> void:
	project_dir = p_project_dir if p_project_dir != "" else default_project_dir()
	runtime_dir = project_dir.path_join("runtime")
	exe_path = runtime_dir.path_join("llama-server.exe")
	model_path = runtime_dir.path_join("models").path_join("qwen2.5-1.5b-q4_k_m.gguf")
	pid_file_path = runtime_dir.path_join("llama.pid")
	supervisor_script = project_dir.path_join("bridge").path_join("proc_manager.py")
	llama_args = ["--model", "models/qwen2.5-1.5b-q4_k_m.gguf", "--port", "0", "--host", "127.0.0.1", "--ctx-size", "1024", "-ngl", "0", "--no-webui"]
	threads_flag = "-t"
	# WP10：不再写死本机用户目录 Python；manifest.supervisor.python 只作开发机回退，内置解释器（<project>/python/python.exe）优先
	python_exe = ""
	# manifest 覆盖（config/runtime_manifest.json 是唯一真源）
	var manifest_python := ""
	var mf := project_dir.path_join("config").path_join("runtime_manifest.json")
	if FileAccess.file_exists(mf):
		var txt := FileAccess.get_file_as_string(mf)
		var v: Variant = JSON.parse_string(txt)
		if v is Dictionary:
			var m: Dictionary = v
			if m.has("model"):
				var mm: Dictionary = m["model"]
				if mm.has("sha256_expected"): model_sha256_expected = String(mm["sha256_expected"]).to_lower()
				if mm.has("bytes_expected"): model_bytes_expected = int(mm["bytes_expected"])
				if mm.has("path_rel_project"): model_path = project_dir.path_join(String(mm["path_rel_project"]))
			if m.has("launch"):
				var lm: Dictionary = m["launch"]
				if lm.has("args_rel_runtime"):
					var arr: Array = []
					for a in lm["args_rel_runtime"]: arr.append(String(a))
					llama_args = arr
				if lm.has("threads_flag"):
					threads_flag = String(lm["threads_flag"])
			if m.has("supervisor"):
				var sm: Dictionary = m["supervisor"]
				if sm.has("python"): manifest_python = String(sm["python"])
				if sm.has("script"): supervisor_script = project_dir.path_join(String(sm["script"]).trim_prefix("project/"))
	python_exe = resolve_python_exe(project_dir, manifest_python)
	# WP4 返工（D5 复核 FAIL）：给 llama-server 限 CPU 线程 -t max(2, 逻辑核数-2)（8 核→6），避免吃满全核与 Godot 主线程争抢；
	# 追加在 --no-webui 之后（§2.3 参数表原序不变，仅追加资源保护参数；理由见 runtime_manifest.json launch.path_note）
	threads_used = maxi(2, OS.get_processor_count() - 2)
	if not llama_args.has(threads_flag):
		llama_args.append(threads_flag)
		llama_args.append(str(threads_used))

func get_status() -> Dictionary:
	return {
		"state": state, "port": port, "llama_pid": llama_pid, "supervisor_pid": supervisor_pid,
		"restarts": restarts, "max_restarts": max_restarts, "hb_fail_streak": hb_fail_streak,
		"hb_ok_total": hb_ok_total, "hb_fail_total": hb_fail_total,
		"degrade_reason": degrade_reason, "last_error": last_error,
		"verify_ms": verify_ms, "last_spawn_ms": last_spawn_ms,
		"threads_used": threads_used, "llama_args": llama_args.duplicate(),
	}

# ------------------------------------------------------------------ 模型校验（sha256）

func verify_model(p_path: String = "", p_sha_expected: String = "", p_bytes_expected: int = -1) -> Dictionary:
	var path := p_path if p_path != "" else model_path
	var sha_exp := (p_sha_expected if p_sha_expected != "" else model_sha256_expected).to_lower()
	var sz_exp := p_bytes_expected if p_bytes_expected >= 0 else model_bytes_expected
	var t0 := Time.get_ticks_msec()
	if not FileAccess.file_exists(path):
		var msg0 := "模型文件不存在：%s → 拒绝加载（不静默换文件）" % path
		return {"ok": false, "actual_sha256": "", "actual_bytes": -1, "elapsed_ms": Time.get_ticks_msec() - t0, "message": msg0}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		var msg1 := "模型文件无法打开：%s（err=%d）→ 拒绝加载（不静默换文件）" % [path, FileAccess.get_open_error()]
		return {"ok": false, "actual_sha256": "", "actual_bytes": -1, "elapsed_ms": Time.get_ticks_msec() - t0, "message": msg1}
	var sz := f.get_length()
	if sz_exp > 0 and sz != sz_exp:
		f.close()
		var msg2 := "模型文件大小不符：期望 %d 字节，实际 %d 字节（%s）→ 拒绝加载（不静默换文件）" % [sz_exp, sz, path]
		return {"ok": false, "actual_sha256": "", "actual_bytes": sz, "elapsed_ms": Time.get_ticks_msec() - t0, "message": msg2}
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	while not f.eof_reached():
		var chunk := f.get_buffer(HASH_CHUNK)
		if chunk.size() == 0:
			break
		ctx.update(chunk)
	f.close()
	var actual := ctx.finish().hex_encode().to_lower()
	var elapsed := Time.get_ticks_msec() - t0
	if sha_exp == "" or actual != sha_exp:
		var msg3 := "模型 sha256 不匹配：期望 %s，实际 %s（%s）→ 拒绝加载（不静默换文件）" % [sha_exp, actual, path]
		return {"ok": false, "actual_sha256": actual, "actual_bytes": sz, "elapsed_ms": elapsed, "message": msg3}
	return {"ok": true, "actual_sha256": actual, "actual_bytes": sz, "elapsed_ms": elapsed, "message": "模型校验通过：sha256=%s bytes=%d" % [actual, sz]}

# ------------------------------------------------------------------ 启动 / 握手

func _gen_token() -> String:
	return Crypto.new().generate_random_bytes(24).hex_encode()

## WP4：D5 推理通路取一次性 token 的唯一口（仅内存传递到 Authorization 头，不进日志/不落盘）
func bearer_token() -> String:
	return _token

func _log_proc(target: String, result: String, lat_ms: int = 0, src: String = "rule") -> void:
	if log_writer != null and is_instance_valid(log_writer):
		log_writer.write_row("proc", "system", target, src, 0, 0, lat_ms, result)

func _set_state(s: String) -> void:
	if state == s:
		return
	state = s
	_state_mutex.lock()
	_state_events.append(s)
	_state_mutex.unlock()

func _process(_delta: float) -> void:
	_state_mutex.lock()
	var evs: Array = _state_events.duplicate()
	_state_events.clear()
	_state_mutex.unlock()
	for s in evs:
		state_changed.emit(String(s))
	# 信号只在主线程 _process 里发：start_blocking/_worker_loop 可能在工作线程，直接 emit 会被 Godot 拒绝（emit_signalp 非主线程报错）
	if _pending_ready_emit >= 0:
		var rp := _pending_ready_emit
		_pending_ready_emit = -1
		llm_ready.emit(rp)
	if _pending_restart_emit >= 0:
		var n := _pending_restart_emit
		_pending_restart_emit = -1
		llm_restarted.emit(n, port)
	if _pending_degrade_emit != "":
		var r := _pending_degrade_emit
		_pending_degrade_emit = ""
		llm_degraded.emit(r)

## 同步启动：sha256 校验 → 拉起监督进程 → 发 start → 等 handshake。返回是否 RUNNING。
func start_blocking() -> bool:
	if state == STATE_RUNNING and _stdio != null:
		return true
	if state == STATE_REJECTED:
		return false
	if _token != "" or _stdio != null:
		_teardown(0)  # 清掉残留的上一次会话
	events_log.append("start_blocking@%d" % Time.get_ticks_msec())
	_set_state(STATE_VERIFYING)
	var v := verify_model()
	verify_ms = int(v["elapsed_ms"])
	if not bool(v["ok"]):
		reject_message = String(v["message"])
		last_error = reject_message
		push_error("[ProcManager] " + reject_message)
		print("[ProcManager] " + reject_message)
		_log_proc("llm_model_reject", "reject", verify_ms)
		_set_state(STATE_REJECTED)
		return false
	_log_proc("llm_model_verified", "ok", verify_ms)
	_set_state(STATE_STARTING)
	return _spawn_and_handshake()

func _spawn_and_handshake() -> bool:
	_token = _gen_token()
	var t0 := Time.get_ticks_msec()
	last_handshake = {}
	last_spawn_report = {}
	last_error = ""
	if not FileAccess.file_exists(supervisor_script):
		last_error = "监督进程脚本不存在：%s" % supervisor_script
		_log_proc("llm_spawn", "reject", 0)
		_set_state(STATE_FAILED)
		return false
	var d: Dictionary = OS.execute_with_pipe(python_exe, PackedStringArray(["-u", supervisor_script]), false)
	if d.is_empty() or not d.has("stdio"):
		last_error = "OS.execute_with_pipe 失败（python=%s script=%s）" % [python_exe, supervisor_script]
		push_error("[ProcManager] " + last_error)
		_log_proc("llm_spawn", "reject", 0)
		_set_state(STATE_FAILED)
		return false
	_stdio = d["stdio"]
	supervisor_pid = int(d.get("pid", -1))
	_events.clear()
	_reader_stop = false
	_reader_thread = Thread.new()
	_reader_thread.start(_reader_loop)
	events_log.append("supervisor_pid=%d" % supervisor_pid)
	# 1) 等监督进程就绪
	var ready_ev := _wait_event(["supervisor_ready"], SUPERVISOR_READY_TIMEOUT_MS)
	if ready_ev.is_empty():
		_fail_spawn("监督进程未就绪（超时）", t0)
		return false
	# 2) 发 start（token 仅经管道内存传递）
	var cmd := {
		"cmd": "start", "exe": exe_path, "args": llama_args, "cwd": runtime_dir,
		"pid_file": pid_file_path, "api_key": _token,
	}
	if not _send(cmd):
		_fail_spawn("向监督进程写 start 失败", t0)
		return false
	# 3) 等 handshake（期间处理 orphan_cleanup / spawned / error 事件）
	var deadline := t0 + handshake_timeout_ms
	while Time.get_ticks_msec() < deadline:
		var ev := _next_event(deadline - Time.get_ticks_msec())
		if ev.is_empty():
			break
		_handle_supervisor_event(ev)
		var name := String(ev.get("event", ""))
		if name == "handshake":
			port = int(ev.get("port", -1))
			llama_pid = int(ev.get("pid", -1))
			last_handshake = ev
			last_spawn_ms = Time.get_ticks_msec() - t0
			hb_fail_streak = 0
			_next_hb_ms = Time.get_ticks_msec() + heartbeat_ms
			events_log.append("handshake pid=%d port=%d ms=%d" % [llama_pid, port, last_spawn_ms])
			_set_state(STATE_RUNNING)
			_log_proc("llm_ready", "ok", last_spawn_ms)
			_pending_ready_emit = port
			return true
		if name == "error" or name == "supervisor_exit":
			last_error = String(ev.get("message", "supervisor error"))
			break
	_fail_spawn("handshake 超时或失败：%s" % last_error, t0)
	return false

func _fail_spawn(why: String, t0: int) -> void:
	last_error = why
	push_error("[ProcManager] " + why)
	events_log.append("spawn_failed: %s" % why)
	_log_proc("llm_ready", "timeout", Time.get_ticks_msec() - t0)
	_teardown(0)
	_set_state(STATE_FAILED)

func _send(obj: Dictionary) -> bool:
	if _stdio == null:
		return false
	var ok: Variant = _stdio.store_string(JSON.stringify(obj) + "\n")
	_stdio.flush()
	return ok == null or ok == true or ok is int

func _reader_loop() -> void:
	var acc := PackedByteArray()
	while not _reader_stop:
		var chunk: PackedByteArray = _stdio.get_buffer(8192)
		if chunk.size() > 0:
			acc.append_array(chunk)
			while true:
				var nl := acc.find(10)
				if nl < 0:
					break
				var line_bytes := acc.slice(0, nl)
				acc = acc.slice(nl + 1)
				var line := line_bytes.get_string_from_utf8().strip_edges()
				if line == "":
					continue
				var v: Variant = JSON.parse_string(line)
				if v is Dictionary:
					_events_mutex.lock()
					_events.append(v)
					_events_mutex.unlock()
		else:
			OS.delay_msec(8)

func _peek_event() -> Dictionary:
	_events_mutex.lock()
	var ev: Dictionary = {}
	if _events.size() > 0:
		ev = _events[0]
		_events.remove_at(0)
	_events_mutex.unlock()
	return ev

func _next_event(timeout_ms: int) -> Dictionary:
	var t0 := Time.get_ticks_msec()
	while true:
		var ev := _peek_event()
		if not ev.is_empty():
			return ev
		if Time.get_ticks_msec() - t0 >= timeout_ms:
			return {}
		OS.delay_msec(5)
	return {}

func _wait_event(names: Array, timeout_ms: int) -> Dictionary:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < timeout_ms:
		var ev := _next_event(timeout_ms - (Time.get_ticks_msec() - t0))
		if ev.is_empty():
			return {}
		_handle_supervisor_event(ev)
		if names.has(String(ev.get("event", ""))):
			return ev
		if String(ev.get("event", "")) == "error":
			return {}
	return {}

func _handle_supervisor_event(ev: Dictionary) -> void:
	var name := String(ev.get("event", ""))
	match name:
		"orphan_cleanup":
			last_orphan_report = ev
			events_log.append("orphan_cleanup:%s" % String(ev.get("action", "?")))
		"spawned":
			last_spawn_report = ev
			events_log.append("spawned pid=%s job=%s pidfile=%s priority=%s" % [str(ev.get("pid", -1)), str(ev.get("job_assigned", false)), str(ev.get("pid_file_written", false)), str(ev.get("priority", "-"))])
		"child_exit":
			events_log.append("child_exit pid=%s code=%s" % [str(ev.get("pid", -1)), str(ev.get("code", null))])
		"stopped":
			last_stop_report = ev
			events_log.append("stopped how=%s ms=%s" % [String(ev.get("how", "?")), str(ev.get("ms", -1))])
		"error":
			last_error = String(ev.get("message", ""))
			events_log.append("error: %s" % last_error)
		"handshake":
			last_handshake = ev
		_:
			pass

# ------------------------------------------------------------------ 心跳 / 重拉 / 降级

## 单次 /health 检查（阻塞，带超时）。
func heartbeat_once() -> Dictionary:
	if port <= 0:
		return {"ok": false, "status": -1, "ms": 0, "error": "no_port"}
	var r := http_get("/health", false, health_timeout_ms)
	var ok: bool = bool(r.get("ok", false)) and int(r.get("status", 0)) == 200
	return {"ok": ok, "status": int(r.get("status", -1)), "ms": int(r.get("ms", 0)), "error": String(r.get("error", ""))}

## 心跳一步：成功清零连败；连续失败达 3 次 → 重拉（上限 max_restarts）或降级。返回本次结果。
func heartbeat_step() -> Dictionary:
	if state != STATE_RUNNING and state != STATE_RESTARTING:
		return {"ok": false, "status": -1, "ms": 0, "error": "state_" + state}
	var hb := heartbeat_once()
	if bool(hb["ok"]):
		hb_fail_streak = 0
		hb_ok_total += 1
		_next_hb_ms = Time.get_ticks_msec() + heartbeat_ms
		return hb
	hb_fail_streak += 1
	hb_fail_total += 1
	events_log.append("heartbeat_fail streak=%d err=%s" % [hb_fail_streak, String(hb["error"])])
	_log_proc("llm_heartbeat_fail", "timeout", int(hb["ms"]))
	_next_hb_ms = Time.get_ticks_msec() + heartbeat_ms
	if hb_fail_streak >= 3:
		_on_heartbeat_dead()
	return hb

func _on_heartbeat_dead() -> void:
	events_log.append("heartbeat_dead restarts=%d/%d" % [restarts, max_restarts])
	_log_proc("llm_heartbeat_dead", "timeout", 0)
	if restarts >= max_restarts:
		degrade_reason = "restart_limit_reached：已重拉 %d 次（上限 %d），连续 3 次心跳失败 → 降级停用推理子进程" % [restarts, max_restarts]
		_teardown(0)
		_pending_degrade_emit = degrade_reason
		push_warning("[ProcManager] 降级：" + degrade_reason)
		print("[ProcManager] 降级：" + degrade_reason)
		_log_proc("llm_degraded", "timeout", 0)
		_set_state(STATE_DEGRADED)
		return
	restarts += 1
	_set_state(STATE_RESTARTING)
	var t0 := Time.get_ticks_msec()
	events_log.append("restart#%d begin" % restarts)
	_teardown(grace_ms)  # 僵死子进程：优雅尝试 → 等 grace_ms → 强杀；监督进程退出
	if _spawn_and_handshake():
		hb_fail_streak = 0
		_pending_restart_emit = restarts
		events_log.append("restart#%d ok pid=%d port=%d ms=%d" % [restarts, llama_pid, port, Time.get_ticks_msec() - t0])
		_log_proc("llm_restarted_%d" % restarts, "ok", Time.get_ticks_msec() - t0)
	else:
		degrade_reason = "restart_failed：第 %d 次重拉失败（%s）→ 降级" % [restarts, last_error]
		_pending_degrade_emit = degrade_reason
		push_warning("[ProcManager] 降级：" + degrade_reason)
		print("[ProcManager] 降级：" + degrade_reason)
		_log_proc("llm_degraded", "reject", Time.get_ticks_msec() - t0)
		_teardown(0)
		_set_state(STATE_DEGRADED)

# ------------------------------------------------------------------ 停止 / 清理

## 收尾当前会话（子进程 + 监督进程 + 管道）：发 stop → 等 stopped → 发 exit → 关管道 → 停读线程。
func _teardown(use_grace_ms: int) -> Dictionary:
	var stop_ev: Dictionary = {}
	if _stdio != null:
		_send({"cmd": "stop", "grace_ms": use_grace_ms})
		var deadline := Time.get_ticks_msec() + use_grace_ms + 6000
		while Time.get_ticks_msec() < deadline:
			var ev := _next_event(deadline - Time.get_ticks_msec())
			if ev.is_empty():
				break
			_handle_supervisor_event(ev)
			if String(ev.get("event", "")) == "stopped":
				stop_ev = ev
				break
		_send({"cmd": "exit", "grace_ms": 0})
		_reader_stop = true
		if _reader_thread != null:
			_reader_thread.wait_to_finish()
			_reader_thread = null
		_stdio.close()
		_stdio = null
	elif _reader_thread != null:
		_reader_stop = true
		_reader_thread.wait_to_finish()
		_reader_thread = null
	_token = ""
	port = -1
	llama_pid = -1
	supervisor_pid = -1
	events_log.append("teardown: %s" % JSON.stringify(stop_ev))
	return stop_ev

## 同步停止（生产用默认 grace_ms=3000：优雅 → 等 3 s → 强杀）。
func stop_blocking(p_grace_ms: int = -1) -> Dictionary:
	var use_grace := p_grace_ms if p_grace_ms >= 0 else grace_ms
	if _stdio == null and _reader_thread == null:
		# 已经没有在跑的子进程/监督进程（未启动、已停、已降级、已拒载，或 _exit_tree 已先停过）→ 不重复写 llm_stop 行
		_set_state(STATE_STOPPED)
		return {}
	_set_state(STATE_STOPPING)
	var t0 := Time.get_ticks_msec()
	var stop_ev := _teardown(use_grace)
	last_stop_report = stop_ev
	var took := Time.get_ticks_msec() - t0
	_set_state(STATE_STOPPED)
	_log_proc("llm_stop", "ok" if stop_ev.size() > 0 else "timeout", took)
	return stop_ev

func _exit_tree() -> void:
	if _worker_thread != null:
		_stop_requested = true
		_worker_thread.wait_to_finish()
		_worker_thread = null
	elif _stdio != null or _reader_thread != null:
		stop_blocking(grace_ms)

# ------------------------------------------------------------------ 异步模式（游戏主循环用）

func start_async() -> void:
	if _worker_thread != null and _worker_thread.is_alive():
		return
	_stop_requested = false
	_worker_thread = Thread.new()
	_worker_thread.start(_worker_loop)

func _worker_loop() -> void:
	var ok := start_blocking()
	if not ok:
		return
	while not _stop_requested:
		if state == STATE_RUNNING or state == STATE_RESTARTING:
			if Time.get_ticks_msec() >= _next_hb_ms:
				heartbeat_step()
		OS.delay_msec(40)
	stop_blocking(grace_ms)

## 请求停止并等待工作线程结束（主线程调用；含优雅→强杀的等待）。
func shutdown_async() -> void:
	_stop_requested = true
	if _worker_thread != null:
		_worker_thread.wait_to_finish()
		_worker_thread = null

# ------------------------------------------------------------------ HTTP 小工具（仅进程管理自用：/health 与 token 校验探针）

## 阻塞 GET（带超时）。with_auth=true 时带 Authorization: Bearer <一次性 token>。WP4 的异步推理通路另建，不复用本函数。
func http_get(path: String, with_auth: bool, timeout_ms: int = -1) -> Dictionary:
	var to := timeout_ms if timeout_ms > 0 else health_timeout_ms
	var t0 := Time.get_ticks_msec()
	if port <= 0:
		return {"ok": false, "status": -1, "body": "", "ms": 0, "error": "no_port"}
	var http := HTTPClient.new()
	var err := http.connect_to_host("127.0.0.1", port)
	if err != OK:
		return {"ok": false, "status": -1, "body": "", "ms": Time.get_ticks_msec() - t0, "error": "connect_err_%d" % err}
	while http.get_status() == HTTPClient.STATUS_RESOLVING or http.get_status() == HTTPClient.STATUS_CONNECTING:
		http.poll()
		if Time.get_ticks_msec() - t0 > to:
			http.close()
			return {"ok": false, "status": -1, "body": "", "ms": Time.get_ticks_msec() - t0, "error": "connect_timeout"}
		OS.delay_msec(HTTP_POLL_MS)
	if http.get_status() != HTTPClient.STATUS_CONNECTED:
		var st := http.get_status()
		http.close()
		return {"ok": false, "status": -1, "body": "", "ms": Time.get_ticks_msec() - t0, "error": "not_connected_%d" % st}
	var headers := PackedStringArray()
	if with_auth and _token != "":
		headers.append("Authorization: Bearer " + _token)
	err = http.request(HTTPClient.METHOD_GET, path, headers)
	if err != OK:
		http.close()
		return {"ok": false, "status": -1, "body": "", "ms": Time.get_ticks_msec() - t0, "error": "request_err_%d" % err}
	while http.get_status() == HTTPClient.STATUS_REQUESTING:
		http.poll()
		if Time.get_ticks_msec() - t0 > to:
			http.close()
			return {"ok": false, "status": -1, "body": "", "ms": Time.get_ticks_msec() - t0, "error": "response_timeout"}
		OS.delay_msec(HTTP_POLL_MS)
	if not http.has_response():
		var st2 := http.get_status()
		http.close()
		return {"ok": false, "status": -1, "body": "", "ms": Time.get_ticks_msec() - t0, "error": "no_response_%d" % st2}
	var status: int = http.get_response_code()
	var body_b := PackedByteArray()
	while http.get_status() == HTTPClient.STATUS_BODY:
		http.poll()
		var chunk := http.read_response_body_chunk()
		if chunk.size() == 0:
			OS.delay_msec(HTTP_POLL_MS)
		else:
			body_b.append_array(chunk)
		if Time.get_ticks_msec() - t0 > to:
			break
	http.close()
	var body := body_b.get_string_from_utf8()
	return {"ok": status >= 200 and status < 300, "status": status, "body": body, "ms": Time.get_ticks_msec() - t0, "error": "" if status >= 200 and status < 300 else "http_%d" % status}

# ------------------------------------------------------------------ token 卫生（测试/审计用）

## 返回 token 长度与 SHA256 前 8 位指纹（不回显明文）。
func token_fingerprint() -> Dictionary:
	if _token == "":
		return {"len": 0, "sha256_prefix": ""}
	var c := HashingContext.new()
	c.start(HashingContext.HASH_SHA256)
	c.update(_token.to_utf8_buffer())
	return {"len": _token.length(), "sha256_prefix": c.finish().hex_encode().substr(0, 8)}

## 在给定文件/目录里查找一次性 token 明文（不落盘审计）。返回 {scanned, hits}。
func scan_token_leak(paths: Array) -> Dictionary:
	var hits: Array = []
	var scanned := 0
	if _token == "":
		return {"scanned": 0, "hits": [], "error": "no_token"}
	var files: Array = []
	for p in paths:
		var sp := String(p)
		if DirAccess.dir_exists_absolute(sp):
			_collect_files(sp, files, 0)
		elif FileAccess.file_exists(sp):
			files.append(sp)
	for fp in files:
		scanned += 1
		var txt := FileAccess.get_file_as_string(String(fp))
		if txt.contains(_token):
			hits.append(String(fp))
	return {"scanned": scanned, "hits": hits}

func _collect_files(dir: String, out: Array, depth: int) -> void:
	if depth > 4:
		return
	var da := DirAccess.open(dir)
	if da == null:
		return
	da.list_dir_begin()
	var name := da.get_next()
	while name != "":
		if name != "." and name != "..":
			var full := dir.path_join(name)
			if da.current_is_dir():
				if name != ".godot":
					_collect_files(full, out, depth + 1)
			else:
				out.append(full)
		name = da.get_next()
	da.list_dir_end()