class_name PlayerEntity
extends Entity
## 玩家实体（WP0 / D1）。移动：WASD（物理帧）+ 左键点地 move_to。
## WP9a：图形改由 12-22 v2 白名单 sheet 播放器（JintuActorSprite：cell 72×88、锚 (36,84)、可见高 48px、脚底 off +15）；
##       逻辑 pos / 读表速度 speed_px_s()（s0_status.json::movement.player_px_s=110，2026-12-23）/ MARGIN / 行为断言不变；_draw 只留文字（动作槽短标 + 「你」）。

const FONT := preload("res://assets/fonts/LXGWWenKai-Regular.ttf")
const IsoView := preload("res://systems/iso_view.gd")
const MARGIN := 18.0

## SPEED 读表（S0 数据分离 2026-12-23）：s0_status.json::movement.player_px_s（GLM 回执 57：110 px/s = 3.44 m/s @32 px/m；缺键回退 110 + warn）
func speed_px_s() -> float:
        return GameTables.get_shared().movement_px_s("player")

var facing: Vector2 = Vector2(0, 1)
var _move_target: Vector2 = Vector2.ZERO
var _has_move_target: bool = false
## WP9 批 2 · S0-03：死亡态（hp=0 立即死：禁 WASD / 点地移动，死亡面板 3 s 后复活或重开一局）
var dead: bool = false
## D13a：聊天输入窗打开时玩家走位挂起（WASD 直读 Input.get_vector，单靠 InputMapLayer 的 _unhandled_input 拦不住）→ 输入时角色静止；关窗恢复
var input_locked: bool = false

var _actor: JintuActorSprite = null
var _shadow: Sprite2D = null
var _moving_frame: bool = false
var _last_action_tick: int = -1
var _attack_ms: int = 0   # T-086：本播 attack 动作起始（动画取消/输入缓冲计时用；0=未在播）

func _ready() -> void:
        if id == "":
                setup_entity("player_01", "player", position)

func _entity_ready_extra() -> void:
        ## WP6.5：初值读 s0_status.json init（hp 100 / hunger 80 / stamina 100 / temp 36.5，与搭子同一 init 函数）
        if state.is_empty():
                state = GameTables.get_shared().status_init()
        _setup_physics()
        _build_art()
        queue_redraw()

## T-082（A-099-ENG §B）：物理体收口 —— 脚底碰撞圆（半径读 s2_props.json::actor_collision_radius_px），
## 浮空模式（俯视无重力），mask=props/walls 层 2；移动一律 velocity + move_and_slide()，禁手写 clamp 边界。
func _setup_physics() -> void:
        motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
        collision_layer = 1
        collision_mask = 2
        var cs := CollisionShape2D.new()
        cs.name = "FeetShape"
        var sh := CircleShape2D.new()
        sh.radius = maxf(4.0, GameTables.get_shared().s2_props_actor_collision_radius_px())
        cs.shape = sh
        add_child(cs)

func set_move_target(point: Vector2) -> void:
        _move_target = point
        _has_move_target = true

func has_move_target() -> bool:
        return _has_move_target

func cancel_move_target() -> void:
        _has_move_target = false

func _walk_mul() -> float:
        var api := EntityAPI.active()
        if api != null and api.map_v1_active():
                return api.walk_speed_mul(pos)
        return 1.0

