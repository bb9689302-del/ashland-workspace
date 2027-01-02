class_name S1Base
extends Node
## S1-D 建筑子系统（LAW-1202 S1-D / LAW-1211 §4）：摆放 / 拆除 / 受击 / 修补 / 建家引导 / 遮挡 / 储物箱 / 行军床 / 净化装置。
## 读表全部走 GameTables（tables 注入）；实体注册只调 EntityAPI.register，不写 World._objects（避免与既有 map 冲突）。
## 开关：enabled=false 时不响应外部驱动；测试可直接调用各方法。

var tables: GameTables = null
var world: GameWorld = null
var api: EntityAPI = null
var player: Entity = null
var partner: Entity = null
var enabled: bool = false

var buildings: Dictionary = {}
var log_arr: Array = []
var seq: int = 0
var repairing: Dictionary = {}
var chest_store: Dictionary = {}
var bag: Dictionary = {}
var camp_override: Vector2 = Vector2.INF

var _half_events: Array[String] = []
var _nap: Dictionary = {}
var _haul: Dictionary = {}

# ------------------------------------------------------------------ 装配 / 复位

func configure(p_tables: GameTables, p_world: GameWorld, p_api: EntityAPI, p_player: Entity, p_partner: Entity) -> void:
	tables = p_tables
	world = p_world
	api = p_api
	player = p_player
	partner = p_partner
	reset()

func reset() -> void:
	buildings.clear()
	log_arr.clear()
	seq = 0
	repairing.clear()
	chest_store.clear()
	bag.clear()
	camp_override = Vector2.INF
	_half_events.clear()
	_nap.clear()
	_haul.clear()

# ------------------------------------------------------------------ 网格

func cell_of(p: Vector2) -> Vector2i:
	var cell: float = tables.s1_grid_cell_px() if tables != null else 32.0
	return Vector2i(int(floor(p.x / cell)), int(floor(p.y / cell)))

func cell_center(c: Vector2i) -> Vector2:
	var cell: float = tables.s1_grid_cell_px() if tables != null else 32.0
	return Vector2((c.x + 0.5) * cell, (c.y + 0.5) * cell)

func snap_point(p: Vector2) -> Vector2:
	return cell_center(cell_of(p))

func is_within_snap(p: Vector2) -> bool:
	var snap: float = tables.s1_grid_snap_px() if tables != null else 24.0
	return p.distance_to(snap_point(p)) <= snap

func anchor_cell(kind: String, p: Vector2) -> Vector2i:
	var grid: Vector2i = tables.s1_building_grid(kind)
	var pointer: Vector2i = cell_of(p)
	return pointer - Vector2i((grid.x - 1) / 2, (grid.y - 1) / 2)

func footprint_rect(anchor: Vector2i, grid: Vector2i) -> Rect2:
	var cell: float = tables.s1_grid_cell_px() if tables != null else 32.0
	return Rect2(anchor.x * cell, anchor.y * cell, grid.x * cell, grid.y * cell)

func _cells_of(rec: Dictionary) -> Array:
	var g: Vector2i = rec["grid"]
	var a: Vector2i = rec["cell"]
	var out: Array = []
	for x in g.x:
		for y in g.y:
			out.append(Vector2i(a.x + x, a.y + y))
	return out

func _camp_pos() -> Vector2:
	if camp_override != Vector2.INF:
		return camp_override
	return world.home_point if world != null else Vector2.ZERO

# ------------------------------------------------------------------ 摆放 / 拆除

## A-078（RC2）：connector 禁建红区 —— 待放建筑占地任意占格落任一 no_build rect 内即非法（0 格可建）；
## 仅 MAP2 档生效（map_v1/fixture 无渡口，回归不变）；优先于重叠 / 12m 圈校验。
func in_no_build_rect(rect: Rect2) -> bool:
	if tables == null or not tables.map_is_map2():
		return false
	for r in tables.map2_no_build_rects():
		if rect.intersects(r as Rect2):
			return true
	return false

