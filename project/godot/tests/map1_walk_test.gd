extends SceneTree
## MAP1c · 碰撞 / 浅水 / 沿边滑动断言（walkmask 唯一真源；全消费方接 resolve_walkable）
## 运行：Godot --headless --path project/godot --script res://tests/map1_walk_test.gd -- --evidence=<dir> --map-profile=map_v1
## 覆盖：A mask 精确统计（255 land / 128 shallow / 0 blocked，面积对 art zones）+ 锚点 8/12 m 全陆 + 湖/洼/外海 blocked；
##       B resolve_walkable：直达 / 沿边滑动 / blocked→不落水；C 浅水 ×0.6±2%（确定性步进 + 真键 D 持握）；
##       D 玩家点湖面走不进去；E 搭子 direct_move_to 跨湖不穿水；F 点地落点 / 营地放置 / 墓碑 全走 clamp_to_walkable；
##       G 静态：消费方接入（player/partner/threat_ai/ai_ops/macro_runner/input_map/world/api）。

var passes: int = 0
var fails: Array[String] = []
var ev_dir: String = ""
var ev: Dictionary = {}

var main: Node = null
var api: EntityAPI = null
var world: GameWorld = null
var player: PlayerEntity = null
var partner: PartnerEntity = null
var il: InputMapLayer = null
var tbl: GameTables = null

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("--evidence="):
			ev_dir = String(a).substr("--evidence=".length())
	call_deferred("_run")

func check(cond: bool, name: String) -> void:
	if cond:
		passes += 1
		print("  [PASS] " + name)
	else:
		fails.append(name)
		print("  [FAIL] " + name)

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _wait_ms(ms: int) -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < ms:
		await physics_frame

func _key(k: int, pressed: bool) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = k
	ev.pressed = pressed
	Input.parse_input_event(ev)
	Input.flush_buffered_events()

func _write_ev() -> void:
	if ev_dir == "":
		return
	DirAccess.make_dir_recursive_absolute(ev_dir)
	var f := FileAccess.open(ev_dir.path_join("map1_walk_test.json"), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"passes": passes, "fails": fails, "ev": ev}, "  "))

func _load_mask(path: String) -> Image:
	var ap := ProjectSettings.globalize_path(path)
	if FileAccess.file_exists(ap):
		return Image.load_from_file(ap)
	return null

