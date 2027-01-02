class_name GameWorld
extends Node2D
## S0 世界（WP0）：地面 + 资源节点 + 威胁 + 掉落物 + 营地锚点。
## 布局写死（确定性，便于自动化实测与录像复核）；1 米 = EntityAPI.PX_PER_M 像素。

const FONT := preload("res://assets/fonts/LXGWWenKai-Regular.ttf")

const SPAWN_PLAYER := Vector2(640.0, 400.0)
const SPAWN_PARTNER := Vector2(590.0, 432.0)
const HOME_POINT := Vector2(520.0, 548.0)

## kind: resource(subkind tree/rock/grass) | threat | item(subkind wood/stone/flint)
const LAYOUT: Array = [
        {"id": "tree_01", "kind": "resource", "sub": "tree", "pos": Vector2(300, 220), "remaining": 3},
        {"id": "tree_02", "kind": "resource", "sub": "tree", "pos": Vector2(430, 560), "remaining": 3},
        {"id": "tree_03", "kind": "resource", "sub": "tree", "pos": Vector2(980, 250), "remaining": 3},
        {"id": "tree_04", "kind": "resource", "sub": "tree", "pos": Vector2(1150, 540), "remaining": 3},
        {"id": "rock_01", "kind": "resource", "sub": "rock", "pos": Vector2(200, 470), "remaining": 3},
        {"id": "rock_02", "kind": "resource", "sub": "rock", "pos": Vector2(880, 540), "remaining": 3},
        {"id": "rock_03", "kind": "resource", "sub": "rock", "pos": Vector2(1190, 240), "remaining": 3},
        {"id": "grass_01", "kind": "resource", "sub": "grass", "pos": Vector2(520, 300), "remaining": 2},
        {"id": "grass_02", "kind": "resource", "sub": "grass", "pos": Vector2(760, 500), "remaining": 2},
        {"id": "grass_03", "kind": "resource", "sub": "grass", "pos": Vector2(900, 420), "remaining": 2},
        {"id": "grass_04", "kind": "resource", "sub": "grass", "pos": Vector2(240, 340), "remaining": 2},
        {"id": "threat_01", "kind": "threat", "sub": "threat", "pos": Vector2(1060, 400), "hp": 60.0},
        # 保底掉落物 8 件（WP9 批 1 · F-02）：id / 数量按 s0_resource_nodes.json::ground_items（flint×2 / wood×2 / grass×3 / stone×1）
        {"id": "item_wood_01", "kind": "item", "sub": "wood", "pos": Vector2(664, 412)},
        {"id": "item_stone_01", "kind": "item", "sub": "stone", "pos": Vector2(820, 330)},
        {"id": "item_flint_01", "kind": "item", "sub": "flint", "pos": Vector2(470, 170)},
        {"id": "item_flint_02", "kind": "item", "sub": "flint", "pos": Vector2(1100, 170)},
        {"id": "item_wood_02", "kind": "item", "sub": "wood", "pos": Vector2(740, 180)},
        {"id": "item_grass_01", "kind": "item", "sub": "grass", "pos": Vector2(350, 440)},
        {"id": "item_grass_02", "kind": "item", "sub": "grass", "pos": Vector2(470, 480)},
        {"id": "item_grass_03", "kind": "item", "sub": "grass", "pos": Vector2(1130, 330)},
]

var api: EntityAPI = null
var bag: Dictionary = {"wood": 0, "grass": 0, "stone": 0, "flint": 0, "torch": 0, "campfire": 0, "berry": 2}
var _objects: Dictionary = {}
## WP9 批 1 · 统一 bag 入口（S0-04：8 快捷格 + 12 背包格、同类堆叠 ≤ stack_max 20、满包不静默丢失）
var bag_model: BagModel = null
## 资源产出表（只读 s0_resource_nodes.json::nodes.<type>.yield_per_action）与产出流水（证据）
const RESOURCE_CFG_REL := "../config/s0_resource_nodes.json"
var resource_cfg: Dictionary = {}
var yield_log: Array = []

## S1-B #1 资源再生（LAW-1502 §1 · A-069-GLM §3a）：采尽节点于下一游戏日黎明（day tick）原地复活；
##   regen_days ← s1_world.json::nodes.<sub>.regen_days（tree/rock/grass 1、iron_node 2）；regen_enabled_in_S1 ← 同表；
##   抖动 ← s1_world_runtime.json::regen.{jitter_ratio,rng_seed} × s1_visual.json::day.dawn_fade_s（黎明渐变窗中心 ± ratio×窗宽）；
##   中途放弃（未采尽）不进 _depleted_nodes → 不复活、保持进度；复活只换回原 id/原位置/满次数（不新增撒点，不超上限）。
##   regen_enabled 由 WorldLife.set_enabled 同步（--script 回归默认关 → 既有测试零影响）。
const REGEN_SUBKINDS: Array = ["tree", "rock", "grass", "iron_node"]
var regen_enabled: bool = false
var regen_log: Array = []
var depleted_log: Array = []
var _depleted_nodes: Dictionary = {}
var _game_day: int = 1
var _day_len_hint_s: float = 480.0

## WP9a 地表底图层（可换一张底图接口，2026-12-22 晚修订）：读 project/config/s0_art_ground.json
##   mode=tile  → path 这张可平铺底图平铺填满 rect（当前占位：ground_camp_trampled_512）
##   mode=single→ path 这张烘焙总图整张贴满 rect（美术总图到位后只改 config 的 mode/path，不改代码）
## 本切口不做 4 层权重 shader、不做动态暖光/Light2D（营火系统另板）；地面不参与碰撞，可走区仍以 PLAY_RECT 为准。
const GROUND_CFG_REL := "../config/s0_art_ground.json"
var ground_mode: String = "tile"
var _ground_tex: Texture2D = null
var _ground_rect: Rect2 = EntityAPI.PLAY_RECT
var _ground_cfg_loaded: bool = false
## MAP1 双档（s0_map.json）：fixture_wp9 → 旧 1216×520 布局；map_v1 → 2048×1280 + walkmask + 固定种子撒点
var _map_v1: bool = false
## S1-C MAP2 拼装档（s1_map2.json + manifest）：2×2 块 4096×2560
var _map2: bool = false
var _map2_blocks: Array = []
## T-093 E1：2:1 等距渲染壳生效（map2 + s2_tiles.json projection=iso_2_1）→ 地表/物件绘制移交 IsoRender，
## 本节点 _draw 整段跳过；逻辑/物理/walkmask/物件碰撞/物件对象不动
const IsoView = preload("res://systems/iso_view.gd")
var _iso_mode: bool = false
## T-090 / T-091 P0 地块化地图（TileMapLayer + TileSet + Dual Grid）：仅 map2 且 s2_tiles.json enabled 时启用（T-093 起 iso 渲染壳接管）
var _tile_base: S2TileMapLayer = null
var _tile_enabled: bool = false
var map_rect: Rect2 = EntityAPI.PLAY_RECT
var spawn_player: Vector2 = SPAWN_PLAYER
var spawn_partner: Vector2 = SPAWN_PARTNER
var home_point: Vector2 = HOME_POINT

func home() -> Vector2:
        return home_point

func _load_map_profile() -> void:
        var t := GameTables.get_shared()
        _map_v1 = t.map_is_v1()
        _map2 = t.map_is_map2()
        if _map_v1:
                map_rect = t.map_rect()
                spawn_player = t.map_anchor("player_spawn")
                spawn_partner = t.map_anchor("partner_spawn")
                home_point = t.map_anchor("camp")
        elif _map2:
                map_rect = t.map2_world_rect()
                _map2_blocks = t.map2_blocks()
                spawn_player = t.map2_anchor("player_spawn")
                spawn_partner = t.map2_anchor("partner_spawn")
                home_point = t.map2_anchor("camp")
        else:
                map_rect = EntityAPI.PLAY_RECT
                spawn_player = SPAWN_PLAYER
                spawn_partner = SPAWN_PARTNER
                home_point = HOME_POINT

signal item_picked(subkind: String, entity_id: String)

