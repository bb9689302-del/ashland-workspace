# -*- coding: utf-8 -*-
"""
由 inventory63_final.json 生成《命名+碰撞档位建议表 v0》（板级，63 行）。
仅美术建议：不写死 PPU/像素碰撞/运行配置；数值与投影路线待 DS/大肥鱼/host。
碰撞档位枚举：
  GROUND_DECAL   地表贴花/材质/俯视patch：无立体碰撞，不改 walkmask
  DECK_CONNECTOR 桥/栈道/坡道：可行走桥面 + connector 矩形禁建（A-078）
  SOLID_FOOTPRINT 建筑/大型结构：占地阻挡 + 自身禁建，开口由 DS 多边形
  RESOURCE_NODE  资源点：本体阻挡 + 采集交互圈，是否禁建待 GLM/DS
  LOW_OBSTACLE   墙/障碍/废墟：阻挡（多为可破坏态），碰撞矩形
  PROP_SMALL     营地道具/放置物：小碰撞或纯装饰，功能件带交互点
  UNIT_SHEET     角色/生物设定板：单位锚点/半径口径，静态板不进 walkmask
  ITEM_ICON      物品图标/掉落：无场景碰撞，拾取半径另定
  VFX_DECAL      特效贴片：无碰撞，地面类走 decal，动态优先粒子
  UI_HUD         HUD（本包无）
  TECH_REF       技术示意：仅口径参考，不进引擎
  SHEET_REF      角色/图鉴/总览/manifest：归档/设定，不直接进场景
"""
import os, json, csv

HERE = os.path.dirname(os.path.abspath(__file__))
PROC = os.path.dirname(HERE)
doc = json.load(open(os.path.join(HERE, "inventory63_final.json"), encoding="utf-8"))
rows = doc["rows"]

PPU = "待DS统一PPU；以标准角色身高为标尺，源板1024/1344/2048/2508px不一，禁止按像素直接定世界尺寸"
REVIEW = "PENDING_大肥鱼_DS"

