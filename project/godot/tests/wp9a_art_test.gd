extends SceneTree
## S0 WP9a 离线自测：最小美术垂直切片（v2 白名单 18 件 / 锚点·尺度·AO 数学 / 场景接入 / 旧方向引用 = 0）
## 运行：Godot --headless --path project/godot --script res://tests/wp9a_art_test.gd -- --evidence=<dir>
## 说明：
##   - 只验证「渲染层」：贴图存在与尺寸、JintuArt 适配数学、y-sort 开关、HUD 5 个材料图标、sheet 播放器切帧；
##     逻辑断言（pos / hit_radius / 行为）由 wp0–wp8 回归兜底，本测试重复钉住 hit_radius 未被改动。
##   - 旧方向引用扫描的 token 用拼接构造，避免测试文件自身命中。

var fails: Array[String] = []
var passes: int = 0
var ev_dir: String = ""
var scan_hits: Array = []
var scan_files: int = 0

func check(cond: bool, name: String) -> void:
	if cond:
		passes += 1
		print("  [PASS] " + name)
	else:
		fails.append(name)
		print("  [FAIL] " + name)

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _wait(ms: int) -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < ms:
		await process_frame

func _initialize() -> void:
	call_deferred("_run")

# ---------------------------------------------------------------- 旧方向引用扫描

func _scan_dir(dir_path: String, exts: Array, tokens: Array, skip_names: Array = []) -> void:
	var d := DirAccess.open(dir_path)
	if d == null:
		return
	d.list_dir_begin()
	var fn := d.get_next()
	while fn != "":
		if fn == "." or fn == ".." or fn == ".godot":
			fn = d.get_next()
			continue
		var full := dir_path.path_join(fn)
		if d.current_is_dir():
			_scan_dir(full, exts, tokens, skip_names)
		elif not skip_names.has(fn):
			var low := fn.to_lower()
			var ok_ext := false
			for e in exts:
				if low.ends_with(String(e)):
					ok_ext = true
					break
			if ok_ext:
				scan_files += 1
				var f := FileAccess.open(full, FileAccess.READ)
				if f != null:
					var txt := f.get_as_text()
					f.close()
					for tk in tokens:
						if txt.find(String(tk)) >= 0:
							scan_hits.append({"file": full, "token": String(tk)})
		fn = d.get_next()
	d.list_dir_end()

