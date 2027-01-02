# -*- coding: utf-8 -*-
"""
63 件恢复上传包语义 enrichment（只生成清单，不切图/不抠图/不生图/不入库）。
输入：inventory63_raw.json（build_inventory_63.py 产物，含 sha/尺寸/旧清库 reason）
输出：
  ../整理清单_20261230.csv
  ../整理清单_20261230.md
  inventory63_final.json
口径：host 10 类（T094）；只写“怎么切/抠/修/参考”，不写“不可用/否定”。
"""
import os, json, csv, datetime, collections

HERE = os.path.dirname(os.path.abspath(__file__))
PROC = os.path.dirname(HERE)
RAW_DOC = json.load(open(os.path.join(HERE, "inventory63_raw.json"), encoding="utf-8"))
RAW = RAW_DOC["files"]

CAT = {
 "T1": "1 地形地图", "T2": "2 建筑据点", "T3": "3 资源物", "T4": "4 墙体障碍",
 "T5": "5 放置物道具", "T6": "6 角色生物", "T7": "7 物品图鉴", "T8": "8 HUD界面",
 "T9": "9 特效环境装饰", "T10": "10 技术辅助",
}

# 每条：内容, 主类, flags, 建议板级组名/单体id, 特殊处理追加(可选)
# flags: multi=多组件板 single=单体 board=展示/场景板 label=带中文标注
#         alpha=透明底 gray=灰/白底需抠 topdown=俯视/正交 decal=羽化地表贴片
#         slab=带厚度地台/hex nonseq=无动作序列 tech=技术示意图 index=索引/校验
E = {}

