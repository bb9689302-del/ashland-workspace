#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""T-095 visual target prototype 临时素材生成（全部标 temp；只用于一屏效果验证，不进最终美术包）
产物目录：project/godot/assets/jintu/proto/
  wl8_inpaint_atlas.png : 豆包 wl 8-kinds atlas 384x24 去透明角（RGB 膨胀）后供地面软混合 shader 采样
  glow_soft_white.png   : 256x256 柔光白（alpha 径向衰减）：AO / 加色光晕 / 孢子共用
  light_radial.png      : 256x256 暖光衰减纹理（RGB 径向，给 PointLight2D 用）
  campfire_proto.png    : 64x64 营火临时精灵（石圈/木柴/火苗）
  mushroom_cyan_proto.png : 48x48 冷光菌临时精灵
  spore_dot.png         : 16x16 孢子光点
  decal_mu_02/09/10/15.png : 现有 Gemini mu_decal 切片拷贝（地表细节点缀）
"""
from __future__ import annotations
import math, os, shutil
from pathlib import Path
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parents[3]  # ashland-s2
OUT = ROOT / "project/godot/assets/jintu/proto"
OUT.mkdir(parents=True, exist_ok=True)
WL_SRC = ROOT / "art/raw/candidates_v2/20261230_s2_wl_ground48x24"
DECAL_SRC = ROOT / "art/raw/candidates_v2/20261229_gemini_slices/slices/mu_decal"

def inpaint_wl():
    atlas = Image.open(WL_SRC / "atlas/iso_wl_ground_8kinds.png").convert("RGBA")
    arr = np.array(atlas, dtype=np.float32)
    rgb = arr[..., :3].copy(); a = arr[..., 3] > 8
    # iterative dilation of RGB into transparent region
    for _ in range(40):
        if a.all(): break
        pad = np.pad(rgb * a[..., None], ((1,1),(1,1),(0,0)), mode="edge")
        padv = np.pad(a.astype(np.float32), ((1,1),(1,1)), mode="edge")
        acc = np.zeros_like(rgb); cnt = np.zeros(a.shape, dtype=np.float32)
        for dy in (0,1,2):
            for dx in (0,1,2):
                if dx == 1 and dy == 1: continue
                acc += pad[dy:dy+a.shape[0], dx:dx+a.shape[1]]
                cnt += padv[dy:dy+a.shape[0], dx:dx+a.shape[1]]
        fill = (~a) & (cnt > 0)
        rgb[fill] = acc[fill] / cnt[fill][:, None]
        a = a | fill
    out = np.concatenate([np.clip(rgb, 0, 255), np.full(a.shape + (1,), 255, dtype=np.float32)], axis=-1).astype(np.uint8)
    Image.fromarray(out, "RGBA").save(OUT / "wl8_inpaint_atlas.png")

def radial_tex():
    n = 256
    y, x = np.mgrid[0:n, 0:n].astype(np.float32)
    cx = cy = (n - 1) / 2.0
    r = np.sqrt(((x - cx) / cx) ** 2 + ((y - cy) / cy) ** 2)
    fall = np.clip(1.0 - r, 0.0, 1.0)
    # soft white RGBA (alpha radial, squared for soft edge)
    alpha = (fall ** 2.0 * 255.0).astype(np.uint8)
    white = np.full((n, n, 3), 255, dtype=np.uint8)
    Image.fromarray(np.dstack([white, alpha]), "RGBA").save(OUT / "glow_soft_white.png")
    # light texture: RGB falloff, alpha=255 (PointLight2D)
    lv = np.clip((fall ** 1.6) * 255.0, 0, 255).astype(np.uint8)
    lrgb = np.dstack([lv, lv, lv, np.full_like(lv, 255)])
    Image.fromarray(lrgb, "RGBA").save(OUT / "light_radial.png")
    # spore dot
    s = 16; ys, xs = np.mgrid[0:s, 0:s].astype(np.float32)
    rs = np.sqrt(((xs - 7.5) / 7.5) ** 2 + ((ys - 7.5) / 7.5) ** 2)
    sa = (np.clip(1 - rs, 0, 1) ** 1.8 * 255).astype(np.uint8)
    srgb = np.zeros((s, s, 3), dtype=np.uint8); srgb[..., 0] = 150; srgb[..., 1] = 240; srgb[..., 2] = 235
    Image.fromarray(np.dstack([srgb, sa]), "RGBA").save(OUT / "spore_dot.png")

def campfire():
    S = 4; W = H = 64 * S
    im = Image.new("RGBA", (W, H), (0, 0, 0, 0)); d = ImageDraw.Draw(im)
    # ground shadow / scorch
    d.ellipse([W*0.16, H*0.70, W*0.84, H*0.92], fill=(22, 16, 20, 150))
    # stone ring (irregular ellipse of stones)
    for i in range(10):
        ang = i / 10.0 * math.tau
        sx = W*0.5 + math.cos(ang) * W*0.29
        sy = H*0.80 + math.sin(ang) * H*0.10
        rw = W*0.065; rh = H*0.045
        col = (96 + (i*17) % 28, 92 + (i*11) % 24, 108 + (i*7) % 22, 255)
        d.ellipse([sx-rw, sy-rh, sx+rw, sy+rh], fill=col, outline=(40, 36, 46, 255), width=2*S)
        d.ellipse([sx-rw*0.65, sy-rh*0.7, sx+rw*0.2, sy-rh*0.05], fill=(140, 136, 150, 150))
    # logs crossed
    for dx, col in [(-0.22, (74, 46, 30, 255)), (0.22, (88, 54, 34, 255))]:
        d.line([W*(0.5-dx), H*0.86, W*(0.5+dx), H*0.72], fill=col, width=7*S)
        d.line([W*(0.5+dx), H*0.86, W*(0.5-dx), H*0.72], fill=(60, 38, 26, 255), width=6*S)
    # flames (layered soft teardrops)
    def flame(cx, base_y, w, h, col):
        pts = []
        for i in range(24):
            t = i / 23.0
            ang = -math.pi/2 + (t - 0.5) * 2.0
            rr = w * (0.25 + 0.75 * abs(math.cos(ang*1.1)))
            px = cx + math.sin(ang*2.0) * w * 0.22 * (1-t) + math.cos(ang) * rr * (0.45 + 0.55*math.sin(math.pi*t))
            py = base_y - h * t + math.sin(t*7.0) * h*0.04
            pts.append((px, py))
        d.polygon(pts, fill=col)
    flame(W*0.50, H*0.82, W*0.24, H*0.56, (232, 96, 34, 235))
    flame(W*0.50, H*0.81, W*0.17, H*0.45, (255, 158, 54, 245))
    flame(W*0.50, H*0.80, W*0.10, H*0.32, (255, 226, 136, 255))
    flame(W*0.50, H*0.79, W*0.05, H*0.20, (255, 250, 224, 255))
    # ember dots
    for ex, ey, er in [(0.42,0.42,0.012),(0.58,0.33,0.009),(0.52,0.22,0.007),(0.63,0.5,0.008)]:
        d.ellipse([W*(ex-er), H*(ey-er*1.6), W*(ex+er), H*(ey+er*1.6)], fill=(255, 190, 90, 220))
    im = im.resize((64, 64), Image.LANCZOS)
    im.save(OUT / "campfire_proto.png")

def mushroom():
    S = 6; W = H = 48 * S
    im = Image.new("RGBA", (W, H), (0, 0, 0, 0)); d = ImageDraw.Draw(im)
    def one(cx, base, h, capw, caph, capcol, stemcol=(168, 190, 190, 255)):
        # stem
        d.polygon([(cx-capw*0.16, base), (cx+capw*0.16, base), (cx+capw*0.11, base-h*0.55), (cx-capw*0.11, base-h*0.55)], fill=stemcol)
        # cap dome
        d.pieslice([cx-capw*0.5, base-h*0.9, cx+capw*0.5, base-h*0.35], 180, 360, fill=capcol, outline=(38, 52, 66, 255), width=2*S)
        # gills underside glow
        d.ellipse([cx-capw*0.42, base-h*0.62, cx+capw*0.42, base-h*0.48], fill=(120, 225, 220, 210))
        # spots
        for sx, sy, sr in [(-0.22,-0.72,0.08),(0.05,-0.82,0.06),(0.25,-0.66,0.065)]:
            d.ellipse([cx+capw*sx-capw*sr, base+h*sy*h*0.0 - capw*sr*0.8 + h*0.0, cx+capw*sx+capw*sr, base+h*sy*0.0 + capw*sr*0.8], fill=(200, 250, 245, 230))
    one(W*0.34, H*0.86, H*0.52, W*0.42, H*0.24, (86, 176, 190, 255))
    one(W*0.68, H*0.88, H*0.36, W*0.32, H*0.2, (118, 198, 214, 255))
    one(W*0.50, H*0.90, H*0.26, W*0.22, H*0.14, (74, 152, 170, 255))
    im = im.resize((48, 48), Image.LANCZOS)
    im.save(OUT / "mushroom_cyan_proto.png")

def decals():
    # 软边羽化：用椭圆径向 mask 乘 alpha，去掉切片矩形/硬边，只保留中心有机纹理
    for name in ["mu_decal_02.png", "mu_decal_09.png", "mu_decal_10.png", "mu_decal_15.png"]:
        im = Image.open(DECAL_SRC / name).convert("RGBA")
        arr = np.array(im, dtype=np.float32)
        a = arr[..., 3] / 255.0
        ys, xs = np.nonzero(a > 0.05)
        if len(xs) == 0:
            im.save(OUT / ("proto_" + name)); continue
        x0, x1, y0, y1 = xs.min(), xs.max(), ys.min(), ys.max()
        cx, cy = (x0 + x1) / 2.0, (y0 + y1) / 2.0
        rx, ry = max(1.0, (x1 - x0) / 2.0), max(1.0, (y1 - y0) / 2.0)
        yy, xx = np.mgrid[0:arr.shape[0], 0:arr.shape[1]].astype(np.float32)
        rr = np.sqrt(((xx - cx) / rx) ** 2 + ((yy - cy) / ry) ** 2)
        # 0.55 以内全保留，0.55→1.05 平滑羽化到 0
        t = np.clip((rr - 0.55) / 0.50, 0.0, 1.0)
        feather = 1.0 - (t * t * (3.0 - 2.0 * t))
        arr[..., 3] = np.clip(a * feather * 255.0, 0, 255)
        Image.fromarray(arr.astype(np.uint8), "RGBA").save(OUT / ("proto_" + name))

if __name__ == "__main__":
    inpaint_wl(); radial_tex(); campfire(); mushroom(); decals()
    print("proto assets ->", OUT)
    for p in sorted(OUT.glob("*.png")):
        im = Image.open(p)
        print(" ", p.name, im.size, im.mode)