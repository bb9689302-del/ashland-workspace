class_name DeathManager
extends Node
## S0 WP9 批 2 · S0-03 死得明白 + 软核复活 + F-13「重开一局」/ 扩展 F-07（死亡尾巴）
## 只读：s0_world.json::death_rules（drop_ratio 0.5 / tombstone_recovery_ratio 0.7 / death_causes [threat, cold, hunger] / cause_judge）
##       s0_world.json::home_point（respawn_s 3 / respawn_restore 80/80/100/36.5）
##       project/config/death_panel.txt（line1_death_cause / line2_missing / line3_advice 键名不改 + 映射行 death_by_threat / death_by_cold / death_by_hunger）
## 判定顺序（death_rules.death_causes 顺序 = 死因顺序 threat → cold → hunger）：
##   threat: 死亡瞬间 3 m 内有腐犬 且 近 10 s 受过其伤害（ThreatAI.player_hit_log）
##   cold:   temp < 35.0℃
##   hunger: hunger = 0
## 软核复活：死 → 每种堆叠 floor(数量×0.5) 掉落（0 不掉）→ 其中 floor(掉×0.7) 落死亡点墓碑 loot_drop（可拾回），其余永久损失
##           → 面板显示 → 3 s 后在营地（HOME_POINT）复活，状态 hp80 / hunger80 / stamina100 / temp36.5

const PANEL_CFG_REL := "../config/death_panel.txt"
const PANEL_CFG_FILE := "death_panel.txt"
const PANEL_KEYS := ["line1_death_cause", "line2_missing", "line3_advice"]
const CAUSE_OF_KEY := {"death_by_threat": "threat", "death_by_cold": "cold", "death_by_hunger": "hunger"}
const CAUSE_ORDER_DEFAULT := ["death_by_threat", "death_by_cold", "death_by_hunger"]

# —— 引用（main 装配时注入）——
var tables: GameTables = null
var world: GameWorld = null
var api: EntityAPI = null
var player: PlayerEntity = null
var partner: PartnerEntity = null
var ev0: EventV0 = null
var threat_ai: ThreatAI = null
var input_layer: InputMapLayer = null
var crafting: CraftingModel = null
var ticker: StatusTicker = null
var macro_runner: MacroRunner = null
var hud: S0Hud = null
var panel: DeathPanel = null
var enabled: bool = true

# —— 运行时 ——
var dead: bool = false
var cause: String = ""
var lines: Array = []
var respawn_left_s: float = 0.0
var death_count: int = 0
var restart_count: int = 0
var death_log: Array = []      # 每次死亡：cause/pos/掉落/墓碑/面板三行/复活时刻
var respawn_log: Array = []
var restart_log: Array = []
var panel_map: Dictionary = {}   # death_by_threat → {cause, missing, advice}
var panel_load_note: String = ""
var _cfg: Dictionary = {}
var _last_respawn_left_shown: int = -1

func configure() -> void:
	_load_cfg()
	_load_panel()
	dead = false
	cause = ""
	lines = []
	respawn_left_s = 0.0
	death_log.clear()
	respawn_log.clear()
	restart_log.clear()
	death_count = 0
	restart_count = 0

func _load_cfg() -> void:
	_cfg = world.world_cfg if world != null else {}

func _wcfg(path: Array, fb: Variant) -> Variant:
	var cur: Variant = _cfg
	for k in path:
		if typeof(cur) != TYPE_DICTIONARY or not (cur as Dictionary).has(String(k)):
			return fb
		cur = (cur as Dictionary)[String(k)]
	return cur

func drop_ratio() -> float:
	return float(_wcfg(["death_rules", "drop_ratio"], 0.5))

func tomb_ratio() -> float:
	return float(_wcfg(["death_rules", "tombstone_recovery_ratio"], 0.7))

func respawn_s() -> float:
	return float(_wcfg(["home_point", "respawn_s"], 3.0))

func respawn_restore() -> Dictionary:
	return _wcfg(["home_point", "respawn_restore"], {"hp": 80, "hunger": 80, "stamina": 100, "temp_c": 36.5})

func cause_radius_m() -> float:
	return float(_wcfg(["death_rules", "cause_judge_radius_m"], 3.0))

