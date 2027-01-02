class_name AiOpsChannel
extends Node
## S0 WP6.5 · D14 AI 玩家专属操作通道（ai_ops）
## 一句话：AI 玩家自己的操作路径，一步直达执行入口 —— 不模拟键鼠、不经过按键映射层、不抢键盘（本文件静态扫描 0 处键鼠注入/按键事件/按键映射类引用）。
##
## 接口：
##   op_execute(op, args)        —— 普通操作：9 白名单动词（复用 SchemaGate.VERBS 同一常量，不另造）+ 目标/类别/距离/体力校验 → 直达世界规则层
##   macro_execute(name, args)   —— 六宏（macros.json 唯一来源）→ 直调 MacroRunner.execute_direct（等价网关接包 → 执行器取包，但不过网关、不进 pending、0 Token）
##   plan_best(goal, args)       —— 最优路径：候选 → 最近可达/最短步 → 输出可直接执行的 plan[{op|macro, args, eta_ms}] + chosen_reason，并记流水
##   ops_log                     —— 操作流水环形缓冲（容量 256 ≥ 200）：{seq, t_ms, op, target, result, ms, src, note}
##
## 日志：framework_log 11 字段不变 → evt=action actor=partner target=<实体 id / 宏名> src=macro（宏类）| rule（普通操作类）tok_in=0 tok_out=0
##       （log_writer schema 不允许附加自定义键 → 不加 path 键；来源在 ops_log 与本文件 action_rows 镜像里带 path=ai_ops，回执 §6 已记）

signal op_done(entry: Dictionary)

const OPS_LOG_CAP := 256
const PATH_NAME := "ai_ops"
## WP7 · G 吹哨召回（GLM《S0 操作规范 v1》：whistle = M_FOLLOW 直连）：
##   气泡文案只来自 pool_sentences.json —— 若 GLM 已补「whistle」场景（或「recall」）就用它；否则走池里现有「idle」兜底（不硬编码「来了！」）
const WHISTLE_SCENE_CANDIDATES: Array = ["whistle", "recall", "idle"]
const WHISTLE_BUBBLE_MS := 1800
## WP9.5（GLM 回执 58 ①）：吹哨 = 软召回 —— 决策表固定优先级危机 > 力竭 > 手上有活 > 太远 > 接受；合法拒绝原因键
const WHISTLE_LEGAL_REASONS: Array = ["crisis", "stamina", "busy", "far"]
## 决策表序 3「手上有活」：宏 ∈ {M_GATHER, M_FEED, M_RETURN} 且 active_job_intent 非空 → 拒 busy
const WHISTLE_BUSY_MACROS: Array = ["M_GATHER", "M_FEED", "M_RETURN"]

var gateway: ModelGateway = null
var runner: MacroRunner = null
var partner: PartnerEntity = null
var player: Entity = null
var api: EntityAPI = null
var world: GameWorld = null
var log_writer: FrameworkLogWriter = null
var tables: GameTables = null
var project_dir: String = ""

var parse_errors: Array = []
var ops_log: Array = []
var action_rows: Array = []       # 本通道写出的 evt=action 行镜像（含 path=ai_ops）
var last_result: Dictionary = {}
var _seq: int = 0
var _speak_cursor: Dictionary = {}
var pool_scenes: Dictionary = {}
## WP9.5（GLM 回执 58 ①）：吹哨软召回状态 —— 5 s 合并窗锚点（上次新事件时刻）、合并计数、原因文本（event_v0.json::fallback.whistle_reject_text）、危机窗口来源
var _last_whistle_ms: int = -1
var _whistle_merged_count: int = 0
var _whistle_reject_texts: Dictionary = {}
var event_v0: EventV0 = null

func configure(p_gateway: ModelGateway, p_runner: MacroRunner, p_partner: PartnerEntity, p_player: Entity, p_api: EntityAPI, p_world: GameWorld, p_log: FrameworkLogWriter, p_tables: GameTables = null, p_project_dir: String = "") -> bool:
	gateway = p_gateway
	runner = p_runner
	partner = p_partner
	player = p_player
	api = p_api
	world = p_world
	log_writer = p_log
	tables = p_tables if p_tables != null else GameTables.get_shared()
	project_dir = p_project_dir if p_project_dir != "" else ProcManager.default_project_dir()
	parse_errors = []
	ops_log = []
	action_rows = []
	last_result = {}
	_seq = 0
	_speak_cursor = {}
	pool_scenes = {}
	_last_whistle_ms = -1
	_whistle_merged_count = 0
	_whistle_reject_texts = {}
	if runner == null:
		parse_errors.append("MacroRunner 未接线")
	elif runner.macro_names().is_empty():
		parse_errors.append("macros.json 六宏未加载")
	if api == null:
		parse_errors.append("EntityAPI 未接线")
	if partner == null:
		parse_errors.append("partner 未接线")
	if SchemaGate.VERBS.size() != 9:
		parse_errors.append("SchemaGate.VERBS 应为 9 个动词（实际 %d）" % SchemaGate.VERBS.size())
	var pp := project_dir.path_join("config").path_join("pool_sentences.json")
	if FileAccess.file_exists(pp):
		var pv: Variant = JSON.parse_string(FileAccess.get_file_as_string(pp))
		if typeof(pv) == TYPE_DICTIONARY and typeof((pv as Dictionary).get("scenes", null)) == TYPE_DICTIONARY:
			pool_scenes = (pv as Dictionary)["scenes"]
	else:
		parse_errors.append("pool_sentences.json 不存在：%s" % pp)
	# WP9.5：吹哨拒绝原因文本（工程自持，不写进代码）← event_v0.json::fallback.whistle_reject_text
	var ep := project_dir.path_join("config").path_join("event_v0.json")
	if FileAccess.file_exists(ep):
		var evv: Variant = JSON.parse_string(FileAccess.get_file_as_string(ep))
		if typeof(evv) == TYPE_DICTIONARY and typeof((evv as Dictionary).get("fallback", null)) == TYPE_DICTIONARY:
			var wrt: Variant = ((evv as Dictionary)["fallback"] as Dictionary).get("whistle_reject_text", null)
			if typeof(wrt) == TYPE_DICTIONARY:
				_whistle_reject_texts = {}
				for rk in WHISTLE_LEGAL_REASONS:
					var tv := String((wrt as Dictionary).get(String(rk), ""))
					if tv == "":
						parse_errors.append("event_v0.json::fallback.whistle_reject_text 缺原因文本：%s" % String(rk))
					else:
						_whistle_reject_texts[String(rk)] = tv
	else:
		parse_errors.append("event_v0.json 不存在：%s" % ep)
	return parse_errors.is_empty()