func can_place(kind: String, anchor: Vector2i) -> Dictionary:
	if tables == null or tables.s1_building_cfg(kind).is_empty():
		return {"ok": false, "reason": "unknown_kind", "dist_to_camp_m": 0.0}
	var grid: Vector2i = tables.s1_building_grid(kind)
	var rect: Rect2 = footprint_rect(anchor, grid)
	var center: Vector2 = rect.get_center()
	var dist_m: float = center.distance_to(_camp_pos()) / EntityAPI.PX_PER_M
	if in_no_build_rect(rect):
		return {"ok": false, "reason": "no_build", "text": "栈桥/渡口上不能建", "dist_to_camp_m": snappedf(dist_m, 0.01)}
	for rec in buildings.values():
		var bcells: Array = _cells_of(rec)
		var acells: Array = []
		for x in grid.x:
			for y in grid.y:
				acells.append(Vector2i(anchor.x + x, anchor.y + y))
		for c in bcells:
			if acells.has(c):
				return {"ok": false, "reason": "overlap", "dist_to_camp_m": snappedf(dist_m, 0.01)}
	if dist_m > tables.s1_place_max_dist_m():
		return {"ok": false, "reason": "too_far", "dist_to_camp_m": snappedf(dist_m, 0.01)}
	return {"ok": true, "reason": "ok", "dist_to_camp_m": snappedf(dist_m, 0.01)}

func place(kind: String, anchor: Vector2i, opts: Dictionary = {}) -> Dictionary:
	var gate: Dictionary = can_place(kind, anchor)
	if not bool(gate.get("ok", false)):
		return {"ok": false, "reason": String(gate.get("reason", "unknown")), "text": String(gate.get("text", "")), "id": "", "rec": {}}
	seq += 1
	var id: String = "bldg_%02d" % seq
	var hp_max: float = tables.s1_building_hp(kind)
	var grid: Vector2i = tables.s1_building_grid(kind)
	var rect: Rect2 = footprint_rect(anchor, grid)
	var rec: Dictionary = {
		"id": id,
		"kind": kind,
		"cell": anchor,
		"grid": grid,
		"pos": rect.get_center(),
		"hp": hp_max,
		"hp_max": hp_max,
		"destroyed": false,
		"half_logged": false,
		"entity": "",
	}
	var do_register: bool = bool(opts.get("register", true))
	if world != null and api != null and do_register:
		var o := WorldObject.new()
		world.add_child(o)
		o.setup_entity(id, "building", rect.get_center())
		o.configure(kind, 0, hp_max)
		api.register(o)
		rec["entity"] = id
	else:
		rec["entity"] = ""
	buildings[id] = rec
	_log("place", {"id": id, "kind": kind, "cell": anchor, "pos": rect.get_center(), "hp": hp_max})
	return {"ok": true, "reason": "ok", "id": id, "rec": rec}

func dismantle(id: String) -> Dictionary:
	if not buildings.has(id):
		return {"ok": false, "reason": "unknown", "refund": {}}
	var rec: Dictionary = buildings[id]
	var kind: String = String(rec.get("kind", ""))
	var recipe: Dictionary = tables.s1_recipe(kind) if tables != null else {}
	var ing: Dictionary = recipe.get("ingredients", {})
	var ratio: float = tables.s1_dismantle_ratio() if tables != null else 0.7
	var refund: Dictionary = {}
	for k in ing.keys():
		refund[String(k)] = int(floor(float(ing[k]) * ratio + 1e-9))
	var ent_id: String = String(rec.get("entity", ""))
	if api != null and ent_id != "":
		api.unregister(ent_id)
		var ent: Entity = api.get_entity(ent_id) if api != null else null
		if ent != null and is_instance_valid(ent):
			ent.queue_free()
	buildings.erase(id)
	chest_store.erase(id)
	_log("dismantle", {"id": id, "kind": kind, "refund": refund})
	return {"ok": true, "reason": "ok", "refund": refund}

