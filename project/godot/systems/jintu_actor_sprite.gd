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
## T-086（A-109-ART）：8 向动画（dirs8）——s1_visual.json::facing.views.<id>.dirs8 表驱动：
##  row_order 8 向行序（S,SW,W,NW,N,NE,E,SE）+ anims{walk/attack/gather/hit}（tex/frames/single_dir）；
##  set_facing 8 扇区判向；缺向镜像回退（mirror_fallback：W↔E、SW↔NE、NW↔SE，flip_h）；单方向动作恒行 0；
##  idle 等未覆盖动作回退三视角行表（8 向→3 视角折叠：n/ne/nw→up、s/se/sw→down、e/w→side+w 翻转）；
##  dirs8 几何独立（cell/anchor/scale 按 48×48 帧自测），_apply_frame 按当前解析结果切换几何。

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

## T-086 dirs8 状态（表驱动，缺表/素材缺 → 全部空 = 旧三视角行为不变）
var dirs8_cfg: Dictionary = {}        # facing.views.<id>.dirs8 原节
var dirs8_order: Array = []           # ["s","sw","w","nw","n","ne","e","se"]
var dirs8_anims: Dictionary = {}      # anim → {tex, frames, single_dir?}
var dirs8_mirror: Dictionary = {}     # 缺向镜像回退
var facing_dir8: String = ""          # 当前 8 向名（dirs8 未启用 = ""）
var _d8_cell: Vector2 = Vector2(48, 48)
var _d8_anchor: Vector2 = Vector2(24, 48)
var _d8_scale_s: float = 1.0
var _d8_ready: bool = false
var _target_px: float = 0.0
var _feet_off_v: float = 0.0
## P2：皮肤/角色 → 8 向 profile（s2_actor_dir8.json；apply_dir8_profile 注入，旧调用方不注入=旧行为不变）
var dir8_profile_id: String = ""
var dir8_status: String = ""
var dir8_final: bool = false
var dir8_fps: float = 12.0
var dir8_target_h: float = 0.0
var dir8_tint: Array = []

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
	_target_px = target_px
	_feet_off_v = feet_off
	_load_facing_cfg(p_view_id)
	_init_dirs8()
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
		var e8: Variant = d.get("dirs8", null)
		if typeof(e8) == TYPE_DICTIONARY and bool((e8 as Dictionary).get("sheet_ready", false)):
			dirs8_cfg = e8 as Dictionary
	facing_flip = false
	flip_h = false

## T-086：dirs8 几何自测（48×48 帧 alpha bbox 高定缩放；walk 帧缺 → dirs8 整体不启用回退三视角）
func _init_dirs8() -> void:
	_d8_ready = false
	facing_dir8 = ""
	if dirs8_cfg.is_empty():
		return
	var an: Dictionary = dirs8_cfg.get("anims", {}) as Dictionary
	var walk: Dictionary = an.get("walk", {}) as Dictionary
	var t := JintuArt.tex(String(walk.get("tex", "")))
	if t == null or String(walk.get("tex", "")) == "":
		return
	var cell_v: Variant = dirs8_cfg.get("cell", null)
	var anchor_v: Variant = dirs8_cfg.get("anchor", null)
	_d8_cell = Vector2(float((cell_v as Array)[0]), float((cell_v as Array)[1])) if cell_v is Array and (cell_v as Array).size() >= 2 else Vector2(48, 48)
	_d8_anchor = Vector2(float((anchor_v as Array)[0]), float((anchor_v as Array)[1])) if anchor_v is Array and (anchor_v as Array).size() >= 2 else Vector2(_d8_cell.x * 0.5, _d8_cell.y)
	var ur := JintuArt.used_rect(t, Rect2i(Vector2i.ZERO, Vector2i(int(_d8_cell.x), int(_d8_cell.y))))
	var want_h := dir8_target_h if dir8_target_h > 0.0 else _target_px
	_d8_scale_s = want_h / maxf(1.0, float(ur.size.y))
	dirs8_order = []
	for d in (dirs8_cfg.get("row_order", []) as Array):
		dirs8_order.append(String(d))
	if dirs8_order.is_empty():
		dirs8_order = ["s", "sw", "w", "nw", "n", "ne", "e", "se"]
	dirs8_anims = an
	dirs8_mirror = dirs8_cfg.get("mirror_fallback", {}) as Dictionary
	_d8_ready = true

