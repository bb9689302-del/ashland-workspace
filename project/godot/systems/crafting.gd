class_name CraftingModel
extends Node
## S0 WP9 批 2 · S0-05 合成（只读 s0_recipes.json）
## 口径（开工令 §二.6）：
##  - torch 火把 = wood×1 + grass×2；campfire 营火 = wood×2 + stone×2；needs_workbench / needs_campfire 均 false；
##    default_craft_seconds 0.8（合成进度条：start → 0.8 s → 扣料 + 产出入包）。
##  - 能做的置顶（ordered()：craftable 先，其余保持表序）；缺料提示「还差 X 菌材」（名词走 ResourceNames，禁旧词）。
##  - 合出进 bag 走统一入口 world.add_item(..., "craft")（满包先校验：背包已满则不开工、不扣料）。
##  - 扣料走 BagModel.remove（与 counts 同引用 = world.bag）。

const RECIPES_CFG_REL := "../config/s0_recipes.json"
const RECIPES_CFG_FILE := "s0_recipes.json"

var world: GameWorld = null
var tables: GameTables = null
var recipes: Array = []
var default_craft_seconds: float = 0.8
var load_warning: String = ""
var craft_log: Array = []
var job: Dictionary = {}
var craft_count: int = 0
## S1-D S1-03 合成进阶：S1 配方全表（s1_buildings_runtime.json::recipes，LAW-1211 §4）+ 搜索 / 最近 5 条 / 追踪上限 5 + 工作台/营火前置
var s1_enabled: bool = false
var stations: Dictionary = {"workbench": false, "campfire": false}
var tracked: Array = []
var recent: Array = []
var select_log: Array = []
var click_count: int = 0

func configure(p_world: GameWorld, p_tables: GameTables) -> void:
	world = p_world
	tables = p_tables
	recipes = []
	default_craft_seconds = 0.8
	var p := ProcManager.default_project_dir().path_join("config").path_join(RECIPES_CFG_FILE)
	if FileAccess.file_exists(p):
		var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(p))
		if typeof(d) == TYPE_DICTIONARY:
			default_craft_seconds = float((d as Dictionary).get("default_craft_seconds", 0.8))
			var arr: Variant = (d as Dictionary).get("recipes", [])
			if typeof(arr) == TYPE_ARRAY:
				for r in (arr as Array):
					if typeof(r) == TYPE_DICTIONARY:
						recipes.append(r)
	else:
		load_warning = "s0_recipes.json 缺失：%s" % p
		push_warning("CraftingModel: " + load_warning)
	craft_log.clear()
	job = {}
	craft_count = 0
	if s1_enabled and tables != null:
		var s1r: Array = tables.s1_recipes()
		if not s1r.is_empty():
			recipes = s1r.duplicate(true)
			load_warning = ""
		else:
			load_warning = "s1_buildings_runtime.json::recipes 缺失：沿用 s0_recipes.json"
	tracked.clear()
	recent.clear()
	select_log.clear()
	click_count = 0

func reload() -> void:
	configure(world, tables)

func recipe(rid: String) -> Dictionary:
	for r in recipes:
		if String((r as Dictionary).get("id", "")) == rid:
			return r
	return {}

func recipe_ids() -> Array:
	var out: Array = []
	for r in recipes:
		out.append(String((r as Dictionary).get("id", "")))
	return out

func craft_seconds(rid: String) -> float:
	var r := recipe(rid)
	return maxf(0.05, float(r.get("craft_seconds", default_craft_seconds)))

## 配方材料（保持表内顺序）
func ingredients(rid: String) -> Array:
	var r := recipe(rid)
	var out: Array = []
	var ing: Variant = r.get("ingredients", {})
	if typeof(ing) == TYPE_DICTIONARY:
		for k in (ing as Dictionary).keys():
			out.append({"key": String(k), "need": int((ing as Dictionary)[k])})
	return out

func have(key: String) -> int:
	if world == null:
		return 0
	return int(world.bag.get(key, 0))

