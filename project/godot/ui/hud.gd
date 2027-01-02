class_name S0Hud
extends CanvasLayer
## S0 HUD（WP0 基础 + WP1 键位提示 / 锁定 / 快捷栏 / 反馈行）。
## 只显示 S0 范围内信息：4 项数值、天数时段、键位提示、当前指令反馈、搭子当前宏、1–8 快捷栏。

const FONT := preload("res://assets/fonts/LXGWWenKai-Regular.ttf")
## 快捷栏资源词一律经 ResourceNames 读取 project/config/resource_names.json（WP4 收口，禁止在此硬编码资源名）
const KEY_HINTS := "WASD 移动 ｜ 左键 执行 ｜ Shift+左键 强攻 ｜ 右键 取消 ｜ Tab 锁定 ｜ 空格 拾取(2m) ｜ Q 轮盘 ｜ F 指向 ｜ G 吹哨 ｜ 1–8 快捷栏 ｜ B 背包"
const MACRO_SHORT := {
        "M_FOLLOW": "跟随", "M_GATHER": "采集", "M_ATTACK": "迎战",
        "M_RETURN": "回营", "M_FEED": "喂食", "M_HOLD": "待命",
}
## WP9 批 3 · S0-02：四彩条 生命红 / 饥饿黄 / 体力绿 / 体温青（原 stamina 蓝、temp 绿对调）
const STAT_DEFS: Array = [
        {"key": "hp", "label": "生命", "color": Color(0.90, 0.36, 0.30), "max": 100.0},
        {"key": "hunger", "label": "饥饿", "color": Color(0.90, 0.64, 0.24), "max": 100.0},
        {"key": "stamina", "label": "体力", "color": Color(0.42, 0.80, 0.46), "max": 100.0},
        {"key": "temp", "label": "体温", "color": Color(0.42, 0.80, 0.90), "max": 40.0},
]
## WP9 批 3 · S0-02：< frostbite_below_c（35℃）体温条闪烁配色与周期
## S0 数据分离（2026-12-23）：阈值改读 s0_status.json::temp.frostbite_below_c（原 const TEMP_FLASH_BELOW 作废）
const TEMP_FLASH_COLOR := Color(1.0, 0.34, 0.30)
const TEMP_FLASH_PERIOD_S := 0.6

## A-074 S1 HUD 9-slice Kit v1（29 张）：res://assets/jintu/ui/
## patch_margin / content_margin 取自 kit_manifest.json（九宫格不缩放边 / 文字内边距）
const UI_KIT := "res://assets/jintu/ui/"
const KIT_PANEL_PM := {"left": 18, "top": 18, "right": 18, "bottom": 18}
const KIT_PANEL_CM := [16, 14, 16, 14]
const KIT_SLOT_PM := {"left": 14, "top": 12, "right": 14, "bottom": 12}
const KIT_SLOT_CM := [10, 8, 10, 8]
const KIT_BTN_PM := {"left": 14, "top": 12, "right": 14, "bottom": 12}
const KIT_BTN_CM := [16, 10, 16, 10]
const KIT_BANNER_PM := {"left": 20, "top": 18, "right": 20, "bottom": 18}
const KIT_BANNER_CM := [22, 14, 20, 14]

func _ui_tex(name: String) -> Texture2D:
        return JintuArt.tex(UI_KIT + name)

func _kit_style(tex_name: String, pm: Dictionary, cm: Array) -> StyleBoxTexture:
        var sb := StyleBoxTexture.new()
        sb.texture = _ui_tex(tex_name)
        sb.texture_margin_left = float(pm.get("left", 0.0))
        sb.texture_margin_top = float(pm.get("top", 0.0))
        sb.texture_margin_right = float(pm.get("right", 0.0))
        sb.texture_margin_bottom = float(pm.get("bottom", 0.0))
        if cm.size() == 4:
                sb.content_margin_left = float(cm[0])
                sb.content_margin_top = float(cm[1])
                sb.content_margin_right = float(cm[2])
                sb.content_margin_bottom = float(cm[3])
        return sb

func temp_flash_below() -> float:
        return GameTables.get_shared().frostbite_below_c()

var _stat_labels: Dictionary = {}
var _stat_bars: Dictionary = {}
var _day_label: Label
var _dial_label: Label
var _partner_label: Label
var _hint_label: Label
var _lock_label: Label
var _feedback_label: Label
## T-089 搭子预设：HUD 头像 / 人设名 / 言行通道状态（PersonaState.apply_to_hud → set_partner_identity 随选择变化）
var _partner_avatar: TextureRect = null
var _persona_status_label: Label = null
var _identity_name: String = ""
var _identity_avatar_path: String = ""
var _identity_status: String = ""
var _edge_dims: Array = []
var _hotbar_slots: Array = []
var _selected: int = -1
var _player: PlayerEntity = null
var _partner: PartnerEntity = null
var _bag_ref: Dictionary = {}
var _feedback_text: String = "▶ 就绪：把鼠标移到目标上看预选描边；左键立即执行。"
## WP9 批 3 · S0-01/F-08：HUD 读 EventV0 → 天数动态「第 N 天 · 白昼/夜晚」+ 表盘「距天黑 X 分 X 秒」+ 天黑前 60 s 边缘压暗
var event_v0: EventV0 = null
var _day_text: String = "第 1 天 · 白昼"
var _dial_text: String = "白昼 00:00"
var _dial_remaining_s: float = 0.0
var _edge_dim_alpha: float = 0.0
var _temp_flash: bool = false
var _temp_flash_phase: float = 0.0
var _temp_bar_color: Color = Color(0.42, 0.80, 0.90)
## S1-A #7：时段表盘（白昼/夜晚 + 剩余 mm:ss）+ 自绘进度环
var _dial_period: String = "day"
var _dial_color: Color = Color(0.95, 0.88, 0.69)
var _ring_fraction: float = 1.0
var _ring_control: _RingArc = null
## S1-A #4：35℃ 失温一次性提示（同一次失温只提示一次；冷却 shiver_tip_cooldown_s 后仍低于阈值可再提示；回升过阈值重新武装）
var _shiver_label: Label = null
var _shiver_tip_count: int = 0
var _shiver_tip_text: String = ""
var _shiver_tip_state: String = "armed"
var _shiver_armed: bool = true
var _shiver_last_fire_s: float = -1.0e9
var _shiver_cooldown_s: float = 60.0
## S1-A #8：反馈行 toast（事件驱动，到期自动回落）
var _toast_text: String = ""
var _toast_until_ms: int = -1
## S1-D：夜袭横幅 + 交战血条（raid.hud_state()）/ 建家引导一行条（s1_base.guide_state().text）/ 黎明受损清单（s1_base.repair_targets()）
var s1_base = null
var raid = null
var crafting = null
## A-074 / R-073：受损清单交互行 / 修补进度 / 搭子代修状态 / 预警方向扇形
signal partner_repair_requested(id: String)
var _raid_banner_text: String = ""
var _raid_bars: Array = []
var _guide_text: String = ""
var _repair_panel: Dictionary = {"visible": false, "items": [], "day": 0, "order": []}
var _repair_day_shown: int = 0
var _s1d_was_night: bool = false
var _raid_banner_label: Label = null
var _raid_bars_label: Label = null
var _guide_label: Label = null
var _repair_label: Label = null
var _repair_bg: Panel = null
var _repair_rows: VBoxContainer = null
var _repair_status: Label = null
var _repair_row_nodes: Array = []
var _repair_tracked_id: String = ""
var _repair_sel: int = 0
var _repairing: Dictionary = {"active": false, "id": "", "elapsed": 0.0, "seconds": 0.0}
var _partner_repair: Dictionary = {"active": false, "id": "", "pos": null}
var _warn_sector: _WarnSector = null
var _warn_state: Dictionary = {"active": false, "deg": 0.0, "arc_deg": 56.0, "label": ""}

