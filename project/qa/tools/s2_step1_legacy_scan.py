#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""S2.1 步1 · #8 旧件清退扫描（只读）。
扫描 s0_/s1_/map2_ 旧配置表与旧烘焙大图/掩码/过渡 PNG；按被引用情况标处置：
  暂留待替换 = 被运行时代码或配置引用（不裸删）；待后续步清 = 零引用旧件。
输出：project/qa/gates/S2.1_step1_20270102/legacy_cleanup.json
"""
import os, re, json, sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
GODOT = os.path.join(ROOT, "project", "godot")
CONFIG = os.path.join(ROOT, "project", "config")
OUT = os.path.join(ROOT, "project", "qa", "gates", "S2.1_step1_20270102", "legacy_cleanup.json")

texts = {}
for base, _, names in os.walk(GODOT):
    for n in names:
        if n.endswith(".gd"):
            p = os.path.join(base, n)
            texts[os.path.relpath(p, GODOT).replace("\\", "/")] = open(p, encoding="utf-8", errors="replace").read()
for n in os.listdir(CONFIG):
    if n.endswith(".json"):
        texts["config/" + n] = open(os.path.join(CONFIG, n), encoding="utf-8", errors="replace").read()


def refs(stem):
    return [rel for rel, txt in texts.items() if stem in txt]


cands = []
for n in sorted(os.listdir(CONFIG)):
    if re.match(r"(s0_|s1_|map2_)", n):
        cands.append({"kind": "config_table", "path": "project/config/" + n})

pat = re.compile(r"(walkmask|baked|biome_mask|map1_|marsh_|myco_|scorch_|wp9a_camp|"
                 r"ground_camp_trampled|mu_ground|mu_trans|oa_ground|oa_trans|wl_ground|wl_trans|"
                 r"iso_(mu|oa|wl)_ground)", re.I)
for base, _, names in os.walk(os.path.join(GODOT, "assets")):
    for n in names:
        if n.endswith((".png", ".import")) and pat.search(n):
            rel = os.path.relpath(os.path.join(base, n), GODOT).replace("\\", "/")
            cands.append({"kind": "legacy_art", "path": "project/godot/" + rel})

for c in cands:
    stem = os.path.splitext(os.path.basename(c["path"]))[0]
    c["references"] = refs(stem)
    c["disposition"] = "暂留待替换" if c["references"] else "待后续步清"

out = {
    "schema_version": 1,
    "stage": "S2.1 step1",
    "note": "#8 旧件清退登记：只读扫描；被运行时代码/配置引用的标暂留待替换，不裸删；零引用旧烘焙/掩码/过渡件列待后续步清。新 s2 地基零引用下列旧件。本步未做物理隔离移动。",
    "items": cands,
}
os.makedirs(os.path.dirname(OUT), exist_ok=True)
json.dump(out, open(OUT, "w", encoding="utf-8"), ensure_ascii=False, indent=1)
from collections import Counter
print(json.dumps({"total": len(cands), "by_disposition": dict(Counter(c["disposition"] for c in cands))}, ensure_ascii=False))
