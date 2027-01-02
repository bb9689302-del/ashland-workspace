class_name PartnerEntity
extends Entity
## 搭子实体（WP0 / D1）：idle_follow 常驻跟随（keep=2.5m）；WP1 起接收 F 指向 / Q 轮盘命令。

const FONT := preload("res://assets/fonts/LXGWWenKai-Regular.ttf")
## S0 数据分离（2026-12-23）：SPEED / KEEP_PX 常量作废，改读表
##   速度 ← s0_status.json::movement.partner_px_s（GLM 回执 57：110 px/s，与玩家同速；缺键回退 110 + warn）
func speed_px_s() -> float:
        return GameTables.get_shared().movement_px_s("partner")

## 跟随停靠距离 px ← s0_partner.json::partner.follow_keep_m（2.5 m × 32 px/m = 80 px）
func keep_px() -> float:
        return GameTables.get_shared().partner_follow_keep_m() * EntityAPI.PX_PER_M

## WP9.5 · 松弛跟随带 / 收紧跟随（GLM 回执 58 ③，全部读表）
##   free_radius_m 10 m 内松弛态原地不动；>10 m 走回、≤ return_to_m 6 m 停；收紧态 keep = tight_keep_m 2.5 m
func tight_keep_px() -> float:
        return GameTables.get_shared().partner_follow_tight_keep_m() * EntityAPI.PX_PER_M

func follow_free_radius_px() -> float:
        return GameTables.get_shared().partner_follow_free_radius_m() * EntityAPI.PX_PER_M

func follow_return_to_px() -> float:
        return GameTables.get_shared().partner_follow_return_to_m() * EntityAPI.PX_PER_M

## 执行器缺省停靠三档 px ← s0_partner.json::partner.executor_constants.KEEP_M（feed 1.2 / work 1.4 / attack 1.6 m）
func keep_m_px(role: String) -> float:
        return GameTables.get_shared().keep_m(role) * EntityAPI.PX_PER_M

## 回营停靠半径 px ← executor_constants.HOME_STOP_PX（24 px）
func home_stop_px() -> float:
        return GameTables.get_shared().home_stop_px()

const MACRO_SHORT := {
        "M_FOLLOW": "跟随", "M_GATHER": "采集", "M_ATTACK": "迎战",
        "M_RETURN": "回营", "M_FEED": "喂食", "M_HOLD": "待命",
        "M_REPAIR": "代修",   # S1-D 收口（S1-07）：move_to(building)→interact(material)×1→hp 回满（main._s1d_tick 驱动 s1_base.repair_by_partner）
}

var follow_target: Entity = null
var facing: Vector2 = Vector2(0, 1)
var is_moving: bool = false
var _macro: String = "M_FOLLOW"
var _goal: Vector2 = Vector2.ZERO
var _has_goal: bool = false
var _stop_px: float = -1.0   # <0 → 用表值 home_stop_px()（24 px）
var _point_target: Entity = null
var _bubble_sb: StyleBoxFlat = null
## WP6：气泡 override（池中文案 / 事件短句；未过期时覆盖宏短名气泡）、沉默动作姿态、keep 收紧覆盖（事件反射「立刻靠近」）
var bubble_text: String = ""
var bubble_until_ms: int = 0
var bubble_source: String = ""
var bubble_log: Array = []
var silence_pose: String = ""
var silence_started_ms: int = 0
var silence_until_ms: int = 0
var silence_log: Array = []
var keep_override_px: float = -1.0
## WP9.5：跟随收紧标志（默认 false = 松弛跟随带）。置位：Q 轮盘「跟随」/ 吹哨接受；清位：Q「待命」「回营」/ F 指向任务 / 点地 move_to；
##       危机 M_ATTACK / 事件反射结束落位 M_FOLLOW 保留原值；重开一局 / 新档复位 false
var follow_tight: bool = false
var _slack_returning: bool = false

func set_follow_tight(v: bool) -> void:
        follow_tight = v
        if v:
                _slack_returning = false

func is_follow_tight() -> bool:
        return follow_tight

## 松弛态判定（M_FOLLOW 且未收紧且无事件 keep_override）—— 执行器 M_FOLLOW 步以 free_radius 判到位
func is_slack_following() -> bool:
        return _macro == "M_FOLLOW" and not follow_tight and keep_override_px == -1.0

