class_name GameTables
extends RefCounted
## S0 WP6.5 · 只读数值表访问层（GLM 表只读不改）：
##   project/config/s0_status.json   —— 四项数值 init/max、衰减/回复/阈值、stamina.cost_points、partner_mirror
##   project/config/s0_partner.json  —— partner.executor_constants.FEED_HUNGER_GAIN 等执行器常量
##   project/config/s0_threat.json   —— threat.partner_attack_damage（玩家与搭子同源，不双标）
##   project/config/s0_items.json    —— berry.use_effect.hunger（吃/投喂同源同值）
##
## 同一实例同时服务：玩家输入层（input_map）/ 搭子宏执行器（macro_runner）/ ai_ops 通道 / 状态 tick（status_ticker）。
## 玩家与搭子共用同一 tick_state()、同一 apply_stamina_cost()、同一 eat_food()、同一张表 → 数值公平（WP6.5 §3）。
## 表缺字段：不改 GLM 表 → 工程侧缺省回退（与当前表同值）+ push_warning + 记 missing_keys（回执 §6 清单）。

## S0 数据分离（2026-12-23）新增读取（工程侧，均只读）：
##   s0_status.json::movement          —— 移速 player/partner 110 px/s、threat 60.8 px/s（GLM 回执 57）
##   s0_partner.json::partner.executor_constants.{FEED_MS,HOLD_WAIT_MS,HOME_STOP_PX,KEEP_M} + partner.feed_food_id
##   s0_resource_nodes.json::pickup_radius_m（2.0）
##   s0_world.json::placement.outline_grid（1×1 格 → 半宽 16 px）
##   s0_items.json::bag.bag_slots（12）/ items.berry.eat_seconds（1.5）
##   s0_exec_rules.json（工程自持，status=dev_default_pending_glm）—— macro / threat / tolerance 运行规则（B 类进表）
const FILES := {
        "status": "s0_status.json",
        "partner": "s0_partner.json",
        "threat": "s0_threat.json",
        "items": "s0_items.json",
}
## 可选表（缺文件/坏 JSON → 不阻断 load_errors，读取时走缺省回退 + _miss；保证既有临时副本目录只拷 4 张 GLM 表仍可用）
const ENGINE_FILES := {
        "exec_rules": "s0_exec_rules.json",
        "resources": "s0_resource_nodes.json",
        "world": "s0_world.json",
        "map": "s0_map.json",
        "visual": "s1_visual.json",
        "s1_world": "s1_world.json",
        "s1_raid": "s1_raid.json",
        "world_runtime": "s1_world_runtime.json",
        "s1_buildings": "s1_buildings.json",
        "s1_mood": "s1_mood.json",
        "buildings_runtime": "s1_buildings_runtime.json",
        "s1_map2": "s1_map2.json",
        "s2_weather": "s2_weather.json",
        "s2_props": "s2_props.json",
        "s2_ecos": "s2_ecos.json",
        "s2_vfx": "s2_vfx.json",
        "persona": "persona.json",
        "skins": "companion_skins.json",
        "bark": "bark_library.json",
        "actor_dir8": "s2_actor_dir8.json",
}
## S1-B（LAW-1502 §1）：缺表/缺键时的工程侧缺省回退（= 当前表值；只缺键时用 + _miss，不改 GLM 表）
const FALLBACK_S1_REGEN_DAYS := {"tree": 1, "rock": 1, "grass": 1, "iron_node": 2}
const FALLBACK_S1_ACTIONS := {"tree": 3, "rock": 3, "grass": 2, "iron_node": 3}
const FALLBACK_S1_REGEN_ENABLED := true
const FALLBACK_S1_THREAT_SPAWN := {"wander_max": 8, "active_max_screen": 4, "per_day_max": 4, "same_point_interval_s": 120.0, "min_dist_player_m": 15.0, "camp_keepout_m": 12.0}
const FALLBACK_RT_REGEN_JITTER := 0.3
const FALLBACK_RT_REGEN_SEED := 20261223
const FALLBACK_RT_SPAWNER_TICK := 10.0
const FALLBACK_RT_MICRO := {"seed": 20261223, "interval_min_s": 8.0, "interval_max_s": 20.0, "duration_min_s": 2.0, "duration_max_s": 4.0,
        "roam_max_m": 1.5, "player_near_m": 3.0, "walk_speed_mul": 0.45, "interest_radius_m": 10.0, "band_margin_px": 2.0}
## MAP1 双档解耦（2026-12-23）：fixture_wp9 冻结回归夹具 / map_v1 正式唯一档
const MAP_PROFILE_FIXTURE := "fixture_wp9"
const MAP_PROFILE_V1 := "map_v1"
## S1-C MAP2 模块化拼装档（128×80m，2×2 块；显式 --map-profile=map2_v1 或 set_map_profile 启用）
const MAP_PROFILE_MAP2 := "map2_v1"
static var _map_profile: String = ""
static var _map_cfg_static: Dictionary = {}

## 表缺字段时的工程侧缺省回退（= 当前 GLM 表值；只在缺键时用，不改表）
const FALLBACK_FEED_HUNGER_GAIN := 15.0
const FALLBACK_ATTACK_DAMAGE := 30.0
const FALLBACK_STATUS := {
        "hp": {"init": 100.0, "max": 100.0, "regen_points_per_5s": 1.0,
                "regen_conditions": {"hunger_above": 60.0, "temp_c_at_or_above": 36.0}, "death_at": 0.0},
        "hunger": {"init": 80.0, "max": 100.0, "decay_points_per_s": 0.0222, "starvation_hp_loss_points_per_10s": 2.0},
        "stamina": {"init": 100.0, "max": 100.0,
                "cost_points": {"attack": -5.0, "forced_attack": -8.0, "gather": -3.0},
                "regen_points_per_s": 1.5, "regen_delay_after_combat_s": 2.0, "block_below_points": 25.0,
                "blocked_actions": ["attack", "forced_attack", "gather"], "blocked_feedback": "体力不够"},
        "temp": {"init_c": 36.5, "min_c": 33.0, "max_c": 37.5,
                "day_regen_c_per_s": 0.02, "night_decay_c_per_s": -0.025, "torch_held_c_per_s": 0.04,
                "campfire_radius_m": 3.0, "campfire_c_per_s": 0.12,
                "frostbite_below_c": 35.0, "frostbite_hp_points_per_10s": -1.0,
                "severe_below_c": 34.0, "severe_hp_points_per_s": -0.4},
}

static var _shared: GameTables = null

var config_dir: String = ""
var status_cfg: Dictionary = {}
var partner_cfg: Dictionary = {}
var threat_cfg: Dictionary = {}
var items_cfg: Dictionary = {}
## S0 数据分离（2026-12-23）：工程侧读取的可选表（缺文件 → {} → 读取处缺省回退 + _miss）
var exec_rules_cfg: Dictionary = {}
var resource_cfg: Dictionary = {}
var world_cfg: Dictionary = {}
var map_cfg: Dictionary = {}
## S1-A 表现层参数表（s1_visual.json；工程自持，缺文件 → {} → 读处回退）
var visual_cfg: Dictionary = {}
## S1-B（LAW-1502 §1）：GLM 的 s1_world.json / s1_raid.json（只读） + 工程自持 s1_world_runtime.json（缺文件 → {} → 缺省回退 + _miss）
var s1_world_cfg: Dictionary = {}
var s1_raid_cfg: Dictionary = {}
var runtime_cfg: Dictionary = {}
## S1-D（LAW-1202 / LAW-1211）：GLM 的 s1_buildings.json / s1_mood.json（只读） + 工程自持 s1_buildings_runtime.json
var s1_buildings_cfg: Dictionary = {}
var s1_mood_cfg: Dictionary = {}
var s1b_runtime_cfg: Dictionary = {}
## S1-C MAP2（工程自持 s1_map2.json + res://assets/jintu/map2/map2_blocks_manifest.json）
var s1_map2_cfg: Dictionary = {}
var s2_weather_cfg: Dictionary = {}

var s2_props_cfg: Dictionary = {}
## T-085 三生态独立体系：config/s2_ecos.json 只读缓存（废土荒原/绿洲/变异区，A-106-ENG）
var s2_ecos_cfg: Dictionary = {}
## A-106-VFX 首批动态效果：config/s2_vfx.json 只读缓存（方案 B 收口，FXKit 经 vfx_val 吃 TuningOverrides）
var s2_vfx_cfg: Dictionary = {}
## T-089 搭子预设：config/persona.json（6 核心人设卡，言行/情绪基调）/ config/companion_skins.json（7 形象，纯外观槽）
## / config/bark_library.json（搭子台词库——T-089 仅入仓备置，言行链路未接线，接通时不得假标注）
var persona_cfg: Dictionary = {}
var skins_cfg: Dictionary = {}
var bark_cfg: Dictionary = {}
## P2 角色八向接入表：config/s2_actor_dir8.json（player + 7 搭子 skin → 8 向 profile；当前桥接 t086，真帧同名替换）
var actor_dir8_cfg: Dictionary = {}
var map2_manifest: Dictionary = {}
var map2_manifest_loaded: bool = false
var _map2_blocks: Array = []
var _map2_missing: Array = []
## A-077 接缝连接器叠加层（connector > block）
var _connectors: Array = []
var _connectors_manifest_loaded: bool = false
var _conn_override: Array = []
## A-078：connector rect = 禁建红区（manifest no_build_rects → Rect2 列表；s1_base.can_place 前置校验）
var _connectors_no_build_rects: Array = []
var load_errors: Array = []
var missing_keys: Array = []
var partner_mirror: bool = false
## 体力消耗/阻挡是否生效：真实运行默认开（main.gd 按运行模式设置）；--script 回归脚本默认关（保 wp1/wp5/wp6 既有精确断言确定性）
var enforce_stamina_costs: bool = false

static func default_config_dir() -> String:
        # WP10：导出包（exe 同目录）与 editor 调试统一走 ProcManager.default_project_dir()
        return ProcManager.default_project_dir().path_join("config")

## 全局共享实例（默认 config 目录，懒加载一次）
static func get_shared() -> GameTables:
        if _shared == null:
                _shared = GameTables.new()
                _shared.load_dir(default_config_dir())
        return _shared

## 重新加载共享实例（读表随动测试用：临时副本目录 → reload_shared(temp_dir) → 组件读到随表变的值 → reload_shared() 复原）
static func reload_shared(dir: String = "") -> GameTables:
        _shared = GameTables.new()
        _shared.load_dir(dir if dir != "" else default_config_dir())
        return _shared

func load_dir(dir: String) -> bool:
        config_dir = dir
        load_errors = []
        missing_keys = []
        status_cfg = _read_json(FILES["status"])
        partner_cfg = _read_json(FILES["partner"])
        threat_cfg = _read_json(FILES["threat"])
        items_cfg = _read_json(FILES["items"])
        exec_rules_cfg = _read_json_opt(ENGINE_FILES["exec_rules"])
        resource_cfg = _read_json_opt(ENGINE_FILES["resources"])
        world_cfg = _read_json_opt(ENGINE_FILES["world"])
        map_cfg = _read_json_opt(ENGINE_FILES["map"])
        visual_cfg = _read_json_opt(ENGINE_FILES["visual"])
        s1_world_cfg = _read_json_opt(ENGINE_FILES["s1_world"])
        s1_raid_cfg = _read_json_opt(ENGINE_FILES["s1_raid"])
        runtime_cfg = _read_json_opt(ENGINE_FILES["world_runtime"])
        s1_buildings_cfg = _read_json_opt(ENGINE_FILES["s1_buildings"])
        s1_mood_cfg = _read_json_opt(ENGINE_FILES["s1_mood"])
        s1b_runtime_cfg = _read_json_opt(ENGINE_FILES["buildings_runtime"])
        s1_map2_cfg = _read_json_opt(ENGINE_FILES["s1_map2"])
        s2_weather_cfg = _read_json_opt(ENGINE_FILES["s2_weather"])
        s2_props_cfg = _read_json_opt(ENGINE_FILES["s2_props"])
        s2_ecos_cfg = _read_json_opt(ENGINE_FILES["s2_ecos"])
        s2_vfx_cfg = _read_json_opt(ENGINE_FILES["s2_vfx"])
        persona_cfg = _read_json_opt(ENGINE_FILES["persona"])
        skins_cfg = _read_json_opt(ENGINE_FILES["skins"])
        bark_cfg = _read_json_opt(ENGINE_FILES["bark"])
        actor_dir8_cfg = _read_json_opt(ENGINE_FILES["actor_dir8"])
        _load_map2_manifest()
        _load_map2_connectors()
        partner_mirror = bool(status_cfg.get("partner_mirror", false))
        if not partner_mirror:
                _miss("s0_status.json::partner_mirror")
        return load_errors.is_empty()

func _read_json(fname: String) -> Dictionary:
        var p := config_dir.path_join(fname)
        if not FileAccess.file_exists(p):
                load_errors.append("missing:" + p)
                return {}
        var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(p))
        if typeof(v) != TYPE_DICTIONARY:
                load_errors.append("bad_json:" + p)
                return {}
        return v

## 可选表（s0_exec_rules / s0_resource_nodes / s0_world）：缺文件或坏 JSON → {}，不计 load_errors（读取处 _miss 回退）
func _read_json_opt(fname: String) -> Dictionary:
        var p := config_dir.path_join(fname)
        if not FileAccess.file_exists(p):
                return {}
        var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(p))
        if typeof(v) != TYPE_DICTIONARY:
                return {}
        return v

func _miss(key: String) -> void:
        if not missing_keys.has(key):
                missing_keys.append(key)
                push_warning("GameTables 缺字段（工程侧回退，不改 GLM 表）：" + key)

func _status_sec(sec: String) -> Dictionary:
        var v: Variant = status_cfg.get(sec, null)
        return v as Dictionary if typeof(v) == TYPE_DICTIONARY else {}

