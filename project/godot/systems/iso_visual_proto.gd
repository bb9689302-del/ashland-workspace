extends Node2D
## T-095 visual target prototype（temp，仅表现层）：在 E1 等距渲染壳上加「画面目标」小样
##   1) 地表：低频成块选种 + 4 邻格双线性软混合 shader（iso_ground_fx.gdshader，采样 wl 8-kinds atlas）→ 去菱形网格感
##   2) 光影：黄昏 CanvasModulate + 暖营火 PointLight2D（径向衰减/轻微闪烁）+ 冷光菌 PointLight2D/加色光晕 + 接触 AO
##   3) 氛围：雾带/暗角/色温统一/细颗粒后处理（iso_post_fx.gdshader，独立 CanvasLayer，不压 HUD）
##   4) 装饰（temp 精灵）：营火/冷光菌/地表 decal/克制孢子漂浮；全部读 project/config/s2_visual_proto.json
## 边界：不改逻辑/walkmask/建造/物理；不改 s2_tile_map 的 tile/格坐标；装饰放 Decals 层（不动 IsoYSort 子节点数，D14 不受影响）
## 开关：s2_visual_proto.json::enabled；抓图时可 freeze_for_capture() 固定动画相位以复现。

const IsoView = preload("res://systems/iso_view.gd")
const GROUND_SHADER = preload("res://systems/shaders/iso_ground_fx.gdshader")
const POST_SHADER = preload("res://systems/shaders/iso_post_fx.gdshader")
const CONFIG_REL := "config/s2_visual_proto.json"
const TEX_RADIUS_PX := 128.0  # whitelist: glow_soft_white/light_radial 为 256×256（半径 128）

class SporesNode extends Node2D:
	var tex: Texture2D = null
	var items: Array = []
	var t: float = 0.0
	var frozen: bool = false
	var rise_px: float = 46.0
	func _process(delta: float) -> void:
		if not frozen:
			t += delta
			queue_redraw()
	func _draw() -> void:
		if tex == null:
			return
		for it in items:
			var d: Dictionary = it
			var ph := float(d.get("phase", 0.0))
			var u := fposmod(t * float(d.get("speed", 0.1)) + ph, 1.0)
			var base: Vector2 = d.get("base", Vector2.ZERO)
			var pos := base + Vector2(sin(t * 0.7 + ph * 6.283) * float(d.get("amp", 6.0)), -u * rise_px)
			var col: Color = d.get("color", Color(0.7, 1.0, 0.95, 0.8))
			var a := col.a * (1.0 - u * 0.75) * (0.55 + 0.45 * sin(t * 1.3 + ph * 9.0))
			var sz := float(d.get("size", 8.0)) * (0.7 + 0.3 * u)
			var r := Rect2(pos - Vector2(sz, sz) * 0.5, Vector2(sz, sz))
			draw_texture_rect(tex, r, false, Color(col.r, col.g, col.b, clampf(a, 0.0, 1.0)))

var render: Node = null
var cfg: Dictionary = {}
var active: bool = false
var ground_fx: ColorRect = null
var decor: Node2D = null
var canvas_mod: CanvasModulate = null
var fire_light: PointLight2D = null
var cyan_lights: Array = []
var post_layer: CanvasLayer = null
var post_rect: ColorRect = null
var post_mat: ShaderMaterial = null
var spores: SporesNode = null
var ao_nodes: Dictionary = {}
var stats: Dictionary = {}
var _t: float = 0.0
var _frozen: bool = false
var _fire_base_energy: float = 0.0
var _fire_flicker: float = 0.0
var _anim_t: float = 0.0

func setup(p_render: Node) -> bool:
	active = false
	render = p_render
	cfg = _load_cfg()
	if cfg.is_empty() or not bool(cfg.get("enabled", false)):
		return false
	var g: Dictionary = cfg.get("ground", {}) as Dictionary
	if not _setup_ground_fx(g):
		return false
	_setup_decor()
	_setup_lighting()
	_setup_post()
	_sync_ao(true)
	active = true
	return true

func _load_cfg() -> Dictionary:
	var p := ProcManager.default_project_dir().path_join(CONFIG_REL)
	if not FileAccess.file_exists(p):
		return {}
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(p))
	if d is Dictionary:
		return d as Dictionary
	return {}