## 缺料差额：{key: 差多少}（只列有缺的）
func missing_for(rid: String) -> Dictionary:
	var out := {}
	for it in ingredients(rid):
		var d := int(it["need"]) - have(String(it["key"]))
		if d > 0:
			out[String(it["key"])] = d
	return out

## 缺料文案「还差 X 菌材」（多缺：还差 X 菌材、Y 菌丝）；不缺 → ""
func missing_text(rid: String) -> String:
	var miss := missing_for(rid)
	if miss.is_empty():
		return ""
	var parts: Array = []
	for it in ingredients(rid):
		var k := String(it["key"])
		if miss.has(k):
			parts.append("%d %s" % [int(miss[k]), _disp(k)])
	return "还差 " + "、".join(parts)

func can_craft(rid: String) -> Dictionary:
	if recipe(rid).is_empty():
		return {"ok": false, "reason": "no_recipe", "missing": {}, "missing_text": ""}
	var u := unlocked(rid)
	if not bool(u["ok"]):
		return {"ok": false, "reason": String(u["reason"]), "missing": {}, "missing_text": "", "lock_text": String(u["text"])}
	var miss := missing_for(rid)
	if not miss.is_empty():
		return {"ok": false, "reason": "missing", "missing": miss, "missing_text": missing_text(rid)}
	return {"ok": true, "reason": "", "missing": {}, "missing_text": ""}

## 未解锁前置（S1-03）：需工作台 / 需营火（读配方 needs_workbench / needs_campfire；stations 由 main 按 S1Base 现存建筑同步）
func unlocked(rid: String) -> Dictionary:
	var r := recipe(rid)
	if bool(r.get("needs_workbench", false)) and not bool(stations.get("workbench", false)):
		return {"ok": false, "reason": "need_workbench", "text": "需工作台", "prereq": "workbench"}
	if bool(r.get("needs_campfire", false)) and not bool(stations.get("campfire", false)):
		return {"ok": false, "reason": "need_campfire", "text": "需营火", "prereq": "campfire"}
	return {"ok": true, "reason": "", "text": "", "prereq": ""}

## 名称：S1 新物品优先走 s1_buildings_runtime.json::s1_items + s1_world.new_items_in_S1，旧物品走 ResourceNames
func _disp(key: String) -> String:
	if tables != null:
		var s1n := tables.s1_item_name(key)
		if s1n != "":
			return s1n
	return ResourceNames.display(key)

## 配方列表（能做的置顶；其余保持表序）—— [ {id,name,output,count,ingredients,craftable,missing_text,label,craft_seconds} ]
## label：可做 →「火把（现在能做）」（需求 = 置顶 + 该标记）；不可做 →「火把：还差 2 焦壳」
func ordered() -> Array:
	var can: Array = []
	var cannot: Array = []
	for r in recipes:
		var rid := String((r as Dictionary).get("id", ""))
		var c := can_craft(rid)
		var nm := String((r as Dictionary).get("name", _disp(String((r as Dictionary).get("output", rid)))))
		var entry := {
			"id": rid, "name": nm, "output": String((r as Dictionary).get("output", rid)),
			"count": int((r as Dictionary).get("count", 1)), "ingredients": ingredients(rid),
			"craftable": bool(c["ok"]), "missing": c["missing"], "missing_text": String(c["missing_text"]),
			"craft_seconds": craft_seconds(rid), "locked": false, "lock_text": "",
		}
		if bool(c["ok"]):
			entry["label"] = "%s（现在能做）" % nm
			can.append(entry)
		elif String(c["reason"]) == "need_workbench" or String(c["reason"]) == "need_campfire":
			entry["locked"] = true
			entry["lock_text"] = String(c.get("lock_text", ""))
			entry["label"] = "%s：%s" % [nm, String(c.get("lock_text", ""))]
			cannot.append(entry)
		else:
			entry["label"] = "%s：%s" % [nm, String(c["missing_text"])]
			cannot.append(entry)
	var out: Array = []
	out.append_array(can)
	out.append_array(cannot)
	return out