func _ready() -> void:
        _build_top_bar()
        _build_edge_dim()
        _build_hotbar()
        _build_feedback()
        _build_s1d()
        set_feedback("▶ 就绪：把鼠标移到目标上看预选描边；左键立即执行。")

func bind(player: PlayerEntity, partner: PartnerEntity, bag: Dictionary) -> void:
        _player = player
        _partner = partner
        _bag_ref = bag

## WP9 批 3 · S0-01 / F-08：注入 EventV0（天数动态 + 表盘 + 天黑前 60 s 边缘压暗）
func bind_events(ev0: EventV0) -> void:
        event_v0 = ev0

## 天黑前 pre_warn_s(60 s) HUD 边缘压暗带（四条边，alpha 0→0.72 线性渐入）
func _build_edge_dim() -> void:
        var defs := [
                [Rect2(0, 0, 1280, 56)], [Rect2(0, 664, 1280, 56)], [Rect2(0, 56, 40, 608)], [Rect2(1240, 56, 40, 608)],
        ]
        for d in defs:
                var r := ColorRect.new()
                r.position = (d[0] as Rect2).position
                r.size = (d[0] as Rect2).size
                r.color = Color(0.02, 0.015, 0.03, 0.0)
                r.mouse_filter = Control.MOUSE_FILTER_IGNORE
                add_child(r)
                _edge_dims.append(r)

func _style(bg: Color, border: Color, bw: int = 1, radius: int = 4) -> StyleBoxFlat:
        var sb := StyleBoxFlat.new()
        sb.bg_color = bg
        sb.border_color = border
        sb.set_border_width_all(bw)
        sb.set_corner_radius_all(radius)
        return sb

func _mk_label(parent: Node, text: String, rect: Rect2, fs: int, col: Color, align: int = HORIZONTAL_ALIGNMENT_LEFT) -> Label:
        var l := Label.new()
        l.text = text
        l.position = rect.position
        l.size = rect.size
        l.add_theme_font_override("font", FONT)
        l.add_theme_font_size_override("font_size", fs)
        l.add_theme_color_override("font_color", col)
        l.horizontal_alignment = align
        l.mouse_filter = Control.MOUSE_FILTER_IGNORE
        parent.add_child(l)
        return l

func _build_top_bar() -> void:
        var top := Panel.new()
        top.position = Vector2(0, 0)
        top.size = Vector2(1280, 96)
        top.add_theme_stylebox_override("panel", _kit_style("panel.png", KIT_PANEL_PM, KIT_PANEL_CM))
        top.mouse_filter = Control.MOUSE_FILTER_IGNORE
        add_child(top)
        for i in STAT_DEFS.size():
                var d: Dictionary = STAT_DEFS[i]
                var x := 16.0 + i * 122.0
                var l := _mk_label(top, "%s 100" % d["label"], Rect2(x + 26.0, 8, 90, 24), 16, Color(0.95, 0.90, 0.80))
                _stat_labels[d["key"]] = l
                var icon := TextureRect.new()
                icon.name = "StatIcon"
                icon.texture = _ui_tex("icon_%s.png" % String(d["key"]))
                icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
                icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
                icon.position = Vector2(x, 9)
                icon.size = Vector2(22, 22)
                icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
                top.add_child(icon)
                var bar_bg := ColorRect.new()
                bar_bg.position = Vector2(x, 34)
                bar_bg.size = Vector2(104, 6)
                bar_bg.color = Color(0.16, 0.14, 0.12)
                bar_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
                top.add_child(bar_bg)
                var bar := ColorRect.new()
                bar.position = Vector2(x, 34)
                bar.size = Vector2(104, 6)
                bar.color = d["color"]
                bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
                top.add_child(bar)
                _stat_bars[d["key"]] = bar
        _day_label = _mk_label(top, "第 1 天 · 白昼", Rect2(510, 6, 236, 26), 18, Color(0.98, 0.90, 0.70), HORIZONTAL_ALIGNMENT_CENTER)
        _dial_label = _mk_label(top, "白昼 05:00", Rect2(760, 8, 170, 24), 15, Color(0.80, 0.86, 0.96), HORIZONTAL_ALIGNMENT_CENTER)
        _ring_control = _RingArc.new()
        _ring_control.name = "DialRing"
        _ring_control.position = Vector2(936, 4)
        _ring_control.size = Vector2(32, 32)
        _ring_control.mouse_filter = Control.MOUSE_FILTER_IGNORE
        top.add_child(_ring_control)
        _shiver_label = _mk_label(top, "", Rect2(510, 34, 236, 20), 14, Color(1.0, 0.55, 0.50), HORIZONTAL_ALIGNMENT_CENTER)
        _partner_avatar = TextureRect.new()
        _partner_avatar.name = "PartnerAvatar"
        _partner_avatar.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
        _partner_avatar.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
        _partner_avatar.position = Vector2(972, 4)
        _partner_avatar.size = Vector2(26, 26)
        _partner_avatar.mouse_filter = Control.MOUSE_FILTER_IGNORE
        top.add_child(_partner_avatar)
        # T-089：搭子名（自由命名优先，缺省=人设卡 display_name）；无预设时保持「搭子：…」原口径（s1_hud_test 精确断言不受影响）
        _partner_label = _mk_label(top, "搭子：跟随", Rect2(1002, 6, 262, 24), 15, Color(1.0, 0.82, 0.55), HORIZONTAL_ALIGNMENT_RIGHT)
        # T-089：言行通道诚实状态（persona 卡片未入 prompt → 「言行：待接」；接通后由 PersonaState 更新文案）
        _persona_status_label = _mk_label(top, "", Rect2(760, 34, 176, 20), 12, Color(0.72, 0.66, 0.55), HORIZONTAL_ALIGNMENT_LEFT)
        _lock_label = _mk_label(top, "锁定：—", Rect2(950, 28, 314, 22), 14, Color(1.0, 0.62, 0.55), HORIZONTAL_ALIGNMENT_RIGHT)
        _hint_label = _mk_label(top, KEY_HINTS, Rect2(0, 55, 1280, 26), 14, Color(0.86, 0.79, 0.64), HORIZONTAL_ALIGNMENT_CENTER)

