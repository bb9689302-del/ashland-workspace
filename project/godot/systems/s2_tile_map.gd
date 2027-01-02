class_name S2TileMapLayer
extends TileMapLayer
## T-093 / T-092 §8：2:1 等距地表 TileMapLayer（ISOMETRIC + DIAMOND_DOWN，48×24；逻辑格 32px=1m）
##   · TileSet.tile_shape = TILE_SHAPE_ISOMETRIC，tile_layout = TILE_LAYOUT_DIAMOND_DOWN，tile_size = [48,24]
##   · 格坐标 = 逻辑格 (cx,cy) = floor(逻辑px / 32)：地图格即 1m 网格；map_to_local(cx,cy) 即等距渲染坐标
##     （iso_view.gd::to_render(cell 左上角) == map_to_local(cell)，实测见 tests/iso_render_test.gd）
##   · Base 层（本节点）：三生态 ground（每生态 4 变体 atlas，按格哈希选变体；临时 flat 顶面 atlas 占位）
##   · 只铺 scope_rect_px（逻辑 px，32 对齐）内；scope 外不画（E1 一屏切片；P1 全图时 scope 置 null → 全图）
##   · 过渡件（iso Dual Grid 16 件/对）与 decal 见 T-093 基线：待美术真件到件后接入；本层 E1 不画厚度/描边
##     （flat 顶面：Gemini 板内格间无厚度，只有平台南缘有 lip）
##   · 碰撞/可行走仍走 world walkmask/connector 语义（逻辑内核不动）
## 数据真源：project/config/s2_tiles.json；生态分区：s2_ecos.json::zones.rects（逻辑 px）
## 临时贴图：res://assets/jintu/tiles/iso/iso_{wl,oa,mu}_ground.png（art_status=temp_pipeline_only，真件同名替换）

const CONFIG_SUBDIR := "config"
const CONFIG_NAME := "s2_tiles.json"
const IsoView = preload("res://systems/iso_view.gd")

var cfg: Dictionary = {}
var projection: String = ""
var tile_w: int = 48   # whitelist: 缺省回退，真值读 s2_tiles.json::tile_size
var tile_h: int = 24
var cell_px: float = 32.0   # whitelist: 缺省回退，真值读 s2_tiles.json::logic_cell_px
var full_cols: int = 0
var full_rows: int = 0
var world_rect: Rect2 = Rect2()
var scope_rect: Rect2 = Rect2()
var scope_cells: Rect2i = Rect2i()
var eco_order: Array = []
var eco_rects: Dictionary = {}
var dual_layer: TileMapLayer = null   # E1：iso Dual Grid 16 件待美术到件，未启用
var tileset_ok: bool = false
var stats: Dictionary = {}

var _tileset: TileSet = null
var _ground_ecos: Array = []   # eco 序 → {source_id, cols, rows, tex} 或 {}
var _fallback_idx: int = 0
var _primes: Array = [1, 1]

func is_configured() -> bool:
	return tileset_ok

## p_tile_hint：保留旧签名兼容（等距 tile 尺寸一律读 s2_tiles.json::tile_size）
func configure(p_world_rect: Rect2, _p_tile_hint: int = 0) -> bool:
	tileset_ok = false
	stats = {}
	world_rect = p_world_rect
	if not _load_cfg():
		push_warning("S2TileMapLayer: s2_tiles.json 缺失 → 不启用 iso tile 地表")
		return false
	_apply_cfg()
	if projection != IsoView.PROJECTION_ISO:
		push_warning("S2TileMapLayer: projection=%s 非 iso_2_1（T-093 只支持 2:1 等距，48 方格口径已作废）" % projection)
		return false
	if not bool(cfg.get("enabled", true)):
		return false
	if world_rect.position != Vector2.ZERO:
		# iso_view 约定世界原点 (0,0)；map2_v1 世界框 (0,0,4096,2560) 满足
		push_warning("S2TileMapLayer: 世界原点非 (0,0)（%s）→ iso 投影仍按 (0,0) 约定" % str(world_rect.position))
	_load_eco_rects()
	if not _build_tileset():
		push_warning("S2TileMapLayer: TileSet 构建失败（iso 贴图缺失/未 import？）→ iso 地表不可用")
		return false
	name = String(cfg.get("layer_base_name", "TileBase"))
	tile_set = _tileset
	# Godot DIAMOND_DOWN：map_to_local(cx,cy) = ((cx−cy+1)*tw/2, (cx+cy+1)*th/2) = to_render(逻辑格左上角)
	# → 把地表层下移半格高（th/2），使格 (cx,cy) 的菱形中心 == IsoView.to_render(cell_center(cx,cy))，
	#   菱形恰好覆盖逻辑格 [cx*32,(cx+1)*32]×[cy*32,(cy+1)*32] 的投影；实体/相机/反投影仍全走 IsoView 不需要改。
	position = Vector2(0.0, float(tile_h) * 0.5)
	z_index = int((cfg.get("fallback", {}) as Dictionary).get("z_index", -1))
	_paint_base()
	tileset_ok = true
	return true