## 重开一局 / 新档：复位松弛带（follow_tight=false）+ 回归滞回标志
func reset_follow_state() -> void:
        follow_tight = false
        _slack_returning = false
        if micro != null:
                micro.cur_behavior = ""
                micro.cur_t_left = 0.0

## S1-B #3：搭子自主微行为（表现层，不碰资源；main.gd 装配 PartnerMicro 并按运行模式置 micro_enabled）
##   --script 回归默认关（micro_enabled=false → 既有测试零影响）；真实运行默认开。
var micro: PartnerMicro = null
var micro_enabled: bool = false

func get_micro_state() -> Dictionary:
        if micro == null:
                return {"enabled": false, "behavior": "", "seq": 0}
        var st: Dictionary = micro.get_state()
        st["enabled"] = micro_enabled and bool(st.get("enabled", false))
        return st

## WP9a：v2 白名单搭子 sheet 播放器（JintuActorSprite：cell 72×88、锚 (36,84)、可见高 48px、脚底 off +15）
## 只动渲染：pos / 宏 / 气泡 / 沉默姿态的行为断言不变
var _actor: JintuActorSprite = null
var _shadow: Sprite2D = null
var _actor_base_y: float = 0.0
## P2：搭子形象 skin_id → 8 向 profile；identity_name 供世界内名称与预设/HUD 一致
var skin_id: String = ""
var identity_name: String = ""
var dir8_state: Dictionary = {}

func _ready() -> void:
        if id == "":
                setup_entity("partner_01", "partner", position)

func _entity_ready_extra() -> void:
        ## WP6.5：初值不再写死占位 → 读 s0_status.json init（hp 100 / hunger 80 / stamina 100 / temp 36.5，partner_mirror=true 与玩家同源）
        if state.is_empty():
                state = GameTables.get_shared().status_init()
        if _macro == "M_FOLLOW":
                set_action("M_FOLLOW")
        _setup_physics()
        _build_art()
        queue_redraw()

## T-082（A-099-ENG §B）：物理体收口（与玩家同口径）：脚底碰撞圆 + 浮空模式，mask=props/walls 层 2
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

func _build_art() -> void:
        if _actor != null:
                return
        var feet := float(JintuArt.FEET_OFF.get("partner", 15.0))
        _shadow = Sprite2D.new()
        _shadow.name = "AO"
        _shadow.show_behind_parent = true
        _shadow.add_to_group("ao_deco")   # T-086 A-109-VFX：blob 接入时按 ao_policy=hide_ao 隐藏（防双影，可回退）
        add_child(_shadow)
        JintuArt.fit_shadow(_shadow, JintuArt.SHADOW_SOFT, 44.0, Vector2(0.0, feet))
        OutlineFx.setup_ao(_shadow, "partner", feet)
        _actor = JintuActorSprite.new()
        _actor.name = "Sheet"
        _actor.show_behind_parent = true
        add_child(_actor)
        _actor.setup(JintuArt.SHEET_COMPANION, JintuArt.TARGET_ACTOR_H, "h", feet, "partner")
        _actor_base_y = _actor.position.y
        # P2：默认 skin（survivalist）8 向 profile；main 读档后按 persona_state.skin_id 调用 set_skin_id 切换
        var default_skin: String = skin_id if skin_id != "" else GameTables.get_shared().skin_default_id()
        if default_skin != "":
                _apply_skin_profile(default_skin)
        OutlineFx.apply(_actor, "partner", _actor.scale_s, GameTables.get_shared().map_camera_zoom(), JintuArt.SHEET_COMPANION["cell"])
        # T-086 A-109-VFX：单一接触阴影（blob 专用子节点；AO 走 ao_deco 隐藏）
        var fx: Node = get_node_or_null("/root/FXKit")  # T-086 打回④：FXKit 缺席（--script 回归）时跳过
        if fx != null:
                fx.attach_blob_shadow(self, _actor)
        # S1-D 缺口：mood 表情肖像（assets/jintu/companion/mood_*.png，按 s1_mood.json 1:1；MoodFx 控 ≥2s/抢占，这里只挂贴图）
        _build_mood_sprite()