func _run() -> void:
	print("== MAP1c walk test ==")
	GameTables.set_map_profile("map_v1")
	var scene: PackedScene = load("res://scenes/main.tscn")
	main = scene.instantiate()
	root.add_child(main)
	await _frames(3)
	api = main.get_node("EntityAPI")
	world = main.get_node("World")
	player = main.get_node("Entities/Player")
	partner = main.get_node("Entities/Partner")
	il = main.get_node("InputLayer")
	tbl = GameTables.get_shared()

	# ---- A. mask 统计（精确读 512×320 原像素）
	var wimg := _load_mask(tbl.map_walkmask_path())
	var bimg := _load_mask(tbl.map_biome_mask_path())
	check(wimg != null and wimg.get_width() == 512 and wimg.get_height() == 320, "walkmask 512×320 可读（最近邻原像素）")
	var n255 := 0
	var n128 := 0
	var n0 := 0
	var other := 0
	for gy in 320:
		for gx in 512:
			var v := int(round(wimg.get_pixel(gx, gy).r * 255.0))
			if v >= 250:
				n255 += 1
			elif v >= 64 and v <= 192:
				n128 += 1
			elif v == 0:
				n0 += 1
			else:
				other += 1
	var cell_m2 := 0.125 * 0.125
	var land_m2 := float(n255) * cell_m2
	var shallow_m2 := float(n128) * cell_m2
	check(other == 0 and n255 + n128 + n0 == 512 * 320, "mask 仅 3 值：255×%d / 128×%d / 0×%d（其余 %d）" % [n255, n128, n0, other])
	check(absf(land_m2 - 1024.5) < 0.2, "land 面积 %.1f m² ≈ art zones 1024.5 m²" % land_m2)
	check(absf(shallow_m2 - 336.5) < 0.2, "shallow 面积 %.1f m² ≈ art zones 336.5 m²" % shallow_m2)
	# 判读口径：≥250 land(0) / 64..192 shallow(1) / 其余 blocked(2)
	var camp := Vector2(1112.0, 660.0)
	check(api.walk_status_at(camp) == EntityAPI.WALK_LAND, "营地 (1112,660) = land")
	check(api.walk_status_at(Vector2(1112.0, 576.0)) == EntityAPI.WALK_LAND and api.walk_status_at(Vector2(1076.0, 596.0)) == EntityAPI.WALK_LAND, "player_spawn / partner_spawn = land")
	check(api.walk_status_at(Vector2(0.0, 0.0)) == EntityAPI.WALK_BLOCKED, "外海 (0,0) = blocked")
	check(api.walk_status_at(Vector2(559.0, 838.0)) == EntityAPI.WALK_BLOCKED, "内湖 (559,838) = blocked（不穿湖）")
	check(api.walk_status_at(Vector2(1673.0, 926.0)) == EntityAPI.WALK_BLOCKED, "右下小水洼 (1673,926) = blocked")
	# 8 m / 12 m 圈全 255
	var all8 := true
	var all12 := true
	for ring in [8.0, 12.0]:
		var ok_ring := true
		var rad_px: float = float(ring) * 32.0
		var d := 0.0
		while d <= rad_px:
			for k in 72:
				var ang := TAU * float(k) / 72.0
				var p := camp + Vector2(cos(ang), sin(ang)) * d
				if api.walk_status_at(p) != EntityAPI.WALK_LAND:
					ok_ring = false
			d += 16.0
		if float(ring) == 8.0:
			all8 = ok_ring
		else:
			all12 = ok_ring
	check(all8, "营地 8 m 建造圈采样全 land")
	check(all12, "营地 12 m 踩实圈采样全 land")

	# ---- B. resolve_walkable
	var sp := Vector2(1112.0, 576.0)
	var land_tgt := Vector2(1200.0, 620.0)
	check(api.resolve_walkable(sp, land_tgt) == land_tgt and api.walk_status_at(land_tgt) == EntityAPI.WALK_LAND, "land→land 直达（不截断）")
	var lake := Vector2(559.0, 838.0)
	var r0 := api.resolve_walkable(sp, lake)
	check(r0 != lake and api.is_walkable(r0), "land→湖心 blocked：落点 %s 可走（拒绝落水）" % str(r0))
	# 贴湖北岸 Δ 斜向 → 沿边滑动（保留一轴）
	var from_n := Vector2.ZERO
	for yy in range(690, 731, 4):
		for xx in range(540, 580, 4):
			if api.walk_status_at(Vector2(float(xx), float(yy))) == EntityAPI.WALK_LAND:
				from_n = Vector2(float(xx), float(yy))
				break
		if from_n != Vector2.ZERO:
			break
	var slide_to := Vector2(620.0, 800.0)
	var rs := api.resolve_walkable(from_n, slide_to)
	var axis_kept: bool = absf(rs.x - from_n.x) < 0.01 or absf(rs.y - from_n.y) < 0.01
	check(from_n != Vector2.ZERO and rs != from_n and rs != slide_to and api.is_walkable(rs) and axis_kept, "贴湖斜向 → 沿边滑动：%s → 落点 %s（保留一轴 %s，可走）" % [str(from_n), str(rs), str(axis_kept)])
	# 连续 60 步斜向推湖 → 永不 blocked、尽量贴边
	var cur := from_n
	var ever_blocked := false
	for i in 60:
		cur = api.resolve_walkable(cur, cur + Vector2(6.0, 6.0))
		if api.walk_status_at(cur) == EntityAPI.WALK_BLOCKED:
			ever_blocked = true
	check(not ever_blocked and api.walk_status_at(cur) != EntityAPI.WALK_BLOCKED, "连续 60 步向湖区斜推：位置始终可走（终 %s）" % str(cur))

	# ---- C. 浅水 ×0.6±2%（确定性步进：60 步 × player_speed/60）
	var speed_px: float = tbl.movement_px_s("player")
	check(absf(speed_px - 110.0) < 0.01, "player SPEED = 110 px/s（读表 s0_status/exec，未再落/改）")
	var sh_pt := Vector2.INF
	for gy in range(0, 320, 2):
		for gx in range(0, 512, 2):
			var p := Vector2((float(gx) + 0.5) * 4.0, (float(gy) + 0.5) * 4.0)
			if api.walk_status_at(p) == EntityAPI.WALK_SHALLOW and api.walk_status_at(p - Vector2(30.0, 0.0)) == EntityAPI.WALK_SHALLOW and api.walk_status_at(p + Vector2(30.0, 0.0)) == EntityAPI.WALK_SHALLOW:
				sh_pt = p
				break
		if sh_pt != Vector2.INF:
			break
	check(sh_pt != Vector2.INF, "找到浅水带可横走点 %s（status=shallow）" % str(sh_pt))
	check(sh_pt != Vector2.INF and api.walk_speed_mul(sh_pt) == 0.6 and api.walk_speed_mul(Vector2(0.0, 0.0)) == 0.0, "walk_speed_mul：shallow=0.6 / blocked=0.0")
	# 确定性：直接逐步 _step（不 await，无其他进程干扰）
	player.cancel_move_target()
	player.pos = Vector2(400.0, 560.0)
	var land_p0: Vector2 = player.pos
	check(api.walk_status_at(land_p0) == EntityAPI.WALK_LAND, "陆地步进起点 (400,560) = land")
	for i in 60:
		player._step(Vector2(speed_px / 60.0, 0.0), Vector2(1.0, 0.0))
	var d_land: float = player.pos.x - land_p0.x
	player.pos = sh_pt
	var sh_p0: Vector2 = player.pos
	for i in 60:
		player._step(Vector2(speed_px / 60.0, 0.0), Vector2(1.0, 0.0))
	var d_sh: float = player.pos.x - sh_p0.x
	var ratio: float = d_sh / d_land
	check(absf(d_land - 110.0) < 0.05, "陆地 60 步 = %.2f px（110 px/s × 1 s）" % d_land)
	check(absf(ratio - 0.6) <= 0.012 and absf(ratio - 0.6) / 0.6 <= 0.02, "浅水 60 步 = %.2f px，比值 %.4f = 0.6±2%%（±0.012）" % [d_sh, ratio])
	# 真键 D 持握 500 ms（走 Input 通路）
	player.pos = sh_pt - Vector2(26.0, 0.0)
	player.cancel_move_target()
	await _frames(2)
	var kp0: Vector2 = player.pos
	_key(KEY_D, true)
	await _wait_ms(500)
	_key(KEY_D, false)
	await _frames(3)
	var dk: float = player.pos.x - kp0.x
	check(dk > 15.0 and dk < 45.0, "真键 D 500 ms 浅水位移 %.1f px（110×0.6×0.5=33，落 [15,45]，排除全速 55）" % dk)

	# ---- D. 玩家点湖面走不进去
	player.pos = from_n
	player.cancel_move_target()
	il.cursor_pos = lake
	il._ground_click(Engine.get_process_frames())
	var tgt_move: Vector2 = player._move_target
	check(api.is_walkable(tgt_move) and tgt_move != lake, "点湖面：move_to 目标 %s 为可走格（非湖心 %s）" % [str(tgt_move), str(lake)])
	await _wait_ms(900)
	check(api.walk_status_at(player.pos) != EntityAPI.WALK_BLOCKED and api.walk_status_at(player.pos) == EntityAPI.WALK_LAND, "点湖面后玩家 0.9 s 位移终态 land %s（走不进水）" % str(player.pos))

	# ---- E. 搭子跨湖不穿水（direct_move_to 直指湖对岸）
	partner.pos = from_n
	partner.set_macro("M_FOLLOW")
	partner.direct_move_to(lake + Vector2(220.0, 0.0), 12.0)
	var blocked_hit := false
	for i in 16:
		await _wait_ms(100)
		if api.walk_status_at(partner.pos) == EntityAPI.WALK_BLOCKED:
			blocked_hit = true
	check(not blocked_hit and api.walk_status_at(partner.pos) != EntityAPI.WALK_BLOCKED, "搭子 direct_move_to 指向湖对岸 1.6 s 全程不落 blocked（终 %s）" % str(partner.pos))
	partner.set_macro("M_HOLD")

	# ---- F. 点地落点 / 营地放置 / 墓碑 全走 clamp_to_walkable
	check(api.clamp_to_walkable(lake) != lake and api.is_walkable(api.clamp_to_walkable(lake)), "clamp_to_walkable(湖心) = %s 可走" % str(api.clamp_to_walkable(lake)))
	var cf_sh: Dictionary = world.evaluate_campfire(sh_pt)
	check(not bool(cf_sh.get("ok", true)) and not bool(cf_sh.get("walk_ok", true)), "营地放置：浅水点拒（ok=false / walk_ok=false，text=%s）" % String(cf_sh.get("text", "")))
	var cf_ok_pos := camp + Vector2(32.0, 0.0)
	var cf_land: Dictionary = world.evaluate_campfire(cf_ok_pos)
	check(bool(cf_land.get("ok", false)) and bool(cf_land.get("walk_ok", false)), "营地放置：营地旁 land 1 m 可放（ok=%s）" % str(cf_land.get("ok")))
	check(not bool(world.evaluate_campfire(lake).get("ok", true)), "营地放置：湖面点拒（in_range 远 + 非陆地）")
	var tb: Dictionary = world.spawn_tombstone(lake, {"wood": 1})
	var tb_id: String = String(tb.get("id", ""))
	var tb_pos := Vector2.INF
	for e in api.all():
		if e.id == tb_id:
			tb_pos = e.pos
			break
	check(tb_id != "" and tb_pos != Vector2.INF and api.is_walkable(tb_pos) and tb_pos != lake, "墓碑落湖心 → 落点 %s 可走（clamp_to_walkable）" % str(tb_pos))

	# ---- H. MAP1e · H4「图与碰撞一致」：全图 8 px 步进采样 walkmask 阈值 vs walk_status_at / resolve_walkable
	var h_step := 8.0
	var h_total := 0
	var h_status_ok := 0
	var h_res_ok := 0
	var h_blocked_n := 0
	var h_first_bad := ""
	var h_rect: Rect2 = tbl.map_rect()
	var h_cell: float = maxf(1.0, tbl.map_walkmask_cell_px())
	var h_th: Dictionary = tbl.map_walk_thresholds()
	var h_land_min: float = float(h_th.get("land_min", 250.0))
	var h_sh_min: float = float(h_th.get("shallow_min", 64.0))
	var h_sh_max: float = float(h_th.get("shallow_max", 192.0))
	var hy := h_rect.position.y + 4.0
	while hy < h_rect.end.y:
		var hx := h_rect.position.x + 4.0
		while hx < h_rect.end.x:
			var hp := Vector2(hx, hy)
			var hv := int(round(wimg.get_pixel(int(floor((hp.x - h_rect.position.x) / h_cell)), int(floor((hp.y - h_rect.position.y) / h_cell))).r * 255.0))
			var exp_s := EntityAPI.WALK_LAND if hv >= h_land_min else (EntityAPI.WALK_SHALLOW if (hv >= h_sh_min and hv <= h_sh_max) else EntityAPI.WALK_BLOCKED)
			var got_s := api.walk_status_at(hp)
			h_total += 1
			if got_s == exp_s:
				h_status_ok += 1
			elif h_first_bad == "":
				h_first_bad = "status %s mask=%d exp=%d got=%d" % [str(hp), hv, exp_s, got_s]
			var rw := api.resolve_walkable(camp, hp)
			var rw_ok := (rw == hp) if exp_s != EntityAPI.WALK_BLOCKED else (rw != hp and api.walk_status_at(rw) != EntityAPI.WALK_BLOCKED)
			if exp_s == EntityAPI.WALK_BLOCKED:
				h_blocked_n += 1
			if rw_ok:
				h_res_ok += 1
			elif h_first_bad == "":
				h_first_bad = "resolve %s mask=%d → %s" % [str(hp), hv, str(rw)]
			hx += h_step
		hy += h_step
	var h_status_pct := 100.0 * float(h_status_ok) / float(maxi(1, h_total))
	var h_res_pct := 100.0 * float(h_res_ok) / float(maxi(1, h_total))
	check(h_total >= 1000 and h_status_ok == h_total and h_res_ok == h_total, "H4 图与碰撞一致（全图 8 px 步进 %d 点，blocked %d）：walk_status_at vs walkmask 阈值 %d/%d（%.2f%%）；resolve_walkable(camp→p) vs mask %d/%d（%.2f%%）%s" % [h_total, h_blocked_n, h_status_ok, h_total, h_status_pct, h_res_ok, h_total, h_res_pct, ("" if h_first_bad == "" else " first_bad=" + h_first_bad)])

	# ---- G. 静态：全消费方已接唯一入口
	var res_root := ProjectSettings.globalize_path("res://")
	var stat_ok := true
	for item in [["entities/player.gd", "api.resolve_walkable"], ["entities/partner.gd", "resolve_walkable(pos"], ["systems/threat_ai.gd", "_move_unit"], ["systems/threat_ai.gd", "resolve_walkable(o.pos"], ["systems/ai_ops.gd", "clamp_to_walkable"], ["systems/macro_runner.gd", "clamp_to_walkable"], ["systems/input_map.gd", "clamp_to_walkable"], ["systems/world.gd", "walk_status_at"], ["systems/world.gd", "clamp_to_walkable"], ["systems/entity_api.gd", "func resolve_walkable"], ["systems/entity_api.gd", "func clamp_to_walkable"]]:
		if FileAccess.get_file_as_string(res_root.path_join(String(item[0]))).find(String(item[1])) < 0:
			stat_ok = false
			print("    [missing] " + String(item[0]) + " :: " + String(item[1]))
	check(stat_ok, "静态：player/partner/threat_ai(×2)/ai_ops/macro_runner/input_map/world/api 全接入 resolve_walkable / clamp_to_walkable")

	ev = {"land_cells": n255, "shallow_cells": n128, "blocked_cells": n0, "land_m2": snappedf(land_m2, 0.1), "shallow_m2": snappedf(shallow_m2, 0.1), "shallow_pt": str(sh_pt), "d_land_60": snappedf(d_land, 0.01), "d_shallow_60": snappedf(d_sh, 0.01), "ratio": snappedf(ratio, 0.0001), "key_d_500ms_px": snappedf(dk, 0.1), "lake_target_landed": str(tgt_move), "tombstone_landed": str(tb_pos)}
	print("== MAP1C WALK: %s（PASS %d / FAIL %d）==" % ["PASS" if fails.is_empty() else "FAIL", passes, fails.size()])
	_write_ev()
	main.queue_free()
	await _frames(1)
	quit(0 if fails.is_empty() else 1)