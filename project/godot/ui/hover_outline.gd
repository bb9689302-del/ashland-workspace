class_name HoverOutline
extends Node2D
## 悬停预选描边 + 动作图标 + 锁定环 + F 指向线（D2）

const FONT := preload("res://assets/fonts/LXGWWenKai-Regular.ttf")
const IsoView := preload("res://systems/iso_view.gd")

## T-093 E1：逻辑点 → 本节点绘制坐标（iso 渲染壳生效时走 2:1 等距投影；否则原样逻辑 px）
func _rp(p: Vector2) -> Vector2:
        return IsoView.to_render(p) if IsoView.is_active() else p

var hovered: Entity = null
var locked: Entity = null
var partner_ref: Entity = null
var cursor_pos: Vector2 = Vector2.ZERO
var shift_held: bool = false
var action_text: String = ""

var _pointer_pos: Vector2 = Vector2.ZERO
var _pointer_target_id: String = ""
var _pointer_until_ms: int = 0
## S1-A #2：当前挂了「悬停/选中 2px 亮化」轮廓的实体（悬停优先，其次锁定；切换时清旧挂新）
var _hl_entity: Entity = null

func set_state(p_hovered: Entity, p_locked: Entity, p_cursor: Vector2, p_shift: bool = false) -> void:
        hovered = p_hovered if (p_hovered != null and is_instance_valid(p_hovered)) else null
        locked = p_locked if (p_locked != null and is_instance_valid(p_locked)) else null
        cursor_pos = p_cursor
        shift_held = p_shift
        action_text = _action_for(hovered)
        _sync_highlight()
        queue_redraw()

func _sync_highlight() -> void:
        var target: Entity = hovered if hovered != null else locked
        if target != null and not is_instance_valid(target):
                target = null
        # T-081（A-098-ENG §4）：不可采集物（prop）不高亮、不预选 → 保持背景化
        if target != null and target.entity_kind == "prop":
                target = null
        if target == _hl_entity:
                return
        if _hl_entity != null and is_instance_valid(_hl_entity) and _hl_entity.has_method("set_outline_highlight"):
                _hl_entity.call("set_outline_highlight", false)
        _hl_entity = target
        if _hl_entity != null and _hl_entity.has_method("set_outline_highlight"):
                _hl_entity.call("set_outline_highlight", true)

func get_highlighted_entity() -> Entity:
        return _hl_entity if (_hl_entity != null and is_instance_valid(_hl_entity)) else null

func set_pointer(p_pos: Vector2, target_id: String, until_ms: int) -> void:
        _pointer_pos = p_pos
        _pointer_target_id = target_id
        _pointer_until_ms = until_ms
        queue_redraw()

func _action_for(e: Entity) -> String:
        if e == null:
                return ""
        # T-081：不可采集物不出动作词
        if e.entity_kind == "prop":
                return ""
        match e.entity_kind:
                "resource":
                        return "强攻" if shift_held else "采集"
                "threat":
                        return "攻击"
                "item":
                        return "强攻" if shift_held else "拾取"
                _:
                        return "执行"

func _process(_delta: float) -> void:
        if _pointer_until_ms > 0 and Time.get_ticks_msec() >= _pointer_until_ms:
                _pointer_until_ms = 0
                queue_redraw()
        if (_pointer_until_ms > 0 or hovered != null or locked != null) and partner_ref != null:
                queue_redraw()

func _draw() -> void:
        # 锁定环（红）
        if locked != null and is_instance_valid(locked):
                var lr := _hit_r(locked) + 12.0
                var lpos := _rp(locked.pos)
                draw_arc(lpos, lr, 0.0, TAU, 36, Color(0.95, 0.32, 0.28, 0.95), 3.0)
                draw_line(lpos + Vector2(-lr - 8, 0), lpos + Vector2(-lr + 6, 0), Color(0.95, 0.32, 0.28), 3.0)
                draw_line(lpos + Vector2(lr - 6, 0), lpos + Vector2(lr + 8, 0), Color(0.95, 0.32, 0.28), 3.0)
                _corner_text("已锁定", lpos + Vector2(-24, -lr - 12.0), 14, Color(1.0, 0.55, 0.48))
        # 悬停预选描边（金）+ 动作图标
        if hovered != null and is_instance_valid(hovered):
                var hr := _hit_r(hovered) + 8.0
                var hpos := _rp(hovered.pos)
                draw_arc(hpos, hr, 0.0, TAU, 36, Color(1.0, 0.86, 0.42, 0.98), 3.0)
                draw_arc(hpos, hr + 4.0, 0.0, TAU, 36, Color(1.0, 0.86, 0.42, 0.28), 5.0)
                var badge := hpos + Vector2(hr + 4.0, -hr - 2.0)
                draw_circle(badge, 22.0, Color(0.10, 0.08, 0.06, 0.95))
                draw_arc(badge, 22.0, 0.0, TAU, 28, Color(1.0, 0.86, 0.42), 2.0)
                var fs := 14
                var tw := FONT.get_string_size(action_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
                draw_string(FONT, badge + Vector2(-tw * 0.5, 5.0), action_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1.0, 0.94, 0.80))
                # 提示行（目标名 + 按键提示）
                var tip := "%s ｜ 左键%s%s" % [hovered.display_name(), action_text, " ｜ Shift+左键 强攻" if not shift_held else " ｜ 强攻中"]
                var tw2 := FONT.get_string_size(tip, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
                var tp := hpos + Vector2(-tw2 * 0.5, hr + 34.0)
                draw_rect(Rect2(tp.x - 8.0, tp.y - 16.0, tw2 + 16.0, 24.0), Color(0.06, 0.05, 0.04, 0.86))
                draw_string(FONT, tp, tip, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.98, 0.94, 0.84))
        # F 指向线（青）
        if _pointer_until_ms > 0:
                var alpha := clampf(float(_pointer_until_ms - Time.get_ticks_msec()) / 500.0, 0.0, 1.0)
                var from_p := _rp(partner_ref.pos) if (partner_ref != null and is_instance_valid(partner_ref)) else _rp(_pointer_pos)
                var to_p := _rp(_pointer_pos)
                var col := Color(0.42, 0.90, 0.95, alpha)
                draw_dashed_line(from_p, to_p, col, 3.0, 10.0)
                draw_arc(to_p, 16.0, 0.0, TAU, 24, col, 3.0)
                draw_line(to_p + Vector2(-22, 0), to_p + Vector2(22, 0), col, 2.0)
                draw_line(to_p + Vector2(0, -22), to_p + Vector2(0, 22), col, 2.0)
                var ptxt := "指向：" + (_pointer_target_id if _pointer_target_id != "" else "地面")
                _corner_text(ptxt, to_p + Vector2(-30, -30.0), 14, col)

func _hit_r(e: Entity) -> float:
        if e.has_method("get_hit_radius"):
                return float(e.call("get_hit_radius"))
        return 18.0

func _corner_text(txt: String, p: Vector2, fs: int, col: Color) -> void:
        var tw := FONT.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
        draw_rect(Rect2(p.x - 6.0, p.y - fs - 2.0, tw + 12.0, fs + 8.0), Color(0.05, 0.04, 0.035, 0.82))
        draw_string(FONT, p, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)