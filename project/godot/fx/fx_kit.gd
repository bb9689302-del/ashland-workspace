# FXKit — S2 VFX 首批动态效果运行时（A-106-VFX v1.2，A-109-VFX 收口）
# Autoload 单例。所有业务数值只读 fx/s2_vfx.json（唯一真源），缺键记 miss 并回退默认（不崩）。
# 接口（全栈调用，见 fx/README_INTEGRATION.md）：
#   FXKit.attach_blob_shadow(body, source_sprite, ao_node=null)   # 单一接触阴影（v1.2 收口口径）
#   FXKit.flash(sprite)                          # 受击闪白（挂本体材质，与 blob 影子分节点不冲突）
#   FXKit.hitstop(is_heavy)                      # 顿帧
#   FXKit.add_trauma(amount) / register_camera(cam)  # 震动（trauma² 衰减，Camera2D.offset）
#   FXKit.telegraph(node_2d, warn_s, biome)      # 预警圈由虚变实（三生态共用 shader）
#   FXKit.knockback_speed() / knockback_friction()   # 击退初速/摩擦（读表，mover 加 velocity 用）
#   FXKit.buffer_input(action) / take_buffered()     # 输入缓冲（真实时限，读表）
#   FXKit.cancel_window_ratio() / is_cancellable_into(action)  # 动画取消窗口（读表）
# T-085 收口（A-108-ENG，方案 B 保持）：_lookup 一处优先 GameTables 真源（res://config/s2_vfx.json，吃 TuningOverrides 覆写，键口径 "s2_vfx.*"）；缺表/缺键回退本文件本地副本；两处都缺记 miss 回退引擎默认（不崩）。
# T-086 修复（A-110-VFX）：flash/hitstop/telegraph 无树守卫——--script 模式 FXKit 缺席或未入树时静态回退不崩。
extends Node

const TABLE_PATH := "res://fx/s2_vfx.json"

var _table: Dictionary = {}
var _miss_log: Dictionary = {}          # 缺键记录（key -> 计数），供回归断言
var _camera: Camera2D = null
var _trauma := 0.0
var _clock := 0.0                       # shader 动画累计时间
var _hitstop_depth := 0
var _telegraph_mats: Array[ShaderMaterial] = []
var _shadows: Dictionary = {}           # body -> BlobShadow 节点（防重复 attach）
var _input_buffer: Dictionary = {}      # action -> ticks_msec（真实时间，不受 time_scale 影响）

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
        # 方案 B（A-108-ENG 保持）：优先 GameTables 真源（res://config/s2_vfx.json，吃 TuningOverrides 覆写，键口径 "s2_vfx.*"）；
        # 缺键 → 回退本文件本地副本 → 两处都缺记 miss 回退引擎默认（不崩）。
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

# ---------- ① 单一接触阴影（v1.2 收口口径，与全栈 A-108 对齐）----------
# 口径：全场景唯一接地阴影实现 = blob 专用影子子节点（show_behind_parent，本体材质不占用，
#       留给闪白/生态 tint，消除 blob 与 flash 共用 Sprite 材质的冲突）。
#       既有 AO 贴片：ao_policy=hide_ao 时 visible=false（不删，可回退）；来源=显式传入
#       ao_node，或 body 子节点中在 group "ao_deco" 的 CanvasItem。
#       辨识语义不变：可采集=有接触阴影（由 blob 承担）+近距出名；不可采集=无阴影。
# body=脚底锚点的实体根（CharacterBody2D/StaticBody2D），source_sprite=取纹理的本体精灵。
func attach_blob_shadow(body: Node2D, source_sprite: Sprite2D, ao_node: CanvasItem = null) -> void:
        if body == null or source_sprite == null:
                return
        _retire_existing_shadow(body)
        if _str(["fx", "blob_shadow", "ao_policy"], "hide_ao") != "keep":
                for n in _collect_ao_nodes(body, ao_node):
                        if is_instance_valid(n):
                                n.visible = false
        var shadow := Sprite2D.new()
        shadow.name = "BlobShadow"
        shadow.texture = source_sprite.texture
        shadow.show_behind_parent = true
        shadow.position = Vector2(0.0, 0.0)
        var mat := ShaderMaterial.new()
        mat.shader = load("res://fx/shaders/blob_shadow.gdshader")
        mat.set_shader_parameter("shadow_color", _color(["fx", "blob_shadow", "shadow_color"], Color(0, 0, 0, 1)))
        mat.set_shader_parameter("alpha_scale", _num(["fx", "blob_shadow", "alpha_scale"], 0.38))
        mat.set_shader_parameter("offset_px_y", _num(["fx", "blob_shadow", "offset_px_y"], 6.0))
        mat.set_shader_parameter("squash_y", _num(["fx", "blob_shadow", "squash_y"], 0.55))
        mat.set_shader_parameter("softness", _num(["fx", "blob_shadow", "softness"], 0.5))
        shadow.material = mat
        # T-086 全栈接线：region 精灵（JintuActorSprite sheet 播放器）影子同步 region_rect，
        # 否则整张 sheet 会整图入影；普通整图精灵 region_enabled=false 不受影响。
        if source_sprite.region_enabled:
                shadow.region_enabled = true
                shadow.region_rect = source_sprite.region_rect
        body.add_child(shadow)
        _shadows[body] = shadow