## —— WP9 批 2 · S0-08 放置营火（读 s0_world.json::placement + s0_items.campfire）——
const WORLD_CFG_REL := "../config/s0_world.json"
var world_cfg: Dictionary = {}
var _campfires: Dictionary = {}     # id → WorldObject（已放置营火，放置即点燃）
var _tomb_seq: int = 0
var place_log: Array = []           # 放置 / 拒绝 / 拆除 流水（证据）
var tomb_log: Array = []            # 墓碑落点流水（证据）
## 轮廓半宽 px ← s0_world.json::placement.outline_grid[0] × PX_PER_M / 2（1×1 格 → 16 px；S0 数据分离：原 const PLACE_HALF_PX 作废）
func place_half_px() -> float:
        return GameTables.get_shared().placement_half_px()

func _load_world_cfg() -> void:
        world_cfg = {}
        var p := ProcManager.default_project_dir().path_join("config").path_join("s0_world.json")
        if FileAccess.file_exists(p):
                var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(p))
                if d is Dictionary:
                        world_cfg = d
        if world_cfg.is_empty():
                push_warning("GameWorld: s0_world.json 缺失 → 使用工程缺省（营地 8 m / 1×1 轮廓）")

## 合法放置半径（距营地中心 ≤ 8 m，s0_world.json::placement.legal_rule；读 s0_map.json::safe.camp_build_radius_m）
func campfire_place_radius_m() -> float:
        return GameTables.get_shared().map_camp_build_radius_m()

## 已点燃（已放置）营火数量 / id 列表
func lit_campfire_count() -> int:
        return _campfires.size()

func campfire_ids() -> Array:
        var out: Array = []
        for k in _campfires.keys():
                out.append(String(k))
        out.sort()
        return out

## WP9 批 3 · F-06：已点燃营火坐标（夜色暖光用；放置即点燃 → 全部 lit=true）
func campfire_positions() -> Array:
        var out: Array = []
        for k in _campfires.keys():
                var o: WorldObject = _campfires[k] as WorldObject
                if o != null and is_instance_valid(o):
                        out.append({"id": String(k), "pos": o.pos, "lit": true})
        return out

## 营火回温判定：3 m 内（s0_status.temp.campfire_radius_m）
func near_campfire(pos: Vector2) -> bool:
        var r_px := GameTables.get_shared().campfire_radius_m() * EntityAPI.PX_PER_M
        for k in _campfires.keys():
                var o: WorldObject = _campfires[k] as WorldObject
                if o != null and is_instance_valid(o) and o.pos.distance_to(pos) <= r_px:
                        return true
        return false

func nearest_campfire_dist_m(pos: Vector2) -> float:
        var best := 99999.0
        for k in _campfires.keys():
                var o: WorldObject = _campfires[k] as WorldObject
                if o != null and is_instance_valid(o):
                        best = minf(best, o.pos.distance_to(pos) / EntityAPI.PX_PER_M)
        return best

## 放置合法性（S0-08）：距营地中心 ≤ 8 m 且与实体无重叠 → 绿 / 否则红；无网格吸附（位置 = 点击点）
func evaluate_campfire(pos: Vector2) -> Dictionary:
        var home := home_point
        var dist_m := pos.distance_to(home) / EntityAPI.PX_PER_M
        var in_range := dist_m <= campfire_place_radius_m()
        var walk_ok := true
        if GameTables.get_shared().map_mask_active() and api != null:
                walk_ok = api.walk_status_at(pos) == EntityAPI.WALK_LAND
        var overlap_id := ""
        for e in api.all():
                if e == null or not is_instance_valid(e):
                        continue
                var r := 16.0
                if e.has_method("get_hit_radius"):
                        r = float(e.call("get_hit_radius"))
                if e.pos.distance_to(pos) < r + place_half_px():
                        overlap_id = e.id
                        break
        var ok := in_range and overlap_id == "" and walk_ok
        var txt := ""
        if ok:
                txt = "可放置（距营地 %.1f m ≤ 8 m，无重叠）" % dist_m
        elif not in_range:
                txt = "放不下：距营地 %.1f m（需 ≤ 8 m）" % dist_m
        elif not walk_ok:
                txt = "放不下：脚下不可放置（水面/浅滩/雾带）"
        else:
                txt = "放不下：与 %s 重叠" % overlap_id
        return {"ok": ok, "in_range": in_range, "walk_ok": walk_ok, "dist_m": dist_m, "overlap": overlap_id != "", "overlap_id": overlap_id, "text": txt}

## 放置营火：合法 + bag campfire ≥ 1 → 消耗 campfire×1 → 生成营火实体（放置即点亮）；位置 = 点击点（无网格吸附）
func place_campfire(pos: Vector2, by: String = "player") -> Dictionary:
        var chk := evaluate_campfire(pos)
        if not bool(chk["ok"]):
                place_log.append({"t_ms": Time.get_ticks_msec(), "op": "reject", "pos": [snappedf(pos.x, 0.1), snappedf(pos.y, 0.1)], "by": by, "reason": "red", "text": String(chk["text"])})
                return {"ok": false, "event": "place", "placed": false, "text": String(chk["text"]), "color": "red", "check": chk}
        if int(bag.get("campfire", 0)) < 1:
                var t0 := "快捷栏没有 营火（%s×0）" % ResourceNames.display("campfire")
                place_log.append({"t_ms": Time.get_ticks_msec(), "op": "reject", "pos": [snappedf(pos.x, 0.1), snappedf(pos.y, 0.1)], "by": by, "reason": "no_item", "text": t0})
                return {"ok": false, "event": "place", "placed": false, "text": t0, "color": "red", "check": chk}
        if not bag_model.remove("campfire", 1):
                return {"ok": false, "event": "place", "placed": false, "text": "营火数量不足", "color": "red", "check": chk}
        var nid := "campfire_%02d" % (_campfires.size() + 1)
        var o := WorldObject.new()
        add_child(o)
        o.setup_entity(nid, "campfire", pos)
        o.configure("campfire", 0, 0.0)
        api.register(o)
        _campfires[nid] = o
        var txt := "放置 营火（%s）→ 点燃，距营地 %.1f m；营火 %d→%d" % [nid, float(chk["dist_m"]), int(bag.get("campfire", 0)) + 1, int(bag.get("campfire", 0))]
        place_log.append({"t_ms": Time.get_ticks_msec(), "op": "place", "id": nid, "pos": [snappedf(pos.x, 0.1), snappedf(pos.y, 0.1)], "by": by, "dist_m": snappedf(float(chk["dist_m"]), 0.01), "campfire_after": int(bag.get("campfire", 0)), "text": txt})
        queue_redraw()
        return {"ok": true, "event": "place", "placed": true, "id": nid, "pos": pos, "dist_m": float(chk["dist_m"]), "text": txt, "color": "green"}

## 拆除营火：拆返 floor(成本×0.7) = 菌材×1 + 焦壳×1（读 s0_items.campfire.dismantle_return_floor）；满包先校验（不静默丢失，实体保留）
func dismantle_campfire(id: String, by: String = "player") -> Dictionary:
        var o: WorldObject = _campfires.get(id, null) as WorldObject
        if o == null or not is_instance_valid(o):
                return {"ok": false, "event": "dismantle", "text": "没有这处营火：%s" % id}
        var ret := GameTables.get_shared().campfire_dismantle_floor()
        for k in ret.keys():
                if not bag_model.can_add(String(k), int(ret[k])):
                        var tf := "背包已满：拆返放不下 %s×%d" % [ResourceNames.display(String(k)), int(ret[k])]
                        place_log.append({"t_ms": Time.get_ticks_msec(), "op": "dismantle_reject", "id": id, "by": by, "text": tf})
                        return {"ok": false, "event": "dismantle", "text": tf, "bag_full": true}
        var got := {}
        for k in ret.keys():
                bag_model.add(String(k), int(ret[k]), "dismantle", by)
                got[String(k)] = int(ret[k])
        _campfires.erase(id)
        _deplete(o)
        var txt := "拆除 营火（%s）：返还 %s（70%% floor，30%% 耗损）" % [id, _yield_text(got)]
        place_log.append({"t_ms": Time.get_ticks_msec(), "op": "dismantle", "id": id, "by": by, "return": got.duplicate(), "bag": bag.duplicate(), "text": txt})
        return {"ok": true, "event": "dismantle", "return": got, "text": txt, "bag": bag.duplicate()}