func _st_float(sec: String, key: String, fb: float) -> float:
        # 调校面板覆写（只写内存/user://，不改表）：命中 → 覆写值；未命中 → 回落真源
        var _tun := TuningOverrides.num("s0_status.%s.%s" % [sec, key])
        if not is_nan(_tun):
                return _tun
        var d := _status_sec(sec)
        if d.has(key):
                return float(d[key])
        _miss("s0_status.json::%s.%s（回退 %s）" % [sec, key, str(fb)])
        return fb

# ================================================================== 执行器/玩家共用常量（读表）

## FEED_HUNGER_GAIN ← s0_partner.json::partner.executor_constants.FEED_HUNGER_GAIN（15）
func feed_hunger_gain() -> float:
        var p: Variant = partner_cfg.get("partner", null)
        if typeof(p) == TYPE_DICTIONARY:
                var ec: Variant = (p as Dictionary).get("executor_constants", null)
                if typeof(ec) == TYPE_DICTIONARY and (ec as Dictionary).has("FEED_HUNGER_GAIN"):
                        return float((ec as Dictionary)["FEED_HUNGER_GAIN"])
        _miss("s0_partner.json::partner.executor_constants.FEED_HUNGER_GAIN（回退 %s）" % str(FALLBACK_FEED_HUNGER_GAIN))
        return FALLBACK_FEED_HUNGER_GAIN

## 玩家攻击伤害 / 搭子攻击伤害（同源，不双标）← s0_threat.json::threat.partner_attack_damage（30）
func partner_attack_damage() -> float:
        # 调校面板覆写（不改表）
        var _tun := TuningOverrides.num("s0_threat.threat.partner_attack_damage")
        if not is_nan(_tun):
                return _tun
        var t: Variant = threat_cfg.get("threat", null)
        if typeof(t) == TYPE_DICTIONARY and (t as Dictionary).has("partner_attack_damage"):
                return float((t as Dictionary)["partner_attack_damage"])
        _miss("s0_threat.json::threat.partner_attack_damage（回退 %s）" % str(FALLBACK_ATTACK_DAMAGE))
        return FALLBACK_ATTACK_DAMAGE

## 吃/投喂同一食物恢复到 hunger 的值 ← s0_items.json::items.<key>.use_effect.hunger（berry 15）
func eat_effect_hunger(item_key: String) -> float:
        var items: Variant = items_cfg.get("items", null)
        if typeof(items) == TYPE_DICTIONARY:
                var it: Variant = (items as Dictionary).get(item_key, null)
                if typeof(it) == TYPE_DICTIONARY:
                        var ue: Variant = (it as Dictionary).get("use_effect", null)
                        if typeof(ue) == TYPE_DICTIONARY and (ue as Dictionary).has("hunger"):
                                return float((ue as Dictionary)["hunger"])
        _miss("s0_items.json::items.%s.use_effect.hunger（回退 FEED_HUNGER_GAIN）" % item_key)
        return feed_hunger_gain()

# ================================================================== 初始值（玩家/搭子共用同一 init）

## {hp:100, hunger:80, stamina:100, temp:36.5} ← s0_status.json（hp.init / hunger.init / stamina.init / temp.init_c）
func status_init() -> Dictionary:
        return {
                "hp": _st_float("hp", "init", float(FALLBACK_STATUS["hp"]["init"])),
                "hunger": _st_float("hunger", "init", float(FALLBACK_STATUS["hunger"]["init"])),
                "stamina": _st_float("stamina", "init", float(FALLBACK_STATUS["stamina"]["init"])),
                "temp": _st_float("temp", "init_c", float(FALLBACK_STATUS["temp"]["init_c"])),
        }

## 状态条上限（HUD/窗口彩条口径）
func stat_max(key: String) -> float:
        match key:
                "hp":
                        return _st_float("hp", "max", 100.0)
                "hunger":
                        return _st_float("hunger", "max", 100.0)
                "stamina":
                        return _st_float("stamina", "max", 100.0)
                "temp":
                        return _st_float("temp", "max_c", 37.5)
        return 100.0

func stat_min(key: String) -> float:
        if key == "temp":
                return _st_float("temp", "min_c", 33.0)
        return 0.0

# ================================================================== 共用状态 tick（玩家与搭子同一函数）

## 固定步进/逐帧共用：就地更新 st 的 hp/hunger/stamina/temp（同一顺序、同一表、同一 ctx → 同起点结果逐项相等）
## ctx = {is_night:bool, torch_held:bool, near_campfire:bool}
## 顺序：① hunger 衰减 ② 饥饿归零扣血 ③ temp 变化(昼夜/火把/营火)并夹紧 ④ 低温扣血 ⑤ hp 自然回复(条件) ⑥ stamina 回复
func tick_state(st: Dictionary, dt: float, ctx: Dictionary = {}) -> Dictionary:
        var before := {
                "hp": float(st.get("hp", 0.0)), "hunger": float(st.get("hunger", 0.0)),
                "stamina": float(st.get("stamina", 0.0)), "temp": float(st.get("temp", 0.0)),
        }
        var hp := before["hp"] as float
        var hunger := before["hunger"] as float
        var stamina := before["stamina"] as float
        var temp := before["temp"] as float
        var hp_max := _st_float("hp", "max", 100.0)
        var hunger_max := _st_float("hunger", "max", 100.0)
        var stamina_max := _st_float("stamina", "max", 100.0)
        # ① hunger 衰减
        hunger = clampf(hunger - _st_float("hunger", "decay_points_per_s", 0.0222) * dt, 0.0, hunger_max)
        # ② 饥饿归零 → hp 损失（starvation_hp_loss_points_per_10s / 10 每秒）
        if hunger <= 0.0:
                hp -= maxf(0.0, _st_float("hunger", "starvation_hp_loss_points_per_10s", 2.0)) / 10.0 * dt
        # ③ temp 变化：白昼 +day_regen_c_per_s ／ 夜间 +night_decay_c_per_s（负值）；持火把 +torch_held_c_per_s；营火 3 m 内 +campfire_c_per_s
        var tdelta := 0.0
        if bool(ctx.get("is_night", false)):
                tdelta += _st_float("temp", "night_decay_c_per_s", -0.025)
        else:
                tdelta += _st_float("temp", "day_regen_c_per_s", 0.02)
        if bool(ctx.get("torch_held", false)):
                tdelta += _st_float("temp", "torch_held_c_per_s", 0.04)
        if bool(ctx.get("near_campfire", false)):
                tdelta += _st_float("temp", "campfire_c_per_s", 0.12)
        temp = clampf(temp + tdelta * dt, _st_float("temp", "min_c", 33.0), _st_float("temp", "max_c", 37.5))
        # ④ 低温扣血：severe_below_c 以下按 severe_hp_points_per_s（-1/s）；否则 frostbite_below_c 以下按 frostbite_hp_points_per_10s/10 每秒
        if temp < _st_float("temp", "severe_below_c", 34.0):
                hp += _st_float("temp", "severe_hp_points_per_s", -0.4) * dt
        elif temp < _st_float("temp", "frostbite_below_c", 35.0):
                hp += _st_float("temp", "frostbite_hp_points_per_10s", -1.0) / 10.0 * dt
        # ⑤ hp 自然回复：hunger > regen_conditions.hunger_above 且 temp ≥ regen_conditions.temp_c_at_or_above
        var rc_v: Variant = _status_sec("hp").get("regen_conditions", null)
        var rc: Dictionary = rc_v if typeof(rc_v) == TYPE_DICTIONARY else {}
        var hunger_above := float(rc.get("hunger_above", 60.0))
        var temp_at := float(rc.get("temp_c_at_or_above", 36.0))
        if hp < hp_max and hunger > hunger_above and temp >= temp_at:
                hp = minf(hp_max, hp + _st_float("hp", "regen_points_per_5s", 1.0) / 5.0 * dt)
        hp = clampf(hp, _st_float("hp", "death_at", 0.0), hp_max)
        # ⑥ stamina 回复（F-12 新口径，WP9 批 1）：距最近一次扣体力动作（apply_stamina_cost 成功执行 attack/forced_attack/gather）
        #    ≥ regen_delay_after_combat_s(2.0) 才 +regen_points_per_s(1.5) × dt；2 s 内 / 动作中保持原值。
        #    ctx.stamina_idle_s = 距最近一次扣体力动作的秒数（StatusTicker 按实体维护后注入）；ctx 缺省 = 已脱战（兼容既有单测）
        var sidle := float(ctx.get("stamina_idle_s", 1.0e9))
        var regen_delay := _st_float("stamina", "regen_delay_after_combat_s", 2.0)
        var regen_rate := _st_float("stamina", "regen_points_per_s", 1.5)
        var stamina_regen := 0.0
        if sidle >= regen_delay:
                stamina_regen = regen_rate * dt
                stamina = clampf(stamina + stamina_regen, 0.0, stamina_max)
        st["hp"] = hp
        st["hunger"] = hunger
        st["stamina"] = stamina
        st["temp"] = temp
        return {
                "before": before,
                "after": {"hp": hp, "hunger": hunger, "stamina": stamina, "temp": temp},
                "ctx": {"is_night": bool(ctx.get("is_night", false)), "torch_held": bool(ctx.get("torch_held", false)), "near_campfire": bool(ctx.get("near_campfire", false))},
                "stamina_regen": stamina_regen,
                "stamina_idle_s": sidle,
                "dt": dt,
        }

# ================================================================== 共用体力消耗（玩家输入 / 搭子宏 / ai_ops 同一函数）

## 消耗单价 ← s0_status.json::stamina.cost_points（attack -5 / forced_attack -8 / gather -3）
func stamina_cost(action: String) -> float:
        var sec := _status_sec("stamina")
        var costs: Variant = sec.get("cost_points", null)
        if typeof(costs) == TYPE_DICTIONARY and (costs as Dictionary).has(action):
                return float((costs as Dictionary)[action])
        _miss("s0_status.json::stamina.cost_points.%s" % action)
        return 0.0

func stamina_block_below() -> float:
        return _st_float("stamina", "block_below_points", 25.0)

## F-12 体力回复参数（只读 s0_status.json::stamina）
func stamina_regen_rate() -> float:
        return _st_float("stamina", "regen_points_per_s", 1.5)

func stamina_regen_delay() -> float:
        return _st_float("stamina", "regen_delay_after_combat_s", 2.0)

## —— S0-04 / F-03 物品字段（只读 s0_items.json::items.<key>）——
func item_def(item_key: String) -> Dictionary:
        var items: Variant = items_cfg.get("items", null)
        if typeof(items) == TYPE_DICTIONARY:
                var it: Variant = (items as Dictionary).get(item_key, null)
                if typeof(it) == TYPE_DICTIONARY:
                        return it
        return {}

func item_type(item_key: String) -> String:
        var it := item_def(item_key)
        return String(it.get("type", "material")) if not it.is_empty() else "material"

func eat_seconds(item_key: String = "berry") -> float:
        var it := item_def(item_key)
        return maxf(0.05, float(it.get("eat_seconds", 1.5))) if not it.is_empty() else 1.5

func can_chain_eat(item_key: String = "berry") -> bool:
        var it := item_def(item_key)
        return bool(it.get("can_chain_eat", true)) if not it.is_empty() else true

func stamina_blocked_feedback() -> String:
        return String(_status_sec("stamina").get("blocked_feedback", "体力不够"))

## 消耗表 ← s0_status.json::stamina.cost_points（attack -5 / forced_attack -8 / gather -3）
## 阻挡：stamina < block_below_points(25) 且 action ∈ blocked_actions → {ok:false, reason:"stamina_blocked", feedback:"体力不够"}，不扣不执行
func apply_stamina_cost(st: Dictionary, action: String) -> Dictionary:
        if not enforce_stamina_costs:
                return {"ok": true, "enforced": false, "action": action, "cost": 0.0, "stamina_before": float(st.get("stamina", 0.0)), "stamina_after": float(st.get("stamina", 0.0))}
        var sec := _status_sec("stamina")
        var cost := stamina_cost(action)
        var blocked: Variant = sec.get("blocked_actions", [])
        var cur := float(st.get("stamina", 0.0))
        if typeof(blocked) == TYPE_ARRAY and (blocked as Array).has(action) and cur < stamina_block_below():
                return {"ok": false, "enforced": true, "action": action, "cost": 0.0, "stamina_before": cur, "stamina_after": cur,
                        "reason": "stamina_blocked", "feedback": stamina_blocked_feedback()}
        var after := maxf(0.0, cur + cost)
        st["stamina"] = after
        return {"ok": true, "enforced": true, "action": action, "cost": cost, "stamina_before": cur, "stamina_after": after}

## 受伤（同种攻击 → 同一函数同一表）：hp 扣 dmg（夹在 [death_at, max]）
func apply_damage(st: Dictionary, dmg: float) -> Dictionary:
        var hp0 := float(st.get("hp", 0.0))
        var hp1 := clampf(hp0 - dmg, _st_float("hp", "death_at", 0.0), _st_float("hp", "max", 100.0))
        st["hp"] = hp1
        return {"hp_before": hp0, "hp_after": hp1, "dmg": dmg, "dropped": hp0 - hp1}

# ================================================================== 共用进食（吃 / 投喂同一函数）

## 同一食物、同一函数、同一表：成功 → bag-1、hunger +use_effect.hunger（封顶 hunger.max）；不足/被拒 → 行为一致 {ok:false, reason:"no_food"}
func eat_food(st: Dictionary, bag: Dictionary, item_key: String = "berry") -> Dictionary:
        var have := int(bag.get(item_key, 0))
        var h0 := float(st.get("hunger", 0.0))
        if have < 1:
                return {"ok": false, "reason": "no_food", "item": item_key, "gain": 0.0, "bag_after": 0,
                        "hunger_before": h0, "hunger_after": h0, "text": "没有可吃的食物（%s）" % item_key}
        bag[item_key] = have - 1
        var gain := eat_effect_hunger(item_key)
        var hmax := _st_float("hunger", "max", 100.0)
        var h1 := clampf(h0 + gain, 0.0, hmax)
        st["hunger"] = h1
        return {"ok": true, "item": item_key, "gain": gain, "bag_after": have - 1,
                "hunger_before": h0, "hunger_after": h1, "text": "吃了 %s：饥饿 %.1f→%.1f（+%s）" % [item_key, h0, h1, str(gain)]}

