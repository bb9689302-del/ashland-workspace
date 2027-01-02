# -*- coding: utf-8 -*-
"""深灰紫底 QA 联系表：按源板分组拼贴 provisional 切件，标号便于逐张 Read 自检。"""
import os, glob, re
from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
INTAKE = os.path.dirname(HERE)
RAW = os.path.join(INTAKE, "slices", "_raw")
QA = os.path.join(INTAKE, "qa")
BG = (40, 36, 46, 255)
CELL = 220
COLS = 4
PAD = 10

groups = {}
for p in sorted(glob.glob(os.path.join(RAW, "*.png"))):
    stem = re.sub(r"_\d{2}\.png$", "", os.path.basename(p))
    groups.setdefault(stem, []).append(p)

for stem, files in groups.items():
    rows = (len(files) + COLS - 1) // COLS
    sheet = Image.new("RGBA", (COLS * CELL, rows * CELL), BG)
    draw = ImageDraw.Draw(sheet)
    for i, p in enumerate(files):
        im = Image.open(p).convert("RGBA")
        im.thumbnail((CELL - 2 * PAD, CELL - 2 * PAD - 18), Image.LANCZOS)
        x = (i % COLS) * CELL + (CELL - im.width) // 2
        y = (i // COLS) * CELL + 18 + (CELL - 18 - im.height) // 2
        sheet.alpha_composite(im, (x, y))
        draw.text(((i % COLS) * CELL + 8, (i // COLS) * CELL + 4),
                  f"{os.path.basename(p)}", fill=(255, 230, 60, 255))
    out = os.path.join(QA, f"contact_{stem}.jpg")
    sheet.convert("RGB").save(out, quality=88)
    print(out, len(files))
