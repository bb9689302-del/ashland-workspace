class_name S2Hooks
extends RefCounted
## S2.1 步1 · 接口预留：状态四值 / 技能库 / 事件总线 / 兜底池。无 AI 可测。
## event_bus / fallback_pool 只读复用现有实例（注入后转发）；未注入时内部记录，测试可断。

var _cfg: Dictionary = {}
var event_bus: EventBusV1 = null
var fallback: FallbackPool = null
var _internal_events: Array = []
var _internal_fallback: Array = []

func configure(c: Dictionary) -> void:
	_cfg = c

func set_event_bus(b: EventBusV1) -> void:
	event_bus = b

func set_fallback_pool(f: FallbackPool) -> void:
	fallback = f

func status_keys() -> Array:
	return _cfg.get("status_four", {}).get("keys", [])

func default_status() -> Dictionary:
	var out: Dictionary = {}
	for k in status_keys():
		out[k] = 0.0
	return out

func skill_enabled() -> bool:
	return bool(_cfg.get("skill_library", {}).get("enabled", false))

func invoke_skill(skill_id: String, _ctx: Dictionary = {}) -> Dictionary:
	if not skill_enabled():
		return {"available": false, "reason": "skill_library disabled until step7", "skill_id": skill_id}
	return {"available": false, "reason": "not_wired", "skill_id": skill_id}

func emit_event(evt: String, payload: Dictionary = {}) -> Dictionary:
	if event_bus != null:
		return event_bus.trigger(evt, Time.get_ticks_msec(), payload)
	_internal_events.append({"evt": evt, "payload": payload})
	return {"recorded": true}

func fallback_say(scene: String, source: String = "") -> String:
	if fallback != null:
		return fallback.say(scene, source)
	_internal_fallback.append({"scene": scene, "source": source})
	return ""

func snapshot() -> Dictionary:
	return {
		"status_keys": status_keys(),
		"skill_enabled": skill_enabled(),
		"event_bus_wired": event_bus != null,
		"fallback_wired": fallback != null,
		"internal_events": _internal_events.duplicate(),
		"internal_fallback": _internal_fallback.duplicate(),
	}
