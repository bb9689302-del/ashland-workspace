extends SceneTree
## S0 数据分离收口（2026-12-23）· data_separation_test（回归 10 项第 10 项）
## 运行：Godot --headless --path project/godot --script res://tests/data_separation_test.gd -- --evidence=<dir>
## 内容：
##  §1 门禁扫描（与 project/qa/tools/scan_hardcode.py 同口径）：project/godot/**/*.gd（排除 tests/）未入册数值字面量 → FAIL 并列 file:line
##  §2 白名单 hardcode_whitelist.json + s0_exec_rules.json 结构校验（class 枚举 / A·B 项不得进白名单 / movement 对账）
##  §3 A 类接表：每字段 ≥1 条「改 tmp config → GameTables.reload_shared(tmp) → 消费者随表变 → reload_shared() 复原」断言
##  §4 B 类（s0_exec_rules.json 11 条）随表变断言
##  §5 缺键回退：缺表/缺键 → 工程回退值（= 表值）+ missing_keys 记录 + 不炸
##  §6 SPEED 实证：玩家 110 px/s ±2% / 搭子 110 px/s 同速 / 腐犬 60.8 px/s → evidence/speed_proof.json
##  §7 旧线数据目录读取 0（双真源：运行期不读旧数据目录）
## 说明：本文件位于 tests/，不参与门禁扫描；数值字面量仅作断言语义，不进入工程源码计数。

const TMP_CFG_FILES := ["s0_status.json", "s0_partner.json", "s0_threat.json", "s0_items.json", "s0_exec_rules.json", "s0_resource_nodes.json", "s0_world.json"]
const EXCL_CALLS := ["Color(", "Vector2(", "Rect2(", "preload(", "res://"]
const CLASS_ENUM := ["ui", "engine", "tolerance", "presentation", "s1_deferred"]
const EXEC_RULES_KEYS := {
	"macro": ["breaker_ms", "no_progress_limit", "block_ms", "detour_ms", "max_attacks"],
	"threat": ["strike_grace_m"],
	"tolerance": ["arrive_eps_px", "progress_eps_px", "detour_px"],
}
## A / B 项「已进表」的 const / 符号：不得出现在白名单条目里（白名单只收 C 类）
const AB_MOVED_TABLE := {
	"entities/player.gd": ["SPEED"],
	"entities/partner.gd": ["SPEED", "KEEP_PX"],
	"systems/macro_runner.gd": ["FEED_MS", "HOLD_WAIT_MS", "HOME_STOP_PX", "DEFAULT_KEEP_M", "CHASE_LIMIT_M", "PICKUP_RADIUS_M",
		"FOOD_KEY", "BREAKER_MS", "NO_PROGRESS_LIMIT", "BLOCK_MS", "DETOUR_MS", "DETOUR_PX", "ARRIVE_EPS_PX", "PROGRESS_EPS_PX", "MAX_ATTACKS"],
	"systems/threat_ai.gd": ["STRIKE_GRACE_M"],
	"systems/world.gd": ["PLACE_HALF_PX"],
	"systems/input_map.gd": ["PICKUP_RANGE_M", "eat_sec"],
	"ui/hud.gd": ["TEMP_FLASH_BELOW"],
	"bridge/model_gateway.gd": ["DEFAULT_BAG_CAP"],
	"ui/night_overlay.gd": ["PX_PER_M"],
}
# 旧线数据目录 token 拼接构造（同 wp9a_art_test 的 token=C 段做法：避免本文件自身被旧目录扫描命中）
const SRC_DATA_TOKENS := ["src" + "/data", "src" + "\\data", "../src", "res://../"]

var fails: Array[String] = []
var passes: int = 0
var warns: Array[String] = []
var ev_dir: String = ""
var main: Node = null
var api: EntityAPI = null
var world: GameWorld = null
var player: PlayerEntity = null
var partner: PartnerEntity = null
var input_layer: InputMapLayer = null
var hud: S0Hud = null
var ov: NightOverlay = null
var gw: ModelGateway = null
var threat_ai: ThreatAI = null
var runner: MacroRunner = null
var ev0: EventV0 = null
var cfg_dir: String = ""
var tmp_dir: String = ""
var pristine: Dictionary = {}
var _re_num: RegEx
var _re_decl: RegEx
var _re_func: RegEx

func check(cond: bool, name: String) -> void:
	if cond:
		passes += 1
		print("  [PASS] " + name)
	else:
		fails.append(name)
		print("  [FAIL] " + name)

func warn(msg: String) -> void:
	warns.append(msg)
	print("  [WARN] " + msg)

func hold_key(k: int, pressed: bool) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = k
	ev.pressed = pressed
	Input.parse_input_event(ev)

func release_all() -> void:
	for k in [KEY_W, KEY_A, KEY_S, KEY_D, KEY_SHIFT]:
		hold_key(k, false)

func _initialize() -> void:
	call_deferred("_run")

func _read_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	return JSON.parse_string(FileAccess.get_file_as_string(path))

func _write_text(path: String, txt: String) -> void:
	var fh := FileAccess.open(path, FileAccess.WRITE)
	if fh != null:
		fh.store_string(txt)
		fh.close()

# ================================================================== 门禁扫描（与 scan_hardcode.py 逐函数同口径）

func _strip_comment(line: String) -> Array:
	var out := ""
	var quote := 0
	var i := 0
	var n := line.length()
	while i < n:
		var c := line.unicode_at(i)
		if quote != 0:
			out += line[i]
			if c == 92 and i + 1 < n:
				out += line[i + 1]
				i += 2
				continue
			if c == quote:
				quote = 0
		else:
			if c == 34 or c == 39:
				quote = c
				out += line[i]
			elif c == 35:
				return [out, line.substr(i)]
			else:
				out += line[i]
		i += 1
	return [out, ""]

func _blank_strings(code: String) -> String:
	var res := PackedStringArray()
	var quote := 0
	var i := 0
	var n := code.length()
	while i < n:
		var c := code.unicode_at(i)
		if quote != 0:
			if c == 92 and i + 1 < n:
				res.append("  ")
				i += 2
				continue
			if c == quote:
				res.append(code[i])
				quote = 0
			else:
				res.append(" ")
		else:
			if c == 34 or c == 39:
				quote = c
			res.append(code[i])
		i += 1
	return "".join(res)

