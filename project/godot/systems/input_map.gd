class_name InputMapLayer
extends Node
## D2 输入映射层（WP1）
## 键位：WASD 移动；鼠标悬停预选（描边 + 动作图标）；左键立即执行；Shift+左键强制攻击；
##       右键取消；Tab 锁定；空格拾取 2 米内；Q 轮盘；F 指向；G 吹哨召回（WP7，GLM《S0 操作规范 v1》）；1–8 快捷栏。
##       键盘 B = 背包（S0-04，界面开关，不属 D2 新键）；左键三级优先级（WP9 批 1 · F-03，GLM 二回写死）：
##       ① 点世界实体（资源/腐犬/掉落物）→ 永远世界动作（快捷栏选中不拦截）；② 点空地 → 选中可放置物=放置 / 选中可食用物=食用(1.5s) / 其余=点地移动；
##       ③ 右键 = 取消选中 / 清空动作槽（选中状态下先取消选择、不关背包）；WASD 走位不受选中影响。
## 硬口径：点击零延迟 —— 在收到鼠标事件的同一帧、同一调用栈内同步执行，不使用 Timer / 防抖。
## WP7 非文字指令三通路（Q 轮盘 / F 指向 / G 吹哨）统一走 ai_ops → MacroRunner.execute_direct 直连宏（0 Token、不过网关、src=rule）。

signal hover_changed(entity_id: String)
signal command_executed(cmd: Dictionary)
signal feedback(text: String)
signal lock_changed(target_id: String)
signal hotbar_changed(index: int, item_key: String)

const HOVER_TOLERANCE := 12.0

## S0 数据分离（2026-12-23）：拾取/拆除半径读表 ← s0_resource_nodes.json::pickup_radius_m（2.0 m；原 const PICKUP_RANGE_M 作废）
func pickup_range_m() -> float:
	return GameTables.get_shared().pickup_radius_m()
# WP6.5：攻击/强攻伤害不再硬编码 —— 与搭子同源读 s0_threat.json::threat.partner_attack_damage（_attack_damage() / _force_attack_damage()）

func _attack_damage() -> float:
	return GameTables.get_shared().partner_attack_damage()

func _force_attack_damage() -> float:
	return GameTables.get_shared().partner_attack_damage()

## 键盘动作 → 物理键位（InputMap 动作名与 D2 键位表一一对应）
const KEY_BINDINGS := {
	"move_up": KEY_W,
	"move_down": KEY_S,
	"move_left": KEY_A,
	"move_right": KEY_D,
	"lock_target": KEY_TAB,
	"pickup": KEY_SPACE,
	"wheel": KEY_Q,
	"point": KEY_F,
	"whistle": KEY_G,
	"hotbar_1": KEY_1,
	"hotbar_2": KEY_2,
	"hotbar_3": KEY_3,
	"hotbar_4": KEY_4,
	"hotbar_5": KEY_5,
	"hotbar_6": KEY_6,
	"hotbar_7": KEY_7,
	"hotbar_8": KEY_8,
}

## 鼠标动作（同时在 InputMap 登记；执行在 _unhandled_input 同步完成以保证零延迟）
const MOUSE_BINDINGS := [
	{"action": "primary_execute", "button": MOUSE_BUTTON_LEFT, "shift": false},
	{"action": "force_attack", "button": MOUSE_BUTTON_LEFT, "shift": true},
	{"action": "cancel", "button": MOUSE_BUTTON_RIGHT, "shift": false},
]

## 1–8 快捷栏
const HOTBAR := ["torch", "campfire", "berry", "wood", "grass", "stone", "flint", "empty"]

var api: EntityAPI = null
var world: GameWorld = null
var player: PlayerEntity = null
var partner: PartnerEntity = null
var wheel: CommandWheel = null
var hud: S0Hud = null
var outline: HoverOutline = null
## WP7：ai_ops 通道（Q 轮盘 / F 指向 / G 吹哨 → macro_execute / op_execute / whistle_recall，src=rule）；未接线时回退到 partner 旧入口
var ai_ops: AiOpsChannel = null

var cursor_pos: Vector2 = Vector2(640.0, 360.0)
var cursor_screen: Vector2 = Vector2(640.0, 360.0)  # 屏幕/视口坐标（轮盘等固定屏幕 UI 的 pick 用；MAP1d 修复）
var hovered_id: String = ""
var locked_id: String = ""
var selected_hotbar: int = -1
var wheel_open: bool = false
var last_command: Dictionary = {}
## WP2：framework_log 写入器（可为空：WP0/WP1 独立自测时不接日志）
var telemetry: FrameworkLogWriter = null
## WP9 批 1 · S0-04 B 界面（背包/制作）与 F-03 吃闭环
var bag_ui: BagUI = null
## WP9 批 2：死亡管理（死亡态禁操作）/ 合成模型（B 界面配方按钮 → CraftingModel.start）
var death: DeathManager = null
## S1-A #8：Esc 菜单（main.gd 注入；Esc 开关，菜单打开时世界键鼠挂起）
var esc_menu: EscMenu = null
## T-089：搭子预设界面（打开时拦截世界键鼠；Esc 直关由本层调用 close()）
var preset_ui: PresetUi = null
var crafting: CraftingModel = null
## D13a：最小聊天输入窗（Enter 开关 / 输入态游戏键全部挂起 / 世界不暂停）
var chat_ui: ChatInputUi = null
## S1-D（main.gd 注入）：建筑放置/拆除/储物箱快转（s1_base）、守夜（watch）、事件总线 v1（bus_v1）、mood 防乱切（mood_fx）
var s1_base = null
var watch = null
var raid = null
var bus_v1 = null
var mood_fx = null
var event_v0 = null   # S1-D 收口：E 交互判昼夜（main 注入；null 时按白天处理）
## 建造模式：V 开/关；建造模式内 1–9 选建筑种类（同键位表，不加新动作名）；左键空地=放置（红绿校验，连续连摆）；右键退出
var build_mode: bool = false
var build_kind: String = "workbench"
const BUILD_KINDS: Array = ["workbench", "campfire", "chest", "bed", "wall_wood", "door_wood", "stone_wall", "cheval_de_frise", "purifier"]
## T-086 滚轮缩放：主相机（main.gd 注入）；档位读 s0_map.json::profiles.<active>.camera_zoom_range（0.6–2.0，×1.15）
var map_camera: Camera2D = null
## 最近一次 F 指向的地面点（守夜指派「玩家当前指向点」用；Vector2.INF = 未指向）
var last_point_ground: Vector2 = Vector2.INF
## 世界实体拾取范围（F-03 ①：这些 kind 被左键点到 = 世界动作；营火 / 墓碑为批 2 新增；S1-D 增 building / raid_threat）
const PICK_KINDS := ["resource", "threat", "item", "campfire", "loot_drop", "building", "raid_threat"]
var eating: bool = false
var eat_item: String = ""
var eat_elapsed_ms: float = 0.0
var eat_sec: float = GameTables.get_shared().eat_seconds("berry")   # 占位读表（真正进食时 _start_eat 按所吃物品再取表）
var eat_count: int = 0
var eat_log: Array = []

static func ensure_actions() -> void:
	for action in KEY_BINDINGS:
		if not InputMap.has_action(action):
			InputMap.add_action(action, 0.2)
		var ev := InputEventKey.new()
		ev.physical_keycode = KEY_BINDINGS[action]
		var dup := false
		for existing in InputMap.action_get_events(action):
			if existing is InputEventKey and existing.physical_keycode == ev.physical_keycode:
				dup = true
				break
		if not dup:
			InputMap.action_add_event(action, ev)
	for mb in MOUSE_BINDINGS:
		var action: String = mb["action"]
		if not InputMap.has_action(action):
			InputMap.add_action(action, 0.2)
		var mev := InputEventMouseButton.new()
		mev.button_index = mb["button"]
		mev.shift_pressed = mb["shift"]
		var dup2 := false
		for existing in InputMap.action_get_events(action):
			if existing is InputEventMouseButton and existing.button_index == mev.button_index and existing.shift_pressed == mev.shift_pressed:
				dup2 = true
				break
		if not dup2:
			InputMap.action_add_event(action, mev)

func setup(p_api: EntityAPI, p_world: GameWorld, p_player: PlayerEntity, p_partner: PartnerEntity, p_wheel: CommandWheel, p_hud: S0Hud, p_outline: HoverOutline) -> void:
	api = p_api
	world = p_world
	player = p_player
	partner = p_partner
	wheel = p_wheel
	hud = p_hud
	outline = p_outline
	if outline != null:
		outline.partner_ref = partner

