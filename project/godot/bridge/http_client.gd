class_name InferenceClient
extends Node
## D5 异步推理通路（WP4）：独立工作线程 + 阻塞 HTTPClient POST /v1/chat/completions（带一次性 token）。
## 主线程只做 submit()（入队即返回，微秒级）与 _process() 里排空结果并发信号；HTTP 全程在工作线程，不阻塞帧。
## 端口/ token 每次请求时从 ProcManager 现取（重拉换端口后自动跟随）。
## Ark-A1：泛化为可配 endpoint（options.endpoint = {provider, scheme, host, port, path, bearer_token, use_proc_manager,
##   body_extras, send_response_format, model}）——https 走 TLSOptions.client()；model 进 payload；cache_prompt/seed 只在
##   body_extras 许可时带（ark 不带）；无 usage → tok=0 且 usage_missing=true（不自估）；res 增 provider/model/usage_missing/total_tok。
##   旧调用（不传 endpoint / model）行为与 WP4 完全相同：默认 http://127.0.0.1:{proc_manager.port}/v1/chat/completions。

signal response_received(result: Dictionary)

const POLL_SLEEP_MS := 4
## WP4 返工（D5 复核 FAIL）：传输超时只防挂死（D7 的 5 s 熔断是意图级，归 WP5/WP6），默认 15 s → 30 s
const DEFAULT_TIMEOUT_MS := 30000
## WP4 返工：主线程排空限流——每帧最多取 K=4 条结果 emit，多余留到下一帧（drain_usec_max 目标 ≤5 ms）
const MAX_DRAIN_PER_FRAME := 4

var proc_manager: ProcManager = null
var request_timeout_ms: int = DEFAULT_TIMEOUT_MS
var stats: Dictionary = {
	"submitted": 0, "completed": 0, "ok": 0, "failed": 0, "timeout": 0, "queue_peak": 0,
	"drain_usec_max": 0, "drain_usec_total": 0,
	"drain_batches": 0, "drain_deferred_total": 0, "backlog_peak": 0,
}

var _thread: Thread = null
var _running: bool = false
var _stop_requested: bool = false
var _sem: Semaphore = Semaphore.new()
var _mutex: Mutex = Mutex.new()
var _queue: Array = []
var _results_mutex: Mutex = Mutex.new()
var _results: Array = []
var _next_id: int = 1

func _ready() -> void:
	start_thread()

func start_thread() -> void:
	if _running:
		return
	_stop_requested = false
	_running = true
	_thread = Thread.new()
	_thread.start(Callable(self, "_worker_loop"))

## 停工作线程并等待退出（主线程在场景退出 / 测试收尾调用）
func stop_thread() -> void:
	if not _running:
		return
	_mutex.lock()
	_stop_requested = true
	_mutex.unlock()
	_sem.post()
	if _thread != null:
		_thread.wait_to_finish()
		_thread = null
	_running = false

func _exit_tree() -> void:
	stop_thread()

func is_running() -> bool:
	return _running

func queue_depth() -> int:
	_mutex.lock()
	var n := _queue.size()
	_mutex.unlock()
	return n

## 非阻塞提交：入队即返回请求 id；结果经 response_received 信号在主线程回调
func submit(messages: Array, options: Dictionary = {}, meta: Dictionary = {}) -> int:
	_mutex.lock()
	var id := _next_id
	_next_id += 1
	var max_tokens := int(options.get("max_tokens", 64))
	var om := TokenBudget.output_max()
	if om > 0 and max_tokens > om:
		max_tokens = om
	var endpoint: Dictionary = {}
	if typeof(options.get("endpoint", null)) == TYPE_DICTIONARY:
		endpoint = (options["endpoint"] as Dictionary).duplicate(true)
	var req := {
		"id": id,
		"messages": messages,
		"max_tokens": max_tokens,
		"temperature": float(options.get("temperature", 0.2)),
		# WP8：每次生成换 seed（-1=不带）；静态前缀吃 KV 缓存 cache_prompt=true；response_format={"type":"json_object"}
		"seed": int(options.get("seed", -1)),
		"cache_prompt": bool(options.get("cache_prompt", false)),
		"response_format": options.get("response_format", null),
		"meta": meta,
		"submitted_ms": Time.get_ticks_msec(),
		# Ark-A1：provider 端点（空 = 旧本地默认行为）+ model id（ark 必带）
		"endpoint": endpoint,
		"model": String(options.get("model", "")),
	}
	_queue.append(req)
	if _queue.size() > int(stats.get("queue_peak", 0)):
		stats["queue_peak"] = _queue.size()
	_mutex.unlock()
	stats["submitted"] = int(stats["submitted"]) + 1
	if not _running:
		start_thread()
	_sem.post()
	return id