func hit_window_ms() -> int:
	return int(_wcfg(["death_rules", "cause_judge_hit_window_ms"], 10000))

## 解析 death_panel.txt：三行模板（键名不改）+ 映射表（# death_by_xxx ｜ cause ｜ missing ｜ advice）
func _load_panel() -> void:
	panel_map = {}
	var tpl := {}
	var p := ProcManager.default_project_dir().path_join("config").path_join(PANEL_CFG_FILE)
	if not FileAccess.file_exists(p):
		panel_load_note = "death_panel.txt 缺失：%s" % p
		push_warning("DeathManager: " + panel_load_note)
		return
	for raw in FileAccess.get_file_as_string(p).split("\n"):
		var ln := String(raw).strip_edges()
		if ln == "":
			continue
		if ln.begins_with("#"):
			var body := ln.substr(1).strip_edges()
			if body.begins_with("death_by_"):
				var parts: Array = []
				for seg in body.split("｜"):
					parts.append(String(seg).strip_edges())
				if parts.size() >= 4:
					var ck := String(parts[0])
					panel_map[ck] = {"cause": _strip_prefix(String(parts[1]), "你死了："), "missing": _strip_prefix(String(parts[2]), "当时缺的："), "advice": _strip_prefix(String(parts[3]), "下次：")}
			continue
		var ci := ln.find(":")
		if ci <= 0:
			continue
		var k := ln.substr(0, ci).strip_edges()
		if PANEL_KEYS.has(k):
			tpl[k] = ln.substr(ci + 1).strip_edges()
	panel_map["_tpl"] = tpl
	panel_load_note = "ok (%d 兜底 映射 %d 条)" % [tpl.size(), panel_map.size() - 1] if tpl.size() == 3 else "模板不全（%d/3）" % tpl.size()

func _strip_prefix(s: String, pre: String) -> String:
	return s.substr(pre.length()).strip_edges() if s.begins_with(pre) else s

## 死因映射键（death_by_threat / death_by_cold / death_by_hunger）
func cause_key_of(c: String) -> String:
	for k in CAUSE_OF_KEY.keys():
		if String(CAUSE_OF_KEY[k]) == c:
			return String(k)
	return "death_by_threat"

## 死因判定（顺序：death_rules.death_causes）
func judge_cause() -> String:
	var order: Array = _wcfg(["death_rules", "death_causes"], CAUSE_ORDER_DEFAULT)
	if typeof(order) != TYPE_ARRAY or (order as Array).is_empty():
		order = CAUSE_ORDER_DEFAULT
	for k in (order as Array):
		var ks := String(k)
		var c := String(CAUSE_OF_KEY.get(ks, ""))
		if c == "":
			continue
		if _check_cause(ks, c):
			return c
	# 三者都不满足（hp 被外部清零，非游戏内三条死因）→ 缺省按 hunger 记（工程兜底）
	return "hunger"

func _check_cause(ks: String, c: String) -> bool:
	match c:
		"threat":
			if threat_ai == null or player == null or api == null:
				return false
			var hit: Dictionary = threat_ai.last_player_hit(Time.get_ticks_msec(), hit_window_ms())
			if hit.is_empty():
				return false
			var th: Entity = api.get_entity(String(hit.get("threat_id", "")))
			var th_near := th != null and is_instance_valid(th) and th.pos.distance_to(player.pos) <= cause_radius_m() * EntityAPI.PX_PER_M
			return th_near
		"cold":
			return player != null and float(player.state.get("temp", 36.5)) < (tables.frostbite_below_c() if tables != null else 35.0)
		"hunger":
			return player != null and float(player.state.get("hunger", 1.0)) <= 0.0
	return false

## 面板三行：按 death_panel.txt 模板填 {cause}/{missing}/{advice}
func panel_lines(c: String) -> Array:
	var ck := cause_key_of(c)
	var m: Dictionary = panel_map.get(ck, {})
	var tpl: Dictionary = panel_map.get("_tpl", {})
	if tpl.is_empty():
		tpl = {"line1_death_cause": "你死了：{cause}", "line2_missing": "当时缺的：{missing}", "line3_advice": "下次：{advice}"}
	var out: Array = []
	for k in PANEL_KEYS:
		var s := String((tpl as Dictionary).get(String(k), ""))
		s = s.replace("{cause}", String(m.get("cause", ""))).replace("{missing}", String(m.get("missing", ""))).replace("{advice}", String(m.get("advice", "")))
		out.append(s)
	return out

