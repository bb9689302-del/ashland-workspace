# -*- coding: utf-8 -*-
"""T-095 wl 黄昏营地一屏 mock —— 素材切分（只切真源，不新造美术）。
- decal：Gemini d431….png 4x4 地面斑块，白底羽化 -> 保留 RGB，合成时正片叠底（白=中性）。
- props：豆包(5).png 2x4 营地家具（灰底）-> 边缘 flood fill 去背 + 软 alpha。
- player：t086 第一行第 0 帧（保留帧格与脚底锚点 y≈47）。
输出切件 + 棋盘核对图 qa/slice_sheet.png。
"""
import os, math
import numpy as np
from PIL import Image, ImageDraw, ImageFont, ImageFilter

HERE = os.path.dirname(os.path.abspath(__file__))
PKG = os.path.dirname(HERE)
DECAL_DIR = os.path.join(PKG, "decals")
PROP_DIR = os.path.join(PKG, "props")
QA_DIR = os.path.join(PKG, "qa")
for d in (DECAL_DIR, PROP_DIR, QA_DIR):
    os.makedirs(d, exist_ok=True)

DESK = r"D:\GameDev\project\ashland-s2\art\raw\ref_desktop_20261229_night"
DECAL_SRC = os.path.join(DESK, "gemini_new", "Gemini_Generated_Image_d4318d6c40265155.png")
PROP_SRC = os.path.join(DESK, "doubao", "豆包 (5).png")
PLAYER_SRC = r"D:\GameDev\project\ashland-s2\project\godot\assets\jintu\t086\player_walk_8dir_8x8.png"

FONT = r"C:\Windows\Fonts\msyh.ttc"
def font(sz):
    try: return ImageFont.truetype(FONT, sz)
    except Exception: return ImageFont.load_default()

def trim_rgb(im, thresh=246, pad=10):
    a = np.asarray(im.convert("RGB"))
    mask = (a.min(axis=2) < thresh)  # 非白：任一通道明显低于白
    ys, xs = np.where(mask)
    if len(xs) == 0:
        return im
    x0, x1 = max(xs.min()-pad,0), min(xs.max()+pad, im.width)
    y0, y1 = max(ys.min()-pad,0), min(ys.max()+pad, im.height)
    return im.crop((x0,y0,x1,y1))

def cut_decals():
    im = Image.open(DECAL_SRC).convert("RGB")
    W,H = im.size; cw, ch = W//4, H//4
    out=[]
    for r in range(4):
        for c in range(4):
            cell = im.crop((c*cw, r*ch, (c+1)*cw, (r+1)*ch))
            t = trim_rgb(cell, 247, 12)
            name = f"decal_r{r+1}c{c+1}.png"
            t.save(os.path.join(DECAL_DIR, name))
            out.append((name, t))
    return out

def remove_bg_flood(cell, thresh=52):
    """从四边 flood 相近背景色 -> alpha；边缘轻羽化。内部同色金属不被抠穿。"""
    rgb = cell.convert("RGB")
    work = rgb.copy()
    w,h = work.size
    seeds = []
    for x in range(0,w,24):
        seeds += [(x,2),(x,h-3)]
    for y in range(0,h,24):
        seeds += [(2,y),(w-3,y)]
    fill = (255,0,255)
    for s in seeds:
        try:
            ImageDraw.floodfill(work, s, fill, thresh=thresh)
        except Exception:
            pass
    arr = np.asarray(work)
    bg = (np.abs(arr.astype(int) - np.array(fill)).sum(axis=2) < 60)
    alpha = np.where(bg, 0, 255).astype(np.uint8)
    am = Image.fromarray(alpha, "L").filter(ImageFilter.GaussianBlur(0.7))
    rgba = rgb.convert("RGBA")
    rgba.putalpha(am)
    # trim 到 alpha bbox
    bbox = am.point(lambda p: 255 if p>24 else 0).getbbox()
    if bbox:
        rgba = rgba.crop(bbox)
    return rgba

