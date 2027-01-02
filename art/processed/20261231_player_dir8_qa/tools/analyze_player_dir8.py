# -*- coding: utf-8 -*-
"""玩家八向 sheet 验收：bbox 测量 / 方向标注联系表 / 黑底抠底试验 / 脚底基线对照。
只读源 PNG；产物落 20261231_player_dir8_qa。方向映射结论在脚本后人工复核。
"""
import os, json, hashlib
import numpy as np
from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
QA = os.path.dirname(HERE)
ROOT = os.path.abspath(os.path.join(QA, "..", "..", ".."))
SRC = os.path.join(ROOT, "deliveries_refs", "dir8_player_20261231_holopix", "player_dir8_sheet_2048.png")
OUT_SL = os.path.join(ROOT, "art", "processed", "20261231_player_dir8", "slices")
os.makedirs(OUT_SL, exist_ok=True)

# 连通域实测 bbox（2048 原图像素）；方向映射待人工目检复核
CELLS = [
    {"slot": "top-left", "box": [383, 159, 624, 616], "dir": "sw"},
    {"slot": "top-center", "box": [907, 130, 1124, 630], "dir": "s"},
    {"slot": "top-right", "box": [1419, 158, 1642, 617], "dir": "se"},
    {"slot": "mid-left", "box": [385, 770, 627, 1225], "dir": "w"},
    {"slot": "mid-right", "box": [1413, 768, 1648, 1228], "dir": "e"},
    {"slot": "bot-left", "box": [402, 1410, 618, 1890], "dir": "nw"},
    {"slot": "bot-center", "box": [912, 1380, 1134, 1896], "dir": "n"},
    {"slot": "bot-right", "box": [1424, 1411, 1640, 1890], "dir": "ne"},
]

LUM_T0, LUM_T1 = 12, 42
BG = (40, 36, 46, 255)


def keyed(im: Image.Image):
    """黑底抠除：低亮像素转透明，中段羽化；半透明边按 fg=观测/alpha 去黑溢色。"""
    rgb = np.asarray(im.convert("RGB")).astype(np.float32)
    lum = rgb.max(2)
    alpha = np.clip((lum - LUM_T0) / (LUM_T1 - LUM_T0), 0, 1)
    a3 = alpha[:, :, None]
    fg = np.where(a3 > 0.02, rgb / np.clip(a3, 0.02, 1.0), 0.0).clip(0, 255)
    fg[alpha == 0] = 0
    out = np.dstack([fg.astype(np.uint8), (alpha * 255).astype(np.uint8)])
    return Image.fromarray(out, "RGBA")


def tight(arr, box):
    x0, y0, x1, y1 = box
    a = arr[y0:y1, x0:x1, 3]
    ys, xs = np.where(a > 24)
    if len(xs) == 0:
        return None
    return (x0 + int(xs.min()), y0 + int(ys.min()), x0 + int(xs.max()) + 1, y0 + int(ys.max()) + 1)


def main():
    raw = Image.open(SRC).convert("RGBA"); raw.load()
    sheet = np.asarray(raw)
    print("sheet mode/size:", raw.mode, raw.size, "alpha unique:", np.unique(sheet[:, :, 3])[:5])

    rows = []
    for c in CELLS:
        x0, y0, x1, y1 = c["box"]
        k = keyed(raw.crop((x0, y0, x1, y1)))
        arr = np.asarray(k)
        tb = tight(arr, (0, 0, x1 - x0, y1 - y0))
        if tb is None:
            rows.append({**c, "note": "empty"}); continue
        tx0, ty0, tx1, ty1 = tb
        ax0, ay0, ax1, ay1 = x0 + tx0, y0 + ty0, x0 + tx1, y0 + ty1
        h, w = ay1 - ay0, ax1 - ax0
        sub = arr[ty0:ty1, tx0:tx1]
        opaque = sub[sub[:, :, 3] > 24]
        mean_rgb = opaque[:, :3].mean(0).round(1).tolist() if len(opaque) else [0, 0, 0]
        rows.append({
            "slot": c["slot"], "dir": c["dir"], "bbox": [ax0, ay0, ax1 - ax0, ay1 - ay0],
            "box": [ax0, ay0, ax1, ay1],
            "w": w, "h": h, "foot_y": ay1, "top_y": ay0, "mean_rgb": mean_rgb,
            "alpha0_frac": round(float((arr[:, :, 3] == 0).mean()), 3),
        })

    # 标注联系表（深底合成）
    lab = Image.new("RGBA", raw.size, BG)
    lab.alpha_composite(raw)
    d = ImageDraw.Draw(lab)
    for r in rows:
        if "bbox" not in r: continue
        x0, y0, w, h = r["bbox"]
        d.rectangle([x0, y0, x0 + w, y0 + h], outline=(80, 255, 120, 255), width=4)
        d.text((x0 + 6, y0 + 4), f"{r['dir']} {r['slot']}", fill=(255, 230, 60, 255))
    lab.convert("RGB").save(os.path.join(QA, "sheet_labeled.jpg"), quality=88)

    # 深底抠底合成
    comp = Image.new("RGBA", raw.size, BG)
    for r in rows:
        if "box" not in r: continue
        x0, y0, x1, y1 = r["box"]
        k = keyed(raw.crop((x0, y0, x1, y1)))
        comp.alpha_composite(k, (x0, y0))
    comp.convert("RGB").save(os.path.join(QA, "keyed_dark_bg.jpg"), quality=88)

    # 单格抠底件（透明 PNG 暂存 qa/cells）
    cell_dir = os.path.join(QA, "cells")
    os.makedirs(cell_dir, exist_ok=True)

    # 脚底基线对照：按脚底线对齐、统一缩放到高 200px
    H = 200
    sheet2 = Image.new("RGBA", (len(rows) * 180, H + 60), BG)
    d2 = ImageDraw.Draw(sheet2)
    for i, r in enumerate(rows):
        if "box" not in r: continue
        x0, y0, x1, y1 = r["box"]
        k = keyed(raw.crop((x0, y0, x1, y1)))
        k.save(os.path.join(cell_dir, f"{r['dir']}.png"))
        scale = H / r["h"]
        k = k.resize((max(1, int(r["w"] * scale)), H), Image.LANCZOS)
        sheet2.alpha_composite(k, (i * 180 + (180 - k.width) // 2, 30))
        d2.text((i * 180 + 8, 6), f"{r['dir']} h={r['h']} w={r['w']}", fill=(255, 230, 60, 255))
    sheet2.convert("RGB").save(os.path.join(QA, "baseline_compare.jpg"), quality=88)

    json.dump({"cells": rows}, open(os.path.join(QA, "sheet_stats.json"), "w", encoding="utf-8"),
              ensure_ascii=False, indent=2)
    for r in rows:
        print(r["dir"], r["slot"], "bbox=", r.get("bbox"), "h=", r.get("h"), "w=", r.get("w"),
              "foot_y=", r.get("foot_y"), "mean=", r.get("mean_rgb"))


if __name__ == "__main__":
    main()
