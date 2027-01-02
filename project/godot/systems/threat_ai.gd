class_name ThreatAI
extends Node2D
const IsoView := preload("res://systems/iso_view.gd")
## S0 WP9 批 2 · S0-07 腐犬 AI / 危险预警（F-05 / F-11）—— 全字段只读 s0_threat.json::threat
## 行为链：索敌（昼 aggro_radius_m 4.0 / 夜 night_aggro_radius_m 6.0）→ 追（距出生点 > leash_max_m 8.0 不追 / 目标离开索敌圈 lose_target_after_s 5.0 后丢失）
##         → 前摇 windup_s 0.6 s + 红圈 warning_display_s 0.6 s（≥0.3 s 可见）→ 命中（玩家/搭子 hp −attack_damage_points 8）→ 间隔 attack_cooldown_s 1.2 s
## 口径：玩家/搭子同一套参数（partner_mirror；均 30→2 刀杀由 apply_attack 决定，本节点不双标）；S0 无掉落无经验（death_yield 空，本节点不产掉落）。
## 运行模式：同 StatusTicker —— `--script` 回归脚本默认关（threat_ai.enabled=false，保 wp0/wp1/wp5/wp6/wp7 既有断言确定性），
##           真实运行默认开；脚本里显式 threat_ai.enabled = true（或 --with-status-tick）启用。
## 计时：状态机内部计时用 delta 累加（游戏内秒；Engine.time_scale 下同倍缩放）；日志时间戳用墙钟 Time.get_ticks_msec()。

## S0 数据分离（2026-12-23）· B 类进表：落空宽限读 project/config/s0_exec_rules.json::threat.strike_grace_m（0.6 m，dev_default_pending_glm；缺键回退 0.6 + warn）
func strike_grace_m() -> float:
        var t: GameTables = tables if tables != null else GameTables.get_shared()
        return t.exec_rule("threat", "strike_grace_m", 0.6)

var tables: GameTables = null
var world: GameWorld = null
var api: EntityAPI = null
var player: Entity = null
var partner: Entity = null
var event_v0: EventV0 = null
var enabled: bool = false
## 无 EventV0 或 ev0 未启用时的手动夜段开关（测试用）
var manual_is_night: bool = false

var units: Dictionary = {}          # threat_id → {state, target, t, lose_t, spawn, warn_start_ms, hits, state_since_ms}
var aggro_log: Array = []
var windup_log: Array = []          # {t_ms, threat, target, windup_s, warning_display_s, ring_radius_px}
var hit_log: Array = []             # {t_ms, threat, target, dmg, hp_before, hp_after, hit:bool}
var player_hit_log: Array = []      # 玩家被咬记录（DeathManager 死因判定用：10 s 内 + 3 m 内腐犬）
var ai_time_s: float = 0.0

func configure(p_tables: GameTables, p_world: GameWorld, p_api: EntityAPI, p_player: Entity, p_partner: Entity, p_event: EventV0 = null) -> void:
        tables = p_tables
        world = p_world
        api = p_api
        player = p_player
        partner = p_partner
        event_v0 = p_event
        z_index = 55
        reset()

func reset() -> void:
        units.clear()
        aggro_log.clear()
        windup_log.clear()
        hit_log.clear()
        player_hit_log.clear()
        ai_time_s = 0.0
        manual_is_night = false
        spawner_log.clear()
        spawned_today = 0
        spawn_day = 1
        last_spawn_ms = -1
        spawn_seq = 0
        spawner_enabled = true
        queue_redraw()

func set_enabled(v: bool) -> void:
        enabled = v

## 夜段判定：manual_is_night 强制夜；否则按 EventV0 游戏日计时（time_of_day >= daylight_s；ev0 停用但 time_s 可读时同样生效）
func is_night() -> bool:
        if manual_is_night:
                return true
        if event_v0 != null and is_instance_valid(event_v0) and not event_v0.cfg.is_empty():
                return event_v0.time_of_day() >= event_v0._daylight_s()
        return false

func _new_unit(spawn: Vector2) -> Dictionary:
        return {"state": "idle", "target": "", "t": 0.0, "lose_t": 0.0, "spawn": spawn, "warn_start_ms": 0, "hits": 0, "state_since_ms": Time.get_ticks_msec()}