# ================================================================== WP9 批 2 · 只读表扩展（s0_threat / s0_items / s0_status / s0_partner）

## s0_threat.json::threat 全字段（只读；缺键走缺省回退 + _miss）
func threat_dict() -> Dictionary:
        var t: Variant = threat_cfg.get("threat", null)
        return t if typeof(t) == TYPE_DICTIONARY else {}

func threat_val(key: String, fb: float) -> float:
        # 调校面板覆写（伤害/攻速/冷却等，不改表）
        var _tun := TuningOverrides.num("s0_threat.threat.%s" % key)
        if not is_nan(_tun):
                return _tun
        var t := threat_dict()
        if t.has(key):
                return float(t[key])
        _miss("s0_threat.json::threat.%s（回退 %s）" % [key, str(fb)])
        return fb

func threat_hp() -> float:
        return threat_val("hp", 60.0)

## 玩家徒手攻击（世界层实数，wp1 断言 HP 60→30）
func player_unarmed_attack() -> float:
        # 调校面板覆写（不改表）
        var _tun := TuningOverrides.num("s0_threat.threat.player_unarmed_attack")
        if not is_nan(_tun):
                return _tun
        var t := threat_dict()
        if t.has("player_unarmed_attack"):
                return float(t["player_unarmed_attack"])
        return partner_attack_damage()

func threat_attack_damage() -> float:
        return threat_val("attack_damage_points", 8.0)

func threat_attack_cooldown() -> float:
        return threat_val("attack_cooldown_s", 1.2)

func threat_windup_s() -> float:
        return threat_val("windup_s", 0.6)

func threat_warning_display_s() -> float:
        return threat_val("warning_display_s", 0.6)

func threat_aggro_radius_m(is_night: bool) -> float:
        return threat_val("night_aggro_radius_m" if is_night else "aggro_radius_m", 6.0 if is_night else 4.0)

func threat_leash_max_m() -> float:
        return threat_val("leash_max_m", 8.0)

func threat_lose_target_after_s() -> float:
        return threat_val("lose_target_after_s", 5.0)

func threat_touch_radius_m() -> float:
        return threat_val("touch_radius_m", 1.2)

func threat_move_speed_mps() -> float:
        return threat_val("move_speed_mps", 1.9)

## s0_items.json::items.<key> 数值字段读取
func item_float(key: String, field: String, fb: float) -> float:
        var it := item_def(key)
        if not it.is_empty() and it.has(field):
                return float(it[field])
        _miss("s0_items.json::items.%s.%s（回退 %s）" % [key, field, str(fb)])
        return fb

## 火把：体温 +0.04℃/s（s0_items.torch.temp_effect_c_per_s；缺键回退 s0_status.temp.torch_held_c_per_s）
func torch_temp_c_per_s() -> float:
        var it := item_def("torch")
        if not it.is_empty() and it.has("temp_effect_c_per_s"):
                return float(it["temp_effect_c_per_s"])
        return _st_float("temp", "torch_held_c_per_s", 0.04)

func torch_light_radius_m() -> float:
        var it := item_def("torch")
        var l: Variant = it.get("light", null)
        if typeof(l) == TYPE_DICTIONARY and (l as Dictionary).has("radius_m"):
                return float((l as Dictionary)["radius_m"])
        _miss("s0_items.json::items.torch.light.radius_m（回退 3.0）")
        return 3.0

func torch_max_durability() -> float:
        var it := item_def("torch")
        if it.has("max_durability"):
                return float(it["max_durability"])
        return 120.0

## 营火：3 m 内 +0.12℃/s；光 4 m / 暖心 3 m
func campfire_temp_c_per_s() -> float:
        var it := item_def("campfire")
        if not it.is_empty() and it.has("temp_effect_c_per_s"):
                return float(it["temp_effect_c_per_s"])
        return _st_float("temp", "campfire_c_per_s", 0.12)

func campfire_radius_m() -> float:
        return _st_float("temp", "campfire_radius_m", 3.0)

func campfire_light_radius_m() -> float:
        var it := item_def("campfire")
        var l: Variant = it.get("light", null)
        if typeof(l) == TYPE_DICTIONARY and (l as Dictionary).has("radius_m"):
                return float((l as Dictionary)["radius_m"])
        return 4.0

func campfire_warm_center_m() -> float:
        var it := item_def("campfire")
        var l: Variant = it.get("light", null)
        if typeof(l) == TYPE_DICTIONARY and (l as Dictionary).has("warm_center_m"):
                return float((l as Dictionary)["warm_center_m"])
        return campfire_radius_m()

## 营火拆返 floor（s0_items.json::items.campfire.dismantle_return_floor = {wood:1, stone:1}）
func campfire_dismantle_floor() -> Dictionary:
        var it := item_def("campfire")
        var df: Variant = it.get("dismantle_return_floor", null)
        if typeof(df) == TYPE_DICTIONARY and not (df as Dictionary).is_empty():
                var out := {}
                for k in (df as Dictionary).keys():
                        out[String(k)] = int((df as Dictionary)[k])
                return out
        _miss("s0_items.json::items.campfire.dismantle_return_floor（回退 wood1+stone1）")
        return {"wood": 1, "stone": 1}

func frostbite_below_c() -> float:
        return _st_float("temp", "frostbite_below_c", 35.0)

## S1-A #4：夜寒新数值读表（不改表）：夜 −0.025℃/s、火把净 +0.015（−0.025+0.04）、severe −0.4 hp/s
func night_decay_c_per_s() -> float:
        return _st_float("temp", "night_decay_c_per_s", -0.025)

func day_regen_c_per_s() -> float:
        return _st_float("temp", "day_regen_c_per_s", 0.02)

func torch_held_c_per_s() -> float:
        return _st_float("temp", "torch_held_c_per_s", 0.04)

func frostbite_hp_per_s() -> float:
        return _st_float("temp", "frostbite_hp_points_per_10s", -1.0) / 10.0

func severe_hp_per_s() -> float:
        return _st_float("temp", "severe_hp_points_per_s", -0.4)

func severe_below_c() -> float:
        return _st_float("temp", "severe_below_c", 34.0)

func death_at() -> float:
        return _st_float("hp", "death_at", 0.0)

## s0_partner.json::partner 段（只读）
func partner_dict() -> Dictionary:
        var p: Variant = partner_cfg.get("partner", null)
        return p if typeof(p) == TYPE_DICTIONARY else {}

func partner_val(key: String, fb: float) -> float:
        var p := partner_dict()
        if p.has(key):
                return float(p[key])
        _miss("s0_partner.json::partner.%s（回退 %s）" % [key, str(fb)])
        return fb

## 代搬消耗（s0_partner.partner.haul_cost_points_per_trip = -12）
func haul_cost_points() -> float:
        return partner_val("haul_cost_points_per_trip", -12.0)

func partner_stop_work_below() -> float:
        return partner_val("stop_work_below_points", 25.0)

func partner_follow_keep_m() -> float:
        return partner_val("follow_keep_m", 2.5)

func partner_attack_keep_m() -> float:
        return partner_val("attack_keep_m", 1.6)

func partner_chase_max_m() -> float:
        return partner_val("chase_max_m", 8.0)

func partner_nightfall_pre_warn_s() -> float:
        return partner_val("nightfall_pre_warn_s", 60.0)

## WP9.5 · 松弛跟随带（GLM 回执 58 ③）← s0_partner.json::partner.follow_band.{free_radius_m, return_to_m, tight_keep_m}
##   缺键 → 工程侧回退 = 当前表值（10.0 / 6.0 / 2.5）+ push_warning + missing_keys（不改 GLM 表）
func _partner_sub_float(sub: String, key: String, fb: float) -> float:
        var b: Variant = partner_dict().get(sub, null)
        if typeof(b) == TYPE_DICTIONARY and (b as Dictionary).has(key):
                return float((b as Dictionary)[key])
        _miss("s0_partner.json::partner.%s.%s（回退 %s）" % [sub, key, str(fb)])
        return fb

func partner_follow_free_radius_m() -> float:
        return _partner_sub_float("follow_band", "free_radius_m", 10.0)

func partner_follow_return_to_m() -> float:
        return _partner_sub_float("follow_band", "return_to_m", 6.0)

func partner_follow_tight_keep_m() -> float:
        return _partner_sub_float("follow_band", "tight_keep_m", 2.5)

## WP9.5 · 吹哨软召回（GLM 回执 58 ①）← s0_partner.json::partner.whistle.{merge_window_ms, decision_window_ms, reject_far_m}
func partner_whistle_merge_window_ms() -> float:
        return _partner_sub_float("whistle", "merge_window_ms", 5000.0)

func partner_whistle_decision_window_ms() -> float:
        return _partner_sub_float("whistle", "decision_window_ms", 3000.0)

func partner_whistle_reject_far_m() -> float:
        return _partner_sub_float("whistle", "reject_far_m", 16.0)

## 三格边界（S0-09：充沛 50–100 / 疲态 25–50 / 力竭 0–25；边界归左档 → =50 充沛、=25 疲态、=0 力竭）
func partner_band(stamina: float) -> String:
        var p := partner_dict()
        var bands: Variant = p.get("stamina_bands", null)
        if typeof(bands) == TYPE_ARRAY and (bands as Array).size() > 0:
                var best_name := ""
                var best_min := -1.0
                for b in (bands as Array):
                        if typeof(b) != TYPE_DICTIONARY:
                                continue
                        var rmin := float((b as Dictionary).get("range_min", 0.0))
                        if stamina >= rmin and rmin > best_min:
                                best_min = rmin
                                best_name = String((b as Dictionary).get("band", ""))
                if best_name != "":
                        return best_name
        _miss("s0_partner.json::partner.stamina_bands（回退 50/25 两界）")
        if stamina >= 50.0:
                return "充沛"
        if stamina >= 25.0:
                return "疲态"
        return "力竭"

## 搭子代搬（−12/轮，haul_cost_points_per_trip）：与体力消耗同口径（enforce 关时不生效；<stop_work_below 拒绝「体力不够」）
func apply_partner_haul_cost(st: Dictionary) -> Dictionary:
        var cur := float(st.get("stamina", 0.0))
        if not enforce_stamina_costs:
                return {"ok": true, "enforced": false, "cost": 0.0, "stamina_before": cur, "stamina_after": cur}
        if cur < partner_stop_work_below():
                return {"ok": false, "enforced": true, "reason": "stamina_blocked", "cost": 0.0, "stamina_before": cur, "stamina_after": cur, "feedback": stamina_blocked_feedback()}
        var cost := haul_cost_points()
        var after := maxf(0.0, cur + cost)
        st["stamina"] = after
        return {"ok": true, "enforced": true, "cost": cost, "stamina_before": cur, "stamina_after": after}

## 搭子力竭停工阈值判定（< stop_work_below_points 25 → 力竭：停工待命，只接受投喂）
func partner_exhausted(st: Dictionary) -> bool:
        return float(st.get("stamina", 0.0)) < partner_stop_work_below()

# ================================================================== S0 数据分离（2026-12-23）：SPEED / 执行器常量 / 自持规则

## 移动速度 px/s ← s0_status.json::movement.{player,partner,threat}_px_s（GLM 回执 57：110 / 110 / 60.8）
## 缺键：工程侧回退 110 / 110 / 60.8 + push_warning + missing_keys（不改 GLM 表）
func movement_px_s(who: String) -> float:
        # 调校面板覆写（移速，不改表）
        var _tun0 := TuningOverrides.num("s0_status.movement.%s_px_s" % who)
        if not is_nan(_tun0):
                return _tun0
        var mv: Variant = status_cfg.get("movement", null)
        var key := ""
        var fb := 110.0
        match who:
                "player":
                        key = "player_px_s"
                        fb = 110.0
                "partner":
                        key = "partner_px_s"
                        fb = 110.0
                "threat":
                        key = "threat_px_s"
                        fb = 60.8
                _:
                        _miss("s0_status.json::movement 未知实体「%s」（回退 110）" % who)
                        return 110.0
        if typeof(mv) == TYPE_DICTIONARY and (mv as Dictionary).has(key):
                return float((mv as Dictionary)[key])
        _miss("s0_status.json::movement.%s（回退 %s）" % [key, str(fb)])
        return fb

func _exec_consts() -> Dictionary:
        var ec: Variant = partner_dict().get("executor_constants", null)
        return ec if typeof(ec) == TYPE_DICTIONARY else {}

func exec_const_float(key: String, fb: float) -> float:
        var ec := _exec_consts()
        if ec.has(key):
                return float(ec[key])
        _miss("s0_partner.json::partner.executor_constants.%s（回退 %s）" % [key, str(fb)])
        return fb

## 投喂动作时长 ms ← executor_constants.FEED_MS（1500）
func feed_ms() -> float:
        return exec_const_float("FEED_MS", 1500.0)

## M_HOLD 裸 wait 循环节拍 ms ← executor_constants.HOLD_WAIT_MS（300）
func hold_wait_ms() -> float:
        return exec_const_float("HOLD_WAIT_MS", 300.0)

## 回营停靠半径 px ← executor_constants.HOME_STOP_PX（24）
func home_stop_px() -> float:
        return exec_const_float("HOME_STOP_PX", 24.0)

## 缺省停靠距离 m ← executor_constants.KEEP_M：role ∈ player|feed → feed(1.2) ｜ node|work → work(1.4) ｜ threat|attack → attack(1.6)
func keep_m(role: String) -> float:
        var mapped := ""
        var fb := 1.2
        match role:
                "player", "feed":
                        mapped = "feed"
                        fb = 1.2
                "node", "work":
                        mapped = "work"
                        fb = 1.4
                "threat", "attack":
                        mapped = "attack"
                        fb = 1.6
                _:
                        _miss("s0_partner.json::partner.executor_constants.KEEP_M 未知角色「%s」（回退 1.2）" % role)
                        return 1.2
        var km: Variant = _exec_consts().get("KEEP_M", null)
        if typeof(km) == TYPE_DICTIONARY and (km as Dictionary).has(mapped):
                return float((km as Dictionary)[mapped])
        _miss("s0_partner.json::partner.executor_constants.KEEP_M.%s（回退 %s）" % [mapped, str(fb)])
        return fb

