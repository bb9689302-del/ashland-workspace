class_name S2WorldStage
extends Node2D
## S2.1 世界舞台壳：读 S2WorldConfig 三表 → 对副本应用 TuningOverrides 点路径覆写 → 装配 grid/objects/pool/hooks/view。
## 占位标记：anchor_cell 玩家菱形 + camp_cell 搭子菱形 + 文字标签（占位文案取自 s2_app.json::placeholders）。
## rebuild() 清旧 view/markers 再建，确定性；不改 config 真源。

var _grid: S2WorldGrid
var _objects: S2WorldObjects
var _pool: S2ObjectPool
var _hooks: S2Hooks
var _view: S2WorldView
var _markers: Array = []
var _applied: Array = []
var _markers_visible: bool = true

func _ready() -> void:
	rebuild()

func _read_app_placeholders() -> Dictionary:
	var p := ProcManager.default_project_dir().path_join("config").path_join("s2_app.json")
	if not FileAccess.file_exists(p):
		return {}
	var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(p))
	var d: Dictionary = v if typeof(v) == TYPE_DICTIONARY else {}
	return d.get("placeholders", {})

func _apply_overrides(base: Dictionary, prefix: String) -> Dictionary:
	var out := base.duplicate(true)
	var ov := TuningOverrides.get_shared().overrides
	_applied = []
	for key in ov.keys():
		var k := str(key)
		if not k.begins_with(prefix):
			continue
		var rest := k.substr(prefix.length())
		_set_nested(out, rest, ov[key])
		_applied.append(k)
	return out

static func _get_nested(d: Dictionary, path: String) -> Variant:
	var cur: Variant = d
	for part in path.split("."):
		if typeof(cur) != TYPE_DICTIONARY or not (cur as Dictionary).has(part):
			return null
		cur = (cur as Dictionary)[part]
	return cur

static func _set_nested(d: Dictionary, path: String, val: Variant) -> void:
	var parts := path.split(".")
	var cur: Dictionary = d
	for i in range(parts.size() - 1):
		var part := parts[i]
		if not cur.has(part) or typeof(cur[part]) != TYPE_DICTIONARY:
			cur[part] = {}
		cur = cur[part]
	cur[parts[parts.size() - 1]] = val

func rebuild() -> void:
	for m in _markers:
		if is_instance_valid(m):
			m.queue_free()
	_markers.clear()
	if _view != null and is_instance_valid(_view):
		_view.queue_free()
	_view = null

	var cfg := S2WorldConfig.new()
	var all := cfg.load_all()
	var grid_cfg := _apply_overrides(all["grid"], "s2_world_grid.")
	var hooks_cfg := _apply_overrides(all["hooks"], "s2_world_hooks.")

	_grid = S2WorldGrid.new()
	_grid.setup(grid_cfg)
	_objects = S2WorldObjects.new()
	_objects.setup(all["objects"], _grid)
	_pool = S2ObjectPool.new()
	_pool.configure(hooks_cfg)
	_hooks = S2Hooks.new()
	_hooks.configure(hooks_cfg)
	_view = S2WorldView.new()
	_view.setup(_grid, _objects, _pool)
	add_child(_view)
	_build_markers()

func _build_markers() -> void:
	var ph := _read_app_placeholders()
	var anchor := _grid.anchor_cell()
	_add_marker(anchor, ph.get("player", {}), "player")
	var camp: Array = _grid.cfg.get("spawn", {}).get("camp_cell", [])
	if camp.size() >= 2:
		_add_marker(Vector2i(int(camp[0]), int(camp[1])), ph.get("partner", {}), "companion")

func _add_marker(cell: Vector2i, spec: Dictionary, tag: String) -> void:
	if not _grid.in_bounds(cell.x, cell.y):
		return
	var node := Node2D.new()
	node.name = "Marker_" + tag
	node.position = _grid.world_of_cell(cell)
	var col := Color.from_string(str(spec.get("color", "#e0c060")), Color.YELLOW)
	var poly := Polygon2D.new()
	var r := float(spec.get("radius", 10.0))
	poly.polygon = PackedVector2Array([Vector2(0, -r), Vector2(r, 0), Vector2(0, r), Vector2(-r, 0)])
	poly.color = col
	node.add_child(poly)
	var lbl := Label.new()
	lbl.text = str(spec.get("label", tag))
	lbl.position = Vector2(-40, r + 2.0)
	lbl.add_theme_color_override("font_color", col)
	node.add_child(lbl)
	add_child(node)
	node.visible = _markers_visible
	_markers.append(node)

func grid_node() -> S2WorldGrid:
	return _grid

func objects_node() -> S2WorldObjects:
	return _objects

func pool_node() -> S2ObjectPool:
	return _pool

func view_node() -> S2WorldView:
	return _view

func stats() -> Dictionary:
	if _grid == null:
		return {}
	return {
		"grid": _grid.dump(),
		"objects": _objects.dump(),
		"pool": _pool.stats(),
		"overrides_applied": _applied.duplicate(),
	}

func focus_world_pos() -> Vector2:
	if _grid == null:
		return Vector2.ZERO
	return _grid.world_of_cell(_grid.anchor_cell())

func set_markers_visible(v: bool) -> void:
	_markers_visible = v
	for m in _markers:
		if is_instance_valid(m):
			m.visible = v