## P2：注入角色 / 搭子 skin 的 8 向 profile（s2_actor_dir8.json 读表）。成功 → 覆盖 dirs8 表/几何/fps/tint 立即重绘；失败 → 保持现状。
func apply_dir8_profile(profile: Dictionary) -> Dictionary:
	if profile.is_empty():
		return {"ok": false, "reason": "empty_profile"}
	if profile.has("enabled") and not bool(profile.get("enabled", true)):
		return {"ok": false, "reason": "disabled"}
	var pv: Variant = profile.get("dirs8", null)
	if typeof(pv) != TYPE_DICTIONARY:
		return {"ok": false, "reason": "no_dirs8"}
	var cfg: Dictionary = (pv as Dictionary).duplicate(true)
	var an_v: Variant = cfg.get("anims", null)
	if typeof(an_v) != TYPE_DICTIONARY:
		return {"ok": false, "reason": "no_anims"}
	var an: Dictionary = an_v as Dictionary
	var walk: Dictionary = an.get("walk", {}) as Dictionary
	var tex_path := String(walk.get("tex", ""))
	var t := JintuArt.tex(tex_path)
	if t == null:
		return {"ok": false, "reason": "walk_tex_missing", "tex": tex_path}
	dir8_profile_id = String(profile.get("id", ""))
	dir8_status = String(profile.get("status", ""))
	dir8_final = bool(profile.get("final", false))
	dir8_fps = float(cfg.get("fps", profile.get("fps", 12.0)))
	dir8_target_h = float(cfg.get("target_h_px", profile.get("target_h_px", 0.0)))
	var t_v: Variant = profile.get("tint", null)
	dir8_tint = (t_v as Array) if typeof(t_v) == TYPE_ARRAY else []
	dirs8_cfg = cfg
	dirs8_anims = an
	dirs8_order = []
	for d in (cfg.get("row_order", []) as Array):
		dirs8_order.append(String(d))
	if dirs8_order.is_empty():
		dirs8_order = ["s", "sw", "w", "nw", "n", "ne", "e", "se"]
	var mv: Variant = cfg.get("mirror_fallback", {})
	dirs8_mirror = (mv as Dictionary) if typeof(mv) == TYPE_DICTIONARY else {}
	var cell_v: Variant = cfg.get("cell", null)
	_d8_cell = Vector2(float((cell_v as Array)[0]), float((cell_v as Array)[1])) if cell_v is Array and (cell_v as Array).size() >= 2 else Vector2(48, 48)
	var anchor_v: Variant = cfg.get("anchor", null)
	_d8_anchor = Vector2(float((anchor_v as Array)[0]), float((anchor_v as Array)[1])) if anchor_v is Array and (anchor_v as Array).size() >= 2 else Vector2(_d8_cell.x * 0.5, _d8_cell.y)
	var ur := JintuArt.used_rect(t, Rect2i(Vector2i.ZERO, Vector2i(int(_d8_cell.x), int(_d8_cell.y))))
	var want_h := dir8_target_h if dir8_target_h > 0.0 else _target_px
	_d8_scale_s = want_h / maxf(1.0, float(ur.size.y))
	_d8_ready = true
	facing_dir8 = ""
	_apply_facing8("s")
	texture = t
	cur_tex_path = tex_path
	if dir8_tint.size() >= 3:
		modulate = Color(float(dir8_tint[0]), float(dir8_tint[1]), float(dir8_tint[2]), modulate.a)
	else:
		modulate = Color(1.0, 1.0, 1.0, modulate.a)
	_apply_frame(_frame)
	return {"ok": true, "id": dir8_profile_id, "status": dir8_status, "final": dir8_final, "fps": dir8_fps, "scale": _d8_scale_s, "cell": [_d8_cell.x, _d8_cell.y], "anchor": [_d8_anchor.x, _d8_anchor.y], "directions": dirs8_order.size(), "anims": dirs8_anims.keys(), "tint": dir8_tint}
