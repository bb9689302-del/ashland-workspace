class_name WorldObject
extends Entity
## 世界交互物（资源 / 威胁 / 掉落物）。WP0 起使用 Entity 统一接口。
## WP9a：图形改由 12-22 v2 白名单 Sprite / Sheet（JintuArt）承担——接地 AO（shadow_*）+ 脚底锚（FEET_OFF）；
##       _draw 只留文字（名字 / 动作槽短标）；逻辑 pos / hit_radius / 行为断言一律不变。
##       贴图缺失时退回 WP0 的色块画法（_draw_legacy），保证无美术资源也能跑。

const FONT := preload("res://assets/fonts/LXGWWenKai-Regular.ttf")

var subkind: String = "tree"   # tree | rock | grass | threat | item | campfire | loot_drop
var label: String = ""
var hp: float = 0.0
var remaining: int = 0
var hit_radius: float = 22.0
## WP9 批 2：墓碑（loot_drop）内容物；营火（campfire）无内容物
var loot: Dictionary = {}
var _flash_until_ms: int = 0

## 显示名一律经 ResourceNames 读取 project/config/resource_names.json（WP4 收口，禁止在此硬编码资源名）
## WP9a 起仅作「贴图缺失」兜底色；COLORS 常量保留不动
const COLORS := {
	"tree": Color(0.30, 0.48, 0.28),
	"rock": Color(0.58, 0.58, 0.62),
	"grass": Color(0.55, 0.72, 0.34),
	"threat": Color(0.82, 0.27, 0.20),
	"item": Color(0.93, 0.76, 0.32),
	"campfire": Color(1.0, 0.62, 0.22),
	"loot_drop": Color(0.62, 0.60, 0.66),
}

var _sprite: Sprite2D = null
var _actor: JintuActorSprite = null
var _shadow: Sprite2D = null
var _feet_off: float = 12.0
var _art_vis_w: float = 30.0
var _art_top: float = 24.0

func configure(p_subkind: String, p_remaining: int, p_hp: float) -> void:
	subkind = p_subkind
	label = ResourceNames.entity_label(id, subkind)
	remaining = p_remaining
	hp = p_hp
	match subkind:
		"tree": hit_radius = 26.0
		"rock": hit_radius = 24.0
		"grass": hit_radius = 18.0
		"threat": hit_radius = 20.0
		"campfire": hit_radius = 20.0
		"loot_drop": hit_radius = 18.0
		_: hit_radius = 15.0
	_build_art()
	queue_redraw()

func get_hit_radius() -> float:
	return hit_radius

func display_name() -> String:
	return "%s(%s)" % [label, id]

func flash_hit() -> void:
	_flash_until_ms = Time.get_ticks_msec() + 160
	if _sprite != null:
		_sprite.modulate = Color(1.9, 1.75, 1.5)
	if _actor != null:
		_actor.modulate = Color(1.9, 1.75, 1.5)
		_actor.play_once("hit", 260)
	queue_redraw()

func _process(_delta: float) -> void:
	if _flash_until_ms > 0 and Time.get_ticks_msec() >= _flash_until_ms:
		_flash_until_ms = 0
		if _sprite != null:
			_sprite.modulate = Color.WHITE
		if _actor != null:
			_actor.modulate = Color.WHITE
		queue_redraw()
	# S1-A #1：腐犬朝向 = 位移方向（threat_ai 直接改 pos，无 facing 字段 → 由位移差推出；停下保持上次朝向）
	if _actor != null and subkind == "threat":
		if _has_last_pos:
			var dv: Vector2 = pos - _last_pos
			if dv.length_squared() > 0.01:
				_actor.set_facing(dv)
		_last_pos = pos
		_has_last_pos = true

var _last_pos: Vector2 = Vector2.ZERO
var _has_last_pos: bool = false

func set_outline_highlight(on: bool) -> void:
	if _actor != null:
		OutlineFx.set_highlight(_actor, on)
	elif _sprite != null:
		OutlineFx.set_highlight(_sprite, on)

