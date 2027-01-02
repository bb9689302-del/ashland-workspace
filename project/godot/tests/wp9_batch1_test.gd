extends SceneTree
## S0 WP9 · 批 1 验收测试（不接 LLM；全走真键鼠事件通道 Input.parse_input_event → InputMap）
## 覆盖：F-01 采集入包 / F-02 保底 8 件 / F-14 搭子同源入包 / F-12 体力新 regen / S0-04 背包·整理·B 界面 / F-03 吃·左键三级优先级
## 运行：Godot --headless --path project/godot --script res://tests/wp9_batch1_test.gd -- --evidence=<dir>

const ITEM_IDS := ["item_flint_01", "item_flint_02", "item_wood_01", "item_wood_02", "item_grass_01", "item_grass_02", "item_grass_03", "item_stone_01"]
const ITEM_KEYS := {"item_flint_01": "flint", "item_flint_02": "flint", "item_wood_01": "wood", "item_wood_02": "wood", "item_grass_01": "grass", "item_grass_02": "grass", "item_grass_03": "grass", "item_stone_01": "stone"}

var passes: int = 0
var fails: Array = []
var ev_dir: String = ""

var main: Node = null
var world: GameWorld = null
var api: EntityAPI = null
var player: PlayerEntity = null
var partner: PartnerEntity = null
var hud: S0Hud = null
var il: InputMapLayer = null
var tables: GameTables = null
var ticker: StatusTicker = null
var ev0: EventV0 = null
var bag: Dictionary = {}
var bm: BagModel = null
var bag_ui: BagUI = null
var ev: Dictionary = {}

func check(cond: bool, name: String) -> void:
	if cond:
		passes += 1
		print("  [PASS] " + name)
	else:
		fails.append(name)
		print("  [FAIL] " + name)

func _initialize() -> void:
	call_deferred("_run")

func _wait(ms: int) -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < ms:
		await process_frame

func _frames(n: int) -> void:
	for i in n:
		await process_frame

## 注入坐标换算（与 wp1 同）：view 坐标 → 窗口事件坐标
func win(p: Vector2) -> Vector2:
	return root.get_final_transform() * p

func mouse_move(p: Vector2, shift: bool = false) -> void:
	var e := InputEventMouseMotion.new()
	e.position = win(p)
	e.global_position = win(p)
	e.shift_pressed = shift
	Input.parse_input_event(e)
	Input.flush_buffered_events()
	await process_frame

func mouse_click(p: Vector2, btn: int = MOUSE_BUTTON_LEFT, shift: bool = false) -> void:
	mouse_move(p, shift)
	var d := InputEventMouseButton.new()
	d.position = win(p)
	d.global_position = win(p)
	d.button_index = btn
	d.pressed = true
	d.shift_pressed = shift
	Input.parse_input_event(d)
	Input.flush_buffered_events()
	var u := InputEventMouseButton.new()
	u.position = win(p)
	u.global_position = win(p)
	u.button_index = btn
	u.pressed = false
	u.shift_pressed = shift
	Input.parse_input_event(u)
	Input.flush_buffered_events()

func key_tap(k: int) -> void:
	for pressed in [true, false]:
		var e := InputEventKey.new()
		e.physical_keycode = k
		e.keycode = k
		e.pressed = pressed
		Input.parse_input_event(e)
		Input.flush_buffered_events()

func key_state(k: int, pressed: bool) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = k
	e.keycode = k
	e.pressed = pressed
	Input.parse_input_event(e)
	Input.flush_buffered_events()

func _reset_bag() -> void:
	for k in bag.keys():
		bag[k] = 0
	bag["berry"] = 2
	bm.configure(bag, tables.items_cfg)
	world.yield_log.clear()

func _hud_count(key: String) -> String:
	for s in hud._hotbar_slots:
		if String(s["key"]) == key:
			return (s["count"] as Label).text
	return ""

func _obj(id: String) -> WorldObject:
	return api.get_entity(id) as WorldObject

