class_name SchemaGate
extends RefCounted
## D6 动作包校验网关（WP4）。四步（施工单 §2.4）：
##   1 Schema（必填键/多键即拒/类型/v=1/ttl_ms∈[1,3000]/actions 形状；line 超长 → 收口或换短句池）
##   2 枚举白名单（intent 7 / verb 10 / mood 6 / speak_pool 场景）
##   3 目标实体存在性（对当前场景实体表）
##   4 距离/合法性规则层（宏与动词组合、目标类别、距离按同包前序 move_to 推演站位核验）
## 任一步失败：整包丢弃，返回 {ok:false, stage, reason_code, message}；纯逻辑、不依赖场景树。

const PX_PER_M := 32.0   # 与 EntityAPI.PX_PER_M 一致
## 9 白名单动词（施工单 §2.4 / 技术路线 §4.2 原文实列 9 个）。WP6.5：ai_ops 通道直接复用本常量，不另造动词表；
## configure() 时校验 action_schema.json::verbs 的键与本常量一一对应（动作包校验与 AI 通道同一份动词表）。
const VERBS := ["move_to", "interact", "attack", "pickup", "equip", "place", "drop", "wait", "speak_pool"]

var cfg: Dictionary = {}
var pool_scenes: Dictionary = {}
var config_path: String = ""
var pool_path: String = ""
var load_errors: Array = []
var _pool_rr: int = 0

static func default_config_dir() -> String:
	# WP10：导出包（exe 同目录）与 editor 调试统一走 ProcManager.default_project_dir()
	return ProcManager.default_project_dir().path_join("config")

## 加载 action_schema.json + pool_sentences.json；返回是否成功
func configure(config_dir: String = "") -> bool:
	var d := config_dir if config_dir != "" else default_config_dir()
	load_errors = []
	cfg = {}
	pool_scenes = {}
	config_path = d.path_join("action_schema.json")
	pool_path = d.path_join("pool_sentences.json")
	if not FileAccess.file_exists(config_path):
		load_errors.append("missing:" + config_path)
	else:
		var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(config_path))
		if typeof(v) == TYPE_DICTIONARY:
			cfg = v
			var vk: Dictionary = (cfg as Dictionary).get("verbs", {})
			var ks := vk.keys()
			ks.sort()
			var want := VERBS.duplicate()
			want.sort()
			if ks != want:
				load_errors.append("verbs_mismatch:%s≠%s" % [str(ks), str(want)])
		else:
			load_errors.append("bad_json:" + config_path)
	if not FileAccess.file_exists(pool_path):
		load_errors.append("missing:" + pool_path)
	else:
		var pv: Variant = JSON.parse_string(FileAccess.get_file_as_string(pool_path))
		if typeof(pv) == TYPE_DICTIONARY and typeof(pv.get("scenes", null)) == TYPE_DICTIONARY:
			pool_scenes = pv["scenes"]
		else:
			load_errors.append("bad_json:" + pool_path)
	return load_errors.is_empty()

func pool_scene_names() -> Array:
	return pool_scenes.keys()

func intents() -> Array:
	return cfg.get("intents", [])

func verbs() -> Array:
	return cfg.get("verbs", {}).keys()

func moods() -> Array:
	return cfg.get("moods", [])

