class_name S2WorldObjects
extends RefCounted
## S2.1 步1 · 物件注册表：footprint（碰撞挡人挡怪）与 hit_shape（点选命中）分离；
## 锚点 = 脚底 = 碰撞 = 排序锚点。auto_place 物件按格网规则自动分配落点：
## eco 匹配 / walk=land / reachable / keepout；blocking 占用 footprint，非阻挡与 decal 不占地。

var cfg: Dictionary = {}
var grid: S2WorldGrid = null
var placements: Array = []

func setup(c: Dictionary, g: S2WorldGrid) -> void:
	cfg = c
	grid = g
	var defs: Dictionary = cfg.get("objects", {})
	# 显式手动落点（若有）
	for p in cfg.get("placements", []):
		var obj_id = str(p.get("obj", ""))
		var def: Dictionary = defs.get(obj_id, {})
		var cell_arr: Array = p.get("cell", [])
		var cell := Vector2i(int(cell_arr[0]), int(cell_arr[1])) if cell_arr.size() >= 2 else Vector2i.ZERO
		placements.append({"obj_id": obj_id, "def": def, "cell": cell,
			"zone": str(p.get("zone", "")), "valid": false, "invalid_reason": ""})
	_allocate_auto(defs)
	_register_footprints()

func defs() -> Dictionary:
	return cfg.get("objects", {})

func _candidate_cells() -> Dictionary:
	var out: Dictionary = {}
	var legal: Array = grid.legal_spawn_cells()
	for cc in legal:
		var eco := grid.eco(cc.x, cc.y)
		if not out.has(eco):
			out[eco] = []
		out[eco].append(cc)
	return out

func _allocate_auto(defs: Dictionary) -> void:
	var candidates := _candidate_cells()
	var order: Array = []
	for id in defs.keys():
		if bool(defs[id].get("auto_place", false)):
			order.append(str(id))
	# 分配序：blocking 优先（占格最重），其次非阻挡 prop，最后 decal
	order.sort_custom(func(a: String, b: String) -> bool:
		var da: Dictionary = defs[a]
		var db: Dictionary = defs[b]
		var ba := bool(da.get("blocking", false))
		var bb := bool(db.get("blocking", false))
		if ba != bb:
			return ba
		var ca := str(da.get("category", ""))
		var cb := str(db.get("category", ""))
		return ca < cb)
	var used := {}
	for id in order:
		var def: Dictionary = defs[id]
		var eco := str(def.get("eco", ""))
		var pool: Array = candidates.get(eco, [])
		var cell := Vector2i(-1, -1)
		var reason := ""
		var placed := false
		if bool(def.get("blocking", false)):
			for cc in pool:
				var occ: Dictionary = grid.can_occupy(cc, def.get("footprint_m", []))
				if bool(occ.get("ok", false)):
					cell = cc
					break
			if cell.x >= 0:
				grid.register_footprint(cell, def.get("footprint_m", []), id)
				placed = true
			else:
				reason = "no_free_cell"
		else:
			for cc in pool:
				if not used.has(_key(cc)) and not grid.is_occupied(cc.x, cc.y):
					cell = cc
					break
			if cell.x >= 0:
				placed = true
			else:
				reason = "no_free_cell"
		if cell.x >= 0:
			used[_key(cell)] = true
		placements.append({"obj_id": id, "def": def, "cell": cell,
			"zone": eco, "valid": placed, "invalid_reason": reason})

func _key(v: Vector2i) -> String:
	return str(v.x) + "," + str(v.y)

func _register_footprints() -> void:
	## footprint 已在 _allocate_auto 即时注册；此处只做落点复核（边界 / 未落 blocked）。
	for pl in placements:
		var def: Dictionary = pl["def"]
		if not bool(def.get("blocking", false)):
			continue
		if pl["cell"].x < 0:
			continue
		var ok := grid.in_bounds(pl["cell"].x, pl["cell"].y) and grid.walk(pl["cell"].x, pl["cell"].y) != "blocked"
		pl["valid"] = ok
		if not ok:
			pl["invalid_reason"] = "bad_ground"

func hit_radius_px(def: Dictionary) -> float:
	var hs: Dictionary = def.get("hit_shape_m", {})
	var r_m := float(hs.get("radius", 0.0))
	return r_m * maxf(grid.px_per_m, 1.0)

## 点选命中：只走 hit_shape，与 footprint 阻挡无关。返回命中的 placement 列表。
func hit_test(world_pos: Vector2) -> Array:
	var hits: Array = []
	for pl in placements:
		if pl["cell"].x < 0:
			continue
		var def: Dictionary = pl["def"]
		var anchor_world := grid.world_of_cell(pl["cell"])
		if world_pos.distance_to(anchor_world) <= hit_radius_px(def):
			hits.append(pl)
	return hits

func blocking_at(c: int, r: int) -> bool:
	return grid.is_occupied(c, r)

func real_count() -> int:
	var n := 0
	for pl in placements:
		if not bool(pl["def"].get("placeholder", true)):
			n += 1
	return n

func dump() -> Dictionary:
	var out: Array = []
	var counts := {"real": 0, "temp": 0, "placeholder": 0, "decal": 0, "blocking": 0, "invalid": 0}
	for pl in placements:
		var def: Dictionary = pl["def"]
		var qs := str(def.get("quality_status", ""))
		if bool(def.get("placeholder", true)):
			counts["placeholder"] += 1
		elif qs == "temp_candidate":
			counts["temp"] += 1
		else:
			counts["real"] += 1
		if str(def.get("category", "")) == "decal":
			counts["decal"] += 1
		if bool(def.get("blocking", false)):
			counts["blocking"] += 1
		if not pl["valid"] and pl["cell"].x >= 0:
			counts["invalid"] += 1
		out.append({
			"obj_id": pl["obj_id"], "cell": [pl["cell"].x, pl["cell"].y],
			"zone": pl["zone"], "valid": pl["valid"], "invalid_reason": pl["invalid_reason"],
			"blocking": bool(def.get("blocking", false)),
			"category": str(def.get("category", "")),
			"footprint_m": def.get("footprint_m", []),
			"hit_shape_m": def.get("hit_shape_m", {}),
			"quality_status": qs, "placeholder": bool(def.get("placeholder", true)),
			"art": str(def.get("art", "")), "label": str(def.get("label", "")),
		})
	return {"placements": out, "count": placements.size(), "counts": counts}
