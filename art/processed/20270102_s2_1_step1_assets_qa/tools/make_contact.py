# -*- coding: utf-8 -*-
"""生成 intake 成品切片分组联系表（深灰紫底，便于 Read 自检）。"""
import json, os
from PIL import Image, ImageDraw

INTAKE = r"D:\Ashland_Full_20261230\art\processed\20261230_new_assets_intake"
QA = r"D:\Ashland_Full_20261230\art\processed\20270102_s2_1_step1_assets_qa\contacts"
os.makedirs(QA, exist_ok=True)
BG = (40, 36, 46, 255)

m = json.load(open(os.path.join(INTAKE, "manifest.json"), encoding="utf-8"))
groups = {}
for i in m["items"]:
    if not i.get("path"):
        continue
    fp = os.path.join(INTAKE, i["path"])
    if not os.path.exists(fp):
        continue
    key = (i["eco"], i["category"])
    groups.setdefault(key, []).append((i, fp))

CELL = 170
for (eco, cat), items in sorted(groups.items()):
    cols = 5
    rows = (len(items) + cols - 1) // cols
    sheet = Image.new("RGBA", (cols * CELL, rows * (CELL + 26)), BG)
    dr = ImageDraw.Draw(sheet)
    for n, (i, fp) in enumerate(items):
        im = Image.open(fp).convert("RGBA")
        im.thumbnail((CELL - 16, CELL - 16), Image.LANCZOS)
        x = (n % cols) * CELL + (CELL - im.width) // 2
        y = (n // cols) * (CELL + 26) + 14
        sheet.alpha_composite(im, (x, y))
        dr.text(((n % cols) * CELL + 4, (n // cols) * (CELL + 26) + 2),
                i["asset_id"].replace(f"{eco}_", ""), fill=(255, 230, 120, 255))
    out = os.path.join(QA, f"intake_{eco}_{cat}.jpg")
    sheet.convert("RGB").save(out, quality=88)
    print(out, len(items))
