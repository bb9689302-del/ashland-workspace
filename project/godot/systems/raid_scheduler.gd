class_name RaidScheduler
extends Node
## S1-D 夜袭调度 + 守夜袭击 AI（LAW-1202 S1-D）。
## 读表：s1_raid.json::raid / threats；运行细则 s1_buildings_runtime.json::raid。
## 口径：夜袭单位不注册成 entity_kind "threat"（否则 ThreatAI 接管）——注册为 "raid_threat"，
##       移动 / 攻击 / 死亡由本调度自驱动；不写 world._objects。
## 与 S1Base 解耦：所有 base 调用都经 `base != null and is_instance_valid(base)` 守护；
##       base.buildings 为空时只按玩家索敌。

const PX_PER_M: float = EntityAPI.PX_PER_M

var tables: GameTables = null
var world: GameWorld = null
var api: EntityAPI = null
var player: PlayerEntity = null
var partner: PartnerEntity = null
var base = null
var bus: RefCounted = null

var enabled: bool = false
## idle | warn | active | done
var state: String = "idle"
var day: int = 1

## uid → {kind, hp, hp_max, state, target, cooldown, blocked_s, pos, spawn, entity,
##        dmg_player, dmg_building, speed_px, attack_cd, label}
var units: Dictionary = {}
var warn_remaining_s: float = 0.0
var warn_log: Array = []
var raid_log: Array = []
var combat_log: Array = []
var drop_log: Array = []
var player_hit_log: Array = []
var kills: int = 0
var raid_total: int = 0
var raid_day: int = 1

var _warned: Dictionary = {}
var _ended: Dictionary = {}
var _entry: Dictionary = {}
var _entry_pos: Vector2 = Vector2.ZERO
var _entry_name: String = ""
var _composition: Array = []
var _warn_count: int = 0
var _warn_elapsed_s: float = 0.0


func configure(p_tables: GameTables, p_world: GameWorld, p_api: EntityAPI, p_player: PlayerEntity, p_partner: PartnerEntity, p_base, p_bus = null) -> void:
	tables = p_tables
	world = p_world
	api = p_api
	player = p_player
	partner = p_partner
	base = p_base
	bus = p_bus
	reset()


func reset() -> void:
	for uid in units.keys():
		var u: Dictionary = units[uid]
		var o: WorldObject = u.get("entity", null) as WorldObject
		if api != null:
			api.unregister(uid)
		if o != null and is_instance_valid(o):
			o.queue_free()
	units.clear()
	warn_log.clear()
	raid_log.clear()
	combat_log.clear()
	drop_log.clear()
	player_hit_log.clear()
	kills = 0
	raid_total = 0
	raid_day = 1
	state = "idle"
	warn_remaining_s = 0.0
	_warned.clear()
	_ended.clear()
	_entry = {}
	_entry_pos = Vector2.ZERO
	_entry_name = ""
	_composition.clear()
	_warn_count = 0
	_warn_elapsed_s = 0.0


# ------------------------------------------------------------------ 调度主循环

