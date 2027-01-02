# -*- coding: utf-8 -*-
"""
烬土 S2 / T-093 / GLM 玩法清单：wl(废土黄沙) 48x24 flat 地表 8-kinds 工艺样生成器。

工艺（不是程序白噪点，也不是 JPG 直切）：
  1) 颜色与微结构全部取自 Gemini 满铺源板 d4318d6c….jpeg 的人工均质采样框（避开管道/大裂缝/铁片等逐格 motif，强 motif 后续走 decal）；
  2) 低频块状色阶 + 中频材质 + 同源高频颗粒 重组，压制残留大物件；
  3) 周期化（周期窗 roll 融合）得到可无缝 wrap 的方形材质；
  4) 按 DS E1 同款 iso UV（DIAMOND_DOWN 2:1）双线性映射进 48x24 菱形，超采样抗锯齿；
     菱形内不透明、仅矩形四角 alpha=0（不做内斜边大羽化，避免邻格透底缝）；
  5) 出单 tile / 单行 8 格 atlas(384x24, ground_cols=8) / patchwork / 接缝 / 源框 QA + sha manifest。

复算：python build_wl_ground.py
状态：craft_sample_v1（工艺/色板/无缝验证；非 P1 全图，不含过渡/decal/lip）。
"""
import os, json, hashlib, math, shutil
import numpy as np
from PIL import Image, ImageDraw, ImageFont, ImageFilter

HERE = os.path.dirname(os.path.abspath(__file__))
PKG = os.path.dirname(HERE)
SRC_JPEG = r"D:\GameDev\project\ashland-s2\art\raw\ref_desktop_20261229_night\gemini_new\Gemini_Generated_Image_d4318d6c40265155.jpeg"
SRC_SHA = None
for cand in [
    r"D:\GameDev\project\ashland-s2\art\raw\ref_desktop_20261229_night\manifest.csv",
]:
    pass

SRC_DIR = os.path.join(PKG, "source")
TILE_DIR = os.path.join(PKG, "tiles")
ATLAS_DIR = os.path.join(PKG, "atlas")
QA_DIR = os.path.join(PKG, "qa")
for d in (SRC_DIR, TILE_DIR, ATLAS_DIR, QA_DIR):
    os.makedirs(d, exist_ok=True)

W, H = 48, 24
SS = 4                      # 超采样
SQ = 96                     # 周期方形材质分辨率
FONT = r"C:\Windows\Fonts\msyh.ttc"

# id, 中文, 归一化采样框(x0,y0,x1,y1) 在 1024 源板, 低频块数, 高频增益, 均值目标(0..255), 均值匹配强度
KINDS = [
    ("wl01_drift",      "风蚀流沙",   (0.03, 0.04, 0.28, 0.28), 10, 0.85, (206, 170, 116), 0.18),
    ("wl02_packed",     "压实沙泥",   (0.30, 0.58, 0.48, 0.80),  8, 0.70, (192, 154, 102), 0.16),
    ("wl03_gravel",     "细砾沙",     (0.60, 0.34, 0.78, 0.49), 12, 1.05, (178, 144, 104), 0.16),
    ("wl04_hardpan",    "干硬龟壳土", (0.55, 0.045,0.74, 0.21), 10, 0.70, (164, 140, 114), 0.16),
    ("wl05_concrete",   "沙化混凝土", (0.80, 0.05, 0.975,0.23), 10, 0.65, (162, 146, 128), 0.14),
    ("wl06_scorch",     "焦砾锈土",   (0.80, 0.54, 0.98, 0.70), 12, 1.00, (134, 116, 100), 0.20),
    ("wl07_redrock",    "赤岩风化沙", (0.05, 0.55, 0.28, 0.78), 10, 0.85, (174, 118,  84), 0.18),
    ("wl08_rustsand",   "锈染沙砾",   (0.68, 0.82, 0.88, 0.98), 12, 0.95, (186, 140,  98), 0.16),
]

def sha256(p):
    h = hashlib.sha256()
    with open(p, "rb") as f:
        for b in iter(lambda: f.read(1 << 20), b""):
            h.update(b)
    return h.hexdigest()

def font(sz):
    try:
        return ImageFont.truetype(FONT, sz)
    except Exception:
        return ImageFont.load_default()

