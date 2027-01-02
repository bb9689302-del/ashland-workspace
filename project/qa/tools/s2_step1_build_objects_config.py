# -*- coding: utf-8 -*-
"""S2.1 步1 · 由美术 manifest 生成 s2_world_objects.json（DS 线，数据分离）。

规则（换算口径写进 config，代码零业务数值）：
- target_h 区间中值（如 56-72 -> 64）；scale = 中值 / height_px（源图像素高）
- 屏幕宽 = w * scale；footprint 宽(m) = 屏幕宽 / px_per_m；深(m) = 屏幕高*0.6 / px_per_m
- blocking 件：宽 >=0.8m、深 >=0.5m；宽上限 1.8m、深上限 1.0m（保格网可走）
- 非阻挡 prop：宽上限 1.2m、深上限 0.8m；decal 不注册 footprint，纯视觉层
- hit_shape 半径 = footprint 半径 + 0.25m（点选命中 ≠ 物理碰撞，可证分离）
落点由运行时 S2WorldObjects 按格网规则自动分配（eco 匹配 / land / reachable / keepout），
本脚本只产物件定义，不硬编码格坐标。
"""
import json, os, re, statistics

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
MANIFEST = os.path.join(ROOT, "art", "processed", "20270102_s2_1_step1_assets", "manifest.json")
GRID_CFG = os.path.join(ROOT, "project", "config", "s2_world_grid.json")
OUT_CFG = os.path.join(ROOT, "project", "config", "s2_world_objects.json")

PX_PER_M = 32.0
W_MAX_B, D_MAX_B = 1.8, 1.0      # blocking footprint 上限
W_MAX_N, D_MAX_N = 1.2, 0.8      # non-blocking prop 上限
W_MIN_B, D_MIN_B = 0.8, 0.5       # blocking 下限


def mid_target(th: str) -> float:
    a, b = th.split("-")
    return (int(a) + int(b)) / 2.0


def footprint(x: dict) -> tuple:
    m = mid_target(x["target_h"])
    scale = m / float(x["height_px"])
    sw = float(x["w"]) * scale
    sh = m
    wm = sw / PX_PER_M
    dm = sh * 0.6 / PX_PER_M
    blocking = bool(x["blocking"])
    if blocking:
        wm = max(wm, W_MIN_B); dm = max(dm, D_MIN_B)
        wm = min(wm, W_MAX_B); dm = min(dm, D_MAX_B)
    else:
        wm = min(wm, W_MAX_N); dm = min(dm, D_MAX_N)
    return round(wm, 2), round(dm, 2)


def hit_radius(wm: float, dm: float, decal: bool) -> float:
    if decal:
        return 0.0  # decal 纯视觉层，不可点选
    return round(max(max(wm, dm) / 2.0 + 0.25, 0.4), 2)


def main() -> None:
    man = json.load(open(MANIFEST, encoding="utf-8"))
    grid = json.load(open(GRID_CFG, encoding="utf-8"))
    px = float(grid.get("px_per_m", PX_PER_M))

    objects = {}
    stats = {"props": 0, "decals": 0, "blocking": 0, "final": 0, "temp": 0}

    for section, category in (("props", "prop"), ("decals", "decal")):
        for x in man[section]:
            wm, dm = footprint(x)
            decal = category == "decal"
            radius = hit_radius(wm, dm, decal)
            blocking = bool(x["blocking"]) and not decal
            aid = x["asset_id"]
            objects[aid] = {
                "eco": x["eco"],
                "category": category,
                "blocking": blocking,
                "footprint_m": [wm, dm],
                "hit_shape_m": {"radius": radius},
                "anchor": [0.5, 1.0],
                "art": x["path"],
                "quality_status": x["quality_status"],
                "placeholder": False,
                "label": x.get("qa_note", ""),
                "target_h_mid": mid_target(x["target_h"]),
                "source_ref": x.get("source_ref", ""),
                "sha256": x.get("sha256", ""),
                "auto_place": True,
                "fx_hook": None,
            }
            stats[section] += 1
            if blocking:
                stats["blocking"] += 1
            if x["quality_status"] == "final":
                stats["final"] += 1
            else:
                stats["temp"] += 1

    # wl 生态暂无真 props：保留两件明确标注的占位（不冒充真帧）
    objects["wl_rust_wreck"] = {
        "eco": "wl", "category": "prop", "blocking": True,
        "footprint_m": [1.2, 1.0], "hit_shape_m": {"radius": 0.9},
        "anchor": [0.5, 1.0], "art": "", "quality_status": "placeholder",
        "placeholder": True, "label": "锈铁残骸(wl 占位)", "target_h_mid": 1.4,
        "source_ref": "", "sha256": "", "auto_place": True, "fx_hook": None,
    }
    objects["wl_charcoal_rock"] = {
        "eco": "wl", "category": "prop", "blocking": True,
        "footprint_m": [0.9, 0.9], "hit_shape_m": {"radius": 0.7},
        "anchor": [0.5, 1.0], "art": "", "quality_status": "placeholder",
        "placeholder": True, "label": "焦壳岩(wl 占位)", "target_h_mid": 0.8,
        "source_ref": "", "sha256": "", "auto_place": True, "fx_hook": None,
    }

    cfg = {
        "schema_version": 2,
        "stage": "S2.1 step1",
        "status": "draft_pending_host_approval",
        "note": "物件定义：footprint_m=碰撞占地（挡人挡怪），hit_shape_m=点选命中半径（可不等大）；"
                "anchor=脚底锚点=碰撞锚点=排序锚点。props/decals 来自美术 manifest 20270102；"
                "ground 三生态仍缺，地表保持占位色块（见 s2_world_grid.json）。",
        "anchor": {
            "feet_is_collision_is_sort": True,
            "origin": "物件节点原点即脚底；Sprite 脚底对齐原点，碰撞体与 Y-Sort 排序都取脚底，禁手写 z_index",
        },
        "placement_rule": {
            "px_per_m": px,
            "footprint_rule": "target_h 区间中值/height_px 得缩放；宽(m)=w*scale/px_per_m；深(m)=屏高*0.6/px_per_m；"
                              "blocking 宽>=0.8 深>=0.5，宽<=1.8 深<=1.0；非阻挡宽<=1.2 深<=0.8；"
                              "hit 半径=footprint 半径+0.25m(>=0.4)，点选命中与物理碰撞分离。",
            "auto_allocate": "blocking 优先，按 eco 匹配 + walk=land + reachable + keepout 分配；"
                             "非阻挡 prop 与 decal 落同 eco land；decal 不注册 footprint，纯视觉层。",
        },
        "objects": objects,
        "placements": [],
    }

    os.makedirs(os.path.dirname(OUT_CFG), exist_ok=True)
    with open(OUT_CFG, "w", encoding="utf-8") as f:
        json.dump(cfg, f, ensure_ascii=False, indent=2)

    print(json.dumps({"written": OUT_CFG, "stats": stats, "objects": len(objects)}, ensure_ascii=False))


if __name__ == "__main__":
    main()