func _col(a: Variant, fallback: Color) -> Color:
	if typeof(a) == TYPE_ARRAY and (a as Array).size() >= 3:
		var ar := a as Array
		var alpha := float(ar[3]) if ar.size() >= 4 else 1.0
		return Color(float(ar[0]), float(ar[1]), float(ar[2]), alpha)
	return fallback

func _v3c(a: Variant, fallback: Color) -> Color:
	return _col(a, fallback)

func _setup_ground_fx(g: Dictionary) -> bool:
	var atlas_path := String(g.get("atlas_tex", ""))
	var atlas := JintuArt.tex(atlas_path)
	if atlas == null:
		push_warning("[visual_proto] 地表 atlas 缺失: " + atlas_path)
		return false
	if render == null:
		return false
	var bbox: Rect2 = render.camera_bbox()
	var ext := float(g.get("extend_px", 320.0))
	var rect := Rect2(bbox.position - Vector2(ext, ext), bbox.size + Vector2(ext * 2.0, ext * 2.0))
	ground_fx = ColorRect.new()
	ground_fx.name = "ProtoGroundFX"
	ground_fx.position = rect.position
	ground_fx.size = rect.size
	ground_fx.color = Color.WHITE
	ground_fx.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ground_fx.z_index = -1
	var mat := ShaderMaterial.new()
	mat.shader = GROUND_SHADER
	mat.set_shader_parameter("atlas_tex", atlas)
	mat.set_shader_parameter("atlas_cols", float(g.get("atlas_cols", 8.0)))
	mat.set_shader_parameter("tile_px", float(g.get("tile_px", 32.0)))
	mat.set_shader_parameter("iso_tw", float(g.get("iso_tw", 48.0)))
	mat.set_shader_parameter("iso_th", float(g.get("iso_th", 24.0)))
	var cc := g.get("clear_center_logic_px", [1112.0, 640.0]) as Array
	mat.set_shader_parameter("clear_center", Vector2(float(cc[0]), float(cc[1])))
	mat.set_shader_parameter("clear_radius", float(g.get("clear_radius", 195.0)))
	mat.set_shader_parameter("low_freq", float(g.get("low_freq", 0.052)))
	mat.set_shader_parameter("seed", float(g.get("seed", 12.34)))
	mat.set_shader_parameter("tint_shadow", _v3c(g.get("tint_shadow", null), Color(0.30, 0.26, 0.37)))
	mat.set_shader_parameter("tint_light", _v3c(g.get("tint_light", null), Color(0.64, 0.58, 0.68)))
	mat.set_shader_parameter("dirt_col", _v3c(g.get("dirt_col", null), Color(0.60, 0.50, 0.44)))
	mat.set_shader_parameter("clearing_mix", float(g.get("clearing_mix", 0.72)))
	mat.set_shader_parameter("detail_strength", float(g.get("detail_strength", 1.0)))
	var pathd: Dictionary = g.get("path", {}) as Dictionary
	mat.set_shader_parameter("path_p0", Vector2(float(pathd.get("x0", 950.0)), float(pathd.get("y0", 760.0))))
	mat.set_shader_parameter("path_slope", float(pathd.get("slope", -0.75)))
	mat.set_shader_parameter("path_half", float(pathd.get("half_px", 70.0)))
	mat.set_shader_parameter("path_mix", float(pathd.get("mix", 0.60)))
	ground_fx.material = mat
	render.add_child(ground_fx)
	var idx := 0
	if render.ground != null:
		idx = render.ground.get_index() + 1
	render.move_child(ground_fx, idx)
	return true

