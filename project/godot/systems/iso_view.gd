extends RefCounted
## T-093 E1：2:1 等距投影唯一真源（渲染壳；逻辑内核/物理/walkmask 不动，只做坐标投影）
## 约定（实测自 T-092 小样 + Godot 4.8 DIAMOND_DOWN）：
##   · 逻辑坐标 = 世界 px（1 m = 32 px，EntityAPI.PX_PER_M=32；世界 4096×2560，原点 (0,0)）
##   · 等距渲染坐标 = TileMapLayer(TILE_SHAPE_ISOMETRIC + TILE_LAYOUT_DIAMOND_DOWN) 的层本地坐标
##       正向：iso.x = ((x - y)/cell + 1) * tile_w/2
##             iso.y = ((x + y)/cell + 1) * tile_h/2      （+1 即 Godot map_to_local 的半格原点偏移）
##       逆向：u = iso.x/(tile_w/2) - 1 = (x - y)/cell ; v = iso.y/(tile_h/2) - 1 = (x + y)/cell
##             x = (u + v) * cell/2 ; y = (v - u) * cell/2
##   · 连续化：to_render(cell 左上角逻辑坐标) 与 TileMapLayer.map_to_local(cell) 精确相等（见 iso_render_test）
##   · Y-Sort 深度键 = to_render(p).y（随逻辑 x+y 单调递增；x+y 越大越靠前/越先画）
## 真源：project/config/s2_tiles.json（projection / tile_size / logic_cell_px / scope_rect_px）

const CONFIG_SUBDIR := "config"
const CONFIG_NAME := "s2_tiles.json"
const PROJECTION_ISO := "iso_2_1"
# whitelist: 缺省回退（真值读 s2_tiles.json::tile_size / logic_cell_px；T-093 锁 48×24 + cell 32）
const FALLBACK_TILE_W := 48
const FALLBACK_TILE_H := 24
const FALLBACK_CELL_PX := 32.0

static var _cfg: Dictionary = {}
static var _cfg_loaded: bool = false

static func config() -> Dictionary:
	if _cfg_loaded:
		return _cfg
	_cfg_loaded = true
	_cfg = {}
	var p := ProcManager.default_project_dir().path_join(CONFIG_SUBDIR).path_join(CONFIG_NAME)
	if FileAccess.file_exists(p):
		var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(p))
		if d is Dictionary:
			_cfg = d as Dictionary
	return _cfg

static func reload_config() -> void:
	_cfg_loaded = false
	_cfg = {}

static func projection() -> String:
	return String(config().get("projection", ""))

static func config_enabled() -> bool:
	var c := config()
	return bool(c.get("enabled", false)) and projection() == PROJECTION_ISO

## 投影只在 map2_v1 档生效（map_v1 / fixture 等旧档位保持旧口径零影响）
static func map_profile_ok() -> bool:
	return GameTables.get_shared().map_profile_name() == GameTables.MAP_PROFILE_MAP2

static func is_active() -> bool:
	return config_enabled() and map_profile_ok()

static func tile_w() -> int:
	var c := config()
	var ts: Variant = c.get("tile_size", null)
	if typeof(ts) == TYPE_ARRAY and (ts as Array).size() >= 2:
		var w := int((ts as Array)[0])
		if w > 0:
			return w
	return int(c.get("tile_w", FALLBACK_TILE_W))

static func tile_h() -> int:
	var c := config()
	var ts: Variant = c.get("tile_size", null)
	if typeof(ts) == TYPE_ARRAY and (ts as Array).size() >= 2:
		var h := int((ts as Array)[1])
		if h > 0:
			return h
	return int(c.get("tile_h", FALLBACK_TILE_H))

static func cell_px() -> float:
	return float(config().get("logic_cell_px", FALLBACK_CELL_PX))

static func scope_rect() -> Rect2:
	var v: Variant = config().get("scope_rect_px", null)
	if typeof(v) == TYPE_ARRAY and (v as Array).size() >= 4:
		var a := v as Array
		return Rect2(float(a[0]), float(a[1]), float(a[2]), float(a[3]))
	return Rect2()

## 逻辑 px → 等距渲染 px
static func to_render(p: Vector2) -> Vector2:
	var cell := cell_px()
	var hw := float(tile_w()) * 0.5
	var hh := float(tile_h()) * 0.5
	return Vector2(((p.x - p.y) / cell + 1.0) * hw, ((p.x + p.y) / cell + 1.0) * hh)

## 等距渲染 px → 逻辑 px
static func to_logic(r: Vector2) -> Vector2:
	var cell := cell_px()
	var hw := float(tile_w()) * 0.5
	var hh := float(tile_h()) * 0.5
	var u := r.x / hw - 1.0
	var v := r.y / hh - 1.0
	return Vector2((u + v) * cell * 0.5, (v - u) * cell * 0.5)

## 逻辑 px → 逻辑格（1 格 = cell_px = 1 m）
static func cell_of(p: Vector2) -> Vector2i:
	var cell := cell_px()
	return Vector2i(int(floor(p.x / cell)), int(floor(p.y / cell)))

## 逻辑格 → 该格中心逻辑 px
static func cell_center(cx: int, cy: int) -> Vector2:
	var cell := cell_px()
	return Vector2((float(cx) + 0.5) * cell, (float(cy) + 0.5) * cell)

## 屏幕轴方向（WASD：右=+x 下=+y）→ 逻辑方向（未归一；调用方 need normalize）
## 屏幕↑ (0,-1) → 逻辑 (-1,-1)（西北）；屏幕→ (1,0) → 逻辑 (1,-1)（东北）
static func screen_to_logic_dir(d: Vector2) -> Vector2:
	var cell := cell_px()
	var hw := float(tile_w()) * 0.5
	var hh := float(tile_h()) * 0.5
	var u := d.x / hw
	var v := d.y / hh
	return Vector2((u + v) * cell * 0.5, (v - u) * cell * 0.5)

## 逻辑矩形 → 等距包围盒（AABB）
static func iso_bbox_of_rect(r: Rect2) -> Rect2:
	var pts := [
		to_render(r.position),
		to_render(Vector2(r.end.x, r.position.y)),
		to_render(Vector2(r.position.x, r.end.y)),
		to_render(r.end),
	]
	var mn: Vector2 = pts[0]
	var mx: Vector2 = pts[0]
	for q in pts:
		var p: Vector2 = q
		mn = Vector2(minf(mn.x, p.x), minf(mn.y, p.y))
		mx = Vector2(maxf(mx.x, p.x), maxf(mx.y, p.y))
	return Rect2(mn, mx - mn)

## Y-Sort 深度键（越大越靠前）：= to_render(p).y
static func depth_y(p: Vector2) -> float:
	return to_render(p).y