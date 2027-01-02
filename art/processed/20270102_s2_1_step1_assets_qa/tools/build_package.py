# -*- coding: utf-8 -*-
"""S2.1 步1 静态资产包构建：筛件、拷 PNG 到 s2_1/assets、出 manifest.json/csv。
只读源包；不写 project/config、不跑 Godot。"""
import os, json, hashlib, shutil, csv

ROOT = r"D:\Ashland_Full_20261230"
INTAKE = os.path.join(ROOT, r"art\processed\20261230_new_assets_intake")
BATCH = os.path.join(ROOT, r"art\processed\20261230_gemini_iso_slices\batch_a_camp")
PKG = os.path.join(ROOT, r"art\processed\20270102_s2_1_step1_assets")
ASSETS = os.path.join(ROOT, r"project\godot\assets\jintu\s2_1")
os.makedirs(os.path.join(PKG, "props"), exist_ok=True)
os.makedirs(os.path.join(PKG, "decals"), exist_ok=True)
for sub in ("ground", "props", "decals"):
    os.makedirs(os.path.join(ASSETS, sub), exist_ok=True)

# ---- GLM §1 kinds ----
GROUNDS = {
    "wl_ground_sand_flat": ("wl", "land", "荒原黄沙平地"),
    "wl_ground_cracked_earth": ("wl", "land", "干裂土"),
    "wl_ground_gravel_slope": ("wl", "land", "碎石坡"),
    "wl_shallow_wash_ravine": ("wl", "shallow", "干沟浅滩"),
    "wl_blocked_cliff_ridge": ("wl", "blocked", "崖脊阻挡"),
    "oa_ground_meadow": ("oa", "land", "草甸"),
    "oa_ground_moss_soil": ("oa", "land", "苔土"),
    "oa_ground_path": ("oa", "land", "土路石板"),
    "oa_shallow_water": ("oa", "shallow", "浅水"),
    "oa_shallow_lily_pond": ("oa", "shallow", "睡莲池"),
    "oa_blocked_dense_green": ("oa", "blocked", "密灌阻挡"),
    "oa_blocked_rock": ("oa", "blocked", "岩石阻挡"),
    "mu_ground_fungus_carpet": ("mu", "land", "菌毯"),
    "mu_ground_mycelium_soil": ("mu", "land", "菌丝土"),
    "mu_shallow_slimy_pit": ("mu", "shallow", "黏液坑"),
    "mu_blocked_pod_thicket": ("mu", "blocked", "菌丛阻挡"),
    "mu_blocked_standing_stone": ("mu", "blocked", "立石阻挡"),
}

EXCLUDE_IDS = {
    "oa_half_submerged_boat_diorama", "oa_ruined_pump_diorama",  # 方形底板微缩场景，非可落格 prop
    "oa_support_bracket",  # final=false，右缘残边，且文件缺失
}

def sha256(p):
    return hashlib.sha256(open(p, "rb").read()).hexdigest()

def img_size(p):
    from PIL import Image
    im = Image.open(p)
    return im.width, im.height

props, decals, excluded = [], [], []

# ---- 1. intake 20261230 ----
im = json.load(open(os.path.join(INTAKE, "manifest.json"), encoding="utf-8"))
for it in im["items"]:
    aid = it["asset_id"]
    if it["category"] in ("reference", "icon", "vfx"):
        excluded.append({"asset_id": aid, "eco": it["eco"], "category": it["category"],
                          "reason": "留档：非步1 地图槽位（reference/图鉴图标/特效），后续步再接"})
        continue
    if aid in EXCLUDE_IDS:
        excluded.append({"asset_id": aid, "eco": it["eco"], "category": it["category"],
                          "reason": "方形底板微缩场景/残边未修，不进运行时"})
        continue
    if it["category"] == "ground_tile":
        excluded.append({"asset_id": aid, "eco": it["eco"], "category": "ground_tile",
                          "reason": "自评未达可替换 temp 占位；象限投影偏暗、格间未无缝，输出文件缺失"})
        continue
    if not it.get("path"):
        continue
    src = os.path.join(INTAKE, it["path"])
    if not os.path.exists(src):
        excluded.append({"asset_id": aid, "eco": it["eco"], "category": it["category"], "reason": "文件缺失"})
        continue
    fn = aid + ".png"
    dst = os.path.join(ASSETS, "props" if it["category"] == "prop" else "decals", fn)
    if not os.path.exists(dst):  # 同名不覆盖
        shutil.copy2(src, dst)
    w, h = it["w"], it["h"]
    entry = {
        "asset_id": aid, "eco": it["eco"], "category": it["category"],
        "path": f"res://assets/jintu/s2_1/{'props' if it['category']=='prop' else 'decals'}/{fn}",
        "blocking": bool(it.get("blocking_hint", False)),
        "footprint_m": it.get("footprint_m_hint", [0.5, 0.16]),
        "anchor": "0.5,1.0",
        "target_h": it.get("target_h_px_hint", "32-48"),
        "height_px": h,
        "quality_status": "final",
        "source_ref": f"intake20261230:{aid}",
        "sha256": sha256(src), "w": w, "h": h,
        "qa_note": it.get("qa_note", ""),
    }
    (props if it["category"] == "prop" else decals).append(entry)