func tick(delta: float, p_day: int, tod_s: float, daylight_s: float) -> void:
	if not enabled:
		return
	day = p_day
	var night: bool = tod_s >= daylight_s
	if not night:
		if state == "active":
			_end_raid("dawn")
		return

	if not _warned.has(day):
		var cnt: int = tables.s1_raid_count_for_night(day)
		if cnt <= 0:
			raid_log.append({"t_ms": Time.get_ticks_msec(), "op": "no_raid", "day": day, "reason": "schedule_zero"})
			_warned[day] = true
			state = "done"
			return
		var comp: Array = tables.s1_raid_composition_for_night(day)
		var entry: Dictionary = _pick_entry()
		if entry.is_empty():
			raid_log.append({"t_ms": Time.get_ticks_msec(), "op": "no_entry", "day": day, "reason": "no_valid_entry"})
			_warned[day] = true
			state = "done"
			return
		_entry = entry
		_entry_pos = Vector2(entry.get("pos", Vector2.ZERO))
		_entry_name = String(entry.get("name", ""))
		_composition = comp
		_warn_count = cnt
		_warned[day] = true
		state = "warn"
		warn_remaining_s = tables.raid_warn_s()
		_warn_elapsed_s = 0.0
		var elite_n: int = 0
		for k in comp:
			if String(k) == "elite":
				elite_n += 1
		var info: Dictionary = warn_info()
		warn_log.append({
			"t_ms": Time.get_ticks_msec(), "op": "warn_start", "day": day,
			"count": cnt, "composition": comp.duplicate(), "warn_s": tables.raid_warn_s(),
			"total_s": warn_remaining_s, "direction_deg": info.get("direction_deg", 0.0),
			"dir_label": info.get("dir_label", ""),
			"size_range": info.get("size_range", [cnt - elite_n, cnt]),
			"entry": _entry_name,
		})

	if state == "warn":
		warn_remaining_s -= delta
		_warn_elapsed_s += delta
		if warn_remaining_s <= 0.0:
			_start_raid(day)
	elif state == "active":
		_tick_units(delta)
		if units.is_empty():
			_end_raid("cleared")


# ------------------------------------------------------------------ 入口点选择

## 合法点：距营地 ≥ spawn_dist_m；净化半径内（若表开）剔除；优先取距玩家更远的合法点。
func _pick_entry() -> Dictionary:
	var pts: Array = tables.raid_entry_points()
	var min_px: float = tables.raid_spawn_dist_m() * PX_PER_M
	var valid: Array = []
	for ep in pts:
		var ep_d: Dictionary = ep as Dictionary
		var pos: Vector2 = Vector2(ep_d.get("pos", Vector2.ZERO))
		if world != null and world.home_point.distance_to(pos) < min_px:
			continue
		if tables.raid_avoid_purifier() and base != null and is_instance_valid(base):
			if bool(base.call("in_purifier_radius", pos)):
				continue
		valid.append(ep_d)
	if valid.is_empty():
		return {}
	var chosen: Dictionary = valid[0]
	if player != null and is_instance_valid(player):
		var best_d: float = Vector2(chosen.get("pos", Vector2.ZERO)).distance_to(player.pos)
		for ep in valid:
			var ep_d2: Dictionary = ep as Dictionary
			var d: float = Vector2(ep_d2.get("pos", Vector2.ZERO)).distance_to(player.pos)
			if d > best_d:
				chosen = ep_d2
				best_d = d
	return chosen


# ------------------------------------------------------------------ 预警信息

func warn_info() -> Dictionary:
	var active: bool = state == "warn"
	var elite_n: int = 0
	for k in _composition:
		if String(k) == "elite":
			elite_n += 1
	var lo: int = _warn_count - elite_n
	var hi: int = _warn_count
	var ang_deg: float = 0.0
	var dir_label: String = ""
	if not _entry.is_empty():
		var home: Vector2 = world.home_point if world != null else Vector2.ZERO
		var dir: Vector2 = _entry_pos - home
		ang_deg = rad_to_deg(atan2(dir.y, dir.x))
		dir_label = _deg_to_label(ang_deg)
	var text: String = "夜袭预警 · 预计 %d–%d 只 · %s方向" % [lo, hi, dir_label]
	var partner_line: String = "夜袭要来！预计 %d–%d 只，%s方向！" % [lo, hi, dir_label]
	return {
		"active": active, "remaining_s": maxf(0.0, warn_remaining_s),
		"total_s": tables.raid_warn_s(), "count": _warn_count,
		"size_range": [lo, hi], "direction_deg": ang_deg, "dir_label": dir_label,
		"text": text, "partner_line": partner_line, "sfx": "raid_warn",
	}


