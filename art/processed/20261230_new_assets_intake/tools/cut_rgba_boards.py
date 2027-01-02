# -*- coding: utf-8 -*-
"""第一轮：RGBA 板切分（无 cv2/scipy，Pillow+numpy）。
规则网格板用 MANUAL 归一化框；其余走 XY 投影自动切。
输出 provisional 件到 slices/_raw/，QA 切框图到 qa/；语义命名在第二轮 build_manifest.py 固化。
参数：argv[1]=源目录（默认 art/raw/new_gemini_20261230）。
"""
import os, json, sys, glob
import numpy as np
from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
INTAKE = os.path.dirname(HERE)
ROOT = os.path.abspath(os.path.join(INTAKE, "..", "..", ".."))
RAW = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "art", "raw", "new_gemini_20261230")
RAW_OUT = os.path.join(INTAKE, "slices", "_raw")
QA = os.path.join(INTAKE, "qa")
os.makedirs(RAW_OUT, exist_ok=True)
os.makedirs(QA, exist_ok=True)

ALPHA_T = 8
SPLIT_ALPHA = 26
MERGE_GAP = 14
PAD = 14
MIN_AREA = 1200

# 板配置：file -> (eco, category, label_band_frac 底部标注带裁切比例 0=不裁)
BOARDS = {
    "Gemini_Generated_Image_2702795c0d54d9cc.png": ("oa", "decal", 0.0),
    "Gemini_Generated_Image_2702795c0d54d9cc (1).png": ("oa", "prop", 0.0),
    "Gemini_Generated_Image_2702795c0d54d9cc (2).png": ("oa", "prop", 0.0),
    "Gemini_Generated_Image_8404976c0190890f.png": ("oa", "prop", 0.0),
    "Gemini_Generated_Image_8404976c0190890f (1).png": ("oa", "prop", 0.0),
    "Gemini_Generated_Image_c5fe7ef7e2b6131a (1).png": ("mixed", "icon", 0.0),
    "Gemini_Generated_Image_c5fe7ef7e2b6131a (2).png": ("mu", "vfx", 0.0),
}

# 手动归一化框 [x,y,w,h]（投影桥接时合并的板）
MANUAL = {
    "Gemini_Generated_Image_2702795c0d54d9cc (1).png": [
        [0.00, 0.16, 0.33, 0.68],
        [0.33, 0.14, 0.34, 0.68],
        [0.66, 0.20, 0.34, 0.64],
    ],
    "Gemini_Generated_Image_8404976c0190890f.png": [
        [0.02, 0.01, 0.31, 0.24],
        [0.35, 0.01, 0.31, 0.24],
        [0.68, 0.01, 0.30, 0.24],
        [0.02, 0.26, 0.31, 0.24],
        [0.35, 0.26, 0.31, 0.24],
        [0.68, 0.26, 0.30, 0.24],
        [0.02, 0.51, 0.31, 0.25],
        [0.35, 0.51, 0.31, 0.25],
        [0.68, 0.51, 0.30, 0.25],
        [0.02, 0.76, 0.24, 0.23],
        [0.27, 0.76, 0.24, 0.23],
        [0.51, 0.76, 0.23, 0.23],
        [0.76, 0.76, 0.22, 0.23],
    ],
    "Gemini_Generated_Image_8404976c0190890f (1).png": [
        [0.02, 0.01, 0.46, 0.35],
        [0.52, 0.01, 0.46, 0.35],
        [0.02, 0.36, 0.46, 0.24],
        [0.52, 0.36, 0.46, 0.24],
        [0.02, 0.66, 0.23, 0.18],
        [0.26, 0.66, 0.23, 0.18],
        [0.51, 0.66, 0.23, 0.18],
        [0.76, 0.66, 0.22, 0.18],
        [0.02, 0.83, 0.23, 0.16],
        [0.26, 0.83, 0.23, 0.16],
        [0.51, 0.83, 0.23, 0.16],
        [0.70, 0.83, 0.15, 0.16],
        [0.86, 0.83, 0.14, 0.16],
    ],
    "Gemini_Generated_Image_c5fe7ef7e2b6131a (1).png": [
        [0.00, 0.00, 0.25, 0.25], [0.25, 0.00, 0.25, 0.25], [0.50, 0.00, 0.25, 0.25], [0.75, 0.00, 0.25, 0.25],
        [0.00, 0.25, 0.25, 0.25], [0.25, 0.25, 0.25, 0.25], [0.50, 0.25, 0.25, 0.25], [0.75, 0.25, 0.25, 0.25],
        [0.00, 0.50, 0.25, 0.25], [0.25, 0.50, 0.25, 0.25], [0.50, 0.50, 0.25, 0.25], [0.75, 0.50, 0.25, 0.25],
        [0.00, 0.75, 0.25, 0.25], [0.25, 0.75, 0.25, 0.25], [0.50, 0.75, 0.25, 0.25], [0.75, 0.75, 0.25, 0.25],
    ],
}

# 每格竖向保留比例（去掉底部标注带）：fcrop=格内保留高度占比
VCROP = {
    "Gemini_Generated_Image_c5fe7ef7e2b6131a (1).png": 0.74,
}


