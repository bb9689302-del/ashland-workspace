class_name PropsGrid
extends RefCounted
## T-081 物件层实心网格（A-098-ENG §2）：物件 footprint（占地）登记为实心格，
## 提供 blocked_point / slide（撞实心 → 先 x 后 y 轴向滑动），供 EntityAPI.resolve_walkable
## 第二段收口调用 —— 玩家 WASD/点地、搭子、腐犬三入口同一函数生效，零调用方改动。
## 格宽 / 占地尺寸 / 坐标全部读 config/s2_props.json（56 号数据分离，代码零硬编码数值）。

var cell_px: float = 32.0
var _solid: Dictionary = {}          # cell key (gx * 65536 + gy) → true
var _rect_count: int = 0

func configure(p_cell_px: float) -> void:
	cell_px = maxf(1.0, p_cell_px)

func clear() -> void:
	_solid.clear()
	_rect_count = 0

func rect_count() -> int:
	return _rect_count

func _cell_key(gx: int, gy: int) -> int:
	return gx * 65536 + gy

## 登记一件实心 footprint（世界 px 矩形，按格取整覆盖）
func register_rect(r: Rect2) -> void:
	if r.size.x <= 0.0 or r.size.y <= 0.0:
		return
	_rect_count += 1
	var gx0 := int(floor(r.position.x / cell_px))
	var gy0 := int(floor(r.position.y / cell_px))
	var gx1 := int(floor((r.end.x - 0.01) / cell_px))
	var gy1 := int(floor((r.end.y - 0.01) / cell_px))
	for gy in range(gy0, gy1 + 1):
		for gx in range(gx0, gx1 + 1):
			_solid[_cell_key(gx, gy)] = true

func blocked_point(p: Vector2) -> bool:
	return _solid.has(_cell_key(int(floor(p.x / cell_px)), int(floor(p.y / cell_px))))

## 唯一移动第二段入口：to 被实心挡 → 先 x 后 y 轴向候选（沿边滑）；都挡 → 原地 from。
func slide(from: Vector2, to: Vector2) -> Vector2:
	if not blocked_point(to):
		return to
	for c in [Vector2(to.x, from.y), Vector2(from.x, to.y)]:
		if c != from and not blocked_point(c):
			return c
	return from

## 测试/证据：实心格总数
func solid_cell_count() -> int:
	return _solid.size()
