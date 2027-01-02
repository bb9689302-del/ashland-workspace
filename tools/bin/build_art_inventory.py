# -*- coding: utf-8 -*-
"""S2.1 美术资产台账 + 联系表生成器（2027-01-02）

产出（docs/art_inventory/）：
  art_inventory.csv / art_inventory.json  —— 逐文件台账（游戏内资产 + 美术真源板）
  contacts/contact_*.png                  —— 按生态/类别拼的总览图（验收看这些）
用法：python tools/bin/build_art_inventory.py
"""
import os, json, csv, datetime
from collections import OrderedDict, defaultdict
from PIL import Image, ImageDraw, ImageFont

ROOT = r"D:\Ashland_Full_20261230"
A = os.path.join(ROOT, "project", "godot", "assets")
RAW = os.path.join(ROOT, "art", "raw")
PROC = os.path.join(ROOT, "art", "processed")
OUT = os.path.join(ROOT, "docs", "art_inventory")
CONT = os.path.join(OUT, "contacts")
SAMPLE_DIR = os.path.join(PROC, "20270102_s2_1_wl_asset_sample")

IMG_EXT = (".png", ".jpg", ".jpeg", ".webp")

# ---------- 尺度表口径（2027-01-02 host/Muse 判过） ----------
SHEET_NOTE = "1 格 = 48×24 px（菱形），高 1 格 = 24 px；角色站高约 2 格（48px）"


def load_json(p):
    with open(p, encoding="utf-8") as f:
        return json.load(f)


def imgsize(p):
    with Image.open(p) as im:
        return im.size


# ---------- 字体 ----------
def get_font(size, bold=False):
    cands = ["C:/Windows/Fonts/msyhbd.ttc" if bold else "C:/Windows/Fonts/msyh.ttc",
             "C:/Windows/Fonts/msyh.ttc", "C:/Windows/Fonts/simhei.ttf", "C:/Windows/Fonts/simsun.ttc"]
    for c in cands:
        if os.path.exists(c):
            try:
                return ImageFont.truetype(c, size)
            except Exception:
                pass
    return ImageFont.load_default()


KIND_COLOR = {
    "final": (126, 217, 143),      # 绿
    "sample": (110, 205, 255),     # 蓝：新小样待判
    "temp": (255, 190, 90),        # 橙：临时/借用
    "ui": (196, 160, 255),         # 紫：UI/人设，不进世界
    "deprecated": (150, 150, 150), # 灰：作废/待清退
    "raw": (230, 230, 235),        # 源板
}


# ---------- 收集记录 ----------
records = []   # dict(section, rel, abs, eco, group, status, kind, w, h, target, notes)


def add(section, rel, absp, eco, group, status, kind, target, notes=""):
    w, h = imgsize(absp)
    records.append(dict(section=section, rel=rel.replace("\\", "/"), abs=absp, eco=eco, group=group,
                        status=status, kind=kind, w=w, h=h, target=target, notes=notes))


def walk_images(base):
    out = []
    for r, ds, fs in os.walk(base):
        ds.sort()
        for f in sorted(fs):
            if f.lower().endswith(IMG_EXT):
                out.append(os.path.join(r, f))
    return out


# ---- 参照数据 ----
objs = load_json(os.path.join(ROOT, "project", "config", "s2_world_objects.json"))["objects"]
by_base = {os.path.basename(v["art"]): (k, v) for k, v in objs.items()}
m_props = load_json(os.path.join(SAMPLE_DIR, "manifest_props.json"))
m_ground = load_json(os.path.join(SAMPLE_DIR, "manifest_ground.json"))
wl_props = {it["id"] + ".png": it for it in m_props["items"]}
wl_ground = {k["id"] + ".png": k for k in m_ground["kinds"]}

KEEP_TEMP = {"oa_campfire_tripod_pot", "oa_workbench_tools", "oa_firewood_stack",
             "oa_crate_backpack_stack", "oa_rusted_signpost", "mu_glowcap_cyan_cluster"}


def target_from_h(th):
    if th >= 55:
        return 96, "4格", "2×2 占地（96px 档）"
    if th >= 30:
        return 48, "2格", "1×1 占地（48px 档）"
    return 24, "1格", "1×1 占地（24px 档）"


