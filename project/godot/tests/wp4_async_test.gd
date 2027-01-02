extends SceneTree
## WP4 返工（D5 复核 FAIL 11/13 定案）异步通路实测：
##  · 真 llama-server（WP3 ProcManager 拉起；-t max(2,核数-2) + BELOW_NORMAL 优先级）
##  · 同一帧连发 --count 条（默认 50）→ 等全部回包（硬上限 600 s，不设固定 240 s 截窗）
##  · 相对基线判据：idle 轮 = burst 前 idle ≥5 s + burst 后 idle ≥5 s 合并为基线；
##    --with-load 轮 = 先测「干净基线」（burner 尚未启动，≥5 s）→ host_loaded 只判这段（>1% 即 FAIL「机器不干净需空闲机」并提前结束）；
##    干净基线合格后才起 burner；burst 判据相对这段干净基线；burner 运行期间另测 >=5 s 的 loaded 对照（evidence.loaded_control），只记录不计分
##  · 主线程归因硬指标不随负载放宽
##  · 每阶段负载快照（qa/tools/load_sampler.py 后台采样：总 CPU%、可用内存、llama-server CPU%、其它 >10% 进程 top5）
##  · 默认同一会话连跑 --rounds=3 轮（默认第 2 轮带 --with-load：2 个 CPU burner 占满 cores-2 个逻辑核），3 轮全 PASS 才算过
## 用法：Godot --headless --path project/godot --script res://tests/wp4_async_test.gd -- --with-llm --evidence=<dir>
##        [--count=50] [--rounds=3] [--load-rounds=2] [--with-load]  （调试：--rounds=1 --load-rounds=0）

const DEFAULT_EVIDENCE_REL := "../qa/gates/S0_WP4_20261222_d5_rework"
const IDLE_WINDOW_MS := 6000          # burst 前 / 后 idle 对照窗（≥5 s）
const BURST_HARD_CAP_MS := 600000     # burst 等全部回包硬上限 600 s
const LONG_EACH_CAP_MS := 60000       # 4 条长输出每条 ≤60 s
const LONG_TOTAL_CAP_MS := 600000     # 4 条长输出总上限 600 s
const WARMUP_TIMEOUT_MS := 60000
const START_TIMEOUT_MS := 120000
const TEST_REQUEST_TIMEOUT_MS := 60000  # 测试显式设 60000（生产默认 30000）
const DRAIN_TARGET_USEC := 5000
const CALLBACK_TARGET_USEC := 5000
const BUSY_TARGET_USEC := 16700
const SUBMIT_TOTAL_TARGET_MS := 50.0
const SUBMIT_SINGLE_TARGET_MS := 2.0

var ev_dir: String = ""
var count := 50
var rounds := 3
var load_rounds: Array = [2]
var load_rounds_explicit := false
var with_load_flag := false

var pass_n: int = 0
var fail_n: int = 0
var fails: Array = []

var _resp_by_id: Dictionary = {}
var _resp_order: Array = []

func check(cond: bool, msg: String) -> void:
	if cond:
		pass_n += 1
		print("  [PASS] %s" % msg)
	else:
		fail_n += 1
		fails.append(msg)
		print("  [FAIL] %s" % msg)

func _initialize() -> void:
	call_deferred("_run")

func _wait(ms: int) -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < ms:
		await process_frame

func _now_epoch_ms() -> float:
	return Time.get_unix_time_from_system() * 1000.0

func _read_lines(path: String) -> Array:
	var out: Array = []
	if not FileAccess.file_exists(path):
		return out
	var txt := FileAccess.get_file_as_string(path)
	for ln in txt.split("\n"):
		if String(ln).strip_edges() != "":
			out.append(String(ln))
	return out

func _on_resp(res: Dictionary) -> void:
	_resp_by_id[int(res.get("id", -1))] = res
	_resp_order.append(int(res.get("id", -1)))

func _project_dir() -> String:
	return ProjectSettings.globalize_path("res://").path_join("..").simplify_path()

func _python_exe() -> String:
	var env_py := OS.get_environment("ASHLAND_PYTHON")
	if env_py != "":
		return env_py
	var mf := _project_dir().path_join("config/runtime_manifest.json")
	if FileAccess.file_exists(mf):
		var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(mf))
		if typeof(v) == TYPE_DICTIONARY and (v as Dictionary).has("supervisor"):
			var sm: Dictionary = (v as Dictionary)["supervisor"]
			if sm.has("python") and FileAccess.file_exists(String(sm["python"])):
				return String(sm["python"])
	return "python"

## 逐帧 await 测量帧间隔；dur_ms>0 按墙钟计时；否则直到 wait_ids 全部回齐或 deadline_ms（墙钟 msec）
func _measure_frames(dur_ms: int, wait_ids: Array, deadline_ms: int) -> Dictionary:
	var res := {"frames": 0, "gaps": [], "max_ms": 0.0, "sum_ms": 0.0, "gt_16_7": 0, "gt_33_3": 0, "ge_100": 0, "ge_500": 0, "wall_ms": 0, "wall_us_at_max": 0}
	var t_start_ms := Time.get_ticks_msec()
	var last_us := Time.get_ticks_usec()
	while true:
		if dur_ms > 0:
			if Time.get_ticks_msec() - t_start_ms >= dur_ms:
				break
		else:
			var all_got := true
			for rid in wait_ids:
				if not _resp_by_id.has(int(rid)):
					all_got = false
					break
			if all_got or Time.get_ticks_msec() > deadline_ms:
				break
		await process_frame
		var now_us := Time.get_ticks_usec()
		var gap := float(now_us - last_us) / 1000.0
		last_us = now_us
		res["frames"] = int(res["frames"]) + 1
		(res["gaps"] as Array).append(gap)
		res["sum_ms"] = float(res["sum_ms"]) + gap
		if gap > float(res["max_ms"]):
			res["max_ms"] = gap
			res["wall_us_at_max"] = Time.get_ticks_msec() - t_start_ms
		if gap > 16.7:
			res["gt_16_7"] = int(res["gt_16_7"]) + 1
		if gap > 33.3:
			res["gt_33_3"] = int(res["gt_33_3"]) + 1
		if gap >= 100.0:
			res["ge_100"] = int(res["ge_100"]) + 1
		if gap >= 500.0:
			res["ge_500"] = int(res["ge_500"]) + 1
	res["wall_ms"] = Time.get_ticks_msec() - t_start_ms
	_finalize_gaps(res)
	return res

func _finalize_gaps(res: Dictionary) -> void:
	var gaps: Array = res.get("gaps", [])
	var sorted_gaps: Array = gaps.duplicate()
	sorted_gaps.sort()
	var n := sorted_gaps.size()
	res["p50_ms"] = float(sorted_gaps[int(floor(n * 0.5))]) if n > 0 else 0.0
	res["p95_ms"] = float(sorted_gaps[mini(n - 1, int(floor(n * 0.95)))]) if n > 0 else 0.0
	res["p99_ms"] = float(sorted_gaps[mini(n - 1, int(floor(n * 0.99)))]) if n > 0 else 0.0
	res["avg_ms"] = float(res.get("sum_ms", 0.0)) / float(maxi(1, n))

## 合并多段帧统计为基线（idle_before + idle_after）
func _merge_frames(parts: Array) -> Dictionary:
	var res := {"frames": 0, "gaps": [], "max_ms": 0.0, "sum_ms": 0.0, "gt_16_7": 0, "gt_33_3": 0, "ge_100": 0, "ge_500": 0, "wall_ms": 0, "wall_us_at_max": 0}
	for p in parts:
		var d: Dictionary = p
		res["frames"] = int(res["frames"]) + int(d.get("frames", 0))
		res["sum_ms"] = float(res["sum_ms"]) + float(d.get("sum_ms", 0.0))
		res["gt_16_7"] = int(res["gt_16_7"]) + int(d.get("gt_16_7", 0))
		res["gt_33_3"] = int(res["gt_33_3"]) + int(d.get("gt_33_3", 0))
		res["ge_100"] = int(res["ge_100"]) + int(d.get("ge_100", 0))
		res["ge_500"] = int(res["ge_500"]) + int(d.get("ge_500", 0))
		res["wall_ms"] = int(res["wall_ms"]) + int(d.get("wall_ms", 0))
		if float(d.get("max_ms", 0.0)) > float(res["max_ms"]):
			res["max_ms"] = float(d["max_ms"])
		for g in d.get("gaps", []):
			(res["gaps"] as Array).append(g)
	_finalize_gaps(res)
	return res

func _strip_gaps(d: Dictionary) -> Dictionary:
	var c := d.duplicate(true)
	c.erase("gaps")
	return c