func _dir8_of(v: Vector2) -> String:
	var ang := atan2(v.y, v.x)
	var idx := int(roundf(ang / (PI * 0.25)))
	idx = posmod(idx + 8, 8)
	var names := ["e", "se", "s", "sw", "w", "nw", "n", "ne"]
	return names[idx]

## 8 向名 → 三视角折叠（idle 等未覆盖动作回退三视角行表用）
func _view3_of(dir8: String) -> String:
	if dir8 in ["n", "ne", "nw"]:
		return "up"
	if dir8 in ["e", "w"]:
		return "side"
	return "down"

func _dirs8_active() -> bool:
	return _d8_ready and not dirs8_anims.is_empty()

## 朝向向量 → 视角 + 镜像（不改动作计时）。单次动作期间保持方向（存 pending，播完再套）。
func set_facing(v: Vector2) -> void:
	if view_id == "" or v.length_squared() < 0.000001:
		return
	if _dirs8_active():
		# T-086：8 扇区判向（dirs8 启用）；pending 存 8 向名，三视角折叠派生量同步存
		var d8 := _dir8_of(v)
		_pending_dir = d8
		_pending_flip = d8 == "w"   # side 折叠翻转口径：w 镜像、e 不翻
		_pending_dir8 = d8
		if hold_during_once and _once_ms > 0:
			return
		_apply_facing8(d8)
		return
	var dir := "down"
	if absf(v.y) >= absf(v.x) * side_ratio:
		dir = "up" if v.y < 0.0 else "down"
	else:
		dir = "side"
	var fl := flip_left and dir == "side" and v.x < 0.0
	_pending_dir = dir
	_pending_flip = fl
	_pending_dir8 = ""
	if hold_during_once and _once_ms > 0:
		return
	_apply_facing(dir, fl)

## dirs8 应用朝向：facing_dir8 存 8 向名；facing_dir/facing_flip 存三视角折叠派生量（回退行表/证据接口共用）
func _apply_facing8(d8: String) -> void:
	if facing_dir8 == d8:
		return
	facing_dir8 = d8
	facing_dir = _view3_of(d8)
	facing_flip = d8 == "w"
	flip_h = facing_flip
	_apply_frame(_frame)

var _pending_dir: String = ""
var _pending_flip: bool = false
var _pending_dir8: String = ""

func _apply_facing(dir: String, fl: bool) -> void:
	if dir == facing_dir and fl == facing_flip:
		return
	facing_dir = dir
	facing_flip = fl
	flip_h = fl
	_apply_frame(_frame)

func set_base(a: String) -> void:
	if sheet_def.is_empty() or not (sheet_def.get("rows", {}).has(a) or dirs8_anims.has(a)):
		return
	if base_anim != a:
		base_anim = a
		if _once_ms <= 0:
			_set_anim(a)