# ---------- Gemini 新批 21 ----------
E["2637.png"]   = ("mu 菌化水泥隔离墩/铁丝网/管道的完好-破损-断裂-泄漏约12件", "T4", "multi,alpha", "mu_defense_wall_pipe_states")
E["2637(1).png"]= ("mu 菌化方舱据点：完好/施工框架/损毁/菌化4态+墙门窗舱盖支架卫星电箱等部件", "T2", "multi,alpha", "mu_shelter_states_modules")
E["2637(2).png"]= ("mu 资源/采集/掉落：晶矿与菌管装置多状态、培养舱、虫甲、菌丝束、框架、电路板、石料", "T3", "multi,alpha", "mu_resource_nodes_drops")
E["5b3c.jpeg"]  = ("三生态(wl/oa/mu)厚菱形地形slab总览+拼合演示(含比例角色)+小型建筑地台", "T1", "board,slab", "biome_slab_overview_ref", "带厚度展示地台与排版，作材质构成/比例参考；非flat可平铺tile，不整板切。")
E["5eec.png"]   = ("wl 荒漠据点建筑：完好/施工/损毁/沙埋4态+墙转角窗沙袋门舱盖液压杆卫星电箱部件", "T2", "multi,alpha", "wl_outpost_states_modules")
E["5eec(1).png"]= ("wl 沙袋墙/铁丝网/管道的完好-破损-沙埋三态+断墙砖堆轮组铁板", "T4", "multi,alpha", "wl_defense_scrap_states")
E["5eec(2).png"]= ("拼凑废土武器工具6件：战斧/镐/砍刀/矛/钩杖/链锯", "T7", "multi,alpha", "item_weapon_tool_scrap", "可切物品图标与手持/掉落精灵；非攻击动作序列。")
E["5eec.jpeg"]  = ("【带中文标注】半埋合金残骸矿/砂岩铁矿脉/废弃机电核心各4态+装甲板齿轮线缆矿石掉落组", "T3", "board,label", "wl_resource_four_states_labeled", "标题与物件混排：按子件框定位裁切并剔除文字带，或只用无文字帧；四态可直接对照资源状态编号。")
E["6afe.png"]   = ("菌化变异武器6件（对应5eec器型，附紫菌囊/骨刺/菌丝）", "T7", "multi,alpha", "item_weapon_mu_corrupted")
E["746d.png"]   = ("mu 大型残骸结构4件：菌穿舱体/菌树管道机组/破损隔离墙/菌化服务器柜", "T2", "multi,alpha", "mu_wreck_structures_big")
E["746d(1).png"]= ("mu 断桥/坡道平台3件：钢格板桥/混凝土断桥/液压坡道，带菌根", "T2", "multi,alpha", "mu_bridge_ramp_decks", "桥/栈道为connector类精灵；切后给脚底桥面锚点与禁建/通行矩形建议。")
E["746d(2).png"]= ("mu 俯视道路裂缝/菌根/碎石拼块16件(4×4)，羽化地表底", "T1", "multi,alpha,topdown,decal", "decal_mu_road_cracks_topdown", "俯视正交decal而非iso建筑精灵：按贴花/地表混合材质用，需沿两等距轴修整或重投影，不做阻挡碰撞体。")
E["746d.jpeg"]  = ("mu 地表材质宫格4幅：混凝土菌污/金属格栅/腐水水岸/深裂岩地", "T1", "board", "ground_mu_material_sheet", "材质源：需几何重投影/降采样/修缝与平铺QA后入TileSet，不整板当tile。")
E["d431.png"]   = ("wl 黄沙道路/沙埋路面/残砖墙/裂缝/沙纹拼块16件(4×4)，羽化底", "T1", "multi,alpha,topdown,decal", "decal_wl_road_sand_topdown", "同746d(2)：作wl道路/沙埋decal，按iso轴修整/重投影。")
E["d431(1).png"]= ("wl 断桥/高架/沙埋坡道3件：钢桁架桥/混凝土断梁桥/锈板坡道", "T2", "multi,alpha", "wl_bridge_ramp_decks")
E["d431(2).png"]= ("wl 大型据点残骸4件：坠机机舱/断桥墩/卫星天线废墟/岩窟防爆门", "T2", "multi,alpha", "wl_landmark_wrecks")
E["d431.jpeg"]  = ("wl 地表材质宫格4幅：沙埋金属管线/碎石混凝土/砂岩裂隙/锈铁碎地", "T1", "board", "ground_wl_material_sheet", "材质源，需重投影/平铺修缝。")
E["d93f.png"]   = ("mu 静态特效贴片9件：孢子雾/喷烟柱/菌漩涡/菌囊堆/菌泉/爆浆/腐水洼/菌丝网/飘带", "T9", "multi,alpha", "vfx_mu_spore_burst_pack", "静态贴片非序列帧；动态效果优先引擎粒子，腐水/菌丝网可作地面decal。")
E["d93f(1).png"]= ("资源/物品/生物小图16枚(4×4)：晶簇/虫甲/菌丝束/菌囊/电路板/电池/线缆/阀门/注射器/药瓶/菌材/气罐/2只节肢怪/菌管装置/小地堡", "T7", "multi,alpha", "item_resource_mu_icons", "图标与场景小精灵混板：切后按用途分icons与props两目录，生物为静态设定。")
E["d93f(2).png"]= ("【带中文标注】技术示意4格：角色脚底锚点移动判定/建筑占地网格/障碍碰撞范围/资源采集触发圈", "T10", "tech,label", "tech_anchor_collision_guide", "仅作DS锚点/碰撞/占地/采集半径的口径沟通与验收参照，不切作游戏精灵。")
E["d93f.jpeg"]  = ("【带中文标题+网格底】mu 怪物分级图鉴：群聚小怪/普通捕食者/精英收割者/Boss巨兽", "T6", "board,label,nonseq", "creature_mu_bestiary_labeled", "设定/图鉴源；去标题网格后可作图鉴缩略，无动作帧，不能当行走/攻击序列。")