## 读负载采样文件，按 [t0_ms, t1_ms] 切片汇总
func _load_stats(samples: Array, t0_ms: float, t1_ms: float) -> Dictionary:
	var n := 0
	var cpu_sum := 0.0
	var cpu_max := 0.0
	var avail_min := -1
	var avail_sum := 0.0
	var llama_sum := 0.0
	var llama_max := 0.0
	var llama_procs_max := 0
	var other: Dictionary = {}
	var first_t := -1.0
	var last_t := -1.0
	for s in samples:
		var d: Dictionary = s
		var t := float(d.get("t", 0))
		if t < t0_ms or t > t1_ms:
			continue
		n += 1
		if first_t < 0.0:
			first_t = t
		last_t = t
		var c := float(d.get("total_cpu_pct", 0.0))
		cpu_sum += c
		cpu_max = maxf(cpu_max, c)
		var am := int(d.get("avail_mb", -1))
		if am >= 0:
			if avail_min < 0 or am < avail_min:
				avail_min = am
			avail_sum += float(am)
		var lc := float(d.get("llama_cpu_pct", 0.0))
		llama_sum += lc
		llama_max = maxf(llama_max, lc)
		llama_procs_max = maxi(llama_procs_max, int(d.get("llama_procs", 0)))
		for tp in d.get("top", []):
			var td: Dictionary = tp
			var key := "%s#%d" % [String(td.get("name", "?")), int(td.get("pid", 0))]
			var pv := float(td.get("cpu_pct", 0.0))
			if not other.has(key) or pv > float(other[key]["cpu_pct"]):
				other[key] = {"name": String(td.get("name", "?")), "pid": int(td.get("pid", 0)), "cpu_pct": pv}
	var arr: Array = other.values()
	arr.sort_custom(func(a, b): return float(a["cpu_pct"]) > float(b["cpu_pct"]))
	var top5: Array = []
	for i in mini(5, arr.size()):
		top5.append(arr[i])
	return {
		"samples": n, "window_ms": [t0_ms, t1_ms], "first_t": first_t, "last_t": last_t,
		"total_cpu_pct_avg": (cpu_sum / float(n)) if n > 0 else 0.0, "total_cpu_pct_max": cpu_max,
		"avail_mb_min": avail_min, "avail_mb_avg": (avail_sum / float(n)) if n > 0 else -1.0,
		"llama_cpu_pct_avg": (llama_sum / float(n)) if n > 0 else 0.0, "llama_cpu_pct_max": llama_max,
		"llama_procs_max": llama_procs_max, "other_top5": top5,
	}

func _load_samples(path: String) -> Array:
	var out: Array = []
	for ln in _read_lines(path):
		var v: Variant = JSON.parse_string(String(ln))
		if typeof(v) == TYPE_DICTIONARY:
			out.append(v)
	return out

func _parse_rounds(s: String) -> Array:
	var out: Array = []
	for p in s.split(",", false):
		var t := String(p).strip_edges()
		if t != "" and int(t) > 0:
			out.append(int(t))
	return out

func _write_round_files(r: int, evidence: Dictionary, req_rows: Array, valid_rows: Array, new_rows: Array) -> void:
	var f_ev := FileAccess.open(ev_dir.path_join("wp4_async_evidence_run%d.json" % r), FileAccess.WRITE)
	if f_ev != null:
		f_ev.store_string(JSON.stringify(evidence, "  ", false))
		f_ev.close()
	var f_req := FileAccess.open(ev_dir.path_join("wp4_async_requests_run%d.jsonl" % r), FileAccess.WRITE)
	if f_req != null:
		for x in req_rows:
			f_req.store_line(JSON.stringify(x, "", false))
		f_req.close()
	var f_val := FileAccess.open(ev_dir.path_join("wp4_async_real_valid_run%d.jsonl" % r), FileAccess.WRITE)
	if f_val != null:
		for x in valid_rows:
			f_val.store_line(JSON.stringify(x, "", false))
		f_val.close()
	var f_log := FileAccess.open(ev_dir.path_join("wp4_async_log_rows_run%d.jsonl" % r), FileAccess.WRITE)
	if f_log != null:
		for ln in new_rows:
			f_log.store_line(String(ln))
		f_log.close()

# =================================================================== 单轮

