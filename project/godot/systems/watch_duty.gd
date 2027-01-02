class_name WatchDuty
extends RefCounted
## S1-D 守夜（搭子站岗）：派 post → 扫描 / 迎敌 / 体力不足离岗。
## 读表：s1_raid.json::watch_duty；冷却等运行细则 s1_buildings_runtime.json::watch / watch_extra。
## 不自行寻路出 post 4 m；敌人超出 chase_limit_from_post_m 只原地迎敌，不追击。

const PX_PER_M: float = EntityAPI.PX_PER_M

var tables: GameTables = null
var partner: PartnerEntity = null
var player: PlayerEntity = null
var api: EntityAPI = null
var raid = null
var base = null
var enabled: bool = false

var watching: bool = false
var post: Vector2 = Vector2.ZERO
var facing: Vector2 = Vector2.DOWN
var scan_t: float = 0.0
var attack_cd: float = 0.0
var hits: int = 0
var leave_reason: String = ""
var log_arr: Array = []


func configure(p_tables: GameTables, p_partner: PartnerEntity, p_player: PlayerEntity, p_api: EntityAPI, p_raid, p_base) -> void:
	tables = p_tables
	partner = p_partner
	player = p_player
	api = p_api
	raid = p_raid
	base = p_base
	reset()


func reset() -> void:
	watching = false
	post = Vector2.ZERO
	facing = Vector2.DOWN
	scan_t = 0.0
	attack_cd = 0.0
	hits = 0
	leave_reason = ""
	log_arr.clear()


## 营火光圈外沿 4 m（post_outside_m）朝来袭方向。
func default_post(camp: Vector2, toward_deg: float) -> Vector2:
	var outside_m: float = tables.s1b_num("watch", "post_outside_m", 4.0)
	return camp + Vector2.from_angle(deg_to_rad(toward_deg)) * outside_m * PX_PER_M


func assign(post_pos: Vector2, toward_deg: float = 0.0) -> Dictionary:
	watching = true
	post = post_pos
	leave_reason = ""
	scan_t = 0.0
	attack_cd = 0.0
	facing = Vector2.from_angle(deg_to_rad(toward_deg))
	log_arr.append({"t_ms": Time.get_ticks_msec(), "op": "watch_start",
		"post": [snappedf(post_pos.x, 0.1), snappedf(post_pos.y, 0.1)], "toward_deg": toward_deg})
	return {"ok": true, "post": [post_pos.x, post_pos.y]}


func release(reason: String = "released") -> void:
	watching = false
	log_arr.append({"t_ms": Time.get_ticks_msec(), "op": "watch_end", "reason": reason})


func tick(delta: float) -> Dictionary:
	if not watching:
		return {"leave": false, "reason": ""}

	# 体力门槛：低于 stop_below_points → 离岗。
	var stamina: float = 100.0
	if partner != null and partner.state.has("stamina"):
		stamina = float(partner.state.get("stamina", 100.0))
	if stamina < tables.watch_num("stop_below_points", 25.0):
		leave_reason = String(tables.watch_val("leave_reason", "体力不够"))
		watching = false
		log_arr.append({"t_ms": Time.get_ticks_msec(), "op": "leave", "reason": leave_reason})
		return {"leave": true, "reason": leave_reason}

	var engage_px: float = tables.watch_num("engage_radius_m", 6.0) * PX_PER_M
	var chase_px: float = tables.s1b_num("watch", "post_outside_m", 4.0) * PX_PER_M
	# 注：追击上限读 watch_duty.chase_limit_from_post_m（4 m），post_outside_m 仅作缺省。
	chase_px = tables.watch_num("chase_limit_from_post_m", 4.0) * PX_PER_M

	var enemy_uid: String = ""
	var enemy_pos: Vector2 = Vector2.ZERO
	var best_d: float = INF
	if raid != null:
		for k in raid.units.keys():
			var u: Dictionary = raid.units[k]
			var e: WorldObject = u.get("entity", null) as WorldObject
			if e == null or not is_instance_valid(e):
				continue
			var d: float = post.distance_to(e.pos)
			if d <= engage_px and d < best_d:
				enemy_uid = String(k)
				enemy_pos = e.pos
				best_d = d

	if enemy_uid == "":
		attack_cd = 0.0
		scan_t += delta
		var turn_s: float = tables.watch_num("scan_turn_s", 5.0)
		if scan_t >= turn_s:
			scan_t = 0.0
			facing = facing.rotated(PI * 0.5)
			log_arr.append({"t_ms": Time.get_ticks_msec(), "op": "scan_turn",
				"facing_deg": snappedf(rad_to_deg(facing.angle()), 0.1)})
		# 回到 post（不外出）。
		if partner != null and partner.pos.distance_to(post) > 8.0:
			var speed: float = tables.movement_px_s("partner")
			partner.pos = partner.pos.move_toward(post, speed * delta)
		return {"leave": false, "reason": ""}

	# 有敌人：朝向敌人。
	if enemy_pos.distance_to(post) > 0.01:
		facing = (enemy_pos - post).normalized()
	else:
		facing = (enemy_pos - partner.pos).normalized() if partner != null else Vector2.DOWN

	if best_d <= chase_px:
		attack_cd = maxf(0.0, attack_cd - delta)
		if attack_cd <= 0.0:
			var dmg: float = tables.watch_num("partner_attack_damage", 30.0)
			var r: Dictionary = raid.attack_unit(enemy_uid, dmg, "partner_watch")
			log_arr.append({"t_ms": Time.get_ticks_msec(), "op": "attack", "unit": enemy_uid,
				"dmg": dmg, "hp_before": float(r.get("hp_before", 0.0)),
				"hp_after": float(r.get("hp_after", 0.0)), "dead": bool(r.get("dead", false))})
			hits += 1
			attack_cd = tables.s1b_num("watch_extra", "attack_cooldown_s", 1.0)
	# 超出 post 追击圈：不追、不离 post。

	return {"leave": false, "reason": ""}


func get_state() -> Dictionary:
	return {"watching": watching, "post": [snappedf(post.x, 0.1), snappedf(post.y, 0.1)],
		"facing_deg": snappedf(rad_to_deg(facing.angle()), 0.1), "hits": hits,
		"leave_reason": leave_reason}
