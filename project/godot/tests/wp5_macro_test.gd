extends SceneTree
## S0 WP5 实测：宏执行器（施工单 §2.2 六宏原子序列 + 六条失败补偿 / §2.4 D7 队列与熔断）
## 用法：Godot --headless --path project/godot --script res://tests/wp5_macro_test.gd -- --evidence=<dir>
## 数据源：project/config/macros.json（原子序列唯一来源，经 runner.macro_steps() 回读验证）+ pool_sentences.json（speak_pool 文案）
## 产物：<evidence>/wp5_summary.json、wp5_traces.json、wp5_macro_parse.json、
##       wp5_framework_log_action_rows.jsonl（evt=action actor=partner src=macro）、wp5_framework_log_fallback_rows.jsonl（evt=fallback src=macro）
##
## 场景：
##   A. 六宏执行轨迹（A1 M_FOLLOW / A2 M_GATHER / A3 M_ATTACK / A4 M_RETURN / A5 M_FEED / A6 M_HOLD）
##   B. 六条失败补偿（B1 FOLLOW 卡住→绕行→stuck / B2 GATHER 节点消失+不可达 / B3 ATTACK 目标消失+不追超 8 m /
##                     B4 RETURN 不可达 / B5 FEED 无食物 / B6 HOLD 无补偿）
##   C. D7（C1 队首覆写同意图连来 3 包 / C2 5 s 熔断 + 下一条正常包恢复 / C3 同宏连续 3 次无进展中断）

var ev_dir := ""
var pass_n := 0
var fail_n := 0
var fails: Array = []
var main: Node
var gw: ModelGateway
var runner: MacroRunner
var world: GameWorld
var api: EntityAPI
var partner: PartnerEntity
var player: Entity
var lw: FrameworkLogWriter
var pool_scenes: Dictionary = {}
var trace_dump: Dictionary = {}
var scen_data: Dictionary = {}

func _initialize() -> void:
	call_deferred("_run")

# ================================================================== 基础工具

func check(cond: bool, msg: String) -> void:
	if cond:
		pass_n += 1
		print("  [PASS] %s" % msg)
	else:
		fail_n += 1
		fails.append(msg)
		print("  [FAIL] %s" % msg)

func _wait(ms: int) -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < ms:
		await process_frame

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _wait_until(cond: Callable, timeout_ms: int) -> bool:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < timeout_ms:
		if cond.call() == true:
			return true
		await process_frame
	return cond.call() == true

## 在 job_records[from_idx..] 里找一条作业终态记录（稳态让位也会追加记录，不能按索引直接取）
func _find_rec(from_idx: int, intent: String, result: String = "", reason_prefix: String = "") -> Dictionary:
	for i in range(from_idx, runner.job_records.size()):
		var r: Dictionary = runner.job_records[i]
		if String(r.get("intent", "")) != intent:
			continue
		if result != "" and String(r.get("result", "")) != result:
			continue
		if reason_prefix != "" and not String(r.get("reason", "")).begins_with(reason_prefix):
			continue
		return r
	return {}

func _wait_rec(from_idx: int, intent: String, result: String, reason_prefix: String, timeout_ms: int) -> Dictionary:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < timeout_ms:
		var r := _find_rec(from_idx, intent, result, reason_prefix)
		if not r.is_empty():
			return r
		await process_frame
	return _find_rec(from_idx, intent, result, reason_prefix)

func _read_lines(path: String) -> Array:
	var out: Array = []
	if not FileAccess.file_exists(path):
		return out
	for ln in FileAccess.get_file_as_string(path).split("\n"):
		if String(ln).strip_edges() != "":
			out.append(String(ln))
	return out

func _pkt(intent: String, actions: Array, line: String = "好的，我照做。", mood: String = "calm", ttl: int = 2000) -> Dictionary:
	return {"v": 1, "intent": intent, "actions": actions, "line": line, "mood": mood, "ttl_ms": ttl}

func _mv(target: String) -> Dictionary:
	return {"verb": "move_to", "target": target, "arg": {}}

func _wt() -> Dictionary:
	return {"verb": "wait", "target": "", "arg": {}}

func _it(target: String, arg: Dictionary = {}) -> Dictionary:
	return {"verb": "interact", "target": target, "arg": arg}

func _atk(target: String) -> Dictionary:
	return {"verb": "attack", "target": target, "arg": {}}

func _send(pkt: Dictionary, tag: String = "") -> Dictionary:
	var res: Dictionary = gw.deliver_model_output(pkt, {"phase": "wp5:" + tag, "tok_in": 120, "tok_out": 24, "lat_ms": 40})
	if not bool(res.get("ok", false)):
		print("  !! 网关拒绝（%s）：%s %s" % [tag, String(res.get("reason_code", "")), String(res.get("message", ""))])
	return res

func _pending_last_seq() -> int:
	return int(gw.pending[gw.pending.size() - 1].get("seq", 0)) if not gw.pending.is_empty() else 0

func _trace_has(trace: Array, kind: String) -> bool:
	for ev in trace:
		if String((ev as Dictionary).get("kind", "")) == kind:
			return true
	return false

func _trace_count(trace: Array, kind: String) -> int:
	var n := 0
	for ev in trace:
		if String((ev as Dictionary).get("kind", "")) == kind:
			n += 1
	return n

func _dump_ended(name: String, rec: Dictionary) -> void:
	trace_dump[name] = {
		"intent": String(rec.get("intent", "")), "job_seq": int(rec.get("seq", 0)), "packet_seq": int(rec.get("packet_seq", 0)),
		"result": String(rec.get("result", "")), "reason": String(rec.get("reason", "")), "elapsed_ms": int(rec.get("elapsed_ms", -1)),
		"steady": bool(rec.get("steady", false)), "compensations": rec.get("compensations", []), "spoken": rec.get("spoken", []),
		"trace": rec.get("trace", []),
	}

func _dump_active(name: String) -> void:
	var a := runner.active_job()
	trace_dump[name] = {
		"intent": String(a.get("intent", "")), "job_seq": int(a.get("seq", 0)), "packet_seq": int(a.get("packet_seq", 0)),
		"result": String(a.get("result", "")) + "（稳态常驻，作业未结束）", "reason": String(a.get("reason", "")),
		"elapsed_ms": Time.get_ticks_msec() - int(a.get("started_ms", 0)),
		"steady": bool(a.get("steady", false)), "compensations": a.get("compensations", []), "spoken": a.get("spoken", []),
		"trace": a.get("trace", []),
	}

func _print_trace(name: String) -> void:
	var d: Dictionary = trace_dump.get(name, {})
	print("---- TRACE %s | intent=%s result=%s reason=%s steady=%s elapsed=%s ms events=%d ----" % [name, String(d.get("intent", "")), String(d.get("result", "")), String(d.get("reason", "")), str(d.get("steady", false)), str(d.get("elapsed_ms", "")), (d.get("trace", []) as Array).size()])
	for ev in (d.get("trace", []) as Array):
		var e: Dictionary = ev
		print("   t+%6d ms  %-14s %s" % [int(e.get("t_rel_ms", 0)), String(e.get("kind", "")), JSON.stringify(e, "", false)])
	for s in (d.get("spoken", []) as Array):
		print("   spoken: %s" % JSON.stringify(s, "", false))

func _place(p: Vector2, pl: Vector2) -> void:
	partner.pos = p
	player.pos = pl
	await _frames(2)

