class_name TuningOverrides
extends RefCounted

## 全局调校面板 · 运行态数值覆写层（host 指令 2026-12-27 A→B→C 之 C）
## 规则（对齐 host 纪律）：
##   · 只写内存 + user://tuning_overrides.json；不改 config 判据表与 config 真源（56 数据分离照旧）
##   · 缺键 → num() 返回 NAN，调用方回落 config 真源值（缺键不崩；user:// 坏 JSON → 覆写表置空不崩）
##   · 生效：GameTables / EventV0 低层 getter 每帧 / 每 tick 查询 → 实时或下一 tick 生效
##   · 一键恢复默认：reset_all() 清内存字典 + 删 user:// 文件 → 全部回落真源

const SAVE_PATH := "user://tuning_overrides.json"

static var _shared: TuningOverrides = null

## key = 覆写键（与 config 真源路径同名，如 "s0_status.hunger.decay_points_per_s"）→ value = float
var overrides: Dictionary = {}

static func get_shared() -> TuningOverrides:
	if _shared == null:
		_shared = TuningOverrides.new()
		_shared.load_from_user()
	return _shared

## 读取覆写值：命中 → float；未命中 → NAN（调用方回落真源）
static func num(key: String) -> float:
	var sh := get_shared()
	if sh.overrides.has(key):
		return float(sh.overrides[key])
	return NAN

static func has(key: String) -> bool:
	return get_shared().overrides.has(key)

static func set_num(key: String, value: float) -> void:
	get_shared().overrides[key] = value

## 一键恢复默认：清内存 + 删 user:// 文件（文件不存在忽略）
static func reset_all() -> void:
	get_shared().overrides = {}
	if FileAccess.file_exists(SAVE_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))

## 持久化到 user://（失败返回 false，不影响内存覆写继续生效）
static func save_to_user() -> bool:
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(get_shared().overrides))
	f.close()
	return true

## 从 user:// 加载（缺文件 / 坏 JSON → 覆写表为空，不崩）
func load_from_user() -> void:
	overrides = {}
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(SAVE_PATH))
	if typeof(v) == TYPE_DICTIONARY:
		overrides = v