# ------------------------------------------------------------------ 受击

func damage(id: String, amount: float) -> Dictionary:
	if not buildings.has(id):
		return {"ok": false, "reason": "unknown", "hp_before": 0.0, "hp_after": 0.0, "destroyed": false, "newly_destroyed": false, "crossed_half": false}
	var rec: Dictionary = buildings[id]
	if bool(rec.get("destroyed", false)):
		return {"ok": false, "reason": "destroyed", "hp_before": float(rec.get("hp", 0.0)), "hp_after": float(rec.get("hp", 0.0)), "destroyed": true, "newly_destroyed": false, "crossed_half": false}
	var hp_before: float = float(rec.get("hp", 0.0))
	var hp_after: float = maxf(0.0, hp_before - amount)
	var destroyed: bool = hp_after <= 0.0
	var newly_destroyed: bool = destroyed and not bool(rec.get("destroyed", false))
	var hp_max: float = float(rec.get("hp_max", 1.0))
	var crossed_half: bool = false
	if not bool(rec.get("half_logged", false)) and hp_after < hp_max * 0.5:
		crossed_half = true
		rec["half_logged"] = true
		if not _half_events.has(id):
			_half_events.append(id)
	rec["hp"] = hp_after
	rec["destroyed"] = destroyed
	var ent_id: String = String(rec.get("entity", ""))
	if api != null and ent_id != "":
		var ent: Entity = api.get_entity(ent_id)
		if ent != null and is_instance_valid(ent) and ent is WorldObject:
			(ent as WorldObject).hp = hp_after
	_log("destroyed" if destroyed else "damage", {"id": id, "kind": rec.get("kind", ""), "hp_before": hp_before, "hp_after": hp_after, "newly_destroyed": newly_destroyed, "crossed_half": crossed_half})
	return {"ok": true, "reason": "ok", "hp_before": hp_before, "hp_after": hp_after, "destroyed": destroyed, "newly_destroyed": newly_destroyed, "crossed_half": crossed_half}

func consume_half_events() -> Array[String]:
	var out: Array[String] = _half_events.duplicate()
	_half_events.clear()
	return out

# ------------------------------------------------------------------ 修补

func repair_materials(kind: String) -> Dictionary:
	var recipe: Dictionary = tables.s1_recipe(kind) if tables != null else {}
	var ing: Dictionary = recipe.get("ingredients", {})
	var ratio: float = tables.s1_repair_ratio() if tables != null else 0.5
	var rd: String = tables.s1_repair_round() if tables != null else "ceil"
	var out: Dictionary = {}
	for k in ing.keys():
		var need: float = float(ing[k]) * ratio
		out[String(k)] = int(ceil(need - 1e-9)) if rd == "ceil" else int(floor(need + 1e-9))
	return out

func _bag_ref() -> Dictionary:
	if not bag.is_empty():
		return bag
	return world.bag if world != null else {}

func _have(need: Dictionary) -> Dictionary:
	var ref: Dictionary = _bag_ref()
	var missing: Dictionary = {}
	for k in need.keys():
		var have: int = int(ref.get(k, 0))
		if have < int(need[k]):
			missing[String(k)] = int(need[k]) - have
	return missing

func repair_targets() -> Array:
	var pri: Array = tables.s1_repair_priority() if tables != null else []
	var cands: Array = []
	for rec in buildings.values():
		if bool(rec.get("destroyed", false)):
			continue
		if float(rec.get("hp", 0.0)) >= float(rec.get("hp_max", 1.0)):
			continue
		var kind: String = String(rec.get("kind", ""))
		cands.append({
			"id": String(rec.get("id", "")),
			"kind": kind,
			"name": tables.s1_building_name(kind) if tables != null else kind,
			"hp": float(rec.get("hp", 0.0)),
			"hp_max": float(rec.get("hp_max", 1.0)),
			"missing": repair_materials(kind),
		})
	cands.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ai: int = pri.find(String(a.get("kind", "")))
		var bi: int = pri.find(String(b.get("kind", "")))
		if ai == -1:
			ai = 999
		if bi == -1:
			bi = 999
		if ai != bi:
			return ai < bi
		return String(a.get("id", "")) < String(b.get("id", "")))
	return cands