## 墓碑（S0-03 软核：死亡点 loot_drop，可拾回）
func spawn_tombstone(pos: Vector2, loot: Dictionary, lost: Dictionary = {}) -> Dictionary:
        if loot.is_empty():
                return {}
        if GameTables.get_shared().map_mask_active() and api != null:
                pos = api.clamp_to_walkable(pos)
        _tomb_seq += 1
        var tid := "tombstone_%02d" % _tomb_seq
        var o := WorldObject.new()
        add_child(o)
        o.setup_entity(tid, "loot_drop", pos)
        o.configure("loot_drop", 0, 0.0)
        o.label = "墓碑"
        o.loot = loot.duplicate()
        api.register(o)
        _objects[tid] = o
        tomb_log.append({"t_ms": Time.get_ticks_msec(), "id": tid, "pos": [snappedf(pos.x, 0.1), snappedf(pos.y, 0.1)], "loot": loot.duplicate(), "permanent_lost": lost.duplicate()})
        queue_redraw()
        return {"id": tid, "loot": loot.duplicate()}

func layout_entries() -> Array:
        var t := GameTables.get_shared()
        if _map_v1:
                return Map1Spawner.generate(api, t)
        if _map2:
                var out: Array = Map1Spawner.generate(api, t)
                for n in t.map2_iron_nodes():
                        out.append({"id": String(n.get("id", "")), "kind": "resource", "sub": "iron_node", "pos": n.get("pos", Vector2.ZERO), "remaining": 3})
                return out
        return LAYOUT

func _spawn_layout() -> void:
        for entry in layout_entries():
                var o := WorldObject.new()
                add_child(o)
                o.setup_entity(String(entry["id"]), String(entry["kind"]), entry["pos"])
                o.configure(String(entry["sub"]), int(entry.get("remaining", 0)), float(entry.get("hp", 0.0)))
                api.register(o)
                _objects[o.id] = o

# ------------------------------------------------ T-081 物件层小样（A-098-ENG §1/§2）
## 读 config/s2_props.json（56 号真源：pos_m/footprint_m/visual 代码零硬编码）：
##   独立物件（可采集 harvestable / 不可采集 decor）+ 实心网格 props_grid（注入 EntityAPI，
##   玩家 WASD/点地、搭子、腐犬三入口统一撞树/石/墙沿边滑）。仅 map2 活动档挂载，
##   fixture/map_v1 回归零影响。撒点守卫：footprint 覆盖 spawn/营地锚点、非 land 格 → 跳过并记日志。

var props_grid: PropsGrid = null
var props_spawn_log: Array = []
## id → configure_prop 入参（重开一局 / 再生复活时重建辨识配置用）
var _prop_cfgs: Dictionary = {}

## 节点 remaining（与 Map1Spawner._entry 同口径：s0_resource_nodes.actions_to_deplete → 类别缺省）
func _prop_remaining(sub: String) -> int:
        var rem := 3
        if sub == "grass":
                rem = 2
        var nodes: Variant = resource_cfg.get("nodes", null)
        if typeof(nodes) == TYPE_DICTIONARY and (nodes as Dictionary).has(sub):
                var nd: Variant = (nodes as Dictionary)[sub]
                if typeof(nd) == TYPE_DICTIONARY and (nd as Dictionary).has("actions_to_deplete"):
                        rem = int((nd as Dictionary)["actions_to_deplete"])
        return rem

func _spawn_props() -> void:
        props_grid = null
        props_spawn_log.clear()
        _prop_cfgs.clear()
        if not GameTables.get_shared().map_is_map2():
                return
        var t := GameTables.get_shared()
        if not t.s2_props_enabled():
                push_warning("GameWorld: s2_props 未启用/空表 → 物件层小样跳过")
                return
        props_grid = PropsGrid.new()
        props_grid.configure(t.s2_props_grid_cell_px())
        var ppm := t.map2_px_per_m()
        var defs := t.s2_props_defaults()
        var n_h := 0
        var n_d := 0
        var n_skip := 0
        for e in t.s2_props_list():
                var d: Dictionary = e as Dictionary
                var pid := String(d.get("id", ""))
                var sub := String(d.get("sub", ""))
                var def: Dictionary = (defs.get(sub, {}) as Dictionary) if defs.has(sub) else {}
                var pm: Array = d.get("pos_m", []) as Array
                if def.is_empty() or pm.size() < 2:
                        props_spawn_log.append({"op": "skip", "id": pid, "reason": "no_default_or_bad_pos"})
                        n_skip += 1
                        continue
                var pos := Vector2(float(pm[0]), float(pm[1])) * ppm
                var fp: Array = def.get("footprint_m", [1.0, 1.0]) as Array
                var fp_size := Vector2(float(fp[0]), float(fp[1])) * ppm
                var rect := Rect2(pos - fp_size * 0.5, fp_size)
                if rect.has_point(spawn_player) or rect.has_point(home_point):
                        props_spawn_log.append({"op": "skip", "id": pid, "reason": "anchor_overlap", "pos": [snappedf(pos.x, 0.1), snappedf(pos.y, 0.1)]})
                        n_skip += 1
                        continue
                if api != null and api.map_v1_active() and api.walk_status_at(pos) != EntityAPI.WALK_LAND:
                        props_spawn_log.append({"op": "skip", "id": pid, "reason": "not_land", "pos": [snappedf(pos.x, 0.1), snappedf(pos.y, 0.1)]})
                        n_skip += 1
                        continue
                var harvestable := bool(def.get("harvestable", false))
                var blocking := bool(def.get("blocking", true))
                var o := WorldObject.new()
                add_child(o)
                o.setup_entity(pid, "resource" if harvestable else "prop", pos)
                if harvestable:
                        o.configure(sub, _prop_remaining(sub), 0.0)
                else:
                        o.configure(sub, 0, 0.0)
                var pcfg := {"harvestable": harvestable, "visual": def.get("visual", {}), "art": String(def.get("art", ""))}
                o.configure_prop(pcfg)
                api.register(o)
                _objects[o.id] = o
                _prop_cfgs[o.id] = pcfg
                if blocking:
                        props_grid.register_rect(rect)
                        _attach_prop_body(o, fp_size)
                if harvestable:
                        n_h += 1
                else:
                        n_d += 1
                props_spawn_log.append({"op": "spawn", "id": pid, "sub": sub, "harvestable": harvestable, "blocking": blocking, "pos": [snappedf(pos.x, 0.1), snappedf(pos.y, 0.1)], "footprint_px": [snappedf(fp_size.x, 0.1), snappedf(fp_size.y, 0.1)]})
        var eco_counts := _spawn_eco_props(ppm)
        n_h += int(eco_counts.get("h", 0))
        n_d += int(eco_counts.get("d", 0))
        n_skip += int(eco_counts.get("skip", 0))
        if api != null:
                api.props_grid = props_grid
        props_spawn_log.append({"op": "summary", "harvestable": n_h, "decor": n_d, "skip": n_skip, "solid_cells": (props_grid.solid_cell_count() if props_grid != null else 0)})
        queue_redraw()

