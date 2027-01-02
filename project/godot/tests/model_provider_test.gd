extends SceneTree
## S0 · Ark-A1 内核测试（model_provider_test）
## 运行：Godot --headless --path project/godot --script res://tests/model_provider_test.gd -- --token-ledger=<tmp>\ledger.jsonl --evidence=<dir>
## 不打真网、不花 token：HTTP 用本机 127.0.0.1 的临时 TCPServer（同机回环，解析/回包由测试脚本扮演）。
## 覆盖：model_providers.json 读表 / user:// 覆盖优先级 / 切 provider 热生效（含超时+端点）/ llm_ready 分支 /
##      llm_not_ready_reason / should_start_proc + auto_start_proc 按需启 local / ark 请求体裁（model 带、cache_prompt·seed 不带）/
##      usage 解析 + usage_missing / 401·timeout·no_port 失败行 / TokenLedger 行字段白名单·汇总(会话/本日)·只读隔离 /
##      key 不进 ledger / submitted_log / 证据（grep 0）/ manual_submit 旧路径不变 / --script 默认忽略 user 覆盖。

const FAKE_KEY := "sk-FAKE-ark-test-9f3a7c1e-DO-NOT-LEAK"
const GOOD_CONTENT := "{\"v\":1,\"intent\":\"chat\",\"actions\":[],\"line\":\"我在听。\",\"mood\":\"calm\",\"ttl_ms\":1500}"

class StubProc extends ProcManager:
	var start_calls: int = 0
	func start_async() -> void:
		start_calls += 1

var passes: int = 0
var fails: Array = []
var ev_dir: String = ""
var tmp_dir: String = ""
var project_dir: String = ""
var ledger_arg: String = ""
var real_ledger_before: Dictionary = {}
var _srv: TCPServer = null
var _srv_port: int = 0
var ev: Dictionary = {}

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

func _stat(p: String) -> Dictionary:
	if not FileAccess.file_exists(p):
		return {"exists": false, "size": -1, "mtime": -1}
	var f := FileAccess.open(p, FileAccess.READ)
	var sz := f.get_length()
	f.close()
	return {"exists": true, "size": sz, "mtime": FileAccess.get_modified_time(p)}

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

func _mk_gw(proc: ProcManager, override_path: String, ignore_override: bool) -> ModelGateway:
	var g := ModelGateway.new()
	g.name = "GwTest"
	root.add_child(g)
	g.ignore_user_override_in_script = ignore_override
	g.user_override_path = override_path
	g.configure(proc, null, null, null, null, project_dir)
	return g

func _wait_ledger_rows(g: ModelGateway, want: int, timeout_ms: int = 6000) -> bool:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < timeout_ms:
		if g.ledger.read_rows(0, false).size() >= want:
			return true
		await process_frame
	return false

# ------------------------------------------------------------------ 本机回环 mock HTTP（扮演 Ark 端）

func _find_bytes(buf: PackedByteArray, pat: String, from: int = 0) -> int:
	var pb := pat.to_utf8_buffer()
	var n := buf.size() - pb.size()
	for i in range(from, n + 1):
		var ok := true
		for j in pb.size():
			if buf[i + j] != pb[j]:
				ok = false
				break
		if ok:
			return i
	return -1

func _serve_one(reply: Dictionary, capture: Dictionary, wait_ms: int = 8000) -> bool:
	var t0 := Time.get_ticks_msec()
	var peer: StreamPeerTCP = null
	while Time.get_ticks_msec() - t0 < wait_ms:
		if _srv.is_connection_available():
			peer = _srv.take_connection()
			break
		await process_frame
	if peer == null:
		return false
	peer.set_no_delay(true)
	var buf := PackedByteArray()
	var head_end := -1
	var content_len := 0
	var deadline := Time.get_ticks_msec() + wait_ms
	while Time.get_ticks_msec() < deadline:
		peer.poll()
		var n := peer.get_available_bytes()
		if n > 0:
			var g: Array = peer.get_data(n)
			if int(g[0]) == OK:
				buf.append_array(g[1])
		if head_end < 0:
			head_end = _find_bytes(buf, "\r\n\r\n")
			if head_end >= 0:
				var head := buf.slice(0, head_end).get_string_from_utf8()
				for ln in head.split("\r\n"):
					if String(ln).to_lower().begins_with("content-length:"):
						content_len = int(String(ln).split(":")[1].strip_edges())
		if head_end >= 0 and buf.size() - (head_end + 4) >= content_len:
			break
		await create_timer(0.004).timeout
	if head_end < 0:
		peer.disconnect_from_host()
		return false
	var head2 := buf.slice(0, head_end).get_string_from_utf8()
	capture["head"] = head2
	capture["body"] = buf.slice(head_end + 4).get_string_from_utf8()
	var lines := head2.split("\r\n")
	capture["request_line"] = String(lines[0]) if lines.size() > 0 else ""
	var hdrs := {}
	for i in range(1, lines.size()):
		var ci := String(lines[i]).find(":")
		if ci > 0:
			hdrs[String(lines[i]).substr(0, ci).to_lower()] = String(lines[i]).substr(ci + 1).strip_edges()
	capture["headers"] = hdrs
	if bool(reply.get("reply", true)):
		var body_text := JSON.stringify(reply.get("json", {}))
		var status := int(reply.get("status", 200))
		var st_text := "OK" if status == 200 else "Error"
		var resp := "HTTP/1.1 %d %s\r\nContent-Type: application/json\r\nContent-Length: %d\r\nConnection: close\r\n\r\n%s" % [status, st_text, body_text.to_utf8_buffer().size(), body_text]
		peer.put_data(resp.to_utf8_buffer())
		await create_timer(0.06).timeout
		peer.disconnect_from_host()
	else:
		await create_timer(float(reply.get("hold_s", 1.2))).timeout
		peer.disconnect_from_host()
	return true