func _deg_to_label(deg: float) -> String:
	var d: float = fmod(deg + 180.0, 360.0) - 180.0
	match d:
		_:
			if d >= 67.5 and d <= 112.5:
				return "南"
			if d > 112.5 and d < 157.5:
				return "西南"
			if d >= 157.5 or d <= -157.5:
				return "西"
			if d > -157.5 and d < -112.5:
				return "西北"
			if d >= -112.5 and d <= -67.5:
				return "北"
			if d > -67.5 and d < -22.5:
				return "东北"
			if d >= 22.5 and d < 67.5:
				return "东南"
	return "东"


# ------------------------------------------------------------------ 开袭

func _start_raid(p_day: int) -> void:
	var comp: Array = _composition
	if comp.is_empty():
		comp = tables.s1_raid_composition_for_night(p_day)
	var spawns: Array = []
	var jitter_m: float = tables.s1b_num("raid", "spawn_jitter_m", 1.5)
	for i in comp.size():
		var kind: String = String(comp[i])
		var th: Dictionary = tables.raid_threat(kind)
		var hp: float = float(th.get("hp", 60.0))
		var uid: String = "raid_%d_%02d" % [p_day, i]
		var h: int = hash("%d:%d" % [p_day, i])
		var rx: float = (fmod(float(h), 200.0) / 100.0 - 1.0) * jitter_m * PX_PER_M
		var ry: float = (fmod(float(h >> 3), 200.0) / 100.0 - 1.0) * jitter_m * PX_PER_M
		var pos: Vector2 = _entry_pos + Vector2(rx, ry)
		# RC2（2026-12-24）：MAP2 档精英从 manifest 精英 marker (elite_scorch_01 → 3072,1920) 出生（+抖动）；普通只从 5 口之一下来
		if kind == "elite" and tables.map_is_map2():
			var ep: Vector2 = tables.map2_elite_point()
			if ep.x >= 0.0 and ep.y >= 0.0:
				pos = ep + Vector2(rx, ry)
		var o: WorldObject = WorldObject.new()
		world.add_child(o)
		o.setup_entity(uid, "raid_threat", pos)
		o.configure("threat", 0, hp)
		api.register(o)
		var u: Dictionary = {
			"kind": kind, "hp": hp, "hp_max": hp, "state": "chase", "target": "",
			"cooldown": 0.0, "blocked_s": 0.0, "pos": pos, "spawn": pos, "entity": o,
			"dmg_player": float(th.get("damage_player", 8.0)),
			"dmg_building": float(th.get("damage_building", 8.0)),
			"speed_px": float(th.get("move_speed_mps", 1.9)) * PX_PER_M,
			"attack_cd": float(th.get("attack_cooldown_s", 1.2)),
			"label": String(th.get("label", kind)),
		}
		units[uid] = u
		var dist_camp: float = pos.distance_to(world.home_point) / PX_PER_M
		spawns.append({"id": uid, "kind": kind, "pos": [snappedf(pos.x, 0.1), snappedf(pos.y, 0.1)],
			"dist_camp_m": snappedf(dist_camp, 0.01), "entry": _entry_name})
	raid_day = p_day
	raid_total = comp.size()
	kills = 0
	state = "active"
	raid_log.append({
		"t_ms": Time.get_ticks_msec(), "op": "raid_start", "day": p_day,
		"total": comp.size(), "kinds": comp.duplicate(), "spawns": spawns,
	})


# ------------------------------------------------------------------ 单位驱动

func _tick_units(delta: float) -> void:
	for uid in units.keys():
		if not units.has(uid):
			continue
		var u: Dictionary = units[uid]
		var o: WorldObject = u.get("entity", null) as WorldObject
		if o == null or not is_instance_valid(o):
			continue
		u["cooldown"] = maxf(0.0, float(u["cooldown"]) - delta)
		_tick_one(uid, u, o, delta)


func _player_alive() -> bool:
	if player == null or not is_instance_valid(player):
		return false
	return float(player.state.get("hp", 1.0)) > 0.0


func _aggro_px() -> float:
	return 6.0 * PX_PER_M


func _reach_px() -> float:
	var touch: float = tables.threat_touch_radius_m()
	var grace: float = tables.exec_rule("threat", "strike_grace_m", 0.6)
	return (touch + grace) * PX_PER_M


