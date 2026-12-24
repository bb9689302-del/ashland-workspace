class_name JintuActorSprite
extends Sprite2D
## WP9a：v2 白名单角色 sheet 播放器（帧格/锚点按 art_wp9a_vertical_slice_map §3）。
## 每实体一个固定 scale（setup 时以首帧 idle f0 的 alpha bbox 定），不按每帧 bbox 缩放 → 不抖锚。
## 只改渲染：实体逻辑 pos / hit_radius / 行为断言一律不动。
##
## S1-A #1（LAW-1502）：朝向 → 行 + flip_h（配置驱动，读 project/config/s1_visual.json::facing）
##  - 8 向输入 → 三视角 down/up/side + 左右镜像（side 默认朝右，facing.x<0 且 flip_left → flip_h）。
##  - 视角行表：facing.views.<id>.rows_by_facing.<dir>.<anim> = 行号；表缺/素材未到位（sheet_ready=false 时行表=旧 6×5 行）→ 回退 rows[anim] 旧行为。
##  - 单次动作（gather/attack/hit）期间方向保持（hold_during_once），播完回 base_anim 时再取新方向；切向不重置动作计时（_t/_frame 原样）→ 不滑步不闪帧。
##  - 锚点：cell 内锚 x = cell.x/2（36/32），flip_h 以脚底中心为轴镜像；负偏移 position 不随 flip 变。

const FPS := {"idle": 5.0, "walk": 9.0, "run": 12.0, "gather": 8.0, "attack": 10.0, "move": 9.0, "hit": 10.0, "death": 8.0}

var sheet_def: Dictionary = {}
var base_anim: String = "idle"
var cur_anim: String = "idle"
var scale_s: float = 1.0

## S1-A #1：朝向（view_id 空 = 不启用朝向；老调用方 4 参 setup 行为与旧版一致）
var view_id: String = ""
var facing_dir: String = "down"
var facing_flip: bool = false
var view_rows: Dictionary = {}
## S1-B：每视角贴图路径（dir → res:// 路径；空串/缺省 = 用 base 旧表）与各视角动作就绪位（dir → anim → bool）
var view_tex_by_facing: Dictionary = {}
var view_ready: Dictionary = {}
## 当前生效贴图路径（base 旧表或视角新表）
var cur_tex_path: String = ""
var flip_left: bool = true
var side_ratio: float = 1.0
var hold_during_once: bool = true

var _frame: int = 0
var _t: float = 0.0
var _once_ms: int = 0

## measure："h" 按可见高定缩放（玩家/搭子 48px）；"w" 按可见宽定缩放（腐犬体长 46px）
## feet_off：美术脚底锚点相对逻辑 pos 的 y 偏移（与实体 Sprite 落点同源）
## p_view_id：s1_visual.json::facing.views 的键（"player"/"partner"/"threat"；"" = 不启用朝向）
func setup(p_def: Dictionary, target_px: float, measure: String, feet_off: float, p_view_id: String = "") -> void:
	sheet_def = p_def
	var t := JintuArt.tex(String(p_def.get("tex", "")))
	texture = t
	cur_tex_path = String(p_def.get("tex", ""))
	var cell: Vector2 = p_def.get("cell", Vector2(72, 88))
	var anchor: Vector2 = p_def.get("anchor", Vector2(36, 84))
	region_enabled = true
	centered = false
	region_rect = Rect2(Vector2.ZERO, cell)
	var ur := JintuArt.used_rect(t, Rect2i(0, 0, int(cell.x), int(cell.y)))
	var vis := float(ur.size.y) if measure == "h" else float(ur.size.x)
	scale_s = target_px / maxf(1.0, vis)
	scale = Vector2(scale_s, scale_s)
	position = Vector2(-anchor.x * scale_s, feet_off - anchor.y * scale_s)
	cur_anim = "idle"
	base_anim = "idle"
	_load_facing_cfg(p_view_id)
	_apply_frame(0)

func _load_facing_cfg(p_view_id: String) -> void:
	view_id = p_view_id
	if view_id == "":
		return
	var gt := GameTables.get_shared()
	flip_left = gt.visual_bool(["facing", "flip_left"], true)
	side_ratio = maxf(0.01, gt.visual_num(["facing", "side_ratio"], 1.0))
	hold_during_once = gt.visual_bool(["facing", "hold_during_once"], true)
	facing_dir = gt.visual_str(["facing", "default"], "down")
	var v: Variant = gt.visual_path(["facing", "views", view_id], null)
	if typeof(v) == TYPE_DICTIONARY:
		var d: Dictionary = v
		var rb: Variant = d.get("rows_by_facing", null)
		if typeof(rb) == TYPE_DICTIONARY:
			view_rows = rb
		var tb: Variant = d.get("tex_by_facing", null)
		if typeof(tb) == TYPE_DICTIONARY:
			view_tex_by_facing = tb
		var sr: Variant = d.get("sheet_ready_by_facing", null)
		if typeof(sr) == TYPE_DICTIONARY:
			view_ready = sr
	facing_flip = false
	flip_h = false