func get_outline_state() -> Dictionary:
	var sp: CanvasItem = _actor if _actor != null else _sprite
	return {"has_mat": sp != null and sp.material != null, "highlight": OutlineFx.get_highlight(sp) if sp != null else false, "kind": _art_key() if subkind != "threat" else "threat", "subkind": subkind}

# ---------------------------------------------------------------- WP9a 美术（只动渲染）

func _art_key() -> String:
	match subkind:
		"tree", "rock", "grass", "threat":
			return subkind
		_:
			return "item"

## id 末段数字 → 变体序号（tree_01→a_tall / tree_02→b_wide / tree_03→c_cluster / tree_04→a_tall，同 QA 图）
func _variant_index() -> int:
	var n := 0
	for i in id.length():
		var ch := id.substr(i, 1)
		if ch >= "0" and ch <= "9":
			n = n * 10 + int(ch)
	return maxi(n - 1, 0)

func _build_art() -> void:
	var key := _art_key()
	_feet_off = float(JintuArt.FEET_OFF.get(key, 12.0))
	# 接地 AO：画在 Sprite 之下（show_behind_parent → 位于父节点 _draw 文字之下）
	_shadow = Sprite2D.new()
	_shadow.name = "AO"
	_shadow.show_behind_parent = true
	add_child(_shadow)
	if subkind == "threat":
		_actor = JintuActorSprite.new()
		_actor.name = "Sheet"
		_actor.show_behind_parent = true
		add_child(_actor)
		_actor.setup(JintuArt.SHEET_HOUND, JintuArt.TARGET_HOUND_W, "w", _feet_off, "threat")
		_art_vis_w = JintuArt.TARGET_HOUND_W
		_art_top = 30.0
		OutlineFx.setup_ao(_shadow, "threat", _feet_off)
		OutlineFx.apply(_actor, "threat", _actor.scale_s, GameTables.get_shared().map_camera_zoom(), JintuArt.SHEET_HOUND["cell"])
		_last_pos = pos
		_has_last_pos = true
		return
	var t := JintuArt.tex(JintuArt.prop_path(subkind, _variant_index()))
	if t == null:
		return
	_sprite = Sprite2D.new()
	_sprite.name = "Sprite"
	_sprite.show_behind_parent = true
	add_child(_sprite)
	var th := float(JintuArt.TARGET_H.get(key, 20.0))
	var s := JintuArt.fit_prop(_sprite, t, th, _feet_off)
	var ur := JintuArt.used_rect(t)
	_art_vis_w = float(ur.size.x) * s
	_art_top = th
	OutlineFx.setup_ao(_shadow, subkind if subkind in ["campfire", "loot_drop", "item"] else key, _feet_off, JintuArt.shadow_path_for(key))
	# S1-A #2：常驻 1px 轮廓（资源淡金 / 营火建筑 neutral / 掉落淡金）；悬停 2px 亮化由 HoverOutline 切
	OutlineFx.apply(_sprite, subkind if subkind in ["campfire", "loot_drop", "item"] else "resource", s, GameTables.get_shared().map_camera_zoom(), t.get_size())

func _draw() -> void:
	if _sprite == null and _actor == null:
		_draw_legacy()
		return
	# 文字层沿用 WP0 口径（名字：资源 ×剩次 / 威胁 HP）；图形层在 Sprite/AO
	var txt := label
	if subkind == "threat":
		txt += " HP %d" % int(round(hp))
	elif remaining > 0 and entity_kind == "resource":
		txt += " ×%d" % remaining
	var fs := 14
	var tw := FONT.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	draw_string(FONT, Vector2(-tw * 0.5, hit_radius + 22.0), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.93, 0.89, 0.80, 0.92))
	# 动作槽小标（被交互/受击时）——画在美术顶之上
	var verb := get_action_verb()
	if verb != "":
		var short: String = String({"interact": "采集", "attack": "攻击", "pickup": "拾取"}.get(verb, verb))
		var tw2 := FONT.get_string_size(short, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
		draw_string(FONT, Vector2(-tw2 * 0.5, -maxf(hit_radius, _art_top) - 24.0), short, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1.0, 0.86, 0.45))