func _build_hotbar() -> void:
        var n := InputMapLayer.HOTBAR.size()
        var slot_w := 68.0
        var gap := 6.0
        var total := n * slot_w + (n - 1) * gap
        var x0 := (1280.0 - total) * 0.5
        for i in n:
                var key: String = InputMapLayer.HOTBAR[i]
                var p := Panel.new()
                p.position = Vector2(x0 + i * (slot_w + gap), 652.0)
                p.size = Vector2(slot_w, 56.0)
                p.mouse_filter = Control.MOUSE_FILTER_IGNORE
                add_child(p)
                var name_l := _mk_label(p, "%d %s" % [i + 1, ResourceNames.hotbar_label(key)], Rect2(0, 5, slot_w, 22), 14, Color(0.92, 0.88, 0.78), HORIZONTAL_ALIGNMENT_CENTER)
                var cnt_l := _mk_label(p, "×0", Rect2(0, 28, slot_w - 6, 20), 13, Color(0.78, 0.74, 0.62), HORIZONTAL_ALIGNMENT_RIGHT)
                # WP9a：5 个材料键（wood/stone/grass/berry/flint）用 v2 白名单 256 图标；标签文案/槽数不变
                var icon_path := String(JintuArt.ICONS.get(key, ""))
                if icon_path != "":
                        var it := JintuArt.tex(icon_path)
                        if it != null:
                                var icon := TextureRect.new()
                                icon.name = "Icon"
                                icon.texture = it
                                icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
                                icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
                                icon.position = Vector2(4, 29)
                                icon.size = Vector2(24, 24)
                                icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
                                p.add_child(icon)
                _hotbar_slots.append({"panel": p, "name": name_l, "count": cnt_l, "key": key})
        _restyle_hotbar()

func _restyle_hotbar() -> void:
        for i in _hotbar_slots.size():
                var s: Dictionary = _hotbar_slots[i]
                var p: Panel = s["panel"]
                if i == _selected:
                        p.add_theme_stylebox_override("panel", _kit_style("slot_selected.png", KIT_SLOT_PM, KIT_SLOT_CM))
                else:
                        p.add_theme_stylebox_override("panel", _kit_style("slot_normal.png", KIT_SLOT_PM, KIT_SLOT_CM))

func _build_feedback() -> void:
        var bg := Panel.new()
        bg.position = Vector2(16, 606)
        bg.size = Vector2(1248, 36)
        bg.add_theme_stylebox_override("panel", _kit_style("panel.png", KIT_PANEL_PM, KIT_PANEL_CM))
        bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
        add_child(bg)
        _feedback_label = _mk_label(bg, "", Rect2(12, 5, 1224, 26), 16, Color(0.98, 0.93, 0.82))

func _process(_delta: float) -> void:
        _refresh_stats()
        _refresh_day()
        _refresh_partner()
        _refresh_hotbar_counts()
        _tick_toast()
        _refresh_s1d()

