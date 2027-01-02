class_name S2WorldConfig
extends RefCounted
## S2.1 步1 · 新地基 config 加载器（数据分离：数值/文案只进 project/config/*.json）
## 只读读取 s2_world_grid / s2_world_objects / s2_world_hooks；缺表记 missing，不炸。

const GRID_FILE := "s2_world_grid.json"
const OBJECTS_FILE := "s2_world_objects.json"
const HOOKS_FILE := "s2_world_hooks.json"

var missing: Array[String] = []

static func config_dir() -> String:
	return ProcManager.default_project_dir().path_join("config")

func load_all() -> Dictionary:
	return {
		"grid": _read(GRID_FILE),
		"objects": _read(OBJECTS_FILE),
		"hooks": _read(HOOKS_FILE),
	}

func _read(fname: String) -> Dictionary:
	var p := config_dir().path_join(fname)
	if not FileAccess.file_exists(p):
		missing.append(fname)
		return {}
	var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(p))
	if typeof(v) != TYPE_DICTIONARY:
		missing.append(fname + "::bad_json")
		return {}
	return v