## 核心入口：raw 可为 JSON 字符串或 Dictionary；ctx = {entities:{id:{kind,pos}}, actor_pos:Vector2, pool_scenes:[...]}
## 返回 {ok, stage, reason_code, message, packet, fixes}
func validate(raw: Variant, ctx: Dictionary) -> Dictionary:
	var out: Dictionary = {
		"ok": false, "stage": "", "reason_code": "", "message": "",
		"packet": null, "fixes": {},
	}
	if cfg.is_empty():
		return _fail(out, "schema", "R_SCHEMA_TYPE", "网关校验表未加载（action_schema.json）")
	# ---------- 解析原始输出 ----------
	var obj: Dictionary = {}
	if typeof(raw) == TYPE_STRING:
		var j := JSON.new()
		if j.parse(String(raw)) != OK:
			return _fail(out, "schema", "R_SCHEMA_JSON_PARSE", "JSON 解析失败：%s" % j.get_error_message())
		if typeof(j.data) != TYPE_DICTIONARY:
			return _fail(out, "schema", "R_SCHEMA_NOT_OBJECT", "顶层不是 JSON 对象（实际 %s）" % type_string(typeof(j.data)))
		obj = j.data
	elif typeof(raw) == TYPE_DICTIONARY:
		obj = raw
	else:
		return _fail(out, "schema", "R_SCHEMA_NOT_OBJECT", "顶层不是 JSON 对象（实际 %s）" % type_string(typeof(raw)))

	# ================= 第 1 步 Schema =================
	var pkeys: Array = cfg.get("packet_keys", [])
	for k in pkeys:
		if not obj.has(k):
			return _fail(out, "schema", "R_SCHEMA_MISSING_KEY", "缺必填键：%s" % String(k))
	for k in obj.keys():
		if not pkeys.has(String(k)):
			return _fail(out, "schema", "R_SCHEMA_EXTRA_KEY", "多出未允许的键：%s" % String(k))
	var v = obj["v"]
	if not _is_int_like(v):
		return _fail(out, "schema", "R_SCHEMA_TYPE", "v 必须为整数（实际 %s）" % type_string(typeof(v)))
	var want_v := int(cfg.get("packet_version", 1))
	if int(round(float(v))) != want_v:
		return _fail(out, "schema", "R_SCHEMA_VERSION", "v=%s ≠ %d" % [str(v), want_v])
	if typeof(obj["intent"]) != TYPE_STRING:
		return _fail(out, "schema", "R_SCHEMA_TYPE", "intent 必须为字符串")
	if typeof(obj["mood"]) != TYPE_STRING:
		return _fail(out, "schema", "R_SCHEMA_TYPE", "mood 必须为字符串")
	if typeof(obj["line"]) != TYPE_STRING:
		return _fail(out, "schema", "R_SCHEMA_TYPE", "line 必须为字符串")
	var ttl = obj["ttl_ms"]
	if not _is_int_like(ttl):
		return _fail(out, "schema", "R_SCHEMA_TYPE", "ttl_ms 必须为整数（实际 %s）" % type_string(typeof(ttl)))
	var ttl_i := int(round(float(ttl)))
	var ttl_cfg: Dictionary = cfg.get("ttl_ms", {})
	var tmin := int(ttl_cfg.get("min", 1))
	var tmax := int(ttl_cfg.get("max", 3000))
	if ttl_i < tmin or ttl_i > tmax:
		return _fail(out, "schema", "R_SCHEMA_TTL_RANGE", "ttl_ms=%d 超出 [%d, %d]" % [ttl_i, tmin, tmax])
	if typeof(obj["actions"]) != TYPE_ARRAY:
		return _fail(out, "schema", "R_SCHEMA_TYPE", "actions 必须为数组（实际 %s）" % type_string(typeof(obj["actions"])))
	var akeys: Array = cfg.get("action_keys", [])
	var acts: Array = []
	var actions_in: Array = obj["actions"]
	for ai in actions_in.size():
		var a: Variant = actions_in[ai]
		if typeof(a) != TYPE_DICTIONARY:
			return _fail(out, "schema", "R_SCHEMA_TYPE", "actions[%d] 必须为对象（实际 %s）" % [ai, type_string(typeof(a))])
		for k in akeys:
			if not a.has(k):
				return _fail(out, "schema", "R_SCHEMA_ACTION_MISSING_KEY", "actions[%d] 缺键：%s" % [ai, String(k)])
		for k in a.keys():
			if not akeys.has(String(k)):
				return _fail(out, "schema", "R_SCHEMA_ACTION_EXTRA_KEY", "actions[%d] 多出未允许的键：%s" % [ai, String(k)])
		if typeof(a["verb"]) != TYPE_STRING:
			return _fail(out, "schema", "R_SCHEMA_TYPE", "actions[%d].verb 必须为字符串" % ai)
		if typeof(a["target"]) != TYPE_STRING:
			return _fail(out, "schema", "R_SCHEMA_TYPE", "actions[%d].target 必须为字符串" % ai)
		if typeof(a["arg"]) != TYPE_DICTIONARY:
			return _fail(out, "schema", "R_SCHEMA_TYPE", "actions[%d].arg 必须为对象" % ai)
		acts.append({"verb": String(a["verb"]), "target": String(a["target"]), "arg": (a["arg"] as Dictionary).duplicate(true)})
	# line 超长处理（§2.4：按最后一个句末标点收口；收不住换短句池；不允许半截话）
	var orig_line := String(obj["line"])
	var lf: Dictionary = normalize_line(orig_line)
	out["fixes"] = {
		"line_truncated": bool(lf["truncated"]),
		"line_fallback_pool": bool(lf["fallback_pool"]),
		"line_original": orig_line,
		"line_final": String(lf["line"]),
	}
	var intent := String(obj["intent"])
	var mood := String(obj["mood"])

	# ================= 第 2 步 枚举白名单 =================
	var intent_whitelist: Array = cfg.get("intents", [])
	if not intent_whitelist.has(intent):
		if intent.begins_with("M_") or intent.begins_with("m_"):
			return _fail(out, "enum", "R_ENUM_INTENT_UNKNOWN_MACRO", "编造宏名（不在 S0 六宏内）：%s" % intent)
		return _fail(out, "enum", "R_ENUM_INTENT", "intent 不在白名单：%s" % intent)
	var mood_whitelist: Array = cfg.get("moods", [])
	if not mood_whitelist.has(mood):
		return _fail(out, "enum", "R_ENUM_MOOD", "mood 不在 6 枚举内：%s" % mood)
	var verbs_cfg: Dictionary = cfg.get("verbs", {})
	for i in acts.size():
		var verb := String(acts[i]["verb"])
		if not verbs_cfg.has(verb):
			return _fail(out, "enum", "R_ENUM_VERB", "actions[%d].verb 不在 10 动词白名单：%s" % [i, verb])
		if bool(verbs_cfg[verb].get("arg_scene_from_pool", false)):
			var argd: Dictionary = acts[i]["arg"]
			var sc_v: Variant = argd.get("scene", null)
			if typeof(sc_v) != TYPE_STRING or not pool_scenes.has(String(sc_v)):
				return _fail(out, "enum", "R_ENUM_POOL_SCENE", "actions[%d] speak_pool 场景不在短句池：%s" % [i, str(sc_v)])

	# ================= 第 3 步 目标实体存在性 =================
	var entities: Dictionary = ctx.get("entities", {})
	for i in acts.size():
		var verb3 := String(acts[i]["verb"])
		var tid3 := String(acts[i]["target"])
		var spec3: Dictionary = verbs_cfg.get(verb3, {})
		if String(spec3.get("target", "required")) == "required" and tid3 == "":
			return _fail(out, "target", "R_TARGET_REQUIRED", "actions[%d] verb=%s 需要 target" % [i, verb3])
		if tid3 != "" and not entities.has(tid3):
			return _fail(out, "target", "R_TARGET_NOT_FOUND", "actions[%d] 目标实体不存在：%s" % [i, tid3])

	# ================= 第 4 步 距离/合法性规则层 =================
	var allowed_map: Dictionary = cfg.get("intent_allowed_verbs", {})
	var allowed: Array = allowed_map.get(intent, [])
	if acts.is_empty() and bool(cfg.get("non_chat_requires_actions", true)) and intent != "chat":
		return _fail(out, "rule", "R_RULE_EMPTY_ACTIONS", "intent=%s 但 actions 为空（仅 chat 允许空动作）" % intent)
	var planned: Vector2 = _v2(ctx.get("actor_pos", Vector2.ZERO))
	for i in acts.size():
		var verb4 := String(acts[i]["verb"])
		var tid4 := String(acts[i]["target"])
		var spec4: Dictionary = verbs_cfg.get(verb4, {})
		if not allowed.has(verb4):
			return _fail(out, "rule", "R_RULE_MACRO_VERB", "intent=%s 不允许 verb=%s（组合非法）" % [intent, verb4])
		if String(spec4.get("target", "required")) == "forbidden" and tid4 != "":
			return _fail(out, "rule", "R_RULE_TARGET_FORBIDDEN", "actions[%d] verb=%s 不允许带 target（实际 %s）" % [i, verb4, tid4])
		if tid4 != "":
			var ent: Dictionary = entities.get(tid4, {})
			var kind := String(ent.get("kind", ""))
			var kinds: Array = spec4.get("target_kind", [])
			var by_intent: Dictionary = spec4.get("target_kind_by_intent", {})
			if by_intent.has(intent):
				kinds = by_intent[intent]
			if not (kinds.has("any") or kinds.has(kind)):
				return _fail(out, "rule", "R_RULE_TARGET_KIND", "actions[%d] verb=%s(intent=%s) 不允许目标 %s（kind=%s，允许 %s）" % [i, verb4, intent, tid4, kind, str(kinds)])
			var max_m := float(spec4.get("max_dist_m", 0.0))
			var tpos: Vector2 = _v2(ent.get("pos", Vector2.ZERO))
			if max_m > 0.0:
				var d_m := planned.distance_to(tpos) / PX_PER_M
				if d_m > max_m + 0.0001:
					return _fail(out, "rule", "R_RULE_TOO_FAR", "actions[%d] verb=%s 距 %s 为 %.2fm > %.2fm" % [i, verb4, tid4, d_m, max_m])
			if verb4 == "move_to":
				planned = tpos

	# ================= 通过 =================
	out["ok"] = true
	out["stage"] = "ok"
	out["reason_code"] = ""
	out["message"] = "pass"
	out["packet"] = {
		"v": want_v,
		"intent": intent,
		"actions": acts,
		"line": String(lf["line"]),
		"mood": mood,
		"ttl_ms": ttl_i,
	}
	return out