## 唯一可投喂食物 id ← s0_partner.json::partner.feed_food_id（berry）
func feed_food_id() -> String:
        var p := partner_dict()
        if p.has("feed_food_id") and String(p["feed_food_id"]) != "":
                return String(p["feed_food_id"])
        _miss("s0_partner.json::partner.feed_food_id（回退 berry）")
        return "berry"

## 拾取/拆除半径 m ← s0_resource_nodes.json::pickup_radius_m（2.0）
func pickup_radius_m() -> float:
        if resource_cfg.has("pickup_radius_m"):
                return float(resource_cfg["pickup_radius_m"])
        _miss("s0_resource_nodes.json::pickup_radius_m（回退 2.0）")
        return 2.0

## 放置轮廓半宽 px ← s0_world.json::placement.outline_grid[0] × PX_PER_M / 2（1×1 格 → 16 px）
func placement_half_px() -> float:
        var pl: Variant = world_cfg.get("placement", null)
        if typeof(pl) == TYPE_DICTIONARY:
                var og: Variant = (pl as Dictionary).get("outline_grid", null)
                if typeof(og) == TYPE_ARRAY and (og as Array).size() > 0:
                        return float((og as Array)[0]) * EntityAPI.PX_PER_M / 2.0
        _miss("s0_world.json::placement.outline_grid（回退 1×1 格 → 16 px）")
        return 1.0 * EntityAPI.PX_PER_M / 2.0

## 背包格数 ← s0_items.json::bag.bag_slots（12）
func bag_slots() -> int:
        var b: Variant = items_cfg.get("bag", null)
        if typeof(b) == TYPE_DICTIONARY and (b as Dictionary).has("bag_slots"):
                return int((b as Dictionary)["bag_slots"])
        _miss("s0_items.json::bag.bag_slots（回退 12）")
        return 12

## 工程自持运行规则 ← s0_exec_rules.json（status=dev_default_pending_glm）：{section: {key: {"value": x, "_source": "…"}}}
func exec_rule(section: String, key: String, fb: float) -> float:
        # 调校面板覆写（工程自持规则运行参数，不改表）
        var _tun := TuningOverrides.num("s0_exec_rules.%s.%s" % [section, key])
        if not is_nan(_tun):
                return _tun
        var sec: Variant = exec_rules_cfg.get(section, null)
        if typeof(sec) == TYPE_DICTIONARY:
                var e: Variant = (sec as Dictionary).get(key, null)
                if typeof(e) == TYPE_DICTIONARY and (e as Dictionary).has("value"):
                        return float((e as Dictionary)["value"])
        _miss("s0_exec_rules.json::%s.%s（回退 %s）" % [section, key, str(fb)])
        return fb

func exec_rule_int(section: String, key: String, fb: int) -> int:
        return int(round(exec_rule(section, key, float(fb))))

# ================================================================== MAP1 双档解耦（s0_map.json，2026-12-23）
## 档位规则：正式运行取 s0_map.json::active（map_v1）；`--script` 回归入口默认 fixture_wp9；`--map-profile=<名>` 强制；
## 测试可在实例化 main.tscn 前调 GameTables.set_map_profile("map_v1") 进正式档。

static func _read_map_cfg_static() -> Dictionary:
        if _map_cfg_static.is_empty():
                var p := default_config_dir().path_join("s0_map.json")
                if FileAccess.file_exists(p):
                        var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(p))
                        if typeof(v) == TYPE_DICTIONARY:
                                _map_cfg_static = v
        return _map_cfg_static

static func boot_map_profile() -> String:
        if _map_profile != "":
                return _map_profile
        var forced := ""
        for a in OS.get_cmdline_user_args():
                if String(a).begins_with("--map-profile="):
                        forced = String(a).substr("--map-profile=".length())
        var script_mode := OS.get_cmdline_args().has("--script")
        if forced == "":
                forced = MAP_PROFILE_FIXTURE if script_mode else String(_read_map_cfg_static().get("active", MAP_PROFILE_V1))
        _map_profile = forced
        return _map_profile

static func set_map_profile(name: String) -> void:
        _map_profile = name

static func map_profile_name() -> String:
        return boot_map_profile()

static func map_active() -> String:
        return String(_read_map_cfg_static().get("active", MAP_PROFILE_V1))

static func map_profile_static(pname: String = "") -> Dictionary:
        var cfg := _read_map_cfg_static()
        var profs: Variant = cfg.get("profiles", null)
        if typeof(profs) != TYPE_DICTIONARY:
                return {}
        var n := pname if pname != "" else map_profile_name()
        var v: Variant = (profs as Dictionary).get(n, null)
        return v as Dictionary if typeof(v) == TYPE_DICTIONARY else {}

func _vec2_from(arr: Variant, fb: Vector2) -> Vector2:
        if typeof(arr) == TYPE_ARRAY and (arr as Array).size() >= 2:
                return Vector2(float(arr[0]), float(arr[1]))
        if typeof(arr) == TYPE_VECTOR2:
                return arr
        return fb

func _map_prof() -> Dictionary:
        var profs: Variant = map_cfg.get("profiles", null)
        if typeof(profs) == TYPE_DICTIONARY:
                var v: Variant = (profs as Dictionary).get(map_profile_name(), null)
                if typeof(v) == TYPE_DICTIONARY:
                        return v as Dictionary
        return map_profile_static()

func map_is_v1() -> bool:
        return map_profile_name() == MAP_PROFILE_V1

## S1-C：当前是否 MAP2 拼装档
func map_is_map2() -> bool:
        return map_profile_name() == MAP_PROFILE_MAP2

## 走 walkmask 的档（map_v1 / map2_v1）；fixture 退化为旧 PLAY_RECT 口径
func map_mask_active() -> bool:
        return map_is_v1() or map_is_map2()

# ===== S1-C MAP2 模块化拼装框架（块表 / 锚点 / 接缝；manifest 覆盖 config 回退） =====

## S1 收口：导出包（pck）内 res:// 原文件不在磁盘 → 依次试 res:// / 磁盘绝对 / config 副本
func _map2_open_json(paths: Array) -> Dictionary:
        for pth in paths:
                var sp := String(pth)
                if sp == "":
                        continue
                if FileAccess.file_exists(sp):
                        var f := FileAccess.open(sp, FileAccess.READ)
                        if f != null:
                                var txt := f.get_as_text()
                                f.close()
                                var parsed0 = JSON.parse_string(txt)
                                if typeof(parsed0) == TYPE_DICTIONARY:
                                        return parsed0
                var abs := ProjectSettings.globalize_path(sp)
                if abs != sp and FileAccess.file_exists(abs):
                        var f2 := FileAccess.open(abs, FileAccess.READ)
                        if f2 != null:
                                var txt2 := f2.get_as_text()
                                f2.close()
                                var parsed2 = JSON.parse_string(txt2)
                                if typeof(parsed2) == TYPE_DICTIONARY:
                                        return parsed2
        return {}

func _res_exists(p: String) -> bool:
        if p == "":
                return false
        if FileAccess.file_exists(p):
                return true
        var abs := ProjectSettings.globalize_path(p)
        if abs != p and FileAccess.file_exists(abs):
                return true
        return ResourceLoader.exists(p)

func _load_map2_manifest() -> void:
        _map2_blocks = []
        _map2_missing = []
        map2_manifest = {}
        map2_manifest_loaded = false
        var mpath: String = String(s1_map2_cfg.get("manifest_path", "res://assets/jintu/map2/map2_blocks_manifest.json"))
        if mpath == "":
                return
        var parsed: Dictionary = _map2_open_json([mpath, config_dir.path_join("map2_blocks_manifest.json")])
        if parsed.is_empty():
                _miss("map2_manifest")
                return
        map2_manifest = parsed
        map2_manifest_loaded = true
        var by_id: Dictionary = {}
        for b in s1_map2_cfg.get("blocks", []):
                by_id[String(b.get("id", ""))] = b.duplicate(true)
        for mb in map2_manifest.get("blocks", []):
                var bid := String(mb.get("id", ""))
                if bid == "":
                        continue
                var col = mb.get("col", null)
                var row = mb.get("row", null)
                if col == null or row == null:
                        # 备用件未落格（col/row=null）：保留 reserved 占位，本轮不接
                        if by_id.has(bid):
                                by_id[bid]["present"] = false
                                by_id[bid]["reserved"] = true
                        continue
                var d: Dictionary = by_id.get(bid, {"id": bid})
                d["id"] = bid
                d["col"] = int(col)
                d["row"] = int(row)
                d["ground"] = _map2_res_path(String(mb.get("ground_1x", d.get("ground", ""))))
                d["walkmask"] = _map2_res_path(String(mb.get("walkmask", d.get("walkmask", ""))))
                d["biome_mask"] = _map2_res_path(String(mb.get("biome_mask", d.get("biome_mask", ""))))
                d["walkmask_size"] = mb.get("walkmask_size", d.get("walkmask_size", [512, 320]))
                d["walkmask_cell_px"] = 4
                d["walk_thresholds"] = {"land_min": 250, "shallow_min": 64, "shallow_max": 192}
                d["shallow_speed_mul"] = 0.6
                d["anchors"] = mb.get("anchors", d.get("anchors", {}))
                d["present"] = _res_exists(String(d.get("walkmask", "")))
                if not bool(d["present"]):
                        _miss("map2_block_" + bid)
                        _map2_missing.append(bid)
                by_id[bid] = d
        for k in by_id:
                _map2_blocks.append(by_id[k])

func _map2_res_path(rel: String) -> String:
        if rel == "":
                return ""
        if rel.begins_with("res://"):
                return rel
        return "res://assets/jintu/map2/" + rel.get_file()

func map2_world_rect() -> Rect2:
        var wr = s1_map2_cfg.get("world_rect", [0, 0, 4096, 2560])
        if map2_manifest_loaded and map2_manifest.has("world"):
                var wp = map2_manifest["world"].get("world_px", null)
                if wp != null:
                        wr = [0, 0, int(wp[0]), int(wp[1])]
        return Rect2(float(wr[0]), float(wr[1]), float(wr[2]), float(wr[3]))

func map2_tile_size() -> Vector2:
        var tl = s1_map2_cfg.get("tile", [2048, 1280])
        if map2_manifest_loaded and map2_manifest.has("world"):
                var bp = map2_manifest["world"].get("block_px", null)
                if bp != null:
                        tl = bp
        return Vector2(float(tl[0]), float(tl[1]))

func map2_px_per_m() -> float:
        if map2_manifest_loaded and map2_manifest.has("world"):
                return float(map2_manifest["world"].get("px_per_m", 32.0))
        return float(s1_map2_cfg.get("px_per_m", 32.0))

func map2_blocks() -> Array:
        return _map2_blocks.duplicate(true)

func map2_block_at(col: int, row: int) -> Dictionary:
        for b in _map2_blocks:
                if b.get("col") == col and b.get("row") == row:
                        return b.duplicate(true)
        return {}

func map2_block_by_id(id: String) -> Dictionary:
        for b in _map2_blocks:
                if String(b.get("id", "")) == id:
                        return b.duplicate(true)
        return {}

func map2_seam() -> Dictionary:
        var seam: Dictionary = s1_map2_cfg.get("seam", {}).duplicate(true)
        if map2_manifest_loaded and map2_manifest.has("seam"):
                seam.merge(map2_manifest["seam"], true)
        return seam

func map2_anchor(key: String) -> Vector2:
        var v = s1_map2_cfg.get("anchors", {}).get(key, [])
        if v is Array and v.size() >= 2:
                return Vector2(float(v[0]), float(v[1]))
        return Vector2(-1, -1)

func map2_iron_nodes() -> Array:
        var out: Array = []
        if map2_manifest_loaded:
                for n in map2_manifest.get("iron_nodes_world_px", []):
                        var wp = n.get("world_px", [])
                        if wp.size() >= 2:
                                out.append({"id": String(n.get("id", "")), "pos": Vector2(float(wp[0]), float(wp[1]))})
        if out.is_empty():
                for n in s1_map2_cfg.get("anchors", {}).get("iron_nodes", []):
                        var wp = n.get("world_px", [])
                        if wp.size() >= 2:
                                out.append({"id": String(n.get("id", "")), "pos": Vector2(float(wp[0]), float(wp[1]))})
        return out

func map2_entry_markers() -> Array:
        var out: Array = []
        if map2_manifest_loaded:
                for n in map2_manifest.get("raid_entry_markers_world_px", []):
                        var wp = n.get("world_px", [])
                        if wp.size() >= 2:
                                out.append({"id": String(n.get("id", "")), "pos": Vector2(float(wp[0]), float(wp[1]))})
        var em: Dictionary = s1_map2_cfg.get("anchors", {}).get("entry_markers", {})
        for k in ["raid_entry_nw", "raid_entry_se"]:
                if em.has(k):
                        var wp = em[k]
                        out.append({"id": String(k), "pos": Vector2(float(wp[0]), float(wp[1]))})
        return out

func map2_elite_markers() -> Array:
        var out: Array = []
        if map2_manifest_loaded:
                for n in map2_manifest.get("elite_markers_world_px", []):
                        var wp = n.get("world_px", [])
                        if wp.size() >= 2:
                                out.append({"id": String(n.get("id", "")), "pos": Vector2(float(wp[0]), float(wp[1]))})
        if out.is_empty():
                var em: Dictionary = s1_map2_cfg.get("anchors", {}).get("elite_marker", {})
                for k in em:
                        var wp = em[k]
                        out.append({"id": String(k), "pos": Vector2(float(wp[0]), float(wp[1]))})
        return out

# ===== T-081 物件层小样（A-098-ENG）：config/s2_props.json 只读访问器（代码零硬编码数值） =====

func s2_props_cfg_all() -> Dictionary:
        return s2_props_cfg