func _unhandled_input(event: InputEvent) -> void:
	if api == null:
		return
	# D13a：聊天输入条打开时游戏键鼠全部挂起（同 B 背包界面规则；文本输入由 LineEdit 的 GUI 通道收）；世界不暂停
	if chat_ui != null and chat_ui.is_open():
		return
	# D13a：Enter = 聊天（LAW-1401 §1 已定键位；关闭态按 Enter 开底部输入条；死亡态 ChatInputUi.open 拒开）
	if chat_ui != null and chat_ui.try_toggle(event):
		get_viewport().set_input_as_handled()
		return
	# S1-A #8：Esc 菜单打开时拦截世界键鼠；Esc 再按一次关菜单
	if esc_menu != null and esc_menu.is_open():
		if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
			esc_menu.close()
			hud.set_feedback("▶ 关闭菜单（Esc）")
		return
	# T-089：搭子预设打开时拦截世界键鼠（同 Esc 菜单规则；LineEdit 文本走 GUI 通道）；Esc 直关（未确认选择不落盘，默认档已生效）
	if preset_ui != null and preset_ui.is_open():
		if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
			preset_ui.close()
			hud.set_feedback("▶ 关闭搭子预设（当前选择未确认不生效；Esc 菜单设置页可再换）")
		return
	# S0-03 死亡态禁操作：hp=0 立即死亡后，世界键鼠/快捷键/点击全部不响应（死亡面板按钮走 GUI 自己的通道）
	if death != null and death.is_dead():
		return
	if event is InputEventMouseMotion:
		_update_cursor(event.position, event.shift_pressed)
	elif event is InputEventMouseButton:
		_update_cursor(event.position, event.shift_pressed)
		if event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			_wheel_zoom(1)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			_wheel_zoom(-1)
		elif event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			_on_primary(event.shift_pressed)
		elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			_on_cancel()
	elif event is InputEventKey and event.pressed and not event.echo:
		_on_key(event)

# ---------------------------------------------------------------- T-086 滚轮缩放

## 滚轮缩放：dir=+1 放大 / -1 缩小；zoom∈camera_zoom_range（0.6–2.0），每档 ×step_mult；
## 相机位置 clamp 由 main._update_map_camera 每帧按新 zoom 重算（四边不露黑）。
## 不与 Q 轮盘（键盘开）、F9 调校冲突；聊天/菜单/死亡态在 _unhandled_input 前置拦截处已挂起。
func _wheel_zoom(dir: int) -> void:
	if map_camera == null or not is_instance_valid(map_camera):
		return
	var rng := GameTables.get_shared().map_camera_zoom_range()
	var z := clampf(map_camera.zoom.x * (float(rng["step_mult"]) if dir > 0 else 1.0 / float(rng["step_mult"])), float(rng["min"]), float(rng["max"]))
	map_camera.zoom = Vector2(z, z)
	hud.set_feedback("▶ 缩放 %.2f×（滚轮 %.1f–%.1f）" % [z, float(rng["min"]), float(rng["max"])])

# ---------------------------------------------------------------- 悬停预选

func _update_cursor(p: Vector2, shift_held: bool = false) -> void:
	# MAP1b：唯一入口——p 是屏幕/视口坐标，先经 api.screen_to_world 转世界坐标（fixture 无相机 → 恒等）
	cursor_pos = api.screen_to_world(p) if api != null else p
	cursor_screen = p
	if wheel_open:
		# 轮盘是固定屏幕 UI（CanvasLayer），hover/pick 用屏幕坐标
		if wheel != null:
			wheel.set_hover(p)
		return
	var found: Entity = api.pick_at(cursor_pos, HOVER_TOLERANCE, PICK_KINDS)
	var new_id := found.id if found != null else ""
	if new_id != hovered_id:
		hovered_id = new_id
		hover_changed.emit(hovered_id)
	_refresh_outline(shift_held)

func _refresh_outline(shift_held: bool = false) -> void:
	if outline == null or api == null:
		return
	var he: Entity = api.get_entity(hovered_id) if hovered_id != "" else null
	var le: Entity = api.get_entity(locked_id) if locked_id != "" else null
	outline.set_state(he, le, cursor_pos, shift_held)

# ---------------------------------------------------------------- 左键立即执行

func _on_primary(shift_pressed: bool) -> void:
	var tick := Engine.get_process_frames()
	if wheel_open:
		var opt: Dictionary = wheel.pick_at(cursor_screen)  # 轮盘=固定屏幕 UI → 用屏幕坐标 pick（map_v1 下 cursor_pos 是世界坐标）
		if not opt.is_empty():
			_choose_wheel(opt, tick)
		else:
			_close_wheel()
			_emit_cmd({"kind": "wheel", "verb": "wheel_close", "target": "", "frame": tick, "ok": true, "text": "点空处关闭轮盘"})
		return
	# 背包界面打开时：世界点击不执行（界面槽位/整理按钮由 Control 自己接；右键/Esc 关闭）
	if bag_ui != null and bag_ui.is_open():
		return
	# S1-D 建造模式：左键 = 在光标处放置当前建筑（红绿校验；可连续连摆），不触发世界实体动作
	if build_mode and s1_base != null:
		_try_place_building(tick)
		return
	var force: bool = shift_pressed or Input.is_key_pressed(KEY_SHIFT)
	# ① 左键点世界实体（锁定目标 / 悬停目标）→ 永远执行世界动作，快捷栏选中不拦截
	if locked_id != "":
		var le: Entity = api.get_entity(locked_id)
		if le != null and is_instance_valid(le):
			_execute_on(le, force, tick, "lock")
			return
		locked_id = ""
		lock_changed.emit("")
		hud.set_lock("")
	var e: Entity = api.get_entity(hovered_id) if hovered_id != "" else null
	if e == null:
		e = api.pick_at(cursor_pos, HOVER_TOLERANCE, PICK_KINDS)
	if e != null:
		_execute_on(e, force, tick, "hover")
	else:
		# ② 左键点空地：选中可放置物（营火）→ 放置；选中可食用物（孢果）→ 食用；其余/未选中 → 点地移动
		_ground_action(tick)

## 左键点空地：按快捷栏选中物分发（F-03 三级优先级 ②）
##  - 选可燃火（营火 ×≥1）→ 放置（S0-08 合法性：距营地 ≤ 8 m 且与实体无重叠 → 绿/红；位置 = 点击点，无网格吸附；放即点燃）
##  - 选可食用物（孢果 ×≥1）→ 食用 1.5 s
##  - 选火把 → 选中即持握（不拦截点地）；未选中 / 选中非可用物（含背包为 0）→ 点地移动
func _ground_action(tick: int) -> void:
	var sel_key := ""
	if selected_hotbar >= 0 and selected_hotbar < HOTBAR.size():
		sel_key = HOTBAR[selected_hotbar]
	var tbl := GameTables.get_shared()
	if sel_key != "" and sel_key != "empty" and int(world.bag.get(sel_key, 0)) >= 1:
		var tp := tbl.item_type(sel_key)
		if tp == "consumable":
			_start_eat(sel_key, tick)
			return
		if sel_key == "campfire":
			_try_place_campfire(tick)
			return
	_ground_click(tick)

## S0-08 放置营火：世界层 place_campfire 做合法性判定 + 扣 bag campfire×1 + 放置即点燃
func _try_place_campfire(tick: int) -> void:
	var p := api.clamp_to_walkable(cursor_pos)
	var res: Dictionary = world.place_campfire(p, "player")
	var ok := bool(res.get("ok", false))
	var txt := String(res.get("text", ""))
	last_command = {"kind": "place", "verb": "place" if ok else "", "target": String(res.get("id", "campfire")), "via": "ground", "item": "campfire", "point": p, "frame": tick, "ok": ok, "color": String(res.get("color", "red")), "text": txt}
	hud.set_feedback(("▶ " if ok else "✘ ") + txt)
	if bag_ui != null:
		bag_ui.refresh()
	command_executed.emit(last_command)
	_telemetry("input", "player", String(res.get("id", "campfire")), "rule", "ok" if ok else "reject")
	if ok:
		_telemetry("action", "player", String(res.get("id", "campfire")), "rule", "ok")
		player.set_action("interact", String(res.get("id", "campfire")), {"place": "campfire"})
	_refresh_outline()