func _setup_decor() -> void:
	var d: Dictionary = cfg.get("decor", {}) as Dictionary
	decor = Node2D.new()
	decor.name = "ProtoDecor"
	var parent: Node = render.decals if render.decals != null else self
	parent.add_child(decor)
	# 地表 decals（现有 Gemini mu_decal 切片，压扁成等距贴地）
	var darr: Variant = d.get("decals", [])
	if typeof(darr) == TYPE_ARRAY:
		for it in darr:
			if typeof(it) != TYPE_DICTIONARY:
				continue
			var dd: Dictionary = it as Dictionary
			var tex := JintuArt.tex(String(dd.get("tex", "")))
			if tex == null:
				continue
			var lp_raw := dd.get("logic_px", [0.0, 0.0]) as Array
			var spr := Sprite2D.new()
			spr.texture = tex
			spr.position = IsoView.to_render(Vector2(float(lp_raw[0]), float(lp_raw[1])))
			var sc := dd.get("scale", [0.6, 0.4]) as Array
			spr.scale = Vector2(float(sc[0]), float(sc[1]))
			spr.rotation = float(dd.get("rot", 0.0))
			spr.modulate = _col(dd.get("mod", null), Color(0.82, 0.80, 0.95, 0.55))
			decor.add_child(spr)
	# 营火（临时精灵 + 可选加色暖光晕）
	var glow_tex := JintuArt.tex("res://assets/jintu/proto/glow_soft_white.png")
	var cf: Dictionary = d.get("campfire", {}) as Dictionary
	var cf_tex := JintuArt.tex(String(cf.get("tex", "")))
	if cf_tex != null:
		var lp2 := cf.get("logic_px", [1112.0, 650.0]) as Array
		var off := cf.get("offset_px", [0.0, 0.0]) as Array
		var cpos := IsoView.to_render(Vector2(float(lp2[0]), float(lp2[1]))) + Vector2(float(off[0]), float(off[1]))
		var csc := float(cf.get("scale", 1.3))
		if glow_tex != null and cf.has("glow_color"):
			var cg := Sprite2D.new()
			cg.texture = glow_tex
			cg.position = cpos + Vector2(0.0, -10.0)
			var cgsc := float(cf.get("glow_scale", 1.0))
			cg.scale = Vector2(cgsc, cgsc)
			cg.modulate = _col(cf.get("glow_color", null), Color(1.0, 0.6, 0.3, 0.35))
			var cgm := CanvasItemMaterial.new()
			cgm.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
			cg.material = cgm
			decor.add_child(cg)
		var s := Sprite2D.new()
		s.name = "ProtoCampfire"
		s.texture = cf_tex
		s.position = cpos
		s.scale = Vector2(csc, csc)
		if cf.has("modulate"):
			s.modulate = _col(cf.get("modulate", null), Color.WHITE)
		decor.add_child(s)
	# 冷光菌 + 加色光晕
	var marr: Variant = d.get("mushrooms", [])
	if typeof(marr) == TYPE_ARRAY:
		for it in marr:
			if typeof(it) != TYPE_DICTIONARY:
				continue
			var md: Dictionary = it as Dictionary
			var mt := JintuArt.tex(String(md.get("tex", "")))
			if mt == null:
				continue
			var mlp := md.get("logic_px", [0.0, 0.0]) as Array
			var moff := md.get("offset_px", [0.0, -12.0]) as Array
			var base := IsoView.to_render(Vector2(float(mlp[0]), float(mlp[1])))
			if glow_tex != null:
				var gs := Sprite2D.new()
				gs.texture = glow_tex
				gs.position = base + Vector2(float(moff[0]), float(moff[1]) - 8.0)
				var gsc := float(md.get("glow_scale", 1.0))
				gs.scale = Vector2(gsc, gsc)
				gs.modulate = _col(md.get("glow_color", null), Color(0.45, 0.95, 1.0, 0.5))
				var gm := CanvasItemMaterial.new()
				gm.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
				gs.material = gm
				decor.add_child(gs)
			var ms := Sprite2D.new()
			ms.texture = mt
			ms.position = base + Vector2(float(moff[0]), float(moff[1]))
			var msc := float(md.get("scale", 1.0))
			ms.scale = Vector2(msc, msc)
			if md.has("modulate"):
				ms.modulate = _col(md.get("modulate", null), Color.WHITE)
			decor.add_child(ms)
	# 孢子漂浮（克制：单节点 _draw，少量光点）
	var sp: Dictionary = d.get("spores", {}) as Dictionary
	var sp_tex := JintuArt.tex(String(sp.get("tex", "")))
	if sp_tex != null and int(sp.get("count", 0)) > 0:
		spores = SporesNode.new()
		spores.name = "ProtoSpores"
		spores.tex = sp_tex
		var clp := sp.get("center_logic_px", [1112.0, 640.0]) as Array
		var ciso := IsoView.to_render(Vector2(float(clp[0]), float(clp[1])))
		var rad := float(sp.get("radius_px", 230.0))
		var col := _col(sp.get("color", null), Color(0.62, 0.98, 0.95, 0.85))
		var cnt := int(sp.get("count", 14))
		var items: Array = []
		for i in range(cnt):
			var a := float(i) * 2.399963
			var rr := rad * sqrt(float(i) / float(maxi(1, cnt - 1)))
			var base := ciso + Vector2(cos(a) * rr, sin(a) * rr * 0.55)
			items.append({
				"base": base,
				"amp": 5.0 + float((i * 7) % 9),
				"speed": 0.035 + 0.012 * float((i * 5) % 7),
				"phase": fposmod(float(i) * 0.6180339, 1.0),
				"size": float(sp.get("size_px", 10.0)) * (0.75 + 0.35 * float((i * 3) % 5) / 4.0),
				"color": col,
			})
		spores.items = items
		spores.rise_px = float(sp.get("rise_px", 46.0))
		decor.add_child(spores)

