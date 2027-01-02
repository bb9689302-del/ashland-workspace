extends Node2D
## T-093 E1：2:1 等距渲染壳（挂在 Main 下；本节点画布坐标 = 等距渲染坐标，只切渲染/投影/相机/输入映射/Y-Sort/锚点）
## 结构：
##   Ground   : S2TileMapLayer（ISOMETRIC + DIAMOND_DOWN，48×24，逻辑格=32px=1m；scope 逻辑矩形内铺地表，z=-1）
##   Decals   : Node2D（decal 层，IsoYSort 之下、独立于 TileSet；读 s2_tiles.json::decals，E1 为空）
##   IsoYSort : Node2D(y_sort_enabled=true) —— 唯一 Y-Sort 容器；每个逻辑实体一个 IsoProxy 子节点
## IsoProxy：
##   · position = IsoView.to_render(entity.pos)（原点 = 实体脚底逻辑点；与 @2D 精灵偏移无关）
##   · 把实体原有 CanvasItem 子节点（Sheet/AO/BlobShadow/Sprite/Mood…）reparent 到 proxy（keep_global_transform=false
##     → 本地偏移不变）→ **脚底锚点公式不变**：proxy 原点=脚底，精灵本地 y 偏移仍为 JintuArt.FEET_OFF / setup 值
##   · 实体物理体留逻辑树，只 visible=false（物理/碰撞/move_and_slide 照跑；逻辑 pos 不动）
##   · proxy 自己的 _draw 复画实体原 _draw 的文字层（玩家「你」/动作槽、搭子气泡+名、物件近距名/剩次/动作槽）
## Y-Sort 深度：按 proxy.position.y = iso.y = ((x+y)/32+1)*12 排序 → 逻辑 (x+y) 越大越靠前（屏幕越靠下）
## 无 CanvasItem 子节点的实体（纯 _draw_legacy 兜底）不代理不隐藏，计入 stats.unmirrored_legacy（E1 限制）

const IsoView = preload("res://systems/iso_view.gd")
const TileLayerScript = preload("res://systems/s2_tile_map.gd")
const VisualProtoScript = preload("res://systems/iso_visual_proto.gd")
const FONT := preload("res://assets/fonts/LXGWWenKai-Regular.ttf")
const POLL_INTERVAL_S := 0.2    # whitelist: 新实体扫描周期（表现层节流）
const REDRAW_INTERVAL_S := 0.1  # whitelist: proxy 文字层重绘节流

class IsoProxy extends Node2D:
	var ent: Node = null
	var render: Node = null
	func _draw() -> void:
		if render != null and ent != null and is_instance_valid(ent):
			render.draw_overlay(self, ent)

var world: Node = null
var entities_root: Node = null
var ground: TileMapLayer = null
var decals: Node2D = null
var ysort: Node2D = null
var visual_proto: Node = null   # T-095 画面小样（表现层开关 s2_visual_proto.json::enabled）
var active: bool = false
var proxies: Dictionary = {}       # entity instance_id -> IsoProxy
var _legacy_seen: Dictionary = {}  # entity instance_id -> true（无 CanvasItem 子节点，未代理）
var _poll_acc: float = 0.0
var _redraw_acc: float = 0.0
var stats: Dictionary = {"proxies": 0, "adopted_children": 0, "unmirrored_legacy": 0, "decals": 0, "legacy_draw_calls": 0}

## 建立渲染壳；失败返回 false（地面 iso 贴图缺失等）
func setup(p_world: Node, p_entities_root: Node) -> bool:
	active = false
	world = p_world
	entities_root = p_entities_root
	name = "IsoRender"
	var g = TileLayerScript.new()
	add_child(g)
	if not g.configure(world.map_rect):
		remove_child(g)
		g.queue_free()
		return false
	ground = g
	# Decals：IsoYSort 之下、独立于 TileSet
	decals = Node2D.new()
	decals.name = "Decals"
	add_child(decals)
	_setup_decals()
	# 唯一 Y-Sort 容器
	ysort = Node2D.new()
	ysort.name = "IsoYSort"
	ysort.y_sort_enabled = true
	add_child(ysort)
	_scan_entities()
	# T-095 visual target prototype（表现层；不改逻辑/walkmask/建造；配置关闭则完全不建）
	var vp: Node = VisualProtoScript.new()
	vp.name = "VisualProto"
	add_child(vp)
	if vp.setup(self):
		visual_proto = vp
		_scan_entities()
	else:
		remove_child(vp)
		vp.queue_free()
	active = true
	return true

