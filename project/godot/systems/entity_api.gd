class_name EntityAPI
extends Node
## 实体注册表 + 查询 API（WP0 / D1）。统一实体接口的消费方：只通过 id / pos / state / action_slot 访问实体。

const PX_PER_M := 32.0
## 可活动矩形（避开顶部 HUD 与底部快捷栏）
const PLAY_RECT := Rect2(32.0, 112.0, 1216.0, 520.0)

signal entity_removed(entity_id: String)

## 当前场景里生效的 API 实例（实体 / 世界侧读 walkmask 与相机换算用；无实例时返回 null）
static var _active: EntityAPI = null

func _ready() -> void:
        _active = self

func _exit_tree() -> void:
        if _active == self:
                _active = null

static func active() -> EntityAPI:
        return _active

var _by_id: Dictionary = {}
var _order: Array[Entity] = []
## T-081 物件层实心网格（A-098-ENG §2）：world 建档后注入；null → 既有 walkmask 行为不变
var props_grid: PropsGrid = null

## T-082 NPC mover 物理化公共入口（A-103-ENG · LAW-1702 收口）：腐犬/夜袭体等仍走 walkmask 的
## mover 懒挂脚底物理 —— 浮空模式 + mask=props/walkmask 墙层 2 + 脚底碰撞圆（半径读 s2_props.json::
## actor_collision_radius_px，与玩家/搭子同源）；幂等（已挂 FeetShape 直接返回）。
static func ensure_feet_physics(o: CharacterBody2D) -> void:
        if o == null or o.get_node_or_null("FeetShape") != null:
                return
        o.motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
        o.collision_layer = 1
        o.collision_mask = 2
        var cs := CollisionShape2D.new()
        cs.name = "FeetShape"
        var sh := CircleShape2D.new()
        sh.radius = maxf(4.0, GameTables.get_shared().s2_props_actor_collision_radius_px())
        cs.shape = sh
        o.add_child(cs)

## mask bake（A-103-ENG）只读访问器：walkmask 原图（与 walk_status_at 同源同缓存）；fixture 档返回 null
func walkmask_image() -> Image:
        _walk_ensure()
        return _walk_img

## mask bake（A-103-ENG）只读访问器：map2 块 walkmask 原图（缓存复用）
func map2_block_walk_image(blk: Dictionary) -> Image:
        return _map2_walk_img(blk)

## mask bake（A-103-ENG）只读访问器：connector walkmask 原图（缓存复用）
func connector_walk_image(conn: Dictionary) -> Image:
        return _conn_walk_img(conn)

func register(e: Entity) -> void:
        if e == null or e.id == "":
                push_error("EntityAPI.register: 实体缺少 id")
                return
        if _by_id.has(e.id):
                push_error("EntityAPI.register: 重复 id %s" % e.id)
                return
        _by_id[e.id] = e
        _order.append(e)

func unregister(entity_id: String) -> void:
        if not _by_id.has(entity_id):
                return
        var e: Entity = _by_id[entity_id]
        _by_id.erase(entity_id)
        _order.erase(e)
        entity_removed.emit(entity_id)

func get_entity(entity_id: String) -> Entity:
        return _by_id.get(entity_id, null)

func has_entity(entity_id: String) -> bool:
        return _by_id.has(entity_id)

func all() -> Array[Entity]:
        return _order.duplicate()

func count() -> int:
        return _order.size()

func in_radius(center: Vector2, radius_px: float, kinds: Array = []) -> Array[Entity]:
        var out: Array[Entity] = []
        for e in _order:
                if e == null or not is_instance_valid(e):
                        continue
                if not kinds.is_empty() and not kinds.has(e.entity_kind):
                        continue
                if e.pos.distance_to(center) <= radius_px:
                        out.append(e)
        return out

func nearest(center: Vector2, max_px: float, kinds: Array = []) -> Entity:
        var best: Entity = null
        var best_d := max_px
        for e in in_radius(center, max_px, kinds):
                var d := e.pos.distance_to(center)
                if d <= best_d:
                        best = e
                        best_d = d
        return best