func _aggro_px(night: bool) -> float:
        var m := tables.threat_aggro_radius_m(night) if tables != null else (6.0 if night else 4.0)
        return m * EntityAPI.PX_PER_M

func _reach_px() -> float:
        var touch := tables.threat_touch_radius_m() if tables != null else 1.2
        return (touch + strike_grace_m()) * EntityAPI.PX_PER_M

## 移速 px/s ← s0_status.json::movement.threat_px_s（60.8 = 1.9 m/s × 32 px/m；与 s0_threat.json::threat.move_speed_mps 同口径，data_separation_test 对账）
func _speed_px() -> float:
        var t: GameTables = tables if tables != null else GameTables.get_shared()
        return t.movement_px_s("threat")

## MAP1/MAP2：腐犬位移统一入口。T-082 物理化（A-103-ENG）：腐犬懒挂脚底物理（EntityAPI.ensure_feet_physics），
## velocity + move_and_slide() —— 深水 mask bake 墙/物件/边界墙物理挡住沿边滑（禁手写 clamp）；
## 浅水减速仍读 walk_speed_mul（逻辑口径不变）；fixture → 旧 clamp。
func _move_unit(o: Entity, goal: Vector2, step_px: float, delta: float) -> Vector2:
        if api != null and api.map_v1_active():
                EntityAPI.ensure_feet_physics(o)
                var to := o.pos.move_toward(goal, step_px * api.walk_speed_mul(o.pos))
                var dir := to - o.pos
                if dir.length() < 0.01:
                        return o.pos
                o.velocity = dir / maxf(delta, 0.0001)
                o.move_and_slide()
                o.velocity = Vector2.ZERO
                return o.pos
        return api.clamp_to_play_area(o.pos.move_toward(goal, step_px))

func _nearest_target(o: Entity, max_px: float) -> Entity:
        var best: Entity = null
        var best_d := max_px
        for t in [player, partner]:
                if t == null or not is_instance_valid(t):
                        continue
                if float(t.state.get("hp", 1.0)) <= 0.0:
                        continue
                var d: float = o.pos.distance_to(t.pos)
                if d <= best_d:
                        best = t
                        best_d = d
        return best

func _set_state(u: Dictionary, s: String) -> void:
        u["state"] = s
        u["state_since_ms"] = Time.get_ticks_msec()

