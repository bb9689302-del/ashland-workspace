# -*- coding: utf-8 -*-
"""重排版：地表标注不溢出、道具按 288px 列距两行排布，标注不重叠。"""
import os, json
from PIL import Image, ImageDraw, ImageFont

ROOT = r"D:\Ashland_Full_20261230"
QA = os.path.join(ROOT, r"project\qa\gates\S2.1_wl_asset_sample_20270102")
SAMPLE = os.path.join(ROOT, r"art\processed\20270102_s2_1_wl_asset_sample")
GPROPS = os.path.join(ROOT, r"project\godot\assets\jintu\s2_1\props")
GGROUND = os.path.join(ROOT, r"project\godot\assets\jintu\s2_1\ground")
F_B = r"C:\Windows\Fonts\msyhbd.ttc"; F_R = r"C:\Windows\Fonts\msyh.ttc"
def font(sz, bold=False): return ImageFont.truetype(F_B if bold else F_R, sz)
SLATE = (42, 49, 57); INK = (232, 238, 244); DIM = (158, 170, 182); ACC = (255, 190, 80); BLU = (140, 205, 255)

def ground_sheet():
    gm = json.load(open(os.path.join(SAMPLE, "manifest_ground.json"), encoding="utf-8"))
    W, H = 1440, 700
    im = Image.new("RGB", (W, H), SLATE); d = ImageDraw.Draw(im, "RGBA")
    d.text((24, 14), "烬土 S2.1 · WL 荒原地表真件小样 v1（48×24 菱形格，1 格 = 1 地块）", font=font(26, True), fill=INK)
    d.text((24, 52), "源：Gemini d4318d6c 满铺材质板工艺样 wl01–wl08 → 统一暖沙主色 + 保留各自颗粒。base 4 = 铺底用；accent 4 = 原色，仅大尺度斑块/崖缘用。", font=font(14), fill=DIM)
    x0, y0, step = 24, 92, 190
    for i, k in enumerate(gm["kinds"]):
        col, row = i % 4, i // 4
        cx, cy = x0 + col * step, y0 + row * 178
        t = Image.open(os.path.join(GGROUND, k["id"] + ".png")).convert("RGBA").resize((144, 72), Image.NEAREST)
        d.rectangle([cx - 1, cy - 1, cx + 144, cy + 72], outline=(255, 255, 255, 45))
        im.paste(t, (cx, cy), t)
        tag = "base" if k["group"] == "base" else "accent"
        d.text((cx, cy + 78), f"{k['id']}  [{tag}]", font=font(15, True), fill=ACC if tag == "base" else BLU)
        d.text((cx, cy + 100), f"均值亮度 {k['lum']} · sd {k['sd']}", font=font(13), fill=DIM)
    patch = Image.open(os.path.join(QA, "_qa_patch_2x.png")).convert("RGB")
    pw = 600; ph = int(patch.height * pw / patch.width)
    patch2 = patch.resize((pw, ph), Image.LANCZOS)
    px0, py0 = W - pw - 24, 140
    im.paste(patch2, (px0, py0))
    d.rectangle([px0 - 1, py0 - 1, px0 + pw, py0 + ph], outline=(255, 255, 255, 50))
    d.text((px0, py0 - 26), "拼块示例（base 4 成簇，18×14 格，2× 放大；白条 = 48px 角色尺度）", font=font(14, True), fill=INK)
    notes = [
        "为什么不是「棋盘噪点」：4 个 base kind 统一沙色相 (178,141,98)、亮度对齐到 145–147（相邻格亮度差 ≤1.5%），只保留各自极轻颗粒（sd 1.6–3.7）；连片读成一片沙地，不读成棋盘。",
        "accent 4（concrete / scorch / redrock / rustsand）保留原色，只配合后续 decal/物件在崖脊、边缘、大斑块用；出生点一屏只用 base 4 铺底。",
        "接缝：菱形内完全不透明、四角 alpha=0（DIAMOND_DOWN），按 24/12 步进无缝铺；未加厚度/描边（厚度留给 cliff/blocked 专件）。",
        "待判：这 8 张是否作 WL 地表真件入库（现放 project/godot/assets/jintu/s2_1/ground/，config 尚未引用）。",
    ]
    yy = 470
    for s in notes:
        d.text((24, yy), "· " + s, font=font(15), fill=INK); yy += 30
    im.save(os.path.join(QA, "wl_ground_sample.png")); print("ground ok")

PROPS = [
    ("wl_ruin_arch_rebar",   "岩拱残墙", 72,  "2x2", 3.0),
    ("wl_pump_generator",    "泵机发电机", 36, "1x1", 1.5),
    ("wl_dead_tree",         "枯树",     96,  "1x1", 4.0),
    ("wl_tarp_shack",        "篷布棚屋", 96,  "2x2", 4.0),
    ("wl_pickup_truck",      "皮卡车",   48,  "2x1", 2.0),
    ("wl_rock_pile",         "石堆",     36,  "1x1", 1.5),
    ("wl_watchtower_scaffold","瞭望架",  120, "2x2", 5.0),
]
def cellpoly(cx, cy, hw, hh):
    return [(cx, cy - hh), (cx + hw, cy), (cx, cy + hh), (cx - hw, cy)]

