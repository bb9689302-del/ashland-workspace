class_name NightOverlay
extends Node2D
## S0 WP9 批 3 · S0-01 / F-06 光与夜：世界之上的覆盖层（不进 world._objects，不碰 s0_art_ground.json 单图接口）
##   ① 夜色：夜段（tod ≥ daylight_s=300）世界压暗（灰紫夜色），黄昏/拂晓各 dusk_fade_s/dawn_fade_s 渐入渐出
##   ② 严寒：玩家 temp < severe_below_c(34℃) → 视野边缘持续压暗（severe_extra 晕影，随 ≤34℃ 加深，回升即退）
##   ③ 暖光：火把（选中即持握）3 m 暖光跟随玩家；已点燃营火 4 m 暖光常亮（半径读 s0_items.json::light 表）
##   ④ 天黑前 60 s：随 EventV0 时钟到 daylight_s − pre_warn_s(240 s) → 播一次预警音效（HUD 边缘压暗在 hud.gd）
## 坐标：世界=屏幕坐标 1280×720；1 m = 32 px（S0 数据分离：本文件不再自带 PX_PER_M 常量，统一取 EntityAPI.PX_PER_M）

const SCREEN_RECT := Rect2(0.0, 0.0, 1280.0, 720.0)
const DUSK_FADE_S := 8.0
const DAWN_FADE_S := 8.0
const NIGHT_ALPHA := 0.52
const NIGHT_COLOR := Color(0.10, 0.08, 0.20)
const SEVERE_BELOW_FALLBACK := 34.0
const SEVERE_RAMP_C := 0.5
const SEVERE_ALPHA := 0.56
const SEVERE_RINGS := 8
const SEVERE_RING_STEP := 22.0
const SOUND_FREQ_A := 660.0
const SOUND_FREQ_B := 880.0
const SOUND_DUR_S := 0.35


## 压暗层（普通混合）：夜色 + 严寒边缘晕影
class DimNode extends Node2D:
	var ov: NightOverlay = null
	func _draw() -> void:
		if ov != null:
			ov.draw_dim(self)


var player: PlayerEntity = null
var partner: PartnerEntity = null
var world: GameWorld = null
var ev0: EventV0 = null
var input_layer: InputMapLayer = null
var enabled: bool = true
## headless 下不真正调度音频（dummy 驱动）；窗口模式真播
var audible: bool = true

var night_factor: float = 0.0
var severe_factor: float = 0.0
var pre_dark_factor: float = 0.0
var today_tod: float = 0.0
var today_day: int = 1

var _dim: DimNode = null
var _glow_tex: ImageTexture = null
var _lights_now: Array = []
var _sound_log: Array = []
var _state_log: Array = []
var _last_sound_day: int = -1
var _last_day_seen: int = 1
var _last_night_flag: bool = false
var _last_severe_flag: bool = false
var _frames_drawn: int = 0

func configure(p_player: PlayerEntity, p_partner: PartnerEntity, p_world: GameWorld, p_ev0: EventV0, p_input_layer: InputMapLayer) -> void:
	player = p_player
	partner = p_partner
	world = p_world
	ev0 = p_ev0
	input_layer = p_input_layer
	_z_setup()

func _z_setup() -> void:
	z_index = 51
	var m := CanvasItemMaterial.new()
	m.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	material = m

func _ready() -> void:
	_glow_tex = _make_glow_tex()
	_dim = DimNode.new()
	_dim.name = "Dim"
	_dim.ov = self
	_dim.z_index = 50
	_dim.z_as_relative = false
	add_child(_dim)

func set_enabled(v: bool) -> void:
	enabled = v
	if _dim != null:
		_dim.queue_redraw()
	queue_redraw()

func _make_glow_tex() -> ImageTexture:
	var n := 64
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var c := float(n - 1) * 0.5
	for y in n:
		for x in n:
			var d := Vector2(float(x) - c, float(y) - c).length() / c
			var a := clampf(1.0 - d, 0.0, 1.0)
			a = a * a
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, a))
	return ImageTexture.create_from_image(img)

func _severe_below() -> float:
	var t := GameTables.get_shared()
	return t.severe_below_c() if t != null else SEVERE_BELOW_FALLBACK