# ---------- Gemini 旧批 13 ----------
E["97b9.jpeg"]    = ("三生态总览板：wl/oa/mu 地表条+中央菱形地台+底部建筑道具列", "T1", "board,slab", "biome_overview_97b9_ref", "展示排版图，作材质/构成/比例参考，不整板切。")
E["97b9(1).jpeg"] = ("mu 正交俯视腐海实机地表场景(含比例角色)", "T1", "board,topdown", "ground_mu_topdown_scene_ref", "正交俯视且为整幅场景：地表按2:1 iso/48×24重制，角色与摆放仅作比例参考。")
E["cd3a.jpeg"]    = ("mu 菌岩/管道/菌根场景展示图", "T9", "board", "scene_mu_cd3a_ref", "氛围与构成参考；可切单体以同名透明PNG(cd3a.png)为准。")
E["cd3a(1).jpeg"] = ("mu 菌植/碎石/残骸场景展示图", "T9", "board", "scene_mu_cd3a_1_ref", "同上，物件切件以透明板为准。")
E["cd3a.png"]     = ("mu 大型件4个：巨菌树/焦岩山/工业管道残骸/荆棘菌根组合", "T2", "multi,alpha", "mu_big_flora_industrial_4")
E["cd3a(1).png"]  = ("mu 小型地表散件16个(4×4)：菌簇/枯灌/发光菌/碎石/根系/斑块", "T3", "multi,alpha,decal", "mu_scatter_flora_rock_16")
E["d658.png"]     = ("mu 大件4个：巨菌与焦岩(接触影相连)/紫菌簇/白珊瑚菌", "T3", "multi,alpha", "mu_flora_rock_big_4", "上排两体阴影桥接，自动框偏宽：切件需局部mask或人工分割线，避免带入相邻碎片。")
E["d658(1).png"]  = ("mu 菌植散件6个：白喇叭菌/蔓延菌丝网/紫灌丛/石板/蓝荧菌/菌根", "T3", "multi,alpha", "mu_flora_scatter_6")
E["d658(2).png"]  = ("mu 桥2座横板：石拱桥与木栈道(相邻带零星根系)", "T2", "multi,alpha", "mu_bridge_stone_wood_pair", "两桥连体排版：按左右分割+局部修边；桥面锚点/通行矩形交DS。")
E["f07c.png"]     = ("营地大型建筑4件：岩壁补丁庇护棚/锈蚀炉罐机组/空心倒木/木制瞭望棚", "T2", "multi,alpha", "camp_buildings_4", "已在20261230实验包切出26件候选，未入库；按全包统一PPU/命名复核。")
E["f07c(1).png"]  = ("营地道具9件：篝火吊锅/箱与背包/工作台/青荧菌/菌木/晶矿/滤水器/铁丝网障碍/石堆十字标", "T5", "multi,alpha", "camp_props_9a")
E["f07c(2).png"]  = ("营地资源道具9件：白喇叭菌/蓝菌腐木/紫盖树桩/碎石/废铁堆/层孔菌桩/柴捆/油灯箱桶组/锈路标", "T3", "multi,alpha", "camp_resource_props_9b")
E["f07c(3).png"]  = ("mu 结构4件：菌化岩台/菌根拱门/工业钢架残骸/菌巢母瘤", "T2", "multi,alpha", "mu_structures_4d")