## WP0 色块兜底（贴图缺失时）
func _draw_legacy() -> void:
	var c: Color = COLORS.get(subkind, Color.WHITE)
	var flashing := _flash_until_ms > 0
	if flashing:
		c = c.lightened(0.55)
	# 阴影
	draw_circle(Vector2(0, 12), hit_radius * 0.78, Color(0, 0, 0, 0.28))
	match subkind:
		"tree":
			draw_rect(Rect2(-5, 0, 10, 20), Color(0.42, 0.29, 0.18))
			draw_circle(Vector2(0, -18), 24.0, c)
			draw_circle(Vector2(-7, -24), 12.0, c.lightened(0.12))
		"rock":
			var pts := PackedVector2Array([
				Vector2(-22, 6), Vector2(-16, -14), Vector2(-2, -22),
				Vector2(16, -16), Vector2(23, 2), Vector2(12, 16), Vector2(-12, 16),
			])
			draw_colored_polygon(pts, c)
			draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[3]]), c.lightened(0.3), 2.0)
		"grass":
			for i in 3:
				var x := -10.0 + i * 10.0
				draw_line(Vector2(x, 10), Vector2(x - 4 + i * 3, -12), c, 3.0)
				draw_line(Vector2(x, 10), Vector2(x + 6, -6), c.darkened(0.15), 2.0)
		"threat":
			draw_circle(Vector2.ZERO, 16.0, c)
			draw_circle(Vector2(-6, -4), 3.0, Color(1, 0.95, 0.85))
			draw_circle(Vector2(6, -4), 3.0, Color(1, 0.95, 0.85))
			draw_circle(Vector2(-6, -4), 1.4, Color(0.1, 0.05, 0.05))
			draw_circle(Vector2(6, -4), 1.4, Color(0.1, 0.05, 0.05))
		"campfire":
			# WP9 批 2 · 营火（放置即点燃）：火堆 + 外圈暖光轮廓
			draw_circle(Vector2.ZERO, 26.0, Color(1.0, 0.66, 0.30, 0.22))
			draw_circle(Vector2.ZERO, 15.0, Color(0.95, 0.52, 0.18, 0.95))
			draw_circle(Vector2.ZERO, 8.0, Color(1.0, 0.86, 0.48, 0.98))
		"loot_drop":
			# WP9 批 2 · 墓碑（死亡点 loot_drop）
			draw_rect(Rect2(-8.0, -18.0, 16.0, 24.0), Color(0.58, 0.58, 0.64))
			draw_rect(Rect2(-12.0, 4.0, 24.0, 5.0), Color(0.42, 0.42, 0.47))
		_:
			var d := 11.0
			var pts2 := PackedVector2Array([Vector2(0, -d), Vector2(d, 0), Vector2(0, d), Vector2(-d, 0)])
			draw_colored_polygon(pts2, c)
			draw_polyline(PackedVector2Array([pts2[0], pts2[1], pts2[2], pts2[3], pts2[0]]), c.lightened(0.35), 1.5)
	var txt := label
	if subkind == "threat":
		txt += " HP %d" % int(round(hp))
	elif remaining > 0 and entity_kind == "resource":
		txt += " ×%d" % remaining
	var fs := 14
	var tw := FONT.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	draw_string(FONT, Vector2(-tw * 0.5, hit_radius + 22.0), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.93, 0.89, 0.80, 0.92))
	var verb := get_action_verb()
	if verb != "":
		var short: String = String({"interact": "采集", "attack": "攻击", "pickup": "拾取"}.get(verb, verb))
		var tw2 := FONT.get_string_size(short, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
		draw_string(FONT, Vector2(-tw2 * 0.5, -hit_radius - 24.0), short, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1.0, 0.86, 0.45))