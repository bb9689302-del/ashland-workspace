extends SceneTree
## WP1 输入映射层逐项实测（D2 全套键位）。全部事件走 Input.parse_input_event（与真实键鼠同一通路）。
## 运行：Godot --headless --path project/godot --script res://tests/wp1_input_test.gd

var passes: int = 0
var fails: Array[String] = []
var cmds: Array = []

func check(cond: bool, name: String) -> void:
	if cond:
		passes += 1
		print("  [PASS] " + name)
	else:
		fails.append(name)
		print("  [FAIL] " + name)

func _initialize() -> void:
	call_deferred("_run")

func wait_ms(ms: int) -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < ms:
		await physics_frame

## 注入坐标换算：view 坐标 → 窗口事件坐标（headless 下窗口为 64×64，final_transform 缩放 0.05）
func win(p: Vector2) -> Vector2:
	return root.get_final_transform() * p

func mouse_move(p: Vector2, shift: bool = false) -> void:
	var ev := InputEventMouseMotion.new()
	ev.position = win(p)
	ev.global_position = win(p)
	ev.shift_pressed = shift
	Input.parse_input_event(ev)
	Input.flush_buffered_events()

func mouse_click(p: Vector2, btn: int = MOUSE_BUTTON_LEFT, shift: bool = false) -> void:
	mouse_move(p, shift)
	var ev := InputEventMouseButton.new()
	ev.position = win(p)
	ev.global_position = win(p)
	ev.button_index = btn
	ev.pressed = true
	ev.shift_pressed = shift
	Input.parse_input_event(ev)
	Input.flush_buffered_events()
	# 不 await —— 检验同一调用栈内已生效（零延迟、同帧）
	var ev2 := InputEventMouseButton.new()
	ev2.position = win(p)
	ev2.global_position = win(p)
	ev2.button_index = btn
	ev2.pressed = false
	ev2.shift_pressed = shift
	Input.parse_input_event(ev2)
	Input.flush_buffered_events()

func key_tap(k: int) -> void:
	for pressed in [true, false]:
		var ev := InputEventKey.new()
		ev.physical_keycode = k
		ev.keycode = k
		ev.pressed = pressed
		Input.parse_input_event(ev)
		Input.flush_buffered_events()

func key_down(k: int, pressed: bool) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = k
	ev.keycode = k
	ev.pressed = pressed
	Input.parse_input_event(ev)
	Input.flush_buffered_events()

func _action_keys(action: String) -> Array:
	var out: Array = []
	for e in InputMap.action_get_events(action):
		if e is InputEventKey:
			out.append(e.physical_keycode)
	return out