func start_repair(id: String, by: String = "player") -> Dictionary:
	if not buildings.has(id):
		return {"ok": false, "reason": "unknown", "seconds": 0.0, "text": ""}
	var rec: Dictionary = buildings[id]
	if float(rec.get("hp", 0.0)) >= float(rec.get("hp_max", 1.0)) and not bool(rec.get("destroyed", false)):
		return {"ok": false, "reason": "full_hp", "seconds": 0.0, "text": ""}
	if not repairing.is_empty():
		return {"ok": false, "reason": "busy", "seconds": 0.0, "text": ""}
	var need: Dictionary = repair_materials(String(rec.get("kind", "")))
	var missing: Dictionary = _have(need)
	if not missing.is_empty():
		return {"ok": false, "reason": "need_material", "seconds": 0.0, "text": "", "missing": missing}
	var seconds: float = tables.s1_repair_seconds() if tables != null else 8.0
	repairing = {"id": id, "by": by, "elapsed": 0.0, "seconds": seconds}
	_log("repair_start", {"id": id, "by": by, "seconds": seconds, "need": need})
	return {"ok": true, "reason": "ok", "seconds": seconds, "text": "修补中：%s" % tables.s1_building_name(String(rec.get("kind", ""))) if tables != null else "修补中"}

func _apply_repair(rec: Dictionary, need: Dictionary, by: String) -> void:
	var ref: Dictionary = _bag_ref()
	for k in need.keys():
		ref[String(k)] = int(ref.get(k, 0)) - int(need[k])
	rec["hp"] = float(rec.get("hp_max", 1.0))
	rec["destroyed"] = false
	rec["half_logged"] = false
	var ent_id: String = String(rec.get("entity", ""))
	if api != null and ent_id != "":
		var ent: Entity = api.get_entity(ent_id)
		if ent != null and is_instance_valid(ent) and ent is WorldObject:
			(ent as WorldObject).hp = float(rec["hp"])
	_log("repair_done", {"id": String(rec.get("id", "")), "kind": String(rec.get("kind", "")), "by": by, "need": need})

func repair_tick(delta: float) -> void:
	if repairing.is_empty():
		return
	var id: String = String(repairing.get("id", ""))
	if not buildings.has(id):
		repairing.clear()
		return
	repairing["elapsed"] = float(repairing.get("elapsed", 0.0)) + delta
	if float(repairing.get("elapsed", 0.0)) >= float(repairing.get("seconds", 8.0)):
		var rec: Dictionary = buildings[id]
		var need: Dictionary = repair_materials(String(rec.get("kind", "")))
		_apply_repair(rec, need, String(repairing.get("by", "player")))
		repairing.clear()

func cancel_repair() -> void:
	if not repairing.is_empty():
		_log("repair_cancel", {"id": String(repairing.get("id", ""))})
	repairing.clear()

func repairing_info() -> Dictionary:
	if repairing.is_empty():
		return {"active": false, "id": "", "by": "", "elapsed": 0.0, "seconds": 0.0}
	return {"active": true, "id": String(repairing.get("id", "")), "by": String(repairing.get("by", "")), "elapsed": float(repairing.get("elapsed", 0.0)), "seconds": float(repairing.get("seconds", 8.0))}