def props_sheet():
    mp = json.load(open(os.path.join(SAMPLE, "manifest_props.json"), encoding="utf-8"))
    by_id = {it["id"]: it for it in mp["items"]}
    W, H = 1440, 860
    im = Image.new("RGB", (W, H), SLATE); d = ImageDraw.Draw(im, "RGBA")
    GX, GY = 100, 40
    for c in range(-12, 80):
        for r in range(-12, 60):
            cx, cy = GX + (c - r) * 24, GY + (c + r) * 12
            if -30 <= cx <= W + 30 and -20 <= cy <= H + 20:
                d.polygon(cellpoly(cx, cy, 24, 12), outline=(255, 255, 255, 11))
    d.text((24, 14), "烬土 S2.1 · WL 真源切片小样 v1（荒原板底排 7 件 → 按尺度表缩到目标像素，1:1 摆格）", font=font(26, True), fill=INK)
    d.text((24, 52), "底图网格 = 48×24 菱形格。蓝菱形 = 该件占地；橙字 = 目标高（格 / px）。源：Gemini 20261229 荒原真源板 97b9584…jpeg；只切/抠底/缩放，未重绘。", font=font(14), fill=DIM)

    R1 = {"wl_ruin_arch_rebar": (268, 196), "wl_tarp_shack": (556, 196),
          "wl_watchtower_scaffold": (844, 196), "wl_dead_tree": (1132, 196)}
    R2 = {"wl_pump_generator": (268, 484), "wl_pickup_truck": (556, 484), "wl_rock_pile": (1132, 484)}
    player_xy = (844, 484)

    # 图形：先占地菱形，再角色，再道具
    for k, (ax, ay) in {**R1, **R2}.items():
        fw, fd = [int(x) for x in by_id[k]["footprint_cells"].split("x")]
        hw, hh = (fw + fd) * 12, (fw + fd) * 6
        d.polygon(cellpoly(ax, ay, hw, hh), fill=(120, 200, 255, 26), outline=(120, 200, 255, 185))
    pcx, pcy = player_xy
    d.polygon(cellpoly(pcx, pcy, 24, 12), fill=(255, 220, 140, 24), outline=(255, 220, 140, 170))
    pl = Image.open(os.path.join(ROOT, r"project\godot\assets\jintu\dir8\player\player_stand_8dir_1f.png")).convert("RGBA").crop((0, 0, 48, 48))
    im.paste(pl, (pcx - 24, pcy - 44), pl)
    d.text((pcx - 70, pcy + 40), "玩家参考 48×48（高 2 格）", font=font(13), fill=(255, 220, 140))

    for k, (ax, ay) in {**R1, **R2}.items():
        cn, th, foot, thg = [(p[1], p[2], p[3], p[4]) for p in PROPS if p[0] == k][0]
        it = by_id[k]
        fw, fd = [int(x) for x in foot.split("x")]
        hh = (fw + fd) * 6
        sp = Image.open(os.path.join(GPROPS, k + ".png")).convert("RGBA")
        im.paste(sp, (ax - sp.width // 2, ay + hh - sp.height), sp)
        lx, ly = ax - 140, ay + hh + 12
        d.text((lx, ly), f"{k} · {cn}", font=font(15, True), fill=INK)
        d.text((lx, ly + 22), f"占地 {foot.replace('x','×')} 格 · 高 {thg:g} 格 = {th}px", font=font(14), fill=ACC)
        d.text((lx, ly + 42), f"切片 {it['native_px'][0]}×{it['native_px'][1]} → 目标 {it['target_px'][0]}×{it['target_px'][1]}（×{it['scale']:.2f}）", font=font(13), fill=DIM)

    # 底部说明条
    bx, by = 24, 640
    d.rectangle([bx, by, W - 24, H - 20], fill=(26, 31, 37, 235), outline=(255, 255, 255, 40))
    lines = [
        ("尺度表对照（1 格高 = 24px）", font(16, True), ACC),
        ("wl_ruin_arch_rebar 岩拱残墙 2×2·高3格=72px   |   wl_pump_generator 泵机 1×1·高1.5格=36px   |   wl_dead_tree 枯树 1×1·高4格=96px   |   wl_tarp_shack 棚屋 2×2·高4格=96px", font(14), INK),
        ("wl_pickup_truck 皮卡 2×1·高2格=48px   |   wl_rock_pile 石堆 1×1·高1.5格=36px   |   wl_watchtower_scaffold 瞭望架 2×2·高5格=120px   |   玩家参考 48×48·高2格", font(14), INK),
        ("锚点：底板菱形下尖 = 占地菱形下尖（脚底 / 碰撞 / Y-sort 同一原点）；底板为原画自带，宽高可与蓝菱差 ±1 格，碰撞只认蓝菱。", font(13), DIM),
        ("抠底：4 阶多项式拟合板底渐变 → 暖色/残差双阈值出 mask → 连通域取件 → 补洞 → 前景色外扩 4px 渗色 → LANCZOS 缩到目标像素；原切片 170px 级全部大于目标像素。", font(13), DIM),
    ]
    yy = by + 12
    for s, f, col in lines:
        d.text((bx + 14, yy), s, font=f, fill=col); yy += 26 if f.size >= 14 else 22
    im.save(os.path.join(QA, "wl_props_sample.png")); print("props ok")

ground_sheet(); props_sheet()
