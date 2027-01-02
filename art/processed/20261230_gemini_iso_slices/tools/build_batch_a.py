# -*- coding: utf-8 -*-
"""
第一批可入库候选 = f07c 营地生存板 26 件。
从自动切件 + boxes.json 出发，套美术语义映射，产出：
  batch_a_camp/<asset_id>.png          命名切件（保留原始 src_idx 可追溯）
  batch_a_camp/batch_a_camp.csv        DS/策划可读清单（utf-8-sig）
  batch_a_camp/batch_a_camp.json       同数据结构化 + 口径说明
锚点/碰撞只给美术建议档位，精确 PPU、碰撞 extents、walkmask 由 DS 按引擎网格校准。
玩家可见中文名仅美术建议，最终以 GLM 资源名词表为准；内部 id 稳定可被 DS 引用。
"""
import os, json, csv, shutil, hashlib, datetime

ROOT = r"D:\GameDev\project\ashland-s2\art\processed\20261230_gemini_iso_slices"
OUT = os.path.join(ROOT, "batch_a_camp")
os.makedirs(OUT, exist_ok=True)

# 每条: (id, 建议中文名, 类别, 是否阻挡, 建议用途, 脚底档位, walkmask建议)
# 脚底档位 L=大型建筑/结构 M=中型道具/资源点 S=小型散件 FLAT=贴地装饰
M = {
 "Gemini_Generated_Image_f07c87d624d37080.png": {
   0: ("camp_shelter_tarp_rock", "岩壁补丁庇护棚", "shelter", "yes", "遮蔽/休息点(功能待GLM)", "L", "block_footprint"),
   1: ("camp_furnace_generator_rig", "锈蚀炉罐机组", "production", "yes", "冶炼/能源/热源(待GLM)", "L", "block_footprint"),
   2: ("camp_deadwood_hollow_log", "空心倒木菌根", "resource_cover", "partial", "木材资源点/掩体(待GLM)", "L", "block_core"),
   3: ("camp_watchtower_scaffold", "木制高架瞭望棚", "watch", "yes", "瞭望/守夜位(待GLM)", "L", "block_footprint"),
 },
 "Gemini_Generated_Image_f07c87d624d37080 (1).png": {
   0: ("camp_campfire_tripod_pot", "篝火三脚架吊锅", "fire_cooking", "yes", "篝火/烹饪/暖光主源", "M", "block_footprint"),
   1: ("camp_crate_backpack_stack", "金属箱木箱背包组", "storage", "yes", "储物箱组", "M", "block_footprint"),
   2: ("camp_workbench_tools", "工具工作台", "crafting", "yes", "建造/合成工作台", "M", "block_footprint"),
   3: ("flora_glowcap_cyan_cluster", "青荧菌簇", "biome_flora", "no", "发光菌/采集或光源装饰", "S", "none"),
   4: ("resource_fungi_log_bundle", "菌生朽木捆", "resource_node", "partial", "木材/菌材采集点", "M", "block_core"),
   5: ("resource_crystal_ore_rock", "紫晶金脉矿岩", "resource_node", "yes", "矿石采集点", "M", "block_footprint"),
   6: ("camp_water_filter_rig", "滤水储水器", "production", "yes", "净水/储水设施(待GLM)", "M", "block_footprint"),
   7: ("defense_barricade_scrap_wire", "废铁铁丝网障碍", "defense", "yes", "路障/防御件", "M", "block_footprint"),
   8: ("marker_grave_cairn_cross", "石堆十字木标", "marker_decor", "partial", "路标/纪念装饰", "S", "block_core"),
 },
 "Gemini_Generated_Image_f07c87d624d37080 (2).png": {
   0: ("flora_trumpet_mushroom_white", "白喇叭菌簇", "biome_flora", "no", "菌植装饰/采集(待GLM)", "S", "none"),
   1: ("flora_glow_mushroom_deadwood", "蓝荧菌腐木", "resource_flora", "partial", "发光菌+朽木组合采集点", "M", "block_core"),
   2: ("flora_purple_cap_stump", "紫盖菌树桩", "resource_flora", "partial", "菌/木材采集点", "M", "block_core"),
   3: ("decor_rock_scatter_small", "碎石散块", "decor", "no", "贴地碎石装饰", "S", "none"),
   4: ("scrap_gear_pile", "废铁齿轮残骸堆", "scrap_resource", "partial", "废铁/零件采集堆", "M", "block_core"),
   5: ("resource_hollow_stump_shelf_fungi", "层孔菌空心树桩", "resource_flora", "partial", "木材/菌采集点", "M", "block_core"),
   6: ("resource_firewood_stack", "柴捆", "resource_storage", "partial", "燃料/木材堆", "S", "block_core"),
   7: ("camp_lantern_crate_fuel", "油灯木箱油桶组", "storage_light", "partial", "储物+提灯暖光点缀", "M", "block_core"),
   8: ("marker_rusted_signpost", "锈箭头路标", "marker_decor", "partial", "路标", "S", "block_core"),
 },
 "Gemini_Generated_Image_f07c87d624d37080 (3).png": {
   0: ("mu_rock_platform_moss", "菌化岩台", "terrain_structure", "yes", "抬高岩台/地形结构", "L", "block_footprint"),
   1: ("mu_root_arch_gate", "菌根拱门", "structure_gate", "partial", "拱门/通道框，建议两侧阻挡中央可通行", "L", "sides_block_center_pass"),
   2: ("mu_scrap_gantry_wreck", "工业钢架残骸", "obstacle_structure", "yes", "大型残骸障碍/掩体", "L", "block_footprint"),
   3: ("mu_biomass_mother_bulb", "菌巢母瘤", "biome_structure", "yes", "腐海大型结构/潜在资源或威胁(待GLM)", "L", "block_footprint"),
 },
}

