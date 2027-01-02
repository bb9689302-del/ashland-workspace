extends SceneTree
## S1-D · S1-03 合成进阶（LAW-1202 / LAW-1211 §4）：S1 配方全表 25 条（9 件建筑全可造）/ 前置（需工作台·需营火）/ 搜索含拼音首字母 / 最近 5 条 / 追踪上限 5 / 缺料「还差 X 菌板」+ 一键追踪 / 未解锁灰显可点看前置
## 运行：Godot --headless --path project/godot --script res://tests/s1_crafting_test.gd -- --evidence=<dir>

var passes: int = 0
var fails: Array[String] = []
var ev_dir: String = ""
var ev: Dictionary = {}
var main: Node = null
var world: GameWorld = null
var tbl: GameTables = null
var craft: CraftingModel = null

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("--evidence="):
			ev_dir = String(a).substr("--evidence=".length())
	call_deferred("_run")

func check(cond: bool, name: String) -> void:
	if cond:
		passes += 1
		print("  [PASS] " + name)
	else:
		fails.append(name)
		print("  [FAIL] " + name)

func _write_ev() -> void:
	if ev_dir == "":
		return
	DirAccess.make_dir_recursive_absolute(ev_dir)
	var f := FileAccess.open(ev_dir.path_join("s1_crafting_test.json"), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"passes": passes, "fails": fails, "ev": ev}, "  "))

func _same_ing(a: Dictionary, b: Dictionary) -> bool:
	if a.size() != b.size():
		return false
	for k in b.keys():
		if not a.has(k) or int(a[k]) != int(b[k]):
			return false
	return true

func _set_bag(d: Dictionary) -> void:
	var bm: BagModel = world.bag_model
	for k in world.bag.keys().duplicate():
		var kk := String(k)
		var cv := int(world.bag[kk])
		if cv > 0:
			bm.remove(kk, cv)
	for k in d.keys():
		bm.add(String(k), int(d[k]), "test", "test")