# ---- 2. batch_a_camp（12-29 切件实验，temp_candidate，eco 建议归类待 GLM 复核）----
BATCH_MU = {
    "flora_glowcap_cyan_cluster", "flora_trumpet_mushroom_white", "flora_glow_mushroom_deadwood",
    "flora_purple_cap_stump", "resource_fungi_log_bundle", "resource_hollow_stump_shelf_fungi",
    "resource_crystal_ore_rock", "mu_rock_platform_moss", "mu_root_arch_gate",
    "mu_scrap_gantry_wreck", "mu_biomass_mother_bulb",
}
batch = json.load(open(os.path.join(BATCH, "batch_a_camp.json"), encoding="utf-8"))
def tier(h):
    if h >= 400:
        return [0.62, 0.30], "56-72", True
    if h >= 270:
        return [0.50, 0.20], "32-48", False
    return [0.38, 0.13], "16-28", False

for b in batch["items"]:
    slug = b["asset_id"]
    eco = "mu" if slug in BATCH_MU else "oa"
    # 去掉旧前缀，补 eco 前缀
    for pre in ("camp_", "flora_", "resource_", "decor_", "marker_", "scrap_", "mu_"):
        if slug.startswith(pre):
            slug = slug[len(pre):]
            break
    aid = f"{eco}_{slug}"
    src = os.path.join(BATCH, b["named_file"])
    fn = aid + ".png"
    dst = os.path.join(ASSETS, "props", fn)
    if not os.path.exists(dst):
        shutil.copy2(src, dst)
    fp, th, blk = tier(b["height"])
    props.append({
        "asset_id": aid, "eco": eco, "category": "prop",
        "path": f"res://assets/jintu/s2_1/props/{fn}",
        "blocking": blk, "footprint_m": fp, "anchor": "0.5,1.0",
        "target_h": th, "height_px": b["height"],
        "quality_status": "temp_candidate",
        "source_ref": f"batch_a_camp:{b['named_file']}",
        "sha256": sha256(src), "w": b["width"], "h": b["height"],
        "qa_note": "12-29 切件实验件；eco 为建议归类、footprint/遮挡为档位建议，待 GLM/DS 复核后再置 final",
    })

# ---- ground 段：全部 missing ----
ground = {}
for k, (eco, walk, cn) in GROUNDS.items():
    ground[k] = {"tex": None, "col": 0, "status": "missing", "eco": eco, "walk": walk,
                 "label": cn,
                 "note": "无合格可平铺等距地表真件；候选源板需走专门 tile 制作步，不用程序/占位冒充"}

manifest = {
    "batch": "s2_1_step1_static_assets",
    "date": "2027-01-02",
    "projection": {"tile": [48, 24], "px_per_m": 32, "note": "GLM 步1 口径建议，待 host 拍板"},
    "ground": ground,
    "props": props,
    "decals": decals,
    "excluded": excluded,
    "counts": {"props": len(props), "decals": len(decals), "excluded": len(excluded),
               "ground_missing": len(ground)},
}
json.dump(manifest, open(os.path.join(PKG, "manifest.json"), "w", encoding="utf-8"),
          ensure_ascii=False, indent=2)

with open(os.path.join(PKG, "manifest.csv"), "w", encoding="utf-8-sig", newline="") as f:
    wcsv = csv.writer(f)
    wcsv.writerow(["asset_id", "eco", "category", "quality_status", "path", "blocking",
                   "footprint_m", "anchor", "target_h", "height_px", "w", "h", "source_ref"])
    for it in props + decals:
        wcsv.writerow([it["asset_id"], it["eco"], it["category"], it["quality_status"], it["path"],
                       it["blocking"], "|".join(map(str, it["footprint_m"])), it["anchor"],
                       it["target_h"], it["height_px"], it["w"], it["h"], it["source_ref"]])

print("props", len(props), "decals", len(decals), "excluded", len(excluded), "ground_missing", len(ground))
from collections import Counter
print("eco/quality", Counter((p["eco"], p["quality_status"]) for p in props))
print("decals eco", Counter(d["eco"] for d in decals))
