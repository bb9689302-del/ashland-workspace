extends SceneTree
## S1-A #1/#2/#5 + S1-B 表现层断言（LAW-1502 批 S1-A；S1-B 四向新表接入）：
##   A 配置表 s1_visual.json（facing/outline/ao/hotbar）；B 四向朝向（行映射/flip/不重置计时/单次动作保持/旧 sheet 回退/腐犬位移定向）；
##   B2 S1-B 四向新表：tex_by_facing 贴图切换、sheet_ready_by_facing 就绪位、down/up idle+walk、side 复用旧表、缺帧回退旧 6×5 表；
##   C 轮廓（配色/明度差≥40%/禁纯黑/常驻材质/悬停·锁定 2px 亮化/不放大命中）+ 脚底 AO（对齐锚点/不随逐帧抖动）；D 快捷栏同键 300ms 二次使用。
## 运行：Godot --headless --path project/godot --script res://tests/s1_visual_test.gd -- --evidence=<dir> [--map-profile=map_v1]

var passes: int = 0
var fails: Array[String] = []
var ev_dir: String = ""
var ev: Dictionary = {}

func check(cond: bool, name: String) -> void:
	if cond:
		passes += 1
		print("  [PASS] " + name)
	else:
		fails.append(name)
		print("  [FAIL] " + name)

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("--evidence="):
			ev_dir = String(a).substr("--evidence=".length())
		if String(a).begins_with("--map-profile="):
			GameTables.set_map_profile(String(a).substr("--map-profile=".length()))
	call_deferred("_run")

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _wait_ms(ms: int) -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < ms:
		await process_frame

func _write_ev() -> void:
	if ev_dir == "":
		return
	DirAccess.make_dir_recursive_absolute(ev_dir)
	var f := FileAccess.open(ev_dir.path_join("s1_visual_test.json"), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"passes": passes, "fails": fails, "ev": ev}, "  ", false))

func key_tap(k: int) -> void:
	for pressed in [true, false]:
		var e := InputEventKey.new()
		e.physical_keycode = k
		e.keycode = k
		e.pressed = pressed
		Input.parse_input_event(e)
		Input.flush_buffered_events()