## S1-D：三个新显示块（建家引导一行条 / 夜袭横幅+交战血条 / 黎明受损清单弹窗）
func _build_s1d() -> void:
        # 建家引导一行条（顶部条下方，y=58）
        _guide_label = _mk_label(self, "", Rect2(16, 58, 1248, 24), 15, Color(0.98, 0.92, 0.78))
        # 夜袭横幅（屏幕上部居中）+ 交战血条（横幅下方）
        var banner_bg := Panel.new()
        banner_bg.name = "RaidBannerBg"
        banner_bg.position = Vector2(280, 90)
        banner_bg.size = Vector2(720, 44)
        banner_bg.add_theme_stylebox_override("panel", _kit_style("banner_warn.png", KIT_BANNER_PM, KIT_BANNER_CM))
        banner_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
        add_child(banner_bg)
        _raid_banner_label = _mk_label(self, "", Rect2(290, 96, 700, 34), 22, Color(1.0, 0.86, 0.62), HORIZONTAL_ALIGNMENT_CENTER)
        _raid_bars_label = _mk_label(self, "", Rect2(340, 132, 600, 60), 14, Color(1.0, 0.78, 0.70), HORIZONTAL_ALIGNMENT_CENTER)
        # 黎明受损清单弹窗（右侧，可点击修补 / 改序 / 追踪 / 搭子代修）
        _repair_bg = Panel.new()
        _repair_bg.position = Vector2(860, 150)
        _repair_bg.size = Vector2(404, 300)
        _repair_bg.add_theme_stylebox_override("panel", _kit_style("panel_inset.png", KIT_PANEL_PM, KIT_PANEL_CM))
        _repair_bg.mouse_filter = Control.MOUSE_FILTER_STOP
        _repair_bg.visible = false
        add_child(_repair_bg)
        _repair_label = _mk_label(_repair_bg, "", Rect2(10, 6, 384, 22), 14, Color(0.98, 0.92, 0.80))
        _repair_rows = VBoxContainer.new()
        _repair_rows.position = Vector2(10, 32)
        _repair_rows.size = Vector2(384, 220)
        _repair_rows.add_theme_constant_override("separation", 6)
        _repair_bg.add_child(_repair_rows)
        _repair_status = _mk_label(_repair_bg, "", Rect2(10, 258, 384, 32), 13, Color(0.95, 0.85, 0.66))
        _repair_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
        # 夜袭预警方向扇形（不透视实体；仅按方向角画屏幕边缘指示）
        _warn_sector = _WarnSector.new()
        _warn_sector.name = "WarnSector"
        _warn_sector.set_anchors_preset(Control.PRESET_FULL_RECT)
        _warn_sector.mouse_filter = Control.MOUSE_FILTER_IGNORE
        add_child(_warn_sector)

func _refresh_s1d() -> void:
        # 建家引导一行条
        if s1_base != null and is_instance_valid(s1_base):
                _guide_text = String((s1_base.guide_state() as Dictionary).get("text", ""))
        elif s1_base != null:
                _guide_text = String((s1_base.guide_state() as Dictionary).get("text", ""))
        if _guide_label != null and _guide_label.text != _guide_text:
                _guide_label.text = _guide_text
        # 夜袭横幅 + 交战血条
        if raid != null:
                var hs: Dictionary = raid.hud_state()
                _raid_banner_text = String(hs.get("banner", ""))
                _raid_bars = (hs.get("bars", []) as Array).duplicate(true)
        else:
                _raid_banner_text = ""
                _raid_bars = []
        if _raid_banner_label != null and _raid_banner_label.text != _raid_banner_text:
                _raid_banner_label.text = _raid_banner_text
        var bt := ""
        for b in _raid_bars:
                var bd: Dictionary = b
                var hp := float(bd.get("hp", 0.0))
                var hm := maxf(1.0, float(bd.get("hp_max", 1.0)))
                var segs := 10
                var fill := int(round(clampf(hp / hm, 0.0, 1.0) * float(segs)))
                bt += "%s  %s%s  %d/%d\n" % [String(bd.get("id", "")), "█".repeat(fill), "░".repeat(segs - fill), int(hp), int(hm)]
        if _raid_bars_label != null and _raid_bars_label.text != bt:
                _raid_bars_label.text = bt
        # 黎明受损清单：入夜后转白天（第一次白天帧）且当天未弹 → 弹一次
        var is_night := _dial_period == "night"
        var day := 1
        if event_v0 != null and is_instance_valid(event_v0):
                day = int(event_v0.day_index)
        if _s1d_was_night and not is_night and s1_base != null and _repair_day_shown != day:
                _repair_day_shown = day
                open_repair_panel(day)
        _s1d_was_night = is_night
        _sync_warn_sector()
        _sync_repair_state()
        if bool(_repair_panel.get("visible", false)):
                var items: Array = _repair_panel.get("items", [])
                if _repair_label != null:
                        _repair_label.text = "黎明受损清单（%d 件）" % items.size()
                _refresh_repair_rows()
                _refresh_repair_status()

## 黎明受损清单：按优先序 拒马/墙 > 营火 > 工作台 > 储物箱 > 行军床 > 门（表序，可改序）
func open_repair_panel(day: int) -> Dictionary:
        var items: Array = []
        if s1_base != null:
                for it in s1_base.repair_targets():
                        items.append((it as Dictionary).duplicate(true))
        _repair_panel = {"visible": not items.is_empty(), "items": items, "day": day}
        _repair_sel = clampi(_repair_sel, 0, maxi(0, items.size() - 1))
        if _repair_bg != null:
                _repair_bg.visible = not items.is_empty()
        if _repair_label != null:
                _repair_label.text = "黎明受损清单（%d 件）" % items.size()
        _rebuild_repair_rows()
        _refresh_repair_status()
        return _repair_panel.duplicate(true)

func close_repair_panel() -> void:
        _repair_panel["visible"] = false
        if _repair_bg != null:
                _repair_bg.visible = false

func _repair_panel_text() -> String:
        var items: Array = _repair_panel.get("items", [])
        if items.is_empty():
                return ""
        var lines: Array = ["黎明受损清单（%d 件）" % items.size()]
        for i in items.size():
                var it: Dictionary = items[i]
                var miss: Dictionary = it.get("missing", {})
                var mats: Array = []
                for k in miss.keys():
                        var kn: String = GameTables.get_shared().s1_item_name(String(k))
                        if kn == "":
                                kn = ResourceNames.display(String(k))
                        mats.append("%s×%d" % [kn, int(miss[k])])
                lines.append("%d. %s %s  hp %d/%d  缺：%s" % [i + 1, String(it.get("id", "")), String(it.get("name", "")), int(it.get("hp", 0.0)), int(it.get("hp_max", 0.0)), "、".join(mats) if not mats.is_empty() else "—"])
        lines.append("点击条目=修补（8s 引导）/ 改序 / [一键加入追踪]")
        return "\n".join(lines)

## 可点击改序：把受损清单第 idx 件上/下移（dir=-1 上移 / +1 下移）；仅 HUD 显示序 overlay，不回写 s1_base 排序表
func reorder_repair(idx: int, dir: int) -> Dictionary:
        var items: Array = _repair_panel.get("items", [])
        var j: int = idx + dir
        if idx < 0 or idx >= items.size() or j < 0 or j >= items.size():
                return {"ok": false, "items": _repair_panel.get("items", [])}
        var tmp: Variant = items[idx]
        items[idx] = items[j]
        items[j] = tmp
        _repair_panel["items"] = items
        _rebuild_repair_rows()
        return {"ok": true, "order": _repair_panel.get("items", [])}

