#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""S2.1 全新 UI kit 程序化生成器（PIL，确定性 random seed=42）。

输出：
  project/godot/assets/ui_s2/*.png + kit_manifest.json
  project/launcher/ashland.ico (16/24/32/48/64/128/256) + ashland_icon_256.png
  art/processed/20270102_s2_ui_kit/ 归档副本 + contact_sheet.jpg + README_交付说明_v1.md

纪律：纯 PIL 程序化绘制，不读外部图片、不 AI 重画；不写 config/工程代码；
ui_s2/ 与 launcher/ 为本单新建目录，不改动旧 assets/jintu/ui/。
"""
import os
import json
import math
import hashlib
import random
from PIL import Image, ImageDraw, ImageFont, ImageFilter

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
UI = os.path.join(ROOT, "project", "godot", "assets", "ui_s2")
LAUNCH = os.path.join(ROOT, "project", "launcher")
ARCH = os.path.join(ROOT, "art", "processed", "20270102_s2_ui_kit")
ARCH_CONTACT = os.path.join(ARCH, "contacts")
FONT_PATH = os.path.join(ROOT, "project", "godot", "assets", "fonts",
                         "LXGWWenKai-Regular.ttf")
SEED = 42
random.seed(SEED)

PALETTE = {
    "bg_deep": "#0E0B12",
    "panel": "#1B1622",
    "panel_border": "#3A3246",
    "inner_highlight": "#6B5B7A",
    "brass": "#C89B5A",
    "brass_dim": "#8C693C",
    "fire": "#E88A48",
    "fire_hi": "#FFB25C",
    "fire_deep": "#A8562A",
    "cool": "#7FC8D8",
    "text_warm": "#F2E9DA",
    "inset": "#120F18",
    "inset_border": "#2A2434",
    "secondary": "#2A2434",
    "secondary_border": "#5A4E6E",
    "danger": "#8E3B36",
    "danger_hi": "#B84A40",
    "danger_deep": "#6E2C2A",
    "danger_border": "#F2665E",
    "slot": "#221C2C",
}


def hx(c):
    c = c.lstrip("#")
    return tuple(int(c[i:i + 2], 16) for i in (0, 2, 4))


def vgrad(w, h, top, bot):
    """垂直渐变 RGBA。top/bot 为 rgb 三元组。"""
    img = Image.new("RGBA", (w, h))
    d = ImageDraw.Draw(img)
    for y in range(h):
        t = y / max(1, h - 1)
        r = round(top[0] + (bot[0] - top[0]) * t)
        g = round(top[1] + (bot[1] - top[1]) * t)
        b = round(top[2] + (bot[2] - top[2]) * t)
        d.line([(0, y), (w, y)], fill=(r, g, b, 255))
    return img


def add_noise(img, strength=5):
    """确定性微噪点（低强度，叠加在 RGB 上，不改透明边缘）。"""
    w, h = img.size
    px = img.load()
    for _ in range(w * h // 6):
        x = random.randrange(w)
        y = random.randrange(h)
        r, g, b, a = px[x, y]
        if a < 20:
            continue
        n = random.randrange(-strength, strength + 1)
        px[x, y] = (max(0, min(255, r + n)),
                    max(0, min(255, g + n)),
                    max(0, min(255, b + n)), a)
    return img


def rr(draw, box, r, **kw):
    draw.rounded_rectangle(box, radius=r, **kw)


# ---------------------------------------------------------------- builders

def b_panel_frame():
    w = h = 64
    img = vgrad(w, h, hx("#1E1826"), hx("#16121C"))
    add_noise(img, 5)
    d = ImageDraw.Draw(img)
    rr(d, (1, 1, w - 2, h - 2), 6, outline=hx("#3A3246"), width=2)
    rr(d, (3, 3, w - 4, h - 4), 4, outline=hx("#6B5B7A"), width=1)
    # 四角黄铜铆钉
    for cx, cy in ((8, 8), (w - 8, 8), (8, h - 8), (w - 8, h - 8)):
        d.ellipse((cx - 3, cy - 3, cx + 3, cy + 3), fill=hx("#C89B5A"))
        d.ellipse((cx - 1, cy - 1, cx + 1, cy + 1), fill=hx("#8C693C"))
    return img


def b_panel_inset():
    w = h = 48
    img = vgrad(w, h, hx("#100D15"), hx("#0C0A10"))
    add_noise(img, 4)
    d = ImageDraw.Draw(img)
    rr(d, (1, 1, w - 2, h - 2), 5, outline=hx("#2A2434"), width=2)
    d.line([(3, 3), (w - 4, 3)], fill=hx("#060508"), width=1)   # 顶部内阴影
    d.line([(3, h - 4), (w - 4, h - 4)], fill=hx("#3A3246"), width=1)  # 底部微高光
    return img


def _button(w, h, top, bot, border, hi_line, r=8):
    img = vgrad(w, h, top, bot)
    add_noise(img, 4)
    d = ImageDraw.Draw(img)
    rr(d, (1, 1, w - 2, h - 2), r, outline=border, width=2)
    d.line([(3, 2), (w - 4, 2)], fill=hi_line, width=1)
    return img


def b_primary_normal():
    return _button(48, 36, hx("#C9743A"), hx("#A8562A"),
                   hx("#7A3E1E"), hx("#FFB25C"))


def b_primary_hover():
    return _button(48, 36, hx("#E88A48"), hx("#C9743A"),
                   hx("#FFB25C"), hx("#FFD9A0"))


def b_primary_pressed():
    return _button(48, 36, hx("#9A4E24"), hx("#7A3E1E"),
                   hx("#5E2F16"), hx("#B86A38"))


def b_primary_disabled():
    return _button(48, 36, hx("#4A4152"), hx("#3A3344"),
                   hx("#2E2836"), hx("#5A5064"))


def b_secondary_normal():
    return _button(48, 36, hx("#322A40"), hx("#262030"),
                   hx("#5A4E6E"), hx("#6E5F84"))


def b_secondary_hover():
    return _button(48, 36, hx("#3E3450"), hx("#302840"),
                   hx("#C89B5A"), hx("#8A769E"))


def b_secondary_pressed():
    return _button(48, 36, hx("#221C2C"), hx("#1A1522"),
                   hx("#40364E"), hx("#4E425E"))


def b_secondary_disabled():
    return _button(48, 36, hx("#38323E"), hx("#2C2730"),
                   hx("#26222A"), hx("#443E48"))


def b_danger_normal():
    return _button(48, 36, hx("#8E3B36"), hx("#6E2C2A"),
                   hx("#F2665E"), hx("#C75A50"))


def b_danger_hover():
    return _button(48, 36, hx("#B84A40"), hx("#8E3B36"),
                   hx("#FF7E74"), hx("#E86A5E"))


def b_danger_pressed():
    return _button(48, 36, hx("#6E2C2A"), hx("#562220"),
                   hx("#B84A40"), hx("#8E3B36"))


def b_tab_active():
    w, h = 48, 32
    img = vgrad(w, h, hx("#241E2E"), hx("#1B1622"))
    add_noise(img, 4)
    d = ImageDraw.Draw(img)
    rr(d, (1, 1, w - 2, h - 2), 5, outline=hx("#3A3246"), width=1)
    # 底部残火橙亮条
    d.rectangle((4, h - 5, w - 5, h - 3), fill=hx("#FFB25C"))
    d.rectangle((4, h - 3, w - 5, h - 3), fill=hx("#E88A48"))
    d.line([(3, 2), (w - 4, 2)], fill=hx("#6B5B7A"), width=1)
    return img


def b_tab_inactive():
    w, h = 48, 32
    img = Image.new("RGBA", (w, h), hx("#1A1521") + (255,))
    add_noise(img, 4)
    d = ImageDraw.Draw(img)
    rr(d, (1, 1, w - 2, h - 2), 5, outline=hx("#2A2434"), width=1)
    return img


def b_bar_track():
    w, h = 32, 18
    img = Image.new("RGBA", (w, h), hx("#0E0B12") + (255,))
    d = ImageDraw.Draw(img)
    rr(d, (1, 1, w - 2, h - 2), 6, outline=hx("#3A3246"), width=1)
    d.line([(3, 2), (w - 4, 2)], fill=hx("#060508"), width=1)
    return img


def b_bar_fill():
    w, h = 32, 18
    img = vgrad(w, h, hx("#FFFFFF"), hx("#C6C6D0"))
    d = ImageDraw.Draw(img)
    d.line([(3, 1), (w - 4, 1)], fill=(255, 255, 255, 255), width=1)
    return img


def _slot_base():
    w = h = 64
    img = vgrad(w, h, hx("#262030"), hx("#1C1724"))
    add_noise(img, 5)
    return img


def b_slot():
    img = _slot_base()
    d = ImageDraw.Draw(img)
    rr(d, (1, 1, 62, 62), 7, outline=hx("#3A3246"), width=2)
    rr(d, (3, 3, 60, 60), 5, outline=hx("#2A2434"), width=1)
    return img


def b_slot_selected():
    w = h = 64
    glow = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    gd = ImageDraw.Draw(glow)
    gd.ellipse((2, 2, w - 3, h - 3), fill=(232, 138, 72, 55))
    glow = glow.filter(ImageFilter.GaussianBlur(6))
    img = _slot_base()
    img.alpha_composite(glow)
    d = ImageDraw.Draw(img)
    rr(d, (1, 1, 62, 62), 7, outline=hx("#E88A48"), width=2)
    # 四角黄铜 tick
    for x, y, sx, sy in ((5, 5, 1, 1), (w - 6, 5, -1, 1),
                          (5, h - 6, 1, -1), (w - 6, h - 6, -1, -1)):
        d.line([(x, y), (x + 8 * sx, y)], fill=hx("#C89B5A"), width=2)
        d.line([(x, y), (x, y + 8 * sy)], fill=hx("#C89B5A"), width=2)
    return img


def b_chip():
    w, h = 32, 24
    img = Image.new("RGBA", (w, h), (34, 28, 44, 190))
    d = ImageDraw.Draw(img)
    rr(d, (1, 1, w - 2, h - 2), 5, outline=hx("#5A4E6E"), width=1)
    return img


def b_header_strip():
    w, h = 64, 28
    img = vgrad(w, h, hx("#241E2E"), hx("#1B1622"))
    add_noise(img, 4)
    d = ImageDraw.Draw(img)
    d.rectangle((0, 0, 3, h - 1), fill=hx("#FFB25C"))
    d.line([(4, h - 2), (w - 1, h - 2)], fill=hx("#3A3246"), width=1)
    return img


def _flame(d, cx, cy, s, outer, inner):
    """程序化火苗：外焰 + 内焰，cy 为底部。"""
    w = int(s * 0.62)
    h = int(s)
    pts = [
        (cx, cy - h),
        (cx + w * 0.55, cy - h * 0.45),
        (cx + w * 0.34, cy - h * 0.1),
        (cx + w * 0.16, cy),
        (cx - w * 0.16, cy),
        (cx - w * 0.34, cy - h * 0.1),
        (cx - w * 0.55, cy - h * 0.45),
    ]
    d.polygon(pts, fill=outer)
    iw = int(w * 0.42)
    ih = int(h * 0.58)
    ipts = [
        (cx, cy - ih),
        (cx + iw * 0.5, cy - ih * 0.4),
        (cx + iw * 0.3, cy),
        (cx - iw * 0.3, cy),
        (cx - iw * 0.5, cy - ih * 0.4),
    ]
    d.polygon(ipts, fill=inner)


def _disc_symbol(img, ring_color, glow_alpha=0):
    w = h = 96
    d = ImageDraw.Draw(img)
    cx = cy = 48
    if glow_alpha:
        g = Image.new("RGBA", (w, h), (0, 0, 0, 0))
        gd = ImageDraw.Draw(g)
        gd.ellipse((6, 6, w - 7, h - 7), fill=(232, 138, 72, glow_alpha))
        g = g.filter(ImageFilter.GaussianBlur(10))
        img.alpha_composite(g)
    d.ellipse((16, 16, 79, 79), fill=hx("#1B1622"), outline=hx("#3A3246"), width=2)
    d.ellipse((22, 22, 73, 73), outline=ring_color, width=2)
    _flame(d, cx, 62, 26, hx("#E88A48"), hx("#FFB25C"))
    for i in range(3):
        a = math.radians(90 + i * 120)
        x = cx + int(27 * math.cos(a))
        y = cy + int(27 * math.sin(a))
        d.ellipse((x - 2, y - 2, x + 2, y + 2), fill=hx("#C89B5A"))
    return img


def b_fab_ring():
    return _disc_symbol(Image.new("RGBA", (96, 96), (0, 0, 0, 0)),
                        hx("#C89B5A"), 0)


def b_fab_hover():
    return _disc_symbol(Image.new("RGBA", (96, 96), (0, 0, 0, 0)),
                        hx("#FFB25C"), 70)


def b_emblem():
    w = h = 256
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    cx = cy = 128
    d = ImageDraw.Draw(img)
    # 极淡内底
    d.ellipse((36, 36, 219, 219), fill=(27, 22, 34, 30))

    def pt(r, ang):
        return (cx + r * math.cos(ang), cy + r * math.sin(ang))

    # 破齿轮环：10 齿，缺 2、7 号齿；齿为径向梯形
    teeth = 10
    rin, rout = 100, 118
    half = math.radians(11)
    for i in range(teeth):
        if i in (2, 7):
            continue
        a = math.radians(i * 360 / teeth - 90)
        poly = [pt(rin, a - half), pt(rout, a - half * 0.85),
                pt(rout, a + half * 0.85), pt(rin, a + half)]
        d.polygon(poly, fill=hx("#4A3E58"), outline=hx("#C89B5A"))
    # 环：外黄铜描边 + 内紫描边（不填实心圆盘）
    d.ellipse((cx - rin, cy - rin, cx + rin, cy + rin),
              outline=hx("#C89B5A"), width=5)
    d.ellipse((cx - rin + 10, cy - rin + 10, cx + rin - 10, cy + rin - 10),
              outline=hx("#6B5B7A"), width=2)
    # 火苗
    _flame(d, cx, 148, 66, hx("#C9743A"), hx("#FFB25C"))
    # 字：烬土
    font = ImageFont.truetype(FONT_PATH, 36)
    txt = "烬土"
    tw = d.textlength(txt, font=font)
    d.text((cx - tw / 2, 174), txt, font=font, fill=hx("#F2E9DA"))
    return img


def b_glow_soft():
    w = h = 128
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    px = img.load()
    c = hx("#FFB25C")
    for y in range(h):
        for x in range(w):
            dx, dy = x - w / 2, y - h / 2
            dist = math.hypot(dx, dy) / (w / 2)
            a = max(0.0, 1.0 - dist) ** 2 * 170
            px[x, y] = (c[0], c[1], c[2], int(a))
    return img.filter(ImageFilter.GaussianBlur(4))


def b_vignette():
    w, h = 320, 180
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    px = img.load()
    cx, cy = w / 2, h / 2
    corner = math.hypot(cx, cy)
    for y in range(h):
        for x in range(w):
            dist = math.hypot(x - cx, y - cy) / corner
            a = max(0.0, min(1.0, (dist - 0.35) / 0.65))
            px[x, y] = (10, 8, 16, int(a * 0.78 * 255))
    return img


def make_icon(side):
    """桌面/启动器图标：暗紫圆角方底 + 黄铜环 + 残火火苗。"""
    img = Image.new("RGBA", (side, side), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    rr = side * 0.18
    d.rounded_rectangle((0, 0, side - 1, side - 1), radius=rr,
                        fill=hx("#1B1622"), outline=hx("#C89B5A"),
                        width=max(2, side // 32))
    cx = cy = side / 2
    ring_r = side * 0.34
    d.ellipse((cx - ring_r, cy - ring_r, cx + ring_r, cy + ring_r),
              outline=hx("#C89B5A"), width=max(2, side // 28))
    _flame(d, cx, cy + side * 0.16, side * 0.36,
           hx("#E88A48"), hx("#FFB25C"))
    return img


# ---------------------------------------------------------------- registry

ASSETS = [
    ("panel_frame.png", b_panel_frame, "nine", 22, "灰紫工业金属板，2px 外描边 + 1px 内高光 + 四角黄铜铆钉"),
    ("panel_inset.png", b_panel_inset, "nine", 14, "内凹深槽，顶部内阴影"),
    ("btn_primary_normal.png", b_primary_normal, "nine", 14, "残火橙渐变常规态"),
    ("btn_primary_hover.png", b_primary_hover, "nine", 14, "残火橙提亮 + 暖描边"),
    ("btn_primary_pressed.png", b_primary_pressed, "nine", 14, "下沉压暗"),
    ("btn_primary_disabled.png", b_primary_disabled, "nine", 14, "去饱和灰紫"),
    ("btn_secondary_normal.png", b_secondary_normal, "nine", 14, "钢紫板常规态"),
    ("btn_secondary_hover.png", b_secondary_hover, "nine", 14, "提亮 + 黄铜描边"),
    ("btn_secondary_pressed.png", b_secondary_pressed, "nine", 14, "压暗"),
    ("btn_secondary_disabled.png", b_secondary_disabled, "nine", 14, "灰"),
    ("btn_danger_normal.png", b_danger_normal, "nine", 14, "锈红常规态"),
    ("btn_danger_hover.png", b_danger_hover, "nine", 14, "锈红提亮"),
    ("btn_danger_pressed.png", b_danger_pressed, "nine", 14, "压暗"),
    ("tab_active.png", b_tab_active, "nine", 12, "深底 + 底部残火橙亮条"),
    ("tab_inactive.png", b_tab_inactive, "nine", 12, "平底暗紫"),
    ("bar_track.png", b_bar_track, "nine", 8, "深槽凹条"),
    ("bar_fill.png", b_bar_fill, "nine", 8, "纯白/亮灰渐变，代码 modulate 按四值着色"),
    ("slot.png", b_slot, "nine", 16, "卡片/形象卡槽底"),
    ("slot_selected.png", b_slot_selected, "nine", 16, "残火橙描边 + 四角黄铜 tick + 暖光晕"),
    ("chip.png", b_chip, "nine", 10, "小标签底，半透明深紫 + 细描边"),
    ("header_strip.png", b_header_strip, "nine", 10, "分组标题条，左侧橙竖条"),
    ("fab_ring.png", b_fab_ring, "full", 0, "悬浮调试钮：深盘 + 黄铜环 + 火苗符号"),
    ("fab_hover.png", b_fab_hover, "full", 0, "同上 + 外圈暖光晕更亮"),
    ("emblem.png", b_emblem, "full", 0, "断代工业破齿轮环 + 残火火苗 + 烬土字"),
    ("glow_soft.png", b_glow_soft, "full", 0, "暖橙径向软光晕"),
    ("vignette.png", b_vignette, "full", 0, "暗角：中心透明 → 四角深紫黑"),
]


def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def main():
    os.makedirs(UI, exist_ok=True)
    os.makedirs(LAUNCH, exist_ok=True)
    os.makedirs(ARCH, exist_ok=True)
    os.makedirs(ARCH_CONTACT, exist_ok=True)

    manifest_assets = []
    records = []
    for name, fn, kind, margin, note in ASSETS:
        img = fn()
        # 读回校验：尺寸 / 模式
        assert img.mode == "RGBA", f"{name} mode={img.mode}"
        w, h = img.size
        assert w > 0 and h > 0
        out = os.path.join(UI, name)
        img.save(out)
        reopen = Image.open(out)
        assert reopen.size == (w, h) and reopen.mode == "RGBA", name
        records.append((name, img, kind, margin, note))
        manifest_assets.append({
            "name": name, "w": w, "h": h, "margin": margin,
            "kind": kind, "note": note,
        })

    manifest = {
        "schema_version": 1,
        "note": "S2.1 全新灰紫×断代工业×残火暖光 UI kit；9-slice 素材四边稳定、中间可拉伸；"
                "bar_fill 为白色渐变，由代码 modulate 按四值（hp 红 / hunger 橙 / stamina 绿 / temp 青）着色。",
        "palette": PALETTE,
        "assets": manifest_assets,
    }
    with open(os.path.join(UI, "kit_manifest.json"), "w", encoding="utf-8") as f:
        json.dump(manifest, f, ensure_ascii=False, indent=2)

    # 应用图标
    icon256 = make_icon(256)
    icon256.save(os.path.join(LAUNCH, "ashland_icon_256.png"))
    ico_sizes = [(s, s) for s in (16, 24, 32, 48, 64, 128, 256)]
    icon256.save(os.path.join(LAUNCH, "ashland.ico"), sizes=ico_sizes)

    # 归档副本
    for name, img, kind, margin, note in records:
        img.save(os.path.join(ARCH, name))
    # manifest + 图标归档
    with open(os.path.join(ARCH, "kit_manifest.json"), "w", encoding="utf-8") as f:
        json.dump(manifest, f, ensure_ascii=False, indent=2)
    icon256.save(os.path.join(ARCH, "ashland_icon_256.png"))
    ico = Image.open(os.path.join(LAUNCH, "ashland.ico"))
    ico.save(os.path.join(ARCH, "ashland.ico"))

    # contact sheet
    make_contact(records, icon256)

    # README + sha256 表
    write_readme(records)

    print("OK", len(records), "ui assets + 1 ico + 1 icon256")


def make_contact(records, icon256):
    W = 1400
    pad = 24
    cols = 6
    tile_w, tile_h = 210, 150
    rows = math.ceil(len(records) / cols)
    H = pad + rows * tile_h + 320
    sheet = Image.new("RGB", (W, H), hx("#141019"))
    d = ImageDraw.Draw(sheet)
    try:
        font = ImageFont.truetype(FONT_PATH, 15)
        font_s = ImageFont.truetype(FONT_PATH, 12)
    except Exception:
        font = ImageFont.load_default()
        font_s = font

    def paste_tile(x, y, img, label, size_label):
        # 中性灰底衬托透明件
        d.rectangle((x, y, x + tile_w - 10, y + tile_h - 30),
                    fill=hx("#1C1722"), outline=hx("#2A2434"))
        iw, ih = img.size
        scale = min((tile_w - 60) / iw, (tile_h - 70) / ih, 2.0)
        disp = img.resize((max(1, int(iw * scale)), max(1, int(ih * scale))))
        sheet.paste(disp, (x + (tile_w - 10 - disp.width) // 2,
                           y + (tile_h - 40 - disp.height) // 2), disp)
        d.text((x + 8, y + tile_h - 26), label, font=font, fill=hx("#F2E9DA"))
        d.text((x + 8, y + tile_h - 10), size_label, font=font_s,
               fill=hx("#8C693C"))

    for idx, (name, img, kind, margin, note) in enumerate(records):
        r, c = divmod(idx, cols)
        x = pad + c * tile_w
        y = pad + r * tile_h
        paste_tile(x, y, img, name.replace(".png", ""),
                   f"{img.size[0]}x{img.size[1]} / {kind} m{margin}")

    # 图标预览行
    y0 = pad + rows * tile_h + 10
    d.text((pad, y0), "应用图标 ashland.ico（16/24/32/48/64/128/256）",
           font=font, fill=hx("#F2E9DA"))
    x = pad
    for s in (16, 24, 32, 48, 64, 128, 256):
        ic = icon256.resize((s, s))
        sheet.paste(ic, (x, y0 + 28), ic)
        d.text((x, y0 + 28 + s + 4), str(s), font=font_s,
               fill=hx("#8C693C"))
        x += s + 24

    sheet.save(os.path.join(ARCH_CONTACT, "contact_sheet.jpg"), quality=88)


def write_readme(records):
    lines = [
        "# S2.1 全新 UI kit 归档交付说明 v1（2027-01-02）",
        "",
        "> 纯 PIL 程序化绘制（seed=42），无外部图片 / 无 AI 重画。工程线从 "
        "`project/godot/assets/ui_s2/kit_manifest.json` 读取尺寸与 9-slice margin。",
        "",
        "## 文件清单与 sha256",
        "",
        "| 文件 | 尺寸 | 切片 | sha256 |",
        "|---|---|---|---|",
    ]
    for name, img, kind, margin, note in records:
        p = os.path.join(UI, name)
        lines.append(f"| {name} | {img.size[0]}x{img.size[1]} | "
                     f"{kind} m{margin} | `{sha256_file(p)}` |")
    # 图标
    for label, p in (("ashland_icon_256.png", os.path.join(LAUNCH, "ashland_icon_256.png")),
                     ("ashland.ico", os.path.join(LAUNCH, "ashland.ico"))):
        lines.append(f"| {label} | 256² / 多尺寸 | full | `{sha256_file(p)}` |")
    lines += [
        "",
        "## 落盘位置",
        "- 运行时素材：`project/godot/assets/ui_s2/`（PNG + kit_manifest.json）",
        "- 启动器图标：`project/launcher/ashland.ico`、`ashland_icon_256.png`",
        "- 归档：本目录（PNG 副本 + manifest + contact_sheet.jpg）",
        "",
        "## 说明",
        "- `bar_fill` 为白/亮灰渐变，不带色，由代码 modulate 按四值着色。",
        "- 旧 `assets/jintu/ui/` 未改动；本 kit 为全新 `ui_s2/` 命名空间。",
    ]
    with open(os.path.join(ARCH, "README_交付说明_v1.md"), "w", encoding="utf-8") as f:
        f.write("\n".join(lines))


if __name__ == "__main__":
    main()
