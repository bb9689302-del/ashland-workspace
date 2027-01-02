class_name FallbackPool
extends Node
## S0 WP6 · D9 兜底三件套（短句池 / 写死宏 / 沉默动作）
##
## 1) 短句池：project/config/pool_sentences.json 驱动（8 场景各 ≥8 条、每条 10–20 字（含标点）运行时校验；
##    选句 = 场景内轮转 + 最近 dedup_window(=3) 条不重复）。
## 2) 写死宏：兜底只允许 macros.json 里的六条宏（fallback_macro 默认 M_FOLLOW，configure 时校验 ∈ macros.json::macros[].name；
##    不在六宏内 → parse_errors + configure 返回 false），不造第七种动作。
## 3) 沉默动作：歪头 tilt / 叹气 sigh / 继续干活 work —— 在 partner 上真的摆姿态（partner._draw 画姿态：歪头偏转+「？」、
##    嘴边冒气团、身体轻晃+头顶干活点），不是只写日志。
##
## 入口（写在 gateway.fallback_pool = 本节点）：
##   gateway._fallback_hook(reason_code,...) → on_model_failure()：模型超时/断网/拒包 → 写 evt=fallback actor=partner
##       target=<原因码> src=pool tok 0 0 lat_ms=<提交→气泡 实测 ms> result=reject|timeout（不再 src=rule）
##       + 气泡 = 池中文案 + 兜底宏（写死宏）+ 沉默动作（timeout/断网→叹气，拒包→歪头；随后自动接「继续干活」）
##   gateway.request_submitted → on_request_submitted()：玩家发指令/对话一提交（L0 立回，不等模型、0 Token）
##       → 立刻面向玩家 + 歪头（听/想）+ 池中短句气泡（保证 ≤200 ms 内有首个可见变化，断网/超时时不静止）

signal sentence_spoken(rec: Dictionary)
signal silence_posed(pose: String, dur_ms: int, source: String)
signal fallback_handled(rec: Dictionary)

const REQUIRED_SCENES: Array = ["stuck", "no_target", "no_food", "hurt", "hp_low", "threat_touch", "nightfall", "idle"]
const MIN_PER_SCENE := 8
const LEN_MIN := 10
const LEN_MAX := 20
const CONTROL_CFG := "event_v0.json"
const FALLBACK_MACRO_DEFAULT := "M_FOLLOW"

var gateway: Node = null
var partner: PartnerEntity = null
var player: Entity = null
var world: GameWorld = null
var log_writer: FrameworkLogWriter = null
var project_dir: String = ""
var enabled: bool = true

var parse_errors: Array = []
var scenes: Dictionary = {}            # scene → Array[String]（pool_sentences.json 原句）
var dedup_window: int = 3
var macro_names: Array = []            # 六条写死宏（macros.json 唯一来源）
var fallback_macro: String = FALLBACK_MACRO_DEFAULT
var cfg: Dictionary = {}               # event_v0.json::fallback 节
var validation: Dictionary = {}        # 校验快照（每场景条数 / 长度区间）

var spoken_log: Array = []             # 选句记录 {ts, scene, text, source}
var fallback_records: Array = []       # 模型失败兜底记录
var ack_records: Array = []            # 提交立回记录
var silence_log: Array = []            # 沉默动作记录 {ts, t_ms, pose, dur_ms, source}
var fallback_row_mirror: Array = []    # 本池写出的 evt=fallback(src=pool) 行镜像

var _recent: Array = []                # 最近 dedup_window 条（跨场景）
var _cursor: Dictionary = {}           # scene → 下一个候选下标
var _work_at_ms: int = 0
var _work_dur_ms: int = 0
var _work_source: String = ""

# ================================================================== 装配 / 校验