func is_crafting() -> bool:
	return not job.is_empty()

func craft_progress() -> float:
	if job.is_empty():
		return 1.0 if craft_count > 0 else 0.0
	return clampf(float(job.get("elapsed", 0.0)) / maxf(0.01, float(job.get("seconds", 0.8))), 0.0, 1.0)

## 开始合成（B 界面点配方按钮）：缺料 → 拒（还差 X 菌材）；满包 → 拒；已在合成 → 拒
func start(rid: String, by: String = "player") -> Dictionary:
	if is_crafting():
		return {"ok": false, "reason": "busy", "started": false, "id": rid, "text": "正在合成中：请稍候"}
	if recipe(rid).is_empty():
		return {"ok": false, "reason": "no_recipe", "started": false, "id": rid, "text": "没有这个配方：%s" % rid}
	var c := can_craft(rid)
	if not bool(c["ok"]):
		# S1-03：未解锁（需工作台 / 需营火）→ 可点看前置，不按缺料处理
		var cr := String(c.get("reason", "missing"))
		if cr == "need_workbench" or cr == "need_campfire":
			var lt := String(c.get("lock_text", "需前置"))
			craft_log.append({"t_ms": Time.get_ticks_msec(), "op": "reject_locked", "id": rid, "by": by, "reason": cr, "text": lt})
			return {"ok": false, "reason": cr, "started": false, "id": rid, "locked": true, "lock_text": lt, "missing": {}, "missing_text": "", "text": "%s 未解锁：%s" % [_disp(rid), lt]}
		var tm := String(c["missing_text"])
		craft_log.append({"t_ms": Time.get_ticks_msec(), "op": "reject_missing", "id": rid, "by": by, "missing": c["missing"], "text": tm})
		return {"ok": false, "reason": "missing", "started": false, "id": rid, "missing": c["missing"], "missing_text": tm, "text": "缺料：%s" % tm}
	var r := recipe(rid)
	var out_key := String(r.get("output", rid))
	var out_n := int(r.get("count", 1))
	if world == null or world.bag_model == null or not world.bag_model.can_add(out_key, out_n):
		var tf := "背包已满：合成产出放不下 %s×%d" % [_disp(out_key), out_n]
		craft_log.append({"t_ms": Time.get_ticks_msec(), "op": "reject_full", "id": rid, "by": by, "text": tf})
		return {"ok": false, "reason": "bag_full", "started": false, "id": rid, "text": tf}
	job = {"rid": rid, "by": by, "elapsed": 0.0, "seconds": craft_seconds(rid), "out": out_key, "count": out_n, "started_ms": Time.get_ticks_msec()}
	craft_log.append({"t_ms": Time.get_ticks_msec(), "op": "start", "id": rid, "by": by, "seconds": craft_seconds(rid)})
	return {"ok": true, "started": true, "id": rid, "seconds": craft_seconds(rid), "text": "开始合成 %s（%.1f s）" % [String(r.get("name", rid)), craft_seconds(rid)]}

func _process(delta: float) -> void:
	if job.is_empty():
		return
	job["elapsed"] = float(job.get("elapsed", 0.0)) + delta
	if float(job["elapsed"]) >= float(job.get("seconds", 0.8)):
		_complete()