func repair_by_partner(id: String) -> Dictionary:
	if not buildings.has(id):
		return {"ok": false, "reason": "unknown", "hp_after": 0.0}
	var rec: Dictionary = buildings[id]
	if float(rec.get("hp", 0.0)) >= float(rec.get("hp_max", 1.0)) and not bool(rec.get("destroyed", false)):
		return {"ok": false, "reason": "full_hp", "hp_after": float(rec.get("hp", 0.0))}
	if tables != null and not tables.s1_repair_partner_can():
		return {"ok": false, "reason": "partner_no", "hp_after": float(rec.get("hp", 0.0))}
	var need: Dictionary = repair_materials(String(rec.get("kind", "")))
	var missing: Dictionary = _have(need)
	if not missing.is_empty():
		return {"ok": false, "reason": "need_material", "hp_after": float(rec.get("hp", 0.0)), "missing": missing}
	_apply_repair(rec, need, "partner")
	return {"ok": true, "reason": "ok", "hp_after": float(rec.get("hp", 0.0))}

# ------------------------------------------------------------------ 建家引导

func count_kind(kind: String, alive_only: bool = true) -> int:
	var n: int = 0
	for rec in buildings.values():
		if String(rec.get("kind", "")) != kind:
			continue
		if alive_only and bool(rec.get("destroyed", false)):
			continue
		n += 1
	return n

func guide_state() -> Dictionary:
	var order: Array = tables.s1_build_guide_order() if tables != null else []
	var steps: Array = []
	var done_count: int = 0
	for kind in order:
		var k: String = String(kind)
		var required: int = int(tables.s1b_num("build", "guide_wall_count", 4.0)) if k == "wall_wood" else 1
		var have: int = count_kind(k, true)
		var done: bool = have >= required
		if done:
			done_count += 1
		steps.append({"id": k, "name": tables.s1_building_name(k) if tables != null else k, "required": required, "have": have, "done": done, "long_term": false})
	var long_id: String = tables.s1_build_guide_long_term() if tables != null else "purifier"
	if long_id != "":
		var l_have: int = count_kind(long_id, true)
		steps.append({"id": long_id, "name": tables.s1_building_name(long_id) if tables != null else long_id, "required": 1, "have": l_have, "done": l_have >= 1, "long_term": true})
	var formed: bool = done_count >= order.size() and order.size() == 7
	var parts: Array = []
	for s in steps:
		if bool((s as Dictionary).get("long_term", false)):
			continue
		parts.append(String((s as Dictionary).get("name", "")) + ("✓" if bool((s as Dictionary).get("done", false)) else "○"))
	var text: String = "建家引导 %d/7：%s" % [done_count, " ".join(parts)]
	return {"steps": steps, "formed": formed, "done_count": done_count, "total": 7, "text": text}

# ------------------------------------------------------------------ 遮挡

func occlusion_alpha(subject_pos: Vector2, occluders: Array) -> Dictionary:
	var cfg: Dictionary = tables.s1_occlusion_cfg() if tables != null else {}
	var types: Array = cfg.get("types", ["wall", "canopy", "roof", "cliff"])
	var alpha_hit: float = float(cfg.get("alpha_when_occluded", 0.35))
	var keep_ring: bool = bool(cfg.get("keep_foot_ring", true))
	for o in occluders:
		var od: Dictionary = o as Dictionary
		var t: String = String(od.get("type", ""))
		var rect: Rect2 = od.get("rect", Rect2())
		if types.has(t) and rect.has_point(subject_pos):
			return {"occluded": true, "alpha": alpha_hit, "keep_foot_ring": keep_ring, "type": t}
	return {"occluded": false, "alpha": 1.0, "keep_foot_ring": false, "type": ""}

func building_occluders() -> Array:
	var out: Array = []
	for rec in buildings.values():
		if bool(rec.get("destroyed", false)):
			continue
		var kind: String = String(rec.get("kind", ""))
		if kind in ["wall_wood", "stone_wall", "door_wood"]:
			out.append({"type": "wall", "rect": footprint_rect(rec["cell"], rec["grid"])})
	return out

# ------------------------------------------------------------------ 储物箱

func chest_slots(id: String) -> int:
	if not buildings.has(id):
		return 0
	var kind: String = String(buildings[id].get("kind", ""))
	return tables.s1_building_int(kind, "container_slots", 24) if tables != null else 24