## ── mood 贴图挂点（S1-08）：s1_mood.json 1:1 → 6 张 mood_*.png；只在 MoodFx 当前 art 非空时显示 ──
const MOOD_DIR := "res://assets/jintu/companion/"
const MOOD_SPRITE_PX := 46.0
var mood_enabled: bool = true
var mood_art: String = ""
var _mood_sprite: Sprite2D = null
var _mood_tex_cache: Dictionary = {}

func _build_mood_sprite() -> void:
        if _mood_sprite != null:
                return
        _mood_sprite = Sprite2D.new()
        _mood_sprite.name = "Mood"
        _mood_sprite.show_behind_parent = true
        _mood_sprite.visible = false
        _mood_sprite.position = Vector2(34.0, -46.0)
        add_child(_mood_sprite)

func set_mood_art(art: String) -> Dictionary:
        ## art="" → 隐藏；返回 {ok, art, visible, reason}
        if _mood_sprite == null:
                _build_mood_sprite()
        if art == "":
                mood_art = ""
                _mood_sprite.visible = false
                return {"ok": true, "art": "", "visible": false, "reason": "hidden"}
        var tex: Texture2D = null
        if _mood_tex_cache.has(art):
                tex = _mood_tex_cache[art]
        else:
                tex = JintuArt.tex(MOOD_DIR + art + ".png")
                if tex != null:
                        _mood_tex_cache[art] = tex
        if tex == null:
                _mood_sprite.visible = false
                return {"ok": false, "art": art, "visible": false, "reason": "tex_missing"}
        mood_art = art
        _mood_sprite.texture = tex
        var tw: float = maxf(1.0, float(tex.get_width()))
        var sc: float = MOOD_SPRITE_PX / tw
        _mood_sprite.scale = Vector2(sc, sc)
        _mood_sprite.visible = mood_enabled
        _mood_sprite.modulate = Color(1.0, 1.0, 1.0, occluded_alpha)
        return {"ok": true, "art": art, "visible": _mood_sprite.visible, "reason": "ok"}

func get_mood_state() -> Dictionary:
        return {"enabled": mood_enabled, "art": mood_art, "visible": (_mood_sprite.visible if _mood_sprite != null else false), "has_tex": (_mood_sprite != null and _mood_sprite.texture != null)}

func set_outline_highlight(on: bool) -> void:
        OutlineFx.set_highlight(_actor, on)

## P2：切换搭子形象 → 取 s2_actor_dir8.json 对应 skin 8 向 profile（只改表现；pos/宏/气泡/碰撞不动）
func set_skin_id(skin: String) -> Dictionary:
        skin_id = skin
        return _apply_skin_profile(skin)

func _apply_skin_profile(skin: String) -> Dictionary:
        if _actor == null:
                return {"ok": false, "reason": "no_actor", "skin_id": skin}
        var prof := GameTables.get_shared().actor_dir8_for_skin(skin)
        if prof.is_empty():
                return {"ok": false, "reason": "profile_missing", "skin_id": skin}
        var r: Dictionary = _actor.apply_dir8_profile(prof)
        if bool(r.get("ok", false)):
                _actor_base_y = _actor.position.y
                dir8_state = r.duplicate(true)
                dir8_state["skin_id"] = skin
        return r

func set_identity_name(n: String) -> void:
        identity_name = n
        queue_redraw()

func get_dir8_state() -> Dictionary:
        var st: Dictionary = _actor.get_facing_state() if _actor != null else {}
        if not dir8_state.is_empty():
                st["skin_id"] = String(dir8_state.get("skin_id", ""))
        return st

## S1-D S1-01 四类遮挡（wall/canopy/roof/cliff）：被遮主体 alpha→0.35（s1_buildings.json::occlusion），保留脚下描边环（阴影/环不套遮挡 alpha → 只降主体 sprite）
var occluded_alpha: float = 1.0
var occlusion_ring_kept: bool = true
var occlusion_occluded: bool = false
func apply_occlusion(res: Dictionary) -> void:
        occlusion_occluded = bool(res.get("occluded", false))
        occluded_alpha = float(res.get("alpha", 1.0))
        occlusion_ring_kept = bool(res.get("keep_foot_ring", true))
        if _actor != null and is_instance_valid(_actor):
                _actor.modulate.a = occluded_alpha
        # 脚下阴影/描边环独立于主体（AO 节点不降 alpha）→ 被遮时仍可见
        if _shadow != null and is_instance_valid(_shadow):
                _shadow.modulate.a = 1.0
        if _mood_sprite != null and is_instance_valid(_mood_sprite):
                _mood_sprite.modulate.a = occluded_alpha
        queue_redraw()

