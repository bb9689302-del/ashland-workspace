class_name BagModel
extends RefCounted
## S0 WP9 批 1 · 背包模型（S0-04 捡与收）
## 口径（工程自持，见回执 §待确认）：
##  - 20 格 = 快捷 8 格 + 背包 12 格（s0_items.json::bag.hotbar_slots / bag_slots）。
##    快捷 8 格 = D2 固定键位槽（1 火把 / 2 营火 / 3 孢果 / 4 菌材 / 5 菌丝 / 6 焦壳 / 7 荧石 / 8 空），键位不改；
##    背包 12 格 = 溢出/其他物品格，按获取时间序排列，同类自动堆叠。
##  - 单格 ≤ s0_items.json::items.<key>.stack_max（材料/食物 20；torch 1；campfire 5），满 20 开新格。
##  - 满包：统一入口返回 ok=false（reason=bag_full，text「背包已满…」），调用方不得扣次数/不产出/不静默丢失。
##  - 一键整理 sort()：工具/建筑（torch=tool、campfire=building）优先占快捷栏，其余按获取时间序填背包；
##    同类堆叠合并；幂等；总数不变（0 误丢）。
## counts 与 GameWorld.bag 是同一个 Dictionary 对象（引用）：旧代码 / 测试直接读写 world.bag 立即可见。

const HOTBAR_KEYS := ["torch", "campfire", "berry", "wood", "grass", "stone", "flint"]

var counts: Dictionary = {}
var items_cfg: Dictionary = {}
var hotbar_slots: int = 8
var bag_slots: int = 12
var bag_order: Array = []          # 12 背包格内 key 的顺序（sort() 重排它）
var acquired: Dictionary = {}      # key → 首次入包序号（获取时间序）
var seq: int = 0
var add_log: Array = []            # 入包 / 拒收流水（证据）
var sort_log: Array = []

func configure(bag_dict: Dictionary, p_items_cfg: Dictionary) -> void:
	counts = bag_dict
	items_cfg = p_items_cfg
	var bsec: Dictionary = {}
	if typeof(items_cfg.get("bag", null)) == TYPE_DICTIONARY:
		bsec = items_cfg["bag"]
	hotbar_slots = int(bsec.get("hotbar_slots", 8))
	bag_slots = int(bsec.get("bag_slots", 12))
	acquired = {}
	seq = 0
	for k in counts.keys():
		if int(counts.get(k, 0)) > 0:
			seq += 1
			acquired[k] = seq
	bag_order = []
	add_log.clear()
	sort_log.clear()

func _item(key: String) -> Dictionary:
	var items: Variant = items_cfg.get("items", null)
	if typeof(items) != TYPE_DICTIONARY:
		return {}
	var it: Variant = (items as Dictionary).get(key, null)
	if typeof(it) == TYPE_DICTIONARY:
		return it
	return {}

func item_type(key: String) -> String:
	var it := _item(key)
	return String(it.get("type", "material")) if not it.is_empty() else "material"

func stack_max(key: String) -> int:
	var it := _item(key)
	if not it.is_empty() and it.has("stack_max"):
		return maxi(1, int(it["stack_max"]))
	match key:
		"torch": return 1
		"campfire": return 5
	return 20

func capacity() -> int:
	return hotbar_slots + bag_slots

func _is_hotbar_key(key: String) -> bool:
	return HOTBAR_KEYS.has(key) and HOTBAR_KEYS.find(key) < hotbar_slots

func _hotbar_index(key: String) -> int:
	var i := HOTBAR_KEYS.find(key)
	return i if i >= 0 else 99

## 该 key 在给定总数下占的背包格数（快捷槽之外）
func _bag_slots_for(key: String, cnt: int) -> int:
	if cnt <= 0:
		return 0
	var per := int(ceil(float(cnt) / float(stack_max(key))))
	return maxi(0, per - 1) if _is_hotbar_key(key) else per