func _tbl() -> GameTables:
	return tables if tables != null else GameTables.get_shared()

func _verb_spec(op: String) -> Dictionary:
	if gateway != null and is_instance_valid(gateway) and gateway.gate != null:
		var verbs: Dictionary = gateway.gate.cfg.get("verbs", {})
		if typeof(verbs.get(op, null)) == TYPE_DICTIONARY:
			return verbs[op]
	# 网关未接线时的最小校验规格（动词表仍以 SchemaGate.VERBS 为准）
	if op == "wait" or op == "speak_pool":
		return {"target": "forbidden", "target_kind": [], "max_dist_m": 0.0}
	return {"target": "required", "target_kind": ["any"], "max_dist_m": 0.0}

# ================================================================== 普通操作：9 动词

## op: SchemaGate.VERBS 之一；args: {target?: 实体 id, point?: [x,y]|Vector2, item?: "berry", scene?: "idle", ...}
## 返回 {ok, op, target, result, reason, text, ms, src, seq, extra}
func op_execute(op: String, args: Dictionary = {}) -> Dictionary:
	var t0 := Time.get_ticks_msec()
	var tid := String(args.get("target", ""))
	var label := tid if tid != "" else op
	var reject_reason := ""
	var reject_text := ""
	var note := ""
	var extra: Dictionary = {}
	if not SchemaGate.VERBS.has(op):
		reject_reason = "R_ENUM_VERB"
		reject_text = "动词不在 9 白名单：%s" % op
	else:
		var spec := _verb_spec(op)
		var tmode := String(spec.get("target", "required"))
		var ent: Entity = null
		var point_move := op == "move_to" and (args.has("point") or args.has("target") == false)
		if tmode == "required" and tid == "" and not point_move:
			reject_reason = "R_TARGET_REQUIRED"
			reject_text = "verb=%s 需要 target" % op
		elif tmode == "forbidden" and tid != "":
			reject_reason = "R_RULE_TARGET_FORBIDDEN"
			reject_text = "verb=%s 不允许带 target（实际 %s）" % [op, tid]
		elif tid != "":
			ent = api.get_entity(tid) if api != null else null
			if ent == null or not is_instance_valid(ent):
				reject_reason = "R_TARGET_NOT_FOUND"
				reject_text = "目标实体不存在：%s" % tid
		if reject_reason == "" and ent != null:
			var kinds: Array = (spec.get("target_kind", []) as Array).duplicate()
			# AI 通道无 intent 上下文：把 target_kind_by_intent 的类别并入允许集（如 interact 对 player = 投喂 M_FEED 语义）
			var by_i: Variant = spec.get("target_kind_by_intent", null)
			if typeof(by_i) == TYPE_DICTIONARY:
				for k in (by_i as Dictionary).keys():
					for kk in ((by_i as Dictionary)[k] as Array):
						if not kinds.has(kk):
							kinds.append(kk)
			if not (kinds.is_empty() or kinds.has("any") or kinds.has(ent.entity_kind)):
				reject_reason = "R_RULE_TARGET_KIND"
				reject_text = "verb=%s 不允许目标 %s（kind=%s，允许 %s）" % [op, tid, ent.entity_kind, str(kinds)]
			elif float(spec.get("max_dist_m", 0.0)) > 0.0 and partner != null:
				var d_m: float = partner.pos.distance_to(ent.pos) / EntityAPI.PX_PER_M
				var max_m := float(spec.get("max_dist_m", 0.0))
				if d_m > max_m + 0.0001:
					reject_reason = "R_RULE_TOO_FAR"
					reject_text = "verb=%s 目标 %s 距搭子 %.2f m > %.2f m" % [op, tid, d_m, max_m]
		if reject_reason == "":
			match op:
				"move_to":
					var point := Vector2.INF
					if ent != null:
						point = ent.pos
					elif typeof(args.get("point", null)) == TYPE_VECTOR2:
						point = args["point"]
					elif typeof(args.get("point", null)) == TYPE_ARRAY and (args["point"] as Array).size() >= 2:
						point = Vector2(float(args["point"][0]), float(args["point"][1]))
					if point == Vector2.INF:
						reject_reason = "R_TARGET_REQUIRED"
						reject_text = "move_to 需要 target（实体 id）或 point([x,y])"
					else:
						if api != null:
							point = api.clamp_to_walkable(point)
						if runner != null:
							runner.abort_direct("ai_ops_move_to", "superseded_by_ai_ops:move_to")
						# WP9.5：点地 move_to → 清收紧标志（回松弛带）
						partner.set_follow_tight(false)
						partner.direct_move_to(point, 24.0 if ent != null else 12.0)   # entity → 24 px（0.75 m）；地面点 → 12 px（≤0.5 m 到位判据）
						var dd := point - partner.pos
						if dd.length() > 0.5:
							partner.facing = dd.normalized()
							partner.queue_redraw()
						label = tid if tid != "" else "point(%.0f,%.0f)" % [point.x, point.y]
						note = "直连移动 → (%.0f, %.0f)（move_to 动词，不新增宏；距 %.2f m）" % [point.x, point.y, partner.pos.distance_to(point) / EntityAPI.PX_PER_M]
						extra = {"point": [snappedf(point.x, 0.1), snappedf(point.y, 0.1)]}
				"wait":
					partner.set_action("wait")
					label = "wait"
					note = "wait（原地等待）"
				"speak_pool":
					var scene := String(args.get("scene", "idle"))
					var arr: Array = pool_scenes.get(scene, []) if typeof(pool_scenes.get(scene, null)) == TYPE_ARRAY else []
					if arr.is_empty():
						reject_reason = "R_ENUM_POOL_SCENE"
						reject_text = "speak_pool 场景不在短句池：%s" % scene
					else:
						var cur := int(_speak_cursor.get(scene, 0))
						var text := String(arr[cur % arr.size()])
						_speak_cursor[scene] = (cur + 1) % arr.size()
						partner.set_bubble(text, 1800, "ai_ops:speak_pool")
						label = scene
						note = "speak_pool(%s)：%s" % [scene, text]
				"interact":
					if ent.entity_kind == "resource":
						var cr: Dictionary = _tbl().apply_stamina_cost(partner.state, "gather")
						if not bool(cr.get("ok", true)):
							reject_reason = "stamina_blocked"
							reject_text = "%s（体力 %.1f < %s，gather 被拒）" % [String(cr.get("feedback", "体力不够")), float(cr.get("stamina_after", 0.0)), str(_tbl().stamina_block_below())]
							extra = cr
						else:
							partner.set_action("interact", tid, {})
							var res: Dictionary = world.apply_interact(tid, 1, "partner")   # WP9 批 1 · F-14 同源入包
							extra = {"ok": bool(res.get("ok", false)), "depleted": bool(res.get("depleted", false)), "stamina": cr}
							if bool(res.get("ok", false)):
								note = String(res.get("text", ""))
							else:
								reject_reason = "R_WORLD_REJECT"
								reject_text = String(res.get("text", ""))
					elif ent.entity_kind == "player":
						# interact(player, item) = 投喂（同 M_FEED 语义）：吃/投喂同一函数同一表
						var item := String(args.get("item", "berry"))
						var er: Dictionary = _tbl().eat_food(player.state, world.bag, item)
						extra = er.duplicate(true)
						if bool(er.get("ok", false)):
							partner.set_action("interact", tid, {"item": item})
							note = String(er.get("text", ""))
						else:
							reject_reason = "no_food"
							reject_text = String(er.get("text", ""))
					else:
						reject_reason = "R_RULE_TARGET_KIND"
						reject_text = "interact 不支持目标 kind=%s" % ent.entity_kind
				"attack":
					var cr2: Dictionary = _tbl().apply_stamina_cost(partner.state, "attack")
					if not bool(cr2.get("ok", true)):
						reject_reason = "stamina_blocked"
						reject_text = "%s（体力 %.1f < %s，attack 被拒）" % [String(cr2.get("feedback", "体力不够")), float(cr2.get("stamina_after", 0.0)), str(_tbl().stamina_block_below())]
						extra = cr2
					else:
						var dmg: float = _tbl().partner_attack_damage()
						partner.set_action("attack", tid, {"damage": dmg})
						var res2: Dictionary = world.apply_attack(tid, dmg)
						extra = {"ok": bool(res2.get("ok", false)), "depleted": bool(res2.get("depleted", false)), "damage": dmg, "stamina": cr2}
						if bool(res2.get("ok", false)):
							note = String(res2.get("text", ""))
						else:
							reject_reason = "R_WORLD_REJECT"
							reject_text = String(res2.get("text", ""))
				"pickup":
					partner.set_action("pickup", tid)
					var res3: Dictionary = world.apply_pickup(tid)
					extra = {"ok": bool(res3.get("ok", false)), "depleted": bool(res3.get("depleted", false))}
					if bool(res3.get("ok", false)):
						note = String(res3.get("text", ""))
					else:
						reject_reason = "R_WORLD_REJECT"
						reject_text = String(res3.get("text", ""))
				"equip", "place", "drop":
					# S0 世界层没有装备/放置/丢弃效果系统：白名单+目标+距离校验已通过，但不伪造世界状态 → 如实 reject 并记原因
					reject_reason = "verb_no_world_effect_s0"
					reject_text = "S0 世界层无 %s 效果（动词白名单/目标/距离已通过；不伪造世界状态）" % op
	var result := "ok" if reject_reason == "" else "reject"
	var text := note if reject_reason == "" else reject_text
	var ms := Time.get_ticks_msec() - t0
	# framework_log：evt=action actor=partner target=<实体 id|null> src=rule tok 0/0
	var log_target := tid if tid != "" else ""
	_write_action_row(log_target, "rule", ms, result, op)
	var entry := _push_log(op, label, result, ms, "rule", text)
	entry["reason"] = reject_reason
	entry["path"] = PATH_NAME
	var out := {"ok": result == "ok", "op": op, "target": label, "result": result, "reason": reject_reason, "text": text, "ms": ms, "src": "rule", "seq": int(entry["seq"]), "extra": extra}
	last_result = out
	op_done.emit(entry)
	return out