## T-085 三生态独立体系（A-106-ENG，占位素材版）：s2_ecos.json 各生态 props 独立生成
## （废土荒原/绿洲/变异区；ID 前缀 wl_/oa_/mu_ 隔离〔A-106-PLAY 火花分域口径为真源〕，名称/产出读各生态独立表）。
## 串戏保护三重门：
##   ① 落点 biome→eco 映射（s2_ecos.json::biome_to_eco）必须等于物件所属生态，否则 skip=eco_mismatch；
##   ② 落点在过渡带 band（boundary.prop_keepout_band_m）内 skip=transition_band（EcoRegistry 八向采样）；
##   ③ 物件 ID 必须带本生态前缀（表侧约定，tests/eco_independence_test.gd 断言）。
## 返回 {h, d, skip}（GDScript 整形按值传参，计数由调用方合并进 summary）
func _spawn_eco_props(ppm: float) -> Dictionary:
        var counts := {"h": 0, "d": 0, "skip": 0}
        var t := GameTables.get_shared()
        if not t.s2_ecos_enabled():
                return counts
        var ecos := t.s2_ecos_list()
        for eco_key in ecos.keys():
                var eco_id := String(eco_key)
                var eco: Dictionary = ecos[eco_key] as Dictionary
                var prefix := String(eco.get("prefix", ""))
                var defs: Dictionary = eco.get("defaults", {}) as Dictionary
                var plist: Array = eco.get("props", []) as Array
                for pe in plist:
                        var pd: Dictionary = pe as Dictionary
                        var pid := String(pd.get("id", ""))
                        var sub := String(pd.get("sub", ""))
                        var pm: Array = pd.get("pos_m", []) as Array
                        var def: Dictionary = (defs.get(sub, {}) as Dictionary) if defs.has(sub) else {}
                        if def.is_empty() or pm.size() < 2 or pid == "" or not pid.begins_with(prefix):
                                props_spawn_log.append({"op": "skip", "id": pid, "eco": eco_id, "reason": "no_default_or_bad_id_or_pos"})
                                counts["skip"] = int(counts["skip"]) + 1
                                continue
                        var pos := Vector2(float(pm[0]), float(pm[1])) * ppm
                        var fp: Array = def.get("footprint_m", [1.0, 1.0]) as Array
                        var fp_size := Vector2(float(fp[0]), float(fp[1])) * ppm
                        var rect := Rect2(pos - fp_size * 0.5, fp_size)
                        if rect.has_point(spawn_player) or rect.has_point(home_point):
                                props_spawn_log.append({"op": "skip", "id": pid, "eco": eco_id, "reason": "anchor_overlap", "pos": [snappedf(pos.x, 0.1), snappedf(pos.y, 0.1)]})
                                counts["skip"] = int(counts["skip"]) + 1
                                continue
                        if api == null:
                                props_spawn_log.append({"op": "skip", "id": pid, "eco": eco_id, "reason": "no_api"})
                                counts["skip"] = int(counts["skip"]) + 1
                                continue
                        var hit := EcoRegistry.eco_at(api, t, pos)
                        if String(hit.get("eco_id", "")) != eco_id:
                                props_spawn_log.append({"op": "skip", "id": pid, "eco": eco_id, "reason": "eco_mismatch", "pos": [snappedf(pos.x, 0.1), snappedf(pos.y, 0.1)]})
                                counts["skip"] = int(counts["skip"]) + 1
                                continue
                        if EcoRegistry.in_transition_band(api, t, pos):
                                props_spawn_log.append({"op": "skip", "id": pid, "eco": eco_id, "reason": "transition_band", "pos": [snappedf(pos.x, 0.1), snappedf(pos.y, 0.1)]})
                                counts["skip"] = int(counts["skip"]) + 1
                                continue
                        var harvestable := bool(def.get("harvestable", false))
                        var blocking := bool(def.get("blocking", true))
                        var o := WorldObject.new()
                        add_child(o)
                        o.setup_entity(pid, "resource" if harvestable else "prop", pos)
                        if harvestable:
                                o.configure(sub, _prop_remaining(sub), 0.0)
                        else:
                                o.configure(sub, 0, 0.0)
                        var pcfg := {"harvestable": harvestable, "visual": def.get("visual", {}), "art": String(def.get("art", "")), "label": String(pd.get("label", ""))}
                        o.configure_prop(pcfg)
                        api.register(o)
                        _objects[o.id] = o
                        _prop_cfgs[o.id] = pcfg
                        if blocking:
                                props_grid.register_rect(rect)
                                _attach_prop_body(o, fp_size)
                        if harvestable:
                                counts["h"] = int(counts["h"]) + 1
                        else:
                                counts["d"] = int(counts["d"]) + 1
                        props_spawn_log.append({"op": "spawn", "id": pid, "sub": sub, "eco": eco_id, "harvestable": harvestable, "blocking": blocking, "pos": [snappedf(pos.x, 0.1), snappedf(pos.y, 0.1)], "footprint_px": [snappedf(fp_size.x, 0.1), snappedf(fp_size.y, 0.1)]})
        return counts

## T-082（A-099-ENG §B）：blocking 物件挂 child StaticBody2D + RectangleShape2D（=footprint，贴地居中于脚底锚点，
## collision_layer=2）→ 玩家/搭子 move_and_slide() 物理撞墙被挡，替代手写 clamp/if 边界。
func _attach_prop_body(o: WorldObject, fp_size: Vector2) -> void:
        var body := StaticBody2D.new()
        body.name = "PropBody"
        body.collision_layer = 2
        body.collision_mask = 0
        var cs := CollisionShape2D.new()
        var sh := RectangleShape2D.new()
        sh.size = fp_size
        cs.shape = sh
        body.add_child(cs)
        o.add_child(body)

## T-082：地图边界物理墙（map 档四边 StaticBody2D，厚度读 s2_props.json::world_wall_thickness_px）
## —— 无限世界物理封死；fixture 冻结档不建墙（旧 clamp 口径回归不受影响）。
func _spawn_world_walls() -> void:
        if not GameTables.get_shared().map_mask_active():
                return
        var t := GameTables.get_shared().s2_props_wall_thickness_px()
        var r := map_rect
        var walls := [
                Rect2(r.position.x - t, r.position.y - t, r.size.x + t * 2.0, t),
                Rect2(r.position.x - t, r.end.y, r.size.x + t * 2.0, t),
                Rect2(r.position.x - t, r.position.y, t, r.size.y),
                Rect2(r.end.x, r.position.y, t, r.size.y),
        ]
        for wr in walls:
                var body := StaticBody2D.new()
                body.name = "WorldWall"
                body.collision_layer = 2
                body.collision_mask = 0
                var cs := CollisionShape2D.new()
                var sh := RectangleShape2D.new()
                sh.size = wr.size
                cs.shape = sh
                body.add_child(cs)
                body.position = wr.get_center()
                add_child(body)

## 物件层证据快照（测试/复核用）
func props_info() -> Dictionary:
        return {
                "grid_cell_px": (props_grid.cell_px if props_grid != null else 0.0),
                "solid_cells": (props_grid.solid_cell_count() if props_grid != null else 0),
                "rects": (props_grid.rect_count() if props_grid != null else 0),
                "log": props_spawn_log.duplicate(true),
        }

# ------------------------------------------------ LAW-1702 收口：walkmask mask bake（A-103-ENG）
## walkmask blocked 格烘焙为物理碰撞体 —— 深水/不可走区域 StaticBody2D 物理挡墙，
## player/partner 旧深水 HACK-WORKAROUND（9ed1e9b..84a1a16）按其四要素移除条件正式删除。
## 口径：逐格判定与 walk_status_at 同源（块 walkmask 图 + connector 覆盖优先，connector 未覆盖/-1 回退块态）；
## 只烘 WALK_BLOCKED（浅水仍 ×shallow_speed_mul 可走）；同行连续 blocked 合并横条 + 相邻行同宽条纵向合并压 shape 数；
## fixture 档不烘（旧 clamp 口径零回归）。粒度/阈值全读表（walkmask_cell_px / walk_thresholds），零硬编码。

var mask_bake_log: Array = []

## mask bake 证据快照（测试/复核用）
func mask_bake_info() -> Dictionary:
        return {"log": mask_bake_log.duplicate(true)}