func _retire_existing_shadow(body: Node2D) -> void:
        if _shadows.has(body) and is_instance_valid(_shadows[body]):
                (_shadows[body] as Node).queue_free()
        _shadows.erase(body)

func _collect_ao_nodes(body: Node2D, explicit: CanvasItem) -> Array:
        var out: Array = []
        if explicit != null:
                out.append(explicit)
        else:
                for c in body.get_children():
                        if c is CanvasItem and (c as Node).is_in_group("ao_deco"):
                                out.append(c)
        return out

# ---------- ② 受击闪白（挂本体材质；本体若无 ShaderMaterial 则跳过并记 miss）----------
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
        # T-086 缺失守卫：--script/headless 测试模式无 SceneTree 时，静态回退直接关闪白（不崩）
        var tree := get_tree()
        if tree == null:
                mat.set_shader_parameter("flash_amount", 0.0)
                return
        var t := tree.create_timer(dur, true, false, true)
        t.timeout.connect(_flash_off.bind(mat))

func _flash_off(mat: ShaderMaterial) -> void:
        if is_instance_valid(mat):
                mat.set_shader_parameter("flash_amount", 0.0)

# ---------- ③ 顿帧（hitstop）----------
func hitstop(is_heavy: bool) -> void:
        var dur := _num(["fx", "hit", "hitstop_heavy_s"], 0.07) if is_heavy \
                        else _num(["fx", "hit", "hitstop_light_s"], 0.04)
        var ts := _num(["fx", "hit", "hitstop_time_scale"], 0.05)
        # T-086 缺失守卫：--script 测试模式无 SceneTree 时跳过顿帧（不改 time_scale，避免无人复位）
        if get_tree() == null:
                return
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

# ---------- ⑤ 击退参数（读表；接线由全栈在物理 mover 上加 velocity）----------
func knockback_speed() -> float:
        return _num(["fx", "hit", "knockback_px_s"], 420.0)

func knockback_friction() -> float:
        return _num(["fx", "hit", "knockback_friction_px_s2"], 1400.0)

# ---------- ⑥ 动画取消/输入缓冲（数值全读表；真实时间计时，不受顿帧影响）----------
func input_buffer_s() -> float:
        return _num(["fx", "combat", "input_buffer_s"], 0.18)

func cancel_window_ratio() -> float:
        return _num(["fx", "combat", "cancel_window_ratio"], 0.5)

func is_cancellable_into(action: String) -> bool:
        var arr: Variant = _lookup(["fx", "combat", "cancellable_into"])
        if typeof(arr) == TYPE_ARRAY:
                return (arr as Array).has(action)
        return true

# 按键/指令产生时调用（如 "attack"/"dodge"）
func buffer_input(action: String) -> void:
        _input_buffer[action] = Time.get_ticks_msec()

# 状态机可切换时取最近一条未过期缓冲动作并消费；过期自动清除；无则返回 ""
func take_buffered() -> String:
        var newest := ""
        var newest_t := -1
        var limit_ms := int(input_buffer_s() * 1000.0)
        var now := Time.get_ticks_msec()
        for a in _input_buffer.keys():
                var t := int(_input_buffer[a])
                if now - t > limit_ms:
                        _input_buffer.erase(a)
                elif t > newest_t:
                        newest_t = t
                        newest = String(a)
        if newest != "":
                _input_buffer.erase(newest)
        return newest

# ---------- ⑦ 预警圈由虚变实（三生态共用 shader，换 uniform 不换代码）----------
# warn_s<=0 时走表 default_warn_s；biome: wl / oa / mu。
# 计时归零由调用方（威胁 AI 的 TELEGRAPH 状态）结算伤害，本层只做表现。
func telegraph(node: CanvasItem, warn_s: float = -1.0, biome: String = "wl") -> void:
        var mat := _telegraph_material(biome)
        node.material = mat
        _telegraph_mats.append(mat)
        var total := warn_s if warn_s > 0.0 else _num(["fx", "telegraph", "default_warn_s"], 1.2)
        # T-086 缺失守卫：不在场景树/无 SceneTree（--script 测试模式）时不建 Tween，静态回退直接置满
        if not is_inside_tree() or get_tree() == null:
                _set_fill(1.0, mat)
                return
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