# ---------- 豆包 19 ----------
db = {
 1:("mu 节肢怪物设计板约10只(甲虫/钳虫/独角/菌盖拟态/菌巢拟态等)","T6","multi,gray,nonseq","creature_mu_concept_sheet_db01","灰底多角色设定板：逐体抠底/分割；仅静态设定，无动作帧。"),
 2:("mu 资源点8组：钙化菌桩/大紫菌树/石圈坑/枯根桩/孢果蛋壳/紫菌簇/分叉枯桩/土坑","T3","multi,gray","resource_mu_flora_nodes_db02","每组带泥地footprint贴片：抠底时保留泥地接触底或与本体分层。"),
 3:("mu 菌化方舱4态+窗墙/舱门/卫星部件","T2","multi,gray","build_mu_shelter_states_db03"),
 4:("环境效果厚地台9块：孢子泡/腐水/菌丝裂缝/菌光簇/地火/雷击/烟团/骨堆/落叶","T9","multi,gray,slab","vfx_terrain_slabs_db04","带厚度菱形展示地台：特效主体可切，厚地台属展示底座，不当地形tile。"),
 5:("营地工坊道具8件+污渍贴片：菌囊培育架/炉台/金属箱/木工台/网笼/小菌笼/火盆/工具车","T5","multi,gray","camp_workshop_props_db05"),
 6:("mu 墙/网栏/管道完好-破损-断裂-泄漏-菌化多态约12件","T4","multi,gray","defense_mu_wall_pipe_db06"),
 7:("mu 资源物8组：钙化菌柱/紫菌树/蓝紫晶簇/菌丝束/紫菌簇/枯桩/铁矿土堆/锈蚀贝壳","T3","multi,gray","resource_mu_nodes_db07"),
 8:("mu 建筑与模块：菌化方舱/储罐/吊装平台/苔菌小屋+门2/转角墙/窗墙/楼梯2/卫星/电箱","T2","multi,gray","build_mu_modules_db08"),
 9:("mu 大型据点3座：圆顶管道机组/补丁方舱带外棚/内嵌钙化菌柱的卫星塔","T2","multi,gray","build_mu_landmarks_db09"),
 10:("六边形地形板8块+桥/平台3件+菌簇蛛网枯树枝堆水洼小地台6件","T1","multi,gray,slab","terrain_hex_bridge_decor_db10","hex厚板非48×24 iso目标网格：桥与装饰可切；地形板仅材质/构成参考，需重投影。"),
 11:("钙化白菌巨簇+破碎混凝土钢筋地台(单体精细)","T3","single,white","resource_calcified_cluster_big_db11"),
 12:("菌根缠绕的圆顶管道机组建筑(单体)","T2","single,white","build_mu_pipe_dome_db12"),
 13:("高架支腿方舱居所，带木梯/外平台/菌污(单体)","T2","single,white","build_mu_raised_cabin_db13"),
 14:("双层卫星通信塔，中部包裹巨大菌柱(单体)","T2","single,white","build_mu_comms_tower_db14"),
 15:("剖面式工坊/轨道车间：吊机/货架/工作台/机床/中央菌囊/铁轨(单体)","T2","single,white,cutaway","build_mu_workshop_cutaway_db15","剖视展示角度(无封闭外墙)：作内景/构成参考；若作实机精灵需另选闭合外观角度或由DS评估剖面用法。"),
 16:("蓝紫晶簇带岩石地台，粗勾边图标风(单体)","T3","single,white","resource_crystal_cluster_db16"),
 17:("折叠防风烹饪炉/工作台，底部融合淡绿地图网格底纹(单体)","T5","single,white,mapbg","camp_cook_station_db17","底部地图网格是展示底纹而非阴影：抠图时将地图底作独立decal分离或修除，避免带入网格方块。"),
 18:("破损菌化水泥隔离墙，粗勾边(单体)","T4","single,white","defense_mu_barrier_broken_db18"),
 19:("大紫菌×管道机组，带泥地接触影(单体)","T2","single,white","build_mu_mushroom_pipe_rig_db19"),
}

for _n, _v in db.items():
    E["db%d" % _n] = _v