func _spawn_walkmask_walls() -> void:
        mask_bake_log.clear()
        if api == null or not api.map_v1_active():
                return
        var t := GameTables.get_shared()
        var r: Rect2 = t.map2_world_rect() if t.map_is_map2() else t.map_rect()
        var cell := maxf(1.0, t.map_walkmask_cell_px())
        var th_default: Dictionary = {"land_min": 250.0, "shallow_min": 64.0, "shallow_max": 192.0}
        var th: Dictionary = t.map_walk_thresholds() if t.map_walk_thresholds().size() > 0 else th_default
        # map2：块图 + 块阈值（walkmask_cell_px 取首个 present 块表值）；map1：单图
        var imgs: Array = []   # [rect, Image, th]
        if t.map_is_map2():
                var tile: Vector2 = t.map2_tile_size()
                for b in _map2_blocks:
                        if not bool(b.get("present", false)):
                                continue
                        var col: int = int(b.get("col", 0))
                        var row: int = int(b.get("row", 0))
                        var pos := Vector2(float(col) * tile.x, float(row) * tile.y)
                        cell = maxf(1.0, float(b.get("walkmask_cell_px", cell)))
                        var bth: Dictionary = (b.get("walk_thresholds", {}) as Dictionary)
                        imgs.append([Rect2(pos, tile), api.map2_block_walk_image(b), bth if bth.size() > 0 else th_default, true])
                r = t.map2_world_rect()
        else:
                imgs.append([r, api.walkmask_image(), th, false])
        var ms0 := Time.get_ticks_msec()
        var conns: Array = t.map2_connectors() if t.map_is_map2() else []
        var cols := int(ceil(r.size.x / cell))
        var rows := int(ceil(r.size.y / cell))
        var shapes: Array[Rect2] = []
        var open: Dictionary = {}
        var n_sampled := 0
        var n_blocked := 0
        for gy in rows:
                var py := r.position.y + (float(gy) + 0.5) * cell
                var runs: Array = []
                var run_start := -1
                for gx in cols + 1:
                        var blocked := false
                        if gx < cols:
                                var p := Vector2(r.position.x + (float(gx) + 0.5) * cell, py)
                                var st := -1   # -1 = blocked 回退待算；LAND/SHALLOW = 可走
                                for c in conns:
                                        if (c.get("rect", Rect2()) as Rect2).has_point(p):
                                                st = _bake_conn_status(api.connector_walk_image(c), c, p)
                                                break
                                if st == -1:
                                        for it in imgs:
                                                var ir: Rect2 = it[0]
                                                if not ir.has_point(p):
                                                        continue
                                                var img: Image = it[1]
                                                if img == null:
                                                        st = EntityAPI.WALK_BLOCKED if bool(it[3]) else EntityAPI.WALK_LAND   # map2 缺图=blocked / map1 缺图=land（与 walk_status_at 一致）
                                                        break
                                                var ith: Dictionary = it[2]
                                                var lp := p - ir.position
                                                var ix := clampi(int(floor(lp.x / cell)), 0, img.get_width() - 1)
                                                var iy := clampi(int(floor(lp.y / cell)), 0, img.get_height() - 1)
                                                var v := int(round(img.get_pixel(ix, iy).r * 255.0))
                                                if v >= float(ith.get("land_min", 250.0)):
                                                        st = EntityAPI.WALK_LAND
                                                elif v >= float(ith.get("shallow_min", 64.0)) and v <= float(ith.get("shallow_max", 192.0)):
                                                        st = EntityAPI.WALK_SHALLOW
                                                break
                                n_sampled += 1
                                blocked = st == -1
                                if blocked:
                                        n_blocked += 1
                        if blocked and run_start < 0:
                                run_start = gx
                        elif not blocked and run_start >= 0:
                                runs.append(Vector2i(run_start, gx))
                                run_start = -1
                var next_open: Dictionary = {}
                for run in runs:
                        var key := "%d_%d" % [run.x, run.y]
                        if open.has(key):
                                var rc: Rect2 = open[key]
                                rc.size.y += cell
                                next_open[key] = rc
                        else:
                                next_open[key] = Rect2(Vector2(r.position.x + float(run.x) * cell, r.position.y + float(gy) * cell), Vector2(float(run.y - run.x) * cell, cell))
                for k in open.keys():
                        if not next_open.has(k):
                                shapes.append(open[k])
                open = next_open
        for k in open.keys():
                shapes.append(open[k])
        if not shapes.is_empty():
                var body := StaticBody2D.new()
                body.name = "WalkmaskWall"
                body.collision_layer = 2
                body.collision_mask = 0
                for rc in shapes:
                        var cs := CollisionShape2D.new()
                        var sh := RectangleShape2D.new()
                        sh.size = rc.size
                        cs.shape = sh
                        cs.position = rc.get_center()
                        body.add_child(cs)
                add_child(body)
        mask_bake_log.append({"op": "summary", "cell_px": cell, "cells": n_sampled, "blocked_cells": n_blocked, "shapes": shapes.size(), "ms": Time.get_ticks_msec() - ms0,
                "rect": [snappedf(r.position.x, 0.1), snappedf(r.position.y, 0.1), snappedf(r.size.x, 0.1), snappedf(r.size.y, 0.1)]})

## connector 覆盖格状态（与 EntityAPI._connector_walk_status 同口径）：LAND/SHALLOW；-1 = v==0 或出阈值/缺图 → 回退块态
func _bake_conn_status(img: Image, conn: Dictionary, p: Vector2) -> int:
        if img == null or not bool(conn.get("present", true)):
                return -1
        var rect: Rect2 = conn.get("rect", Rect2())
        var ccell := maxi(1, int(conn.get("cell_px", 4)))
        var local := p - rect.position
        var gx := clampi(int(floor(local.x / float(ccell))), 0, img.get_width() - 1)
        var gy := clampi(int(floor(local.y / float(ccell))), 0, img.get_height() - 1)
        var v := int(round(img.get_pixel(gx, gy).r * 255.0))
        if v == 0:
                return -1
        if v >= 250:
                return EntityAPI.WALK_LAND
        if v >= 64 and v <= 192:
                return EntityAPI.WALK_SHALLOW
        return -1

## F-13 重开一局：清掉已耗节点 / 已拾掉落 / 放置物 / 墓碑 / 流水，实体回开档布局（22）
func reset_world() -> void:
        # 节点/掉落/墓碑（_objects）与已放置营火（_campfires）全清，实体回开档布局
        var kill_ids: Array = []
        for id in _objects.keys():
                kill_ids.append(id)
        for id in _campfires.keys():
                if not kill_ids.has(id):
                        kill_ids.append(id)
        for id in kill_ids:
                var o: Entity = _objects.get(id, _campfires.get(id, null)) as Entity
                if o != null and is_instance_valid(o):
                        api.unregister(o.id)
                        o.queue_free()
        _objects.clear()
        _campfires.clear()
        _tomb_seq = 0
        yield_log.clear()
        place_log.clear()
        tomb_log.clear()
        # S1-B #1：重开一局 → 再生登记/流水清零，时钟回第 1 天
        _depleted_nodes.clear()
        depleted_log.clear()
        regen_log.clear()
        _game_day = 1
        _spawn_layout()
        _spawn_props()
        queue_redraw()

func _load_ground_cfg() -> void:
        _ground_cfg_loaded = true
        _ground_tex = null
        _ground_rect = EntityAPI.PLAY_RECT
        ground_mode = "tile"
        # S1-C MAP2：地面按块在 _draw 拼（每块 2048×1280），不读单张烘焙总图
        if GameTables.get_shared().map_is_map2():
                _ground_rect = map_rect
                ground_mode = "single"
                texture_repeat = CanvasItem.TEXTURE_REPEAT_DISABLED
                return
        # MAP1：地表读取优先级 profile(s0_map.json::map_v1.ground) > s0_art_ground.json（后者不改）
        var pg: Dictionary = GameTables.get_shared().map_ground()
        if not pg.is_empty():
                ground_mode = String(pg.get("mode", "single")).strip_edges().to_lower()
                var parr: Array = pg.get("rect", []) as Array
                if parr.size() == 4:
                        _ground_rect = Rect2(float(parr[0]), float(parr[1]), float(parr[2]), float(parr[3]))
                _ground_tex = JintuArt.tex(String(pg.get("path", "")))
                if ground_mode != "single":
                        ground_mode = "tile"
                if _ground_tex == null:
                        _ground_tex = JintuArt.tex(JintuArt.TERRAIN_CAMP)
                texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED if ground_mode == "tile" else CanvasItem.TEXTURE_REPEAT_DISABLED
                return
        var p := ProcManager.default_project_dir().path_join("config").path_join("s0_art_ground.json")
        if FileAccess.file_exists(p):
                var d = JSON.parse_string(FileAccess.get_file_as_string(p))
                if d is Dictionary:
                        ground_mode = String((d as Dictionary).get("mode", "tile")).strip_edges().to_lower()
                        var arr: Array = (d as Dictionary).get("rect", [])
                        if arr.size() == 4:
                                _ground_rect = Rect2(float(arr[0]), float(arr[1]), float(arr[2]), float(arr[3]))
                        _ground_tex = JintuArt.tex(String((d as Dictionary).get("path", "")))
        if ground_mode != "single":
                ground_mode = "tile"
        if _ground_tex == null:
                _ground_tex = JintuArt.tex(JintuArt.TERRAIN_CAMP)   # 配置缺失/路径失效 → 回退占位平铺
        texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED if ground_mode == "tile" else CanvasItem.TEXTURE_REPEAT_DISABLED

## 地表层当前生效参数（测试/复核用）
func ground_draw_info() -> Dictionary:
        var info := {
                "mode": ground_mode,
                "tile": ground_mode == "tile",
                "rect": _ground_rect,
                "tex": _ground_tex.resource_path if _ground_tex != null else "",
                "tex_size": _ground_tex.get_size() if _ground_tex != null else Vector2.ZERO,
                "texture_repeat": texture_repeat,
        }
        if _map2:
                var blk_out: Array = []
                for b in _map2_blocks:
                        blk_out.append({"id": String(b.get("id", "")), "col": b.get("col"), "row": b.get("row"), "present": bool(b.get("present", false)), "ground": String(b.get("ground", ""))})
                info["map2_blocks"] = blk_out
                info["seam"] = GameTables.get_shared().map2_seam()
                var conn_out: Array = []
                for c in GameTables.get_shared().map2_connectors():
                        conn_out.append({"id": String(c.get("id", "")), "kind": String(c.get("kind", "")), "rect": c.get("rect", Rect2()), "ground": String(c.get("ground", "")), "present": bool(c.get("present", false))})
                info["connectors"] = conn_out
        return info

