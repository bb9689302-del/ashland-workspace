class_name EventBusV1
extends RefCounted
## S1-D 事件总线 v1（LAW-1202 S1-D）：七类事件的优先级 / 同事件冷却 / 在场播报抢占仲裁。
##
## 「不叠麦」：任意时刻只有一条播报在场（current 非空且 now_ms < until_ms）；
##   同优先级或更低优先级的事件不抢占、不替换、不延长在场播报；更高优先级可抢占（preempt）。
## 优先级（小 = 高，s1_raid.json::events_v1）：
##   boss_enter_circle 1 > raid_incoming 2 > base_damaged 3 > hurt 4 = hp_low 4 > bag_full 5 > durability_low 6；
##   未知事件 priority 99（可接受，最低）。
## 冷却：cooldown_s 秒级去抖；raid_incoming / cooldown 为字符串（如「每夜 1 次」）→ 每夜 1 次标记。
## 纯逻辑 RefCounted，不播放音效 / 不接 UI；EventBusV1 仅供 S1-D 七类事件仲裁，不改动 S0 的 EventV0。

const FB_COOLDOWN_5: Array = ["hurt", "hp_low"]

var tables: GameTables = null
## 在场播报：{"evt": String, "priority": int, "t_ms": int, "until_ms": int, "text": String}；{} = 无在场
var current: Dictionary = {}
var log_arr: Array = []
## evt → 上次接受时刻 ms
var _last_ms: Dictionary = {}
## evt + "#" + day → true（每夜 1 次标记）
var _once: Dictionary = {}
var day: int = 1
var announce_ms: float = 3000.0
## 优先级缓存 evt → int
var priority_of: Dictionary = {}

## 装配：读表 + 清状态
func configure(p_tables: GameTables) -> void:
	tables = p_tables
	reset()
	if tables == null:
		return
	var ev_cfg: Dictionary = tables.events_v1()
	priority_of.clear()
	for evt in ev_cfg.keys():
		var evt_s: String = String(evt)
		priority_of[evt_s] = tables.events_v1_priority(evt_s)
	announce_ms = tables.s1b_num("bus", "announce_ms", 3000.0)

## 切换游戏日（每夜 1 次标记随日重置）
func set_day(p_day: int) -> void:
	day = p_day
	_once.clear()

## 播报文案：payload.text 非空优先；否则读 s1_buildings_runtime.json::bus.texts[evt]；缺 → evt 名
func text_of(evt: String, payload: Dictionary = {}) -> String:
	if payload.has("text"):
		var pt: Variant = payload.get("text", "")
		if typeof(pt) == TYPE_STRING and String(pt) != "":
			return String(pt)
	var texts_v: Variant = tables.s1b_sec("bus").get("texts", {})
	if typeof(texts_v) == TYPE_DICTIONARY:
		var texts: Dictionary = texts_v
		if texts.has(evt):
			var tv: Variant = texts.get(evt, "")
			if typeof(tv) == TYPE_STRING and String(tv) != "":
				return String(tv)
	return evt

## 触发事件仲裁。返回 {"accepted", "evt", "priority", "preempted", "reason", "text"}
func trigger(evt: String, now_ms: int, payload: Dictionary = {}) -> Dictionary:
	var priority: int = tables.events_v1_priority(evt) if tables != null else 99
	var preempted: String = ""
	# 在场播报过期 → 清空
	if not current.is_empty() and now_ms >= int(current.get("until_ms", 0)):
		current = {}

	# ---- 同事件冷却 ----
	var fb: float = 5.0 if FB_COOLDOWN_5.has(evt) else 0.0
	var cd_s: float = tables.events_v1_cooldown(evt, fb) if tables != null else 0.0
	var once_night: bool = evt == "raid_incoming" or _cooldown_is_string(evt)
	var once_flag: bool = true
	if tables != null:
		once_flag = bool(tables.s1b_sec("bus").get("raid_incoming_once_per_night", true))
	var once_key: String = evt + "#" + str(day)
	if once_night and once_flag:
		if _once.has(once_key):
			log_arr.append({"t_ms": now_ms, "op": "suppress", "evt": evt, "priority": priority, "cause": "cooldown", "winner": ""})
			return _reject(evt, priority, "", "cooldown", "")
	else:
		var last: int = int(_last_ms.get(evt, -1))
		if last >= 0 and cd_s > 0.0 and now_ms - last < int(cd_s * 1000.0):
			log_arr.append({"t_ms": now_ms, "op": "suppress", "evt": evt, "priority": priority, "cause": "cooldown", "winner": ""})
			return _reject(evt, priority, "", "cooldown", "")

	# ---- 与在场播报仲裁 ----
	if not current.is_empty():
		var cur_pri: int = int(current.get("priority", 99))
		var cur_evt: String = String(current.get("evt", ""))
		if priority >= cur_pri:
			# 同级或更低：不抢占、不替换、不延长
			log_arr.append({"t_ms": now_ms, "op": "suppress", "evt": evt, "priority": priority, "cause": "lower_priority", "winner": cur_evt})
			return _reject(evt, priority, "", "lower_priority", "")
		# 更高优先级 → 抢占
		preempted = cur_evt
		log_arr.append({"t_ms": now_ms, "op": "preempt", "evt": evt, "loser": preempted})

	# ---- 接受 ----
	_last_ms[evt] = now_ms
	if once_night and once_flag:
		_once[once_key] = true
	var text: String = text_of(evt, payload)
	current = {
		"evt": evt,
		"priority": priority,
		"t_ms": now_ms,
		"until_ms": now_ms + int(announce_ms),
		"text": text,
	}
	log_arr.append({"t_ms": now_ms, "op": "accept", "evt": evt, "priority": priority, "preempted": preempted, "text": text})
	return {"accepted": true, "evt": evt, "priority": priority, "preempted": preempted, "reason": "accept", "text": text}

## 是否有播报在场（未过期）
func busy(now_ms: int) -> bool:
	return not current.is_empty() and now_ms < int(current.get("until_ms", 0))

## 在场播报摘要；无在场 → {}
func active(now_ms: int) -> Dictionary:
	if not busy(now_ms):
		return {}
	return {"evt": String(current.get("evt", "")), "priority": int(current.get("priority", 99)), "until_ms": int(current.get("until_ms", 0))}

func last_ms(evt: String) -> int:
	return int(_last_ms.get(evt, -1))

## 统计某 op 的日志条数（accept / suppress / preempt）
func count_op(op: String) -> int:
	var n: int = 0
	for e in log_arr:
		if String((e as Dictionary).get("op", "")) == op:
			n += 1
	return n

func get_state() -> Dictionary:
	return {
		"current": current.duplicate(true),
		"day": day,
		"log_count": log_arr.size(),
		"accepts": count_op("accept"),
		"suppresses": count_op("suppress"),
		"preempts": count_op("preempt"),
	}

func reset() -> void:
	current = {}
	log_arr = []
	_last_ms = {}
	_once = {}
	day = 1

# ------------------------------------------------------------------ 内部

func _cooldown_is_string(evt: String) -> bool:
	if tables == null:
		return false
	var e: Variant = tables.events_v1().get(evt, null)
	if typeof(e) != TYPE_DICTIONARY:
		return false
	var cd: Variant = (e as Dictionary).get("cooldown", null)
	return typeof(cd) == TYPE_STRING

func _reject(evt: String, priority: int, preempted: String, reason: String, text: String) -> Dictionary:
	return {"accepted": false, "evt": evt, "priority": priority, "preempted": preempted, "reason": reason, "text": text}