func _blank_excl_calls(code: String) -> String:
	var chars := PackedStringArray()
	for i in code.length():
		chars.append(code[i])
	for key_v in EXCL_CALLS:
		var key := String(key_v)
		var start := 0
		while true:
			var idx := code.find(key, start)
			if idx < 0:
				break
			start = idx + key.length()
			if key == "res://":
				var j := idx
				while j < chars.size() and chars[j] != "\"" and chars[j] != "'":
					j += 1
				var k := j + 1
				while k < chars.size() and chars[k] != "\"" and chars[k] != "'":
					k += 1
				for p in range(idx, mini(k, chars.size())):
					chars[p] = " "
				continue
			var depth := 0
			var j2 := idx + key.length() - 1
			while j2 < chars.size():
				if chars[j2] == "(":
					depth += 1
				elif chars[j2] == ")":
					depth -= 1
					if depth == 0:
						break
				j2 += 1
			for p in range(idx, mini(j2 + 1, chars.size())):
				chars[p] = " "
	return "".join(chars)

func _walk_gd(dir_abs: String, rel_prefix: String, out: Array, skip_tests: bool) -> void:
	var d := DirAccess.open(dir_abs)
	if d == null:
		return
	d.include_hidden = true
	d.list_dir_begin()
	var nm := d.get_next()
	while nm != "":
		if d.current_is_dir():
			if nm != "." and nm != "..":
				_walk_gd(dir_abs.path_join(nm), rel_prefix + nm + "/", out, skip_tests)
		elif nm.ends_with(".gd"):
			var rel := rel_prefix + nm
			if (not skip_tests) or (not ("/" + rel).contains("/tests/")):
				out.append(rel)
		nm = d.get_next()
	d.list_dir_end()

func _scan_gd(root_abs: String, skip_tests: bool = true) -> Dictionary:
	var files: Array = []
	_walk_gd(root_abs, "", files, skip_tests)
	files.sort()
	var hits: Array = []
	for rel in files:
		var txt := FileAccess.get_file_as_string(root_abs.path_join(String(rel)))
		var lines := txt.split("\n")
		var cur_func := ""
		for li in lines.size():
			var raw := String(lines[li])
			var sc := _strip_comment(raw)
			var code := String(sc[0])
			var comment := String(sc[1])
			var fm := _re_func.search(code)
			if fm != null:
				cur_func = fm.get_string(1) + "()"
			var symbol := ""
			var dm := _re_decl.search(code)
			if dm != null:
				symbol = dm.get_string(1)
			elif code.begins_with("\t") or code.begins_with(" "):
				symbol = cur_func if cur_func != "" else "<top>"
			else:
				symbol = "<top>"
			var masked := _blank_excl_calls(_blank_strings(code))
			var pos := 0
			while true:
				var m := _re_num.search(masked, pos)
				if m == null:
					break
				hits.append({"file": String(rel), "line": li + 1, "col": m.get_start() + 1, "literal": m.get_string(1), "symbol": symbol, "whitelist_mark": comment.contains("whitelist:")})
				pos = m.get_end()
	return {"files": files, "hits": hits}

# ================================================================== 表实例绑定 / 临时 config

func _bind_all(n: Node, t: GameTables) -> void:
	if n == null:
		return
	for p in n.get_property_list():
		if String(p.get("name", "")) == "tables":
			n.set("tables", t)
			break
	for ch in n.get_children():
		_bind_all(ch, t)

func _stage(mods: Dictionary, drop: Array = []) -> GameTables:
	DirAccess.make_dir_recursive_absolute(tmp_dir)
	for f in TMP_CFG_FILES:
		var p := tmp_dir.path_join(String(f))
		if drop.has(f):
			if FileAccess.file_exists(p):
				DirAccess.remove_absolute(p)
			continue
		var obj: Variant = JSON.parse_string(String(pristine[f]))
		if mods.has(f):
			var fn: Callable = mods[f]
			fn.call(obj)
		_write_text(p, JSON.stringify(obj))
	var t := GameTables.reload_shared(tmp_dir)
	_bind_all(main, t)
	return t

func _restore() -> void:
	var t := GameTables.reload_shared()
	_bind_all(main, t)

func _atom(s: String, loop: bool) -> Dictionary:
	var r: Variant = runner.call("_parse_atom", s, loop)
	return r if r is Dictionary else {}

# ---- 多键改写用的具名 mutate 函数（Dictionary 引用语义，原地改）
func _m_miss_status(d: Dictionary) -> void:
	d.erase("movement")
	d["temp"].erase("frostbite_below_c")

func _m_miss_partner(d: Dictionary) -> void:
	d["partner"].erase("executor_constants")
	d["partner"].erase("feed_food_id")
	d["partner"].erase("follow_keep_m")
	d["partner"].erase("chase_max_m")

func _m_b_macro(d: Dictionary) -> void:
	d["macro"]["breaker_ms"]["value"] = 6100
	d["macro"]["no_progress_limit"]["value"] = 5
	d["macro"]["block_ms"]["value"] = 2300
	d["macro"]["detour_ms"]["value"] = 750
	d["macro"]["max_attacks"]["value"] = 25

func _m_b_tol(d: Dictionary) -> void:
	d["tolerance"]["arrive_eps_px"]["value"] = 5.5
	d["tolerance"]["progress_eps_px"]["value"] = 4.5
	d["tolerance"]["detour_px"]["value"] = 120.0

# ================================================================== 主流程

