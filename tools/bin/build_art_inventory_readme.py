# -*- coding: utf-8 -*-
"""根据 docs/art_inventory/art_inventory.json + WL 小样 manifest 生成 README.md（资产清单主文）。"""
import json, os
from collections import defaultdict

ROOT = r"D:\Ashland_Full_20261230"
INV = os.path.join(ROOT, "docs", "art_inventory")
d = json.load(open(os.path.join(INV, "art_inventory.json"), encoding="utf-8"))
items = d["items"]
KEEP_TEMP = {"oa_campfire_tripod_pot", "oa_workbench_tools", "oa_firewood_stack",
             "oa_crate_backpack_stack", "oa_rusted_signpost", "mu_glowcap_cyan_cluster"}
mp = json.load(open(os.path.join(ROOT, "art", "processed", "20270102_s2_1_wl_asset_sample", "manifest_props.json"), encoding="utf-8"))
mg = json.load(open(os.path.join(ROOT, "art", "processed", "20270102_s2_1_wl_asset_sample", "manifest_ground.json"), encoding="utf-8"))

L = []
A = L.append

A("# 烬土 S2.1 · 美术资产清单（2027-01-02）")
A("")
A("> 机读明细：`art_inventory.csv` / `art_inventory.json`（`tools/bin/build_art_inventory.py` 生成，逐文件，共 %d 条）  " % len(items))
A("> 总览图：`contacts/`（8 张，按生态/类别拼图，验收看图用；状态颜色：绿=final，橙=temp，蓝=小样 v1 待判，紫=UI/人设，灰=作废）  ")
A("> 尺度口径：1 格 = 48×24 px（菱形），高 1 格 = 24 px；玩家/搭子站高 2 格 = 48px（2027-01-02 host/Muse 判过的尺度表）  ")
A("> 状态：final=定稿可用｜temp=临时借用/桥接｜小样 v1=2027-01-02 新切待 Muse 判｜作废=待清退，不进新画面｜源板=art/raw 未入游")
A("")

# ---- 1. 总览 ----
g = defaultdict(lambda: {"n": 0, "kind": "", "note": ""})
GMETA = {
    ("game", "s2_1_props_wl"): ("小样 v1（待判）", "WL 真源切片 7 件：岩拱残墙/泵机发电机/枯树/篷布棚屋/皮卡车/石堆/瞭望架（已按尺度表缩放）"),
    ("game", "s2_1_ground_wl"): ("小样 v1（待判）", "WL 地表 48×24：4 base（亮度对齐，差≤1.5%）+ 4 accent"),
    ("game", "s2_1_props"): ("final 48 / temp 26", "S2.1 物件：OA 54 + MU 20；无 WL（WL 另列上两行）"),
    ("game", "s2_1_decals"): ("final", "OA decal 16 张；本轮藏（画面不用）"),
    ("game", "intake20261230"): ("存档", "切片源存档（与 s2_1 同 sha 副本，不直接引用）"),
    ("game", "dir8_temp"): ("temp", "角色八向桥接/站立单帧（t086 5 + dir8/bridge 5 + player 站立 1）；步6 换真八向"),
    ("game", "companion_hud"): ("HUD", "搭子情绪头像 6 张（512²），不进世界"),
    ("game", "fx_shadow"): ("temp", "阴影贴图 4 张"),
    ("game", "icons"): ("UI", "掉落/资源图标 5 张"),
    ("game", "skins"): ("UI/设定", "7 搭子人设页立绘 260×660 + 头像 170×170，不进世界"),
    ("game", "ui_s2"): ("final（UI）", "S2 现用 UI kit 26 张"),
    ("game", "jintu/ui"): ("UI", "早期 UI 批次 29 张"),
    ("game", "tiles_iso_placeholder"): ("作废/占位", "iso 占位地表 3 张（wl/oa/mu）"),
    ("game", "tiles_legacy"): ("作废", "旧 48px 正方格地表 5 张（wl/oa/mu + oa/mu 过渡）"),
    ("game", "legacy_props_s1"): ("作废", "旧 S1 道具 5 张（tree_a/b/c、grass、rock）"),
    ("game", "legacy_proto"): ("作废", "原型占位 10 张"),
    ("game", "legacy_sheets"): ("作废", "旧角色表 6 张（432×440）"),
    ("game", "legacy_terrain"): ("作废", "旧 camp 烘焙地表 2 张"),
    ("game", "legacy_map"): ("作废", "旧 MAP 贴图/掩码 21 张（map 3 + map2 9 + connectors 9）"),
    ("raw", "ref_gemini_20261229"): ("源板-已切", "三生态真源板（旧 13 + 总览 + manifest）；切出 s2_1 74 件 + WL 7 件"),
    ("raw", "new_gemini_20261230"): ("源板-已切", "新批切片真源（产出 s2_1 74 切片）"),
    ("raw", "ref_desktop_20261229_night/doubao"): ("源板-未切", "豆包批次 19 张（OA/MU 灰紫成件/汇编板）"),
    ("raw", "ref_desktop_20261229_night/gemini_new"): ("源板-未切", "Gemini 新批 21 张（含 WL 掩体/残骸/矿石采集四状态 3 张 + OA/MU 桥整件等）"),
    ("raw", "candidates_v2"): ("候选/工艺样", "wl_ground48x24（地表工艺源）、wl_camp_dusk_v2 旧 mock、旧 iso 候选、hound 旧包等"),
}
for it in items:
    k = (it["section"], it["group"])
    g[k]["n"] += 1