## id 定位受损条目（-1 = 未找到）
func _repair_index_of(id: String) -> int:
        var items: Array = _repair_panel.get("items", [])
        for i in items.size():
                if String((items[i] as Dictionary).get("id", "")) == id:
                        return i
        return -1

## 点击条目修补：HUD 直接调 s1_base.start_repair(id, "player")；成功/失败反馈走 set_feedback
func click_repair(id: String) -> Dictionary:
        if s1_base == null or not is_instance_valid(s1_base):
                var r := {"ok": false, "reason": "no_base"}
                set_feedback("✖ 修补失败：未接入建筑系统")
                return r
        var r: Dictionary = s1_base.start_repair(id, "player")
        if bool(r.get("ok", false)):
                set_feedback("▶ " + String(r.get("text", "修补开始（8s 引导）")))
        else:
                set_feedback("✖ 修补失败：%s" % _repair_fail_reason(String(r.get("reason", ""))))
        _rebuild_repair_rows()
        return r

## id 上移/下移（dir=-1 上 / +1 下）
func move_repair(id: String, dir: int) -> Dictionary:
        var idx := _repair_index_of(id)
        if idx < 0:
                return {"ok": false, "reason": "not_found"}
        return reorder_repair(idx, dir)

## 材料一键加入追踪（接 S1-03：把该建筑配方加入 crafting 追踪 → 追踪区显示「还差 X」；满 5 条 → track_full）
func repair_track(bid: String) -> Dictionary:
        var kind := ""
        for it in _repair_panel.get("items", []):
                if String((it as Dictionary).get("id", "")) == bid:
                        kind = String((it as Dictionary).get("kind", ""))
                        break
        if crafting == null or kind == "":
                var r := {"ok": false, "reason": "no_target"}
                set_feedback("✖ 追踪失败：未找到条目或未接入合成系统")
                return r
        var r: Dictionary = crafting.track(kind)
        if bool(r.get("ok", false)):
                _repair_tracked_id = bid
                set_feedback("▶ 已加入追踪：%s" % String(r.get("id", kind)))
        else:
                set_feedback("✖ 追踪失败：%s" % String(r.get("reason", "")))
        _rebuild_repair_rows()
        return r

## track_repair = repair_track 的对外别名（测试/键盘接口统一入口）
func track_repair(id: String) -> Dictionary:
        return repair_track(id)

## 键盘选择接口：上下移动选中条目（dir=-1 上 / +1 下）
func select_repair(dir: int) -> Dictionary:
        var items: Array = _repair_panel.get("items", [])
        if items.is_empty():
                return {"ok": false, "reason": "empty"}
        _repair_sel = clampi(_repair_sel + dir, 0, items.size() - 1)
        _rebuild_repair_rows()
        return {"ok": true, "index": _repair_sel, "id": String((items[_repair_sel] as Dictionary).get("id", ""))}

## 键盘确认：修补当前选中条目
func activate_selected_repair() -> Dictionary:
        var items: Array = _repair_panel.get("items", [])
        if items.is_empty():
                return {"ok": false, "reason": "empty"}
        var id: String = String((items[_repair_sel] as Dictionary).get("id", ""))
        return click_repair(id)

## 键盘：移动当前选中条目改序
func move_selected_repair(dir: int) -> Dictionary:
        var items: Array = _repair_panel.get("items", [])
        if items.is_empty():
                return {"ok": false, "reason": "empty"}
        return move_repair(String((items[_repair_sel] as Dictionary).get("id", "")), dir)

## 搭子代修状态（main 侧接线：get_repair_job_state() → 本方法）；d={active,id,pos}
func set_partner_repair_state(d: Dictionary) -> void:
        _partner_repair = {
                "active": bool(d.get("active", false)),
                "id": String(d.get("id", "")),
                "pos": d.get("pos", null),
        }
        _refresh_repair_status()

## 受损清单可测状态快照
func get_repair_panel_state() -> Dictionary:
        return {
                "visible": bool(_repair_panel.get("visible", false)),
                "items": (_repair_panel.get("items", []) as Array).duplicate(true),
                "tracked_id": _repair_tracked_id,
                "selected": _repair_sel,
                "repairing": _repairing.duplicate(true),
                "partner_repair": _partner_repair.duplicate(true),
        }

## 夜袭预警方向扇形快照（不透视实体）：{active, deg, arc_deg, label}
func get_warn_sector() -> Dictionary:
        return _warn_state.duplicate(true)

func _repair_fail_reason(reason: String) -> String:
        match reason:
                "unknown": return "目标不存在"
                "full_hp": return "已完好"
                "busy": return "已有修补在进行"
                "need_material": return "材料不足"
        return reason if reason != "" else "未知原因"

func _repair_name(id: String) -> String:
        for it in _repair_panel.get("items", []):
                var d: Dictionary = it
                if String(d.get("id", "")) == id:
                        return String(d.get("name", ""))
        if s1_base != null and is_instance_valid(s1_base) and s1_base.buildings.has(id):
                var rec: Dictionary = s1_base.buildings[id]
                var kind: String = String(rec.get("kind", ""))
                return GameTables.get_shared().s1_building_name(kind)
        return id

func _repair_mats_text(it: Dictionary) -> String:
        var miss: Dictionary = it.get("missing", {})
        var mats: Array = []
        for k in miss.keys():
                var kn: String = GameTables.get_shared().s1_item_name(String(k))
                if kn == "":
                        kn = ResourceNames.display(String(k))
                mats.append("%s×%d" % [kn, int(miss[k])])
        return "、".join(mats) if not mats.is_empty() else "—"

