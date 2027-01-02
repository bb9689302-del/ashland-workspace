class_name S2UiTokens
extends RefCounted
## S2.1 全新 UI · token/文案/配置加载器。
## 五张新 config 只读加载；颜色/字号/尺寸/时长/文案/贴图名全部来自 config，代码零业务数值与中文文案字面量。
## 缺键记录进 missing 并回退安全默认，不炸；缺文案返回 ⟨miss:key⟩。

const CFG_FILES := {
	"theme": "s2_ui_theme.json",
	"text": "s2_ui_text.json",
	"screens": "s2_ui_screens.json",
	"tuning": "s2_ui_tuning.json",
	"app": "s2_app.json",
}

var cfg: Dictionary = {}
var missing: Array[String] = []

func _init() -> void:
	_load_all()

func _config_dir() -> String:
	return ProcManager.default_project_dir().path_join("config")

func _read(fname: String) -> Dictionary:
	var p := _config_dir().path_join(fname)
	if not FileAccess.file_exists(p):
		missing.append(fname)
		return {}
	var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(p))
	if typeof(v) != TYPE_DICTIONARY:
		missing.append(fname + "::bad_json")
		return {}
	return v

func _load_all() -> void:
	for key in CFG_FILES:
		cfg[key] = _read(str(CFG_FILES[key]))

func raw(section: String) -> Dictionary:
	return cfg.get(section, {}) as Dictionary

static func _dig(d: Dictionary, path: String) -> Variant:
	var cur: Variant = d
	for k in path.split("."):
		if typeof(cur) != TYPE_DICTIONARY or not (cur as Dictionary).has(k):
			return null
		cur = (cur as Dictionary)[k]
	return cur

# ---- theme tokens ----
func col(key: String) -> Color:
	var v: Variant = _dig(cfg.get("theme", {}), "palette." + key)
	return Color.from_string(str(v), Color.GRAY)

func fs(key: String) -> int:
	var v: Variant = _dig(cfg.get("theme", {}), "font_size." + key)
	return int(v) if v != null else 0

func dur(key: String) -> float:
	var v: Variant = _dig(cfg.get("theme", {}), "durations." + key)
	return float(v) if v != null else 0.0

func space(key: String) -> int:
	var v: Variant = _dig(cfg.get("theme", {}), "spacing." + key)
	return int(v) if v != null else 0

func radius(key: String) -> int:
	var v: Variant = _dig(cfg.get("theme", {}), "radius." + key)
	return int(v) if v != null else 0

func size(key: String) -> int:
	var v: Variant = _dig(cfg.get("theme", {}), "sizes." + key)
	return int(v) if v != null else 0

func theme_raw(path: String) -> Variant:
	return _dig(cfg.get("theme", {}), path)

# ---- text ----
func txt(key: String) -> String:
	var v: Variant = _dig(cfg.get("text", {}), key)
	if v == null:
		missing.append("text:" + key)
		return "⟨miss:" + key + "⟩"
	return str(v)

# ---- textures ----
func dict_of(v: Variant) -> Dictionary:
	return v if typeof(v) == TYPE_DICTIONARY else {}

func tex_entry(name: String) -> Dictionary:
	var files: Dictionary = dict_of(_dig(cfg.get("theme", {}), "textures.files"))
	return dict_of(files.get(name, {}))

func theme_dict(path: String) -> Dictionary:
	return dict_of(_dig(cfg.get("theme", {}), path))

func theme_int(path: String, dflt: int) -> int:
	var v: Variant = _dig(cfg.get("theme", {}), path)
	return int(v) if v != null else dflt

func app_dict(path: String) -> Dictionary:
	return dict_of(_dig(cfg.get("app", {}), path))

func app_int(path: String, dflt: int) -> int:
	var v: Variant = _dig(cfg.get("app", {}), path)
	return int(v) if v != null else dflt

func app_str(path: String, dflt: String) -> String:
	var v: Variant = _dig(cfg.get("app", {}), path)
	return str(v) if v != null else dflt

func tex_path(name: String) -> String:
	var dir := str(_dig(cfg.get("theme", {}), "textures.dir"))
	var e := tex_entry(name)
	if e.is_empty():
		return ""
	return dir + str(e.get("file", ""))

func tex(name: String) -> Texture2D:
	var p := tex_path(name)
	if p == "" or not ResourceLoader.exists(p):
		return null
	return load(p) as Texture2D

func tex_margin(name: String) -> int:
	var e := tex_entry(name)
	return int(e.get("margin", 0)) if not e.is_empty() else 0

# ---- screens / tuning / app ----
func screen(id: String) -> Dictionary:
	var screens: Dictionary = cfg.get("screens", {}).get("screens", {})
	return screens.get(id, {}) as Dictionary

func start_screen() -> String:
	return str(cfg.get("screens", {}).get("start_screen", "title"))

func tuning_raw() -> Dictionary:
	return cfg.get("tuning", {})

func app_raw(path: String) -> Variant:
	return _dig(cfg.get("app", {}), path)

func missing_count() -> int:
	return missing.size()
