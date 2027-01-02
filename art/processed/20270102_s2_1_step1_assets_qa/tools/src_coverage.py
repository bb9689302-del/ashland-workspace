# -*- coding: utf-8 -*-
import json, os
p = r"D:\Ashland_Full_20261230\art\processed\20261230_new_assets_intake\manifest.json"
m = json.load(open(p, encoding="utf-8"))
from collections import defaultdict
cov = defaultdict(list)
for i in m["items"]:
    cov[i.get("source_file", "?")].append(i["asset_id"])
for k, v in cov.items():
    print(k, len(v))