func _sync_warn_sector() -> void:
        var active := false
        var deg := 0.0
        var label := ""
        var arc := GameTables.get_shared().raid_warn_arc_deg()
        if raid != null and is_instance_valid(raid):
                var wi: Dictionary = raid.warn_info()
                active = bool(wi.get("active", false))
                deg = float(wi.get("direction_deg", 0.0))
                label = String(wi.get("dir_label", ""))
        _warn_state = {"active": active, "deg": deg, "arc_deg": arc, "label": label}
        if _warn_sector != null:
                _warn_sector.set_state(_warn_state)

func _sync_repair_state() -> void:
        if s1_base != null and is_instance_valid(s1_base):
                _repairing = s1_base.repairing_info()
        else:
                _repairing = {"active": false, "id": "", "elapsed": 0.0, "seconds": 0.0}

func _rebuild_repair_rows() -> void:
        if _repair_rows == null:
                return
        for c in _repair_rows.get_children():
                c.queue_free()
        _repair_row_nodes.clear()
        var items: Array = _repair_panel.get("items", [])
        for i in items.size():
                var it: Dictionary = items[i]
                var id: String = String(it.get("id", ""))
                var row := Panel.new()
                row.custom_minimum_size = Vector2(384, 46)
                row.size = Vector2(384, 46)
                var tracked := id == _repair_tracked_id
                row.add_theme_stylebox_override("panel", _kit_style(
                        "slot_selected.png" if tracked else "slot_normal.png", KIT_SLOT_PM, KIT_SLOT_CM))
                row.mouse_filter = Control.MOUSE_FILTER_STOP
                _repair_rows.add_child(row)
                var info := "%s %s\n hp %d/%d  缺：%s" % [id, String(it.get("name", "")), int(it.get("hp", 0.0)), int(it.get("hp_max", 0.0)), _repair_mats_text(it)]
                var info_l := _mk_label(row, info, Rect2(8, 3, 196, 40), 12, Color(0.96, 0.92, 0.84))
                info_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
                var btn_repair := _mk_row_btn(row, "修补", Vector2(210, 12), Vector2(46, 22))
                btn_repair.pressed.connect(click_repair.bind(id))
                var btn_up := _mk_row_btn(row, "↑", Vector2(260, 12), Vector2(24, 22))
                btn_up.pressed.connect(move_repair.bind(id, -1))
                var btn_down := _mk_row_btn(row, "↓", Vector2(286, 12), Vector2(24, 22))
                btn_down.pressed.connect(move_repair.bind(id, 1))
                var btn_track := _mk_row_btn(row, "追踪", Vector2(312, 12), Vector2(34, 22))
                btn_track.pressed.connect(track_repair.bind(id))
                var btn_partner := _mk_row_btn(row, "代修", Vector2(350, 12), Vector2(30, 22))
                btn_partner.pressed.connect(_on_row_partner.bind(id))
                _repair_row_nodes.append({"row": row, "id": id})

func _mk_row_btn(parent: Node, text: String, pos: Vector2, sz: Vector2) -> Button:
        var b := Button.new()
        b.text = text
        b.position = pos
        b.size = sz
        b.focus_mode = Control.FOCUS_NONE
        b.add_theme_font_override("font", FONT)
        b.add_theme_font_size_override("font_size", 11)
        b.add_theme_color_override("font_color", Color(0.96, 0.92, 0.84))
        b.add_theme_stylebox_override("normal", _kit_style("btn_secondary_normal.png", KIT_BTN_PM, KIT_BTN_CM))
        b.add_theme_stylebox_override("hover", _kit_style("btn_secondary_hover.png", KIT_BTN_PM, KIT_BTN_CM))
        b.add_theme_stylebox_override("pressed", _kit_style("btn_secondary_pressed.png", KIT_BTN_PM, KIT_BTN_CM))
        b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
        parent.add_child(b)
        return b

func _on_row_partner(id: String) -> void:
        partner_repair_requested.emit(id)

func _refresh_repair_rows() -> void:
        # 行内容随 s1_base hp/缺料变化刷新（重建仅在改序/追踪/打开后调用，避免每帧排队）
        pass

func _refresh_repair_status() -> void:
        if _repair_status == null:
                return
        var txt := ""
        if bool(_partner_repair.get("active", false)):
                txt = "搭子代修中：%s" % _repair_name(String(_partner_repair.get("id", "")))
        elif bool(_repairing.get("active", false)):
                var secs := float(_repairing.get("seconds", 8.0))
                var el := float(_repairing.get("elapsed", 0.0))
                txt = "修补中 %s %.1f/%.1f s" % [_repair_name(String(_repairing.get("id", ""))), el, secs]
        _repair_status.text = txt

func get_raid_banner() -> String:
        return _raid_banner_text

func get_raid_bars() -> Array:
        return _raid_bars.duplicate(true)

func get_guide_text() -> String:
        return _guide_text

func get_repair_panel() -> Dictionary:
        return _repair_panel.duplicate(true)

