# -*- coding: utf-8 -*-
"""
T-097 角色八向输入核查（只读旧仓源文件 + sha256，不复制/不移动/不生成）。
输出 八向输入核查_20261230.csv / .json。
授权与映射结论来自旧仓 README_来源与使用限制.md（2026-12-19）与 T-097/2026-12-30 今晚令；
冲突项不自行拍板，标 blocker 交 host/大肥鱼/GLM。
"""
import os, json, hashlib, csv, datetime

OLD = r"D:\GameDev\project\ashland\art\raw\concept"
OUT = os.path.dirname(os.path.abspath(__file__))

def sha(p):
    h = hashlib.sha256()
    with open(p, "rb") as f:
        for b in iter(lambda: f.read(1 << 20), b""):
            h.update(b)
    return h.hexdigest()

# hash12 -> (slot, 原表标题/职能, 第三方品牌溯源, 授权门, 游戏内id映射, 现成正面裁切, Holopix输入适配)
META = {
 "8e37ca989309": ("player", "PLAYER CHARACTER SHEET: THE MECHANIC-ARCHITECT // PHYSICAL PIONEER（机械师-建筑师/物理先锋）",
   "无第三方AI产品品牌标题（host提供的玩家原创设定，AI生成图进包授权以host确认为准）",
   "host提供玩家身份源；按T-097不重新设计",
   "T-097=PLAYER（玩家）",
   r"art\raw\concept\player\player_front.png（已裁正面，但仍带浅网格纸底、边缘有仪器/铅笔，需净底裁正）；另有 player_avatar.png/512",
   "基本满足：全身正面、四肢分开、无长武器、无大斗篷；净底后可直接作Holopix输入"),
 "1fc25e6b909d": ("companion_ref_01", "CHATGPT // EXPEDITION ARCHIVIST（远征档案员）", "含 CHATGPT 名称/近似品牌标识与品牌色",
   "旧README：未获授权前仅内部风格/职业参考，不得进 art/final、导出/安装/商店包，不得把品牌名用作id/显示名；转正需授权或去品牌原创化",
   "无：旧README载明不对应现行6 persona(sunyou/laobing/bailan/junshi/fengyu/generic)，需GLM/host映射到7搭子/persona/新槽位",
   "无单体正面裁切，仅1152×864横版三视图+标注整表", "需先裁/制单体正面；且授权与id映射未决"),
 "20d5de18c588": ("companion_ref_02", "KIMI // RESOURCEFUL SCOUT（侦察兵）", "含 KIMI 名称/近似品牌标识与品牌色",
   "同授权门：仅内部参考，进包需授权或去品牌原创化", "无对应游戏id，需GLM/host映射",
   "无单体正面裁切，横版整表", "需单体正面+授权/映射"),
 "34610a845e45": ("companion_ref_03", "GROK // MECHANIC & SCAVENGER（机械/拾荒）", "含 GROK 名称/近似品牌标识与品牌色",
   "同授权门", "无对应游戏id，需GLM/host映射", "无单体正面裁切，横版整表", "需单体正面+授权/映射"),
 "4ee0cc13a0c8": ("companion_ref_04", "QWEN // CRAFTING & LOGISTICS（制造/后勤）", "含 QWEN 名称/近似品牌标识与品牌色",
   "同授权门", "无对应游戏id，需GLM/host映射", "无单体正面裁切，横版整表", "需单体正面+授权/映射"),
 "7c6365acbfe3": ("companion_ref_05", "DEEPSEEK // DEEP EXPLORER（深度探索）", "含 DEEPSEEK 名称/近似品牌标识与品牌色",
   "同授权门", "无对应游戏id，需GLM/host映射", "无单体正面裁切，横版整表", "需单体正面+授权/映射"),
 "e2317aa60434": ("companion_ref_06", "CLAUDE // FORAGER & BOTANIST（采集/植物）", "含 CLAUDE 名称/近似品牌标识与品牌色",
   "同授权门", "无对应游戏id，需GLM/host映射", "无单体正面裁切，横版整表", "需单体正面+授权/映射"),
 "ee941a268d05": ("companion_ref_07", "GEMINI // SURVIVALIST ARCHETYPE（生存者原型）", "含 GEMINI 名称/近似品牌标识与品牌色",
   "同授权门", "无对应游戏id，需GLM/host映射", "无单体正面裁切，横版整表", "需单体正面+授权/映射"),
}

def find_src(h12):
    for sub in (r"player\_src", r"gemini_ai_avatars\_src"):
        d = os.path.join(OLD, sub)
        if os.path.isdir(d):
            for n in os.listdir(d):
                if n.startswith(h12):
                    return os.path.join(d, n)
    return ""

rows = []
for h12,(slot,title,brand,lic,mapping,cutout,ready) in META.items():
    p = find_src(h12)
    exists = bool(p) and os.path.exists(p)
    b = os.path.getsize(p) if exists else 0
    s = sha(p) if exists else ""
    if slot == "player":
        blocker = "BLOCKED_GENERATION_CHANNEL"
        next_action = ("通道确认后：本地净底/裁正 player_front（或从整表重裁正面格）→按Holopix流程出8向单帧→6–8帧约12fps跑→切帧/脚底水平线/统一PPU与锚点→sha manifest→DS接入。"
                       "不使用48px方块/简笔/假斜向/静态front冒充。")
    else:
        blocker = "BLOCKED_LICENSE_AND_ID_MAPPING_AND_CHANNEL"
        next_action = ("T-097下先作身份/配色/职业参考；请host拍板进包口径（取得授权 / 去全部品牌标识并原创化 / 仅内部参考不进S2包），"
                       "并由GLM/host给出到游戏内搭子槽位的id映射；映射与正面单体输入就绪后走与玩家同一8向管线。美术不自行编id、不直接覆盖现有人设。")
    rows.append({
        "slot": slot, "sha12": h12, "source_abs": p, "exists": exists,
        "bytes": b, "sha256": s, "sheet_title": title, "brand_ref_internal_only": brand,
        "license_gate": lic, "game_id_mapping": mapping,
        "front_cutout": cutout, "holopix_input": ready,
        "blocker": blocker, "next_action": next_action,
        "review_status": "PENDING_host_DAFEIYU_GLM",
    })

fields = list(rows[0].keys())
csvp = os.path.join(OUT, "八向输入核查_20261230.csv")
with open(csvp, "w", encoding="utf-8-sig", newline="") as f:
    w = csv.DictWriter(f, fieldnames=fields); w.writeheader(); w.writerows(rows)
json.dump({"generated": datetime.datetime.now().isoformat(timespec="seconds"),
           "old_concept_root": OLD, "count": len(rows), "rows": rows},
          open(os.path.join(OUT, "八向输入核查_20261230.json"), "w", encoding="utf-8"),
          ensure_ascii=False, indent=2)
print("rows", len(rows), "all_exist", all(r["exists"] for r in rows))
print(csvp)