func _execute_on(e: Entity, force: bool, tick: int, via: String) -> void:
	if e == null or not is_instance_valid(e):
		return
	# 世界动作打断进食（打断不扣食物）
	_cancel_eat("world_action")
	var kind := e.entity_kind
	var verb := ""
	var res: Dictionary = {"ok": false, "text": "无可用动作"}
	# WP6.5：体力消耗读 s0_status.json::stamina.cost_points（attack -5 / forced_attack -8 / gather -3）；< block_below_points(25) 且属 blocked_actions → 拒绝不执行
	var cost_action := ""
	if kind == "resource":
		cost_action = "forced_attack" if force else "gather"
	elif kind == "threat":
		cost_action = "forced_attack" if force else "attack"
	elif kind == "raid_threat":
		cost_action = "forced_attack" if force else "attack"
	elif kind == "item" and force:
		cost_action = "forced_attack"
	if cost_action != "":
		var cr: Dictionary = GameTables.get_shared().apply_stamina_cost(player.state, cost_action)
		if not bool(cr.get("ok", true)):
			var fb := String(cr.get("feedback", "体力不够"))
			last_command = {"kind": cost_action, "verb": "", "target": e.id, "via": via, "forced": force, "frame": tick, "ok": false, "text": "%s（%s）" % [fb, e.id], "stamina_blocked": true, "stamina_after": float(cr.get("stamina_after", 0.0))}
			hud.set_feedback("✘ " + String(last_command["text"]))
			command_executed.emit(last_command)
			_telemetry("input", "player", e.id, "rule", "reject")
			return
	if kind == "resource":
		if force:
			verb = "attack"
			player.set_action("attack", e.id, {"forced": true})
			res = world.apply_attack(e.id, _force_attack_damage())
		else:
			verb = "interact"
			player.set_action("interact", e.id, {})
			res = world.apply_interact(e.id, 1)
	elif kind == "threat":
		verb = "attack"
		player.set_action("attack", e.id, {"forced": force})
		res = world.apply_attack(e.id, _attack_damage())
	elif kind == "item":
		if force:
			verb = "attack"
			player.set_action("attack", e.id, {"forced": true})
			res = world.apply_attack(e.id, _force_attack_damage())
		else:
			verb = "pickup"
			var d_m: float = e.pos.distance_to(player.pos) / EntityAPI.PX_PER_M
			if d_m > pickup_range_m():
				res = {"ok": false, "text": "太远：%s 距离 %.2f m（需 2 米内）" % [e.id, d_m]}
				player.set_action("pickup", e.id, {"rejected": true})
			else:
				player.set_action("pickup", e.id, {})
				res = world.apply_pickup(e.id)
	elif kind == "loot_drop":
		# S0-03 墓碑（死亡点 loot_drop）：2 m 内左键拾回（与 SPACE 同入口）
		verb = "pickup"
		var d_t: float = e.pos.distance_to(player.pos) / EntityAPI.PX_PER_M
		if d_t > pickup_range_m():
			res = {"ok": false, "text": "太远：%s 距离 %.2f m（需 2 米内）" % [e.id, d_t]}
			player.set_action("pickup", e.id, {"rejected": true})
		else:
			player.set_action("pickup", e.id, {})
			res = world.apply_pickup(e.id)
	elif kind == "campfire":
		# S0-08 误放回收：左键点已放置营火（2 m 内）→ 拆除，拆返 floor(成本×0.7) = 菌材×1 + 焦壳×1
		verb = "dismantle"
		var d_c: float = e.pos.distance_to(player.pos) / EntityAPI.PX_PER_M
		if d_c > pickup_range_m():
			res = {"ok": false, "text": "太远：%s 距离 %.2f m（需 2 米内才能拆）" % [e.id, d_c]}
		else:
			player.set_action("interact", e.id, {"dismantle": true})
			res = world.dismantle_campfire(e.id)
	elif kind == "raid_threat":
		# S1-D 夜袭单位（entity_kind=raid_threat，非 threat → ThreatAI 不接管）：玩家左键/Shift+左键 走 raid.attack_unit
		verb = "attack"
		player.set_action("attack", e.id, {"forced": force})
		if raid != null and is_instance_valid(raid):
			var a_dmg: float = _force_attack_damage() if force else _attack_damage()
			var ar: Dictionary = raid.attack_unit(e.id, a_dmg, "player")
			if bool(ar.get("ok", false)):
				res = {"ok": true, "text": "命中 %s：-%d（残余 %.0f/%.0f%s）" % [e.id, int(a_dmg), float(ar.get("hp_after", 0.0)), float(ar.get("hp_before", 0.0)), "，已击杀" if bool(ar.get("dead", false)) else ""]}
			else:
				res = {"ok": false, "text": "目标已不在场：%s" % e.id}
		else:
			res = {"ok": false, "text": "夜袭调度未启用"}
	elif kind == "building":
		# S1-D 建筑：Shift+左键（储物箱）= 整堆快速转移；普通左键（2 m 内）= 拆除（返 floor(70% 原配方)；被毁建筑同样可拆）
		if s1_base == null:
			res = {"ok": false, "text": "建筑系统未启用"}
		else:
			var brec: Dictionary = s1_base.buildings.get(e.id, {})
			var bkind := String(brec.get("kind", ""))
			if force and bkind == "chest":
				var tk := ""
				if selected_hotbar >= 0 and selected_hotbar < HOTBAR.size():
					var hkb := String(HOTBAR[selected_hotbar])
					if int(world.bag.get(hkb, 0)) > 0:
						tk = hkb
				if tk == "":
					for k in world.bag.keys():
						if int(world.bag[k]) > 0 and String(k) != "empty":
							tk = String(k)
							break
				verb = "transfer"
				var tr: Dictionary = s1_base.chest_fast_transfer(e.id, world.bag, tk) if tk != "" else {"ok": false, "reason": "empty", "moved": 0}
				var tnm: String = GameTables.get_shared().s1_item_name(tk)
				if tnm == "":
					tnm = ResourceNames.display(tk)
				res = {"ok": bool(tr.get("ok", false)), "text": ("整堆快转：%s ×%d → %s" % [tnm, int(tr.get("moved", 0)), e.id]) if bool(tr.get("ok", false)) else ("转移失败：%s" % String(tr.get("reason", "")))}
			else:
				verb = "dismantle"
				var d_b: float = e.pos.distance_to(player.pos) / EntityAPI.PX_PER_M
				if d_b > pickup_range_m():
					res = {"ok": false, "text": "太远：%s 距离 %.2f m（需 2 米内才能拆）" % [e.id, d_b]}
				else:
					player.set_action("interact", e.id, {"dismantle": true})
					var dr: Dictionary = s1_base.dismantle(e.id)
					var refund: Dictionary = dr.get("refund", {})
					var parts: Array = []
					for rk in refund.keys():
						if int(refund[rk]) > 0:
							var rn: String = GameTables.get_shared().s1_item_name(String(rk))
							if rn == "":
								rn = ResourceNames.display(String(rk))
							parts.append("%d %s" % [int(refund[rk]), rn])
					res = {"ok": bool(dr.get("ok", false)), "text": ("拆除 %s（%s），返还 %s" % [e.id, GameTables.get_shared().s1_building_name(bkind), "、".join(parts) if not parts.is_empty() else "无"]) if bool(dr.get("ok", false)) else ("拆除失败：%s" % String(dr.get("reason", "")))}
		if bool(res.get("ok", false)) and bag_ui != null:
			bag_ui.refresh()
	else:
		verb = "attack" if force else "interact"
		res = {"ok": false, "text": "无可用动作：%s" % e.id}
	var ok := bool(res.get("ok", false))
	var target_after := e.id if api.has_entity(e.id) else e.id
	last_command = {
		"kind": verb, "verb": verb if ok else "", "target": target_after, "via": via,
		"forced": force, "frame": tick, "ok": ok, "text": String(res.get("text", "")),
	}
	hud.set_feedback(("▶ " if ok else "✘ ") + String(res.get("text", "")))
	command_executed.emit(last_command)
	if ok:
		_telemetry("input", "player", target_after, "rule", "ok")
		_telemetry("action", "player", target_after, "rule", "ok")
	else:
		_telemetry("input", "player", target_after, "rule", "reject")
	if hovered_id != "" and not api.has_entity(hovered_id):
		hovered_id = ""
		hover_changed.emit("")
	_refresh_outline()

func _ground_click(tick: int) -> void:
	_cancel_eat("moved")
	var p := api.clamp_to_walkable(cursor_pos)
	player.set_move_target(p)
	player.set_action("move_to", "", {"point": p})
	last_command = {"kind": "move_to", "verb": "move_to", "target": "", "via": "ground", "forced": false, "frame": tick, "ok": true, "text": "移动到 (%.0f, %.0f)" % [p.x, p.y]}
	hud.set_feedback("▶ " + String(last_command["text"]))
	command_executed.emit(last_command)
	_telemetry("input", "player", "", "rule", "ok")
	_telemetry("action", "player", "", "rule", "ok")