func _run() -> void:
	print("== S1-A visual test (#1 facing / #2 outline+AO / #5 hotbar double-press) ==")
	var gt := GameTables.get_shared()
	# ---------------- A. 配置表
	print("-- A. 配置表 s1_visual.json")
	check(gt.visual_cfg.has("facing") and gt.visual_cfg.has("outline") and gt.visual_cfg.has("ao") and gt.visual_cfg.has("hotbar"), "s1_visual.json 已载入（facing/outline/ao/hotbar 四段）")
	check(is_equal_approx(gt.visual_num(["facing", "side_ratio"], 0.0), 1.0) and gt.visual_bool(["facing", "flip_left"], false) and gt.visual_bool(["facing", "hold_during_once"], false), "facing 表：side_ratio=1.0 / flip_left=true / hold_during_once=true")
	check(gt.visual_path(["facing", "views", "player"], null) != null and gt.visual_path(["facing", "views", "partner"], null) != null and gt.visual_path(["facing", "views", "threat"], null) != null, "facing.views 三实体（player/partner/threat）行映射位在表")
	check(gt.visual_path(["facing", "views", "player", "rows_by_facing", "down", "idle"], null) != null, "facing.views.player.rows_by_facing.down.idle 行号在表（配置驱动）")
	check(gt.visual_path(["facing", "views", "threat", "rows_by_facing", "side", "move"], null) != null, "腐犬 threat 行映射含 side.move（move 而非 walk）")
	check(gt.visual_num(["outline", "base_px"], 0.0) == 1.0 and gt.visual_num(["outline", "hover_px"], 0.0) == 2.0, "outline：常驻 1px / 悬停·选中 2px")
	check(gt.visual_bool(["outline", "forbid_pure_black"], false) and gt.visual_num(["outline", "min_luma_contrast"], 0.0) >= 0.40, "outline：禁纯黑 + 明度差≥40% 口径在表")
	check(is_equal_approx(gt.visual_num(["hotbar", "double_press_ms"], 0.0), 300.0) and gt.visual_str(["hotbar", "cant_use_text"], "") == "这个不能直接用", "hotbar：double_press_ms=300 + 材料类文案「这个不能直接用」")

	# ---------------- B. 四向朝向（纯单元）
	print("-- B. 四向朝向")
	var sp := JintuActorSprite.new()
	root.add_child(sp)
	sp.setup(JintuArt.SHEET_PLAYER, JintuArt.TARGET_ACTOR_H, "h", 15.0, "player")
	check(sp.view_id == "player" and sp.facing_dir == "down" and not sp.flip_h, "初始朝向 down（不翻）")
	check(sp._row_for("idle") == int((JintuArt.SHEET_PLAYER["rows"]["idle"] as Array)[0]) and sp._row_for("walk") == int((JintuArt.SHEET_PLAYER["rows"]["walk"] as Array)[0]), "新表 down/up 行号与旧 6×5 表一致（idle 0 / walk 1）；side 复用旧表行")
	sp.set_facing(Vector2(1.0, 0.0))
	check(sp.facing_dir == "side" and sp.flip_h == false, "朝右 (1,0) → side 不翻")
	sp.set_facing(Vector2(-1.0, 0.0))
	check(sp.facing_dir == "side" and sp.flip_h == true and sp.facing_flip, "朝左 (-1,0) → side + flip_h（左右镜像）")
	sp.set_facing(Vector2(0.0, -1.0))
	check(sp.facing_dir == "up" and not sp.flip_h, "朝上 (0,-1) → up")
	sp.set_facing(Vector2(0.3, 0.9))
	check(sp.facing_dir == "down", "8 向 (0.3,0.9) 主导轴 y → down")
	sp.set_facing(Vector2(0.9, 0.3))
	check(sp.facing_dir == "side" and not sp.flip_h, "8 向 (0.9,0.3) 主导轴 x → side")
	sp.set_facing(Vector2.ZERO)
	check(sp.facing_dir == "side" and not sp.flip_h, "零向量不改变朝向")
	# 锚点：负偏移镜像仍以脚底中心为轴（anchor.x = cell.x/2）
	var sc: float = sp.scale_s
	var ax: float = float(JintuArt.SHEET_PLAYER["anchor"].x) * sc
	check(absf(sp.position.x + ax) < 0.001, "锚点 x 偏移 = -anchor.x*scale（%.2f），镜像轴过脚底中心（cell.x/2）" % sp.position.x)
	sp.set_facing(Vector2(-1.0, 0.0))
	check(absf(sp.position.x + ax) < 0.001 and sp.flip_h, "flip_h 时 position 不随翻转变（镜像轴仍过脚底中心）")
	# 切向不重置动作计时
	sp._set_anim("walk")
	sp._t = 0.37
	sp._frame = 3
	var t_before: float = sp._t
	var f_before: int = sp._frame
	sp.set_facing(Vector2(0.0, -1.0))
	check(is_equal_approx(sp._t, t_before) and sp._frame == f_before and sp.cur_anim == "walk", "切向不重置动作计时/帧（_t %.2f / _frame %d 保持，无滑步闪帧）" % [sp._t, sp._frame])
	# 单次动作方向保持，播完回 base 取新方向
	sp.set_base("idle")
	sp.set_facing(Vector2(1.0, 0.0))
	sp.play_once("gather", 120)
	sp.set_facing(Vector2(0.0, -1.0))
	check(sp.facing_dir == "side" and sp.cur_anim == "gather" and sp.get_facing_state()["pending_dir"] == "up", "单次动作（gather）期间方向保持 side，新方向 up 存 pending")
	await _wait_ms(200)
	var fs_after: Dictionary = sp.get_facing_state()
	check(sp.facing_dir == "up" and sp.cur_anim == "idle", "单次动作播完 → 回 base idle 并套用 pending 方向 up（实得 dir=%s anim=%s once=%s）" % [sp.facing_dir, sp.cur_anim, str(fs_after["once_active"])])
	# 配置驱动行映射（fake 视角表：side.idle → 行 7）
	sp.view_rows = {"side": {"idle": 7}}
	sp.facing_dir = "side"
	check(sp._row_for("idle") == 7 and sp._row_for("walk") == int((JintuArt.SHEET_PLAYER["rows"]["walk"] as Array)[0]), "配置驱动行映射：rows_by_facing.side.idle=7 → 取行 7；未配的 walk 回退旧行")
	sp.view_rows = {}
	sp.queue_free()

	# ---------------- B2. S1-B 四向新表（贴图/行号/就绪位/缺帧回退）
	print("-- B2. S1-B 四向新表接入")
	# 配置表：player/partner sheet_ready=true、tex_by_facing 指向新表、就绪位；threat 仍 false
	for vid in ["player", "partner"]:
		var pv: Dictionary = gt.visual_path(["facing", "views", vid], {})
		check(bool(pv.get("sheet_ready", false)), "%s sheet_ready=true（S1-B 新表接入）" % vid)
		var tb: Dictionary = pv.get("tex_by_facing", {})
		var sb: Dictionary = pv.get("sheet_ready_by_facing", {})
		var expect_down: String = "player_sheet_down.png" if vid == "player" else "companion_sheet_down.png"
		var expect_up: String = "player_sheet_up.png" if vid == "player" else "companion_sheet_up.png"
		check(String(tb.get("down", "")).ends_with(expect_down) and String(tb.get("up", "")).ends_with(expect_up) and String(tb.get("side", "")) == "", "%s tex_by_facing down/up 指新表、side 空串（复用旧表）" % vid)
		for d in ["down", "up"]:
			var rm: Dictionary = sb.get(d, {})
			check(bool(rm.get("idle", false)) and bool(rm.get("walk", false)) and not bool(rm.get("run", true)) and not bool(rm.get("gather", true)) and not bool(rm.get("attack", true)), "%s %s：idle/walk ready、run/gather/attack 缺帧" % [vid, d])
		var srm: Dictionary = sb.get("side", {})
		check(bool(srm.get("idle", false)) and bool(srm.get("walk", false)) and bool(srm.get("run", false)) and bool(srm.get("gather", false)) and bool(srm.get("attack", false)), "%s side：五动作全 ready（旧 6×5 表）" % vid)
	var tv: Dictionary = gt.visual_path(["facing", "views", "threat"], {})
	check(not bool(tv.get("sheet_ready", false)), "threat 仍 sheet_ready=false（未接入新表）")
	# 素材：4 张新 png 存在且 432×440；cell/anchor 契约
	var new_sheets := [
		"res://assets/jintu/sheets/player_sheet_down.png",
		"res://assets/jintu/sheets/player_sheet_up.png",
		"res://assets/jintu/sheets/companion_sheet_down.png",
		"res://assets/jintu/sheets/companion_sheet_up.png",
	]
	for path in new_sheets:
		var ntex: Texture2D = load(path)
		var nsz: Vector2i = ntex.get_size() if ntex != null else Vector2i.ZERO
		check(ntex != null and nsz.x == 432 and nsz.y == 440, "素材 %s 存在且 432×440" % path.get_file())
	var pc: Vector2 = JintuArt.SHEET_PLAYER["cell"]
	var pan: Vector2 = JintuArt.SHEET_PLAYER["anchor"]
	check(int(pc.x) == 72 and int(pc.y) == 88 and int(pan.x) == 36 and int(pan.y) == 84, "SHEET_PLAYER cell=(72,88) anchor=(36,84)")
	var cc: Vector2 = JintuArt.SHEET_COMPANION["cell"]
	var can: Vector2 = JintuArt.SHEET_COMPANION["anchor"]
	check(int(cc.x) == 72 and int(cc.y) == 88 and int(can.x) == 36 and int(can.y) == 84, "SHEET_COMPANION cell=(72,88) anchor=(36,84)")

	# 纯单元：player 四向贴图 + 行号 + flip
	var sp2 := JintuActorSprite.new()
	root.add_child(sp2)
	sp2.setup(JintuArt.SHEET_PLAYER, JintuArt.TARGET_ACTOR_H, "h", 15.0, "player")
	sp2.set_facing(Vector2(0.0, 1.0))
	var st2: Dictionary = sp2.get_facing_state()
	check(st2["dir"] == "down" and String(st2["tex"]).ends_with("player_sheet_down.png") and int(st2["row"]) == 0 and bool(st2["ready"]) == true, "player down+idle → player_sheet_down.png 行 0（ready）")
	check(not sp2.flip_h, "player down 不 flip_h")
	sp2._set_anim("walk")
	st2 = sp2.get_facing_state()
	check(String(st2["tex"]).ends_with("player_sheet_down.png") and int(st2["row"]) == 1, "player down+walk → player_sheet_down.png 行 1")
	sp2.set_facing(Vector2(0.0, -1.0))
	sp2._set_anim("idle")
	st2 = sp2.get_facing_state()
	check(st2["dir"] == "up" and String(st2["tex"]).ends_with("player_sheet_up.png") and int(st2["row"]) == 0 and not sp2.flip_h, "player up+idle → player_sheet_up.png 行 0（不翻）")
	sp2._set_anim("walk")
	st2 = sp2.get_facing_state()
	check(String(st2["tex"]).ends_with("player_sheet_up.png") and int(st2["row"]) == 1, "player up+walk → player_sheet_up.png 行 1")
	sp2.set_facing(Vector2(1.0, 0.0))
	sp2._set_anim("idle")
	st2 = sp2.get_facing_state()
	check(String(st2["tex"]).ends_with("player_sheet.png") and int(st2["row"]) == 0, "player side+idle → 旧 player_sheet.png 行 0")
	sp2._set_anim("walk")
	st2 = sp2.get_facing_state()
	check(String(st2["tex"]).ends_with("player_sheet.png") and int(st2["row"]) == 1, "player side+walk → 旧 player_sheet.png 行 1")
	sp2.set_facing(Vector2(-1.0, 0.0))
	check(sp2.flip_h == true and String(sp2.get_facing_state()["tex"]).ends_with("player_sheet.png"), "player side 朝左 → flip_h（仍旧表）")
	# 切向不重置计时：down+walk 保持 _t/_frame，切 up 后行 1 / up 表
	sp2.set_facing(Vector2(0.0, 1.0))
	sp2._set_anim("walk")
	sp2._t = 0.37
	sp2._frame = 3
	sp2.set_facing(Vector2(0.0, -1.0))
	st2 = sp2.get_facing_state()
	check(st2["dir"] == "up" and is_equal_approx(sp2._t, 0.37) and sp2._frame == 3 and sp2.cur_anim == "walk" and int(st2["row"]) == 1 and String(st2["tex"]).ends_with("player_sheet_up.png"), "切向不重置计时：down→up 后 _t=0.37/_frame=3/walk 行 1/up 表")
	# 缺帧回退：down 视角 gather/run 不在新表 → 旧 6×5 表行 + 旧贴图；恢复 idle 回 down 新表
	sp2.set_facing(Vector2(0.0, 1.0))
	sp2.set_base("idle")
	sp2.set_base("gather")
	st2 = sp2.get_facing_state()
	check(int(st2["row"]) == 3 and String(st2["tex"]).ends_with("player_sheet.png") and bool(st2["ready"]) == false, "player down+gather 缺帧 → 旧表行 3 + 旧贴图（ready=false）")
	sp2.set_base("run")
	st2 = sp2.get_facing_state()
	check(int(st2["row"]) == 2 and String(st2["tex"]).ends_with("player_sheet.png"), "player down+run 缺帧 → 旧表行 2 + 旧贴图")
	sp2.set_base("idle")
	st2 = sp2.get_facing_state()
	check(String(st2["tex"]).ends_with("player_sheet_down.png") and int(st2["row"]) == 0, "恢复 idle → 回到 down 新表行 0")
	sp2.queue_free()

	# 纯单元：companion 四向映射
	var cp := JintuActorSprite.new()
	root.add_child(cp)
	cp.setup(JintuArt.SHEET_COMPANION, JintuArt.TARGET_ACTOR_H, "h", 15.0, "partner")
	cp.set_facing(Vector2(0.0, 1.0))
	var cst: Dictionary = cp.get_facing_state()
	check(String(cst["tex"]).ends_with("companion_sheet_down.png") and int(cst["row"]) == 0, "companion down+idle → companion_sheet_down.png 行 0")
	cp._set_anim("walk")
	cst = cp.get_facing_state()
	check(String(cst["tex"]).ends_with("companion_sheet_down.png") and int(cst["row"]) == 1, "companion down+walk → 行 1")
	cp.set_facing(Vector2(0.0, -1.0))
	cp._set_anim("idle")
	cst = cp.get_facing_state()
	check(String(cst["tex"]).ends_with("companion_sheet_up.png") and int(cst["row"]) == 0, "companion up+idle → companion_sheet_up.png 行 0")
	cp._set_anim("walk")
	cst = cp.get_facing_state()
	check(String(cst["tex"]).ends_with("companion_sheet_up.png") and int(cst["row"]) == 1, "companion up+walk → 行 1")
	cp.set_facing(Vector2(1.0, 0.0))
	cp._set_anim("idle")
	cst = cp.get_facing_state()
	check(String(cst["tex"]).ends_with("companion_sheet.png") and int(cst["row"]) == 0, "companion side+idle → 旧 companion_sheet.png 行 0")
	cp.set_facing(Vector2(-1.0, 0.0))
	check(cp.flip_h, "companion side 朝左 → flip_h")
	cp.queue_free()

	# ---------------- main 场景：玩家/搭子/腐犬
	var scene: PackedScene = load("res://scenes/main.tscn")
	var main: Node = scene.instantiate()
	root.add_child(main)
	await _frames(3)
	var api: EntityAPI = main.get_node("EntityAPI")
	var world: GameWorld = main.get_node("World")
	var player: PlayerEntity = main.get_node("Entities/Player")
	var partner: PartnerEntity = main.get_node("Entities/Partner")
	var il: InputMapLayer = main.input_layer
	var hud: S0Hud = main.get_node("HUD")
	var ho: HoverOutline = main.hover_outline
	var pa: JintuActorSprite = player._actor
	var ca: JintuActorSprite = partner._actor
	check(pa != null and ca != null and pa.view_id == "player" and ca.view_id == "partner", "玩家/搭子 actor 启用朝向 view=player/partner")
	player.facing = Vector2(-1.0, 0.0)
	partner.facing = Vector2(0.0, -1.0)
	await _frames(2)
	var p_d8: bool = bool(pa.get_facing_state().get("dirs8_active", false))
	var c_d8: bool = bool(ca.get_facing_state().get("dirs8_active", false))
	if p_d8:
		check(pa.facing_dir8 == "w" and not pa.flip_h, "玩家朝左 → 8向 w（真8向不翻转；实得 %s）" % pa.facing_dir8)
	else:
		check(pa.facing_dir == "side" and pa.flip_h, "玩家朝左 → side + flip_h（实得 %s flip=%s）" % [pa.facing_dir, str(pa.flip_h)])
	if c_d8:
		check(ca.facing_dir8 == "n" and not ca.flip_h, "搭子朝上 → 8向 n（实得 %s）" % ca.facing_dir8)
	else:
		check(ca.facing_dir == "up" and not ca.flip_h, "搭子朝上 → up（实得 %s）" % ca.facing_dir)
	player.facing = Vector2(0.0, 1.0)
	await _frames(2)
	var pa_st: Dictionary = pa.get_facing_state()
	if p_d8:
		check(pa.facing_dir8 == "s" and pa.facing_dir == "down", "main：玩家朝下 → down/8向 s")
		check(String(pa_st["tex"]).contains("player_walk_8dir") and String(pa_st.get("mode", "")) == "idle_hold" and pa_st["anim"] == "idle", "main：玩家朝下 → 8向 walk 帧0 idle（桥接表）")
	else:
		check(pa.facing_dir == "down", "玩家朝下 → down")
		check(String(pa_st["tex"]).ends_with("player_sheet_down.png") and int(pa_st["row"]) == 0 and pa_st["anim"] == "idle", "main：玩家朝下 → state tex=player_sheet_down.png 行 0（idle）")
	var ca_st: Dictionary = ca.get_facing_state()
	if c_d8:
		check(String(ca_st["tex"]).contains("partner_walk_8dir") and String(ca_st.get("mode", "")) == "idle_hold" and String(ca_st.get("dir8", "")) == "n", "main：搭子朝上 → 8向 n walk 帧0 idle（桥接表）")
	else:
		check(String(ca_st["tex"]).ends_with("companion_sheet_up.png") and int(ca_st["row"]) == 0 and ca_st["anim"] == "idle", "main：搭子朝上 → state tex=companion_sheet_up.png 行 0（idle）")
	# 腐犬：位移定向
	var hound := WorldObject.new()
	hound.setup_entity("threat_s1v", "threat", Vector2(400.0, 400.0))
	hound.configure("threat", 0, 30.0)
	main.get_node("World").add_child(hound)
	await _frames(2)
	var ha: JintuActorSprite = hound._actor
	check(ha != null and ha.view_id == "threat", "腐犬 WorldObject actor 启用朝向 view=threat")
	var dir0: String = ha.facing_dir
	hound.pos = hound.pos + Vector2(0.0, -12.0)
	await _frames(2)
	check(dir0 == "down" or dir0 == "up", "腐犬初始朝向在 leg 内（%s）" % dir0)
	check(ha.facing_dir == "up" and not ha.flip_h, "腐犬向上位移 → up（实得 %s）" % ha.facing_dir)
	hound.pos = hound.pos + Vector2(10.0, 2.0)
	await _frames(2)
	check(ha.facing_dir == "side" and not ha.flip_h, "腐犬向右移 → side")
	hound.pos = hound.pos + Vector2(-20.0, 0.0)
	await _frames(2)
	check(ha.facing_dir == "side" and ha.flip_h, "腐犬向左移 → side + flip_h")

	# ---------------- C. 轮廓 + AO
	print("-- C. 轮廓 + 接触 AO")
	var bg := gt.visual_color_hex(["outline", "bg_ref"], "#3A3342")
	var want_cols := {"player": "#FFE9C4", "partner": "#FFB25C", "threat": null, "resource": "#E9D48C", "campfire": "#A79BB5"}
	for k in want_cols.keys():
		var c: Color = OutlineFx.outline_color_for(k)
		var hex_want: String = String(want_cols[k]) if want_cols[k] != null else gt.visual_str(["outline", "colors", OutlineFx.class_of(k)], "")
		var exp: Color = Color.html(hex_want)
		var con: float = OutlineFx.rel_luma_contrast(c, bg)
		check(c.is_equal_approx(exp) and not OutlineFx.is_pure_black(c) and con >= 0.40, "轮廓色 %s=%s（%s）非纯黑，与地表 %s 明度差 %.2f ≥0.40" % [k, "#" + c.to_html(false), hex_want, gt.visual_str(["outline", "bg_ref"], ""), con])
	check(OutlineFx.class_of("threat") == "hostile" and OutlineFx.class_of("player") == "player" and OutlineFx.class_of("partner") == "partner" and OutlineFx.class_of("tree") == "resource" and OutlineFx.class_of("campfire") == "building", "outline.kinds：threat→hostile / tree→resource / campfire→building")
	var pm: ShaderMaterial = pa.material as ShaderMaterial
	check(pm != null and pm.shader != null and pm.shader.resource_path.ends_with("actor_outline.gdshader"), "玩家 actor 挂统一轮廓 shader（actor_outline.gdshader）")
	check((ca.material as ShaderMaterial) != null and (ha.material as ShaderMaterial) != null, "搭子/腐犬 actor 均挂轮廓 shader")
	check(float(pm.get_shader_parameter("outline_alpha")) > 0.5 and float(pm.get_shader_parameter("base_px")) >= 1.0 and float(pm.get_shader_parameter("hover_px")) >= float(pm.get_shader_parameter("base_px")), "shader 参数由表注入：base_px=%.2f ≥1 / hover_px=%.2f ≥ base（texel）" % [float(pm.get_shader_parameter("base_px")), float(pm.get_shader_parameter("hover_px"))])
	var res_kids: Array = []
	for ch in world.get_children():
		if ch is WorldObject and (ch as WorldObject).entity_kind == "resource" and (ch as WorldObject)._sprite != null:
			res_kids.append(ch)
	check(res_kids.size() >= 1, "世界存在带贴图的资源物（%d 个）" % res_kids.size())
	var res: WorldObject = res_kids[0]
	check((res._sprite.material as ShaderMaterial) != null, "资源物 Sprite 挂轮廓 shader（%s）" % res.id)
	var r0 := float(res.get_hit_radius())
	check(not res.get_outline_state()["highlight"], "默认无悬停亮化（highlight=false）")
	ho.set_state(res, null, res.pos)
	check(res.get_outline_state()["highlight"] == true and OutlineFx.get_highlight(res._sprite), "悬停 → 资源 2px 亮化挂上（highlight=true）")
	check(is_equal_approx(float(res.get_hit_radius()), r0), "描边不放大命中：hit_radius 不变（%.1f）" % r0)
	var pick_out: Entity = api.pick_at(res.pos + Vector2(r0 + 2.0, 0.0), 0.0, ["resource"])
	check(pick_out != res, "描边外 2px 点击不命中该资源（pick_at 只按 hit_radius）")
	ho.set_state(null, res, res.pos)
	check(res.get_outline_state()["highlight"] == true, "锁定 → 2px 亮化保持（highlight=true）")
	ho.set_state(null, null, Vector2.ZERO)
	check(res.get_outline_state()["highlight"] == false, "悬停/锁定全清 → 亮化熄灭（不回退常驻 1px 材质）")
	check((res._sprite.material as ShaderMaterial) != null, "亮化熄灭后常驻轮廓材质仍在")
	# AO（脚底接触锚点）
	var pfeet := float(JintuArt.FEET_OFF.get("player", 15.0))
	check(player._shadow != null and player._shadow.texture != null, "玩家 AO 贴图（shadow_soft）在位")
	var want_ao_w: float = gt.visual_num(["ao", "width_px", "player"], 0.0)
	var ao_ur := JintuArt.used_rect(player._shadow.texture)
	var cur_ao_w: float = player._shadow.scale.x * float(ao_ur.size.x)
	check(absf(cur_ao_w - want_ao_w) < 2.0, "玩家 AO 可见宽读表 %.0f px（实得 %.1f = used_rect.宽×scale）" % [want_ao_w, cur_ao_w])
	var ao_cy: float = float(ao_ur.position.y) + float(ao_ur.size.y) * 0.5
	var ao_center_y: float = player._shadow.position.y + ao_cy * player._shadow.scale.y
	var ao_y_tol: float = gt.visual_num(["ao", "y_offset_px"], 1.0)
	check(absf(ao_center_y - (pfeet + ao_y_tol)) < 1.0, "AO 中心 y=%.2f 对齐脚底 anchor（feet %.2f + 贴地 %.0f）不悬浮" % [ao_center_y, pfeet, ao_y_tol])
	var ao_pos0: Vector2 = player._shadow.position
	var ao_sc0: Vector2 = player._shadow.scale
	player._actor.set_base("walk")
	await _wait_ms(350)
	await _frames(2)
	check(player._shadow.position == ao_pos0 and player._shadow.scale == ao_sc0, "AO 不随逐帧 bbox 抖动（0.35s 动画后 pos/scale 不变）")

	# ---------------- D. 快捷栏同键 300ms 二次使用
	print("-- D. 快捷栏同键二次使用（#5）")
	world.bag["berry"] = 3
	world.bag["torch"] = 1
	il.reset_state()
	await _frames(1)
	key_tap(KEY_3)
	check(il.get_selected_hotbar() == 2 and String(il.get_last_command().get("verb", "")) == "select" and not il.is_eating(), "首次 KEY_3：同帧选中 孢果（select，零延迟，未进食）")
	key_tap(KEY_3)
	check(il.is_eating() and il.get_eat_state()["item"] == "berry" and String(il.get_last_command().get("kind", "")) == "eat", "300ms 内同键二次：对自身使用 → 吃 孢果（eat_start）")
	il._cancel_eat("test")
	key_tap(KEY_5)
	check(il.get_selected_hotbar() == 4 and String(il.get_last_command().get("verb", "")) == "select", "首次 KEY_5：选中 菌丝（材料）")
	key_tap(KEY_5)
	var lc_mat: Dictionary = il.get_last_command()
	check(String(lc_mat.get("kind", "")) == "hotbar_use" and not bool(lc_mat.get("ok", true)) and String(lc_mat.get("text", "")) == "这个不能直接用", "材料类同键二次 → 「这个不能直接用」（实得「%s」）" % String(lc_mat.get("text", "")))
	key_tap(KEY_1)
	check(il.get_selected_hotbar() == 0 and il.is_torch_held() and String(il.get_last_command().get("verb", "")) == "select", "首次 KEY_1：选中火把并持握（select）")
	key_tap(KEY_1)
	check(String(il.get_last_command().get("verb", "")) == "hold" and bool(il.get_last_command().get("ok", false)) and String(il.get_last_command().get("text", "")) == "火把已持握", "火把同键二次 → 持握确认「火把已持握」")
	await _wait_ms(360)
	key_tap(KEY_1)
	check(String(il.get_last_command().get("verb", "")) == "select", "超过 300ms 后同键 → 只是重新选中（不触发自身使用）")
	key_tap(KEY_6)
	key_tap(KEY_6)
	check(String(il.get_last_command().get("text", "")) == "这个不能直接用", "材料类（焦壳岩）同键二次 → 「这个不能直接用」")
	ev = {"hotbar_self_use": il.get_hotbar_self_use_log().duplicate(true), "ao_player_w": cur_ao_w, "outline_px": [float(pm.get_shader_parameter("base_px")), float(pm.get_shader_parameter("hover_px"))]}
	il.reset_state()
	main.queue_free()
	await _frames(2)
	print("== S1-A VISUAL: %s（PASS %d / FAIL %d）==" % ["PASS" if fails.is_empty() else "FAIL", passes, fails.size()])
	_write_ev()
	quit(0 if fails.is_empty() else 1)