def decide(x):
    name = x["suggest_name"] or ""
    h10 = x["host10"]
    st = x["source_type"] or ""
    note = x.get("special_note", "") or ""
    is_decal = any(k in name for k in ("decal", "material_sheet", "terrain_hex", "slab",
                                       "overview", "topdown", "scene_ref", "biome_")) or \
               ("地表贴片" in st) or ("俯视/正交" in st) or ("厚地台" in st)
    is_bridge = "bridge" in name or "ramp" in name or "connector" in name
    is_char_ref = name.startswith("char_ref") or "bestiary" in name or "concept_sheet" in name
    is_index = name in ("overview_contact", "assets_manifest")
    is_tech = h10.startswith("10") or "tech" in name

    if is_index:
        return ("INDEX_REF", "不进引擎", "不涉及", "不涉及", "无", "NA",
                "索引/校验文件，随包归档。")
    if is_tech:
        return ("TECH_REF", "不进引擎", "不写入walkmask", "不涉及", "无（仅作锚点/碰撞/采集圈口径沟通）", "NA",
                "技术示意图，仅作DS参数与验收参照，不切作精灵。")
    if is_char_ref:
        return ("SHEET_REF", "设定基线（未来bottom-center）", "静态设定不写入walkmask",
                "不涉及", "单位碰撞半径/寻路由DS；八向序列按T-097制作后交DS接入", "单位(八向T-097)",
                "玩家/7搭子身份表→T-097真8向（先玩家+1搭子样）；怪物图鉴/概念板为静态，动作随T-079。")
    if is_decal and h10.startswith("1"):
        return ("GROUND_DECAL", "center（贴地贴花中心）", "不挖/不改walkmask",
                "不禁建（贴花不影响建造格，最终以DS规则为准）", "无", "贴片(无碰撞)",
                "俯视/材质/hex/厚slab/混合地形板：作decal或材质重投影，非2:1 iso可平铺tile；板内桥/平台/地台等立体子件切出后按各自档位。")
    if is_bridge:
        return ("DECK_CONNECTOR", "bottom-center（桥面入口/接驳对齐）",
                "桥面可走；走connector合并入口，connector cell覆盖块值",
                "connector矩形设禁建红区（沿用A-078，biome id8 栈道/堤道）",
                "通行/渡口接驳；与两岸walkmask接缝由DS校验", "L（切后按包围盒实测）",
                "纯桥/栈道/坡道板为connector类精灵；混合板内的桥子件切出后再按本档；锚点与禁建矩形数值待DS。")
    if h10.startswith("2"):
        return ("SOLID_FOOTPRINT", "bottom-center（入口/脚底基线，多状态共用）",
                "占地阻挡；门/开口/坡道由DS用多边形或多格放行",
                "建筑占地自身禁建；建造预览红区由DS/GLM定", "建造/开门/储物等按GLM功能",
                "L（切后实测）", "多状态(完好/施工/损毁/菌化)必须共用同一footprint与锚点。")
    if h10.startswith("3"):
        return ("RESOURCE_NODE", "bottom-center（泥地footprint基线）",
                "大体量阻挡；小采集物可降为LOW/NONE（DS定）",
                "资源点是否禁建待GLM/DS", "采集交互圈S/M/L（切后按包围盒建议，DS定值）",
                "M-L（切后实测）", "保留泥地接触影/footprint，可与本体分层；多状态待GLM。")
    if h10.startswith("4"):
        return ("LOW_OBSTACLE", "bottom-center", "阻挡（可破坏态随状态切换碰撞）",
                "障碍占格；是否禁建红区随DS建造规则", "破坏/翻越交互待玩法", "M（切后实测）",
                "墙/网/管道/废墟多状态：碰撞矩形随完好-破损-断裂状态切换。")
    if h10.startswith("5"):
        func = any(k in (x["content"]+name) for k in ("炉","烹饪","工作台","箱","储物","火","滤水","培育","工具","网笼"))
        inter = "功能交互点（烹饪/合成/储物/照明/培育等，按GLM功能表）" if func else "装饰/小阻挡，是否可穿行待DS"
        return ("PROP_SMALL", "bottom-center", "小碰撞或NONE（装饰件）",
                "一般不单独禁建（随所属建筑/营地）", inter, "S（切后实测）",
                "功能件与纯装饰在子件manifest区分；底部地图底纹/污渍单独分层。")
    if h10.startswith("6"):
        return ("UNIT_SHEET", "bottom-center", "单位阻挡由DS寻路/物理处理，不烘焙walkmask",
                "不涉及", "单位半径/仇恨/采集由DS与玩法配置", "S-L按体型",
                "生物静态图：当前无动作序列，仅设定/图鉴；不替代动画。")
    if h10.startswith("7"):
        return ("ITEM_ICON", "图标center；掉落精灵bottom-center", "无场景碰撞",
                "不涉及", "掉落物拾取半径/吸附由DS", "XS",
                "图标与场景小物/掉落混板：切后分icons与props/drops目录。")
    if h10.startswith("9"):
        return ("VFX_DECAL", "地面类center贴地；粒子类由引擎挂点", "无碰撞",
                "不涉及", "无", "贴片",
                "静态VFX贴片：地面腐水/菌丝走decal，动态烟/孢子/火优先引擎粒子。")
    if h10.startswith("8"):
        return ("UI_HUD", "UI锚点（屏幕/容器）", "不涉及", "不涉及", "UI交互待GLM键位/入口", "NA",
                "本包无HUD皮肤源。")
    return ("PROP_SMALL", "bottom-center", "待DS判定", "待DS", "待GLM/DS", "待实测", "")

out = []
for x in rows:
    tier, anchor, wm, build, inter, bucket, extra = decide(x)
    notes = " ".join(t for t in [extra, x.get("special_note","")] if t).strip()
    out.append({
        "idx": x["idx"], "file": x["file"], "group": x["group"],
        "host10": x["host10"], "content": x["content"],
        "suggest_name(板级前缀)": x["suggest_name"],
        "collision_tier": tier, "anchor": anchor, "walkmask_rule": wm,
        "build_block": build, "interaction": inter, "footprint_bucket": bucket,
        "ppu": PPU, "source_type": x["source_type"],
        "review_status": REVIEW, "notes": notes,
    })

fields = list(out[0].keys())
dst = os.path.join(PROC, "命名碰撞档位建议_20261230.csv")
with open(dst, "w", encoding="utf-8-sig", newline="") as f:
    w = csv.DictWriter(f, fieldnames=fields); w.writeheader(); w.writerows(out)

from collections import Counter
c = Counter(o["collision_tier"] for o in out)
print("rows", len(out), "->", dst)
print(dict(c))
