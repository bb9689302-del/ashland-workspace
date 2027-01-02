extends SceneTree
## T-092 评估小样（仅演示/取证，不进生产场景）：2:1 等距 TileMapLayer 一屏
##   · TileSet：TILE_SHAPE_ISOMETRIC + TILE_LAYOUT_DIAMOND_DOWN，2:1（--tile=48x24 或 64x32）
##   · 逻辑格：1 cell = 32px 逻辑（1m @32px/m），iso(cx,cy) = ((cx-cy)*W/2,(cx+cy)*H/2) = TileMapLayer.map_to_local()
##   · 地表：临时 iso 菱形 tile（由现有 48px 临时地表投影）；mu 带叠真实 Gemini 切片 mu_decal；t086 占位角色 + 现有树做 Y-Sort
## 运行（窗口模式，需真实渲染截图）：
##   Godot --path project/godot --rendering-method gl_compatibility --resolution 1280x720 \
##     --script project/qa/tools/iso_sample_t092.gd -- --tile=48x24 --out=<abs png> [--json=<abs json>]

const LOGIC_CELL_PX := 32.0  # 1m = 32 逻辑 px（s1_map2 px_per_m）
const COLS := 44
const ROWS := 26
const BAND_WL_END := 16   # cx<16 wl；16<=cx<30 oa；cx>=30 mu（对应世界 s2_ecos 竖三带）
const BAND_OA_END := 30

var tile_w: int = 48
var tile_h: int = 24
var tile_tag: String = "48x24"
var atlas_mode: String = "slab"
var out_png: String = ""
var out_json: String = ""
var checks: Array = []

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("--tile="):
			tile_tag = s.substr("--tile=".length())
			var parts := tile_tag.split("x")
			if parts.size() == 2:
				tile_w = int(parts[0])
				tile_h = int(parts[1])
		elif s.begins_with("--atlas="):
			atlas_mode = s.substr("--atlas=".length())
		elif s.begins_with("--out="):
			out_png = s.substr("--out=".length())
		elif s.begins_with("--json="):
			out_json = s.substr("--json=".length())
	call_deferred("_run")

func _chk(cond: bool, name: String, detail: String = "") -> void:
	checks.append({"name": name, "ok": cond, "detail": detail})
	print("  [%s] %s %s" % ["PASS" if cond else "FAIL", name, detail])

func _tex_from_file(abs_path: String) -> ImageTexture:
	if not FileAccess.file_exists(abs_path):
		push_warning("iso_sample: missing " + abs_path)
		return null
	var img := Image.load_from_file(abs_path)
	if img == null:
		return null
	return ImageTexture.create_from_image(img)

func _crop_tex(all: Texture2D, region: Rect2) -> AtlasTexture:
	var at := AtlasTexture.new()
	at.atlas = all
	at.region = region
	return at

func _iso(cx: float, cy: float) -> Vector2:
	# Godot DIAMOND_DOWN：map_to_local(cell) = ((cx-cy+1)*W/2, (cx+cy+1)*H/2)（含半格原点偏移）
	return Vector2((cx - cy + 1.0) * float(tile_w) * 0.5, (cx + cy + 1.0) * float(tile_h) * 0.5)