func _torch_radius_px() -> float:
	var t := GameTables.get_shared()
	var m := t.torch_light_radius_m() if t != null else 3.0
	return m * EntityAPI.PX_PER_M

func _campfire_radius_px() -> float:
	var t := GameTables.get_shared()
	var m := t.campfire_light_radius_m() if t != null else 4.0
	return m * EntityAPI.PX_PER_M

func _play_prewarn_sound(now: int, day: int, tod: float) -> void:
	_last_sound_day = day
	var sr := 22050
	var n := int(sr * SOUND_DUR_S)
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in n:
		var t := float(i) / float(sr)
		var env := minf(1.0, t / 0.02) * maxf(0.0, 1.0 - t / SOUND_DUR_S)
		var v := sin(TAU * SOUND_FREQ_A * t) + 0.5 * sin(TAU * SOUND_FREQ_B * t)
		var s := int(clampf(v * env * 0.55, -1.0, 1.0) * 32767.0)
		data.encode_s16(i * 2, s)
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = sr
	w.stereo = false
	w.data = data
	var p := AudioStreamPlayer.new()
	p.name = "PreWarnBeep"
	add_child(p)
	p.stream = w
	p.volume_db = -6.0
	var played := false
	if audible and DisplayServer.get_name() != "headless":
		p.play()
		played = true
	_sound_log.append({"t_ms": now, "day": day, "tod": snappedf(tod, 0.01), "freq": [SOUND_FREQ_A, SOUND_FREQ_B], "dur_s": SOUND_DUR_S, "played": played, "path": "PreWarnBeep"})

func _process(_delta: float) -> void:
	if not enabled:
		return
	var now := Time.get_ticks_msec()
	var night := 0.0
	var pre := 0.0
	var severe := 0.0
	if ev0 != null and is_instance_valid(ev0):
		var dl := ev0._daylight_s()
		var len_s := maxf(1.0, ev0._day_len())
		var pw := maxf(1.0, ev0._pre_warn_s())
		var tod := ev0.time_of_day()
		today_tod = tod
		today_day = int(ev0.day_index)
		if today_day < _last_day_seen:
			# F-13 重开一局（day 回到 1）→ 预警音效/状态重新允许
			_last_sound_day = -1
		_last_day_seen = today_day
		if tod < dl:
			night = clampf((tod - (dl - DUSK_FADE_S)) / DUSK_FADE_S, 0.0, 1.0)
			pre = clampf((tod - (dl - pw)) / pw, 0.0, 1.0)
		else:
			var left := len_s - tod
			night = 1.0 if left >= DAWN_FADE_S else clampf(left / DAWN_FADE_S, 0.0, 1.0)
			pre = 0.0
		if tod >= dl - pw and tod < dl and _last_sound_day != today_day:
			_play_prewarn_sound(now, today_day, tod)
			_state_log.append({"t_ms": now, "event": "prewarn_sound", "day": today_day, "tod": snappedf(tod, 0.01)})
		var nf := night >= 0.999
		if nf != _last_night_flag:
			_last_night_flag = nf
			_state_log.append({"t_ms": now, "event": ("night_enter" if nf else "night_exit"), "day": today_day, "tod": snappedf(tod, 0.01)})
	night_factor = night
	pre_dark_factor = pre
	if player != null and is_instance_valid(player):
		var sb := _severe_below()
		severe = clampf((sb - float(player.state.get("temp", 36.5))) / SEVERE_RAMP_C, 0.0, 1.0)
		if severe >= 0.999 and not _last_severe_flag:
			_state_log.append({"t_ms": now, "event": "severe_enter", "temp": snappedf(float(player.state.get("temp", 36.5)), 0.01)})
		_last_severe_flag = severe >= 0.999
	severe_factor = severe
	# 暖光列表（火把 3 m / 营火 4 m，半径读表）
	var lights: Array = []
	if night_factor > 0.02 or severe_factor > 0.02:
		if input_layer != null and is_instance_valid(input_layer) and input_layer.is_torch_held() and player != null and is_instance_valid(player):
			lights.append({"kind": "torch", "id": "torch_held", "pos": player.pos, "radius_px": _torch_radius_px(), "weight": 0.62 * maxf(night_factor, 0.25)})
		if world != null and is_instance_valid(world) and world.has_method("campfire_positions"):
			for cp in world.campfire_positions():
				lights.append({"kind": "campfire", "id": String(cp.get("id", "")), "pos": cp.get("pos", Vector2.ZERO), "radius_px": _campfire_radius_px(), "weight": 0.88 * maxf(night_factor, 0.25)})
	_lights_now = lights
	_frames_drawn += 1
	if _dim != null:
		_dim.queue_redraw()
	queue_redraw()