A("## 1. 总览（游戏内资产 %d 张 + 真源板 %d 张）" % (
    sum(1 for x in items if x["section"] == "game"), sum(1 for x in items if x["section"] == "raw")))
A("")
A("| 分组 | 张数 | 状态 | 说明 |")
A("|---|---:|---|---|")
order = [k for k in GMETA if k in g]
for k in order:
    st, nt = GMETA[k]
    A("| `%s/%s` | %d | %s | %s |" % ("assets" if k[0] == "game" else "art/raw", k[1], g[k]["n"], st, nt))
A("")

# ---- 2. WL 小样 ----
A("## 2. WL 小样 v1（本轮新交 15 件，待 Muse 判）")
A("")
A("小样审核图：`project/qa/gates/S2.1_wl_asset_sample_20270102/wl_ground_sample.png`（地表 8 张 ×3 倍 + 拼块 QA）、`wl_props_sample.png`（7 件按目标 px 摆进 48×24 菱形网格，含占地/目标高标注 + 48×48 玩家参考）；切图脚本与原生切片在 `art/processed/20270102_s2_1_wl_asset_sample/`。")
A("")
A("### 2.1 地表 48×24（`assets/jintu/s2_1/ground/`，8 张）")
A("")
A("真源工艺：`candidates_v2/20261230_s2_wl_ground48x24`（Gemini d4318d6c 满铺材质板 → 8 张 48×24 沙地候选 wl01–wl08）。本轮把 wl01–04 的细节（L/L_mean）统一到同一沙色 (178,141,98) 重建成 4 个 base kind，亮度对齐到差值 ≤1.5%；wl05–08 原色留作 accent。")
A("")
A("| id | 名称 | 组 | 均值亮度 | 细节 sd | 路径 | 状态 |")
A("|---|---|---|---:|---:|---|---|")
for k in mg["kinds"]:
    A("| %s | %s | %s | %.1f | %.2f | `assets/jintu/s2_1/ground/%s.png` | 小样 v1 |" % (
        k["id"], k.get("cn", ""), k["group"], k["lum"], k["sd"], k["id"]))