func configure(p_gateway: Node, p_partner: PartnerEntity, p_player: Entity, p_world: GameWorld, p_log: FrameworkLogWriter, p_project_dir: String = "") -> bool:
	gateway = p_gateway
	partner = p_partner
	player = p_player
	world = p_world
	log_writer = p_log
	project_dir = p_project_dir if p_project_dir != "" else ProcManager.default_project_dir()
	parse_errors.clear()
	scenes.clear()
	macro_names.clear()
	validation = {"scenes": {}, "required": REQUIRED_SCENES.duplicate(), "min_per_scene": MIN_PER_SCENE, "len_min": LEN_MIN, "len_max": LEN_MAX}
	var cfg_dir := project_dir.path_join("config")
	# ---- 1) 短句池（8 场景 × ≥8 条 × 10–20 字）
	var pp := cfg_dir.path_join("pool_sentences.json")
	if not FileAccess.file_exists(pp):
		parse_errors.append("pool_sentences.json 不存在：%s" % pp)
	else:
		var pv: Variant = JSON.parse_string(FileAccess.get_file_as_string(pp))
		if typeof(pv) != TYPE_DICTIONARY:
			parse_errors.append("pool_sentences.json 不是 JSON 对象")
		else:
			dedup_window = maxi(0, int((pv as Dictionary).get("dedup_window", 3)))
			var sc: Variant = (pv as Dictionary).get("scenes", {})
			if typeof(sc) == TYPE_DICTIONARY:
				scenes = sc
	var all_min := 999
	var all_max := 0
	var total := 0
	for scn in REQUIRED_SCENES:
		var arr: Variant = scenes.get(String(scn), null)
		if typeof(arr) != TYPE_ARRAY:
			parse_errors.append("pool_sentences.json 缺场景 %s" % String(scn))
			validation["scenes"][String(scn)] = {"count": 0, "ok": false}
			continue
		var a: Array = arr
		var bad_len := 0
		var lmin := 999
		var lmax := 0
		for s in a:
			var ln := String(s).length()
			lmin = mini(lmin, ln)
			lmax = maxi(lmax, ln)
			if ln < LEN_MIN or ln > LEN_MAX:
				bad_len += 1
		var okc := a.size() >= MIN_PER_SCENE and bad_len == 0
		validation["scenes"][String(scn)] = {"count": a.size(), "len_min": lmin, "len_max": lmax, "bad_len": bad_len, "ok": okc}
		if a.size() < MIN_PER_SCENE:
			parse_errors.append("场景 %s 仅 %d 条（要求 ≥%d）" % [String(scn), a.size(), MIN_PER_SCENE])
		if bad_len > 0:
			parse_errors.append("场景 %s 有 %d 条长度不在 %d–%d 字（含标点）" % [String(scn), bad_len, LEN_MIN, LEN_MAX])
		if lmin < all_min:
			all_min = lmin
		if lmax > all_max:
			all_max = lmax
		total += a.size()
	validation["dedup_window"] = dedup_window
	validation["total_sentences"] = total
	validation["len_min"] = all_min if all_min != 999 else 0
	validation["len_max"] = all_max
	# WP7 兼容 ≥8 场景：GLM 之后在 pool_sentences.json 追加新场景（如 whistle「来了！」）不得让校验挂掉 ——
	#   8 个必需场景照旧硬校验（≥8 条、10–20 字）；**新增的额外场景**只登记不设限（条数/字数由 GLM 定，任何非空字符串数组都收）
	var extra_scenes: Dictionary = {}
	for scn2 in scenes.keys():
		var sname := String(scn2)
		if REQUIRED_SCENES.has(sname):
			continue
		var arr2: Variant = scenes[scn2]
		if typeof(arr2) != TYPE_ARRAY:
			extra_scenes[sname] = {"count": 0, "ok": false}
			continue
		var good := 0
		var lmin2 := 999
		var lmax2 := 0
		for s2 in (arr2 as Array):
			var t2 := String(s2).strip_edges()
			if t2 != "":
				good += 1
			lmin2 = mini(lmin2, t2.length())
			lmax2 = maxi(lmax2, t2.length())
		extra_scenes[sname] = {"count": (arr2 as Array).size(), "non_empty": good, "len_min": lmin2 if lmin2 != 999 else 0, "len_max": lmax2, "ok": good > 0}
	validation["extra_scenes"] = extra_scenes
	validation["scene_count"] = scenes.size()
	validation["required_scene_count"] = REQUIRED_SCENES.size()
	# ---- 2) 写死宏（只允许 macros.json 六宏）
	var mp := cfg_dir.path_join("macros.json")
	if not FileAccess.file_exists(mp):
		parse_errors.append("macros.json 不存在：%s" % mp)
	else:
		var mv: Variant = JSON.parse_string(FileAccess.get_file_as_string(mp))
		if typeof(mv) == TYPE_DICTIONARY:
			for md in ((mv as Dictionary).get("macros", []) as Array):
				if typeof(md) == TYPE_DICTIONARY and String((md as Dictionary).get("name", "")) != "":
					macro_names.append(String((md as Dictionary).get("name", "")))
		else:
			parse_errors.append("macros.json 不是 JSON 对象")
	if macro_names.is_empty():
		parse_errors.append("macros.json 未载入任何宏名（兜底写死宏无来源）")
	# ---- 3) 控制配置（event_v0.json::fallback）
	cfg = {"macro": FALLBACK_MACRO_DEFAULT, "bubble_ms": 1800, "ack_bubble_ms": 900, "scene_by_reason": {}, "silence_ms": {"ack": 600, "tilt": 600, "sigh": 700, "work": 1200}}
	var ep := cfg_dir.path_join(CONTROL_CFG)
	if FileAccess.file_exists(ep):
		var ev: Variant = JSON.parse_string(FileAccess.get_file_as_string(ep))
		if typeof(ev) == TYPE_DICTIONARY and typeof((ev as Dictionary).get("fallback", null)) == TYPE_DICTIONARY:
			var fb: Dictionary = (ev as Dictionary)["fallback"]
			for k in fb.keys():
				cfg[k] = fb[k]
	else:
		parse_errors.append("%s 不存在：%s" % [CONTROL_CFG, ep])
	fallback_macro = String(cfg.get("macro", FALLBACK_MACRO_DEFAULT))
	if not macro_names.has(fallback_macro):
		parse_errors.append("兜底宏 %s 不在 macros.json 六宏内（写死宏只允许六条：%s）" % [fallback_macro, str(macro_names)])
	validation["macro_names"] = macro_names.duplicate()
	validation["fallback_macro"] = fallback_macro
	validation["silence_ms"] = (cfg.get("silence_ms", {}) as Dictionary).duplicate(true)
	# ---- 4) 信号接线
	if gateway != null and is_instance_valid(gateway):
		if gateway.has_signal("request_submitted") and not gateway.request_submitted.is_connected(_on_request_submitted):
			gateway.request_submitted.connect(_on_request_submitted)
	return parse_errors.is_empty()