func _setup_decals() -> void:
	stats["decals"] = 0
	var arr: Variant = IsoView.config().get("decals", [])
	if typeof(arr) != TYPE_ARRAY:
		return
	for it in arr:
		if typeof(it) != TYPE_DICTIONARY:
			continue
		var d := it as Dictionary
		var tex := JintuArt.tex(String(d.get("path", "")))
		if tex == null:
			continue
		var pos: Variant = d.get("pos_px", null)
		if typeof(pos) != TYPE_ARRAY or (pos as Array).size() < 2:
			continue
		var p := Vector2(float((pos as Array)[0]), float((pos as Array)[1]))
		var off: Variant = d.get("offset_px", null)
		if typeof(off) == TYPE_ARRAY and (off as Array).size() >= 2:
			p += Vector2(float((off as Array)[0]), float((off as Array)[1]))
		var spr := Sprite2D.new()
		spr.name = String(d.get("name", "decal"))
		spr.texture = tex
		spr.centered = false
		spr.position = IsoView.to_render(p)
		var sc := float(d.get("scale", 1.0))
		if sc != 1.0:
			spr.scale = Vector2(sc, sc)
		decals.add_child(spr)
		stats["decals"] = int(stats["decals"]) + 1

# —— 相机用：scope 等距包围盒 ——
func camera_bbox() -> Rect2:
	if ground != null and ground.is_configured():
		return IsoView.iso_bbox_of_rect(ground.scope_rect)
	return IsoView.iso_bbox_of_rect(world.map_rect)

func proxy_of(e: Node) -> Node:
	if e == null or not is_instance_valid(e):
		return null
	return proxies.get(e.get_instance_id(), null)

func info() -> Dictionary:
	var gi: Dictionary = ground.info() if ground != null else {}
	var bbox := camera_bbox()
	return {
		"active": active,
		"art_status": String(gi.get("art_status", "")),
		"projection": String(gi.get("projection", "")),
		"tile_w": int(gi.get("tile_w", 0)),
		"tile_h": int(gi.get("tile_h", 0)),
		"logic_cell_px": float(gi.get("logic_cell_px", 0.0)),
		"scope_rect": gi.get("scope_rect", []),
		"scope_cells": gi.get("scope_cells", []),
		"ground_stats": gi.get("stats", {}),
		"camera_bbox": [bbox.position.x, bbox.position.y, bbox.size.x, bbox.size.y],
		"proxies": proxies.size(),
		"stats": stats.duplicate(true),
		"ysort_enabled": ysort != null and ysort.y_sort_enabled,
		"nodes": [ground.name if ground != null else "", decals.name if decals != null else "", ysort.name if ysort != null else ""],
		"visual_proto": visual_proto.info() if visual_proto != null else {},
	}

func _process(delta: float) -> void:
	if not active:
		return
	_poll_acc += delta
	_redraw_acc += delta
	var do_poll := _poll_acc >= POLL_INTERVAL_S
	if do_poll:
		_poll_acc = 0.0
		_scan_entities()
	var do_redraw := _redraw_acc >= REDRAW_INTERVAL_S
	if do_redraw:
		_redraw_acc = 0.0
	var dead: Array = []
	for eid in proxies.keys():
		var p: Variant = proxies[eid]
		if not is_instance_valid(p):
			dead.append(eid)
			continue
		var pr := p as Node2D
		var e: Variant = pr.ent
		if e == null or not is_instance_valid(e):
			pr.queue_free()
			dead.append(eid)
			continue
		var en := e as Node
		pr.position = IsoView.to_render(en.get("pos") as Vector2)
		if do_poll:
			_adopt_children(en, pr)
		if do_redraw:
			pr.queue_redraw()
	for eid in dead:
		proxies.erase(eid)
	stats["proxies"] = proxies.size()

func _scan_entities() -> void:
	for root in [world, entities_root]:
		if root == null or not is_instance_valid(root):
			continue
		for c in root.get_children():
			if not (c is Entity):
				continue
			var e := c as Entity
			if e.is_queued_for_deletion():
				continue
			var eid := e.get_instance_id()
			if proxies.has(eid):
				continue
			# 后补子节点（FX 等）：已有 proxy 时在 _process 的 _adopt 处理；这里只处理未代理实体
			if _legacy_seen.has(eid):
				if _has_canvas_children(e):
					_legacy_seen.erase(eid)
					_make_proxy(e)
				continue
			_make_proxy(e)
	stats["proxies"] = proxies.size()
	stats["unmirrored_legacy"] = _legacy_seen.size()

func _has_canvas_children(e: Node) -> bool:
	for c in e.get_children():
		if c is CanvasItem:
			return true
	return false

func _make_proxy(e: Entity) -> void:
	var p := IsoProxy.new()
	p.name = "Iso_" + String(e.name)
	p.ent = e
	p.render = self
	ysort.add_child(p)
	p.position = IsoView.to_render(e.pos)
	var moved := _adopt_children(e, p)
	if moved <= 0:
		ysort.remove_child(p)
		p.free()
		_legacy_seen[e.get_instance_id()] = true
		return
	# 仅隐藏实体自身绘制（物理体留逻辑树照跑）
	e.visible = false
	proxies[e.get_instance_id()] = p

func _adopt_children(e: Node, p: Node2D) -> int:
	var moved := 0
	for c in e.get_children():
		if c is CanvasItem and c.get_parent() == e:
			var ci := c as CanvasItem
			ci.reparent(p, false)
			moved += 1
	if moved > 0:
		stats["adopted_children"] = int(stats["adopted_children"]) + moved
	return moved