A("")
A("### 2.2 道具 7 件（`assets/jintu/s2_1/props/`）")
A("")
A("真源：`art/raw/ref_gemini_20261229/Gemini_Generated_Image_97b958403a913c5b.jpeg`（1344×756 WL 板底排 7 件：各带底板菱形与阴影；按暖度+残差去底、补洞、外扩渗色 4px、羽化后裁紧）。切片结果全部 **已按尺度表缩到目标 px**，锚点 = bottom_center（脚底=物件原点）。")
A("")
A("| id | 中文 | 路径（assets 下） | 原生 px | 目标 px | 缩放 | 高（格） | 占地 | 状态 |")
A("|---|---|---|---:|---:|---:|---:|---|---|")
for it in mp["items"]:
    A("| %s | %s | `jintu/s2_1/props/%s.png` | %d×%d | **%d×%d**（= %d×%d px @1x） | ×%.3f | %.1f | %s | 小样 v1 |" % (
        it["id"], it["cn"], it["id"], it["native_px"][0], it["native_px"][1], it["target_px"][0], it["target_px"][1],
        it["target_px"][0], it["target_px"][1], it["scale"], it["target_h_cells"], it["footprint_cells"]))
A("")
A("注：目标高 = 格数 × 24 px（3 格=72、1.5 格=36、4 格=96、2 格=48、5 格=120），与尺度表一致；落地前 config 未改（等判过）。")
A("")

# ---- 3. s2_1 其余 74 ----
A("## 3. s2_1 物件 · 其余 74 件（OA 54 / MU 20；final 48 / temp 26）")
A("")
A("来源：`intake20261230` 切片（与 `jintu/s2_1/props` 同 sha）。**当前 px 是切片原尺寸，未按新尺度表缩放**；\"尺度表目标\"一列是按 2027-01-02 尺度表换算的建议值（等比定高：96 / 48 / 24 px），\"处置\"一列是 2027-01-02 方案已判过的处置（缩放 / 藏 / 留用其中 6 件，其余 temp 全藏 68 件含 final 之外的场景占位）。")
A("")
A("### 3.1 处置汇总")
A("")
disp_cnt = defaultdict(int)
for it in items:
    if it["section"] == "game" and it["group"] == "s2_1_props":
        disp_cnt[it.get("disp", "?")] += 1
for k, v in disp_cnt.items():
    A("- %s：%d 件" % (k, v))
A("- 口径：final 48 件保留、按尺度表缩放后供各自生态场景使用（不出现在 WL 出生点一屏）；temp 26 件里 6 件留用（出生点营地借用：%s），20 件藏。" % ("、".join(sorted(KEEP_TEMP))))
A("")
A("### 3.2 逐件（74）")
A("")
A("| id | 生态 | 质量状态 | 当前 px | 尺度表目标 | 处置 | 中文/说明 |")
A("|---|---|---|---:|---|---|---|")
for it in sorted([x for x in items if x["section"] == "game" and x["group"] == "s2_1_props"], key=lambda x: (x["eco"], x["kind"], x["rel"])):
    nm = it["rel"].split("/")[-1][:-4]
    A("| %s | %s | %s | %d×%d | %s | %s | %s |" % (nm, it["eco"], it["status"], it["w"], it["h"], it["target"], it.get("disp", ""), it.get("cn", "")))
A("")