func _process(delta: float) -> void:
        if not enabled or api == null or tables == null:
                return
        ai_time_s += delta
        var now_ms := Time.get_ticks_msec()
        var night := is_night()
        var agg_px := _aggro_px(night)
        var reach_px := _reach_px()
        var speed_px := _speed_px()
        var leash_px := tables.threat_leash_max_m() * EntityAPI.PX_PER_M
        var lose_s := tables.threat_lose_target_after_s()
        var windup_s := tables.threat_windup_s()
        var cooldown_s := tables.threat_attack_cooldown()
        var display_s := tables.threat_warning_display_s()
        # 清掉已不在册（被击杀/清除）的腐犬
        for k in units.keys():
                var ke: Entity = api.get_entity(String(k))
                if ke == null or not is_instance_valid(ke) or ke.entity_kind != "threat":
                        units.erase(k)
        var has_ring := false
        for e in api.all():
                if e == null or not is_instance_valid(e) or e.entity_kind != "threat":
                        continue
                var o := e as WorldObject
                if o == null:
                        continue
                if not units.has(o.id):
                        units[o.id] = _new_unit(o.pos)
                var u: Dictionary = units[o.id]
                var st := String(u["state"])
                match st:
                        "idle":
                                var tgt := _nearest_target(o, agg_px)
                                if tgt != null:
                                        u["target"] = tgt.id
                                        u["lose_t"] = 0.0
                                        _set_state(u, "chase")
                                        aggro_log.append({"t_ms": now_ms, "threat": o.id, "target": tgt.id, "night": night, "dist_m": snappedf(o.pos.distance_to(tgt.pos) / EntityAPI.PX_PER_M, 0.01), "radius_m": snappedf(agg_px / EntityAPI.PX_PER_M, 0.01)})
                        "chase":
                                var tgt2: Entity = api.get_entity(String(u["target"])) if String(u["target"]) != "" else null
                                if tgt2 == null or not is_instance_valid(tgt2) or float(tgt2.state.get("hp", 1.0)) <= 0.0:
                                        _set_state(u, "return")
                                elif o.pos.distance_to(Vector2(u["spawn"])) > leash_px:
                                        _set_state(u, "return")
                                else:
                                        var d := o.pos.distance_to(tgt2.pos)
                                        if d <= reach_px:
                                                u["t"] = windup_s
                                                u["warn_start_ms"] = now_ms
                                                _set_state(u, "windup")
                                                # T-086 A-109-VFX：预警圈由虚变实（biome 键 = eco_id 去 eco_ 前缀；warn_s 读威胁表，计时归零结算不变）
                                                var eco_hit8: Dictionary = EcoRegistry.eco_at(api, tables, o.pos)
                                                var bio8 := String(eco_hit8.get("eco_id", "eco_wl")).trim_prefix("eco_")
                                                # T-086 打回④：--script 回归模式 FXKit 缺席 → 跳过（红圈仍由 _draw 画，不受影响）
                                                var fx: Node = get_node_or_null("/root/FXKit")
                                                if fx != null:
                                                        fx.telegraph(o, windup_s, bio8)
                                                windup_log.append({"t_ms": now_ms, "threat": o.id, "target": tgt2.id, "windup_s": windup_s, "warning_display_s": display_s, "ring_radius_px": snappedf(tables.threat_touch_radius_m() * EntityAPI.PX_PER_M, 0.1)})
                                                has_ring = true
                                        else:
                                                if d > agg_px:
                                                        u["lose_t"] = float(u["lose_t"]) + delta
                                                else:
                                                        u["lose_t"] = 0.0
                                                if float(u["lose_t"]) >= lose_s:
                                                        _set_state(u, "return")
                                                else:
                                                        o.pos = _move_unit(o, tgt2.pos, minf(speed_px * delta, d), delta)
                        "windup":
                                u["t"] = float(u["t"]) - delta
                                has_ring = true
                                if float(u["t"]) <= 0.0:
                                        var tgt3: Entity = api.get_entity(String(u["target"])) if String(u["target"]) != "" else null
                                        var hit := false
                                        var hp0 := 0.0
                                        var hp1 := 0.0
                                        var dmg := tables.threat_attack_damage()
                                        if tgt3 != null and is_instance_valid(tgt3) and o.pos.distance_to(tgt3.pos) <= reach_px and float(tgt3.state.get("hp", 1.0)) > 0.0:
                                                hp0 = float(tgt3.state.get("hp", 0.0))
                                                var dr: Dictionary = tables.apply_damage(tgt3.state, dmg)
                                                hp1 = float(dr.get("hp_after", hp0))
                                                hit = true
                                                u["hits"] = int(u.get("hits", 0)) + 1
                                                if player != null and tgt3 == player:
                                                        player_hit_log.append({"t_ms": now_ms, "threat_id": o.id, "dmg": dmg, "hp_before": hp0, "hp_after": hp1, "windup_ms": now_ms - int(u["warn_start_ms"])})
                                                if hit:
                                                        # T-086 A-109-VFX：受击闪白/轻震（读表）；玩家播 hit 动作（dirs8 S 3f；搭子无帧自动回退）
                                                        var fxi: Node = get_node_or_null("/root/FXKit")
                                                        var t_act: Variant = tgt3.get("_actor")
                                                        var t_sp: CanvasItem = t_act if t_act is CanvasItem else null
                                                        if fxi != null:
                                                                fxi.flash(t_sp)
                                                        if tgt3 == player:
                                                                var p_act: Variant = player.get("_actor")
                                                                if p_act != null and (p_act as Object).has_method("play_once"):
                                                                        (p_act as JintuActorSprite).play_once("hit", 300)
                                                        var st_trauma: Variant = GameTables.get_shared().vfx_val(["fx", "hit", "shake_light_trauma"])
                                                        if fxi != null:
                                                                fxi.add_trauma(float(st_trauma) if st_trauma != null else 0.25)  # whitelist: 表缺键回退（shake_trauma 值域 0–1）
                                        hit_log.append({"t_ms": now_ms, "threat": o.id, "target": String(u["target"]), "dmg": dmg, "hp_before": hp0, "hp_after": hp1, "hit": hit, "windup_ms": now_ms - int(u["warn_start_ms"]), "windup_s_cfg": windup_s})
                                        u["t"] = cooldown_s
                                        _set_state(u, "cooldown")
                        "cooldown":
                                u["t"] = float(u["t"]) - delta
                                if float(u["t"]) <= 0.0:
                                        var tgt4: Entity = api.get_entity(String(u["target"])) if String(u["target"]) != "" else null
                                        if tgt4 == null or not is_instance_valid(tgt4) or float(tgt4.state.get("hp", 1.0)) <= 0.0:
                                                _set_state(u, "return")
                                        else:
                                                _set_state(u, "chase")
                        "return":
                                var sp: Vector2 = u["spawn"]
                                if o.pos.distance_to(sp) <= 4.0:
                                        o.pos = sp
                                        u["target"] = ""
                                        u["lose_t"] = 0.0
                                        _set_state(u, "idle")
                                else:
                                        o.pos = _move_unit(o, sp, speed_px * delta, delta)
        if has_ring or not windup_log.is_empty():
                queue_redraw()