## 悬停/点击拾取：实体自身命中半径 + tolerance
func pick_at(point: Vector2, tolerance: float, kinds: Array = []) -> Entity:
        var best: Entity = null
        var best_d := INF
        for e in _order:
                if e == null or not is_instance_valid(e):
                        continue
                if not kinds.is_empty() and not kinds.has(e.entity_kind):
                        continue
                var hit_r := tolerance
                if e.has_method("get_hit_radius"):
                        hit_r += float(e.call("get_hit_radius"))
                var d := e.pos.distance_to(point)
                if d <= hit_r and d < best_d:
                        best = e
                        best_d = d
        return best

func clamp_to_play_area(p: Vector2) -> Vector2:
        return Vector2(
                clampf(p.x, PLAY_RECT.position.x + 18.0, PLAY_RECT.end.x - 18.0),
                clampf(p.y, PLAY_RECT.position.y + 18.0, PLAY_RECT.end.y - 18.0)
        )

# ================================================================== MAP1（2026-12-23）：walkmask 可走性 + 相机换算
## 双档口径：fixture_wp9（map_v1 未激活）→ 所有函数退化为旧 clamp_to_play_area / 恒等换算，零行为差异；
## map_v1 → resolve_walkable 读 map1_walkmask_512x320.png（≥250 land 全速 / 64..192 shallow×0.6 / 其余 blocked），沿边滑动。
## 注意：walkmask 像素 0/128/255 → 用 Image.load_from_file 原样解码（不经线性过滤）；世界 px → 格 floor((p - rect.pos) / cell_px)。

const WALK_LAND := 0
const WALK_SHALLOW := 1
const WALK_BLOCKED := 2
const WALK_SNAP_SEARCH_PX := 96.0

var _walk_img: Image = null
var _walk_loaded: bool = false
var _biome_img: Image = null
var _biome_loaded: bool = false
## S1-C MAP2：按块 id 缓存 walkmask / biome mask 原图（core 复用 map1 两张）
var _map2_walk_imgs: Dictionary = {}
var _map2_biome_imgs: Dictionary = {}
## A-077 连接器叠加层缓存（connector id → 原图）
var _conn_walk_imgs: Dictionary = {}
var _conn_biome_imgs: Dictionary = {}

## 走 walkmask 的档（map_v1 / map2_v1）。注意：历史命名保留 map_v1_active，
## 消费方（player/partner/threat/raid 等锁定文件）据此判断是否走 resolve_walkable；fixture 恒 false。
func map_v1_active() -> bool:
        return GameTables.get_shared().map_mask_active()

func map2_active() -> bool:
        return GameTables.get_shared().map_is_map2()

## S1 收口：掩码图加载（编辑器/磁盘优先原图逐像素；导出包 pck 内无原 PNG → 回退 load() 已导入 ctex 的 get_image()）
func _mask_image(path: String) -> Image:
        if path == "":
                return null
        var abs_p := ProjectSettings.globalize_path(path)
        if FileAccess.file_exists(abs_p):
                var img0 := Image.load_from_file(abs_p)
                if img0 != null:
                        return img0
        if ResourceLoader.exists(path):
                var res = load(path)
                if res is Texture2D:
                        return (res as Texture2D).get_image()
        return null

func _walk_ensure() -> void:
        if _walk_loaded:
                return
        _walk_loaded = true
        var path := GameTables.get_shared().map_walkmask_path()
        _walk_img = _mask_image(path)

func _biome_ensure() -> void:
        if _biome_loaded:
                return
        _biome_loaded = true
        var path := GameTables.get_shared().map_biome_mask_path()
        _biome_img = _mask_image(path)

func _connector_hit(p: Vector2) -> Dictionary:
        for conn in GameTables.get_shared().map2_connectors():
                var rect: Rect2 = conn.get("rect", Rect2())
                if rect.has_point(p):
                        return conn
        return {}

func _conn_walk_img(conn: Dictionary) -> Image:
        var cid := String(conn.get("id", ""))
        if _conn_walk_imgs.has(cid):
                return _conn_walk_imgs[cid]
        var img: Image = conn.get("walk_image", null) as Image
        if img == null:
                var path := String(conn.get("walkmask", ""))
                img = _mask_image(path)
        _conn_walk_imgs[cid] = img
        return img

