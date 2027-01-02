# -*- coding: utf-8 -*-
"""第二轮：把 provisional 切件映射为正式 asset_id，落 slices/，汇总 manifest.json/csv。
锚点/碰撞/PPU 均为美术建议档位；真值由 DS 按引擎网格复核。final=false 同样入 manifest 并写原因。
"""
import os, sys, json, csv, shutil, hashlib

HERE = os.path.dirname(os.path.abspath(__file__))
INTAKE = os.path.dirname(HERE)
ROOT = os.path.abspath(os.path.join(INTAKE, "..", "..", ".."))
RAW_SL = os.path.join(INTAKE, "slices", "_raw")
SL = os.path.join(INTAKE, "slices")
DECAL = os.path.join(SL, "decals")
os.makedirs(DECAL, exist_ok=True)

# 源文件（与归档台账一致）
SRC = {
    "2702795c0d54d9cc.png": "Gemini_Generated_Image_2702795c0d54d9cc.png",
    "2702795c0d54d9cc_(1).png": "Gemini_Generated_Image_2702795c0d54d9cc (1).png",
    "2702795c0d54d9cc_(2).png": "Gemini_Generated_Image_2702795c0d54d9cc (2).png",
    "8404976c0190890f.png": "Gemini_Generated_Image_8404976c0190890f.png",
    "8404976c0190890f_(1).png": "Gemini_Generated_Image_8404976c0190890f (1).png",
    "8404jpeg": "Gemini_Generated_Image_8404976c0190890f.jpeg",
    "c5fe7ef7e2b6131a_(1).png": "Gemini_Generated_Image_c5fe7ef7e2b6131a (1).png",
    "c5fe7ef7e2b6131a_(2).png": "Gemini_Generated_Image_c5fe7ef7e2b6131a (2).png",
}

FOOT = {"L": [0.62, 0.22], "M": [0.50, 0.16], "S": [0.38, 0.13], "F": [0.50, 0.50]}
THEIH = {"L": "56-72", "M": "32-48", "S": "16-28", "F": "16-24"}