## T-082：物理移动（WASD + 点地同一路径）；move_and_slide() 撞树/石/墙被挡沿边滑，位置全程 float（无逐帧取整滑冰）
func _physics_process(delta: float) -> void:
        _moving_frame = false   # 每个物理帧重新判：本帧没挪动 → idle
        if dead or input_locked:
                _has_move_target = false
                velocity = Vector2.ZERO
                return
        var dir := Input.get_vector("move_left", "move_right", "move_up", "move_down")
        # T-093 E1：iso 渲染壳生效 → WASD 的屏幕方向反投影成逻辑方向（屏幕↑=逻辑(-1,-1)，屏幕→=逻辑(1,-1)）；速度/物理/逻辑口径不变
        if dir.length() > 0.05 and IsoView.is_active():
                dir = IsoView.screen_to_logic_dir(dir).normalized()
        var mul := _walk_mul()
        if dir.length() > 0.05:
                _has_move_target = false
                facing = dir.normalized() if dir.length() > 0.001 else facing
                velocity = dir.limit_length(1.0) * speed_px_s() * mul
        elif _has_move_target:
                var to := _move_target - pos
                if to.length() <= 5.0:
                        _has_move_target = false
                        velocity = Vector2.ZERO
                else:
                        facing = to.normalized()
                        velocity = to.normalized() * minf(speed_px_s() * mul, to.length() / maxf(delta, 0.0001))
        else:
                velocity = Vector2.ZERO
        var before := pos
        move_and_slide()
        # LAW-1702 收口（A-103-ENG）：旧 HACK-WORKAROUND（move_and_slide 后 walk_status_at 回退）已按四要素移除条件删除——
        # 深水/blocked 格现由 walkmask mask bake 物理墙（world.gd::_spawn_walkmask_walls，StaticBody2D 层 2）物理挡住。
        var api := EntityAPI.active()
        # fixture_wp9 冻结回归口径：非 map 档保留旧 PLAY_RECT clamp（T-082 物理口径仅 map 档生效）
        if api == null or not api.map_v1_active():
                var r := EntityAPI.PLAY_RECT
                pos = Vector2(
                        clampf(pos.x, r.position.x + MARGIN, r.end.x - MARGIN),
                        clampf(pos.y, r.position.y + MARGIN, r.end.y - MARGIN)
                )
        if pos.distance_to(before) > 0.01:
                _moving_frame = true
                queue_redraw()

# ---------------------------------------------------------------- WP9a 美术（只动渲染）

func _build_art() -> void:
        if _actor != null:
                return
        var feet := float(JintuArt.FEET_OFF.get("player", 15.0))
        _shadow = Sprite2D.new()
        _shadow.name = "AO"
        _shadow.show_behind_parent = true
        _shadow.add_to_group("ao_deco")   # T-086 A-109-VFX：blob 接入时按 ao_policy=hide_ao 隐藏（防双影，可回退）
        add_child(_shadow)
        JintuArt.fit_shadow(_shadow, JintuArt.SHADOW_SOFT, 44.0, Vector2(0.0, feet))
        OutlineFx.setup_ao(_shadow, "player", feet)
        _actor = JintuActorSprite.new()
        _actor.name = "Sheet"
        _actor.show_behind_parent = true
        add_child(_actor)
        _actor.setup(JintuArt.SHEET_PLAYER, JintuArt.TARGET_ACTOR_H, "h", feet, "player")
        # P2：玩家 → s2_actor_dir8.json player 8 向 profile（桥接 t086，真帧同名替换；逻辑 pos/物理不动）
        var dir8_prof := GameTables.get_shared().actor_dir8_profile("player")
        if not dir8_prof.is_empty():
                _actor.apply_dir8_profile(dir8_prof)
        # S1-A #2：常驻 1px 轮廓（玩家暖白）+ 悬停 2px 亮化；只改渲染不改命中
        OutlineFx.apply(_actor, "player", _actor.scale_s, GameTables.get_shared().map_camera_zoom(), JintuArt.SHEET_PLAYER["cell"])
        # T-086 A-109-VFX：单一接触阴影（blob 专用子节点；AO 走 ao_deco 隐藏；闪白走本体材质 flash_amount）
        var fx: Node = get_node_or_null("/root/FXKit")  # T-086 打回④：FXKit 缺席（--script 回归）时跳过
        if fx != null:
                fx.attach_blob_shadow(self, _actor)

func set_outline_highlight(on: bool) -> void:
        OutlineFx.set_highlight(_actor, on)

## P2 证据接口：玩家 8 向 profile 状态（不参与逻辑）
func get_dir8_state() -> Dictionary:
        return _actor.get_facing_state() if _actor != null else {}

## S1-D 收口：玩家同受四类遮挡（wall/canopy/roof/cliff）→ 主体 alpha 0.35、脚下 AO/描边环不降 alpha
var occluded_alpha: float = 1.0
var occlusion_ring_kept: bool = true
var occlusion_occluded: bool = false
func apply_occlusion(res: Dictionary) -> void:
        occlusion_occluded = bool(res.get("occluded", false))
        occluded_alpha = float(res.get("alpha", 1.0))
        occlusion_ring_kept = bool(res.get("keep_foot_ring", true))
        if _actor != null and is_instance_valid(_actor):
                _actor.modulate.a = occluded_alpha
        if _shadow != null and is_instance_valid(_shadow):
                _shadow.modulate.a = 1.0
        queue_redraw()