func _conn_biome_img(conn: Dictionary) -> Image:
        var cid := String(conn.get("id", ""))
        if _conn_biome_imgs.has(cid):
                return _conn_biome_imgs[cid]
        var img: Image = conn.get("biome_image", null) as Image
        if img == null:
                var path := String(conn.get("biome", ""))
                img = _mask_image(path)
        _conn_biome_imgs[cid] = img
        return img

## 返回 connector 可行走态：WALK_LAND / WALK_SHALLOW；-1 = 该 connector 未覆盖（cell=0 或缺图），回退块 walkmask
func _connector_walk_status(conn: Dictionary, p: Vector2) -> int:
        if not bool(conn.get("present", true)):
                return -1
        var img := _conn_walk_img(conn)
        if img == null:
                return -1
        var rect: Rect2 = conn.get("rect", Rect2())
        var cell := maxi(1, int(conn.get("cell_px", 4)))
        var local := p - rect.position
        var gx := clampi(int(floor(local.x / float(cell))), 0, img.get_width() - 1)
        var gy := clampi(int(floor(local.y / float(cell))), 0, img.get_height() - 1)
        var v := int(round(img.get_pixel(gx, gy).r * 255.0))
        if v == 0:
                return -1
        if v >= 250:
                return WALK_LAND
        if v >= 64 and v <= 192:
                return WALK_SHALLOW
        return -1

## 返回 connector 群系 id；-1 = 未覆盖（黑图），回退块 biome
func _connector_biome(conn: Dictionary, p: Vector2) -> int:
        var img := _conn_biome_img(conn)
        if img == null:
                return -1
        var rect: Rect2 = conn.get("rect", Rect2())
        var cell := maxi(1, int(conn.get("cell_px", 4)))
        var local := p - rect.position
        var gx := clampi(int(floor(local.x / float(cell))), 0, img.get_width() - 1)
        var gy := clampi(int(floor(local.y / float(cell))), 0, img.get_height() - 1)
        var col := img.get_pixel(gx, gy)
        if maxf(col.r, maxf(col.g, col.b)) <= 0.0:
                return -1
        return biome_id_from_rgb(col)

func _map2_resolve(p: Vector2) -> Dictionary:
        var t := GameTables.get_shared()
        var tile := t.map2_tile_size()
        if tile.x <= 0.0 or tile.y <= 0.0:
                return {}
        var col := int(floor(p.x / tile.x))
        var row := int(floor(p.y / tile.y))
        return t.map2_block_at(col, row)

func _map2_walk_img(blk: Dictionary) -> Image:
        var wid := String(blk.get("id", ""))
        if _map2_walk_imgs.has(wid):
                return _map2_walk_imgs[wid]
        var path := String(blk.get("walkmask", ""))
        var img: Image = _mask_image(path)
        _map2_walk_imgs[wid] = img
        return img

func _map2_biome_img(blk: Dictionary) -> Image:
        var wid := String(blk.get("id", ""))
        if _map2_biome_imgs.has(wid):
                return _map2_biome_imgs[wid]
        var path := String(blk.get("biome_mask", ""))
        var img: Image = _mask_image(path)
        _map2_biome_imgs[wid] = img
        return img

func _map2_walk_status(blk: Dictionary, p: Vector2) -> int:
        if not bool(blk.get("present", false)):
                return WALK_BLOCKED
        var img := _map2_walk_img(blk)
        if img == null:
                return WALK_BLOCKED
        var tile := GameTables.get_shared().map2_tile_size()
        var col := int(floor(p.x / tile.x))
        var row := int(floor(p.y / tile.y))
        var local := Vector2(p.x - float(col) * tile.x, p.y - float(row) * tile.y)
        var cell := maxi(1, int(blk.get("walkmask_cell_px", 4)))
        var gx := clampi(int(floor(local.x / float(cell))), 0, img.get_width() - 1)
        var gy := clampi(int(floor(local.y / float(cell))), 0, img.get_height() - 1)
        var v := int(round(img.get_pixel(gx, gy).r * 255.0))
        var th: Dictionary = blk.get("walk_thresholds", {"land_min": 250, "shallow_min": 64, "shallow_max": 192})
        if v >= float(th.get("land_min", 250.0)):
                return WALK_LAND
        if v >= float(th.get("shallow_min", 64.0)) and v <= float(th.get("shallow_max", 192.0)):
                return WALK_SHALLOW
        return WALK_BLOCKED