## 溢出到背包的数量（快捷槽最多容纳 1 格 stack_max）
func _overflow_count(key: String) -> int:
	var c := int(counts.get(key, 0))
	if c <= 0:
		return 0
	if _is_hotbar_key(key):
		return maxi(0, c - stack_max(key))
	return c

func hotbar_used() -> int:
	var n := 0
	for k in HOTBAR_KEYS:
		if HOTBAR_KEYS.find(k) < hotbar_slots and int(counts.get(k, 0)) > 0:
			n += 1
	return n

func bag_used() -> int:
	var n := 0
	for k in counts.keys():
		n += _bag_slots_for(String(k), int(counts[k]))
	return n

func slots_used() -> int:
	return hotbar_used() + bag_used()

func total_count() -> int:
	var n := 0
	for k in counts.keys():
		n += int(counts[k])
	return n

func totals() -> Dictionary:
	var d := {}
	for k in counts.keys():
		d[String(k)] = int(counts[k])
	return d

func can_add(key: String, n: int = 1) -> bool:
	if n <= 0:
		return false
	var bag_after := 0
	var seen := false
	for k in counts.keys():
		var ks := String(k)
		var c := int(counts[k])
		if ks == key:
			c = c + n
			seen = true
		bag_after += _bag_slots_for(ks, c)
	if not seen:
		bag_after += _bag_slots_for(key, n)
	return bag_after <= bag_slots

## 统一入包入口：成功 → ok=true；满包 → ok=false（reason=bag_full），counts 不变
func add(key: String, n: int = 1, src: String = "", by: String = "player") -> Dictionary:
	if n <= 0:
		return {"ok": false, "reason": "bad_n", "key": key, "added": 0, "text": "数量非法：%d" % n}
	var nm := ResourceNames.display(key)
	if not can_add(key, n):
		var t_full := "背包已满：放不下 %s×%d" % [nm, n]
		add_log.append({"t_ms": Time.get_ticks_msec(), "op": "reject_full", "key": key, "n": n, "src": src, "by": by, "slots_used": slots_used(), "capacity": capacity(), "text": t_full})
		return {"ok": false, "reason": "bag_full", "key": key, "added": 0, "count_after": int(counts.get(key, 0)), "slots_used": slots_used(), "capacity": capacity(), "text": t_full}
	if not acquired.has(key):
		seq += 1
		acquired[key] = seq
	counts[key] = int(counts.get(key, 0)) + n
	if not bag_order.has(key) and _bag_slots_for(key, int(counts[key])) > 0:
		bag_order.append(key)
	add_log.append({"t_ms": Time.get_ticks_msec(), "op": "add", "key": key, "n": n, "src": src, "by": by, "count_after": int(counts[key]), "slots_used": slots_used(), "capacity": capacity()})
	return {"ok": true, "key": key, "added": n, "count_after": int(counts[key]), "slots_used": slots_used(), "capacity": capacity(), "text": "+%s×%d" % [nm, n]}

func remove(key: String, n: int = 1) -> bool:
	if n <= 0:
		return false
	var have := int(counts.get(key, 0))
	if have < n:
		return false
	have -= n
	counts[key] = have
	if have <= 0:
		bag_order.erase(key)
	add_log.append({"t_ms": Time.get_ticks_msec(), "op": "remove", "key": key, "n": n, "count_after": have, "slots_used": slots_used()})
	return true

## F-13 重开一局：原地清零并回开档 init_bag（counts 与 world.bag 同引用，外部引用仍有效）；流水全清
func reset_to(init_bag: Dictionary) -> void:
	for k in counts.keys():
		counts[k] = 0
	for k in init_bag.keys():
		counts[String(k)] = int(init_bag[k])
	acquired = {}
	seq = 0
	bag_order = []
	for k in counts.keys():
		if int(counts[k]) > 0:
			seq += 1
			acquired[k] = seq
	add_log.clear()
	sort_log.clear()

