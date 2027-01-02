class_name Map1Spawner
extends RefCounted
## MAP1c · 固定种子撒点（s0_map.json::profiles.map_v1.spawn，status=pending_glm）
## 全部数值读表（seed / quotas / max_nodes_total / dense_share / biome_weights / min_dist_* / guarantee_* / edge_erode_cells）。
## 规则（GLM 55 + 开工令 M2）：
##   ① 只落 land 255 格且 3×3 邻域全 land（±1 格腐蚀，防贴水边）；
##   ② 先落保底：player_spawn 半径 guarantee_radius_m(30 m) 内 8 件地面物 + guarantee_nodes（≥1 巨伞孢塔 tree / ≥1 钙化枯菌 grass）；
##   ③ 再按 biome_weights 撒 tree/grass/rock（配额 quotas，全图节点 ≤ max_nodes_total）；
##   ④ 营地 camp_settle_radius_m(12 m) 内 0 节点；节点间最小间距 min_spacing_m；
##   ⑤ 同 seed 同布局（RandomNumberGenerator.seed = spawn.seed / spawn.items.seed）。
## 群系 id：0 deep_water / 1 shallow / 2 camp_ground / 3 mycelium_dense_a / 4 mycelium_wet_b / 5 scorched_open / 6 open_transition / 7 path / 8 connector_deck（A-078 第 9 类；核心块掩码 8 色不出现 8，_classify 按活动档 biome_rgb 9 项判，兼容 9 类）。

const CELL_PX := 4.0
const SUBS: Array = ["tree", "grass", "rock"]

var _tbl: GameTables = null
var _api: EntityAPI = null
var _prof: Dictionary = {}
var _sp: Dictionary = {}
var _walk: Image = null
var _biome: Image = null
var _W: int = 0
var _H: int = 0
var _land255: PackedByteArray = PackedByteArray()
var _land_near9: PackedByteArray = PackedByteArray()
var _biome_id: PackedByteArray = PackedByteArray()
var _palette: Array = []
var _camp: Vector2 = Vector2.ZERO
var _spawn: Vector2 = Vector2.ZERO
var _px_per_m: float = 32.0
var _cand_cache: Dictionary = {}

static func generate(p_api: EntityAPI, p_tbl: GameTables) -> Array:
	var s := Map1Spawner.new()
	return s._run(p_api, p_tbl)

func _w_at(gx: int, gy: int) -> int:
	if gx < 0 or gy < 0 or gx >= _W or gy >= _H:
		return 0
	return int(_land255[gy * _W + gx])

## 活动档（map2_v1）缺 v1 表项时回退 v1 静态 profile（核心块撒点仍按 map_v1 掩码/锚点）
func _fb_path(key: String, active: String) -> String:
	if active != "":
		return active
	return String(_prof.get(key, ""))

func _fb_anchor(key: String) -> Vector2:
	var v := _tbl.map_anchor(key)
	if v != Vector2.ZERO:
		return v
	var a: Dictionary = _prof.get("anchors", {})
	if a.has(key):
		var arr = a[key]
		if arr is Array and arr.size() >= 2:
			return Vector2(float(arr[0]), float(arr[1]))
	return Vector2.ZERO

func _fb_safe_m(key: String) -> float:
	var v := _tbl.map_safe_m(key)
	if v > 0.0:
		return v
	var s: Dictionary = _prof.get("safe", {})
	return float(s.get(key, 0.0))

## RC2：分类色板取活动档 profile.biome_rgb（map2_v1=9 项含 connector_deck id8）；空/过短 → 回退 map_v1 的 8 项
func _active_palette() -> Array:
	var ap: Dictionary = _tbl.map_profile_static()
	var pal: Variant = ap.get("biome_rgb", null)
	if typeof(pal) == TYPE_ARRAY and (pal as Array).size() >= 8:
		return pal as Array
	return _prof.get("biome_rgb", []) as Array

func _fb_threat_cfg() -> Dictionary:
	var tc := _tbl.map_threat_spawn_cfg()
	if not tc.is_empty():
		return tc
	return _prof.get("threat_spawn", {}) as Dictionary

func _fb_biome_classes() -> Array:
	var c := _tbl.map_biome_classes()
	if not c.is_empty():
		return c
	return _prof.get("biome_classes", []) as Array

