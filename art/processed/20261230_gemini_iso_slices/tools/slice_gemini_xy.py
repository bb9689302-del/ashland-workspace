# -*- coding: utf-8 -*-
"""
Gemini 20261229 iso 资产板 XY-cut 自动切分（无 cv2/scipy，仅 Pillow+numpy）。
- 源板多为真 RGBA（角 alpha=0），淡接触影 alpha 较低，阈值取低以保留阴影/底座。
- 递归投影切分：先按行空白带切，再在每行内按列切；MERGE_GAP 合并物件内部镂空，
  避免瞭望塔/棚架等被自身空隙切碎。
- 输出紧 bbox（含阴影）+ 统一 padding 的 PNG、编号框 QA、boxes.json。
- 语义命名与脚底锚点微调在人工 QA 后于 spec 层做，本脚本只给候选框，不猜名字。
"""
import os, sys, json, glob, hashlib
import numpy as np
from PIL import Image, ImageDraw

SRC_DIR = r"D:\GameDev\project\ashland-s2\art\raw\ref_gemini_20261229"
OUT_DIR = r"D:\GameDev\project\ashland-s2\art\processed\20261230_gemini_iso_slices"
CUT_DIR = os.path.join(OUT_DIR, "cuts")
QA_DIR  = os.path.join(OUT_DIR, "qa")
os.makedirs(CUT_DIR, exist_ok=True)
os.makedirs(QA_DIR, exist_ok=True)

ALPHA_T = 8        # 紧 bbox 用：低阈值保留淡接触影/底座
SPLIT_ALPHA = 26   # 找分割 gutter 用：忽略淡阴影，避免阴影把相邻物件投影桥接
MERGE_GAP = 14     # 投影段间 <= 该间隔则合并（仅抗锯齿/细小断裂，不合并物件间距）
PAD = 14           # 紧 bbox 外留白
MIN_AREA = 1200    # 小于该面积的碎块保留但标 fragment

# 手动覆盖框（归一化）：接触影连成一片导致 XY 投影无法分割的板，按网格人工给宽松区域，
# 之后仍走低阈值 tight bbox + PAD 收紧。见 manual_boxes.json。
MANUAL_PATH = os.path.join(os.path.dirname(os.path.abspath(__file__)), "manual_boxes.json")
MANUAL = json.load(open(MANUAL_PATH, encoding="utf-8")) if os.path.exists(MANUAL_PATH) else {}


def sha12(p):
    return hashlib.sha256(open(p, "rb").read()).hexdigest()[:12]


def active_runs(flag):
    idx = np.where(flag)[0]
    if len(idx) == 0:
        return []
    segs = []
    s = p = int(idx[0])
    for x in idx[1:]:
        x = int(x)
        if x - p <= MERGE_GAP:
            p = x
        else:
            segs.append((s, p + 1)); s = p = x
    segs.append((s, p + 1))
    return segs


def xy_cut(mask, box):
    x0, y0, x1, y1 = box
    sub = mask[y0:y1, x0:x1]
    h, w = sub.shape
    row_segs = active_runs(sub.any(axis=1))
    if len(row_segs) > 1:
        out = []
        for a, b in row_segs:
            out += xy_cut(mask, (x0, y0 + a, x1, y0 + b))
        return out
    col_segs = active_runs(sub.any(axis=0))
    if len(col_segs) > 1:
        out = []
        for a, b in col_segs:
            out += xy_cut(mask, (x0 + a, y0, x0 + b, y1))
        return out
    return [box]


def tight_bbox(rgba, rough):
    x0, y0, x1, y1 = rough
    a = np.asarray(rgba.split()[-1])[y0:y1, x0:x1]
    ys, xs = np.where(a > ALPHA_T)
    if len(xs) == 0:
        return None
    return (x0 + int(xs.min()), y0 + int(ys.min()),
            x0 + int(xs.max()) + 1, y0 + int(ys.max()) + 1)


def process(fname):
    src = os.path.join(SRC_DIR, fname)
    im = Image.open(src).convert("RGBA")
    W, H = im.size
    alpha = np.asarray(im.split()[-1])

    stem = os.path.splitext(fname)[0]
    stem = stem.replace("Gemini_Generated_Image_", "").replace(" ", "_")
    for old in glob.glob(os.path.join(CUT_DIR, stem + "_[0-9][0-9].png")):
        os.remove(old)

    if fname in MANUAL:
        rough_boxes = [(int(a * W), int(b * H), int(c * W), int(d * H))
                       for a, b, c, d in MANUAL[fname]]
        split_method = "manual normalized boxes + tight bbox"
    else:
        split_mask = alpha > SPLIT_ALPHA
        rough_boxes = xy_cut(split_mask, (0, 0, W, H))
        split_method = ("XY projection cut, split_alpha=%d bbox_alpha=%d "
                        "merge_gap=%d pad=%d" % (SPLIT_ALPHA, ALPHA_T, MERGE_GAP, PAD))

    records = []
    qa = im.copy()
    draw = ImageDraw.Draw(qa)

    for i, rb in enumerate(rough_boxes):
        tb = tight_bbox(im, rb)
        if tb is None:
            continue
        x0, y0, x1, y1 = tb
        x0 = max(0, x0 - PAD); y0 = max(0, y0 - PAD)
        x1 = min(W, x1 + PAD); y1 = min(H, y1 + PAD)
        crop = im.crop((x0, y0, x1, y1))
        cname = f"{stem}_{i:02d}.png"
        crop.save(os.path.join(CUT_DIR, cname))
        area = (x1 - x0) * (y1 - y0)
        rec = {
            "index": i, "file": f"cuts/{cname}",
            "bbox": [x0, y0, x1 - x0, y1 - y0],
            "content_area_px": int((alpha[y0:y1, x0:x1] > ALPHA_T).sum()),
            "fragment": area < MIN_AREA,
            "anchor_norm": [0.5, 1.0],
            "feet_review": True,
            "sha256_12": sha12(os.path.join(CUT_DIR, cname)),
        }
        records.append(rec)
        color = (255, 80, 80, 255) if rec["fragment"] else (80, 255, 120, 255)
        draw.rectangle([x0, y0, x1, y1], outline=color, width=4)
        draw.text((x0 + 6, y0 + 4), str(i), fill=(255, 230, 60, 255))

    scale = 1200 / W
    qa_rgb = qa.convert("RGB").resize((1200, int(H * scale)), Image.LANCZOS)
    qa_name = f"qa/{stem}_boxes.jpg"
    qa_rgb.save(os.path.join(OUT_DIR, qa_name), quality=88)

    man = {
        "source": fname, "source_sha256_12": sha12(src),
        "size": [W, H], "method": split_method,
        "count": len(records), "qa": qa_name, "cuts": records,
    }
    with open(os.path.join(OUT_DIR, "spec", f"{stem}_boxes.json"), "w", encoding="utf-8") as f:
        json.dump(man, f, ensure_ascii=False, indent=2)
    print(f"{fname}: {len(records)} cuts -> {qa_name}")
    for r in records:
        print(f"   {r['index']:02d} {r['bbox'][2]}x{r['bbox'][3]} area={r['content_area_px']}{' FRAG?' if r['fragment'] else ''}")


if __name__ == "__main__":
    args = sys.argv[1:]
    if not args:
        args = [n for n in os.listdir(SRC_DIR) if n.lower().endswith(".png")]
    for n in args:
        process(n)