# ---------------------------------------------------------------- 右键取消

func _on_cancel() -> void:
	var tick := Engine.get_process_frames()
	if wheel_open:
		_close_wheel()
		last_command = {"kind": "cancel", "verb": "cancel", "target": "wheel", "frame": tick, "ok": true, "text": "右键取消轮盘"}
		hud.set_feedback("▶ " + String(last_command["text"]))
		command_executed.emit(last_command)
		_telemetry("input", "player", "", "rule", "ok")
		return
	# 背包界面打开：右键 = 关闭界面（不等同世界右键的取消选中）
	if bag_ui != null and bag_ui.is_open():
		bag_ui.close()
		last_command = {"kind": "cancel", "verb": "close", "target": "bag_ui", "frame": tick, "ok": true, "text": "关闭背包（B 界面）"}
		hud.set_feedback("▶ " + String(last_command["text"]))
		command_executed.emit(last_command)
		_telemetry("input", "player", "", "rule", "ok")
		return
	# S1-D：建造模式右键 = 退出建造模式
	if build_mode:
		build_mode = false
		last_command = {"kind": "build", "verb": "build_exit", "target": build_kind, "frame": tick, "ok": true, "text": "退出建造模式"}
		hud.set_feedback("▶ " + String(last_command["text"]))
		command_executed.emit(last_command)
		_telemetry("input", "player", build_kind, "rule", "ok")
		return
	if locked_id != "":
		var old := locked_id
		locked_id = ""
		lock_changed.emit("")
		hud.set_lock("")
		last_command = {"kind": "unlock", "verb": "cancel", "target": old, "frame": tick, "ok": true, "text": "取消锁定 " + old}
		hud.set_feedback("▶ " + String(last_command["text"]))
		command_executed.emit(last_command)
		_telemetry("input", "player", old, "rule", "ok")
		_refresh_outline()
		return
	# F-03 ③：右键 = 取消选中 / 清空动作槽（选中状态下先取消选择、不关背包；既有取消语义照旧）
	var had_sel := selected_hotbar >= 0
	var sel_name := ""
	if had_sel and selected_hotbar < HOTBAR.size():
		sel_name = hud.hotbar_label(HOTBAR[selected_hotbar])
	var eat_interrupted := _cancel_eat("right_click")
	if had_sel:
		selected_hotbar = -1
		hud.select_hotbar(-1)
		hotbar_changed.emit(-1, "")
		if bag_ui != null:
			bag_ui.set_detail("")
	var had_move := player.has_move_target()
	player.cancel_move_target()
	player.clear_action()
	var txt := "已取消当前指令"
	if had_sel:
		txt = "已取消选中（%s）并清空动作槽" % sel_name
	elif had_move:
		txt = "已取消当前指令"
	last_command = {"kind": "cancel", "verb": "cancel", "target": "", "frame": tick, "ok": true, "had_move": had_move, "deselected": had_sel, "eat_interrupted": eat_interrupted, "text": txt}
	hud.set_feedback("▶ " + String(last_command["text"]))
	command_executed.emit(last_command)
	_telemetry("input", "player", "", "rule", "ok")

# ---------------------------------------------------------------- WP9 批 1 · B 界面（背包）+ F-03 吃闭环

func _process(delta: float) -> void:
	if not eating:
		return
	# 打断：WASD 走位 / 有移动目标 / 玩家动作槽被改成非 eat（世界动作、攻击等）
	if Input.get_vector("move_left", "move_right", "move_up", "move_down").length() > 0.05 or player.has_move_target():
		_cancel_eat("moved")
		return
	if player.get_action_verb() != "eat":
		_cancel_eat("action_changed")
		return
	eat_elapsed_ms += delta * 1000.0
	if eat_elapsed_ms >= eat_sec * 1000.0:
		_finish_eat()

func _start_eat(item_key: String, tick: int) -> void:
	var tbl := GameTables.get_shared()
	eat_item = item_key
	eat_sec = tbl.eat_seconds(item_key)
	eat_elapsed_ms = 0.0
	eating = true
	player.cancel_move_target()
	player.set_action("eat", item_key, {"seconds": eat_sec})
	var nm := hud.hotbar_label(item_key) if hud != null else item_key
	var txt := "吃 %s（%.1f s，移动/右键/受击可打断）" % [nm, eat_sec]
	hud.set_feedback("▶ " + txt)
	last_command = {"kind": "eat", "verb": "eat_start", "target": item_key, "slot": selected_hotbar + 1, "frame": tick, "ok": true, "text": txt}
	command_executed.emit(last_command)
	_telemetry("input", "player", item_key, "rule", "ok")
	eat_log.append({"t_ms": Time.get_ticks_msec(), "event": "eat_start", "item": item_key, "seconds": eat_sec, "hunger": float(player.state.get("hunger", 0.0)), "bag": world.bag.get(item_key, 0)})

## 吃完一口：走 GameTables.eat_food 唯一入口（与搭子投喂同函数）；hunger 即时 +15；can_chain_eat → 仍选中且还有食物则自动下一口
func _finish_eat() -> void:
	var tbl := GameTables.get_shared()
	var res: Dictionary = tbl.eat_food(player.state, world.bag, eat_item)
	var ok_eat := bool(res.get("ok", false))
	var nm := hud.hotbar_label(eat_item) if hud != null else eat_item
	var txt := ""
	if ok_eat:
		txt = "吃了 %s：饥饿 %.1f→%.1f（+%d）" % [nm, float(res.get("hunger_before", 0.0)), float(res.get("hunger_after", 0.0)), int(round(float(res.get("gain", 0.0))))]
	else:
		txt = "没有可吃的食物（%s）" % nm
	hud.set_feedback(("▶ " if ok_eat else "✘ ") + txt)
	var tick := Engine.get_process_frames()
	last_command = {"kind": "eat", "verb": "eat" if ok_eat else "", "target": eat_item, "frame": tick, "ok": ok_eat, "text": txt, "hunger_after": float(res.get("hunger_after", 0.0)), "gain": float(res.get("gain", 0.0))}
	command_executed.emit(last_command)
	_telemetry("action", "player", eat_item, "rule", "ok" if ok_eat else "reject")
	eat_log.append({"t_ms": Time.get_ticks_msec(), "event": "eat_done", "item": eat_item, "ok": ok_eat, "hunger_before": float(res.get("hunger_before", 0.0)), "hunger_after": float(res.get("hunger_after", 0.0)), "gain": float(res.get("gain", 0.0)), "bag_after": int(world.bag.get(eat_item, 0))})
	if ok_eat:
		eat_count += 1
		if tbl.can_chain_eat(eat_item) and selected_hotbar >= 0 and selected_hotbar < HOTBAR.size() and HOTBAR[selected_hotbar] == eat_item and int(world.bag.get(eat_item, 0)) >= 1:
			eat_elapsed_ms = 0.0
			player.set_action("eat", eat_item, {"seconds": eat_sec})
			return
	eating = false
	if player.get_action_verb() == "eat":
		player.clear_action()

## 打断进食（不扣食物、hunger 不变）；返回是否真的打断了一次进食
func _cancel_eat(reason: String) -> bool:
	if not eating:
		return false
	eating = false
	var ratio := clampf(eat_elapsed_ms / maxf(1.0, eat_sec * 1000.0), 0.0, 1.0)
	eat_log.append({"t_ms": Time.get_ticks_msec(), "event": "eat_cancel", "item": eat_item, "reason": reason, "progress": snappedf(ratio, 0.001)})
	if player != null and player.get_action_verb() == "eat":
		player.clear_action()
	return true

func _toggle_bag_ui() -> void:
	var tick := Engine.get_process_frames()
	if bag_ui == null:
		return
	var opening := not bag_ui.is_open()
	if opening:
		bag_ui.open()
	else:
		bag_ui.close()
	var txt := "打开背包（B 界面）" if opening else "关闭背包（B 界面）"
	last_command = {"kind": "bag_ui", "verb": "open" if opening else "close", "target": "bag", "frame": tick, "ok": true, "text": txt}
	hud.set_feedback("▶ " + txt)
	command_executed.emit(last_command)
	_telemetry("input", "player", "", "rule", "ok")

