class_name MoodFx
extends RefCounted
## S1-D 表情防乱切（LAW-1202 S1-D / s1_mood.json v2）：
##   6 枚举 mood ↔ 美术图 1:1；单表情最短展示 ≥ min_display_s（2 s）；同表情不连播；危机 > 日常可抢占。
## 危机枚举：alert / hurt（CRISIS）。日常：calm / happy / sad / tired。
## 纯逻辑 RefCounted：本模块只输出 art / sfx 字段，不播放音效（S0 无音效系统，缺口记入回执 _note）。

const MOODS: Array = ["calm", "alert", "happy", "sad", "tired", "hurt"]
const CRISIS: Array = ["alert", "hurt"]

var tables: GameTables = null
var current_mood: String = ""
var current_art: String = ""
var current_sfx: String = ""
var since_ms: int = 0
var log_arr: Array = []

func configure(p_tables: GameTables) -> void:
	tables = p_tables
	reset()

func reset() -> void:
	current_mood = ""
	current_art = ""
	current_sfx = ""
	since_ms = 0
	log_arr = []

## 反查：art → mood（mood_neutral → calm 等，从表读）；找不到 → ""
func mood_for_art(art: String) -> String:
	for m in MOODS:
		var m_s: String = String(m)
		if tables != null and tables.mood_art(m_s) == art:
			return m_s
	return ""

func is_valid(mood: String) -> bool:
	return MOODS.has(mood)

func is_crisis(mood: String) -> bool:
	return CRISIS.has(mood)

func priority_of(mood: String) -> int:
	return tables.mood_priority(mood) if tables != null else 0

## 请求切换表情。返回 {"accepted", "reason", "mood", "art", "sfx", "preempted"}
func request_mood(mood: String, now_ms: int) -> Dictionary:
	if not is_valid(mood):
		return {"accepted": false, "reason": "unknown_mood", "mood": mood, "art": "", "sfx": "", "preempted": ""}
	if current_mood == mood:
		log_arr.append({"t_ms": now_ms, "op": "suppress", "mood": mood, "cause": "same", "preempted": current_mood})
		return {"accepted": false, "reason": "same_no_replay", "mood": mood, "art": current_art, "sfx": current_sfx, "preempted": current_mood}

	var preempted: String = current_mood
	var reason: String = "accept"
	var window_ms: int = int(tables.mood_min_display_s() * 1000.0) if tables != null else 2000
	var in_window: bool = current_mood != "" and now_ms - since_ms < window_ms
	if in_window:
		if is_crisis(mood) and not is_crisis(current_mood):
			# 危机 > 日常：窗口内允许抢占
			reason = "preempt"
		else:
			log_arr.append({"t_ms": now_ms, "op": "suppress", "mood": mood, "cause": "min_display", "preempted": current_mood})
			return {"accepted": false, "reason": "min_display", "mood": mood, "art": current_art, "sfx": current_sfx, "preempted": current_mood}

	current_mood = mood
	current_art = tables.mood_art(mood) if tables != null else ""
	current_sfx = tables.mood_sfx(mood) if tables != null else ""
	since_ms = now_ms
	log_arr.append({"t_ms": now_ms, "op": "mood", "mood": mood, "art": current_art, "sfx": current_sfx, "preempted": preempted, "reason": reason})
	return {"accepted": true, "reason": reason, "mood": mood, "art": current_art, "sfx": current_sfx, "preempted": preempted}

func get_state() -> Dictionary:
	return {
		"mood": current_mood,
		"art": current_art,
		"sfx": current_sfx,
		"since_ms": since_ms,
		"priority": priority_of(current_mood),
	}

## 6 mood → 6 art 全表
func art_by_mood() -> Dictionary:
	var out: Dictionary = {}
	for m in MOODS:
		var m_s: String = String(m)
		out[m_s] = tables.mood_art(m_s) if tables != null else ""
	return out