func is_dead() -> bool:
	return dead

func _process(delta: float) -> void:
	if not enabled or player == null:
		return
	if not dead:
		if float(player.state.get("hp", 100.0)) <= (tables.death_at() if tables != null else 0.0):
			_on_death()
		return
	respawn_left_s = maxf(0.0, respawn_left_s - delta)
	var shown := int(ceil(respawn_left_s))
	if panel != null and (shown != _last_respawn_left_shown or _last_respawn_left_shown < 0):
		_last_respawn_left_shown = shown
		panel.set_respawn_text("%d 秒后在营地复活…" % shown)
	if respawn_left_s <= 0.0:
		respawn()

func _on_death() -> void:
	dead = true
	death_count += 1
	cause = judge_cause()
	lines = panel_lines(cause)
	var dpos: Vector2 = player.pos
	# —— 软核掉落：每种堆叠 floor(数量×0.5)，其中 floor(掉×0.7) 落墓碑，其余永久损失 ——
	var dr := drop_ratio()
	var tr := tomb_ratio()
	var drop_detail := {}
	var tomb := {}
	var perm := {}
	for k in world.bag.keys():
		var key := String(k)
		var cnt := int(world.bag.get(key, 0))
		if cnt <= 0:
			continue
		var lost := int(floor(float(cnt) * dr))
		if lost <= 0:
			continue
		world.bag[key] = cnt - lost
		if int(world.bag[key]) <= 0:
			world.bag_model.bag_order.erase(key)
		var t_n := int(floor(float(lost) * tr))
		var p_n := lost - t_n
		drop_detail[key] = {"before": cnt, "lost": lost, "after": int(world.bag[key]), "tomb": t_n, "permanent": p_n}
		if t_n > 0:
			tomb[key] = t_n
		if p_n > 0:
			perm[key] = p_n
	world.bag_model.add_log.append({"t_ms": Time.get_ticks_msec(), "op": "death_drop", "key": "*", "n": 0, "detail": drop_detail.duplicate(true), "bag_after": world.bag.duplicate()})
	var tomb_rec: Dictionary = world.spawn_tombstone(dpos, tomb, perm) if not tomb.is_empty() else {}
	# —— 死亡态：禁操作 ——
	player.dead = true
	player.cancel_move_target()
	player.clear_action()
	if input_layer != null:
		input_layer.on_death()
	# —— 面板 ——
	respawn_left_s = respawn_s()
	_last_respawn_left_shown = int(ceil(respawn_left_s))
	if panel != null:
		panel.show_panel(lines, cause)
		panel.set_respawn_text("%d 秒后在营地复活…" % _last_respawn_left_shown)
	var rec := {"t_ms": Time.get_ticks_msec(), "n": death_count, "cause": cause, "cause_key": cause_key_of(cause), "pos": [snappedf(dpos.x, 0.1), snappedf(dpos.y, 0.1)], "hp": float(player.state.get("hp", 0.0)), "hunger": float(player.state.get("hunger", 0.0)), "temp": float(player.state.get("temp", 0.0)), "lines": lines.duplicate(), "drop": drop_detail, "tomb": tomb.duplicate(), "tomb_id": String(tomb_rec.get("id", "")), "permanent_lost": perm.duplicate(), "bag_after": world.bag.duplicate(), "respawn_s": respawn_s()}
	death_log.append(rec)
	print("[DeathManager] 死亡 #%d 死因=%s（%s） %s" % [death_count, cause, String(rec["cause_key"]), str(lines)])

