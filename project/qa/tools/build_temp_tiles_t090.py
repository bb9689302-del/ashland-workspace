#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""T-090 P0 临时 tile 贴图生成器（只搭管线；真 tile 到件后同名替换）。
输出 project/godot/assets/jintu/tiles/：
  wl_ground.png / oa_ground.png / mu_ground.png   4×1 atlas（每格 48×48）
  oa_trans.png（oa 压在 wl 上的 Dual Grid 16 件，4×4 atlas）
  mu_trans.png（mu 压在 oa 上的 Dual Grid 16 件，4×4 atlas）
Dual Grid 位序：TL=1 TR=2 BL=4 BR=8（bitmask 0..15 → atlas col=m%4,row=m//4）。
"""
import os
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
OUT = os.path.join(ROOT, "project", "godot", "assets", "jintu", "tiles")
T = 48
os.makedirs(OUT, exist_ok=True)


def vnoise(seed: int, size: int = T, blur: float = 2.0) -> np.ndarray:
    """tileable-ish value noise in [-1,1]（3×3 平铺后取中心，保证边可接）。"""
    rng = np.random.default_rng(seed)
    a = rng.normal(0.0, 1.0, (size, size)).astype(np.float32)
    im = Image.fromarray(((a - a.min()) / (a.max() - a.min() + 1e-6) * 255).astype(np.uint8), "L")
    big = Image.new("L", (size * 3, size * 3))
    for i in range(3):
        for j in range(3):
            big.paste(im, (i * size, j * size))
    big = big.filter(ImageFilter.GaussianBlur(blur))
    arr = np.asarray(big, np.float32)[size:2 * size, size:2 * size] / 255.0
    return (arr - 0.5) * 2.0


def shade(base, n, amp=26.0):
    b = np.array(base, np.float32)[None, None, :]
    return np.clip(b + n[..., None] * amp, 0, 255).astype(np.uint8)


def tex_wl(seed: int) -> np.ndarray:
    n1 = vnoise(seed, T, 3.0)
    n2 = vnoise(seed + 11, T, 1.2)
    img = shade((156, 128, 62), n1 * 0.8 + n2 * 0.4, 24.0)
    im = Image.fromarray(img, "RGB")
    d = ImageDraw.Draw(im)
    rng = np.random.default_rng(seed + 5)
    for _ in range(9):  # cracks
        x, y = rng.integers(0, T), rng.integers(0, T)
        for _ in range(rng.integers(2, 5)):
            nx, ny = int(np.clip(x + rng.integers(-6, 7), 0, T - 1)), int(np.clip(y + rng.integers(-6, 7), 0, T - 1))
            d.line([x, y, nx, ny], fill=(96, 76, 36), width=1)
            x, y = nx, ny
    for _ in range(14):  # pebbles / ash specks
        x, y = int(rng.integers(1, T - 1)), int(rng.integers(1, T - 1))
        c = (196, 172, 104) if rng.random() < 0.5 else (108, 88, 48)
        d.ellipse([x, y, x + int(rng.integers(1, 3)), y + int(rng.integers(1, 3))], fill=c)
    return np.asarray(im.filter(ImageFilter.GaussianBlur(0.4)), np.uint8)


def tex_oa(seed: int) -> np.ndarray:
    n1 = vnoise(seed, T, 3.0)
    n2 = vnoise(seed + 17, T, 1.0)
    img = shade((84, 116, 62), n1 * 0.8 + n2 * 0.5, 26.0)
    im = Image.fromarray(img, "RGB")
    d = ImageDraw.Draw(im)
    rng = np.random.default_rng(seed + 3)
    for _ in range(26):  # grass blades
        x, y = int(rng.integers(1, T - 1)), int(rng.integers(3, T - 1))
        h = int(rng.integers(2, 5))
        c = (120, 152, 82) if rng.random() < 0.6 else (58, 88, 46)
        d.line([x, y, x + int(rng.integers(-1, 2)), y - h], fill=c, width=1)
    for _ in range(4):  # soil patches
        x, y = int(rng.integers(2, T - 6)), int(rng.integers(2, T - 6))
        d.ellipse([x, y, x + int(rng.integers(3, 6)), y + int(rng.integers(2, 5))], fill=(98, 84, 56))
    return np.asarray(im.filter(ImageFilter.GaussianBlur(0.4)), np.uint8)


def tex_mu(seed: int) -> np.ndarray:
    n1 = vnoise(seed, T, 3.0)
    n2 = vnoise(seed + 23, T, 1.0)
    img = shade((96, 84, 120), n1 * 0.8 + n2 * 0.45, 24.0)
    im = Image.fromarray(img, "RGB")
    d = ImageDraw.Draw(im)
    rng = np.random.default_rng(seed + 7)
    for _ in range(7):  # pale hyphae
        x, y = int(rng.integers(0, T)), int(rng.integers(0, T))
        for _ in range(int(rng.integers(3, 7))):
            nx, ny = int(np.clip(x + rng.integers(-7, 8), 0, T - 1)), int(np.clip(y + rng.integers(-7, 8), 0, T - 1))
            d.line([x, y, nx, ny], fill=(186, 176, 204), width=1)
            x, y = nx, ny
    for _ in range(6):  # dark fungal blotches
        x, y = int(rng.integers(1, T - 4)), int(rng.integers(1, T - 4))
        d.ellipse([x, y, x + int(rng.integers(2, 5)), y + int(rng.integers(2, 5))], fill=(64, 54, 86))
    for _ in range(4):  # faint glow spores
        x, y = int(rng.integers(1, T - 1)), int(rng.integers(1, T - 1))
        d.point([x, y], fill=(170, 140, 226))
    return np.asarray(im.filter(ImageFilter.GaussianBlur(0.4)), np.uint8)


def make_dual(base_tex_fn, over_tex_fn, seed: int) -> Image.Image:
    atlas = Image.new("RGB", (T * 4, T * 4))
    yy, xx = np.mgrid[0:T, 0:T].astype(np.float32)
    # 波浪：外圈强制收拢到中线（保证与相邻 dual tile 边界对齐）
    wob = vnoise(seed + 99, T, 2.2) * 20.0
    border = np.minimum(np.minimum(xx, T - 1 - xx), np.minimum(yy, T - 1 - yy))
    wob = wob * np.clip((border - 0.5) / 1.5, 0.0, 1.0)
    # 每像素所属象限（24×24 亚格）与到两条中线（x=24 / y=24）的距离（1..24）
    qx = np.where(xx < 24, 0, 1)
    qy = np.where(yy < 24, 0, 1)
    d_x = np.where(qx == 0, 24.0 - xx, xx - 23.0)
    d_y = np.where(qy == 0, 24.0 - yy, yy - 23.0)
    d = np.minimum(d_x, d_y)
    for m in range(16):
        A = base_tex_fn(seed + m * 3 + 100)
        B = over_tex_fn(seed + m * 5 + 700)
        bit = 1 << (qx + 2 * qy)  # TL=1 TR=2 BL=4 BR=8
        is_b = (m & bit) != 0
        field = np.where(is_b, d, -d)
        bmask = (field + wob) > 0.0
        out = np.where(bmask[..., None], B, A)
        atlas.paste(Image.fromarray(out.astype(np.uint8), "RGB"), ((m % 4) * T, (m // 4) * T))
    return atlas


def ground_atlas(fn, seed: int) -> Image.Image:
    atlas = Image.new("RGB", (T * 4, T))
    for i in range(4):
        atlas.paste(Image.fromarray(fn(seed + i * 13), "RGB"), (i * T, 0))
    return atlas


def main():
    ground_atlas(tex_wl, 1000).save(os.path.join(OUT, "wl_ground.png"))
    ground_atlas(tex_oa, 2000).save(os.path.join(OUT, "oa_ground.png"))
    ground_atlas(tex_mu, 3000).save(os.path.join(OUT, "mu_ground.png"))
    make_dual(tex_wl, tex_oa, 4000).save(os.path.join(OUT, "oa_trans.png"))
    make_dual(tex_oa, tex_mu, 5000).save(os.path.join(OUT, "mu_trans.png"))
    # 一览 QA 图（拼 6×6 混合示意）：wl | oa | mu 过渡
    qa = Image.new("RGB", (T * 6, T * 4))
    wl = Image.open(os.path.join(OUT, "wl_ground.png"))
    oa = Image.open(os.path.join(OUT, "oa_ground.png"))
    mu = Image.open(os.path.join(OUT, "mu_ground.png"))
    tr1 = Image.open(os.path.join(OUT, "oa_trans.png"))
    tr2 = Image.open(os.path.join(OUT, "mu_trans.png"))
    for i in range(6):
        qa.paste(wl.crop(((i % 4) * T, 0, (i % 4 + 1) * T, T)), (i * T, 0))
        qa.paste(wl.crop(((i + 1) % 4 * T, 0, ((i + 1) % 4 + 1) * T, T)), (i * T, T))
        qa.paste(tr1.crop(((2) * T, (i % 4) * T, 3 * T, (i % 4 + 1) * T)) if i < 4 else oa.crop((0, 0, T, T)), (i * T, 2 * T))
        qa.paste(mu.crop((i % 4 * T, 0, (i % 4 + 1) * T, T)), (i * T, 3 * T))
    qa.save(os.path.join(ROOT, "project", "qa", "gates", "T-090_20261228", "temp_tiles_overview.png")) if os.path.isdir(os.path.join(ROOT, "project", "qa", "gates", "T-090_20261228")) else None
    print("temp tiles written:", sorted(os.listdir(OUT)))


if __name__ == "__main__":
    main()