class_name S2WorldView
extends Node2D
## S2.1 步1 · 地表/物件视图（config 驱动，格网驱动渲染）。
## Ground 地表层按格网取样着色（占位色块，非旧烘焙大图）；Decals 视觉层；
## Objects 物件层 Y-Sort，脚底锚点=碰撞锚点=排序锚点；光效/粒子挂点为空壳节点。
## 贴图缺失或加载失败回退占位多边形；真实 props 经对象池 acquire 复用。

var grid: S2WorldGrid = null
var objects: S2WorldObjects = null
var pool: S2ObjectPool = null
var _ground: Node2D
var _decals: Node2D
var _objects: Node2D
var _fx_hooks: Dictionary = {}
var _object_nodes: Array = []

func setup(g: S2WorldGrid, o: S2WorldObjects, p: S2ObjectPool = null) -> void:
	grid = g
	objects = o
	pool = p
	_ground = Node2D.new()
	_ground.name = "Ground"
	add_child(_ground)
	_decals = Node2D.new()
	_decals.name = "Decals"
	add_child(_decals)
	_objects = Node2D.new()
	_objects.name = "Objects"
	_objects.y_sort_enabled = true
	add_child(_objects)
	_build_object_nodes()
	queue_redraw()

func _draw() -> void:
	if grid == null:
		return
	var eco_colors: Dictionary = grid.cfg.get("eco_colors", {})
	for c in grid.cols:
		for r in grid.rows:
			var center := grid.world_of_cell(Vector2i(c, r))
			var walk := grid.walk(c, r)
			var eco := grid.eco(c, r)
			var col: Color = Color.from_string(str(eco_colors.get(eco + "_" + walk, "#777777")), Color.GRAY)
			var half_w := grid.tile_w / 2
			var half_h := grid.tile_h / 2
			var pts := PackedVector2Array([
				center + Vector2(0, -half_h),
				center + Vector2(half_w, 0),
				center + Vector2(0, half_h),
				center + Vector2(-half_w, 0),
			])
			draw_colored_polygon(pts, col)

func _make_wrapper(def: Dictionary) -> Node2D:
	var node := Node2D.new()
	node.name = str(def.get("label", "prop"))
	var art := str(def.get("art", ""))
	var tex: Texture2D = null
	if art != "" and ResourceLoader.exists(art):
		tex = load(art) as Texture2D
	if tex != null:
		var sprite := Sprite2D.new()
		sprite.texture = tex
		var tex_h := float(tex.get_height())
		var target_h := float(def.get("target_h_mid", 0))
		if target_h > 0 and tex_h > 0:
			var s := target_h / tex_h
			sprite.scale = Vector2(s, s)
			sprite.offset = Vector2(0.0, tex_h / 2.0)
		else:
			sprite.offset = Vector2(0.0, tex_h / 2.0)
		node.add_child(sprite)
		if str(def.get("quality_status", "")) == "temp_candidate":
			var ring := Polygon2D.new()
			var rr := grid.tile_w / 4
			ring.polygon = PackedVector2Array([
				Vector2(rr, 0), Vector2(0, rr), Vector2(-rr, 0), Vector2(0, -rr)])
			ring.color = Color.from_string("#e666e659", Color.MAGENTA)
			node.add_child(ring)
	else:
		var poly := Polygon2D.new()
		var qw := grid.tile_w / 4
		var qh := grid.tile_h / 4
		poly.polygon = PackedVector2Array([
			Vector2(-qw, -qh), Vector2(qw, -qh), Vector2(qw, qh), Vector2(-qw, qh)])
		poly.color = Color.from_string("#b8a8c8", Color.GRAY)
		node.add_child(poly)
	return node

func _build_object_nodes() -> void:
	if objects == null:
		return
	for pl in objects.placements:
		if pl["cell"].x < 0:
			continue
		var def: Dictionary = pl["def"]
		var wrapper: Node2D
		var key := str(def.get("category", "prop"))
		if pool != null:
			wrapper = pool.acquire(key, func(): return _make_wrapper(def)) as Node2D
		else:
			wrapper = _make_wrapper(def)
		wrapper.name = pl["obj_id"]
		wrapper.position = grid.world_of_cell(pl["cell"])
		var fx_raw: Variant = def.get("fx_hook", "")
		var fx_key := str(fx_raw) if fx_raw != null else ""
		if fx_key != "":
			var hook := Node2D.new()
			hook.name = "Fx_" + fx_key
			wrapper.add_child(hook)
			_fx_hooks[fx_key] = hook
		var layer: Node2D = _objects
		if str(def.get("category", "")) == "decal":
			layer = _decals
		layer.add_child(wrapper)
		_object_nodes.append({"node": wrapper, "placement": pl})

func object_nodes() -> Array:
	return _object_nodes

func fx_hook_nodes() -> Dictionary:
	return _fx_hooks

func object_layer_y_sorted() -> bool:
	return _objects.y_sort_enabled if _objects != null else false