## WP9 批 3 · S0-01/F-08：天数动态（第 N 天 · 白昼/夜晚）+ S1-A #7 表盘「时段 mm:ss」+ 进度环 + 天黑前 60 s 边缘压暗
func _refresh_day() -> void:
        var tbl := GameTables.get_shared()
        if event_v0 != null and is_instance_valid(event_v0):
                var day := int(event_v0.day_index)
                var dl := event_v0._daylight_s()
                var len_s := maxf(1.0, event_v0._day_len())
                var tod := event_v0.time_of_day()
                var is_night := tod >= dl
                _dial_period = "night" if is_night else "day"
                var period_word := tbl.visual_str(["hud", "time_period_night"], "夜晚") if is_night else tbl.visual_str(["hud", "time_period_day"], "白昼")
                _day_text = "第 %d 天 · %s" % [day, period_word]
                var rem := (dl - tod) if tod < dl else (len_s - tod)
                _dial_remaining_s = maxf(0.0, rem)
                var period_len := dl if tod < dl else maxf(1.0, len_s - dl)
                _ring_fraction = clampf(_dial_remaining_s / period_len, 0.0, 1.0)
                var mm := int(floor(_dial_remaining_s / 60.0))
                var ss := int(floor(_dial_remaining_s - float(mm) * 60.0))
                _dial_text = "%s %02d:%02d" % [period_word, mm, ss]
                _dial_color = tbl.visual_color_hex(["hud", "dial_color_night"], "#9FB0D8") if is_night else tbl.visual_color_hex(["hud", "dial_color_day"], "#F4E2B0")
                var ring_col := tbl.visual_color_hex(["hud", "ring_color_night"], "#7C8FC4") if is_night else tbl.visual_color_hex(["hud", "ring_color_day"], "#F0C878")
                _ring_control.ring_color = ring_col
                var pw := maxf(1.0, event_v0._pre_warn_s())
                var pre := clampf((tod - (dl - pw)) / pw, 0.0, 1.0) if tod < dl else 0.0
                _edge_dim_alpha = 0.72 * pre
        else:
                _day_text = "第 1 天 · 白昼"
                _dial_period = "day"
                _dial_remaining_s = 300.0
                _ring_fraction = 1.0
                _dial_text = "%s 05:00" % tbl.visual_str(["hud", "time_period_day"], "白昼")
                _dial_color = tbl.visual_color_hex(["hud", "dial_color_day"], "#F4E2B0")
                _ring_control.ring_color = tbl.visual_color_hex(["hud", "ring_color_day"], "#F0C878")
                _edge_dim_alpha = 0.0
        if _day_label.text != _day_text:
                _day_label.text = _day_text
        if _dial_label.text != _dial_text:
                _dial_label.text = _dial_text
        _dial_label.add_theme_color_override("font_color", _dial_color)
        _ring_control.fraction = _ring_fraction
        _ring_control.radius = tbl.visual_num(["hud", "ring_radius"], 14.0)
        _ring_control.width = tbl.visual_num(["hud", "ring_width"], 3.0)
        _ring_control.queue_redraw()
        for r in _edge_dims:
                var cr := r as ColorRect
                cr.color = Color(0.02, 0.015, 0.03, _edge_dim_alpha)

func _refresh_stats() -> void:
        if _player == null:
                return
        var st: Dictionary = _player.state
        var now := float(Time.get_ticks_msec()) / 1000.0
        for d in STAT_DEFS:
                var k: String = d["key"]
                var v := float(st.get(k, 0.0))
                var l: Label = _stat_labels[k]
                var txt := ""
                if k == "temp":
                        txt = "%s %.1f℃" % [d["label"], v]
                else:
                        txt = "%s %d" % [d["label"], int(round(v))]
                if l.text != txt:
                        l.text = txt
                var bar: ColorRect = _stat_bars[k]
                var ratio := clampf(v / float(d["max"]), 0.0, 1.0)
                bar.size.x = maxf(2.0, 104.0 * ratio)
                if k == "temp":
                        # WP9 批 3 · S0-02：<35℃ 体温条闪烁（青 ↔ 红，0.6 s 周期）；≥35℃ 恢复青色常亮
                        var base_col: Color = d["color"]
                        if v < temp_flash_below():
                                _temp_flash = true
                                _temp_flash_phase = fposmod(now / TEMP_FLASH_PERIOD_S, 1.0)
                                var kf := 0.5 + 0.5 * sin(_temp_flash_phase * TAU)
                                _temp_bar_color = base_col.lerp(TEMP_FLASH_COLOR, kf)
                        else:
                                _temp_flash = false
                                _temp_flash_phase = 0.0
                                _temp_bar_color = base_col
                        bar.color = _temp_bar_color
                        _refresh_shiver(v, now)

func _refresh_partner() -> void:
        if _partner == null:
                return
        var m := _partner.get_macro()
        ## S1-A #8：玩家可见文案不带内部宏 id 尾巴（原「跟随 (M_FOLLOW)」→「跟随」）
        # T-089：搭子名随预设变化（自由命名优先，缺省人设卡 display_name；未注入身份时保持「搭子」原口径）
        var who := _identity_name if _identity_name != "" else "搭子"
        var txt := "%s：%s" % [who, MACRO_SHORT.get(m, m)]
        if _partner_label.text != txt:
                _partner_label.text = txt

## S1-A #4：35℃ 失温一次性提示状态机
## armed：尚在阈值以上（或回升后重新武装）；active：本次失温刚提示；cooldown：冷却中，到期仍低于阈值可再提示
func _refresh_shiver(v: float, now_s: float) -> void:
        _shiver_cooldown_s = GameTables.get_shared().visual_num(["hud", "shiver_tip_cooldown_s"], 60.0)
        if v < temp_flash_below():
                if _shiver_armed:
                        _fire_shiver(now_s)
                elif now_s - _shiver_last_fire_s >= _shiver_cooldown_s:
                        _fire_shiver(now_s)
                else:
                        _shiver_tip_state = "cooldown"
        else:
                _shiver_armed = true
                _shiver_tip_state = "armed"
                _shiver_tip_text = ""
                if _shiver_label != null:
                        _shiver_label.text = ""

func _fire_shiver(now_s: float) -> void:
        _shiver_last_fire_s = now_s
        _shiver_armed = false
        _shiver_tip_count += 1
        _shiver_tip_text = GameTables.get_shared().visual_str(["hud", "shiver_tip_text"], "在发抖，快生火")
        _shiver_tip_state = "active"
        if _shiver_label != null:
                _shiver_label.text = _shiver_tip_text

func _refresh_hotbar_counts() -> void:
        for s in _hotbar_slots:
                var key: String = s["key"]
                var n := 0 if key == "empty" else int(_bag_ref.get(key, 0))
                var txt := "×%d" % n
                var cl: Label = s["count"]
                if cl.text != txt:
                        cl.text = txt

# ---------------------------------------------------------------- 外部接口

func set_feedback(text: String) -> void:
        _feedback_text = text
        if _feedback_label != null:
                _feedback_label.text = text

func get_feedback_text() -> String:
        return _feedback_text

func set_lock(target_id: String) -> void:
        if _lock_label == null:
                return
        if target_id == "":
                _lock_label.text = "锁定：—"
                return
        ## S1-A #8：锁定文案不裸内部 id；名词表查到显示名，查不到显示「已锁定」
        var disp := ResourceNames.entity_label(target_id, "")
        _lock_label.text = "锁定：%s" % (disp if disp != target_id else "已锁定")