func _run_round(r: int, loaded: bool) -> Dictionary:
	print("")
	print("==================== ROUND %d / %d（with_load=%s）====================" % [r, rounds, str(loaded)])
	var py := _python_exe()
	var sampler_path := _project_dir().path_join("qa/tools/load_sampler.py")
	var burner_path := _project_dir().path_join("qa/tools/cpu_burner.py")
	var sampler_out := ev_dir.path_join("load_sampler_run%d.jsonl" % r)
	if FileAccess.file_exists(sampler_out):
		DirAccess.remove_absolute(sampler_out)
	var sentinel := ev_dir.path_join("_burner_sentinel_run%d.txt" % r)
	var cores := OS.get_processor_count()
	var round_cfg := {
		"request_timeout_ms": TEST_REQUEST_TIMEOUT_MS,
		"count": count, "drain_k": InferenceClient.MAX_DRAIN_PER_FRAME,
		"burst_hard_cap_ms": BURST_HARD_CAP_MS, "idle_window_ms": IDLE_WINDOW_MS,
		"long_each_cap_ms": LONG_EACH_CAP_MS, "long_total_cap_ms": LONG_TOTAL_CAP_MS,
	}
	var load_info := {"with_load": loaded, "cpu_count": cores, "burners": 0, "workers_each": 0, "sentinel": sentinel, "burner_pid": -1, "sampler_pid": -1}
	var r_pass0 := pass_n
	var r_fail0 := fail_n
	var r_fails_start := fails.size()

	# ---- 负载：先只起采样器；burner 推迟到「干净基线」测完且合格之后再起（2026-12-22 host_loaded 判据小修：
	#      旧写法 burner 先起 → idle 基线天生被 burner 污染 → host_loaded 恒 true → --with-load 轮天生易挂）
	var spid := OS.create_process(py, PackedStringArray(["-u", sampler_path, "--out", sampler_out, "--interval", "0.5", "--max-seconds", "2400"]))
	load_info["sampler_pid"] = spid
	await _wait(700)
	var samples_now := _load_samples(sampler_out).size()
	if loaded:
		print("  负载采样器 pid=%d（已采 %d 条）；burner 尚未启动（待干净基线合格后再起）" % [spid, samples_now])
	else:
		print("  负载采样器 pid=%d（已采 %d 条）" % [spid, samples_now])

	# ---- 实例化主场景
	var t_round0_ms := _now_epoch_ms()
	var scene: PackedScene = load("res://scenes/main.tscn")
	var main := scene.instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	# WP5：宏执行器上线后，D5 异步测试需隔离执行器（本测试只验网关/异步通路：pending 只入不出、execute_count 恒 0）
	var mr_node: Node = main.get_node_or_null("MacroRunner")
	if mr_node != null and mr_node.has_method("set_enabled"):
		mr_node.call("set_enabled", false)
	var pm: ProcManager = main.get_node_or_null("ProcManager") as ProcManager
	var gw: ModelGateway = main.get_node_or_null("ModelGateway") as ModelGateway
	if pm == null or gw == null or gw.inference == null:
		check(false, "main.tscn 缺 ProcManager / ModelGateway / InferenceClient")
		var ev_fail := {"wp": "S0_WP4", "gate": "D5_rework", "round": r, "with_load": loaded, "run_at": FrameworkLogWriter.now_iso8601(), "verdict": {"pass": pass_n - r_pass0, "fail": fail_n - r_fail0, "fails": fails.slice(r_fails_start)}}
		_write_round_files(r, ev_fail, [], [], [])
		return ev_fail
	gw.inference.request_timeout_ms = TEST_REQUEST_TIMEOUT_MS
	gw.request_timeout_ms = TEST_REQUEST_TIMEOUT_MS
	load_info["request_timeout_ms_applied"] = gw.inference.request_timeout_ms
	var applied_cb: bool = gw.inference.response_received.is_connected(_on_resp)
	if applied_cb:
		gw.inference.response_received.disconnect(_on_resp)
	gw.inference.response_received.connect(_on_resp)
	var lw: FrameworkLogWriter = main.log_writer

	var t_start := Time.get_ticks_msec()
	var deadline := t_start + START_TIMEOUT_MS
	while pm.state != ProcManager.STATE_RUNNING and pm.state != ProcManager.STATE_REJECTED and pm.state != ProcManager.STATE_FAILED and Time.get_ticks_msec() < deadline:
		await _wait(100)
	if pm.state != ProcManager.STATE_RUNNING:
		check(false, "llama-server 就绪（state=%s reject=%s err=%s）" % [pm.state, pm.reject_message, pm.last_error])
		root.remove_child(main)
		main.free()
		_cleanup_load(loaded, sentinel, int(load_info["burner_pid"]), spid)
		var ev_fail2 := {"wp": "S0_WP4", "gate": "D5_rework", "round": r, "with_load": loaded, "run_at": FrameworkLogWriter.now_iso8601(), "load": load_info, "verdict": {"pass": pass_n - r_pass0, "fail": fail_n - r_fail0, "fails": fails.slice(r_fails_start)}}
		_write_round_files(r, ev_fail2, [], [], [])
		return ev_fail2
	var t_ready := Time.get_ticks_msec()
	var prio_ev: Dictionary = pm.last_spawn_report.get("priority", {}) if typeof(pm.last_spawn_report.get("priority", null)) == TYPE_DICTIONARY else {}
	var llm_info := {
		"pid": pm.llama_pid, "port": pm.port, "supervisor_pid": pm.supervisor_pid, "startup_ms": t_ready - t_start,
		"token_len": pm.bearer_token().length(), "token_sha256_prefix": pm.token_fingerprint().get("sha256_prefix", ""),
		"threads_used": pm.threads_used, "llama_args": pm.llama_args.duplicate(), "priority_event": prio_ev,
	}
	print("  LLM READY pid=%d port=%d supervisor=%d startup_ms=%d token_len=%d threads=%d priority=%s" % [pm.llama_pid, pm.port, pm.supervisor_pid, t_ready - t_start, pm.bearer_token().length(), pm.threads_used, String(prio_ev.get("after_name", "?"))])
	check(pm.port > 0 and pm.bearer_token() != "", "llama-server 就绪（port=%d，token 仅内存 len=%d，startup=%d ms）" % [pm.port, pm.bearer_token().length(), t_ready - t_start])
	check(gw.gate != null and gw.gate.load_errors.is_empty(), "网关校验表已加载；InferenceClient 工作线程在跑=%s" % str(gw.inference.is_running()))
	var exp_threads := maxi(2, cores - 2)
	check(pm.threads_used == exp_threads and pm.llama_args.has("-t") and pm.llama_args.has(str(exp_threads)), "进程侧限线程：-t %d（max(2, %d-2)）已入 argv" % [exp_threads, cores])
	check(bool(prio_ev.get("ok", false)) and String(prio_ev.get("after_name", "")) == "below_normal", "进程侧降优先级：supervisor 回读 llama-server = %s（before=%s）" % [String(prio_ev.get("after_name", "?")), String(prio_ev.get("before_name", "?"))])
	check(gw.inference.request_timeout_ms == TEST_REQUEST_TIMEOUT_MS, "测试显式 request_timeout_ms = %d（生产默认 %d）" % [gw.inference.request_timeout_ms, InferenceClient.DEFAULT_TIMEOUT_MS])

	var log_path := lw.current_path
	var log_before := _read_lines(log_path).size()
	var base_stats := gw.stats_snapshot()
	var inf_base: Dictionary = gw.inference.stats.duplicate(true)

	# ---------- 对照窗口 1：idle 轮 = burst 前 idle ≥5 s；--with-load 轮 = 干净基线（此时 burner 尚未启动，≥5 s）
	await _wait(300)
	var t_idle1_0 := _now_epoch_ms()
	var idle_before := await _measure_frames(IDLE_WINDOW_MS, [], 0)
	var t_idle1_1 := _now_epoch_ms()
	var idle1_frames := int(idle_before["frames"])
	var idle1_rate := float(idle_before["gt_16_7"]) / float(maxi(1, idle1_frames))
	if loaded:
		print("  clean baseline（--with-load：burner 未启，干净基线 ≥%d ms）：frames=%d avg=%.3f p99=%.3f max=%.3f ms  >16.7ms=%d (%.4f%%)  >=100ms=%d  >=500ms=%d" % [IDLE_WINDOW_MS, idle1_frames, float(idle_before["avg_ms"]), float(idle_before["p99_ms"]), float(idle_before["max_ms"]), int(idle_before["gt_16_7"]), idle1_rate * 100.0, int(idle_before["ge_100"]), int(idle_before["ge_500"])])
	else:
		print("  idle_before：frames=%d avg=%.3f p99=%.3f max=%.3f ms  >16.7ms=%d  >=100ms=%d  >=500ms=%d" % [idle1_frames, float(idle_before["avg_ms"]), float(idle_before["p99_ms"]), float(idle_before["max_ms"]), int(idle_before["gt_16_7"]), int(idle_before["ge_100"]), int(idle_before["ge_500"])])
	# host_loaded：--with-load 轮只判这段干净基线（>1% → FAIL「机器不干净需空闲机」）；idle 轮维持原口径（before+after 合并后判）
	var host_loaded := loaded and idle1_rate > 0.01
	if host_loaded:
		check(false, "idle 基线干净（--with-load 轮＝burner 未启的干净基线 ≥5 s）：>16.7ms 帧率 %.4f%% ≤ 1%%（host_loaded=%s；>1%% 判 FAIL 需空闲机）" % [idle1_rate * 100.0, str(host_loaded)])
		print("  --with-load：干净基线不合格 → 机器不干净需空闲机；不启动 burner、不提交 burst，本轮提前结束（不计产品判据）")
		var samples_early := _load_samples(sampler_out)
		var t_early1 := _now_epoch_ms()
		var early_ls := {"clean_baseline": _load_stats(samples_early, t_idle1_0, t_idle1_1), "whole_round": _load_stats(samples_early, t_round0_ms, t_early1)}
		var evidence_early := {
			"wp": "S0_WP4", "gate": "D5_rework", "round": r, "rounds": rounds, "with_load": loaded, "run_at": FrameworkLogWriter.now_iso8601(),
			"host": {"cpu_count": cores, "os": OS.get_name(), "processor": OS.get_processor_name()},
			"config": round_cfg, "load": load_info, "llm": llm_info,
			"phases_ms": {"t_round0": t_round0_ms, "clean_baseline": [t_idle1_0, t_idle1_1], "t_round1": t_early1},
			"frame_metrics_clean_baseline": _strip_gaps(idle_before),
			"frame_metrics_idle_baseline": _strip_gaps(idle_before),
			"loaded_control": {"measured": false, "scored": false, "reason": "host_loaded：干净基线不合格，提前结束，未起 burner"},
			"load_snapshots": early_ls,
			"criteria": {
				"host_loaded": true, "idle_baseline_source": "clean_baseline(burner 未启)",
				"clean_baseline_frames": idle1_frames, "clean_baseline_gt_16_7": int(idle_before["gt_16_7"]), "clean_baseline_gt_16_7_ratio": idle1_rate,
				"clean_baseline_max_ms": float(idle_before["max_ms"]), "clean_baseline_ge_100": int(idle_before["ge_100"]), "clean_baseline_ge_500": int(idle_before["ge_500"]),
				"terminated_early": "host_loaded：机器不干净需空闲机（>16.7ms 帧率 >1%）",
			},
			"verdict": {"pass": pass_n - r_pass0, "fail": fail_n - r_fail0, "fails": fails.slice(r_fails_start)},
		}
		root.remove_child(main)
		main.free()
		_cleanup_load(false, sentinel, -1, spid)
		_write_round_files(r, evidence_early, [], [], [])
		print("== ROUND %d: FAIL（PASS %d / FAIL %d）with_load=%s terminated_early=host_loaded ==" % [r, pass_n - r_pass0, fail_n - r_fail0, str(loaded)])
		return evidence_early

	# ---- --with-load：干净基线合格后才起 burner（2 个 CPU burner，各 max(1,(核数-2)/2) 个空转 worker，BELOW_NORMAL）
	if loaded:
		var workers_each := maxi(1, int((cores - 2) / 2))
		var sf := FileAccess.open(sentinel, FileAccess.WRITE)
		if sf != null:
			sf.store_string("1")
			sf.close()
		var bpid := OS.create_process(py, PackedStringArray(["-u", burner_path, "--sentinel", sentinel, "--workers", str(workers_each), "--max-seconds", "2400"]))
		load_info["burners"] = 2
		load_info["workers_each"] = workers_each
		load_info["burner_pid"] = bpid
		load_info["burner_priority"] = "below_normal"
		print("  --with-load：干净基线合格 → 起 2 个 CPU burner，各 %d 个空转 worker（共占 %d / %d 逻辑核；BELOW_NORMAL，模拟后台服务不与前台抢量子），pid=%d" % [workers_each, workers_each * 2, cores, bpid])
		await _wait(1200)

	# ---------- 预热 1 条
	var tw0 := _now_epoch_ms()
	var warm_id := gw.submit_text("跟我走。", {"phase": "warmup", "kind": "prompt"}, {"max_tokens": 16, "temperature": 0.2})
	var w_deadline := Time.get_ticks_msec() + WARMUP_TIMEOUT_MS
	while not _resp_by_id.has(warm_id) and Time.get_ticks_msec() < w_deadline:
		await process_frame
	var tw1 := _now_epoch_ms()
	if not _resp_by_id.has(warm_id):
		check(false, "预热请求返回（%d ms 内无响应）" % WARMUP_TIMEOUT_MS)
		root.remove_child(main)
		main.free()
		_cleanup_load(loaded, sentinel, int(load_info["burner_pid"]), spid)
		var ev_fail3 := {"wp": "S0_WP4", "gate": "D5_rework", "round": r, "with_load": loaded, "run_at": FrameworkLogWriter.now_iso8601(), "llm": llm_info, "load": load_info, "verdict": {"pass": pass_n - r_pass0, "fail": fail_n - r_fail0, "fails": fails.slice(r_fails_start)}}
		_write_round_files(r, ev_fail3, [], [], [])
		return ev_fail3
	var warm: Dictionary = _resp_by_id[warm_id]
	var warmup_info := {"ok": bool(warm.get("ok", false)), "status": int(warm.get("status", -1)), "tok_in": int(warm.get("tok_in", 0)), "tok_out": int(warm.get("tok_out", 0)), "lat_ms": int(warm.get("lat_ms", 0)), "raw": String(warm.get("raw", "")).substr(0, 400)}
	print("  warmup: ok=%s status=%d tok_in=%d tok_out=%d lat_ms=%d err=%s" % [str(warmup_info["ok"]), int(warmup_info["status"]), int(warmup_info["tok_in"]), int(warmup_info["tok_out"]), int(warmup_info["lat_ms"]), String(warm.get("error", ""))])
	check(bool(warmup_info["ok"]) and int(warmup_info["tok_in"]) > 0 and int(warmup_info["tok_out"]) > 0 and int(warmup_info["lat_ms"]) > 0, "预热请求 HTTP 200 且 tok_in/tok_out/lat_ms 非 0（tok_in=%d tok_out=%d lat=%d ms）" % [int(warmup_info["tok_in"]), int(warmup_info["tok_out"]), int(warmup_info["lat_ms"])])

	# ---------- 同帧连发 count 条
	var prompts: Array = [
		"跟我走。", "去把东边那棵树砍了。", "回营地待着。", "野狗来了，迎战！", "你在这儿待命。",
		"把地上的木材捡起来。", "先捡石头。", "过来吃点浆果。", "跟我走，别跑远。", "去采点草。",
		"天快黑了，回营。", "去看看那块石头。", "砍树，快。", "守住营地。", "停一下。",
	]
	print("-- 同帧连发 %d 条（submit 全部在主线程同一帧内完成；等全部回包，硬上限 %d s）" % [count, int(BURST_HARD_CAP_MS / 1000)])
	_resp_by_id.clear()
	_resp_order.clear()
	var ids: Array = []
	var submit_ms_each: Array = []
	var cb_max_before: int = gw.main_thread_callback_usec_max
	var drain_max_before: int = int(gw.inference.stats.get("drain_usec_max", 0))
	var gproc_max_before: int = gw.process_usec_max
	var t_sub0 := Time.get_ticks_usec()
	for i in count:
		var ts0 := Time.get_ticks_usec()
		var rid := gw.submit_text(String(prompts[i % prompts.size()]), {"phase": "burst", "idx": i, "kind": "prompt"}, {"max_tokens": 16, "temperature": 0.2})
		ids.append(rid)
		submit_ms_each.append(float(Time.get_ticks_usec() - ts0) / 1000.0)
	var t_sub1 := Time.get_ticks_usec()
	var submit_total_ms := float(t_sub1 - t_sub0) / 1000.0
	var max_submit_ms := 0.0
	for v in submit_ms_each:
		if float(v) > max_submit_ms:
			max_submit_ms = float(v)
	print("  submit %d 条总耗时 %.3f ms（单条最大 %.3f ms），入队即返回" % [count, submit_total_ms, max_submit_ms])
	var t_burst0_ms := _now_epoch_ms()
	var burst_win := await _measure_frames(0, ids, Time.get_ticks_msec() + BURST_HARD_CAP_MS)
	var t_burst1_ms := _now_epoch_ms()
	var burst_ms := Time.get_ticks_msec() - int(t_sub1 / 1000)
	var frames := int(burst_win["frames"])
	var max_gap := float(burst_win["max_ms"])
	var gt_16_7 := int(burst_win["gt_16_7"])
	print("  帧统计 burst：frames=%d avg=%.3f p50=%.3f p95=%.3f p99=%.3f max=%.3f ms  >16.7ms=%d  >33.3ms=%d  >=100ms=%d  >=500ms=%d  (burst 墙钟 %d ms)" % [frames, float(burst_win["avg_ms"]), float(burst_win["p50_ms"]), float(burst_win["p95_ms"]), float(burst_win["p99_ms"]), max_gap, gt_16_7, int(burst_win["gt_33_3"]), int(burst_win["ge_100"]), int(burst_win["ge_500"]), burst_ms])

	# ---------- 对照窗口 2：idle 轮 = burst 后 idle ≥5 s（计分）；--with-load 轮 = burner 运行期间的 loaded 对照 ≥5 s（只记录不计分）
	var t_idle2_0 := 0.0
	var t_idle2_1 := 0.0
	var idle_after: Dictionary = {}
	var loaded_control: Dictionary = {}
	if loaded:
		t_idle2_0 = _now_epoch_ms()
		loaded_control = await _measure_frames(IDLE_WINDOW_MS, [], 0)
		t_idle2_1 = _now_epoch_ms()
		var lc_frames := int(loaded_control["frames"])
		var lc_rate := float(loaded_control["gt_16_7"]) / float(maxi(1, lc_frames))
		print("  loaded_control（burner 运行中 ≥%d ms，只记录不计分）：frames=%d avg=%.3f p99=%.3f max=%.3f ms  >16.7ms=%d (%.4f%%)  >=100ms=%d  >=500ms=%d" % [IDLE_WINDOW_MS, lc_frames, float(loaded_control["avg_ms"]), float(loaded_control["p99_ms"]), float(loaded_control["max_ms"]), int(loaded_control["gt_16_7"]), lc_rate * 100.0, int(loaded_control["ge_100"]), int(loaded_control["ge_500"])])
	else:
		t_idle2_0 = _now_epoch_ms()
		idle_after = await _measure_frames(IDLE_WINDOW_MS, [], 0)
		t_idle2_1 = _now_epoch_ms()
		print("  idle_after ：frames=%d avg=%.3f p99=%.3f max=%.3f ms  >16.7ms=%d  >=100ms=%d  >=500ms=%d" % [int(idle_after["frames"]), float(idle_after["avg_ms"]), float(idle_after["p99_ms"]), float(idle_after["max_ms"]), int(idle_after["gt_16_7"]), int(idle_after["ge_100"]), int(idle_after["ge_500"])])
	# idle 基线：--with-load 轮 = 干净基线（burner 未启那段）；idle 轮 = before+after 合并（原口径不变）
	var idle_base: Dictionary = idle_before.duplicate(true) if loaded else _merge_frames([idle_before, idle_after])
	var idle_frames := int(idle_base["frames"])
	var idle_gt_16_7 := int(idle_base["gt_16_7"])
	var idle_gt_rate := float(idle_gt_16_7) / float(maxi(1, idle_frames))
	var burst_gt_rate := float(gt_16_7) / float(maxi(1, frames))
	if loaded:
		print("  idle 基线（--with-load：干净基线 burner 未启）：frames=%d avg=%.3f p99=%.3f max=%.3f ms  >16.7ms=%d (%.4f%%)  >=100ms=%d  >=500ms=%d" % [idle_frames, float(idle_base["avg_ms"]), float(idle_base["p99_ms"]), float(idle_base["max_ms"]), idle_gt_16_7, idle_gt_rate * 100.0, int(idle_base["ge_100"]), int(idle_base["ge_500"])])
	else:
		print("  idle 基线（before+after 合并）：frames=%d avg=%.3f p99=%.3f max=%.3f ms  >16.7ms=%d (%.4f%%)  >=100ms=%d  >=500ms=%d" % [idle_frames, float(idle_base["avg_ms"]), float(idle_base["p99_ms"]), float(idle_base["max_ms"]), idle_gt_16_7, idle_gt_rate * 100.0, int(idle_base["ge_100"]), int(idle_base["ge_500"])])

	# ---------- 汇总 burst 各条
	var got_n := 0
	var ok_n := 0
	var tok_in_ok := 0
	var tok_out_ok := 0
	var lat_ok := 0
	var actual_cap_ok := 0
	var est_cap_ok := 0
	var req_rows: Array = []
	var actual_tok_max := 0
	var est_tok_max := 0
	var tok_in_sum := 0
	var tok_out_sum := 0
	var lat_sum := 0
	var lat_max := 0
	var lat_min := 999999999
	var err_counts: Dictionary = {}
	for rid in ids:
		if not _resp_by_id.has(int(rid)):
			req_rows.append({"id": int(rid), "received": false})
			continue
		got_n += 1
		var resp: Dictionary = _resp_by_id[int(rid)]
		var meta: Dictionary = resp.get("meta", {}) if typeof(resp.get("meta", null)) == TYPE_DICTIONARY else {}
		var ti := int(resp.get("tok_in", 0))
		var to := int(resp.get("tok_out", 0))
		var lm := int(resp.get("lat_ms", 0))
		var est := int(meta.get("est_input_tokens", 0))
		var ok := bool(resp.get("ok", false))
		if ok:
			ok_n += 1
		else:
			var ek := "%d:%s" % [int(resp.get("status", -1)), String(resp.get("error", ""))]
			err_counts[ek] = int(err_counts.get(ek, 0)) + 1
		if ti > 0:
			tok_in_ok += 1
		if to > 0:
			tok_out_ok += 1
		if lm > 0:
			lat_ok += 1
		if ti <= TokenBudget.input_hard_cap():
			actual_cap_ok += 1
		if est <= TokenBudget.input_hard_cap() and est > 0:
			est_cap_ok += 1
		actual_tok_max = maxi(actual_tok_max, ti)
		est_tok_max = maxi(est_tok_max, est)
		tok_in_sum += ti
		tok_out_sum += to
		lat_sum += lm
		lat_max = maxi(lat_max, lm)
		lat_min = mini(lat_min, lm)
		req_rows.append({
			"idx": int(meta.get("idx", -1)), "id": int(rid), "received": true, "ok": ok, "status": int(resp.get("status", -1)),
			"tok_in": ti, "tok_out": to, "lat_ms": lm, "est_input_tokens": est, "input_truncated": bool(meta.get("input_truncated", false)),
			"error": String(resp.get("error", "")), "raw_excerpt": String(resp.get("raw", "")).substr(0, 160), "timings": resp.get("timings", {}),
		})
	if got_n == 0:
		lat_min = 0

	# ---------- 主线程归因（硬指标）
	var cb_max_all: int = gw.main_thread_callback_usec_max
	var drain_max_all: int = int(gw.inference.stats.get("drain_usec_max", 0))
	var gproc_max_all: int = gw.process_usec_max
	var busy_max_us: int = maxi(drain_max_all, gproc_max_all)
	var burst_cb_max_us: int = cb_max_all if cb_max_all > cb_max_before else cb_max_before
	var burst_drain_max_us: int = drain_max_all if drain_max_all > drain_max_before else drain_max_before
	print("  主线程占用：网关回调单次最大 %.3f ms / 结果排空单次最大 %.3f ms / 网关 _process 最大 %.3f ms / busy 单帧最大 %.3f ms（排空批次数 %d，限流顺延条次 %d，积压峰值 %d）" % [float(burst_cb_max_us) / 1000.0, float(burst_drain_max_us) / 1000.0, float(gproc_max_all) / 1000.0, float(busy_max_us) / 1000.0, int(gw.inference.stats.get("drain_batches", 0)), int(gw.inference.stats.get("drain_deferred_total", 0)), int(gw.inference.stats.get("backlog_peak", 0))])

	# ---------- 判据（相对基线 + 硬指标）
	# host_loaded：--with-load 轮已在干净基线处判定（不合格已提前结束，走到这里必为 false）；idle 轮维持原口径（before+after 合并基线 >1%）
	if not loaded:
		host_loaded = idle_gt_rate > 0.01
	check(got_n == count, "burst 响应全部回到主线程：%d / %d（burst 墙钟 %d ms）" % [got_n, count, burst_ms])
	check(ok_n == count, "burst HTTP 200：%d / %d（错误分布 %s）" % [ok_n, count, str(err_counts)])
	check(tok_in_ok == count and tok_out_ok == count and lat_ok == count, "burst tok_in / tok_out / lat_ms 全部非 0：tok_in %d/%d, tok_out %d/%d, lat %d/%d（Σtok_in=%d Σtok_out=%d lat min/avg/max=%d/%.1f/%d ms）" % [tok_in_ok, count, tok_out_ok, count, lat_ok, count, tok_in_sum, tok_out_sum, lat_min, float(lat_sum) / float(maxi(1, got_n)), lat_max])
	check(actual_cap_ok == count and actual_tok_max <= TokenBudget.input_hard_cap(), "服务端实测 prompt_tokens ≤ %d：%d/%d（实测最大 %d）" % [TokenBudget.input_hard_cap(), actual_cap_ok, count, actual_tok_max])
	check(est_cap_ok == count, "客户端保守估算 est_input_tokens ≤ %d：%d/%d（估算最大 %d）" % [TokenBudget.input_hard_cap(), est_cap_ok, count, est_tok_max])
	check(not host_loaded, "idle 基线干净（%s）：>16.7ms 帧率 %.4f%% ≤ 1%%（host_loaded=%s；>1%% 判 FAIL 需空闲机）" % ["--with-load 轮＝burner 未启的干净基线 ≥5 s" if loaded else "idle 轮＝before+after 合并", idle_gt_rate * 100.0, str(host_loaded)])
	check(burst_gt_rate <= idle_gt_rate + 0.01, "相对基线·长帧率：burst >16.7ms %d/%d = %.4f%% ≤ idle 基线 %.4f%% + 1.0pp" % [gt_16_7, frames, burst_gt_rate * 100.0, idle_gt_rate * 100.0])
	check(int(burst_win["ge_100"]) <= int(idle_base["ge_100"]) + 2, "相对基线·≥100ms 长帧：burst %d ≤ idle 基线 %d + 2（burst >=500ms %d）" % [int(burst_win["ge_100"]), int(idle_base["ge_100"]), int(burst_win["ge_500"])])
	var max_gap_limit := maxf(3.0 * float(idle_base["max_ms"]), 100.0)
	check(max_gap <= max_gap_limit, "相对基线·最大帧间隔：burst %.3f ms ≤ max(3 × idle %.3f ms, 100 ms) = %.3f ms" % [max_gap, float(idle_base["max_ms"]), max_gap_limit])
	check(burst_cb_max_us <= CALLBACK_TARGET_USEC, "主线程归因·网关回调单次最大 %.3f ms ≤ 5 ms" % (float(burst_cb_max_us) / 1000.0))
	check(burst_drain_max_us <= DRAIN_TARGET_USEC, "主线程归因·排空单次最大 %.3f ms ≤ 5 ms（K=%d 限流）" % [float(burst_drain_max_us) / 1000.0, InferenceClient.MAX_DRAIN_PER_FRAME])
	check(busy_max_us <= BUSY_TARGET_USEC, "主线程归因·单帧 busy 最大 %.3f ms ≤ 16.7 ms（drain+回调+validate+网关 _process）" % (float(busy_max_us) / 1000.0))
	check(submit_total_ms <= SUBMIT_TOTAL_TARGET_MS, "同帧 submit %d 条总耗时 %.3f ms ≤ %.1f ms" % [count, submit_total_ms, SUBMIT_TOTAL_TARGET_MS])
	check(max_submit_ms <= SUBMIT_SINGLE_TARGET_MS, "同帧 submit 单条最大 %.3f ms ≤ %.1f ms" % [max_submit_ms, SUBMIT_SINGLE_TARGET_MS])
	check(gw.execute_count == 0, "execute_count = %d（WP4 无执行器；真模型输出只进待执行队列）" % gw.execute_count)
	var after_burst := gw.stats_snapshot()
	var rej_burst := int(after_burst["rejected"]) - int(base_stats["rejected"])
	var acc_burst := int(after_burst["accepted"]) - int(base_stats["accepted"])
	var to_burst := int(after_burst["timeout"]) - int(base_stats["timeout"])
	check(acc_burst + rej_burst + to_burst == count + 1, "burst（16 token 截断）全部过网关：accepted %d + rejected %d + timeout %d = %d（含预热 1）" % [acc_burst, rej_burst, to_burst, acc_burst + rej_burst + to_burst])
	check(int(after_burst["pending"]) - int(base_stats["pending"]) == acc_burst, "待执行队列增量 %d = accepted %d" % [int(after_burst["pending"]) - int(base_stats["pending"]), acc_burst])
	check(rej_burst + to_burst == int(after_burst["fallback_hook"]) - int(base_stats["fallback_hook"]), "兜底 hook 次数 %d = rejected %d + timeout %d" % [int(after_burst["fallback_hook"]) - int(base_stats["fallback_hook"]), rej_burst, to_burst])
	check(int(after_burst["model_call_rows"]) - int(base_stats["model_call_rows"]) == count + 1, "framework_log evt=model_call 行增量 = %d（%d 连发 + 1 预热）" % [int(after_burst["model_call_rows"]) - int(base_stats["model_call_rows"]), count])
	var inf_after_burst: Dictionary = gw.inference.stats.duplicate(true)
	check(int(inf_after_burst.get("submitted", 0)) - int(inf_base.get("submitted", 0)) == count + 1 and int(inf_after_burst.get("ok", 0)) - int(inf_base.get("ok", 0)) == count + 1, "InferenceClient：submitted +%d / ok +%d；队列峰值 %d" % [int(inf_after_burst.get("submitted", 0)) - int(inf_base.get("submitted", 0)), int(inf_after_burst.get("ok", 0)) - int(inf_base.get("ok", 0)), int(inf_after_burst.get("queue_peak", 0))])

	# ---------- 真模型长输出 4 条（max_tokens=110；每条 ≤60 s、总 ≤600 s）
	print("-- 真模型长输出 4 条（max_tokens=110；每条 ≤%d s、总 ≤%d s）" % [int(LONG_EACH_CAP_MS / 1000), int(LONG_TOTAL_CAP_MS / 1000)])
	_resp_by_id.clear()
	_resp_order.clear()
	var valid_prompts := ["跟我走。", "把东边那棵树砍了。", "野狗来了，迎战！", "天快黑了，回营地。"]
	var v_ids: Array = []
	var before_valid := gw.stats_snapshot()
	var t_long0_ms := _now_epoch_ms()
	var long_deadline := Time.get_ticks_msec() + LONG_TOTAL_CAP_MS
	for i in valid_prompts.size():
		v_ids.append(gw.submit_text(String(valid_prompts[i]), {"phase": "real_valid", "idx": i, "kind": "prompt"}, {"max_tokens": 110, "temperature": 0.1}))
	var t_long_sub_ms := _now_epoch_ms()
	while Time.get_ticks_msec() < long_deadline:
		var all_v := true
		for rid in v_ids:
			if not _resp_by_id.has(int(rid)):
				all_v = false
				break
		if all_v:
			break
		await process_frame
	var t_long1_ms := _now_epoch_ms()
	var long_wall_ms := int(t_long1_ms - t_long0_ms)
	var after_valid := gw.stats_snapshot()
	var valid_ok_resp := 0
	var valid_tok_ok := 0
	var valid_each_under_cap := 0
	var valid_rows: Array = []
	var valid_lat_max := 0
	for rid in v_ids:
		if not _resp_by_id.has(int(rid)):
			valid_rows.append({"id": int(rid), "received": false})
			continue
		var vr: Dictionary = _resp_by_id[int(rid)]
		var vlat := int(vr.get("lat_ms", 0))
		valid_lat_max = maxi(valid_lat_max, vlat)
		if bool(vr.get("ok", false)):
			valid_ok_resp += 1
		if int(vr.get("tok_in", 0)) > 0 and int(vr.get("tok_out", 0)) > 0 and vlat > 0 and int(vr.get("tok_in", 0)) <= TokenBudget.input_hard_cap():
			valid_tok_ok += 1
		if vlat > 0 and vlat <= LONG_EACH_CAP_MS:
			valid_each_under_cap += 1
		valid_rows.append({"id": int(rid), "ok": bool(vr.get("ok", false)), "status": int(vr.get("status", -1)), "tok_in": int(vr.get("tok_in", 0)), "tok_out": int(vr.get("tok_out", 0)), "lat_ms": vlat, "raw": String(vr.get("raw", "")).substr(0, 500)})
	var valid_acc := int(after_valid["accepted"]) - int(before_valid["accepted"])
	var valid_rej := int(after_valid["rejected"]) - int(before_valid["rejected"])
	var valid_to := int(after_valid["timeout"]) - int(before_valid["timeout"])
	var valid_reasons: Dictionary = {}
	for k in (after_valid["reason_counts"] as Dictionary).keys():
		var dv := int(after_valid["reason_counts"][k]) - int((before_valid["reason_counts"] as Dictionary).get(k, 0))
		if dv != 0:
			valid_reasons[k] = dv
	print("  real_valid: http_ok=%d tok_ok=%d each≤%ds=%d lat_max=%d ms wall=%d ms → accepted=%d rejected=%d timeout=%d reasons=%s" % [valid_ok_resp, valid_tok_ok, int(LONG_EACH_CAP_MS / 1000), valid_each_under_cap, valid_lat_max, long_wall_ms, valid_acc, valid_rej, valid_to, str(valid_reasons)])
	check(valid_ok_resp == v_ids.size() and valid_tok_ok == v_ids.size(), "4 条长输出 HTTP 200 且 tok/lat 非 0、prompt_tokens ≤ %d：%d / %d" % [TokenBudget.input_hard_cap(), valid_tok_ok, v_ids.size()])
	check(valid_each_under_cap == v_ids.size() and long_wall_ms <= LONG_TOTAL_CAP_MS, "4 条长输出每条 ≤%d ms（最大 %d ms）且总耗时 %d ms ≤ %d ms" % [LONG_EACH_CAP_MS, valid_lat_max, long_wall_ms, LONG_TOTAL_CAP_MS])
	check(valid_acc + valid_rej + valid_to == v_ids.size(), "4 条长输出全部过网关：accepted %d + rejected %d + timeout %d = %d" % [valid_acc, valid_rej, valid_to, v_ids.size()])
	check(gw.execute_count == 0, "长输出后 execute_count 仍为 0（进待执行队列不执行）")

	# ---------- framework_log 行核对
	var all_lines := _read_lines(log_path)
	var new_rows: Array = []
	for i in range(log_before, all_lines.size()):
		new_rows.append(all_lines[i])
	var mc_rows: Array = []
	var mc_pos_ok: int = 0
	var field_order: Array = FrameworkLogWriter.FIELD_ORDER
	var order_ok := true
	for ln in new_rows:
		var jv: Variant = JSON.parse_string(String(ln))
		if typeof(jv) != TYPE_DICTIONARY or (jv as Dictionary).keys().size() != 11:
			order_ok = false
			continue
		var last_pos := -1
		for f in field_order:
			var pos := String(ln).find("\"%s\":" % String(f))
			if pos < 0 or pos <= last_pos:
				order_ok = false
			last_pos = pos
		var dd: Dictionary = jv
		if String(dd.get("evt", "")) == "model_call":
			mc_rows.append(dd)
			if String(dd.get("actor", "")) == "partner" and String(dd.get("src", "")) == "model" and int(dd.get("tok_in", 0)) > 0 and int(dd.get("tok_out", 0)) > 0 and int(dd.get("lat_ms", 0)) > 0:
				mc_pos_ok += 1
	var expect_mc := count + 1 + v_ids.size()
	check(order_ok, "framework_log 11 字段顺序不变（逐行核对 %d 行）" % new_rows.size())
	check(mc_rows.size() == expect_mc and mc_pos_ok == expect_mc, "evt=model_call 行 %d 条，全部 actor=partner/src=model/tok_in>0/tok_out>0/lat_ms>0（%d/%d）" % [mc_rows.size(), mc_pos_ok, mc_rows.size()])
	var sample_mc: Dictionary = mc_rows[1] if mc_rows.size() > 1 else {}
	print("  样例 model_call 行：%s" % JSON.stringify(sample_mc, "", false))

	# ---------- 证据快照（在 teardown 前）
	var t_round1_ms := _now_epoch_ms()
	var final_stats := gw.stats_snapshot()
	var inf_final: Dictionary = gw.inference.stats.duplicate(true)
	# 以下字段必须在 main.free() 之前快照（free 后 gw 失效）
	var cb_total_all: int = gw.main_thread_callback_usec_total
	var final_drain_batches: int = int(inf_final.get("drain_batches", 0))
	var final_drain_deferred: int = int(inf_final.get("drain_deferred_total", 0))
	var final_backlog_peak: int = int(inf_final.get("backlog_peak", 0))
	var teardown := {"llama_pid": pm.llama_pid, "pidfile_path": pm.pid_file_path}
	var t_td0 := Time.get_ticks_msec()
	root.remove_child(main)
	main.free()
	var td_ms := Time.get_ticks_msec() - t_td0
	await _wait(400)
	teardown["stop_ms"] = td_ms
	teardown["llama_pid_alive_after"] = OS.is_process_running(int(teardown["llama_pid"]))
	teardown["pidfile_exists_after"] = FileAccess.file_exists(String(teardown["pidfile_path"]))
	print("  teardown：stop %d ms，llama pid alive=%s，llama.pid exists=%s" % [td_ms, str(teardown["llama_pid_alive_after"]), str(teardown["pidfile_exists_after"])])
	check(not bool(teardown["llama_pid_alive_after"]) and not bool(teardown["pidfile_exists_after"]), "teardown：llama-server 已退出（pid=%s alive=%s）且 runtime/llama.pid 已删" % [str(teardown["llama_pid"]), str(teardown["llama_pid_alive_after"])])

	# ---------- 停采样器 / 负载 → 负载快照
	_cleanup_load(loaded, sentinel, int(load_info["burner_pid"]), spid)
	await _wait(300)
	var samples := _load_samples(sampler_out)
	var load_snaps: Dictionary = {}
	if loaded:
		load_snaps = {
			"clean_baseline": _load_stats(samples, t_idle1_0, t_idle1_1),
			"warmup": _load_stats(samples, tw0, tw1),
			"burst": _load_stats(samples, t_burst0_ms, t_burst1_ms),
			"loaded_control": _load_stats(samples, t_idle2_0, t_idle2_1),
			"long_outputs": _load_stats(samples, t_long0_ms, t_long1_ms),
			"whole_round": _load_stats(samples, t_round0_ms, t_round1_ms),
		}
	else:
		load_snaps = {
			"idle_before": _load_stats(samples, t_idle1_0, t_idle1_1),
			"warmup": _load_stats(samples, tw0, tw1),
			"burst": _load_stats(samples, t_burst0_ms, t_burst1_ms),
			"idle_after": _load_stats(samples, t_idle2_0, t_idle2_1),
			"long_outputs": _load_stats(samples, t_long0_ms, t_long1_ms),
			"whole_round": _load_stats(samples, t_round0_ms, t_round1_ms),
		}
	var bs: Dictionary = load_snaps["burst"]
	print("  负载快照 burst：total_cpu avg=%.1f%% max=%.1f%% | avail_mb min=%d | llama cpu avg=%.1f%% max=%.1f%% | 其它>10%% top5=%s（样本 %d 条）" % [float(bs["total_cpu_pct_avg"]), float(bs["total_cpu_pct_max"]), int(bs["avail_mb_min"]), float(bs["llama_cpu_pct_avg"]), float(bs["llama_cpu_pct_max"]), str(bs["other_top5"]), int(bs["samples"])])

	# ---------- 本轮证据
	var evidence := {
		"wp": "S0_WP4", "gate": "D5_rework", "round": r, "rounds": rounds, "with_load": loaded, "run_at": FrameworkLogWriter.now_iso8601(),
		"host": {"cpu_count": cores, "os": OS.get_name(), "processor": OS.get_processor_name()},
		"config": round_cfg,
		"load": load_info,
		"llm": llm_info,
		"phases_ms": {"t_round0": t_round0_ms, "idle_before": [t_idle1_0, t_idle1_1], "clean_baseline": [t_idle1_0, t_idle1_1] if loaded else [], "warmup": [tw0, tw1], "burst": [t_burst0_ms, t_burst1_ms], "burst_submit_end_ms": t_burst0_ms, "idle_after": [t_idle2_0, t_idle2_1] if not loaded else [], "loaded_control": [t_idle2_0, t_idle2_1] if loaded else [], "long_outputs": [t_long0_ms, t_long1_ms], "t_round1": t_round1_ms},
		"frame_metrics_idle_before": _strip_gaps(idle_before),
		"frame_metrics_idle_after": _strip_gaps(idle_after),
		"frame_metrics_idle_baseline": _strip_gaps(idle_base),
		"frame_metrics_clean_baseline": _strip_gaps(idle_before) if loaded else {},
		"frame_metrics_burst": _strip_gaps(burst_win),
		"loaded_control": {
			"measured": loaded, "scored": false, "window_ms": IDLE_WINDOW_MS, "t0_ms": t_idle2_0, "t1_ms": t_idle2_1,
			"metrics": _strip_gaps(loaded_control) if loaded else {},
			"load_snapshot": load_snaps.get("loaded_control", {}),
			"gt_16_7_ratio": (float(loaded_control["gt_16_7"]) / float(maxi(1, int(loaded_control["frames"])))) if loaded else -1.0,
			"note": "burner 运行期间的 loaded 对照：只记录不计分（不进任何 pass/fail 判据）",
		},
		"main_thread": {
			"callback_usec_max": cb_max_all, "callback_usec_burst_max": burst_cb_max_us, "callback_usec_total": cb_total_all,
			"drain_usec_max": drain_max_all, "drain_usec_burst_max": burst_drain_max_us, "drain_batches": final_drain_batches,
			"drain_deferred_total": final_drain_deferred, "backlog_peak": final_backlog_peak,
			"gateway_process_usec_max": gproc_max_all, "busy_usec_max": busy_max_us,
			"submit_total_ms": submit_total_ms, "submit_max_single_ms": max_submit_ms,
		},
		"tokens": {"tok_in_sum": tok_in_sum, "tok_out_sum": tok_out_sum, "lat_min_ms": lat_min, "lat_avg_ms": float(lat_sum) / float(maxi(1, got_n)), "lat_max_ms": lat_max, "actual_prompt_tokens_max": actual_tok_max, "est_input_tokens_max": est_tok_max, "input_hard_cap": TokenBudget.input_hard_cap(), "burst_errors": err_counts},
		"warmup": warmup_info,
		"burst_gateway": {"base": base_stats, "after": after_burst, "delta": {"accepted": acc_burst, "rejected": rej_burst, "timeout": to_burst, "fallback_hook": int(after_burst["fallback_hook"]) - int(base_stats["fallback_hook"]), "pending": int(after_burst["pending"]) - int(base_stats["pending"]), "model_call_rows": int(after_burst["model_call_rows"]) - int(base_stats["model_call_rows"])}},
		"real_valid": {"rows": valid_rows, "accepted": valid_acc, "rejected": valid_rej, "timeout": valid_to, "reasons": valid_reasons, "lat_max_ms": valid_lat_max, "wall_ms": long_wall_ms},
		"gateway_final": final_stats,
		"inference_stats": {"base": inf_base, "after_burst": inf_after_burst, "final": inf_final},
		"load_snapshots": load_snaps,
		"teardown": teardown,
		"framework_log": {"path": log_path, "new_rows": new_rows.size(), "model_call_rows": mc_rows.size(), "model_call_positive": mc_pos_ok, "sample_model_call_row": sample_mc},
		"criteria": {
			"burst_wall_ms": burst_ms, "http_200": ok_n, "got": got_n, "lat_min_ms": lat_min, "lat_avg_ms": float(lat_sum) / float(maxi(1, got_n)), "lat_max_ms": lat_max,
			"gt_16_7_burst": gt_16_7, "gt_16_7_ratio_burst": burst_gt_rate, "gt_16_7_ratio_idle": idle_gt_rate, "ge_100_burst": int(burst_win["ge_100"]), "ge_100_idle": int(idle_base["ge_100"]),
			"ge_500_burst": int(burst_win["ge_500"]), "max_gap_burst_ms": max_gap, "max_gap_idle_ms": float(idle_base["max_ms"]), "max_gap_limit_ms": max_gap_limit,
			"host_loaded": host_loaded, "idle_baseline_source": ("clean_baseline（burner 未启 ≥5 s）" if loaded else "idle_before+idle_after 合并（原口径）"),
			"loaded_control_gt_16_7_ratio": (float(loaded_control["gt_16_7"]) / float(maxi(1, int(loaded_control["frames"])))) if loaded else -1.0,
			"loaded_control_scored": false,
			"callback_max_ms": float(burst_cb_max_us) / 1000.0, "drain_max_ms": float(burst_drain_max_us) / 1000.0, "busy_max_ms": float(busy_max_us) / 1000.0,
			"submit_total_ms": submit_total_ms, "submit_max_single_ms": max_submit_ms, "request_timeout_ms": TEST_REQUEST_TIMEOUT_MS,
		},
		"verdict": {"pass": pass_n - r_pass0, "fail": fail_n - r_fail0, "fails": fails.slice(r_fails_start)},
	}
	_write_round_files(r, evidence, req_rows, valid_rows, new_rows)
	print("== ROUND %d: %s（PASS %d / FAIL %d）with_load=%s ==" % [r, "PASS" if fail_n == r_fail0 else "FAIL", pass_n - r_pass0, fail_n - r_fail0, str(loaded)])
	return evidence

