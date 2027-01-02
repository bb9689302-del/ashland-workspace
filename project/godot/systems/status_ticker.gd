class_name StatusTicker
extends Node
## S0 WP6.5 · 状态 tick 节点：玩家与搭子共用同一 tick 函数（GameTables.tick_state）与同一数值表（s0_status.json），
## 同一 ctx（昼夜/火把/营火）同帧各 tick 一次 → 同起点结果逐项相等（公平性对照 wp6_5_fairness.json）。
## 运行模式：真实运行默认 enabled=true（main.gd）；`--script` 自动化回归脚本默认关（保 wp1/wp5/wp6 既有精确断言确定性），##           wp6.5 测试 / 需要公平性验证的脚本显式置 enabled=true（或直接调用 tick_once(dt) 固定步进）。
## WP9 批 1 · F-12：按实体维护「距最近一次扣体力动作的秒数」stamina_idle_s，注入 ctx.stamina_idle_s；
##   检测方式 = 本 tick 开始前体力比上一 tick 结束时下降（apply_stamina_cost 成功扣费才会降；被「体力不够」阻挡不降 → 不重置）。

var tables: GameTables = null
var player: Entity = null
var partner: Entity = null
var event_v0: EventV0 = null
## WP9 批 2 · F-04：torch_held 来自 InputMapLayer.is_torch_held()（选中即持握），near_campfire 来自 GameWorld.near_campfire（3 m 内）
var world: GameWorld = null
var input_layer: InputMapLayer = null
var enabled: bool = true
var ctx: Dictionary = {}          # 额外上下文覆盖：{is_night, torch_held, near_campfire}
var tick_count: int = 0
var elapsed_s: float = 0.0
var last_ctx: Dictionary = {}
## 距最近一次扣体力动作的秒数（每实体一份；初始 1e9 = 已脱战）
var stamina_idle_s: Dictionary = {"player": 1.0e9, "partner": 1.0e9}
var _last_stamina_p: float = 0.0
var _last_stamina_q: float = 0.0
var _last_valid: bool = false

func configure(p_tables: GameTables, p_player: Entity, p_partner: Entity, p_event: EventV0 = null) -> void:
	tables = p_tables
	player = p_player
	partner = p_partner
	event_v0 = p_event
	tick_count = 0
	elapsed_s = 0.0
	last_ctx = {}
	stamina_idle_s = {"player": 1.0e9, "partner": 1.0e9}
	_last_valid = false
	_sync_last_stamina()

func _sync_last_stamina() -> void:
	if player == null or partner == null:
		_last_valid = false
		return
	_last_stamina_p = float(player.state.get("stamina", 0.0))
	_last_stamina_q = float(partner.state.get("stamina", 0.0))
	_last_valid = true

## 当前 tick 上下文：is_night 由 EventV0 游戏日计时推导（无 EventV0 时用 ctx 显式值）；torch_held / near_campfire 默认 false
## 批 2：torch_held = ctx 覆盖 OR InputMapLayer.is_torch_held()（快捷栏选中火把即持握）；near_campfire = ctx 覆盖 OR world.near_campfire(player.pos)（3 m 内）
func current_ctx() -> Dictionary:
	var c := {
		"is_night": bool(ctx.get("is_night", false)),
		"torch_held": bool(ctx.get("torch_held", false)),
		"near_campfire": bool(ctx.get("near_campfire", false)),
	}
	if event_v0 != null and is_instance_valid(event_v0) and not event_v0.cfg.is_empty():
		c["is_night"] = event_v0.time_of_day() >= event_v0._daylight_s()
	if input_layer != null and is_instance_valid(input_layer) and not bool(c["torch_held"]) and input_layer.is_torch_held():
		c["torch_held"] = true
	if world != null and is_instance_valid(world) and not bool(c["near_campfire"]) and player != null and world.near_campfire(player.pos):
		c["near_campfire"] = true
	return c

## 一次 tick：两人同一函数、同一 dt、同一 ctx（ctx.stamina_idle_s 为各实体自己的脱战秒数，规则同一）
func tick_once(dt: float) -> Dictionary:
	if tables == null or player == null or partner == null:
		return {}
	var c := current_ctx()
	last_ctx = c
	tick_count += 1
	elapsed_s += dt
	var p_cur := float(player.state.get("stamina", 0.0))
	var q_cur := float(partner.state.get("stamina", 0.0))
	if _last_valid:
		if p_cur < _last_stamina_p - 1e-6:
			stamina_idle_s["player"] = 0.0
		if q_cur < _last_stamina_q - 1e-6:
			stamina_idle_s["partner"] = 0.0
	var cp := c.duplicate()
	cp["stamina_idle_s"] = float(stamina_idle_s["player"])
	var cq := c.duplicate()
	cq["stamina_idle_s"] = float(stamina_idle_s["partner"])
	var rp: Dictionary = tables.tick_state(player.state, dt, cp)
	var rq: Dictionary = tables.tick_state(partner.state, dt, cq)
	stamina_idle_s["player"] = float(stamina_idle_s["player"]) + dt
	stamina_idle_s["partner"] = float(stamina_idle_s["partner"]) + dt
	_last_stamina_p = float(player.state.get("stamina", 0.0))
	_last_stamina_q = float(partner.state.get("stamina", 0.0))
	_last_valid = true
	return {"dt": dt, "ctx": c, "player": rp, "partner": rq, "stamina_idle_s": stamina_idle_s.duplicate()}

func _process(delta: float) -> void:
	if not enabled:
		return
	tick_once(delta)

func set_enabled(v: bool) -> void:
	enabled = v

func snapshot() -> Dictionary:
	return {"enabled": enabled, "tick_count": tick_count, "elapsed_s": snappedf(elapsed_s, 0.001), "last_ctx": last_ctx.duplicate(true),
		"stamina_idle_s": {"player": snappedf(float(stamina_idle_s.get("player", 0.0)), 0.001), "partner": snappedf(float(stamina_idle_s.get("partner", 0.0)), 0.001)},
		"player_state": player.state.duplicate(true) if player != null else {}, "partner_state": partner.state.duplicate(true) if partner != null else {}}