func s2_props_list() -> Array:
        var v: Variant = s2_props_cfg.get("props", null)
        return v as Array if typeof(v) == TYPE_ARRAY else []

func s2_props_defaults() -> Dictionary:
        var v: Variant = s2_props_cfg.get("defaults", null)
        return v as Dictionary if typeof(v) == TYPE_DICTIONARY else {}

func s2_props_grid_cell_px() -> float:
        return float(s2_props_cfg.get("grid_cell_px", 32.0))

func s2_props_label_interval_s() -> float:
        return maxf(0.05, float(s2_props_cfg.get("label_check_interval_s", 0.2)))

func s2_props_edge_band_px() -> float:
        return maxf(0.0, float(s2_props_cfg.get("edge_band_px", 24.0)))

func s2_props_actor_collision_radius_px() -> float:
        return maxf(4.0, float(s2_props_cfg.get("actor_collision_radius_px", 10.0)))

func s2_props_wall_thickness_px() -> float:
        return maxf(8.0, float(s2_props_cfg.get("world_wall_thickness_px", 32.0)))

func s2_props_enabled() -> bool:
        return bool(s2_props_cfg.get("active", false)) and not s2_props_list().is_empty()

# ===== T-085 三生态独立体系（A-106-ENG）：config/s2_ecos.json 只读访问器（代码零硬编码数值） =====

func s2_ecos_enabled() -> bool:
        return bool(s2_ecos_cfg.get("active", false)) and not s2_ecos_list().is_empty()

func s2_ecos_all() -> Dictionary:
        return s2_ecos_cfg

func s2_ecos_list() -> Dictionary:
        var v: Variant = s2_ecos_cfg.get("ecos", null)
        return v as Dictionary if typeof(v) == TYPE_DICTIONARY else {}

func s2_ecos_by_id(eco_id: String) -> Dictionary:
        var es := s2_ecos_list()
        var v: Variant = es.get(eco_id, null)
        return v as Dictionary if typeof(v) == TYPE_DICTIONARY else {}

func s2_ecos_biome_map() -> Dictionary:
        var v: Variant = s2_ecos_cfg.get("biome_to_eco", null)
        return v as Dictionary if typeof(v) == TYPE_DICTIONARY else {}

func s2_ecos_boundary() -> Dictionary:
        var v: Variant = s2_ecos_cfg.get("boundary", null)
        return v as Dictionary if typeof(v) == TYPE_DICTIONARY else {}

func s2_ecos_prefixes() -> Array:
        var v: Variant = s2_ecos_cfg.get("eco_prefixes", null)
        return v as Array if typeof(v) == TYPE_ARRAY else []

## T-085：按物件 sub 查生态专属产出（s2_ecos.json::drops.from_prop 命中 → {drop_id: 1}；未命中 → {}）
func s2_eco_yield_for(sub: String) -> Dictionary:
        var es := s2_ecos_list()
        for eco_key in es.keys():
                var eco: Dictionary = es[eco_key] as Dictionary
                var drops: Array = eco.get("drops", []) as Array
                for d in drops:
                        var dd: Dictionary = d as Dictionary
                        if String(dd.get("from_prop", "")) == sub and String(dd.get("id", "")) != "":
                                return {String(dd.get("id", "")): 1}
        return {}

# ===== A-106-VFX 首批动态效果（方案 B 收口，README_INTEGRATION §2.2）：s2_vfx.json 只读访问器 =====
## vfx_val(["fx","hit","flash_s"]) → 值或 null；FXKit 缺键走自身回退（不崩）。
## TuningOverrides 覆写键口径："s2_vfx.fx.hit.flash_s"（vfx_val 内查询，优先于表）。
func vfx_val(path: Array) -> Variant:
        var cur: Variant = s2_vfx_cfg
        var key := "s2_vfx"
        for k in path:
                key += "." + String(k)
        var tun := TuningOverrides.num(key)
        if not is_nan(tun):
                return tun
        for k2 in path:
                if typeof(cur) != TYPE_DICTIONARY or not (cur as Dictionary).has(k2):
                        return null
                cur = (cur as Dictionary)[k2]
        return cur

## vfx_biome("wl"/"oa"/"mu") → biomes 节（含 ambient_tint/telegraph_color/style 等）；缺键 → {}
func vfx_biome(biome: String) -> Dictionary:
        var v: Variant = vfx_val(["biomes", biome])
        return v as Dictionary if typeof(v) == TYPE_DICTIONARY else {}

func map2_missing() -> Array:
        return _map2_missing.duplicate()

# ===== A-077 连接器叠加层（渡口 / 栈道 / 堤道；查询优先级 connector > block） =====

func _conn_res_path(rel: String) -> String:
        if rel == "":
                return ""
        if rel.begins_with("res://"):
                return rel
        return "res://assets/jintu/map2/connectors/" + rel.get_file()

func _load_map2_connectors() -> void:
        _connectors = []
        _connectors_no_build_rects = []
        _connectors_manifest_loaded = false
        var ccfg: Dictionary = s1_map2_cfg.get("connectors", {})
        var mpath: String = String(ccfg.get("manifest_path", "res://assets/jintu/map2/connectors/map2_connectors_manifest.json"))
        var items_default: Array = ccfg.get("items", [])
        var parsed: Dictionary = {}
        if mpath != "":
                parsed = _map2_open_json([mpath, config_dir.path_join("map2_connectors.json")])
        if not parsed.is_empty():
                _connectors_manifest_loaded = true
        else:
                _miss("map2_connectors_manifest")
        # A-078 禁建红区：manifest no_build_rects = [[x,y,w,h],...] → Rect2 列表（缺 → 空 + _miss）
        for r in parsed.get("no_build_rects", []):
                if r is Array and (r as Array).size() >= 4:
                        _connectors_no_build_rects.append(Rect2(float(r[0]), float(r[1]), float(r[2]), float(r[3])))
        if not parsed.is_empty() and _connectors_no_build_rects.is_empty():
                _miss("map2_connectors_manifest.no_build_rects")
        var src: Array = parsed.get("connectors", items_default)
        for c in src:
                var cid := String(c.get("id", ""))
                if cid == "":
                        continue
                var rect_arr = c.get("rect_px", c.get("world_rect_px", []))
                var rect := Rect2()
                if rect_arr is Array and rect_arr.size() >= 4:
                        rect = Rect2(float(rect_arr[0]), float(rect_arr[1]), float(rect_arr[2]), float(rect_arr[3]))
                var ground := _conn_res_path(String(c.get("ground", "")))
                var walkmask := _conn_res_path(String(c.get("walkmask", "")))
                var biome := _conn_res_path(String(c.get("biome", "")))
                var present := walkmask == "" or _res_exists(walkmask)
                if not present:
                        _miss("map2_connector_" + cid)
                _connectors.append({
                        "id": cid,
                        "kind": String(c.get("kind", "")),
                        "rect": rect,
                        "ground": ground,
                        "walkmask": walkmask,
                        "biome": biome,
                        "cell_px": int(c.get("cell_px", 4)),
                        "present": present,
                        "note": String(c.get("note", "")),
                })

## 连接器列表（测试可经 set_map2_connectors_override 注入 fixture；运行时读 manifest/config）
func map2_connectors() -> Array:
        if not _conn_override.is_empty():
                return _conn_override.duplicate(true)
        return _connectors.duplicate(true)

func set_map2_connectors_override(arr: Array) -> void:
        _conn_override = arr

func map2_connectors_manifest_loaded() -> bool:
        return _connectors_manifest_loaded

## A-078：connector 禁建红区（Rect2 列表；manifest no_build_rects 为唯一真源）
func map2_no_build_rects() -> Array:
        return _connectors_no_build_rects.duplicate()

func map_rect() -> Rect2:
        var arr: Variant = _map_prof().get("world_rect", null)
        if typeof(arr) == TYPE_ARRAY and (arr as Array).size() == 4:
                return Rect2(float(arr[0]), float(arr[1]), float(arr[2]), float(arr[3]))
        return Rect2(0.0, 0.0, 0.0, 0.0)

func map_px_per_m() -> float:
        var p := _map_prof()
        return float(p["px_per_m"]) if p.has("px_per_m") else EntityAPI.PX_PER_M

func map_anchor(key: String) -> Vector2:
        var a: Variant = _map_prof().get("anchors", null)
        if typeof(a) == TYPE_DICTIONARY and (a as Dictionary).has(key):
                return _vec2_from((a as Dictionary)[key], Vector2.ZERO)
        _miss("s0_map.json::profiles.<%s>.anchors.%s" % [map_profile_name(), key])
        return Vector2.ZERO

func map_home() -> Vector2:
        return map_anchor("camp")

func map_spawn_player() -> Vector2:
        return map_anchor("player_spawn")

func map_spawn_partner() -> Vector2:
        return map_anchor("partner_spawn")

func map_safe_m(key: String) -> float:
        var s: Variant = _map_prof().get("safe", null)
        if typeof(s) == TYPE_DICTIONARY and (s as Dictionary).has(key):
                return float((s as Dictionary)[key])
        _miss("s0_map.json::profiles.<%s>.safe.%s" % [map_profile_name(), key])
        return 0.0

func map_camp_build_radius_m() -> float:
        return map_safe_m("camp_build_radius_m")

func map_ground() -> Dictionary:
        var g: Variant = _map_prof().get("ground", null)
        return g as Dictionary if typeof(g) == TYPE_DICTIONARY else {}

func map_walkmask_path() -> String:
        return String(_map_prof().get("walkmask", "")) if _map_prof().has("walkmask") else ""

func map_walkmask_size() -> Vector2i:
        var s: Variant = _map_prof().get("walkmask_size", null)
        if typeof(s) == TYPE_ARRAY and (s as Array).size() >= 2:
                return Vector2i(int(s[0]), int(s[1]))
        return Vector2i.ZERO

func map_walkmask_cell_px() -> float:
        var p := _map_prof()
        return float(p["walkmask_cell_px"]) if p.has("walkmask_cell_px") else 0.0

func map_walk_thresholds() -> Dictionary:
        var t: Variant = _map_prof().get("walk_thresholds", null)
        return t as Dictionary if typeof(t) == TYPE_DICTIONARY else {}

func map_shallow_speed_mul() -> float:
        var p := _map_prof()
        return float(p["shallow_speed_mul"]) if p.has("shallow_speed_mul") else 1.0

func map_biome_mask_path() -> String:
        return String(_map_prof().get("biome_mask", "")) if _map_prof().has("biome_mask") else ""

func map_biome_classes() -> Array:
        var c: Variant = _map_prof().get("biome_classes", null)
        return c as Array if typeof(c) == TYPE_ARRAY else []

func map_spawn_cfg() -> Dictionary:
        var s: Variant = _map_prof().get("spawn", null)
        return s as Dictionary if typeof(s) == TYPE_DICTIONARY else {}

## MAP1 档 s0_map.json::profiles.<active>.threat_spawn 原始值（S0 旧口径 5/3/2，只读留档用）
func map_threat_spawn_base_cfg() -> Dictionary:
        var s: Variant = _map_prof().get("threat_spawn", null)
        return s as Dictionary if typeof(s) == TYPE_DICTIONARY else {}

## S1-B（LAW-1502 §1 · A-069-GLM §3b）：有效刷怪上限 = s0_map profile 基底（seed/biome_weights/search_radius_cells 沿用）
## + s1_world.json::threat_spawn_s1 六键覆盖（wander_max 8 / active_max_screen 4 / per_day_max 4 / same_point_interval_s 120 / min_dist_player_m 15 / camp_keepout_m 12）。
## 表缺/键缺 → 工程回退 FALLBACK_S1_THREAT_SPAWN（与表同值）+ _miss。Map1Spawner / ThreatAI / 动态补充器全部走本函数。
func map_threat_spawn_cfg() -> Dictionary:
        var base := map_threat_spawn_base_cfg().duplicate(true)
        if base.is_empty():
                return {}
        var ov := s1_threat_spawn_overrides()
        for k in ov.keys():
                base[k] = ov[k]
        # 调校面板覆写（刷怪节奏六键，不改表）
        for k in base.keys():
                var _tun := TuningOverrides.num("s1_world.threat_spawn_s1.%s" % String(k))
                if not is_nan(_tun):
                        base[k] = _tun
        return base

func map_markers() -> Dictionary:
        var mk: Variant = _map_prof().get("markers", null)
        return mk as Dictionary if typeof(mk) == TYPE_DICTIONARY else {}

## S1-A #3：相机取景 zoom ← s0_map.json::profiles.<active>.camera_zoom（GLM A-069-GLM §9 / _camera_note：1.2）
func map_camera_zoom() -> float:
        var p := _map_prof()
        if p.has("camera_zoom"):
                return maxf(0.1, float(p["camera_zoom"]))
        _miss("s0_map.json::profiles.<%s>.camera_zoom（回退 1.2）" % map_profile_name())
        return 1.2

## T-086：滚轮缩放档位 ← s0_map.json::profiles.<active>.camera_zoom_range（min/max/step_mult；缺键回退 0.6–2.0/×1.15）
func map_camera_zoom_range() -> Dictionary:
        var p := _map_prof()
        var r: Variant = p.get("camera_zoom_range", null)
        if r is Dictionary and r.has("min") and r.has("max"):
                var step := 1.15
                if r.has("step_mult"):
                        step = clampf(float(r["step_mult"]), 1.01, 2.0)
                return {"min": maxf(0.1, float(r["min"])), "max": maxf(0.2, float(r["max"])), "step_mult": step}
        _miss("s0_map.json::profiles.<%s>.camera_zoom_range（回退 0.6–2.0/×1.15）" % map_profile_name())
        return {"min": 0.6, "max": 2.0, "step_mult": 1.15}

# ================================================================== S1-B 世界活性表（s1_world.json / s1_raid.json / s1_world_runtime.json）

## 节点类别别名：iron → iron_node（s1_world.json::nodes 用 iron_node）
func _s1_node_alias(sub: String) -> String:
        if sub == "iron":
                return "iron_node"
        return sub