func build(p_api: EntityAPI) -> void:
        api = p_api
        _load_map_profile()
        _load_ground_cfg()
        _load_resource_cfg()
        _load_world_cfg()
        bag_model = BagModel.new()
        bag_model.configure(bag, GameTables.get_shared().items_cfg)
        _spawn_layout()
        _spawn_props()
        _spawn_world_walls()
        _spawn_walkmask_walls()
        _setup_tile_layers()
        queue_redraw()

## T-090 P0：建立 TileMapLayer（Base + Dual 子层）并上屏；贴图/配置缺失则保持 _tile_enabled=false 回退 baked 大图
func _setup_tile_layers() -> void:
        _tile_enabled = false
        _tile_base = null
        _iso_mode = IsoView.is_active()
        if _iso_mode:
                # T-093 E1：iso 渲染壳由 main 的 IsoRender 建立（Ground=S2TileMapLayer 在 IsoRender 下），World 不再挂 TileBase
                return
        if not _map2:
                return
        var base := S2TileMapLayer.new()
        add_child(base)
        if not base.configure(map_rect):
                remove_child(base)
                base.queue_free()
                return
        _tile_base = base
        _tile_enabled = true
        queue_redraw()

func tile_layer_info() -> Dictionary:
        var out := {"enabled": false, "map2": _map2, "art_status": "", "tile_px": 0, "stats": {}, "nodes": []}
        if _tile_base != null and _tile_enabled:
                var inf := _tile_base.info()
                out["enabled"] = bool(inf.get("enabled", false))
                out["art_status"] = String(inf.get("art_status", ""))
                out["tile_px"] = int(inf.get("tile_px", 0))
                out["scope_rect"] = inf.get("scope_rect", [])
                out["scope_cells"] = inf.get("scope_cells", [])
                out["stats"] = inf.get("stats", {})
                out["has_dual"] = bool(inf.get("has_dual", false))
                out["nodes"] = [_tile_base.name]
                if _tile_base.dual_layer != null:
                        out["nodes"].append(_tile_base.dual_layer.name)
        return out

func _tile_active() -> bool:
        return _tile_enabled and _tile_base != null and _tile_base.is_configured()

func object_count() -> int:
        return _objects.size()

## —— WP9 批 1 · F-01 采集产出读表（s0_resource_nodes.json::nodes.<sub>.yield_per_action）——
func _load_resource_cfg() -> void:
        resource_cfg = {}
        var p := ProcManager.default_project_dir().path_join("config").path_join("s0_resource_nodes.json")
        if FileAccess.file_exists(p):
                var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(p))
                if d is Dictionary:
                        resource_cfg = d
        if resource_cfg.is_empty():
                push_warning("GameWorld: s0_resource_nodes.json 缺失 → 使用工程缺省产出（tree→wood / rock→stone / grass→grass）")

## 节点单次动作产出（key → 数量）
func yield_for(sub: String) -> Dictionary:
        # T-085 三生态：生态专属产出先查 s2_ecos.json::drops（独立 ID 域，不在旧资源表）
        var eco_drop: Dictionary = GameTables.get_shared().s2_eco_yield_for(sub)
        if not eco_drop.is_empty():
                return eco_drop
        var nodes: Variant = resource_cfg.get("nodes", null)
        if typeof(nodes) == TYPE_DICTIONARY:
                var n: Variant = (nodes as Dictionary).get(sub, null)
                if typeof(n) == TYPE_DICTIONARY:
                        var y: Variant = (n as Dictionary).get("yield_per_action", null)
                        if typeof(y) == TYPE_DICTIONARY and not (y as Dictionary).is_empty():
                                var out := {}
                                for k in (y as Dictionary).keys():
                                        out[String(k)] = int((y as Dictionary)[k])
                                return out
        match sub:
                "tree": return {"wood": 1}
                "rock": return {"stone": 1}
                "grass": return {"grass": 1}
        # S1 新节点（iron_node 等）不在 s0_resource_nodes.json → 读 s1_world.json::nodes.<sub>.yield_per_action
        var s1y: Dictionary = GameTables.get_shared().s1_node_yield(sub)
        if not s1y.is_empty():
                return s1y
        return {}

## 统一入包入口（采集 / 拾取 / 合成产出 / 搭子代搬 共用；吃/投喂走 GameTables.eat_food）
func add_item(key: String, n: int = 1, src: String = "", by: String = "player") -> Dictionary:
        return bag_model.add(key, n, src, by)

func _yield_text(got: Dictionary) -> String:
        var parts: Array = []
        for k in got.keys():
                parts.append("%s×%d" % [ResourceNames.display(String(k)), int(got[k])])
        return "、".join(parts)

## 左键立即执行：资源 → interact（WP9 批 1：每次动作按表产出并入包；扣 remaining 与入包同一函数同一事务）
## by: "player" | "partner"（F-14 搭子采集同源入包，分账到同一 bag）
func apply_interact(entity_id: String, amount: int = 1, by: String = "player") -> Dictionary:
        var o: WorldObject = api.get_entity(entity_id) as WorldObject
        if o == null or o.entity_kind != "resource":
                return {"ok": false, "event": "interact", "text": "目标不存在或不可采集：%s" % entity_id, "depleted": false}
        var yld := yield_for(o.subkind)
        # 满包（工程口径）：不静默丢失 —— 先校验，放不下则本次不扣次数、不产出
        for k in yld.keys():
                if not bag_model.can_add(String(k), int(yld[k]) * amount):
                        return {"ok": false, "event": "interact", "text": "背包已满：%s 放不下，未采集" % ResourceNames.display(String(k)), "depleted": false, "bag_full": true, "by": by}
        o.set_action("interact")
        o.flash_hit()
        var got := {}
        for k in yld.keys():
                var nk := int(yld[k]) * amount
                bag_model.add(String(k), nk, "gather", by)
                got[String(k)] = int(got.get(String(k), 0)) + nk
        o.remaining -= amount
        var gtxt := _yield_text(got)
        yield_log.append({"t_ms": Time.get_ticks_msec(), "by": by, "src": "gather", "node": o.id, "sub": o.subkind, "yield": got.duplicate(), "remaining_after": maxi(o.remaining, 0), "bag": bag.duplicate()})
        if o.remaining <= 0:
                var txt := "采集 %s（%s） 获得 %s，完成，已耗尽" % [o.label, o.id, gtxt]
                _deplete(o)
                return {"ok": true, "event": "interact", "text": txt, "depleted": true, "yield": got, "by": by, "bag": bag.duplicate()}
        return {"ok": true, "event": "interact", "text": "采集 %s（%s） 获得 %s（剩 %d 次）" % [o.label, o.id, gtxt, o.remaining], "depleted": false, "yield": got, "by": by, "bag": bag.duplicate(), "remaining": o.remaining}

## 左键 / Shift+左键：资源或威胁 → attack
func apply_attack(entity_id: String, damage: float = 30.0) -> Dictionary:
        var o: WorldObject = api.get_entity(entity_id) as WorldObject
        if o == null:
                return {"ok": false, "event": "attack", "text": "目标不存在：%s" % entity_id, "depleted": false}
        # T-081：不可采集物（prop）无血量不可破坏 → 保持背景化，拒绝攻击
        if o.entity_kind == "prop":
                return {"ok": false, "event": "attack", "text": "动不了：%s（背景物）" % o.label, "depleted": false}
        o.set_action("attack")
        o.flash_hit()
        if o.entity_kind == "threat":
                var before := o.hp
                o.hp = maxf(0.0, o.hp - damage)
                if o.hp <= 0.0:
                        var txt := "攻击 %s（%s）击杀" % [o.label, o.id]
                        _fx_feedback(o, true)
                        _deplete(o)
                        return {"ok": true, "event": "attack", "text": txt, "depleted": true}
                _fx_feedback(o, false)
                return {"ok": true, "event": "attack", "text": "攻击 %s（%s） HP %d→%d" % [o.label, o.id, int(before), int(o.hp)], "depleted": false}
        # 强制攻击资源：扣耐久（remaining 视为耐久）
        o.remaining -= 1
        if o.remaining <= 0:
                var txt2 := "攻击（强攻）%s（%s）摧毁" % [o.label, o.id]
                _fx_feedback(o, true)
                _deplete(o)
                return {"ok": true, "event": "attack", "text": txt2, "depleted": true}
        _fx_feedback(o, false)
        return {"ok": true, "event": "attack", "text": "强攻 %s（%s），剩 %d" % [o.label, o.id, o.remaining], "depleted": false}