func get_occlusion_state() -> Dictionary:
        return {"occluded": occlusion_occluded, "alpha": occluded_alpha, "keep_foot_ring": occlusion_ring_kept, "actor_alpha": (_actor.modulate.a if _actor != null else 1.0)}

func get_outline_state() -> Dictionary:
        return {"has_mat": _actor != null and _actor.material != null, "highlight": OutlineFx.get_highlight(_actor) if _actor != null else false, "kind": "partner"}

func _process(_delta: float) -> void:
        if _actor == null:
                return
        # base 动画按当前宏 + 是否在移动；work 沉默姿态 → 身体上下轻晃 2 px（对 Sprite 位置做，不再整体 draw_set_transform）
        var base := "idle"
        match _macro:
                "M_GATHER", "M_FEED":
                        base = "gather"
                "M_ATTACK":
                        base = "attack"
                _:
                        base = "walk" if is_moving else "idle"
        _actor.set_facing(facing)
        _actor.set_base(base)
        var pose := get_silence_pose()
        var ph := float(Time.get_ticks_msec() - silence_started_ms) / 1000.0
        # S1-B #3：微行为表现（蹲看 → 身体下沉 3 px；挠头 → _draw 头顶「…」）；不改 pos / 气泡 / 宏
        var micro_b: String = micro.cur_behavior if (micro != null and micro_enabled) else ""
        if pose == "work":
                _actor.position.y = _actor_base_y + sin(ph * 14.0) * 2.0
        elif micro_b == "crouch":
                _actor.position.y = _actor_base_y + 3.0
        else:
                _actor.position.y = _actor_base_y

func get_macro() -> String:
        return _macro

func set_macro(macro_name: String, goal: Vector2 = Vector2.ZERO, has_goal: bool = false, stop_px: float = -1.0) -> void:
        _macro = macro_name
        _goal = goal
        _has_goal = has_goal
        _stop_px = stop_px
        point_move_active = false
        set_action(macro_name, "", {"point": goal} if has_goal else {})
        queue_redraw()

## WP6.5/7：move_to 动词直连（不新增宏）——不改当前宏名，只把移动目标临时切到地面点；到达即停
## （`_physics_process` 里 point_move_active 分支优先于 M_FOLLOW 常驻跟随，确保「跟随中指向地面」也能走到）
var point_move_active: bool = false
var point_move_goal: Vector2 = Vector2.ZERO
var point_move_arrived: int = 0

func direct_move_to(point: Vector2, stop_px: float = 12.0) -> void:
        # WP9.5：点地 move_to → 清收紧标志（回松弛带）
        set_follow_tight(false)
        point_move_active = true
        point_move_goal = point
        _goal = point
        _has_goal = true
        _stop_px = stop_px
        set_action("move_to", "", {"point": point})

func is_point_moving() -> bool:
        return point_move_active

## WP5 宏执行器：只更新移动目标点（不重置宏/气泡，避免每帧 set_action 刷屏）；
## M_ATTACK 分支优先读 _point_target（F 指向遗留）→ 这里清掉，统一走 _goal（受 8 m 追击上限约束）
func macro_retarget(goal_pos: Vector2, stop_px: float = -1.0) -> void:
        if _macro == "M_ATTACK":
                _point_target = null
        _goal = goal_pos
        _has_goal = true
        if stop_px >= 0.0:
                _stop_px = stop_px

# ================================================================== WP6：气泡 override / 沉默动作 / 反射辅助

## 气泡 override：显示指定文案 dur_ms 毫秒（池中短句 / 危机事件预置句）；过期后回到宏短名气泡
func set_bubble(text: String, dur_ms: int = 1800, source: String = "") -> void:
        if text == "":
                return
        var now := Time.get_ticks_msec()
        bubble_text = text
        bubble_until_ms = now + dur_ms
        bubble_source = source
        bubble_log.append({"ts": FrameworkLogWriter.now_iso8601(), "t_ms": now, "text": text, "dur_ms": dur_ms, "source": source})
        queue_redraw()