func _chest_locked(id: String) -> bool:
	return buildings.has(id) and bool(buildings[id].get("destroyed", false))

func chest_fast_transfer(id: String, bag_ref: Dictionary, key: String) -> Dictionary:
	if _chest_locked(id):
		return {"ok": false, "reason": "destroyed", "moved": 0}
	if not buildings.has(id):
		return {"ok": false, "reason": "unknown", "moved": 0}
	var n: int = int(bag_ref.get(key, 0))
	if n <= 0:
		return {"ok": true, "reason": "ok", "moved": 0}
	if not chest_store.has(id):
		chest_store[id] = {}
	var store: Dictionary = chest_store[id]
	store[key] = int(store.get(key, 0)) + n
	bag_ref[key] = 0
	_log("fast_transfer", {"id": id, "key": key, "moved": n})
	return {"ok": true, "reason": "ok", "moved": n}

func haul_begin(id: String) -> Dictionary:
	if not buildings.has(id):
		return {"ok": false, "reason": "unknown"}
	if _chest_locked(id):
		return {"ok": false, "reason": "destroyed"}
	_haul = {"id": id, "elapsed": 0.0}
	_log("haul_start", {"id": id})
	return {"ok": true, "reason": "ok"}

func haul_tick(delta: float) -> void:
	if _haul.is_empty():
		return
	var id: String = String(_haul.get("id", ""))
	if not buildings.has(id) or _chest_locked(id):
		_haul.clear()
		return
	_haul["elapsed"] = float(_haul.get("elapsed", 0.0)) + delta
	var need_s: float = tables.s1b_num("chest", "haul_transfer_seconds", 30.0) if tables != null else 30.0
	if float(_haul.get("elapsed", 0.0)) < need_s:
		return
	var ref: Dictionary = _bag_ref()
	if not chest_store.has(id):
		chest_store[id] = {}
	var store: Dictionary = chest_store[id]
	var moved: Dictionary = {}
	for k in ref.keys():
		var def: Dictionary = tables.s1_item_def(String(k)) if tables != null else {}
		if String(def.get("type", "")) != "material":
			continue
		var n: int = int(ref[k])
		if n <= 0:
			continue
		store[String(k)] = int(store.get(String(k), 0)) + n
		ref[String(k)] = 0
		moved[String(k)] = n
	_log("haul_done", {"id": id, "moved": moved})
	_haul.clear()

func haul_state() -> Dictionary:
	if _haul.is_empty():
		return {"active": false, "chest": "", "elapsed": 0.0, "remaining_s": 0.0}
	var need_s: float = tables.s1b_num("chest", "haul_transfer_seconds", 30.0) if tables != null else 30.0
	var el: float = float(_haul.get("elapsed", 0.0))
	return {"active": true, "chest": String(_haul.get("id", "")), "elapsed": el, "remaining_s": maxf(0.0, need_s - el)}

# ------------------------------------------------------------------ 行军床

func can_nap(id: String, is_daytime: bool, raid_active: bool) -> Dictionary:
	if not buildings.has(id):
		return {"ok": false, "reason": "unknown"}
	var rec: Dictionary = buildings[id]
	if bool(rec.get("destroyed", false)):
		return {"ok": false, "reason": "destroyed"}
	if not is_daytime:
		return {"ok": false, "reason": "night"}
	if raid_active:
		return {"ok": false, "reason": "raid"}
	return {"ok": true, "reason": "ok"}

func nap_start(id: String) -> Dictionary:
	if not buildings.has(id):
		return {"ok": false, "reason": "unknown"}
	var kind: String = String(buildings[id].get("kind", ""))
	var nap_s: int = tables.s1_building_int(kind, "nap_seconds", 20) if tables != null else 20
	_nap = {"id": id, "elapsed": 0.0, "seconds": float(nap_s)}
	_log("nap_start", {"id": id, "seconds": nap_s})
	return {"ok": true, "reason": "ok"}