# ---------- 1) 游戏内资产 ----------
for p in walk_images(A):
    rel = os.path.relpath(p, A).replace("\\", "/")
    d = os.path.dirname(rel)
    fn = os.path.basename(rel)

    if d == "jintu/s2_1/props":
        if fn in wl_props:
            it = wl_props[fn]
            ft = it["footprint_cells"]
            add("game", rel, p, "wl", "s2_1_props_wl", "小样 v1（待 Muse 判）", "sample",
                "已按目标缩放 %d×%d（高 %.1f 格，%s）" % (it["target_px"][0], it["target_px"][1], it["target_h_cells"], ft),
                "真源 %s；原生 %d×%d，比例 %.3f" % (os.path.basename(m_props["source"]), it["native_px"][0], it["native_px"][1], it["scale"]))
            records[-1].update(cn=it["cn"], cells=it["target_h_cells"], foot=ft)
        else:
            key, v = by_base.get(fn, (fn[:-4], {}))
            eco = v.get("eco", "?")
            q = v.get("quality_status", "?")
            th = v.get("target_h_mid", 0)
            kind = "final" if q == "final" else "temp"
            status = "final" if q == "final" else "temp_candidate"
            hpx, cells, _ = target_from_h(th)
            cw, ch = imgsize(p)
            tw = max(1, round(cw * hpx / ch))
            if kind == "final":
                disp = "缩放" if not (abs(ch - hpx) <= 2) else "尺寸已接近"
                if abs(ch - hpx) <= 2:
                    disp = "保留（尺寸近目标）"
            else:
                disp = "留用（替换前临时）" if key in KEEP_TEMP else "藏"
            tgt = "%dpx 高（%s，%s）≈ %d×%d" % (hpx, cells, "2×2" if hpx == 96 else "1×1", tw, hpx)
            notes = "quality=%s；旧 target_h_mid=%g；处置=%s" % (q, th, disp)
            if hpx == 96 and any(s in key for s in ("walkway", "bridge", "truss", "stair")):
                notes += "；桥/步道按 3×1 占地"
            if hpx == 96 and "tree" in key:
                notes += "；树干 1×1，树冠可溢 2×2"
            add("game", rel, p, eco, "s2_1_props", status, kind, tgt, notes)
            records[-1].update(id=key, cn=v.get("label", ""), disp=disp)
    elif d == "jintu/s2_1/ground":
        k = wl_ground.get(fn, {})
        grp = "base（低对比亮度对齐）" if k.get("group") == "base" else "accent（点缀）"
        add("game", rel, p, "wl", "s2_1_ground_wl", "小样 v1（待 Muse 判）", "sample",
            "48×24（1×1 格地表 tile）", "kind=%s；组 %s；lum=%.1f sd=%.2f" % (k.get("id", fn[:-4]), grp, k.get("lum", 0), k.get("sd", 0)))
        records[-1].update(cn=k.get("cn", ""), grp=grp)
    elif d == "jintu/s2_1/decals":
        add("game", rel, p, "oa", "s2_1_decals", "final", "final", "平铺 0 格；宽 ≤48px（目标）", "本轮藏（画面不用）")
    elif d.startswith("jintu/intake20261230"):
        eco = "oa" if fn.startswith("oa_") else ("mu" if fn.startswith("mu_") else "wl")
        add("game", rel, p, eco, "intake20261230", "切片源存档（与 s2_1 同 sha 副本）", "deprecated", "—", "不直接引用")
    elif d in ("jintu/dir8/bridge", "jintu/dir8/player", "jintu/t086"):
        add("game", rel, p, "char", "dir8_temp", "temp（桥接/单帧，待真八向）", "temp", "48×48 单帧（角色高 2 格 = 48px）", "步6 真八向替换")
    elif d == "jintu/companion":
        add("game", rel, p, "char", "companion_hud", "temp（HUD 情绪头像）", "ui", "HUD 用 512 方图（不进世界）")
    elif d == "jintu/fx":
        add("game", rel, p, "common", "fx_shadow", "temp（阴影贴图）", "temp", "随宿主占地宽：1×1→48px，2×2→96px")
    elif d == "jintu/icons":
        add("game", rel, p, "common", "icons", "final（UI 图标）", "ui", "UI 用，原尺寸")
    elif d == "art/skins":
        add("game", rel, p, "char", "skins", "人设页立绘/头像（不进世界）", "ui", "设定/对话 UI 用，不缩进世界")
    elif d in ("jintu/ui", "ui_s2"):
        add("game", rel, p, "common", d, "final（UI kit）", "ui", "UI 原尺寸")
    elif d == "jintu/tiles/iso":
        eco = "wl" if "wl" in fn else ("oa" if "oa" in fn else "mu")
        add("game", rel, p, eco, "tiles_iso_placeholder", "temp（占位地表，藏/不用于本屏）", "deprecated", "待 48×24 真件替换", "旧 iso 占位")
    elif d == "jintu/tiles":
        eco = fn[:2]
        add("game", rel, p, eco, "tiles_legacy", "作废（旧 48px 正方格，待清退）", "deprecated", "—", "旧口径产物，不进新画面")
    elif d == "jintu/props":
        eco = "wl" if fn.startswith(("tree", "grass", "rock")) else "?"
        add("game", rel, p, "wl", "legacy_props_s1", "作废（旧 S1 道具，待清退）", "deprecated", "—", "被 wl_dead_tree / wl_rock_pile 取代")
    elif d == "jintu/proto":
        eco = "mu" if "mu" in fn else ("wl" if "wl" in fn else "common")
        add("game", rel, p, eco, "legacy_proto", "作废（原型占位，待清退）", "deprecated", "—", "原型阶段占位")
    elif d == "jintu/sheets":
        add("game", rel, p, "char", "legacy_sheets", "作废（旧角色表，待清退）", "deprecated", "—", "旧 S1 角色表")
    elif d == "jintu/terrain":
        add("game", rel, p, "oa", "legacy_terrain", "作废（旧烘焙地表，待清退）", "deprecated", "—", "S1 旧 camp 烘焙")
    elif d.startswith("jintu/map"):
        add("game", rel, p, "common", "legacy_map", "作废（旧 MAP 贴图/掩码，待清退）", "deprecated", "—", "随 S0/S1 作废")
    else:
        add("game", rel, p, "?", "other", "待判", "temp", "—", "")