# ================================================================== 六宏直连（直调 MacroRunner 执行入口）

## name: macros.json 六宏之一；args: {target?: 实体 id, src?: "macro"|"rule", where?: 来源标签, preempt_reason?: ...}
## 返回 {ok, macro, target, result, reason, text, ms, src, seq, extra}
func macro_execute(name: String, args: Dictionary = {}) -> Dictionary:
	var t0 := Time.get_ticks_msec()
	var src := String(args.get("src", "macro"))
	var where := String(args.get("where", "ai_ops_macro"))
	var tid := String(args.get("target", ""))
	var label := name
	var reject_reason := ""
	var reject_text := ""
	var note := ""
	var actions: Array = []
	var extra: Dictionary = {}
	if runner == null:
		reject_reason = "runner_missing"
		reject_text = "MacroRunner 未接线"
	elif not runner.macro_names().has(name):
		reject_reason = "R_ENUM_INTENT_UNKNOWN_MACRO"
		reject_text = "宏不在 macros.json 六宏内：%s" % name
	else:
		match name:
			"M_GATHER":
				var ent: Entity = api.get_entity(tid) if (api != null and tid != "") else null
				if ent == null or not is_instance_valid(ent):
					reject_reason = "R_TARGET_NOT_FOUND"
					reject_text = "M_GATHER 需要 target（资源节点 id）"
				elif ent.entity_kind != "resource":
					reject_reason = "R_RULE_TARGET_KIND"
					reject_text = "M_GATHER 目标须为 resource（实际 kind=%s）" % ent.entity_kind
				else:
					actions = [{"verb": "move_to", "target": tid, "arg": {}}, {"verb": "interact", "target": tid, "arg": {}}]
					label = tid
			"M_ATTACK":
				var ent2: Entity = api.get_entity(tid) if (api != null and tid != "") else null
				if ent2 == null or not is_instance_valid(ent2):
					reject_reason = "R_TARGET_NOT_FOUND"
					reject_text = "M_ATTACK 需要 target（threat 实体 id）"
				elif ent2.entity_kind != "threat":
					reject_reason = "R_RULE_TARGET_KIND"
					reject_text = "M_ATTACK 目标须为 threat（实际 kind=%s）" % ent2.entity_kind
				else:
					actions = [{"verb": "move_to", "target": tid, "arg": {}}, {"verb": "attack", "target": tid, "arg": {}}]
					label = tid
			"M_FEED":
				tid = String(player.id) if player != null else "player_01"
				actions = [{"verb": "move_to", "target": tid, "arg": {}}, {"verb": "interact", "target": tid, "arg": {"item": "berry"}}]
				label = tid
			"M_RETURN":
				tid = "home_point"
				actions = [{"verb": "move_to", "target": "home_point", "arg": {}}]
				label = "home_point"
			"M_FOLLOW", "M_HOLD":
				actions = []
				tid = ""
				label = name
			_:
				reject_reason = "R_ENUM_INTENT_UNKNOWN_MACRO"
				reject_text = "宏不在 macros.json 六宏内：%s" % name
	if reject_reason == "":
		var res: Dictionary = runner.execute_direct(name, actions, {"src": src, "where": where, "preempt_reason": String(args.get("preempt_reason", "superseded_by_direct:%s" % where))})
		extra = res
		if not bool(res.get("ok", true)):
			reject_reason = "runner_reject"
			reject_text = "runner 接包即补偿结束（%s）" % String(res.get("reason", ""))
		else:
			# WP9.5：Q 轮盘「跟随」→ 收紧跟随（tight）；其余宏（待命/回营/采集/迎战/喂食）→ 清收紧（回松弛带）
			if partner != null and is_instance_valid(partner):
				partner.set_follow_tight(name == "M_FOLLOW")
			note = "直连宏 %s → MacroRunner.execute_direct（不过网关、0 Token；job_seq=%d）" % [name, int(res.get("job_seq", -1))]
	var result := "ok" if reject_reason == "" else "reject"
	var text := note if reject_reason == "" else reject_text
	var ms := Time.get_ticks_msec() - t0
	var log_target := tid if tid != "" else name
	_write_action_row(log_target, src, ms, result, name)
	var entry := _push_log(name, label, result, ms, src, text)
	entry["reason"] = reject_reason
	entry["path"] = PATH_NAME
	var out := {"ok": result == "ok", "macro": name, "target": label, "result": result, "reason": reject_reason, "text": text, "ms": ms, "src": src, "seq": int(entry["seq"]), "extra": extra}
	last_result = out
	op_done.emit(entry)
	return out