func _run() -> void:
	print("== WP1 input mapping selftest ==")
	InputMapLayer.ensure_actions()
	var scene: PackedScene = load("res://scenes/main.tscn")
	var main := scene.instantiate()
	root.add_child(main)
	await process_frame
	await physics_frame
	var api: EntityAPI = main.get_node("EntityAPI")
	var world: GameWorld = main.get_node("World")
	var player: PlayerEntity = main.get_node("Entities/Player")
	var partner: PartnerEntity = main.get_node("Entities/Partner")
	var il: InputMapLayer = main.get_node("InputLayer")
	var outline: HoverOutline = main.get_node("HoverOutline")
	var hud: S0Hud = main.get_node("HUD")
	var wheel: CommandWheel = main.get_node("Wheel/WheelControl")
	il.command_executed.connect(func(c: Dictionary) -> void: cmds.append(c))
	var hotbar_events: Array = []
	il.hotbar_changed.connect(func(i: int, k: String) -> void: hotbar_events.append([i, k]))

	# ================= 0. InputMap 键位登记 =================
	print("-- 0. InputMap 键位登记")
	var expect_keys := {
		"move_up": KEY_W, "move_down": KEY_S, "move_left": KEY_A, "move_right": KEY_D,
		"lock_target": KEY_TAB, "pickup": KEY_SPACE, "wheel": KEY_Q, "point": KEY_F,
		"hotbar_1": KEY_1, "hotbar_2": KEY_2, "hotbar_3": KEY_3, "hotbar_4": KEY_4,
		"hotbar_5": KEY_5, "hotbar_6": KEY_6, "hotbar_7": KEY_7, "hotbar_8": KEY_8,
	}
	var keys_ok := true
	for action in expect_keys:
		var ks := _action_keys(action)
		if ks != [expect_keys[action]]:
			keys_ok = false
			print("    key mismatch %s: %s" % [action, str(ks)])
	check(keys_ok, "16 个键盘动作与键位表一一对应（WASD/Tab/Space/Q/F/1–8）")
	var mouse_ok := true
	for action in ["primary_execute", "force_attack", "cancel"]:
		if not InputMap.has_action(action):
			mouse_ok = false
	check(mouse_ok, "3 个鼠标动作已登记（左键执行 / Shift+左键强攻 / 右键取消）")
	var fa_ev: Array = InputMap.action_get_events("force_attack")
	check(fa_ev.size() == 1 and fa_ev[0] is InputEventMouseButton and fa_ev[0].shift_pressed and fa_ev[0].button_index == MOUSE_BUTTON_LEFT, "force_attack = 鼠标左键 + Shift")
	var c_ev: Array = InputMap.action_get_events("cancel")
	check(c_ev.size() == 1 and c_ev[0].button_index == MOUSE_BUTTON_RIGHT, "cancel = 鼠标右键")
	check(hud.get_hint_text().contains("Shift+左键 强攻") and hud.get_hint_text().contains("Tab 锁定") and hud.get_hint_text().contains("Q 轮盘") and hud.get_hint_text().contains("F 指向") and hud.get_hint_text().contains("1–8 快捷栏"), "HUD 键位提示条包含全部键位")

	# ================= 1. 悬停预选描边 + 动作图标 =================
	print("-- 1. 悬停预选")
	mouse_move(Vector2(641, 205))   # 空地面（远离所有实体）
	await process_frame
	check(il.get_hovered_id() == "" and outline.hovered == null, "空地面：无预选")
	mouse_move(Vector2(300, 220))   # tree_01
	await process_frame
	check(il.get_hovered_id() == "tree_01", "悬停 tree_01 → hovered_id=tree_01")
	check(outline.hovered != null and outline.hovered.id == "tree_01" and outline.action_text == "采集", "描边目标=tree_01，动作图标=采集")
	mouse_move(Vector2(1060, 400))  # threat_01
	await process_frame
	check(il.get_hovered_id() == "threat_01" and outline.action_text == "攻击", "悬停 threat_01 → 动作图标=攻击")
	mouse_move(Vector2(664, 412))   # item_wood_01
	await process_frame
	check(il.get_hovered_id() == "item_wood_01" and outline.action_text == "拾取", "悬停 item_wood_01 → 动作图标=拾取")
	mouse_move(Vector2(300, 220), true)  # tree_01 + Shift
	await process_frame
	check(il.get_hovered_id() == "tree_01" and outline.action_text == "强攻", "悬停 tree_01 + Shift → 动作图标=强攻")
	mouse_move(Vector2(300, 220), false)
	await process_frame

	# ================= 2. 左键立即执行（零延迟） =================
	print("-- 2. 左键立即执行 / 零延迟")
	var tree1: WorldObject = api.get_entity("tree_01") as WorldObject
	check(tree1 != null and tree1.remaining == 3, "tree_01 初始 remaining=3")
	cmds.clear()
	var f_before := Engine.get_process_frames()
	mouse_click(Vector2(300, 220))
	var verb_now := player.get_action_verb()
	var tgt_now := player.get_action_target()
	var cmd_frame: int = int(il.get_last_command().get("frame", -1))
	check(verb_now == "interact" and tgt_now == "tree_01", "左键点击 tree_01 返回前 action_slot=interact/tree_01（同步执行）")
	check(tree1.remaining == 2, "左键点击后 same-call remaining 3→2")
	check(cmd_frame == f_before, "命令帧 == 输入帧（%d == %d），零帧延迟" % [cmd_frame, f_before])
	check(cmds.size() == 1 and cmds[0]["kind"] == "interact", "单次点击只执行 1 条命令（无重复触发）")
	check(hud.get_feedback_text().contains("采集 %s（tree_01）" % ResourceNames.entity_label("tree_01", "tree")) and hud.get_feedback_text().contains("剩 2 次"), "HUD 反馈：%s" % hud.get_feedback_text())
	await process_frame

	# 连点两次（间隔 1 帧）→ 两次都执行，无 0.2 s 防抖
	cmds.clear()
	mouse_click(Vector2(300, 220))
	mouse_click(Vector2(300, 220))
	check(tree1.remaining == 0 and not api.has_entity("tree_01"), "同帧连点两次：3→2→1→0 已耗尽并被移除（无防抖吞点击）")
	check(cmds.size() == 2, "连点两次执行 2 条命令（实际 %d）" % cmds.size())
	check(not api.has_entity("tree_01") and il.get_hovered_id() == "", "目标耗尽后 hover 自动清空")
	await process_frame

	# 点地移动 + 右键取消
	player.pos = GameWorld.SPAWN_PLAYER
	await wait_ms(60)
	mouse_click(Vector2(660, 250))
	check(player.has_move_target() and player.get_action_verb() == "move_to", "左键点空地面 → player move_to (660,250)")
	var p_before := player.pos
	await wait_ms(350)
	check(player.pos.y < p_before.y - 30.0, "点地后玩家向目标移动（y %.1f→%.1f）" % [p_before.y, player.pos.y])
	mouse_click(Vector2(660, 250), MOUSE_BUTTON_RIGHT)
	check(not player.has_move_target() and player.get_action_verb() == "", "右键取消点地移动与 action_slot")
	var p_stop := player.pos
	await wait_ms(250)
	check(player.pos.distance_to(p_stop) < 0.5, "取消后玩家停住（Δ=%.2f px）" % player.pos.distance_to(p_stop))

	# ================= 3. Shift+左键强制攻击 =================
	print("-- 3. Shift+左键强制攻击")
	var grass1: WorldObject = api.get_entity("grass_01") as WorldObject
	mouse_move(Vector2(520, 300), true)
	await process_frame
	cmds.clear()
	mouse_click(Vector2(520, 300), MOUSE_BUTTON_LEFT, true)
	check(player.get_action_verb() == "attack" and player.get_action_target() == "grass_01", "Shift+左键 %s(grass_01) → attack（不是 interact）" % ResourceNames.entity_label("grass_01", "grass"))
	check(il.get_last_command().get("forced", false) == true, "命令标记 forced=true")
	check(grass1.remaining == 1, "%s remaining 2→1（强攻扣耐久）" % ResourceNames.entity_label("grass_01", "grass"))
	check(hud.get_feedback_text().contains("强攻 %s（grass_01）" % ResourceNames.entity_label("grass_01", "grass")), "HUD 反馈：%s" % hud.get_feedback_text())
	await process_frame
	mouse_click(Vector2(520, 300), MOUSE_BUTTON_LEFT, true)
	check(not api.has_entity("grass_01"), "再次 Shift+左键：%s 被摧毁并移除" % ResourceNames.entity_label("grass_01", "grass"))
	await process_frame
	# 对照：普通左键同一类资源走 interact
	var rock1: WorldObject = api.get_entity("rock_01") as WorldObject
	mouse_click(Vector2(200, 470))
	check(player.get_action_verb() == "interact" and rock1.remaining == 2, "对照：普通左键 rock_01 → interact（3→2）")
	await process_frame

	# ================= 4. 左键点击物品拾取（2 米内） =================
	print("-- 4. 点击物品拾取")
	player.pos = GameWorld.SPAWN_PLAYER
	await wait_ms(50)
	var wood_b := int(world.bag["wood"])   # WP9 批 1 · F-01：前序 tree_01 采集已产出入包
	mouse_click(Vector2(664, 412))
	check(int(world.bag["wood"]) == wood_b + 1 and not api.has_entity("item_wood_01"), "左键点 0.85m 外%s → 拾取（bag.wood %d→%d）" % [ResourceNames.display("wood"), wood_b, int(world.bag["wood"])])
	check(player.get_action_verb() == "pickup", "player action_slot=pickup")
	await process_frame

	# ================= 5. 空格拾取 2 米内（边界） =================
	print("-- 5. 空格拾取 2 米内")
	var stone1: WorldObject = api.get_entity("item_stone_01") as WorldObject
	var stone_b := int(world.bag["stone"])   # WP9 批 1 · F-01：前序 rock_01 采集已产出入包
	player.pos = Vector2(1000, 600)
	stone1.pos = Vector2(2000, 2000)  # 先放到极远
	await wait_ms(50)
	key_tap(KEY_SPACE)
	check(il.get_last_command().get("kind", "") == "pickup_space" and il.get_last_command().get("ok", true) == false, "2 米内无物品：空格 → 拒绝（ok=false）")
	check(hud.get_feedback_text().contains("2 米内没有可拾取的物品"), "HUD 反馈：%s" % hud.get_feedback_text())
	stone1.pos = player.pos + Vector2(70, 0)  # 2.19 m
	await wait_ms(30)
	key_tap(KEY_SPACE)
	check(int(world.bag["stone"]) == stone_b and api.has_entity("item_stone_01"), "2.19 m 外%s：空格不拾取（仍在场景）" % ResourceNames.display("stone"))
	stone1.pos = player.pos + Vector2(64, 0)  # 恰好 2.00 m
	await wait_ms(30)
	key_tap(KEY_SPACE)
	check(int(world.bag["stone"]) == stone_b + 1 and not api.has_entity("item_stone_01"), "恰好 2.00 m（64 px）：空格拾取成功（bag.stone %d→%d）" % [stone_b, int(world.bag["stone"])])
	check(il.get_last_command().get("ok", false) == true and il.get_last_command().get("target", "") == "item_stone_01", "last_command=pickup/item_stone_01")
	await process_frame

	# ================= 6. Tab 锁定 =================
	print("-- 6. Tab 锁定")
	player.pos = Vector2(640, 460)
	await wait_ms(60)
	mouse_move(Vector2(200, 470))  # rock_01（剩余 2）
	await process_frame
	key_tap(KEY_TAB)
	check(il.get_locked_id() == "rock_01", "悬停 rock_01 + Tab → locked=rock_01")
	check(outline.locked != null and outline.locked.id == "rock_01", "描边层显示锁定环 rock_01")
	check(hud.get_lock_text() == "锁定：焦壳岩" and not hud.get_lock_text().contains("rock_01"), "HUD 锁定显示（S1-A #8 名词表显示名，不裸内部 id）：「%s」" % hud.get_lock_text())
	var t3: WorldObject = api.get_entity("tree_03") as WorldObject
	mouse_click(Vector2(980, 250))  # 点另一个目标 tree_03，应仍作用于锁定目标 rock_01
	check(il.get_last_command().get("target", "") == "rock_01" and rock1.remaining == 1, "锁定后点 tree_03 → 实际作用于 rock_01（remaining 2→1）")
	check(t3.remaining == 3, "被绕过的 tree_03 未受影响（仍 3）")
	check(il.get_last_command().get("via", "") == "lock", "命令来源 via=lock")
	await process_frame
	mouse_click(Vector2(980, 250), MOUSE_BUTTON_RIGHT)
	check(il.get_locked_id() == "" and hud.get_lock_text() == "锁定：—", "右键 → 解除锁定")
	mouse_click(Vector2(980, 250), MOUSE_BUTTON_RIGHT)  # 再右键（无锁定）→ 取消当前指令
	check(il.get_last_command().get("kind", "") == "cancel", "再按右键 → cancel（取消当前指令）")
	await process_frame
	mouse_move(Vector2(641, 150))
	await process_frame
	key_tap(KEY_TAB)
	check(il.get_locked_id() == "" and il.get_last_command().get("ok", true) == false, "空处 Tab → 无可锁定目标（ok=false）")
	check(hud.get_feedback_text().contains("没有可锁定的目标"), "HUD 反馈：%s" % hud.get_feedback_text())
	# Tab 再按一次解除锁定
	mouse_move(Vector2(200, 470))
	await process_frame
	key_tap(KEY_TAB)
	check(il.get_locked_id() == "rock_01", "再次 Tab → 锁定 rock_01")
	key_tap(KEY_TAB)
	check(il.get_locked_id() == "", "Tab 再按 → 解除锁定")
	await process_frame

	# ================= 7. Q 轮盘 =================
	print("-- 7. Q 轮盘（直连宏，0 Token）")
	key_tap(KEY_Q)
	check(il.is_wheel_open() and wheel.is_open and wheel.visible, "Q → 轮盘打开")
	check(wheel.option_count() == 5, "轮盘 5 个选项（S1-D 4→5：跟随/待命/回营/守夜/停止）")
	mouse_move(Vector2(770, 368))  # 右扇区 = 待命
	await process_frame
	check(wheel.hover_index == 1, "鼠标移到右扇区 → hover=待命(1)")
	cmds.clear()
	mouse_click(Vector2(770, 368))
	check(not il.is_wheel_open() and not wheel.is_open, "左键点选后轮盘关闭")
	check(partner.get_macro() == "M_HOLD", "选「待命」→ 搭子 M_HOLD")
	check(il.get_last_command().get("macro", "") == "M_HOLD" and cmds.size() == 1, "命令：wheel/macro=M_HOLD（1 条直连命令）")
	await process_frame
	check(hud.get_partner_text().contains("待命") and not hud.get_partner_text().contains("(M_"), "HUD 搭子状态（S1-A #8 去内部宏 id）：「%s」" % hud.get_partner_text())
	# 右键取消
	key_tap(KEY_Q)
	check(il.is_wheel_open(), "Q 再开轮盘")
	mouse_click(Vector2(640, 238), MOUSE_BUTTON_RIGHT)
	check(not il.is_wheel_open() and partner.get_macro() == "M_HOLD", "右键取消轮盘，搭子宏不变（M_HOLD）")
	await process_frame
	# 回营
	key_tap(KEY_Q)
	mouse_move(Vector2(640, 498))
	await process_frame
	check(wheel.hover_index == 2, "鼠标移到下扇区 → hover=回营(2)")
	mouse_click(Vector2(640, 498))
	check(partner.get_macro() == "M_RETURN", "选「回营」→ 搭子 M_RETURN")
	var d_home0 := partner.pos.distance_to(GameWorld.HOME_POINT)
	await wait_ms(500)
	var d_home1 := partner.pos.distance_to(GameWorld.HOME_POINT)
	check(d_home1 < d_home0 - 30.0, "回营：搭子向营地移动（%.1f → %.1f px）" % [d_home0, d_home1])
	await process_frame
	# 跟随
	key_tap(KEY_Q)
	mouse_move(Vector2(640, 238))
	await process_frame
	check(wheel.hover_index == 0, "鼠标移到上扇区 → hover=跟随(0)")
	mouse_click(Vector2(640, 238))
	check(partner.get_macro() == "M_FOLLOW", "选「跟随」→ 搭子 M_FOLLOW")
	await process_frame
	# 停止
	key_tap(KEY_Q)
	mouse_move(Vector2(510, 368))
	await process_frame
	check(wheel.hover_index == 4, "鼠标移到左上/左扇区 → hover=停止(4)")
	mouse_click(Vector2(510, 368))
	check(partner.get_macro() == "M_HOLD" and il.get_last_command().get("target", "") == "stop", "选「停止」→ M_HOLD（target=stop）")
	var pp0 := partner.pos
	await wait_ms(300)
	check(partner.pos.distance_to(pp0) < 0.5, "停止后搭子原地不动（Δ=%.2f px）" % partner.pos.distance_to(pp0))
	# Q 关闭 + 点空处关闭
	key_tap(KEY_Q)
	key_tap(KEY_Q)
	check(not il.is_wheel_open(), "Q 再按 → 关闭轮盘")
	key_tap(KEY_Q)
	mouse_click(Vector2(640, 660))
	check(not il.is_wheel_open(), "轮盘开时点空处 → 关闭")
	await process_frame

	# ================= 8. F 指向 =================
	print("-- 8. F 指向")
	player.pos = Vector2(640, 400)
	await wait_ms(60)
	mouse_move(Vector2(1060, 400))  # threat_01
	await process_frame
	# WP7 同步：F→threat 改走 ai_ops.macro_execute("M_ATTACK", src=rule) → MacroRunner 直连宏（SK-03 8 m 追击上限生效）。
	# 先让搭子站到 threat_01 5 m 内（160 px < 8 m）再指向，四条断言本身一字未改；测完复原位置，后续 tree_02 用例几何不变。
	var p_bak := partner.pos
	partner.pos = Vector2(900, 400)
	await process_frame
	key_tap(KEY_F)
	check(partner.get_macro() == "M_ATTACK" and partner.get_action_target() == "threat_01", "F 指向 threat_01 → 搭子 M_ATTACK，target=threat_01")
	check(il.get_last_command().get("kind", "") == "point" and il.get_last_command().get("target", "") == "threat_01", "last_command=point/threat_01")
	check(outline._pointer_until_ms > Time.get_ticks_msec(), "描边层指针标记激活")
	await process_frame
	check(hud.get_partner_text().contains("迎战") and not hud.get_partner_text().contains("(M_"), "HUD 搭子（S1-A #8 去内部宏 id）：「%s」" % hud.get_partner_text())
	await wait_ms(350)
	check(partner.action_slot.get("target", "") == "threat_01" or partner.is_moving, "指向怪后搭子开始移动/保持目标")
	await process_frame
	partner.pos = p_bak
	await process_frame
	mouse_move(Vector2(430, 560))  # tree_02
	await process_frame
	key_tap(KEY_F)
	check(partner.get_macro() == "M_GATHER" and partner.get_action_target() == "tree_02", "F 指向 tree_02 → 搭子 M_GATHER，target=tree_02")
	var d_tree0 := partner.pos.distance_to(Vector2(430, 560))
	await wait_ms(1700)
	var d_tree1 := partner.pos.distance_to(Vector2(430, 560))
	check(d_tree1 < d_tree0 - 80.0 and d_tree1 <= 1.4 * EntityAPI.PX_PER_M + 6.0, "指向%s：搭子走到 1.4m 内（%.1f → %.1f px = %.2f m）" % [ResourceNames.display("tree"), d_tree0, d_tree1, d_tree1 / 32.0])
	await process_frame
	mouse_move(Vector2(700, 250))  # 空地面
	await process_frame
	key_tap(KEY_F)
	check(il.get_last_command().get("kind", "") == "point" and il.get_last_command().get("target", "") == "", "F 指向地面 → point target=''")
	check(partner.get_action_verb() == "move_to", "指向地面 → 搭子动作 move_to")
	var d_g0 := partner.pos.distance_to(Vector2(700, 250))
	await wait_ms(450)
	var d_g1 := partner.pos.distance_to(Vector2(700, 250))
	check(d_g1 < d_g0 - 40.0, "指向地面后搭子走向该点（%.1f → %.1f px）" % [d_g0, d_g1])
	await process_frame

	# ================= 9. 1–8 快捷栏 =================
	print("-- 9. 1–8 快捷栏")
	var hot_keys := [KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7, KEY_8]
	var hot_ok := true
	for i in hot_keys.size():
		key_tap(hot_keys[i])
		if il.get_selected_hotbar() != i or hud.get_selected_hotbar() != i or int(il.get_last_command().get("slot", -1)) != i + 1:
			hot_ok = false
			print("    slot mismatch %d: sel=%d hud=%d cmd=%s" % [i, il.get_selected_hotbar(), hud.get_selected_hotbar(), str(il.get_last_command())])
	check(hot_ok, "数字键 1–8 逐个选中对应快捷栏格（selected 0..7，HUD 同步）")
	check(hotbar_events.size() == 8 and hotbar_events[3][1] == "wood" and hotbar_events[0][1] == "torch", "hotbar_changed 信号 8 次，格子映射 1=%s … 4=%s … 8=%s" % [ResourceNames.display("torch"), ResourceNames.display("wood"), ResourceNames.display("empty")])
	check(hud.hotbar_label("wood") == ResourceNames.display("wood") and hud.hotbar_label("empty") == ResourceNames.display("empty"), "快捷栏标签：%s / %s（取自 resource_names.json）" % [ResourceNames.display("wood"), ResourceNames.display("empty")])
	key_tap(KEY_4)
	await wait_ms(350)
	check(hud.get_feedback_text().contains("快捷栏 4：%s" % ResourceNames.display("wood")), "HUD 反馈：%s" % hud.get_feedback_text())
	await process_frame

	# ================= 10. 战斗：左键点怪攻击 / Shift+左键强攻 =================
	print("-- 10. 左键点怪 / Shift+左键强攻")
	player.pos = Vector2(900, 400)
	partner.set_macro("M_HOLD")
	await wait_ms(60)
	var th: WorldObject = api.get_entity("threat_01") as WorldObject
	mouse_click(Vector2(1060, 400), MOUSE_BUTTON_LEFT, true)
	check(player.get_action_verb() == "attack" and th.hp == 30.0 and ap(api, "threat_01"), "Shift+左键 %s → 强攻 HP 60→30" % ResourceNames.entity_label("threat_01", "threat"))
	check(hud.get_feedback_text().contains("HP 60→30"), "HUD 反馈：%s" % hud.get_feedback_text())
	await process_frame
	mouse_click(Vector2(1060, 400))
	check(not api.has_entity("threat_01") and hud.get_feedback_text().contains("击杀"), "左键 %s → 击杀并移除：%s" % [ResourceNames.entity_label("threat_01", "threat"), hud.get_feedback_text()])
	await process_frame
	# 右键清掉玩家 action_slot
	mouse_click(Vector2(1060, 400), MOUSE_BUTTON_RIGHT)
	check(player.get_action_verb() == "", "右键取消玩家当前动作 action_slot=''")
	await process_frame

	# ================= 11. WASD（WP1 复核） =================
	print("-- 11. WASD 复核")
	player.pos = Vector2(640, 400)
	await wait_ms(40)
	var x0 := player.pos.x
	key_down(KEY_D, true)
	await wait_ms(250)
	key_down(KEY_D, false)
	await wait_ms(40)
	check(player.pos.x > x0 + 18.0 and player.pos.x < x0 + 40.0, "D 键：x %.1f → %.1f（110 px/s：250 ms≈27.5 px）" % [x0, player.pos.x])
	var y0 := player.pos.y
	key_down(KEY_W, true)
	await wait_ms(250)
	key_down(KEY_W, false)
	await wait_ms(40)
	check(player.pos.y < y0 - 18.0 and player.pos.y > y0 - 40.0, "W 键：y %.1f → %.1f（110 px/s：250 ms≈27.5 px）" % [y0, player.pos.y])
	key_down(KEY_A, true)
	await wait_ms(250)
	key_down(KEY_A, false)
	await wait_ms(40)
	check(player.pos.x < x0 + 30.0, "A 键：x 回退 → %.1f（< x0+30 即已后退 ≥ 帧加速余量）" % player.pos.x)
	var y1 := player.pos.y
	key_down(KEY_S, true)
	await wait_ms(250)
	key_down(KEY_S, false)
	await wait_ms(40)
	check(player.pos.y > y1 + 18.0 and player.pos.y < y1 + 40.0, "S 键：y %.1f → %.1f（110 px/s：250 ms≈27.5 px）" % [y1, player.pos.y])

	# ================= 12. 无防抖 / 无 Timer 节点 =================
	print("-- 12. 零防抖结构检查")
	var timers := main.find_children("*", "Timer", true, false)
	check(timers.is_empty(), "场景树内无 Timer 节点（点击执行不经过计时器）")
	var src := FileAccess.get_file_as_string("res://systems/input_map.gd")
	check(not src.contains("create_timer") and not src.contains("debounce") and not src.contains("Timer.new"), "input_map.gd 无 create_timer / Timer / debounce 字样")

	print("== WP1 INPUT TEST: %s（PASS %d / FAIL %d）==" % ["PASS" if fails.is_empty() else "FAIL", passes, fails.size()])
	if not fails.is_empty():
		print("FAILED: " + ", ".join(fails))
	quit(0 if fails.is_empty() else 1)

func ap(api: EntityAPI, id: String) -> bool:
	return api.has_entity(id)