LIMIT = {
 "multi": "多组件展示板，未切件前不能整板摆入场景/TileMap；子件PPU、脚底锚点、碰撞/walkmask/隐形墙均未标定。",
 "single": "单体白底/浅底原画，需抠底与修边；锚点/碰撞半径待DS按引擎网格校准。",
 "board": "不透明展示/场景/材质板，不能直接当透明精灵或无缝tile整板使用。",
 "topdown": "俯视/正交投影，与2:1 iso 48×24目标投影不一致，需重投影或仅作decal/参考。",
 "decal": "羽化地表贴片，应走贴花/地表混合，不做立体阻挡精灵。",
 "slab": "带厚度展示地台/hex网格，非可平铺flat地表，厚度与网格不能直接进TileMapLayer。",
 "label": "含中文标题/标注/网格/指示线，文字与排版不可进入游戏画面。",
 "nonseq": "静态设定/图鉴，无行走/攻击/采集等动作序列，不能替代动画帧。",
 "gray": "灰/白不透明底，直接叠放会成色块，需抠底/分割并处理边缘与接触影。",
 "alpha": "已是透明底，仍需清理半透明边缘白染、统一PPU与接触影。",
 "cutaway": "剖视展示视角，实机可用性受视角限制。",
 "mapbg": "主体与地图网格底纹融合，需分离底纹或局部修边。",
 "tech": "技术沟通示意图，非运行美术资产。",
 "index": "索引/校验文件，非美术精灵。",
}
ACTION = {
 "multi": "按网格/连通域切件→保留脚底接触影→修边去底染→统一PPU与bottom-center锚点→出子件sha/命名/碰撞建议manifest。",
 "single": "蒙版/色键抠底→修白边→保留或分离接触影→给锚点与碰撞档位→命名入库候选。",
 "board": "登记为参考/材质源；可切单体以对应透明板为准，地表走重投影/重画工艺，不整板切。",
 "label": "按标注布局定位子件并剔除文字带，或选用无标注版本/裁切后再切；文字修复需host确认。",
 "topdown": "按iso两轴修整或几何重投影；decal用贴花材质，不挖walkmask。",
 "decal": "作地面贴花/混合材质，按地表方向与明度统一，不设碰撞体。",
 "slab": "仅参考构成与材质；目标地表按48×24 flat tile工艺另制。",
 "nonseq": "归档为身份/设定/图鉴源；玩家与7搭子真8向按T-097当前backlog推进（Holopix流程），其余生物动作随对应backlog排期。",
 "tech": "归档到交接/规范，供DS落锚点/碰撞/占地/采集圈参数与验收。",
 "index": "随包归档并用于复算/检索。",
}

def fkey(name):
    n = name
    if n.startswith("Gemini_Generated_Image_"):
        h = n.split("_")[3][:4]
        tag = ""
        for t in ("(1)","(2)","(3)"):
            if t in n: tag = t; break
        return h + tag + os.path.splitext(n)[1].lower()
    if n.startswith("豆包"):
        import re
        m = re.search(r"\((\d+)\)", n)
        return "db%d" % int(m.group(1)) if m else "db?"
    if n == "_overview_contact.jpg": return "overview"
    if n == "assets_manifest.json": return "json"
    if len(os.path.splitext(n)[0]) == 32: return "char_" + n[:8]
    return "other:" + n

def classify(r):
    k = fkey(r["relpath"])
    if k in E:
        content, cat, fl, name = E[k][:4]
        special = E[k][4] if len(E[k]) > 4 else ""
        flags = fl.split(",")
    elif k.startswith("char_"):
        content = "角色身份设定表（三视图/色板/背包道具之一；具体角色需对照图内标注与角色名册回填）"
        cat, flags, name, special = "T6", "single,nonseq", "char_ref_" + k[5:], "本表为玩家/7搭子身份与配色源、不重新设计（T-097最新口径，替代旧清库“P2重设/非最终造型”表述）；按正面立绘→8向单帧→6–8帧约12fps跑步推进；hash到角色名/PLAYER映射待host或GLM名册确认。"
    elif k == "overview":
        content, cat, flags, name, special = "全包联系表总览（旧13图）", "T10", "index", "overview_contact", ""
    elif k == "json":
        content, cat, flags, name, special = "源包字节/SHA/尺寸清单（14项旧manifest）", "T10", "index", "assets_manifest", ""
    else:
        content, cat, flags, name, special = "待人工补描述", "T10", "index", "unmapped", "未匹配规则，需补。"

    if isinstance(flags, str):
        flags = flags.split(",")
    # 依据客观 mode 补底类型
    if r["ext"] in (".png",) and "alpha_min=0" in (r["corner"] or "") and "alpha" not in flags and "board" not in flags:
        flags.append("alpha")
    if r["mode"] == "RGB" and r["ext"] in (".png",".jpg",".jpeg") and not any(x in flags for x in ("board","gray","tech","index")):
        if "single" in flags: flags.append("gray")
    # 组装限制/动作（去重保序）
    lim_keys, act_keys = [], []
    for f in flags:
        if f in LIMIT and f not in lim_keys: lim_keys.append(f)
        if f in ACTION and f not in act_keys: act_keys.append(f)
    # 主形态兜底
    if not any(x in flags for x in ("board","tech","index")):
        if "multi" in flags and "multi" not in lim_keys: lim_keys.insert(0,"multi")
        if "single" in flags and "single" not in lim_keys: lim_keys.insert(0,"single")
    limit = " ".join(LIMIT[x] for x in lim_keys)
    action = " ".join(ACTION[x] for x in act_keys)
    if special:
        action = special + " " + action
    label_map = {
        "multi":"多组件板","single":"原画源/单体","board":"展示板","label":"带标注",
        "alpha":"透明底(需修边)","gray":"不透明底(需抠图修边)","topdown":"俯视/正交源",
        "decal":"地表贴片源","slab":"厚地台/hex展示","nonseq":"仅静态设定/参考",
        "tech":"技术辅助参考","index":"索引/校验",
        "cutaway":"剖视展示(需评估)","mapbg":"融合地图底纹(需分离修边)",
    }
    src_tags = []
    for f in flags:
        if f in label_map and label_map[f] not in src_tags:
            src_tags.append(label_map[f])
    if any(f in flags for f in ("multi","single","alpha","gray")) and not any(f in flags for f in ("tech","index")):
        if "切件/抠图/修边" not in src_tags:
            src_tags.append("切件/抠图/修边")
    src_type = "|".join(src_tags)
    return content, CAT[cat], src_type, limit, action, name, k, special