func _tick_one(uid: String, u: Dictionary, o: WorldObject, delta: float) -> void:
	var player_alive: bool = _player_alive()
	var target: String = String(u["target"])

	# 目标选择：空目标 → 6m 夜索敌圈内锁玩家；否则直扑玩家/营地方向。
	if target == "":
		if player_alive and o.pos.distance_to(player.pos) <= _aggro_px():
			u["target"] = player.id
			target = player.id
		else:
			_approach(u, o, _player_or_camp_pos(), delta)
			return

	if target == player.id:
		if not player_alive:
			var bid: String = _pick_building(o.pos)
			u["target"] = bid
			u["blocked_s"] = 0.0
			if bid == "":
				_approach(u, o, world.home_point, delta)
			return
		# 挡路检测：玩家↔单位连线被未毁阻挡建筑切断。
		if _segment_blocked(o.pos, player.pos):
			u["blocked_s"] = float(u["blocked_s"]) + delta
			if float(u["blocked_s"]) >= tables.raid_block_seconds():
				var bid2: String = _pick_building(o.pos)
				if bid2 != "":
					u["target"] = bid2
					u["blocked_s"] = 0.0
					combat_log.append({"t_ms": Time.get_ticks_msec(), "op": "block_retarget",
						"id": uid, "building": bid2, "blocked_s": snappedf(float(u["blocked_s"]), 0.01)})
					return
			_approach(u, o, player.pos, delta)
			return
		u["blocked_s"] = 0.0
		# 命中玩家
		if o.pos.distance_to(player.pos) <= _reach_px():
			if float(u["cooldown"]) <= 0.0:
				var hp0: float = float(player.state.get("hp", 0.0))
				var dr: Dictionary = tables.apply_damage(player.state, float(u["dmg_player"]))
				var hp1: float = float(dr.get("hp_after", hp0))
				combat_log.append({"t_ms": Time.get_ticks_msec(), "op": "hit_player", "id": uid,
					"dmg": float(u["dmg_player"]), "hp_before": hp0, "hp_after": hp1})
				player_hit_log.append({"t_ms": Time.get_ticks_msec(), "threat_id": uid,
					"dmg": float(u["dmg_player"]), "hp_before": hp0, "hp_after": hp1})
				u["cooldown"] = float(u["attack_cd"])
			return
		_approach(u, o, player.pos, delta)
		return

	# 建筑目标
	if base == null or not is_instance_valid(base):
		u["target"] = ""
		return
	var buildings: Dictionary = base.buildings
	if not buildings.has(target):
		_retarget_player_after_destroy(uid, u, "building_missing")
		return
	var b: Dictionary = buildings[target]
	if bool(b.get("destroyed", false)):
		if tables.raid_retarget_on_destroy():
			_retarget_player_after_destroy(uid, u, "building_destroyed")
		else:
			u["target"] = ""
		return
	var bpos: Vector2 = Vector2(b.get("pos", Vector2.ZERO))
	var bgrid: Vector2i = b.get("grid", Vector2i(1, 1))
	var half_diag: float = Vector2(float(bgrid.x), float(bgrid.y)).length() * PX_PER_M * 0.5
	if o.pos.distance_to(bpos) <= half_diag + 12.0:
		if float(u["cooldown"]) <= 0.0:
			var r: Dictionary = base.call("damage", target, float(u["dmg_building"]))
			var thorns: float = base.call("thorns_of", target)
			var b_kind: String = String(b.get("kind", ""))
			combat_log.append({"t_ms": Time.get_ticks_msec(), "op": "hit_building", "id": uid,
				"building": target, "kind": b_kind, "dmg": float(u["dmg_building"]),
				"hp_before": float(r.get("hp_before", 0.0)), "hp_after": float(r.get("hp_after", 0.0)),
				"destroyed_new": bool(r.get("newly_destroyed", false))})
			if b_kind == "cheval_de_frise" and thorns > 0.0:
				_hurt_unit(uid, thorns, "thorns")
			u["cooldown"] = float(u["attack_cd"])
		return
	_approach(u, o, bpos, delta)