# ================================================================== WP9.5 · G 吹哨 = 软召回（GLM 回执 58 ①）

## 重开一局 / 新档：复位吹哨合并窗与合并计数
func reset_whistle_state() -> void:
	_last_whistle_ms = -1
	_whistle_merged_count = 0

## 危机判定（决策表序 1）：threat_touch 窗口激活 或 搭子正处 M_ATTACK 且锁定威胁存活
func _crisis_active() -> bool:
	if event_v0 != null and is_instance_valid(event_v0) and event_v0.is_threat_touch_window():
		return true
	if partner == null or not is_instance_valid(partner) or api == null:
		return false
	if String(partner.get_macro()) != "M_ATTACK":
		return false
	var tid := ""
	if runner != null and is_instance_valid(runner) and runner.active_job_intent() == "M_ATTACK":
		tid = runner.active_job_target()
	if tid == "":
		tid = String(partner.get_action_target())
	if tid == "" and partner._point_target != null and is_instance_valid(partner._point_target):
		tid = String(partner._point_target.id)
	if tid == "":
		return false
	var ent: Entity = api.get_entity(tid)
	return ent != null and is_instance_valid(ent) and String(ent.entity_kind) == "threat" and ent.is_alive()

## G 吹哨软召回（GLM 回执 58 ①，S0 即改；0 Token、不过模型）：
##   ① 200 ms 反应照旧（转向玩家 + 应哨池句气泡，接受/拒绝都先有）；
##   ② 5 s 合并窗（whistle.merge_window_ms）：距上次新事件 < 窗内 → 同一事件：不重决策/不改宏/不打断/不重起气泡，ops_log 记 merged；
##   ③ 同步决策（实测 decision_ms ≤ whistle.decision_window_ms 3000），优先级定死：
##        ① crisis（threat_touch 窗口激活 或 M_ATTACK 锁定威胁存活）② stamina（< stop_work_below_points 25）
##        ③ busy（宏 ∈ {M_GATHER,M_FEED,M_RETURN} 且 active_job_intent 非空）④ far（dist > whistle.reject_far_m 16 m）
##        ⑤ 其余 → 接受：execute_direct("M_FOLLOW", where="whistle_soft", preempt_reason="whistle_accept") + 置 tight 跟随
##   ④ 拒绝：不改宏 / 不打断 / 不动 pending；ops_log result=reject + reason + reason_text（= event_v0.json::fallback.whistle_reject_text[reason]，禁无原因拒绝）；
##      气泡 应哨句 → 原因句（source whistle_reject:<reason>）；out.ok=false。
## 返回 {ok, op:"whistle", macro, target:"M_FOLLOW", result:"ok"|"reject"|"merged", reason, reason_text, decision_ms, merged, merged_count, tight, text, ms, src, seq, bubble_text, bubble_scene, bubble_ms, extra}
func whistle_recall(args: Dictionary = {}) -> Dictionary:
	var t0 := Time.get_ticks_msec()
	var tbl := _tbl()
	var merge_ms := tbl.partner_whistle_merge_window_ms()
	var far_px := tbl.partner_whistle_reject_far_m() * EntityAPI.PX_PER_M
	# —— 合并窗：距上次新事件 < merge_window_ms → 同一事件（不重新决策 / 不改宏 / 不打断 / 不重起气泡 / 不重复 execute_direct）
	if _last_whistle_ms >= 0 and float(t0 - _last_whistle_ms) < merge_ms:
		_whistle_merged_count += 1
		var cur_macro := String(partner.get_macro()) if (partner != null and is_instance_valid(partner)) else ""
		var cur_tight := partner.is_follow_tight() if (partner != null and is_instance_valid(partner)) else false
		var mtext := "吹哨合并（距上次哨 %d ms < %s ms）→ 同一事件：不重决策 / 不改宏 / 不打断 / 不重起气泡（merged #%d）" % [t0 - _last_whistle_ms, str(merge_ms), _whistle_merged_count]
		var m_entry := _push_log("whistle", "M_FOLLOW", "merged", 0, "rule", mtext)
		m_entry["reason"] = ""
		m_entry["reason_text"] = ""
		m_entry["decision_ms"] = 0
		m_entry["merged"] = true
		m_entry["merged_count"] = _whistle_merged_count
		m_entry["macro"] = cur_macro
		m_entry["tight"] = cur_tight
		m_entry["via"] = String(args.get("via", "key_G"))
		m_entry["bubble_text"] = ""
		m_entry["bubble_scene"] = ""
		m_entry["bubble_ms"] = WHISTLE_BUBBLE_MS
		var m_out := {"ok": true, "op": "whistle", "macro": cur_macro, "target": "M_FOLLOW", "result": "merged", "reason": "", "reason_text": "", "decision_ms": 0, "merged": true, "merged_count": _whistle_merged_count, "tight": cur_tight, "text": mtext, "ms": 0, "src": "rule", "seq": int(m_entry["seq"]), "bubble_text": "", "bubble_scene": "", "bubble_ms": WHISTLE_BUBBLE_MS, "extra": {}}
		last_result = m_out
		return m_out
	# —— 新事件：锚定合并窗
	_last_whistle_ms = t0
	_whistle_merged_count = 0
	# ① 200 ms 反应先行：应哨池句（whistle→recall→idle）+ 转向玩家（接受 / 拒绝都先有）
	var scene := ""
	var btxt := ""
	for sc in WHISTLE_SCENE_CANDIDATES:
		var arr: Variant = pool_scenes.get(String(sc), null)
		if typeof(arr) == TYPE_ARRAY and not (arr as Array).is_empty():
			scene = String(sc)
			var a: Array = arr
			var cur := int(_speak_cursor.get(scene, 0))
			btxt = String(a[cur % a.size()])
			_speak_cursor[scene] = (cur + 1) % a.size()
			break
	if player != null and partner != null and is_instance_valid(player) and is_instance_valid(partner):
		var d: Vector2 = player.pos - partner.pos
		if d.length() > 0.5:
			partner.facing = d.normalized()
			partner.queue_redraw()
	if btxt != "" and partner != null and is_instance_valid(partner):
		partner.set_bubble(btxt, WHISTLE_BUBBLE_MS, "whistle:" + scene)
	# ② 同步决策（优先级定死：危机 → 力竭 → 手上有活 → 太远 → 接受）
	var reason := ""
	var reject_text := ""
	if scene == "" or btxt == "":
		reason = "R_ENUM_POOL_SCENE"
		reject_text = "短句池无 whistle/recall/idle 任一场景 → 不硬编码气泡，拒绝吹哨"
	elif runner == null:
		reason = "runner_missing"
		reject_text = "MacroRunner 未接线"
	elif _crisis_active():
		reason = "crisis"
	elif float(partner.state.get("stamina", tbl.stat_max("stamina"))) < tbl.partner_stop_work_below():
		reason = "stamina"
	elif WHISTLE_BUSY_MACROS.has(String(partner.get_macro())) and runner.active_job_intent() != "":
		reason = "busy"
	elif player != null and is_instance_valid(player) and partner != null and is_instance_valid(partner) and partner.pos.distance_to(player.pos) > far_px:
		reason = "far"
	var extra: Dictionary = {}
	var reason_text := ""
	var tight_after := false
	if reason == "":
		# ⑤ 接受：软召回 —— 切 M_FOLLOW（where=whistle_soft）+ 置收紧跟随（keep tight_keep_m 2.5 m）
		extra = runner.execute_direct("M_FOLLOW", [], {"src": "rule", "where": "whistle_soft", "preempt_reason": "whistle_accept"})
		if not bool(extra.get("ok", true)):
			reason = "runner_reject"
			reject_text = "runner 接包即补偿结束（%s）" % String(extra.get("reason", ""))
		else:
			partner.set_follow_tight(true)
			tight_after = true
	if reason != "":
		# ④ 拒绝：不 execute_direct / 不改宏 / 不打断 / 不动 gateway.pending；原因文本必填（禁无原因拒绝）
		if WHISTLE_LEGAL_REASONS.has(reason):
			reason_text = String(_whistle_reject_texts.get(reason, ""))
			if reason_text == "":
				reason_text = reason
			if partner != null and is_instance_valid(partner):
				partner.set_bubble(reason_text, WHISTLE_BUBBLE_MS, "whistle_reject:" + reason)
		else:
			reason_text = reject_text
	var decision_ms := Time.get_ticks_msec() - t0
	var result := "ok" if reason == "" else "reject"
	var macro_now := String(partner.get_macro()) if (partner != null and is_instance_valid(partner)) else ""
	var text := ""
	if result == "ok":
		text = "吹哨软召回 → 接受 M_FOLLOW + 收紧跟随（气泡「%s」取自池 scene=%s ｜ job_seq=%d ｜ decision_ms=%d）" % [btxt, scene, int(extra.get("job_seq", -1)), decision_ms]
	else:
		text = "吹哨被拒（%s）：%s ｜ decision_ms=%d" % [reason, reason_text, decision_ms]
	_write_action_row("M_FOLLOW", "rule", decision_ms, result, "whistle")
	var entry := _push_log("whistle", "M_FOLLOW", result, decision_ms, "rule", text)
	entry["reason"] = reason
	entry["reason_text"] = reason_text
	entry["decision_ms"] = decision_ms
	entry["merged"] = false
	entry["merged_count"] = 0
	entry["macro"] = macro_now if result == "reject" else "M_FOLLOW"
	entry["tight"] = tight_after if result == "ok" else (partner.is_follow_tight() if (partner != null and is_instance_valid(partner)) else false)
	entry["path"] = PATH_NAME
	entry["via"] = String(args.get("via", "key_G"))
	# WP8：op_done 订阅者（Aliveness）需要知道 L0 气泡句/场景（接受=应哨句；拒绝=原因句）与 reason 以记 reflex_slot + 派发 L1 真话
	entry["bubble_text"] = btxt if result == "ok" else reason_text
	entry["bubble_scene"] = scene
	entry["bubble_ms"] = WHISTLE_BUBBLE_MS
	var out := {"ok": result == "ok", "op": "whistle", "macro": (macro_now if result == "reject" else "M_FOLLOW"), "target": "M_FOLLOW", "result": result, "reason": reason, "reason_text": reason_text, "decision_ms": decision_ms, "merged": false, "merged_count": 0, "tight": bool(entry["tight"]), "text": text, "ms": decision_ms, "src": "rule", "seq": int(entry["seq"]), "bubble_text": String(entry["bubble_text"]), "bubble_scene": scene, "bubble_ms": WHISTLE_BUBBLE_MS, "extra": extra}
	last_result = out
	op_done.emit(entry)
	return out

