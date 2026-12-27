# FXKit — S2 VFX 首批动态效果运行时（A-106-VFX）
# Autoload 单例。所有业务数值只读 config/s2_vfx.json（唯一真源），缺键记 miss 并回退默认（不崩）。
# T-085 收口（README_INTEGRATION §2.2 方案 B）：真源表并入 GameTables（res://config/s2_vfx.json，
#   只改 _lookup 一处）→ 吃 TuningOverrides 覆写（键口径 "s2_vfx.fx.hit.flash_s"）；GameTables
#   缺表/缺键时回退本文件 _load_table 的本地副本，两处都缺 → miss 回退引擎默认（不崩）。
# 接口（全栈调用，见 fx/README_INTEGRATION.md）：
#   FXKit.attach_blob_shadow(sprite)             # 接地 blob 阴影
#   FXKit.flash(sprite)                          # 受击闪白
#   FXKit.hitstop(is_heavy)                      # 顿帧
#   FXKit.add_trauma(amount) / register_camera(cam)  # 震动（trauma² 衰减，Camera2D.offset）
#   FXKit.telegraph(node_2d, warn_s, biome)      # 预警圈由虚变实（三生态共用 shader，biome: wl/oa/mu）
extends Node

const TABLE_PATH := "res://config/s2_vfx.json"

var _table: Dictionary = {}
var _miss_log: Dictionary = {}          # 缺键记录（key -> 计数），供回归断言
var _camera: Camera2D = null
var _trauma := 0.0
var _clock := 0.0                       # shader 动画累计时间
var _hitstop_depth := 0
var _telegraph_mats: Array[ShaderMaterial] = []

func _ready() -> void:
        _load_table()

func _load_table() -> void:
        _table = {}
        if not FileAccess.file_exists(TABLE_PATH):
                push_warning("[FXKit] 缺真源表 %s，全部走引擎默认（不崩）" % TABLE_PATH)
                return
        var txt := FileAccess.get_file_as_string(TABLE_PATH)
        var parsed: Variant = JSON.parse_string(txt)
        if typeof(parsed) != TYPE_DICTIONARY:
                push_warning("[FXKit] 真源表解析失败，全部走引擎默认（不崩）")
                return
        _table = parsed

func _lookup(path: Array) -> Variant:
        # 方案 B：优先 GameTables 真源（吃 TuningOverrides 覆写）；缺键 → 回退本地副本 → 都缺记 miss
        var gt := GameTables.get_shared()
        if gt != null:
                var gv: Variant = gt.vfx_val(path)
                if gv != null:
                        return gv
        var cur: Variant = _table
        for k in path:
                if typeof(cur) != TYPE_DICTIONARY or not (cur as Dictionary).has(k):
                        _miss_log["/".join(path)] = int(_miss_log.get("/".join(path), 0)) + 1
                        return null
                cur = (cur as Dictionary)[k]
        return cur

func _num(path: Array, fallback: float) -> float:
        var v: Variant = _lookup(path)
        if typeof(v) in [TYPE_FLOAT, TYPE_INT]:
                return float(v)
        return fallback

func _color(path: Array, fallback: Color) -> Color:
        var v: Variant = _lookup(path)
        if typeof(v) == TYPE_ARRAY and (v as Array).size() >= 3:
                var arr := v as Array
                var a := 1.0 if arr.size() < 4 else float(arr[3])
                return Color(float(arr[0]), float(arr[1]), float(arr[2]), a)
        return fallback

func _str(path: Array, fallback: String) -> String:
        var v: Variant = _lookup(path)
        if typeof(v) == TYPE_STRING:
                return v
        return fallback

func miss_log() -> Dictionary:
        return _miss_log

# ---------- ① 接地 blob 阴影 ----------
func attach_blob_shadow(sprite: Sprite2D) -> void:
        var mat := ShaderMaterial.new()
        mat.shader = load("res://fx/shaders/blob_shadow.gdshader")
        mat.set_shader_parameter("shadow_color", _color(["fx", "blob_shadow", "shadow_color"], Color(0, 0, 0, 1)))
        mat.set_shader_parameter("alpha_scale", _num(["fx", "blob_shadow", "alpha_scale"], 0.38))
        mat.set_shader_parameter("offset_px_y", _num(["fx", "blob_shadow", "offset_px_y"], 6.0))
        mat.set_shader_parameter("squash_y", _num(["fx", "blob_shadow", "squash_y"], 0.55))
        mat.set_shader_parameter("softness", _num(["fx", "blob_shadow", "softness"], 0.5))
        sprite.material = mat

