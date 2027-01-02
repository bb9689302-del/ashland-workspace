#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
qa_backdrop.py — 把切好的透明 PNG 铺到指定实机底色上验收（halo/矩形边/羽化融合）。
棋盘底只能证明有 alpha，不能证明在游戏地表上干净；本脚本用 LAW-1301 地表基准色。

用法：
  python qa_backdrop.py --slices ../slices/mu_decal \
      --color 58,51,66 --out ../qa/qa_on_mu_ground.png --columns 4
"""
import argparse, glob, os
from PIL import Image, ImageDraw

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--slices", required=True)
    ap.add_argument("--color", default="58,51,66", help="R,G,B，LAW-1301 腐海灰紫 #3A3342")
    ap.add_argument("--out", required=True)
    ap.add_argument("--columns", type=int, default=4)
    ap.add_argument("--cell", type=int, default=240)
    ap.add_argument("--label", action="store_true", default=True)
    args = ap.parse_args()

    bg = tuple(int(x) for x in args.color.split(","))
    files = sorted(glob.glob(os.path.join(args.slices, "*.png")))
    files = [f for f in files if not os.path.basename(f).startswith("slice_manifest")]
    if not files:
        raise SystemExit("no png in " + args.slices)

    cols = args.columns
    rows = (len(files) + cols - 1) // cols
    label_h = 22
    sheet = Image.new("RGB", (cols * args.cell, rows * (args.cell + label_h)), bg)
    dr = ImageDraw.Draw(sheet)

    for i, f in enumerate(files):
        r, c = divmod(i, cols)
        x0, y0 = c * args.cell, r * (args.cell + label_h)
        # 细格线，仅用于看单件边界
        dr.rectangle([x0, y0, x0 + args.cell - 1, y0 + args.cell - 1],
                     outline=(255, 255, 255, 28))
        im = Image.open(f).convert("RGBA")
        im.thumbnail((args.cell - 16, args.cell - 16), Image.LANCZOS)
        px = x0 + (args.cell - im.width) // 2
        py = y0 + (args.cell - im.height) // 2
        sheet.paste(im, (px, py), im)
        dr.text((x0 + 6, y0 + args.cell + 4), os.path.basename(f)[:-4],
                fill=(226, 220, 210))

    os.makedirs(os.path.dirname(args.out), exist_ok=True)
    sheet.save(args.out, quality=92)
    print("OK", args.out, sheet.size, "on", bg, "n=", len(files))

if __name__ == "__main__":
    main()