func _player_or_camp_pos() -> Vector2:
	if player != null and is_instance_valid(player):
		return player.pos
	return world.home_point


func _approach(u: Dictionary, o: WorldObject, goal: Vector2, delta: float) -> void:
	var step: float = float(u["speed_px"]) * delta
	if api != null and api.map_v1_active():
		# T-082 物理化（A-103-ENG）：夜袭体懒挂脚底物理，velocity + move_and_slide() ——
		# 深水 mask bake 墙/物件/边界墙物理挡住沿边滑；浅水减速仍读 walk_speed_mul
		EntityAPI.ensure_feet_physics(o)
		var to: Vector2 = o.pos.move_toward(goal, step * api.walk_speed_mul(o.pos))
		var dir: Vector2 = to - o.pos
		if dir.length() >= 0.01:
			o.velocity = dir / maxf(delta, 0.0001)
			o.move_and_slide()
			o.velocity = Vector2.ZERO
	else:
		o.pos = api.clamp_to_play_area(o.pos.move_toward(goal, step))
	u["pos"] = o.pos


func _segment_blocked(a: Vector2, b: Vector2) -> bool:
	if base == null or not is_instance_valid(base):
		return false
	var buildings: Dictionary = base.buildings
	var block_kinds: Array = ["wall_wood", "stone_wall", "door_wood", "cheval_de_frise"]
	for bid in buildings.keys():
		var bd: Dictionary = buildings[bid]
		if bool(bd.get("destroyed", false)):
			continue
		if not block_kinds.has(String(bd.get("kind", ""))):
			continue
		var bpos: Vector2 = Vector2(bd.get("pos", Vector2.ZERO))
		if a.distance_to(bpos) <= 12.0:
			continue
		var g: Vector2i = bd.get("grid", Vector2i(1, 1))
		var half: float = Vector2(float(g.x), float(g.y)).length() * PX_PER_M * 0.5
		if _point_seg_dist(bpos, a, b) <= half + 10.0:
			return true
	return false