# ================================================================== 最优路径（plan_best）

## goal: gather_nearest（args.sub: "tree"/"rock"/"grass"/"berry"/"any"）｜ attack_nearest ｜ return_home ｜ feed ｜ water_nearest ｜ move_to_point（args.point）
## args: {execute?: bool = true, ...}；返回 {ok, goal, plan:[{op|macro, args, eta_ms}], chosen_reason, target, result, reason, text, ms, src, steps_executed}
func plan_best(goal: String, args: Dictionary = {}) -> Dictionary:
	var t0 := Time.get_ticks_msec()
	var do_exec := bool(args.get("execute", true))
	var plan: Array = []
	var chosen := ""
	var target_label := ""
	var reason := ""
	var text := ""
	# S0 数据分离：搭子移速读表（s0_status.json::movement.partner_px_s=110，原 PartnerEntity.SPEED 220/200 作废）
	var tbl_spd: GameTables = tables if tables != null else GameTables.get_shared()
	var speed := maxf(1.0, tbl_spd.movement_px_s("partner"))
	var ppos: Vector2 = partner.pos if partner != null else Vector2.ZERO
	match goal:
		"gather_nearest":
			var sub := String(args.get("sub", "any"))
			var pick := _pick_nearest(["resource"], sub)
			if pick.is_empty():
				reason = "no_target"
				text = "世界里没有可用 resource（sub=%s）" % sub
			else:
				var id := String(pick["id"])
				var dist_px := float(pick["dist_px"])
				var travel := int(round(dist_px / speed * 1000.0))
				var work := _gather_work_ms(int(pick.get("remaining", 2)))
				plan.append({"macro": "M_GATHER", "args": {"target": id}, "eta_ms": travel + work, "eta_detail": {"travel_ms": travel, "work_ms": work}})
				target_label = id
				chosen = "最近可达：%s（sub=%s）距搭子 %.2f m ｜ 候选 %d 个（次近 %s %.2f m）｜ 1 步最短：M_GATHER = move_to + interact×N + pickup（不自造路线）" % [id, String(pick.get("sub", "")), dist_px / EntityAPI.PX_PER_M, int(pick.get("cand_n", 0)), String(pick.get("second_id", "—")), float(pick.get("second_dist_m", -1.0))]
		"attack_nearest":
			var pick2 := _pick_nearest(["threat"], "any")
			if pick2.is_empty():
				reason = "no_target"
				text = "世界里没有 threat 可迎战"
			else:
				var id2 := String(pick2["id"])
				var dist_px2 := float(pick2["dist_px"])
				var travel2 := int(round(maxf(0.0, dist_px2 - 1.6 * EntityAPI.PX_PER_M) / speed * 1000.0))
				var hp := float(pick2.get("hp", 60.0))
				var hits := int(ceil(hp / maxf(1.0, _tbl().partner_attack_damage())))
				var work2 := hits * 900
				plan.append({"macro": "M_ATTACK", "args": {"target": id2}, "eta_ms": travel2 + work2, "eta_detail": {"travel_ms": travel2, "work_ms": work2, "hits": hits}})
				target_label = id2
				chosen = "最近威胁：%s 距搭子 %.2f m ｜ 候选 %d 个（次近 %s）｜ 1 步最短：M_ATTACK（内含 move_to keep 1.6 m + attack×%d，单刀 %s，8 m 追击上限生效）" % [id2, dist_px2 / EntityAPI.PX_PER_M, int(pick2.get("cand_n", 0)), String(pick2.get("second_id", "—")), hits, str(_tbl().partner_attack_damage())]
		"return_home":
			var home: Vector2 = world.home() if world != null else Vector2(520.0, 548.0)
			var dh := ppos.distance_to(home)
			var travel3 := int(round(maxf(0.0, dh - 24.0) / speed * 1000.0))
			plan.append({"macro": "M_RETURN", "args": {}, "eta_ms": travel3, "eta_detail": {"travel_ms": travel3}})
			target_label = "home_point"
			chosen = "固定回营点 HOME_POINT(%.0f,%.0f) 距搭子 %.2f m ｜ 1 步最短：M_RETURN（move_to(home_point) keep 24px → wait）" % [home.x, home.y, dh / EntityAPI.PX_PER_M]
		"feed":
			if world == null or int(world.bag.get("berry", 0)) < 1:
				reason = "no_food"
				text = "背包无 berry（M_FEED 接包即 COMP_NO_FOOD，不假装喂了）"
			else:
				var ppos2: Vector2 = player.pos if player != null else ppos
				var dp := ppos.distance_to(ppos2)
				var travel4 := int(round(maxf(0.0, dp - 1.2 * EntityAPI.PX_PER_M) / speed * 1000.0))
				plan.append({"macro": "M_FEED", "args": {"target": "player_01"}, "eta_ms": travel4 + 1500, "eta_detail": {"travel_ms": travel4, "feed_ms": 1500}})
				target_label = "player_01"
				chosen = "玩家距搭子 %.2f m ｜ 背包 berry×%d ｜ 1 步最短：M_FEED（move_to(player) keep 1.2 m → interact(food) 1.5 s → 玩家 hunger +%s）" % [dp / EntityAPI.PX_PER_M, int(world.bag.get("berry", 0)), str(_tbl().feed_hunger_gain())]
		"water_nearest":
			var pick3 := _pick_nearest(["water", "water_source"], "any")
			if pick3.is_empty():
				reason = "no_target"
				text = "S0 世界（world.gd::LAYOUT）没有 kind=water/water_source 水源实体 → 无从规划（如实 no_target，不造假目标）"
			else:
				var id3 := String(pick3["id"])
				var travel5 := int(round(float(pick3["dist_px"]) / speed * 1000.0))
				plan.append({"op": "move_to", "args": {"target": id3}, "eta_ms": travel5, "eta_detail": {"travel_ms": travel5}})
				target_label = id3
				chosen = "最近水源：%s 距搭子 %.2f m ｜ 1 步最短：move_to 动词直连" % [id3, float(pick3["dist_px"]) / EntityAPI.PX_PER_M]
		"move_to_point":
			var pv: Variant = args.get("point", null)
			var pt := Vector2.INF
			if typeof(pv) == TYPE_VECTOR2:
				pt = pv
			elif typeof(pv) == TYPE_ARRAY and (pv as Array).size() >= 2:
				pt = Vector2(float(pv[0]), float(pv[1]))
			if pt == Vector2.INF:
				reason = "R_TARGET_REQUIRED"
				text = "move_to_point 需要 args.point=[x,y]"
			else:
				if api != null:
					pt = api.clamp_to_walkable(pt)
				var travel6 := int(round(ppos.distance_to(pt) / speed * 1000.0))
				plan.append({"op": "move_to", "args": {"point": [pt.x, pt.y]}, "eta_ms": travel6, "eta_detail": {"travel_ms": travel6}})
				target_label = "point(%.0f,%.0f)" % [pt.x, pt.y]
				chosen = "地面点 (%.0f,%.0f) 距搭子 %.2f m ｜ 1 步最短：move_to 动词直连（不新增宏）" % [pt.x, pt.y, ppos.distance_to(pt) / EntityAPI.PX_PER_M]
		_:
			reason = "unknown_goal"
			text = "未知 goal=%s（支持 gather_nearest / attack_nearest / return_home / feed / water_nearest / move_to_point）" % goal
	var steps_executed: Array = []
	var exec_ok := true
	if reason == "" and do_exec:
		for st in plan:
			var sd: Dictionary = st
			var a: Dictionary = (sd.get("args", {}) as Dictionary).duplicate(true)
			if sd.has("macro"):
				a["src"] = "macro"
				a["where"] = "ai_ops_plan"
				var r: Dictionary = macro_execute(String(sd["macro"]), a)
				steps_executed.append({"macro": String(sd["macro"]), "ok": bool(r.get("ok", false)), "result": String(r.get("result", "")), "reason": String(r.get("reason", "")), "text": String(r.get("text", ""))})
				if not bool(r.get("ok", false)):
					exec_ok = false
			else:
				var r2: Dictionary = op_execute(String(sd.get("op", "")), a)
				steps_executed.append({"op": String(sd.get("op", "")), "ok": bool(r2.get("ok", false)), "result": String(r2.get("result", "")), "reason": String(r2.get("reason", "")), "text": String(r2.get("text", ""))})
				if not bool(r2.get("ok", false)):
					exec_ok = false
	var ok := reason == "" and exec_ok
	var result := "ok" if ok else "reject"
	if reason == "" and not exec_ok:
		reason = "step_reject"
		text = "计划执行有步骤被拒（见 steps_executed）"
	var ms := Time.get_ticks_msec() - t0
	_write_action_row(target_label if target_label != "" else "", "rule", ms, result, "plan_best:" + goal)
	var entry := _push_log("plan_best", target_label if target_label != "" else goal, result, ms, "rule", (chosen if ok else text))
	entry["reason"] = reason
	entry["path"] = PATH_NAME
	entry["plan"] = plan.duplicate(true)
	var out := {"ok": ok, "goal": goal, "plan": plan, "chosen_reason": chosen, "target": target_label, "result": result, "reason": reason, "text": text, "ms": ms, "src": "rule", "seq": int(entry["seq"]), "steps_executed": steps_executed}
	last_result = out
	op_done.emit(entry)
	return out