# ---- 4. 其余类别 ----
A("## 4. decal / 角色 / UI / 旧件（简表）")
A("")
A("| 组 | 路径 | 张数 | 当前尺寸 | 状态 / 验收口径 |")
A("|---|---|---:|---|---|")
A("| decal | `assets/jintu/s2_1/decals/` | 16 | 170–246 宽不等 | final；本轮藏，不用于地表（尺寸目标 平铺 0 格、宽 ≤48px） |")
A("| 角色八向/桥接 | `assets/jintu/dir8/*`、`jintu/t086/` | 11 | 48×384（8 帧 48×48）等 | temp；玩家站立单帧 = `jintu/dir8/player/player_stand_8dir_1f.png`；步6 换真八向 |")
A("| 搭子 HUD 情绪 | `assets/jintu/companion/` | 6 | 512×512 | HUD 用，不进世界 |")
A("| 阴影 | `assets/jintu/fx/` | 4 | 见 csv | temp；随宿主占地宽缩放（1×1→48、2×2→96） |")
A("| 掉落/资源图标 | `assets/jintu/icons/` | 5 | 见 csv | UI 用 |")
A("| 7 搭子人设页 | `assets/art/skins/` | 14 | front 260×660、avatar 170×170 | 设定/对话用，不进世界 |")
A("| UI kit | `assets/ui_s2/`（26）+ `assets/jintu/ui/`（29） | 55 | 见 csv | UI 用原尺寸 |")
A("| 旧件（作废待清退） | `assets/jintu/{tiles,tiles/iso,props,proto,sheets,terrain,map,map2}` | 52 | 见 csv | 作废，不进新画面（详见第 1 节与 `contacts/contact_legacy.png`） |")
A("| 切片源存档 | `assets/jintu/intake20261230/` | 41 | 同 s2_1 | 与 s2_1 同 sha 副本，不直接引用 |")
A("")

# ---- 5. 真源板 ----
A("## 5. 真源板 art/raw（%d 张）" % sum(1 for x in items if x["section"] == "raw"))
A("")
A("| 批 | 路径（art/raw 下） | 张数 | 状态 | 内容 |")
A("|---|---|---:|---|---|")
rawcnt = defaultdict(int)
for it in items:
    if it["section"] == "raw":
        rawcnt[it["group"]] += 1
for k in ("ref_gemini_20261229", "new_gemini_20261230", "ref_desktop_20261229_night/doubao", "ref_desktop_20261229_night/gemini_new", "candidates_v2"):
    A("| %s | `%s` | %d | %s | %s |" % (k, k, rawcnt.get(k, 0), GMETA[("raw", k)][0], GMETA[("raw", k)][1]))
A("")
A("### 5.1 本轮补进工作区的 40 张（`ref_desktop_20261229_night/`，原只在旧工作区）")
A("")
A("核对方法：对旧工作区 `D:\\GameDev\\project\\ashland-s2\\art\\raw\\ref_desktop_20261229_night` 的 41 个文件（40 图 + manifest.csv）与当前工作区全量图片做 sha1 比对，**仅 1 张相同，39 张只在旧工作区**；已整批复制进 `art/raw/ref_desktop_20261229_night/`（41/41 sha1 校验一致），随本次同步进仓。联系表：`contacts/src_20261229_doubao.png`、`contacts/src_20261229_gemini_new.png`。")
A("")
A("其中对 WL 有用的板（已目视确认）：")
A("")
A("| 文件（gemini_new/） | 尺寸 | 内容 | 状态 |")
A("|---|---|---|---|")
A("| `Gemini_Generated_Image_5eecb604cdc78e91.png` | 1024×1024 | **WL 掩体/据点板**：掩体四状态（完好/施工中/破损燃烧/半埋沙中）+ 墙/转角墙/窗墙/门/沙袋围栏/地基板/吊臂/卫星天线/电缆箱 零件 | 未切片 |")
A("| `Gemini_Generated_Image_5eecb604cdc78e91 (1).png` | 1024×1024 | **WL 残骸屏障板**：沙袋墙、铁丝网围栏、管道 各 3 状态（完好/破损/废墟）+ 断柱/砖堆/车轮/铁板 小件 | 未切片 |")
A("| `Gemini_Generated_Image_5eecb604cdc78e91.jpeg` | 1024×1024 | **WL 采集物四状态板**：半埋合金残骸矿 / 砂岩铁矿脉 / 半埋废弃机电核心（各 4 状态）+ 采集掉落物切图 4 类（装甲板/齿轮连杆/铜绞线/铁矿石碎块） | 未切片 |")
A("| `Gemini_Generated_Image_5eecb604cdc78e91 (2).png` | 1024×1024 | 6 件废土工具/武器（斧锤、镐、砍刀、鱼叉、钩、链锯） | 未切片（装备/UI 概念） |")
A("| `Gemini_Generated_Image_5b3c8db8e855687f.jpeg` | 1344×756 | OA×菌混合板：8 格方贴图 + 中央 3×3 示例 + 底排 7 件 | 未切片 |")
A("| `Gemini_Generated_Image_d4318d6c40265155 (1).png` | 1344×756 | 3 件 OA 桥/断桥/坡道 透明整件 | 未切片 |")
A("| `Gemini_Generated_Image_746d1e4b2e48dcec (1).png` | 1344×756 | 3 件 MU 菌化桥 透明整件 | 未切片 |")
A("| 其余 14 张（2637ebed / 6afe5e94 / 746d1e4b / d4318d6c / d93f18d3 各版本） | 1024²/1344×756 | OA/MU 零件板、地块片、菌植/生物概念 | 未切片（见联系表） |")
A("")
A("豆包 19 张（`doubao/`，2508×1672×6 + 2048²×13）：OA/MU 灰紫旧工业×菌 成件/汇编板（建筑、设备、菌植、矿石等），见 `contacts/src_20261229_doubao.png`；未切片。")
A("")