func _setup_lighting() -> void:
	var l: Dictionary = cfg.get("lighting", {}) as Dictionary
	canvas_mod = CanvasModulate.new()
	canvas_mod.name = "ProtoCanvasModulate"
	canvas_mod.color = _col(l.get("dusk_color", null), Color(0.74, 0.70, 0.90))
	add_child(canvas_mod)
	var ftex := JintuArt.tex(String(l.get("fire_texture", "")))
	if ftex != null:
		var flp := l.get("fire_logic_px", [1112.0, 650.0]) as Array
		fire_light = PointLight2D.new()
		fire_light.name = "ProtoFireLight"
		fire_light.texture = ftex
		fire_light.position = IsoView.to_render(Vector2(float(flp[0]), float(flp[1])))
		fire_light.color = _col(l.get("fire_color", null), Color(1.0, 0.72, 0.44))
		fire_light.energy = float(l.get("fire_energy", 1.85))
		fire_light.texture_scale = float(l.get("fire_texture_scale", 2.2))
		fire_light.blend_mode = Light2D.BLEND_MODE_ADD
		add_child(fire_light)
		_fire_base_energy = fire_light.energy
		_fire_flicker = float(l.get("fire_flicker", 0.07))
	var carr: Variant = l.get("cyan_lights", [])
	if typeof(carr) == TYPE_ARRAY and ftex != null:
		for it in carr:
			if typeof(it) != TYPE_DICTIONARY:
				continue
			var cd: Dictionary = it as Dictionary
			var clp := cd.get("logic_px", [0.0, 0.0]) as Array
			var cl := PointLight2D.new()
			cl.texture = ftex
			cl.position = IsoView.to_render(Vector2(float(clp[0]), float(clp[1])))
			cl.color = _col(cd.get("color", null), Color(0.42, 0.88, 0.95))
			cl.energy = float(cd.get("energy", 0.5))
			cl.texture_scale = float(cd.get("texture_scale", 0.9))
			cl.blend_mode = Light2D.BLEND_MODE_ADD
			add_child(cl)
			cyan_lights.append(cl)

func _setup_post() -> void:
	var p: Dictionary = cfg.get("post", {}) as Dictionary
	post_layer = CanvasLayer.new()
	post_layer.name = "ProtoPostFX"
	post_layer.layer = int(p.get("layer", 0))
	add_child(post_layer)
	post_rect = ColorRect.new()
	post_rect.name = "PostRect"
	post_rect.color = Color.WHITE
	post_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	post_rect.anchor_right = 1.0
	post_rect.anchor_bottom = 1.0
	post_rect.offset_left = 0.0
	post_rect.offset_top = 0.0
	post_rect.offset_right = 0.0
	post_rect.offset_bottom = 0.0
	post_mat = ShaderMaterial.new()
	post_mat.shader = POST_SHADER
	post_mat.set_shader_parameter("vignette", float(p.get("vignette", 0.52)))
	post_mat.set_shader_parameter("grain", float(p.get("grain", 0.03)))
	post_mat.set_shader_parameter("fog_strength", float(p.get("fog_strength", 0.16)))
	post_mat.set_shader_parameter("grade_cool", float(p.get("grade_cool", 0.24)))
	post_mat.set_shader_parameter("grade_warm", float(p.get("grade_warm", 0.16)))
	post_mat.set_shader_parameter("contrast", float(p.get("contrast", 1.06)))
	post_mat.set_shader_parameter("fog_color", _v3c(p.get("fog_color", null), Color(0.58, 0.57, 0.78)))
	post_mat.set_shader_parameter("time_override", float(p.get("time_override", 3.2)))
	post_rect.material = post_mat
	post_layer.add_child(post_rect)

func _process(delta: float) -> void:
	if not active:
		return
	_sync_ao(false)
	if _frozen:
		return
	_t += delta
	if fire_light != null:
		var f := 1.0 + sin(_t * 9.0) * _fire_flicker + sin(_t * 13.7 + 1.3) * _fire_flicker * 0.5
		fire_light.energy = _fire_base_energy * f
	if post_mat != null:
		post_mat.set_shader_parameter("time_override", float(cfg.get("post", {}).get("time_override", 3.2)) + _t * 0.35)

