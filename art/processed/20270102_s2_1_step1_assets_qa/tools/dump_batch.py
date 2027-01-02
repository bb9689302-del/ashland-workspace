# -*- coding: utf-8 -*-
import json, os
p = r"D:\Ashland_Full_20261230\art\processed\20261230_gemini_iso_slices\batch_a_camp\batch_a_camp.json"
m = json.load(open(p, encoding="utf-8"))
for i in m["items"]:
    print(f"{i['asset_id']:34} {i['width']}x{i['height']} {i['named_file']}")