func get_occlusion_state() -> Dictionary:
        return {"occluded": occlusion_occluded, "alpha": occluded_alpha, "keep_foot_ring": occlusion_ring_kept, "actor_alpha": (_actor.modulate.a if _actor != null else 1.0)}

func get_outline_state() -> Dictionary:
        return {"has_mat": _actor != null and _actor.material != null, "highlight": OutlineFx.get_highlight(_actor) if _actor != null else false, "kind": "player"}

func _process(_delta: float) -> void:
        if _actor == null:
                return
        # 动作槽切换（started_tick 变）→ 播一次 gather / attack；播完回 idle/walk
        var tick := int(action_slot.get("started_tick", -1))
        if tick != _last_action_tick:
                _last_action_tick = tick
                var verb := get_action_verb()
                if verb == "attack":
                        # T-086 输入缓冲：攻击动作未播完再点 → 入缓冲（播完消费重放，不重置动画）
                        if _actor.get_facing_state()["once_active"]:
                                var fxb: Node = get_node_or_null("/root/FXKit")  # T-086 打回④：FXKit 缺席跳过
                                if fxb != null:
                                        fxb.buffer_input("attack")
                        else:
                                _attack_ms = Time.get_ticks_msec()
                                _actor.play_once("attack", 420)
                elif verb == "interact":
                        _actor.play_once("gather", 420)
        # T-086 动画取消：attack 后摇过 cancel_window_ratio（读表）且有移动输入 → 硬取消（转向/移动接管）
        if _attack_ms > 0:
                var once_on: bool = _actor.get_facing_state()["once_active"]
                if once_on:
                        var fxc: Node = get_node_or_null("/root/FXKit")  # T-086 打回④：FXKit 缺席 → 取消窗口整体跳过（行为回退旧口径）
                        if _moving_frame and fxc != null and fxc.is_cancellable_into("move") and (Time.get_ticks_msec() - _attack_ms) >= int(fxc.cancel_window_ratio() * 420.0):
                                _actor.cancel_once()
                                _attack_ms = 0
                else:
                        _attack_ms = 0
                        # 输入缓冲消费：attack 播完 → 取最近缓冲重放（表现层转向/挥击，不重复结算伤害）
                        var fxd: Node = get_node_or_null("/root/FXKit")  # T-086 打回④：FXKit 缺席跳过
                        if fxd != null and fxd.take_buffered() == "attack":
                                _attack_ms = Time.get_ticks_msec()
                                _actor.play_once("attack", 420)
        _actor.set_facing(facing)
        _actor.set_base("walk" if _moving_frame else "idle")

func _draw() -> void:
        if _actor == null:
                _draw_legacy()
                return
        # 动作槽标记（文字画在 Sprite 之上）
        var verb := get_action_verb()
        if verb != "":
                var short: String = {"interact": "采集", "attack": "攻击", "pickup": "拾取", "move_to": "移动", "eat": "进食"}.get(verb, verb)
                var tw := FONT.get_string_size(short, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
                draw_string(FONT, Vector2(-tw * 0.5, -54.0), short, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1.0, 0.86, 0.45))
        var nm := "你"
        var tw2 := FONT.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
        draw_string(FONT, Vector2(-tw2 * 0.5, 36.0), nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.86, 0.95, 0.94, 0.9))

## WP0 几何兜底（贴图缺失时）
func _draw_legacy() -> void:
        draw_circle(Vector2(0, 13), 15.0, Color(0, 0, 0, 0.30))
        draw_circle(Vector2.ZERO, 16.0, Color(0.18, 0.56, 0.54))
        draw_arc(Vector2.ZERO, 16.0, 0.0, TAU, 28, Color(0.72, 0.95, 0.92), 2.0)
        draw_line(Vector2.ZERO, facing.normalized() * 22.0, Color(0.95, 0.90, 0.70), 4.0)
        var verb := get_action_verb()
        if verb != "":
                var short: String = {"interact": "采集", "attack": "攻击", "pickup": "拾取", "move_to": "移动", "eat": "进食"}.get(verb, verb)
                var tw := FONT.get_string_size(short, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
                draw_string(FONT, Vector2(-tw * 0.5, -26.0), short, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1.0, 0.86, 0.45))
        var nm := "你"
        var tw2 := FONT.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
        draw_string(FONT, Vector2(-tw2 * 0.5, 36.0), nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.86, 0.95, 0.94, 0.9))