class_name S2WorldGrid
extends RefCounted
## S2.1 步1 · 逻辑世界地基格网（确定性 seed 生成；与地表贴图/旧像素掩码完全分离）
## 查询：eco/kind/walk/speed_mult/height/zone；footprint 占地与可走性分开判定；
## cell↔world 等距 2:1 互转；合法生成格 + flood 可达。数值全部读 config。

var cfg: Dictionary = {}
var cols: int = 0
var rows: int = 0
var tile_w: float = 0.0
var tile_h: float = 0.0
var px_per_m: float = 0.0

var _eco: Array = []
var _kind: Array = []
var _walk: Array = []
var _speed: Array = []
var _height: Array = []
var _zone: Array = []
var _occupied: Dictionary = {}
var _rng := RandomNumberGenerator.new()
var missing: Array[String] = []

func setup(c: Dictionary) -> void:
	cfg = c
	cols = int(cfg.get("cols", 0))
	rows = int(cfg.get("rows", 0))
	var tile: Array = cfg.get("tile", [])
	if tile.size() >= 2:
		tile_w = float(tile[0])
		tile_h = float(tile[1])
	px_per_m = float(cfg.get("px_per_m", 0.0))
	_rng.seed = int(cfg.get("seed", 0))
	_eco.resize(cols * rows)
	_kind.resize(cols * rows)
	_walk.resize(cols * rows)
	_speed.resize(cols * rows)
	_height.resize(cols * rows)
	_zone.resize(cols * rows)
	_build_cells()

func _idx(c: int, r: int) -> int:
	return c * rows + r

func in_bounds(c: int, r: int) -> bool:
	return c >= 0 and r >= 0 and c < cols and r < rows

func _build_cells() -> void:
	var zones: Dictionary = cfg.get("zones", {})
	var weights: Dictionary = cfg.get("kind_weights", {})
	var kinds: Dictionary = cfg.get("kinds", {})
	var anchor: Array = cfg.get("spawn", {}).get("anchor_cell", [])
	for c in cols:
		for r in rows:
			var eco := String(cfg.get("eco_default", "wl"))
			var nx := float(c) / float(maxi(cols - 1, 1))
			var ny := float(r) / float(maxi(rows - 1, 1))
			var best_d := 9.0
			for eco_id in zones.keys():
				var z: Dictionary = zones[eco_id]
				var center: Array = z.get("center", [0.5, 0.5])
				var rad := float(z.get("radius", 0.0))
				var d := Vector2(nx - float(center[0]), ny - float(center[1])).length()
				if d <= rad and d < best_d:
					eco = str(eco_id)
					best_d = d
			var w: Dictionary = weights.get(eco, {})
			var land_list: Array = w.get("land", [])
			var shallow_list: Array = w.get("shallow", [])
			var blocked_list: Array = w.get("blocked", [])
			var roll = _rng.randf()
			var shallow_frac := float(w.get("shallow_frac", 0.0))
			var blocked_frac := float(w.get("blocked_frac", 0.0))
			var bucket := "land"
			if roll < blocked_frac:
				bucket = "blocked"
			elif roll < blocked_frac + shallow_frac:
				bucket = "shallow"
			var pool: Array = []
			match bucket:
				"shallow": pool = shallow_list
				"blocked": pool = blocked_list
				_: pool = land_list
			var kind := ""
			if pool.is_empty():
				missing.append("kind_pool_empty::" + eco + "::" + bucket)
			else:
				kind = str(pool[_rng.randi_range(0, pool.size() - 1)])
			var kdef: Dictionary = kinds.get(kind, {})
			var zone := "world"
			if anchor.size() >= 2 and c == int(anchor[0]) and r == int(anchor[1]):
				zone = str(cfg.get("spawn", {}).get("zone_label", "出生点/营地"))
			var i := _idx(c, r)
			_eco[i] = eco
			_kind[i] = kind
			_walk[i] = String(kdef.get("walk", "land"))
			_speed[i] = float(kdef.get("speed_mult", 1.0))
			_height[i] = float(kdef.get("height", 0.0))
			_zone[i] = zone

# ---------- 查询 ----------
func eco(c: int, r: int) -> String:
	return str(_eco[_idx(c, r)]) if in_bounds(c, r) else ""
func kind(c: int, r: int) -> String:
	return str(_kind[_idx(c, r)]) if in_bounds(c, r) else ""
func walk(c: int, r: int) -> String:
	return str(_walk[_idx(c, r)]) if in_bounds(c, r) else ""
func speed_mult(c: int, r: int) -> float:
	return float(_speed[_idx(c, r)]) if in_bounds(c, r) else 0.0
func height(c: int, r: int) -> float:
	return float(_height[_idx(c, r)]) if in_bounds(c, r) else 0.0
func zone(c: int, r: int) -> String:
	return str(_zone[_idx(c, r)]) if in_bounds(c, r) else ""
func kind_def(k: String) -> Dictionary:
	return (cfg.get("kinds", {}) as Dictionary).get(k, {})

func can_walk(c: int, r: int) -> bool:
	var w := walk(c, r)
	return w == "land" or w == "shallow"