FOOT_HINT = {
 "L": "脚底椭圆约 宽0.62-0.80 / 纵深0.16-0.24（贴图像底边，接触影内沿）",
 "M": "脚底椭圆约 宽0.45-0.65 / 纵深0.12-0.20",
 "S": "脚底椭圆约 宽0.30-0.50 / 纵深0.10-0.16",
}

rows = []
for src, items in M.items():
    stem = os.path.splitext(src)[0].replace("Gemini_Generated_Image_", "").replace(" ", "_")
    box_path = os.path.join(ROOT, "spec", stem + "_boxes.json")
    man = json.load(open(box_path, encoding="utf-8"))
    by_idx = {c["index"]: c for c in man["cuts"]}
    for idx, (aid, cn, cat, block, use, size, walk) in items.items():
        c = by_idx[idx]
        src_png = os.path.join(ROOT, c["file"].replace("/", os.sep))
        dst = os.path.join(OUT, aid + ".png")
        shutil.copyfile(src_png, dst)
        h = hashlib.sha256(open(dst, "rb").read()).hexdigest()
        rows.append({
            "asset_id": aid,
            "display_name_cn_art_suggested": cn,
            "source_board": src,
            "source_index": idx,
            "named_file": aid + ".png",
            "width": c["bbox"][2], "height": c["bbox"][3],
            "sha256": h,
            "category": cat,
            "blocks_movement": block,
            "suggested_use": use,
            "size_class": size,
            "anchor_norm": "0.5,1.0(bottom-center;feet_review)",
            "collision_hint": FOOT_HINT[size] + "；美术目测档位，需DS按引擎网格校准",
            "walkmask_hint": walk,
            "baked_contact_shadow": "yes",
            "naming_status": "art_suggested; 玩家可见名以GLM资源名词表为准，内部id可被DS引用",
        })

csv_path = os.path.join(OUT, "batch_a_camp.csv")
with open(csv_path, "w", encoding="utf-8-sig", newline="") as f:
    w = csv.DictWriter(f, fieldnames=list(rows[0].keys()))
    w.writeheader(); w.writerows(rows)

meta = {
 "batch": "gemini_20261229_batch_a_camp",
 "generated": datetime.datetime.now().isoformat(timespec="seconds"),
 "source_dir": "art/raw/ref_gemini_20261229",
 "count": len(rows),
 "style_note": "Gemini iso 厚涂废土件，自带柔和接触影；深灰紫底合成QA未见明显白边/硬雾矩形。与host最新赛璐璐Q版方向不完全同画风，但host 2026-12-30明确现有Gemini/豆包板优先工程化复用，不重画。",
 "scale_note": "未在本批自动定PPU：源板无同框角色。导入后以 art/refs/concept_realgame_iso_20261230.jpg 的角色-物件比例校准；美术目测高度档 大型建筑1.4-1.8x角色高、工作台/炉/滤水0.9-1.2x、篝火/箱/小件0.5-0.8x。需DS/host实机确认。",
 "anchor_note": "统一先给 bottom-center(0.5,1.0)；因保留烘焙接触影，底边是阴影前缘而非硬脚底，DS需在Godot按接触影内沿/Y-sort校准。",
 "collision_note": "collision/walkmask均为美术建议档位，不是s2_tiles.json或碰撞层真值；投影路线(iso2.5D vs 48方格)与运行配置以DS T-082/T-091及host拍板为准。",
 "items": rows,
}
json_path = os.path.join(OUT, "batch_a_camp.json")
json.dump(meta, open(json_path, "w", encoding="utf-8"), ensure_ascii=False, indent=2)
print(f"batch A: {len(rows)} named cuts -> {OUT}")
print(csv_path)
