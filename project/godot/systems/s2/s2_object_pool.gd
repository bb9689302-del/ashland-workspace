class_name S2ObjectPool
extends RefCounted
## S2.1 步1 · 真实节点/VFX 对象池：acquire 复用 / release 回池；视野外回收；活动数有界。
## 不是话术池：持有真实节点引用与复用计数。builder 由调用方注入，池不造业务节点。

var _cfg: Dictionary = {}
var _free: Dictionary = {}
var _active: Array = []
var _created_total: int = 0
var _reused_total: int = 0
var _overflow: int = 0

func configure(c: Dictionary) -> void:
	_cfg = c.get("object_pool", {})

func max_active_per_key() -> int:
	return int(_cfg.get("max_active_per_key", 0))

func acquire(key: String, builder: Callable) -> Node:
	var free: Array = _free.get(key, [])
	if not free.is_empty():
		var n = free.pop_back()
		_free[key] = free
		_active.append({"node": n, "key": key})
		_reused_total += 1
		return n
	var n: Node = builder.call()
	_created_total += 1
	_active.append({"node": n, "key": key})
	var cap := max_active_per_key()
	if cap > 0 and active_per_key(key) > cap:
		_overflow += 1
	return n

func release(node: Node, key: String) -> void:
	for i in range(_active.size() - 1, -1, -1):
		if _active[i]["node"] == node:
			_active.remove_at(i)
			if not _free.has(key):
				_free[key] = []
			_free[key].append(node)
			return

func release_outside_view(view_rect: Rect2, pos_of: Callable) -> int:
	var released := 0
	for i in range(_active.size() - 1, -1, -1):
		var entry: Dictionary = _active[i]
		var p: Vector2 = pos_of.call(entry["node"])
		if not view_rect.has_point(p):
			release(entry["node"], entry["key"])
			released += 1
	return released

func active_count() -> int:
	return _active.size()

func active_per_key(key: String) -> int:
	var n := 0
	for e in _active:
		if e["key"] == key:
			n += 1
	return n

func stats() -> Dictionary:
	var per: Dictionary = {}
	for e in _active:
		per[e["key"]] = int(per.get(e["key"], 0)) + 1
	return {
		"active": _active.size(), "created_total": _created_total,
		"reused_total": _reused_total, "overflow": _overflow,
		"free_total": _free.values().reduce(func(a, v): return a + v.size(), 0),
		"active_per_key": per,
	}
