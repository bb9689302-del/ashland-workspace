class_name PersonaState
extends RefCounted
## T-089：搭子预设状态（核心人设卡 6 + 搭子形象 7 + 角色名自由命名）。
##   - 真源表（只读）：config/persona.json（default_card=persona_generic）/ config/companion_skins.json（7 职业 Q 版皮肤，纯外观槽）
##   - 持久化：SaveManager 分节 "s2_preset"（persona_id / skin_id / partner_name）；本系统注册分节须先于 save_manager.load_from_disk()
##     （B0 口径：读档只认已注册节；默认值真源=表，存档只存玩家覆写）
##   - 独立性：persona 卡管言行/情绪，skin 管外观，二者独立不硬绑定（companion_skins.json::persona_relation 口径）；
##     形象纯外观不绑数值；角色名玩家自由命名，只入存档不入表（companion_skins.json::naming=player_free）
##   - 言行通道诚实口径（T-089 #3）：当前 prompt 人设锚 = config/persona_anchor.txt 单锚（model_gateway 静态前缀，
##     跨轮恒等 + token 硬顶 668），persona 卡片文本未接入 prompt → CHANNEL_STATUS="pending_card_prompt"，
##     UI/HUD 一律显示 CHANNEL_NOTE；persona_id 已真实写入 状态/存档/HUD（本系统 + preset_ui + hud），
##     不许 UI 假选；后续若接卡片入 prompt，须同步改本状态与测试断言（不改 prompt 预算纪律）
##   - 战斗 sprite：7 形象 8 向未齐 → 沿用现有 jintu 8 向（s1_visual dirs8 表驱动），待真美术替换；
##     不拿静态 front 冒充动效（companion_skins.json::skins[*].sprite=null 为真源，本系统不写 sprite 槽）

const SAVE_SECTION := "s2_preset"
const CHANNEL_STATUS := "pending_card_prompt"
const CHANNEL_NOTE := "言行：待接（persona 卡片未入 prompt，当前锚 persona_anchor.txt 单锚）"

var persona_id: String = ""
var skin_id: String = ""
var partner_name: String = ""
var _sm: SaveManager = null
var _tables: GameTables = null

## 注册存档分节（默认值取自表真源）；须在 save_manager.load_from_disk() 之前调用
func configure(sm: SaveManager, tables: GameTables) -> void:
	_sm = sm
	_tables = tables
	_sm.register_section(SAVE_SECTION, {
		"persona_id": _tables.persona_default_id(),
		"skin_id": _tables.skin_default_id(),
		"partner_name": "",
	})

## main 在 reload_shared 后回填新表实例（旧实例数据同源，仅引用对齐）
func refresh_tables(tables: GameTables) -> void:
	_tables = tables

## 读档后调用：把存档覆写取回内存；id 失效（表里没有）→ 回退默认 + push_warning（不崩）
func restore_from_save() -> void:
	var sec := _sm.section(SAVE_SECTION)
	persona_id = _valid_persona(String(sec.get("persona_id", "")))
	skin_id = _valid_skin(String(sec.get("skin_id", "")))
	partner_name = String(sec.get("partner_name", ""))

func _valid_persona(id: String) -> String:
	if id != "" and not _tables.persona_card(id).is_empty():
		return id
	if id != "":
		push_warning("persona_state: 存档 persona_id 失效（%s）→ 回退默认" % id)
	return _tables.persona_default_id()

func _valid_skin(id: String) -> String:
	if id != "" and not _tables.skin(id).is_empty():
		return id
	if id != "":
		push_warning("persona_state: 存档 skin_id 失效（%s）→ 回退默认" % id)
	return _tables.skin_default_id()

## 选择 API：id 必须在表中，非法 id 拒绝（返回 false，不改现状）；写后走 B0 节流落盘
func set_persona(id: String) -> bool:
	if _tables == null or _tables.persona_card(id).is_empty():
		return false
	persona_id = id
	_persist()
	return true

func set_skin(id: String) -> bool:
	if _tables == null or _tables.skin(id).is_empty():
		return false
	skin_id = id
	_persist()
	return true

func set_partner_name(name: String) -> void:
	partner_name = name.strip_edges()
	_persist()

## 确认生效（PresetUi 确认键唯一入口）：一次写齐 persona / skin / 角色名
func confirm_selection(p_id: String, s_id: String, name: String) -> bool:
	if not set_persona(p_id):
		return false
	if not set_skin(s_id):
		return false
	set_partner_name(name)
	return true

func _persist() -> void:
	if _sm == null:
		return
	_sm.write_section(SAVE_SECTION, {"persona_id": persona_id, "skin_id": skin_id, "partner_name": partner_name})

## 展示名：玩家自由命名的角色名优先；留空 → 人设卡 display_name（禁 provider 名，真源在表）
func display_name() -> String:
	if partner_name != "":
		return partner_name
	return persona_display_name()

func persona_display_name() -> String:
	var c := _tables.persona_card(persona_id) if _tables != null else {}
	return String(c.get("display_name", "")) if not c.is_empty() else ""

func skin_avatar_path() -> String:
	var s := _tables.skin(skin_id) if _tables != null else {}
	return String(s.get("avatar", "")) if not s.is_empty() else ""

func skin_front_path() -> String:
	var s := _tables.skin(skin_id) if _tables != null else {}
	return String(s.get("front", "")) if not s.is_empty() else ""

## 状态快照（HUD/测试/manifest 用）：persona_id 真实写入状态；言行通道诚实标注待接
func get_state() -> Dictionary:
	return {
		"persona_id": persona_id,
		"skin_id": skin_id,
		"partner_name": partner_name,
		"display_name": display_name(),
		"persona_display_name": persona_display_name(),
		"skin_avatar": skin_avatar_path(),
		"skin_front": skin_front_path(),
		"channel_status": CHANNEL_STATUS,
		"channel_note": CHANNEL_NOTE,
	}

## HUD 接线：头像/人设名/言行状态随选择变化（hud 缺方法时缺席守卫，不崩）
func apply_to_hud(hud: S0Hud) -> Dictionary:
	if hud == null or not hud.has_method("set_partner_identity"):
		return {"ok": false, "reason": "hud_missing"}
	return hud.set_partner_identity(skin_avatar_path(), display_name(), CHANNEL_NOTE)
