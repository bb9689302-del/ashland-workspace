# -*- coding: utf-8 -*-
import json, os, hashlib
ROOT = r"D:\Ashland_Full_20261230"
m = json.load(open(os.path.join(ROOT, r"art\processed\20270102_s2_1_step1_assets\manifest.json"), encoding="utf-8"))
bad = []
for grp in ("props", "decals"):
    for it in m[grp]:
        rel = it["path"].replace("res://", "")
        p = os.path.join(ROOT, "project", "godot", rel)
        if not os.path.exists(p):
            bad.append(("MISS", it["asset_id"]))
        elif hashlib.sha256(open(p, "rb").read()).hexdigest() != it["sha256"]:
            bad.append(("SHA", it["asset_id"]))
print("total", len(m["props"]) + len(m["decals"]), "bad", bad)
print("ground missing:", sum(1 for v in m["ground"].values() if v["status"] == "missing"))