## s1_world.json::nodes.<sub>（不存在返回 {}）
func s1_node_cfg(sub: String) -> Dictionary:
        var nodes: Variant = s1_world_cfg.get("nodes", null)
        if typeof(nodes) != TYPE_DICTIONARY:
                return {}
        var d: Dictionary = nodes as Dictionary
        for k in [sub, sub + "_node", _s1_node_alias(sub)]:
                if d.has(k) and typeof(d[k]) == TYPE_DICTIONARY:
                        return d[k] as Dictionary
        return {}

## 再生天数 ← s1_world.json::nodes.<sub>.regen_days（tree/rock/grass 1、iron_node 2；缺 → 同值回退 + _miss）
func s1_node_regen_days(sub: String) -> int:
        # 调校面板覆写（再生天数，不改表）
        var _tun := TuningOverrides.num("s1_world.nodes.%s.regen_days" % sub)
        if not is_nan(_tun):
                return int(round(_tun))
        var nd := s1_node_cfg(sub)
        if nd.has("regen_days"):
                return int(round(float(nd["regen_days"])))
        var fb: int = int(FALLBACK_S1_REGEN_DAYS.get(_s1_node_alias(sub), 1))
        _miss("s1_world.json::nodes.%s.regen_days（回退 %d）" % [sub, fb])
        return fb

## S1 是否启用再生 ← s1_world.json::nodes.<sub>.regen_enabled_in_S1（缺 → true + _miss）
func s1_node_regen_enabled(sub: String) -> bool:
        var nd := s1_node_cfg(sub)
        if nd.has("regen_enabled_in_S1"):
                return bool(nd["regen_enabled_in_S1"])
        _miss("s1_world.json::nodes.%s.regen_enabled_in_S1（回退 true）" % sub)
        return FALLBACK_S1_REGEN_ENABLED

## 采尽所需次数（复活满次数用）← s1_world.json::nodes.<sub>.actions_to_deplete（缺 → 同值回退 + _miss）
func s1_node_actions_to_deplete(sub: String) -> int:
        var nd := s1_node_cfg(sub)
        if nd.has("actions_to_deplete"):
                return int(nd["actions_to_deplete"])
        var fb: int = int(FALLBACK_S1_ACTIONS.get(_s1_node_alias(sub), 3))
        _miss("s1_world.json::nodes.%s.actions_to_deplete（回退 %d）" % [sub, fb])
        return fb

## 单次动作产出 ← s1_world.json::nodes.<sub>.yield_per_action（s0_resource_nodes 未列的 S1 新节点如 iron_node 用；缺 → {}）
func s1_node_yield(sub: String) -> Dictionary:
        var nd := s1_node_cfg(sub)
        var y: Variant = nd.get("yield_per_action", null)
        if typeof(y) == TYPE_DICTIONARY and not (y as Dictionary).is_empty():
                var out := {}
                for k in (y as Dictionary).keys():
                        out[String(k)] = int((y as Dictionary)[k])
                return out
        return {}

## 刷怪上限覆盖六键 ← s1_world.json::threat_spawn_s1（缺 → FALLBACK_S1_THREAT_SPAWN 同值 + _miss）
func s1_threat_spawn_overrides() -> Dictionary:
        var out := {}
        var rs: Variant = s1_world_cfg.get("threat_spawn_s1", null)
        var src: Dictionary = rs as Dictionary if typeof(rs) == TYPE_DICTIONARY else {}
        if src.is_empty():
                _miss("s1_world.json::threat_spawn_s1（回退 8/4/4/120/15/12）")
        for k in FALLBACK_S1_THREAT_SPAWN.keys():
                if src.has(k):
                        out[k] = src[k]
                else:
                        out[k] = FALLBACK_S1_THREAT_SPAWN[k]
                        if not src.is_empty():
                                _miss("s1_world.json::threat_spawn_s1.%s（回退 %s）" % [k, str(FALLBACK_S1_THREAT_SPAWN[k])])
        return out

## 夜袭调度表 ← s1_raid.json::raid.schedule_by_night.<night>（"1" 教学夜 count 0；超表（>5 夜）沿用最后一档）
func s1_raid_schedule(night: int) -> Dictionary:
        var raid: Variant = s1_raid_cfg.get("raid", null)
        if typeof(raid) != TYPE_DICTIONARY:
                return {}
        var sched: Variant = (raid as Dictionary).get("schedule_by_night", null)
        if typeof(sched) != TYPE_DICTIONARY:
                return {}
        var sc: Dictionary = sched as Dictionary
        if sc.has(str(night)) and typeof(sc[str(night)]) == TYPE_DICTIONARY:
                return sc[str(night)] as Dictionary
        var mx := 0
        for k in sc.keys():
                mx = maxi(mx, int(String(k)))
        if mx > 0 and sc.has(str(mx)) and typeof(sc[str(mx)]) == TYPE_DICTIONARY:
                return sc[str(mx)] as Dictionary
        return {}

## 第 N 夜（= day_index）夜袭 count ← s1_raid.json::raid.schedule_by_night（缺表 → 第 1 夜 0 / 其余 ≥1 保守有夜袭 + _miss）
func s1_raid_count_for_night(night: int) -> int:
        var raid: Variant = s1_raid_cfg.get("raid", null)
        if typeof(raid) != TYPE_DICTIONARY or not (raid as Dictionary).has("schedule_by_night"):
                _miss("s1_raid.json::raid.schedule_by_night（回退：第 1 夜 0 / 其余夜按有夜袭）")
                return 0 if night <= 1 else 1
        var e := s1_raid_schedule(night)
        if e.is_empty():
                return 0 if night <= 1 else 1
        return int(e.get("count", 0))

## 夜袭夜常规补充是否暂停 ← s1_raid.json::raid.normal_spawn_paused_during_raid（缺 → true + _miss）
func s1_raid_normal_paused() -> bool:
        var raid: Variant = s1_raid_cfg.get("raid", null)
        if typeof(raid) == TYPE_DICTIONARY and (raid as Dictionary).has("normal_spawn_paused_during_raid"):
                return bool((raid as Dictionary)["normal_spawn_paused_during_raid"])
        _miss("s1_raid.json::raid.normal_spawn_paused_during_raid（回退 true）")
        return true

## 再生抖动窗口 W ← s1_visual.json::day.dawn_fade_s（8 s；黎明渐变窗中心 ± jitter_ratio × W）
func s1_regen_window_s() -> float:
        return maxf(0.0, visual_num(["day", "dawn_fade_s"], 8.0))

## 工程自持运行参数表 s1_world_runtime.json 读取
func rt_sec(sec: String) -> Dictionary:
        var v: Variant = runtime_cfg.get(sec, null)
        return v as Dictionary if typeof(v) == TYPE_DICTIONARY else {}

func rt_num(sec: String, key: String, fb: float) -> float:
        # 调校面板覆写（刷怪/微行为 tick 等运行参数，不改表）
        var _tun := TuningOverrides.num("s1_world_runtime.%s.%s" % [sec, key])
        if not is_nan(_tun):
                return _tun
        var d := rt_sec(sec)
        if d.has(key) and (typeof(d[key]) == TYPE_FLOAT or typeof(d[key]) == TYPE_INT):
                return float(d[key])
        _miss("s1_world_runtime.json::%s.%s（回退 %s）" % [sec, key, str(fb)])
        return fb

func rt_int(sec: String, key: String, fb: int) -> int:
        return int(round(rt_num(sec, key, float(fb))))

## 嵌套权重读取：rt_map_num("partner_micro", "base_weights", "pace", 0.4)
## = s1_world_runtime.json::partner_micro.base_weights.pace（缺 → fb，不记 _miss：权重缺省按 1.0 倍）
func rt_map_num(sec: String, map_name: String, key: String, fb: float) -> float:
        var d := rt_sec(sec)
        var m: Variant = d.get(map_name, null)
        if typeof(m) == TYPE_DICTIONARY and (m as Dictionary).has(key):
                var v: Variant = (m as Dictionary)[key]
                if typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT:
                        return float(v)
        return fb

## 二级嵌套权重：rt_map2_num("partner_micro", "phase_mul", "night", "pace", 1.0)
## = s1_world_runtime.json::partner_micro.phase_mul.night.pace
func rt_map2_num(sec: String, map_name: String, outer: String, inner: String, fb: float) -> float:
        var d := rt_sec(sec)
        var m: Variant = d.get(map_name, null)
        if typeof(m) == TYPE_DICTIONARY:
                var mm: Variant = (m as Dictionary).get(outer, null)
                if typeof(mm) == TYPE_DICTIONARY and (mm as Dictionary).has(inner):
                        var v: Variant = (mm as Dictionary)[inner]
                        if typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT:
                                return float(v)
        return fb

# ================================================================== S1-A 表现层参数（s1_visual.json，工程自持）

func visual_section(sec: String) -> Dictionary:
        var v: Variant = visual_cfg.get(sec, null)
        return v as Dictionary if typeof(v) == TYPE_DICTIONARY else {}

## 通用路径读取：visual_path(["outline", "colors", "player"], "#FFE9C4")；缺表/缺键回退 fb（表现层参数可缺省跑）
func visual_path(path: Array, fb: Variant = null) -> Variant:
        var cur: Variant = visual_cfg
        for k in path:
                if typeof(cur) != TYPE_DICTIONARY or not (cur as Dictionary).has(k):
                        return fb
                cur = (cur as Dictionary)[k]
        return cur if cur != null else fb

func visual_str(path: Array, fb: String = "") -> String:
        var v: Variant = visual_path(path, fb)
        return String(v) if v != null else fb

func visual_num(path: Array, fb: float = 0.0) -> float:
        var v: Variant = visual_path(path, fb)
        if typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT:
                return float(v)
        return fb

func visual_bool(path: Array, fb: bool = false) -> bool:
        var v: Variant = visual_path(path, fb)
        return bool(v) if typeof(v) == TYPE_BOOL else fb

func visual_color_hex(path: Array, fb_hex: String = "#FFFFFF") -> Color:
        var s := visual_str(path, fb_hex)
        return Color.html(s) if Color.html_is_valid(s) else Color.html(fb_hex)

## S2-B0（A-092-PLAY v1.1 真源）：s2_weather.json 只读访问器（镜像 visual_* 口径；缺键回退 fb + _miss 由读取处记）
func weather_path(path: Array, fb: Variant = null) -> Variant:
        var cur: Variant = s2_weather_cfg
        for k in path:
                if typeof(cur) != TYPE_DICTIONARY or not (cur as Dictionary).has(k):
                        return fb
                cur = (cur as Dictionary)[k]
        return cur if cur != null else fb

func weather_num(path: Array, fb: float = 0.0) -> float:
        var v: Variant = weather_path(path, fb)
        if typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT:
                return float(v)
        return fb

func weather_str(path: Array, fb: String = "") -> String:
        var v: Variant = weather_path(path, fb)
        return String(v) if v != null else fb

func weather_bool(path: Array, fb: bool = false) -> bool:
        var v: Variant = weather_path(path, fb)
        return bool(v) if typeof(v) == TYPE_BOOL else fb

## ================================================================== T-089 搭子预设表（persona.json / companion_skins.json，工程自持只读）
## persona 卡（6）：言行/情绪基调（id 命名空间 persona_*）；skin（7）：纯外观槽（id 命名空间职业词，无 provider 名）；
## 两表独立不硬绑定（companion_skins.json::persona_relation 口径）。缺表/缺键 → 工程侧回退 + _miss，不改真源表。

## persona.json::default_card 缺失时的工程侧回退（= 表当前值 persona_generic）
const FALLBACK_PERSONA_DEFAULT := "persona_generic"
## skin 默认档：companion_skins.json 无 default 字段 → host T-089 拍板 survivalist（工程侧常量，非表值）
const FALLBACK_SKIN_DEFAULT := "survivalist"

func persona_cards() -> Array:
        var v: Variant = persona_cfg.get("cards", null)
        return v as Array if typeof(v) == TYPE_ARRAY else []

func persona_card(id: String) -> Dictionary:
        for c in persona_cards():
                if typeof(c) == TYPE_DICTIONARY and String((c as Dictionary).get("id", "")) == id:
                        return c as Dictionary
        return {}

func persona_default_id() -> String:
        var s := String(persona_cfg.get("default_card", ""))
        if s != "":
                return s
        _miss("persona.json::default_card（回退 %s）" % FALLBACK_PERSONA_DEFAULT)
        return FALLBACK_PERSONA_DEFAULT

func skin_map() -> Dictionary:
        var v: Variant = skins_cfg.get("skins", null)
        return v as Dictionary if typeof(v) == TYPE_DICTIONARY else {}

func skin_ids() -> Array:
        return skin_map().keys()

func skin(id: String) -> Dictionary:
        var v: Variant = skin_map().get(id, null)
        return v as Dictionary if typeof(v) == TYPE_DICTIONARY else {}

func skin_default_id() -> String:
        return FALLBACK_SKIN_DEFAULT

## ================================================================== P2 角色八向接入表（s2_actor_dir8.json，工程自持只读）
## actor_id = "player" 或 "skin:<skin_id>"；profile 内含 dirs8{row_order/cell/anchor/anims/fps...}；缺表/禁用 → {}（走旧表现回退）。
func actor_dir8_enabled() -> bool:
        return bool(actor_dir8_cfg.get("enabled", false))

func actor_dir8_defaults() -> Dictionary:
        return {
                "fps": float(actor_dir8_cfg.get("fps", 12.0)),
                "target_h_px": float(actor_dir8_cfg.get("target_h_px", 0.0)),
                "cell": actor_dir8_cfg.get("cell", [48, 48]),
                "anchor": actor_dir8_cfg.get("anchor", [24, 48]),
                "row_order": actor_dir8_cfg.get("row_order", ["s", "sw", "w", "nw", "n", "ne", "e", "se"]),
                "mirror_fallback": actor_dir8_cfg.get("mirror_fallback", {}),
        }

func actor_dir8_actor_ids() -> Array:
        var v: Variant = actor_dir8_cfg.get("actors", null)
        return (v as Dictionary).keys() if typeof(v) == TYPE_DICTIONARY else []