## 单次动作（gather / attack / hit）：播 ms 后回到 base_anim
func play_once(a: String, ms: int) -> void:
	if sheet_def.is_empty() or not (sheet_def.get("rows", {}).has(a) or dirs8_anims.has(a)):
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
	# T-086 + P2：dirs8 表驱动（walk/attack 8 向行；gather/hit 单方向恒行 0；缺向镜像回退）
	# P2 补：idle 未配 → 取 walk 朝向帧 0 静止（不再跳回三视角旧表）；其它未配动作（如搭子 attack/gather）→ 以 walk 8 向播放占位（fallback=walk），待真帧补齐。
	if _dirs8_active():
		var a8: Dictionary = {}
		var mode := ""
		if dirs8_anims.has(anim):
			a8 = dirs8_anims[anim] as Dictionary
			mode = "exact"
		elif anim == "idle" and dirs8_anims.has("walk"):
			a8 = (dirs8_anims["walk"] as Dictionary).duplicate()
			a8["frames"] = 1
			mode = "idle_hold"
		elif dirs8_anims.has("walk"):
			a8 = (dirs8_anims["walk"] as Dictionary).duplicate()
			mode = "fallback_walk"
		if mode != "":
			var row8 := 0
			var fl8 := false
			if not bool(a8.get("single_dir", false)):
				var d8 := facing_dir8 if facing_dir8 != "" else "s"
				var idx := dirs8_order.find(d8)
				if idx < 0 and dirs8_mirror.has(d8):
					d8 = String(dirs8_mirror[d8])
					idx = dirs8_order.find(d8)
					fl8 = true
				row8 = maxi(0, idx)
			return {"tex": String(a8.get("tex", "")), "row": row8, "ready": true, "d8": true, "flip": fl8,
				"frames": maxi(1, int(a8.get("frames", 1))), "fps": float(a8.get("fps", dir8_fps)),
				"mode": mode, "profile": dir8_profile_id}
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
	if not rows.has(cur_anim) and not (_dirs8_active() and (dirs8_anims.has(cur_anim) or dirs8_anims.has("walk"))):
		return
	var res := _resolve(cur_anim)
	var tex_path: String = String(res["tex"])
	if tex_path != cur_tex_path:
		var t: Texture2D = JintuArt.tex(tex_path)
		if t != null:
			texture = t
		cur_tex_path = tex_path
	var cell: Vector2 = sheet_def["cell"]
	var anchor_v: Vector2 = sheet_def["anchor"]
	var sc := scale_s
	if bool(res.get("d8", false)):
		cell = _d8_cell
		anchor_v = _d8_anchor
		sc = _d8_scale_s
		i = posmod(i, maxi(1, int(res.get("frames", 1))))
	if not is_equal_approx(scale.x, sc):
		scale = Vector2(sc, sc)
		position = Vector2(-anchor_v.x * sc, _feet_off_v - anchor_v.y * sc)
	elif bool(res.get("d8", false)):
		position = Vector2(-anchor_v.x * sc, _feet_off_v - anchor_v.y * sc)
	if res.has("flip"):
		flip_h = bool(res["flip"])
	region_rect = Rect2(Vector2(float(i) * cell.x, float(res["row"]) * cell.y), cell)

func _process(delta: float) -> void:
	if sheet_def.is_empty():
		return
	if _once_ms > 0 and Time.get_ticks_msec() >= _once_ms:
		_once_ms = 0
		if _pending_dir != "":
			if _pending_dir8 != "":
				_apply_facing8(_pending_dir8)
			else:
				_apply_facing(_pending_dir, _pending_flip)
		_set_anim(base_anim)
	var res := _resolve(cur_anim)
	var rows: Dictionary = sheet_def.get("rows", {})
	var n: int = 0
	if bool(res.get("d8", false)):
		n = maxi(1, int(res.get("frames", 1)))
	elif rows.has(cur_anim):
		var r: Array = rows[cur_anim]
		n = maxi(1, int(r[1]))
	else:
		return
	_t += delta
	var f := int(_t * float(res.get("fps", FPS.get(cur_anim, 6.0)))) % n
	if f != _frame:
		_frame = f
		_apply_frame(_frame)

## T-086 动画取消：硬取消当前单次动作，立即回 base 并套用挂起方向（attack 后摇取消转/移动用）
func cancel_once() -> void:
	if _once_ms <= 0:
		return
	_once_ms = 0
	if _pending_dir != "":
		if _pending_dir8 != "":
			_apply_facing8(_pending_dir8)
		else:
			_apply_facing(_pending_dir, _pending_flip)
	_set_anim(base_anim)

# ---------------------------------------------------------------- S1-A #1 证据接口

func get_facing_dir() -> String:
	return facing_dir

func get_facing_state() -> Dictionary:
	var res := _resolve(cur_anim)
	return {"view": view_id, "dir": facing_dir, "dir8": facing_dir8, "dirs8_active": _dirs8_active(), "flip": facing_flip, "row": res["row"], "anim": cur_anim, "frame": _frame,
		"tex": cur_tex_path, "ready": res["ready"], "sheet_ready_rows": view_rows.has(facing_dir),
		"t_ms": _t, "once_active": _once_ms > 0, "pending_dir": _pending_dir, "pending_dir8": _pending_dir8,
		"frames": int(res.get("frames", 1)), "fps": float(res.get("fps", FPS.get(cur_anim, 6.0))),
		"mode": String(res.get("mode", "")), "profile": dir8_profile_id, "profile_status": dir8_status,
		"final": dir8_final, "scale": _d8_scale_s if bool(res.get("d8", false)) else scale_s,
		"flip_h": flip_h, "tint": dir8_tint, "region": [region_rect.position.x, region_rect.position.y, region_rect.size.x, region_rect.size.y]}