## proxy 自绘文字层（镜像实体原 _draw；调用发生在 IsoProxy._draw 内 → p 处于绘制态，可直接在 p 上 draw_*）
func draw_overlay(p: Node2D, e: Node) -> void:
	stats["legacy_draw_calls"] = int(stats.get("legacy_draw_calls", 0)) + 1
	if e.has_method("get_bubble_text"):
		_overlay_partner(p, e)
	elif e.has_method("speed_px_s"):
		_overlay_player(p, e)
	elif e.get("subkind") != null:
		_overlay_world_object(p, e)

func _overlay_player(p: Node2D, e: Node) -> void:
	var verb := String(e.call("get_action_verb"))
	if verb != "":
		var short := String({"interact": "采集", "attack": "攻击", "pickup": "拾取", "move_to": "移动", "eat": "进食"}.get(verb, verb))
		var tw := FONT.get_string_size(short, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
		p.draw_string(FONT, Vector2(-tw * 0.5, -54.0), short, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1.0, 0.86, 0.45))
	var nm := "你"
	var tw2 := FONT.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
	p.draw_string(FONT, Vector2(-tw2 * 0.5, 36.0), nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.86, 0.95, 0.94, 0.9))

func _overlay_partner(p: Node2D, e: Node) -> void:
	if e.get("_actor") == null:
		return
	# 沉默姿态/微行为小图标（镜像 partner._draw 文案层；姿态本身由 partner._process 对 sprite 做）
	var pose := String(e.call("get_silence_pose"))
	var now_ms := Time.get_ticks_msec()
	var ph := float(now_ms - int(e.get("silence_started_ms"))) / 1000.0
	var mic: Variant = e.get("micro")
	if pose == "tilt":
		p.draw_string(FONT, Vector2(14.0, -34.0), "？", HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(0.72, 0.92, 1.0))
	elif pose == "sigh":
		for i in 3:
			var u := fmod(ph * 1.5 + float(i) * 0.33, 1.0)
			p.draw_circle(Vector2(13.0 + u * 16.0, -24.0 - u * 18.0), 4.0 * (1.0 - u) + 1.0, Color(0.82, 0.82, 0.80, 0.8 * (1.0 - u * 0.5)))
	elif pose == "work":
		for i in 3:
			var u2 := fmod(ph * 2.0 + float(i) * 0.33, 1.0)
			p.draw_circle(Vector2(-10.0 + float(i) * 10.0, -40.0 - u2 * 8.0), 2.6, Color(1.0, 0.86, 0.45, 0.9 * (1.0 - u2 * 0.4)))
	elif mic != null and bool(e.get("micro_enabled")) and String(mic.cur_behavior) == "scratch_head":
		p.draw_string(FONT, Vector2(10.0 + sin(now_ms / 120.0) * 2.0, -36.0), "…", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(1.0, 0.86, 0.62, 0.9))
	var override := bool(e.call("bubble_is_override"))
	var txt := String(e.call("get_bubble_text"))
	if txt != "":
		var tw := FONT.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
		var bubble := Rect2(-tw * 0.5 - 12.0, -64.0, tw + 24.0, 22.0)
		var sb: StyleBoxFlat = e.call("_bubble_style")
		sb.bg_color = Color(0.99, 0.97, 0.88, 0.97) if override else Color(0.98, 0.93, 0.80, 0.95)
		sb.border_color = Color(0.70, 0.52, 0.24) if override else Color(0.55, 0.36, 0.18)
		p.draw_style_box(sb, bubble)
		p.draw_string(FONT, Vector2(-tw * 0.5, -48.0), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.16, 0.10, 0.06))
	var nm := "搭子"
	var tw2 := FONT.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
	p.draw_string(FONT, Vector2(-tw2 * 0.5, 36.0), nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1.0, 0.88, 0.70, 0.92))

func _overlay_world_object(p: Node2D, e: Node) -> void:
	# 与原 WorldObject._draw 同判据：贴图缺失走 _draw_legacy 的实体不在这里画（其本体也未代理）
	if e.get("_sprite") == null and e.get("_actor") == null:
		return
	var hit_r := float(e.get("hit_radius"))
	var art_top := float(e.get("_art_top"))
	if bool(e.get("_label_near")):
		var txt := String(e.get("label"))
		var sub := String(e.get("subkind"))
		if sub == "threat":
			txt += " HP %d" % int(round(float(e.get("hp"))))
		elif int(e.get("remaining")) > 0 and String(e.get("entity_kind")) == "resource":
			txt += " ×%d" % int(e.get("remaining"))
		var fs := 14
		var tw := FONT.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		p.draw_string(FONT, Vector2(-tw * 0.5, hit_r + 22.0), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.93, 0.89, 0.80, 0.92))
	var verb := String(e.call("get_action_verb"))
	if verb != "":
		var short := String({"interact": "采集", "attack": "攻击", "pickup": "拾取"}.get(verb, verb))
		var tw2 := FONT.get_string_size(short, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
		p.draw_string(FONT, Vector2(-tw2 * 0.5, -maxf(hit_r, art_top) - 24.0), short, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1.0, 0.86, 0.45))