func clear_bubble() -> void:
        bubble_text = ""
        bubble_until_ms = 0

func bubble_is_override() -> bool:
        return bubble_text != "" and Time.get_ticks_msec() < bubble_until_ms

## 当前显示的气泡文案：override 未过期 → 文案；否则 → 宏短名（跟随/采集/…）
func get_bubble_text() -> String:
        if bubble_is_override():
                return bubble_text
        return String(MACRO_SHORT.get(_macro, _macro))

## 沉默动作姿态：tilt（歪头）/ sigh（叹气）/ work（继续干活）—— partner._draw 真画姿态
func set_silence_pose(pose: String, dur_ms: int) -> void:
        var now := Time.get_ticks_msec()
        silence_pose = pose
        silence_started_ms = now
        silence_until_ms = now + dur_ms
        silence_log.append({"ts": FrameworkLogWriter.now_iso8601(), "t_ms": now, "pose": pose, "dur_ms": dur_ms})
        queue_redraw()

func get_silence_pose() -> String:
        if silence_pose != "" and Time.get_ticks_msec() < silence_until_ms:
                return silence_pose
        return ""

## 事件反射「立刻靠近」：M_FOLLOW 的停靠距离临时覆盖（<0 恢复 keep_px() = follow_keep_m 2.5 m）
func set_keep_override_px(px: float) -> void:
        keep_override_px = px

## 事件反射「迎战」：锁定实体目标（M_ATTACK 跟随目标实时位置）
func set_attack_target(t: Entity, keep_px: float) -> void:
        _point_target = t
        if t != null and is_instance_valid(t):
                set_macro("M_ATTACK", t.pos, true, keep_px)
                action_slot["target"] = t.id
        else:
                set_macro("M_ATTACK")

## F 指向：资源节点/矿/掉落物 → M_GATHER；敌对目标 → M_ATTACK；地面 → 走向该点（保持当前宏）
func apply_point_command(target: Entity, point: Vector2, threat: Entity = null) -> void:
        # WP9.5：F 指向任务 / 地面 → 清收紧标志（回松弛带）
        set_follow_tight(false)
        if target == null:
                _goal = point
                _has_goal = true
                _stop_px = home_stop_px()
                set_action("move_to", "", {"point": point})
        elif target.entity_kind == "threat":
                _point_target = target
                set_macro("M_ATTACK", target.pos, true, keep_m_px("threat"))
                action_slot["target"] = target.id
        else:
                _point_target = target
                set_macro("M_GATHER", target.pos, true, keep_m_px("node"))
                action_slot["target"] = target.id

## Q 轮盘：选项直连宏（0 Token）
func apply_wheel_choice(option: Dictionary, home_point: Vector2) -> void:
        var macro_name := String(option.get("macro", "M_HOLD"))
        # WP9.5：Q 轮盘「跟随」→ 收紧；「待命」「回营」→ 清收紧（松弛带）
        match macro_name:
                "M_RETURN":
                        set_follow_tight(false)
                        set_macro("M_RETURN", home_point, true, 28.0)
                "M_FOLLOW":
                        set_follow_tight(true)
                        set_macro("M_FOLLOW")
                "M_FEED":
                        set_follow_tight(false)
                        if follow_target != null:
                                set_macro("M_FEED", follow_target.pos, true, keep_m_px("player"))
                        else:
                                set_follow_tight(false)
                                set_macro("M_FEED")
                _:
                        set_follow_tight(false)
                        set_macro("M_HOLD")

