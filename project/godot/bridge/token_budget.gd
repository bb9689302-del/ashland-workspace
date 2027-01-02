class_name TokenBudget
extends RefCounted
## S0 token 预算（WP4）：数字唯一来源 runtime_manifest.json::token_budget；估算系数取 action_schema.json::token_estimator。
## 估算口径保守（CJK 1.5 token/字，与 cheat_sheet 的保守估算一致），用于输入侧按 input_hard_cap=668 预留截断。

static var _loaded: bool = false
static var _budget: Dictionary = {}
static var _est: Dictionary = {}

static func default_config_dir() -> String:
	# WP10：导出包（exe 同目录）与 editor 调试统一走 ProcManager.default_project_dir()
	return ProcManager.default_project_dir().path_join("config")

static func configure(config_dir: String = "") -> bool:
	var d := config_dir if config_dir != "" else default_config_dir()
	_budget = {}
	_est = {}
	_loaded = false
	var mp := d.path_join("runtime_manifest.json")
	if FileAccess.file_exists(mp):
		var mj: Variant = JSON.parse_string(FileAccess.get_file_as_string(mp))
		if typeof(mj) == TYPE_DICTIONARY and typeof(mj.get("token_budget", null)) == TYPE_DICTIONARY:
			_budget = mj["token_budget"]
	var sp := d.path_join("action_schema.json")
	if FileAccess.file_exists(sp):
		var sj: Variant = JSON.parse_string(FileAccess.get_file_as_string(sp))
		if typeof(sj) == TYPE_DICTIONARY and typeof(sj.get("token_estimator", null)) == TYPE_DICTIONARY:
			_est = sj["token_estimator"]
	_loaded = not _budget.is_empty()
	return _loaded

static func _ensure() -> void:
	if not _loaded:
		configure()

static func value(key: String, fallback: int = 0) -> int:
	_ensure()
	return int(_budget.get(key, fallback))

static func input_hard_cap() -> int:
	return value("input_hard_cap", 668)

static func output_max() -> int:
	return value("output_max", 256)

static func window() -> int:
	return value("window", 1024)

static func s0_input_total() -> int:
	return value("s0_input_total", 580)

## 保守估算字符串 token 数（向上取整）
static func estimate(text: String) -> int:
	_ensure()
	var cjk := float(_est.get("cjk_tokens_per_char", 1.5))
	var asc := float(_est.get("ascii_tokens_per_char", 0.35))
	var oth := float(_est.get("other_tokens_per_char", 1.0))
	var n := 0.0
	for i in text.length():
		var c := text.unicode_at(i)
		if c >= 0x2E80:
			n += cjk
		elif c < 128:
			n += asc
		else:
			n += oth
	return int(ceil(n))