## B 界面槽位左键：使用/选中（可食用物 → 吃；其余 → 选中对应快捷栏槽）
func _on_bag_slot_clicked(key: String, _area: String, _idx: int) -> void:
	if key == "" or int(world.bag.get(key, 0)) < 1:
		return
	var tick := Engine.get_process_frames()
	# S1-D：储物箱 Shift+左键（背包界面槽位）= 整堆快速转移至最近未毁储物箱（无箱 → 照原逻辑「使用/选中」）
	if Input.is_key_pressed(KEY_SHIFT) and s1_base != null and _chest_transfer_stack(key, tick):
		return
	var hi := HOTBAR.find(key)
	if hi >= 0 and hi < 8:
		selected_hotbar = hi
		hud.select_hotbar(hi)
		hotbar_changed.emit(hi, key)
	if bag_ui != null:
		bag_ui.set_detail(key)
	if GameTables.get_shared().item_type(key) == "consumable":
		if eating:
			_cancel_eat("restart")
		_start_eat(key, tick)
	else:
		var txt := "已选中 %s（快捷栏 %d）" % [hud.hotbar_label(key), hi + 1] if hi >= 0 else "已选中 %s" % hud.hotbar_label(key)
		hud.set_feedback("▶ " + txt)
		last_command = {"kind": "bag_ui", "verb": "select", "target": key, "slot": hi + 1, "frame": tick, "ok": true, "text": txt}
		command_executed.emit(last_command)
		_telemetry("input", "player", key, "rule", "ok")

## S1-D：最近未毁储物箱 id（无 → ""）
func nearest_chest_id() -> String:
	if s1_base == null:
		return ""
	var best := ""
	var best_d := INF
	for bid in s1_base.buildings.keys():
		var rec: Dictionary = s1_base.buildings[bid]
		if String(rec.get("kind", "")) != "chest" or bool(rec.get("destroyed", false)):
			continue
		var d: float = (rec.get("pos", Vector2.ZERO) as Vector2).distance_to(player.pos)
		if d < best_d:
			best_d = d
			best = String(bid)
	return best

## S1-D：整堆快转入最近储物箱（Shift+左键）；返回是否已处理
func _chest_transfer_stack(key: String, tick: int) -> bool:
	var cid := nearest_chest_id()
	if cid == "":
		return false
	var tr: Dictionary = s1_base.chest_fast_transfer(cid, world.bag, key)
	var nm: String = GameTables.get_shared().s1_item_name(key)
	if nm == "":
		nm = ResourceNames.display(key)
	var ok := bool(tr.get("ok", false))
	var txt := ("整堆快转：%s ×%d → %s" % [nm, int(tr.get("moved", 0)), cid]) if ok else ("转移失败：%s" % String(tr.get("reason", "")))
	last_command = {"kind": "transfer", "verb": "transfer" if ok else "", "target": cid, "key": key, "moved": int(tr.get("moved", 0)), "frame": tick, "ok": ok, "text": txt}
	hud.set_feedback(("▶ " if ok else "✘ ") + txt)
	if bag_ui != null:
		bag_ui.set_toast(txt)
		bag_ui.refresh()
	command_executed.emit(last_command)
	_telemetry("input", "player", cid, "rule", "ok" if ok else "reject")
	return ok

## B 界面「整理」按钮：一键整理（工具/建筑优先占快捷栏，其余按获取时间序填背包；0 误丢）
func _on_bag_sort() -> void:
	var tick := Engine.get_process_frames()
	if world == null or world.bag_model == null:
		return
	var r: Dictionary = world.bag_model.sort("bag_ui")
	var txt := "已整理背包：%d/%d 格，0 误丢（%.2f ms）" % [int(r.get("slots_used", 0)), int(r.get("capacity", 20)), float(r.get("ms", 0.0))]
	hud.set_feedback("▶ " + txt)
	last_command = {"kind": "sort", "verb": "sort", "target": "bag", "frame": tick, "ok": bool(r.get("ok", false)), "text": txt, "loss": int(r.get("loss", 0)), "ms": float(r.get("ms", 0.0)), "order": r.get("order", [])}
	if bag_ui != null:
		bag_ui.set_toast(txt)
		bag_ui.refresh()
	command_executed.emit(last_command)
	_telemetry("input", "player", "", "rule", "ok")

# ---------------------------------------------------------------- 键盘

func _on_key(event: InputEventKey) -> void:
	var key: int = event.physical_keycode if event.physical_keycode != 0 else event.keycode
	if key == KEY_TAB:
		_toggle_lock()
	elif key == KEY_SPACE:
		_pickup_space()
	elif key == KEY_Q:
		_toggle_wheel()
	elif key == KEY_F:
		_point_at_cursor()
	elif key == KEY_E:
		# S1-D 收口：E = 使用/交互（复用工位：行军床白天小憩 / 净化装置状态）—— 不新增动作键
		if not wheel_open and not build_mode:
			_interact_e()
	elif key == KEY_G:
		_whistle()
	elif key == KEY_V and s1_base != null:
		# S1-D：V = 建造模式开关（不加 D2 新动作；建造模式内 1–9 选建筑种类，Q/右键退出）
		if not wheel_open:
			_toggle_build_mode()
	elif build_mode and key >= KEY_1 and key <= KEY_9:
		_select_build_kind(key - KEY_1)
	elif key >= KEY_1 and key <= KEY_8:
		if not wheel_open:
			_select_hotbar(key - KEY_1)
	elif key == KEY_B:
		# B = 背包 / 制作界面开关（S0-04；界面开关，不改 D2 键位）
		if not wheel_open:
			_toggle_bag_ui()
	elif key == KEY_ESCAPE:
		if bag_ui != null and bag_ui.is_open():
			bag_ui.close()
			var tick := Engine.get_process_frames()
			last_command = {"kind": "cancel", "verb": "close", "target": "bag_ui", "frame": tick, "ok": true, "text": "关闭背包（Esc）"}
			hud.set_feedback("▶ " + String(last_command["text"]))
			command_executed.emit(last_command)
			_telemetry("input", "player", "", "rule", "ok")
		elif esc_menu != null:
			esc_menu.toggle()
			hud.set_feedback("▶ " + ("打开菜单（Esc）" if esc_menu.is_open() else "关闭菜单（Esc）"))

func _toggle_lock() -> void:
	var tick := Engine.get_process_frames()
	if locked_id != "":
		var old := locked_id
		locked_id = ""
		lock_changed.emit("")
		hud.set_lock("")
		last_command = {"kind": "unlock", "verb": "unlock", "target": old, "frame": tick, "ok": true, "text": "解除锁定 " + old}
		hud.set_feedback("▶ " + String(last_command["text"]))
		command_executed.emit(last_command)
		_telemetry("input", "player", old, "rule", "ok")
		_refresh_outline()
		return
	var e: Entity = api.get_entity(hovered_id) if hovered_id != "" else null
	if e == null:
		e = api.pick_at(cursor_pos, HOVER_TOLERANCE, PICK_KINDS)
	if e != null:
		locked_id = e.id
		lock_changed.emit(locked_id)
		hud.set_lock(locked_id)
		last_command = {"kind": "lock", "verb": "lock", "target": locked_id, "frame": tick, "ok": true, "text": "已锁定 %s（左键只对该目标生效；右键/Tab 解除）" % locked_id}
		hud.set_feedback("▶ " + String(last_command["text"]))
		_telemetry("input", "player", locked_id, "rule", "ok")
	else:
		last_command = {"kind": "lock", "verb": "", "target": "", "frame": tick, "ok": false, "text": "没有可锁定的目标"}
		hud.set_feedback("✘ " + String(last_command["text"]))
		_telemetry("input", "player", "", "rule", "reject")
	command_executed.emit(last_command)
	_refresh_outline()

func _pickup_space() -> void:
	var tick := Engine.get_process_frames()
	_cancel_eat("action_changed")
	var r_px := pickup_range_m() * EntityAPI.PX_PER_M
	var items := api.in_radius(player.pos, r_px, ["item", "loot_drop"])
	if items.is_empty():
		last_command = {"kind": "pickup_space", "verb": "", "target": "", "frame": tick, "ok": false, "text": "2 米内没有可拾取的物品"}
		hud.set_feedback("✘ " + String(last_command["text"]))
		_telemetry("input", "player", "", "rule", "reject")
	else:
		var best: Entity = items[0]
		for it in items:
			if it.pos.distance_to(player.pos) < best.pos.distance_to(player.pos):
				best = it
		player.set_action("pickup", best.id, {"via": "space"})
		var res: Dictionary = world.apply_pickup(best.id)
		var ok_pk := bool(res.get("ok", true))
		last_command = {"kind": "pickup", "verb": "pickup" if ok_pk else "", "target": best.id, "via": "space", "frame": tick, "ok": ok_pk, "text": String(res.get("text", ""))}
		hud.set_feedback(("▶ " if ok_pk else "✘ ") + String(last_command["text"]))
		_telemetry("input", "player", best.id, "rule", "ok" if ok_pk else "reject")
		if ok_pk:
			_telemetry("action", "player", best.id, "rule", "ok")
	command_executed.emit(last_command)
	if hovered_id != "" and not api.has_entity(hovered_id):
		hovered_id = ""
		hover_changed.emit("")
	_refresh_outline()