func _physics_process(delta: float) -> void:
        var goal := Vector2.ZERO
        var stop_px := 0.0
        var has := false
        if point_move_active and _has_goal:
                goal = _goal
                stop_px = _stop_px
                has = true
        elif _macro == "M_FOLLOW":
                if follow_target != null and is_instance_valid(follow_target):
                        goal = follow_target.pos
                        if keep_override_px >= 0.0:
                                # 事件 keep_override 优先（hurt/hp_low 收拢 1.2 m），过期后回到当前态
                                stop_px = keep_override_px
                                has = true
                        elif follow_tight:
                                # 收紧态（Q 跟随 / 吹哨接受）：keep = follow_band.tight_keep_m（2.5 m）
                                stop_px = tight_keep_px()
                                has = true
                        else:
                                # 松弛态（默认）：dist ≤ free_radius_m → 原地不动；> free_radius_m → 走回，到 ≤ return_to_m 停（滞回 6–10 m 不主动追）
                                var d_now := pos.distance_to(goal)
                                if d_now > follow_free_radius_px():
                                        _slack_returning = true
                                elif d_now <= follow_return_to_px():
                                        _slack_returning = false
                                if _slack_returning:
                                        # 走回停靠点比 return_to 略收 2 px（滞回余量），保证停稳时 dist ≤ return_to_m
                                        stop_px = follow_return_to_px() - 2.0
                                        has = true
        elif _macro == "M_ATTACK" and _has_goal:
                goal = _point_target.pos if (_point_target != null and is_instance_valid(_point_target)) else _goal
                stop_px = _stop_px
                has = true
        elif _has_goal:
                goal = _goal
                stop_px = _stop_px
                has = true
        if has and stop_px <= 0.0:
                stop_px = home_stop_px()
        is_moving = false
        if has:
                var to := goal - pos
                if to.length() > stop_px + 2.0:
                        var step := minf(speed_px_s() * delta, to.length() - stop_px)
                        facing = to.normalized()
                        var api_p := EntityAPI.active()
                        if api_p != null and api_p.map_v1_active():
                                # T-082：map 档物理移动 —— move_and_slide() 撞树/石/墙被挡沿边滑（禁手写 clamp 边界）
                                velocity = facing * speed_px_s() * api_p.walk_speed_mul(pos)
                                move_and_slide()
                                pos = global_position
                                velocity = Vector2.ZERO
                                # LAW-1702 收口（A-103-ENG）：旧深水 HACK-WORKAROUND 已删除——深水/blocked 格由
                                # walkmask mask bake 物理墙（world.gd::_spawn_walkmask_walls）物理挡住。
                        else:
                                var r := EntityAPI.PLAY_RECT
                                pos = Vector2(
                                        clampf(pos.x + facing.x * step, r.position.x + 16.0, r.end.x - 16.0),
                                        clampf(pos.y + facing.y * step, r.position.y + 16.0, r.end.y - 16.0)
                                )
                        is_moving = true
                elif point_move_active:
                        point_move_active = false
                        point_move_arrived += 1
                        clear_action()
        # S1-B #3：自主微行为（仅 micro_enabled；内部有 gate：无指令/无任务/无危机/松弛带内空闲才动）
        if micro_enabled and micro != null:
                micro.tick(delta)
        queue_redraw()

func _draw() -> void:
        if _actor == null:
                _draw_legacy()
                return
        # WP6：沉默动作（歪头 tilt / 叹气 sigh / 继续干活 work）——姿态覆盖物画在 Sprite 上层（work 的晃动在 _process 里对 sprite 做）
        var pose := get_silence_pose()
        var now_ms := Time.get_ticks_msec()
        var ph := float(now_ms - silence_started_ms) / 1000.0
        if pose == "tilt":
                draw_string(FONT, Vector2(14.0, -34.0), "？", HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(0.72, 0.92, 1.0))
        elif pose == "sigh":
                # 叹气：嘴边冒 3 个上浮渐小气团
                for i in 3:
                        var u := fmod(ph * 1.5 + float(i) * 0.33, 1.0)
                        draw_circle(Vector2(13.0 + u * 16.0, -24.0 - u * 18.0), 4.0 * (1.0 - u) + 1.0, Color(0.82, 0.82, 0.80, 0.8 * (1.0 - u * 0.5)))
        elif pose == "work":
                # 继续干活：头顶 3 个小点上下跳（热气/干活粒子）
                for i in 3:
                        var u2 := fmod(ph * 2.0 + float(i) * 0.33, 1.0)
                        draw_circle(Vector2(-10.0 + float(i) * 10.0, -40.0 - u2 * 8.0), 2.6, Color(1.0, 0.86, 0.45, 0.9 * (1.0 - u2 * 0.4)))
        elif micro != null and micro_enabled and micro.cur_behavior == "scratch_head":
                # S1-B #3：挠头 —— 头顶「…」轻晃（纯表现，不改位置/宏/气泡）
                draw_string(FONT, Vector2(10.0 + sin(now_ms / 120.0) * 2.0, -36.0), "…", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(1.0, 0.86, 0.62, 0.9))
        _draw_bubble_and_name()

