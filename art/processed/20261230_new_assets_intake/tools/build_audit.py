# -*- coding: utf-8 -*-
"""生成 01_清点.json / 01_校验清点.md：11 张源图逐张核对（sha/字节/分辨率/alpha/辨识/瑕疵/处置）。"""
import os, json, hashlib

HERE = os.path.dirname(os.path.abspath(__file__))
INTAKE = os.path.dirname(HERE)
ROOT = os.path.abspath(os.path.join(INTAKE, "..", "..", ".."))
RAW = os.path.join(ROOT, "art", "raw", "new_gemini_20261230")

ANNO = {
    "Gemini_Generated_Image_c5fe7ef7e2b6131a.png": {
        "content": "测量标注板：4 个玩家朝向姿态箭头线框 + 建筑/树/船轮廓红框 + 2 个径向范围盘 + 地面格网/箭头/示意圆柱/交叉准星",
        "eco": "mixed", "flaws": "红框、虚线、箭头、地面格网、交叉准星等引导标注；无独立可切主体",
        "disposition": "仅参考（reference），不切件", "estimated": 0,
    },
    "Gemini_Generated_Image_c5fe7ef7e2b6131a (1).png": {
        "content": "16 格：12 件材料/药剂/食材图标 + 2 个怪物缩览 + 2 件场景微缩摆件",
        "eco": "mixed(mu/oa)", "flaws": "每格下方带中文标签（已按格内上 74% 高度裁除，标签不入成品）",
        "disposition": "切 16 件（14 icon + 2 prop 微缩）", "estimated": 16,
    },
    "Gemini_Generated_Image_c5fe7ef7e2b6131a (2).png": {
        "content": "9 格 VFX：烟团/喷发/旋风/迸溅/孢池/泼溅/涟漪/根网/飘孢",
        "eco": "mu", "flaws": "无文字标注；软烟边依赖 alpha 通道",
        "disposition": "切 9 件 vfx", "estimated": 9,
    },
    "Gemini_Generated_Image_c5fe7ef7e2b6131a.jpeg": {
        "content": "4 变异体设定板：群爬小囊、根囊 stalker、重铠 grazer、巨像 colossus",
        "eco": "mu", "flaws": "英文/中文标题与名称、网格纸底、变异体标注；标注无法干净去除",
        "disposition": "仅参考（reference），不切件留档", "estimated": 0,
    },
    "Gemini_Generated_Image_2702795c0d54d9cc.png": {
        "content": "16 件水岸/草土/卵石/裂缝/岔路过渡贴片（条带/角块/斑块/十字/斜路）",
        "eco": "oa", "flaws": "无文字标注；部分件含水缘/睡莲，属水面岸缘贴片",
        "disposition": "切 16 件 decal", "estimated": 16,
    },
    "Gemini_Generated_Image_2702795c0d54d9cc (1).png": {
        "content": "3 座桥/高架路：钢架桁架步道桥、残破混凝土公路桥、锈蚀坡道便桥",
        "eco": "oa", "flaws": "无标注", "disposition": "切 3 件 prop（L 档结构）", "estimated": 3,
    },
    "Gemini_Generated_Image_2702795c0d54d9cc (2).png": {
        "content": "4 大件：藤蔓泵房废墟、多肉榕树、吊机作业船、断轨岩崖",
        "eco": "oa", "flaws": "无标注", "disposition": "切 4 件 prop（L 档）", "estimated": 4,
    },
    "Gemini_Generated_Image_2702795c0d54d9cc.jpeg": {
        "content": "四宫格地表纹理：TL 苔地、TR 裂石泥、BL 睡莲水面、BR 卵石岸",
        "eco": "oa", "flaws": "无标注；BL 水面象限不作陆地 tile",
        "disposition": "纹理源：陆地/碎石/卵石象限投影 iso_oa_ground.png；水面象限弃用", "estimated": 1,
    },
    "Gemini_Generated_Image_8404976c0190890f.png": {
        "content": "13 件废墟件：墙段/裂墙/瓦砾/围栏/破围栏/管道/破管/矮墙/根座/旧轮/锈板",
        "eco": "oa", "flaws": "无标注", "disposition": "切 13 件 prop", "estimated": 13,
    },
    "Gemini_Generated_Image_8404976c0190890f (1).png": {
        "content": "4 座高脚建筑（完好棚屋/未完工框架/损毁地堡/覆菌屋）+ 9 面板配件（墙板/转角/通风/路障/防爆门/舱盖/支架/天线盘/线盒）",
        "eco": "oa", "flaws": "面板带上缘曾带高架桩腿残影，已收窄框带剔除",
        "disposition": "切 13 件 prop", "estimated": 13,
    },
    "Gemini_Generated_Image_8404976c0190890f.jpeg": {
        "content": "16 件菌/工业道具：菌囊/裂囊/阀门菌根/残桩/根穴/破管/电池架/粘液孢/管件线缆/笼架/断架/根须捆/灰岩",
        "eco": "mu/oa", "flaws": "灰白棋盘格假透明（已抠底，保留软接触影；透明区 RGB 清零）",
        "disposition": "抠底后切 16 件 prop", "estimated": 16,
    },
}


def main():
    src = json.load(open(os.path.join(RAW, "source_manifest.json"), encoding="utf-8"))
    rows = []
    for f in src["files"]:
        a = ANNO[f["file"]]
        rows.append({
            "file": f["file"], "sha256": f["sha256"], "bytes": f["bytes"],
            "size": f.get("size"), "mode": f["mode"],
            "alpha0_frac": f.get("alpha0_frac"),
            "content": a["content"], "eco": a["eco"], "flaws": a["flaws"],
            "disposition": a["disposition"], "estimated_items": a["estimated"],
        })
    out = {"batch": "new_gemini_20261230_intake", "source_dir": "art/raw/new_gemini_20261230",
           "count": len(rows), "files": rows}
    json.dump(out, open(os.path.join(INTAKE, "01_清点.json"), "w", encoding="utf-8"),
              ensure_ascii=False, indent=2)

    lines = ["# 01 校验清点（新增美术资产 20261230）", "",
             f"- 源目录：`art/raw/new_gemini_20261230`（桌面原件只读未改动）",
             f"- 源文件数：{len(rows)}；总字节：{src['total_bytes']:,}",
             "- alpha 类型：RGBA=真透明底；RGB=不透明（jpeg，含棋盘格/网格纸需抠或弃用）", ""]
    for r in rows:
        size = f"{r['size'][0]}×{r['size'][1]}" if r["size"] else "?"
        a0 = f"，alpha==0 占 {r['alpha0_frac']:.1%}" if r.get("alpha0_frac") is not None else ""
        lines += [
            f"## {r['file']}",
            f"- sha256 `{r['sha256'][:16]}…`｜{r['bytes']:,} B｜{size}｜{r['mode']}{a0}",
            f"- 辨识：{r['content']}",
            f"- 生态：{r['eco']}｜瑕疵：{r['flaws']}",
            f"- 处置：{r['disposition']}（预估 {r['estimated_items']} 件）", ""]
    open(os.path.join(INTAKE, "01_校验清点.md"), "w", encoding="utf-8").write("\n".join(lines))
    print(f"audit: {len(rows)} files -> 01_清点.json / 01_校验清点.md")


if __name__ == "__main__":
    main()