func _complete() -> void:
	var j := job
	job = {}
	var rid := String(j.get("rid", ""))
	var out_key := String(j.get("out", rid))
	var out_n := int(j.get("count", 1))
	var r := recipe(rid)
	var ing := ingredients(rid)
	for it in ing:
		if have(String(it["key"])) < int(it["need"]):
			craft_log.append({"t_ms": Time.get_ticks_msec(), "op": "abort_missing", "id": rid, "text": "缺料中止"})
			return
	if world == null or world.bag_model == null or not world.bag_model.can_add(out_key, out_n):
		craft_log.append({"t_ms": Time.get_ticks_msec(), "op": "abort_full", "id": rid, "text": "背包已满中止"})
		return
	var spent := {}
	for it in ing:
		world.bag_model.remove(String(it["key"]), int(it["need"]))
		spent[String(it["key"])] = int(it["need"])
	var ar: Dictionary = world.add_item(out_key, out_n, "craft", String(j.get("by", "player")))
	var ok := bool(ar.get("ok", false))
	if ok:
		craft_count += 1
	var nm := String(r.get("name", _disp(out_key)))
	var txt := "合成完成：%s×%d（耗 %s）" % [nm, out_n, _ing_text(spent)]
	craft_log.append({"t_ms": Time.get_ticks_msec(), "op": "done", "id": rid, "ok": ok, "out": out_key, "count": out_n, "spent": spent, "bag": world.bag.duplicate(), "ms": Time.get_ticks_msec() - int(j.get("started_ms", 0)), "text": txt})
	craft_done.emit({"id": rid, "ok": ok, "out": out_key, "count": out_n, "spent": spent, "text": txt})
	if ok:
		note_recent(rid)

signal craft_done(rec: Dictionary)

func _ing_text(d: Dictionary) -> String:
	var parts: Array = []
	for k in d.keys():
		parts.append("%s×%d" % [_disp(String(k)), int(d[k])])
	return "、".join(parts)

func cancel() -> void:
	if not job.is_empty():
		craft_log.append({"t_ms": Time.get_ticks_msec(), "op": "cancel", "id": String(job.get("rid", ""))})
	job = {}

func get_state() -> Dictionary:
	var ord := ordered()
	var labels: Array = []
	var order: Array = []
	for e in ord:
		labels.append(String(e["label"]))
		order.append(String(e["id"]))
	return {"crafting": is_crafting(), "progress": snappedf(craft_progress(), 0.001), "job": job.duplicate(true), "labels": labels, "order": order, "craft_count": craft_count, "craft_log_tail": craft_log.slice(maxi(0, craft_log.size() - 12))}

func reset_state() -> void:
	job = {}
	craft_log.clear()
	craft_count = 0
	tracked.clear()
	recent.clear()
	select_log.clear()
	search_log.clear()
	click_count = 0

# ================================================================== S1-D S1-03 合成进阶：搜索（含拼音首字母）/ 最近 5 条 / 追踪上限 5 / 缺料一键追踪 / 未解锁灰显可点

var search_log: Array = []

func set_stations(has_workbench: bool, has_campfire: bool) -> void:
	stations["workbench"] = has_workbench
	stations["campfire"] = has_campfire

func track_cap() -> int:
	if tables != null:
		return int(tables.s1b_num("crafting", "track_max", 5.0))
	return 5

func recent_cap() -> int:
	if tables != null:
		return int(tables.s1b_num("crafting", "recent_max", 5.0))
	return 5

func pinyin_of(rid: String) -> String:
	if tables == null:
		return ""
	var py: Variant = tables.s1b_sec("crafting").get("pinyin", null)
	if typeof(py) == TYPE_DICTIONARY and (py as Dictionary).has(rid):
		return String((py as Dictionary)[rid]).to_upper()
	return ""

## 关键词搜索（名称子串 / 拼音首字母 / 配方 id）：可做在前、其余保持表序 → [id...]
func search(q: String) -> Array:
	var qq := q.strip_edges().to_lower()
	var out: Array = []
	if qq == "":
		return out
	var qu := qq.to_upper()
	for e in ordered():
		var ed: Dictionary = e
		var rid := String(ed.get("id", ""))
		var nm := String(ed.get("name", ""))
		var hit := nm.to_lower().find(qq) >= 0 or rid.find(qq) >= 0
		if not hit:
			var py := pinyin_of(rid)
			hit = py != "" and py.find(qu) >= 0
		if hit:
			out.append(rid)
	search_log.append({"t_ms": Time.get_ticks_msec(), "q": q, "hits": out.duplicate()})
	return out

