#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""S0 数据分离收口（2026-12-23）· 把 scan_hardcode.py 的扫描结果整理成：
  1) project/qa/gates/S0_DATA_SEP_20261223/rescan.json   —— 步骤 0：HEAD(fe94303) 改码前重扫 + A/B/C 分类 + 与 backlog 对账
  2) project/config/hardcode_whitelist.json               —— 步骤 4：步骤 1–3 改码后的扫描生成白名单（{file,symbol,value,class,reason}）
用法：
  python project/qa/tools/build_data_sep_whitelist.py <head_scan.json> <after_scan.json> <rescan_out.json> <whitelist_out.json>
"""
import json
import os
import sys
import collections

CLASS_ENUM = ["ui", "engine", "tolerance", "presentation", "s1_deferred"]

# 每文件默认归类（class, reason）
FILE_CLASS = {
    "bridge/http_client.gd": ("engine", "HTTP 传输默认参数（轮询/排空/超时/JSON 浮点精度），非玩法数值，不在 GLM 表"),
    "bridge/model_gateway.gd": ("engine", "网关/状态包/提示词组装内部常量（对话节奏/裁剪/摘要长度，D5/D13 工程参数）"),
    "bridge/proc_manager.gd": ("engine", "D4 子进程监督：握手/心跳/健康超时/重拉上限/HASH 分块"),
    "bridge/schema_gate.gd": ("engine", "D6 网关校验器内部（PX_PER_M 对账与数值容差）"),
    "bridge/state_packet.gd": ("engine", "状态包 token 上限（D13 状态包 ≤140 token 固定键）"),
    "bridge/token_budget.gd": ("engine", "D13 token 预算切分/裁剪阈值"),
    "entities/base_entity.gd": ("engine", "实体基类角度/距离容差"),
    "entities/player.gd": ("presentation", "玩家绘制/动作槽文字/美术兜底常量（表现）；MARGIN 18=游玩区边界内缩与移动死区属容差"),
    "entities/partner.gd": ("presentation", "搭子绘制/气泡/沉默动作/美术兜底常量（表现）"),
    "entities/world_object.gd": ("presentation", "世界物件绘制/血条/标签表现常量"),
    "systems/ai_ops.gd": ("engine", "ai_ops 通道内部：ETA 估算/日志环形 256/气泡时长/输入容差（数值走 GameTables）"),
    "systems/aliveness.gd": ("s1_deferred", "S1 活性系统（s1_aliveness.json 工程侧缺省回退/节奏常量；S0 不启用，S1 再收口）"),
    "systems/bag_model.gd": ("engine", "背包模型内部（排序/查找容差；格数已读 s0_items.bag）"),
    "systems/crafting.gd": ("engine", "合成模型内部（读表缺键回退/浮点容差）"),
    "systems/death_manager.gd": ("engine", "死亡结算内部（面板时长/状态复位/浮点容差；规则数值读 s0_world.death_rules）"),
    "systems/dialogue_context.gd": ("engine", "D13 上下文窗 token 预算/轮次窗"),
    "systems/entity_api.gd": ("engine", "EntityAPI 世界换算基准：PX_PER_M 32 px/m、PLAY_RECT 游玩区、边界余量"),
    "systems/event_v0.gd": ("engine", "EventV0 危机事件机内部（冷却/阈值表值回退/时间容差；阈值读 event_v0.json）"),
    "systems/fallback_pool.gd": ("engine", "兜底池校验口径（每场景 ≥8 条 / 句长 10–20 字，pool_sentences.json 规范）"),
    "systems/game_tables.gd": ("engine", "GameTables 缺键回退默认值（= 当前表值；表缺键时兜底 + push_warning + missing_keys，不改 GLM 表）"),
    "systems/input_map.gd": ("engine", "输入层内部：按键 deadzone 0.2/悬停容差/动作槽计时与浮点格式"),
    "systems/jintu_actor_sprite.gd": ("presentation", "v2 sheet 播放器帧率/锚点/脚底偏移（表现）"),
    "systems/jintu_art.gd": ("presentation", "美术目标尺寸/脚底偏移/阴影表现常量"),
    "systems/outline_fx.gd": ("presentation", "S1-A #2 轮廓/AO 参数缺省回退与明度差口径（表现；数值读 s1_visual.json，pending_art 待豆包参数表）"),
    "ui/esc_menu.gd": ("ui", "S1-A #8 Esc 菜单布局/配色/字号（纯 UI）"),
    "systems/world_life.gd": ("engine", "S1-B #1/#2 世界活性驱动（日时钟→黎明再生排期/复活 + 刷怪补充器节拍）；数值读 s1_world.json / s1_raid.json / s1_world_runtime.json / s1_visual.json，本文件仅缺省回退（480/300/60 s、视口 1280×720 兜底）"),
    "systems/s1_base.gd": ("engine", "S1-D 建筑系统内部：网格吸附/拆返/修补/遮挡判定/储物箱/床/净化圈逻辑常量（数值读 s1_buildings.json + s1_buildings_runtime.json，本文件仅缺省回退与容差）"),
    "systems/raid_scheduler.gd": ("engine", "S1-D 夜袭调度内部：状态机节拍/血条段数/入口 tie-break/掉落逻辑常量（数值读 s1_raid.json + s1_buildings_runtime.json）"),
    "systems/watch_duty.gd": ("engine", "S1-D 守夜子系统内部：扫视/攻击冷却/4m 追击圈容差（数值读 s1_raid.json::watch + s1_buildings_runtime.json）"),
    "systems/event_bus_v1.gd": ("engine", "S1-D 事件总线 v1 内部：优先级比较/冷却/播报窗口回退（数值读 s1_mood.json::events_v1 + s1_buildings_runtime.json::bus，本文件仅缺省回退）"),
    "systems/mood_fx.gd": ("engine", "S1-D 表情切换内部：6 枚举最短显示窗口/危机抢占回退（数值读 s1_mood.json，本文件仅缺省回退与容差）"),
    "systems/sfx_player.gd": ("engine", "S1-D 收口音效占位：AudioStreamPlayer 池 2 / 最小 sfx 表回退 7 项（hum/alert_tone/cheer/low_tone/yawn/pain/raid_warn；真表读 s1_mood.json::moods[*].sfx + s1_raid.json；stream=null 不出声）"),
    "entities/partner_micro.gd": ("presentation", "S1-B #3 搭子自主微行为状态机（纯表现层，不碰资源）；间隔/时长/踱步上限/3 m 近身/权重全读 s1_world_runtime.json::partner_micro，本文件仅缺省回退与容差"),
    "systems/log_writer.gd": ("engine", "日志写入器：浮点格式化/毫秒换算（11 字段不变）"),
    "systems/map1_spawner.gd": ("engine", "MAP1c 撒点器内部：掩码格宽 4 px（= s0_map.json::walkmask_cell_px）/3x3 邻域 ±1 内缩/群系 RGB 最近邻分类/重试守卫；配额/权重/距离/种子/保底全部读 s0_map.json"),
    "systems/macro_runner.gd": ("engine", "宏执行器内部：缺键回退默认值（= 表值）/轨迹量化/浮点换算"),
    "systems/status_ticker.gd": ("engine", "StatusTicker 内部：tick 步进/浮点容差（数值读 s0_status.json）"),
    "systems/threat_ai.gd": ("engine", "腐犬 AI 内部：表值缺省回退/日志量化/容差（数值读 s0_threat.json + s0_status.movement）"),
    "systems/world.gd": ("engine", "世界层内部：布局坐标/日志量化/缺省回退（资源数值读 s0_resource_nodes.json）"),
    "ui/ai_ops_window.gd": ("ui", "AI 操作窗布局/配色/字号/行数（纯 UI）"),
    "ui/bag_ui.gd": ("ui", "背包界面布局/配色/字号（纯 UI）"),
    "ui/chat_input_ui.gd": ("ui", "D13a 聊天输入窗布局/配色/字号/提示时长/长度上限 50（纯 UI；GLM A-068-GLM）"),
    "ui/death_panel.gd": ("ui", "死亡面板布局/配色/字号（纯 UI）"),
    "ui/hover_outline.gd": ("ui", "悬停描边/指向线表现（纯 UI）"),
    "ui/hud.gd": ("ui", "HUD 布局/字号/配色/表盘节拍（纯 UI；阈值读表）"),
    "ui/model_config_ui.gd": ("ui", "Ark-A2 模型配置窗布局/配色/字号/面板坐标（纯 UI）"),
    "ui/preset_ui.gd": ("ui", "T-089 搭子预设界面布局/字号/配色（纯 UI；6 人设卡 + 7 形象卡 + 角色名输入）"),
    "systems/persona_state.gd": ("engine", "T-089 搭子预设状态：存档分节键/默认档回退/通道口径（persona/skin 真源在 persona.json 与 companion_skins.json，本文件仅容错回退）"),
    "systems/s2_tile_map.gd": ("engine", "T-093 E1 等距 TileMapLayer（48×24 iso）：tile_w/tile_h/logic_cell_px 缺省回退与空矩形判定 0.0（真值读 s2_tiles.json，本文件仅工程容错）"),
    "systems/iso_view.gd": ("engine", "T-093 E1 等距投影唯一真源（2:1）：tile_w/tile_h/cell_px 10.0 缺省回退 + to_render/to_logic 公式常量 1.0/0.5/2.0（渲染数学，非玩法数值；尺寸真值读 s2_tiles.json）"),
    "systems/iso_render.gd": ("presentation", "T-093 E1 等距渲染壳：扫描/重绘节流 0.2/0.1 s、文字层偏移与字号（与 player/partner/world_object 原 _draw 同值，纯表现）"),
    "systems/iso_visual_proto.gd": ("presentation", "T-095 visual target prototype（temp 表现层）：地表软混合/光照/后处理/AO/装饰节流与对齐常量（数值真值读 config/s2_visual_proto.json；纯表现，不改逻辑）"),
    "ui/night_overlay.gd": ("presentation", "夜色/严寒/暖光覆盖层视觉常量（渐隐时长/alpha/环数/音效；纯表现）"),
    "ui/token_ledger_ui.gd": ("ui", "Ark-A2 Token 流水窗布局/配色/字号/行上限/时间戳切分（纯 UI）"),
    "ui/wheel.gd": ("ui", "Q 轮盘几何/配色/扇区（纯 UI）"),
}

# (file, symbol) 覆盖：更具体的分类与理由
SYMBOL_OVERRIDE = {
    ("entities/partner.gd", "apply_wheel_choice()"): ("tolerance", "Q 轮盘 M_RETURN 回营停靠 28 px（手感容差，未入 GLM 表；与 executor_constants.HOME_STOP_PX 24 并存）"),
    ("entities/partner.gd", "direct_move_to"): ("tolerance", "direct_move_to 默认停靠 12 px（点地移动到位容差）"),
    ("entities/partner.gd", "_physics_process()"): ("tolerance", "跟随停靠滞回 2 px + 游玩区边界内缩 16 px（容差）"),
    ("entities/partner.gd", "macro_retarget()"): ("tolerance", "stop_px 缺省哨兵 -1（未指定停靠距离）"),
    ("entities/partner.gd", "set_macro"): ("tolerance", "set_macro stop_px 缺省哨兵 -1（<0 → 读表 home_stop_px()）"),
    ("entities/partner.gd", "is_slack_following()"): ("engine", "WP9.5 松弛态判定的 keep_override 关断哨兵 -1.0（不是玩法数值；松弛带 10/6/2.5 m 与吹哨 5000/3000/16 全读 s0_partner.json）"),
    ("entities/partner.gd", "_stop_px"): ("tolerance", "停靠距离缺省哨兵 -1（<0 → 读表 home_stop_px()）"),
    ("entities/player.gd", "MARGIN"): ("tolerance", "游玩区边界内缩 18 px（PLAY_RECT 夹紧余量）"),
    ("entities/player.gd", "_physics_process()"): ("tolerance", "移动死区 0.05/到位阈值 5 px/限长 1.0（容差）"),
    ("entities/player.gd", "_step()"): ("tolerance", "朝向死区 0.001（容差）"),
    ("systems/macro_runner.gd", "_start_detour()"): ("tolerance", "绕行向量配比 0.85/0.5 + 绕行借道停靠 12 px（容差）"),
    ("systems/macro_runner.gd", "_step_move()"): ("tolerance", "进度哨兵 -1.0 / 距离量化 0.01（容差）"),
    ("systems/macro_runner.gd", "_parse_atom()"): ("engine", "atom 解析哨兵 -1/0 + 判空（缺键回退走读表）"),
    ("systems/threat_ai.gd", "_draw()"): ("presentation", "腐犬预警红圈/脉动绘制表现常量"),
    ("systems/threat_ai.gd", "pulse"): ("presentation", "预警红圈脉动 0.5/90 ms（表现）"),
    ("systems/world.gd", "_draw()"): ("presentation", "世界物件血条/标签绘制表现常量"),
    ("systems/world.gd", "_spawn_layout()"): ("engine", "布局初始缺省 remaining/hp=0（s0_world.json 布局数值以坐标表为准）"),
    ("systems/world.gd", "campfire_place_radius_m()"): ("tolerance", "营火放置合法半径 8 m 缺省值（与 s0_world.placement.legal_rule 文字一致，未单独字段化）"),
    ("systems/world.gd", "apply_attack()"): ("tolerance", "apply_attack damage 缺省参数 30（调用方均显式传 partner_attack_damage()）"),
    ("systems/input_map.gd", "eat_sec"): ("engine", "eat_sec 缺省占位读表 GameTables.eat_seconds(berry)（真实进食时按物品再取表）"),
}

# 步骤 2–3 的 A / B 项（HEAD 扫描中应命中、改码后应消失）
A_ITEMS = [
    ("entities/player.gd", "SPEED", "220.0", "s0_status.json::movement.player_px_s（110；GLM 回执 57）"),
    ("entities/partner.gd", "SPEED", "200.0", "s0_status.json::movement.partner_px_s（110；GLM 回执 57）"),
    ("entities/partner.gd", "KEEP_PX", "2.5", "s0_partner.json::partner.follow_keep_m（2.5 m）"),
    ("entities/partner.gd", "_stop_px", "24.0", "s0_partner.json::partner.executor_constants.HOME_STOP_PX（24）"),
    ("entities/partner.gd", "<top>", "24.0", "s0_partner.json::partner.executor_constants.HOME_STOP_PX（set_macro 缺省参数 → 读表）"),
    ("entities/partner.gd", "apply_point_command()", "24.0", "s0_partner.json::partner.executor_constants.HOME_STOP_PX（24）"),
    ("entities/partner.gd", "apply_point_command()", "1.6", "s0_partner.json::partner.executor_constants.KEEP_M.attack（1.6）"),
    ("entities/partner.gd", "apply_point_command()", "1.4", "s0_partner.json::partner.executor_constants.KEEP_M.work（1.4）"),
    ("entities/partner.gd", "apply_wheel_choice()", "1.2", "s0_partner.json::partner.executor_constants.KEEP_M.feed（1.2）"),
    ("systems/macro_runner.gd", "FEED_MS", "1500", "s0_partner.json::partner.executor_constants.FEED_MS"),
    ("systems/macro_runner.gd", "HOLD_WAIT_MS", "300", "s0_partner.json::partner.executor_constants.HOLD_WAIT_MS"),
    ("systems/macro_runner.gd", "HOME_STOP_PX", "24.0", "s0_partner.json::partner.executor_constants.HOME_STOP_PX"),
    ("systems/macro_runner.gd", "DEFAULT_KEEP_M", "1.2", "s0_partner.json::partner.executor_constants.KEEP_M.feed（player→feed）"),
    ("systems/macro_runner.gd", "DEFAULT_KEEP_M", "1.4", "s0_partner.json::partner.executor_constants.KEEP_M.work（node→work）"),
    ("systems/macro_runner.gd", "DEFAULT_KEEP_M", "1.6", "s0_partner.json::partner.executor_constants.KEEP_M.attack（threat→attack）"),
    ("systems/macro_runner.gd", "CHASE_LIMIT_M", "8.0", "s0_partner.json::partner.chase_max_m"),
    ("systems/macro_runner.gd", "PICKUP_RADIUS_M", "2.0", "s0_resource_nodes.json::pickup_radius_m"),
    ("systems/world.gd", "PLACE_HALF_PX", "16.0", "s0_world.json::placement.outline_grid[0] × PX_PER_M / 2"),
    ("systems/input_map.gd", "PICKUP_RANGE_M", "2.0", "s0_resource_nodes.json::pickup_radius_m"),
    ("systems/input_map.gd", "eat_sec", "1.5", "s0_items.json::items.berry.eat_seconds（GameTables.eat_seconds(\"berry\") 占位初始化）"),
    ("ui/hud.gd", "TEMP_FLASH_BELOW", "35.0", "s0_status.json::temp.frostbite_below_c（GameTables.frostbite_below_c()）"),
    ("bridge/model_gateway.gd", "DEFAULT_BAG_CAP", "12", "s0_items.json::bag.bag_slots"),
    ("ui/night_overlay.gd", "PX_PER_M", "32.0", "EntityAPI.PX_PER_M（去重复定义）"),
]
B_ITEMS = [
    ("systems/macro_runner.gd", "BREAKER_MS", "5000", "s0_exec_rules.json::macro.breaker_ms（5000）"),
    ("systems/macro_runner.gd", "BLOCK_MS", "2000", "s0_exec_rules.json::macro.block_ms（2000）"),
    ("systems/macro_runner.gd", "DETOUR_MS", "600", "s0_exec_rules.json::macro.detour_ms（600）"),
    ("systems/macro_runner.gd", "DETOUR_PX", "96.0", "s0_exec_rules.json::tolerance.detour_px（96；容差选「进表」）"),
    ("systems/macro_runner.gd", "ARRIVE_EPS_PX", "4.0", "s0_exec_rules.json::tolerance.arrive_eps_px（4；容差选「进表」）"),
    ("systems/macro_runner.gd", "PROGRESS_EPS_PX", "3.0", "s0_exec_rules.json::tolerance.progress_eps_px（3；容差选「进表」）"),
    ("systems/macro_runner.gd", "MAX_ATTACKS", "20", "s0_exec_rules.json::macro.max_attacks（20）"),
    ("systems/threat_ai.gd", "STRIKE_GRACE_M", "0.6", "s0_exec_rules.json::threat.strike_grace_m（0.6）"),
]
# 代码进表但 HEAD 扫描未命中（单数字字面量不在扫描口径内）
B_UNSCANNED = [
    ("systems/macro_runner.gd", "NO_PROGRESS_LIMIT", "3", "s0_exec_rules.json::macro.no_progress_limit（3）；单数字面量不在扫描口径（浮点/≥2 位整数）内，故 HEAD 扫描未列出"),
]


def classify(f, sym):
    if (f, sym) in SYMBOL_OVERRIDE:
        return SYMBOL_OVERRIDE[(f, sym)]
    if f in FILE_CLASS:
        return FILE_CLASS[f]
    return ("engine", "其它工程内部常量")


def main():
    head_path, after_path, rescan_out, wl_out = sys.argv[1:5]
    head = json.load(open(head_path, encoding="utf-8"))
    after = json.load(open(after_path, encoding="utf-8"))

    a_set = set((f, s, v) for f, s, v, _ in A_ITEMS)
    b_set = set((f, s, v) for f, s, v, _ in B_ITEMS)

    items = []
    a_hits, b_hits, c_hits = [], [], []
    by_class = collections.Counter()
    per_file = collections.Counter()
    for it in head["items"]:
        f, s, v = it["file"], it["symbol"], it["literal"]
        per_file[f] += 1
        key = (f, s, v)
        if key in a_set:
            cls = "A"
            table = [t for ff, ss, vv, t in A_ITEMS if (ff, ss, vv) == key][0]
            a_hits.append({"file": f, "line": it["line"], "symbol": s, "value": v, "table": table})
        elif key in b_set:
            cls = "B"
            table = [t for ff, ss, vv, t in B_ITEMS if (ff, ss, vv) == key][0]
            b_hits.append({"file": f, "line": it["line"], "symbol": s, "value": v, "table": table})
        else:
            ccls, _ = classify(f, s)
            cls = "C:" + ccls
            by_class[ccls] += 1
            c_hits.append(cls)
        items.append({"file": f, "line": it["line"], "col": it["col"], "literal": v, "symbol": s, "class": cls, "whitelist_mark": bool(it.get("whitelist_mark", False))})

    pairs = set((it["file"], it["literal"]) for it in head["items"])
    rescan = {
        "schema_version": 1,
        "task": "S0 数据分离收口 · 步骤 0 重扫（HEAD fe94303 改码前）",
        "date": "2026-12-23",
        "scanner": "project/qa/tools/scan_hardcode.py",
        "scope": "project/godot/**/*.gd（排除 tests/）",
        "scan_basis": "HEAD fe94303（SPEED 落表已提交，代码尚未接表）",
        "scanner_caliber": "逐行去注释（首个不在字符串内的 #）；屏蔽字符串与 Color(/Vector2(/Rect2(/preload(/res:// 片段；数值字面量 = 浮点（含小数点）或 ≥2 位整数，前后不紧邻字母/数字/下划线/点；同行 # whitelist: 记 whitelist_mark",
        "files_scanned": head["files_scanned"],
        "hits": head["hits"],
        "distinct_file_literal": len(pairs),
        "summary": {
            "A_hits": len(a_hits),
            "B_hits": len(b_hits),
            "B_unscanned_in_HEAD_scan": len(B_UNSCANNED),
            "C_hits": len(c_hits),
            "C_by_class": dict(by_class),
            "per_file_hits": dict(sorted(per_file.items(), key=lambda kv: -kv[1])),
        },
        "reconciliation_with_backlog_audit56": [
            {"item": "bag_model 8/12 格", "audit56": "列为硬编码", "rescan": "已过期：bag_model 未出现在 A/B（读 s0_items.bag / world.bag_model.configure(tables.items_cfg)），HEAD 扫描仅剩排序/容差常量 → C", "verdict": "不改"},
            {"item": "crafting 0.8 s", "audit56": "列为硬编码", "rescan": "已过期：crafting.gd 无 0.8 命中（default_craft_seconds 已读 s0_recipes.json），HEAD 扫描命中均为容差/回退 → C", "verdict": "不改"},
            {"item": "eat 1.5 s", "audit56": "列为硬编码", "rescan": "已过期：input_map._start_eat 已读 GameTables.eat_seconds(item)；仅 var eat_sec 占位 1.5 仍为字面量 → 列 A（占位初始化改读表）", "verdict": "A 项（占位）"},
            {"item": "s0_actors.json 方案", "audit56": "新建 s0_actors.json", "rescan": "取消：GLM 回执 57 把 movement 落进 s0_status.json；B 类改新建 s0_exec_rules.json", "verdict": "取消"},
            {"item": "批 3 新出现项（night_overlay NIGHT_ALPHA/DUSK_FADE_S/SEVERE_*/SOUND_*、threat_ai STRIKE_GRACE_M 0.6、hud TEMP_FLASH_BELOW 35.0、death_manager）", "audit56": "未覆盖", "rescan": "night_overlay：PX_PER_M 32.0 → A（去重），其余 78 命中 → C(presentation)；threat_ai STRIKE_GRACE_M 0.6 → B（s0_exec_rules.threat）；hud TEMP_FLASH_BELOW 35.0 → A；death_manager 34 命中 → C(engine)", "verdict": "已归类"}
        ],
        "A": a_hits,
        "B": b_hits,
        "B_unscanned": [{"file": f, "symbol": s, "value": v, "note": n} for f, s, v, n in B_UNSCANNED],
        "items": items,
    }
    os.makedirs(os.path.dirname(rescan_out), exist_ok=True)
    json.dump(rescan, open(rescan_out, "w", encoding="utf-8"), ensure_ascii=False, indent=1)

    # ---------------- 白名单（after 扫描生成）
    entries = []
    seen = set()
    triples = 0
    for it in after["items"]:
        f, s, v = it["file"], it["symbol"], it["literal"]
        t = (f, s, v)
        if t in seen:
            continue
        seen.add(t)
        triples += 1
        cls, reason = classify(f, s)
        assert cls in CLASS_ENUM, cls
        entries.append({"file": f, "symbol": s, "value": v, "class": cls, "reason": reason})
    entries.sort(key=lambda e: (e["file"], e["symbol"], e["value"]))
    cls_count = collections.Counter(e["class"] for e in entries)
    file_count = collections.Counter(e["file"] for e in entries)
    wl = {
        "schema_version": 1,
        "task": "S0 数据分离收口 · 硬编码白名单（步骤 2–3 改码后由扫描生成；WP9.5 搭子行为改版后复扫重生成 2026-12-23；MAP1 有限地图 MAP1a–c 改码后复扫重生成 2026-12-23；T-089 搭子预设改码后复扫重生成 2026-12-28；T-090 P0 tile 切片后复扫重生成 2026-12-28；T-093 E1 2:1 等距渲染壳后复扫重生成 2026-12-29）",
        "date": "2026-12-29",
        "generated_by": "project/qa/tools/build_data_sep_whitelist.py（输入：project/qa/tools/scan_hardcode.py 扫描 project/godot/**/*.gd 排除 tests）",
        "scan_basis": "T-093 E1 2:1 等距渲染壳工作树（e2d492d 基座 + systems/iso_view.gd + systems/iso_render.gd + s2_tile_map.gd 改 iso-only + main/world/entity_api/player/hover_outline/threat_ai 渲染接线 + config/s2_tiles.json v2 iso + config/hardcode_whitelist.json；新增数值均为渲染数学/节流/文字层表现常量，玩法数值零改动）",
        "scanner_caliber": rescan["scanner_caliber"],
        "class_enum": CLASS_ENUM,
        "stats": {"files_scanned": after["files_scanned"], "hits": after["hits"], "entries": len(entries),
                  "by_class": dict(cls_count), "by_file": dict(sorted(file_count.items(), key=lambda kv: -kv[1]))},
        "entries": entries,
    }
    json.dump(wl, open(wl_out, "w", encoding="utf-8"), ensure_ascii=False, indent=1)
    print(json.dumps({"rescan": {"files": rescan["files_scanned"], "hits": rescan["hits"], "A": len(a_hits), "B": len(b_hits), "C": len(c_hits), "C_by_class": dict(by_class)},
                      "whitelist": {"hits": after["hits"], "entries": len(entries), "by_class": dict(cls_count)}}, ensure_ascii=False))


if __name__ == "__main__":
    main()