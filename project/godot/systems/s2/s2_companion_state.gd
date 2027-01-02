class_name S2CompanionState
extends RefCounted
## S2.1 搭子人设/外观状态：真源 persona.json + companion_skins.json；存档节 s2_preset（与 legacy PersonaState 兼容字段）。
## 未确认不落盘：页面选择只进 pending；confirm_selection 才写 SaveManager 节。channel_status 诚实标注 pending_card_prompt。

const SAVE_SECTION := "s2_preset"
const PERSONA_FILE := "persona.json"
const SKINS_FILE := "companion_skins.json"

var _cfg_dir: String = ""
var _save: SaveManager = null
var _tokens: S2UiTokens = null

var _persona_cards: Array = []
var _skins: Array = []
var _pending: Dictionary = {}
var _saved: Dictionary = {}

func configure(cfg_dir: String, save_manager: SaveManager, tokens: S2UiTokens) -> void:
	_cfg_dir = cfg_dir
	_save = save_manager
	_tokens = tokens
	_persona_cards = _read_json(PERSONA_FILE).get("cards", [])
	var skins_raw: Dictionary = _read_json(SKINS_FILE).get("skins", {})
	_skins = []
	for sid in skins_raw.keys():
		var s: Dictionary = skins_raw[sid]
		_skins.append({
			"id": str(sid),
			"avatar": str(s.get("avatar", "")),
			"front": str(s.get("front", "")),
			"visual": str(s.get("visual", "")),
			"label": _skin_label(str(sid)),
		})
	_saved = {"persona_id": default_persona(), "skin_id": default_skin(), "partner_name": ""}
	if _save != null:
		_save.register_section(SAVE_SECTION, _saved)
		_save.load_from_disk()
	restore_from_save()

func _read_json(fname: String) -> Dictionary:
	var p: String = _cfg_dir.path_join(fname)
	if not FileAccess.file_exists(p):
		return {}
	var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(p))
	return v as Dictionary if typeof(v) == TYPE_DICTIONARY else {}

func default_persona() -> String:
	return "persona_generic"

func default_skin() -> String:
	return "survivalist"

func _skin_label(sid: String) -> String:
	if _tokens != null:
		var v: String = _tokens.txt("persona.skin_label." + sid)
		if not v.begins_with("⟨miss:"):
			return v
	return sid

func cards() -> Array:
	return _persona_cards

func skins() -> Array:
	return _skins

func restore_from_save() -> void:
	if _save == null:
		return
	var sec: Dictionary = _save.section(SAVE_SECTION)
	if sec.is_empty():
		_pending = _saved.duplicate()
		return
	_saved["persona_id"] = str(sec.get("persona_id", default_persona()))
	_saved["skin_id"] = str(sec.get("skin_id", default_skin()))
	_saved["partner_name"] = str(sec.get("partner_name", ""))
	_pending = _saved.duplicate()

func persona_ids() -> Array:
	var out: Array = []
	for c in _persona_cards:
		out.append(str(c.get("id", "")))
	return out

func skin_ids() -> Array:
	var out: Array = []
	for s in _skins:
		out.append(str(s["id"]))
	return out

func set_persona(pid: String) -> bool:
	if not persona_ids().has(pid):
		return false
	_pending["persona_id"] = pid
	return true

func set_skin(sid: String) -> bool:
	if not skin_ids().has(sid):
		return false
	_pending["skin_id"] = sid
	return true

func set_partner_name(name: String) -> void:
	_pending["partner_name"] = name.strip_edges()

func confirm_selection() -> Dictionary:
	if not persona_ids().has(str(_pending.get("persona_id", default_persona()))):
		_pending["persona_id"] = default_persona()
	if not skin_ids().has(str(_pending.get("skin_id", default_skin()))):
		_pending["skin_id"] = default_skin()
	_saved = _pending.duplicate()
	if _save != null:
		_save.write_section(SAVE_SECTION, _saved)
	# 返回 get_state()（含 display_name/persona_name/skin_avatar 等派生字段）：persona_saved 的订阅方（HUD）靠这些刷新，
	# 只回 _saved 原始三键会让 HUD 名字/人设/头像永不更新（真实点击验收抓到的缺陷）。
	return get_state()

func _persona_by_id(pid: String) -> Dictionary:
	for c in _persona_cards:
		if str(c.get("id", "")) == pid:
			return c
	return {}

func persona_card() -> Dictionary:
	return _persona_by_id(str(_saved.get("persona_id", default_persona())))

func display_name() -> String:
	var n: String = str(_saved.get("partner_name", ""))
	if n != "":
		return n
	return str(persona_card().get("display_name", ""))

func persona_name() -> String:
	return str(persona_card().get("display_name", ""))

func skin_avatar_path() -> String:
	for s in _skins:
		if str(s["id"]) == str(_saved.get("skin_id", default_skin())):
			return str(s["avatar"])
	return ""

func skin_front_path() -> String:
	for s in _skins:
		if str(s["id"]) == str(_saved.get("skin_id", default_skin())):
			return str(s["front"])
	return ""

func get_state() -> Dictionary:
	return {
		"persona_id": str(_saved.get("persona_id", default_persona())),
		"skin_id": str(_saved.get("skin_id", default_skin())),
		"partner_name": str(_saved.get("partner_name", "")),
		"display_name": display_name(),
		"persona_name": persona_name(),
		"skin_avatar": skin_avatar_path(),
		"skin_front": skin_front_path(),
		"channel_status": "pending_card_prompt",
		"channel_note": "言行通道尚未接 card prompt；当前为占位人设，待 S2.2 接线",
		"pending": _pending.duplicate(),
	}