func info() -> Dictionary:
	return {
		"enabled": tileset_ok,
		"projection": projection,
		"art_status": String(cfg.get("art_status", "")),
		"tile_w": tile_w,
		"tile_h": tile_h,
		"logic_cell_px": cell_px,
		"full_cols": full_cols,
		"full_rows": full_rows,
		"scope_rect": [scope_rect.position.x, scope_rect.position.y, scope_rect.size.x, scope_rect.size.y],
		"scope_cells": [scope_cells.position.x, scope_cells.position.y, scope_cells.size.x, scope_cells.size.y],
		"has_dual": dual_layer != null,
		"stats": stats.duplicate(true),
	}

# —— 配置 ——
func _load_cfg() -> bool:
	cfg = {}
	var p := ProcManager.default_project_dir().path_join(CONFIG_SUBDIR).path_join(CONFIG_NAME)
	if FileAccess.file_exists(p):
		var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(p))
		if d is Dictionary:
			cfg = d
	return not cfg.is_empty()

func _apply_cfg() -> void:
	projection = String(cfg.get("projection", ""))
	tile_w = IsoView.tile_w()
	tile_h = IsoView.tile_h()
	cell_px = IsoView.cell_px()
	eco_order = cfg.get("eco_order", [])
	if typeof(eco_order) != TYPE_ARRAY:
		eco_order = []
	full_cols = maxi(1, int(ceil(world_rect.size.x / cell_px)))
	full_rows = maxi(1, int(ceil(world_rect.size.y / cell_px)))
	scope_rect = _rect_from_px(cfg.get("scope_rect_px", null))
	if scope_rect.size.x <= 0.0 or scope_rect.size.y <= 0.0:
		scope_rect = world_rect
	scope_rect = scope_rect.intersection(world_rect)
	var c0 := clampi(int(floor((scope_rect.position.x - world_rect.position.x) / cell_px)), 0, full_cols)
	var r0 := clampi(int(floor((scope_rect.position.y - world_rect.position.y) / cell_px)), 0, full_rows)
	var c1 := clampi(int(ceil((scope_rect.end.x - world_rect.position.x) / cell_px)), c0, full_cols)
	var r1 := clampi(int(ceil((scope_rect.end.y - world_rect.position.y) / cell_px)), r0, full_rows)
	scope_cells = Rect2i(c0, r0, c1 - c0, r1 - r0)
	var fb: Dictionary = cfg.get("fallback", {}) if typeof(cfg.get("fallback", {})) == TYPE_DICTIONARY else {}
	var fb_eco := String(fb.get("eco", ""))
	_fallback_idx = 0
	for i in range(eco_order.size()):
		if String(eco_order[i]) == fb_eco:
			_fallback_idx = i
	if _fallback_idx < 0 or _fallback_idx >= eco_order.size():
		_fallback_idx = 0
	var pr: Variant = fb.get("variant_primes", [])
	if typeof(pr) == TYPE_ARRAY and (pr as Array).size() >= 2:
		_primes = pr
	else:
		_primes = [1, 1]

func _rect_from_px(v: Variant) -> Rect2:
	if typeof(v) == TYPE_ARRAY and (v as Array).size() >= 4:
		var a := v as Array
		return Rect2(float(a[0]), float(a[1]), float(a[2]), float(a[3]))
	return Rect2()

func _eco_cfg(eid: String) -> Dictionary:
	var ecos: Variant = cfg.get("ecos", {})
	if typeof(ecos) != TYPE_DICTIONARY:
		return {}
	var ed: Variant = (ecos as Dictionary).get(eid, null)
	if typeof(ed) != TYPE_DICTIONARY:
		return {}
	return ed as Dictionary

func _load_eco_rects() -> void:
	eco_rects = {}
	var all: Dictionary = GameTables.get_shared().s2_ecos_all()
	var zones: Variant = all.get("zones", null)
	if typeof(zones) != TYPE_DICTIONARY:
		return
	var rects: Variant = (zones as Dictionary).get("rects", null)
	if typeof(rects) != TYPE_ARRAY:
		return
	for it in rects:
		if typeof(it) != TYPE_DICTIONARY:
			continue
		var d := it as Dictionary
		var eid := String(d.get("eco_id", ""))
		var r := _rect_from_px(d.get("rect_px", null))
		if eid != "" and r.size.x > 0.0 and r.size.y > 0.0:
			eco_rects[eid] = r