func _toggle_wheel() -> void:
	var tick := Engine.get_process_frames()
	if wheel_open:
		_close_wheel()
		last_command = {"kind": "wheel", "verb": "wheel_close", "target": "", "frame": tick, "ok": true, "text": "关闭轮盘"}
		hud.set_feedback("▶ " + String(last_command["text"]))
	else:
		wheel_open = true
		wheel.open()
		hovered_id = ""
		hud.set_feedback("▶ 指令轮盘：左键选一项（跟随 / 待命 / 回营 / 守夜 / 停止）｜右键或 Q 取消")
		last_command = {"kind": "wheel", "verb": "wheel_open", "target": "", "frame": tick, "ok": true, "text": "打开轮盘"}
	_refresh_outline()
	command_executed.emit(last_command)
	_telemetry("input", "player", "", "rule", "ok")

## WP7：轮盘选项 → 直连宏（ai_ops.macro_execute(..., src="rule") → MacroRunner.execute_direct；0 Token、不过网关）
func _choose_wheel(opt: Dictionary, tick: int) -> void:
	_close_wheel()
	var opt_id := String(opt.get("id", ""))
	# S1-D：轮盘第 4 扇区「守夜」→ 搭子走向玩家当前指向点（未指向 = 营火光圈外沿 4 m 朝来袭方向）；其余选项自动解除守夜
	if opt_id == "watch" and watch != null:
		_choose_watch(tick)
		return
	if watch != null and bool(watch.watching):
		watch.release("wheel_" + opt_id)
	var macro_name := String(opt.get("macro", "M_HOLD"))
	var ok_flag := true
	var via_txt := "直连宏，0 Token"
	if ai_ops != null:
		var res: Dictionary = ai_ops.macro_execute(macro_name, {"src": "rule", "where": "wheel", "option": opt_id, "preempt_reason": "superseded_by_wheel_" + opt_id})
		ok_flag = bool(res.get("ok", false))
		if not ok_flag:
			via_txt = String(res.get("text", "runner 拒绝"))
	else:
		partner.apply_wheel_choice(opt, world.home())
	last_command = {"kind": "wheel", "verb": "macro", "target": opt_id, "macro": macro_name, "frame": tick, "ok": ok_flag, "text": "轮盘：%s → %s" % [opt["label"], macro_name]}
	hud.set_feedback(("▶ " if ok_flag else "✘ ") + String(last_command["text"]) + "（" + via_txt + "）")
	command_executed.emit(last_command)
	_telemetry("input", "player", opt_id, "rule", "ok" if ok_flag else "reject")

## S1-D 守夜指派（LAW-1202 §S1-05）：post = 玩家当前指向点（last_point_ground）；未指向 → 营火光圈外沿 4 m 朝来袭方向（无预警则朝玩家朝向）
func _choose_watch(tick: int) -> void:
	var camp: Vector2 = world.home_point
	var toward_deg: float = rad_to_deg(player.facing.angle()) if player != null else 0.0
	if watch.raid != null and bool(watch.raid.warn_active()):
		toward_deg = float((watch.raid.warn_info() as Dictionary).get("direction_deg", toward_deg))
	var post: Vector2 = Vector2.ZERO
	var via := "pointer"
	if last_point_ground != Vector2.INF:
		post = api.clamp_to_walkable(last_point_ground)
	else:
		post = watch.default_post(camp, toward_deg)
		via = "default_ring"
	watch.assign(post, toward_deg)
	if partner != null and is_instance_valid(partner):
		partner.set_macro("M_HOLD", post, true, 12.0)
		partner.set_bubble("去守夜", 1600, "watch")
	last_command = {"kind": "wheel", "verb": "macro", "target": "watch", "macro": "M_WATCH", "via": via, "post": [snappedf(post.x, 0.1), snappedf(post.y, 0.1)], "toward_deg": toward_deg, "frame": tick, "ok": true, "text": "轮盘：守夜 → 警戒位 (%.0f, %.0f)（%s）" % [post.x, post.y, "玩家指向点" if via == "pointer" else "营火光圈外沿 4m"]}
	hud.set_feedback("▶ " + String(last_command["text"]))
	command_executed.emit(last_command)
	_telemetry("input", "player", "watch", "rule", "ok")

## S1-D 收口：E 交互 —— 行军床白天小憩 20s（已睡则取消）/ 净化装置状态（15 格抑刷 · 负面 −50%）
func _interact_e() -> void:
	var tick := Engine.get_process_frames()
	if s1_base == null:
		return
	var e: Entity = null
	if hovered_id != "":
		e = api.get_entity(hovered_id)
	if e == null:
		e = api.pick_at(cursor_pos, HOVER_TOLERANCE, ["building"])
	if e == null:
		# 无悬停建筑 → 玩家 2 m 内最近建筑
		var best: Entity = null
		var bd: float = 999999.0
		for it in api.in_radius(player.pos, 2.0 * EntityAPI.PX_PER_M, ["building"]):
			var d: float = it.pos.distance_to(player.pos)
			if d < bd:
				bd = d
				best = it
		e = best
	if e == null:
		last_command = {"kind": "interact", "verb": "e", "target": "", "frame": tick, "ok": false, "reason": "no_target", "text": "E：附近没有可交互的建筑"}
		hud.set_feedback("✘ " + String(last_command["text"]))
		command_executed.emit(last_command)
		return
	var rec: Dictionary = s1_base.buildings.get(e.id, {})
	var kind: String = String(rec.get("kind", ""))
	if kind == "bed":
		var is_day: bool = true
		if event_v0 != null:
			var dl: float = event_v0._day_len()
			var tod: float = fmod(maxf(0.0, float(event_v0.time_s)), dl)
			is_day = tod < float(event_v0._daylight_s())
		var raid_active: bool = raid != null and bool(raid.is_active())
		if bool(s1_base.nap_state().get("active", false)):
			s1_base.nap_cancel()
			last_command = {"kind": "interact", "verb": "nap_cancel", "target": e.id, "frame": tick, "ok": true, "text": "停止小憩"}
			hud.set_feedback("▶ " + String(last_command["text"]))
			command_executed.emit(last_command)
			return
		var cn: Dictionary = s1_base.can_nap(e.id, is_day, raid_active)
		if not bool(cn.get("ok", false)):
			var rr: String = String(cn.get("reason", ""))
			var why := "夜里不行（白天才能小憩）" if rr == "night" else ("夜袭中不能睡" if rr == "raid" else ("床已毁" if rr == "destroyed" else "不能小憩"))
			last_command = {"kind": "interact", "verb": "nap_reject", "target": e.id, "frame": tick, "ok": false, "reason": rr, "text": "小憩：%s" % why}
			hud.set_feedback("✘ " + String(last_command["text"]))
			command_executed.emit(last_command)
			return
		var ns: Dictionary = s1_base.nap_start(e.id)
		if bool(ns.get("ok", false)):
			player.set_action("interact", e.id, {"nap": true})
			last_command = {"kind": "interact", "verb": "nap", "target": e.id, "frame": tick, "ok": true, "text": "小憩 20 s（白天回满体力；夜袭/入夜自动打断）"}
			hud.set_feedback("▶ " + String(last_command["text"]))
			command_executed.emit(last_command)
			_telemetry("action", "player", e.id, "rule", "ok")
		return
	if kind == "purifier":
		var r_m: float = s1_base.purifier_radius_px() / EntityAPI.PX_PER_M
		var inside: bool = s1_base.in_purifier_radius(player.pos)
		var fac: float = s1_base.purifier_factor(player.pos)
		last_command = {"kind": "interact", "verb": "purifier_info", "target": e.id, "frame": tick, "ok": true, "in_radius": inside, "factor": fac, "radius_m": r_m, "text": "净化装置：%d 格（%.0f m）抑刷 · 圈内负面累积 ×%.2f（当前%s）" % [int(round(r_m)), r_m, fac, "在圈内" if inside else "在圈外"]}
		hud.set_feedback("▶ " + String(last_command["text"]))
		command_executed.emit(last_command)
		return
	last_command = {"kind": "interact", "verb": "e", "target": e.id, "frame": tick, "ok": false, "reason": "no_entry", "text": "该建筑没有 E 交互"}
	hud.set_feedback("✘ " + String(last_command["text"]))
	command_executed.emit(last_command)

