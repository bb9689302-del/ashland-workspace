extends SceneTree
## T-100 玩家八向静态真件入库断言（方案 2：数据登记，未接运行时 anims）。
## 校验：静态 sheet 尺寸 48×384、8 行非空、透明底；row_order 映射；配置字段诚实标注；
## 既有 bridge walk/attack 表未动；7 搭子 profile 仍 bridge。既有断言不在本文件改。
## 运行：godot --headless --path project/godot --script res://tests/s2_player_dir8_static_test.gd -- --evidence=<dir>

var passes: int = 0
var fails: Array[String] = []
var ev_dir: String = ""
var ev: Dictionary = {}

const STATIC_SHEET := "res://assets/jintu/dir8/player/player_stand_8dir_1f.png"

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
	call_deferred("_run")

func _run() -> void:
	print("== T-100 player dir8 static ==")
	var tbl := GameTables.get_shared()
	var pl: Dictionary = tbl.actor_dir8_profile("player")
	check(not pl.is_empty(), "P1 player profile 存在")

	# ---- 静态 sheet 几何 / 透明底 ----
	var tex: Texture2D = JintuArt.tex(STATIC_SHEET)
	check(tex != null, "P2 静态 sheet 贴图可加载（" + STATIC_SHEET + "）")
	var img: Image = null
	if tex != null:
		img = tex.get_image()
	if img != null:
		var sz := img.get_size()
		check(sz.x == 48 and sz.y == 384, "P3 sheet 尺寸 48×384（实测 %d×%d）" % [sz.x, sz.y])
		# 四角透明
		var corners := [Vector2i(0, 0), Vector2i(47, 0), Vector2i(0, 383), Vector2i(47, 383)]
		var corner_ok := true
		for c in corners:
			if img.get_pixel(c.x, c.y).a != 0.0:
				corner_ok = false
		check(corner_ok, "P4 四角透明（无黑底残留）")
		# 8 行各自非空（每行有 alpha>0 像素）
		var rows_ok := true
		for i in 8:
			var row_has := false
			for y in range(i * 48, i * 48 + 48):
				for x in range(0, 48):
					if img.get_pixel(x, y).a > 0.05:
						row_has = true
						break
				if row_has:
					break
			if not row_has:
				rows_ok = false
		check(rows_ok, "P5 8 行均含可见帧（无空行）")

	# ---- 配置诚实标注 ----
	check(int(pl.get("static_frames", 0)) == 1, "P6 static_frames=1（不伪造 walk 多帧）")
	var sdirs: Array = pl.get("static_dirs", [])
	check(sdirs.size() == 8, "P7 static_dirs 覆盖 8 方向（%d）" % sdirs.size())
	check(bool(pl.get("static_final", true)) == false, "P8 static_final=false（未最终置位）")
	check(_near(float(pl.get("static_target_h_px", 0.0)), 40.0), "P9 静态目标高 40px")
	check(String(pl.get("status", "")).contains("bridge"), "P10 player status 仍含 bridge（walk 未替换）")
	check(String(tbl.actor_dir8_status()).contains("bridge"), "P11 顶层 art_status 仍含 bridge")
	check(bool(pl.get("final", true)) == false, "P12 player final=false")

	# ---- 既有 bridge anims 未动 ----
	var an: Dictionary = (pl.get("dirs8", {}) as Dictionary).get("anims", {})
	var walk: Dictionary = an.get("walk", {})
	var attack: Dictionary = an.get("attack", {})
	check(int(walk.get("frames", 0)) == 8 and String(walk.get("tex", "")).contains("player_walk_8dir"), "P13 walk 仍 bridge 8 帧（tex 未换）")
	check(int(attack.get("frames", 0)) == 6, "P14 attack 仍 6 帧")
	check(not an.has("stand") and not an.has("idle"), "P15 未在 anims 新增被运行时消费的静态动作")

	# ---- 7 搭子 profile 仍 bridge ----
	var skin_ids: Array = []
	for sid in (tbl.skins_cfg.get("skins", {}) as Dictionary).keys():
		skin_ids.append(String(sid))
	var skins_ok := true
	for sid in skin_ids:
		var sp: Dictionary = tbl.actor_dir8_for_skin(sid)
		if not String(sp.get("status", "")).contains("bridge") or bool(sp.get("final", true)) != false:
			skins_ok = false
	check(skins_ok and skin_ids.size() == 7, "P16 7 搭子 profile 仍 bridge/final=false（%d）" % skin_ids.size())

	ev["static_sheet"] = STATIC_SHEET
	ev["player"] = pl
	_write_ev()
	print("== T-100 player dir8 static: PASS %d / FAIL %d ==" % [passes, fails.size()])
	quit(0 if fails.is_empty() else 1)

func _near(a: float, b: float, tol: float = 0.01) -> bool:
	return absf(a - b) <= tol

func _write_ev() -> void:
	if ev_dir == "":
		return
	DirAccess.make_dir_recursive_absolute(ev_dir)
	var f := FileAccess.open(ev_dir.path_join("s2_player_dir8_static_test.json"), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"passes": passes, "fails": fails, "ev": ev}, "  "))
		f.close()
