# -*- coding: utf-8 -*-
"""WL(荒原) 真源板底排 7 件道具切片：多项式背景拟合去底 → 补洞 → 去色溢 → 按尺度表缩到目标像素。
源: art/raw/ref_gemini_20261229/Gemini_Generated_Image_97b958403a913c5b.jpeg (1344x756, WL 三生态真源板之荒原板)
只做切图/抠底/缩放，不重绘、不合成、不 AI 生成。
"""
import os, json
import numpy as np
from PIL import Image, ImageFilter

ROOT = r"D:\Ashland_Full_20261230"
SRC = os.path.join(ROOT, r"art\raw\ref_gemini_20261229\Gemini_Generated_Image_97b958403a913c5b.jpeg")
OUT_NATIVE = os.path.join(ROOT, r"art\processed\20270102_s2_1_wl_asset_sample\props_native")
OUT_TARGET = os.path.join(ROOT, r"project\godot\assets\jintu\s2_1\props")

# key, 中文名, 目标高(格*24 px), 占地, target_h格
PROPS = [
    ("wl_ruin_arch_rebar",   "岩拱残墙", 72,  "2x2", 3.0),
    ("wl_pump_generator",    "泵机发电机", 36, "1x1", 1.5),
    ("wl_dead_tree",         "枯树",     96,  "1x1", 4.0),
    ("wl_tarp_shack",        "篷布棚屋", 96,  "2x2", 4.0),
    ("wl_pickup_truck",      "皮卡车",   48,  "2x1", 2.0),
    ("wl_rock_pile",         "石堆",     36,  "1x1", 1.5),
    ("wl_watchtower_scaffold","瞭望架",  120, "2x2", 5.0),
]

def feat(X, Y, deg=4):
    cols = []
    for i in range(deg+1):
        for j in range(deg+1-i):
            cols.append((X**i)*(Y**j))
    return np.stack(cols, axis=-1)

def label_components(mask):
    """两遍扫描并查集，返回 (lab, parent_root_table)"""
    lab = np.zeros(mask.shape, dtype=np.int32)
    parent = [0]
    def find(x):
        while parent[x] != x:
            parent[x] = parent[parent[x]]; x = parent[x]
        return x
    def union(x, y):
        rx, ry = find(x), find(y)
        if rx != ry: parent[max(rx, ry)] = min(rx, ry)
    mh, mw = mask.shape
    for y in range(mh):
        row = mask[y]
        for x in range(mw):
            if not row[x]: continue
            up = lab[y-1, x] if y > 0 else 0
            left = lab[y, x-1] if x > 0 else 0
            if up and left:
                lab[y, x] = min(up, left); union(up, left)
            elif up: lab[y, x] = up
            elif left: lab[y, x] = left
            else:
                parent.append(len(parent)); lab[y, x] = len(parent)-1
    roots = np.array([find(i) for i in range(len(parent))])
    return roots[lab]

def flood_from_border(solid):
    """从边界洪泛可达的 ~solid 区域 -> reachable(bool)"""
    h, w = solid.shape
    reach = np.zeros((h, w), dtype=bool)
    stack = []
    for x in range(w):
        for y in (0, h-1):
            if not solid[y, x] and not reach[y, x]:
                reach[y, x] = True; stack.append((y, x))
    for y in range(h):
        for x in (0, w-1):
            if not solid[y, x] and not reach[y, x]:
                reach[y, x] = True; stack.append((y, x))
    while stack:
        y, x = stack.pop()
        for dy, dx in ((1,0),(-1,0),(0,1),(0,-1)):
            ny, nx = y+dy, x+dx
            if 0 <= ny < h and 0 <= nx < w and not solid[ny, nx] and not reach[ny, nx]:
                reach[ny, nx] = True; stack.append((ny, nx))
    return reach

def bleed_rgb(rgb, solid, iters=4):
    """把前景色向外扩 iters 圈，填到透明区域（防缩放时蓝灰边渗色）"""
    rgb = rgb.astype(np.float64).copy()
    known = solid.copy()
    for _ in range(iters):
        if known.all(): break
        acc = np.zeros_like(rgb); cnt = np.zeros(known.shape)
        for dy, dx in ((1,0),(-1,0),(0,1),(0,-1),(1,1),(1,-1),(-1,1),(-1,-1)):
            sh = np.roll(np.roll(rgb, dy, axis=0), dx, axis=1)
            shk = np.roll(np.roll(known, dy, axis=0), dx, axis=1).astype(np.float64)
            acc += sh * shk[..., None]; cnt += shk
        grow = (~known) & (cnt > 0)
        rgb[grow] = acc[grow] / cnt[grow][:, None]
        known = known | grow
    return rgb