## 追踪（上限 track_cap()=5）：已追踪 → ok 不重复；满 → track_full
func track(rid: String) -> Dictionary:
	if recipe(rid).is_empty():
		return {"ok": false, "reason": "no_recipe", "tracked": false, "id": rid}
	if tracked.has(rid):
		return {"ok": true, "reason": "already", "tracked": true, "id": rid, "count": tracked.size()}
	if tracked.size() >= track_cap():
		return {"ok": false, "reason": "track_full", "tracked": false, "id": rid, "count": tracked.size()}
	tracked.append(rid)
	return {"ok": true, "reason": "ok", "tracked": true, "id": rid, "count": tracked.size()}

func untrack(rid: String) -> Dictionary:
	var had := tracked.has(rid)
	if had:
		tracked.erase(rid)
	return {"ok": had, "reason": "ok" if had else "not_tracked", "tracked": false, "id": rid, "count": tracked.size()}

func tracked_ids() -> Array:
	return tracked.duplicate()

## 缺料提示「还差 X 菌材」+ 一键加入追踪（S1-03）
func track_missing(rid: String) -> Dictionary:
	if recipe(rid).is_empty():
		return {"ok": false, "reason": "no_recipe", "hint": "", "id": rid}
	var hint := missing_text(rid)
	var r := track(rid)
	r["hint"] = hint
	return r

## 最近 5 条追踪（常驻，去重，最新在前）
func note_recent(rid: String) -> void:
	if recipe(rid).is_empty():
		return
	if recent.has(rid):
		recent.erase(rid)
	recent.push_front(rid)
	while recent.size() > recent_cap():
		recent.pop_back()

## 点选配方（列表一次点击 = 1 click；搜索/追踪列表 → 详情 → 合成按钮 = 2 click，≤2 次点击口径）
func select_recipe(rid: String) -> Dictionary:
	click_count += 1
	note_recent(rid)
	select_log.append({"t_ms": Time.get_ticks_msec(), "id": rid, "clicks": click_count})
	return detail(rid)

## 详情（未解锁 → locked=true / lock_text="需工作台"；可点看前置）
func detail(rid: String) -> Dictionary:
	var r := recipe(rid)
	if r.is_empty():
		return {}
	var u := unlocked(rid)
	var c := can_craft(rid)
	var ings: Array = []
	for it in ingredients(rid):
		var k := String(it["key"])
		var need := int(it["need"])
		var hv := have(k)
		ings.append({"key": k, "name": _disp(k), "need": need, "have": hv, "short": maxi(0, need - hv)})
	return {
		"id": rid, "name": String(r.get("name", rid)), "output": String(r.get("output", rid)), "count": int(r.get("count", 1)),
		"ingredients": ings, "missing": c.get("missing", {}), "missing_text": String(c.get("missing_text", "")),
		"unlocked": bool(u["ok"]), "locked": not bool(u["ok"]), "lock_text": String(u["text"]), "prereq": String(u["prereq"]),
		"needs_workbench": bool(r.get("needs_workbench", false)), "needs_campfire": bool(r.get("needs_campfire", false)),
		"craftable": bool(c["ok"]), "tracked": tracked.has(rid), "recent": recent.has(rid), "craft_seconds": craft_seconds(rid),
	}

## 合成完成 → 记入最近
func _note_on_done(rid: String) -> void:
	note_recent(rid)

func get_adv_state() -> Dictionary:
	return {"s1_enabled": s1_enabled, "recipe_count": recipes.size(), "tracked": tracked.duplicate(), "recent": recent.duplicate(),
		"track_cap": track_cap(), "recent_cap": recent_cap(), "stations": stations.duplicate(), "click_count": click_count,
		"search_log_tail": search_log.slice(maxi(0, search_log.size() - 6)), "select_log_tail": select_log.slice(maxi(0, select_log.size() - 6))}