## 单点可走性：WALK_LAND / WALK_SHALLOW / WALK_BLOCKED（fixture 恒 LAND）
func walk_status_at(p: Vector2) -> int:
        if map2_active():
                var conn := _connector_hit(p)
                if not conn.is_empty():
                        var cs := _connector_walk_status(conn, p)
                        if cs != -1:
                                return cs
                var blk := _map2_resolve(p)
                if blk.is_empty():
                        return WALK_BLOCKED
                return _map2_walk_status(blk, p)
        if not map_v1_active():
                return WALK_LAND
        _walk_ensure()
        if _walk_img == null:
                return WALK_LAND
        var t := GameTables.get_shared()
        var r := t.map_rect()
        if not r.has_point(p):
                return WALK_BLOCKED
        var cell := maxf(1.0, t.map_walkmask_cell_px())
        var gx := clampi(int(floor((p.x - r.position.x) / cell)), 0, _walk_img.get_width() - 1)
        var gy := clampi(int(floor((p.y - r.position.y) / cell)), 0, _walk_img.get_height() - 1)
        var v := int(round(_walk_img.get_pixel(gx, gy).r * 255.0))
        var th := t.map_walk_thresholds()
        if v >= float(th.get("land_min", 250.0)):
                return WALK_LAND
        if v >= float(th.get("shallow_min", 64.0)) and v <= float(th.get("shallow_max", 192.0)):
                return WALK_SHALLOW
        return WALK_BLOCKED

func is_walkable(p: Vector2) -> bool:
        return walk_status_at(p) != WALK_BLOCKED

## 该点移速倍率：land 1.0 / shallow = 块 shallow_speed_mul（0.6）/ blocked 0（fixture 恒 1.0）
func walk_speed_mul(p: Vector2) -> float:
        if not map_v1_active():
                return 1.0
        var st := walk_status_at(p)
        if map2_active():
                var blk := _map2_resolve(p)
                var mul := 0.6
                if not blk.is_empty():
                        mul = float(blk.get("shallow_speed_mul", 0.6))
                match st:
                        WALK_LAND:
                                return 1.0
                        WALK_SHALLOW:
                                return mul
                        _:
                                return 0.0
        match st:
                WALK_LAND:
                        return 1.0
                WALK_SHALLOW:
                        return GameTables.get_shared().map_shallow_speed_mul()
                _:
                        return 0.0

## 唯一移动入口：from → to 的合法落点。fixture → clamp_to_play_area(to)（旧行为）；
## map_v1 → to 可走则直达；否则沿边滑动（先 x 后 y，取更近 to 的可行轴）；都不可走 → 原地 from。
## T-081（A-098-ENG §2）：walkmask 判定后再过物件实心网格（props_grid），撞树/石/墙沿边滑；
## 玩家 WASD/点地、搭子、腐犬三入口同一函数生效。props_grid 为 null → 行为与旧口径逐位一致。
func resolve_walkable(from: Vector2, to: Vector2) -> Vector2:
        if not map_v1_active():
                return clamp_to_play_area(to)
        var t := GameTables.get_shared()
        var r := t.map2_world_rect() if map2_active() else t.map_rect()
        var tgt := Vector2(clampf(to.x, r.position.x, r.end.x), clampf(to.y, r.position.y, r.end.y))
        var hit := from
        if is_walkable(tgt):
                hit = tgt
        else:
                var cand: Array = [Vector2(tgt.x, from.y), Vector2(from.x, tgt.y)]
                var best_d := INF
                for c in cand:
                        var cv: Vector2 = c
                        if cv != from and is_walkable(cv):
                                var d: float = cv.distance_to(tgt)
                                if d < best_d:
                                        hit = cv
                                        best_d = d
        if props_grid != null:
                hit = props_grid.slide(from, hit)
        return hit