func _run(p_api: EntityAPI, p_tbl: GameTables) -> Array:
	_api = p_api
	_tbl = p_tbl
	_prof = p_tbl.map_profile_static(GameTables.MAP_PROFILE_V1)
	var sp_active := p_tbl.map_spawn_cfg()
	_sp = sp_active if not sp_active.is_empty() else (_prof.get("spawn", {}) as Dictionary)
	_palette = _active_palette()
	_camp = _fb_anchor("camp")
	_spawn = _fb_anchor("player_spawn")
	_px_per_m = p_tbl.map_px_per_m()
	if _px_per_m <= 0.0:
		_px_per_m = float(_prof.get("px_per_m", 32.0))
	var rect := p_tbl.map_rect()
	var wp := ProjectSettings.globalize_path(_fb_path("walkmask", p_tbl.map_walkmask_path()))
	var bp := ProjectSettings.globalize_path(_fb_path("biome_mask", p_tbl.map_biome_mask_path()))
	if FileAccess.file_exists(wp):
		_walk = Image.load_from_file(wp)
	if FileAccess.file_exists(bp):
		_biome = Image.load_from_file(bp)
	if _walk == null or _biome == null:
		return []
	_W = _walk.get_width()
	_H = _walk.get_height()
	_land255.resize(_W * _H)
	_biome_id.resize(_W * _H)
	for gy in _H:
		for gx in _W:
			var v := int(round(_walk.get_pixel(gx, gy).r * 255.0))
			_land255[gy * _W + gx] = 1 if v >= 250 else 0
			_biome_id[gy * _W + gx] = _classify(_biome.get_pixel(gx, gy))
	_land_near9.resize(_W * _H)
	for gy in _H:
		for gx in _W:
			var ok := 1
			if _w_at(gx, gy) == 0:
				ok = 0
			else:
				for dy in [-1, 0, 1]:
					for dx in [-1, 0, 1]:
						if _w_at(gx + dx, gy + dy) == 0:
							ok = 0
			_land_near9[gy * _W + gx] = ok
	var out: Array = []
	var used: Array = []   # Vector2 world positions of placed nodes (spacing)
	# ---- ① 保底节点（player_spawn 半径 guarantee_radius_m 内）
	var g_rad_px := _fb_safe_m("guarantee_radius_m") * _px_per_m
	var gn: Dictionary = _sp.get("guarantee_nodes", {})
	for sub in SUBS:
		if not gn.has(sub):
			continue
		var n_need := int(gn[sub])
		var picked := _pick_near(_spawn, g_rad_px, sub, n_need, used, int(_sp.get("seed", 1)))
		for p in picked:
			out.append(_entry(sub, out, p, _prof))
			used.append(p)
	# ---- ② 配额撒点（全图，群系权重；全图节点 ≤ max_nodes_total）
	#     密区承载按 dense_share 带中值定比：每类配额先按 密区(3/4 : 稀疏 5/6) 分配占比，再按类内权重抽格。
	var max_total := int(_sp.get("max_nodes_total", 40))
	var quotas: Dictionary = _sp.get("quotas", {})
	var quota_plan := _quota_plan(quotas)
	var dband: Array = _sp.get("dense_share", [0.5, 0.75]) as Array
	var target_share := (float(dband[0]) + float(dband[1])) * 0.5 if dband.size() >= 2 else 0.6
	for sub in SUBS:
		var n_target := int(quota_plan.get(sub, 0))
		var already := _picked_count(out, sub)
		var need := maxi(0, n_target - already)
		if need <= 0:
			continue
		var need_dense := mini(need, int(round(float(n_target) * target_share)))
		var need_sparse := maxi(0, need - need_dense)
		var weights: Dictionary = (_sp.get("biome_weights", {}) as Dictionary).get(sub, {})
		var rng := RandomNumberGenerator.new()
		rng.seed = int(_sp.get("seed", 1)) * 131 + SUBS.find(sub) * 17 + 7
		var spacing := float(_sp.get("min_spacing_m", 1.5)) * _px_per_m
		for group in [[[3, 4], need_dense], [[5, 6], need_sparse]]:
			var g_ids: Array = group[0]
			var g_need := int(group[1])
			var placed_g := 0
			# 类内按权重轮盘选类 → 该类候选格里随机取满足间距的格
			var pools := {}
			var total_w := 0.0
			for bid in g_ids:
				var ws := str(bid)
				var w := float(weights.get(ws, 0.0))
				if w <= 0.0:
					continue
				pools[bid] = _candidate_cells_of(sub, bid)
				if not (pools[bid] as Array).is_empty():
					total_w += w
				else:
					pools.erase(bid)
			if pools.is_empty() or total_w <= 0.0:
				continue
			var guard := 0
			while placed_g < g_need and guard < 6000 and out.size() < max_total:
				guard += 1
				# 权重轮盘选群系
				var roll := rng.randf() * total_w
				var chosen := -1
				var acc := 0.0
				for bid in pools.keys():
					acc += float(weights.get(str(bid), 0.0))
					if roll <= acc:
						chosen = int(bid)
						break
				if chosen < 0:
					chosen = int(pools.keys()[0])
				var cands: Array = pools[chosen] as Array
				var pos := _cell_pos(int(cands[rng.randi_range(0, cands.size() - 1)]))
				if _too_close(pos, used, spacing):
					continue
				out.append(_entry(sub, out, pos, _prof))
				used.append(pos)
				placed_g += 1
	# ---- ③ 地面保底物资 8 件（player_spawn 半径 30 m 内；表 s0_resource_nodes.json::ground_items）
	var it_cfg: Dictionary = (_sp.get("items", {}) as Dictionary)
	var it_rng := RandomNumberGenerator.new()
	it_rng.seed = int(it_cfg.get("seed", 1))
	var items_list: Array = []
	var res_nodes: Variant = _tbl.resource_cfg.get("ground_items", null)
	if typeof(res_nodes) == TYPE_DICTIONARY and (res_nodes as Dictionary).has("items"):
		items_list = (res_nodes as Dictionary)["items"] as Array
	var max_it := int(_sp.get("guarantee_items", 8))
	var it_rad := float(it_cfg.get("max_dist_spawn_m", 30.0)) * _px_per_m
	var it_min_spawn := float(it_cfg.get("min_dist_spawn_m", 3.5)) * _px_per_m
	var it_min_camp := float(it_cfg.get("min_dist_camp_m", 2.5)) * _px_per_m
	var it_placed: Array = []
	for k in mini(items_list.size(), max_it):
		var it: Dictionary = items_list[k] as Dictionary
		var p2 := _pick_item(it_rng, it_rad, it_min_spawn, it_min_camp, it_placed, 0)
		if p2 != Vector2.INF:
			it_placed.append(p2)
			used.append(p2)
			out.append({"id": String(it.get("id", "item_%02d" % (k + 1))), "kind": "item", "sub": String(it.get("item", "wood")), "pos": p2})
	# ---- ④ 初始腐犬（threat_spawn 表：距玩家 ≥ min_dist_player_m、营地 keepout 外、biome 权重 > 0）
	var tc: Dictionary = _fb_threat_cfg()
	if not tc.is_empty():
		var t_pos := _pick_threat_spawn(tc, _spawn, used, 0)
		if t_pos != Vector2.INF:
			used.append(t_pos)
			out.append({"id": "threat_01", "kind": "threat", "sub": "threat", "pos": t_pos, "hp": _tbl.threat_hp()})
	return out