## S1-D 建造模式（V）：开/关；延续上次所选建筑种类
func _toggle_build_mode() -> void:
	var tick := Engine.get_process_frames()
	build_mode = not build_mode
	if build_mode and not BUILD_KINDS.has(build_kind):
		build_kind = String(BUILD_KINDS[0])
	var nm := GameTables.get_shared().s1_building_name(build_kind)
	last_command = {"kind": "build", "verb": "build_enter" if build_mode else "build_exit", "target": build_kind, "frame": tick, "ok": true, "text": ("建造模式：%s（1–9 选建筑，左键放置，右键退出）" % nm) if build_mode else "退出建造模式"}
	hud.set_feedback("▶ " + String(last_command["text"]))
	command_executed.emit(last_command)
	_telemetry("input", "player", build_kind, "rule", "ok")

func _select_build_kind(idx: int) -> void:
	if idx < 0 or idx >= BUILD_KINDS.size():
		return
	build_kind = String(BUILD_KINDS[idx])
	var nm := GameTables.get_shared().s1_building_name(build_kind)
	hud.set_feedback("▶ 建造：%s（%d/%d）" % [nm, idx + 1, BUILD_KINDS.size()])

## S1-D 放置：1×1m 网格（32 px）吸附半径 24 px；占地按 grid；合法 = 距营地 ≤ 12 m 且无重叠 → 红绿校验；成功即扣料入世界
func _try_place_building(tick: int) -> void:
	var p: Vector2 = api.clamp_to_walkable(cursor_pos)
	var anchor: Vector2i = s1_base.anchor_cell(build_kind, p)
	var res: Dictionary = s1_base.place(build_kind, anchor)
	var ok := bool(res.get("ok", false))
	var txt := String(res.get("text", ""))
	last_command = {"kind": "build", "verb": "place" if ok else "build_place_reject", "target": String(res.get("id", build_kind)), "kind_key": build_kind, "via": "build_mode", "anchor": [anchor.x, anchor.y], "pos": res.get("pos", p), "frame": tick, "ok": ok, "color": "green" if ok else "red", "reason": String(res.get("reason", "")), "text": txt}
	hud.set_feedback(("▶ " if ok else "✘ ") + txt)
	command_executed.emit(last_command)
	_telemetry("input", "player", String(res.get("id", build_kind)), "rule", "ok" if ok else "reject")
	if ok:
		_telemetry("action", "player", String(res.get("id", build_kind)), "rule", "ok")
		if bag_ui != null:
			bag_ui.refresh()

func _close_wheel() -> void:
	wheel_open = false
	if wheel != null:
		wheel.close()

func _face_toward(target_pos: Vector2) -> void:
	if partner == null or not is_instance_valid(partner):
		return
	var d := target_pos - partner.pos
	if d.length() > 0.5:
		partner.facing = d.normalized()
		partner.queue_redraw()

## WP7：F 指向 → 三路直连（ai_ops，src=rule）：
##   资源节点 → M_GATHER 直连宏（走到 1.4 m 内 → interact）；threat → M_ATTACK 直连宏（8 m 追击上限）；
##   地面点 → move_to 动词直连到该点（不新增宏；M_RETURN 固定 = 回营）；掉落物 → move_to 动词直连到位（S0 M_GATHER 只吃 resource 节点）
func _point_at_cursor() -> void:
	var tick := Engine.get_process_frames()
	var e: Entity = api.pick_at(cursor_pos, HOVER_TOLERANCE, ["resource", "threat", "item"])
	var tid := e.id if e != null else ""
	var ok_flag := true
	var macro_after := partner.get_macro()
	var pt_ground := Vector2.INF
	if ai_ops != null:
		if e == null:
			pt_ground = api.clamp_to_walkable(cursor_pos)
			last_point_ground = pt_ground   # S1-D：守夜指派「玩家当前指向点」
			var r0: Dictionary = ai_ops.op_execute("move_to", {"point": pt_ground, "src": "rule", "where": "point_ground"})
			ok_flag = bool(r0.get("ok", false))
			macro_after = partner.get_macro()
		elif e.entity_kind == "threat":
			last_point_ground = Vector2.INF
			var r1: Dictionary = ai_ops.macro_execute("M_ATTACK", {"target": tid, "src": "rule", "where": "point_f", "preempt_reason": "superseded_by_point_f"})
			ok_flag = bool(r1.get("ok", false))
			if ok_flag:
				partner.action_slot["target"] = tid   # 指向后立即 get_action_target()==tid（接包同步生效）
				_face_toward(e.pos)
			macro_after = partner.get_macro()
		elif e.entity_kind == "item":
			last_point_ground = Vector2.INF
			var r2: Dictionary = ai_ops.op_execute("move_to", {"target": tid, "src": "rule", "where": "point_item"})
			ok_flag = bool(r2.get("ok", false))
			if ok_flag:
				_face_toward(e.pos)
			macro_after = partner.get_macro()
		else:
			var r3: Dictionary = ai_ops.macro_execute("M_GATHER", {"target": tid, "src": "rule", "where": "point_f", "preempt_reason": "superseded_by_point_f"})
			ok_flag = bool(r3.get("ok", false))
			if ok_flag:
				partner.action_slot["target"] = tid
				_face_toward(e.pos)
			macro_after = partner.get_macro()
	else:
		partner.apply_point_command(e, cursor_pos)
		if e != null:
			_face_toward(e.pos)
		macro_after = partner.get_macro()
	if outline != null:
		outline.set_pointer(cursor_pos, tid, Time.get_ticks_msec() + 1600)
	var tname := "地面(%.0f, %.0f)" % [cursor_pos.x, cursor_pos.y]
	if e != null:
		tname = e.display_name()   # WorldObject.display_name() 已是「名(id)」，不再重复拼 id
		if not tname.contains(e.id):
			tname = "%s(%s)" % [tname, e.id]
	last_command = {"kind": "point", "verb": "pointer_set", "target": tid, "macro": macro_after, "frame": tick, "ok": ok_flag, "text": ("指向 %s → 搭子 %s" % [tname, macro_after]) if ok_flag else ("指向 %s 被拒" % tname)}
	if pt_ground != Vector2.INF:
		last_command["verb"] = "move_to"
		last_command["point"] = pt_ground
		last_command["text"] = "指向 地面(%.0f, %.0f) → move_to 动词直连（不新增宏；当前宏 %s）" % [pt_ground.x, pt_ground.y, macro_after]
	hud.set_feedback(("▶ " if ok_flag else "✘ ") + String(last_command["text"]))
	command_executed.emit(last_command)
	_telemetry("input", "player", tid, "rule", "ok" if ok_flag else "reject")
	_refresh_outline()

## WP9.5（GLM 回执 58 ①）：G 吹哨 = 软召回请求事件（0 Token、不过模型）；决策/合并/拒绝原因全在 ai_ops.whistle_recall，本处只记 last_command
##   · 接受 → M_FOLLOW + 收紧跟随（tight）；· 拒绝 → 不改宏/不打断/不动 pending，text 含原因句；
##   · 5 s 合并窗内连吹 → merged=true（不重决策/不改宏/不打断/不重起气泡）
func _whistle() -> void:
	var tick := Engine.get_process_frames()
	var out: Dictionary = {}
	if ai_ops != null:
		out = ai_ops.whistle_recall({"via": "key_G"})
	else:
		if partner != null:
			partner.set_macro("M_FOLLOW")
		out = {"ok": true, "macro": "M_FOLLOW", "result": "ok", "merged": false, "reason": "", "reason_text": "", "tight": false, "decision_ms": 0, "text": "吹哨召回 → M_FOLLOW（无 ai_ops 回退）", "bubble_text": ""}
	var ok_flag := bool(out.get("ok", false))
	var merged := bool(out.get("merged", false))
	var result := String(out.get("result", "ok" if ok_flag else "reject"))
	var reason := String(out.get("reason", ""))
	var reason_text := String(out.get("reason_text", ""))
	var btxt := String(out.get("bubble_text", ""))
	var txt := String(out.get("text", ""))
	last_command = {"kind": "whistle", "verb": "whistle", "target": "M_FOLLOW", "macro": String(out.get("macro", "M_FOLLOW")), "via": "key_G", "frame": tick, "ok": ok_flag, "merged": merged, "result": result, "reason": reason, "reason_text": reason_text, "tight": bool(out.get("tight", false)), "decision_ms": int(out.get("decision_ms", 0)), "text": txt}
	var fb := ""
	if merged:
		fb = "吹哨合并（同一事件：不重决策 / 不改宏 / 不打断）"
	elif ok_flag:
		fb = "吹哨软召回 → 搭子收紧跟随 M_FOLLOW" + ("「%s」" % btxt if btxt != "" else "")
	else:
		fb = "吹哨被拒（%s）" % reason + ("「%s」" % reason_text if reason_text != "" else "")
	hud.set_feedback(("▶ " if ok_flag else "✘ ") + fb)
	command_executed.emit(last_command)
	# 遥测 result 只允许 ok|reject|timeout|interrupt（log_writer RESULTS）：merged 属同一事件的 ok（不另记 reject）
	_telemetry("input", "player", "M_FOLLOW", "rule", "ok" if (ok_flag or merged) else "reject")

