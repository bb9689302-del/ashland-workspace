class_name SfxPlayer
extends Node
## S1-D 收口 · 音效占位（无音频资产/无混音系统）
## 口径：
##   1) 最小 sfx 表 = s1_mood.json::moods[*].sfx（hum / alert_tone / cheer / low_tone / yawn / pain）+ 夜袭预警 raid_warn（raid_scheduler.warn_info().sfx）。
##   2) AudioStreamPlayer 节点占位（2 路，stream=null）→ play() 只记 sfx_log / counts，不出声（played=false, reason="placeholder_no_stream"）。
##   3) 真音频资产到位后：把 stream 塞进 players[i].stream 并把 _placeholder 置 false，即可出声；调用方（main._s1d_tick）不改。

const PLAYER_POOL := 2
const FALLBACK_SFX := ["hum", "alert_tone", "cheer", "low_tone", "yawn", "pain", "raid_warn"]

var tables: GameTables = null
var enabled: bool = true
var _placeholder: bool = true
var players: Array[AudioStreamPlayer] = []
var sfx_table: Dictionary = {}       # name → {source, mood?}
var sfx_log: Array = []
var counts: Dictionary = {}
var play_seq: int = 0

func configure(p_tables: GameTables) -> void:
	tables = p_tables
	_build_table()
	_ensure_players()

func _build_table() -> void:
	sfx_table.clear()
	for nm in FALLBACK_SFX:
		sfx_table[String(nm)] = {"source": "fallback"}
	if tables != null:
		for m in ["calm", "alert", "happy", "sad", "tired", "hurt"]:
			var s: String = String(tables.mood_sfx(m))
			if s != "":
				sfx_table[s] = {"source": "s1_mood.json", "mood": m}
		sfx_table["raid_warn"] = {"source": "s1_raid.json/s1_mood warn", "mood": ""}

func _ensure_players() -> void:
	if not players.is_empty():
		return
	for i in PLAYER_POOL:
		var p := AudioStreamPlayer.new()
		p.name = "Sfx%d" % i
		p.stream = null
		add_child(p)
		players.append(p)

func has_entry(sfx_name: String) -> bool:
	return sfx_table.has(sfx_name)

## 空实现播放：只记日志与计数；返回 {ok, played, reason, name, count, seq}
func play(sfx_name: String, source: String = "", now_ms: int = -1) -> Dictionary:
	if not enabled or sfx_name == "":
		return {"ok": false, "played": false, "reason": "disabled" if not enabled else "empty_name", "name": sfx_name, "count": 0, "seq": play_seq}
	_ensure_players()
	play_seq += 1
	counts[sfx_name] = int(counts.get(sfx_name, 0)) + 1
	var known: bool = has_entry(sfx_name)
	var t_ms: int = now_ms if now_ms >= 0 else Time.get_ticks_msec()
	# 占位：无 stream → 不出声；轮转 player 仅占位（保持句柄语义）
	var slot: AudioStreamPlayer = players[(play_seq - 1) % players.size()]
	if not _placeholder and slot.stream != null:
		slot.play()
	var reason: String = "placeholder_no_stream" if _placeholder else ("no_stream" if slot.stream == null else "playing")
	sfx_log.append({"op": "play", "name": sfx_name, "source": source, "known": known, "played": (reason == "playing"), "reason": reason, "t_ms": t_ms, "seq": play_seq})
	if sfx_log.size() > 256:
		sfx_log = sfx_log.slice(sfx_log.size() - 256)
	return {"ok": true, "played": (reason == "playing"), "reason": reason, "name": sfx_name, "count": int(counts[sfx_name]), "seq": play_seq, "known": known}

func get_state() -> Dictionary:
	return {"enabled": enabled, "placeholder": _placeholder, "players": players.size(), "table_size": sfx_table.size(), "counts": counts.duplicate(), "seq": play_seq, "log_size": sfx_log.size()}

func reset() -> void:
	sfx_log = []
	counts = {}
	play_seq = 0