func nap_cancel() -> void:
	## S1-D 收口：E 交互取消小憩
	if _nap.is_empty():
		return
	_log("nap_cancel", {"id": String(_nap.get("id", ""))})
	_nap.clear()

func nap_tick(delta: float, is_daytime: bool, raid_active: bool) -> void:
	if _nap.is_empty():
		return
	var id: String = String(_nap.get("id", ""))
	if not buildings.has(id) or bool(buildings[id].get("destroyed", false)):
		_nap.clear()
		return
	if not is_daytime or raid_active:
		_log("nap_abort", {"id": id, "why": "night" if not is_daytime else "raid"})
		_nap.clear()
		return
	_nap["elapsed"] = float(_nap.get("elapsed", 0.0)) + delta
	if float(_nap.get("elapsed", 0.0)) >= float(_nap.get("seconds", 20.0)):
		var rec: Dictionary = buildings[id]
		var kind: String = String(rec.get("kind", ""))
		var restore: Dictionary = tables.s1_building_dict(kind, "nap_restore") if tables != null else {}
		var init: Dictionary = tables.status_init() if tables != null else {}
		if player != null and is_instance_valid(player):
			for k in restore.keys():
				var key: String = String(k)
				if init.has(key):
					player.state[key] = init[key]
		_log("nap_done", {"id": id, "kind": kind, "restored": restore.keys()})
		_nap.clear()

func nap_state() -> Dictionary:
	if _nap.is_empty():
		return {"active": false, "id": "", "elapsed": 0.0, "seconds": 0.0}
	return {"active": true, "id": String(_nap.get("id", "")), "elapsed": float(_nap.get("elapsed", 0.0)), "seconds": float(_nap.get("seconds", 20.0))}

# ------------------------------------------------------------------ 净化装置

func purifier_radius_px() -> float:
	var cells: int = tables.s1_building_int("purifier", "suppress_radius_cells", 15) if tables != null else 15
	return float(cells) * tables.s1_grid_cell_px() if tables != null else float(cells) * 32.0

func in_purifier_radius(pos: Vector2) -> bool:
	var r: float = purifier_radius_px()
	for rec in buildings.values():
		if bool(rec.get("destroyed", false)):
			continue
		if String(rec.get("kind", "")) != "purifier":
			continue
		if Vector2(rec["pos"]).distance_to(pos) <= r:
			return true
	return false

func purifier_factor(pos: Vector2) -> float:
	if not in_purifier_radius(pos):
		return 1.0
	return 1.0 * (tables.s1_building_float("purifier", "debuff_accum_mult", 0.5) if tables != null else 0.5)

# ------------------------------------------------------------------ 杂项 / 快照

func thorns_of(id: String) -> float:
	if not buildings.has(id):
		return 0.0
	var kind: String = String(buildings[id].get("kind", ""))
	return tables.s1_building_val(kind, "thorns", 0.0) if tables != null else 0.0

func _log(op: String, extra: Dictionary) -> void:
	var entry: Dictionary = {"op": op, "t_ms": Time.get_ticks_msec()}
	for k in extra.keys():
		entry[k] = extra[k]
	log_arr.append(entry)

func snapshot() -> Dictionary:
	var out: Array = []
	for rec in buildings.values():
		out.append({
			"id": rec.get("id", ""),
			"kind": rec.get("kind", ""),
			"cell": rec.get("cell", Vector2i.ZERO),
			"pos": rec.get("pos", Vector2.ZERO),
			"hp": rec.get("hp", 0.0),
			"hp_max": rec.get("hp_max", 0.0),
			"destroyed": rec.get("destroyed", false),
			"entity": rec.get("entity", ""),
		})
	return {"enabled": enabled, "buildings": out, "repairing": repairing.duplicate(true), "chest_store": chest_store.duplicate(true), "log_arr": log_arr.duplicate(true)}

func get_state() -> Dictionary:
	return snapshot()