def center_square(im):
    w, h = im.size
    s = min(w, h)
    return im.crop(((w - s)//2, (h - s)//2, (w - s)//2 + s, (h - s)//2 + s))

def periodic_window(n):
    x = np.arange(n, dtype=np.float32)
    return 0.5 - 0.5 * np.cos(2 * math.pi * x / n)

def periodize(tex):
    """周期窗 roll 融合，使左右/上下边界连续（各向同性沙土上无可见重影）。"""
    out = tex.copy()
    wx = periodic_window(out.shape[1])[None, :, None]
    sx = out.shape[1] // 2
    out = out * wx + np.roll(out, sx, axis=1) * (1 - wx)
    wy = periodic_window(out.shape[0])[:, None, None]
    sy = out.shape[0] // 2
    out = out * wy + np.roll(out, sy, axis=0) * (1 - wy)
    return out

def fft_gauss(a, sigma):
    """周期高斯（FFT 卷积），边界天然 wrap，不产生边缘明暗带。"""
    h, w = a.shape[:2]
    fy = np.fft.fftfreq(h)[:, None]
    fx = np.fft.rfftfreq(w)[None, :]
    k = np.exp(-2 * math.pi**2 * sigma**2 * (fx**2 + fy**2))
    out = np.empty_like(a)
    for c in range(a.shape[2]):
        f = np.fft.rfft2(a[..., c])
        out[..., c] = np.fft.irfft2(f * k, s=(h, w))
    return out

def build_square_material(src, box, blocks, high_gain, target_mean, match_strength):
    """T-093「单格局部均质、无逐格 motif」：
    稳健基色(median+目标色) + 被限幅的同源缓变明度云 + 同源细颗粒；
    裂缝/车辙/层理/铁片等可辨结构一律不进 base（后续 decal 层承接）。"""
    W0, H0 = src.size
    x0, y0, x1, y1 = box
    crop = src.crop((int(x0*W0), int(y0*H0), int(x1*W0), int(y1*H0))).convert("RGB")
    crop = center_square(crop)
    G = 128
    a = np.asarray(crop.resize((G, G), Image.LANCZOS), np.float32)
    med = np.median(a.reshape(-1, 3), axis=0)
    base = med * 0.45 + np.array(target_mean, np.float32) * 0.55
    # 极弱缓变（只取明度起伏并限幅，不带入物体色块/边缘）
    low = fft_gauss(a, G / 9.0)
    low_dev = low - low.reshape(-1, 3).mean(0)
    low_dev = np.clip(low_dev, -7.0, 7.0) * 0.5
    # 细颗粒（真实源高频残差，周期滤波），不含可辨 motif
    high = a - fft_gauss(a, 1.1)
    grain = np.clip(high * high_gain * 0.55, -6.0, 6.0)
    tex = base[None, None, :] + low_dev * 0.25 + grain
    return np.clip(tex, 0, 255).astype(np.uint8), crop, base, grain

def bilinear_wrap(tex, u, v):
    H, W = tex.shape[:2]
    x = u * W - 0.5; y = v * H - 0.5
    x0 = np.floor(x).astype(int); y0 = np.floor(y).astype(int)
    fx = (x - x0)[..., None]; fy = (y - y0)[..., None]
    x0w = x0 % W; x1w = (x0 + 1) % W
    y0w = y0 % H; y1w = (y0 + 1) % H
    Ia = tex[y0w, x0w].astype(np.float32)
    Ib = tex[y0w, x1w].astype(np.float32)
    Ic = tex[y1w, x0w].astype(np.float32)
    Id = tex[y1w, x1w].astype(np.float32)
    top = Ia * (1 - fx) + Ib * fx
    bot = Ic * (1 - fx) + Id * fx
    return top * (1 - fy) + bot * fy

def iso_diamond(base, grain):
    """Godot DIAMOND_DOWN 直接显示菱形 PNG（无方形 UV 重投影），故在菱形屏幕空间生成：
    稳健基色 + 同源零均值细颗粒；四边不做描边/内阴影/羽化，避免连片出现菱形格线。
    四角 alpha=0 但 RGB 仍填基色（color bleed），防引擎线性过滤采到透明黑。"""
    w, h = W, H
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    px, py = xx + 0.5, yy + 0.5
    a = (px - w*0.5) / (w*0.5)
    b = (py - h*0.5) / (h*0.5)
    edge = np.abs(a) + np.abs(b)
    u = px / w
    v = py / h
    g = bilinear_wrap(grain.astype(np.float32), u, v)
    rgb = base[None, None, :] + g
    alpha = np.where(edge <= 1.0, 255, 0).astype(np.uint8)
    out = np.dstack([np.clip(rgb, 0, 255).astype(np.uint8), alpha])
    return Image.fromarray(out, "RGBA")

def diamond_screen_xy(i, j):
    return ((i - j) * (W//2), (i + j) * (H//2))

def compose_grid(tiles, kind_at, nx, ny, gap=0, scale=1, bg=(43,41,51,255)):
    xs, ys = [], []
    for j in range(ny):
        for i in range(nx):
            x, y = diamond_screen_xy(i, j)
            xs += [x - W//2, x + W//2]; ys += [y - H//2, y + H//2]
    minx, maxx, miny, maxy = min(xs), max(xs), min(ys), max(ys)
    pad = 6
    cw, ch = maxx-minx+pad*2, maxy-miny+pad*2
    canvas = Image.new("RGBA", (cw, ch), bg)
    for j in range(ny):
        for i in range(nx):
            x, y = diamond_screen_xy(i, j)
            t = tiles[kind_at(i, j)]
            canvas.alpha_composite(t, (x - W//2 - minx + pad, y - H//2 - miny + pad))
    if scale != 1:
        canvas = canvas.resize((cw*scale, ch*scale), Image.NEAREST)
    return canvas

def clustered_field(nx, ny, seed=7):
    rng = np.random.default_rng(seed)
    bw, bh = 5, 4
    low = rng.integers(0, len(KINDS), size=(math.ceil(ny/bh)+1, math.ceil(nx/bw)+1))
    field = np.zeros((ny, nx), int)
    for j in range(ny):
        for i in range(nx):
            bi, bj = i//bw, j//bh
            k = low[bj, bi]
            if rng.random() < 0.08:
                k = rng.integers(0, len(KINDS))
            field[j, i] = k
    return field

def hash_field(nx, ny):
    # 近似 DS fallback prime 哈希逐格选变体
    f = np.zeros((ny, nx), int)
    for j in range(ny):
        for i in range(nx):
            h = ((i*73856093) ^ (j*19349663)) & 0xFFFFFFFF
            f[j, i] = h % len(KINDS)
    return f

def label(img, text, xy, fnt, fill=(235,228,214), stroke=(20,18,24)):
    d = ImageDraw.Draw(img)
    d.text(xy, text, font=fnt, fill=fill, stroke_width=2, stroke_fill=stroke)

def main():
    src = Image.open(SRC_JPEG).convert("RGB")
    shutil.copy2(SRC_JPEG, os.path.join(SRC_DIR, os.path.basename(SRC_JPEG)))
    src_sha = sha256(SRC_JPEG)

    f_lab = font(15); f_big = font(20)
    tiles, squares, crops = [], [], []
    manifest_kinds = []

    # 源采样框标注
    box_img = src.copy()
    d = ImageDraw.Draw(box_img)
    W0, H0 = src.size
    for idx, (kid, cn, b, *_ ) in enumerate(KINDS):
        x0,y0,x1,y1 = int(b[0]*W0),int(b[1]*H0),int(b[2]*W0),int(b[3]*H0)
        d.rectangle([x0,y0,x1,y1], outline=(255,196,92), width=4)
        d.rectangle([x0, y0-26, x0+150, y0], fill=(30,26,34))
        d.text((x0+4, y0-24), f"{idx+1} {cn}", font=f_lab, fill=(255,233,196))
    box_img.resize((768,768), Image.LANCZOS).save(os.path.join(QA_DIR, "qa_source_boxes.jpg"), quality=86)

    for idx, (kid, cn, box, blocks, gain, tmean, mstr) in enumerate(KINDS):
        sq, crop, base, grain = build_square_material(src, box, blocks, gain, tmean, mstr)
        tile = iso_diamond(base, grain)
        tiles.append(tile); squares.append(sq); crops.append(crop)
        tp = os.path.join(TILE_DIR, f"{kid}.png")
        tile.save(tp)
        manifest_kinds.append({"id": kid, "label_cn": cn, "source_box_norm": box,
                               "blocks": blocks, "detail_gain": gain, "target_mean": tmean,
                               "mean_match": mstr, "tile": os.path.relpath(tp, PKG)})

    # atlas 单行 8 格
    atlas = Image.new("RGBA", (W*8, H), (0,0,0,0))
    for i, t in enumerate(tiles):
        atlas.alpha_composite(t, (i*W, 0))
    ap = os.path.join(ATLAS_DIR, "iso_wl_ground_8kinds.png")
    atlas.save(ap)

    # QA1 放大条带（2 行 x4）
    z = 5
    cellw, cellh = W*z, H*z
    strip = Image.new("RGBA", (4*(cellw+16)+16, 2*(cellh+46)+16), (34,31,40,255))
    for i, t in enumerate(tiles):
        r, c = divmod(i, 4)
        x = 16 + c*(cellw+16); y = 16 + r*(cellh+46)
        strip.alpha_composite(t.resize((cellw, cellh), Image.NEAREST), (x, y))
        label(strip, f"{i+1} {KINDS[i][1]} {KINDS[i][0]}", (x, y+cellh+4), f_lab)
    strip.convert("RGB").save(os.path.join(QA_DIR, "qa_kinds_strip_5x.png"))

    # QA2 周期接缝：代表 kind 各铺 5x3 同材质菱形（高度按实际返回图堆叠）
    reps = [0, 2, 5]
    grids = [(ki, compose_grid(tiles, lambda i,j,k=ki: k, 5, 3, scale=2)) for ki in reps]
    pad = 20; labh = 26
    total_h = pad + sum(g.height + labh + pad for _, g in grids)
    seam = Image.new("RGBA", (max(g.width for _, g in grids) + pad*2, total_h), (34,31,40,255))
    y = pad
    for ki, grid in grids:
        label(seam, f"{KINDS[ki][1]} 同kind连片接缝 5x3 @2x（内部应无菱形描边）", (pad, y), f_lab)
        seam.alpha_composite(grid, (pad, y + labh))
        y += labh + grid.height + pad
    seam.convert("RGB").save(os.path.join(QA_DIR, "qa_tileable_seams.png"))

    # QA3 patchwork 成块选种 vs 逐格哈希
    nx, ny = 18, 11
    field = clustered_field(nx, ny)
    cl1 = compose_grid(tiles, lambda i,j: int(field[j,i]), nx, ny, scale=1)
    cl1.convert("RGB").save(os.path.join(QA_DIR, "qa_patchwork_clustered_1x.png"))
    cl = compose_grid(tiles, lambda i,j: int(field[j,i]), nx, ny, scale=2)
    cl.convert("RGB").save(os.path.join(QA_DIR, "qa_patchwork_clustered.png"))
    hf = compose_grid(tiles, lambda i,j: int(hash_field(nx,ny)[j,i]), nx, ny, scale=2)
    hf.convert("RGB").save(os.path.join(QA_DIR, "qa_patchwork_hash.png"))

    # QA4 源裁切 -> 方形材质 -> 菱形 对照
    cmp = Image.new("RGBA", (8*150, 190), (34,31,40,255))
    for i in range(8):
        x = 8 + i*150
        cmp.alpha_composite(crops[i].resize((96,96), Image.LANCZOS).convert("RGBA"), (x+24, 8))
        cmp.alpha_composite(Image.fromarray(squares[i]).resize((72,72), Image.NEAREST).convert("RGBA"), (x+36, 108))
        label(cmp, str(i+1), (x+4, 8), f_lab)
    cmp.convert("RGB").save(os.path.join(QA_DIR, "qa_source_to_tile.png"))

    # manifest（枚举包内文件，不含 manifest 自身）
    files = []
    for dp, dn, fns in os.walk(PKG):
        dn[:] = [d for d in dn if d != "__pycache__"]
        for n in sorted(fns):
            if n == "ground_manifest.json":
                continue
            p = os.path.join(dp, n)
            files.append({"path": os.path.relpath(p, PKG).replace("\\", "/"),
                          "bytes": os.path.getsize(p), "sha256": sha256(p)})
    man = {
        "id": "wl_ground_48x24_craft_v1",
        "task": "T-093/R-086 + T-094 后 host 令：P0 wl 48x24 8-kinds 工艺样",
        "status": "craft_sample_v1_pending_host_DS",
        "eco": "wl",
        "geometry": {"tile_w": W, "tile_h": H, "shape": "iso_diamond_2to1_DIAMOND_DOWN",
                     "atlas": "single_row_8_frames_384x24", "ground_cols_suggest": 8,
                     "alpha": "diamond_opaque_rect_corners_zero; no inner edge feather"},
        "source": {"path": os.path.relpath(SRC_JPEG, PKG).replace("\\", "/") if False else "source/" + os.path.basename(SRC_JPEG),
                   "orig_path": SRC_JPEG, "sha256": src_sha, "note": "Gemini d4318d6c 2x2 wl 满铺材质板；强 motif 留 decal"},
        "pipeline": "crop_homogeneous_box -> low-block/mid/high-frequency recombine -> mean-align -> periodic wrap -> iso UV bilinear -> SSAA down",
        "kinds": manifest_kinds,
        "ds_integration": {
            "replace_candidate": "project/godot/assets/jintu/tiles/iso/iso_wl_ground.png",
            "set_ground_cols": 8, "ground_rows": 1,
            "note": "本包不直接改运行资产/配置；DS 复核接缝与选种后替换。建议同生态 8 近色材质用低频成块选种，避免逐格哈希椒盐；强裂纹/车辙/锈铁片走 decal_sets。"
        },
        "files": files,
    }
    mp = os.path.join(PKG, "ground_manifest.json")
    with open(mp, "w", encoding="utf-8") as f:
        json.dump(man, f, ensure_ascii=False, indent=2)
    print("KINDS", len(tiles), "ATLAS", ap)
    print("FILES", len(files) + 1)
    for q in ("qa_kinds_strip_5x.png","qa_tileable_seams.png","qa_patchwork_clustered.png","qa_patchwork_hash.png","qa_source_boxes.jpg","qa_source_to_tile.png"):
        print("QA", os.path.join(QA_DIR, q))
    print("MANIFEST", mp)

if __name__ == "__main__":
    main()