def _merge_segments(proj, thr, gap):
    idx = np.where(proj > thr)[0]
    if len(idx) == 0:
        return []
    segs=[]; s=idx[0]; prev=idx[0]
    for x in idx[1:]:
        if x-prev > gap:
            segs.append((s,prev)); s=x
        prev=x
    segs.append((s,prev))
    return segs

def cut_props():
    """手工归一化紧框（豆包5 为 2x4 但物件大小/间距不均，投影会桥接）；框内 flood 去灰底。"""
    im = Image.open(PROP_SRC).convert("RGB")
    W,H = im.size
    # (name, x0,y0,x1,y1) 归一化
    boxes = [
        ("stove_warm",       (0.325,0.045,0.505,0.415)),
        ("crate_metal",      (0.520,0.090,0.720,0.375)),
        ("workbench",        (0.735,0.065,0.985,0.425)),
        ("campfire_brazier", (0.475,0.470,0.675,0.945)),
        ("cart_tool",        (0.690,0.480,0.975,0.965)),
    ]
    out=[]
    for name,(nx0,ny0,nx1,ny1) in boxes:
        box=(int(nx0*W),int(ny0*H),int(nx1*W),int(ny1*H))
        cell=im.crop(box)
        rgba=remove_bg_flood(cell, thresh=58)
        fn=f"prop_{name}.png"
        rgba.save(os.path.join(PROP_DIR,fn))
        out.append((fn,rgba))
    return out

def cut_player():
    im = Image.open(PLAYER_SRC)
    w,h = im.size
    fw, fh = w//8, h//8
    f = im.crop((0,0,fw,fh))
    if f.mode != "RGBA":
        f = f.convert("RGBA")
        a = np.asarray(f)
        # 若实为白底：近白转透明（角色为深衣，安全）
        white = (a[...,:3].min(axis=2) > 238)
        al = np.where(white,0,255).astype(np.uint8)
        f.putalpha(Image.fromarray(al,"L").filter(ImageFilter.GaussianBlur(0.4)))
    fn = "player_t086_f0.png"
    f.save(os.path.join(PROP_DIR, fn))
    return [(fn, f)]

def sheet(items, path, cols=5, cellh=260, labelh=26):
    f = font(15)
    rows = math.ceil(len(items)/cols)
    cw = 300
    canvas = Image.new("RGBA",(cols*cw, rows*(cellh+labelh)),(38,35,44,255))
    d = ImageDraw.Draw(canvas)
    for i,(name,im) in enumerate(items):
        r,c = divmod(i,cols)
        x0,y0 = c*cw, r*(cellh+labelh)
        # 棋盘
        for yy in range(0,cellh,16):
            for xx in range(0,cw,16):
                col=(52,49,60,255) if ((xx//16+yy//16)%2==0) else (44,41,52,255)
                d.rectangle([x0+xx,y0+yy,x0+xx+15,y0+yy+15],fill=col)
        t = im.copy().convert("RGBA")
        t.thumbnail((cw-20,cellh-16), Image.LANCZOS)
        canvas.alpha_composite(t,(x0+(cw-t.width)//2, y0+8+(cellh-16-t.height)//2))
        d.text((x0+8,y0+cellh+4), name, font=f, fill=(235,228,214,255))
    canvas.convert("RGB").save(path, quality=88)
    print("sheet ->", path, canvas.size)

if __name__ == "__main__":
    dec = cut_decals(); print("decals", len(dec))
    props = cut_props(); print("props", len(props))
    pl = cut_player(); print("player", pl[0][0], pl[0][1].size)
    sheet(dec, os.path.join(QA_DIR,"slice_decals.jpg"), cols=4, cellh=240)
    sheet(props+pl, os.path.join(QA_DIR,"slice_props.jpg"), cols=3, cellh=300)
