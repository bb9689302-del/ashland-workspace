class_name FrameworkLogWriter
extends Node
## D3 framework_log（WP2）
## 行格式（施工单 §2.1，JSON Lines，11 字段）：
##   {"ts":"ISO8601","tick":<int>,"stage":"S0","evt":"...","actor":"player|partner|system","target":"<entity_id|null>",
##    "src":"model|macro|pool|rule","tok_in":<int>,"tok_out":<int>,"lat_ms":<int>,"result":"ok|reject|timeout|interrupt"}
## 口径：只追加不覆盖；按天轮转；路径 project/logs/framework_log/YYYY-MM-DD.jsonl；日志不参与推理。

const STAGE := "S0"
const FIELD_ORDER: Array = ["ts", "tick", "stage", "evt", "actor", "target", "src", "tok_in", "tok_out", "lat_ms", "result"]
const EVTS: Array = ["hurt", "hp_low", "threat_touch", "nightfall", "input", "model_call", "action", "fallback", "proc"]
const ACTORS: Array = ["player", "partner", "system"]
const SRCS: Array = ["model", "macro", "pool", "rule"]
const RESULTS: Array = ["ok", "reject", "timeout", "interrupt"]

var log_dir: String = ""
## 仅测试用：覆盖"当天"日期（"YYYY-MM-DD"）；空串 = 用系统本地日期
var date_override: String = ""
## 并发隔离（S0 数据分离 2026-12-23）：非空 = 本次运行只写该绝对路径文件（不按日期轮转）；由用户参数 `--log-file=<abs>` 设置
var fixed_file: String = ""
var lines_written: int = 0
var rejected_rows: int = 0
var write_failures: int = 0
var current_date: String = ""
var current_path: String = ""

var _fd: FileAccess = null
var _fd_date: String = ""

func _ready() -> void:
	apply_user_args()

## 命令行用户参数（`--` 之后）→ 本次运行的日志出口；无参数时一律走正式默认路径 project/logs/framework_log（永不变）
##   --log-file=<abs path>  本次运行只写该文件（测试/并发脚本用）
##   --log-dir=<abs dir>    本次运行写到该目录（仍按天 YYYY-MM-DD.jsonl）
## 日志 11 字段（FIELD_ORDER）/ 枚举校验 / 只追加 语义不变。
func apply_user_args() -> void:
	var lf := user_arg("--log-file=")
	var ld := user_arg("--log-dir=")
	if lf != "":
		fixed_file = lf
		log_dir = lf.get_base_dir()
	elif ld != "":
		fixed_file = ""
		log_dir = ld
	if log_dir == "":
		log_dir = default_dir()

static func user_arg(prefix: String) -> String:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with(prefix) and s.length() > prefix.length():
			return s.substr(prefix.length())
	return ""

static func default_dir() -> String:
	# WP10：project/logs/framework_log（editor：res://.. → project；导出包：exe 同目录 → <stage>/logs/framework_log）
	return ProcManager.default_project_dir().path_join("logs").path_join("framework_log")

## 仅测试用：切换输出目录（会先关闭当前文件；清除 --log-file 固定文件）
func configure(p_dir: String) -> void:
	close()
	fixed_file = ""
	log_dir = p_dir
	current_date = ""
	current_path = ""

func today() -> String:
	if date_override != "":
		return date_override
	var d := Time.get_date_dict_from_system()
	return "%04d-%02d-%02d" % [int(d["year"]), int(d["month"]), int(d["day"])]

static var _last_unix: float = 0.0

static func now_iso8601() -> String:
	# 单次读取时钟再拆秒/毫秒：旧实现先后调 get_datetime_dict_from_system 与 get_unix_time_from_system，
	# 两次读取跨秒时会出现 "43.917Z → 43.000Z" 的回退（run1 第 5649/5650 行）；同时用 _last_unix 保证进程内不回退。
	var unix := Time.get_unix_time_from_system()
	if unix < _last_unix:
		unix = _last_unix
	_last_unix = unix
	var whole := int(floor(unix))
	var ms := int(floor((unix - float(whole)) * 1000.0))
	if ms < 0:
		ms = 0
	if ms > 999:
		ms = 999
	var dt := Time.get_datetime_dict_from_unix_time(whole)
	return "%04d-%02d-%02dT%02d:%02d:%02d.%03dZ" % [int(dt["year"]), int(dt["month"]), int(dt["day"]), int(dt["hour"]), int(dt["minute"]), int(dt["second"]), ms]

func _ensure_open() -> bool:
	var d := today()
	var path: String = fixed_file if fixed_file != "" else log_dir.path_join("%s.jsonl" % d)
	if _fd != null and _fd_date == path:
		return true
	_close_fd()
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f: FileAccess = null
	if FileAccess.file_exists(path):
		# 已存在：读写打开，游标移到末尾 —— 只追加，绝不截断
		f = FileAccess.open(path, FileAccess.READ_WRITE)
	else:
		f = FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		write_failures += 1
		push_error("FrameworkLogWriter: 无法打开 %s（err=%d）" % [path, FileAccess.get_open_error()])
		return false
	f.seek_end()
	_fd = f
	_fd_date = path
	current_date = d
	current_path = path
	return true

func _close_fd() -> void:
	if _fd != null:
		_fd.flush()
		_fd.close()
		_fd = null
		_fd_date = ""

func close() -> void:
	_close_fd()

func _exit_tree() -> void:
	close()

func write_row(evt: String, actor: String, target: String = "", src: String = "rule", tok_in: int = 0, tok_out: int = 0, lat_ms: int = 0, result: String = "ok", tick: int = -1, ts: String = "") -> bool:
	# 枚举校验：非法行不写入（计 rejected_rows）
	if not EVTS.has(evt) or not ACTORS.has(actor) or not SRCS.has(src) or not RESULTS.has(result):
		rejected_rows += 1
		push_error("FrameworkLogWriter: 非法字段 evt=%s actor=%s src=%s result=%s" % [evt, actor, src, result])
		return false
	if not _ensure_open():
		return false
	var row: Dictionary = {
		"ts": ts if ts != "" else now_iso8601(),
		"tick": int(tick if tick >= 0 else Engine.get_process_frames()),
		"stage": STAGE,
		"evt": evt,
		"actor": actor,
		"target": (target if target != "" else null),
		"src": src,
		"tok_in": int(tok_in),
		"tok_out": int(tok_out),
		"lat_ms": int(lat_ms),
		"result": result,
	}
	var text := JSON.stringify(row, "", false)
	# JSON.stringify 不会产生换行；保险起见替换掉任何换行符，保证"一行一条"
	text = text.replace("\r", " ").replace("\n", " ")
	_fd.seek_end()
	_fd.store_line(text)
	_fd.flush()
	lines_written += 1
	return true