## 玩家最近一次被腐犬咬中的记录（DeathManager：10 s 内）
func last_player_hit(now_ms: int, window_ms: int = 10000) -> Dictionary:
        for i in range(player_hit_log.size() - 1, -1, -1):
                var r: Dictionary = player_hit_log[i]
                if now_ms - int(r.get("t_ms", -999999)) <= window_ms:
                        return r
        return {}

func state_of(threat_id: String) -> String:
        var u: Variant = units.get(threat_id, null)
        if typeof(u) == TYPE_DICTIONARY:
                return String((u as Dictionary).get("state", "idle"))
        return ""

func is_ring_visible() -> bool:
        for k in units.keys():
                if String((units[k] as Dictionary).get("state", "")) == "windup":
                        return true
        return false

func _draw() -> void:
        # 红圈预警：前摇期（windup）画在腐犬脚下；半径 = touch_radius_m（1.2 m）
        if api == null or tables == null:
                return
        var r_px := tables.threat_touch_radius_m() * EntityAPI.PX_PER_M
        var pulse := 0.5 + 0.5 * sin(float(Time.get_ticks_msec()) / 90.0)
        for k in units.keys():
                var u: Dictionary = units[k] as Dictionary
                if String(u.get("state", "")) != "windup":
                        continue
                var e: Entity = api.get_entity(String(k))
                if e == null or not is_instance_valid(e):
                        continue
                # T-093 E1：iso 渲染壳生效 → 预警红圈圆心同实体走 2:1 等距投影（半径仍按逻辑 px≈屏幕 px 绘制）
                var c: Vector2 = IsoView.to_render(e.pos) if IsoView.is_active() else e.pos
                draw_circle(c, r_px, Color(1.0, 0.18, 0.12, 0.16 + 0.10 * pulse))
                draw_arc(c, r_px, 0.0, TAU, 32, Color(1.0, 0.28, 0.20, 0.85), 3.0)
                draw_arc(c, r_px + 4.0, 0.0, TAU, 32, Color(1.0, 0.55, 0.35, 0.35 + 0.25 * pulse), 2.0)

## MAP1c：腐犬 S0 刷怪上限/间隔（s0_map.json::profiles.<active>.threat_spawn，全数值读表）。
## T-084 修根因（2026-12-27）：S1 正式档 active=map2_v1，旧门禁 map_is_v1() 把 map2_v1 档
## 动态补刷整体挡死（spawn_gate 每 tick 记 not_map_v1 → host 实机看不到刷怪）。
## 改走 map_mask_active()（map_v1 / map2_v1 都走掩码+threat_spawn 表）；fixture_wp9 无表仍返回空 → 旧 WP9 行为不变。
func spawn_caps() -> Dictionary:
        if not GameTables.get_shared().map_mask_active():
                return {}
        return GameTables.get_shared().map_threat_spawn_cfg().duplicate(true)

func living_threats() -> int:
        if api == null:
                return 0
        var n := 0
        for e in api.all():
                if e != null and is_instance_valid(e) and e.entity_kind == "threat" and e.is_alive():
                        n += 1
        return n

func threats_on_screen(screen_center: Vector2, half_px: Vector2) -> int:
        if api == null:
                return 0
        var n := 0
        for e in api.all():
                if e != null and is_instance_valid(e) and e.entity_kind == "threat" and e.is_alive():
                        if absf(e.pos.x - screen_center.x) <= half_px.x and absf(e.pos.y - screen_center.y) <= half_px.y:
                                n += 1
        return n

