# -*- coding: utf-8 -*-
"""成品包 QA 联系表：props 按 eco×quality，decals 单列，深灰紫底。"""
import json, os
from PIL import Image, ImageDraw

ROOT = r"D:\Ashland_Full_20261230"
PKG = os.path.join(ROOT, r"art\processed\20270102_s2_1_step1_assets")
QA = os.path.join(ROOT, r"art\processed\20270102_s2_1_step1_assets_qa\contacts")
m = json.load(open(os.path.join(PKG, "manifest.json"), encoding="utf-8"))
BG = (40, 36, 46, 255)
CELL = 160

def sheet(items, out, cols=6):
    rows = (len(items) + cols - 1) // cols
    s = Image.new("RGBA", (cols * CELL, rows * (CELL + 26)), BG)
    d = ImageDraw.Draw(s)
    for n, it in enumerate(items):
        rel = it["path"].replace("res://", "")
        fp = os.path.join(ROOT, "project", "godot", rel)
        im = Image.open(fp).convert("RGBA")
        im.thumbnail((CELL - 16, CELL - 16), Image.LANCZOS)
        x = (n % cols) * CELL + (CELL - im.width) // 2
        y = (n // cols) * (CELL + 26) + 14
        s.alpha_composite(im, (x, y))
        d.text(((n % cols) * CELL + 4, (n // cols) * (CELL + 26) + 2),
               it["asset_id"][:24], fill=(255, 230, 120, 255))
    s.convert("RGB").save(os.path.join(QA, out), quality=88)
    print(out, len(items))

for eco in ("oa", "mu", "wl"):
    for q in ("final", "temp_candidate"):
        items = [p for p in m["props"] if p["eco"] == eco and p["quality_status"] == q]
        if items:
            sheet(items, f"pkg_props_{eco}_{q}.jpg")
sheet(m["decals"], "pkg_decals_oa.jpg")