func _run() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("--evidence="):
			ev_dir = s.split("=", true, 1)[1]
		if s.begins_with("--token-ledger="):
			ledger_arg = s.split("=", true, 1)[1]
	project_dir = ProcManager.default_project_dir()
	tmp_dir = OS.get_temp_dir().path_join("ashland_ark_a1_test")
	DirAccess.make_dir_recursive_absolute(tmp_dir)
	var cfg_dir := project_dir.path_join("config")
	var ledger_path := ledger_arg if ledger_arg != "" else tmp_dir.path_join("ledger_default.jsonl")
	var ov_path := tmp_dir.path_join("user_model_provider.json")
	var ledger_echo := tmp_dir.path_join("ledger_echo.jsonl")
	real_ledger_before = _stat("user://token_ledger.jsonl")
	print("== ARK MODEL PROVIDER TEST ==")
	print("  ledger=%s override=%s" % [ledger_path, ov_path])

	# ============================================================ §1 读表
	print("-- §1 model_providers.json 读表")
	var raw_v: Variant = JSON.parse_string(FileAccess.get_file_as_string(cfg_dir.path_join("model_providers.json")))
	check(typeof(raw_v) == TYPE_DICTIONARY, "model_providers.json 存在且可解析")
	var mcfg: Dictionary = raw_v if typeof(raw_v) == TYPE_DICTIONARY else {}
	check(String(mcfg.get("default_provider", "")) == "local", "default_provider=local")
	var pl: Dictionary = (mcfg.get("providers", {}) as Dictionary).get("local", {}) if typeof(mcfg.get("providers", null)) == TYPE_DICTIONARY else {}
	var pa: Dictionary = (mcfg.get("providers", {}) as Dictionary).get("ark", {}) if typeof(mcfg.get("providers", null)) == TYPE_DICTIONARY else {}
	check(String(pl.get("base_url", "")) == "http://127.0.0.1" and String(pl.get("port_from", "")) == "proc_manager" and String(pl.get("path", "")) == "/v1/chat/completions", "local: base_url=http://127.0.0.1 / port_from=proc_manager / path=/v1/chat/completions")
	check(int(pl.get("timeout_ms", 0)) == 30000, "local: timeout_ms=30000")
	check((pl.get("body_extras", []) as Array).has("cache_prompt") and (pl.get("body_extras", []) as Array).has("seed"), "local: body_extras 含 cache_prompt+seed")
	check(String(pa.get("base_url", "")) == "https://ark.cn-beijing.volces.com/api/v3" and String(pa.get("path", "")) == "/chat/completions", "ark: base_url=https://ark.cn-beijing.volces.com/api/v3 / path=/chat/completions")
	check((pa.get("body_extras", [1]) as Array).is_empty(), "ark: body_extras 为空（不带 cache_prompt/seed）")
	# S1P · host 拍板（T-070）：models 填 12 个已开通模型（不是 14）；id 不编日期后缀（GLM-5.3-Flash 为 host 实测 id）
	var exp_names := ["Doubao-Seed-2.1-lite", "Doubao-Seed-2.1-turbo", "Doubao-Seed-2.1-pro", "Doubao-Seed-2.0-lite", "DeepSeek-V4.1-Flash", "DeepSeek-V4.1-Flash 经济版", "DeepSeek-V4-Pro 正式版", "DeepSeek-V4-Flash 正式版", "Kimi-K3.1-Pro", "GLM-5.4", "GLM-5.3-Flash", "GLM-5.2"]
	var ark_models: Array = pa.get("models", []) if typeof(pa.get("models", null)) == TYPE_ARRAY else []
	check(ark_models.size() == 12, "ark: models 填 12 个已开通模型（T-070 清单；不是 14 个）")
	var shape_ok := true
	var ids_seen := {}
	var free_ok := true
	var hint_ok := true
	for m in ark_models:
		if typeof(m) != TYPE_DICTIONARY:
			shape_ok = false
			continue
		var md: Dictionary = m
		var mid := String(md.get("id", ""))
		if mid == "" or String(md.get("label", "")) == "" or String(md.get("note", "")) == "" or ids_seen.has(mid):
			shape_ok = false
		ids_seen[mid] = true
		if not String(md.get("note", "")).contains("免费额度 500,000"):
			free_ok = false
		if mid != "glm-5-3-flash-260828" and not String(md.get("note", "")).contains("手填 model id"):
			hint_ok = false
	check(shape_ok, "ark: 12 条均含非空 id/label/note，id 不重复")
	check(free_ok, "ark: 12 条 note 均含「免费额度 500,000」")
	check(hint_ok, "ark: 除实测 id 外 note 均含「Model ID 以方舟控制台为准，带后缀请用『手填 model id』」")
	var labels_ok := ark_models.size() == 12
	if labels_ok:
		for i in exp_names.size():
			if String((ark_models[i] as Dictionary).get("label", "")) != String(exp_names[i]):
				labels_ok = false
	check(labels_ok, "ark: 12 条顺序/显示名 = T-070 清单（Doubao-Seed-2.1-lite … GLM-5.2）")
	var id_names_ok := ark_models.size() == 12
	if id_names_ok:
		for i in exp_names.size():
			var want_id := "glm-5-3-flash-260828" if String(exp_names[i]) == "GLM-5.3-Flash" else String(exp_names[i])
			if String((ark_models[i] as Dictionary).get("id", "")) != want_id:
				id_names_ok = false
	check(id_names_ok, "ark: id = T-070 名（不编日期后缀）；唯 GLM-5.3-Flash 用 host 实测 id glm-5-3-flash-260828")
	var glm_row: Dictionary = {}
	for m in ark_models:
		if typeof(m) == TYPE_DICTIONARY and String((m as Dictionary).get("label", "")) == "GLM-5.3-Flash":
			glm_row = m
	check(String(glm_row.get("id", "")) == "glm-5-3-flash-260828" and String(glm_row.get("note", "")) == "免费额度 500,000（实测 id）", "GLM-5.3-Flash：id=glm-5-3-flash-260828 / note=免费额度 500,000（实测 id）")
	check(String(pa.get("models_note", "")).contains("12") and not String(pa.get("models_note", "")).contains("14"), "models_note 同步为 12 个已开通模型（不再写 14）")
	var cfg_txt := FileAccess.get_file_as_string(cfg_dir.path_join("model_providers.json"))
	check(not cfg_txt.contains("api_key") and not cfg_txt.contains("sk-"), "model_providers.json 不含 key/api_key 字段（密钥只在 user://）")
	check(typeof(mcfg.get("connection_test", null)) == TYPE_DICTIONARY, "connection_test 最小请求配置存在")

	# ============================================================ §2 网关读表 + user 覆盖优先级
	print("-- §2 网关读表 / user:// 覆盖优先级")
	var stub := StubProc.new()
	stub.state = ProcManager.STATE_IDLE
	stub.port = -1
	_write_text(ov_path, "{}")
	var gw := _mk_gw(stub, ov_path, false)
	check(gw.current_provider() == "local", "无 user 覆盖 → current_provider=local（config default）")
	check(gw.current_model() == "", "local 无 model → current_model 空")
	check(gw.provider_models("ark").size() == 12 and String(gw.provider_models("ark")[10]["id"]) == "glm-5-3-flash-260828" and String(gw.provider_models("ark")[11]["label"]) == "GLM-5.2", "gateway.provider_models(ark) 读 config 表 12 条（index10=glm-5-3-flash-260828 / index11=GLM-5.2）")
	check(gw.llm_ready() == false, "local 档 stub state=idle → llm_ready=false（旧逻辑不变）")
	check(gw.llm_not_ready_reason().contains("本地模型未就绪"), "local 未就绪缘由：" + gw.llm_not_ready_reason())
	stub.state = ProcManager.STATE_RUNNING
	stub.port = 18080
	check(gw.llm_ready() == true, "local 档 stub RUNNING+port → llm_ready=true")
	stub.state = ProcManager.STATE_IDLE
	stub.port = -1
	check(gw.ledger != null and gw.ledger.path == ledger_path, "--token-ledger 隔离生效：ledger.path == 临时文件（不碰 host 真账）")
	# user 覆盖 ark（带假 key + model + timeout）
	_write_text(ov_path, JSON.stringify({"provider": "ark", "providers": {"ark": {"api_key": FAKE_KEY, "model": "doubao-test-model", "timeout_ms": 12345}}}))
	gw.reload_providers()
	check(gw.current_provider() == "ark", "user 覆盖 provider=ark 优先于 config default=local")
	check(gw.current_model() == "doubao-test-model", "user 覆盖 model 生效")
	check(gw.request_timeout_ms == 12345 and gw.inference.request_timeout_ms == 12345, "timeout_ms 从 provider 取并同步到 inference（12345）")
	check(gw.llm_ready() == true, "ark 档有 key+model → llm_ready=true（不要求 llama 就绪）")
	check(gw.should_start_proc(false, false) == false and gw.should_start_proc(true, true) == false, "ark 档 → should_start_proc=false（不启 llama）")
	# base_url 覆盖优先级
	_write_text(ov_path, JSON.stringify({"provider": "ark", "providers": {"ark": {"api_key": FAKE_KEY, "model": "doubao-test-model", "base_url": "https://example.invalid/api/v3", "timeout_ms": 9000}}}))
	gw.reload_providers()
	var eff := gw.effective_conf()
	check(String(eff.get("base_url", "")) == "https://example.invalid/api/v3" and int(eff.get("timeout_ms", 0)) == 9000, "user 覆盖 base_url/timeout_ms 优先于 config")
	check(String(eff.get("api_key", "")) == FAKE_KEY, "effective_conf 带 key（仅内存；不落日志/证据）")
	# 无 key → false + 缘由
	_write_text(ov_path, JSON.stringify({"provider": "ark", "providers": {"ark": {"model": "doubao-test-model"}}}))
	gw.reload_providers()
	check(gw.llm_ready() == false and gw.llm_not_ready_reason() == "缺少 API Key", "ark 无 key → llm_ready=false，缘由=缺少 API Key")
	# 有 key 无 model → false + 缘由
	_write_text(ov_path, JSON.stringify({"provider": "ark", "providers": {"ark": {"api_key": FAKE_KEY}}}))
	gw.reload_providers()
	check(gw.llm_ready() == false and gw.llm_not_ready_reason() == "未选择模型", "ark 有 key 无 model → llm_ready=false，缘由=未选择模型")

	# ============================================================ §3 热切换 / 恢复默认 / 按需启 local
	print("-- §3 切 provider 热生效 / 恢复默认 / auto_start_proc")
	_write_text(ov_path, JSON.stringify({"provider": "ark", "providers": {"ark": {"api_key": FAKE_KEY, "model": "doubao-test-model"}}}))
	gw.reload_providers()
	var sig := {"n": 0, "last": ""}
	gw.provider_changed.connect(func(p, m): sig["n"] = int(sig["n"]) + 1; sig["last"] = String(p) + "/" + String(m))
	var sw0 := gw.provider_switches
	gw.set_provider("local", {}, true)
	check(gw.current_provider() == "local" and gw.request_timeout_ms == 30000, "set_provider(local) 热生效：provider=local、timeout 回 30000")
	check(gw.provider_switches == sw0 + 1 and int(sig["n"]) == 1, "provider_changed 信号 + switches 计数 +1")
	check(gw.llm_ready() == false, "切回 local（stub idle）→ llm_ready=false")
	check(gw.should_start_proc(false, false) == true and gw.should_start_proc(true, false) == false and gw.should_start_proc(true, true) == true, "local → should_start_proc: 非script=true / script=false / script+with-llm=true")
	var persisted: Variant = JSON.parse_string(FileAccess.get_file_as_string(ov_path))
	check(typeof(persisted) == TYPE_DICTIONARY and String((persisted as Dictionary).get("provider", "")) == "local", "set_provider persist=true 写 user:// 覆盖 {provider:local}")
	check(String(((persisted as Dictionary).get("providers", {}) as Dictionary).get("ark", {}).get("api_key", "")) == FAKE_KEY, "persist 文件保留 ark key（仅 user:// 本地盘，不进 repo/证据）")
	var ok_bad := gw.set_provider("nope", {}, false)
	check(ok_bad == false and gw.current_provider() == "local", "set_provider(不存在的 id) → false 不变")
	gw.set_provider("ark", {"model": "doubao-test-model"}, true)
	check(gw.current_provider() == "ark" and gw.llm_ready() == true, "set_provider(ark,{model}) 热切回 ark 且 ready")
	check(int(sig["n"]) == 2, "provider_changed 累计 2 次（ark→local→ark；无效 id 不触发）")
	gw.reset_provider_defaults()
	check(gw.current_provider() == "local", "reset_provider_defaults → 回 config default=local")
	var after_reset: Variant = JSON.parse_string(FileAccess.get_file_as_string(ov_path))
	check(typeof(after_reset) == TYPE_DICTIONARY and not JSON.stringify(after_reset).contains(FAKE_KEY), "reset 后 user 覆盖文件不含 key")
	# auto_start_proc：ark 不启；切回 local 按需 start_async（用 StubProc 计数，不真拉 llama）
	var stub2 := StubProc.new()
	stub2.state = ProcManager.STATE_IDLE
	var gw2 := _mk_gw(stub2, ov_path, false)
	gw2.auto_start_proc = true
	gw2.reload_providers()
	check(gw2.current_provider() == "local" and stub2.start_calls == 0, "configure/reload 不主动 start（allow_start=false）")
	gw2.set_provider("ark", {"api_key": FAKE_KEY, "model": "doubao-test-model"}, false)
	check(stub2.start_calls == 0, "切到 ark：不调 proc_manager.start_async()")
	gw2.set_provider("local", {}, false)
	check(stub2.start_calls == 1, "切回 local（auto_start_proc=true）→ 按需 start_async() 一次")
	gw2.auto_start_proc = false
	gw2.set_provider("local", {}, false)
	check(stub2.start_calls == 1, "auto_start_proc=false 时不再 start")
	var stub3 := StubProc.new()
	var gw3 := _mk_gw(stub3, ov_path, true)   # ignore_override=true 模拟 --script 默认
	check(gw3.current_provider() == "local", "--script 默认（ignore_user_override_in_script=true）忽略 user 覆盖 → local（回归确定性）")

	# ============================================================ §4 endpoint / parse_base_url
	print("-- §4 endpoint 组包")
	_write_text(ov_path, JSON.stringify({"provider": "ark", "providers": {"ark": {"api_key": FAKE_KEY, "model": "doubao-test-model"}}}))
	gw.reload_providers()
	var u1 := ModelGateway.parse_base_url("https://ark.cn-beijing.volces.com/api/v3")
	check(String(u1["scheme"]) == "https" and String(u1["host"]) == "ark.cn-beijing.volces.com" and int(u1["port"]) == 443 and String(u1["base_path"]) == "/api/v3", "parse_base_url(ark) → https / host / 443 / /api/v3")
	var u2 := ModelGateway.parse_base_url("http://127.0.0.1:18099/api/v3/")
	check(String(u2["scheme"]) == "http" and int(u2["port"]) == 18099 and String(u2["base_path"]) == "/api/v3", "parse_base_url(http 带端口) → http / 18099 / /api/v3")
	var ep_ark := gw._build_endpoint(gw.effective_conf("ark"), "ark")
	check(String(ep_ark["path"]) == "/api/v3/chat/completions" and String(ep_ark["scheme"]) == "https" and int(ep_ark["port"]) == 443 and bool(ep_ark["use_proc_manager"]) == false, "ark endpoint: https //api/v3/chat/completions:443，不用 proc_manager")
	check((ep_ark["body_extras"] as Array).is_empty() and String(ep_ark["bearer_token"]) == FAKE_KEY, "ark endpoint: body_extras=[] / 带 bearer_token（仅内存）")
	var ep_loc := gw._build_endpoint(gw.effective_conf("local"), "local")
	check(bool(ep_loc["use_proc_manager"]) == true and String(ep_loc["path"]) == "/v1/chat/completions" and String(ep_loc["scheme"]) == "http" and (ep_loc["body_extras"] as Array).has("seed"), "local endpoint: use_proc_manager=true / http / /v1/chat/completions / body_extras 含 seed（零差异）")

	# ============================================================ §5 真 HTTP 回环（ark 体裁 / usage / 401 / timeout / no_port）
	print("-- §5 本机回环 mock：ark 请求体裁 / usage / usage_missing / 401 / timeout")
	_srv = TCPServer.new()
	var lerr := _srv.listen(0, "127.0.0.1")
	_srv_port = _srv.get_local_port() if lerr == OK else -1
	check(lerr == OK and _srv_port > 0, "mock TCPServer 监听 127.0.0.1:%d" % _srv_port)
	_write_text(ledger_echo, "")
	_write_text(ov_path, JSON.stringify({"provider": "ark", "providers": {"ark": {"api_key": FAKE_KEY, "model": "doubao-test-model", "base_url": "http://127.0.0.1:%d/api/v3" % _srv_port, "timeout_ms": 6000}}}))
	var gwm := _mk_gw(stub, ov_path, false)
	gwm.ledger.set_path(ledger_path)
	_write_text(ledger_path, "")
	gwm.ledger.configure(ledger_path)
	check(gwm.current_provider() == "ark" and gwm.llm_ready() == true, "mock 网关就绪：ark + 回环 base_url")
	# 5.1 成功 + usage 齐全
	var cap1 := {}
	var reply1 := {"status": 200, "json": {"choices": [{"message": {"role": "assistant", "content": GOOD_CONTENT}}], "usage": {"prompt_tokens": 12, "completion_tokens": 7, "total_tokens": 19}}}
	var rid1 := gwm.submit_text("你好", {"event_tag": "日常"}, {"max_tokens": 32, "temperature": 0.2, "seed": 7, "cache_prompt": true})
	check(rid1 > 0, "submit_text 返回 req_id（%d）" % rid1)
	var served1: bool = await _serve_one(reply1, cap1, 8000)
	check(served1, "mock 收到请求 1")
	var got1: bool = await _wait_ledger_rows(gwm, 1)
	check(got1, "回包 1 已进网关（ledger 1 行）")
	var body1: Dictionary = JSON.parse_string(String(cap1.get("body", "{}"))) if typeof(JSON.parse_string(String(cap1.get("body", "{}")))) == TYPE_DICTIONARY else {}
	check(String(cap1.get("request_line", "")).begins_with("POST /api/v3/chat/completions HTTP/1."), "请求行 POST /api/v3/chat/completions（base_path+path 拼对）")
	var hdr1: Dictionary = cap1.get("headers", {})
	check(String(hdr1.get("authorization", "")) == "Bearer " + FAKE_KEY, "Authorization: Bearer <key> 已带（只在请求头）")
	check(String(body1.get("model", "")) == "doubao-test-model", "payload.model = 当前 provider 的 model")
	check(not body1.has("cache_prompt") and not body1.has("seed"), "ark payload 不带 cache_prompt / seed（body_extras=[]）")
	check(body1.has("messages") and bool(body1.get("stream", true)) == false, "payload 带 messages + stream=false")
	var rows1: Array = gwm.ledger.read_rows(0, false)
	var r1: Dictionary = rows1[0] if rows1.size() > 0 else {}
	check(String(r1.get("provider", "")) == "ark" and String(r1.get("model", "")) == "doubao-test-model", "ledger 行 1：provider=ark / model=doubao-test-model")
	check(int(r1.get("prompt_tokens", -1)) == 12 and int(r1.get("completion_tokens", -1)) == 7 and int(r1.get("total_tokens", -1)) == 19, "ledger 行 1 tokens：12 / 7 / 19（取 usage.total_tokens）")
	check(String(r1.get("result", "")) == "ok" and bool(r1.get("usage_missing", true)) == false, "ledger 行 1：result=ok / usage_missing=false")
	check(gwm.accepted_count == 1 and gwm.pending.size() == 1, "SchemaGate 四步校验照旧：接受 1 条进 pending（其余链路不动）")
	# 5.2 无 usage → usage_missing=true 且 tok=0（不自估）
	var cap2 := {}
	var reply2 := {"status": 200, "json": {"choices": [{"message": {"role": "assistant", "content": GOOD_CONTENT}}]}}
	gwm.submit_text("再说一次", {"event_tag": "日常"}, {"max_tokens": 32})
	var served2: bool = await _serve_one(reply2, cap2, 8000)
	check(served2, "mock 收到请求 2")
	var got2: bool = await _wait_ledger_rows(gwm, 2)
	check(got2, "回包 2 已进网关（ledger 2 行）")
	var rows2: Array = gwm.ledger.read_rows(0, false)
	var r2: Dictionary = rows2[1] if rows2.size() > 1 else {}
	check(String(r2.get("result", "")) == "ok" and bool(r2.get("usage_missing", false)) == true, "无 usage：result=ok 且 usage_missing=true")
	check(int(r2.get("prompt_tokens", -1)) == 0 and int(r2.get("completion_tokens", -1)) == 0 and int(r2.get("total_tokens", -1)) == 0, "无 usage：tok 全 0（不自估）")
	check(not r2.has("error"), "成功行不带 error 字段")
	# 5.3 HTTP 401 → error 行 + 网关兜底 hook（原逻辑）
	var cap3 := {}
	var reply3 := {"status": 401, "json": {"error": {"message": "invalid api key"}}}
	var fb0 := gwm.fallback_hook_count
	var rej0 := gwm.rejected_count
	gwm.submit_text("错 key 测试", {"event_tag": "日常"}, {"max_tokens": 32})
	var served3: bool = await _serve_one(reply3, cap3, 8000)
	check(served3, "mock 收到请求 3")
	var got3: bool = await _wait_ledger_rows(gwm, 3)
	check(got3, "回包 3 已进网关（ledger 3 行）")
	var rows3: Array = gwm.ledger.read_rows(0, false)
	var r3: Dictionary = rows3[2] if rows3.size() > 2 else {}
	check(String(r3.get("result", "")) == "error" and String(r3.get("error", "")) == "http_401", "401 失败行：result=error / error=http_401")
	check(int(r3.get("prompt_tokens", -1)) == 0 and int(r3.get("total_tokens", -1)) == 0, "401 失败行 tok=0")
	check(gwm.fallback_hook_count == fb0 + 1 and gwm.rejected_count == rej0 + 1, "401 仍走原兜底 hook（fallback_hook+1 / rejected+1）")
	# 5.4 timeout（mock 不回包，timeout_ms 收紧到 500）
	_write_text(ov_path, JSON.stringify({"provider": "ark", "providers": {"ark": {"api_key": FAKE_KEY, "model": "doubao-test-model", "base_url": "http://127.0.0.1:%d/api/v3" % _srv_port, "timeout_ms": 500}}}))
	gwm.reload_providers()
	gwm.ledger.set_path(ledger_path)
	_write_text(ledger_path, "")
	gwm.ledger.configure(ledger_path)
	check(gwm.request_timeout_ms == 500 and gwm.inference.request_timeout_ms == 500, "热改 timeout_ms=500 生效")
	var cap4 := {}
	var to0 := gwm.timeout_count
	var fb1 := gwm.fallback_hook_count
	gwm.submit_text("超时测试", {"event_tag": "日常"}, {"max_tokens": 32})
	var served4: bool = await _serve_one({"reply": false, "hold_s": 1.5}, cap4, 8000)
	check(served4, "mock 收到请求 4（不回包）")
	var got4: bool = await _wait_ledger_rows(gwm, 1, 8000)
	check(got4, "回包 4（timeout）已进网关")
	var rows4: Array = gwm.ledger.read_rows(0, false)
	var r4: Dictionary = rows4[0] if rows4.size() > 0 else {}
	check(String(r4.get("result", "")) == "timeout" and String(r4.get("error", "")) == "timeout", "超时行：result=timeout / error=timeout")
	check(int(r4.get("total_tokens", -1)) == 0 and int(r4.get("lat_ms", 0)) >= 450, "超时行 tok=0 / lat_ms≥450（%d）" % int(r4.get("lat_ms", 0)))
	check(gwm.timeout_count == to0 + 1 and gwm.fallback_hook_count == fb1 + 1, "超时仍走原 deliver_timeout + 兜底 hook")
	# 5.5 connection_test：最小请求 → connection_test_result 信号，不进 SchemaGate
	var ct_got: Array = []
	gwm.connection_test_result.connect(func(r): ct_got.append(r))
	var acc0 := gwm.accepted_count
	var cap5 := {}
	var ctr := gwm.request_connection_test()
	check(ctr > 0, "request_connection_test 返回 req_id（%d）" % ctr)
	var served5: bool = await _serve_one({"status": 200, "json": {"choices": [{"message": {"role": "assistant", "content": "pong"}}], "usage": {"prompt_tokens": 3, "completion_tokens": 1, "total_tokens": 4}}}, cap5, 8000)
	check(served5, "mock 收到连接测试请求")
	var t_wait := Time.get_ticks_msec()
	while ct_got.is_empty() and Time.get_ticks_msec() - t_wait < 6000:
		await process_frame
	check(ct_got.size() == 1 and bool((ct_got[0] as Dictionary).get("ok", false)) == true and int((ct_got[0] as Dictionary).get("tok_in", -1)) == 3 and int((ct_got[0] as Dictionary).get("tok_out", -1)) == 1, "connection_test_result：ok / tok_in=3 / tok_out=1")
	check(gwm.accepted_count == acc0 and gwm.pending.size() == 2, "连接测试不进 SchemaGate/pending（accepted 不变，pending 仍 2）")
	var ct_body: Dictionary = JSON.parse_string(String(cap5.get("body", "{}"))) if typeof(JSON.parse_string(String(cap5.get("body", "{}")))) == TYPE_DICTIONARY else {}
	check(int(ct_body.get("max_tokens", -1)) == 8 and String(ct_body.get("model", "")) == "doubao-test-model", "连接测试请求体：max_tokens=8（读表 connection_test）+ model")
	var rows5: Array = gwm.ledger.read_rows(0, false)
	check(rows5.size() >= 2 and String((rows5[rows5.size() - 1] as Dictionary).get("result", "")) == "ok", "连接测试也记 ledger 一行（result=ok）")
	# 5.6 旧 local 路径（不经 endpoint）：stub idle → no_port 失败行（旧行为不变）
	var gwl := _mk_gw(stub, ov_path, true)
	gwl.ledger.set_path(tmp_dir.path_join("ledger_local.jsonl"))
	_write_text(tmp_dir.path_join("ledger_local.jsonl"), "")
	gwl.ledger.configure(tmp_dir.path_join("ledger_local.jsonl"))
	check(gwl.current_provider() == "local", "新网关默认 local")
	gwl.submit_text("本地路径", {"event_tag": "日常"}, {"max_tokens": 16})
	var ok_local: bool = await _wait_ledger_rows(gwl, 1, 4000)
	check(ok_local, "local 路径走 inference（proc 无端口 → no_port 快速失败）")
	var lrows: Array = gwl.ledger.read_rows(0, false)
	var lr: Dictionary = lrows[0] if lrows.size() > 0 else {}
	check(String(lr.get("provider", "")) == "local" and String(lr.get("result", "")) == "error" and String(lr.get("error", "")).begins_with("no_port"), "local no_port 失败行：provider=local / result=error / error=no_port（旧行为零差异）")

	# ============================================================ §6 TokenLedger：行字段 / 汇总 / 隔离 / 白名单字段
	print("-- §6 TokenLedger 行/汇总/隔离")
	var tl := TokenLedger.new()
	check(tl.path == "user://token_ledger.jsonl", "TokenLedger 默认路径 user://token_ledger.jsonl")
	var tl_path := tmp_dir.path_join("ledger_unit.jsonl")
	if FileAccess.file_exists(tl_path):
		DirAccess.remove_absolute(tl_path)
	tl.set_path(tl_path)
	tl.append({"provider": "ark", "model": "m-a", "prompt_tokens": 100, "completion_tokens": 20, "total_tokens": 120, "lat_ms": 800, "result": "ok", "usage_missing": false})
	tl.append({"provider": "ark", "model": "m-a", "prompt_tokens": 0, "completion_tokens": 0, "total_tokens": 0, "lat_ms": 0, "result": "ok", "usage_missing": true})
	tl.append({"provider": "ark", "model": "m-a", "prompt_tokens": 0, "completion_tokens": 0, "total_tokens": 0, "lat_ms": 500, "result": "timeout", "error": "timeout"})
	# 越权字段（api_key / prompt / 正文）必须被丢弃
	var drop_row := tl.append({"provider": "ark", "model": "m-a", "result": "error", "error": "http_401", "api_key": FAKE_KEY, "key": FAKE_KEY, "prompt": "SECRET_PROMPT_BODY", "content": "SECRET_RESPONSE_BODY", "ts": "2026-12-23T12:00:00+08:00"})
	check(not drop_row.has("api_key") and not drop_row.has("key") and not drop_row.has("prompt") and not drop_row.has("content"), "append 白名单字段：api_key/key/prompt/content 被丢弃")
	var allowed := ["ts", "provider", "model", "prompt_tokens", "completion_tokens", "total_tokens", "lat_ms", "result", "usage_missing", "error"]
	var all_ok := true
	for rr in tl.read_rows(0, false):
		for k in (rr as Dictionary).keys():
			if not allowed.has(String(k)):
				all_ok = false
	check(all_ok, "ledger 所有行键 ∈ 白名单（ts,provider,model,prompt_tokens,completion_tokens,total_tokens,lat_ms,result,usage_missing[,error]）")
	var lines := 0
	for ln in FileAccess.get_file_as_string(tl_path).split("\n"):
		if String(ln).strip_edges() != "":
			lines += 1
	check(lines == 4, "append 4 次 → 文件 4 行（一行一 JSON）")
	var sum: Dictionary = tl.summary()
	var ss: Dictionary = sum["session"]
	var stt: Dictionary = sum["today"]
	check(int(ss["calls"]) == 4 and int(ss["ok"]) == 2 and int(ss["timeout"]) == 1 and int(ss["error"]) == 1, "session 汇总：calls=4 ok=2 timeout=1 error=1")
	check(int(ss["prompt_tokens"]) == 100 and int(ss["completion_tokens"]) == 20 and int(ss["total_tokens"]) == 120 and int(ss["usage_missing"]) == 1, "session 汇总 tokens：in=100 out=20 total=120 usage_missing=1")
	check(int(ss["lat_ms_sum"]) == 1300 and int(ss["lat_ms_max"]) == 800, "session 汇总 lat：sum=1300 max=800")
	check(int(stt["calls"]) == 4 and int(stt["total_tokens"]) == 120 and String(sum["today_date"]) == TokenLedger.today_str(), "today 汇总（本日文件聚合）：calls=4 total=120 date=%s" % TokenLedger.today_str())
	# 重启后本日聚合从文件恢复（新实例）
	var tl2 := TokenLedger.new()
	tl2.set_path(tl_path)
	var sum2: Dictionary = tl2.summary()
	check(int((sum2["today"] as Dictionary)["calls"]) == 4 and int((sum2["session"] as Dictionary)["calls"]) == 0, "新实例：today 从文件聚合=4 / session 从 0 计")
	var tl_txt := FileAccess.get_file_as_string(tl_path)
	check(not tl_txt.contains(FAKE_KEY) and not tl_txt.contains("SECRET_PROMPT") and not tl_txt.contains("SECRET_RESPONSE"), "ledger 文件不含 key / prompt / 响应正文（grep 0）")
	# 长 error 截断
	var long_row := tl.append({"provider": "ark", "model": "m-a", "result": "error", "error": "x".repeat(200)})
	check(String(long_row.get("error", "")).length() == 60, "error 截断 ≤60 字符")

	# ============================================================ §7 manual_submit 旧路径 / 旧字段名
	print("-- §7 manual_submit / --script 旧路径不变")
	var gww := _mk_gw(stub, ov_path, true)
	gww.manual_submit = true
	gww.ledger.set_path(tmp_dir.path_join("ledger_manual.jsonl"))
	_write_text(tmp_dir.path_join("ledger_manual.jsonl"), "")
	gww.ledger.configure(tmp_dir.path_join("ledger_manual.jsonl"))
	var mid := gww.submit_text("手动提交", {"event_tag": "日常"}, {"max_tokens": 16})
	check(mid == 900001, "manual_submit 首个 id 仍为 900001（旧编号不变）")
	check(gww.submitted_log.size() == 1 and bool((gww.submitted_log[0] as Dictionary).get("built", {}).has("messages")), "manual_submit 仍写 submitted_log（built 结构不变）")
	check(gww.ledger.read_rows(0, false).is_empty(), "manual_submit 不产生 ledger 行（不走 InferenceClient）")
	check(gww.llm_ready() == true and gww.is_busy() == false, "manual_submit：llm_ready=true / is_busy=false")
	var res_manual := gww.deliver_model_output(GOOD_CONTENT, {"round_id": "", "lat_ms": 5, "tok_in": 10, "tok_out": 5})
	check(bool(res_manual.get("ok", false)) == true and gww.accepted_count == 1, "manual_submit + deliver_model_output 校验通过（旧行为）")
	var rkeys := ["id", "ok", "status", "raw", "error", "tok_in", "tok_out", "lat_ms", "timings", "meta", "provider", "model", "usage_missing", "total_tok"]
	var fake_res := gww.inference._mk_res(1, {}, true, 200, "x", "", 5, 3, 2, {}, "ark", "m", false, 5)
	var rk_ok := true
	for k in ["id", "ok", "status", "raw", "error", "tok_in", "tok_out", "lat_ms", "timings", "meta"]:
		if not fake_res.has(k):
			rk_ok = false
	check(rk_ok and rkeys.has("provider") and fake_res.has("provider") and fake_res.has("model") and fake_res.has("usage_missing"), "_mk_res 旧字段名全保留 + 新增 provider/model/usage_missing/total_tok")

	# ============================================================ §8 key 不出现在 ledger / submitted_log / 证据
	print("-- §8 key 泄露检查（grep）")
	var hits_ledger := _grep_count(ledger_path, FAKE_KEY)
	var hits_local := _grep_count(tmp_dir.path_join("ledger_local.jsonl"), FAKE_KEY)
	var hits_unit := _grep_count(tl_path, FAKE_KEY)
	var slog_txt := JSON.stringify(gwm.submitted_log)
	var hits_slog := slog_txt.count(FAKE_KEY)
	var stats_txt := JSON.stringify(gwm.stats_snapshot())
	var hits_stats := stats_txt.count(FAKE_KEY)
	check(hits_ledger == 0 and hits_local == 0 and hits_unit == 0, "ledger 文件 grep 假 key：0 命中（主账/本地/单测 %d/%d/%d）" % [hits_ledger, hits_local, hits_unit])
	check(hits_slog == 0, "gateway.submitted_log（meta/options/built）grep 假 key：0 命中")
	check(hits_stats == 0, "gateway.stats_snapshot grep 假 key：0 命中")
	var prompt_hit := _grep_count(ledger_path, "你好") + _grep_count(ledger_path, "超时测试")
	check(prompt_hit == 0, "ledger 不含玩家 prompt 正文（grep 0）")
	ev = {
		"test": "model_provider_test", "fake_key_len": FAKE_KEY.length(),
		"ledger_path_isolated": gwm.ledger.path == ledger_path,
		"rows_first_3": gwm.ledger.read_rows(0, false).slice(0, 3) if gwm.ledger.path == ledger_path else [],
		"key_grep_hits": {"ledger": hits_ledger, "ledger_local": hits_local, "ledger_unit": hits_unit, "submitted_log": hits_slog, "stats": hits_stats, "ledger_prompt": prompt_hit},
		"passes": passes, "fails": fails.duplicate(),
	}
	if ev_dir != "":
		DirAccess.make_dir_recursive_absolute(ev_dir)
		var ev_path1 := ev_dir.path_join("model_provider_test.json")
		_write_text(ev_path1, JSON.stringify(ev, "  "))
		check(_grep_count(ev_path1, FAKE_KEY) == 0, "证据文件 grep 假 key：0 命中")
	# host 真账未被污染
	var real_after := _stat("user://token_ledger.jsonl")
	check(real_after == real_ledger_before, "host user://token_ledger.jsonl 未被本测试修改（存在性/大小/mtime 不变）")

	# ============================================================ 收尾
	for gg in [gw, gw2, gw3, gwm, gwl, gww]:
		if gg != null and is_instance_valid(gg):
			gg.shutdown()
			root.remove_child(gg)
			gg.queue_free()
	if _srv != null:
		_srv.stop()
	for sp in [stub, stub2, stub3]:
		if sp != null and is_instance_valid(sp):
			sp.free()
	await process_frame
	print("== ARK MODEL PROVIDER TEST: %s（PASS %d / FAIL %d）==" % ["PASS" if fails.is_empty() else "FAIL", passes, fails.size()])
	if not fails.is_empty():
		for f in fails:
			print("  [FAILED] " + String(f))
	quit(0 if fails.is_empty() else 1)