## 刷怪门禁：返回 {ok, reason}。读表键：wander_max / per_day_max / same_point_interval_s / active_max_screen
## S1-B：spawn_caps() 已合并 s1_world.json::threat_spawn_s1（8/4/4）；缺键回退同值（GameTables.FALLBACK_S1_THREAT_SPAWN）
func spawn_gate(now_ms: int, spawned_today: int, last_spawn_ms: int, screen_center: Vector2, half_px: Vector2) -> Dictionary:
        var c := spawn_caps()
        if c.is_empty():
                return {"ok": false, "reason": "not_map_v1"}
        var fb := GameTables.FALLBACK_S1_THREAT_SPAWN
        if living_threats() >= int(c.get("wander_max", fb["wander_max"])):
                return {"ok": false, "reason": "wander_max"}
        if spawned_today >= int(c.get("per_day_max", fb["per_day_max"])):
                return {"ok": false, "reason": "per_day_max"}
        if last_spawn_ms >= 0 and float(now_ms - last_spawn_ms) < float(c.get("same_point_interval_s", fb["same_point_interval_s"])) * 1000.0:
                return {"ok": false, "reason": "interval"}
        if threats_on_screen(screen_center, half_px) >= int(c.get("active_max_screen", fb["active_max_screen"])):
                return {"ok": false, "reason": "active_max_screen"}
        return {"ok": true, "reason": "ok"}

## 合法刷怪点：读表 min_dist_player_m ≥15 m、camp_keepout_m 12 m、biome 权重 >0 → 只在 land 255 上；不可行返回 Vector2.INF
## T-084：门禁同 spawn_caps 改 map_mask_active()（map2_v1 档此前被 map_is_v1 挡死 → no_point）
func pick_spawn_point(salt: int = 0) -> Vector2:
        if not GameTables.get_shared().map_mask_active() or api == null:
                return Vector2.INF
        var t := GameTables.get_shared()
        if t.map_threat_spawn_cfg().is_empty():
                return Vector2.INF
        return Map1Spawner.pick_threat_point(api, t, player.pos if player != null else Vector2.ZERO, salt)

# ================================================================== S1-B #2 动态补充器（WorldLife 每 spawner.tick_interval_s 调一次 spawn_tick）

## 上限/同屏/间隔/距离/keepout 全走 spawn_caps()/spawn_gate()/pick_spawn_point()（读表 = s0_map profile + s1_world.threat_spawn_s1 合并）；
## 夜袭夜常规补充暂停（s1_raid.raid.normal_spawn_paused_during_raid && schedule_by_night[night].count>0）；教学夜（第 1 夜）0。
## 每次 tick 落 spawner_log（上限/间隔/暂停原因可查）；enabled 同 ThreatAI（--script 默认关，测试显式开）。
var spawner_enabled: bool = true
var spawner_log: Array = []
var spawned_today: int = 0
var spawn_day: int = 1
var last_spawn_ms: int = -1
var spawn_seq: int = 0

func spawn_pause_reason(day: int, night: bool) -> String:
        if not night:
                return ""
        if day <= 1:
                return "tutorial_night"
        var gt: GameTables = tables if tables != null else GameTables.get_shared()
        if gt.s1_raid_normal_paused() and gt.s1_raid_count_for_night(day) > 0:
                return "raid_night_paused"
        return ""

func _new_spawn_id() -> String:
        while true:
                spawn_seq += 1
                var cid := "threat_s1_%02d" % spawn_seq
                if api == null or api.get_entity(cid) == null:
                        return cid
        return ""