## 朝向向量 → 视角 + 镜像（不改动作计时）。单次动作期间保持方向（存 pending，播完再套）。
func set_facing(v: Vector2) -> void:
	if view_id == "" or v.length_squared() < 0.000001:
		return
	var dir := "down"
	if absf(v.y) >= absf(v.x) * side_ratio:
		dir = "up" if v.y < 0.0 else "down"
	else:
		dir = "side"
	var fl := flip_left and dir == "side" and v.x < 0.0
	_pending_dir = dir
	_pending_flip = fl
	if hold_during_once and _once_ms > 0:
		return
	_apply_facing(dir, fl)

var _pending_dir: String = ""
var _pending_flip: bool = false

func _apply_facing(dir: String, fl: bool) -> void:
	if dir == facing_dir and fl == facing_flip:
		return
	facing_dir = dir
	facing_flip = fl
	flip_h = fl
	_apply_frame(_frame)

func set_base(a: String) -> void:
	if sheet_def.is_empty() or not sheet_def.get("rows", {}).has(a):
		return
	if base_anim != a:
		base_anim = a
		if _once_ms <= 0:
			_set_anim(a)

## 单次动作（gather / attack / hit）：播 ms 后回到 base_anim
func play_once(a: String, ms: int) -> void:
	if sheet_def.is_empty() or not sheet_def.get("rows", {}).has(a):
		return
	_once_ms = Time.get_ticks_msec() + ms
	_set_anim(a)

func _set_anim(a: String) -> void:
	if cur_anim != a:
		cur_anim = a
		_t = 0.0
		_frame = 0
		_apply_frame(0)

## S1-B：解析当前动作 + 朝向 → {tex, row, ready}
## 视角行表有该 anim、且就绪位未显式 false（缺 map/缺键视为就绪，兼容手工赋 view_rows 的旧测试）、
## 且 tex_by_facing 该 dir 非空（空串/缺省 → base 旧表）→ 用视角新表行 + 贴图；否则回退 base def 旧 6×5 表行 + base 贴图。
func _resolve(anim: String) -> Dictionary:
	var rows: Dictionary = sheet_def.get("rows", {})
	var base_row: int = int((rows[anim] as Array)[0]) if rows.has(anim) else 0
	var base_tex: String = String(sheet_def.get("tex", ""))
	if view_id != "" and view_rows.has(facing_dir):
		var m: Variant = view_rows[facing_dir]
		if typeof(m) == TYPE_DICTIONARY and (m as Dictionary).has(anim):
			var ready := true
			if view_ready.has(facing_dir):
				var rm: Variant = view_ready[facing_dir]
				if typeof(rm) == TYPE_DICTIONARY and (rm as Dictionary).has(anim):
					ready = bool((rm as Dictionary)[anim])
			if ready:
				var tex_path: String = String(view_tex_by_facing.get(facing_dir, ""))
				if tex_path == "":
					tex_path = base_tex
				return {"tex": tex_path, "row": int((m as Dictionary)[anim]), "ready": true}
	return {"tex": base_tex, "row": base_row, "ready": false}

## 当前动作 + 朝向对应的行号（表缺 → rows[anim] 旧行）
func _row_for(anim: String) -> int:
	return int(_resolve(anim)["row"])

func _apply_frame(i: int) -> void:
	if sheet_def.is_empty():
		return
	var rows: Dictionary = sheet_def.get("rows", {})
	if not rows.has(cur_anim):
		return
	var res := _resolve(cur_anim)
	var tex_path: String = String(res["tex"])
	if tex_path != cur_tex_path:
		var t: Texture2D = JintuArt.tex(tex_path)
		if t != null:
			texture = t
		cur_tex_path = tex_path
	var cell: Vector2 = sheet_def["cell"]
	region_rect = Rect2(Vector2(float(i) * cell.x, float(res["row"]) * cell.y), cell)

func _process(delta: float) -> void:
	if sheet_def.is_empty():
		return
	if _once_ms > 0 and Time.get_ticks_msec() >= _once_ms:
		_once_ms = 0
		if _pending_dir != "":
			_apply_facing(_pending_dir, _pending_flip)
		_set_anim(base_anim)
	var rows: Dictionary = sheet_def.get("rows", {})
	if not rows.has(cur_anim):
		return
	var r: Array = rows[cur_anim]
	var n: int = maxi(1, int(r[1]))
	_t += delta
	var f := int(_t * float(FPS.get(cur_anim, 6.0))) % n
	if f != _frame:
		_frame = f
		_apply_frame(_frame)

# ---------------------------------------------------------------- S1-A #1 证据接口

func get_facing_dir() -> String:
	return facing_dir

func get_facing_state() -> Dictionary:
	var res := _resolve(cur_anim)
	return {"view": view_id, "dir": facing_dir, "flip": facing_flip, "row": res["row"], "anim": cur_anim, "frame": _frame,
		"tex": cur_tex_path, "ready": res["ready"], "sheet_ready_rows": view_rows.has(facing_dir),
		"t_ms": _t, "once_active": _once_ms > 0, "pending_dir": _pending_dir}