func _ao_width(p: Node) -> float:
	var ao: Dictionary = cfg.get("ao", {}) as Dictionary
	var wbv: Dictionary = ao.get("width_by_view", {}) as Dictionary
	for c in p.get_children():
		if c != null and c.get("view_id") != null:
			var vid := String(c.get("view_id"))
			if vid != "" and wbv.has(vid):
				return float(wbv[vid])
	var e: Variant = p.get("ent")
	if e != null and e.get("subkind") != null:
		var sub := String(e.get("subkind"))
		var wbs: Dictionary = ao.get("width_by_subkind", {}) as Dictionary
		if wbs.has(sub):
			return float(wbs[sub])
	return float(ao.get("default_width_px", 28.0))

func _sync_ao(force: bool) -> void:
	if render == null or render.proxies == null:
		return
	var ao: Dictionary = cfg.get("ao", {}) as Dictionary
	var tex := JintuArt.tex(String(ao.get("tex", "res://assets/jintu/proto/glow_soft_white.png")))
	if tex == null:
		return
	var base_col := _col(ao.get("color", null), Color(0.06, 0.045, 0.09))
	var alpha := float(ao.get("alpha", 0.44))
	var aspect := float(ao.get("aspect", 0.42))
	var y_off := float(ao.get("y_off_px", 1.0))
	for eid in render.proxies.keys():
		var pr: Variant = render.proxies[eid]
		if pr == null or not is_instance_valid(pr):
			ao_nodes.erase(eid)
			continue
		var p := pr as Node2D
		# 角色统一光照/色温：给角色 Sheet 轻微提亮补偿（CanvasModulate 黄昏环境压暗；不碰逻辑/描边材质）
		var af: Dictionary = cfg.get("actor_fill", {}) as Dictionary
		if bool(af.get("enabled", false)):
			var fill_col := _col(af.get("self_modulate", null), Color(1.16, 1.10, 1.18, 1.0))
			for c in p.get_children():
				if c != null and c.get("view_id") != null and String(c.get("view_id")) != "" and c is CanvasItem:
					var vid2 := String(c.get("view_id"))
					var per: Dictionary = af.get("by_view", {}) as Dictionary
					if per.has(vid2):
						fill_col = _col(per[vid2], fill_col)
					(c as CanvasItem).self_modulate = fill_col
		var has_ao := false
		for c in p.get_children():
			if String(c.name) == "ContactAO":
				has_ao = true
				break
		if has_ao:
			ao_nodes[eid] = true
			continue
		var w := _ao_width(p)
		var spr := Sprite2D.new()
		spr.name = "ContactAO"
		spr.texture = tex
		spr.centered = true
		spr.show_behind_parent = true
		spr.z_index = -1
		spr.position = Vector2(0.0, y_off)
		spr.scale = Vector2(w / (TEX_RADIUS_PX * 2.0), w * aspect / (TEX_RADIUS_PX * 2.0))
		spr.modulate = Color(base_col.r, base_col.g, base_col.b, alpha)
		p.add_child(spr)
		p.move_child(spr, 0)
		ao_nodes[eid] = true
	if force:
		stats["ao_nodes"] = ao_nodes.size()

func freeze_for_capture(p_t: float = -1.0) -> void:
	_frozen = true
	_anim_t = p_t if p_t >= 0.0 else float((cfg.get("post", {}) as Dictionary).get("time_override", 3.2))
	if fire_light != null:
		fire_light.energy = _fire_base_energy
	if post_mat != null:
		post_mat.set_shader_parameter("time_override", _anim_t)
	if spores != null:
		spores.frozen = true
		spores.t = _anim_t
		spores.queue_redraw()

func info() -> Dictionary:
	return {
		"active": active,
		"status": String(cfg.get("status", "")),
		"art_status": String(cfg.get("art_status", "")),
		"ground_fx": ground_fx != null,
		"decor": decor != null and decor.get_child_count() > 0,
		"canvas_modulate": canvas_mod != null,
		"fire_light": fire_light != null,
		"cyan_lights": cyan_lights.size(),
		"post_layer": post_layer != null,
		"post_layer_index": post_layer.layer if post_layer != null else -1,
		"spores": spores != null,
		"ao_nodes": ao_nodes.size(),
		"stats": stats.duplicate(true),
	}