## 软核复活：3 s 后回营地，状态按 home_point.respawn_restore（80/80/100/36.5）
func respawn() -> void:
	var rest := respawn_restore()
	player.pos = world.home() if world != null else Vector2(GameWorld.HOME_POINT)
	player.state["hp"] = float(rest.get("hp", 80.0))
	player.state["hunger"] = float(rest.get("hunger", 80.0))
	player.state["stamina"] = float(rest.get("stamina", 100.0))
	player.state["temp"] = float(rest.get("temp_c", 36.5))
	player.dead = false
	player.cancel_move_target()
	player.set_physics_process(true)
	dead = false
	if panel != null:
		panel.hide_panel()
	var rec := {"t_ms": Time.get_ticks_msec(), "n": death_count, "pos": [player.pos.x, player.pos.y], "hp": float(player.state["hp"]), "hunger": float(player.state["hunger"]), "stamina": float(player.state["stamina"]), "temp": float(player.state["temp"]), "after_s": respawn_s()}
	respawn_log.append(rec)
	print("[DeathManager] 复活 #%d → 营地 hp=%.0f hunger=%.0f stamina=%.0f temp=%.1f" % [death_count, float(player.state["hp"]), float(player.state["hunger"]), float(player.state["stamina"]), float(player.state["temp"])])

## F-13 重开一局：全新档全等（实体 22 / t=0 day1 / bag 孢果×2 / 状态初值 / 事件与日志清空）
func restart_new_game(by: String = "restart_btn") -> Dictionary:
	world.reset_world()
	var init_bag: Dictionary = _wcfg(["player", "init_bag"], {"berry": 2})
	world.bag_model.reset_to(init_bag)
	if crafting != null:
		crafting.reset_state()
	if threat_ai != null:
		threat_ai.reset()
	if ev0 != null:
		ev0.restart()
	# 玩家 / 搭子回初值
	var fresh: Dictionary = tables.status_init().duplicate(true)
	for k in fresh.keys():
		player.state[k] = fresh[k]
	player.pos = world.spawn_player if world != null else GameWorld.SPAWN_PLAYER
	player.dead = false
	player.cancel_move_target()
	player.clear_action()
	for k in fresh.keys():
		partner.state[k] = fresh[k]
	partner.pos = world.spawn_partner if world != null else GameWorld.SPAWN_PARTNER
	partner.set_keep_override_px(-1.0)
	# WP9.5：重开一局 → 搭子回松弛跟随带（follow_tight=false、回归滞回复位）
	partner.reset_follow_state()
	partner.set_macro("M_FOLLOW")
	partner.clear_bubble()
	partner.clear_action()
	if macro_runner != null and macro_runner.has_method("reset_for_new_game"):
		macro_runner.reset_for_new_game()
	if input_layer != null and input_layer.has_method("reset_state"):
		input_layer.reset_state()
	if ticker != null:
		var was_enabled := ticker.enabled
		ticker.configure(tables, player, partner, ev0)
		ticker.enabled = was_enabled
	dead = false
	cause = ""
	lines = []
	respawn_left_s = 0.0
	_last_respawn_left_shown = -1
	if panel != null:
		panel.hide_panel()
	restart_count += 1
	var api_count := api.count() if api != null else -1
	var rec := {"t_ms": Time.get_ticks_msec(), "n": restart_count, "by": by, "api_count": api_count, "time_s": snappedf(ev0.time_s, 0.001) if ev0 != null else -1.0, "day_index": (ev0.day_index if ev0 != null else -1), "bag": world.bag.duplicate(), "player_pos": [player.pos.x, player.pos.y], "partner_pos": [partner.pos.x, partner.pos.y], "partner_macro": partner.get_macro(), "player_state": player.state.duplicate()}
	restart_log.append(rec)
	print("[DeathManager] 重开一局 #%d：entities=%d time_s=%.3f day=%d bag=%s" % [restart_count, api_count, (ev0.time_s if ev0 != null else -1.0), (ev0.day_index if ev0 != null else -1), str(world.bag)])
	return rec

func snapshot() -> Dictionary:
	return {"enabled": enabled, "dead": dead, "cause": cause, "lines": lines.duplicate(), "respawn_left_s": snappedf(respawn_left_s, 0.01), "death_count": death_count, "restart_count": restart_count, "panel_load_note": panel_load_note, "death_log": death_log.duplicate(true), "respawn_log": respawn_log.duplicate(true), "restart_log": restart_log.duplicate(true)}