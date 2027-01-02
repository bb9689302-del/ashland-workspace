class_name SaveManager
extends RefCounted
## B0 存档地基（A-090-ENG §二 B0 / T-078 #6 放行）：
##   分节清单=难度档 / 自定义标记（persist_key "s2_markers"，B1 注册）/ bond / 中层记忆表 / 追踪列表 / 设置页状态；
##   值由属主系统经 write_section 写入，本管理器不持有任何业务数值（数据分离：默认值真源在 config，存档只存玩家覆写）。
##   口径：schema_version 头；读档失败 / 版本不符 → 丢弃文件数据、各节保持注册时默认值 + push_warning + warns 记录，不崩；
##   写盘节流：dirty 标记 + AUTOSAVE_MIN_INTERVAL_MS 最小间隔（调用方每帧 tick_autosave，内部自行跳过）；退出时终写一次。
##   路径：user://save/s2/（user:// 方案 B 为独立后置单，见 T-078 #5；启用后仅需改 save_dir 常量）。
##   测试隔离：--save-dir=<abs> 用户参数可覆写 save_dir（同 log_writer --log-file 隔离惯例）。

const SAVE_SCHEMA_VERSION := "s2_save/1"
const SAVE_DIR := "user://save/s2"
const SAVE_FILE := "save.json"
## 引擎常量（非业务数值）：自动写盘最小间隔 ms；入 hardcode_whitelist engine 类
const AUTOSAVE_MIN_INTERVAL_MS := 5000

var save_dir: String = SAVE_DIR
var sections: Dictionary = {}   # persist_key -> Dictionary（玩家覆写）
var defaults: Dictionary = {}   # persist_key -> 注册时快照（回退真源）
var dirty: bool = false
var warns: Array = []           # ["bad_json:<path>", "version_mismatch:<got>", "unknown_section:<key>", ...]
var last_save_ms: int = 0
var _never_saved: bool = true
var last_save_result: Dictionary = {}
var _loaded_ms: int = 0

func _init(p_save_dir: String = "") -> void:
	if p_save_dir != "":
		save_dir = p_save_dir
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("--save-dir="):
			save_dir = String(a).substr("--save-dir=".length())

## 注册分节（属主系统在 _ready/init 时调用；data 传默认值快照，deep copy 防引用共享）
func register_section(key: String, data: Dictionary) -> void:
	defaults[key] = (data as Dictionary).duplicate(true)
	if not sections.has(key):
		sections[key] = (data as Dictionary).duplicate(true)

func has_section(key: String) -> bool:
	return sections.has(key)

func section(key: String) -> Dictionary:
	return sections.get(key, {}) as Dictionary

## 属主系统写分节（写后置 dirty；不触发立即落盘——落盘节奏统一走 tick_autosave / 终写）
func write_section(key: String, data: Dictionary) -> void:
	if not defaults.has(key):
		push_warning("save_manager: write_section 未注册节 " + key)
		warns.append("unregistered_write:" + key)
	sections[key] = (data as Dictionary).duplicate(true)
	mark_dirty()

func mark_dirty() -> void:
	dirty = true

## 每帧调用：dirty 且（首次落盘或距上次落盘 ≥ AUTOSAVE_MIN_INTERVAL_MS）才写；返回落盘结果（未落盘返回 {}）
func tick_autosave(now_ms: int) -> Dictionary:
	if not dirty or (not _never_saved and now_ms - last_save_ms < AUTOSAVE_MIN_INTERVAL_MS):
		return {}
	return save_to_disk(now_ms)

## 读档：ok / fresh（首启无档）/ bad_json / version_mismatch。失败一律恢复默认值不崩。
func load_from_disk() -> Dictionary:
	var p := save_dir.path_join(SAVE_FILE)
	if not FileAccess.file_exists(p):
		return {"status": "fresh", "path": p}
	var txt := FileAccess.get_file_as_string(p)
	var v: Variant = JSON.parse_string(txt)
	if typeof(v) != TYPE_DICTIONARY:
		_warn_restore("bad_json:" + p)
		return {"status": "bad_json", "path": p}
	var d: Dictionary = v
	var sv := String(d.get("schema_version", ""))
	if sv != SAVE_SCHEMA_VERSION:
		_warn_restore("version_mismatch:" + (sv if sv != "" else "empty"))
		return {"status": "version_mismatch", "path": p, "got": sv}
	var file_sections: Variant = d.get("sections", null)
	if typeof(file_sections) != TYPE_DICTIONARY:
		_warn_restore("bad_sections:" + p)
		return {"status": "bad_json", "path": p}
	var known := 0
	for k in (file_sections as Dictionary).keys():
		if defaults.has(k):
			sections[k] = ((file_sections as Dictionary)[k] as Dictionary).duplicate(true)
			known += 1
		else:
			warns.append("unknown_section:" + String(k))
	dirty = false
	_loaded_ms = Time.get_ticks_msec()
	return {"status": "ok", "path": p, "sections": known}

## 落盘（写临时文件 → 校验可解析 → 原子改名；失败不抛错，结果进 last_save_result）
func save_to_disk(now_ms: int = Time.get_ticks_msec()) -> Dictionary:
	DirAccess.make_dir_recursive_absolute(save_dir)
	var path := save_dir.path_join(SAVE_FILE)
	var tmp := path + ".tmp"
	var payload := {"schema_version": SAVE_SCHEMA_VERSION, "saved_ms": now_ms, "sections": sections}
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		last_save_result = {"ok": false, "reason": "open_fail", "path": tmp}
		push_warning("save_manager: 写盘失败 open_fail " + tmp)
		return last_save_result
	f.store_string(JSON.stringify(payload, "  ", false))
	f.flush()
	f.close()
	var check: Variant = JSON.parse_string(FileAccess.get_file_as_string(tmp))
	if typeof(check) != TYPE_DICTIONARY:
		DirAccess.remove_absolute(tmp)
		last_save_result = {"ok": false, "reason": "verify_fail", "path": tmp}
		push_warning("save_manager: 写盘校验失败 verify_fail " + tmp)
		return last_save_result
	DirAccess.remove_absolute(path)
	var ren_err := DirAccess.rename_absolute(tmp, path)
	if ren_err != OK:
		last_save_result = {"ok": false, "reason": "rename_fail", "path": path}
		push_warning("save_manager: 改名失败 rename_fail " + path)
		return last_save_result
	dirty = false
	_never_saved = false
	last_save_ms = now_ms
	last_save_result = {"ok": true, "path": path, "sections": sections.keys().size()}
	return last_save_result

func _warn_restore(reason: String) -> void:
	warns.append(reason)
	push_warning("save_manager: " + reason + " → 回退默认值（不崩）")
	restore_defaults()

func restore_defaults() -> void:
	sections = defaults.duplicate(true)
	dirty = false
