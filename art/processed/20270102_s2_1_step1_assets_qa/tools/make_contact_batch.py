# -*- coding: utf-8 -*-
"""12-29 batch_a_camp 与 cuts 实验切件联系表。"""
import json, os
from PIL import Image, ImageDraw

BASE = r"D:\Ashland_Full_20261230\art\processed\20261230_gemini_iso_slices"
QA = r"D:\Ashland_Full_20261230\art\processed\20270102_s2_1_step1_assets_qa\contacts"
os.makedirs(QA, exist_ok=True)
BG = (40, 36, 46, 255)
CELL = 170

# batch_a
m = json.load(open(os.path.join(BASE, "batch_a_camp", "batch_a_camp.json"), encoding="utf-8"))
items = m["items"]
cols = 5
rows = (len(items) + cols - 1) // cols
sheet = Image.new("RGBA", (cols * CELL, rows * (CELL + 26)), BG)
dr = ImageDraw.Draw(sheet)
for n, i in enumerate(items):
    fp = os.path.join(BASE, "batch_a_camp", i["named_file"])
    if not os.path.exists(fp):
        continue
    im = Image.open(fp).convert("RGBA")
    im.thumbnail((CELL - 16, CELL - 16), Image.LANCZOS)
    x = (n % cols) * CELL + (CELL - im.width) // 2
    y = (n // cols) * (CELL + 26) + 14
    sheet.alpha_composite(im, (x, y))
    dr.text(((n % cols) * CELL + 4, (n // cols) * (CELL + 26) + 2),
            i["asset_id"][:26], fill=(255, 230, 120, 255))
sheet.convert("RGB").save(os.path.join(QA, "batch_a_camp.jpg"), quality=88)
print("batch_a", len(items))

# cuts 实验
cuts = sorted(os.listdir(os.path.join(BASE, "cuts")))
cuts = [f for f in cuts if f.endswith(".png")]
rows = (len(cuts) + cols - 1) // cols
sheet2 = Image.new("RGBA", (cols * CELL, rows * (CELL + 26)), BG)
dr2 = ImageDraw.Draw(sheet2)
for n, f in enumerate(cuts):
    fp = os.path.join(BASE, "cuts", f)
    im = Image.open(fp).convert("RGBA")
    im.thumbnail((CELL - 16, CELL - 16), Image.LANCZOS)
    x = (n % cols) * CELL + (CELL - im.width) // 2
    y = (n // cols) * (CELL + 26) + 14
    sheet2.alpha_composite(im, (x, y))
    dr2.text(((n % cols) * CELL + 4, (n // cols) * (CELL + 26) + 2), f[:24], fill=(255, 230, 120, 255))
sheet2.convert("RGB").save(os.path.join(QA, "cuts_exp.jpg"), quality=88)
print("cuts", len(cuts))