func actor_dir8_profile(actor_id: String) -> Dictionary:
        if not actor_dir8_enabled():
                return {}
        var actors_v: Variant = actor_dir8_cfg.get("actors", null)
        if typeof(actors_v) != TYPE_DICTIONARY:
                _miss("s2_actor_dir8.json::actors")
                return {}
        var pv: Variant = (actors_v as Dictionary).get(actor_id, null)
        if typeof(pv) != TYPE_DICTIONARY:
                _miss("s2_actor_dir8.json::actors.%s" % actor_id)
                return {}
        var out: Dictionary = (pv as Dictionary).duplicate(true)
        out["id"] = actor_id
        var d8v: Variant = out.get("dirs8", null)
        var d8: Dictionary = (d8v as Dictionary).duplicate(true) if typeof(d8v) == TYPE_DICTIONARY else {}
        var defs := actor_dir8_defaults()
        for k in defs.keys():
                if not d8.has(k):
                        d8[k] = defs[k]
        out["dirs8"] = d8
        for k in ["fps", "target_h_px", "cell", "anchor", "row_order", "mirror_fallback"]:
                if not out.has(k) and d8.has(k):
                        out[k] = d8[k]
        for k in ["tint", "status", "final", "skin_id", "kind"]:
                if not out.has(k):
                        out[k] = actor_dir8_cfg.get(k, null)
        return out

func actor_dir8_for_skin(skin_id: String) -> Dictionary:
        return actor_dir8_profile("skin:" + skin_id)

func actor_dir8_status() -> String:
        return String(actor_dir8_cfg.get("art_status", ""))

func map_snapshot() -> Dictionary:
        var prof := _map_prof()
        return {"profile": map_profile_name(), "active": map_active(), "world_rect": str(map_rect()), "px_per_m": map_px_per_m(),
                "anchors": {"camp": map_home(), "player_spawn": map_spawn_player(), "partner_spawn": map_spawn_partner()},
                "walk": map_walkmask_path(), "shallow_speed_mul": map_shallow_speed_mul(), "spawn_status": String(map_spawn_cfg().get("status", "")),
                "threat_spawn_status": String(map_threat_spawn_cfg().get("status", "")), "layout": String(prof.get("layout", "")),
                "camera_zoom": map_camera_zoom()}

# ================================================================== 快照（证据导出用）

func snapshot() -> Dictionary:
        return {
                "config_dir": config_dir, "load_errors": load_errors.duplicate(), "missing_keys": missing_keys.duplicate(),
                "partner_mirror": partner_mirror, "enforce_stamina_costs": enforce_stamina_costs,
                "feed_hunger_gain": feed_hunger_gain(), "partner_attack_damage": partner_attack_damage(),
                "eat_effect_berry": eat_effect_hunger("berry"), "status_init": status_init(),
                "stamina_regen_rate": stamina_regen_rate(), "stamina_regen_delay": stamina_regen_delay(),
                "eat_seconds_berry": eat_seconds("berry"), "can_chain_eat_berry": can_chain_eat("berry"),
                "status_cfg": status_cfg.duplicate(true), "partner_cfg": partner_cfg.duplicate(true),
                "threat_cfg": threat_cfg.duplicate(true), "items_cfg": items_cfg.duplicate(true),
                "movement": {"player": movement_px_s("player"), "partner": movement_px_s("partner"), "threat": movement_px_s("threat")},
                "exec_consts": {"FEED_MS": feed_ms(), "HOLD_WAIT_MS": hold_wait_ms(), "HOME_STOP_PX": home_stop_px(),
                        "KEEP_M": {"feed": keep_m("player"), "work": keep_m("node"), "attack": keep_m("threat")}, "feed_food_id": feed_food_id()},
                "pickup_radius_m": pickup_radius_m(), "placement_half_px": placement_half_px(), "bag_slots": bag_slots(),
                "exec_rules_cfg": exec_rules_cfg.duplicate(true),
                "follow_band": {"free_radius_m": partner_follow_free_radius_m(), "return_to_m": partner_follow_return_to_m(), "tight_keep_m": partner_follow_tight_keep_m()},
                "whistle": {"merge_window_ms": partner_whistle_merge_window_ms(), "decision_window_ms": partner_whistle_decision_window_ms(), "reject_far_m": partner_whistle_reject_far_m()},
                "map": map_snapshot(),
        }
# ================================================================== S1-D 建筑 / 夜袭 / 守夜 / 表情 / 事件总线（s1_buildings / s1_raid / s1_mood / s1_buildings_runtime）

## 缺表/缺键 → 工程侧缺省回退（= 当前 GLM 表值；只缺键时用 + _miss，不改 GLM 表）
const FALLBACK_S1B_GRID := {"cell_px": 32.0, "snap_radius_px": 24.0, "place_max_dist_from_camp_m": 12.0, "dismantle_return_ratio": 0.7}
const FALLBACK_S1B_OCC := {"alpha_when_occluded": 0.35, "keep_foot_ring": true, "types": ["wall", "canopy", "roof", "cliff"]}
const FALLBACK_S1B_HP := {"wall_wood": 300.0, "door_wood": 250.0, "stone_wall": 600.0, "cheval_de_frise": 150.0, "campfire": 100.0, "workbench": 300.0, "chest": 200.0, "bed": 200.0, "purifier": 400.0}
const FALLBACK_S1B_GRID_SIZE := {"wall_wood": [1, 1], "door_wood": [1, 1], "stone_wall": [1, 1], "cheval_de_frise": [1, 1], "campfire": [1, 1], "workbench": [2, 2], "chest": [1, 1], "bed": [1, 2], "purifier": [2, 2]}
const FALLBACK_S1B_REPAIR_PRIORITY := ["cheval_de_frise", "wall_wood", "stone_wall", "campfire", "workbench", "chest", "bed", "door_wood"]
const FALLBACK_S1B_GUIDE := ["workbench", "campfire", "chest", "wall_wood", "cheval_de_frise", "stone_wall", "bed"]
const FALLBACK_S1B_GUIDE_LONG := "purifier"
const FALLBACK_S1_RAID_WARN_S := 90.0
const FALLBACK_S1_RAID_SPAWN_DIST_M := 18.0
const FALLBACK_S1_RAID_BLOCK_S := 1.5
const FALLBACK_S1_RAID_THORNS := 6.0
const FALLBACK_S1_RAID_BLDG_PRIO := ["cheval_de_frise", "wall_wood", "stone_wall", "door_wood", "bed", "chest", "workbench", "campfire", "purifier"]
const FALLBACK_S1_RAID_THREAT := {"label": "腐犬", "hp": 60.0, "damage_player": 8.0, "damage_building": 8.0, "attack_cooldown_s": 1.2, "move_speed_mps": 1.9}
const FALLBACK_S1_RAID_ELITE := {"label": "精英腐犬", "hp": 120.0, "damage_player": 12.0, "damage_building": 12.0, "attack_cooldown_s": 1.3, "move_speed_mps": 1.7, "drop": {"beast_armor": 1, "pure_crystal": 1}}
const FALLBACK_S1_WATCH := {"stop_below_points": 25.0, "leave_reason": "体力不够", "engage_radius_m": 6.0, "partner_attack_damage": 30.0, "chase_limit_from_post_m": 4.0, "scan_turn_s": 5.0}
const FALLBACK_S1_MOOD := {"calm": {"art": "mood_neutral", "sfx": "hum"}, "alert": {"art": "mood_scared", "sfx": "alert_tone"}, "happy": {"art": "mood_happy", "sfx": "cheer"}, "sad": {"art": "mood_sad", "sfx": "low_tone"}, "tired": {"art": "mood_sleepy", "sfx": "yawn"}, "hurt": {"art": "mood_angry", "sfx": "pain"}}

## —— 工程自持 s1_buildings_runtime.json 通用读取（缺 → fb + _miss）——
func s1b_sec(sec: String) -> Dictionary:
        var v: Variant = s1b_runtime_cfg.get(sec, null)
        return v as Dictionary if typeof(v) == TYPE_DICTIONARY else {}

func s1b_num(sec: String, key: String, fb: float) -> float:
        var d := s1b_sec(sec)
        if d.has(key) and (typeof(d[key]) == TYPE_FLOAT or typeof(d[key]) == TYPE_INT):
                return float(d[key])
        _miss("s1_buildings_runtime.json::%s.%s（回退 %s）" % [sec, key, str(fb)])
        return fb

func s1b_str(sec: String, key: String, fb: String) -> String:
        var d := s1b_sec(sec)
        if d.has(key) and typeof(d[key]) == TYPE_STRING:
                return String(d[key])
        _miss("s1_buildings_runtime.json::%s.%s（回退 %s）" % [sec, key, fb])
        return fb

## S1 物品定义（s1_buildings_runtime.json::s1_items + s1_world.json::new_items_in_S1 + s0_items.json::items）
func s1_item_def(key: String) -> Dictionary:
        for src in [s1b_sec("s1_items"), _s1_new_items(), items_cfg.get("items", {})]:
                if typeof(src) == TYPE_DICTIONARY and (src as Dictionary).has(key) and typeof((src as Dictionary)[key]) == TYPE_DICTIONARY:
                        return (src as Dictionary)[key] as Dictionary
        return {}

func _s1_new_items() -> Dictionary:
        var v: Variant = s1_world_cfg.get("new_items_in_S1", null)
        return v as Dictionary if typeof(v) == TYPE_DICTIONARY else {}

## S1 物品显示名（无 → 空串；调用方回退 ResourceNames.display）
func s1_item_name(key: String) -> String:
        var d := s1_item_def(key)
        return String(d.get("name", "")) if not d.is_empty() else ""

## S1 配方全表（s1_buildings_runtime.json::recipes，LAW-1211 §4 迁入；缺 → [] + _miss）
func s1_recipes() -> Array:
        var sec := s1b_sec("recipes")
        if s1b_runtime_cfg.has("recipes") and typeof(s1b_runtime_cfg["recipes"]) == TYPE_ARRAY:
                return s1b_runtime_cfg["recipes"] as Array
        _miss("s1_buildings_runtime.json::recipes（S1 配方全表；回退空表）")
        return []

func s1_recipe(rid: String) -> Dictionary:
        for r in s1_recipes():
                if typeof(r) == TYPE_DICTIONARY and String((r as Dictionary).get("id", "")) == rid:
                        return r as Dictionary
        return {}

# ---------------------------------------------------------------- S1-01 / S1-02 网格 · 建筑 · 遮挡 · 修补 · 引导

func _s1b_grid() -> Dictionary:
        var v: Variant = s1_buildings_cfg.get("grid", null)
        return v as Dictionary if typeof(v) == TYPE_DICTIONARY else {}

func s1_grid_cell_px() -> float:
        var g := _s1b_grid()
        if g.has("cell_px"):
                return float(g["cell_px"])
        _miss("s1_buildings.json::grid.cell_px（回退 32）")
        return float(FALLBACK_S1B_GRID["cell_px"])

func s1_grid_snap_px() -> float:
        var g := _s1b_grid()
        if g.has("snap_radius_px"):
                return float(g["snap_radius_px"])
        _miss("s1_buildings.json::grid.snap_radius_px（回退 24）")
        return float(FALLBACK_S1B_GRID["snap_radius_px"])

func s1_place_max_dist_m() -> float:
        var g := _s1b_grid()
        if g.has("place_max_dist_from_camp_m"):
                return float(g["place_max_dist_from_camp_m"])
        _miss("s1_buildings.json::grid.place_max_dist_from_camp_m（回退 12）")
        return float(FALLBACK_S1B_GRID["place_max_dist_from_camp_m"])

func s1_dismantle_ratio() -> float:
        var g := _s1b_grid()
        if g.has("dismantle_return_ratio"):
                return float(g["dismantle_return_ratio"])
        _miss("s1_buildings.json::grid.dismantle_return_ratio（回退 0.7）")
        return float(FALLBACK_S1B_GRID["dismantle_return_ratio"])

func s1_occlusion_cfg() -> Dictionary:
        var v: Variant = s1_buildings_cfg.get("occlusion", null)
        var out := {"alpha_when_occluded": float(FALLBACK_S1B_OCC["alpha_when_occluded"]), "keep_foot_ring": bool(FALLBACK_S1B_OCC["keep_foot_ring"]), "types": (FALLBACK_S1B_OCC["types"] as Array).duplicate()}
        if typeof(v) == TYPE_DICTIONARY:
                var o: Dictionary = v as Dictionary
                if o.has("alpha_when_occluded"):
                        out["alpha_when_occluded"] = float(o["alpha_when_occluded"])
                if o.has("keep_foot_ring"):
                        out["keep_foot_ring"] = bool(o["keep_foot_ring"])
                if o.has("types") and typeof(o["types"]) == TYPE_ARRAY:
                        out["types"] = (o["types"] as Array).duplicate()
        else:
                _miss("s1_buildings.json::occlusion（回退 alpha 0.35 / wall·canopy·roof·cliff）")
        return out

## 建筑定义（s1_buildings.json::buildings.<id>；缺 → {} ）
func s1_building_cfg(id: String) -> Dictionary:
        var b: Variant = s1_buildings_cfg.get("buildings", null)
        if typeof(b) == TYPE_DICTIONARY and (b as Dictionary).has(id) and typeof((b as Dictionary)[id]) == TYPE_DICTIONARY:
                return (b as Dictionary)[id] as Dictionary
        return {}

func s1_building_ids() -> Array:
        var b: Variant = s1_buildings_cfg.get("buildings", null)
        if typeof(b) == TYPE_DICTIONARY:
                return (b as Dictionary).keys()
        return []

func s1_building_name(id: String) -> String:
        var c := s1_building_cfg(id)
        if c.has("name"):
                return String(c["name"])
        return s1_item_name(id)

func s1_building_hp(id: String) -> float:
        var c := s1_building_cfg(id)
        if c.has("hp"):
                return float(c["hp"])
        _miss("s1_buildings.json::buildings.%s.hp（回退 %s）" % [id, str(FALLBACK_S1B_HP.get(id, 100.0))])
        return float(FALLBACK_S1B_HP.get(id, 100.0))

