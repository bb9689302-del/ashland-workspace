# -*- coding: utf-8 -*-
"""把切件合成到深灰紫底上出联系表，专门检查透明边缘白染/光晕硬矩形/残留底板。"""
import os, sys, json, glob, math
from PIL import Image, ImageDraw

OUT_DIR = r"D:\GameDev\project\ashland-s2\art\processed\20261230_gemini_iso_slices"
SPEC_DIR = os.path.join(OUT_DIR, "spec")
QA_DIR = os.path.join(OUT_DIR, "qa")
DARK = (43, 39, 51)
CW, CH, LABEL = 360, 330, 28

filters = sys.argv[1:]
for jf in sorted(glob.glob(os.path.join(SPEC_DIR, "*_boxes.json"))):
    stem = os.path.basename(jf)[:-len("_boxes.json")]
    if filters and not any(f in stem for f in filters):
        continue
    man = json.load(open(jf, encoding="utf-8"))
    cuts = man["cuts"]
    n = len(cuts)
    cols = min(4, max(1, n))
    rows = math.ceil(n / cols)
    sheet = Image.new("RGB", (cols * CW, rows * (CH + LABEL)), DARK)
    d = ImageDraw.Draw(sheet)
    for k, rec in enumerate(cuts):
        r, c = divmod(k, cols)
        x0, y0 = c * CW, r * (CH + LABEL)
        im = Image.open(os.path.join(OUT_DIR, rec["file"])).convert("RGBA")
        w, h = im.size
        s = min((CW - 28) / w, (CH - 28) / h)
        nw, nh = max(1, int(w * s)), max(1, int(h * s))
        im = im.resize((nw, nh), Image.LANCZOS)
        cell_bg = Image.new("RGBA", (nw, nh), DARK + (255,))
        comp = Image.alpha_composite(cell_bg, im).convert("RGB")
        px = x0 + (CW - nw) // 2
        py = y0 + (CH - nh) // 2
        sheet.paste(comp, (px, py))
        d.text((x0 + 10, y0 + CH + 6),
               f"{rec['index']:02d}  {w}x{h}", fill=(210, 205, 220))
    out = os.path.join(QA_DIR, f"dark_{stem}.jpg")
    sheet.save(out, quality=90)
    print(out)