# (stem, idx, asset_id, cn, eco, category, size, blocking, note, final)
T = [
    # 2702.png 16 过渡贴片
    ("2702795c0d54d9cc.png", 0, "oa_shoreline_strip_a", "水岸卵石条带A", "oa", "decal", "F", False, "水岸过渡贴片，带水缘", True),
    ("2702795c0d54d9cc.png", 1, "oa_water_edge_pebble_a", "水缘卵石竖条A", "oa", "decal", "F", False, "水岸过渡贴片", True),
    ("2702795c0d54d9cc.png", 2, "oa_vine_stone_crack_a", "藤蔓石缝A", "oa", "decal", "F", False, "草地/石面过渡", True),
    ("2702795c0d54d9cc.png", 3, "oa_shoreline_strip_b", "水岸卵石条带B", "oa", "decal", "F", False, "水岸过渡贴片", True),
    ("2702795c0d54d9cc.png", 4, "oa_water_edge_rock_a", "水缘岩石角A", "oa", "decal", "F", False, "水岸/石面过渡", True),
    ("2702795c0d54d9cc.png", 5, "oa_grass_root_crack_a", "草壤根裂A", "oa", "decal", "F", False, "草地贴片", True),
    ("2702795c0d54d9cc.png", 6, "oa_vine_stone_wall_a", "藤蔓石墙A", "oa", "decal", "F", False, "石面过渡贴片", True),
    ("2702795c0d54d9cc.png", 7, "oa_stone_path_succulent_a", "石板路多肉A", "oa", "decal", "F", False, "路面贴片", True),
    ("2702795c0d54d9cc.png", 8, "oa_succulent_ground_patch", "多肉地被斑块", "oa", "decal", "F", False, "地面植被贴片", True),
    ("2702795c0d54d9cc.png", 9, "oa_pebble_scatter", "碎石散点", "oa", "decal", "F", False, "贴地碎石装饰", True),
    ("2702795c0d54d9cc.png", 10, "oa_lily_pond_patch", "睡莲水洼贴片", "oa", "decal", "F", False, "水面/岸缘贴片，非陆地 tile", True),
    ("2702795c0d54d9cc.png", 11, "oa_root_crack_star", "根裂星形贴片", "oa", "decal", "F", False, "地面裂纹贴片", True),
    ("2702795c0d54d9cc.png", 12, "oa_cross_path_dirt", "十字土路贴片", "oa", "decal", "F", False, "岔路过渡贴片", True),
    ("2702795c0d54d9cc.png", 13, "oa_diagonal_dirt_path", "斜向土路贴片", "oa", "decal", "F", False, "路面过渡贴片", True),
    ("2702795c0d54d9cc.png", 14, "oa_pebble_debris_patch", "卵石杂物斑块", "oa", "decal", "F", False, "贴地杂物装饰", True),
    ("2702795c0d54d9cc.png", 15, "oa_cracked_stone_cross", "裂石十字贴片", "oa", "decal", "F", False, "石面裂纹贴片", True),
    # 2702(1) 3 桥
    ("2702795c0d54d9cc_(1).png", 0, "oa_steel_truss_walkway", "钢架桁架步道桥", "oa", "prop", "L", True, "高架步行桥，藤蔓覆面", True),
    ("2702795c0d54d9cc_(1).png", 1, "oa_concrete_highway_bridge", "残破混凝土公路桥", "oa", "prop", "L", True, "大型结构，断筋外露", True),
    ("2702795c0d54d9cc_(1).png", 2, "oa_rusty_ramp_bridge", "锈蚀坡道便桥", "oa", "prop", "L", True, "坡道引桥", True),
    # 2702(2) 4 大件
    ("2702795c0d54d9cc_(2).png", 0, "oa_ruined_pump_pipe_building", "藤蔓泵房废墟", "oa", "prop", "L", True, "被植被吞没的泵房", True),
    ("2702795c0d54d9cc_(2).png", 1, "oa_succulent_banyan_tree", "多肉榕树", "oa", "prop", "L", False, "大型植被，垂蔓", True),
    ("2702795c0d54d9cc_(2).png", 2, "oa_crane_work_boat", "吊机作业船", "oa", "prop", "L", True, "半沉驳船，睡莲环绕", True),
    ("2702795c0d54d9cc_(2).png", 3, "oa_rock_cliff_broken_rails", "断轨岩崖", "oa", "prop", "L", True, "岩崖+废钢轨", True),
    # 8404.png 13 废墟件
    ("8404976c0190890f.png", 0, "oa_vine_wall_segment", "藤蔓墙段", "oa", "prop", "M", True, "残墙段", True),
    ("8404976c0190890f.png", 1, "oa_cracked_wall_root", "裂墙根须", "oa", "prop", "M", True, "开裂残墙", True),
    ("8404976c0190890f.png", 2, "oa_collapsed_wall_rubble", "垮墙瓦砾", "oa", "prop", "M", False, "废墟堆", True),
    ("8404976c0190890f.png", 3, "oa_vine_chainlink_fence", "藤蔓铁丝网围栏", "oa", "prop", "M", True, "围栏", True),
    ("8404976c0190890f.png", 4, "oa_broken_fence_root", "破围栏根须", "oa", "prop", "M", False, "破损围栏", True),
    ("8404976c0190890f.png", 5, "oa_fence_rubble", "围栏废墟堆", "oa", "prop", "S", False, "倒伏围栏", True),
    ("8404976c0190890f.png", 6, "oa_pipe_root_bundle", "根缠管道", "oa", "prop", "M", True, "管道+根须", True),
    ("8404976c0190890f.png", 7, "oa_broken_leaking_pipe", "断裂渗漏管", "oa", "prop", "M", True, "破管带绿液", True),
    ("8404976c0190890f.png", 8, "oa_valve_pipe_rubble", "阀门管废墟", "oa", "prop", "M", False, "废墟管件", True),
    ("8404976c0190890f.png", 9, "oa_low_stone_wall", "矮石墙", "oa", "prop", "M", True, "残墙", True),
    ("8404976c0190890f.png", 10, "oa_succulent_root_rosette", "多肉根座", "oa", "prop", "S", False, "贴地植被", True),
    ("8404976c0190890f.png", 11, "oa_old_wheel_brush", "旧木轮灌丛", "oa", "prop", "S", False, "废弃轮件+草", True),
    ("8404976c0190890f.png", 12, "oa_rusted_plate_scatter", "锈板散点", "oa", "prop", "S", False, "贴地废板装饰", True),
    # 8404(1) 13 高架建筑/面板
    ("8404976c0190890f_(1).png", 0, "oa_stilt_house_intact", "完好高脚棚屋", "oa", "prop", "L", True, "水上高脚屋", True),
    ("8404976c0190890f_(1).png", 1, "oa_unfinished_frame_stilt", "未完工高脚框架", "oa", "prop", "L", True, "木骨架脚手架", True),
    ("8404976c0190890f_(1).png", 2, "oa_damaged_bunker_stilt", "损毁高脚地堡", "oa", "prop", "L", True, "冒烟破损地堡", True),
    ("8404976c0190890f_(1).png", 3, "oa_overgrown_pod_house", "覆菌高脚屋", "oa", "prop", "L", True, "被菌根覆面", True),
    ("8404976c0190890f_(1).png", 4, "oa_armor_wall_panel", "装甲墙板", "oa", "prop", "M", True, "墙体面板", True),
    ("8404976c0190890f_(1).png", 5, "oa_corner_wall_panel", "转角墙板", "oa", "prop", "M", True, "L 形转角面板", True),
    ("8404976c0190890f_(1).png", 6, "oa_vent_panel", "通风口面板", "oa", "prop", "M", True, "墙面板件", True),
    ("8404976c0190890f_(1).png", 7, "oa_corrugated_barricade", "波纹板路障", "oa", "prop", "M", True, "沙袋+铁皮 barricade", True),
    ("8404976c0190890f_(1).png", 8, "oa_blast_door", "防爆门", "oa", "prop", "M", True, "墙体门件", True),
    ("8404976c0190890f_(1).png", 9, "oa_hatch_cover", "舱口盖", "oa", "prop", "M", True, "顶部盖板", True),
    ("8404976c0190890f_(1).png", 10, "oa_support_bracket", "支撑支架组", "oa", "prop", "S", False, "双 L 支架；右缘带天线盘残边待修", False),
    ("8404976c0190890f_(1).png", 11, "oa_satellite_dish", "卫星天线盘", "oa", "prop", "M", False, "通讯件", True),
    ("8404976c0190890f_(1).png", 12, "oa_cable_junction_box", "线缆接线盒", "oa", "prop", "S", False, "线缆盒，左上角带短线残边", True),
    # 8404jpeg 16 棋盘格抠底
    ("8404jpeg", 0, "mu_pod_cluster", "菌囊簇", "mu", "prop", "M", False, "绿菌囊丛", True),
    ("8404jpeg", 1, "mu_cracked_pod", "开裂菌囊", "mu", "prop", "M", False, "破囊流液", True),
    ("8404jpeg", 2, "mu_valve_root", "阀门菌根A", "mu", "prop", "M", True, "阀门缠根", True),
    ("8404jpeg", 3, "mu_valve_root_b", "阀门菌根B", "mu", "prop", "M", True, "阀门缠根", True),
    ("8404jpeg", 4, "mu_hollow_stump", "空心残桩", "mu", "prop", "S", False, "枯桩根座", True),
    ("8404jpeg", 5, "mu_sapling_root_hole", "根穴新芽", "mu", "prop", "S", False, "根孔小苗", True),
    ("8404jpeg", 6, "oa_broken_pipe", "断裂旧管", "oa", "prop", "M", False, "废管件", True),
    ("8404jpeg", 7, "mu_valve_root_pods", "阀门菌根囊", "mu", "prop", "M", True, "阀门+菌囊", True),
    ("8404jpeg", 8, "oa_battery_rack_intact", "完好蓄电架", "oa", "prop", "M", True, "电池机柜", True),
    ("8404jpeg", 9, "oa_battery_rack_broken", "破损蓄电架", "oa", "prop", "M", False, "倒塌机柜", True),
    ("8404jpeg", 10, "mu_slime_pod_cluster", "粘液孢团", "mu", "prop", "S", False, "半透孢团", True),
    ("8404jpeg", 11, "oa_pipe_fittings_wire", "管件线缆组", "oa", "prop", "S", False, "接头+电线", True),
    ("8404jpeg", 12, "oa_abandoned_enclosure", "废弃围栏笼", "oa", "prop", "M", True, "笼架废墟", True),
    ("8404jpeg", 13, "oa_broken_rack_frame", "断架框架", "oa", "prop", "S", False, "倒伏框架", True),
    ("8404jpeg", 14, "mu_root_bundle", "菌根须捆", "mu", "prop", "S", False, "根须束", True),
    ("8404jpeg", 15, "oa_rock_cluster", "灰岩堆", "oa", "prop", "S", False, "岩石组", True),
    # c5fe(1) 16 图标/缩览
    ("c5fe7ef7e2b6131a_(1).png", 0, "mu_water_storage_pod", "储水囊泡", "mu", "icon", "S", False, "材料图标", True),
    ("c5fe7ef7e2b6131a_(1).png", 1, "oa_algae_alloy_plate", "藻生合金残件", "oa", "icon", "S", False, "材料图标", True),
    ("c5fe7ef7e2b6131a_(1).png", 2, "mu_root_fiber_bundle", "菌丝根须捆", "mu", "icon", "S", False, "材料图标", True),
    ("c5fe7ef7e2b6131a_(1).png", 3, "oa_lime_calcite_ore", "石灰钙化矿石", "oa", "icon", "S", False, "材料图标", True),
    ("c5fe7ef7e2b6131a_(1).png", 4, "oa_worn_circuit_board", "水蚀电路板", "oa", "icon", "S", False, "材料图标", True),
    ("c5fe7ef7e2b6131a_(1).png", 5, "oa_leaky_battery", "渗漏储能电池", "oa", "icon", "S", False, "材料图标", True),
    ("c5fe7ef7e2b6131a_(1).png", 6, "oa_hydraulic_valve_fitting", "液压阀门接头", "oa", "icon", "S", False, "材料图标", True),
    ("c5fe7ef7e2b6131a_(1).png", 7, "oa_mossy_cable_coil", "生苔线缆盘", "oa", "icon", "S", False, "材料图标", True),
    ("c5fe7ef7e2b6131a_(1).png", 8, "mu_pod_extract_syringe", "孢浆提取针剂", "mu", "icon", "S", False, "药剂图标", True),
    ("c5fe7ef7e2b6131a_(1).png", 9, "oa_wetland_purification_vial", "净水药剂瓶", "oa", "icon", "S", False, "药剂图标", True),
    ("c5fe7ef7e2b6131a_(1).png", 10, "mu_dried_pod_strips", "风干菌条干", "mu", "icon", "S", False, "食材图标", True),
    ("c5fe7ef7e2b6131a_(1).png", 11, "mu_pressure_gas_canister", "加压储气罐", "mu", "icon", "S", False, "材料图标", True),
    ("c5fe7ef7e2b6131a_(1).png", 12, "mu_siphon_pod_creeper", "汲液囊泡体", "mu", "icon", "S", False, "怪物缩览图标", True),
    ("c5fe7ef7e2b6131a_(1).png", 13, "mu_root_cyst_stalker", "气生根泵兽", "mu", "icon", "S", False, "怪物缩览图标", True),
    ("c5fe7ef7e2b6131a_(1).png", 14, "oa_half_submerged_boat_diorama", "半沉驳船缩览", "oa", "prop", "M", False, "场景微缩摆件，非图标", True),
    ("c5fe7ef7e2b6131a_(1).png", 15, "oa_ruined_pump_diorama", "废弃泵房缩览", "oa", "prop", "M", False, "场景微缩摆件，非图标", True),
    # c5fe(2) 9 VFX
    ("c5fe7ef7e2b6131a_(2).png", 0, "mu_green_smoke", "绿孢烟雾", "mu", "vfx", "F", False, "烟团特效", True),
    ("c5fe7ef7e2b6131a_(2).png", 1, "mu_geyser_spore", "孢子喷发", "mu", "vfx", "F", False, "喷发特效", True),
    ("c5fe7ef7e2b6131a_(2).png", 2, "mu_swirl_tornado", "旋流风柱", "mu", "vfx", "F", False, "旋风特效", True),
    ("c5fe7ef7e2b6131a_(2).png", 3, "mu_pod_splash", "孢浆迸溅", "mu", "vfx", "F", False, "迸溅特效", True),
    ("c5fe7ef7e2b6131a_(2).png", 4, "mu_glowing_pool", "发光孢池", "mu", "vfx", "F", False, "池光特效", True),
    ("c5fe7ef7e2b6131a_(2).png", 5, "mu_brown_splash", "浊液泼溅", "mu", "vfx", "F", False, "泼溅特效", True),
    ("c5fe7ef7e2b6131a_(2).png", 6, "mu_water_ripple", "水面涟漪", "mu", "vfx", "F", False, "涟漪特效", True),
    ("c5fe7ef7e2b6131a_(2).png", 7, "mu_root_web", "菌根网幕", "mu", "vfx", "F", False, "根网特效", True),
    ("c5fe7ef7e2b6131a_(2).png", 8, "mu_spore_drift", "孢粉漂流", "mu", "vfx", "F", False, "飘孢特效", True),
]