func _cleanup_load(loaded: bool, sentinel: String, burner_pid: int, sampler_pid: int) -> void:
	if loaded:
		if FileAccess.file_exists(sentinel):
			DirAccess.remove_absolute(sentinel)
		# 给 worker 哨兵轮询留退出时间，再兜底杀父进程
		OS.delay_msec(500)
		if burner_pid > 0 and OS.is_process_running(burner_pid):
			OS.kill(burner_pid)
	if sampler_pid > 0 and OS.is_process_running(sampler_pid):
		OS.kill(sampler_pid)

# =================================================================== 主流程

func _run() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("--evidence="):
			ev_dir = s.split("=")[1]
		elif s.begins_with("--count="):
			count = int(s.split("=")[1])
		elif s.begins_with("--rounds="):
			rounds = int(s.split("=")[1])
		elif s.begins_with("--load-rounds="):
			load_rounds = _parse_rounds(s.split("=")[1])
			load_rounds_explicit = true
		elif s == "--with-load":
			with_load_flag = true
	if ev_dir == "":
		ev_dir = ProjectSettings.globalize_path("res://").path_join(DEFAULT_EVIDENCE_REL).simplify_path()
	DirAccess.make_dir_recursive_absolute(ev_dir)
	if not OS.get_cmdline_user_args().has("--with-llm"):
		print("WP4 ASYNC TEST(D5 rework): 需要 --with-llm（真 llama-server）")
		quit(2)
		return
	if with_load_flag and not load_rounds_explicit:
		load_rounds = [1] if rounds == 1 else [2]
	print("== WP4 ASYNC TEST (D5 rework) evidence=%s count=%d rounds=%d load_rounds=%s cpu=%d ==" % [ev_dir, count, rounds, str(load_rounds), OS.get_processor_count()])
	var runs: Array = []
	for r in range(1, rounds + 1):
		var loaded := load_rounds.has(r)
		var ev := await _run_round(r, loaded)
		runs.append(ev)
	# 汇总
	var all_pass := true
	var summary_runs: Array = []
	for ev in runs:
		var d: Dictionary = ev
		var v: Dictionary = d.get("verdict", {})
		if int(v.get("fail", 1)) != 0:
			all_pass = false
		var cr: Dictionary = d.get("criteria", {})
		var ls: Dictionary = d.get("load_snapshots", {})
		var bs: Dictionary = ls.get("burst", {})
		var mt: Dictionary = d.get("main_thread", {})
		summary_runs.append({
			"round": int(d.get("round", 0)), "with_load": bool(d.get("with_load", false)),
			"pass": int(v.get("pass", 0)), "fail": int(v.get("fail", 0)), "fails": v.get("fails", []),
			"http_200": int(cr.get("http_200", 0)), "count": count,
			"lat_min_ms": int(cr.get("lat_min_ms", 0)), "lat_avg_ms": float(cr.get("lat_avg_ms", 0.0)), "lat_max_ms": int(cr.get("lat_max_ms", 0)),
			"gt_16_7_ratio_burst": float(cr.get("gt_16_7_ratio_burst", 0.0)), "gt_16_7_ratio_idle": float(cr.get("gt_16_7_ratio_idle", 0.0)),
			"ge_100_burst": int(cr.get("ge_100_burst", 0)), "ge_100_idle": int(cr.get("ge_100_idle", 0)), "ge_500_burst": int(cr.get("ge_500_burst", 0)),
			"max_gap_burst_ms": float(cr.get("max_gap_burst_ms", 0.0)), "max_gap_idle_ms": float(cr.get("max_gap_idle_ms", 0.0)),
			"drain_max_ms": float(mt.get("drain_usec_max", 0)) / 1000.0, "callback_max_ms": float(mt.get("callback_usec_max", 0)) / 1000.0,
			"busy_max_ms": float(mt.get("busy_usec_max", 0)) / 1000.0,
			"submit_total_ms": float(cr.get("submit_total_ms", 0.0)), "submit_max_single_ms": float(cr.get("submit_max_single_ms", 0.0)),
			"burst_wall_ms": int(cr.get("burst_wall_ms", 0)),
			"host_loaded": bool(cr.get("host_loaded", false)), "idle_baseline_source": String(cr.get("idle_baseline_source", "")),
			"loaded_control_gt_16_7_ratio": float(cr.get("loaded_control_gt_16_7_ratio", -1.0)),
			"terminated_early": String(cr.get("terminated_early", "")),
			"load_burst": {"total_cpu_pct_avg": float(bs.get("total_cpu_pct_avg", 0.0)), "total_cpu_pct_max": float(bs.get("total_cpu_pct_max", 0.0)), "avail_mb_min": int(bs.get("avail_mb_min", -1)), "llama_cpu_pct_avg": float(bs.get("llama_cpu_pct_avg", 0.0)), "llama_cpu_pct_max": float(bs.get("llama_cpu_pct_max", 0.0)), "other_top5": bs.get("other_top5", []), "samples": int(bs.get("samples", 0))},
		})
	var summary := {
		"wp": "S0_WP4", "gate": "D5_rework_summary", "run_at": FrameworkLogWriter.now_iso8601(),
		"evidence_dir": ev_dir, "count": count, "rounds": rounds, "load_rounds": load_rounds, "cpu_count": OS.get_processor_count(), "processor": OS.get_processor_name(),
		"request_timeout_ms_tested": TEST_REQUEST_TIMEOUT_MS, "default_timeout_ms": InferenceClient.DEFAULT_TIMEOUT_MS, "drain_k": InferenceClient.MAX_DRAIN_PER_FRAME,
		"runs": summary_runs, "all_pass": all_pass and (fail_n == 0),
		"total_checks": {"pass": pass_n, "fail": fail_n, "fails": fails},
	}
	var sf := FileAccess.open(ev_dir.path_join("wp4_async_summary.json"), FileAccess.WRITE)
	if sf != null:
		sf.store_string(JSON.stringify(summary, "  ", false))
		sf.close()
	print("")
	print("==================== SUMMARY（%d 轮：load_rounds=%s）====================" % [rounds, str(load_rounds)])
	for s in summary_runs:
		var sd: Dictionary = s
		var lb: Dictionary = sd["load_burst"]
		print("  run%d load=%s %s PASS %d / FAIL %d | HTTP200 %d/%d | lat min/avg/max=%d/%.1f/%d ms | >16.7ms burst=%.2f%% idle=%.2f%% | >=100ms burst=%d idle=%d | >=500ms=%d | maxgap burst=%.2f idle=%.2f ms | drain=%.3f cb=%.3f busy=%.3f ms | burst_wall=%d ms | load: cpu avg=%.1f%% max=%.1f%% avail_min=%d MB llama avg=%.1f%% max=%.1f%% other_top5=%s" % [
			int(sd["round"]), str(sd["with_load"]), "PASS" if int(sd["fail"]) == 0 else "FAIL", int(sd["pass"]), int(sd["fail"]), int(sd["http_200"]), count,
			int(sd["lat_min_ms"]), float(sd["lat_avg_ms"]), int(sd["lat_max_ms"]), float(sd["gt_16_7_ratio_burst"]) * 100.0, float(sd["gt_16_7_ratio_idle"]) * 100.0,
			int(sd["ge_100_burst"]), int(sd["ge_100_idle"]), int(sd["ge_500_burst"]), float(sd["max_gap_burst_ms"]), float(sd["max_gap_idle_ms"]),
			float(sd["drain_max_ms"]), float(sd["callback_max_ms"]), float(sd["busy_max_ms"]), int(sd["burst_wall_ms"]),
			float(lb["total_cpu_pct_avg"]), float(lb["total_cpu_pct_max"]), int(lb["avail_mb_min"]), float(lb["llama_cpu_pct_avg"]), float(lb["llama_cpu_pct_max"]), str(lb["other_top5"])])
	print("== WP4 ASYNC TEST(D5 rework): %s（PASS %d / FAIL %d；all_pass=%s）==" % ["PASS" if (all_pass and fail_n == 0) else "FAIL", pass_n, fail_n, str(all_pass)])
	quit(0 if (all_pass and fail_n == 0) else 1)