func _draw_bubble_and_name() -> void:
        # 气泡：override 未过期 → 池中短句/事件句（加宽）；否则 → 当前宏短名
        var override := bubble_is_override()
        var txt := get_bubble_text()
        var tw := FONT.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
        var bubble := Rect2(-tw * 0.5 - 12.0, -64.0, tw + 24.0, 22.0)
        var sb := _bubble_style()
        sb.bg_color = Color(0.99, 0.97, 0.88, 0.97) if override else Color(0.98, 0.93, 0.80, 0.95)
        sb.border_color = Color(0.70, 0.52, 0.24) if override else Color(0.55, 0.36, 0.18)
        draw_style_box(sb, bubble)
        draw_string(FONT, Vector2(-tw * 0.5, -48.0), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.16, 0.10, 0.06))
        var nm := identity_name if identity_name != "" else "搭子"
        var tw2 := FONT.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
        draw_string(FONT, Vector2(-tw2 * 0.5, 36.0), nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1.0, 0.88, 0.70, 0.92))

## WP0 几何兜底（贴图缺失时）
func _draw_legacy() -> void:
        var pose := get_silence_pose()
        var now_ms := Time.get_ticks_msec()
        var ph := float(now_ms - silence_started_ms) / 1000.0
        draw_circle(Vector2(0, 12), 13.0, Color(0, 0, 0, 0.30))
        if pose == "work":
                draw_set_transform(Vector2(0.0, sin(ph * 14.0) * 2.0), 0.0, Vector2.ONE)
        var fdir := facing
        if fdir.length() < 0.001:
                fdir = Vector2(0, 1)
        if pose == "tilt":
                fdir = fdir.normalized().rotated(0.44)
        draw_circle(Vector2.ZERO, 14.0, Color(0.88, 0.55, 0.25))
        draw_arc(Vector2.ZERO, 14.0, 0.0, TAU, 24, Color(1.0, 0.86, 0.62), 2.0)
        draw_line(Vector2.ZERO, fdir.normalized() * 19.0, Color(1.0, 0.94, 0.80), 3.5)
        if pose == "tilt":
                draw_string(FONT, Vector2(12.0, -20.0), "？", HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(0.72, 0.92, 1.0))
        elif pose == "sigh":
                for i in 3:
                        var u := fmod(ph * 1.5 + float(i) * 0.33, 1.0)
                        draw_circle(Vector2(12.0 + u * 16.0, -4.0 - u * 18.0), 4.0 * (1.0 - u) + 1.0, Color(0.82, 0.82, 0.80, 0.8 * (1.0 - u * 0.5)))
        elif pose == "work":
                for i in 3:
                        var u2 := fmod(ph * 2.0 + float(i) * 0.33, 1.0)
                        draw_circle(Vector2(-10.0 + float(i) * 10.0, -20.0 - u2 * 8.0), 2.6, Color(1.0, 0.86, 0.45, 0.9 * (1.0 - u2 * 0.4)))
        if pose == "work":
                draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
        var override := bubble_is_override()
        var txt := get_bubble_text()
        var tw := FONT.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
        var bubble := Rect2(-tw * 0.5 - 12.0, -46.0, tw + 24.0, 22.0)
        var sb := _bubble_style()
        sb.bg_color = Color(0.99, 0.97, 0.88, 0.97) if override else Color(0.98, 0.93, 0.80, 0.95)
        sb.border_color = Color(0.70, 0.52, 0.24) if override else Color(0.55, 0.36, 0.18)
        draw_style_box(sb, bubble)
        draw_string(FONT, Vector2(-tw * 0.5, -30.0), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.16, 0.10, 0.06))
        var nm := "搭子"
        var tw2 := FONT.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
        draw_string(FONT, Vector2(-tw2 * 0.5, 36.0), nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1.0, 0.88, 0.70, 0.92))

func _bubble_style() -> StyleBoxFlat:
        if _bubble_sb == null:
                _bubble_sb = StyleBoxFlat.new()
                _bubble_sb.bg_color = Color(0.98, 0.93, 0.80, 0.95)
                _bubble_sb.set_corner_radius_all(8)
                _bubble_sb.border_color = Color(0.55, 0.36, 0.18)
                _bubble_sb.set_border_width_all(1)
        return _bubble_sb