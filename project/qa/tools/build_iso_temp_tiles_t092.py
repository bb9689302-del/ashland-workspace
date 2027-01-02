#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""T-092 评估小样用：把现有 48×48 临时方格地表（wl/oa/mu ground atlas）投影成 2:1 等距菱形 tile。
仅作评估小样临时 iso 贴图，不是最终美术（最终用 Gemini 真源）。
用法：python build_iso_temp_tiles_t092.py [48x24|64x32]（默认 48x24）
输出 atlas（4 列 × 5 行，每格 W×H）到 project/qa/gates/T-092_20261229/iso_temp_tiles_<W>x<H>.png：
  row0 wl 4 变体 / row1 oa 4 变体 / row2 mu 4 变体
  row3 oa 压 wl 边界混合 4 变体（用于新生态第一列，边界线在 u≈0.5 带摆动）
  row4 mu 压 oa 边界混合 4 变体
"""
import os
import sys
import math
import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
SRC = os.path.join(ROOT, "project", "godot", "assets", "jintu", "tiles")
OUT = os.path.join(ROOT, "project", "qa", "gates", "T-092_20261229")
S = 48
os.makedirs(OUT, exist_ok=True)


def load_variants(name):
    im = Image.open(os.path.join(SRC, name + ".png")).convert("RGB")
    return [np.asarray(im.crop((i * S, 0, (i + 1) * S, S)), np.float32) for i in range(4)]


def iso_tile(tex_a, tex_b, seed, W, H, split=False, flat=False):
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    px, py = xx + 0.5, yy + 0.5
    a = (px - W * 0.5) / (W * 0.5)
    b = (py - H * 0.5) / (H * 0.5)
    edge = np.abs(a) + np.abs(b)
    # flat：Gemini 展示板板内格与格之间无厚度/无描边，只有整块平台南缘有厚度 → 顶面菱形硬边无明暗
    alpha = np.clip((1.0 - edge) / (0.03 if flat else 0.06), 0.0, 1.0)
    u = np.clip((a + b) * 0.5, 0.0, 0.999)
    v = np.clip((b - a) * 0.5, 0.0, 0.999)
    rng = np.random.default_rng(seed)
    ph1, ph2 = rng.uniform(0, 6.28), rng.uniform(0, 6.28)
    sx = np.floor(u * S).astype(int) % S
    sy = np.floor(v * S).astype(int) % S
    if split and tex_b is not None:
        ub = 0.5 + 0.07 * np.sin(v * 2 * math.pi * 1.3 + ph1) + 0.035 * np.sin(v * 2 * math.pi * 3.1 + ph2)
        use_b = u >= ub
        out = np.where(use_b[..., None], tex_b[sy, sx], tex_a[sy, sx])
    else:
        out = tex_a[sy, sx]
    shade = np.ones((H, W), np.float32)
    if not flat:
        # 等距 slab 厚度：下半斜边渐暗 + 下缘描深 + 上缘微亮（仅评估用旧外观；真美术顶面不用）
        shade -= 0.26 * np.clip((b - 0.35) / 0.65, 0.0, 1.0)
        shade -= 0.30 * np.clip((edge - 0.86) / 0.14, 0.0, 1.0) * np.clip((b + 0.1) / 0.3, 0.0, 1.0)
        shade += 0.07 * np.clip((-b - 0.45) / 0.55, 0.0, 1.0)
    rgb = np.clip(out * shade[..., None], 0, 255).astype(np.uint8)
    rgba = np.dstack([rgb, (alpha * 255).astype(np.uint8)])
    return rgba


def main():
    size = sys.argv[1] if len(sys.argv) > 1 else "48x24"
    flat = len(sys.argv) > 2 and sys.argv[2] == "flat"
    W, H = [int(x) for x in size.lower().split("x")]
    wl, oa, mu = load_variants("wl_ground"), load_variants("oa_ground"), load_variants("mu_ground")
    atlas = np.zeros((H * 5, W * 4, 4), np.uint8)
    for r, (ta, tb) in enumerate([(wl, None), (oa, None), (mu, None), (wl, oa), (oa, mu)]):
        for c in range(4):
            t = iso_tile(ta[c], tb[c] if tb is not None else None, 100 + r * 10 + c, W, H, split=tb is not None, flat=flat)
            atlas[r * H:(r + 1) * H, c * W:(c + 1) * W] = t
    suffix = "_flat" if flat else ""
    out_png = os.path.join(OUT, "iso_temp_tiles_%dx%d%s.png" % (W, H, suffix))
    Image.fromarray(atlas, "RGBA").save(out_png)
    prev = Image.fromarray(atlas, "RGBA")
    bg = Image.new("RGBA", prev.size, (40, 36, 46, 255))
    bg.alpha_composite(prev)
    bg.convert("RGB").resize((prev.size[0] * 3, prev.size[1] * 3), Image.NEAREST).save(
        os.path.join(OUT, "iso_temp_tiles_%dx%d%s_preview3x.png" % (W, H, suffix)))
    print("iso temp tiles ->", out_png, atlas.shape)


if __name__ == "__main__":
    main()