def active_runs(flag, gap=MERGE_GAP):
    idx = np.where(flag)[0]
    if len(idx) == 0:
        return []
    segs, s, p = [], int(idx[0]), int(idx[0])
    for x in idx[1:]:
        x = int(x)
        if x - p <= gap:
            p = x
        else:
            segs.append((s, p + 1)); s = p = x
    segs.append((s, p + 1))
    return segs


def xy_cut(mask, box):
    x0, y0, x1, y1 = box
    sub = mask[y0:y1, x0:x1]
    rows = active_runs(sub.any(axis=1))
    if len(rows) > 1:
        out = []
        for a, b in rows:
            out += xy_cut(mask, (x0, y0 + a, x1, y0 + b))
        return out
    cols = active_runs(sub.any(axis=0))
    if len(cols) > 1:
        out = []
        for a, b in cols:
            out += xy_cut(mask, (x0 + a, y0, x0 + b, y1))
        return out
    return [box]


def tight_bbox(alpha, rough):
    x0, y0, x1, y1 = rough
    a = alpha[y0:y1, x0:x1]
    ys, xs = np.where(a > ALPHA_T)
    if len(xs) == 0:
        return None
    return (x0 + int(xs.min()), y0 + int(ys.min()),
            x0 + int(xs.max()) + 1, y0 + int(ys.max()) + 1)


def clean_components(crop):
    """连通域清理：丢掉与主体脱开的小碎块；透明区 RGB 清零防深底白边。"""
    a = np.asarray(crop.split()[-1])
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
        return crop
    comps.sort(key=len, reverse=True)
    big = len(comps[0]); keep = set()
    for pts in comps:
        if len(pts) >= 0.12 * big:
            keep.update(pts)
    out = np.asarray(crop).copy()
    yy, xx = np.where(~mask)
    out[yy, xx, :3] = 0
    keepmask = np.zeros((h, w), bool)
    for cy, cx in keep:
        keepmask[cy, cx] = True
    drop = mask & ~keepmask
    out[drop, :3] = 0; out[drop, 3] = 0
    return Image.fromarray(out, "RGBA")


def main():
    summary = {}
    for fname, (eco, cat, band) in BOARDS.items():
        sp = os.path.join(RAW, fname)
        im = Image.open(sp).convert("RGBA"); im.load()
        W, H = im.size
        alpha = np.array(im.split()[-1])  # copy（PIL 数组只读）
        if band > 0:
            alpha[int(H * (1 - band)):, :] = 0
        stem = fname.replace("Gemini_Generated_Image_", "").replace(" ", "_")
        for old in glob.glob(os.path.join(RAW_OUT, stem + "_[0-9][0-9].png")):
            os.remove(old)
        if fname in MANUAL:
            rough = [[int(x * W), int(y * H), int((x + w) * W), int((y + h) * H)]
                     for x, y, w, h in MANUAL[fname]]
            method = "manual normalized boxes"
        else:
            rough = xy_cut(alpha > SPLIT_ALPHA, (0, 0, W, H))
            method = "XY projection"
        qa = im.copy(); draw = ImageDraw.Draw(qa)
        recs = []
        for i, rb in enumerate(rough):
            x0, y0, x1, y1 = rb
            sub_alpha = alpha[y0:y1, x0:x1]
            if fname in VCROP:
                cut_row = int(VCROP[fname] * (y1 - y0))
                sub_alpha[cut_row:, :] = 0
            ys, xs = np.where(sub_alpha > ALPHA_T)
            if len(xs) == 0:
                continue
            bx0 = x0 + int(xs.min()); by0 = y0 + int(ys.min())
            bx1 = x0 + int(xs.max()) + 1; by1 = y0 + int(ys.max()) + 1
            x0 = max(0, bx0 - PAD); y0 = max(0, by0 - PAD)
            x1 = min(W, bx1 + PAD); y1 = min(H, by1 + PAD)
            crop = im.crop((x0, y0, x1, y1))
            crop = clean_components(crop)
            cn = f"{stem}_{i:02d}.png"
            crop.save(os.path.join(RAW_OUT, cn))
            area = (x1 - x0) * (y1 - y0)
            recs.append({"index": i, "bbox": [x0, y0, x1 - x0, y1 - y0],
                         "fragment": area < MIN_AREA, "file": f"slices/_raw/{cn}"})
            draw.rectangle([x0, y0, x1, y1], outline=(80, 255, 120, 255), width=4)
            draw.text((x0 + 6, y0 + 4), str(i), fill=(255, 230, 60, 255))
        scale = 1200 / W
        qa.convert("RGB").resize((1200, int(H * scale)), Image.LANCZOS).save(
            os.path.join(QA, f"{stem}_boxes.jpg"), quality=88)
        summary[fname] = {"eco": eco, "category": cat, "method": method,
                          "count": len(recs), "items": recs}
        print(f"{fname}: {len(recs)} cuts ({method})")
        for r in recs:
            print(f"   {r['index']:02d} {r['bbox'][2]}x{r['bbox'][3]}{' FRAG' if r['fragment'] else ''}")
    json.dump(summary, open(os.path.join(INTAKE, "tools", "_cut_summary.json"), "w", encoding="utf-8"),
              ensure_ascii=False, indent=2)


if __name__ == "__main__":
    main()