# ---------- ② 受击闪白 ----------
func flash(sprite: CanvasItem) -> void:
        if sprite == null or sprite.material == null:
                return
        var mat := sprite.material as ShaderMaterial
        if mat == null or mat.shader == null:
                return
        var dur := _num(["fx", "hit", "flash_s"], 0.08)
        mat.set_shader_parameter("flash_color", _color(["fx", "hit", "flash_color"], Color.WHITE))
        mat.set_shader_parameter("flash_amount", 1.0)
        # ignore_time_scale=true：顿帧期间闪白计时不受 time_scale 影响变长
        var t := get_tree().create_timer(dur, true, false, true)
        t.timeout.connect(_flash_off.bind(mat))

func _flash_off(mat: ShaderMaterial) -> void:
        if is_instance_valid(mat):
                mat.set_shader_parameter("flash_amount", 0.0)

# ---------- ③ 顿帧（hitstop）----------
func hitstop(is_heavy: bool) -> void:
        var dur := _num(["fx", "hit", "hitstop_heavy_s"], 0.07) if is_heavy \
                        else _num(["fx", "hit", "hitstop_light_s"], 0.04)
        var ts := _num(["fx", "hit", "hitstop_time_scale"], 0.05)
        _hitstop_depth += 1
        Engine.time_scale = ts
        var t := get_tree().create_timer(dur, true, false, true)  # ignore_time_scale=true，否则越长越慢
        t.timeout.connect(_end_hitstop)

func _end_hitstop() -> void:
        _hitstop_depth = maxi(_hitstop_depth - 1, 0)
        if _hitstop_depth == 0:
                Engine.time_scale = 1.0

# ---------- ④ 镜头震动（trauma² 衰减，位移大→小）----------
func register_camera(cam: Camera2D) -> void:
        _camera = cam

func add_trauma(amount: float) -> void:
        _trauma = clampf(_trauma + amount, 0.0, 1.0)

func _process(delta: float) -> void:
        _clock += delta
        for mat in _telegraph_mats:
                if is_instance_valid(mat):
                        mat.set_shader_parameter("anim_time", _clock)
        _telegraph_mats = _telegraph_mats.filter(func(m: ShaderMaterial) -> bool: return is_instance_valid(m))
        if _camera == null or _trauma <= 0.0:
                return
        var decay := _num(["fx", "hit", "trauma_decay_per_s"], 1.6)
        var max_off := _num(["fx", "hit", "shake_max_offset_px"], 12.0)
        var s := _trauma * _trauma
        _camera.offset = Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * s * max_off
        _trauma = maxf(_trauma - decay * delta, 0.0)
        if _trauma <= 0.0:
                _camera.offset = Vector2.ZERO

# ---------- ⑤ 预警圈由虚变实（三生态共用 shader，换 uniform 不换代码）----------
# warn_s<=0 时走表 default_warn_s；biome: wl / oa / mu。
# 计时归零由调用方（威胁 AI 的 TELEGRAPH 状态）结算伤害，本层只做表现。
func telegraph(node: CanvasItem, warn_s: float = -1.0, biome: String = "wl") -> void:
        var mat := _telegraph_material(biome)
        node.material = mat
        _telegraph_mats.append(mat)
        var total := warn_s if warn_s > 0.0 else _num(["fx", "telegraph", "default_warn_s"], 1.2)
        var tw := create_tween()
        tw.tween_method(_set_fill.bind(mat), 0.0, 1.0, total)

func _set_fill(v: float, mat: ShaderMaterial) -> void:
        if is_instance_valid(mat):
                mat.set_shader_parameter("fill_progress", v)

func _telegraph_material(biome: String) -> ShaderMaterial:
        var mat := ShaderMaterial.new()
        mat.shader = load("res://fx/shaders/telegraph_ring.gdshader")
        mat.set_shader_parameter("ring_color", _color(["biomes", biome, "telegraph_color"], Color(1.0, 0.55, 0.2, 1.0)))
        mat.set_shader_parameter("dash_count", _num(["fx", "telegraph", "dash_count"], 14.0))
        mat.set_shader_parameter("ring_width", _num(["fx", "telegraph", "ring_width"], 0.04))
        mat.set_shader_parameter("solid_interior_alpha", _num(["fx", "telegraph", "solid_interior_alpha"], 0.25))
        mat.set_shader_parameter("speed_hz", _num(["biomes", biome, "telegraph_speed_hz"], 0.5))
        var style := _str(["biomes", biome, "telegraph_style"], "dashed_rotate")
        var style_mode := 0.0
        if style == "ripple_expand":
                style_mode = 1.0
        elif style == "pulse_breathe":
                style_mode = 2.0
        mat.set_shader_parameter("style_mode", style_mode)
        mat.set_shader_parameter("anim_time", 0.0)
        return mat