# ---------- 2) 美术真源/候选原图（art/raw） ----------
RAW_DESC = {
    "ref_gemini_20261229": ("wl/oa/mu 三生态真源板（Gemini 20261229，旧 13 件 + 总览/清单）", "raw_src_sliced", "raw"),
    "ref_desktop_20261229_night/doubao": ("豆包生成批次 19 张（20261229 夜，host 桌面批次）", "raw_src_unsliced", "raw"),
    "ref_desktop_20261229_night/gemini_new": ("Gemini 新批 21 张（20261229 夜，含 WL 满铺材质板 d4318d6c 等 6 组多版本）", "raw_src_unsliced", "raw"),
    "new_gemini_20261230": ("新批切片真源（20261230，产出 s2_1 74 切片）", "raw_src_sliced", "raw"),
    "candidates_v2": ("候选/工艺样/旧 mock（含 wl_ground48x24、wl_camp_dusk_v2 旧 mock、hound 旧包等）", "raw_candidate", "raw"),
}
for p in walk_images(RAW):
    rel = os.path.relpath(p, RAW).replace("\\", "/")
    parts = rel.split("/")
    key = "/".join(parts[:2]) if parts[0] == "ref_desktop_20261229_night" else parts[0]
    desc, st, kd = RAW_DESC.get(key, ("美术原图/候选", "raw_candidate", "raw"))
    eco = "wl" if "wl" in rel.lower() else ("oa" if "oa" in rel.lower() else ("mu" if "mu" in rel.lower() else "混合/未标"))
    dispo = "—（源板/候选，不直接入游）"
    add("raw", rel, p, eco, key, st, kd, dispo, desc)

# ---------- 写 CSV / JSON ----------
os.makedirs(CONT, exist_ok=True)
now = datetime.datetime.now().strftime("%Y-%m-%d %H:%M")
cols = ["section", "rel", "eco", "group", "status", "w", "h", "target", "notes"]
with open(os.path.join(OUT, "art_inventory.csv"), "w", encoding="utf-8-sig", newline="") as f:
    wr = csv.writer(f)
    wr.writerow(["section", "path", "eco", "group", "status", "cur_w", "cur_h", "target", "notes"])
    for r in records:
        wr.writerow([r["section"], ("project/godot/assets/" if r["section"] == "game" else "art/raw/") + r["rel"],
                     r["eco"], r["group"], r["status"], r["w"], r["h"], r["target"], r["notes"]])