func _run() -> void:
	print("== S1-D crafting adv test ==")
	var scene: PackedScene = load("res://scenes/main.tscn")
	main = scene.instantiate()
	root.add_child(main)
	for i in 3:
		await process_frame
	world = main.get_node("World") as GameWorld
	tbl = GameTables.get_shared()
	craft = main.crafting as CraftingModel
	var ok0: bool = craft != null and world != null and world.bag_model != null
	check(ok0, "装配：main.crafting / world.bag_model")
	if not ok0:
		_write_ev()
		quit(1)
		return
	# S0 默认（s1_enabled=false）保持旧表 2 条配方
	check(craft.recipe_ids().size() == 2 and craft.recipe_ids().has("torch") and craft.recipe_ids().has("campfire"), "S0 回归口径：s1_enabled=false 时仍为 s0_recipes.json 2 条（torch/campfire）")
	craft.s1_enabled = true
	craft.reload()
	var ids: Array = craft.recipe_ids()
	check(ids.size() == 25, "S1 配方全表（s1_buildings_runtime.json::recipes，LAW-1211 §4 迁入）：25 条（现 %d）" % ids.size())
	var b9: Array = ["workbench", "campfire", "chest", "bed", "wall_wood", "door_wood", "stone_wall", "cheval_de_frise", "purifier"]
	var all9 := true
	for b in b9:
		if not ids.has(b):
			all9 = false
	check(all9, "9 件建筑配方齐：workbench/campfire/chest/bed/wall_wood/door_wood/stone_wall/cheval_de_frise/purifier")
	check(_same_ing(tbl.s1_recipe("purifier").get("ingredients", {}), {"beast_armor": 3, "pure_crystal": 1, "raw_iron": 10}) and is_equal_approx(craft.craft_seconds("purifier"), 3.0), "净化装置配方读表：3 异兽甲壳 + 1 纯能结晶 + 10 粗铁，craft 3.0 s")
	check(_same_ing(tbl.s1_recipe("campfire").get("ingredients", {}), {"wood": 2, "stone": 2}) and bool(tbl.s1_recipe("campfire").get("needs_workbench", false)), "营火 S1 体系：2 菌材 + 2 焦壳，需工作台（LAW-1211 §4）")
	check(_same_ing(tbl.s1_recipe("torch").get("ingredients", {}), {"stick": 1, "grass": 1}) and not bool(tbl.s1_recipe("torch").get("needs_workbench", false)), "火把 S1 体系：1 菌柄 + 1 菌丝（LAW-1211 §4）")
	check(tbl.s1_item_name("plank") == "菌板" and tbl.s1_item_name("stick") == "菌柄" and tbl.s1_item_name("herb") == "荧菌伞" and tbl.s1_item_name("beast_armor") == "异兽甲壳" and tbl.s1_item_name("pure_crystal") == "纯能结晶" and tbl.s1_item_name("raw_iron") == "粗铁", "S1 新物品显示名（s1_buildings_runtime.json::s1_items + s1_world.new_items_in_S1）：菌板/菌柄/荧菌伞/异兽甲壳/纯能结晶/粗铁")

	# ---------------------------------------------------------- A. 前置（未解锁灰显可点看前置）
	print("-- A. 未解锁灰显 + 前置")
	craft.set_stations(false, false)
	var c_camp := craft.can_craft("campfire")
	check(String(c_camp.get("reason", "")) == "need_workbench" and String(c_camp.get("lock_text", "")) == "需工作台", "未建工作台：campfire → reason=need_workbench / lock_text=需工作台")
	var d_camp := craft.detail("campfire")
	check(bool(d_camp.get("locked", false)) and bool(d_camp.get("needs_workbench", false)) and not bool(d_camp.get("needs_campfire", false)), "看前置：detail(campfire) locked=true / needs_workbench=true / needs_campfire=false")
	var d_meat := craft.detail("cooked_meat")
	check(bool(d_meat.get("locked", false)) and String(d_meat.get("lock_text", "")) == "需营火" and String(d_meat.get("prereq", "")) == "campfire", "看前置：cooked_meat → 需营火（needs_campfire）")
	var ord0: Array = craft.ordered()
	var lab_camp := ""
	for e in ord0:
		if String((e as Dictionary).get("id", "")) == "campfire":
			lab_camp = String((e as Dictionary).get("label", ""))
			check(bool((e as Dictionary).get("locked", false)), "ordered()：campfire 条目 locked=true（灰显）")
	check(lab_camp.find("需工作台") >= 0, "ordered() 标签：campfire →「%s」（含 需工作台）" % lab_camp)
	craft.set_stations(true, false)
	check(bool(craft.unlocked("campfire").get("ok", false)), "建了工作台 → campfire 解锁（unlocked.ok=true）")
	check(not bool(craft.unlocked("cooked_meat").get("ok", true)), "营火未建 → cooked_meat 仍锁（需营火）")
	craft.set_stations(true, true)
	check(bool(craft.unlocked("cooked_meat").get("ok", false)) and bool(craft.unlocked("wooden_spear").get("ok", false)), "工作台+营火齐 → 前置全解锁")

	# ---------------------------------------------------------- B. 9 件建筑全可造（真合成：start → _process(10) → 扣料入包）
	print("-- B. 9 件建筑全可造")
	_set_bag({})
	var need_pool := {"plank": 8, "wood": 6, "grass": 8, "stone": 12, "stick": 4, "beast_armor": 3, "pure_crystal": 1, "raw_iron": 10}
	var made: Dictionary = {}
	for b in b9:
		var rec := tbl.s1_recipe(String(b))
		_set_bag(need_pool)
		var r1: Dictionary = craft.start(String(b), "test")
		if bool(r1.get("ok", false)):
			craft._process(10.0)
		made[String(b)] = {"start_ok": bool(r1.get("ok", false)), "count": int(world.bag.get(String(b), 0)), "reason": String(r1.get("reason", ""))}
	var all_made := true
	for b in b9:
		if not bool((made[String(b)] as Dictionary)["start_ok"]) or int((made[String(b)] as Dictionary)["count"]) < 1:
			all_made = false
	check(all_made, "9 件建筑全部可造（start→finish 入包）：%s" % str(made))
	ev["made_9"] = made
	check(int(made["purifier"]["count"]) == 1 and int(made["workbench"]["count"]) == 1 and int(made["cheval_de_frise"]["count"]) == 1, "产物入包：purifier×1 / workbench×1 / cheval_de_frise×1")
	# 缺料拒
	_set_bag({})
	var r_miss: Dictionary = craft.start("workbench", "test")
	check(not bool(r_miss.get("ok", false)) and String(r_miss.get("reason", "")) == "missing" and String(r_miss.get("missing_text", "")) == "还差 4 菌板", "缺料拒：workbench 空包 →「%s」" % String(r_miss.get("missing_text", "")))

	# ---------------------------------------------------------- C. 搜索（含拼音首字母）+ 5 s 命中（G1-4）
	print("-- C. 搜索")
	var t0 := Time.get_ticks_msec()
	var hits := 0
	var q_cases: Array = [["工作台", "workbench"], ["gzt", "workbench"], ["HB", "torch"], ["jm", "cheval_de_frise"], ["石墙", "stone_wall"], ["jhzz", "purifier"], ["cw", "chest"], ["ctd", "iron_knife"], ["sjy", "beast_armor_cloth"], ["jb", "plank"]]
	var q_ok := 0
	var q_runs: Array = []
	for qc in q_cases:
		var h: Array = craft.search(String(qc[0]))
		var hit: bool = h.has(String(qc[1]))
		if hit:
			q_ok += 1
		else:
			q_runs.append("MISS %s → %s (got %s)" % [String(qc[0]), String(qc[1]), str(h)])
		hits += h.size()
	var el_ms := Time.get_ticks_msec() - t0
	check(q_ok == q_cases.size(), "搜索命中 %d/%d：中文全名 / 拼音首字母 / 大写 / id（未中：%s）" % [q_ok, q_cases.size(), str(q_runs)])
	check(el_ms < 5000 and q_cases.size() == 10, "G1-4 搜索 5 s 命中：10 次搜索合计 %d ms（< 5000 ms）" % el_ms)
	var h_empty: Array = craft.search("zzzz")
	check(h_empty.is_empty(), "无匹配：search(\"zzzz\") → []")
	var h_geng: Array = craft.search("菌")
	check(h_geng.size() == 4, "关键词「菌」命中 4 条（菌板/菌柄/菌木围挡/菌木门：%s）" % str(h_geng))
	ev["search"] = {"cases": q_cases, "ok": q_ok, "elapsed_ms": el_ms, "hits_total": hits}

	# ---------------------------------------------------------- D. 缺料提示 10 次 0 差错（G1-4）
	print("-- D. 缺料提示 10 次 0 差错")
	var cases: Array = [
		["workbench", {"plank": 1}, "还差 3 菌板"],
		["workbench", {"plank": 4}, ""],
		["wall_wood", {"wood": 1}, "还差 1 菌材、1 菌丝"],
		["wall_wood", {}, "还差 2 菌材、1 菌丝"],
		["chest", {"plank": 4, "grass": 1}, "还差 1 菌丝"],
		["purifier", {"beast_armor": 1, "pure_crystal": 1}, "还差 2 异兽甲壳、10 粗铁"],
		["stone_wall", {"stone": 3}, "还差 1 焦壳"],
		["bed", {"plank": 2, "grass": 2}, "还差 1 菌板"],
		["cheval_de_frise", {"stick": 3}, "还差 2 焦壳"],
		["torch", {"stick": 1}, "还差 1 菌丝"],
	]
	var mis_ok := 0
	var mis_bad: Array = []
	for i in cases.size():
		var cs: Array = cases[i]
		_set_bag(cs[1] as Dictionary)
		var got: String = craft.missing_text(String(cs[0]))
		if got == String(cs[2]):
			mis_ok += 1
		else:
			mis_bad.append("#%d %s → got「%s」 want「%s」" % [i, String(cs[0]), got, String(cs[2])])
	check(mis_ok == cases.size(), "G1-4 缺料提示 10/10 逐字一致（0 差错）：%s" % str(mis_bad))
	ev["missing_10"] = {"ok": mis_ok, "cases": cases}

	# ---------------------------------------------------------- E. 追踪上限 5 / 一键追踪 / 最近 5 条 / ≤2 次点击
	print("-- E. 追踪 / 最近 / 点击")
	craft.tracked.clear()
	craft.recent.clear()
	craft.click_count = 0
	var tr_ok := true
	var tr_ids: Array = ["workbench", "campfire", "chest", "bed", "wall_wood"]
	for rid in tr_ids:
		var r: Dictionary = craft.track(String(rid))
		if not bool(r.get("ok", false)):
			tr_ok = false
	check(tr_ok and craft.tracked_ids().size() == 5 and craft.track_cap() == 5, "追踪 5 条成功，上限=tables.s1b_num(crafting.track_max)=5")
	var r6: Dictionary = craft.track("door_wood")
	check(not bool(r6.get("ok", true)) and String(r6.get("reason", "")) == "track_full", "第 6 条追踪 → track_full（并发追踪上限 5）")
	var r6dup: Dictionary = craft.track("workbench")
	check(bool(r6dup.get("ok", false)) and String(r6dup.get("reason", "")) == "already" and craft.tracked_ids().size() == 5, "重复追踪同条 → already 不占位（仍 5 条）")
	var ru: Dictionary = craft.untrack("bed")
	check(bool(ru.get("ok", false)) and craft.tracked_ids().size() == 4 and bool(craft.track("door_wood").get("ok", false)), "移出一条后 → 第 6 条可追踪（4→5）")
	# 一键加入追踪（缺料）
	craft.tracked.clear()
	_set_bag({"plank": 1})
	var tm: Dictionary = craft.track_missing("workbench")
	check(bool(tm.get("ok", false)) and craft.tracked_ids().has("workbench") and String(tm.get("hint", "")) == "还差 3 菌板", "缺料提示「%s」+ 一键加入追踪 → tracked 含 workbench" % String(tm.get("hint", "")))
	# 最近 5 条
	craft.recent.clear()
	for rid in ["workbench", "campfire", "chest", "bed", "wall_wood", "door_wood"]:
		craft.note_recent(String(rid))
	check(craft.recent.size() == 5 and String(craft.recent[0]) == "door_wood" and String(craft.recent[4]) == "campfire", "最近 5 条追踪常驻：第 6 条挤出最旧，最新在前（%s）" % str(craft.recent))
	craft.note_recent("chest")
	check(craft.recent.size() == 5 and String(craft.recent[0]) == "chest" and craft.recent.count("chest") == 1 and String(craft.recent[4]) == "campfire", "重复点选去重置顶（chest → 第 1，无重复，%s）" % str(craft.recent))
	# ≤2 次点击切换：追踪表点 1 次 → 详情；合成按钮点 1 次 → 开工
	craft.click_count = 0
	_set_bag({"plank": 4})
	craft.tracked.clear()
	craft.track("workbench")
	var d1: Dictionary = craft.select_recipe("workbench")
	check(bool(d1.get("craftable", false)) and craft.click_count == 1, "切换 ≤2 次点击：追踪表点 1 次 → 详情 craftable（clicks=%d）" % craft.click_count)
	var r2: Dictionary = craft.start("workbench", "test")
	check(bool(r2.get("ok", false)) and craft.click_count + 1 <= 2, "第 2 次点击（合成按钮）→ 开工（共 %d click）" % (craft.click_count + 1))
	craft._process(10.0)
	check(int(world.bag.get("workbench", 0)) == 1, "合成完成入包 workbench×1；最近记录 = %s" % str(craft.recent))
	ev["adv_state"] = craft.get_adv_state()
	ev["detail_workbench"] = craft.detail("workbench")
	ev["detail_campfire_locked"] = d_camp

	# 复原 S0 默认
	craft.s1_enabled = false
	craft.reload()
	check(craft.recipe_ids().size() == 2, "复原：s1_enabled=false → 回到 s0_recipes.json 2 条")

	print("== RESULT: PASS %d / FAIL %d ==" % [passes, fails.size()])
	_write_ev()
	quit(0 if fails.is_empty() else 1)