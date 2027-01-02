# -*- coding: utf-8 -*-
import os
from PIL import Image, ImageDraw

SRC = r"D:\Ashland_Full_20261230\档案室\06_美术素材\Gemini美术资产_20261229"
QA = r"D:\Ashland_Full_20261230\art\processed\20270102_s2_1_step1_assets_qa\contacts"
BG = (40, 36, 46, 255)
CELL = 190
files = sorted(f for f in os.listdir(SRC) if f.lower().endswith((".png", ".jpeg", ".jpg")))
cols = 5
rows = (len(files) + cols - 1) // cols
sheet = Image.new("RGBA", (cols * CELL, rows * (CELL + 30)), BG)
dr = ImageDraw.Draw(sheet)
for n, f in enumerate(files):
    try:
        im = Image.open(os.path.join(SRC, f)).convert("RGBA")
        im.thumbnail((CELL - 16, CELL - 16), Image.LANCZOS)
        x = (n % cols) * CELL + (CELL - im.width) // 2
        y = (n // cols) * (CELL + 30) + 16
        sheet.alpha_composite(im, (x, y))
        dr.text(((n % cols) * CELL + 4, (n // cols) * (CELL + 30) + 2), f[:30], fill=(255, 230, 120, 255))
    except Exception as e:
        print("ERR", f, e)
sheet.convert("RGB").save(os.path.join(QA, "source_boards_all.jpg"), quality=85)
print("boards", len(files))