# ---------- 等距投影互转 ----------
func world_of_cell(cell: Vector2i) -> Vector2:
	var half_w := tile_w / 2
	var half_h := tile_h / 2
	var x := (cell.x - cell.y) * half_w
	var y := (cell.x + cell.y) * half_h
	return Vector2(x, y)

func cell_of_world(p: Vector2) -> Vector2i:
	var half_w := tile_w / 2
	var half_h := tile_h / 2
	var sr := p.y / half_h
	var sd := p.x / half_w
	var c := int(round((sr + sd) / 2))
	var r := int(round((sr - sd) / 2))
	return Vector2i(c, r)

# ---------- footprint 占用 ----------
func _key(c: int, r: int) -> String:
	return str(c) + "," + str(r)

func footprint_cells(cell: Vector2i, footprint_m: Array) -> Array:
	var out: Array = []
	if footprint_m.size() < 2:
		return out
	var w_cells := maxi(int(ceil(float(footprint_m[0]))), 1)
	var d_cells := maxi(int(ceil(float(footprint_m[1]))), 1)
	var c0 := cell.x - w_cells / 2
	var r0 := cell.y - d_cells / 2
	for cc in range(c0, c0 + w_cells):
		for rr in range(r0, r0 + d_cells):
			if in_bounds(cc, rr):
				out.append(Vector2i(cc, rr))
	return out

func register_footprint(cell: Vector2i, footprint_m: Array, owner: String) -> void:
	for cc in footprint_cells(cell, footprint_m):
		_occupied[_key(cc.x, cc.y)] = owner

func is_occupied(c: int, r: int) -> bool:
	return _occupied.has(_key(c, r))

func can_occupy(cell: Vector2i, footprint_m: Array) -> Dictionary:
	var cells := footprint_cells(cell, footprint_m)
	if cells.is_empty():
		return {"ok": false, "reason": "bad_footprint"}
	for cc in cells:
		if not in_bounds(cc.x, cc.y):
			return {"ok": false, "reason": "out_of_bounds"}
		if walk(cc.x, cc.y) == "blocked":
			return {"ok": false, "reason": "blocked_ground"}
		if is_occupied(cc.x, cc.y):
			return {"ok": false, "reason": "occupied"}
	return {"ok": true, "cells": cells}

# ---------- 合法生成格 / 连通 ----------
func anchor_cell() -> Vector2i:
	var a: Array = cfg.get("spawn", {}).get("anchor_cell", [])
	if a.size() >= 2:
		return Vector2i(int(a[0]), int(a[1]))
	return Vector2i.ZERO

func flood_reachable(from: Vector2i) -> Dictionary:
	var reach: Dictionary = {}
	if not in_bounds(from.x, from.y) or not can_walk(from.x, from.y):
		return reach
	var n: int = int(cfg.get("spawn", {}).get("neighbors", 4))
	var queue: Array = [from]
	reach[_key(from.x, from.y)] = true
	while not queue.is_empty():
		var cur: Vector2i = queue.pop_front()
		var dirs: Array
		if n == 8:
			dirs = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
				Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]
		else:
			dirs = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
		for d in dirs:
			var nc = cur + d
			if in_bounds(nc.x, nc.y) and can_walk(nc.x, nc.y) and not reach.has(_key(nc.x, nc.y)):
				reach[_key(nc.x, nc.y)] = true
				queue.append(nc)
	return reach

func legal_spawn_cells() -> Array:
	var sp: Dictionary = cfg.get("spawn", {})
	var min_dist := float(sp.get("min_dist_anchor_m", 0.0))
	var keepout := float(sp.get("camp_keepout_m", 0.0))
	var anchor := anchor_cell()
	var reach := flood_reachable(anchor)
	var out: Array = []
	for c in cols:
		for r in rows:
			var k := kind(c, r)
			var kdef := kind_def(k)
			if not can_walk(c, r):
				continue
			if not bool(kdef.get("spawn_allowed", false)):
				continue
			if is_occupied(c, r):
				continue
			if not reach.has(_key(c, r)):
				continue
			var d_m := world_of_cell(Vector2i(c, r)).distance_to(world_of_cell(anchor)) / maxf(px_per_m, 1.0)
			if d_m < min_dist:
				continue
			if keepout > 0.0 and zone(c, r) == String(sp.get("zone_label", "出生点/营地")):
				continue
			out.append(Vector2i(c, r))
	return out

func cell_signature() -> String:
	var sb := PackedStringArray()
	for c in cols:
		for r in rows:
			sb.append(eco(c, r) + "/" + kind(c, r) + "/" + walk(c, r))
	return ",".join(sb)

func dump() -> Dictionary:
	var counts := {"land": 0, "shallow": 0, "blocked": 0}
	var eco_counts := {}
	for c in cols:
		for r in rows:
			counts[walk(c, r)] = int(counts.get(walk(c, r), 0)) + 1
			eco_counts[eco(c, r)] = int(eco_counts.get(eco(c, r), 0)) + 1
	return {
		"cols": cols, "rows": rows, "seed": int(cfg.get("seed", 0)),
		"tile": [tile_w, tile_h], "px_per_m": px_per_m,
		"walk_counts": counts, "eco_counts": eco_counts,
		"occupied": _occupied.size(), "reachable": flood_reachable(anchor_cell()).size(),
		"legal_spawn": legal_spawn_cells().size(),
	}
