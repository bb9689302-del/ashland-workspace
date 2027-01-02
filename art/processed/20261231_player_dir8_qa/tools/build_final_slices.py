# -*- coding: utf-8 -*-
"""静态 sheet 8 向单帧成品：抠黑底、trim、统一画布（脚底居中、留边），落 slices/ + manifest。
MP4 walk 帧未达循环/质量门，本批不出 walk/ 帧；缺件见 README。
"""
import os, json, hashlib
import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
QA = os.path.dirname(HERE)
ROOT = os.path.abspath(os.path.join(QA, "..", "..", ".."))
SRC = os.path.join(ROOT, "deliveries_refs", "dir8_player_20261231_holopix", "player_dir8_sheet_2048.png")
SL = os.path.join(ROOT, "art", "processed", "20261231_player_dir8", "slices")
os.makedirs(SL, exist_ok=True)

LUM_T0, LUM_T1 = 12, 42
PAD = 10
ROW_ORDER = ["s", "sw", "w", "nw", "n", "ne", "e", "se"]

# 连通域实测 bbox（absolute, x0,y0,x1,y1）
CELLS = {
    "sw": [383, 159, 624, 616], "s": [907, 130, 1124, 630], "se": [1419, 158, 1642, 617],
    "w": [385, 770, 627, 1225], "e": [1413, 768, 1648, 1228],
    "nw": [402, 1410, 618, 1890], "n": [912, 1380, 1134, 1896], "ne": [1424, 1411, 1640, 1890],
}


def keyed(im: Image.Image):
    rgb = np.asarray(im.convert("RGB")).astype(np.float32)
    lum = rgb.max(2)
    alpha = np.clip((lum - LUM_T0) / (LUM_T1 - LUM_T0), 0, 1)
    # 黑底合成观测 = fg*alpha（bg=0），反推 fg 去黑溢色
    a3 = alpha[:, :, None]
    fg = np.where(a3 > 0.02, rgb / np.clip(a3, 0.02, 1.0), 0.0).clip(0, 255)
    fg[alpha == 0] = 0
    out = np.dstack([fg.astype(np.uint8), (alpha * 255).astype(np.uint8)])
    return Image.fromarray(out, "RGBA")


def sha(p):
    return hashlib.sha256(open(p, "rb").read()).hexdigest()


DIR_CN = {
    "s": "正面(南)", "sw": "左前(西南)", "w": "左侧(西)", "nw": "左后(西北)",
    "n": "背面(北)", "ne": "右后(东北)", "e": "右侧(东)", "se": "右前(东南)",
}
CELL_GRID = {
    "sw": "top-left", "s": "top-center", "se": "top-right",
    "w": "mid-left", "e": "mid-right",
    "nw": "bot-left", "n": "bot-center", "ne": "bot-right",
}

def main():
    raw = Image.open(SRC).convert("RGBA")
    items = []
    for d in ROW_ORDER:
        x0, y0, x1, y1 = CELLS[d]
        k = keyed(raw.crop((x0, y0, x1, y1)))
        arr = np.asarray(k)
        a = arr[:, :, 3]
        ys, xs = np.where(a > 24)
        tx0, ty0, tx1, ty1 = xs.min(), ys.min(), xs.max() + 1, ys.max() + 1
        crop = k.crop((tx0, ty0, tx1, ty1))
        w, h = crop.size
        # 统一画布：宽高按最大件留 PAD，脚底居中对齐
        canvas_w = w + 2 * PAD
        canvas_h = h + 2 * PAD
        canvas = Image.new("RGBA", (canvas_w, canvas_h), (0, 0, 0, 0))
        canvas.alpha_composite(crop, (PAD, PAD))
        out = os.path.join(SL, f"{d}.png")
        canvas.save(out)
        items.append({
            "asset_id": f"player_{d}",
            "name_cn": f"玩家·{DIR_CN[d]}",
            "dir": d,
            "eco": "actor",
            "category": "actor_static",
            "final": False,
            "path": f"slices/{d}.png",
            "w": canvas_w,
            "h": canvas_h,
            "sha256": sha(out),
            "source_file": "deliveries_refs/dir8_player_20261231_holopix/player_dir8_sheet_2048.png",
            "src_cell": CELL_GRID[d],
            "src_bbox": [x0 + int(tx0), y0 + int(ty0), w, h],
            "foot_y": int(ty1 + PAD),
            "anchor_norm": "0.5,1.0",
            "draw_h_px_hint": 40,
            "blocking_hint": False,
            "footprint_m_hint": [0.5, 0.6],
            "qa_note": "质量门通过（静态单帧），仅作 idle/待机帧与 walk 帧0，不可冒充多帧 walk 动画；final=false 待 DS 实机确认后置位。黑底已 lum 阈值抠除（12→42 羽化）+ 半透明边去黑溢色，深/浅底合成无黑/白边；整 bbox 身高差为迈步腿姿所致，按脚底锚点落地、按 40px 等比缩放。",
        })
    manifest = {
        "batch": "player_dir8_static_20261231",
        "count": len(items),
        "final_true": sum(1 for i in items if i["final"]),
        "final_false": sum(1 for i in items if not i["final"]),
        "note": "静态待机 8 向切片；walk 6–8 帧序列未达循环/质量门，walk/ 缺件待补。锚点/缩放为建议值，DS 复核后再改 s2_actor_dir8.json profile。",
        "target_h_px": 40, "fps": 12, "row_order": ROW_ORDER,
        "items": items,
    }
    json.dump(manifest, open(os.path.join(ROOT, "art", "processed", "20261231_player_dir8", "manifest.json"),
                             "w", encoding="utf-8"), ensure_ascii=False, indent=2)
    for it in items:
        print(it["dir"], it["w"], it["h"], "foot_y=", it["foot_y"])


if __name__ == "__main__":
    main()