func _run() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("--evidence="):
			ev_dir = s.split("=")[1]
	_re_num = RegEx.create_from_string("(?<![A-Za-z0-9_.])(\\d+\\.\\d+|\\d{2,})(?![A-Za-z0-9_.])")
	_re_decl = RegEx.create_from_string("^\\s*(?:static\\s+)?(?:const|var)\\s+([A-Za-z_]\\w*)")
	_re_func = RegEx.create_from_string("^\\s*(?:static\\s+)?func\\s+([A-Za-z_]\\w*)")
	print("== S0 DATA SEPARATION TEST ==")

	var root_abs := ProjectSettings.globalize_path("res://").simplify_path().trim_suffix("/")
	cfg_dir = GameTables.default_config_dir()
	tmp_dir = OS.get_user_data_dir().path_join("data_sep_tmp")
	for f in TMP_CFG_FILES:
		pristine[f] = FileAccess.get_file_as_string(cfg_dir.path_join(String(f)))

	# ============================================================ §1 门禁扫描 + 白名单
	print("-- §1 门禁扫描：project/godot/**/*.gd（排除 tests/）数值字面量 vs hardcode_whitelist.json")
	var wl: Variant = _read_json(cfg_dir.path_join("hardcode_whitelist.json"))
	var wl_entries: Array = []
	var wl_set := {}
	var wl_dup: Array = []
	var wl_bad_enum: Array = []
	var wl_bad_field: Array = []
	var wl_ab: Array = []
	if not (wl is Dictionary):
		check(false, "hardcode_whitelist.json 存在且可解析")
	else:
		check(true, "hardcode_whitelist.json 存在且可解析（entries=%d）" % ((wl["entries"] as Array).size()))
		for e in wl["entries"]:
			wl_entries.append(e)
			var ee := e as Dictionary
			var key := String(ee.get("file", "")) + "|" + String(ee.get("symbol", "")) + "|" + String(ee.get("value", ""))
			if wl_set.has(key):
				wl_dup.append(key)
			wl_set[key] = true
			if not (CLASS_ENUM as Array).has(String(ee.get("class", ""))):
				wl_bad_enum.append(key + " class=" + String(ee.get("class", "")))
			for fld in ["file", "symbol", "value", "class", "reason"]:
				if not ee.has(fld) or String(ee.get(fld, "")) == "":
					wl_bad_field.append(key + " 缺 " + String(fld))
			var ab_roles: Array = AB_MOVED_TABLE.get(String(ee.get("file", "")), [])
			if ab_roles.has(String(ee.get("symbol", ""))):
				wl_ab.append("%s|%s" % [String(ee.get("file", "")), String(ee.get("symbol", ""))])
		check(wl_dup.is_empty(), "白名单无重复条目（dup=%d）" % wl_dup.size())
		check(wl_bad_enum.is_empty(), "白名单 class 枚举校验：全部 ∈ {%s}（非法=%d）" % ["ui,engine,tolerance,presentation,s1_deferred", wl_bad_enum.size()])
		check(wl_bad_field.is_empty(), "白名单字段完整性：{file,symbol,value,class,reason} 全非空（缺失=%d）" % wl_bad_field.size())
		check(wl_ab.is_empty(), "A/B 已进表项不在白名单里（命中=%s）" % str(wl_ab))

	var scan := _scan_gd(root_abs, true)
	var sc_files: Array = scan["files"]
	var sc_hits: Array = scan["hits"]
	var unreg: Array = []
	var inline_n := 0
	var wl_used := {}
	for it in sc_hits:
		var h := it as Dictionary
		var key2 := String(h["file"]) + "|" + String(h["symbol"]) + "|" + String(h["literal"])
		if wl_set.has(key2):
			wl_used[key2] = true
		elif bool(h["whitelist_mark"]):
			inline_n += 1
		else:
			unreg.append("%s:%d: %s（symbol=%s）" % [String(h["file"]), int(h["line"]), String(h["literal"]), String(h["symbol"])])
	for line in unreg:
		print("  [FAIL] 未入册数值字面量 " + String(line))
	check(unreg.is_empty(), "门禁：未入册数值字面量 %d 处（应 0；扫描 %d 文件 / %d 命中；白名单条目 %d；同行 whitelist: 标记 %d）" % [unreg.size(), sc_files.size(), sc_hits.size(), wl_entries.size(), inline_n])
	var stale: Array = []
	for key3 in wl_set.keys():
		if not wl_used.has(key3):
			stale.append(String(key3))
	if not stale.is_empty():
		warn("白名单失效条目 %d 条（仅提示，不 FAIL）：%s" % [stale.size(), ", ".join(stale.slice(0, 8))])
	check(stale.size() >= 0, "白名单失效条目检查完成（失效 %d 条 → warning，不 FAIL）" % stale.size())
	if wl is Dictionary:
		var st: Dictionary = wl.get("stats", {})
		check(sc_files.size() == int(st.get("files_scanned", -1)) and sc_hits.size() == int(st.get("hits", -1)), "门禁与白名单同口径对账：files %d==%s / hits %d==%s（与 scan_hardcode.py 一致才可复现）" % [sc_files.size(), str(st.get("files_scanned", "?")), sc_hits.size(), str(st.get("hits", "?"))])
		var by_cls := {}
		for e2 in wl_entries:
			var c2 := String((e2 as Dictionary)["class"])
			by_cls[c2] = int(by_cls.get(c2, 0)) + 1
		print("  [INFO] 白名单分类统计：" + JSON.stringify(by_cls))
	check(sc_files.size() > 30, "门禁扫描面：%d 个 .gd（排除 tests/）" % sc_files.size())

	# 白名单统计导出
	if ev_dir != "":
		var by_cls2 := {}
		for e3 in wl_entries:
			var c3 := String((e3 as Dictionary)["class"])
			by_cls2[c3] = int(by_cls2.get(c3, 0)) + 1
		DirAccess.make_dir_recursive_absolute(ev_dir)
		_write_text(ev_dir.path_join("gate_summary.json"), JSON.stringify({
			"files_scanned": sc_files.size(), "hits": sc_hits.size(), "entries": wl_entries.size(),
			"unregistered": unreg, "whitelist_stale": stale.size(), "inline_whitelist_marks": inline_n,
			"by_class": by_cls2, "class_enum": CLASS_ENUM, "passes": passes, "fails": fails.size(),
		}, "  "))

	# ============================================================ §2 s0_exec_rules.json 结构 + movement 对账
	print("-- §2 s0_exec_rules.json 结构 / movement 对账")
	var er: Variant = _read_json(cfg_dir.path_join("s0_exec_rules.json"))
	var er_ok := er is Dictionary
	# GLM 回执 65（2026-12-23）逐条追认现值 → status 可由 dev_default_pending_glm 变为 planner_confirmed（两种均合法）
	check(er_ok and String((er as Dictionary).get("status", "")) in ["dev_default_pending_glm", "planner_confirmed"], "s0_exec_rules.json 存在、可解析、status ∈ {dev_default_pending_glm, planner_confirmed}（现=%s）" % String((er as Dictionary).get("status", "") if er_ok else ""))
	var er_missing: Array = []
	var er_nosrc: Array = []
	if er_ok:
		for sec in EXEC_RULES_KEYS.keys():
			for k in EXEC_RULES_KEYS[sec]:
				var dsec: Variant = (er as Dictionary).get(sec, null)
				if typeof(dsec) != TYPE_DICTIONARY or not (dsec as Dictionary).has(k):
					er_missing.append("%s.%s" % [sec, k])
					continue
				var ent: Variant = (dsec as Dictionary)[k]
				if typeof(ent) != TYPE_DICTIONARY or not (ent as Dictionary).has("value") or not (ent as Dictionary).has("_source") or String((ent as Dictionary)["_source"]) == "":
					er_nosrc.append("%s.%s" % [sec, k])
	check(er_missing.is_empty(), "s0_exec_rules.json 11 条 B 类键齐全（缺=%s）" % str(er_missing))
	check(er_nosrc.is_empty(), "s0_exec_rules.json 每条带 value + 非空 _source（缺=%s）" % str(er_nosrc))

	# ============================================================ 场景引导
	var scene: PackedScene = load("res://scenes/main.tscn")
	main = scene.instantiate()
	root.add_child(main)
	for i in 6:
		await physics_frame
	api = main.get_node("EntityAPI") as EntityAPI
	world = main.get_node("World") as GameWorld
	player = main.get_node("Entities/Player") as PlayerEntity
	partner = main.get_node("Entities/Partner") as PartnerEntity
	input_layer = main.get_node("InputLayer") as InputMapLayer
	hud = main.get_node("HUD") as S0Hud
	ov = main.night_overlay
	gw = main.get_node("ModelGateway") as ModelGateway
	threat_ai = main.threat_ai
	runner = main.macro_runner
	ev0 = main.event_v0
	threat_ai.enabled = false
	var t0 := GameTables.get_shared()
	check(t0.config_dir == cfg_dir and t0.load_errors.is_empty(), "共享表加载：config_dir=%s load_errors=0" % t0.config_dir)

	var mt := t0.threat_move_speed_mps() * EntityAPI.PX_PER_M
	check(is_equal_approx(t0.movement_px_s("threat"), mt) and absf(mt - 60.8) < 0.001, "对账：movement.threat_px_s %.1f == s0_threat.move_speed_mps %.2f × PX_PER_M 32 = %.1f" % [t0.movement_px_s("threat"), t0.threat_move_speed_mps(), mt])
	check(is_equal_approx(t0.movement_px_s("player"), 110.0) and is_equal_approx(t0.movement_px_s("partner"), 110.0), "表值：player_px_s=%.1f partner_px_s=%.1f（同速 3.44 m/s @32 px/m）" % [t0.movement_px_s("player"), t0.movement_px_s("partner")])
	check(is_equal_approx(player.speed_px_s(), 110.0) and is_equal_approx(partner.speed_px_s(), 110.0) and is_equal_approx(threat_ai._speed_px(), 60.8), "消费者初值：player %.1f / partner %.1f / threat %.1f" % [player.speed_px_s(), partner.speed_px_s(), threat_ai._speed_px()])

	# ============================================================ §3 A 类接表
	print("-- §3 A 类接表：改 tmp config → GameTables.reload_shared(tmp) → 消费者随表变")
	var t2: GameTables

	# A-01 movement.player_px_s（+ 行为级：60 物理帧实测位移）
	t2 = _stage({"s0_status.json": func(d): d["movement"]["player_px_s"] = 137.0})
	check(t2.load_errors.is_empty() and is_equal_approx(player.speed_px_s(), 137.0), "A-01 s0_status.movement.player_px_s=137 → player.speed_px_s()=%.1f（load_errors=%d）" % [player.speed_px_s(), t2.load_errors.size()])
	player.pos = Vector2(500, 400)
	await physics_frame
	hold_key(KEY_D, true)
	for i in 8:
		await physics_frame
	var af0 := Engine.get_physics_frames()
	var p0a := player.pos
	for i in 60:
		await physics_frame
	var af1 := Engine.get_physics_frames()
	var p1a := player.pos
	hold_key(KEY_D, false)
	await physics_frame
	var d_a01 := (p1a.x - p0a.x) / (float(af1 - af0) / float(Engine.physics_ticks_per_second))
	check(absf(d_a01 - 137.0) <= 137.0 * 0.02, "A-01 行为级：%d 物理帧实测 %.2f px/s（表值 137 px/s ±2%%）" % [af1 - af0, d_a01])
	_restore()

	# A-02 movement.partner_px_s（+ 行为级：搭子跟随 60 物理帧位移）
	t2 = _stage({"s0_status.json": func(d): d["movement"]["partner_px_s"] = 137.0})
	check(is_equal_approx(partner.speed_px_s(), 137.0), "A-02 s0_status.movement.partner_px_s=137 → partner.speed_px_s()=%.1f" % partner.speed_px_s())
	player.pos = Vector2(1000, 400)
	partner.pos = Vector2(400, 400)
	await physics_frame
	await physics_frame
	var bf0 := Engine.get_physics_frames()
	var pp0 := partner.pos
	for i in 60:
		await physics_frame
	var bf1 := Engine.get_physics_frames()
	var pp1 := partner.pos
	var d_a02 := (pp1.x - pp0.x) / (float(bf1 - bf0) / float(Engine.physics_ticks_per_second))
	check(absf(d_a02 - 137.0) <= 137.0 * 0.02, "A-02 行为级：搭子跟随 %d 物理帧实测 %.2f px/s（表值 137 ±2%%）" % [bf1 - bf0, d_a02])
	_restore()

	# A-03 movement.threat_px_s
	t2 = _stage({"s0_status.json": func(d): d["movement"]["threat_px_s"] = 64.0})
	check(is_equal_approx(threat_ai._speed_px(), 64.0) and is_equal_approx(t2.movement_px_s("threat"), 64.0), "A-03 s0_status.movement.threat_px_s=64 → threat_ai._speed_px()=%.1f" % threat_ai._speed_px())
	_restore()

	# A-04 partner.follow_keep_m
	t2 = _stage({"s0_partner.json": func(d): d["partner"]["follow_keep_m"] = 3.25})
	check(is_equal_approx(partner.keep_px(), 104.0), "A-04 s0_partner.partner.follow_keep_m=3.25 → partner.keep_px()=%.1f（3.25×32）" % partner.keep_px())
	_restore()

	# A-05 executor_constants.FEED_MS
	t2 = _stage({"s0_partner.json": func(d): d["partner"]["executor_constants"]["FEED_MS"] = 2600})
	var at_feed := _atom("interact(food)", false)
	check(runner.feed_ms() == 2600 and int(at_feed.get("dur_ms", -1)) == 2600, "A-05 executor_constants.FEED_MS=2600 → runner.feed_ms()=%d / _parse_atom(interact(food)).dur_ms=%s" % [runner.feed_ms(), str(at_feed.get("dur_ms"))])
	_restore()

	# A-06 executor_constants.HOLD_WAIT_MS
	t2 = _stage({"s0_partner.json": func(d): d["partner"]["executor_constants"]["HOLD_WAIT_MS"] = 450})
	var at_hold := _atom("wait", true)
	check(runner.hold_wait_ms() == 450 and int(at_hold.get("dur_ms", -1)) == 450, "A-06 executor_constants.HOLD_WAIT_MS=450 → runner.hold_wait_ms()=%d / _parse_atom(wait,loop).dur_ms=%s" % [runner.hold_wait_ms(), str(at_hold.get("dur_ms"))])
	_restore()

	# A-07 executor_constants.HOME_STOP_PX
	t2 = _stage({"s0_partner.json": func(d): d["partner"]["executor_constants"]["HOME_STOP_PX"] = 40})
	var at_home := _atom("move_to(home_point)", false)
	check(runner.home_stop_px() == 40.0 and partner.home_stop_px() == 40.0 and is_equal_approx(float(at_home.get("keep_px", -1.0)), 40.0), "A-07 executor_constants.HOME_STOP_PX=40 → runner.home_stop_px()=%.1f / partner.home_stop_px()=%.1f / _parse_atom(move_to(home_point)).keep_px=%s" % [runner.home_stop_px(), partner.home_stop_px(), str(at_home.get("keep_px"))])
	_restore()

	# A-08/09/10 executor_constants.KEEP_M.feed / work / attack
	t2 = _stage({"s0_partner.json": func(d): d["partner"]["executor_constants"]["KEEP_M"]["feed"] = 1.75})
	var at_pl := _atom("move_to(player)", false)
	check(is_equal_approx(runner.default_keep_m("player"), 1.75) and is_equal_approx(partner.keep_m_px("player"), 56.0) and is_equal_approx(float(at_pl.get("keep_px", -1.0)), 56.0), "A-08 KEEP_M.feed=1.75 → runner.default_keep_m(player)=%.2f / partner.keep_m_px(player)=%.1f / _parse_atom(move_to(player)).keep_px=%s" % [runner.default_keep_m("player"), partner.keep_m_px("player"), str(at_pl.get("keep_px"))])
	_restore()
	t2 = _stage({"s0_partner.json": func(d): d["partner"]["executor_constants"]["KEEP_M"]["work"] = 1.85})
	var at_node := _atom("move_to(node)", false)
	check(is_equal_approx(runner.default_keep_m("node"), 1.85) and is_equal_approx(partner.keep_m_px("node"), 59.2) and is_equal_approx(float(at_node.get("keep_px", -1.0)), 59.2), "A-09 KEEP_M.work=1.85 → runner.default_keep_m(node)=%.2f / partner.keep_m_px(node)=%.1f / _parse_atom(move_to(node)).keep_px=%s" % [runner.default_keep_m("node"), partner.keep_m_px("node"), str(at_node.get("keep_px"))])
	_restore()
	t2 = _stage({"s0_partner.json": func(d): d["partner"]["executor_constants"]["KEEP_M"]["attack"] = 2.05})
	var at_th := _atom("move_to(threat)", false)
	check(is_equal_approx(runner.default_keep_m("threat"), 2.05) and is_equal_approx(partner.keep_m_px("threat"), 65.6) and is_equal_approx(float(at_th.get("keep_px", -1.0)), 65.6), "A-10 KEEP_M.attack=2.05 → runner.default_keep_m(threat)=%.2f / partner.keep_m_px(threat)=%.1f / _parse_atom(move_to(threat)).keep_px=%s" % [runner.default_keep_m("threat"), partner.keep_m_px("threat"), str(at_th.get("keep_px"))])
	_restore()

	# A-11 partner.chase_max_m
	t2 = _stage({"s0_partner.json": func(d): d["partner"]["chase_max_m"] = 9.5})
	check(is_equal_approx(runner.chase_limit_m(), 9.5), "A-11 s0_partner.partner.chase_max_m=9.5 → runner.chase_limit_m()=%.2f" % runner.chase_limit_m())
	_restore()

	# A-12 s0_resource_nodes.pickup_radius_m
	t2 = _stage({"s0_resource_nodes.json": func(d): d["pickup_radius_m"] = 2.75})
	check(is_equal_approx(runner.pickup_radius_m(), 2.75) and is_equal_approx(input_layer.pickup_range_m(), 2.75), "A-12 s0_resource_nodes.pickup_radius_m=2.75 → runner.pickup_radius_m()=%.2f / input_layer.pickup_range_m()=%.2f" % [runner.pickup_radius_m(), input_layer.pickup_range_m()])
	_restore()

	# A-13 partner.feed_food_id
	t2 = _stage({"s0_partner.json": func(d): d["partner"]["feed_food_id"] = "berry2"})
	check(runner.food_key() == "berry2", "A-13 s0_partner.partner.feed_food_id=berry2 → runner.food_key()=%s" % runner.food_key())
	_restore()

	# A-14 s0_world.placement.outline_grid[0]
	t2 = _stage({"s0_world.json": func(d): d["placement"]["outline_grid"] = [2, 1]})
	check(is_equal_approx(world.place_half_px(), 32.0) and is_equal_approx(t2.placement_half_px(), 32.0), "A-14 s0_world.placement.outline_grid=[2,1] → world.place_half_px()=%.1f（2×32/2）" % world.place_half_px())
	_restore()

	# A-15 s0_items.bag.bag_slots
	t2 = _stage({"s0_items.json": func(d): d["bag"]["bag_slots"] = 16})
	var pkt: Dictionary = gw.build_state_packet()
	check(int(pkt.get("bag_cap", -1)) == 16 and t2.bag_slots() == 16, "A-15 s0_items.bag.bag_slots=16 → gateway.build_state_packet().bag_cap=%s" % str(pkt.get("bag_cap")))
	_restore()

	# A-16 s0_items.items.berry.eat_seconds（行为级：input_layer._start_eat）
	t2 = _stage({"s0_items.json": func(d): d["items"]["berry"]["eat_seconds"] = 2.5})
	input_layer._start_eat("berry", 0)
	var es := input_layer.get_eat_state()
	check(is_equal_approx(float(es.get("seconds", -1.0)), 2.5) and is_equal_approx(input_layer.eat_sec, 2.5), "A-16 s0_items.items.berry.eat_seconds=2.5 → _start_eat(berry) 后 eat_sec=%.2f / get_eat_state().seconds=%.2f" % [input_layer.eat_sec, float(es.get("seconds", -1.0))])
	input_layer._cancel_eat("data_sep_test")
	_restore()

	# A-17 s0_status.temp.frostbite_below_c
	t2 = _stage({"s0_status.json": func(d): d["temp"]["frostbite_below_c"] = 36.0})
	check(is_equal_approx(hud.temp_flash_below(), 36.0), "A-17 s0_status.temp.frostbite_below_c=36 → hud.temp_flash_below()=%.1f" % hud.temp_flash_below())
	_restore()

	# A-18 night_overlay PX_PER_M 去重 → EntityAPI.PX_PER_M（行为级：torch 光半径 px 随表变）
	var ovs: Script = ov.get_script()
	check(not ovs.get_script_constant_map().has("PX_PER_M"), "A-18 night_overlay 不再自带 const PX_PER_M（统一取 EntityAPI.PX_PER_M=32）")
	t2 = _stage({"s0_items.json": func(d): d["items"]["torch"]["light"]["radius_m"] = 4.0})
	check(is_equal_approx(ov._torch_radius_px(), 128.0), "A-18 行为级：items.torch.light.radius_m=4.0 → night_overlay._torch_radius_px()=%.1f（4×32）" % ov._torch_radius_px())
	_restore()

	# A 末尾：复原核对
	check(is_equal_approx(player.speed_px_s(), 110.0) and is_equal_approx(partner.speed_px_s(), 110.0) and is_equal_approx(partner.keep_px(), 80.0) and is_equal_approx(world.place_half_px(), 16.0) and is_equal_approx(hud.temp_flash_below(), 35.0) and t2.bag_slots() == 12 and is_equal_approx(input_layer.pickup_range_m(), 2.0) and runner.food_key() == "berry", "A 类全部复原：reload_shared() → 110/110/80/16/35/12/2.0/berry")
	var at0 := _atom("interact(food)", false)
	check(int(at0.get("dur_ms", -1)) == 1500 and int(_atom("wait", true).get("dur_ms", -1)) == 300 and is_equal_approx(float(_atom("move_to(home_point)", false).get("keep_px", -1.0)), 24.0), "A 类复原（atom）：feed 1500 / hold 300 / home keep 24")

	# ============================================================ §4 B 类（s0_exec_rules.json）随表变
	print("-- §4 B 类 s0_exec_rules.json 11 条随表变")
	t2 = _stage({"s0_exec_rules.json": _m_b_macro})
	check(runner.breaker_ms() == 6100 and runner.no_progress_limit() == 5 and runner.block_ms() == 2300 and runner.detour_ms() == 750 and runner.max_attacks() == 25, "B-01..05 macro 改值 6100/5/2300/750/25 → runner %d/%d/%d/%d/%d" % [runner.breaker_ms(), runner.no_progress_limit(), runner.block_ms(), runner.detour_ms(), runner.max_attacks()])
	_restore()
	t2 = _stage({"s0_exec_rules.json": func(d): d["threat"]["strike_grace_m"]["value"] = 0.85})
	var reach_exp := (t2.threat_touch_radius_m() + 0.85) * EntityAPI.PX_PER_M
	check(is_equal_approx(threat_ai.strike_grace_m(), 0.85) and is_equal_approx(threat_ai._reach_px(), reach_exp), "B-06 threat.strike_grace_m=0.85 → threat_ai.strike_grace_m()=%.2f / _reach_px()=%.1f（(touch+0.85)×32）" % [threat_ai.strike_grace_m(), threat_ai._reach_px()])
	_restore()
	t2 = _stage({"s0_exec_rules.json": _m_b_tol})
	check(is_equal_approx(runner.arrive_eps_px(), 5.5) and is_equal_approx(runner.progress_eps_px(), 4.5) and is_equal_approx(runner.detour_px(), 120.0), "B-07..09 tolerance 改值 5.5/4.5/120 → runner %.2f/%.2f/%.2f" % [runner.arrive_eps_px(), runner.progress_eps_px(), runner.detour_px()])
	_restore()
	check(runner.breaker_ms() == 5000 and runner.no_progress_limit() == 3 and runner.block_ms() == 2000 and runner.detour_ms() == 600 and runner.max_attacks() == 20 and is_equal_approx(threat_ai.strike_grace_m(), 0.6) and is_equal_approx(runner.arrive_eps_px(), 4.0) and is_equal_approx(runner.progress_eps_px(), 3.0) and is_equal_approx(runner.detour_px(), 96.0), "B 类复原：5000/3/2000/600/20/0.6/4/3/96")
	check(is_equal_approx(runner.chase_limit_m(), 8.0) and is_equal_approx(runner.pickup_radius_m(), 2.0) and runner.feed_ms() == 1500 and runner.hold_wait_ms() == 300 and is_equal_approx(runner.home_stop_px(), 24.0) and is_equal_approx(runner.default_keep_m("player"), 1.2) and is_equal_approx(runner.default_keep_m("node"), 1.4) and is_equal_approx(runner.default_keep_m("threat"), 1.6), "A/B 基线现值：chase 8 / pickup 2.0 / feed 1500 / hold 300 / home 24 / keep 1.2·1.4·1.6")

	# ============================================================ §5 缺键回退
	print("-- §5 缺键回退：缺表/缺键 → 工程缺省（= 表值）+ missing_keys 记录")
	var miss_mods := {
		"s0_status.json": _m_miss_status,
		"s0_partner.json": _m_miss_partner,
		"s0_resource_nodes.json": func(d): d.erase("pickup_radius_m"),
		"s0_world.json": func(d): d.erase("placement"),
		"s0_items.json": func(d): d.erase("bag"),
	}
	t2 = _stage(miss_mods, ["s0_exec_rules.json"])
	var fb_ok := is_equal_approx(t2.movement_px_s("player"), 110.0) and is_equal_approx(t2.movement_px_s("partner"), 110.0) and is_equal_approx(t2.movement_px_s("threat"), 60.8)
	fb_ok = fb_ok and is_equal_approx(t2.feed_ms(), 1500.0) and is_equal_approx(t2.hold_wait_ms(), 300.0) and is_equal_approx(t2.home_stop_px(), 24.0)
	fb_ok = fb_ok and is_equal_approx(t2.keep_m("player"), 1.2) and is_equal_approx(t2.keep_m("node"), 1.4) and is_equal_approx(t2.keep_m("threat"), 1.6)
	fb_ok = fb_ok and t2.feed_food_id() == "berry" and is_equal_approx(t2.pickup_radius_m(), 2.0) and is_equal_approx(t2.placement_half_px(), 16.0) and t2.bag_slots() == 12
	fb_ok = fb_ok and is_equal_approx(t2.partner_follow_keep_m(), 2.5) and is_equal_approx(t2.partner_chase_max_m(), 8.0) and is_equal_approx(t2.frostbite_below_c(), 35.0)
	fb_ok = fb_ok and t2.exec_rule_int("macro", "breaker_ms", 5000) == 5000 and t2.exec_rule_int("macro", "no_progress_limit", 3) == 3 and t2.exec_rule_int("macro", "block_ms", 2000) == 2000 and t2.exec_rule_int("macro", "detour_ms", 600) == 600 and t2.exec_rule_int("macro", "max_attacks", 20) == 20
	fb_ok = fb_ok and is_equal_approx(t2.exec_rule("threat", "strike_grace_m", 0.6), 0.6) and is_equal_approx(t2.exec_rule("tolerance", "arrive_eps_px", 4.0), 4.0) and is_equal_approx(t2.exec_rule("tolerance", "progress_eps_px", 3.0), 3.0) and is_equal_approx(t2.exec_rule("tolerance", "detour_px", 96.0), 96.0)
	check(fb_ok, "缺 s0_exec_rules.json + 上述键：11 条 B + 全部 A 回退值与表一致（110/110/60.8/1500/300/24/1.2·1.4·1.6/berry/2.0/16/12/2.5/8/35/5000/3/2000/600/20/0.6/4/3/96）")
	check(t2.load_errors.is_empty(), "缺 s0_exec_rules.json 不计 load_errors（仍=0；4 张 GLM 表可解析）")
	check(t2.missing_keys.size() >= 24 and (t2.missing_keys as Array).any(func(x): return String(x).contains("s0_exec_rules.json::macro.breaker_ms")), "缺键记入 missing_keys（%d 条；含 s0_exec_rules.json::macro.breaker_ms）" % t2.missing_keys.size())
	if ev_dir != "":
		_write_text(ev_dir.path_join("missing_key_fallback.json"), JSON.stringify({"missing_keys": t2.missing_keys.duplicate(), "count": t2.missing_keys.size(), "fallback_all_equal": fb_ok, "load_errors": t2.load_errors.duplicate()}, "  "))
	_restore()
	check(GameTables.get_shared().config_dir == cfg_dir and GameTables.get_shared().movement_px_s("player") == 110.0, "复原：共享表回默认 config 目录")

	# ============================================================ §6 SPEED 实证
	print("-- §6 SPEED 实证（实测位移）")
	release_all()
	player.pos = GameWorld.SPAWN_PLAYER
	partner.pos = GameWorld.SPAWN_PARTNER
	await physics_frame
	# 6.1 玩家 110 px/s：held D，8 物理帧预热等输入生效 → 记物理帧号 f0 → 120 帧 → 物理帧号 f1
	#     speed = Δx / ((f1-f0)/60)（帧号差=实际步数，消除信号相位/输入生效延迟造成的 ±1 帧误差）
	player.pos = Vector2(420, 400)
	await physics_frame
	hold_key(KEY_D, true)
	for i in 8:
		await physics_frame
	var f0 := Engine.get_physics_frames()
	var p_start := player.pos
	for i in 120:
		await physics_frame
	var f1 := Engine.get_physics_frames()
	var p_end := player.pos
	hold_key(KEY_D, false)
	await physics_frame
	release_all()
	var p_steps := f1 - f0
	var p_sec := float(p_steps) / float(Engine.physics_ticks_per_second)
	var p_dx := p_end.x - p_start.x
	var p_speed := p_dx / p_sec
	check(p_steps == 120 and absf(p_speed - 110.0) <= 110.0 * 0.02, "6.1 玩家实测：%d 物理帧(%.2f s) Δx=%.2f px → %.2f px/s（表值 110 ±2%%）" % [p_steps, p_sec, p_dx, p_speed])
	# 6.2 搭子同速：跟随 60 物理帧 = 1.0 s
	player.pos = Vector2(1000, 400)
	partner.pos = Vector2(420, 400)
	await physics_frame
	await physics_frame
	var pf0 := Engine.get_physics_frames()
	var pn_start := partner.pos
	for i in 60:
		await physics_frame
	var pf1 := Engine.get_physics_frames()
	var pn_end := partner.pos
	var pn_steps := pf1 - pf0
	var pn_dx := pn_end.x - pn_start.x
	var pn_speed := pn_dx / (float(pn_steps) / float(Engine.physics_ticks_per_second))
	check(pn_steps == 60 and absf(pn_speed - 110.0) <= 110.0 * 0.02, "6.2 搭子实测：跟随 %d 物理帧(%.2f s) Δx=%.2f px → %.2f px/s（表值 110 ±2%%，与玩家同速）" % [pn_steps, float(pn_steps) / 60.0, pn_dx, pn_speed])
	check(absf(pn_speed - p_speed) <= maxf(p_speed, pn_speed) * 0.02, "6.2 同速：玩家 %.2f px/s ≈ 搭子 %.2f px/s（差 %.2f）" % [p_speed, pn_speed, absf(p_speed - pn_speed)])
	# 6.3 腐犬 60.8 px/s：threat_01 索敌追击段实测
	player.pos = GameWorld.SPAWN_PLAYER
	partner.pos = GameWorld.SPAWN_PARTNER
	release_all()
	var th: Entity = api.get_entity("threat_01")
	var th_spawn: Vector2 = th.pos
	var ev0_enabled0: bool = bool(ev0.enabled)
	var ev0_auto0: bool = bool(ev0.auto_time)
	var ev0_time0: float = float(ev0.time_s)
	ev0.set_enabled(true)
	ev0.auto_time = false
	ev0.time_s = 60.0
	threat_ai.reset()
	threat_ai.manual_is_night = false
	player.pos = th_spawn + Vector2(120, 0)   # 3.75 m ≤ 昼索敌 4 m
	threat_ai.set_enabled(true)
	await physics_frame
	await physics_frame
	var th_p0 := th.pos
	var t_a := Time.get_ticks_usec()
	while Time.get_ticks_usec() - t_a < 500000 and th.pos.distance_to(player.pos) > 80.0:
		await physics_frame
	var th_dt := float(Time.get_ticks_usec() - t_a) / 1000000.0
	var th_moved := th.pos.distance_to(th_p0)
	var th_speed := th_moved / maxf(th_dt, 0.0001)
	threat_ai.set_enabled(false)
	threat_ai.reset()
	threat_ai.manual_is_night = false
	ev0.time_s = ev0_time0
	ev0.auto_time = ev0_auto0
	ev0.set_enabled(ev0_enabled0)
	th.pos = th_spawn
	player.pos = GameWorld.SPAWN_PLAYER
	release_all()
	check(th_moved > 10.0 and absf(th_speed - 60.8) <= 60.8 * 0.05, "6.3 腐犬(threat_01) 实测：追击 %.3f s 位移 %.2f px → %.2f px/s（表值 60.8 ±5%%）" % [th_dt, th_moved, th_speed])
	check(p_speed > th_speed and absf(p_speed / th_speed - 110.0 / 60.8) <= 0.35, "6.4 玩家快于腐犬：%.2f > %.2f px/s（比值 %.2f，表值 110/60.8=1.81）" % [p_speed, th_speed, p_speed / maxf(th_speed, 0.0001)])
	check(float(player.state.get("hp", 0.0)) == 100.0 and float(threat_ai.hit_log.size()) == 0, "6.3 实测期间腐犬未咬到玩家（hp=100，hit_log=0）")
	var proof := {
		"date": "2026-12-23",
		"table": {"player_px_s": GameTables.get_shared().movement_px_s("player"), "partner_px_s": GameTables.get_shared().movement_px_s("partner"), "threat_px_s": GameTables.get_shared().movement_px_s("threat"), "px_per_m": EntityAPI.PX_PER_M, "mps": {"player": snappedf(GameTables.get_shared().movement_px_s("player") / EntityAPI.PX_PER_M, 0.01), "partner": snappedf(GameTables.get_shared().movement_px_s("partner") / EntityAPI.PX_PER_M, 0.01), "threat": snappedf(GameTables.get_shared().movement_px_s("threat") / EntityAPI.PX_PER_M, 0.01)}},
		"measured": {
			"player": {"method": "hold D 120 physics frames = 2.0 s（1/60 固定步长）", "dx_px": snappedf(p_dx, 0.01), "speeds_px_s": snappedf(p_speed, 0.01), "err_pct": snappedf(absf(p_speed - 110.0) / 110.0 * 100.0, 0.01)},
			"partner": {"method": "M_FOLLOW 跟随 60 physics frames = 1.0 s", "dx_px": snappedf(pn_dx, 0.01), "speeds_px_s": snappedf(pn_speed, 0.01), "err_pct": snappedf(absf(pn_speed - 110.0) / 110.0 * 100.0, 0.01)},
			"threat_01": {"method": "threat_ai 昼索敌(4 m)→chase 墙钟 %.3f s" % th_dt, "moved_px": snappedf(th_moved, 0.01), "speeds_px_s": snappedf(th_speed, 0.01), "err_pct": snappedf(absf(th_speed - 60.8) / 60.8 * 100.0, 0.01)},
		},
		"player_faster_than_threat": p_speed > th_speed, "ratio": snappedf(p_speed / maxf(th_speed, 0.0001), 0.01),
	}
	if ev_dir != "":
		_write_text(ev_dir.path_join("speed_proof.json"), JSON.stringify(proof, "  "))
	print("  [INFO] SPEED proof: " + JSON.stringify(proof["measured"]))

	# ============================================================ §7 旧线数据目录读取 0
	print("-- §7 旧线数据目录读取 0（全工程 .gd，含 tests）")
	var all_scan := _scan_gd(root_abs, false)
	var sd_hits: Array = []
	var sd_scanned := 0
	for rel in all_scan["files"]:
		if String(rel) == "tests/data_separation_test.gd":
			continue   # 本门禁脚本自身（模式串/文案）不计
		sd_scanned += 1
		var txt2 := FileAccess.get_file_as_string(root_abs.path_join(String(rel)))
		var lines2 := txt2.split("\n")
		for li2 in lines2.size():
			var raw2 := String(lines2[li2])
			var sc2 := _strip_comment(raw2)
			var code2 := String(sc2[0])
			for pat in SRC_DATA_TOKENS:
				if code2.contains(String(pat)):
					sd_hits.append("%s:%d: %s" % [String(rel), li2 + 1, raw2.strip_edges()])
					break
	for line2 in sd_hits:
		print("  [FAIL] 引用旧线数据目录逻辑 " + String(line2))
	check(sd_hits.is_empty(), "旧线数据目录读取 0：扫描 %d 个 .gd（含 tests，排除本脚本自身）→ 命中 %d" % [sd_scanned, sd_hits.size()])

	# ============================================================ 收尾
	if ev_dir != "":
		_write_text(ev_dir.path_join("data_separation_test_result.json"), JSON.stringify({"passes": passes, "fails": fails.size(), "fails_list": fails, "warns": warns, "speed_proof": proof}, "  "))
	print("== S0 DATA SEPARATION TEST: %s（PASS %d / FAIL %d）==" % ["PASS" if fails.is_empty() else "FAIL", passes, fails.size()])
	if not fails.is_empty():
		print("FAILED: " + ", ".join(fails))
	quit(0 if fails.is_empty() else 1)