func set_enabled(v: bool) -> void:
	enabled = v

func allowed_macro(name: String) -> bool:
	return macro_names.has(name)

func _silence_ms(key: String) -> int:
	var sm: Dictionary = cfg.get("silence_ms", {})
	return maxi(1, int(sm.get(key, 600)))

func _process(_delta: float) -> void:
	# 「继续干活」延时上姿态：沉默动作（歪头/叹气）结束后自动接上（同一兜底序列的第三拍）
	if _work_at_ms > 0 and Time.get_ticks_msec() >= _work_at_ms:
		_work_at_ms = 0
		pose("work", _work_dur_ms, _work_source)

# ================================================================== 短句池选句

## 从 pool_sentences.json 对应场景取一句（场景内轮转 + 最近 dedup_window 条不重复）；文案只来自池子，不自造
func say(scene: String, source: String = "") -> String:
	var arr: Variant = scenes.get(scene, null)
	if typeof(arr) != TYPE_ARRAY or (arr as Array).is_empty():
		return ""
	var a: Array = arr
	var cur := int(_cursor.get(scene, 0))
	var pick := ""
	for i in a.size():
		var s := String(a[(cur + i) % a.size()])
		if not _recent.has(s):
			pick = s
			cur = (cur + i + 1) % a.size()
			break
	if pick == "":
		pick = String(a[cur % a.size()])
		cur = (cur + 1) % a.size()
	_cursor[scene] = cur
	_recent.append(pick)
	while _recent.size() > dedup_window:
		_recent.pop_front()
	var rec := {"ts": FrameworkLogWriter.now_iso8601(), "t_ms": Time.get_ticks_msec(), "scene": scene, "text": pick, "source": source}
	spoken_log.append(rec)
	sentence_spoken.emit(rec)
	return pick