func _process(_delta: float) -> void:
	# 主线程只做「排空结果 + 发信号」；记录主线程在推理回调上的占用（证据：主线程零等待）
	# WP4 返工：每帧最多取 MAX_DRAIN_PER_FRAME 条 emit，多余留到下一帧（限流，避免积压时单帧回调过长）
	var t_us0 := Time.get_ticks_usec()
	var got: Array = []
	_results_mutex.lock()
	if not _results.is_empty():
		var n := mini(_results.size(), MAX_DRAIN_PER_FRAME)
		got = _results.slice(0, n)
		_results = _results.slice(n)
		if _results.size() > int(stats.get("backlog_peak", 0)):
			stats["backlog_peak"] = _results.size()
	_results_mutex.unlock()
	if not got.is_empty():
		stats["drain_batches"] = int(stats.get("drain_batches", 0)) + 1
		stats["drain_deferred_total"] = int(stats.get("drain_deferred_total", 0)) + _results.size()
	for res in got:
		stats["completed"] = int(stats["completed"]) + 1
		if bool(res.get("ok", false)):
			stats["ok"] = int(stats["ok"]) + 1
		elif String(res.get("error", "")) == "timeout":
			stats["timeout"] = int(stats["timeout"]) + 1
		else:
			stats["failed"] = int(stats["failed"]) + 1
		response_received.emit(res)
	var used := Time.get_ticks_usec() - t_us0
	stats["drain_usec_total"] = int(stats.get("drain_usec_total", 0)) + used
	if used > int(stats.get("drain_usec_max", 0)):
		stats["drain_usec_max"] = used

# ------------------------------------------------------------------ 工作线程

func _worker_loop() -> void:
	while true:
		_sem.wait()
		_mutex.lock()
		if _stop_requested:
			# S1P · T-070 #8：停机时队列里还没出线程的请求也不丢账——统一落 cancelled 结果，由 shutdown drain 记 ledger（绝不写假 ok）
			var leftover: Array = _queue.duplicate()
			_queue.clear()
			_mutex.unlock()
			for rq in leftover:
				if typeof(rq) != TYPE_DICTIONARY:
					continue
				var rq_d: Dictionary = rq
				var ep0: Dictionary = rq_d.get("endpoint", {}) if typeof(rq_d.get("endpoint", null)) == TYPE_DICTIONARY else {}
				var m0 := String(rq_d.get("model", ""))
				if m0 == "":
					m0 = String(ep0.get("model", ""))
				var res0: Dictionary = _mk_res(int(rq_d.get("id", 0)), rq_d.get("meta", {}), false, -1, "", "cancelled", 0, 0, 0, {}, String(ep0.get("provider", "local")), m0, false)
				_results_mutex.lock()
				_results.append(res0)
				_results_mutex.unlock()
			break
		if _queue.is_empty():
			_mutex.unlock()
			continue
		var req: Dictionary = _queue.pop_front()
		_mutex.unlock()
		var res: Dictionary = _do_request(req)
		_results_mutex.lock()
		_results.append(res)
		_results_mutex.unlock()

## S1P · T-070 #8：工作线程轮询里查停机标志（stop_thread 置位后尽快 close 在途 HTTP 返回 cancelled，不等 timeout_ms 死等）
func _stop_now() -> bool:
	_mutex.lock()
	var s := _stop_requested
	_mutex.unlock()
	return s

## S1P · T-070 #8：退出收尾——一次取回工作线程已产出但主线程尚未排空的结果（含停机 abort 的 cancelled；不 emit 信号，仅 shutdown 路径调用）
func drain_results() -> Array:
	_results_mutex.lock()
	var out: Array = _results.duplicate()
	_results.clear()
	_results_mutex.unlock()
	return out

func _mk_res(id: int, meta: Dictionary, ok: bool, status: int, raw: String, err: String, ms: int, tok_in: int = 0, tok_out: int = 0, timings: Dictionary = {}, provider: String = "local", model: String = "", usage_missing: bool = false, total_tok: int = 0) -> Dictionary:
	return {
		"id": id, "ok": ok, "status": status, "raw": raw, "error": err,
		"tok_in": tok_in, "tok_out": tok_out, "lat_ms": ms, "timings": timings, "meta": meta,
		# Ark-A1 新增（旧字段名不变）
		"provider": provider, "model": model, "usage_missing": usage_missing, "total_tok": total_tok,
	}