func _point_seg_dist(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab: Vector2 = b - a
	var len2: float = ab.length_squared()
	if len2 < 0.001:
		return p.distance_to(a)
	var t: float = clampf((p - a).dot(ab) / len2, 0.0, 1.0)
	return p.distance_to(a + ab * t)


func _pick_building(pos: Vector2) -> String:
	if base == null or not is_instance_valid(base):
		return ""
	var buildings: Dictionary = base.buildings
	if buildings.is_empty():
		return ""
	var prio: Array = tables.raid_building_priority()
	for kind in prio:
		var best_id: String = ""
		var best_d: float = INF
		for bid in buildings.keys():
			var bd: Dictionary = buildings[bid]
			if bool(bd.get("destroyed", false)):
				continue
			if String(bd.get("kind", "")) != String(kind):
				continue
			var d: float = Vector2(bd.get("pos", Vector2.ZERO)).distance_to(pos)
			if d < best_d:
				best_id = String(bid)
				best_d = d
		if best_id != "":
			return best_id
	return ""


func _retarget_player_after_destroy(uid: String, u: Dictionary, why: String) -> void:
	if tables.raid_retarget_on_destroy() and _player_alive():
		u["target"] = player.id
		u["blocked_s"] = 0.0
		combat_log.append({"t_ms": Time.get_ticks_msec(), "op": "retarget_player",
			"id": uid, "because": why})
	else:
		u["target"] = ""


# ------------------------------------------------------------------ 受伤 / 掉落 / 收尾

func _hurt_unit(uid: String, dmg: float, cause: String) -> void:
	attack_unit(uid, dmg, cause)


func attack_unit(uid: String, dmg: float, cause: String = "player") -> Dictionary:
	if not units.has(uid):
		return {"ok": false, "hp_before": 0.0, "hp_after": 0.0, "dead": false}
	var u: Dictionary = units[uid]
	var hp0: float = float(u["hp"])
	var hp1: float = maxf(0.0, hp0 - dmg)
	u["hp"] = hp1
	var o: WorldObject = u.get("entity", null) as WorldObject
	if o != null and is_instance_valid(o):
		o.hp = hp1
	if hp1 <= 0.0:
		_die_unit(uid, cause)
		return {"ok": true, "hp_before": hp0, "hp_after": hp1, "dead": true}
	return {"ok": true, "hp_before": hp0, "hp_after": hp1, "dead": false}


func _die_unit(uid: String, cause: String) -> void:
	var u: Dictionary = units[uid]
	var o: WorldObject = u.get("entity", null) as WorldObject
	if api != null:
		api.unregister(uid)
	if o != null and is_instance_valid(o):
		o.queue_free()
	units.erase(uid)
	kills += 1
	combat_log.append({"t_ms": Time.get_ticks_msec(), "op": "unit_death", "id": uid,
		"kind": String(u.get("kind", "")), "cause": cause, "hp": 0.0})
	_drop_for(uid, u)


func _drop_for(uid: String, u: Dictionary) -> void:
	var th: Dictionary = tables.raid_threat(String(u.get("kind", "threat")))
	var drop: Variant = th.get("drop", {})
	if typeof(drop) != TYPE_DICTIONARY:
		return
	var dd: Dictionary = drop as Dictionary
	for key in dd.keys():
		var v: Variant = dd[key]
		# 概率掉落 {chance, count} 不在此处理（确定性调度只落 int 必掉）；只处理数值必掉。
		if typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT:
			var n: int = int(v)
			if world != null and world.has_method("add_item"):
				world.add_item(String(key), n, "raid_drop", "raid")
			drop_log.append({"t_ms": Time.get_ticks_msec(), "op": "drop",
				"id": uid, "key": String(key), "count": n})


func _end_raid(reason: String) -> void:
	state = "done"
	_ended[day] = true
	# 撤走残余：反注册并 free。
	for uid in units.keys():
		var u: Dictionary = units[uid]
		var o: WorldObject = u.get("entity", null) as WorldObject
		if api != null:
			api.unregister(uid)
		if o != null and is_instance_valid(o):
			o.queue_free()
	units.clear()
	raid_log.append({"t_ms": Time.get_ticks_msec(), "op": "raid_end", "day": day, "reason": reason,
		"kills": kills, "total": raid_total, "units_left": 0})


# ------------------------------------------------------------------ 查询

func is_active() -> bool:
	return state == "active"


func remaining() -> int:
	return units.size()


func warn_active() -> bool:
	return state == "warn"


func banner_text() -> String:
	if state == "active":
		return "夜袭中 剩余 %d 只" % remaining()
	if state == "warn":
		return String(warn_info().get("text", ""))
	return ""


func hud_state() -> Dictionary:
	var bars: Array = []
	for uid in units.keys():
		var u: Dictionary = units[uid]
		bars.append({"id": uid, "kind": String(u.get("kind", "")),
			"hp": float(u.get("hp", 0.0)), "hp_max": float(u.get("hp_max", 1.0))})
	return {"banner": banner_text(), "remaining": remaining(), "total": raid_total,
		"bars": bars, "warn": warn_info()}


func normal_spawn_paused() -> bool:
	return tables.raid_normal_paused_during() and (state == "warn" or state == "active")


func snapshot() -> Dictionary:
	return {"enabled": enabled, "state": state, "day": day, "units": units.duplicate(true),
		"kills": kills, "raid_total": raid_total, "raid_day": raid_day,
		"warn_log": warn_log.duplicate(true), "raid_log": raid_log.duplicate(true),
		"combat_log": combat_log.duplicate(true), "drop_log": drop_log.duplicate(true),
		"player_hit_log": player_hit_log.duplicate(true)}


func get_state() -> Dictionary:
	return {"state": state, "day": day, "remaining": remaining(), "kills": kills,
		"banner": banner_text()}