func _classify(col: Color) -> int:
	var cr := col.r * 255.0
	var cg := col.g * 255.0
	var cb := col.b * 255.0
	var best := 0
	var best_d := INF
	for i in _palette.size():
		var a: Array = _palette[i] as Array
		var d: float = (cr - float(a[0])) * (cr - float(a[0])) + (cg - float(a[1])) * (cg - float(a[1])) + (cb - float(a[2])) * (cb - float(a[2]))
		if d < best_d:
			best_d = d
			best = i
	return best

func _cell_pos(cell: int) -> Vector2:
	var gx := cell % _W
	var gy := int(cell / _W)
	return Vector2((float(gx) + 0.5) * CELL_PX, (float(gy) + 0.5) * CELL_PX)

func _cell_of(p: Vector2) -> int:
	var gx := clampi(int(floor(p.x / CELL_PX)), 0, _W - 1)
	var gy := clampi(int(floor(p.y / CELL_PX)), 0, _H - 1)
	return gy * _W + gx

func _picked_count(out: Array, sub: String) -> int:
	var n := 0
	for e in out:
		if String((e as Dictionary).get("kind", "")) == "resource" and String((e as Dictionary).get("sub", "")) == sub:
			n += 1
	return n

func _quota_plan(quotas: Dictionary) -> Dictionary:
	# 配额 [min,max] 取中点（整数）；无配额→0
	var plan := {}
	for sub in SUBS:
		if quotas.has(sub):
			var q: Array = quotas[sub] as Array
			var lo := int(q[0]) if q.size() > 0 else 0
			var hi := int(q[1]) if q.size() > 1 else lo
			plan[sub] = int(round((float(lo) + float(hi)) * 0.5))
		else:
			plan[sub] = 0
	return plan