## 20 格布局（快捷 8 + 背包 12）：[{"index","key","name","count","empty"}]
func layout() -> Dictionary:
	var hot: Array = []
	for i in hotbar_slots:
		var k: String = HOTBAR_KEYS[i] if i < HOTBAR_KEYS.size() else ""
		var c := 0
		if k != "":
			c = mini(int(counts.get(k, 0)), stack_max(k))
		hot.append({"index": i + 1, "key": k, "name": ResourceNames.display(k) if k != "" else "", "count": c, "empty": c == 0})
	var keys: Array = []
	for k in bag_order:
		if _overflow_count(String(k)) > 0 and not keys.has(String(k)):
			keys.append(String(k))
	var rest: Array = []
	for k in counts.keys():
		var ks := String(k)
		if _overflow_count(ks) > 0 and not keys.has(ks) and not rest.has(ks):
			rest.append(ks)
	if rest.size() > 1:
		rest.sort_custom(func(a, b): return _acq_key(String(a)) < _acq_key(String(b)))
	keys.append_array(rest)
	var bag_arr: Array = []
	for k in keys:
		var rem := _overflow_count(String(k))
		while rem > 0:
			var c2 := mini(rem, stack_max(String(k)))
			bag_arr.append({"index": bag_arr.size() + 1, "key": String(k), "name": ResourceNames.display(String(k)), "count": c2, "empty": false})
			rem -= c2
	while bag_arr.size() < bag_slots:
		bag_arr.append({"index": bag_arr.size() + 1, "key": "", "name": "", "count": 0, "empty": true})
	return {"hotbar": hot, "bag": bag_arr}

## 获取序排序键：acquired 序号升序，同序按快捷栏次序
func _acq_key(k: String) -> int:
	return int(acquired.get(k, 999999)) * 100 + _hotbar_index(k)

## 一键整理：工具/建筑优先占快捷栏（torch/campfire 本就在固定快捷槽），其余按获取时间序填背包；同类堆叠合并；幂等、0 误丢
func sort(caller: String = "bag_ui") -> Dictionary:
	var t0 := Time.get_ticks_usec()
	var before := totals()
	var pri: Array = []
	var others: Array = []
	for k in counts.keys():
		var ks := String(k)
		if int(counts[k]) <= 0:
			continue
		var tp := item_type(ks)
		if tp == "tool" or tp == "building":
			pri.append(ks)
		else:
			others.append(ks)
	pri.sort_custom(func(a, b): return _hotbar_index(String(a)) * 1000 + _acq_key(String(a)) < _hotbar_index(String(b)) * 1000 + _acq_key(String(b)))
	others.sort_custom(func(a, b): return _acq_key(String(a)) < _acq_key(String(b)))
	var order: Array = []
	order.append_array(pri)
	order.append_array(others)
	bag_order = order
	var after := totals()
	var loss := 0
	var keys_all: Dictionary = {}
	for k in before.keys():
		keys_all[k] = true
	for k in after.keys():
		keys_all[k] = true
	for k in keys_all.keys():
		loss += absi(int(before.get(k, 0)) - int(after.get(k, 0)))
	var ms := float(Time.get_ticks_usec() - t0) / 1000.0
	var rec := {"t_ms": Time.get_ticks_msec(), "caller": caller, "order": order.duplicate(), "loss": loss, "ms": snappedf(ms, 0.01), "slots_used": slots_used()}
	sort_log.append(rec)
	return {"ok": loss == 0, "before": before, "after": after, "loss": loss, "ms": rec["ms"], "order": order.duplicate(), "slots_used": slots_used(), "capacity": capacity(), "layout": layout()}

func summary() -> Dictionary:
	return {"counts": totals(), "slots_used": slots_used(), "capacity": capacity(), "hotbar_used": hotbar_used(), "bag_used": bag_used(), "acquired": acquired.duplicate(), "bag_order": bag_order.duplicate()}