rows=[]
CAT_ACTION = {
 "T1": "地表走decal/材质重投影或2:1 iso重制，不整板平铺；桥/平台等立体件单独切。",
 "T2": "切件抠底修边、保留接触影，给脚底锚点/占地与碰撞建议；多状态件按状态编号命名。",
 "T3": "切件并保留泥地footprint，给采集碰撞/范围与再生状态建议；状态待GLM清单。",
 "T4": "切件并给阻挡/破坏态与碰撞矩形建议，区分可通行低矮装饰。",
 "T5": "切件、锚点与交互点建议；功能件对应建造/合成/储物/烹饪等入口待GLM/DS。",
 "T6": "玩家/7搭子按T-097当前backlog做真8向跑步（先玩家+1搭子样，身份对齐本表、不重设计）；怪物/生物为静态设定、动作随T-079等backlog；静态件不替代序列。",
 "T7": "切为图标或场景小物，按GLM物品表与统一PPU命名。",
 "T8": "本包无HUD源；沿用现有UI，待GLM建造/地图入口定稿后做废土皮肤。",
 "T9": "切为贴片/地面decal；动态火烟孢子优先引擎粒子，厚展示地台不进TileMap。",
 "T10": "仅作口径/索引/校验参考，不切作运行精灵。",
}

for r in RAW:
    content, cat, srctype, limit, action, name, key, special = classify(r)
    rows.append({
      "idx": r["idx"], "file": r["relpath"], "group": r["group"],
      "width": r["width"], "height": r["height"], "mode": r["mode"],
      "bytes": r["bytes"], "mb": r["mb"], "sha256": r["sha256"], "sha12": r["sha12"],
      "content": content, "host10": cat, "source_type": srctype,
      "engine_limit": limit, "processing": action, "special_note": special,
      "md_action": ((special + " ") if special else "") + CAT_ACTION.get("T" + cat.split()[0], ""),
      "suggest_name": name,
      "old_batch1_verdict": r["csv_verdict"], "old_batch1_reason": r["csv_reason"],
      "inventory_status": "listed_only_未切未抠未入库",
    })

fields = ["idx","file","group","width","height","mode","bytes","mb","sha12","sha256",
          "content","host10","source_type","engine_limit","processing","special_note",
          "md_action","suggest_name",
          "old_batch1_verdict","inventory_status","old_batch1_reason"]
csv_path = os.path.join(PROC, "整理清单_20261230.csv")
with open(csv_path,"w",encoding="utf-8-sig",newline="") as f:
    w=csv.DictWriter(f,fieldnames=fields); w.writeheader(); w.writerows(rows)