# —— TileSet（ISOMETRIC / DIAMOND_DOWN）——
func _make_atlas_source(path: String, cols_n: int, rows_n: int, sid: int) -> Dictionary:
	if path == "" or cols_n <= 0 or rows_n <= 0:
		return {}
	var tex := JintuArt.tex(path)
	if tex == null:
		push_warning("S2TileMapLayer: iso 贴图缺失 " + path)
		return {}
	var src := TileSetAtlasSource.new()
	src.texture = tex
	src.texture_region_size = Vector2i(tile_w, tile_h)
	for r in range(rows_n):
		for c in range(cols_n):
			src.create_tile(Vector2i(c, r))
	_tileset.add_source(src, sid)
	return {"source_id": sid, "cols": cols_n, "rows": rows_n, "tex": path}

func _build_tileset() -> bool:
	tileset_ok = false
	_tileset = TileSet.new()
	_tileset.tile_shape = TileSet.TILE_SHAPE_ISOMETRIC
	_tileset.tile_layout = TileSet.TILE_LAYOUT_DIAMOND_DOWN
	_tileset.tile_size = Vector2i(tile_w, tile_h)
	_ground_ecos.clear()
	var sid := 0
	var any_ground := false
	var fb: Dictionary = cfg.get("fallback", {}) if typeof(cfg.get("fallback", {})) == TYPE_DICTIONARY else {}
	for i in range(eco_order.size()):
		var eid := String(eco_order[i])
		var ed := _eco_cfg(eid)
		var g := _make_atlas_source(String(ed.get("ground_tex", "")), int(ed.get("ground_cols", 1)), int(ed.get("ground_rows", 1)), sid)
		if g.is_empty() and i == _fallback_idx:
			g = _make_atlas_source(String(fb.get("ground_tex", "")), int(fb.get("ground_cols", 1)), 1, sid)
		if g.is_empty():
			_ground_ecos.append({})
		else:
			_ground_ecos.append(g)
			sid += 1
			any_ground = true
	if not any_ground:
		return false
	if _ground_ecos.size() <= _fallback_idx or (_ground_ecos[_fallback_idx] as Dictionary).is_empty():
		_fallback_idx = 0
		for i in range(_ground_ecos.size()):
			if not (_ground_ecos[i] as Dictionary).is_empty():
				_fallback_idx = i
				break
	return true

# —— 生态查询（逻辑格坐标，范围外按边夹取）——
func _eco_index_at_cell(cx: int, cy: int) -> int:
	var p := world_rect.position + (Vector2(cx, cy) + Vector2(0.5, 0.5)) * cell_px
	for i in range(eco_order.size()):
		var eid := String(eco_order[i])
		var r: Variant = eco_rects.get(eid, null)
		if typeof(r) == TYPE_RECT2 and (r as Rect2).has_point(p):
			return i
	return _fallback_idx

func _cell_eco_clamped(cx: int, cy: int) -> int:
	return _eco_index_at_cell(clampi(cx, 0, full_cols - 1), clampi(cy, 0, full_rows - 1))

# —— 上屏：Base（等距格坐标 = 逻辑格）——
func _paint_base() -> void:
	clear()
	stats = {
		"tile_w": tile_w, "tile_h": tile_h, "logic_cell_px": cell_px,
		"full_cols": full_cols, "full_rows": full_rows,
		"scope_cells": [scope_cells.position.x, scope_cells.position.y, scope_cells.size.x, scope_cells.size.y],
		"base_cells": 0, "dual_cells": 0,
		"eco_cells": {}, "variant_used": {},
	}
	var eco_cells: Dictionary = {}
	var variant_used: Dictionary = {}
	var pr0: int = int(_primes[0]) if _primes.size() > 0 else 1
	var pr1: int = int(_primes[1]) if _primes.size() > 1 else 1
	var painted := 0
	for cy in range(scope_cells.position.y, scope_cells.end.y):
		for cx in range(scope_cells.position.x, scope_cells.end.x):
			var idx := _eco_index_at_cell(cx, cy)
			var g: Dictionary = _ground_ecos[idx] if idx < _ground_ecos.size() else {}
			if g.is_empty():
				idx = _fallback_idx
				g = _ground_ecos[idx] if idx < _ground_ecos.size() else {}
			if g.is_empty():
				continue
			var cols_n := int(g.get("cols", 1))
			var h: int = abs(((cx * pr0) ^ (cy * pr1) ^ (cx * cy)) + pr0)
			var v: int = h % maxi(1, cols_n)
			set_cell(Vector2i(cx, cy), int(g.get("source_id", -1)), Vector2i(v, 0), 0)
			painted += 1
			var en := String(eco_order[idx])
			eco_cells[en] = int(eco_cells.get(en, 0)) + 1
			var vk := en + ":" + str(v)
			variant_used[vk] = int(variant_used.get(vk, 0)) + 1
	stats["base_cells"] = painted
	stats["eco_cells"] = eco_cells
	stats["variant_used"] = variant_used