## 一次补充尝试：返回 {ok, reason, id?, pos?, ...}（同款记录进 spawner_log）
func spawn_tick(now_ms: int, day: int, night: bool, screen_center: Vector2, half_px: Vector2) -> Dictionary:
        var rec := {"t_ms": now_ms, "day": day, "night": night, "spawned_today": spawned_today, "living": living_threats(), "on_screen": threats_on_screen(screen_center, half_px)}
        if not spawner_enabled:
                rec["ok"] = false
                rec["reason"] = "spawner_disabled"
                spawner_log.append(rec)
                return rec
        if day != spawn_day:
                spawn_day = day
                spawned_today = 0
                spawner_log.append({"t_ms": now_ms, "op": "day_reset", "day": day, "spawned_today": 0})
                rec["spawned_today"] = 0
        var pause := spawn_pause_reason(day, night)
        if pause != "":
                rec["ok"] = false
                rec["reason"] = pause
                spawner_log.append(rec)
                return rec
        var caps := spawn_caps()
        if caps.is_empty() or world == null or api == null:
                rec["ok"] = false
                rec["reason"] = "not_map_v1"
                spawner_log.append(rec)
                return rec
        var g := spawn_gate(now_ms, spawned_today, last_spawn_ms, screen_center, half_px)
        if not bool(g.get("ok", false)):
                rec["ok"] = false
                rec["reason"] = String(g.get("reason", "gate"))
                spawner_log.append(rec)
                return rec
        var salt: int = day * 100 + spawned_today + 1
        # T-084「不卡物件」：候选点落在物件实心格（props_grid）上 → 换 salt 重试 ≤5 次；无候选 → no_point
        var p := Vector2.INF
        var used_salt := salt
        var occupancy_tries := 0
        for i in 6:
                var cand := pick_spawn_point(salt + i)
                if cand == Vector2.INF:
                        break
                occupancy_tries += 1
                if api.props_grid != null and api.props_grid.blocked_point(cand):
                        continue
                p = cand
                used_salt = salt + i
                break
        if p == Vector2.INF:
                rec["ok"] = false
                rec["reason"] = "no_point"
                rec["occupancy_tries"] = occupancy_tries
                spawner_log.append(rec)
                return rec
        var id := _new_spawn_id()
        var o := WorldObject.new()
        world.add_child(o)
        o.setup_entity(id, "threat", p)
        # T-085 三生态：按落点生态取独立怪表（s2_ecos.json::threat，hp 缺键回退 s0_threat 口径）；
        # 行为参数（速度/索敌/冷却等）本轮仍共享 s0_threat（已知限制，占位期）；rec 记 eco 供验收
        var eco_hit := EcoRegistry.eco_at(api, tables, p)
        var eco_id := String(eco_hit.get("eco_id", ""))
        var eco_th: Dictionary = (eco_hit.get("eco", {}) as Dictionary).get("threat", {}) as Dictionary
        var hp := float(eco_th.get("hp", tables.threat_hp() if tables != null else 60.0))
        o.configure("threat", 0, hp)
        if eco_th.has("label"):
                o.label = String(eco_th.get("label", ""))
        api.register(o)
        world._objects[id] = o
        spawned_today += 1
        last_spawn_ms = now_ms
        rec["ok"] = true
        rec["reason"] = "ok"
        rec["id"] = id
        rec["eco"] = eco_id
        rec["threat_label"] = String(eco_th.get("label", ""))
        rec["pos"] = [snappedf(p.x, 0.1), snappedf(p.y, 0.1)]
        rec["dist_player_m"] = snappedf(p.distance_to(player.pos) / EntityAPI.PX_PER_M, 0.01) if player != null else -1.0
        rec["dist_camp_m"] = snappedf(p.distance_to(world.home_point) / EntityAPI.PX_PER_M, 0.01)
        rec["spawned_today"] = spawned_today
        rec["living_after"] = living_threats()
        rec["on_screen_after"] = threats_on_screen(screen_center, half_px)
        rec["caps"] = {"wander_max": int(caps.get("wander_max", 0)), "active_max_screen": int(caps.get("active_max_screen", 0)), "per_day_max": int(caps.get("per_day_max", 0)), "same_point_interval_s": float(caps.get("same_point_interval_s", 0.0)), "min_dist_player_m": float(caps.get("min_dist_player_m", 0.0)), "camp_keepout_m": float(caps.get("camp_keepout_m", 0.0))}
        rec["salt"] = used_salt
        rec["occupancy_tries"] = occupancy_tries
        spawner_log.append(rec)
        return rec

func snapshot() -> Dictionary:
        return {"enabled": enabled, "night": is_night(), "units": units.duplicate(true), "aggro_log": aggro_log.duplicate(true), "windup_log": windup_log.duplicate(true), "hit_log": hit_log.duplicate(true), "player_hit_log": player_hit_log.duplicate(true), "ai_time_s": snappedf(ai_time_s, 0.01)}