## line 超长处理（§2.4）：>max_chars 时在前 max_chars 字内找最后一个句末标点收口；找不到 → 换短句池（轮转，确定性）。
func normalize_line(line: String) -> Dictionary:
	var lcfg: Dictionary = cfg.get("line", {})
	var maxc := int(lcfg.get("max_chars", 30))
	if line.length() <= maxc:
		return {"line": line, "truncated": false, "fallback_pool": false}
	var ends := String(lcfg.get("sentence_end", "。？！?!"))
	var upto := mini(maxc, line.length())
	for i in range(upto - 1, -1, -1):
		if ends.find(line[i]) >= 0:
			return {"line": line.substr(0, i + 1), "truncated": true, "fallback_pool": false}
	var scene := String(lcfg.get("fallback_pool_scene", "idle"))
	var arr: Array = pool_scenes.get(scene, [])
	if arr.is_empty():
		return {"line": line.substr(0, maxc), "truncated": true, "fallback_pool": false}
	var s := String(arr[_pool_rr % arr.size()])
	_pool_rr += 1
	return {"line": s, "truncated": true, "fallback_pool": true}

func _fail(out: Dictionary, stage: String, code: String, msg: String) -> Dictionary:
	out["ok"] = false
	out["stage"] = stage
	out["reason_code"] = code
	out["message"] = msg
	out["packet"] = null
	return out

func _is_int_like(x: Variant) -> bool:
	if typeof(x) == TYPE_INT:
		return true
	if typeof(x) == TYPE_FLOAT:
		var f := float(x)
		return is_finite(f) and f == floor(f)
	return false

func _v2(x: Variant) -> Vector2:
	if typeof(x) == TYPE_VECTOR2:
		return x
	if typeof(x) == TYPE_ARRAY and (x as Array).size() >= 2:
		return Vector2(float(x[0]), float(x[1]))
	if typeof(x) == TYPE_DICTIONARY:
		return Vector2(float(x.get("x", 0.0)), float(x.get("y", 0.0)))
	return Vector2.ZERO