func _entry(sub: String, out: Array, pos: Vector2, _prof2: Dictionary) -> Dictionary:
	var n := _picked_count(out, sub) + 1
	var rem := 3
	if sub == "grass":
		rem = 2
	var nodes: Variant = _tbl.resource_cfg.get("nodes", null)
	if typeof(nodes) == TYPE_DICTIONARY and (nodes as Dictionary).has(sub):
		var nd: Variant = (nodes as Dictionary)[sub]
		if typeof(nd) == TYPE_DICTIONARY and (nd as Dictionary).has("actions_to_deplete"):
			rem = int((nd as Dictionary)["actions_to_deplete"])
	return {"id": "%s_%02d" % [sub, n], "kind": "resource", "sub": sub, "pos": pos, "remaining": rem}

func _too_close(p: Vector2, used: Array, min_px: float) -> bool:
	for u in used:
		if p.distance_to(u as Vector2) < min_px:
			return true
	return false

func _valid_node_cell(cell: int, camp_min_px: float, spawn_min_px: float) -> bool:
	if int(_land_near9[cell]) == 0:
		return false
	var p := _cell_pos(cell)
	if p.distance_to(_camp) < camp_min_px:
		return false
	if p.distance_to(_spawn) < spawn_min_px:
		return false
	return true

func _candidate_cells_of(sub: String, bid: int) -> Array:
	# 某类在某群系的合法节点格（9 邻域全 land / 距营地 / 距 spawn），带缓存
	if not _cand_cache.has(sub):
		_cand_cache[sub] = {}
	var by_sub: Dictionary = _cand_cache[sub] as Dictionary
	if by_sub.has(bid):
		return by_sub[bid] as Array
	var res: Array = []
	var camp_min := float(_sp.get("min_dist_camp_m", 12.5)) * _px_per_m
	var spawn_min := float(_sp.get("min_dist_spawn_m", 3.0)) * _px_per_m
	for cell in _W * _H:
		if int(_biome_id[cell]) != bid:
			continue
		if _valid_node_cell(cell, camp_min, spawn_min):
			res.append(cell)
	by_sub[bid] = res
	return res

func _candidate_cells(sub: String) -> Array:
	var out: Array = []
	var camp_min := float(_sp.get("min_dist_camp_m", 12.5)) * _px_per_m
	var spawn_min := float(_sp.get("min_dist_spawn_m", 3.0)) * _px_per_m
	var weights: Dictionary = (_sp.get("biome_weights", {}) as Dictionary).get(sub, {})
	var allowed: Array = []
	for ws in weights.keys():
		if float(weights[ws]) > 0.0:
			allowed.append(int(ws))
	for cell in _W * _H:
		if int(_biome_id[cell]) not in allowed:
			continue
		if _valid_node_cell(cell, camp_min, spawn_min):
			out.append(cell)
	return out

func _pick_near(center: Vector2, rad_px: float, sub: String, n_need: int, used: Array, seed_i: int) -> Array:
	var out: Array = []
	var camp_min := float(_sp.get("min_dist_camp_m", 12.5)) * _px_per_m
	var spawn_min := float(_sp.get("min_dist_spawn_m", 3.0)) * _px_per_m
	var spacing := float(_sp.get("min_spacing_m", 1.5)) * _px_per_m
	var cands: Array = []
	for cell in _W * _H:
		if _valid_node_cell(cell, camp_min, spawn_min):
			var p := _cell_pos(cell)
			if p.distance_to(center) <= rad_px:
				cands.append(cell)
	if cands.is_empty():
		return out
	# 确定性：从中心向外排序（距离 + 角度），取前 n_need 个满足间距
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_i * 977 + SUBS.find(sub) * 13 + 3
	var start := rng.randi_range(0, cands.size() - 1)
	var tried := 0
	var idx := start
	while out.size() < n_need and tried < cands.size():
		var cell: int = cands[idx % cands.size()]
		tried += 1
		idx += 1
		var p := _cell_pos(cell)
		if _too_close(p, used, spacing) or _too_close(p, out, spacing):
			continue
		out.append(p)
	return out

func _pick_item(rng: RandomNumberGenerator, rad_px: float, min_spawn_px: float, min_camp_px: float, placed: Array, tries: int) -> Vector2:
	var spacing := float(_sp.get("min_spacing_m", 1.5)) * _px_per_m
	for _t in 4000:
		var ang := rng.randf_range(0.0, TAU)
		var rad := sqrt(rng.randf()) * rad_px
		var p := _spawn + Vector2(cos(ang), sin(ang)) * rad
		if p.x < 0.0 or p.y < 0.0 or p.x >= float(_W) * CELL_PX or p.y >= float(_H) * CELL_PX:
			continue
		var cell := _cell_of(p)
		if int(_land_near9[cell]) == 0:
			continue
		if p.distance_to(_spawn) < min_spawn_px or p.distance_to(_camp) < min_camp_px:
			continue
		if _too_close(p, placed, spacing):
			continue
		return _cell_pos(cell)
	return Vector2.INF

