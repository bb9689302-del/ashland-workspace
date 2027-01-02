# -*- coding: utf-8 -*-
"""成品切片深底合成 QA 联系表。"""
import os, json
from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
QA = os.path.dirname(HERE)
ROOT = os.path.abspath(os.path.join(QA, "..", "..", ".."))
ROOT8 = os.path.join(ROOT, "art", "processed", "20261231_player_dir8")
m = json.load(open(os.path.join(ROOT8, "manifest.json"), encoding="utf-8"))
BG = (40, 36, 46, 255)
cols, H, rows = 4, 220, 2
sheet = Image.new("RGBA", (cols * 180, rows * (H + 40)), BG)
dr = ImageDraw.Draw(sheet)
for i, it in enumerate(m["items"]):
    im = Image.open(os.path.join(ROOT8, it["path"]))
    sc = H / it["h"]
    im = im.resize((max(1, int(it["w"] * sc)), H), Image.LANCZOS)
    sheet.alpha_composite(im, ((i % cols) * 180 + (180 - im.width) // 2, 30 + (i // cols) * (H + 40)))
    dr.text(((i % cols) * 180 + 8, 6 + (i // cols) * (H + 40)), f"{it['dir']} {it['w']}x{it['h']}", fill=(255, 230, 60, 255))
sheet.convert("RGB").save(os.path.join(QA, "final_slices_dark_bg.jpg"), quality=90)
print("ok")
