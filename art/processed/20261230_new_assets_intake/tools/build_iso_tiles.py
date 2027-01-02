# -*- coding: utf-8 -*-
"""从 2702.jpeg 四宫格地表纹理投影 48×24 菱形 oa 地表 atlas（1 行 N 列）。
只取陆地/碎石/卵石象限；睡莲水面象限不入陆地 tile。投影口径对齐 build_iso_e1_tiles.py。
"""
import os, sys, json
import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
INTAKE = os.path.dirname(HERE)
ROOT = os.path.abspath(os.path.join(INTAKE, "..", "..", ".."))
RAW = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "art", "raw", "new_gemini_20261230")
SRC = "Gemini_Generated_Image_2702795c0d54d9cc.jpeg"
DST = os.path.join(INTAKE, "tiles")
os.makedirs(DST, exist_ok=True)

W, H = 48, 24
COLS = 4
# 象限：TL 苔地 / TR 裂石泥 / BL 睡莲水面(弃) / BR 卵石岸；依次取 TL、TR、BR、TL 做 4 格
QUAD_ORDER = [(0, 0), (1, 0), (1, 1), (0, 0)]


def load_quad(im, qx, qy):
    w, h = im.size[0] // 2, im.size[1] // 2
    return np.asarray(im.crop((qx * w, qy * h, (qx + 1) * w, (qy + 1) * h)).convert("RGB"), np.float32)


def iso_flat(tex):
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    px, py = xx + 0.5, yy + 0.5
    a = (px - W * 0.5) / (W * 0.5)
    b = (py - H * 0.5) / (H * 0.5)
    edge = np.abs(a) + np.abs(b)
    alpha = np.clip((1.0 - edge) / 0.03, 0.0, 1.0)
    u = np.clip((a + b) * 0.5, 0.0, 0.999)
    v = np.clip((b - a) * 0.5, 0.0, 0.999)
    sx = np.floor(u * tex.shape[1]).astype(int) % tex.shape[1]
    sy = np.floor(v * tex.shape[0]).astype(int) % tex.shape[0]
    out = tex[sy, sx]
    return np.dstack([np.clip(out, 0, 255).astype(np.uint8), (alpha * 255).astype(np.uint8)])


def main():
    im = Image.open(os.path.join(RAW, SRC)).convert("RGB")
    quads = [load_quad(im, qx, qy) for qx, qy in QUAD_ORDER]
    row = np.zeros((H, W * COLS, 4), np.uint8)
    for c in range(COLS):
        row[:, c * W:(c + 1) * W] = iso_flat(quads[c])
    out = os.path.join(DST, "iso_oa_ground.png")
    Image.fromarray(row, "RGBA").save(out)
    # 深底 QA 预览
    qa = Image.new("RGBA", (W * COLS, H), (40, 36, 46, 255))
    qa.alpha_composite(Image.fromarray(row, "RGBA"))
    qa.resize((W * COLS * 4, H * 4), Image.NEAREST).save(
        os.path.join(INTAKE, "qa", "iso_oa_ground_preview4x.png"))
    print("iso oa ground ->", out, row.shape)


if __name__ == "__main__":
    main()
