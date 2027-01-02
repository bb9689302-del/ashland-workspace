class_name S2ApiConfig
extends Node
## S2.1 全新 API 配置/测试系统（独立于 legacy ModelGateway）。
## 真源：project/config/model_providers.json（只读，不含密钥）；覆盖：user://model_provider.json，
## 格式与 legacy gateway 兼容：{"provider": pid, "providers": {pid: {api_key, model, base_url, timeout_ms}}}。
## 安全：任何 print/流水/证据都不得出现 key 明文，掩码仅末 4 位；TokenLedger 只写白名单字段。

signal test_finished(result: Dictionary)

const REPO_FILE := "model_providers.json"
const DEFAULT_OVERRIDE_PATH := "user://model_provider.json"
const DEFAULT_LEDGER_PATH := "user://token_ledger.jsonl"

var _repo: Dictionary = {}
var _override: Dictionary = {}
var ledger: TokenLedger
var _req: HTTPRequest
var _test_state: Dictionary = {}

func _ready() -> void:
	_repo = _read_repo()
	_override = _read_override()
	ledger = TokenLedger.new()
	var ledger_path := _resolve_arg("token-ledger", DEFAULT_LEDGER_PATH)
	ledger.configure(ledger_path)
	_req = HTTPRequest.new()
	add_child(_req)
	_req.request_completed.connect(_on_request_completed)

func _config_dir() -> String:
	return ProcManager.default_project_dir().path_join("config")

func _read_repo() -> Dictionary:
	var p := _config_dir().path_join(REPO_FILE)
	if not FileAccess.file_exists(p):
		return {}
	var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(p))
	return v as Dictionary if typeof(v) == TYPE_DICTIONARY else {}

func _override_path() -> String:
	return _resolve_arg("user-override", DEFAULT_OVERRIDE_PATH)

func _read_override() -> Dictionary:
	var p := _override_path()
	if not FileAccess.file_exists(p):
		return {}
	var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(p))
	return v as Dictionary if typeof(v) == TYPE_DICTIONARY else {}

func _resolve_arg(key: String, fallback: String) -> String:
	var prefix := "--" + key + "="
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with(prefix):
			return String(a).substr(prefix.length())
	return fallback

# ---- 查询 ----
func providers_list() -> Array:
	return (_repo.get("providers", {}) as Dictionary).keys()

func current_provider() -> String:
	if _override.has("provider"):
		return str(_override["provider"])
	return str(_repo.get("default_provider", ""))

func provider_models(pid: String) -> Array:
	var prov: Dictionary = (_repo.get("providers", {}) as Dictionary).get(pid, {})
	var m: Variant = prov.get("models", [])
	return m as Array if typeof(m) == TYPE_ARRAY else []

func effective_conf(pid: String) -> Dictionary:
	var repo_prov: Dictionary = (_repo.get("providers", {}) as Dictionary).get(pid, {})
	var ov: Dictionary = (_override.get("providers", {}) as Dictionary).get(pid, {})
	var requires_key := bool(repo_prov.get("requires_key", false))
	var conf := {
		"label": str(repo_prov.get("label", pid)),
		"base_url": str(ov.get("base_url", repo_prov.get("base_url", ""))),
		"path": str(repo_prov.get("path", "/chat/completions")),
		"timeout_ms": int(ov.get("timeout_ms", repo_prov.get("timeout_ms", 30000))),
		"requires_key": requires_key,
		"model": str(ov.get("model", "")),
		"api_key": str(ov.get("api_key", "")),
	}
	return conf

func current_model() -> String:
	var conf := effective_conf(current_provider())
	return str(conf.get("model", ""))

func not_ready_reason(pid: String) -> String:
	var conf := effective_conf(pid)
	if str(conf.get("base_url", "")) == "":
		return "no_base_url"
	if bool(conf.get("requires_key", false)) and str(conf.get("api_key", "")) == "":
		return "no_api_key"
	if str(conf.get("model", "")) == "":
		return "no_model"
	if pid == "local":
		return "local_not_started"
	return ""

