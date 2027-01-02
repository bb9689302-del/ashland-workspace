class_name DialogueContext
extends RefCounted
## WP8 · D13：最近 2–4 轮浅层对话上下文（环形窗，超预算丢最旧轮）
## 预算读 project/config/s1_aliveness.json::prompt（history_token_cap=100 / history_max_rounds=4 / history_round_token_cap=40）。
## 估算统一 TokenBudget.estimate（保守：CJK 1.5 token/字）。
## 渲染格式（拼进 user prompt「最近对话」段）：
##   玩家：<user>
##   搭子：<line>
## （user 为空时只出「搭子：<line>」一行，如事件/主动/事后补生成轮次）
## 预算口径：渲染出的对话行合计 ≤ history_token_cap（不含「最近对话：」段名标签，段名由 gateway 组装时加）。

const CFG_NAME := "s1_aliveness.json"

var max_rounds: int = 4
var round_token_cap: int = 40
var total_token_cap: int = 100
var cfg_loaded: bool = false
var parse_errors: Array = []

var rounds: Array = []          # [{user, assistant, t_ms}] 旧 → 新
var dropped_total: int = 0      # 因窗口/预算被丢掉的旧轮次累计
var trim_log: Array = []        # [{t_ms, reason, dropped, est_before, est_after}]
var last_render: Dictionary = {}  # {text, rounds_used, est, dropped_for_budget}

func configure(project_dir: String = "") -> bool:
	parse_errors.clear()
	var pd := project_dir
	if pd == "":
		pd = ProcManager.default_project_dir()
	var p := pd.path_join("config").path_join(CFG_NAME)
	if FileAccess.file_exists(p):
		var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(p))
		if typeof(v) == TYPE_DICTIONARY and typeof((v as Dictionary).get("prompt", null)) == TYPE_DICTIONARY:
			var pr: Dictionary = (v as Dictionary)["prompt"]
			max_rounds = maxi(1, int(pr.get("history_max_rounds", max_rounds)))
			round_token_cap = maxi(4, int(pr.get("history_round_token_cap", round_token_cap)))
			total_token_cap = maxi(8, int(pr.get("history_token_cap", total_token_cap)))
			cfg_loaded = true
		else:
			parse_errors.append("s1_aliveness.json 缺 prompt 节：%s" % p)
	else:
		parse_errors.append("s1_aliveness.json 不存在（用默认 4 轮/40/100）：%s" % p)
	return parse_errors.is_empty()

## 按 token 预算从尾部截字符串（保留开头，二分）
static func clip_to_tokens(text: String, cap: int) -> String:
	if cap <= 0:
		return ""
	if TokenBudget.estimate(text) <= cap:
		return text
	var lo := 0
	var hi := text.length()
	while lo < hi:
		var mid := (lo + hi + 1) >> 1
		if TokenBudget.estimate(text.substr(0, mid)) <= cap:
			lo = mid
		else:
			hi = mid - 1
	return text.substr(0, lo)

func _render_lines(list: Array) -> String:
	var out: Array = []
	for r in list:
		var u := String((r as Dictionary).get("user", ""))
		var a := String((r as Dictionary).get("assistant", ""))
		if u != "":
			out.append("玩家：" + u)
		if a != "":
			out.append("搭子：" + a)
	return "\n".join(PackedStringArray(out))

## 追加一轮（user+assistant）。每轮两条各 ≤ round_token_cap/2；窗口 ≤ max_rounds；超预算丢最旧。
func push_round(user_text: String, assistant_line: String, t_ms: int = -1) -> void:
	var half := maxi(4, round_token_cap / 2)
	var u := clip_to_tokens(user_text.strip_edges(), half)
	var a := clip_to_tokens(assistant_line.strip_edges(), half)
	var rec := {"user": u, "assistant": a, "t_ms": (t_ms if t_ms >= 0 else Time.get_ticks_msec())}
	rounds.append(rec)
	# ① 窗口 ≤ max_rounds
	while rounds.size() > max_rounds:
		rounds.pop_front()
		dropped_total += 1
		trim_log.append({"t_ms": rec["t_ms"], "reason": "window_max_rounds", "dropped": 1, "est_before": -1, "est_after": -1})
	# ② 总预算 ≤ total_token_cap：从最旧轮丢
	var est_before := TokenBudget.estimate(_render_lines(rounds))
	while rounds.size() > 0 and TokenBudget.estimate(_render_lines(rounds)) > total_token_cap:
		rounds.pop_front()
		dropped_total += 1
		trim_log.append({"t_ms": rec["t_ms"], "reason": "total_token_cap", "dropped": 1, "est_before": est_before, "est_after": TokenBudget.estimate(_render_lines(rounds))})

## 渲染进 prompt 的「最近对话」段（可再传 budget 更小预算；超则丢最旧轮）
func render(budget_tokens: int = -1) -> Dictionary:
	return render_dropped(0, budget_tokens)

## 额外丢掉最旧 drop_oldest 轮后再按预算渲染（gateway 组装器裁尾巴用：先丢最旧轮，再截玩家话）
func render_dropped(drop_oldest: int, budget_tokens: int = -1) -> Dictionary:
	var cap := total_token_cap
	if budget_tokens >= 0:
		cap = mini(cap, budget_tokens)
	var list: Array = []
	for i in range(mini(maxi(0, drop_oldest), rounds.size()), rounds.size()):
		list.append(rounds[i])
	var dropped := 0
	while list.size() > 0 and TokenBudget.estimate(_render_lines(list)) > cap:
		list.pop_front()
		dropped += 1
	var text := _render_lines(list)
	var est := TokenBudget.estimate(text) if text != "" else 0
	last_render = {"text": text, "rounds_used": list.size(), "est": est, "dropped_for_budget": dropped, "dropped_oldest": maxi(0, drop_oldest), "cap": cap, "window": max_rounds}
	return last_render

func clear() -> void:
	rounds.clear()

func snapshot() -> Dictionary:
	return {
		"max_rounds": max_rounds, "round_token_cap": round_token_cap, "total_token_cap": total_token_cap,
		"rounds_held": rounds.size(), "dropped_total": dropped_total,
		"rounds": rounds.duplicate(true), "trim_log": trim_log.duplicate(true), "last_render": last_render.duplicate(true),
	}