#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""T-093 E1 临时 iso 地表占位生成器（art_status=temp_pipeline_only）：
把 T-090 的临时 48×48 方格地表（assets/jintu/tiles/{wl,oa,mu}_ground.png，各 4 格）
投影成 48×24 的 flat 顶面菱形 atlas（每生态一行 4 格 = 192×24；无厚度/无描边；仅搭管线占位）。
真 48×24 可平铺菱形地表（每生态约 8 kinds，Gemini 质感）到件后同名替换 iso_{wl,oa,mu}_ground.png 即可。
用法：python project/qa/tools/build_iso_e1_tiles.py
"""
import os
import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
SRC = os.path.join(ROOT, "project", "godot", "assets", "jintu", "tiles")
DST = os.path.join(SRC, "iso")
OUT = os.path.join(ROOT, "project", "qa", "gates", "T-093_20261229")
S = 48
W, H = 48, 24
os.makedirs(DST, exist_ok=True)
os.makedirs(OUT, exist_ok=True)


def load_variants(name):
    im = Image.open(os.path.join(SRC, name + ".png")).convert("RGB")
    return [np.asarray(im.crop((i * S, 0, (i + 1) * S, S)), np.float32) for i in range(4)]


def iso_flat(tex, seed):
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    px, py = xx + 0.5, yy + 0.5
    a = (px - W * 0.5) / (W * 0.5)
    b = (py - H * 0.5) / (H * 0.5)
    edge = np.abs(a) + np.abs(b)
    alpha = np.clip((1.0 - edge) / 0.03, 0.0, 1.0)
    u = np.clip((a + b) * 0.5, 0.0, 0.999)
    v = np.clip((b - a) * 0.5, 0.0, 0.999)
    sx = np.floor(u * S).astype(int) % S
    sy = np.floor(v * S).astype(int) % S
    out = tex[sy, sx]
    rgb = np.clip(out, 0, 255).astype(np.uint8)
    return np.dstack([rgb, (alpha * 255).astype(np.uint8)])


def main():
    names = [("wl", "wl_ground"), ("oa", "oa_ground"), ("mu", "mu_ground")]
    preview = Image.new("RGBA", (W * 4, H * 3), (40, 36, 46, 255))
    for r, (eco, src) in enumerate(names):
        vs = load_variants(src)
        row = np.zeros((H, W * 4, 4), np.uint8)
        for c in range(4):
            row[:, c * W:(c + 1) * W] = iso_flat(vs[c], 300 + r * 10 + c)
        p = os.path.join(DST, "iso_%s_ground.png" % eco)
        Image.fromarray(row, "RGBA").save(p)
        preview.alpha_composite(Image.fromarray(row, "RGBA"), (0, r * H))
        print("iso temp ground ->", p, row.shape)
    preview.convert("RGB").resize((preview.size[0] * 3, preview.size[1] * 3), Image.NEAREST).save(
        os.path.join(OUT, "e1_iso_temp_grounds_preview3x.png"))


if __name__ == "__main__":
    main()