## 占地格 [w,h] → Vector2i（s1_buildings.json::buildings.<id>.grid；缺 → 同值回退 + _miss）
func s1_building_grid(id: String) -> Vector2i:
        var c := s1_building_cfg(id)
        var g: Variant = c.get("grid", null)
        if typeof(g) == TYPE_ARRAY and (g as Array).size() >= 2:
                return Vector2i(int(g[0]), int(g[1]))
        _miss("s1_buildings.json::buildings.%s.grid（回退 %s）" % [id, str(FALLBACK_S1B_GRID_SIZE.get(id, [1, 1]))])
        var fb: Array = FALLBACK_S1B_GRID_SIZE.get(id, [1, 1])
        return Vector2i(int(fb[0]), int(fb[1]))

func s1_building_val(id: String, key: String, fb: float) -> float:
        var c := s1_building_cfg(id)
        if c.has(key) and (typeof(c[key]) == TYPE_FLOAT or typeof(c[key]) == TYPE_INT):
                return float(c[key])
        return fb

func s1_building_str(id: String, key: String, fb: String) -> String:
        var c := s1_building_cfg(id)
        if c.has(key) and typeof(c[key]) == TYPE_STRING:
                return String(c[key])
        return fb

func s1_building_destroyed_effect(id: String) -> String:
        return s1_building_str(id, "destroyed_effect", "")

func s1_repair_sec() -> Dictionary:
        var v: Variant = s1_buildings_cfg.get("repair", null)
        return v as Dictionary if typeof(v) == TYPE_DICTIONARY else {}

func s1_repair_seconds() -> float:
        var r := s1_repair_sec()
        if r.has("seconds_per_building"):
                return float(r["seconds_per_building"])
        _miss("s1_buildings.json::repair.seconds_per_building（回退 8）")
        return 8.0

func s1_repair_ratio() -> float:
        var r := s1_repair_sec()
        if r.has("material_ratio"):
                return float(r["material_ratio"])
        _miss("s1_buildings.json::repair.material_ratio（回退 0.5）")
        return 0.5

func s1_repair_round() -> String:
        var r := s1_repair_sec()
        if r.has("material_round"):
                return String(r["material_round"])
        return "ceil"

func s1_repair_priority() -> Array:
        var r := s1_repair_sec()
        if r.has("priority") and typeof(r["priority"]) == TYPE_ARRAY:
                return (r["priority"] as Array).duplicate()
        _miss("s1_buildings.json::repair.priority（回退 拒马→围挡→石墙→营火→工作台→储物箱→行军床→门）")
        return FALLBACK_S1B_REPAIR_PRIORITY.duplicate()

func s1_repair_partner_can() -> bool:
        var r := s1_repair_sec()
        if r.has("partner_can_repair"):
                return bool(r["partner_can_repair"])
        return true

func s1_repair_macro() -> String:
        var r := s1_repair_sec()
        if r.has("repair_macro"):
                return String(r["repair_macro"])
        return "M_REPAIR"

func s1_build_guide_order() -> Array:
        if s1_buildings_cfg.has("build_guide_order") and typeof(s1_buildings_cfg["build_guide_order"]) == TYPE_ARRAY:
                return (s1_buildings_cfg["build_guide_order"] as Array).duplicate()
        _miss("s1_buildings.json::build_guide_order（回退 工作台→营火→储物箱→围挡→拒马→石墙→行军床）")
        return FALLBACK_S1B_GUIDE.duplicate()

func s1_build_guide_long_term() -> String:
        var v: Variant = s1_buildings_cfg.get("build_guide_long_term", null)
        if typeof(v) == TYPE_DICTIONARY and (v as Dictionary).has("id"):
                return String((v as Dictionary)["id"])
        if typeof(v) == TYPE_STRING:
                return String(v)
        return FALLBACK_S1B_GUIDE_LONG

# ---------------------------------------------------------------- S1-04 / S1-05 夜袭 · 守夜（s1_raid.json::raid / threats / watch_duty / events_v1）

func _s1_raid_sec() -> Dictionary:
        var v: Variant = s1_raid_cfg.get("raid", null)
        return v as Dictionary if typeof(v) == TYPE_DICTIONARY else {}

func raid_val(key: String, fb: Variant) -> Variant:
        # 调校面板覆写（夜袭节奏，不改表）
        var _tun := TuningOverrides.num("s1_raid.raid.%s" % key)
        if not is_nan(_tun):
                return _tun
        var r := _s1_raid_sec()
        if r.has(key):
                return r[key]
        _miss("s1_raid.json::raid.%s（回退 %s）" % [key, str(fb)])
        return fb

func raid_warn_s() -> float:
        return float(raid_val("pre_warn_s", FALLBACK_S1_RAID_WARN_S))

## 夜袭预警方向扇形弧宽（度）← s1_raid.json::raid.warn_arc_deg（缺 → 56 + _miss）
func raid_warn_arc_deg() -> float:
        return float(raid_val("warn_arc_deg", 56.0))

func raid_spawn_dist_m() -> float:
        return float(raid_val("spawn_dist_from_camp_m", FALLBACK_S1_RAID_SPAWN_DIST_M))

func raid_block_seconds() -> float:
        return float(raid_val("block_seconds_then_attack_building", FALLBACK_S1_RAID_BLOCK_S))

func raid_thorns() -> float:
        return float(raid_val("thorns_cheval_de_frise", FALLBACK_S1_RAID_THORNS))

func raid_building_priority() -> Array:
        var v: Variant = raid_val("building_target_priority", FALLBACK_S1_RAID_BLDG_PRIO)
        if typeof(v) == TYPE_ARRAY:
                return (v as Array).duplicate()
        return FALLBACK_S1_RAID_BLDG_PRIO.duplicate()

func raid_target_priority() -> String:
        return String(raid_val("target_priority", "玩家 > 建筑"))

func raid_normal_paused_during() -> bool:
        return bool(raid_val("normal_spawn_paused_during_raid", true))

func raid_retarget_on_destroy() -> bool:
        return bool(raid_val("retarget_on_destroy", true))

func raid_avoid_purifier() -> bool:
        return bool(raid_val("spawn_avoid_purifier_radius", true))

## 夜袭入口点（s1_raid.json::raid.entry_points → [{name, pos}]；缺 → []）
## RC2（2026-12-24）：MAP2 档 = 核心原 2 口（s1_raid）+ manifest 新 3 口（entry_ne_myco_top / entry_sw_marsh_left /
## entry_se_scorch_right，经 map2_entry_markers 读 manifest，缺表回退 s1_map2.json::anchors.entry_markers）→ 共 5 口；
## map_v1 / fixture 档仍只读 s1_raid（2 口），回归不变。
func raid_entry_points() -> Array:
        var ep: Variant = raid_val("entry_points", null)
        var out: Array = []
        if typeof(ep) == TYPE_DICTIONARY:
                for k in (ep as Dictionary).keys():
                        var arr: Variant = (ep as Dictionary)[k]
                        if typeof(arr) == TYPE_ARRAY and (arr as Array).size() >= 2:
                                out.append({"name": String(k), "pos": Vector2(float(arr[0]), float(arr[1]))})
        if map_is_map2():
                for m in map2_entry_markers():
                        var md: Dictionary = m as Dictionary
                        var mpos: Vector2 = md.get("pos", Vector2.ZERO)
                        var dup := false
                        for o in out:
                                if Vector2((o as Dictionary).get("pos", Vector2.ZERO)).distance_to(mpos) <= 1.0:
                                        dup = true
                                        break
                        if not dup:
                                out.append({"name": String(md.get("id", "")), "pos": mpos})
        return out

## RC2：MAP2 档精英 marker（manifest elite_markers_world_px 首条；缺 → Vector2(-1,-1)）
func map2_elite_point() -> Vector2:
        for em in map2_elite_markers():
                var p: Vector2 = (em as Dictionary).get("pos", Vector2(-1, -1))
                if p.x >= 0.0 and p.y >= 0.0:
                        return p
        return Vector2(-1, -1)

## 夜袭怪定义（s1_raid.json::threats.<kind>；kind=threat|elite；缺 → 回退同值 + _miss）
func raid_threat(kind: String) -> Dictionary:
        var th: Variant = s1_raid_cfg.get("threats", null)
        var fb: Dictionary = FALLBACK_S1_RAID_ELITE if kind == "elite" else FALLBACK_S1_RAID_THREAT
        if typeof(th) == TYPE_DICTIONARY and (th as Dictionary).has(kind) and typeof((th as Dictionary)[kind]) == TYPE_DICTIONARY:
                var d: Dictionary = ((th as Dictionary)[kind] as Dictionary).duplicate(true)
                for k in fb.keys():
                        if not d.has(k):
                                d[k] = fb[k]
                return d
        _miss("s1_raid.json::threats.%s（回退 %s）" % [kind, str(fb)])
        return fb.duplicate(true)

## 守夜参数（s1_raid.json::watch_duty.<key>；缺 → 回退同值 + _miss）
func watch_val(key: String, fb: Variant) -> Variant:
        var w: Variant = s1_raid_cfg.get("watch_duty", null)
        if typeof(w) == TYPE_DICTIONARY and (w as Dictionary).has(key):
                return (w as Dictionary)[key]
        _miss("s1_raid.json::watch_duty.%s（回退 %s）" % [key, str(fb)])
        return fb

func watch_num(key: String, fb: float) -> float:
        var v: Variant = watch_val(key, fb)
        if typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT:
                return float(v)
        return fb

func watch_sectors() -> Array:
        var v: Variant = watch_val("wheel_sectors", ["跟随", "待命", "回营", "守夜", "停止"])
        if typeof(v) == TYPE_ARRAY:
                return (v as Array).duplicate()
        return ["跟随", "待命", "回营", "守夜", "停止"]

## 事件总线 v1（s1_raid.json::events_v1.<evt>；缺 → {}）
func events_v1() -> Dictionary:
        var v: Variant = s1_raid_cfg.get("events_v1", null)
        return v as Dictionary if typeof(v) == TYPE_DICTIONARY else {}

func events_v1_priority(evt: String) -> int:
        var e: Variant = events_v1().get(evt, null)
        if typeof(e) == TYPE_DICTIONARY and (e as Dictionary).has("priority"):
                return int((e as Dictionary)["priority"])
        _miss("s1_raid.json::events_v1.%s.priority（回退 99）" % evt)
        return 99

func events_v1_cooldown(evt: String, fb: float) -> float:
        var e: Variant = events_v1().get(evt, null)
        if typeof(e) == TYPE_DICTIONARY and (e as Dictionary).has("cooldown_s"):
                return float((e as Dictionary)["cooldown_s"])
        return fb

# ---------------------------------------------------------------- S1-08 表情（s1_mood.json v2）

func mood_cfg(mood: String) -> Dictionary:
        var m: Variant = s1_mood_cfg.get("moods", null)
        if typeof(m) == TYPE_DICTIONARY and (m as Dictionary).has(mood) and typeof((m as Dictionary)[mood]) == TYPE_DICTIONARY:
                return (m as Dictionary)[mood] as Dictionary
        _miss("s1_mood.json::moods.%s（回退 %s）" % [mood, str(FALLBACK_S1_MOOD.get(mood, {}))])
        return (FALLBACK_S1_MOOD.get(mood, {}) as Dictionary).duplicate()

func mood_art(mood: String) -> String:
        return String(mood_cfg(mood).get("art", "mood_neutral"))

func mood_sfx(mood: String) -> String:
        return String(mood_cfg(mood).get("sfx", ""))

func mood_min_display_s() -> float:
        var cr: Variant = s1_mood_cfg.get("cooldown_rules", null)
        if typeof(cr) == TYPE_DICTIONARY and (cr as Dictionary).has("min_display_s"):
                return float((cr as Dictionary)["min_display_s"])
        _miss("s1_mood.json::cooldown_rules.min_display_s（回退 2）")
        return 2.0

func mood_priority(mood: String) -> int:
        var p: Variant = s1b_sec("mood").get("priority", null)
        if typeof(p) == TYPE_DICTIONARY and (p as Dictionary).has(mood):
                return int((p as Dictionary)[mood])
        return 0

## 夜袭当夜编成（s1_raid.json::raid.schedule_by_night[str(day)].composition；超表沿用末档；缺 → [] + _miss）
func s1_raid_composition_for_night(day: int) -> Array:
        var r: Variant = s1_raid_cfg.get("raid", null)
        if typeof(r) == TYPE_DICTIONARY:
                var sb: Variant = (r as Dictionary).get("schedule_by_night", null)
                if typeof(sb) == TYPE_DICTIONARY:
                        var key := str(day)
                        var maxk := 0
                        for k in (sb as Dictionary).keys():
                                maxk = maxi(maxk, int(String(k)))
                        if not (sb as Dictionary).has(key):
                                key = str(maxk)
                        var e: Variant = (sb as Dictionary).get(key, null)
                        if typeof(e) == TYPE_DICTIONARY and typeof((e as Dictionary).get("composition", null)) == TYPE_ARRAY:
                                return ((e as Dictionary)["composition"] as Array).duplicate()
        _miss("s1_raid.json::raid.schedule_by_night[%d].composition（回退空）" % day)
        return []

## 建筑某键的整数/数组读取（如 container_slots / nap_seconds）——读 s1_buildings.json::buildings.<id>
func s1_building_int(id: String, key: String, fb: int) -> int:
        var c := s1_building_cfg(id)
        if c.has(key) and (typeof(c[key]) == TYPE_INT or typeof(c[key]) == TYPE_FLOAT):
                return int(c[key])
        return fb

func s1_building_float(id: String, key: String, fb: float) -> float:
        var c := s1_building_cfg(id)
        if c.has(key) and (typeof(c[key]) == TYPE_INT or typeof(c[key]) == TYPE_FLOAT):
                return float(c[key])
        return fb

func s1_building_dict(id: String, key: String) -> Dictionary:
        var c := s1_building_cfg(id)
        var v: Variant = c.get(key, null)
        return v as Dictionary if typeof(v) == TYPE_DICTIONARY else {}