def main():
    im = Image.open(SRC).convert("RGB")
    a = np.asarray(im).astype(np.float64)
    H, W, _ = a.shape
    ys, xs = np.mgrid[0:H, 0:W]
    X = (xs - W/2)/(W/2); Y = (ys - H/2)/(H/2)
    F = feat(X, Y, 4)
    warmth = a[..., 0] - a[..., 2]
    bg_like = warmth < -6
    sub = np.zeros_like(bg_like); sub[::3, ::3] = True
    sel = bg_like & sub
    A = F[sel]
    bgpred = np.stack([F @ np.linalg.lstsq(A, a[..., c][sel], rcond=None)[0] for c in range(3)], axis=-1)
    res = np.abs(a - bgpred).sum(axis=2)

    core = (warmth > -8) & (res > 22)
    core[:470, :] = False
    m = Image.fromarray((core*255).astype(np.uint8)).filter(ImageFilter.MedianFilter(3))
    core = np.asarray(m) > 127

    lab = label_components(core[470:])  # 只对底排区域做连通域
    comps = []
    for cid in np.unique(lab):
        if cid == 0: continue
        yy, xx = np.where(lab == cid)
        if len(yy) < 3000: continue
        y_bot = yy.max() + 470
        if y_bot < 600: continue     # 排除板上方的板角碎块
        comps.append((int(xx.min()), int(xx.max()), int(yy.min())+470, int(yy.max())+470, len(yy)))
    comps.sort(key=lambda c: c[0])
    print("found comps:", len(comps))
    for c in comps: print("   ", c)
    assert len(comps) == len(PROPS), "组件数与道具清单不一致"

    manifest = {"source": os.path.relpath(SRC, ROOT), "source_size": [W, H], "items": []}
    for (key, cn, th, foot, thg), (x0, x1, y0, y1, area) in zip(PROPS, comps):
        pad = 4
        bx0, bx1 = max(0, x0-pad), min(W-1, x1+pad)
        by0, by1 = max(0, y0-pad), min(H-1, y1+pad)
        local = core[by0:by1+1, bx0:bx1+1].copy()
        reach = flood_from_border(local)
        holes = (~local) & (~reach)
        local_filled = local | holes
        # 补洞面积仅记录
        # alpha: 0/255 → 轻羽化
        a8 = (local_filled*255).astype(np.uint8)
        alpha = np.asarray(Image.fromarray(a8).filter(ImageFilter.GaussianBlur(0.6))).astype(np.float64)
        alpha[local_filled & (alpha < 200)] = 255  # 实心区不透明
        rgb = bleed_rgb(a[by0:by1+1, bx0:bx1+1], local_filled, iters=4)
        rgba = np.dstack([np.clip(rgb, 0, 255), np.clip(alpha, 0, 255)]).astype(np.uint8)
        cut = Image.fromarray(rgba, "RGBA")
        # 裁到 alpha>0 紧包围盒
        bbox = cut.split()[3].point(lambda v: 255 if v > 8 else 0).getbbox()
        cut = cut.crop(bbox)
        cut.save(os.path.join(OUT_NATIVE, key + ".png"))
        wn, hn = cut.size
        scale = th / hn
        tw, thh = max(1, int(round(wn*scale))), th
        tgt = cut.resize((tw, thh), Image.LANCZOS)
        # 目标图透明边：alpha 极低处归零
        arr = np.asarray(tgt).copy(); arr[..., 3][arr[..., 3] < 8] = 0
        tgt = Image.fromarray(arr, "RGBA")
        tgt.save(os.path.join(OUT_TARGET, key + ".png"))
        manifest["items"].append({
            "id": key, "cn": cn, "native_px": [wn, hn], "target_px": [tw, thh],
            "scale": round(scale, 4), "target_h_cells": thg, "footprint_cells": foot,
            "holes_filled_px": int(holes.sum()), "src_bbox": [bx0, by0, bx1, by1],
            "anchor": "bottom_center (脚底=物件原点)",
        })
        print(f"{key}: native {wn}x{hn} -> target {tw}x{thh} (scale {scale:.3f}) holes={int(holes.sum())}")

    with open(os.path.join(ROOT, r"art\processed\20270102_s2_1_wl_asset_sample\manifest_props.json"), "w", encoding="utf-8") as f:
        json.dump(manifest, f, ensure_ascii=False, indent=2)

if __name__ == "__main__":
    main()
