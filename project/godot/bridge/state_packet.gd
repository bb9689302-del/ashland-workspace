class_name StatePacket
extends RefCounted
## 状态包（输入侧只读投影，施工单 §2.4，≤140 token）。
## 字段固定（施工单原文所列，共 14 键）：
##   day / time_seg / weather / hp / hunger / stamina / temp / pos_zone / bag_used / bag_cap /
##   equip / near_threat(none|near|touching) / partner_state(follow|hold|working|hurt|tired) / last_action
## 只允许这些键，多一个键即校验失败（缺键同拒）。本类只管投影校验与序列化，数值由场景提供（ModelGateway.build_state_packet）。

const FIELDS: Array = [
	"day", "time_seg", "weather", "hp", "hunger", "stamina", "temp",
	"pos_zone", "bag_used", "bag_cap", "equip", "near_threat", "partner_state", "last_action",
]
const NEAR_THREAT_VALUES: Array = ["none", "near", "touching"]
const PARTNER_STATE_VALUES: Array = ["follow", "hold", "working", "hurt", "tired"]
const TIME_SEG_VALUES: Array = ["dawn", "day", "dusk", "night"]
const WEATHER_VALUES: Array = ["clear", "wind", "fog", "ash"]
const LAST_ACTION_VALUES: Array = ["idle", "move", "interact", "attack", "pickup", "feed", "return", "hold"]
const TOKEN_CAP: int = 140

## 校验：键集完全一致（多一键/缺一键都拒）+ 两个规定枚举 + 其余值枚举 + 估算 token ≤ 140
static func validate(pkt: Variant) -> Dictionary:
	if typeof(pkt) != TYPE_DICTIONARY:
		return {"ok": false, "reason_code": "R_STATE_NOT_OBJECT", "message": "状态包必须为对象"}
	var d: Dictionary = pkt
	for k in d.keys():
		if not FIELDS.has(String(k)):
			return {"ok": false, "reason_code": "R_STATE_EXTRA_KEY", "message": "状态包多出未允许的键：%s" % String(k)}
	for k in FIELDS:
		if not d.has(k):
			return {"ok": false, "reason_code": "R_STATE_MISSING_KEY", "message": "状态包缺键：%s" % String(k)}
	if not NEAR_THREAT_VALUES.has(String(d["near_threat"])):
		return {"ok": false, "reason_code": "R_STATE_ENUM", "message": "near_threat 非法：%s" % str(d["near_threat"])}
	if not PARTNER_STATE_VALUES.has(String(d["partner_state"])):
		return {"ok": false, "reason_code": "R_STATE_ENUM", "message": "partner_state 非法：%s" % str(d["partner_state"])}
	if not TIME_SEG_VALUES.has(String(d["time_seg"])):
		return {"ok": false, "reason_code": "R_STATE_ENUM", "message": "time_seg 非法：%s" % str(d["time_seg"])}
	if not WEATHER_VALUES.has(String(d["weather"])):
		return {"ok": false, "reason_code": "R_STATE_ENUM", "message": "weather 非法：%s" % str(d["weather"])}
	if not LAST_ACTION_VALUES.has(String(d["last_action"])):
		return {"ok": false, "reason_code": "R_STATE_ENUM", "message": "last_action 非法：%s" % str(d["last_action"])}
	var est := TokenBudget.estimate(to_json(d))
	if est > TOKEN_CAP:
		return {"ok": false, "reason_code": "R_STATE_TOKEN_OVER", "message": "状态包估算 %d token > %d" % [est, TOKEN_CAP]}
	return {"ok": true, "reason_code": "", "message": "ok"}

## 紧凑 JSON（按 FIELDS 固定顺序）
static func to_json(pkt: Dictionary) -> String:
	var ordered: Dictionary = {}
	for k in FIELDS:
		if pkt.has(k):
			ordered[k] = pkt[k]
	return JSON.stringify(ordered, "", false)