summary = defaultdict(lambda: defaultdict(int))
for r in records:
    summary[r["section"]][r["group"]] += 1

with open(os.path.join(OUT, "art_inventory.json"), "w", encoding="utf-8") as f:
    json.dump({"generated_at": now, "sheet_rule": SHEET_NOTE,
               "summary": {k: dict(v) for k, v in summary.items()},
               "items": [{k: v for k, v in r.items() if k != "abs"} for r in records]},
              f, ensure_ascii=False, indent=1)

# ---------- 联系表 ----------
BG = (28, 31, 36)
CELL_W, CELL_H = 162, 150
THUMB_W, THUMB_H = 146, 104
PAD = 12
COLS = 8


def pil_open_rgba(p):
    im = Image.open(p)
    return im.convert("RGBA")


def make_contact(out_name, title, subtitle, sections):
    """sections: list of (sec_title, [rec,...]) ; rec 需有 abs,w,h,name,sub,kind"""
    font_t, font_s, font_n, font_sm = get_font(24, True), get_font(16, True), get_font(12), get_font(10)
    nrows_total = 0
    blocks = []
    for st, items in sections:
        if not items:
            continue
        rows = (len(items) + COLS - 1) // COLS
        blocks.append((st, items, rows))
        nrows_total += rows
    H = 74 + sum(36 + rows * CELL_H + 8 for _, _, rows in blocks) + 20
    W = COLS * CELL_W + PAD * 2
    canvas = Image.new("RGB", (W, H), BG)
    dr = ImageDraw.Draw(canvas)
    dr.text((PAD + 4, 12), title, font=font_t, fill=(240, 242, 246))
    dr.text((PAD + 4, 46), subtitle, font=font_sm, fill=(160, 168, 178))
    y = 74
    for st, items, rows in blocks:
        dr.rectangle([0, y, W, y + 30], fill=(40, 45, 54))
        dr.text((PAD + 4, y + 5), "%s  （%d 件）" % (st, len(items)), font=font_s, fill=(235, 238, 244))
        y += 34
        for i, rec in enumerate(items):
            cx = PAD + (i % COLS) * CELL_W
            cy = y + (i // COLS) * CELL_H
            # 缩略图底框
            dr.rectangle([cx + 4, cy, cx + 4 + THUMB_W, cy + THUMB_H], fill=(46, 50, 58))
            try:
                im = pil_open_rgba(rec["abs"])
                w, h = im.size
                sc = min(THUMB_W / w, THUMB_H / h)
                if max(w, h) < 64:  # 小图整数倍放大（最近邻），看得清
                    sc = min(3, max(1, int(min(THUMB_W / w, THUMB_H / h))))
                nw, nh = max(1, int(round(w * sc))), max(1, int(round(h * sc)))
                im2 = im.resize((nw, nh), Image.LANCZOS if sc < 1 else Image.NEAREST)
                canvas.paste(im2, (cx + 4 + (THUMB_W - nw) // 2, cy + (THUMB_H - nh) // 2), im2)
            except Exception as e:
                dr.text((cx + 8, cy + 40), "ERR", font=font_sm, fill=(255, 80, 80))
            # 名字（截断）
            nm = rec["name"]
            while dr.textlength(nm, font=font_n) > CELL_W - 8 and len(nm) > 4:
                nm = nm[:-2] + "…" if not nm.endswith("…") else nm[:-2] + "…"
            dr.text((cx + 4, cy + THUMB_H + 5), nm, font=font_n, fill=(232, 234, 238))
            dr.text((cx + 4, cy + THUMB_H + 21), rec["sub"], font=font_sm, fill=KIND_COLOR.get(rec["kind"], (200, 200, 200)))
        y += rows * CELL_H + 8
    outp = os.path.join(CONT, out_name)
    canvas.save(outp, optimize=True)
    print("saved", outp, canvas.size)


def rec_of(pred):
    return [r for r in records if r["section"] == "game" and pred(r)]


def mk(r, short=None, extra=None):
    nm = r["rel"].split("/")[-1].rsplit(".", 1)[0]
    sub = "%d×%d" % (r["w"], r["h"])
    if extra:
        sub = extra
    return dict(abs=r["abs"], w=r["w"], h=r["h"], kind=r["kind"], name=nm, sub=sub)


# --- WL ---
wl_ground_items = [dict(abs=r["abs"], w=r["w"], h=r["h"], kind="sample", name=r["rel"].split("/")[-1][:-4],
                        sub="48×24 · %s" % ("base" if "base" in r["notes"] else "accent")) for r in rec_of(lambda r: r["group"] == "s2_1_ground_wl")]
wl_prop_items = []
for r in rec_of(lambda r: r["group"] == "s2_1_props_wl"):
    wl_prop_items.append(dict(abs=r["abs"], w=r["w"], h=r["h"], kind="sample", name=r["rel"].split("/")[-1][:-4],
                              sub="%d×%d · 高%.1f格 · %s" % (r["w"], r["h"], r.get("cells", 0), r.get("foot", ""))))
wl_legacy = [mk(r) for r in rec_of(lambda r: r["eco"] == "wl" and r["group"] in ("tiles_iso_placeholder", "tiles_legacy", "legacy_props_s1", "legacy_proto"))]
wl_raw = []
for p in [os.path.join(RAW, "ref_gemini_20261229", "Gemini_Generated_Image_97b958403a913c5b.jpeg")]:
    if os.path.exists(p):
        w, h = imgsize(p)
        wl_raw.append(dict(abs=p, w=w, h=h, kind="raw", name="真源板 97b9584（切出本轮 7 件+地表色样）", sub="%d×%d · art/raw" % (w, h)))
for r in records:
    if r["section"] == "raw" and "20261230_s2_wl_ground48x24/source" in r["rel"]:
        wl_raw.append(dict(abs=r["abs"], w=r["w"], h=r["h"], kind="raw", name="wl 满铺材质板 d4318d6c", sub="%d×%d · 地表工艺源" % (r["w"], r["h"])))
make_contact("contact_wl.png",
             "联系表 · WL 荒原（wl）",
             "新小样 v1：8 张 48×24 地表 + 7 件道具（已按尺度表缩放）｜蓝=小样待判，灰=作废/占位不准进画面｜%s" % SHEET_NOTE,
             [("WL 地表真件 · 小样 v1（待 Muse 判）· 48×24 · 1×1 格", wl_ground_items),
              ("WL 道具真源切片 · 小样 v1（待 Muse 判）· 已按尺度表缩放", wl_prop_items),
              ("WL 相关旧件（作废/占位，画面里不许出现）", wl_legacy),
              ("WL 真源板（art/raw，未入游）", wl_raw)])

# --- OA ---
oa_final = [mk(r, extra="%d×%d · final" % (r["w"], r["h"])) for r in rec_of(lambda r: r["group"] == "s2_1_props" and r["eco"] == "oa" and r["kind"] == "final")]
oa_temp = [mk(r, extra="%d×%d · temp" % (r["w"], r["h"])) for r in rec_of(lambda r: r["group"] == "s2_1_props" and r["eco"] == "oa" and r["kind"] == "temp")]
oa_decals = [mk(r, extra="%d×%d · decal" % (r["w"], r["h"])) for r in rec_of(lambda r: r["group"] == "s2_1_decals")]
oa_legacy = [mk(r) for r in rec_of(lambda r: r["eco"] == "oa" and r["group"] in ("tiles_iso_placeholder", "tiles_legacy", "legacy_terrain"))]
make_contact("contact_oa.png",
             "联系表 · OA 旧工业（oa）",
             "S2.1 物件：final %d / temp_candidate %d；decal %d（本轮藏）；旧地表作废｜绿=final，橙=temp 可临时用，灰=作废｜%s" % (len(oa_final), len(oa_temp), len(oa_decals), SHEET_NOTE),
             [("OA 物件 · final（%d）" % len(oa_final), oa_final),
              ("OA 物件 · temp_candidate（%d）" % len(oa_temp), oa_temp),
              ("OA decal（16，本轮藏；本轮不用作地表）", oa_decals),
              ("OA 旧地表/旧烘焙（作废，待清退）", oa_legacy)])

# --- MU ---
mu_final = [mk(r, extra="%d×%d · final" % (r["w"], r["h"])) for r in rec_of(lambda r: r["group"] == "s2_1_props" and r["eco"] == "mu" and r["kind"] == "final")]
mu_temp = [mk(r, extra="%d×%d · temp" % (r["w"], r["h"])) for r in rec_of(lambda r: r["group"] == "s2_1_props" and r["eco"] == "mu" and r["kind"] == "temp")]
mu_legacy = [mk(r) for r in rec_of(lambda r: r["eco"] == "mu" and r["group"] in ("tiles_iso_placeholder", "tiles_legacy", "legacy_proto"))]
make_contact("contact_mu.png",
             "联系表 · MU 污染菌海（mu）",
             "S2.1 物件：final %d / temp_candidate %d；旧地表/原型占位作废｜%s" % (len(mu_final), len(mu_temp), SHEET_NOTE),
             [("MU 物件 · final（%d）" % len(mu_final), mu_final),
              ("MU 物件 · temp_candidate（%d）" % len(mu_temp), mu_temp),
              ("MU 旧地表/原型占位（作废，待清退）", mu_legacy)])

# --- 角色/搭子/阴影/图标 ---
char_items = []
for grp, label in (("dir8_temp", "八向/桥接 temp（%d）"), ("skins", "7 搭子人设页立绘/头像（不进世界）%d"), ("companion_hud", "搭子 HUD 情绪图（%d）"),
                   ("fx_shadow", "阴影贴图 temp（%d）"), ("icons", "掉落/UI 图标 final（%d）")):
    items = []
    for r in rec_of(lambda r, g=grp: r["group"] == g):
        extra = "%d×%d · %s" % (r["w"], r["h"], {"dir8_temp": "temp", "skins": "人设", "companion_hud": "HUD", "fx_shadow": "temp", "icons": "final"}[grp])
        items.append(mk(r, extra=extra))
    char_items.append((label % len(items), items))
make_contact("contact_chars.png",
             "联系表 · 角色 / 搭子 / 阴影 / 图标",
             "世界内可用的角色贴图只有 48×48 单帧/桥接表（temp，步6 换真八向）；260×660 人设立绘与 512 情绪图为 HUD/设定用，不进世界",
             char_items)

# --- UI ---
ui_items = []
for grp in ("ui_s2", "jintu/ui"):
    items = [mk(r, extra="%d×%d · UI" % (r["w"], r["h"])) for r in rec_of(lambda r, g=grp: r["group"] == g)]
    ui_items.append(("%s（%d）" % (grp, len(items)), items))
make_contact("contact_ui.png",
             "联系表 · UI kit（HUD/按钮/条）",
             "紫=UI，不进世界；ui_s2 为 S2 现用，jintu/ui 为早期批次",
             ui_items)

# --- 旧/作废 ---
leg_items = []
for grp, label in (("legacy_props_s1", "旧 S1 道具（5）"), ("legacy_proto", "原型占位 proto（10）"), ("legacy_sheets", "旧角色表 sheets（6）"),
                   ("legacy_map", "旧 MAP 贴图/掩码（map 3 + map2 9 + connectors 9）"), ("intake20261230", "切片源存档 intake20261230（41，与 s2_1 同 sha 副本）")):
    items = []
    for r in rec_of(lambda r, g=grp: r["group"] == g):
        items.append(mk(r, extra="%d×%d · 旧" % (r["w"], r["h"])))
    leg_items.append((label, items))
make_contact("contact_legacy.png",
             "联系表 · 旧/作废/存档（待清退，不进新画面）",
             "灰=作废/待清退；仅作溯源留档，不进 S2.1 画面",
             leg_items)

# --- 40 张真源板（20261229 夜批次） ---
for sub_name, sub_label in (("doubao", "豆包 19 张（2048²/2508×1672）"), ("gemini_new", "Gemini 新批 21 张（6 组多版本，1024²/1344×756）")):
    items = []
    for r in records:
        if r["section"] == "raw" and r["rel"].startswith("ref_desktop_20261229_night/%s/" % sub_name):
            nm = r["rel"].split("/")[-1].rsplit(".", 1)[0]
            items.append(dict(abs=r["abs"], w=r["w"], h=r["h"], kind="raw", name=nm, sub="%d×%d · 待切/待判" % (r["w"], r["h"])))
    make_contact("src_20261229_%s.png" % sub_name,
                 "真源板 · ref_desktop_20261229_night / %s" % sub_name,
                 "2026-12-29 夜 host 桌面批次：%s｜本轮从旧工作区补进工作区并入仓（未切片）" % sub_label,
                 [("原图（未切片，未入游）", items)])

print("DONE. records:", len(records), "| game:", sum(1 for r in records if r["section"] == "game"),
      "| raw:", sum(1 for r in records if r["section"] == "raw"))