catc=collections.Counter(x["host10"] for x in rows)
typec=collections.Counter()
for x in rows:
    for t in x["source_type"].split("|"):
        if t: typec[t]+=1
unmapped=[x["file"] for x in rows if x["suggest_name"]=="unmapped"]

# ---------- Markdown ----------
def short(n):
    return n.replace("Gemini_Generated_Image_","G_").replace(".jpeg",".jpg")

groups = [
 ("doubao_board","豆包板 19 张（RGB，多为灰/白底展示板，11–19 为精细单体）"),
 ("char_or_desktop_hash","角色身份表 8 张（1152×864 RGB）"),
 ("gemini_new","Gemini 新批 21 张（2637/5b3c/5eec/6afe/746d/d431/d93f）"),
 ("gemini_old","Gemini 旧批 13 张（97b9/cd3a/d658/f07c）"),
 ("index","总览与 manifest 2 项"),
]
def gkey(g):
    if g=="doubao_board": return "doubao_board"
    if g=="char_or_desktop_hash": return "char_or_desktop_hash"
    if g.startswith("gemini_new"): return "gemini_new"
    if g.startswith("gemini_old"): return "gemini_old"
    return "index"

L=[]
L.append("# Gemini/豆包恢复包 63 件全量整理清单（2026-12-30）\n")
L.append("- 唯一源：`D:\\GameDev\\project\\ashland\\档案室\\06_美术素材\\Gemini美术资产_20261229`")
L.append("- 件数：**63/63**（图像 62 + `assets_manifest.json`），共 **146.5 MB**；SHA256/尺寸逐件见同名 CSV 与 `inventory_20261230/inventory63_raw.json`。")
L.append("- 旧清库关联：62 个图像文件名/SHA12 全部命中 `art/cleanup/batch1_manifest.csv`（旧判据保留在 CSV `old_batch1_*` 列，未改写）。")
L.append("- 本步**只建账**：未切图、未抠图、未修边、未改 Godot、未入库、未 AI 生图；旧 `20261230_gemini_iso_slices` 实验切件保留不删，不冒充本批结论。")
L.append("- 口径：host《美术资产样本清单》**10 类**；只写“怎么切/抠/修/参考”，不写“不可用/否定”。")
L.append("- **口径修订 2026-12-30（T-097 + 今晚收工令）**：角色八向不是“P2 挂起”，而是当前 backlog；8 张角色表为玩家/7搭子身份源、不重新设计。本清单角色行与缺口第 4 条已同步；CSV `old_batch1_reason` 中旧“P2 重设”为历史证据列，不改写，结论以 T-097 为准。\n")
L.append("## 分类统计（按主类）\n")
L.append("| 类 | 件数 |\n|---|---:|")
for c in CAT.values():
    L.append(f"| {c} | {catc.get(c,0)} |")
L.append("\n源类型标签计数（可多标签）：" + "；".join(f"{k}={v}" for k,v in typec.most_common()) + "。\n")
if unmapped:
    L.append("> ⚠️ 未匹配语义规则：" + "；".join(unmapped) + "\n")

for gk,title in groups:
    sub=[x for x in rows if gkey(x["group"])==gk]
    if not sub: continue
    L.append(f"\n## {title}（{len(sub)}）\n")
    L.append("| # | 文件 | 规格 | 内容 | 10类 | 源类型 | 进引擎限制 → 处理方式 | 建议组名/前缀 |")
    L.append("|---:|---|---|---|---|---|---|---|")
    for x in sub:
        spec=f'{x["width"]}×{x["height"]} {x["mode"]} {x["mb"]}MB'
        act=x["md_action"].replace("|","/").replace("\n"," ").strip()
        if len(act)>220: act=act[:220]+"…"
        L.append(f'| {x["idx"]} | `{short(x["file"])}` | {spec} | {x["content"]} | {x["host10"]} | {x["source_type"]} | {act} | `{x["suggest_name"]}` |')

