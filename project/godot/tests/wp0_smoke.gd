extends SceneTree
## WP0 自动化自测（D1：工程骨架 + Entity 接口 + 主场景两实体可移动）
## 运行：Godot --headless --path project/godot --script res://tests/wp0_smoke.gd

var fails: Array[String] = []
var passes: int = 0

func check(cond: bool, name: String) -> void:
	if cond:
		passes += 1
		print("  [PASS] " + name)
	else:
		fails.append(name)
		print("  [FAIL] " + name)

func release_all() -> void:
	for k in [KEY_W, KEY_A, KEY_S, KEY_D, KEY_SHIFT]:
		var ev := InputEventKey.new()
		ev.physical_keycode = k
		ev.pressed = false
		Input.parse_input_event(ev)

func hold_key(k: int, pressed: bool) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = k
	ev.pressed = pressed
	Input.parse_input_event(ev)

func _initialize() -> void:
	call_deferred("_run")

func wait_ms(ms: int) -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < ms:
		await physics_frame

func _run() -> void:
	print("== WP0 selftest ==")
	var scene: PackedScene = load("res://scenes/main.tscn")
	check(scene != null, "main.tscn 可加载")
	var main := scene.instantiate()
	root.add_child(main)
	await process_frame
	await physics_frame
	var api: EntityAPI = main.get_node("EntityAPI")
	var world: GameWorld = main.get_node("World")
	var player: PlayerEntity = main.get_node("Entities/Player")
	var partner: PartnerEntity = main.get_node("Entities/Partner")
	var input_layer: InputMapLayer = main.get_node("InputLayer")
	var hud: S0Hud = main.get_node("HUD")

	# ---- 实体注册 / 统一接口
	check(api.has_entity("player_01"), "EntityAPI 已注册 player_01")
	check(api.has_entity("partner_01"), "EntityAPI 已注册 partner_01")
	check(player.entity_kind == "player" and partner.entity_kind == "partner", "玩家/搭子 entity_kind 正确")
	check(api.count() == 2 + world.object_count(), "实体总数 = 2 + 世界物件 %d（实际 %d）" % [world.object_count(), api.count()])
	check(world.object_count() == 20, "世界物件 20 个（资源11 + 威胁1 + 掉落8，WP9 批 1 · F-02 保底 8 件）")
	var all_ok := true
	for e in api.all():
		if e.id == "" or not (e.state is Dictionary) or not (e.action_slot is Dictionary):
			all_ok = false
		for f in ["id", "pos", "state", "action_slot"]:
			if not (f in e):
				all_ok = false
	check(all_ok, "全部实体暴露统一接口字段 id / pos / state / action_slot")
	var ps: Array = player.state.keys()
	ps.sort()
	check(ps == ["hp", "hunger", "stamina", "temp"], "玩家 state 只含 4 项数值：%s" % str(ps))
	check(player.pos.distance_to(GameWorld.SPAWN_PLAYER) < 1.0, "玩家出生于 SPAWN_PLAYER %s" % str(GameWorld.SPAWN_PLAYER))
	check(partner.pos.distance_to(GameWorld.SPAWN_PARTNER) < 1.0, "搭子出生于 SPAWN_PARTNER %s" % str(GameWorld.SPAWN_PARTNER))
	check(player.get_action_verb() == "" and partner.get_action_verb() == "M_FOLLOW", "初始 action_slot：玩家空 / 搭子 M_FOLLOW（idle_follow 常驻）")
	check(hud.get_stat_text("hp").begins_with("生命"), "HUD 显示生命：%s" % hud.get_stat_text("hp"))
	check(hud.get_stat_text("temp").contains("36.5"), "HUD 显示体温：%s" % hud.get_stat_text("temp"))

	# ---- InputMap 动作登记（WP1 逐项验证，这里只验证骨架需要的 WASD）
	InputMapLayer.ensure_actions()
	check(InputMap.has_action("move_up") and InputMap.has_action("move_right"), "WASD InputMap 动作已注册")

	# ---- WASD 四向移动（真实时间按住 300ms）
	var dirs := [
		[KEY_D, "D→右", Vector2(1, 0)], [KEY_A, "A→左", Vector2(-1, 0)],
		[KEY_W, "W→上", Vector2(0, -1)], [KEY_S, "S→下", Vector2(0, 1)],
	]
	for d in dirs:
		var before := player.pos
		hold_key(d[0], true)
		await wait_ms(300)
		hold_key(d[0], false)
		await wait_ms(40)
		var delta: Vector2 = player.pos - before
		check(delta.dot(d[2]) > 18.0 and delta.dot(d[2]) < 48.0 and absf(delta.x * d[2].y) < 1.0 and absf(delta.y * d[2].x) < 1.0, "%s 移动 Δ=%s（期望沿 %s；S0 数据分离 SPEED 110 px/s：300 ms≈33 px，上限 48 排除旧 220）" % [d[1], str(delta.round()), str(d[2])])
	release_all()
	# 对角移动 W+D
	await wait_ms(40)
	var before_diag := player.pos
	hold_key(KEY_W, true)
	hold_key(KEY_D, true)
	await wait_ms(300)
	hold_key(KEY_W, false)
	hold_key(KEY_D, false)
	await wait_ms(40)
	var dd: Vector2 = player.pos - before_diag
	check(dd.x > 12.0 and dd.x < 40.0 and dd.y < -12.0 and dd.y > -40.0, "W+D 斜向移动 Δ=%s（110 px/s 斜向 300 ms：每轴≈23 px）" % str(dd.round()))
	# 边界钳制
	player.pos = Vector2(60, 400)
	hold_key(KEY_A, true)
	await wait_ms(300)
	hold_key(KEY_A, false)
	await wait_ms(40)
	check(player.pos.x >= EntityAPI.PLAY_RECT.position.x + 17.9, "左边界钳制 pos.x=%.1f ≥ %.1f" % [player.pos.x, EntityAPI.PLAY_RECT.position.x + 18.0])
	release_all()
	# 状态随移动不变（碰撞/移动不消耗数值）
	check(float(player.state["hp"]) == 100.0, "移动不影响 hp=100")

	# ---- 搭子跟随（idle_follow，keep=2.5m=80px）
	# WP9.5（GLM 回执 58 ③）：M_FOLLOW 默认 = 松弛跟随带（≤10 m 原地不动）；「收到 2.5 m 内」改前置 = 收紧跟随（Q 轮盘跟随 / 吹哨接受的同一置位），断言口径不变
	player.pos = Vector2(920, 400)
	partner.pos = Vector2(400, 500)
	partner.set_follow_tight(true)
	await physics_frame
	var d0 := partner.pos.distance_to(player.pos)
	var t0 := Time.get_ticks_msec()
	var d_prev := d0
	var approached := false
	# S0 数据分离 SPEED 110 px/s（原 200）：520 px 路程 4.7 s → 物理帧上限 240→420（7 s 余量）
	for i in 420:
		await physics_frame
		var dn := partner.pos.distance_to(player.pos)
		if dn < d_prev - 0.5:
			approached = true
		d_prev = dn
		if dn <= GameTables.get_shared().partner_follow_keep_m() * EntityAPI.PX_PER_M + 2.0:
			break
	var d1 := partner.pos.distance_to(player.pos)
	check(approached, "搭子向玩家靠近（位移发生）")
	check(d1 <= GameTables.get_shared().partner_follow_keep_m() * EntityAPI.PX_PER_M + 3.0, "搭子跟随停在 keep=2.5m 内：d0=%.1f → d1=%.1f px（%.2f m，耗时 %d ms）" % [d0, d1, d1 / 32.0, Time.get_ticks_msec() - t0])
	check(partner.get_action_verb() == "M_FOLLOW", "搭子 action_slot = M_FOLLOW")
	check(hud.get_partner_text().contains("跟随") and not hud.get_partner_text().contains("(M_"), "HUD 显示搭子状态（S1-A #8 去内部宏 id 尾巴）：「%s」（原「跟随 (M_FOLLOW)」）" % hud.get_partner_text())
	# 玩家走开搭子继续跟
	var x_before := partner.pos.x
	hold_key(KEY_D, true)
	await wait_ms(800)
	hold_key(KEY_D, false)
	release_all()
	await wait_ms(1500)
	check(partner.pos.x > x_before + 60.0, "玩家走开时搭子继续跟随（搭子 x %.0f → %.0f）" % [x_before, partner.pos.x])

	print("== WP0 SMOKE: %s（PASS %d / FAIL %d）==" % ["PASS" if fails.is_empty() else "FAIL", passes, fails.size()])
	if not fails.is_empty():
		print("FAILED: " + ", ".join(fails))
	quit(0 if fails.is_empty() else 1)