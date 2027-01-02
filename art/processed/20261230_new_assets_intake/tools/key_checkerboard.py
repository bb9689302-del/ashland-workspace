# -*- coding: utf-8 -*-
"""8404.jpeg 灰白棋盘格假透明抠底：4×4 网格，中性亮灰/白判背景，保留彩色件与深色接触影。
输出 provisional 件到 slices/_raw/；阈值与既有切分口径一致（低 alpha 阈值保留软影）。
"""
import os, sys, glob
import numpy as np
from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
INTAKE = os.path.dirname(HERE)
ROOT = os.path.abspath(os.path.join(INTAKE, "..", "..", ".."))
RAW = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "art", "raw", "new_gemini_20261230")
SRC = "Gemini_Generated_Image_8404976c0190890f.jpeg"
RAW_OUT = os.path.join(INTAKE, "slices", "_raw")
QA = os.path.join(INTAKE, "qa")
PAD = 12

BOXES = [[c / 4, r / 4, 1 / 4, 1 / 4] for r in range(4) for c in range(4)]


def clean_components(arr, keep_frac=0.12):
    a = arr[:, :, 3]
    mask = a > 16
    h, w = mask.shape
    seen = np.zeros_like(mask, bool)
    comps = []
    for yy in range(h):
        for xx in range(w):
            if mask[yy, xx] and not seen[yy, xx]:
                stack = [(yy, xx)]; seen[yy, xx] = True; pts = []
                while stack:
                    cy, cx = stack.pop(); pts.append((cy, cx))
                    for dy, dx in ((1,0),(-1,0),(0,1),(0,-1)):
                        ny, nx = cy+dy, cx+dx
                        if 0 <= ny < h and 0 <= nx < w and mask[ny, nx] and not seen[ny, nx]:
                            seen[ny, nx] = True; stack.append((ny, nx))
                comps.append(pts)
    if not comps:
        return arr
    comps.sort(key=len, reverse=True); big = len(comps[0]); keep = set()
    for pts in comps:
        if len(pts) >= keep_frac * big:
            keep.update(pts)
    keepmask = np.zeros((h, w), bool)
    for cy, cx in keep:
        keepmask[cy, cx] = True
    drop = mask & ~keepmask
    arr[drop, :3] = 0; arr[drop, 3] = 0
    return arr


def main():
    im = Image.open(os.path.join(RAW, SRC)).convert("RGBA"); im.load()
    W, H = im.size
    rgb = np.asarray(im.convert("RGB")).astype(np.int16)
    mx = rgb.max(2); mn = rgb.min(2); sat = mx - mn
    # 背景：低饱和 + 亮中性；alpha 0；中间灰影给半透；深色/彩色保留
    bg = (sat < 16) & (mn > 168)
    mid = (sat < 16) & (mn >= 140) & (mn <= 168)
    alpha = np.where(bg, 0, np.where(mid, 120, 255)).astype(np.uint8)
    rgb[alpha == 0] = 0  # 清掉透明区 RGB，避免深底上白边
    arr = clean_components(np.dstack([rgb.astype(np.uint8), alpha]))
    im = Image.fromarray(arr, "RGBA")

    qa = Image.new("RGBA", (W, H), (40, 36, 46, 255))
    qa.alpha_composite(im)
    draw = ImageDraw.Draw(qa)
    recs = []
    for i, (x, y, w, h) in enumerate(BOXES):
        x0, y0, x1, y1 = int(x * W), int(y * H), int((x + w) * W), int((y + h) * H)
        sub = alpha[y0:y1, x0:x1]
        ys, xs = np.where(sub > 16)
        if len(xs) == 0:
            continue
        bx0, by0 = x0 + int(xs.min()), y0 + int(ys.min())
        bx1, by1 = x0 + int(xs.max()) + 1, y0 + int(ys.max()) + 1
        bx0 = max(0, bx0 - PAD); by0 = max(0, by0 - PAD)
        bx1 = min(W, bx1 + PAD); by1 = min(H, by1 + PAD)
        crop = im.crop((bx0, by0, bx1, by1))
        cn = f"8404jpeg_{i:02d}.png"
        crop.save(os.path.join(RAW_OUT, cn))
        recs.append({"index": i, "bbox": [bx0, by0, bx1 - bx0, by1 - by0], "file": f"slices/_raw/{cn}"})
        draw.rectangle([bx0, by0, bx1, by1], outline=(80, 255, 120, 255), width=4)
        draw.text((bx0 + 6, by0 + 4), str(i), fill=(255, 230, 60, 255))
    qa.convert("RGB").resize((1024, 1024), Image.LANCZOS).save(
        os.path.join(QA, "8404jpeg_boxes.jpg"), quality=88)
    print(f"8404.jpeg: {len(recs)} keyed cuts")
    for r in recs:
        print(f"   {r['index']:02d} {r['bbox'][2]}x{r['bbox'][3]}")


if __name__ == "__main__":
    main()