func _run() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("--evidence="):
			ev_dir = s.split("=")[1]
	print("== WP9a ART TEST ==")

	# ============================================================ A. 白名单 18 件存在 + 尺寸
	var expect_tex := {
		JintuArt.TERRAIN_CAMP: Vector2i(512, 512),
		JintuArt.PROP_TREE[0]: Vector2i(96, 144),
		JintuArt.PROP_TREE[1]: Vector2i(96, 144),
		JintuArt.PROP_TREE[2]: Vector2i(96, 144),
		JintuArt.PROP_ROCK: Vector2i(56, 34),
		JintuArt.PROP_GRASS: Vector2i(80, 68),
		JintuArt.ICONS["wood"]: Vector2i(256, 256),
		JintuArt.ICONS["stone"]: Vector2i(256, 256),
		JintuArt.ICONS["grass"]: Vector2i(256, 256),
		JintuArt.ICONS["berry"]: Vector2i(256, 256),
		JintuArt.ICONS["flint"]: Vector2i(256, 256),
		String(JintuArt.SHEET_PLAYER["tex"]): Vector2i(432, 440),
		String(JintuArt.SHEET_COMPANION["tex"]): Vector2i(432, 440),
		String(JintuArt.SHEET_HOUND["tex"]): Vector2i(384, 240),
		JintuArt.SHADOW_SOFT: Vector2i(128, 64),
		JintuArt.SHADOW_TREE: Vector2i(192, 64),
		JintuArt.SHADOW_ROCK: Vector2i(96, 48),
		JintuArt.SHADOW_BUILDING: Vector2i(128, 64),
	}
	check(expect_tex.size() == 18, "白名单贴图常量 18 条（不重不漏）")
	var all_dim_ok := true
	var dim_bad: Array = []
	for p in expect_tex.keys():
		var t := JintuArt.tex(String(p))
		if t == null:
			all_dim_ok = false
			dim_bad.append("%s → null" % p)
			continue
		if Vector2i(t.get_size()) != Vector2i(expect_tex[p]):
			all_dim_ok = false
			dim_bad.append("%s → %s ≠ %s" % [p, str(t.get_size()), str(expect_tex[p])])
		if not FileAccess.file_exists(String(p)):
			all_dim_ok = false
			dim_bad.append("%s 文件不存在" % p)
	check(all_dim_ok, "18 件白名单贴图可加载且尺寸与交付一致%s" % ("" if dim_bad.is_empty() else "；异常：" + str(dim_bad)))
	# 烘焙地表总图（2026-12-22 晚交付：wp9a_camp_baked_1216x520，1× 导入 = PLAY_RECT 尺寸）
	var baked := JintuArt.tex(JintuArt.TERRAIN_CAMP_BAKED)
	check(baked != null and Vector2i(baked.get_size()) == Vector2i(1216, 520) and FileAccess.file_exists(JintuArt.TERRAIN_CAMP_BAKED), "烘焙总图 wp9a_camp_baked_1216x520 可加载且 1216×520（=PLAY_RECT）")

	# ============================================================ B. asset_sources.json 登记
	var cfg_path := ProjectSettings.globalize_path("res://").path_join("../config/asset_sources.json").simplify_path()
	var cfg_txt := FileAccess.get_file_as_string(cfg_path)
	var cfg = JSON.parse_string(cfg_txt)
	check(cfg is Dictionary, "asset_sources.json 可解析")
	var assets: Array = (cfg as Dictionary).get("assets", [])
	var wl: Array = []
	for a in assets:
		if String((a as Dictionary).get("group", "")) == "wp9a_v2_whitelist":
			wl.append(a)
	check(wl.size() == 18, "asset_sources 登记 group=wp9a_v2_whitelist 共 18 条（实际 %d）" % wl.size())
	var baked_entries: Array = []
	for a in assets:
		if String((a as Dictionary).get("group", "")) == "wp9a_v2_terrain_baked":
			baked_entries.append(a)
	check(baked_entries.size() == 1 and String((baked_entries[0] as Dictionary).get("target", "")).ends_with("assets/jintu/terrain/wp9a_camp_baked_1216x520.png") and String((baked_entries[0] as Dictionary).get("source", "")).find("candidates_v2/20261222_s1_wp9a_terrain_pack/") >= 0, "asset_sources 另登记烘焙总图 1 条（group=wp9a_v2_terrain_baked，源=20261222_s1_wp9a_terrain_pack）")
	var tgt_ok := true
	var src_ok := true
	var src_prefix := "art/" + "raw/candidates_v2/20261222_s1_"   # 拼接构造：避免本文件自身被旧方向扫描命中
	for a in wl:
		var d: Dictionary = a
		var gp := ProjectSettings.globalize_path("res://").path_join("..").path_join("..").path_join(String(d.get("target", ""))).simplify_path()
		if not FileAccess.file_exists(gp):
			tgt_ok = false
		if String(d.get("source", "")).find(src_prefix) < 0:
			src_ok = false
	check(tgt_ok, "wp9a 登记的 18 个 target 在盘上全部存在")
	check(src_ok, "wp9a 登记的 18 个 source 全部来自 candidates_v2/20261222_s1_*（只走 12-22 v2 包）")

	# ============================================================ C. 旧方向资源引用 = 0
	# 扫描 token（拼接构造，避免本文件命中）：旧暖黄两套源目录名（下划线开头）、旧工程素材目录、旧线数据目录
	# 说明：asset_sources.json 是「素材来源清单」，其 source 字段按定义记录源路径（v2 包 + 字体），不作为运行期引用，跳过
	var tok_old1 := "_old" + "_m2"
	var tok_old2 := "_art" + "_raw"
	var tok_src_a := "src" + "/assets"
	var tok_src_d := "src" + "/data"
	var tokens := [tok_old1, tok_old2, tok_src_a, tok_src_d]
	_scan_dir("res://", [".gd", ".tscn", ".tres", ".json", ".cfg", ".godot", ".gdshader"], tokens, ["asset_sources.json"])
	var cfg_dir := ProjectSettings.globalize_path("res://").path_join("../config").simplify_path()
	_scan_dir(cfg_dir, [".json"], tokens, ["asset_sources.json"])
	check(scan_hits.is_empty(), "旧方向 / 旧线数据目录引用 = 0（扫描 %d 个代码/配置/场景文件，token=%s；命中 %d）%s" % [scan_files, str(tokens), scan_hits.size(), "" if scan_hits.is_empty() else "：" + str(scan_hits.slice(0, 5))])
	# 来源清单里也不得出现旧方向目录名
	var man_hits := 0
	for tk in [tok_old1, tok_old2]:
		if cfg_txt.find(tk) >= 0:
			man_hits += 1
	check(man_hits == 0, "asset_sources.json 来源清单中旧方向目录名出现 0 次")
	# assets/ 下只允许 fonts 与 jintu
	var ad := DirAccess.open("res://assets")
	var asset_dirs: Array = []
	if ad != null:
		ad.list_dir_begin()
		var dn := ad.get_next()
		while dn != "":
			if ad.current_is_dir() and not dn.begins_with("."):
				asset_dirs.append(dn)
			dn = ad.get_next()
		ad.list_dir_end()
	asset_dirs.sort()
	# S1-A #2：assets/shaders/ 为轮廓 shader 专用目录（非素材目录）；旧方向素材目录仍不得存在
	check(asset_dirs == ["fonts", "jintu", "shaders"], "res://assets/ 只有 fonts + jintu + shaders（S1-A 轮廓 shader；无旧方向素材目录）：%s" % str(asset_dirs))

	# ============================================================ D. 尺度 / 锚点 / AO 数学（不逐帧变）
	check(JintuArt.FEET_OFF == {"tree": 18.0, "rock": 15.0, "grass": 11.0, "item": 10.0, "threat": 15.0, "player": 15.0, "partner": 15.0}, "FEET_OFF 与美术映射单 §3 一致")
	check(JintuArt.TARGET_H == {"tree": 104.0, "rock": 28.0, "grass": 20.0, "item": 15.0}, "TARGET_H 与美术映射单 §3 一致（tree104/rock28/grass20/item15）")
	# 单图道具：可见高=目标高；bbox 底边中落在 (0, feet_off)
	var prop_cases := [["tree", 0], ["tree", 1], ["tree", 2], ["rock", 0], ["grass", 0], ["wood", 0], ["stone", 0], ["flint", 0]]
	var fit_ok := true
	var fit_log: Array = []
	for pc in prop_cases:
		var sk: String = pc[0]
		var key := sk if sk in ["tree", "rock", "grass"] else "item"
		var sp := Sprite2D.new()
		var t := JintuArt.tex(JintuArt.prop_path(sk, int(pc[1])))
		var target_h := float(JintuArt.TARGET_H[key])
		var feet := float(JintuArt.FEET_OFF[key])
		var s := JintuArt.fit_prop(sp, t, target_h, feet)
		var ur := JintuArt.used_rect(t)
		var vis_h := float(ur.size.y) * s
		var bottom := sp.position.y + float(ur.end.y) * s
		var cx := sp.position.x + (float(ur.position.x) + float(ur.size.x) * 0.5) * s
		fit_log.append({"sub": sk, "var": pc[1], "scale": snappedf(s, 0.001), "vis_h": snappedf(vis_h, 0.01), "bottom_y": snappedf(bottom, 0.01), "center_x": snappedf(cx, 0.01)})
		var ok_case := absf(vis_h - target_h) <= 0.05 and absf(bottom - feet) <= 0.05 and absf(cx) <= 0.05 and sp.centered == false
		if not ok_case:
			print("    fit_prop 不合格：%s#%d vis_h=%.4f(→%.2f) bottom=%.4f(→%.2f) cx=%.4f centered=%s" % [sk, int(pc[1]), vis_h, target_h, bottom, feet, cx, str(sp.centered)])
			fit_ok = false
		sp.free()
	check(fit_ok, "fit_prop：8 个单图道具可见高=目标高、bbox 底边中=脚底锚 (0, FEET_OFF)、centered=false")
	# 接地 AO：bbox 宽=target_w，中心=(foot.x, foot.y+1)
	var ao_ok := true
	for sh in [[JintuArt.SHADOW_SOFT, 44.0], [JintuArt.SHADOW_TREE, 81.0], [JintuArt.SHADOW_ROCK, 41.5]]:
		var sp2 := Sprite2D.new()
		JintuArt.fit_shadow(sp2, String(sh[0]), float(sh[1]), Vector2(0.0, 15.0))
		var ur2 := JintuArt.used_rect(JintuArt.tex(String(sh[0])))
		var s2 := sp2.scale.x
		var w2 := float(ur2.size.x) * s2
		var ccx := sp2.position.x + (float(ur2.position.x) + float(ur2.size.x) * 0.5) * s2
		var ccy := sp2.position.y + (float(ur2.position.y) + float(ur2.size.y) * 0.5) * s2
		if absf(w2 - float(sh[1])) > 0.05 or absf(ccx) > 0.05 or absf(ccy - 16.0) > 0.05:
			ao_ok = false
		sp2.free()
	check(ao_ok, "fit_shadow：shadow_soft/tree/rock bbox 宽=目标宽，中心压脚底 (0, FEET_OFF+1)")
	# shadow_path_for
	check(JintuArt.shadow_path_for("tree") == JintuArt.SHADOW_TREE and JintuArt.shadow_path_for("rock") == JintuArt.SHADOW_ROCK and JintuArt.shadow_path_for("grass") == JintuArt.SHADOW_SOFT and JintuArt.shadow_path_for("item") == JintuArt.SHADOW_SOFT and JintuArt.shadow_path_for("threat") == JintuArt.SHADOW_SOFT, "shadow_path_for：tree→tree / rock→rock / 其余→soft")
	check(JintuArt.prop_path("tree", 0).ends_with("tree_a_tall_96x144.png") and JintuArt.prop_path("tree", 1).ends_with("tree_b_wide_96x144.png") and JintuArt.prop_path("tree", 2).ends_with("tree_c_cluster_96x144.png") and JintuArt.prop_path("tree", 3).ends_with("tree_a_tall_96x144.png"), "tree 变体循环：0/3→a_tall、1→b_wide、2→c_cluster")
	check(JintuArt.prop_path("wood") == JintuArt.ICONS["wood"] and JintuArt.prop_path("stone") == JintuArt.ICONS["stone"] and JintuArt.prop_path("nope") == "", "掉落物 subkind→材料图标；未知 subkind 返回空（走兜底）")

	# 角色 sheet 播放器：固定 scale（首帧 idle f0 的 bbox 定），切帧不改 scale
	var a_pl := JintuActorSprite.new()
	root.add_child(a_pl)
	a_pl.setup(JintuArt.SHEET_PLAYER, JintuArt.TARGET_ACTOR_H, "h", float(JintuArt.FEET_OFF["player"]))
	check(absf(a_pl.scale_s - 48.0 / 66.0) < 0.005, "玩家 scale_s = 48/66 ≈ 0.727（实际 %.4f）" % a_pl.scale_s)
	check(absf(a_pl.position.x - (-36.0 * a_pl.scale_s)) < 0.01 and absf(a_pl.position.y - (15.0 - 84.0 * a_pl.scale_s)) < 0.01, "玩家锚点：cell (36,84)×s 落到脚底 (0, +15)：pos=%s（期望 -36s=%.2f, 15-84s=%.2f）" % [str(a_pl.position), -36.0 * a_pl.scale_s, 15.0 - 84.0 * a_pl.scale_s])
	check(a_pl.region_enabled and a_pl.region_rect == Rect2(0, 0, 72, 88), "玩家 region：cell 72×88 首帧 idle f0")
	var s_before := a_pl.scale_s
	a_pl.play_once("attack", 200)
	await _frames(3)
	check(a_pl.cur_anim == "attack" and a_pl.region_rect.position.y == 4.0 * 88.0 and is_equal_approx(a_pl.scale_s, s_before), "play_once(attack)：切到 row4（y=352）且 scale 不变（不逐帧缩放）")
	await _wait(320)
	check(a_pl.cur_anim == "idle" and a_pl.region_rect.position.y == 0.0, "play_once 到期回 base_anim=idle（row0）")
	a_pl.set_base("walk")
	await _frames(4)
	check(a_pl.cur_anim == "walk" and a_pl.region_rect.position.y == 88.0, "set_base(walk)：切到 row1（y=88）")
	a_pl.queue_free()

	var a_co := JintuActorSprite.new()
	root.add_child(a_co)
	a_co.setup(JintuArt.SHEET_COMPANION, JintuArt.TARGET_ACTOR_H, "h", float(JintuArt.FEET_OFF["partner"]))
	check(absf(a_co.scale_s - 48.0 / 62.0) < 0.005, "搭子 scale_s = 48/62 ≈ 0.774（实际 %.4f）" % a_co.scale_s)
	a_co.queue_free()
	var a_hd := JintuActorSprite.new()
	root.add_child(a_hd)
	a_hd.setup(JintuArt.SHEET_HOUND, JintuArt.TARGET_HOUND_W, "w", float(JintuArt.FEET_OFF["threat"]))
	check(absf(a_hd.scale_s - 46.0 / 50.0) < 0.005, "腐犬 scale_s = 46/50 = 0.92（按可见宽定；实际 %.4f）" % a_hd.scale_s)
	check(a_hd.region_rect == Rect2(0, 0, 64, 48), "腐犬 region：cell 64×48")
	a_hd.queue_free()

	# ============================================================ E. 场景接入（main.tscn 实例）
	var scene: PackedScene = load("res://scenes/main.tscn")
	var main: Node = scene.instantiate()
	root.add_child(main)
	await _frames(4)
	var world: GameWorld = main.get_node("World") as GameWorld
	var player: PlayerEntity = main.get_node("Entities/Player") as PlayerEntity
	var partner: PartnerEntity = main.get_node("Entities/Partner") as PartnerEntity
	var hud: S0Hud = main.get_node("HUD") as S0Hud
	check(main.y_sort_enabled and world.y_sort_enabled and (main.get_node("Entities") as Node2D).y_sort_enabled, "y-sort：Main / World / Entities 三级 y_sort_enabled=true（脚底 y 统一排序）")
	# ---- 地表底图层接口（2026-12-22 晚修订：config 驱动 mode=tile|single + path + rect；不硬上 4 层 shader）
	var gcfg_path := ProjectSettings.globalize_path("res://").path_join("../config/s0_art_ground.json").simplify_path()
	var gcfg = JSON.parse_string(FileAccess.get_file_as_string(gcfg_path))
	check(gcfg is Dictionary, "s0_art_ground.json 可解析")
	var gcfg_d: Dictionary = gcfg if gcfg is Dictionary else {}
	var ginfo: Dictionary = world.ground_draw_info()
	check(ginfo["rect"] == EntityAPI.PLAY_RECT, "地表 rect == PLAY_RECT %s（实际 %s）" % [str(EntityAPI.PLAY_RECT), str(ginfo["rect"])])
	check(ginfo["mode"] == String(gcfg_d.get("mode", "")) and ginfo["mode"] in ["tile", "single"], "地表 mode 由配置驱动：%s（config=%s）" % [String(ginfo["mode"]), String(gcfg_d.get("mode", ""))])
	check(ginfo["tex"] == String(gcfg_d.get("path", "")) and String(ginfo["tex"]) != "", "地表底图由配置 path 驱动：%s" % String(ginfo["tex"]))
	check(ginfo["mode"] == "tile" or ginfo["mode"] == "single", "地表 mode 仅允许 tile|single：%s" % String(ginfo["mode"]))
	if ginfo["mode"] == "single":
		# 正式：烘焙总图整张贴满 rect（不平铺）→ 贴图尺寸==rect、texture_repeat=DISABLED
		check(not bool(ginfo["tile"]) and world.texture_repeat == CanvasItem.TEXTURE_REPEAT_DISABLED and Vector2i(ginfo["tex_size"]) == Vector2i(int(EntityAPI.PLAY_RECT.size.x), int(EntityAPI.PLAY_RECT.size.y)), "当前生效 single：烘焙总图 %s 整张贴满 rect 1216×520（不平铺, repeat=DISABLED）" % str(ginfo["tex_size"]))
	else:
		check(bool(ginfo["tile"]) and world.texture_repeat == CanvasItem.TEXTURE_REPEAT_ENABLED and Vector2i(ginfo["tex_size"]) == Vector2i(512, 512), "当前生效 tile：占位平铺 + repeat=ENABLED + 512×512 可平铺底图")
	# 换图不改代码：另一分支仍活着 —— ① tile 占位（回退路径）：ground_camp_trampled_512 平铺
	world._ground_tex = JintuArt.tex(JintuArt.TERRAIN_CAMP)
	world.ground_mode = "tile"
	world.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	world.queue_redraw()
	await _frames(2)
	var ginfo_t: Dictionary = world.ground_draw_info()
	check(ginfo_t["mode"] == "tile" and bool(ginfo_t["tile"]) and Vector2i(ginfo_t["tex_size"]) == Vector2i(512, 512) and world.texture_repeat == CanvasItem.TEXTURE_REPEAT_ENABLED, "回退分支 tile（占位 512 平铺）仍可用：tile=true, repeat=ENABLED")
	# ② single 换一张任意总图（内存 ImageTexture，不写盘）→ 整张贴满、不平铺
	var atlas_img := Image.create(1216, 520, false, Image.FORMAT_RGBA8)
	atlas_img.fill(Color(0.30, 0.22, 0.36, 1.0))
	var atlas := ImageTexture.create_from_image(atlas_img)
	world._ground_tex = atlas
	world.ground_mode = "single"
	world.texture_repeat = CanvasItem.TEXTURE_REPEAT_DISABLED
	world.queue_redraw()
	await _frames(2)
	var ginfo2: Dictionary = world.ground_draw_info()
	check(ginfo2["mode"] == "single" and not bool(ginfo2["tile"]) and Vector2i(ginfo2["tex_size"]) == Vector2i(1216, 520) and world.texture_repeat == CanvasItem.TEXTURE_REPEAT_DISABLED, "single 分支换图（模拟新总图 1216×520，不改代码）：整张贴满 rect、不平铺（tile=false, repeat=DISABLED）")
	world._load_ground_cfg()   # 还原 config 生效值
	world.queue_redraw()
	await _frames(1)
	check(world.ground_draw_info()["mode"] == String(gcfg_d.get("mode", "")) and String(world.ground_draw_info()["tex"]) == String(gcfg_d.get("path", "")), "还原：_load_ground_cfg() 回到 config 值 mode=%s + path=%s" % [String(gcfg_d.get("mode", "")), String(gcfg_d.get("path", ""))])
	var objs: Dictionary = world.get("_objects")
	check(objs.size() == 20, "世界物件 20 个（WP9 批 1 · F-02 保底掉落 8 件后在册）")
	var art_ok := true
	var rad_ok := true
	var n_sprite := 0
	var n_actor := 0
	var n_ao := 0
	for id in objs.keys():
		var o: WorldObject = objs[id] as WorldObject
		if o._shadow != null:
			n_ao += 1
		if o.subkind == "threat":
			if o._actor == null:
				art_ok = false
			else:
				n_actor += 1
		else:
			if o._sprite == null or o._sprite.texture == null:
				art_ok = false
			else:
				n_sprite += 1
		var er := 0.0
		match o.subkind:
			"tree": er = 26.0
			"rock": er = 24.0
			"grass": er = 18.0
			"threat": er = 20.0
			_: er = 15.0
		if not is_equal_approx(o.get_hit_radius(), er) or not is_equal_approx(o.hit_radius, er):
			rad_ok = false
		if o._sprite != null and o._sprite.show_behind_parent == false:
			art_ok = false
		if o._actor != null and o._actor.show_behind_parent == false:
			art_ok = false
	check(art_ok and n_sprite == 19 and n_actor == 1 and n_ao == 20, "20 物件：19 Sprite + 1 腐犬 sheet + 20 接地 AO；sprite/actor 均 show_behind_parent（文字在上层）")
	check(rad_ok, "hit_radius 未动：tree26 / rock24 / grass18 / threat20 / item15")
	# 树变体：tree_01→a_tall、02→b_wide、03→c_cluster、04→a_tall
	var tv := [String((objs["tree_01"] as WorldObject)._sprite.texture.resource_path.get_file()), String((objs["tree_02"] as WorldObject)._sprite.texture.resource_path.get_file()), String((objs["tree_03"] as WorldObject)._sprite.texture.resource_path.get_file()), String((objs["tree_04"] as WorldObject)._sprite.texture.resource_path.get_file())]
	check(tv == ["tree_a_tall_96x144.png", "tree_b_wide_96x144.png", "tree_c_cluster_96x144.png", "tree_a_tall_96x144.png"], "tree_01..04 贴图变体 = a/b/c/a：%s" % str(tv))
	# 玩家 / 搭子
	check(player._actor != null and partner._actor != null and player._shadow != null and partner._shadow != null, "玩家 / 搭子 sheet + AO 已挂")
	check(player._actor.cur_anim == "idle" and partner._actor.cur_anim == "idle" and player._actor.show_behind_parent, "玩家 / 搭子初始 idle，sheet 在 _draw 文字之下")
	# 玩家攻击动作：set_action(attack) → sheet 播 attack，到期回 idle
	player.set_action("attack", "threat_01", {})
	await _frames(3)
	check(player._actor.cur_anim == "attack", "玩家 set_action(attack) → sheet 播 attack（cur=%s）" % player._actor.cur_anim)
	await _wait(520)
	check(player._actor.cur_anim == "idle" and player._actor.base_anim == "idle", "玩家 attack 播完 (420 ms) 回 idle")
	player.clear_action()
	# 玩家移动→walk：真实按住 D 键 200 ms
	var evd := InputEventKey.new()
	evd.physical_keycode = KEY_D
	evd.pressed = true
	Input.parse_input_event(evd)
	await _wait(180)
	check(player._actor.base_anim == "walk", "玩家按住 D 键 → base_anim=walk（实际 %s）" % player._actor.base_anim)
	var evd2 := InputEventKey.new()
	evd2.physical_keycode = KEY_D
	evd2.pressed = false
	Input.parse_input_event(evd2)
	await _wait(120)
	check(player._actor.base_anim == "idle", "松开 D 键 → base_anim 回 idle")
	# 搭子宏 → base
	partner.set_macro("M_GATHER")
	await _frames(3)
	check(partner._actor.base_anim == "gather", "搭子 M_GATHER → base_anim=gather")
	partner.set_macro("M_FOLLOW")
	await _frames(3)
	# 搭子沉默姿态 work：_process 里对 sprite 位置做抖动（不改 pos）
	var pos0 := partner.pos
	partner.set_silence_pose("work", 400)
	await _wait(120)
	var dy: float = partner._actor.position.y - partner._actor_base_y
	check(absf(dy) > 0.01 and absf(dy) <= 2.001 and partner.pos == pos0, "沉默姿态 work：sprite y 偏移 %.2f px（|dy|≤2），逻辑 pos 不变" % dy)
	check(partner.get_silence_pose() == "work", "get_silence_pose() 仍返回 work（行为断言不变）")
	await _wait(350)
	# 腐犬受击：apply_attack → hit 帧 + 提亮 → 复位
	var before_hp := (objs["threat_01"] as WorldObject).hp
	var r_att: Dictionary = world.apply_attack("threat_01", 30.0)
	await _frames(2)
	var th: WorldObject = objs["threat_01"] as WorldObject
	check(bool(r_att.get("ok", false)) and is_equal_approx(float(th.hp), before_hp - 30.0), "apply_attack 腐犬：hp %.0f→%.0f" % [before_hp, th.hp])
	check(th._actor.cur_anim == "hit" and th._actor.modulate != Color.WHITE, "腐犬受击 → play_once(hit) + 提亮（cur=%s）" % th._actor.cur_anim)
	await _wait(420)
	check(th._actor.cur_anim == "idle" and th._actor.modulate == Color.WHITE, "腐犬受击 260 ms 后回 idle、modulate 复位")
	# 资源受击：sprite 提亮 + 160 ms 后复位
	var g1: WorldObject = objs["grass_01"] as WorldObject
	var r_int: Dictionary = world.apply_interact("grass_01", 1)
	check(bool(r_int.get("ok", false)) and g1._sprite.modulate != Color.WHITE, "apply_interact grass_01 → sprite 提亮")
	await _wait(220)
	check(g1._sprite.modulate == Color.WHITE, "资源受击 160 ms 后 modulate 复位")
	# HUD 快捷栏：5 个材料图标 + 标签文案/槽数不变
	var icon_n := 0
	var icon_keys: Array = []
	for s in hud._hotbar_slots:
		var ic := (s["panel"] as Panel).get_node_or_null("Icon")
		if ic != null:
			icon_n += 1
			icon_keys.append(String(s["key"]))
	check(icon_n == 5 and icon_keys == ["berry", "wood", "grass", "stone", "flint"], "HUD 快捷栏 5 个材料图标：%s" % str(icon_keys))
	check(hud.get_hotbar_slot_count() == 8 and hud.hotbar_label("wood") == "菌材" and hud.hotbar_label("grass") == "菌丝", "HUD 槽数 8 与文案不变（hotbar_label(wood)=%s / grass=%s）" % [hud.hotbar_label("wood"), hud.hotbar_label("grass")])

	# ============================================================ 证据
	if ev_dir != "":
		DirAccess.make_dir_recursive_absolute(ev_dir)
		var f := FileAccess.open(ev_dir.path_join("wp9a_art_test.json"), FileAccess.WRITE)
		f.store_string(JSON.stringify({
			"passes": passes, "fails": fails,
			"old_direction_scan": {"files_scanned": scan_files, "tokens": tokens, "hits": scan_hits, "hit_count": scan_hits.size()},
			"assets_dirs": asset_dirs,
			"fit_prop": fit_log,
			"scene": {"objects": objs.size(), "sprites": n_sprite, "actors": n_actor, "ao": n_ao, "y_sort": true, "hud_icons": icon_n},
		}, "  ", false))
		f.close()

	print("== WP9a ART TEST: %s（PASS %d / FAIL %d）==" % ["PASS" if fails.is_empty() else "FAIL", passes, fails.size()])
	if not fails.is_empty():
		print("FAILED: " + ", ".join(fails))
	quit(0 if fails.is_empty() else 1)