func get_lock_text() -> String:
        return _lock_label.text if _lock_label != null else ""

func select_hotbar(idx: int) -> void:
        _selected = idx
        _restyle_hotbar()

func get_selected_hotbar() -> int:
        return _selected

func hotbar_label(key: String) -> String:
        return ResourceNames.hotbar_label(key)

func get_stat_text(key: String) -> String:
        return _stat_labels[key].text if _stat_labels.has(key) else ""

func get_hint_text() -> String:
        return _hint_label.text if _hint_label != null else ""

func get_partner_text() -> String:
        return _partner_label.text if _partner_label != null else ""

## T-089：搭子预设接线 —— 头像/人设名/言行状态随选择变化（PersonaState.apply_to_hud 调用；缺席/无图静默降级不崩）
func set_partner_identity(avatar_path: String, display_name: String, status_note: String) -> Dictionary:
        _identity_name = display_name
        _identity_avatar_path = avatar_path
        _identity_status = status_note
        var has_tex := false
        if _partner_avatar != null:
                var tex: Texture2D = JintuArt.tex(avatar_path) if avatar_path != "" else null
                _partner_avatar.texture = tex
                has_tex = tex != null
        if _persona_status_label != null:
                _persona_status_label.text = status_note
        _refresh_partner()
        return {"ok": true, "avatar_path": avatar_path, "has_tex": has_tex, "name": _identity_name, "status": _identity_status}

func get_partner_identity_state() -> Dictionary:
        return {
                "avatar_path": _identity_avatar_path,
                "has_tex": (_partner_avatar != null and _partner_avatar.texture != null),
                "name": _identity_name,
                "status": _identity_status,
        }

func get_hotbar_slot_count() -> int:
        return _hotbar_slots.size()

# ---------------------------------------------------------------- WP9 批 3 证据接口（S0-01/F-08/S0-02）

func get_day_text() -> String:
        return _day_text

func get_dial_text() -> String:
        return _dial_text

func get_dial_remaining_s() -> float:
        return _dial_remaining_s

func get_edge_dim_alpha() -> float:
        return _edge_dim_alpha

func get_stat_color(key: String) -> Color:
        for d in STAT_DEFS:
                if String(d["key"]) == key:
                        return d["color"]
        return Color.WHITE

func get_bar_color(key: String) -> Color:
        return (_stat_bars[key] as ColorRect).color if _stat_bars.has(key) else Color.WHITE

func get_temp_flash_state() -> Dictionary:
        return {"flashing": _temp_flash, "phase": snappedf(_temp_flash_phase, 0.001), "color": _temp_bar_color, "below": temp_flash_below()}

# ---------------------------------------------------------------- S1-A #4/#7/#8 证据接口

## S1-A #8：反馈行 toast（事件驱动；ms 后自动回落到当前反馈文案）
func show_toast(text: String, ms: int = 2500) -> void:
        _toast_text = text
        _toast_until_ms = Time.get_ticks_msec() + ms
        if _feedback_label != null:
                _feedback_label.text = text

func get_toast_text() -> String:
        return _toast_text

func _tick_toast() -> void:
        if _toast_until_ms < 0:
                return
        if Time.get_ticks_msec() >= _toast_until_ms:
                _toast_until_ms = -1
                _toast_text = ""
                if _feedback_label != null:
                        _feedback_label.text = _feedback_text

## S1-A #4：35℃ 失温提示计数 / 文案 / 状态（armed | active | cooldown）
func get_shiver_tip_count() -> int:
        return _shiver_tip_count

func get_shiver_tip_text() -> String:
        return _shiver_tip_text

func get_shiver_tip_state() -> String:
        return _shiver_tip_state

## S1-A #7：表盘时段（"day"/"night"）/ 表盘文字颜色 / 进度环占比 0..1
func get_dial_period() -> String:
        return _dial_period

func get_dial_color() -> Color:
        return _dial_color

func get_ring_fraction() -> float:
        return _ring_fraction

## S1-A #7：时段进度环（Control._draw 画弧；半径/线宽/颜色/占比读 s1_visual.json::hud）
class _RingArc extends Control:
        var radius: float = 14.0
        var width: float = 3.0
        var fraction: float = 1.0
        var ring_color: Color = Color(0.94, 0.78, 0.47)

        func _draw() -> void:
                var c := size / 2.0
                var bg := Color(ring_color, 0.18)
                draw_arc(c, radius, 0.0, TAU, 48, bg, width, true)
                if fraction > 0.0:
                        draw_arc(c, radius, -PI / 2.0, -PI / 2.0 + TAU * fraction, 48, ring_color, width, true)

## R-073：夜袭预警方向扇形（不透视实体；仅按 direction_deg 在屏幕边缘画楔形指示）
class _WarnSector extends Control:
        var _state: Dictionary = {"active": false, "deg": 0.0, "arc_deg": 56.0, "label": ""}

        func set_state(s: Dictionary) -> void:
                _state = s.duplicate(true)
                queue_redraw()

        func _draw() -> void:
                if not bool(_state.get("active", false)):
                        return
                var c := size / 2.0
                var outer := minf(size.x, size.y) * 0.5 - 14.0
                var inner := outer - 26.0
                var deg := float(_state.get("deg", 0.0))
                var arc := float(_state.get("arc_deg", 56.0))
                var a0 := deg_to_rad(deg - arc * 0.5)
                var a1 := deg_to_rad(deg + arc * 0.5)
                var col := Color(0.95, 0.40, 0.36, 0.82)
                var pts := PackedVector2Array()
                var steps := 18
                for i in range(steps + 1):
                        var a := lerpf(a0, a1, float(i) / float(steps))
                        pts.append(c + Vector2(cos(a), sin(a)) * outer)
                for i in range(steps, -1, -1):
                        var a := lerpf(a0, a1, float(i) / float(steps))
                        pts.append(c + Vector2(cos(a), sin(a)) * inner)
                draw_colored_polygon(pts, col)
                draw_arc(c, outer, a0, a1, steps, Color(1.0, 0.82, 0.55, 0.9), 2.0, true)