func recent_sentences() -> Array:
	return _recent.duplicate()

# ================================================================== 沉默动作（在搭子上真的摆姿态）

func pose(pose_name: String, dur_ms: int, source: String) -> void:
	var now := Time.get_ticks_msec()
	if partner != null and is_instance_valid(partner):
		partner.set_silence_pose(pose_name, dur_ms)
	silence_log.append({"ts": FrameworkLogWriter.now_iso8601(), "t_ms": now, "pose": pose_name, "dur_ms": dur_ms, "source": source})
	silence_posed.emit(pose_name, dur_ms, source)

# ================================================================== 模型失败 → 兜底（D9 短句池 + 写死宏 + 沉默动作）

func _scene_for(reason_code: String) -> String:
	var m: Dictionary = cfg.get("scene_by_reason", {})
	if m.has(reason_code):
		return String(m[reason_code])
	if m.has("DEFAULT"):
		return String(m["DEFAULT"])
	return "idle"

## gateway._fallback_hook 直调（模型超时 / 断网 / 拒包）
func on_model_failure(reason_code: String, raw_text: String, meta: Dictionary) -> Dictionary:
	if not enabled:
		return {"handled": false, "wrote_row": false, "scene": "", "sentence": ""}
	var now := Time.get_ticks_msec()
	var result_str := "timeout" if reason_code == "R_TIMEOUT" else "reject"
	var scene := _scene_for(reason_code)
	var sentence := say(scene, "fallback:" + reason_code)
	var bubble_ms := int(cfg.get("bubble_ms", 1800))
	# ① 气泡 = 池中文案（立即）
	if partner != null and is_instance_valid(partner):
		partner.set_bubble(sentence, bubble_ms, "fallback:" + reason_code)
	# ② 沉默动作第一拍：超时/断网 → 叹气 sigh；拒包 → 歪头 tilt；随后（沉默时长到）自动接「继续干活 work」
	var first_pose := "sigh" if result_str == "timeout" else "tilt"
	var p_ms := _silence_ms(first_pose)
	pose(first_pose, p_ms, "fallback:" + result_str)
	_work_at_ms = now + p_ms
	_work_dur_ms = _silence_ms("work")
	_work_source = "after_" + first_pose
	# ③ 兜底宏 = 写死宏（configure 已校验 ∈ macros.json 六宏）
	if partner != null and is_instance_valid(partner) and allowed_macro(fallback_macro):
		partner.set_macro(fallback_macro)
	# ④ framework_log：evt=fallback actor=partner target=<原因码> src=pool tok 0 0 lat_ms=<提交→气泡 ms> result=reject|timeout
	var lat_ms := maxi(0, now - int(meta.get("submitted_ms", now)))
	var wrote := false
	if log_writer != null and is_instance_valid(log_writer):
		wrote = log_writer.write_row("fallback", "partner", reason_code, "pool", 0, 0, lat_ms, result_str)
	if wrote:
		fallback_row_mirror.append({"ts": FrameworkLogWriter.now_iso8601(), "evt": "fallback", "actor": "partner", "target": reason_code, "src": "pool", "tok_in": 0, "tok_out": 0, "lat_ms": lat_ms, "result": result_str, "scene": scene, "sentence": sentence})
	var rec := {
		"ts": FrameworkLogWriter.now_iso8601(), "t_ms": now, "reason_code": reason_code, "result": result_str,
		"scene": scene, "sentence": sentence, "bubble_ms": bubble_ms, "lat_ms": lat_ms,
		"first_pose": first_pose, "work_after_ms": p_ms, "fallback_macro": fallback_macro,
		"phase": String(meta.get("phase", "")), "wrote_row": wrote,
	}
	fallback_records.append(rec)
	fallback_handled.emit(rec)
	return {"handled": true, "wrote_row": wrote, "scene": scene, "sentence": sentence, "lat_ms": lat_ms, "pose": first_pose, "macro": fallback_macro}

