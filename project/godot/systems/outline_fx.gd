class_name OutlineFx
extends RefCounted
## S1-A #2（LAW-1502 / A-069-GLM §9）：统一轮廓（常驻 1px + 悬停/选中 2px 亮化）+ 脚底接触 AO。
##  - 参数全部读 project/config/s1_visual.json::outline / ::ao（pending_art：豆包 art_readability_delivery 参数表到位后只改表值，不改代码）。
##  - 只改渲染：不 touch pos / hit_radius / pick_at（描边不放大点击命中）。
##  - 配色按实体类型：玩家暖白 / 搭子暖橙 / 敌对红 / 可交互资源淡金 / 建筑 neutral；禁纯黑（is_forbidden_color 校验）。

const SHADER_PATH := "res://assets/shaders/actor_outline.gdshader"

static var _shader: Shader = null

static func _get_shader() -> Shader:
	if _shader == null:
		_shader = load(SHADER_PATH) as Shader
	return _shader

static func _gt() -> GameTables:
	return GameTables.get_shared()

## 实体 subkind / kind → outline.kinds 的类目（player/partner/threat/resource/campfire/loot_drop/item）
static func class_of(kind: String) -> String:
	var gt := _gt()
	var k := gt.visual_str(["outline", "kinds", kind], "")
	if k != "":
		return k
	match kind:
		"player":
			return "player"
		"partner":
			return "partner"
		"threat":
			return "hostile"
		"campfire", "loot_drop", "item":
			return kind
		_:
			return "resource"

static func outline_color_for(kind: String) -> Color:
	var gt := _gt()
	var cls := class_of(kind)
	return gt.visual_color_hex(["outline", "colors", cls], "#E9D48C")

static func highlight_color() -> Color:
	return _gt().visual_color_hex(["outline", "sel_outline_color"], "#FFF3D8")

## 相对灰紫地表 #3A3342 的相对明度差（(Lmax-Lmin)/(Lmax+Lmin)，即 luminance contrast）；A-069 §9 要求 ≥40%
static func rel_luma_contrast(a: Color, b: Color) -> float:
	var la := _luma(a)
	var lb := _luma(b)
	var hi := maxf(la, lb)
	var lo := minf(la, lb)
	if hi + lo <= 0.000001:
		return 0.0
	return (hi - lo) / (hi + lo)

static func _luma(c: Color) -> float:
	return 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b

## 禁纯黑勾边（#000000）
static func is_pure_black(c: Color) -> bool:
	return c.r < 0.01 and c.g < 0.01 and c.b < 0.01

static func is_enabled() -> bool:
	return _gt().visual_bool(["outline", "enabled"], true)

## 给 Sprite2D / JintuActorSprite 挂上轮廓材质；scale_s=纹理→世界缩放，zoom=相机 zoom（用于把屏显 px 换算成 texel）
static func apply(sprite: CanvasItem, kind: String, scale_s: float, zoom: float, tex_size: Vector2) -> ShaderMaterial:
	if sprite == null or not is_enabled():
		return null
	var gt := _gt()
	var sh := _get_shader()
	if sh == null:
		return null
	var mat := ShaderMaterial.new()
	mat.shader = sh
	var px_scale := maxf(0.001, scale_s * maxf(0.001, zoom))
	var base_screen := gt.visual_num(["outline", "base_px"], 1.0)
	var hover_screen := gt.visual_num(["outline", "hover_px"], 2.0)
	mat.set_shader_parameter("outline_color", outline_color_for(kind))
	mat.set_shader_parameter("highlight_color", highlight_color())
	mat.set_shader_parameter("base_px", maxf(1.0, base_screen / px_scale))
	mat.set_shader_parameter("hover_px", maxf(1.0, hover_screen / px_scale))
	mat.set_shader_parameter("outline_alpha", gt.visual_num(["outline", "outline_alpha"], 0.92))
	mat.set_shader_parameter("highlight_alpha", gt.visual_num(["outline", "highlight_alpha"], 1.0))
	mat.set_shader_parameter("highlight", 0.0)
	mat.set_shader_parameter("tex_size", tex_size)
	mat.set_meta("outline_kind", kind)
	mat.set_meta("outline_px_scale", px_scale)
	sprite.material = mat
	return mat

## 悬停/选中 2px 亮化开关
static func set_highlight(sprite: CanvasItem, on: bool) -> void:
	if sprite == null:
		return
	var mat := sprite.material as ShaderMaterial
	if mat == null:
		return
	mat.set_shader_parameter("highlight", 1.0 if on else 0.0)

static func get_highlight(sprite: CanvasItem) -> bool:
	if sprite == null:
		return false
	var mat := sprite.material as ShaderMaterial
	if mat == null:
		return false
	return float(mat.get_shader_parameter("highlight")) > 0.5

## 脚底接触 AO：复用 fx/shadow_soft.png（读 ao.tex），宽读 ao.width_px.<kind>；只在 setup 定一次（不随逐帧 bbox 抖动）
static func setup_ao(shadow: Sprite2D, kind: String, feet_y: float, tex_path: String = "") -> void:
	if shadow == null:
		return
	var gt := _gt()
	if tex_path == "":
		tex_path = gt.visual_str(["ao", "tex"], JintuArt.SHADOW_SOFT)
	var w := gt.visual_num(["ao", "width_px", kind], 44.0)
	# fit_shadow 自带「bbox 中心压在 foot.y + 1px 贴地」；AO 锚点 = 实体脚底 feet_y（与 actor 的 feet_off 同源）
	JintuArt.fit_shadow(shadow, tex_path, w, Vector2(0.0, feet_y))
	var a := gt.visual_num(["ao", "alpha"], 0.85)
	shadow.modulate = Color(1.0, 1.0, 1.0, clampf(a, 0.0, 1.0))