## 点选落点（点地 / 放置 / 墓碑 / 目标点）：fixture → clamp_to_play_area；map_v1 → 若 blocked 就近螺旋找最近可走点（≤96 px），找不到给原值
func clamp_to_walkable(p: Vector2) -> Vector2:
        if not map_v1_active():
                return clamp_to_play_area(p)
        var t := GameTables.get_shared()
        var r := t.map2_world_rect() if map2_active() else t.map_rect()
        var q := Vector2(clampf(p.x, r.position.x, r.end.x - 1.0), clampf(p.y, r.position.y, r.end.y - 1.0))
        if is_walkable(q):
                return q
        var step := maxf(1.0, t.map_walkmask_cell_px())
        var ring := 1
        while float(ring) * step <= WALK_SNAP_SEARCH_PX:
                var rad := float(ring) * step
                var n := ring * 8
                for i in n:
                        var ang := TAU * float(i) / float(n)
                        var c := q + Vector2(cos(ang), sin(ang)) * rad
                        if r.has_point(c) and is_walkable(c):
                                return c
                ring += 1
        return q

## 群系 id（0–7，读块 biome_mask 同格网；非 walkmask 档或缺块返回 -1）
func biome_at(p: Vector2) -> int:
        if map2_active():
                var conn := _connector_hit(p)
                if not conn.is_empty():
                        var cb := _connector_biome(conn, p)
                        if cb >= 0:
                                return cb
                var blk := _map2_resolve(p)
                if blk.is_empty() or not bool(blk.get("present", false)):
                        return -1
                var img := _map2_biome_img(blk)
                if img == null:
                        return -1
                var tile := GameTables.get_shared().map2_tile_size()
                var col := int(floor(p.x / tile.x))
                var row := int(floor(p.y / tile.y))
                var local := Vector2(p.x - float(col) * tile.x, p.y - float(row) * tile.y)
                var cell := maxi(1, int(blk.get("walkmask_cell_px", 4)))
                var gx := clampi(int(floor(local.x / float(cell))), 0, img.get_width() - 1)
                var gy := clampi(int(floor(local.y / float(cell))), 0, img.get_height() - 1)
                return biome_id_from_rgb(img.get_pixel(gx, gy))
        if not map_v1_active():
                return -1
        _biome_ensure()
        if _biome_img == null:
                return -1
        var t := GameTables.get_shared()
        var r := t.map_rect()
        if not r.has_point(p):
                return 0
        var cell := maxf(1.0, t.map_walkmask_cell_px())
        var gx := clampi(int(floor((p.x - r.position.x) / cell)), 0, _biome_img.get_width() - 1)
        var gy := clampi(int(floor((p.y - r.position.y) / cell)), 0, _biome_img.get_height() - 1)
        return biome_id_from_rgb(_biome_img.get_pixel(gx, gy))

func biome_id_from_rgb(col: Color) -> int:
        var rgbs: Array = []
        var t := GameTables.get_shared()
        var prof: Dictionary = t.map_profile_static()
        if prof.has("biome_rgb"):
                rgbs = prof["biome_rgb"] as Array
        if rgbs.is_empty():
                return 0
        var best := 0
        var best_d := INF
        var cr := col.r * 255.0
        var cg := col.g * 255.0
        var cb := col.b * 255.0
        for i in rgbs.size():
                var a: Array = rgbs[i] as Array
                var d: float = (cr - float(a[0])) * (cr - float(a[0])) + (cg - float(a[1])) * (cg - float(a[1])) + (cb - float(a[2])) * (cb - float(a[2]))
                if d < best_d:
                        best_d = d
                        best = i
        return best

## T-093 E1：iso 渲染壳生效时，屏幕坐标 ↔ 逻辑坐标 走 IsoView 复合（逻辑 px → 等距渲染 px → canvas）
const IsoView := preload("res://systems/iso_view.gd")

## 相机换算唯一 helper（fixture 无相机 → canvas transform 恒等，返回原值）
func world_to_screen(p: Vector2) -> Vector2:
        var vp := get_viewport()
        if vp == null:
                return p
        var q: Vector2 = IsoView.to_render(p) if IsoView.is_active() else p
        return vp.get_canvas_transform() * q

func screen_to_world(p: Vector2) -> Vector2:
        var vp := get_viewport()
        if vp == null:
                return p
        var q: Vector2 = vp.get_canvas_transform().affine_inverse() * p
        return IsoView.to_logic(q) if IsoView.is_active() else q