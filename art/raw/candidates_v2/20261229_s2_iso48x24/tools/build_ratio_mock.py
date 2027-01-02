#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
build_ratio_mock.py — T-093 美术第①件：48 方格 vs 2:1(48×24) 比例/脚底锚点 MOCK。

定位（重要）：
- 这是**几何/比例/锚点验证标注图**，不是 8-kinds 地表、不是 iso 过渡件、不是最终美术成品；
  地面仅为 flat 线框灰盒（T-093：单格均质、无逐格 motif、无厚度），禁止当 tile 交付。
- 投影公式与 DS《T-092 iso 评估》§2/§8 对齐：
  iso = ((x/32-y/32+1)*W/2, (x/32+y/32+1)*H/2)，W=48,H=24，map_to_local(0,0)=(24,12)。
- 角色用 t086 占位 player_walk_8dir_8x8.png 第一行第 0 帧；实测可见高 37、cx=24、脚底边界 y=47。
- AO 为示意椭圆；正式接触阴影用 assets/jintu/fx/shadow_soft.png。

运行：python build_ratio_mock.py
输出：../mock/mock_square48.png, mock_iso48x24.png, mock_compare.png, mock_manifest.json
"""
import os, json, hashlib, datetime
from PIL import Image, ImageDraw, ImageFont

S = 2                       # 超采样倍数（坐标按设计像素，绘制时乘 S）
WD, HD = 540, 470
TW, TH = 48, 24             # T-093 锁定 iso 菱形
SQ = 48                     # 旧方格边长（仅对照）
NX, NY = 7, 5
CX, CY = 270, 208           # 网格原点（中心格锚点）在设计画布中的位置

ROOT = r"D:\GameDev\project\ashland-s2"
CHAR = os.path.join(ROOT, r"project\godot\assets\jintu\t086\player_walk_8dir_8x8.png")
OUTDIR = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "mock"))

# LAW-1301 色板
BG      = (43, 41, 51)      # #2B2933 外缘暗底
PANEL   = (52, 48, 62)
FILL    = (58, 51, 66)      # #3A3342 flat 灰盒
EDGE    = (86, 78, 100)
HILITE_F= (245, 158, 11, 46)
HILITE_E= (233, 212, 140)   # #E9D48C
CREAM   = (255, 233, 196)   # #FFE9C4 玩家
CYAN    = (56, 189, 248)    # #38BDF8 实测线
AMBER   = (245, 158, 11)    # #F59E0B 目标线
TXT     = (237, 230, 218)
MUT     = (178, 170, 190)

def font(size, bold=False):
    for p in (r"C:\Windows\Fonts\msyhbd.ttc" if bold else r"C:\Windows\Fonts\msyh.ttc",
              r"C:\Windows\Fonts\simhei.ttf", r"C:\Windows\Fonts\arial.ttf"):
        if os.path.exists(p):
            return ImageFont.truetype(p, size * S)
    return ImageFont.load_default()

F_T = font(15, True); F_L = font(11, True); F_S = font(9); F_XS = font(8)

def sha256(p):
    h = hashlib.sha256()
    with open(p, "rb") as f:
        for b in iter(lambda: f.read(1 << 16), b""):
            h.update(b)
    return h.hexdigest()

def sc(v): return int(round(v * S))

def text(d, xy, s, f, fill=TXT, anchor="la", stroke=2):
    x, y = xy
    d.text((sc(x), sc(y)), s, font=f, fill=fill, anchor=anchor,
           stroke_width=stroke, stroke_fill=(20, 18, 26))

def line(d, p0, p1, fill, w=1, dash=None):
    x0, y0, x1, y1 = p0[0]*S, p0[1]*S, p1[0]*S, p1[1]*S
    if not dash:
        d.line([x0, y0, x1, y1], fill=fill, width=max(1, w*S))
        return
    import math
    dx, dy = x1-x0, y1-y0
    L = math.hypot(dx, dy); n = max(1, int(L/(dash[0]*S)))
    on, off = dash
    for k in range(n+1):
        a = k*(on+off)*S/L
        b = min(1.0, (k*(on+off)+on)*S/L)
        if a >= 1: break
        d.line([x0+dx*a, y0+dy*a, x0+dx*b, y0+dy*b], fill=fill, width=max(1, w*S))

def poly(d, pts, fill, outline, w=1):
    q = [(sc(x), sc(y)) for x, y in pts]
    d.polygon(q, fill=fill, outline=outline)
    if w > 1:
        d.line(q+[q[0]], fill=outline, width=w*S)

def dim_v(d, x, y0, y1, color, label, side=1):
    line(d, (x, y0), (x, y1), color, 1)
    for y in (y0, y1):
        line(d, (x-4, y), (x+4, y), color, 1)
    text(d, (x + side*5, (y0+y1)/2), label, F_S, color,
         anchor="lm" if side > 0 else "rm")

def dim_h(d, y, x0, x1, color, label):
    line(d, (x0, y), (x1, y), color, 1)
    for x in (x0, x1):
        line(d, (x, y-4), (x, y+4), color, 1)
    text(d, ((x0+x1)/2, y+4), label, F_S, color, anchor="ma")

def load_char():
    sheet = Image.open(CHAR).convert("RGBA")
    frame = sheet.crop((0, 0, 48, 48))           # r0c0
    return frame.resize((48*S, 48*S), Image.NEAREST)

def draw_anchor_marks(d, ax, ay):
    # AO 示意椭圆（正式换 shadow_soft）
    d.ellipse([sc(ax-13), sc(ay-4), sc(ax+13), sc(ay+4)], fill=(18, 16, 24, 150))
    # 脚底锚点十字（玩家暖白）
    line(d, (ax-6, ay), (ax+6, ay), CREAM, 1)
    line(d, (ax, ay-6), (ax, ay+6), CREAM, 1)
    d.ellipse([sc(ax-2.5), sc(ay-2.5), sc(ax+2.5), sc(ay+2.5)], outline=CREAM, width=S)
    text(d, (ax+8, ay-9), "feet", F_XS, CREAM, anchor="lm")

def draw_measure(d, ax, ay, top_y, bottom_y):
    # 实测 37（左，青）
    dim_v(d, ax-30, top_y, bottom_y, CYAN, "37px", side=-1)
    # 目标 40（右，琥珀虚线）
    line(d, (ax+30, bottom_y-40), (ax+30, bottom_y), AMBER, 1, dash=(4, 3))
    for y in (bottom_y-40, bottom_y):
        line(d, (ax+26, y), (ax+34, y), AMBER, 1)
    text(d, (ax+36, bottom_y-20), "P2≈40 →1.20", F_XS, AMBER, anchor="lm")

def footer(d, lines):
    y = 372
    for s in lines:
        text(d, (24, y), s, F_XS, MUT, anchor="la", stroke=1)
        y += 15

def render_square(char):
    img = Image.new("RGBA", (WD*S, HD*S), BG+(255,))
    d = ImageDraw.Draw(img)
    text(d, (20, 14), "A · 旧 48 正方格（T-093 已停，仅几何对照）", F_T, TXT)
    text(d, (20, 36), "top-down square 48×48 · 1 逻辑格=1m=32 逻辑 px（仅渲染形状为方格）", F_XS, MUT)

    gx0, gy0 = CX - (NX*SQ)/2, CY - (NY*SQ)/2
    ci, cj = 3, 2
    for j in range(NY):
        for i in range(NX):
            x, y = gx0+i*SQ, gy0+j*SQ
            hi = (i == ci and j == cj)
            d.rectangle([sc(x), sc(y), sc(x+SQ), sc(y+SQ)],
                        fill=HILITE_F if hi else FILL,
                        outline=HILITE_E if hi else EDGE, width=(2 if hi else 1)*S)
    ax, ay = gx0+(ci+0.5)*SQ, gy0+(cj+0.5)*SQ
    # 角色：帧 cx=24、脚底边界 y=47
    img.alpha_composite(char, (sc(ax-24), sc(ay-47)))
    draw_anchor_marks(d, ax, ay)
    top_y, bot_y = ay-47+10, ay
    draw_measure(d, ax, ay, top_y, bot_y)
    dim_h(d, gy0+NY*SQ+16, gx0, gx0+SQ, MUT, "tile 边长 48")
    text(d, (CX, gy0-14), "48/37 = 1.30（t086 占位）；目标 48/40 = 1.20（P2 真 8 向）",
         F_L, CREAM, anchor="ma")
    footer(d, [
        "· 本图为 MOCK 比例/锚点验证：flat 线框灰盒，非 8-kinds 地表、非过渡件、非最终美术。",
        "· 逻辑内核零改动：Entity.pos / move_and_slide / walkmask(512×320) / 寻路 / 建造 / 碰撞。",
        "· AO 为示意椭圆，正式接触阴影用 assets/jintu/fx/shadow_soft.png；P2 真 8 向后复锁比例。",
        "· 依据 T-093（R-086 放行）、DS《T-092 iso 评估》§8；角色 sha 见 manifest。",
    ])
    return img.convert("RGB")

def iso_center(i, j):
    return CX + (i-j)*TW/2, CY + (i+j)*TH/2

def render_iso(char):
    img = Image.new("RGBA", (WD*S, HD*S), BG+(255,))
    d = ImageDraw.Draw(img)
    text(d, (20, 14), "B · 2:1 等距 DIAMOND_DOWN 48×24（T-093 锁定）", F_T, CREAM)
    text(d, (20, 36), "iso((x/32−y/32+1)·24, (x/32+y/32+1)·12)；map_to_local(0,0)=(24,12)（DS 实测）",
         F_XS, MUT)

    ci, cj = 3, 2
    cells = [(i, j) for j in range(NY) for i in range(NX)]
    cells.sort(key=lambda c: (c[0]+c[1]))
    for i, j in cells:
        cx, cy = iso_center(i, j)
        pts = [(cx, cy-TH/2), (cx+TW/2, cy), (cx, cy+TH/2), (cx-TW/2, cy)]
        hi = (i == ci and j == cj)
        poly(d, pts, HILITE_F if hi else FILL, HILITE_E if hi else EDGE, 2 if hi else 1)

    ax, ay = iso_center(ci, cj)
    img.alpha_composite(char, (sc(ax-24), sc(ay-47)))
    draw_anchor_marks(d, ax, ay)
    top_y, bot_y = ay-47+10, ay
    draw_measure(d, ax, ay, top_y, bot_y)
    # 菱形水平对角宽 = 48
    dim_h(d, ay+TH/2+14, ax-TW/2, ax+TW/2, MUT, "菱形宽 48（高 24）")
    text(d, (CX, 70), "48/37 = 1.30（t086 占位）；目标 48/40 = 1.20（P2 真 8 向）",
         F_L, CREAM, anchor="ma")
    footer(d, [
        "· 地表只画 flat 顶面菱形：格间无厚度/无描边花纹；厚度 lip 仅用于世界南缘与水岸外缘。",
        "· 角色/菌树/建筑/桥=自由精灵，脚底锚点进同一个 IsoYSort（y_sort_origin=feet），不做物件 tile。",
        "· decal 在 IsoYSort 之下独立 decal_sets；水=oa 地表 kind，通行只走 walkmask，不做 deep_water 粗阻挡。",
        "· 逻辑内核零改动；AO 正式用 shadow_soft.png；P2 真 8 向后按实测复锁。依据 T-093/R-086/T-092 §8。",
    ])
    return img.convert("RGB")

def main():
    os.makedirs(OUTDIR, exist_ok=True)
    char = load_char()
    outs = {
        "mock_square48.png": render_square(char),
        "mock_iso48x24.png": render_iso(char),
    }
    # compare 并排
    gap = 24
    cw = WD*S*2 + gap*S
    ch = HD*S + 40*S
    cmp = Image.new("RGB", (cw, ch), (32, 29, 39))
    d = ImageDraw.Draw(cmp)
    text(d, (cw/2/S, 12), "烬土 S2 · T-093 两版比例/锚点 MOCK（灰盒仅验证几何，非地表成品）",
         F_T, TXT, anchor="ma")
    cmp.paste(outs["mock_square48.png"], (0, 40*S))
    cmp.paste(outs["mock_iso48x24.png"], ((WD*S)+gap*S, 40*S))
    outs["mock_compare.png"] = cmp

    files = []
    for name, im in outs.items():
        p = os.path.join(OUTDIR, name)
        im.save(p)
        files.append(name)

    gen = os.path.abspath(__file__)
    manifest = {
        "id": "MOCK-20261229-RATIO-48X24",
        "type": "art_ratio_anchor_mock",
        "status": "mock_geometry_only_NOT_ground_art",
        "date": datetime.date.today().isoformat(),
        "owner": "豆包/art",
        "refs": ["T-093", "R-086", "T-092_iso评估_ART", "REC-20261229-ART-01"],
        "geometry": {
            "projection": "iso=((x/32-y/32+1)*W/2,(x/32+y/32+1)*H/2)",
            "tile_w": TW, "tile_h": TH, "square_compare": SQ,
            "logic_px_per_m": 32, "logic_cell": "1 cell = 1m",
            "godot": "TILE_SHAPE_ISOMETRIC / TILE_LAYOUT_DIAMOND_DOWN; map_to_local(0,0)=(24,12)",
        },
        "character": {
            "source": os.path.relpath(CHAR, ROOT),
            "sha256": sha256(CHAR),
            "frame": "first row col0 (48x48)",
            "visible_h_px": 37, "center_x": 24, "feet_y_boundary": 47,
            "ratio_now": round(TW/37, 3),
            "target_h_px_p2": 40, "target_ratio": 1.2,
            "anchor": "bottom-center feet -> cell center; IsoYSort y_sort_origin=feet",
        },
        "ao": "procedural ellipse placeholder; production asset assets/jintu/fx/shadow_soft.png",
        "not_included": [
            "8-kinds/生态可平铺地表", "iso DualGrid 16 件过渡与水岸", "decal iso 轴向重制",
            "大件切分/PPU 表", "南缘 lip", "P2 真 8 向",
        ],
        "generator": {"path": os.path.relpath(gen, ROOT), "sha256": sha256(gen)},
        "files": [],
    }
    for fn in sorted(os.listdir(OUTDIR)):
        if fn == "mock_manifest.json":
            continue
        p = os.path.join(OUTDIR, fn)
        if not os.path.isfile(p):
            continue
        rec = {
            "path": os.path.relpath(p, ROOT),
            "bytes": os.path.getsize(p),
            "sha256": sha256(p),
        }
        if fn in outs:
            rec["w"], rec["h"] = outs[fn].width, outs[fn].height
        manifest["files"].append(rec)
    mp = os.path.join(OUTDIR, "mock_manifest.json")
    with open(mp, "w", encoding="utf-8") as f:
        json.dump(manifest, f, ensure_ascii=False, indent=2)

    # 控制台回执用
    allfiles = sorted(os.listdir(OUTDIR))
    print("OUTDIR", OUTDIR)
    print("FILE_COUNT", len(allfiles), allfiles)
    for it in manifest["files"]:
        if "w" in it:
            print("PNG", it["path"], it["w"], "x", it["h"], it["sha256"][:12])
        else:
            print("DOC", it["path"], it["bytes"], it["sha256"][:12])
    print("MANIFEST", mp)

if __name__ == "__main__":
    main()