## S1-A #5（A-069-GLM §5）：快捷栏同键 300ms 内二次 = 对自身使用选中物（吃 / 持握火把），材料类给「这个不能直接用」。
## 首次按键同帧选中（零延迟，不等待判定）；二次按键同帧执行自身使用；无新增键。
func _select_hotbar(idx: int) -> void:
	var tick := Engine.get_process_frames()
	if idx < 0 or idx >= HOTBAR.size():
		return
	var gt := GameTables.get_shared()
	var now_ms := Time.get_ticks_msec()
	var win_ms := gt.visual_num(["hotbar", "double_press_ms"], 300.0)
	var is_second: bool = selected_hotbar == idx and _last_hotbar_slot == idx and _last_hotbar_ms > 0 and float(now_ms - _last_hotbar_ms) <= win_ms
	_last_hotbar_slot = idx
	_last_hotbar_ms = now_ms
	if eating and HOTBAR[idx] != eat_item:
		_cancel_eat("hotbar_changed")
	selected_hotbar = idx
	var key: String = HOTBAR[idx]
	hud.select_hotbar(idx)
	if is_second:
		_use_hotbar_on_self(idx, key, tick)
		return
	last_command = {"kind": "hotbar", "verb": "select", "target": key, "slot": idx + 1, "frame": tick, "ok": true, "text": "快捷栏 %d：%s" % [idx + 1, hud.hotbar_label(key)]}
	hud.set_feedback("▶ " + String(last_command["text"]))
	hotbar_changed.emit(idx, key)
	command_executed.emit(last_command)
	_telemetry("input", "player", "", "rule", "ok")

var _last_hotbar_slot: int = -1
var _last_hotbar_ms: int = 0
var hotbar_self_use_log: Array = []

func _use_hotbar_on_self(idx: int, key: String, tick: int) -> void:
	var gt := GameTables.get_shared()
	var nm := hud.hotbar_label(key) if hud != null else key
	var is_food: bool = gt.item_def(key).has("use_effect")
	if is_food:
		if int(world.bag.get(key, 0)) > 0:
			hotbar_self_use_log.append({"slot": idx + 1, "item": key, "action": "eat", "frame": tick})
			_start_eat(key, tick)
			return
		_hotbar_self_fail(idx, key, tick, "包里没有 " + nm)
		return
	if key == "torch":
		if is_torch_held():
			hotbar_self_use_log.append({"slot": idx + 1, "item": key, "action": "hold", "frame": tick})
			var txt := gt.visual_str(["hotbar", "torch_hold_text"], "火把已持握")
			last_command = {"kind": "hotbar_use", "verb": "hold", "target": key, "slot": idx + 1, "frame": tick, "ok": true, "text": txt}
			hud.set_feedback("▶ " + txt)
			command_executed.emit(last_command)
			_telemetry("input", "player", key, "rule", "ok")
			return
		_hotbar_self_fail(idx, key, tick, "包里没有 " + nm)
		return
	_hotbar_self_fail(idx, key, tick, gt.visual_str(["hotbar", "cant_use_text"], "这个不能直接用"))

func _hotbar_self_fail(idx: int, key: String, tick: int, txt: String) -> void:
	hotbar_self_use_log.append({"slot": idx + 1, "item": key, "action": "reject", "frame": tick, "text": txt})
	last_command = {"kind": "hotbar_use", "verb": "", "target": key, "slot": idx + 1, "frame": tick, "ok": false, "text": txt}
	hud.set_feedback("✘ " + txt)
	command_executed.emit(last_command)
	_telemetry("input", "player", key, "rule", "reject")

func get_hotbar_self_use_log() -> Array:
	return hotbar_self_use_log

func _emit_cmd(cmd: Dictionary) -> void:
	last_command = cmd
	command_executed.emit(cmd)

func _telemetry(evt: String, actor: String, target: String, src: String, result: String) -> void:
	if telemetry != null:
		telemetry.write_row(evt, actor, target, src, 0, 0, 0, result)

# ---------------------------------------------------------------- 查询接口（测试/日志用）

func get_hovered_id() -> String:
	return hovered_id

func get_locked_id() -> String:
	return locked_id

func get_selected_hotbar() -> int:
	return selected_hotbar

func is_wheel_open() -> bool:
	return wheel_open

func get_last_command() -> Dictionary:
	return last_command

func is_eating() -> bool:
	return eating

func get_eat_state() -> Dictionary:
	return {"eating": eating, "item": eat_item, "elapsed_ms": snappedf(eat_elapsed_ms, 0.1), "seconds": eat_sec, "eat_count": eat_count}

# ---------------------------------------------------------------- WP9 批 2 · F-04 火把持握 / S0-05 合成 / S0-03 死亡 / F-13 重开

## F-04：选中即持握（快捷栏选中 = torch 且包里有 ≥1）→ StatusTicker ctx.torch_held（夜温 +0.04℃/s；耐久批 2 不消耗）
func is_torch_held() -> bool:
	if world == null or selected_hotbar < 0 or selected_hotbar >= HOTBAR.size():
		return false
	if HOTBAR[selected_hotbar] != "torch":
		return false
	return int(world.bag.get("torch", 0)) >= 1

## S0-05：B 界面点配方按钮 → CraftingModel.start（缺料「还差 X 菌材」/ 满包 / 合成中 均经 start 拒收并回反馈）
func _on_craft_pressed(rid: String) -> void:
	if crafting == null:
		return
	var tick := Engine.get_process_frames()
	var res: Dictionary = crafting.start(rid, "player")
	var ok := bool(res.get("started", false))
	var txt := String(res.get("text", ""))
	hud.set_feedback(("▶ " if ok else "✘ ") + txt)
	last_command = {"kind": "craft", "verb": "craft_start" if ok else "", "target": rid, "frame": tick, "ok": ok, "started": ok, "text": txt, "missing_text": String(res.get("missing_text", "")), "reason": String(res.get("reason", ""))}
	if bag_ui != null:
		bag_ui.set_toast(txt)
		bag_ui.refresh()
	command_executed.emit(last_command)
	_telemetry("input", "player", rid, "rule", "ok" if ok else "reject")

## S0-03 死亡瞬间：清选中 / 打断进食 / 关轮盘与 B 界面（死亡态禁操作由 _unhandled_input 顶部拦）
func on_death() -> void:
	_cancel_eat("death")
	if selected_hotbar >= 0:
		selected_hotbar = -1
		hud.select_hotbar(-1)
		hotbar_changed.emit(-1, "")
	if wheel_open:
		_close_wheel()
	if bag_ui != null and bag_ui.is_open():
		bag_ui.close()
	if chat_ui != null and chat_ui.is_open():
		chat_ui.close("death")
	locked_id = ""
	hovered_id = ""
	lock_changed.emit("")
	if hud != null:
		hud.set_lock("")
	_refresh_outline()

## F-13：重开一局 → 输入层状态全回开档（无选中 / 无锁定 / 无进食 / 无轮盘 / B 关闭 / 命令流水清）
func reset_state() -> void:
	eating = false
	eat_item = ""
	eat_elapsed_ms = 0.0
	eat_count = 0
	eat_log.clear()
	if ai_ops != null:
		# WP9.5：重开一局 → 吹哨合并窗复位（新档复位）
		ai_ops.reset_whistle_state()
	selected_hotbar = -1
	_last_hotbar_slot = -1
	_last_hotbar_ms = 0
	hotbar_self_use_log.clear()
	locked_id = ""
	hovered_id = ""
	wheel_open = false
	if wheel != null:
		wheel.close()
	last_command = {}
	if hud != null:
		hud.select_hotbar(-1)
		hud.set_lock("")
	if bag_ui != null and bag_ui.is_open():
		bag_ui.close()
	if chat_ui != null:
		if chat_ui.is_open():
			chat_ui.close("restart")
		# S1-A #6（D13b）：新档清空聊天历史（关窗保留会话历史、新档清空）
		chat_ui.clear_history()
	hotbar_changed.emit(-1, "")
	lock_changed.emit("")
	_refresh_outline()