func _gather_work_ms(remaining: int) -> int:
	# 与 MacroRunner 解析出的 interact 步一致：0.8 s/次 + 0.2 s 间隔（次数 clamp 2..3 或按节点 remaining），加 pickup 步瞬时
	var n := clampi(remaining if remaining > 0 else 2, 2, 3)
	return n * 800 + (n - 1) * 200

## 候选查询：kind ∈ kinds 且（sub == "any" 或 subkind == sub）→ 按距搭子近→远排序
func _pick_nearest(kinds: Array, sub: String) -> Dictionary:
	if api == null or partner == null:
		return {}
	var cands: Array = []
	for e in api.all():
		if e == null or not is_instance_valid(e):
			continue
		if not kinds.has(e.entity_kind):
			continue
		var s := ""
		if e.get("subkind") != null:
			s = String(e.get("subkind"))
		if sub != "any" and sub != "" and s != sub:
			continue
		if e.get("remaining") != null and e.entity_kind == "resource" and int(e.get("remaining")) <= 0:
			continue
		cands.append({"id": String(e.id), "sub": s, "dist_px": partner.pos.distance_to(e.pos), "remaining": int(e.get("remaining")) if e.get("remaining") != null else 0, "hp": float(e.get("hp")) if e.get("hp") != null else 0.0})
	if cands.is_empty():
		return {}
	cands.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["dist_px"]) < float(b["dist_px"]))
	var out: Dictionary = (cands[0] as Dictionary).duplicate()
	out["cand_n"] = cands.size()
	out["second_id"] = String((cands[1] as Dictionary)["id"]) if cands.size() > 1 else "—"
	out["second_dist_m"] = snappedf(float((cands[1] as Dictionary)["dist_px"]) / EntityAPI.PX_PER_M, 0.01) if cands.size() > 1 else -1.0
	return out

