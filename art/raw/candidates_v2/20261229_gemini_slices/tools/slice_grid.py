#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
slice_grid.py — 把 Gemini 多组件规则网格 sheet 按固定行列切成单件透明 PNG。

设计原则（对应 awesome-gamedev create-game-assets「normalize deterministically」）：
- 不相信生成图的网格/透明边，只按传入 rows/cols 等分，再在每格内按 alpha trim；
- 保留统一 padding，避免发光/软阴影/飞溅碎屑被裁掉；
- 同时输出：单件 PNG、带格线编号的原图 QA、棋盘底 contact QA、manifest(sha/bbox/pivot)。
- 不规则散布 sheet 不要用本脚本，后续用连通域切分器。

用法：
  python slice_grid.py --src "<sheet.png>" --rows 4 --cols 4 \
      --prefix mu_decal --outdir ../slices/mu_decal --qa ../qa
"""
import argparse, hashlib, json, os
from PIL import Image, ImageDraw

def sha256_file(p):
    h = hashlib.sha256()
    with open(p, "rb") as f:
        for b in iter(lambda: f.read(1 << 16), b""):
            h.update(b)
    return h.hexdigest()

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--src", required=True)
    ap.add_argument("--rows", type=int, required=True)
    ap.add_argument("--cols", type=int, required=True)
    ap.add_argument("--prefix", required=True)
    ap.add_argument("--outdir", required=True)
    ap.add_argument("--qa", required=True)
    ap.add_argument("--pad", type=int, default=10, help="trim 后四周保留像素")
    ap.add_argument("--alpha-threshold", type=int, default=16)
    ap.add_argument("--pivot", default="bottom-center",
                    help="记录用：decal=center / 建筑道具=bottom-center，最终以 DS 锚点表为准")
    args = ap.parse_args()

    os.makedirs(args.outdir, exist_ok=True)
    os.makedirs(args.qa, exist_ok=True)

    im = Image.open(args.src).convert("RGBA")
    W, H = im.size
    cw, ch = W / args.cols, H / args.rows
    cells_meta = []

    # 1) 编号格线 QA（在原图上）
    grid_qa = im.copy()
    gd = ImageDraw.Draw(grid_qa)
    for c in range(args.cols + 1):
        x = round(c * cw)
        gd.line([(x, 0), (x, H)], fill=(255, 80, 80, 220), width=2)
    for r in range(args.rows + 1):
        y = round(r * ch)
        gd.line([(0, y), (W, y)], fill=(255, 80, 80, 220), width=2)

    crops = []
    idx = 0
    for r in range(args.rows):
        for c in range(args.cols):
            x0, y0 = round(c * cw), round(r * ch)
            x1, y1 = round((c + 1) * cw), round((r + 1) * ch)
            cell = im.crop((x0, y0, x1, y1))
            alpha = cell.split()[3]
            mask = alpha.point(lambda p: 255 if p > args.alpha_threshold else 0)
            bb = mask.getbbox()
            if bb is None:
                continue  # 空格
            l, t, rr, b = bb
            l = max(0, l - args.pad); t = max(0, t - args.pad)
            rr = min(cell.width, rr + args.pad); b = min(cell.height, b + args.pad)
            crop = cell.crop((l, t, rr, b))
            name = f"{args.prefix}_{idx:02d}.png"
            outp = os.path.join(args.outdir, name)
            crop.save(outp)
            crops.append((name, crop))
            cells_meta.append({
                "file": name,
                "grid_row": r, "grid_col": c,
                "cell_box": [x0, y0, x1, y1],
                "trim_box_in_cell": [l, t, rr, b],
                "w": crop.width, "h": crop.height,
                "pivot_hint": args.pivot,
                "sha256": sha256_file(outp),
            })
            gd.text((x0 + 6, y0 + 4), f"{idx:02d}", fill=(255, 230, 120, 255))
            idx += 1

    src_base = os.path.basename(args.src)
    grid_path = os.path.join(args.qa, f"qa_grid_{args.prefix}.png")
    grid_qa.convert("RGB").save(grid_path, quality=90)

    # 2) 棋盘底 contact QA（暴露假透明/白边/残底）
    if crops:
        thumb_h = 180
        cols = min(4, len(crops))
        rows = (len(crops) + cols - 1) // cols
        tile = 220
        sheet = Image.new("RGBA", (cols * tile, rows * tile), (30, 30, 38, 255))
        dr = ImageDraw.Draw(sheet)
        for i, (name, cr) in enumerate(crops):
            cx, cy = (i % cols) * tile, (i // cols) * tile
            # checker
            for yy in range(0, tile - 24, 16):
                for xx in range(0, tile, 16):
                    col = (70, 70, 80, 255) if ((xx // 16 + yy // 16) % 2 == 0) else (48, 48, 56, 255)
                    dr.rectangle([cx + xx, cy + yy, cx + xx + 15, cy + yy + 15], fill=col)
            t = cr.copy()
            t.thumbnail((tile - 20, tile - 44))
            sheet.alpha_composite(t, (cx + (tile - t.width) // 2, cy + 8))
            dr.text((cx + 6, cy + tile - 20), name, fill=(235, 230, 220, 255))
        contact_path = os.path.join(args.qa, f"qa_contact_{args.prefix}.png")
        sheet.convert("RGB").save(contact_path, quality=90)
    else:
        contact_path = None

    manifest = {
        "source": args.src,
        "source_file": src_base,
        "source_sha256": sha256_file(args.src),
        "method": "fixed-grid equal split + per-cell alpha trim with pad",
        "rows": args.rows, "cols": args.cols, "pad": args.pad,
        "alpha_threshold": args.alpha_threshold,
        "pivot_hint_default": args.pivot,
        "note": "Gemini 多组件合集自动切分；命名为中性类型号，GLM 资源定名/分类与 DS PPU/锚点表为准。",
        "count": len(cells_meta),
        "cells": cells_meta,
        "qa": {"grid": grid_path, "contact": contact_path},
    }
    mp = os.path.join(os.path.dirname(args.outdir), f"slice_manifest_{args.prefix}.json")
    with open(mp, "w", encoding="utf-8") as f:
        json.dump(manifest, f, ensure_ascii=False, indent=2)
    print(f"OK {len(cells_meta)} slices -> {args.outdir}")
    print("QA", grid_path)
    print("QA", contact_path)
    print("MANIFEST", mp)

if __name__ == "__main__":
    main()
