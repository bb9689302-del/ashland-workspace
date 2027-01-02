# -*- coding: utf-8 -*-
import json, os
p = r"D:\Ashland_Full_20261230\art\processed\20261230_new_assets_intake\manifest.json"
base = os.path.dirname(p)
m = json.load(open(p, encoding="utf-8"))
missing = []
for i in m["items"]:
    fp = os.path.join(base, i["path"])
    if not os.path.exists(fp):
        missing.append((i["asset_id"], i["path"]))
print("total", len(m["items"]), "missing", len(missing))
for x in missing:
    print("MISSING", x)