## T-086 A-109-VFX 打击感实挂（闪白/顿帧/震动三件，读 s2_vfx.json::fx.hit，GameTables 方案 B 缺键回退不崩；
## 击退参数表已就位 fx.hit.knockback_*，位移接线随物理 mover 批 3——已满足"至少两项"）
func _fx_feedback(o: WorldObject, heavy: bool) -> void:
        var fx: Node = get_node_or_null("/root/FXKit")
        if fx == null:
                return  # T-086 打回④：--script 回归模式 FXKit 缺席 → 特效整体优雅回退
        var sp: CanvasItem = o._actor if o._actor != null else o._sprite
        fx.flash(sp)
        fx.hitstop(heavy)
        var t: Variant = GameTables.get_shared().vfx_val(["fx", "hit", "shake_heavy_trauma" if heavy else "shake_light_trauma"])
        fx.add_trauma(float(t) if t != null else 0.3)  # whitelist: 表缺键回退（shake_trauma 值域 0–1）

## 拾取（左键点物 / 空格 2m 内）→ 统一 bag 入口（满包：不静默丢失，实体留原地）
## WP9 批 2：loot_drop（墓碑）同入口 —— 多件 contents 一次性入包（先校验全部放得下，放不下的留在墓碑上不丢）
func apply_pickup(entity_id: String) -> Dictionary:
        var o: WorldObject = api.get_entity(entity_id) as WorldObject
        if o == null or (o.entity_kind != "item" and o.entity_kind != "loot_drop"):
                return {"ok": false, "event": "pickup", "text": "目标不存在或不可拾取：%s" % entity_id, "depleted": false}
        if o.entity_kind == "loot_drop":
                var got := {}
                var full_key := ""
                for k in o.loot.keys():
                        var n := int(o.loot[k])
                        if n <= 0:
                                continue
                        if not bag_model.can_add(String(k), n):
                                full_key = String(k)
                                break
                        bag_model.add(String(k), n, "tombstone", "player")
                        got[String(k)] = n
                if full_key != "":
                        return {"ok": false, "event": "pickup", "text": "背包已满：放不下 %s，墓碑留原地" % ResourceNames.display(full_key), "depleted": false, "bag_full": true}
                var t_tomb := "拾回 墓碑（%s）：%s" % [o.id, _yield_text(got)]
                tomb_log.append({"t_ms": Time.get_ticks_msec(), "id": o.id, "op": "pickup", "got": got.duplicate(), "bag": bag.duplicate()})
                _deplete(o)
                return {"ok": true, "event": "pickup", "text": t_tomb, "depleted": true, "got": got, "bag": bag.duplicate()}
        var key := o.subkind
        var r: Dictionary = bag_model.add(key, 1, "pickup", "player")
        if not bool(r.get("ok", false)):
                return {"ok": false, "event": "pickup", "text": String(r.get("text", "背包已满")), "depleted": false, "bag_full": true}
        var txt := "拾取 %s（%s） 背包 %s×%d" % [o.label, o.id, o.label, int(bag[key])]
        item_picked.emit(key, o.id)
        _deplete(o)
        return {"ok": true, "event": "pickup", "text": txt, "depleted": true, "key": key, "bag": bag.duplicate()}

func _deplete(o: WorldObject) -> void:
        # S1-B #1：资源采尽 → 登记再生（未采尽不经过本函数 → 不复活、保持进度）；威胁/掉落/营火不登记
        if o.entity_kind == "resource" and regen_enabled and REGEN_SUBKINDS.has(o.subkind) and GameTables.get_shared().s1_node_regen_enabled(o.subkind):
                _record_depleted(o)
        _objects.erase(o.id)
        api.unregister(o.id)
        o.visible = false
        o.queue_free()

# ---------------------------------------------------------------- S1-B #1 资源再生

func _record_depleted(o: WorldObject) -> void:
        var gt := GameTables.get_shared()
        var sub := o.subkind
        var days: int = maxi(1, gt.s1_node_regen_days(sub))
        var dep_day := _game_day
        var e := {
                "id": o.id, "sub": sub, "pos": o.pos,
                "remaining": maxi(1, gt.s1_node_actions_to_deplete(sub)),
                "depleted_day": dep_day, "depleted_ms": Time.get_ticks_msec(),
                "due_day": dep_day + days, "state": "waiting",
        }
        _depleted_nodes[o.id] = e
        depleted_log.append({"t_ms": Time.get_ticks_msec(), "id": o.id, "sub": sub, "day": dep_day, "due_day": dep_day + days, "regen_days": days})

## 同批复活抖动：delay = W × (0.5 + u × ratio)，u∈[-1,1]（rng_seed + 节点 id + 复活日 → 可复现）；jitter_s = delay − 0.5W ∈ ±ratio×W
func _regen_jitter_s(id: String, due_day: int) -> Dictionary:
        var gt := GameTables.get_shared()
        var ratio: float = maxf(0.0, gt.rt_num("regen", "jitter_ratio", GameTables.FALLBACK_RT_REGEN_JITTER))
        var seed_i: int = gt.rt_int("regen", "rng_seed", GameTables.FALLBACK_RT_REGEN_SEED)
        var w: float = gt.s1_regen_window_s()
        var h := 0
        for i in id.length():
                h = (h * 31 + id.unicode_at(i)) & 0x7fffffff
        var rng := RandomNumberGenerator.new()
        rng.seed = seed_i * 7919 + h + due_day * 131
        var u := rng.randf_range(-1.0, 1.0)
        var delay: float = maxf(0.0, w * (0.5 + u * ratio))
        return {"window_s": w, "delay_s": delay, "jitter_s": delay - 0.5 * w, "u": u}

## WorldLife 每帧喂时钟：day 变更 → 依次补跑每个黎明的 day tick（due_day 命中者排入抖动队列）；随后按 time_s 复活到期者
func on_clock(day: int, time_s: float, day_len_s: float) -> void:
        _day_len_hint_s = maxf(1.0, day_len_s)
        if day > _game_day:
                for d in range(_game_day + 1, day + 1):
                        _dawn_tick(d)
        _game_day = maxi(1, day)
        update_regen(time_s)

func _dawn_tick(day: int) -> void:
        var dawn_s := float(day - 1) * _day_len_hint_s
        for id in _depleted_nodes.keys():
                var e: Dictionary = _depleted_nodes[id] as Dictionary
                if String(e.get("state", "")) != "waiting" or int(e.get("due_day", -1)) != day:
                        continue
                var j := _regen_jitter_s(String(id), day)
                e["jitter_s"] = float(j["jitter_s"])
                e["delay_s"] = float(j["delay_s"])
                e["dawn_s"] = dawn_s
                e["revive_at_s"] = dawn_s + float(j["delay_s"])
                e["state"] = "due"
                regen_log.append({"op": "scheduled", "t_ms": Time.get_ticks_msec(), "id": String(id), "sub": String(e["sub"]), "day": day, "dawn_s": snappedf(dawn_s, 0.01), "delay_s": snappedf(float(j["delay_s"]), 0.001), "jitter_s": snappedf(float(j["jitter_s"]), 0.001), "revive_at_s": snappedf(dawn_s + float(j["delay_s"]), 0.001)})

func update_regen(time_s: float) -> void:
        var done: Array = []
        for id in _depleted_nodes.keys():
                var e: Dictionary = _depleted_nodes[id] as Dictionary
                if String(e.get("state", "")) == "due" and time_s >= float(e["revive_at_s"]) - 0.0001:
                        _do_revive(String(id), e)
                        done.append(id)
        for id in done:
                _depleted_nodes.erase(id)

