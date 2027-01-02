class_name ResourceNames
extends RefCounted
## 资源/实体显示名唯一读取口（WP4 收口）：只读 project/config/resource_names.json，脚本与测试不许再硬编码资源显示名。
## 美术方向改 Gemini 规范后，GLM《S0 资源名词表》到达只需改那一个 JSON（names / entities / anchors）。

static var _data: Dictionary = {}
static var _loaded_path: String = ""

## 默认：ProcManager.default_project_dir()/config/resource_names.json（WP10：editor=project/config；导出包=exe 同目录/config）
static func default_path() -> String:
	return ProcManager.default_project_dir().path_join("config").path_join("resource_names.json")

static func _ensure_loaded() -> void:
	if not _data.is_empty():
		return
	load_from(default_path())

## 测试/显式指定路径用；同时清空缓存
static func load_from(path: String) -> bool:
	_data = {}
	_loaded_path = path
	if not FileAccess.file_exists(path):
		push_error("ResourceNames: 找不到 %s" % path)
		return false
	var txt := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(txt)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("ResourceNames: 解析失败 %s" % path)
		return false
	_data = parsed
	return true

static func reload() -> bool:
	_data = {}
	_ensure_loaded()
	return not _data.is_empty()

static func source_path() -> String:
	_ensure_loaded()
	return _loaded_path

static func _section(key: String) -> Dictionary:
	_ensure_loaded()
	var v: Variant = _data.get(key, {})
	if typeof(v) == TYPE_DICTIONARY:
		return v
	return {}

## 资源/物品/快捷栏通用显示名（tree/rock/grass/threat/wood/stone/flint/torch/campfire/berry/empty）
static func display(key: String) -> String:
	var n := _section("names")
	return String(n.get(key, key))

## 实体 ID → 显示名；表里没有该 ID 时退回 subkind 的显示名
static func entity_label(entity_id: String, subkind: String = "") -> String:
	var ents := _section("entities")
	if ents.has(entity_id):
		return String(ents[entity_id])
	if subkind != "":
		return display(subkind)
	return entity_id

## 场景锚点显示名（如 home_point）
static func anchor_label(anchor_key: String) -> String:
	var a := _section("anchors")
	return String(a.get(anchor_key, anchor_key))

## HUD 快捷栏格标签（与 display 同表）
static func hotbar_label(key: String) -> String:
	return display(key)

static func names_table() -> Dictionary:
	return _section("names").duplicate()

static func entities_table() -> Dictionary:
	return _section("entities").duplicate()

static func anchors_table() -> Dictionary:
	return _section("anchors").duplicate()