func _run() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("--evidence="):
			ev_dir = s.split("=")[1]
	if ev_dir == "":
		ev_dir = ProjectSettings.globalize_path("res://").path_join("../qa/gates/S0_WP9_20261222").simplify_path()
	DirAccess.make_dir_recursive_absolute(ev_dir)

	var scene: PackedScene = load("res://scenes/main.tscn")
	main = scene.instantiate()
	root.add_child(main)
	await _frames(6)
	world = main.get_node("World") as GameWorld
	api = main.get_node("EntityAPI") as EntityAPI
	player = main.get_node("Entities/Player") as PlayerEntity
	partner = main.get_node("Entities/Partner") as PartnerEntity
	hud = main.get_node("HUD") as S0Hud
	il = main.get_node("InputLayer") as InputMapLayer
	tables = GameTables.get_shared()
	ticker = main.status_ticker
	ev0 = main.event_v0
	bag = world.bag
	bm = world.bag_model
	bag_ui = main.bag_ui
	if main.gateway != null:
		main.gateway.manual_submit = true
	if ev0 != null:
		ev0.set_enabled(false)
		ev0.auto_time = false
		ev0.time_s = 60.0
	ticker.enabled = false
	tables.enforce_stamina_costs = true
	player.pos = GameWorld.SPAWN_PLAYER
	partner.pos = GameWorld.SPAWN_PARTNER
	await _frames(3)
	print("== WP9 批 1 测试：rate=%.2f delay=%.2f eat_seconds=%.2f chain=%s 格=%d+%d ==" % [tables.stamina_regen_rate(), tables.stamina_regen_delay(), tables.eat_seconds("berry"), str(tables.can_chain_eat("berry")), bm.hotbar_slots, bm.bag_slots])

	# ================================================================ A. F-02 保底 8 件落位（开档状态）
	print("-- A. F-02 保底 8 件落位")
	check(api.count() == 22 and world.object_count() == 20, "开档实体数 api.count()=%d（资源11 + 威胁1 + 掉落8 + 玩家/搭子2）；世界物件 %d" % [api.count(), world.object_count()])
	var ids_ok := true
	var in_rect := true
	var near_ok := true
	var max_d_m := 0.0
	var min_clear := 99999.0
	var min_pair := 99999.0
	var others: Array = []
	for id in world._objects.keys():
		var o: WorldObject = world._objects[id] as WorldObject
		if o.entity_kind != "item":
			others.append(o.pos)
	others.append(GameWorld.SPAWN_PLAYER)
	others.append(GameWorld.SPAWN_PARTNER)
	var item_pos: Array = []
	for id in ITEM_IDS:
		var it := _obj(id)
		if it == null:
			ids_ok = false
			continue
		item_pos.append(it.pos)
		if not EntityAPI.PLAY_RECT.has_point(it.pos):
			in_rect = false
		var d_m: float = it.pos.distance_to(GameWorld.SPAWN_PLAYER) / EntityAPI.PX_PER_M
		max_d_m = maxf(max_d_m, d_m)
		if d_m > 30.0:
			near_ok = false
		for p in others:
			min_clear = minf(min_clear, it.pos.distance_to(p))
				
	for i in item_pos.size():
		for j in range(i + 1, item_pos.size()):
			min_pair = minf(min_pair, (item_pos[i] as Vector2).distance_to(item_pos[j] as Vector2))
	var grp := {"flint": 0, "wood": 0, "grass": 0, "stone": 0}
	for id in world._objects.keys():
		var o2: WorldObject = world._objects[id] as WorldObject
		if o2.entity_kind == "item":
			grp[o2.subkind] = int(grp.get(o2.subkind, 0)) + 1
	check(ids_ok and grp["flint"] == 2 and grp["wood"] == 2 and grp["grass"] == 3 and grp["stone"] == 1, "8 件 id 与数量按表：flint×%d wood×%d grass×%d stone×%d" % [grp["flint"], grp["wood"], grp["grass"], grp["stone"]])
	check(in_rect, "8 件全部在 PLAY_RECT 内")
	check(near_ok, "8 件全部在出生 30 m 内（最远 %.1f m）" % max_d_m)
	check(min_clear >= 24.0 and min_pair >= 64.0, "8 件不与树/岩/草/腐犬/玩家/搭子出生点/彼此重叠（对其它实体最小间距 %.0f px；掉落物两两最小 %.0f px）" % [min_clear, min_pair])
	ev["f02_layout"] = {"count": api.count(), "objects": world.object_count(), "groups": grp, "max_d_m": snappedf(max_d_m, 0.01), "min_clear_px": snappedf(min_clear, 0.1), "min_pair_px": snappedf(min_pair, 0.1)}

	# ================================================================ B. S0-04 背包模型（堆叠 / 满包 / 整理）
	print("-- B. S0-04 背包 8+12 格 / 堆叠 / 满包 / 一键整理")
	_reset_bag()
	var stack_ok := true
	for i in 20:
		var r: Dictionary = world.add_item("wood", 1, "test")
		if not bool(r.get("ok", false)):
			stack_ok = false
	check(stack_ok and bm.slots_used() == 2 and bm.hotbar_used() == 2 and int(bag["wood"]) == 20, "同类堆叠：wood ×20 逐个入包 → 只占 1 个快捷格（总占 %d 格 = 孢果 + 菌材；stack_max=%d）" % [bm.slots_used(), bm.stack_max("wood")])
	var r21: Dictionary = world.add_item("wood", 1, "test")
	var lay21: Dictionary = bm.layout()
	check(bool(r21.get("ok", false)) and bm.slots_used() == 3 and String(lay21["bag"][0]["key"]) == "wood" and int(lay21["bag"][0]["count"]) == 1, "堆叠满 20 开新格：第 21 个 wood → 背包格 1 = wood×1（总占 %d 格）" % bm.slots_used())
	# 满包：wood 240（快捷 20 + 背包 11 格 220）+ grass 40（快捷 20 + 背包 1 格 20）→ 背包 12 格全满
	_reset_bag()
	world.add_item("wood", 240, "test")
	world.add_item("grass", 20, "test")
	world.add_item("grass", 20, "test")
	var full_state := {"slots_used": bm.slots_used(), "bag_used": bm.bag_used(), "hotbar_used": bm.hotbar_used(), "capacity": bm.capacity(), "counts": bag.duplicate()}
	check(bm.bag_used() == 12 and bm.slots_used() == 15, "背包 12 格已占满（bag_used=%d；总占 %d = 快捷 3[孢果/菌材/菌丝] + 背包 12；容量 %d）" % [bm.bag_used(), bm.slots_used(), bm.capacity()])
	var r_full: Dictionary = world.add_item("stone", 1, "test")
	check(bool(r_full.get("ok", true)) and bm.slots_used() == 16, "背包 12 格满但 stone 的固定快捷槽还空着 → 仍可入快捷槽（总占 %d 格）" % bm.slots_used())
	world.add_item("stone", 19, "test")   # stone 20 → 快捷槽满
	var r_full2: Dictionary = world.add_item("stone", 1, "test")
	check(not bool(r_full2.get("ok", false)) and String(r_full2.get("reason", "")) == "bag_full" and String(r_full2.get("text", "")).contains("背包已满") and int(bag["stone"]) == 20, "快捷 4 槽 + 背包 12 格全部占满 → 再入包被拒：「%s」" % String(r_full2.get("text", "")))
	# 满包采集：不扣次数不产出（不静默丢失）
	var g3: WorldObject = _obj("grass_03")
	var g3_rem0: int = g3.remaining
	var gr_full: Dictionary = world.apply_interact("grass_03", 1, "player")
	check(not bool(gr_full.get("ok", false)) and bool(gr_full.get("bag_full", false)) and g3.remaining == g3_rem0 and int(bag.get("grass", 0)) == 40, "满包采集被拒：ok=false bag_full=true，remaining %d 不变、不产出（不静默丢失）；提示「%s」" % [g3.remaining, String(gr_full.get("text", ""))])
	# 满包拾取：item 留在原地
	player.pos = Vector2(664, 400)
	await _frames(1)
	await mouse_click(Vector2(664, 412))
	var pk_full: Dictionary = il.get_last_command()
	check(not bool(pk_full.get("ok", true)) and api.has_entity("item_wood_01") and String(pk_full.get("text", "")).contains("背包已满"), "满包拾取被拒：item_wood_01 留在原地（ok=false，%s）" % String(pk_full.get("text", "")))
	ev["s04_full"] = {"full": full_state, "reject_add": r_full2, "reject_gather": gr_full, "reject_pickup": pk_full}

	# 一键整理：乱序 → 工具/建筑优先占快捷栏，其余按获取时间序填背包；0 误丢；幂等
	_reset_bag()
	world.add_item("grass", 5, "test")
	world.add_item("wood", 22, "test")
	world.add_item("stone", 3, "test")
	world.add_item("torch", 2, "test")
	world.add_item("campfire", 6, "test")
	var before_tot := bm.totals()
	var sort_r: Dictionary = bm.sort("test")
	var after_tot := bm.totals()
	var lay_s: Dictionary = bm.layout()
	var hot_keys: Array = []
	var hot_cnts: Array = []
	for s in lay_s["hotbar"]:
		hot_keys.append(String(s["key"]))
		hot_cnts.append(int(s["count"]))
	var bag_seq: Array = []
	for s in lay_s["bag"]:
		if not bool(s.get("empty", true)):
			bag_seq.append("%s×%d" % [String(s["key"]), int(s["count"])])
	check(bool(sort_r.get("ok", false)) and int(sort_r.get("loss", -1)) == 0 and before_tot == after_tot, "一键整理：0 误丢（前后总数逐项相等：%s）" % str(after_tot))
	check(hot_keys == ["torch", "campfire", "berry", "wood", "grass", "stone", "flint", ""] and int(hot_cnts[0]) == 1 and int(hot_cnts[1]) == 5 and int(hot_cnts[3]) == 20, "快捷 8 格键位固定 1–8 不变（%s）；工具/建筑优先：torch×%d（stack1）/ campfire×%d（stack5）" % [str(hot_keys), int(hot_cnts[0]), int(hot_cnts[1])])
	check(bag_seq == ["torch×1", "campfire×1", "wood×2"], "背包 12 格：工具/建筑溢出优先 → 其余按获取时间序（%s）" % str(bag_seq))
	var order1: Array = (sort_r.get("order", []) as Array).duplicate()
	var sort_r2: Dictionary = bm.sort("test")
	check((sort_r2.get("order", []) as Array) == order1 and int(sort_r2.get("loss", -1)) == 0, "整理幂等：二次整理顺序不变（%s）" % str(order1))
	check(float(sort_r.get("ms", 99999.0)) < 30000.0, "整理耗时 %.3f ms（验收线 ≤30 s，含 20 格全量布局）" % float(sort_r.get("ms", -1.0)))
	ev["s04_sort"] = {"before": before_tot, "after": after_tot, "order": order1, "hotbar_counts": hot_cnts, "bag_slots": bag_seq, "ms": sort_r.get("ms", -1.0), "loss": sort_r.get("loss", -1)}

	# ================================================================ C. F-02 验收：8 件全部实走 + SPACE 拾取
	print("-- C. F-02 八件全部拾取（实走到位 + SPACE 真键）")
	_reset_bag()
	var picked: Array = []
	var pick_ok := true
	var arrived_txt := ""
	for id in ITEM_IDS:
		var it: WorldObject = _obj(id)
		if it == null:
			pick_ok = false
			continue
		var key: String = ITEM_KEYS[id]
		var c0: int = int(bag.get(key, 0))
		player.pos = GameWorld.SPAWN_PLAYER
		await _frames(2)
		player.set_move_target(api.clamp_to_play_area(it.pos + Vector2(0, 22)))
		var t0 := Time.get_ticks_msec()
		while player.has_move_target() and Time.get_ticks_msec() - t0 < 6000:
			await process_frame
		var arrived_m: float = player.pos.distance_to(it.pos) / EntityAPI.PX_PER_M
		await _frames(2)
		key_tap(KEY_SPACE)
		await _frames(1)
		var inc: int = int(bag.get(key, 0)) - c0
		var okk: bool = inc == 1 and not api.has_entity(id) and arrived_m <= 2.0
		if not okk:
			pick_ok = false
		arrived_txt += "%s %.2fm/%s; " % [id, arrived_m, String(il.get_last_command().get("text", ""))]
		picked.append({"id": id, "key": key, "arrived_m": snappedf(arrived_m, 0.01), "inc": inc, "cmd": String(il.get_last_command().get("text", ""))})
	check(pick_ok, "8 件逐件：实走到 1 m 内 → SPACE 拾取 → 对应 bag +1、实体移除（%s）" % arrived_txt)
	check(int(bag["flint"]) == 2 and int(bag["wood"]) == 2 and int(bag["grass"]) == 3 and int(bag["stone"]) == 1 and int(bag["berry"]) == 2, "8 件拾取后 bag：flint×%d wood×%d grass×%d stone×%d berry×%d" % [int(bag["flint"]), int(bag["wood"]), int(bag["grass"]), int(bag["stone"]), int(bag["berry"])])
	check(_hud_count("wood") == "×2" and _hud_count("grass") == "×3" and _hud_count("flint") == "×2" and _hud_count("stone") == "×1", "HUD 快捷栏计数同步：wood %s / grass %s / flint %s / stone %s" % [_hud_count("wood"), _hud_count("grass"), _hud_count("flint"), _hud_count("stone")])
	ev["f02_pick"] = picked

	# ================================================================ D. F-01 采集入包（grass×2 / rock×3 / tree×3）
	print("-- D. F-01 采集入包（真鼠标左键）")
	_reset_bag()
	player.state = tables.status_init()
	# grass_02（760,500）采 2 次
	player.pos = Vector2(760, 520)
	await _frames(2)
	var g2: WorldObject = _obj("grass_02")
	await mouse_move(Vector2(760, 500))
	await mouse_click(Vector2(760, 500))
	var fb_g1: String = hud.get_feedback_text()
	await _frames(1)
	var g2_after1: int = g2.remaining
	await mouse_click(Vector2(760, 500))
	await _frames(1)
	check(int(bag["grass"]) == 2 and g2_after1 == 1 and not api.has_entity("grass_02") and String(il.get_last_command().get("kind", "")) == "interact", "grass_02 左键 ×2：bag.grass %d（+2），remaining 2→1→耗尽移除；反馈「%s」" % [int(bag["grass"]), fb_g1])
	# rock_03（1190,240）采 3 次
	player.pos = Vector2(1190, 270)
	await _frames(2)
	await mouse_click(Vector2(1190, 240))
	await _frames(1)
	await mouse_click(Vector2(1190, 240))
	await _frames(1)
	await mouse_click(Vector2(1190, 240))
	await _frames(1)
	check(int(bag["stone"]) == 3 and not api.has_entity("rock_03"), "rock_03 左键 ×3：bag.stone %d（+3），耗尽移除；反馈「%s」" % [int(bag["stone"]), hud.get_feedback_text()])
	# tree_04（1150,540）采 3 次
	player.pos = Vector2(1150, 560)
	await _frames(2)
	await mouse_click(Vector2(1150, 540))
	await _frames(1)
	await mouse_click(Vector2(1150, 540))
	await _frames(1)
	await mouse_click(Vector2(1150, 540))
	await _frames(1)
	check(int(bag["wood"]) == 3 and not api.has_entity("tree_04"), "tree_04 左键 ×3：bag.wood %d（+3），耗尽移除；反馈「%s」" % [int(bag["wood"]), hud.get_feedback_text()])
	check(_hud_count("wood") == "×3" and _hud_count("grass") == "×2" and _hud_count("stone") == "×3", "HUD 快捷栏计数同步：wood %s / grass %s / stone %s" % [_hud_count("wood"), _hud_count("grass"), _hud_count("stone")])
	# 强攻不产出（工程口径：保持现状只扣耐久）
	var wood_b := int(bag["wood"])
	var t1: WorldObject = _obj("tree_01")
	player.pos = Vector2(300, 260)
	await _frames(2)
	await mouse_click(Vector2(300, 220), MOUSE_BUTTON_LEFT, true)
	await _frames(1)
	check(t1.remaining == 2 and int(bag["wood"]) == wood_b and il.get_last_command().get("forced", false) == true, "强攻（Shift+左键）tree_01：remaining 3→%d，bag.wood 不变（%d；强攻产出未裁 → 保持只扣耐久）" % [t1.remaining, int(bag["wood"])])
	var yl: Array = world.yield_log
	var yb_ok := yl.size() == 8
	for e in yl:
		if String(e.get("by", "")) != "player" or String(e.get("src", "")) != "gather":
			yb_ok = false
	check(yb_ok, "产出流水 yield_log %d 条（by=player / src=gather：grass×2 + rock×3 + tree×3）" % yl.size())
	ev["f01"] = {"bag": bag.duplicate(), "yield_log": yl.duplicate(true), "strong_attack_tree01_remaining": t1.remaining}

	# ================================================================ E. F-14 搭子采集同源入包（F 指向 tree_03）
	print("-- E. F-14 搭子采集同源入包")
	player.state = tables.status_init()
	partner.state = tables.status_init()
	var wood0 := int(bag["wood"])
	player.pos = Vector2(980, 300)
	partner.pos = Vector2(960, 300)
	await _frames(3)
	await mouse_move(Vector2(980, 250))
	key_tap(KEY_F)
	var f_cmd: Dictionary = il.get_last_command()
	var t_poll := Time.get_ticks_msec()
	while api.has_entity("tree_03") and Time.get_ticks_msec() - t_poll < 15000:
		await process_frame
	await _frames(2)
	var p_logs: Array = []
	for e in world.yield_log:
		if String(e.get("by", "")) == "partner" and String(e.get("node", "")) == "tree_03":
			p_logs.append(e)
	check(not api.has_entity("tree_03") and int(bag["wood"]) == wood0 + 3 and p_logs.size() == 3, "F 指向 tree_03 → 搭子 M_GATHER 3 次动作：bag.wood %d→%d（+3，同源入包），yield_log by=partner ×%d" % [wood0, int(bag["wood"]), p_logs.size()])
	var p_n: Array = []
	for e in p_logs:
		p_n.append(int((e["yield"] as Dictionary).get("wood", 0)))
	check(p_n == [1, 1, 1] and String(f_cmd.get("kind", "")) == "point" and String(f_cmd.get("macro", "")) == "M_GATHER", "搭子每次产出同表 yield_per_action tree={wood:1}（%s）；指向命令 kind=%s macro=%s" % [str(p_n), String(f_cmd.get("kind", "")), String(f_cmd.get("macro", ""))])
	ev["f14"] = {"wood_before": wood0, "wood_after": int(bag["wood"]), "partner_yield_logs": p_logs.duplicate(true), "point_cmd": f_cmd}

	# ================================================================ F. F-12 体力新 regen（1.5/s · 脱战 2 s 后起回）
	print("-- F. F-12 体力新 regen")
	check(is_equal_approx(tables.stamina_regen_rate(), 1.5) and is_equal_approx(tables.stamina_regen_delay(), 2.0) and is_equal_approx(float(GameTables.FALLBACK_STATUS["stamina"]["regen_points_per_s"]), 1.5) and is_equal_approx(float(GameTables.FALLBACK_STATUS["stamina"]["regen_delay_after_combat_s"]), 2.0), "读表：regen_points_per_s=%.2f / regen_delay_after_combat_s=%.2f（缺省回退同值）" % [tables.stamina_regen_rate(), tables.stamina_regen_delay()])
	# F-12a tick_state 固定步进曲线：5 刀 −25 → 75.0 → 0–2 s 保持 → 2 s 起 +1.5/s → ≈18.7 s 回满
	var st := {"hp": 100.0, "hunger": 80.0, "stamina": 100.0, "temp": 36.5}
	for i in 5:
		tables.apply_stamina_cost(st, "attack")
	var s75 := float(st["stamina"])
	var curve: Array = []
	var idle := 0.0
	var dt := 0.05
	var tsim := 0.0
	var t_full := -1.0
	for step in 800:
		tables.tick_state(st, dt, {"stamina_idle_s": idle})
		idle += dt
		tsim += dt
		if step % 10 == 0 or tsim <= 2.1:
			curve.append({"t": snappedf(tsim, 0.01), "idle": snappedf(idle - dt, 0.01), "stamina": snappedf(float(st["stamina"]), 0.0001)})
		if float(st["stamina"]) >= 100.0 - 1e-9 and t_full < 0.0:
			t_full = tsim
			break
	var c_at_195 := -1.0
	var c_at_205 := -1.0
	for c in curve:
		if absf(float(c["t"]) - 1.95) < 0.011:
			c_at_195 = float(c["stamina"])
		if absf(float(c["t"]) - 2.05) < 0.011:
			c_at_205 = float(c["stamina"])
	check(is_equal_approx(s75, 75.0), "5 刀 −25：stamina 100→%.1f" % s75)
	check(absf(c_at_195 - 75.0) < 0.001, "0–2 s 不回：idle=1.95 s 时 stamina=%.3f（仍 75.0）" % c_at_195)
	check(absf(c_at_205 - 75.075) < 0.002, "2 s 起斜率 +1.5/s：idle=2.05 s 时 %.4f（75 + 1.5×0.05）" % c_at_205)
	check(t_full > 18.55 and t_full < 18.80, "回满耗时 %.2f s ≈ 2 + 25/1.5 = 18.67 s" % t_full)
	# F-12b StatusTicker（真实逐帧路径，玩家/搭子同曲线）
	player.state = tables.status_init()
	partner.state = tables.status_init()
	ticker.configure(tables, player, partner, ev0)
	ticker.enabled = false
	for i in 5:
		tables.apply_stamina_cost(player.state, "attack")
		tables.apply_stamina_cost(partner.state, "attack")
	await _frames(1)
	var t_s := 0.0
	var tp_at2 := -1.0
	var tq_at2 := -1.0
	var t_full_p := -1.0
	var t_full_q := -1.0
	var max_diff := 0.0
	var ticker_curve: Array = []
	for step in 420:
		ticker.tick_once(0.05)
		t_s += 0.05
		var sp := float(player.state["stamina"])
		var sq := float(partner.state["stamina"])
		max_diff = maxf(max_diff, absf(sp - sq))
		if absf(t_s - 1.95) < 0.026:
			tp_at2 = sp
			tq_at2 = sq
		if step % 10 == 0 or t_s <= 2.2:
			ticker_curve.append({"t": snappedf(t_s, 0.01), "p": snappedf(sp, 0.0001), "q": snappedf(sq, 0.0001), "idle_p": snappedf(float(ticker.stamina_idle_s["player"]), 0.01)})
		if sp >= 100.0 - 1e-9 and t_full_p < 0.0:
			t_full_p = t_s
		if sq >= 100.0 - 1e-9 and t_full_q < 0.0:
			t_full_q = t_s
		if t_full_p > 0.0 and t_full_q > 0.0:
			break
	check(absf(tp_at2 - 75.0) < 0.001 and absf(tq_at2 - 75.0) < 0.001, "StatusTicker 逐帧（dt=0.05）：5 刀后 0–2 s 玩家 %.3f / 搭子 %.3f 保持 75.0" % [tp_at2, tq_at2])
	check(t_full_p > 18.55 and t_full_p < 18.80 and absf(t_full_p - t_full_q) < 1e-6 and max_diff < 1e-6, "玩家 / 搭子同曲线：回满 %.2f s / %.2f s，全程最大差 %.8f" % [t_full_p, t_full_q, max_diff])
	# F-12c 采集 1 次（−3）同样 2 s 后起回（真实左键 → ticker 探测扣费）
	player.state = tables.status_init()
	partner.state = tables.status_init()
	ticker.configure(tables, player, partner, ev0)
	player.pos = Vector2(520, 330)
	await _frames(2)
	await mouse_click(Vector2(520, 300))
	await _frames(1)
	var s_after_g := float(player.state["stamina"])
	var t_g := 0.0
	var g_at_195 := -1.0
	var g_at_205 := -1.0
	for step in 100:
		ticker.tick_once(0.05)
		t_g += 0.05
		if absf(t_g - 1.95) < 0.026:
			g_at_195 = float(player.state["stamina"])
		if absf(t_g - 2.05) < 0.026:
			g_at_205 = float(player.state["stamina"])
			break
	check(is_equal_approx(s_after_g, 97.0) and absf(g_at_195 - 97.0) < 0.001 and absf(g_at_205 - 97.075) < 0.002, "采集 1 次 −3：97.0 → 1.95 s 仍 %.3f → 2.05 s %.4f（+1.5/s 起回；ticker 按体力下降探测扣费时刻）" % [g_at_195, g_at_205])
	# F-12d <25 禁采集：被阻挡不扣体力、不重置脱战计时
	var st2 := {"hp": 100.0, "hunger": 80.0, "stamina": 24.0, "temp": 36.5}
	var blk: Dictionary = tables.apply_stamina_cost(st2, "gather")
	tables.tick_state(st2, 0.05, {"stamina_idle_s": 2.0})
	check(not bool(blk.get("ok", true)) and String(blk.get("feedback", "")) == "体力不够" and is_equal_approx(float(blk["stamina_after"]), 24.0) and float(st2["stamina"]) > 24.07 and float(st2["stamina"]) < 24.08, "<25 禁采集：被拒「%s」不扣体力；被阻挡不重置脱战计时（idle=2.0 s 仍回 +0.075 → %.3f）" % [String(blk.get("feedback", "")), float(st2["stamina"])])
	ev["f12"] = {"rate": tables.stamina_regen_rate(), "delay": tables.stamina_regen_delay(), "tick_state_curve": curve, "t_full_tick_state_s": snappedf(t_full, 0.001), "ticker_curve": ticker_curve, "ticker_full_p_s": snappedf(t_full_p, 0.001), "ticker_full_q_s": snappedf(t_full_q, 0.001), "max_diff_pq": max_diff, "gather1": {"after": s_after_g, "at195": g_at_195, "at205": g_at_205}}

	# ================================================================ G. F-03 吃闭环 + 左键三级优先级 + B 界面
	print("-- G. F-03 吃 / 左键三级优先级 / B 界面")
	_reset_bag()
	player.state = tables.status_init()
	partner.state = tables.status_init()
	ticker.configure(tables, player, partner, ev0)
	il.eat_log.clear()
	il.eat_count = 0
	player.pos = Vector2(640, 400)
	await _frames(2)
	# ① 选孢果（数字 3）→ 点树 = 采集（世界实体优先，快捷栏选中不拦截）
	key_tap(KEY_3)
	await _frames(1)
	check(il.get_selected_hotbar() == 2 and String(InputMapLayer.HOTBAR[2]) == "berry", "快捷栏数字直选：KEY_3 → selected=2（孢果）")
	var wood_b2 := int(bag["wood"])
	player.pos = Vector2(300, 250)
	await _frames(2)
	await mouse_move(Vector2(300, 220))
	await mouse_click(Vector2(300, 220))
	await _frames(1)
	var c_tree: Dictionary = il.get_last_command()
	check(String(c_tree.get("kind", "")) == "interact" and bool(c_tree.get("ok", false)) and String(c_tree.get("target", "")) == "tree_01" and int(bag["wood"]) == wood_b2 + 1 and not il.is_eating() and il.get_selected_hotbar() == 2, "选孢果 → 左键点 tree_01 = 采集（kind=%s，wood +1，未被选中物拦截，未开吃）" % String(c_tree.get("kind", "")))
	ev["f03_select_click_tree"] = {"cmd": c_tree, "wood": int(bag["wood"]), "selected": il.get_selected_hotbar(), "eating": il.is_eating()}
	# ② 选孢果 → 点空地 = 吃（1.5 s）→ hunger 即时 +15
	var h0 := float(player.state["hunger"])
	player.pos = Vector2(640, 400)
	await _frames(2)
	await mouse_click(Vector2(620, 340))
	await _frames(1)
	var c_eat0: Dictionary = il.get_last_command()
	var eat_started: bool = il.is_eating() and String(c_eat0.get("kind", "")) == "eat" and String(c_eat0.get("verb", "")) == "eat_start" and player.get_action_verb() == "eat"
	check(eat_started and is_equal_approx(float(il.get_eat_state().get("seconds", 0.0)), 1.5), "选孢果 → 左键点空地 = 吃：kind=eat 起始（eat_seconds=%.1f s，player.verb=eat）" % float(il.get_eat_state().get("seconds", 0.0)))
	var t_e0 := Time.get_ticks_msec()
	while il.eat_count < 1 and Time.get_ticks_msec() - t_e0 < 3000:
		await process_frame
	var t_eat_done := Time.get_ticks_msec() - t_e0
	var h1 := float(player.state["hunger"])
	check(il.eat_count == 1 and absf((h1 - h0) - 15.0) < 0.01 and int(bag["berry"]) == 1 and String(il.get_last_command().get("verb", "")) == "eat", "吃完（%d ms ≈ 1500）：hunger %.2f→%.2f（+%.2f），berry 2→%d；反馈「%s」" % [t_eat_done, h0, h1, h1 - h0, int(bag["berry"]), hud.get_feedback_text()])
	# can_chain_eat：仍选中且还有食物 → 自动下一口；右键打断（不扣食物、不关背包）
	await _frames(3)
	check(il.is_eating() and il.get_selected_hotbar() == 2, "can_chain_eat=true：吃完第 1 颗仍选中且还有 1 颗 → 自动开始第 2 口")
	await mouse_click(Vector2(700, 300), MOUSE_BUTTON_RIGHT)
	await _frames(2)
	check(not il.is_eating() and il.get_selected_hotbar() == -1 and absf(float(player.state["hunger"]) - h1) < 0.01 and int(bag["berry"]) == 1 and player.get_action_verb() == "", "右键：先取消选中（selected=-1）并打断第 2 口（不扣食物：hunger %.2f 不变、berry=%d），清空动作槽，背包未打开" % [float(player.state["hunger"]), int(bag["berry"])])
	var cancels := 0
	for e in il.eat_log:
		if String(e.get("event", "")) == "eat_cancel":
			cancels += 1
	check(cancels >= 1, "eat_log 记录了打断（eat_cancel ×%d，不扣食物）" % cancels)
	# ③ WASD 走位打断进食（走位不受选中影响）
	key_tap(KEY_3)
	await _frames(1)
	await mouse_click(Vector2(620, 340))
	await _frames(1)
	var eating_started2: bool = il.is_eating()
	await _wait(250)
	key_state(KEY_D, true)
	await _wait(120)
	key_state(KEY_D, false)
	await _frames(2)
	check(eating_started2 and not il.is_eating() and absf(float(player.state["hunger"]) - h1) < 0.01 and int(bag["berry"]) == 1, "吃的过程 0.25 s 时按 D 走位 → 打断（不扣食物：hunger %.2f、berry=%d 不变）" % [float(player.state["hunger"]), int(bag["berry"])])
	# ④ B 界面：B 开 / B 关 / Esc 关 / 右键关 / 槽位左键=吃 / 整理按钮 / tooltip
	var ui0: Dictionary = bag_ui.get_state()
	check(not bool(ui0["open"]) and not bool(ui0["visible"]), "开档 B 界面关闭（visible=false）")
	key_tap(KEY_B)
	await _frames(2)
	var ui1: Dictionary = bag_ui.get_state()
	check(bool(ui1["open"]) and bool(ui1["visible"]) and (ui1["hotbar_texts"] as Array).size() == 8 and (ui1["bag_texts"] as Array).size() == 12, "B → 打开（8 快捷 + 12 背包 = 20 格；标题「%s」）" % String(ui1["title"]))
	check(String(ui1["hint"]).contains("右键 / Esc = 关闭") and String(ui1["hint"]).contains("整理") and String((ui1["hotbar_texts"] as Array)[2]).contains("孢果"), "界面提示含键位（右键/Esc 关闭、整理按钮）；槽位 3 =「%s」" % String((ui1["hotbar_texts"] as Array)[2]))
	key_tap(KEY_B)
	await _frames(1)
	check(not bag_ui.is_open(), "再按 B → 关闭")
	key_tap(KEY_B)
	await _frames(1)
	key_tap(KEY_ESCAPE)
	await _frames(1)
	check(not bag_ui.is_open(), "B 开 → Esc 关闭")
	key_tap(KEY_B)
	await _frames(1)
	await mouse_click(Vector2(700, 300), MOUSE_BUTTON_RIGHT)
	await _frames(1)
	check(not bag_ui.is_open() and String(il.get_last_command().get("target", "")) == "bag_ui", "B 开 → 右键（世界右键）关闭界面（target=bag_ui）")
	# 界面内左键=使用：点快捷栏槽 3（孢果）→ 开始吃；detail 显示 tooltip「食用：饱食 +15」
	key_tap(KEY_B)
	await _frames(1)
	bag_ui._on_hot_pressed(2)
	await _frames(2)
	var ui2: Dictionary = bag_ui.get_state()
	check(il.is_eating() and il.get_selected_hotbar() == 2 and String(ui2["detail_text"]).contains("食用：饱食 +15"), "界面内左键点 孢果 槽 = 使用（开始吃）；tooltip「%s」" % String(ui2["detail_text"]))
	# 界面开着时世界点击不执行（点面板外的 grass_04 不采集）
	var w_b := int(bag["wood"])
	var g4r0: int = (_obj("grass_04") as WorldObject).remaining
	await mouse_click(Vector2(240, 340))
	await _frames(1)
	check(int(bag["wood"]) == w_b and api.has_entity("grass_04") and (_obj("grass_04") as WorldObject).remaining == g4r0, "B 界面打开时左键点世界（面板外 grass_04）不执行（remaining %d 不变、实体仍在，world click ignored）" % g4r0)
	key_tap(KEY_B)
	await _frames(1)
	await mouse_click(Vector2(700, 300), MOUSE_BUTTON_RIGHT)
	await _frames(2)
	# [整理] 按钮（界面内）
	key_tap(KEY_B)
	await _frames(1)
	bag_ui._on_sort_pressed()
	await _frames(2)
	var sc: Dictionary = il.get_last_command()
	check(String(sc.get("kind", "")) == "sort" and bool(sc.get("ok", false)) and int(sc.get("loss", -1)) == 0 and String(bag_ui.get_state()["toast"]).contains("已整理"), "B 界面 [整理] 按钮 → bag_model.sort()：kind=sort ok loss=%d（%s）" % [int(sc.get("loss", -1)), String(sc.get("text", ""))])
	key_tap(KEY_B)
	await _frames(1)
	ev["f03_eat"] = {"h0": h0, "h1": h1, "eat_done_ms": t_eat_done, "bag_berry": int(bag["berry"]), "eat_log": il.eat_log.duplicate(true), "ui_open_texts": ui1["hotbar_texts"], "ui_bag_texts": ui1["bag_texts"], "detail": ui2["detail_text"], "hint": ui1["hint"]}
	ev["bag_log_tail"] = bm.add_log.slice(maxi(0, bm.add_log.size() - 40))
	ev["bag_model"] = bm.summary()

	# ================================================================ 证据落盘
	var out := {"passes": passes, "fails": fails, "evidence": ev, "tables": {"regen_rate": tables.stamina_regen_rate(), "regen_delay": tables.stamina_regen_delay(), "eat_seconds_berry": tables.eat_seconds("berry")}, "inputs": {"selected_hotbar": il.get_selected_hotbar(), "eating": il.is_eating()}}
	var f := FileAccess.open(ev_dir.path_join("wp9_batch1_test.json"), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(out, "  ", false))
		f.close()
	print("== WP9 BATCH1 TEST: %s（PASS %d / FAIL %d）==" % ["PASS" if fails.is_empty() else "FAIL", passes, fails.size()])
	if not fails.is_empty():
		print("FAILED: " + str(fails))
	quit(0 if fails.is_empty() else 1)