func _do_revive(id: String, e: Dictionary) -> void:
        var o := WorldObject.new()
        add_child(o)
        o.setup_entity(id, "resource", e["pos"] as Vector2)
        o.configure(String(e["sub"]), int(e["remaining"]), 0.0)
        # T-081：物件层可采集件复活 → 重建辨识配置（AO/近距名字/tint）；footprint 同位，网格登记不变
        if _prop_cfgs.has(id):
                o.configure_prop(_prop_cfgs[id] as Dictionary)
        api.register(o)
        _objects[id] = o
        regen_log.append({"op": "revive", "t_ms": Time.get_ticks_msec(), "id": id, "sub": String(e["sub"]), "pos": [snappedf(o.pos.x, 0.1), snappedf(o.pos.y, 0.1)], "day": _game_day, "remaining": o.remaining, "depleted_day": int(e.get("depleted_day", 0)), "due_day": int(e.get("due_day", 0)), "jitter_s": snappedf(float(e.get("jitter_s", 0.0)), 0.001), "revive_at_s": snappedf(float(e.get("revive_at_s", 0.0)), 0.001), "since_deplete_ms": Time.get_ticks_msec() - int(e.get("depleted_ms", 0))})
        queue_redraw()

## 待复活（已采尽未复活）节点快照（测试/证据）
func pending_regen() -> Array:
        var out: Array = []
        for id in _depleted_nodes.keys():
                out.append((_depleted_nodes[id] as Dictionary).duplicate(true))
        return out

func _draw_map2_blocks() -> void:
        var t := GameTables.get_shared()
        var tile := t.map2_tile_size()
        # T-090 P0：tile 生效时 scope 内由 TileMapLayer 出地表，baked 大图只画 scope 外的四条带（无洞无缝）
        var hole := Rect2()
        if _tile_active():
                hole = _tile_base.scope_rect
        for blk in _map2_blocks:
                var col = blk.get("col", null)
                var row = blk.get("row", null)
                if col == null or row == null:
                        continue
                var rect := Rect2(float(col) * tile.x, float(row) * tile.y, tile.x, tile.y)
                var tex := JintuArt.tex(String(blk.get("ground", "")))
                if bool(blk.get("present", false)) and tex != null:
                        if hole.size.x > 0.0 and hole.size.y > 0.0 and rect.intersects(hole):
                                _draw_tex_minus_rect(tex, rect, hole)
                        else:
                                draw_texture_rect(tex, rect, false)
                else:
                        # 未到货 / 贴图缺失块 → 雾面灰紫占位填充
                        draw_rect(rect, Color(0.09, 0.08, 0.11))

func _draw_tex_minus_rect(tex: Texture2D, rect: Rect2, hole: Rect2) -> void:
        var cut := hole.intersection(rect)
        if cut.size.x <= 0.0 or cut.size.y <= 0.0:
                draw_texture_rect(tex, rect, false)
                return
        var strips: Array = [
                Rect2(rect.position.x, rect.position.y, rect.size.x, cut.position.y - rect.position.y),
                Rect2(rect.position.x, cut.end.y, rect.size.x, rect.end.y - cut.end.y),
                Rect2(rect.position.x, cut.position.y, cut.position.x - rect.position.x, cut.size.y),
                Rect2(cut.end.x, cut.position.y, rect.end.x - cut.end.x, cut.size.y),
        ]
        for s in strips:
                var sr: Rect2 = s
                if sr.size.x <= 0.0 or sr.size.y <= 0.0:
                        continue
                draw_texture_rect_region(tex, sr, Rect2(sr.position - rect.position, sr.size))

func _draw_map2_seam() -> void:
        var t := GameTables.get_shared()
        var seam := t.map2_seam()
        if not bool(seam.get("fog", true)):
                return
        var tile := t.map2_tile_size()
        var band := maxi(8, int(seam.get("band_px", 64)))
        var peak := clampf(float(seam.get("fog_alpha", 0.82)), 0.0, 1.0)
        var fc_arr = seam.get("fog_color", [14, 12, 18])
        var fc := Color(float(fc_arr[0]) / 255.0, float(fc_arr[1]) / 255.0, float(fc_arr[2]) / 255.0)
        _draw_fog_band(Rect2(tile.x - band / 2.0, 0.0, band, map_rect.size.y), true, band, peak, fc)
        _draw_fog_band(Rect2(0.0, tile.y - band / 2.0, map_rect.size.x, band), false, band, peak, fc)

func _draw_map2_connectors() -> void:
        # A-077 连接器地面 decal：压在块地面与雾带之上，保证渡口路面可读
        for conn in GameTables.get_shared().map2_connectors():
                var tex := JintuArt.tex(String(conn.get("ground", "")))
                if tex != null:
                        draw_texture_rect(tex, conn.get("rect", Rect2()), false)

## T-081（A-098-ENG §5）：有限图边界带 —— 世界边缘 24 px（读表）渐暗 + 2 px 描边，
## 相机 clamp（main::_update_map_camera）已有 → 无限世界封死、边界可读。
func _draw_world_edge_band() -> void:
        var band := GameTables.get_shared().s2_props_edge_band_px()
        var r := map_rect
        var col := Color(0.05, 0.04, 0.06)
        var steps := maxi(1, int(ceil(band / 4.0)))
        for i in range(steps):
                var d := float(i) * 4.0 + 2.0
                var a := 0.85 * maxf(0.0, 1.0 - d / band)
                var c := Color(col.r, col.g, col.b, a)
                draw_rect(Rect2(r.position.x, r.position.y + d - 2.0, r.size.x, 4.0), c)
                draw_rect(Rect2(r.position.x, r.end.y - d - 2.0, r.size.x, 4.0), c)
                draw_rect(Rect2(r.position.x + d - 2.0, r.position.y, 4.0, r.size.y), c)
                draw_rect(Rect2(r.end.x - d - 2.0, r.position.y, 4.0, r.size.y), c)
        draw_rect(r, Color(0.9, 0.75, 0.45, 0.55), false, 2.0)

func _draw_fog_band(band: Rect2, vertical: bool, band_px: int, peak: float, fc: Color) -> void:
        var half := band_px / 2.0
        var step := 4.0
        var steps := maxi(1, int(ceil(half / step)))
        for i in range(steps):
                var d := float(i) * step + step * 0.5
                var a := peak * maxf(0.0, 1.0 - d / half)
                var col := Color(fc.r, fc.g, fc.b, a)
                if vertical:
                        var cx := band.position.x + half
                        draw_rect(Rect2(cx - d - step / 2.0, band.position.y, step, band.size.y), col)
                        draw_rect(Rect2(cx + d - step / 2.0, band.position.y, step, band.size.y), col)
                else:
                        var cy := band.position.y + half
                        draw_rect(Rect2(band.position.x, cy - d - step / 2.0, band.size.x, step), col)
                        draw_rect(Rect2(band.position.x, cy + d - step / 2.0, band.size.x, step), col)

func _draw() -> void:
        # T-093 E1：iso 渲染壳生效时，地表/雾带/connector/边界带/锚点全部由 IsoRender（等距坐标）负责；逻辑树不再自绘
        if _iso_mode:
                return
        # 地面：WP9a 地表底图层（config: s0_art_ground.json 的 mode/path/rect）
        #   tile   → 可平铺底图平铺填满（占位）
        #   single → 烘焙总图整张贴满（不重复）
        # 两者都先于框线/营地锚点/物件绘制；贴图缺失则退回 WP0 色块
        # T-090 P0：tile 生效时底图在 z=-1 的 TileMapLayer 上，World 自身大背景矩改画在 tile 层之下会遮住 tile → 跳过
        if not _tile_active():
                draw_rect(Rect2(-4000, -4000, 9000, 9000), Color(0.075, 0.065, 0.06))
        if _map2:
                if not _tile_active():
                        _draw_map2_blocks()
                _draw_map2_seam()
                _draw_map2_connectors()
                _draw_world_edge_band()
                return
        var r := map_rect
        if _ground_tex != null:
                draw_texture_rect(_ground_tex, _ground_rect, ground_mode == "tile")
        else:
                draw_rect(r, Color(0.155, 0.13, 0.11))
        _draw_world_edge_band()
        if not _map_v1:
                draw_rect(r, Color(0.32, 0.27, 0.22), false, 2.0)
        # 营地锚点（map_v1 地面已烘焙暖土，不再画框与文字）
        if _map_v1:
                return
        var hp := home_point
        draw_arc(hp, 26.0, 0.0, TAU, 28, Color(0.85, 0.66, 0.32, 0.75), 2.0)
        var txt := ResourceNames.anchor_label("home_point")
        var fs := 14
        var tw := FONT.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
        draw_string(FONT, hp + Vector2(-tw * 0.5, 44.0), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.85, 0.70, 0.45, 0.85))