L.append("\n## 缺口与工作量（美术侧粗估，待 GLM 清单 / DS PPU 表 / host 拍板收敛）\n")
L.append("1. **切件抠底修边（本包主体）**：Gemini 34 张中约 13 张多组件板、豆包 19 张中约 12 张多组件板+7 张单体，预估子件 240–360 个；含抠底/分割/去标注/修白染/接触影/统一 PPU 与锚点/manifest，工具化后约 **4–7 美术工作日**（不含 DS 接引擎、碰撞与回归）。连体阴影板（d658 菌岩/双桥）、带地图底纹的豆包17、带文字标注的 5eec.jpeg/d93f 两板需人工局部处理。")
L.append("2. **地表仍是最大缺口（T1）**：本包地表多为俯视正交 decal、hex/厚 slab、材质宫格，**没有**可直接平铺的 2:1 iso 48×24 均质 8-kinds tile；wl/oa/mu 三生态地表、过渡带、水岸/lip 需重投影或重画（沿用 20261229 清库估算：wl 样 0.5–1 日，三生态铺开 3–5 日）。")
L.append("3. **资源/建筑状态件**：5eec.jpeg 已给矿/机电四态与掉落但带中文标注，需去字切件；多数资源仍缺未采/采集中/枯竭/再生与掉落态，建筑缺建造中/损坏/废弃态，数量待 GLM 正式清单（清库 P1 估：资源 4–6 日、建筑 5–8 日、营地道具 3–5 日、障碍 2–4 日）。")
L.append("4. **角色八向（T-097 当前 backlog，替代旧“P2 挂起”口径）**：8 张 hash 表=玩家+7搭子身份/配色源，不重新设计；按 `AI辅助八向_20261227` 流程（正面四肢分开、不持长武器/不披大斗篷的立绘→Holopix 8向单帧→6–8帧约12fps，N/NE/E/SE/S/SW/W/NW）先出玩家+1搭子可看样。hash→角色名/PLAYER 映射待 host/GLM 确认；怪物板仍为静态设定，动作随 T-079。")
L.append("5. **工程位（DS/大肥鱼）**：统一 PPU、脚底锚点、碰撞/walkmask/隐形墙矩形、connector 桥面禁建区、`s2_tiles.json`/TileMapLayer 与 IsoYSort、投影路线（T-082 A/B 与 T-091 48 方格）拍板；美术只出建议值与切件 manifest，不直接改运行配置。")
L.append("6. **命名与玩家可见名**：板级前缀为美术建议内部 id；玩家可见中文名以 GLM《S0/S2 资源名词表》为准，切件后子件语义名在子 manifest 定稿并交大肥鱼编号/sha 复核。")
L.append("\n## 复算与边界\n")
L.append("- 复跑：`python build_inventory_63.py && python enrich_inventory_63.py`；SHA 以源包实时计算，旧清库 reason 仅作证据列。")
L.append("- 未移动/删除/重命名源文件；未回写 host 打开的 `batch1_manifest.csv` 与 `batch_a_camp.csv`；未执行 git/Godot。")
L.append("- 下一步等 host/大肥鱼确认本清单分组与优先级后，再按 host 流水线进入“网格切图+透明抠图→修边统一光影→Godot 导入规格→归档→摆放实机→入库”，每步交路径+sha+状态。")

md_path=os.path.join(PROC,"整理清单_20261230.md")
open(md_path,"w",encoding="utf-8").write("\n".join(L))

final={"generated":datetime.datetime.now().isoformat(timespec="seconds"),
       "source":RAW_DOC["manifest"]["source"],
       "count":len(rows),"category_counts":dict(catc),"tag_counts":dict(typec),
       "unmapped":unmapped,"rows":rows}
json.dump(final,open(os.path.join(HERE,"inventory63_final.json"),"w",encoding="utf-8"),ensure_ascii=False,indent=2)
print(f"rows={len(rows)} csv={csv_path}")
print(f"md={md_path}")
print("cats=",dict(catc))
print("unmapped=",unmapped)