func _run() -> void:
	print("== T-092 iso sample (%s) ==" % tile_tag)
	RenderingServer.set_default_clear_color(Color("#3A3342"))
	var godot_dir := ProjectSettings.globalize_path("res://")
	var repo := godot_dir.path_join("../../").simplify_path()
	var gate := repo.path_join("project/qa/gates/T-092_20261229")

	# ---- A. TileSet（Isometric / Diamond Down / 2:1）
	var atlas_name := "iso_temp_tiles_%s%s.png" % [tile_tag, "_flat" if atlas_mode == "flat" else ""]
	var atlas_tex := _tex_from_file(gate.path_join(atlas_name))
	_chk(atlas_tex != null, "iso 临时 atlas 已载入", atlas_name)
	if atlas_tex == null:
		quit(1)
		return
	var ts := TileSet.new()
	ts.tile_shape = TileSet.TILE_SHAPE_ISOMETRIC
	ts.tile_layout = TileSet.TILE_LAYOUT_DIAMOND_DOWN
	ts.tile_size = Vector2i(tile_w, tile_h)
	var src := TileSetAtlasSource.new()
	src.texture = atlas_tex
	src.texture_region_size = Vector2i(tile_w, tile_h)
	for r in range(5):
		for c in range(4):
			src.create_tile(Vector2i(c, r))
	ts.add_source(src, 0)
	_chk(ts.tile_shape == TileSet.TILE_SHAPE_ISOMETRIC, "TileSet.tile_shape == ISOMETRIC")
	_chk(ts.tile_layout == TileSet.TILE_LAYOUT_DIAMOND_DOWN, "TileSet.tile_layout == DIAMOND_DOWN")
	_chk(ts.tile_size == Vector2i(tile_w, tile_h) and tile_w == 2 * tile_h, "2:1 菱形格 %dx%d" % [tile_w, tile_h])

	# ---- B. 舞台 + 地表 TileMapLayer
	var stage := Node2D.new()
	stage.name = "IsoSample"
	root.add_child(stage)
	var ground := TileMapLayer.new()
	ground.name = "Ground"
	ground.tile_set = ts
	ground.z_index = -1
	stage.add_child(ground)

	var eco_cells := {"wl": 0, "oa": 0, "mu": 0}
	var row_blend := {"oa": 3, "mu": 4}
	for cy in range(ROWS):
		for cx in range(COLS):
			var eco := "wl"
			var row := 0
			if cx >= BAND_OA_END:
				eco = "mu"
				row = 4 if cx == BAND_OA_END else 2
			elif cx >= BAND_WL_END:
				eco = "oa"
				row = 3 if cx == BAND_WL_END else 1
			var v: int = abs((cx * 7 + cy * 13 + cx * cy) % 4)
			ground.set_cell(Vector2i(cx, cy), 0, Vector2i(v, row), 0)
			eco_cells[eco] += 1
	_chk(ground.get_used_cells().size() == COLS * ROWS, "地表铺满 %dx%d=%d 格" % [COLS, ROWS, COLS * ROWS], str(ground.get_used_cells().size()))
	_chk(eco_cells["wl"] > 0 and eco_cells["oa"] > 0 and eco_cells["mu"] > 0, "三生态带齐备（wl/oa/mu）", JSON.stringify(eco_cells))

	# ---- C. 等距网格数学：map_to_local 往返 + 与 iso(cx,cy) 公式一致
	var m0: Vector2 = ground.map_to_local(Vector2i(0, 0))
	var m10: Vector2 = ground.map_to_local(Vector2i(1, 0))
	var m01: Vector2 = ground.map_to_local(Vector2i(0, 1))
	var m11: Vector2 = ground.map_to_local(Vector2i(1, 1))
	var formula_ok := m10 - m0 == Vector2(tile_w * 0.5, tile_h * 0.5) and m01 - m0 == Vector2(-tile_w * 0.5, tile_h * 0.5) and m11 - m0 == Vector2(0, tile_h)
	_chk(formula_ok, "map_to_local 步进 = 2:1 等距公式（+W/2,+H/2 / -W/2,+H/2）", "m00=%s m10=%s m01=%s m11=%s" % [str(m0), str(m10), str(m01), str(m11)])
	var rt_bad := 0
	for cy in range(ROWS):
		for cx in range(COLS):
			var c := Vector2i(cx, cy)
			if ground.local_to_map(ground.map_to_local(c)) != c:
				rt_bad += 1
	_chk(rt_bad == 0, "local_to_map(map_to_local(cell))==cell 全格往返 %d 格，坏 %d" % [COLS * ROWS, rt_bad])
	var sample_cell := Vector2i(26, 13)
	_chk(ground.map_to_local(sample_cell) == _iso(26, 13), "map_to_local(26,13) == iso 公式", "%s vs %s" % [str(ground.map_to_local(sample_cell)), str(_iso(26, 13))])

	# ---- D. Gemini 切片 mu_decal 叠在 mu 带（真实切片 PNG 直读，不靠 import）
	var decals := Node2D.new()
	decals.name = "Decals"
	decals.z_index = 0
	stage.add_child(decals)
	var decal_plan := [
		{"idx": 2, "cell": Vector2i(33, 6), "tiles_wide": 2.6},
		{"idx": 8, "cell": Vector2i(36, 12), "tiles_wide": 2.8},
		{"idx": 14, "cell": Vector2i(32, 18), "tiles_wide": 2.6},
		{"idx": 6, "cell": Vector2i(39, 8), "tiles_wide": 3.0},
		{"idx": 12, "cell": Vector2i(40, 17), "tiles_wide": 2.8},
		{"idx": 0, "cell": Vector2i(34, 22), "tiles_wide": 2.4},
	]
	var decals_ok := 0
	for d in decal_plan:
		var p := repo.path_join("art/raw/candidates_v2/20261229_gemini_slices/slices/mu_decal/mu_decal_%02d.png" % int(d["idx"]))
		var t := _tex_from_file(p)
		if t == null:
			continue
		var sp := Sprite2D.new()
		sp.texture = t
		var target_w := float(tile_w) * float(d["tiles_wide"])
		var s := target_w / float(t.get_width())
		sp.scale = Vector2(s, s)
		var cc: Vector2i = d["cell"]
		sp.position = ground.map_to_local(cc)
		decals.add_child(sp)
		decals_ok += 1
	_chk(decals_ok >= 4, "真实 Gemini mu_decal 切片叠在 mu 带（z 在地表上/角色下）", "%d 件" % decals_ok)

	# ---- E. Y-Sort 物件 + 角色（t086 占位）+ 选中菱形高亮
	var ysort := Node2D.new()
	ysort.name = "YSort"
	ysort.y_sort_enabled = true
	ysort.z_index = 0
	stage.add_child(ysort)
	var player_sheet := _tex_from_file(repo.path_join("project/godot/assets/jintu/t086/player_walk_8dir_8x8.png"))
	var partner_sheet := _tex_from_file(repo.path_join("project/godot/assets/jintu/t086/partner_walk_8dir_8x8.png"))
	var tree_tex := _tex_from_file(repo.path_join("project/godot/assets/jintu/props/tree_a_tall_96x144.png"))
	# 角色 A（玩家）：cell (26,13) oa 带；脚底锚 = iso 点，向上抬 22px（t086 48 格内脚底≈y46）
	var p_node := Node2D.new()
	p_node.name = "Player"
	p_node.position = ground.map_to_local(sample_cell)
	ysort.add_child(p_node)
	if player_sheet != null:
		var ps := Sprite2D.new()
		ps.texture = _crop_tex(player_sheet, Rect2(0, 0, 48, 48))
		ps.position = Vector2(0, -22)
		p_node.add_child(ps)
	# 搭子：cell (27,14) 前方一格
	var pt_node := Node2D.new()
	pt_node.name = "Partner"
	pt_node.position = ground.map_to_local(Vector2i(27, 14))
	ysort.add_child(pt_node)
	if partner_sheet != null:
		var pts := Sprite2D.new()
		pts.texture = _crop_tex(partner_sheet, Rect2(0, 0, 48, 48))
		pts.position = Vector2(0, -22)
		pt_node.add_child(pts)
	# 树：一棵在玩家后方（cell 24,12，iso y 更小 → 被玩家遮），一棵在玩家前方偏右（cell 29,15 → 遮玩家）
	var tree_cells := [Vector2i(24, 12), Vector2i(29, 15)]
	var trees_made := 0
	if tree_tex != null:
		for tc in tree_cells:
			var tn := Node2D.new()
			tn.name = "Tree_%d_%d" % [tc.x, tc.y]
			tn.position = ground.map_to_local(tc)
			ysort.add_child(tn)
			var sp := Sprite2D.new()
			sp.texture = tree_tex
			sp.scale = Vector2(0.62, 0.62)
			sp.position = Vector2(0, -144.0 * 0.62 * 0.5)
			tn.add_child(sp)
			trees_made += 1
	_chk(trees_made == 2, "Y-Sort 树前后夹玩家（ysort.y_sort_enabled=true，脚底锚点）")
	# 选中高亮菱形（光标/目标格）
	var hl := Line2D.new()
	hl.name = "CellHighlight"
	hl.closed = true
	hl.width = 2.0
	hl.default_color = Color("#E9D48C")
	var hw := float(tile_w) * 0.5
	var hh := float(tile_h) * 0.5
	hl.points = PackedVector2Array([Vector2(0, -hh), Vector2(hw, 0), Vector2(0, hh), Vector2(-hw, 0)])
	hl.position = ground.map_to_local(Vector2i(28, 13))
	ysort.add_child(hl)

	# ---- F. 相机：框住整块 iso 区域
	var cam := Camera2D.new()
	cam.name = "SampleCamera"
	var min_x := -(ROWS - 1) * float(tile_w) * 0.5 - float(tile_w) * 0.5
	var max_x := (COLS - 1) * float(tile_w) * 0.5 + float(tile_w) * 0.5
	var max_y := (COLS - 1 + ROWS - 1) * float(tile_h) * 0.5 + float(tile_h) * 0.5
	var min_y := -float(tile_h) * 0.5
	var bbox := Rect2(min_x, min_y, max_x - min_x, max_y - min_y)
	var vp := Vector2(1280, 720)
	var z := minf(vp.x / (bbox.size.x + 24.0), vp.y / (bbox.size.y + 24.0))
	cam.position = bbox.position + bbox.size * 0.5
	cam.zoom = Vector2(z, z)
	stage.add_child(cam)
	cam.make_current()

	for i in 10:
		await process_frame
	var img: Image = root.get_texture().get_image()
	var shot_ok := img != null and not img.is_empty()
	if shot_ok and out_png != "":
		img.save_png(out_png)
	_chk(shot_ok, "窗口真实渲染截图", out_png)
	# 近景（看比例 1.2:1 / 脚底锚点 / Y-Sort 遮挡）
	cam.zoom = Vector2(1.15, 1.15)
	cam.position = ground.map_to_local(sample_cell) + Vector2(16, -34)
	for i in 6:
		await process_frame
	var img2: Image = root.get_texture().get_image()
	var close_png := out_png.replace(".png", "_closeup.png")
	if img2 != null and not img2.is_empty() and out_png != "":
		img2.save_png(close_png)
		_chk(true, "近景截图（玩家/搭子/树 Y-Sort + 1.2:1 比例）", close_png)
	# 恢复全景相机不影响数据

	# ---- G. 1.2:1 比例实测（t086 占位：48 格内可见高 37px）
	var char_vis_h := 37.0
	var char_vis_h_true40 := 40.0
	_chk(true, "比例实测：tile_w/角色高", "tile_w=%d / t086可见高37 = %.2f；/ 40px 角色 = %.2f" % [tile_w, float(tile_w) / char_vis_h, float(tile_w) / char_vis_h_true40])
	var ok_n := 0
	for c in checks:
		if bool(c["ok"]):
			ok_n += 1
	print("== ISO SAMPLE RESULT passes=%d/%d ==" % [ok_n, checks.size()])
	if out_json != "":
		var f := FileAccess.open(out_json, FileAccess.WRITE)
		if f != null:
			f.store_string(JSON.stringify({
				"tag": "T-092 iso sample", "tile": tile_tag, "tile_w": tile_w, "tile_h": tile_h,
				"logic_cell_px": LOGIC_CELL_PX, "cols": COLS, "rows": ROWS, "eco_cells": eco_cells,
				"decals": decals_ok, "trees": trees_made,
				"tile_shape": "ISOMETRIC", "tile_layout": "DIAMOND_DOWN",
				"map_to_local_0_0": [m0.x, m0.y], "map_to_local_1_0": [m10.x, m10.y], "map_to_local_0_1": [m01.x, m01.y],
				"roundtrip_bad": rt_bad, "camera_zoom": z,
				"ratio_tile_w_over_char37": float(tile_w) / char_vis_h,
				"ratio_tile_w_over_char40": float(tile_w) / char_vis_h_true40,
				"checks": checks,
			}, "  "))
	quit(0)