# ================================================================== 流水 / 日志

func _push_log(op: String, target: String, result: String, ms: int, src: String, note: String = "") -> Dictionary:
	_seq += 1
	var e := {"seq": _seq, "t_ms": Time.get_ticks_msec(), "op": op, "target": target, "result": result, "ms": ms, "src": src, "note": note, "path": PATH_NAME}
	ops_log.append(e)
	while ops_log.size() > OPS_LOG_CAP:
		ops_log.pop_front()
	return e

func _write_action_row(target: String, src: String, lat_ms: int, result: String, op_tag: String) -> void:
	if log_writer != null and is_instance_valid(log_writer):
		log_writer.write_row("action", "partner", target, src, 0, 0, lat_ms, result)
	action_rows.append({"ts": FrameworkLogWriter.now_iso8601(), "evt": "action", "actor": "partner", "target": target, "src": src, "tok_in": 0, "tok_out": 0, "lat_ms": lat_ms, "result": result, "path": PATH_NAME, "op": op_tag})

## 最近 n 条流水（窗口与证据同源）
func ops_log_recent(n: int = 12) -> Array:
	var out: Array = []
	var i0 := maxi(0, ops_log.size() - n)
	for i in range(i0, ops_log.size()):
		out.append((ops_log[i] as Dictionary).duplicate(true))
	return out

func snapshot() -> Dictionary:
	return {
		"parse_errors": parse_errors.duplicate(), "ops_log_size": ops_log.size(), "seq": _seq,
		"ops_log": ops_log.duplicate(true), "action_rows": action_rows.duplicate(true),
		"last_result": last_result.duplicate(true), "macros": runner.macro_names() if runner != null else [],
		"verbs": SchemaGate.VERBS.duplicate(),
	}