# ================================================================== 玩家发指令/对话 → L0 立回（不等模型，0 Token）

func _on_request_submitted(req_id: int, user_text: String, meta: Dictionary) -> void:
	if not enabled:
		return
	# WP8：L1/L2（事件/主动）的提交不走 ack 池气泡——L0 反射气泡已由事件/吹哨/心跳占槽，ack 会把它立刻盖掉
	if bool(meta.get("no_ack", false)):
		return
	# D13a：L3 聊天已在 aliveness.say_player 提交瞬间做过 L0 立回（meta.ack_done=true）→ 提交时不再二次 ack（去重，避免同拍两气泡）
	if bool(meta.get("ack_done", false)):
		return
	ack_chat(user_text, req_id, meta)

## D13a：L0 立回（idle 池句气泡 + 转向玩家 + 歪头 + ack_records 记账，0 Token 不等模型）。
## gateway.request_submitted 路径（_on_request_submitted，玩家指令）与 aliveness.say_player（L3 聊天提交瞬间，不等 LLM 就绪/空闲）共用。
## 返回 {handled, sentence, req_id, lat_ms, turned, dot_before, focus}（aliveness 记 reflex_slot + event_v0.log_chat_ack 用）。
func ack_chat(user_text: String = "", req_id: int = -1, meta: Dictionary = {}) -> Dictionary:
	if not enabled:
		return {"handled": false, "sentence": "", "req_id": req_id, "lat_ms": 0, "turned": false, "dot_before": null, "focus": []}
	var now := Time.get_ticks_msec()
	var sentence := say("idle", "ack")
	var turned := false
	var dot_before: Variant = null
	var focus: Array = []
	if partner != null and is_instance_valid(partner):
		partner.set_bubble(sentence, int(cfg.get("ack_bubble_ms", 900)), "request_ack")
		if player != null and is_instance_valid(player):
			var d := player.pos - partner.pos
			if d.length() > 0.5:
				var dir := d.normalized()
				if not partner.facing.is_zero_approx():
					dot_before = partner.facing.normalized().dot(dir)
					turned = not partner.facing.normalized().is_equal_approx(dir)
				else:
					turned = true
				partner.facing = dir
				partner.queue_redraw()
				focus = [player.pos.x, player.pos.y]
	pose("tilt", _silence_ms("ack"), "request_ack")
	var submitted_ms := int(meta.get("submitted_ms", now))
	var lat_ms := maxi(0, now - submitted_ms)
	ack_records.append({
		"ts": FrameworkLogWriter.now_iso8601(), "req_id": req_id, "t_ms": now,
		"submitted_ms": submitted_ms,
		"lat_ms": lat_ms,
		"text": sentence, "pose": "tilt", "user_text": user_text.substr(0, 40), "phase": String(meta.get("phase", "")),
	})
	return {"handled": true, "sentence": sentence, "req_id": req_id, "lat_ms": lat_ms, "turned": turned, "dot_before": dot_before, "focus": focus}

# ================================================================== 快照（证据用）

func snapshot() -> Dictionary:
	return {
		"enabled": enabled, "parse_errors": parse_errors.duplicate(), "validation": validation.duplicate(true),
		"fallback_macro": fallback_macro, "macro_names": macro_names.duplicate(),
		"spoken_total": spoken_log.size(), "spoken_log": spoken_log.duplicate(true),
		"fallback_records": fallback_records.duplicate(true), "ack_records": ack_records.duplicate(true),
		"silence_log": silence_log.duplicate(true), "fallback_row_mirror": fallback_row_mirror.duplicate(true),
		"recent": _recent.duplicate(),
	}