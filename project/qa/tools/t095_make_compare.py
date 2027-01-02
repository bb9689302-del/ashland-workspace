# -*- coding: utf-8 -*-
"""T-095 对比合成图 + 轻量画面指标（temp_prototype_only 取证用）。
用法: python t095_make_compare.py <repo_root>
产出（写到 project/qa/gates/T-095_20261230/）:
  t095_compare_before_after.png  —— 上 BEFORE(T-093 E1) / 下 AFTER(T-095 proto v6)
  t095_compare_vs_target.png     —— 三联：旧 E1 / 原型 v6 / host 概念目标
  t095_compare_metrics.json      —— 亮度均值、饱和度均值、Sobel 边缘密度、高频能量占比
"""
import json
import os
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFont

ROOT = sys.argv[1] if len(sys.argv) > 1 else r"D:\GameDev\project\ashland-s2"
GATE = os.path.join(ROOT, "project", "qa", "gates", "T-095_20261230")
BEFORE = os.path.join(ROOT, "project", "qa", "gates", "T-093_20261229", "e1_iso_spawn.png")
AFTER = os.path.join(GATE, "t095_proto_v6.png")
CONCEPT = os.path.join(ROOT, "art", "refs", "concept_target_20261230.jpg")


def font(size):
    for p in (r"C:\Windows\Fonts\msyh.ttc", r"C:\Windows\Fonts\simhei.ttf"):
        try:
            return ImageFont.truetype(p, size)
        except Exception:
            pass
    return ImageFont.load_default()


def load_rgb(path, size=None):
    im = Image.open(path).convert("RGB")
    if size:
        im = im.resize(size, Image.LANCZOS)
    return im


def metrics(path):
    im = load_rgb(path, (1280, 720))
    a = np.asarray(im, dtype=np.float32) / 255.0
    lum = 0.2126 * a[..., 0] + 0.7152 * a[..., 1] + 0.0722 * a[..., 2]
    mx = a.max(axis=-1)
    mn = a.min(axis=-1)
    sat = np.where(mx > 1e-6, (mx - mn) / np.maximum(mx, 1e-6), 0.0)
    # Sobel on luminance
    gx = np.zeros_like(lum)
    gy = np.zeros_like(lum)
    gx[:, 1:-1] = (lum[:, 2:] - lum[:, :-2]) * 0.5
    gy[1:-1, :] = (lum[2:, :] - lum[:-2, :]) * 0.5
    g = np.sqrt(gx * gx + gy * gy)
    # high-frequency ratio: residual vs 9x9 box blur
    k = 4
    pad = np.pad(lum, k, mode="edge")
    cs = np.cumsum(np.cumsum(pad, axis=0), axis=1)
    cs = np.pad(cs, ((1, 0), (1, 0)), mode="constant")
    win = 2 * k + 1
    box = (cs[win:, win:] - cs[:-win, win:] - cs[win:, :-win] + cs[:-win, :-win]) / (win * win)
    hf = np.abs(lum - box)
    return {
        "size": [1280, 720],
        "lum_mean": round(float(lum.mean()), 4),
        "lum_std": round(float(lum.std()), 4),
        "sat_mean": round(float(sat.mean()), 4),
        "sat_p95": round(float(np.percentile(sat, 95)), 4),
        "edge_sobel_mean": round(float(g.mean()), 5),
        "edge_sobel_p99": round(float(np.percentile(g, 99)), 5),
        "highfreq_abs_mean": round(float(hf.mean()), 5),
        "highfreq_ratio": round(float(hf.mean() / max(float(box.mean()), 1e-6)), 4),
    }


def label_bar(width, height, text, bg=(18, 18, 22), fg=(235, 235, 235)):
    bar = Image.new("RGB", (width, height), bg)
    d = ImageDraw.Draw(bar)
    f = font(max(14, int(height * 0.5)))
    d.text((12, max(0, (height - int(height * 0.62)) // 2)), text, fill=fg, font=f)
    return bar


def stack(rows, out_path, header_h=44):
    w = max(r[1].width for r in rows[0:1])
    total_h = sum(r[1].height + header_h for r in rows)
    canvas = Image.new("RGB", (w, total_h), (12, 12, 14))
    y = 0
    for title, im, fg in rows:
        canvas.paste(label_bar(w, header_h, title, fg=fg), (0, y))
        y += header_h
        canvas.paste(im, (0, y))
        y += im.height
    canvas.save(out_path, optimize=True)
    return canvas.size


def main():
    os.makedirs(GATE, exist_ok=True)
    before = load_rgb(BEFORE, (1280, 720))
    after = load_rgb(AFTER, (1280, 720))

    p_ba = os.path.join(GATE, "t095_compare_before_after.png")
    stack([
        ("BEFORE  T-093 E1 旧渲染壳（硬边菱形 tile + 旧 sheets 角色；仅作对照）", before, (255, 190, 120)),
        ("AFTER   T-095 visual target prototype v6【temp_prototype_only】（软混合地表 + 黄昏调色 + 暖火池/冷光菌 + AO/暗角/雾/颗粒）", after, (140, 235, 255)),
    ], p_ba)

    # 三联：旧 / 新 / 目标（640x360 每格）
    small = (640, 360)
    b3 = load_rgb(BEFORE, small)
    a3 = load_rgb(AFTER, small)
    c3 = load_rgb(CONCEPT, small)
    row = Image.new("RGB", (small[0] * 3, small[1] + 40), (16, 16, 20))
    d = ImageDraw.Draw(row)
    f = font(17)
    titles = [
        ("旧 E1（T-093，48px 菱形硬边）", (255, 190, 120)),
        ("原型 v6（T-095，temp_prototype_only）", (140, 235, 255)),
        ("host 概念目标（只作效果参考，不抄元素）", (235, 235, 235)),
    ]
    for i, (im, (t, col)) in enumerate(zip((b3, a3, c3), titles)):
        row.paste(im, (i * small[0], 40))
        d.text((i * small[0] + 10, 8), t, fill=col, font=f)
    p3 = os.path.join(GATE, "t095_compare_vs_target.png")
    row.save(p3, optimize=True)

    m = {
        "note": "metrics on 1280x720 RGB; prototype is temp_prototype_only; concept is a style target only",
        "before_e1_iso_spawn": metrics(BEFORE),
        "after_t095_proto_v6": metrics(AFTER),
        "concept_target": metrics(CONCEPT),
    }
    with open(os.path.join(GATE, "t095_compare_metrics.json"), "w", encoding="utf-8") as fh:
        json.dump(m, fh, ensure_ascii=False, indent=1)
    print(json.dumps(m, ensure_ascii=False))


if __name__ == "__main__":
    main()