# ---- 6. 未进工作区 ----
A("## 6. 未进工作区（只在 host 电脑其它目录）")
A("")
A("| 位置 | 内容 | 是否入仓 | 说明 |")
A("|---|---|---|---|")
A("| `C:\\Users\\86182\\Desktop\\待清理区_20261231\\` | 17 个弃件子目录 + `台账.csv`（含 04_美术QA可再生帧、05_旧占位试验包_A112_p0_wl_oa_slice、06_重复副本_ref_desktop_20261229_night、07_intake否决件_残边不达标、08_intake中间分块_raw、09_gemini_cuts重复副本、11_智谱旧批次×3、17_S1旧怪物素材_腐犬 等） | **否** | 2026-12-31 清洗弃件区，按口径不补进；若 host 指名其中某件（如 07 否决件 / 17 腐犬做参考），我再补进工作区 |")
A("| `D:\\GameDev\\project\\ashland-s2\\art\\raw\\candidates_v2\\20261228_s2_p0_wl_oa_slice\\` | 49 张（38 地表 tile + 4 props + 7 QA） | **否** | A112 旧 P0 占位试验包，已判不作为美术；留旧工作区 |")
A("| `C:\\Users\\86182\\Desktop\\新增美术资产\\` | 空目录（0 文件） | 否 | host 若往这里放新图，请在交付时提示一句，我补进 `art/raw/` 并重算清单 |")
A("| `C:\\Users\\86182\\Desktop\\美术资产` | —（本机已无此路径） | — | 2026-12-29 原件路径；现有副本在 `art/raw/ref_gemini_20261229` 与 `ref_desktop_20261229_night` |")
A("| 旧工作区 `D:\\GameDev\\project\\ashland-s2\\art\\` 其余（processed/cleanup/refs/tools） | 旧过程件/脚本 | 否 | 过程件不入仓，真源已按上表补进 |")
A("")
A("非美术目录（档案室、记忆星图、个人知识库_附件、项目\\ 等）不在本清单范围。")
A("")
A("## 7. 备注")
A("")
A("- 本轮**未改 config、未动任何现有资产文件**（只新增 WL 小样 15 张、`art/raw/ref_desktop_20261229_night/` 40 张、`art/processed/20270102_s2_1_wl_asset_sample/` 小样产物、`docs/art_inventory/` 本目录）。")
A("- 74 件 s2_1 物件的 96/48/24 目标与缩放/藏处置均来自 2027-01-02 已判方案；等 WL 小样判过、进场景时一起执行。")
A("- 缺件与\"切不出来需 host 补\"的逐件清单见 `docs/art_inventory/missing_assets.md`。")
A("")

out = os.path.join(INV, "README.md")
open(out, "w", encoding="utf-8").write("\n".join(L))
print("wrote", out, len("\n".join(L)), "chars")