## 测试侧现场构造：按 world.build() 同一路径另立一个威胁实体（A3 已击杀唯一 threat_01；不改世界层代码）
func _spawn_threat(id: String, p: Vector2, hp: float) -> Entity:
	var o := WorldObject.new()
	world.add_child(o)
	o.setup_entity(id, "threat", p)
	o.configure("threat", 0, hp)
	api.register(o)
	world._objects[id] = o
	return o

# ================================================================== 主流程

func _run() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("--evidence="):
			ev_dir = s.split("=")[1]
	if ev_dir == "":
		ev_dir = ProjectSettings.globalize_path("res://").path_join("../qa/gates/S0_WP5_20261222").simplify_path()
	DirAccess.make_dir_recursive_absolute(ev_dir)
	print("== WP5 MACRO TEST evidence=%s ==" % ev_dir)

	var scene: PackedScene = load("res://scenes/main.tscn")
	main = scene.instantiate()
	root.add_child(main)
	await _frames(3)
	world = main.get_node_or_null("World") as GameWorld
	api = main.get_node_or_null("EntityAPI") as EntityAPI
	partner = main.get_node_or_null("Entities/Partner") as PartnerEntity
	player = main.get_node_or_null("Entities/Player") as Entity
	gw = main.get_node_or_null("ModelGateway") as ModelGateway
	var mr_node: Node = main.get_node_or_null("MacroRunner")
	runner = mr_node as MacroRunner
	lw = main.get_node_or_null("LogWriter") as FrameworkLogWriter
	if world == null or api == null or partner == null or player == null or gw == null or runner == null or lw == null:
		check(false, "main.tscn 装配缺节点（world/api/partner/player/gateway/macro_runner/log_writer）")
		quit(1)
		return
	var pv: Variant = JSON.parse_string(FileAccess.get_file_as_string(runner.project_dir.path_join("config/pool_sentences.json")))
	pool_scenes = (pv as Dictionary).get("scenes", {}) if typeof(pv) == TYPE_DICTIONARY else {}
	var log_path := lw.current_path
	var log_before := _read_lines(log_path).size()

	# ------------------------------------------------------------ 0. 配置解析（macros.json 唯一来源）
	print("-- 0. macros.json → runner.macro_steps()（原子序列唯一来源，逐条解析回读）")
	check(runner.parse_errors.is_empty(), "MacroRunner.configure 解析 macros.json + pool_sentences.json 无错：%s" % str(runner.parse_errors))
	check(runner.macro_names().size() == 6, "六条写死宏全部载入：%s" % str(runner.macro_names()))
	var parse_dump: Dictionary = {}
	for mname in runner.macro_names():
		var steps: Array = runner.macro_steps(String(mname))
		parse_dump[String(mname)] = steps
		var ops: Array = []
		for st in steps:
			ops.append(String((st as Dictionary).get("atom", "")))
		print("   %s → %d steps：%s" % [String(mname), steps.size(), str(ops)])
	check(runner.macro_steps("M_FOLLOW").size() == 2 and runner.macro_steps("M_GATHER").size() == 3 and runner.macro_steps("M_ATTACK").size() == 2 and runner.macro_steps("M_RETURN").size() == 2 and runner.macro_steps("M_FEED").size() == 2 and runner.macro_steps("M_HOLD").size() == 2, "六宏 atoms 条数：FOLLOW 2 / GATHER 3 / ATTACK 2 / RETURN 2 / FEED 2 / HOLD 2")
	var f_step: Dictionary = runner.macro_steps("M_FOLLOW")[0]
	var g_steps: Array = runner.macro_steps("M_GATHER")
	var atk_steps: Array = runner.macro_steps("M_ATTACK")
	check(absf(float(f_step.get("keep_m", 0.0)) - 2.5) < 0.001 and int(runner.macro_steps("M_FOLLOW")[1].get("dur_ms", 0)) == 300, "M_FOLLOW 解析：move_to keep=2.5m + wait 300 ms（来自 atoms 字符串）")
	check(int(g_steps[1].get("count_min", 0)) == 2 and int(g_steps[1].get("count_max", 0)) == 3 and int(g_steps[1].get("each_ms", 0)) == 800 and int(g_steps[1].get("gap_ms", 0)) == 200 and String(g_steps[2].get("op", "")) == "pickup", "M_GATHER 解析：interact ×2–3 / 0.8 s 每次 / 0.2 s 间隔 + pickup")
	check(absf(float(atk_steps[0].get("keep_m", 0.0)) - 1.6) < 0.001 and int(atk_steps[1].get("each_ms", 0)) == 900, "M_ATTACK 解析：move_to keep=1.6m + attack 0.9 s/次")

	# ============================================================ A. 六宏执行轨迹
	print("")
	print("================ A. 六宏执行轨迹 ================")

	# ---- A1 M_FOLLOW
	print("-- A1 M_FOLLOW（move_to(player, keep=2.5m) → wait(0.3s) 循环）")
	await _place(Vector2(590.0, 432.0), Vector2(900.0, 200.0))
	# WP9.5（GLM 回执 58 ③）：M_FOLLOW 默认松弛带（≤10 m 不动）；「到达 keep 2.5 m」改前置 = 收紧跟随（Q 跟随/吹哨接受的同一置位），断言口径不变
	partner.set_follow_tight(true)
	var a1_rows0 := runner.action_rows.size()
	var res_a1 := _send(_pkt("M_FOLLOW", [_mv("player_01"), _wt()], "跟着你，别跑远。"), "A1")
	check(bool(res_a1.get("ok", false)), "A1 M_FOLLOW 包过网关 accepted（seq=%d）" % _pending_last_seq())
	var a1_ok := await _wait_until(func(): return runner.action_rows.size() > a1_rows0, 7000)
	await _wait(800)
	var d_a1 := partner.pos.distance_to(player.pos) / EntityAPI.PX_PER_M
	var act_a1 := runner.active_job()
	check(a1_ok and String(act_a1.get("intent", "")) == "M_FOLLOW" and bool(act_a1.get("steady", false)), "A1 到达 keep 距离后进入循环稳态（ok 行已记，%d ms）" % (Time.get_ticks_msec() - int(act_a1.get("started_ms", 0))))
	check(d_a1 >= 2.35 and d_a1 <= 2.8, "A1 保持距离 %.2f m ≈ keep 2.5 m（到达容差 +2~4 px，±0.3 m）" % d_a1)
	_dump_active("A1_M_FOLLOW")
	_print_trace("A1_M_FOLLOW")

	# ---- A2 M_GATHER
	print("-- A2 M_GATHER（move_to(node) → interact ×2–3（0.8 s/次 + 0.2 s 间隔）→ pickup）")
	await _place(Vector2(500.0, 540.0), Vector2(640.0, 400.0))
	var tree02: Entity = api.get_entity("tree_02")
	var itemw: Entity = api.get_entity("item_wood_01")
	check(tree02 != null and itemw != null, "A2 现场：tree_02 / item_wood_01 存在")
	if tree02 != null and itemw != null:
		itemw.pos = tree02.pos + Vector2(6.0, 4.0)   # S0 世界层采集不产掉落：把唯一掉落物挪到树下 2 m 内，让 pickup 步真实发生
	var wood0 := int(world.bag.get("wood", 0))
	var a2_j0 := runner.job_records.size()
	var res_a2 := _send(_pkt("M_GATHER", [_mv("tree_02"), _it("tree_02")], "去采那根菌材。", "happy"), "A2")
	check(bool(res_a2.get("ok", false)), "A2 M_GATHER 包过网关 accepted（seq=%d）" % _pending_last_seq())
	var rec_a2: Dictionary = await _wait_rec(a2_j0, "M_GATHER", "ok", "completed", 9000)
	var a2_done := not rec_a2.is_empty()
	_dump_ended("A2_M_GATHER", rec_a2)
	check(a2_done and String(rec_a2.get("result", "")) == "ok" and String(rec_a2.get("reason", "")) == "completed", "A2 M_GATHER 完成 result=ok（elapsed %d ms < 5000）" % int(rec_a2.get("elapsed_ms", -1)))
	var a2_tr: Array = rec_a2.get("trace", [])
	check(_trace_count(a2_tr, "interact") == 3, "A2 interact 执行 3 次（节点 remaining=3 → N=clamp(3,2,3)=3），每次 0.8 s + 0.2 s 间隔：%d 次" % _trace_count(a2_tr, "interact"))
	check(_trace_has(a2_tr, "pickup") and _trace_count(a2_tr, "atom_end") == 3, "A2 原子步 move_to → interact → pickup 均收尾（atom_end ×%d）" % _trace_count(a2_tr, "atom_end"))
	check(api.get_entity("tree_02") == null, "A2 tree_02 采空后从世界移除")
	check(int(world.bag.get("wood", 0)) == wood0 + 4 and api.get_entity("item_wood_01") == null, "A2 采集 3 次入包 ×3 + pickup ×1：bag.wood %d→%d，item_wood_01 已拾取移除（WP9 批 1 · F-01/F-14）" % [wood0, int(world.bag.get("wood", 0))])
	check(String(rec_a2.get("reason", "")) == "completed" and partner.get_macro() == "M_FOLLOW", "A2 完成后回随 M_FOLLOW（partner.get_macro()=%s）" % partner.get_macro())
	_print_trace("A2_M_GATHER")

	# ---- A3 M_ATTACK
	print("-- A3 M_ATTACK（move_to(threat, keep=1.6m) → attack ×N（0.9 s/次，N=至目标 hp≤0））")
	await _place(Vector2(950.0, 410.0), Vector2(640.0, 400.0))
	var th3: Entity = api.get_entity("threat_01")
	check(th3 != null and absf(float(th3.get("hp")) - 60.0) < 0.01, "A3 现场：threat_01 存在 hp=60，搭子在 3.45 m 处（≤8 m 追击上限内）")
	var a3_j0 := runner.job_records.size()
	var res_a3 := _send(_pkt("M_ATTACK", [_mv("threat_01"), _atk("threat_01")], "腐犬来了，迎战！", "alert"), "A3")
	check(bool(res_a3.get("ok", false)), "A3 M_ATTACK 包过网关 accepted（seq=%d）" % _pending_last_seq())
	var rec_a3: Dictionary = await _wait_rec(a3_j0, "M_ATTACK", "ok", "completed", 9000)
	var a3_done := not rec_a3.is_empty()
	_dump_ended("A3_M_ATTACK", rec_a3)
	var a3_tr: Array = rec_a3.get("trace", [])
	check(a3_done and String(rec_a3.get("result", "")) == "ok" and int(rec_a3.get("elapsed_ms", -1)) < 5000, "A3 M_ATTACK 完成 result=ok（elapsed %d ms < 5000）" % int(rec_a3.get("elapsed_ms", -1)))
	check(_trace_count(a3_tr, "attack") == 2, "A3 attack 执行 2 次（hp 60 / 30 伤害 → 2 刀，0.9 s/次）：%d 次" % _trace_count(a3_tr, "attack"))
	check(api.get_entity("threat_01") == null, "A3 threat_01 被击杀后从世界移除")
	_print_trace("A3_M_ATTACK")

	# ---- A4 M_RETURN
	print("-- A4 M_RETURN（move_to(home_point) → wait）")
	await _place(Vector2(700.0, 420.0), Vector2(640.0, 400.0))
	var a4_rows0 := runner.action_rows.size()
	var res_a4 := _send(_pkt("M_RETURN", [_mv("home_point"), _wt()], "天快黑了，回营地。"), "A4")
	check(bool(res_a4.get("ok", false)), "A4 M_RETURN 包过网关 accepted（seq=%d）" % _pending_last_seq())
	var a4_ok := await _wait_until(func(): return runner.action_rows.size() > a4_rows0, 7000)
	await _wait(200)
	var d_home := partner.pos.distance_to(GameWorld.HOME_POINT) / EntityAPI.PX_PER_M
	var act_a4 := runner.active_job()
	check(a4_ok and String(act_a4.get("intent", "")) == "M_RETURN" and bool(act_a4.get("steady", false)), "A4 到达 home_point 后进入稳态 wait（ok 行已记）")
	check(d_home <= 0.95, "A4 落位距 home_point(%.0f,%.0f) = %.2f m ≤ 0.95 m（停靠 24 px + 容差）" % [GameWorld.HOME_POINT.x, GameWorld.HOME_POINT.y, d_home])
	_dump_active("A4_M_RETURN")
	_print_trace("A4_M_RETURN")

	# ---- A5 M_FEED
	print("-- A5 M_FEED（move_to(player) → interact(food) 1.5 s）")
	await _place(Vector2(760.0, 400.0), Vector2(640.0, 400.0))
	player.state["hunger"] = 60.0
	if int(world.bag.get("berry", 0)) < 1:
		world.bag["berry"] = 2
	var berry0 := int(world.bag.get("berry", 0))
	var a5_j0 := runner.job_records.size()
	var res_a5 := _send(_pkt("M_FEED", [_mv("player_01"), _it("player_01", {"item": "berry"})], "先吃口孢果垫垫。", "happy"), "A5")
	check(bool(res_a5.get("ok", false)), "A5 M_FEED 包过网关 accepted（seq=%d）" % _pending_last_seq())
	var rec_a5: Dictionary = await _wait_rec(a5_j0, "M_FEED", "ok", "completed", 8000)
	var a5_done := not rec_a5.is_empty()
	_dump_ended("A5_M_FEED", rec_a5)
	check(a5_done and String(rec_a5.get("result", "")) == "ok" and int(rec_a5.get("elapsed_ms", -1)) < 5000, "A5 M_FEED 完成 result=ok（elapsed %d ms < 5000）" % int(rec_a5.get("elapsed_ms", -1)))
	check(int(world.bag.get("berry", 0)) == berry0 - 1 and absf(float(player.state.get("hunger", 0.0)) - 75.0) < 0.01, "A5 投喂生效：bag.berry %d→%d，玩家 hunger 60→%.1f（+15）" % [berry0, int(world.bag.get("berry", 0)), float(player.state.get("hunger", 0.0))])
	_print_trace("A5_M_FEED")

	# ---- A6 M_HOLD
	print("-- A6 M_HOLD（wait + 面向玩家，loop）")
	await _place(Vector2(700.0, 420.0), Vector2(640.0, 400.0))
	var a6_rows0 := runner.action_rows.size()
	var res_a6 := _send(_pkt("M_HOLD", [_wt()], "我在这儿待命。"), "A6")
	check(bool(res_a6.get("ok", false)), "A6 M_HOLD 包过网关 accepted（seq=%d）" % _pending_last_seq())
	var a6_ok := await _wait_until(func(): return runner.action_rows.size() > a6_rows0, 4000)
	var hold_pos0 := partner.pos
	await _wait(700)
	var act_a6 := runner.active_job()
	var to_player := (player.pos - partner.pos).normalized()
	var dot_a6 := partner.facing.normalized().dot(to_player)
	check(a6_ok and String(act_a6.get("intent", "")) == "M_HOLD" and bool(act_a6.get("steady", false)), "A6 M_HOLD 进入循环稳态（ok 行已记）")
	check(dot_a6 > 0.99, "A6 面向玩家：facing·to_player = %.4f > 0.99" % dot_a6)
	check(partner.pos.distance_to(hold_pos0) < 1.0, "A6 待命不位移（Δ=%.2f px）" % partner.pos.distance_to(hold_pos0))
	_dump_active("A6_M_HOLD")
	_print_trace("A6_M_HOLD")

	# ============================================================ B. 六条失败补偿
	print("")
	print("================ B. 六条失败补偿 ================")

	# ---- B1 M_FOLLOW 卡住 2 s → 绕行一次 → 仍失败 speak_pool(stuck)
	print("-- B1 M_FOLLOW：被卡住 2 s → 绕行一次 → 仍失败 speak_pool(stuck)（继续尝试）")
	await _place(Vector2(590.0, 432.0), Vector2(1000.0, 500.0))
	partner.set_physics_process(false)   # 现场构造：搭子物理被冻住 = 卡死（位移 0）
	var b1_spoken0 := runner.spoken_log.size()
	var b1_comp0 := runner.compensation_log.size()
	var res_b1 := _send(_pkt("M_FOLLOW", [_mv("player_01"), _wt()], "跟着你，别跑远。"), "B1")
	check(bool(res_b1.get("ok", false)), "B1 M_FOLLOW 包 accepted")
	var b1_t0 := Time.get_ticks_msec()
	var b1_ok := await _wait_until(func(): return runner.spoken_log.size() > b1_spoken0, 7000)
	var b1_ms := Time.get_ticks_msec() - b1_t0
	var act_b1 := runner.active_job()
	var b1_tr: Array = act_b1.get("trace", [])
	check(b1_ok, "B1 speak_pool 触发（t+%d ms，理论 2.0+0.6+2.0=4.6 s）" % b1_ms)
	check(_trace_has(b1_tr, "blocked") and _trace_has(b1_tr, "detour") and _trace_has(b1_tr, "detour_end") and _trace_has(b1_tr, "compensation"), "B1 轨迹：blocked(2 s 无进展) → detour(绕行一次) → detour_end → compensation")
	check(_trace_count(b1_tr, "detour") == 1 and _trace_count(b1_tr, "compensation") == 1, "B1 只绕行 1 次后即 speak_pool(stuck)：detour=%d compensation=%d" % [_trace_count(b1_tr, "detour"), _trace_count(b1_tr, "compensation")])
	var b1_sp: Dictionary = runner.spoken_log[b1_spoken0] if runner.spoken_log.size() > b1_spoken0 else {}
	var b1_comp: Dictionary = runner.compensation_log[b1_comp0] if runner.compensation_log.size() > b1_comp0 else {}
	check(String(b1_sp.get("scene", "")) == "stuck" and (pool_scenes.get("stuck", []) as Array).has(String(b1_sp.get("text", ""))), "B1 speak_pool(stuck) 文案取自 pool_sentences.json：%s" % String(b1_sp.get("text", "")))
	check(String(b1_comp.get("code", "")) == "COMP_STUCK" and int(b1_comp.get("no_progress_n", 0)) == 1 and not bool(b1_comp.get("ends_job", true)), "B1 补偿记录 COMP_STUCK（no_progress_n=1，ends_job=false 继续尝试）")
	check(not runner.is_idle() and String(act_b1.get("intent", "")) == "M_FOLLOW", "B1 speak 后仍继续尝试（作业未结束，M_FOLLOW 在跑）")
	_dump_active("B1_FOLLOW_STUCK")
	_print_trace("B1_FOLLOW_STUCK")
	# 解冻 → 搭子恢复移动 → 到达 keep → 稳态 ok（顺手把 FOLLOW 无进展计数清零）
	partner.set_physics_process(true)
	var b1_rows0 := runner.action_rows.size()
	var b1_rec0 := runner.action_rows.size()
	var b1_recover := await _wait_until(func(): return runner.action_rows.size() > b1_rows0 and runner.active_job_intent() == "M_FOLLOW" and bool(runner.active_job().get("steady", false)), 5000)
	check(b1_recover, "B1 解冻后恢复：M_FOLLOW 到达 keep 进入稳态 ok（无进展计数清零 %s）" % str(runner.no_progress_snapshot()))
	var _b1_dummy := b1_rec0

	# ---- B2a M_GATHER 节点消失（途中）
	print("-- B2a M_GATHER：节点在途中消失 → speak_pool(no_target) + 回 M_FOLLOW")
	await _place(Vector2(590.0, 432.0), Vector2(640.0, 400.0))
	var b2a_sp0 := runner.spoken_log.size()
	var b2a_comp0 := runner.compensation_log.size()
	var b2a_j0 := runner.job_records.size()
	var res_b2a := _send(_pkt("M_GATHER", [_mv("tree_03"), _it("tree_03")], "去采点菌材。"), "B2a")
	check(bool(res_b2a.get("ok", false)), "B2a M_GATHER(→tree_03) 包 accepted")
	await _wait(400)
	var kill_res: Dictionary = world.apply_interact("tree_03", 99)   # 节点被采空移除（消失现场）
	check(api.get_entity("tree_03") == null, "B2a 现场：tree_03 已从世界移除（%s）" % String(kill_res.get("text", "")))
	var rec_b2a: Dictionary = await _wait_rec(b2a_j0, "M_GATHER", "interrupt", "COMP_NO_TARGET", 4000)
	var b2a_done := not rec_b2a.is_empty()
	_dump_ended("B2a_GATHER_NODE_GONE", rec_b2a)
	var b2a_comp: Dictionary = runner.compensation_log[b2a_comp0] if runner.compensation_log.size() > b2a_comp0 else {}
	var b2a_sp: Dictionary = runner.spoken_log[b2a_sp0] if runner.spoken_log.size() > b2a_sp0 else {}
	check(b2a_done and String(rec_b2a.get("result", "")) == "interrupt" and String(b2a_comp.get("code", "")) == "COMP_NO_TARGET", "B2a 节点消失 → COMP_NO_TARGET，作业 interrupt（reason=%s tag=%s）" % [String(rec_b2a.get("reason", "")), String(b2a_comp.get("tag", ""))])
	check(String(b2a_sp.get("scene", "")) == "no_target" and (pool_scenes.get("no_target", []) as Array).has(String(b2a_sp.get("text", ""))), "B2a speak_pool(no_target) 文案取自 pool_sentences.json：%s" % String(b2a_sp.get("text", "")))
	check(partner.get_macro() == "M_FOLLOW", "B2a 补偿后回 M_FOLLOW（partner.get_macro()=%s）" % partner.get_macro())
	_print_trace("B2a_GATHER_NODE_GONE")

	# ---- B2b M_GATHER 节点不可达（卡死）
	print("-- B2b M_GATHER：节点不可达（卡住 2 s）→ speak_pool(no_target) + 回 M_FOLLOW")
	await _place(Vector2(590.0, 432.0), Vector2(640.0, 400.0))
	partner.set_physics_process(false)
	var b2b_sp0 := runner.spoken_log.size()
	var b2b_j0 := runner.job_records.size()
	var b2b_c0 := runner.compensation_log.size()
	var res_b2b := _send(_pkt("M_GATHER", [_mv("tree_04"), _it("tree_04")], "去采点菌材。"), "B2b")
	check(bool(res_b2b.get("ok", false)), "B2b M_GATHER(→tree_04) 包 accepted")
	var rec_b2b: Dictionary = await _wait_rec(b2b_j0, "M_GATHER", "interrupt", "COMP_NO_TARGET", 4000)
	var b2b_done := not rec_b2b.is_empty()
	_dump_ended("B2b_GATHER_UNREACHABLE", rec_b2b)
	var b2b_comp: Dictionary = runner.compensation_log[b2b_c0] if runner.compensation_log.size() > b2b_c0 else {}
	check(b2b_done and String(rec_b2b.get("result", "")) == "interrupt" and String(b2b_comp.get("code", "")) == "COMP_NO_TARGET" and String(b2b_comp.get("tag", "")) == "node_unreachable", "B2b 不可达（2 s blocked）→ COMP_NO_TARGET tag=node_unreachable")
	check(runner.spoken_log.size() > b2b_sp0 and String(runner.spoken_log[b2b_sp0].get("scene", "")) == "no_target" and partner.get_macro() == "M_FOLLOW", "B2b speak_pool(no_target) + 回 M_FOLLOW")
	check(api.get_entity("tree_04") != null and int(api.get_entity("tree_04").get("remaining")) == 3, "B2b 不可达未误伤节点：tree_04 remaining=3")
	_print_trace("B2b_GATHER_UNREACHABLE")
	partner.set_physics_process(true)

	# ---- B3a/B3b：A3 已把唯一威胁 threat_01 击杀 → 测试侧另立 threat_02（同 world.LAYOUT 口径的 WorldObject，不改世界层）
	print("-- B3a M_ATTACK：目标 11.25 m（> 8 m 追击上限）→ 不移动、停手 + wait")
	var th_b3: Entity = _spawn_threat("threat_02", Vector2(1060.0, 400.0), 60.0)
	await _place(Vector2(700.0, 400.0), Vector2(640.0, 400.0))
	check(th_b3 != null and api.get_entity("threat_02") != null, "B3a 现场：另立 threat_02（hp=%s）" % str(th_b3.get("hp") if th_b3 != null else "?"))
	var b3b_pos0 := partner.pos
	var b3b_c0 := runner.compensation_log.size()
	var b3b_j0 := runner.job_records.size()
	var dist_b3b := partner.pos.distance_to(th_b3.pos) / EntityAPI.PX_PER_M
	var res_b3b := _send(_pkt("M_ATTACK", [_mv("threat_02"), _atk("threat_02")], "腐犬来了，迎战！", "alert"), "B3a")
	check(bool(res_b3b.get("ok", false)), "B3a M_ATTACK 包 accepted（接包距离 %.2f m）" % dist_b3b)
	var rec_b3b: Dictionary = await _wait_rec(b3b_j0, "M_ATTACK", "interrupt", "COMP_TARGET_GONE", 3000)
	var b3b_done := not rec_b3b.is_empty()
	_dump_ended("B3a_ATTACK_CHASE_LIMIT_8M", rec_b3b)
	var b3b_comp: Dictionary = runner.compensation_log[b3b_c0] if runner.compensation_log.size() > b3b_c0 else {}
	check(b3b_done and String(b3b_comp.get("code", "")) == "COMP_TARGET_GONE" and String(b3b_comp.get("tag", "")) == "chase_limit_8m_stop_and_wait", "B3a 超 8 m 追击上限 → COMP_TARGET_GONE tag=chase_limit_8m_stop_and_wait（结果 %s）" % String(rec_b3b.get("result", "")))
	check(_trace_has(rec_b3b.get("trace", []), "chase_limit") and _trace_count(rec_b3b.get("trace", []), "attack") == 0, "B3a 轨迹含 chase_limit 且 0 次 attack（没出手）")
	check(partner.pos.distance_to(b3b_pos0) < 2.0, "B3a 不追击：搭子位移 %.2f px < 2 px" % partner.pos.distance_to(b3b_pos0))
	check(partner.get_macro() == "M_HOLD", "B3a 停手 + wait（partner.get_macro()=%s）" % partner.get_macro())
	check(float(api.get_entity("threat_02").get("hp")) == 60.0, "B3a threat_02 未受伤 hp=60")
	_print_trace("B3a_ATTACK_CHASE_LIMIT_8M")

	print("-- B3b M_ATTACK：目标在途中消失 → 停手 + wait，不追击")
	await _place(Vector2(950.0, 410.0), Vector2(640.0, 400.0))
	var b3a_c0 := runner.compensation_log.size()
	var b3a_j0 := runner.job_records.size()
	var res_b3a := _send(_pkt("M_ATTACK", [_mv("threat_02"), _atk("threat_02")], "腐犬来了，迎战！", "alert"), "B3b")
	check(bool(res_b3a.get("ok", false)), "B3b M_ATTACK 包 accepted")
	await _wait(120)
	var kill_th: Dictionary = world.apply_attack("threat_02", 999.0)
	check(api.get_entity("threat_02") == null, "B3b 现场：threat_02 在搭子接近途中消失（%s）" % String(kill_th.get("text", "")))
	var b3a_pos_kill := partner.pos
	var rec_b3a: Dictionary = await _wait_rec(b3a_j0, "M_ATTACK", "interrupt", "COMP_TARGET_GONE", 3000)
	var b3a_done := not rec_b3a.is_empty()
	_dump_ended("B3b_ATTACK_TARGET_GONE", rec_b3a)
	var b3a_comp: Dictionary = runner.compensation_log[b3a_c0] if runner.compensation_log.size() > b3a_c0 else {}
	await _wait(400)
	check(b3a_done and String(b3a_comp.get("code", "")) == "COMP_TARGET_GONE" and _trace_count(rec_b3a.get("trace", []), "attack") == 0, "B3b 目标消失 → COMP_TARGET_GONE（tag=%s），0 次 attack（停手）" % String(b3a_comp.get("tag", "")))
	check(partner.get_macro() == "M_HOLD" and partner.pos.distance_to(b3a_pos_kill) < 40.0, "B3b 停手 + wait：partner=%s，消失后不再追（Δ=%.1f px）" % [partner.get_macro(), partner.pos.distance_to(b3a_pos_kill)])
	_print_trace("B3b_ATTACK_TARGET_GONE")

	# ---- B4 M_RETURN 不可达
	print("-- B4 M_RETURN：路径不可达（卡住 2 s）→ 给原因 + 原地待命")
	await _place(Vector2(700.0, 420.0), Vector2(640.0, 400.0))
	partner.set_physics_process(false)
	var b4_c0 := runner.compensation_log.size()
	var b4_sp0 := runner.spoken_log.size()
	var b4_j0 := runner.job_records.size()
	var res_b4 := _send(_pkt("M_RETURN", [_mv("home_point"), _wt()], "天快黑了，回营地。"), "B4")
	check(bool(res_b4.get("ok", false)), "B4 M_RETURN 包 accepted")
	var rec_b4: Dictionary = await _wait_rec(b4_j0, "M_RETURN", "interrupt", "COMP_UNREACHABLE", 4000)
	var b4_done := not rec_b4.is_empty()
	_dump_ended("B4_RETURN_UNREACHABLE", rec_b4)
	var b4_comp: Dictionary = runner.compensation_log[b4_c0] if runner.compensation_log.size() > b4_c0 else {}
	check(b4_done and String(rec_b4.get("result", "")) == "interrupt" and String(b4_comp.get("code", "")) == "COMP_UNREACHABLE", "B4 不可达 → COMP_UNREACHABLE（tag=%s）" % String(b4_comp.get("tag", "")))
	check(runner.spoken_log.size() > b4_sp0 and String(runner.spoken_log[b4_sp0].get("scene", "")) == "no_target" and partner.get_macro() == "M_HOLD", "B4 给原因 speak_pool(no_target) + 原地待命 M_HOLD（partner=%s）" % partner.get_macro())
	_print_trace("B4_RETURN_UNREACHABLE")
	partner.set_physics_process(true)

	# ---- B5 M_FEED 无食物
	print("-- B5 M_FEED：无食物 → speak_pool(no_food)，不假装喂了（不扣食物 / 不改饥饿 / 不移动）")
	await _place(Vector2(760.0, 400.0), Vector2(640.0, 400.0))
	world.bag["berry"] = 0
	player.state["hunger"] = 55.0
	var b5_pos0 := partner.pos
	var b5_c0 := runner.compensation_log.size()
	var b5_sp0 := runner.spoken_log.size()
	var b5_j0 := runner.job_records.size()
	var res_b5 := _send(_pkt("M_FEED", [_mv("player_01"), _it("player_01", {"item": "berry"})], "先吃口孢果垫垫。", "happy"), "B5")
	check(bool(res_b5.get("ok", false)), "B5 M_FEED 包 accepted（bag.berry=0）")
	var rec_b5: Dictionary = await _wait_rec(b5_j0, "M_FEED", "interrupt", "COMP_NO_FOOD", 2000)
	var b5_done := not rec_b5.is_empty()
	_dump_ended("B5_FEED_NO_FOOD", rec_b5)
	var b5_comp: Dictionary = runner.compensation_log[b5_c0] if runner.compensation_log.size() > b5_c0 else {}
	await _wait(300)
	check(b5_done and String(rec_b5.get("result", "")) == "interrupt" and String(b5_comp.get("code", "")) == "COMP_NO_FOOD" and String(b5_comp.get("tag", "")) == "no_food_at_accept", "B5 无食物 → COMP_NO_FOOD（tag=%s）" % String(b5_comp.get("tag", "")))
	var b5_sp: Dictionary = runner.spoken_log[b5_sp0] if runner.spoken_log.size() > b5_sp0 else {}
	check(String(b5_sp.get("scene", "")) == "no_food" and (pool_scenes.get("no_food", []) as Array).has(String(b5_sp.get("text", ""))), "B5 speak_pool(no_food) 文案取自 pool_sentences.json：%s" % String(b5_sp.get("text", "")))
	check(int(world.bag.get("berry", 0)) == 0 and absf(float(player.state.get("hunger", 0.0)) - 55.0) < 0.001, "B5 不假装喂了：bag.berry 仍 0，玩家 hunger 仍 55.0")
	check(partner.pos.distance_to(b5_pos0) < 1.0, "B5 无食物未白跑：搭子位移 %.2f px" % partner.pos.distance_to(b5_pos0))
	check(partner.get_macro() == "M_HOLD", "B5 保持待命（partner.get_macro()=%s）" % partner.get_macro())
	_print_trace("B5_FEED_NO_FOOD")

	# ---- B6 M_HOLD 无补偿
	print("-- B6 M_HOLD：无补偿（wait + 面向玩家，loop）")
	await _place(Vector2(700.0, 420.0), Vector2(640.0, 400.0))
	var b6_rows0 := runner.action_rows.size()
	var b6_comp0 := runner.compensation_log.size()
	var b6_sp0 := runner.spoken_log.size()
	var res_b6 := _send(_pkt("M_HOLD", [_wt()], "我在这儿待命。"), "B6")
	check(bool(res_b6.get("ok", false)), "B6 M_HOLD 包 accepted")
	var b6_ok := await _wait_until(func(): return runner.action_rows.size() > b6_rows0, 4000)
	await _wait(700)
	var act_b6 := runner.active_job()
	check(b6_ok and String(act_b6.get("intent", "")) == "M_HOLD" and bool(act_b6.get("steady", false)), "B6 M_HOLD 稳态 ok")
	check(runner.compensation_log.size() == b6_comp0 and runner.spoken_log.size() == b6_sp0, "B6 M_HOLD 无补偿：compensation_log +0，spoken_log +0")
	check((act_b6.get("compensations", []) as Array).is_empty() and partner.get_macro() == "M_HOLD", "B6 M_HOLD 作业内无补偿记录，partner=M_HOLD")
	_dump_active("B6_M_HOLD_NO_COMP")
	_print_trace("B6_M_HOLD_NO_COMP")

	# ============================================================ C. D7
	print("")
	print("================ C. D7 队列与熔断 ================")

	# ---- C1 队首覆写：同意图连来 3 包 → 只执行最新，前两包作废不补执行
	print("-- C1 队首覆写：同帧连发 3 个 M_HOLD 包 → 只执行最新，前两包作废不补执行")
	var c1_sup0 := runner.superseded_log.size()
	var c1_exec0 := runner.executed_total
	var c1_rows0 := runner.action_rows.size()
	var c1_j0 := runner.job_records.size()
	var res_c1a := _send(_pkt("M_HOLD", [_wt()], "我在这儿待命。"), "C1#1")
	var seq1 := _pending_last_seq()
	var res_c1b := _send(_pkt("M_HOLD", [_wt()], "我在这儿待命。"), "C1#2")
	var seq2 := _pending_last_seq()
	var res_c1c := _send(_pkt("M_HOLD", [_wt()], "我靠着你待命。"), "C1#3")
	var seq3 := _pending_last_seq()
	check(bool(res_c1a.get("ok", false)) and bool(res_c1b.get("ok", false)) and bool(res_c1c.get("ok", false)), "C1 三包均过网关 accepted（seq=%d / %d / %d，同一帧，runner 尚未取包）" % [seq1, seq2, seq3])
	var c1_ok := await _wait_until(func(): return runner.action_rows.size() >= c1_rows0 + 4 and not runner.is_idle() and runner.active_job_intent() == "M_HOLD" and bool(runner.active_job().get("steady", false)), 4000)
	await _wait(300)
	var act_c1 := runner.active_job()
	var c1_sups: Array = runner.superseded_log.slice(c1_sup0)
	var sup_pending_seqs: Array = []
	var sup_running_seqs: Array = []
	for s in c1_sups:
		var sd: Dictionary = s
		if String(sd.get("where", "")) == "pending":
			sup_pending_seqs.append(int(sd.get("packet_seq", 0)))
		else:
			sup_running_seqs.append(int(sd.get("packet_seq", 0)))
	check(c1_ok and int(act_c1.get("packet_seq", 0)) == seq3, "C1 只执行最新一包：active job packet_seq=%d == seq3(%d)" % [int(act_c1.get("packet_seq", 0)), seq3])
	check(sup_pending_seqs == [seq1, seq2], "C1 前两包在 pending 被作废（superseded pending seq=%s，期望 [%d, %d]）" % [str(sup_pending_seqs), seq1, seq2])
	check(runner.executed_total - c1_exec0 == 1, "C1 只 executes 1 包（executed_total +%d；作废两包不补执行）" % (runner.executed_total - c1_exec0))
	check(gw.pending.is_empty(), "C1 pending 已清空（%d）" % gw.pending.size())
	var c1_recs: Array = runner.job_records.slice(c1_j0)
	var c1_old_running := -1
	for rr in c1_recs:
		var rd: Dictionary = rr
		if int(rd.get("seq", 0)) == int(act_c1.get("seq", -1)) - 1:
			c1_old_running = int(rd.get("packet_seq", -1))
	check(sup_running_seqs.size() == 1, "C1 原本正在稳态的同意图作业被立即中断作废（running superseded seq=%s）" % str(sup_running_seqs))
	check(c1_old_running == int(sup_running_seqs[0]) if sup_running_seqs.size() == 1 else false, "C1 被中断作业的 packet_seq=%d 与 superseded(running) 记录一致" % c1_old_running)
	var c1_ir: Array = runner.action_rows.slice(c1_rows0)
	var c1_interrupt_rows := 0
	var c1_ok_rows := 0
	for r in c1_ir:
		var rd2: Dictionary = r
		if String(rd2.get("result", "")) == "interrupt":
			c1_interrupt_rows += 1
		elif String(rd2.get("result", "")) == "ok":
			c1_ok_rows += 1
	check(c1_interrupt_rows == 3 and c1_ok_rows == 1, "C1 日志：interrupt 行 3 条（1 条 running 中断 + 2 条 pending 作废）+ ok 行 1 条（最新包）→ interrupt=%d ok=%d" % [c1_interrupt_rows, c1_ok_rows])
	scen_data["C1_supersede"] = {"superseded": c1_sups, "rows": c1_ir, "active_packet_seq": int(act_c1.get("packet_seq", 0)), "seqs": [seq1, seq2, seq3], "executed_delta": runner.executed_total - c1_exec0}
	_dump_active("C1_M_HOLD_LATEST")
	_print_trace("C1_M_HOLD_LATEST")
	print("   C1 superseded_log 新增：%s" % JSON.stringify(c1_sups, "", false))

	# ---- C2 5 s 熔断（远距 M_GATHER > 5 s）→ 强制中断 + 兜底 M_HOLD；下一条正常包恢复
	print("-- C2 5 s 熔断：远距 M_GATHER（路程 5.58 s）> 5 s → timeout + 兜底 M_HOLD；下一条正常 M_FOLLOW 恢复")
	await _place(Vector2(60.0, 140.0), Vector2(640.0, 400.0))
	var th_c2: Entity = api.get_entity("tree_04")
	var trav_s := (partner.pos.distance_to(th_c2.pos) - 1.4 * EntityAPI.PX_PER_M) / GameTables.get_shared().movement_px_s("partner")
	var c2_j0 := runner.job_records.size()
	var c2_rows0 := runner.action_rows.size()
	var c2_t0 := Time.get_ticks_msec()
	var res_c2 := _send(_pkt("M_GATHER", [_mv("tree_04"), _it("tree_04")], "去远处采那根菌材。"), "C2")
	check(bool(res_c2.get("ok", false)), "C2 远距 M_GATHER(→tree_04，直线路程 %.2f s) 包 accepted" % trav_s)
	check(await _wait_until(func(): return runner.active_job_intent() == "M_GATHER", 1500), "C2 稳态 M_HOLD 让位 → M_GATHER 开始执行（接包即计时）")
	var rec_c2: Dictionary = await _wait_rec(c2_j0, "M_GATHER", "timeout", "breaker_5s", 8000)
	var c2_done := not rec_c2.is_empty()
	var c2_wall := Time.get_ticks_msec() - c2_t0
	_dump_ended("C2_BREAKER_5S", rec_c2)
	check(c2_done and String(rec_c2.get("result", "")) == "timeout" and String(rec_c2.get("reason", "")) == "breaker_5s", "C2 熔断 result=timeout reason=breaker_5s（elapsed %d ms，墙钟含首帧 %d ms）" % [int(rec_c2.get("elapsed_ms", -1)), c2_wall])
	check(int(rec_c2.get("elapsed_ms", 0)) >= 5000 and int(rec_c2.get("elapsed_ms", 0)) <= 5400, "C2 熔断时点 elapsed=%d ms ∈ [5000, 5400]（自接包起算，不含模型传输）" % int(rec_c2.get("elapsed_ms", -1)))
	check(_trace_has(rec_c2.get("trace", []), "timeout"), "C2 轨迹含 timeout 事件")
	check(partner.get_macro() == "M_HOLD", "C2 强制中断后兜底动作 M_HOLD（partner.get_macro()=%s）" % partner.get_macro())
	var c2_dist := partner.pos.distance_to(th_c2.pos) / EntityAPI.PX_PER_M
	check(c2_dist > 3.0, "C2 中断时未到达节点（距 tree_04 %.2f m）" % c2_dist)
	var c2_ok_row: Dictionary = {}
	for r in runner.action_rows.slice(c2_rows0):
		if String((r as Dictionary).get("result", "")) == "timeout":
			c2_ok_row = r
	check(String(c2_ok_row.get("target", "")) == "M_GATHER" and String(c2_ok_row.get("src", "")) == "macro" and String(c2_ok_row.get("actor", "")) == "partner", "C2 日志 evt=action actor=partner target=M_GATHER src=macro result=timeout（lat=%d ms）" % int(c2_ok_row.get("lat_ms", -1)))
	_print_trace("C2_BREAKER_5S")

	print("   C2 恢复：下一条正常包 M_FOLLOW（玩家移到搭子旁 3.6 m）")
	player.pos = partner.pos + Vector2(100.0, 60.0)
	# WP9.5：收紧跟前置（原「3.6 m 自动收到 2.5 m」口径改由收紧态承担，断言不变）
	partner.set_follow_tight(true)
	var c2b_rows0 := runner.action_rows.size()
	var res_c2b := _send(_pkt("M_FOLLOW", [_mv("player_01"), _wt()], "跟着你，别跑远。"), "C2-recover")
	check(bool(res_c2b.get("ok", false)), "C2 恢复包 M_FOLLOW accepted")
	var c2b_ok := await _wait_until(func(): return runner.action_rows.size() > c2b_rows0, 5000)
	await _wait(500)
	var act_c2b := runner.active_job()
	check(c2b_ok and String(act_c2b.get("intent", "")) == "M_FOLLOW" and bool(act_c2b.get("steady", false)), "C2 恢复成功：熔断后下一条正常包照常执行 → M_FOLLOW 稳态 ok")
	check(partner.pos.distance_to(player.pos) / EntityAPI.PX_PER_M <= 2.8, "C2 恢复后保持跟随距离 %.2f m ≤ 2.8 m" % (partner.pos.distance_to(player.pos) / EntityAPI.PX_PER_M))
	scen_data["C2_recover"] = {"action_rows": runner.action_rows.slice(c2b_rows0), "dist_m": partner.pos.distance_to(player.pos) / EntityAPI.PX_PER_M}
	_dump_active("C2_recover_M_FOLLOW")
	_print_trace("C2_recover_M_FOLLOW")

	# ---- C3 同宏连续 3 次无进展 → 中断（log 留痕）
	print("-- C3 同宏连续 3 次无进展：先 1 次成功 M_GATHER 清零计数 → 冻住搭子 → 连续 3 次 M_GATHER 失败（各 2 s 不可达）")
	await _place(Vector2(300.0, 300.0), Vector2(640.0, 400.0))
	var c3_j0 := runner.job_records.size()
	var res_c3a := _send(_pkt("M_GATHER", [_mv("tree_01"), _it("tree_01")], "去采点菌材。"), "C3-priming-ok")
	check(bool(res_c3a.get("ok", false)), "C3 清零用 M_GATHER(→tree_01) accepted")
	var rec_c3a: Dictionary = await _wait_rec(c3_j0, "M_GATHER", "ok", "completed", 9000)
	var c3a_done := not rec_c3a.is_empty()
	_dump_ended("C3_priming_GATHER_OK", rec_c3a)
	check(c3a_done and String(rec_c3a.get("result", "")) == "ok", "C3 前置：M_GATHER(tree_01) 成功 ok（elapsed %d ms）→ 无进展计数清零 %s" % [int(rec_c3a.get("elapsed_ms", -1)), str(runner.no_progress_snapshot())])
	_print_trace("C3_priming_GATHER_OK")
	await _place(Vector2(300.0, 300.0), Vector2(640.0, 400.0))
	partner.set_physics_process(false)   # 现场构造：搭子卡死（不可达）
	var c3_fail_recs: Array = []
	var c3_comp0 := runner.compensation_log.size()
	var c3_ok := true
	for i in 3:
		var j_before := runner.job_records.size()
		var res_i := _send(_pkt("M_GATHER", [_mv("rock_01"), _it("rock_01")], "去采那块焦壳岩。"), "C3-fail-%d" % (i + 1))
		if not bool(res_i.get("ok", false)):
			c3_ok = false
		var want_reason := "no_progress_limit" if i == 2 else "COMP_NO_TARGET"
		var rec_i: Dictionary = await _wait_rec(j_before, "M_GATHER", "interrupt", want_reason, 4500)
		c3_fail_recs.append(rec_i)
		_dump_ended("C3_GATHER_FAIL_%d" % (i + 1), rec_i)
	_print_trace("C3_GATHER_FAIL_1")
	_print_trace("C3_GATHER_FAIL_2")
	_print_trace("C3_GATHER_FAIL_3")
	check(c3_ok and c3_fail_recs.size() == 3 and not (c3_fail_recs[2] as Dictionary).is_empty(), "C3 连发 3 次 M_GATHER（冻住搭子）均被接包执行")
	var f1: Dictionary = c3_fail_recs[0] if c3_fail_recs.size() > 0 else {}
	var f2: Dictionary = c3_fail_recs[1] if c3_fail_recs.size() > 1 else {}
	var f3: Dictionary = c3_fail_recs[2] if c3_fail_recs.size() > 2 else {}
	var c3_comps: Array = runner.compensation_log.slice(c3_comp0)
	var ns: Array = []
	for c in c3_comps:
		ns.append(int((c as Dictionary).get("no_progress_n", 0)))
	check(c3_comps.size() == 3 and ns == [1, 2, 3], "C3 三次补偿 no_progress_n 递增 1→2→3（实际 %s）" % str(ns))
	check(String(f1.get("result", "")) == "interrupt" and String(f2.get("result", "")) == "interrupt", "C3 第 1、2 次：补偿结束 result=interrupt（未熔断）")
	check(String(f3.get("result", "")) == "interrupt" and String(f3.get("reason", "")).begins_with("no_progress_limit"), "C3 第 3 次：同宏连续 3 次无进展 → 强制中断 result=interrupt（reason=%s）" % String(f3.get("reason", "")))
	check(_trace_has(f3.get("trace", []), "no_progress_limit"), "C3 第 3 次轨迹含 no_progress_limit 事件")
	check(partner.get_macro() == "M_HOLD", "C3 第 3 次中断后兜底 M_HOLD（partner.get_macro()=%s）" % partner.get_macro())
	check(int(runner.no_progress_snapshot().get("M_GATHER", 0)) == 0, "C3 中断后计数复位（no_progress=%s）" % str(runner.no_progress_snapshot()))
	scen_data["C3_no_progress_3"] = {"fails": [f1, f2, f3], "compensations": c3_comps}
	partner.set_physics_process(true)

	# ============================================================ 收尾：日志导出 + 证据
	print("")
	print("================ 收尾：framework_log 导出 + 证据 ================")
	var all_lines := _read_lines(log_path)
	var new_rows: Array = []
	for i in range(log_before, all_lines.size()):
		new_rows.append(all_lines[i])
	var action_lines: Array = []
	var fallback_lines: Array = []
	var bad_action := 0
	for ln in new_rows:
		var jv: Variant = JSON.parse_string(String(ln))
		if typeof(jv) != TYPE_DICTIONARY:
			continue
		var d: Dictionary = jv
		if String(d.get("evt", "")) == "action" and String(d.get("src", "")) == "macro":
			action_lines.append(String(ln))
			var ok_actor := String(d.get("actor", "")) == "partner"
			var res := String(d.get("result", ""))
			var ok_res := res == "ok" or res == "interrupt" or res == "timeout"
			if not (ok_actor and ok_res and d.keys().size() == 11):
				bad_action += 1
		elif String(d.get("evt", "")) == "fallback" and String(d.get("src", "")) == "macro":
			fallback_lines.append(String(ln))
	check(action_lines.size() > 0 and bad_action == 0, "framework_log evt=action（actor=partner / src=macro / result∈ok|interrupt|timeout / 11 字段）行 %d 条，非法 %d 条" % [action_lines.size(), bad_action])
	var res_hist: Dictionary = {}
	for ln in action_lines:
		var d2: Dictionary = JSON.parse_string(String(ln))
		var k := String(d2.get("result", ""))
		res_hist[k] = int(res_hist.get(k, 0)) + 1
	check(int(res_hist.get("ok", 0)) > 0 and int(res_hist.get("interrupt", 0)) > 0 and int(res_hist.get("timeout", 0)) > 0, "evt=action result 分布：%s" % str(res_hist))
	check(fallback_lines.size() == runner.compensation_log.size(), "evt=fallback（src=macro, target=COMP_*）行 %d 条 == compensation_log %d 条" % [fallback_lines.size(), runner.compensation_log.size()])
	check(lw.rejected_rows == 0, "framework_log 非法枚举行拒写 rejected_rows = %d（应 0）" % lw.rejected_rows)

	# ---- 写证据文件
	_write_text("wp5_framework_log_action_rows.jsonl", "\n".join(PackedStringArray(action_lines)) + "\n")
	_write_text("wp5_framework_log_fallback_rows.jsonl", "\n".join(PackedStringArray(fallback_lines)) + "\n")
	_write_text("wp5_framework_log_new_rows.jsonl", "\n".join(PackedStringArray(new_rows)) + "\n")
	_write_text("wp5_macro_parse.json", JSON.stringify({"source": "project/config/macros.json", "macros": parse_dump, "note": "MacroRunner.configure() 逐条解析 atoms 字符串得到的步骤模板"}, "  ", false))
	var traces_json := {"wp": "S0_WP5", "run_at": FrameworkLogWriter.now_iso8601(), "traces": trace_dump, "scenarios": scen_data}
	_write_text("wp5_traces.json", JSON.stringify(traces_json, "  ", false))
	var summary := {
		"wp": "S0_WP5", "gate": "D7+§2.2", "run_at": FrameworkLogWriter.now_iso8601(), "evidence_dir": ev_dir,
		"pass": pass_n, "fail": fail_n, "fails": fails,
		"framework_log": {"path": log_path, "new_rows": new_rows.size(), "action_rows": action_lines.size(), "action_result_hist": res_hist, "fallback_rows": fallback_lines.size()},
		"runner_snapshot": runner.snapshot(),
		"gateway_snapshot": gw.stats_snapshot(),
		"gateway_executed_entries": (gw.executed_entries as Array).duplicate(true),
	}
	_write_text("wp5_summary.json", JSON.stringify(summary, "  ", false))
	print("")
	print("== WP5 MACRO TEST: %s（PASS %d / FAIL %d）==" % ["PASS" if fail_n == 0 else "FAIL", pass_n, fail_n])
	for f in fails:
		print("   FAIL: %s" % String(f))
	quit(0 if fail_n == 0 else 1)

func _write_text(fname: String, text: String) -> void:
	var f := FileAccess.open(ev_dir.path_join(fname), FileAccess.WRITE)
	if f != null:
		f.store_string(text)
		f.close()