const DEFAULT_BODY_EXTRAS := ["cache_prompt", "seed"]

## 阻塞 POST（只允许在工作线程调用）
func _do_request(req: Dictionary) -> Dictionary:
	var t0 := Time.get_ticks_msec()
	var id := int(req["id"])
	var meta: Dictionary = req["meta"]
	var ep: Dictionary = req.get("endpoint", {}) if typeof(req.get("endpoint", null)) == TYPE_DICTIONARY else {}
	var provider := String(ep.get("provider", "local"))
	var model := String(req.get("model", ""))
	if model == "":
		model = String(ep.get("model", ""))
	if _stop_now():
		return _mk_res(id, meta, false, -1, "", "cancelled", 0, 0, 0, {}, provider, model, false)
	var scheme := String(ep.get("scheme", "http"))
	var host := String(ep.get("host", "127.0.0.1"))
	var path := String(ep.get("path", "/v1/chat/completions"))
	var extras: Array = (ep.get("body_extras", DEFAULT_BODY_EXTRAS) as Array) if typeof(ep.get("body_extras", null)) == TYPE_ARRAY else DEFAULT_BODY_EXTRAS
	var use_pm := bool(ep.get("use_proc_manager", ep.is_empty()))
	var port := int(ep.get("port", -1))
	var token := String(ep.get("bearer_token", ""))
	if use_pm:
		port = proc_manager.port if proc_manager != null else -1
		token = proc_manager.bearer_token() if proc_manager != null else ""
		host = "127.0.0.1"
	if port <= 0:
		return _mk_res(id, meta, false, -1, "", "no_port", 0, 0, 0, {}, provider, model, false)
	var to_ms := request_timeout_ms
	var headers := PackedStringArray(["Content-Type: application/json"])
	if token != "":
		headers.append("Authorization: Bearer " + token)
	if typeof(ep.get("headers", null)) == TYPE_ARRAY:
		for h in (ep["headers"] as Array):
			headers.append(String(h))
	var payload := {
		"messages": req["messages"],
		"max_tokens": int(req["max_tokens"]),
		"temperature": float(req["temperature"]),
		"stream": false,
	}
	if model != "":
		payload["model"] = model
	# cache_prompt / seed 仅在 body_extras 许可时带（local 带；ark 不带，避免未知字段）
	if extras.has("cache_prompt"):
		payload["cache_prompt"] = bool(req.get("cache_prompt", false))
	var sd := int(req.get("seed", -1))
	if extras.has("seed") and sd >= 0:
		payload["seed"] = sd
	if bool(ep.get("send_response_format", true)) and typeof(req.get("response_format", null)) == TYPE_DICTIONARY:
		payload["response_format"] = req["response_format"]
	var body := JSON.stringify(payload)
	var http := HTTPClient.new()
	var err := OK
	if scheme == "https":
		err = http.connect_to_host(host, port, TLSOptions.client())
	else:
		err = http.connect_to_host(host, port)
	if err != OK:
		return _mk_res(id, meta, false, -1, "", "connect_err_%d" % err, Time.get_ticks_msec() - t0, 0, 0, {}, provider, model, false)
	while http.get_status() == HTTPClient.STATUS_RESOLVING or http.get_status() == HTTPClient.STATUS_CONNECTING:
		if _stop_now():
			http.close()
			return _mk_res(id, meta, false, -1, "", "cancelled", Time.get_ticks_msec() - t0, 0, 0, {}, provider, model, false)
		http.poll()
		if Time.get_ticks_msec() - t0 > to_ms:
			http.close()
			return _mk_res(id, meta, false, -1, "", "timeout", Time.get_ticks_msec() - t0, 0, 0, {}, provider, model, false)
		OS.delay_msec(POLL_SLEEP_MS)
	if http.get_status() != HTTPClient.STATUS_CONNECTED:
		var st := http.get_status()
		http.close()
		return _mk_res(id, meta, false, -1, "", "not_connected_%d" % st, Time.get_ticks_msec() - t0, 0, 0, {}, provider, model, false)
	err = http.request(HTTPClient.METHOD_POST, path, headers, body)
	if err != OK:
		http.close()
		return _mk_res(id, meta, false, -1, "", "request_err_%d" % err, Time.get_ticks_msec() - t0, 0, 0, {}, provider, model, false)
	while http.get_status() == HTTPClient.STATUS_REQUESTING:
		if _stop_now():
			http.close()
			return _mk_res(id, meta, false, -1, "", "cancelled", Time.get_ticks_msec() - t0, 0, 0, {}, provider, model, false)
		http.poll()
		if Time.get_ticks_msec() - t0 > to_ms:
			http.close()
			return _mk_res(id, meta, false, -1, "", "timeout", Time.get_ticks_msec() - t0, 0, 0, {}, provider, model, false)
		OS.delay_msec(POLL_SLEEP_MS)
	if not http.has_response():
		var st2 := http.get_status()
		http.close()
		return _mk_res(id, meta, false, -1, "", "no_response_%d" % st2, Time.get_ticks_msec() - t0, 0, 0, {}, provider, model, false)
	var status: int = http.get_response_code()
	var body_b := PackedByteArray()
	var timed_out := false
	var aborted := false
	while http.get_status() == HTTPClient.STATUS_BODY:
		if _stop_now():
			aborted = true
			break
		http.poll()
		var chunk := http.read_response_body_chunk()
		if chunk.size() == 0:
			OS.delay_msec(POLL_SLEEP_MS)
		else:
			body_b.append_array(chunk)
		if Time.get_ticks_msec() - t0 > to_ms:
			timed_out = true
			break
	http.close()
	var ms := Time.get_ticks_msec() - t0
	if aborted:
		return _mk_res(id, meta, false, status, "", "cancelled", ms, 0, 0, {}, provider, model, false)
	if timed_out:
		return _mk_res(id, meta, false, status, "", "timeout", ms, 0, 0, {}, provider, model, false)
	var body_text := body_b.get_string_from_utf8()
	if status < 200 or status >= 300:
		return _mk_res(id, meta, false, status, body_text.substr(0, 400), "http_%d" % status, ms, 0, 0, {}, provider, model, false)
	var j := JSON.new()
	if j.parse(body_text) != OK or typeof(j.data) != TYPE_DICTIONARY:
		return _mk_res(id, meta, false, status, body_text.substr(0, 400), "bad_json", ms, 0, 0, {}, provider, model, false)
	var d: Dictionary = j.data
	var choices: Array = d.get("choices", [])
	if choices.is_empty() or typeof(choices[0]) != TYPE_DICTIONARY:
		return _mk_res(id, meta, false, status, body_text.substr(0, 400), "no_choices", ms, 0, 0, {}, provider, model, false)
	var msg: Variant = (choices[0] as Dictionary).get("message", {})
	var content := ""
	if typeof(msg) == TYPE_DICTIONARY:
		content = String((msg as Dictionary).get("content", ""))
	var usage: Dictionary = d.get("usage", {}) if typeof(d.get("usage", null)) == TYPE_DICTIONARY else {}
	# Ark-A1：无 usage → tok=0 + usage_missing=true（不自估）；有 usage 优先取 total_tokens，缺则 in+out
	var usage_missing := usage.is_empty()
	var tok_in := int(usage.get("prompt_tokens", 0))
	var tok_out := int(usage.get("completion_tokens", 0))
	var total_tok := int(usage.get("total_tokens", tok_in + tok_out)) if not usage_missing else 0
	var timings: Dictionary = {}
	if typeof(d.get("timings", null)) == TYPE_DICTIONARY:
		var t: Dictionary = d["timings"]
		timings = {"prompt_ms": t.get("prompt_ms", null), "predicted_ms": t.get("predicted_ms", null), "predicted_per_second": t.get("predicted_per_second", null), "cache_n": t.get("cache_n", null), "prompt_n": t.get("prompt_n", null)}
	# WP8：缓存命中（llama-server usage.prompt_tokens_details.cached_tokens；无则 -1）
	var cached_tok := -1
	if typeof(usage.get("prompt_tokens_details", null)) == TYPE_DICTIONARY:
		cached_tok = int((usage["prompt_tokens_details"] as Dictionary).get("cached_tokens", -1))
	timings["cached_tokens"] = cached_tok
	return _mk_res(id, meta, true, status, content, "", ms, tok_in, tok_out, timings, provider, model, usage_missing, total_tok)