## MAP1b：屏幕矩形 → 世界坐标矩形（夜段整屏压暗 / 严寒晕影环以固定 1280×720 视口定义；经 canvas transform 逆变换落世界）
## fixture_wp9 无相机 → 逆变换恒等，与旧行为逐像素一致；map_v1 有 Camera2D → 压暗铺满当前视口、晕影环贴屏幕四边。
func _screen_rect_to_world(r: Rect2) -> Rect2:
	var vp := get_viewport()
	if vp == null:
		return r
	var inv := vp.get_canvas_transform().affine_inverse()
	var a := inv * r.position
	var b := inv * (r.position + r.size)
	return Rect2(minf(a.x, b.x), minf(a.y, b.y), absf(b.x - a.x), absf(b.y - a.y))

func draw_dim(canvas: CanvasItem) -> void:
	if night_factor > 0.001:
		canvas.draw_rect(_screen_rect_to_world(SCREEN_RECT), Color(NIGHT_COLOR.r, NIGHT_COLOR.g, NIGHT_COLOR.b, NIGHT_ALPHA * night_factor))
	if severe_factor > 0.001:
		for i in SEVERE_RINGS:
			var inset := float(i) * SEVERE_RING_STEP
			var a := severe_factor * SEVERE_ALPHA * (1.0 - float(i) / float(SEVERE_RINGS)) * 0.22
			var col := Color(0.06, 0.01, 0.03, a)
			canvas.draw_rect(_screen_rect_to_world(Rect2(inset, inset, 1280.0 - 2.0 * inset, SEVERE_RING_STEP)), col)
			canvas.draw_rect(_screen_rect_to_world(Rect2(inset, 720.0 - inset - SEVERE_RING_STEP, 1280.0 - 2.0 * inset, SEVERE_RING_STEP)), col)
			canvas.draw_rect(_screen_rect_to_world(Rect2(inset, inset + SEVERE_RING_STEP, SEVERE_RING_STEP, 720.0 - 2.0 * inset - 2.0 * SEVERE_RING_STEP)), col)
			canvas.draw_rect(_screen_rect_to_world(Rect2(1280.0 - inset - SEVERE_RING_STEP, inset + SEVERE_RING_STEP, SEVERE_RING_STEP, 720.0 - 2.0 * inset - 2.0 * SEVERE_RING_STEP)), col)

func _draw() -> void:
	if _glow_tex == null:
		return
	for l in _lights_now:
		var r := float(l.get("radius_px", 96.0))
		var w := clampf(float(l.get("weight", 0.6)), 0.0, 1.0)
		var p: Vector2 = l.get("pos", Vector2.ZERO)
		draw_texture_rect(_glow_tex, Rect2(p - Vector2(r, r), Vector2(2.0 * r, 2.0 * r)), false, Color(1.0, 0.74, 0.44, w))

# ---------------------------------------------------------------- 证据接口

func get_state() -> Dictionary:
	return {
		"enabled": enabled, "day": today_day, "tod": snappedf(today_tod, 0.01),
		"night_factor": snappedf(night_factor, 0.001), "severe_factor": snappedf(severe_factor, 0.001), "pre_dark_factor": snappedf(pre_dark_factor, 0.001),
		"night_alpha_now": snappedf(NIGHT_ALPHA * night_factor, 0.001), "severe_alpha_now": snappedf(SEVERE_ALPHA * severe_factor, 0.001),
		"lights": _lights_now, "sound_log": _sound_log, "state_log": _state_log, "frames": _frames_drawn,
		"torch_radius_px": _torch_radius_px(), "campfire_radius_px": _campfire_radius_px(),
	}