## 腐犬刷怪点（threat_ai 上限表读取；本函数也供 ThreatAI 动态补刷调用）：找距玩家 ≥ min_dist_player_m、营地 keepout 外、land 255、biome 权重>0 的候选点（seed 决定）
func _pick_threat_spawn(tc: Dictionary, player_pos: Vector2, used: Array, salt: int) -> Vector2:
	var min_player := float(tc.get("min_dist_player_m", 15.0)) * _px_per_m
	var keepout := float(tc.get("camp_keepout_m", 12.0)) * _px_per_m
	var weights: Dictionary = tc.get("biome_weights", {}) as Dictionary
	var classes: Array = _fb_biome_classes()
	var rng := RandomNumberGenerator.new()
	rng.seed = int(tc.get("seed", 1)) + salt * 53
	var cands: Array = []
	for cell in _W * _H:
		if int(_land_near9[cell]) == 0:
			continue
		var bid := int(_biome_id[cell])
		if bid < 0 or bid >= classes.size():
			continue
		var w := float(weights.get(str(classes[bid]), 0.0))
		if w <= 0.0:
			continue
		var p := _cell_pos(cell)
		if p.distance_to(_camp) < keepout:
			continue
		if p.distance_to(_spawn) < keepout:
			continue
		if p.distance_to(player_pos) < min_player:
			continue
		cands.append(cell)
	if cands.is_empty():
		return Vector2.INF
	for _t in 200:
		var cell2: int = cands[rng.randi_range(0, cands.size() - 1)]
		var p2 := _cell_pos(cell2)
		if _too_close(p2, used, float(_sp.get("min_spacing_m", 1.5)) * _px_per_m):
			continue
		var bid2 := int(_biome_id[cell2])
		var w2 := float(weights.get(str(classes[bid2]), 0.0))
		if rng.randf() <= w2:
			return p2
	return _cell_pos(cands[0])

## 供 ThreatAI 动态补刷复用（静态入口，重新载入掩码一次）
static func pick_threat_point(p_api: EntityAPI, p_tbl: GameTables, player_pos: Vector2, salt: int) -> Vector2:
	var s := Map1Spawner.new()
	s._api = p_api
	s._tbl = p_tbl
	s._prof = p_tbl.map_profile_static(GameTables.MAP_PROFILE_V1)
	var sp_active := p_tbl.map_spawn_cfg()
	s._sp = sp_active if not sp_active.is_empty() else (s._prof.get("spawn", {}) as Dictionary)
	s._palette = s._active_palette()
	s._camp = s._fb_anchor("camp")
	s._spawn = s._fb_anchor("player_spawn")
	s._px_per_m = p_tbl.map_px_per_m()
	if s._px_per_m <= 0.0:
		s._px_per_m = float(s._prof.get("px_per_m", 32.0))
	var wp := ProjectSettings.globalize_path(s._fb_path("walkmask", p_tbl.map_walkmask_path()))
	var bp := ProjectSettings.globalize_path(s._fb_path("biome_mask", p_tbl.map_biome_mask_path()))
	if FileAccess.file_exists(wp):
		s._walk = Image.load_from_file(wp)
	if FileAccess.file_exists(bp):
		s._biome = Image.load_from_file(bp)
	if s._walk == null or s._biome == null:
		return Vector2.INF
	s._W = s._walk.get_width()
	s._H = s._walk.get_height()
	s._land255.resize(s._W * s._H)
	s._biome_id.resize(s._W * s._H)
	s._land_near9.resize(s._W * s._H)
	for gy in s._H:
		for gx in s._W:
			var v := int(round(s._walk.get_pixel(gx, gy).r * 255.0))
			s._land255[gy * s._W + gx] = 1 if v >= 250 else 0
			s._biome_id[gy * s._W + gx] = s._classify(s._biome.get_pixel(gx, gy))
	for gy in s._H:
		for gx in s._W:
			var ok := 1
			if s._w_at(gx, gy) == 0:
				ok = 0
			else:
				for dy in [-1, 0, 1]:
					for dx in [-1, 0, 1]:
						if s._w_at(gx + dx, gy + dy) == 0:
							ok = 0
			s._land_near9[gy * s._W + gx] = ok
	return s._pick_threat_spawn(p_tbl.map_threat_spawn_cfg(), player_pos, [], salt)