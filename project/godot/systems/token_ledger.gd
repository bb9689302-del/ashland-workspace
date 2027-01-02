class_name TokenLedger
extends RefCounted
## S0 · Ark-A1：Token 流水账（user://token_ledger.jsonl，一行一 JSON）。
## 行字段固定：ts, provider, model, prompt_tokens, completion_tokens, total_tokens, lat_ms, result(ok/timeout/error), usage_missing[, error]
## **绝不写入**：API Key、prompt 正文、响应正文、请求头。只在主线程写（网关 _on_response 单点调用）。
## 失败/超时也记一行：tok=0、result=timeout|error、error=短码（≤60 字符）。
## 汇总：session = 本会话内存累计；today = 启动时读本日行聚合 + 每次追加同步。
## 测试隔离：--token-ledger=<path>（启动参数）或 set_path(path)；默认 user://token_ledger.jsonl。

const DEFAULT_PATH := "user://token_ledger.jsonl"
const RESULT_OK := "ok"
const RESULT_TIMEOUT := "timeout"
const RESULT_ERROR := "error"
const ERROR_MAX_CHARS := 60
const MIN_PER_HOUR := 60

var path: String = DEFAULT_PATH
var write_error: String = ""

var _session: Dictionary = {}
var _today: Dictionary = {}
var _today_date: String = ""
var _today_loaded: bool = false

func _init() -> void:
	_session = _blank()
	_today = _blank()
	_today_date = today_str()

static func _blank() -> Dictionary:
	return {
		"calls": 0, "ok": 0, "timeout": 0, "error": 0,
		"prompt_tokens": 0, "completion_tokens": 0, "total_tokens": 0,
		"usage_missing": 0, "lat_ms_sum": 0, "lat_ms_max": 0,
	}

static func today_str() -> String:
	return Time.get_date_string_from_system(false)

func set_path(p: String) -> void:
	path = p if p != "" else DEFAULT_PATH
	write_error = ""
	_session = _blank()
	_today = _blank()
	_today_date = today_str()
	_today_loaded = false
	_ensure_today_loaded()

func configure(p: String = "") -> void:
	set_path(p)
	_ensure_today_loaded()

func _iso_now() -> String:
	var local := Time.get_datetime_string_from_system(false, false)
	var bias := int(Time.get_time_zone_from_system().get("bias", 0))
	var sign_s := "+" if bias >= 0 else "-"
	var ab := absi(bias)
	return "%s%s%02d:%02d" % [local, sign_s, int(ab / MIN_PER_HOUR), ab % MIN_PER_HOUR]

func _ensure_today_loaded() -> void:
	var d := today_str()
	if _today_loaded and d == _today_date:
		return
	_today_date = d
	_today = _blank()
	_today_loaded = true
	if not FileAccess.file_exists(path):
		return
	for row in read_rows(0, true):
		_accum(_today, row)

static func _accum(agg: Dictionary, row: Dictionary) -> void:
	agg["calls"] = int(agg["calls"]) + 1
	match String(row.get("result", "")):
		"ok":
			agg["ok"] = int(agg["ok"]) + 1
		"timeout":
			agg["timeout"] = int(agg["timeout"]) + 1
		_:
			agg["error"] = int(agg["error"]) + 1
	agg["prompt_tokens"] = int(agg["prompt_tokens"]) + int(row.get("prompt_tokens", 0))
	agg["completion_tokens"] = int(agg["completion_tokens"]) + int(row.get("completion_tokens", 0))
	agg["total_tokens"] = int(agg["total_tokens"]) + int(row.get("total_tokens", 0))
	if bool(row.get("usage_missing", false)):
		agg["usage_missing"] = int(agg["usage_missing"]) + 1
	var lat := int(row.get("lat_ms", 0))
	agg["lat_ms_sum"] = int(agg["lat_ms_sum"]) + lat
	if lat > int(agg["lat_ms_max"]):
		agg["lat_ms_max"] = lat

## 追加一行（白名单字段；多余字段一律丢弃）。返回实际写入的行字典。
func append(entry: Dictionary) -> Dictionary:
	var pt := maxi(0, int(entry.get("prompt_tokens", 0)))
	var ct := maxi(0, int(entry.get("completion_tokens", 0)))
	var tt := maxi(0, int(entry.get("total_tokens", pt + ct)))
	var res := String(entry.get("result", RESULT_OK))
	if res != RESULT_OK and res != RESULT_TIMEOUT and res != RESULT_ERROR:
		res = RESULT_ERROR
	var row := {
		"ts": String(entry.get("ts", _iso_now())),
		"provider": String(entry.get("provider", "")),
		"model": String(entry.get("model", "")),
		"prompt_tokens": pt,
		"completion_tokens": ct,
		"total_tokens": tt,
		"lat_ms": maxi(0, int(entry.get("lat_ms", 0))),
		"result": res,
		"usage_missing": bool(entry.get("usage_missing", false)),
	}
	var err := String(entry.get("error", ""))
	if err != "":
		row["error"] = err.substr(0, ERROR_MAX_CHARS)
	_ensure_today_loaded()
	var line := JSON.stringify(row)
	var fh: FileAccess = null
	if FileAccess.file_exists(path):
		fh = FileAccess.open(path, FileAccess.READ_WRITE)
		if fh != null:
			fh.seek_end()
	else:
		fh = FileAccess.open(path, FileAccess.WRITE)
	if fh == null:
		write_error = "open_failed_%d" % FileAccess.get_open_error()
	else:
		fh.store_line(line)
		fh.close()
		write_error = ""
	_accum(_session, row)
	_accum(_today, row)
	return row

## 汇总：{path, today_date, session:{...}, today:{...}, write_error}
func summary() -> Dictionary:
	_ensure_today_loaded()
	return {
		"path": path,
		"today_date": _today_date,
		"session": _session.duplicate(true),
		"today": _today.duplicate(true),
		"write_error": write_error,
	}

## 清空「本日」行（保留其它日期；重写文件 + 本日汇总归零）。返回删除行数。
func clear_today() -> int:
	_ensure_today_loaded()
	var d := today_str()
	var kept: Array = []
	var removed := 0
	if FileAccess.file_exists(path):
		for ln in FileAccess.get_file_as_string(path).split("\n"):
			var s := String(ln).strip_edges()
			if s == "":
				continue
			var v: Variant = JSON.parse_string(s)
			if typeof(v) == TYPE_DICTIONARY and String((v as Dictionary).get("ts", "")).substr(0, d.length()) == d:
				removed += 1
				continue
			kept.append(s)
		var fh := FileAccess.open(path, FileAccess.WRITE)
		if fh != null:
			for k in kept:
				fh.store_line(String(k))
			fh.close()
	_today = _blank()
	return removed

## 读流水行（today_only=true 只回本日；limit>0 取最近 limit 条）
func read_rows(limit: int = 0, today_only: bool = true) -> Array:
	var out: Array = []
	if not FileAccess.file_exists(path):
		return out
	var d := today_str()
	var lines := FileAccess.get_file_as_string(path).split("\n")
	for ln in lines:
		var s := String(ln).strip_edges()
		if s == "":
			continue
		var v: Variant = JSON.parse_string(s)
		if typeof(v) != TYPE_DICTIONARY:
			continue
		var row: Dictionary = v
		if today_only and String(row.get("ts", "")).substr(0, d.length()) != d:
			continue
		out.append(row)
	if limit > 0 and out.size() > limit:
		out = out.slice(out.size() - limit)
	return out