# 仅参考/未入库板（final=false）
REFS = [
    ("ref_c5fe_monster_sheet", "Gemini_Generated_Image_c5fe7ef7e2b6131a.jpeg", "mu", "reference",
     "四变异体设定板（英文/中文标题+网格纸标注）；标注未去除，引擎无对应接线，仅留档参考。"),
    ("ref_c5fe_annotation_board", "Gemini_Generated_Image_c5fe7ef7e2b6131a.png", "mixed", "reference",
     "测量标注板（角色朝向线框/建筑轮廓框/径向范围盘/地面格网）；引导线与标注不入成品，仅留档。"),
    ("ref_2702_ground_texture", "Gemini_Generated_Image_2702795c0d54d9cc.jpeg", "oa", "reference",
     "四宫格地表纹理源；睡莲水面象限已弃用，陆地/碎石/卵石象限用于 iso_oa_ground.png 投影。"),
]


def sha(p):
    return hashlib.sha256(open(p, "rb").read()).hexdigest()


def main():
    summary = json.load(open(os.path.join(INTAKE, "tools", "_cut_summary.json"), encoding="utf-8"))
    rows = []
    for stem, idx, aid, cn, eco, cat, size, block, note, final in T:
        src_name = SRC[stem]
        if src_name in summary:
            rec = summary[src_name]["items"][idx]
            bbox = rec["bbox"]
            src_png = os.path.join(RAW_SL, os.path.basename(rec["file"]))
        else:
            bbox = None
            src_png = os.path.join(RAW_SL, f"{stem}_{idx:02d}.png")
        sub = "decals" if cat == "decal" else ""
        dst = os.path.join(SL, sub, aid + ".png") if sub else os.path.join(SL, aid + ".png")
        shutil.copyfile(src_png, dst)
        im = Image.open(dst); w, h = im.size
        rel = f"slices/{sub + '/' if sub else ''}{aid}.png"
        rows.append({
            "asset_id": aid, "name_cn": cn, "eco": eco, "category": cat,
            "final": final, "path": rel, "w": w, "h": h, "sha256": sha(dst),
            "source_file": SRC[stem], "src_bbox": bbox,
            "anchor_norm": "0.5,1.0", "footprint_m_hint": FOOT[size],
            "blocking_hint": block, "target_h_px_hint": THEIH[size], "qa_note": note,
        })
    # iso tile
    tile = os.path.join(INTAKE, "tiles", "iso_oa_ground.png")
    tw, th = Image.open(tile).size
    rows.append({
        "asset_id": "iso_oa_ground", "name_cn": "绿洲菱形地表图集(4格)", "eco": "oa",
        "category": "ground_tile", "final": False,
        "path": "tiles/iso_oa_ground.png", "w": tw, "h": th, "sha256": sha(tile),
        "source_file": "Gemini_Generated_Image_2702795c0d54d9cc.jpeg", "src_bbox": None,
        "anchor_norm": "0.5,0.5", "footprint_m_hint": [1.0, 1.0], "blocking_hint": False,
        "target_h_px_hint": "n/a",
        "qa_note": "自评未达可替换 temp 占位：象限投影后纹理偏暗、格间未做无缝，仅可作管线占位；待 DS/host 实机复核后再定 final。",
    })
    # 参考板
    for rid, sf, eco, cat, note in REFS:
        rows.append({
            "asset_id": rid,
            "name_cn": "参考板", "eco": eco, "category": cat, "final": False,
            "path": "", "w": None, "h": None, "sha256": None,
            "source_file": sf, "src_bbox": None, "anchor_norm": "",
            "footprint_m_hint": [], "blocking_hint": False, "target_h_px_hint": "",
            "qa_note": note,
        })

    meta = {
        "batch": "new_gemini_20261230_intake",
        "count": len(rows),
        "final_true": sum(1 for r in rows if r["final"]),
        "final_false": sum(1 for r in rows if not r["final"]),
        "note": "锚点/碰撞/PPU/高度均为美术建议档位，真值由 DS 按引擎网格复核；玩家可见名以 GLM 名词表为准。",
        "items": rows,
    }
    json.dump(meta, open(os.path.join(INTAKE, "manifest.json"), "w", encoding="utf-8"),
              ensure_ascii=False, indent=2)
    with open(os.path.join(INTAKE, "manifest.csv"), "w", encoding="utf-8-sig", newline="") as f:
        w = csv.DictWriter(f, fieldnames=list(rows[0].keys()))
        w.writeheader(); w.writerows(rows)
    print(f"manifest: {len(rows)} items, final=true {meta['final_true']}, false {meta['final_false']}")


if __name__ == "__main__":
    from PIL import Image
    main()