# ---- 写覆盖（只写 user://，不碰 repo）----
func save_provider(pid: String, opts: Dictionary) -> void:
	if not _override.has("providers"):
		_override["providers"] = {}
	if not (_override["providers"] as Dictionary).has(pid):
		(_override["providers"] as Dictionary)[pid] = {}
	var prov: Dictionary = (_override["providers"] as Dictionary)[pid]
	for k in ["api_key", "model", "base_url", "timeout_ms"]:
		if opts.has(k):
			prov[k] = opts[k]
	_override["provider"] = pid
	_write_override()

func clear_api_key(pid: String) -> void:
	var prov: Dictionary = (_override.get("providers", {}) as Dictionary).get(pid, {})
	prov.erase("api_key")
	_write_override()

func reset_defaults() -> void:
	_override = {}
	if FileAccess.file_exists(_override_path()):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(_override_path()))

func _write_override() -> void:
	var f := FileAccess.open(_override_path(), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(_override))
		f.close()

static func mask_key(k: String) -> String:
	if k == "":
		return ""
	return "••••" + k.substr(maxi(0, k.length() - 4))

# ---- 连接测试 ----
func test_connection(pid: String) -> int:
	var reason := not_ready_reason(pid)
	if reason != "":
		return -1
	var conf := effective_conf(pid)
	var url := str(conf["base_url"]) + str(conf["path"])
	var ct: Dictionary = _repo.get("connection_test", {})
	var body := {
		"model": str(conf["model"]),
		"max_tokens": int(ct.get("max_tokens", 8)),
		"messages": [{"role": "user", "content": str(ct.get("prompt", "ping"))}],
	}
	var headers: Array = []
	if bool(conf.get("requires_key", false)) and str(conf.get("api_key", "")) != "":
		headers.append("Authorization: Bearer " + str(conf["api_key"]))
	_test_state = {"provider": pid, "model": str(conf["model"]), "start": Time.get_ticks_msec()}
	var err := _req.request(url, headers, HTTPClient.METHOD_POST, JSON.stringify(body))
	if err != OK:
		ledger.append({"provider": pid, "model": str(conf["model"]), "result": "error", "error": "request_fail"})
		return -1
	return 0

func _on_request_completed(_result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	var lat := Time.get_ticks_msec() - int(_test_state.get("start", 0))
	var pid := str(_test_state.get("provider", ""))
	var model := str(_test_state.get("model", ""))
	var tok_in := 0
	var tok_out := 0
	var usage_missing := false
	var result := "ok"
	var err_code := ""
	if response_code < 200 or response_code >= 300:
		result = "error"
		err_code = "http_%d" % response_code
	else:
		var parsed: Variant = JSON.parse_string(body.get_string_from_utf8())
		if typeof(parsed) != TYPE_DICTIONARY:
			result = "error"
			err_code = "bad_json"
		else:
			var d: Dictionary = parsed
			var usage: Dictionary = d.get("usage", {})
			if usage.is_empty():
				usage_missing = true
			else:
				tok_in = int(usage.get("prompt_tokens", 0))
				tok_out = int(usage.get("completion_tokens", 0))
			if not d.has("choices"):
				result = "error"
				err_code = "no_choices"
	ledger.append({
		"provider": pid, "model": model,
		"prompt_tokens": tok_in, "completion_tokens": tok_out,
		"total_tokens": tok_in + tok_out, "lat_ms": lat,
		"result": result, "usage_missing": usage_missing, "error": err_code,
	})
	test_finished.emit({"provider": pid, "model": model, "result": result, "lat_ms": lat,
		"tok_in": tok_in, "tok_out": tok_out, "usage_missing": usage_missing, "error": err_code,
		"response_code": response_code})
