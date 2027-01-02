# -*- coding: utf-8 -*-
import json, os

p = r"D:\Ashland_Full_20261230\art\processed\20261230_new_assets_intake\manifest.json"
m = json.load(open(p, encoding="utf-8"))
for i in m["items"]:
    note = str(i.get("qa_note", ""))[:42]
    print(f"{i['eco']:6} {i['category']:11} final={str(i['final']):5} {i['asset_id']:34} "
          f"{i['w']}x{i['h']} fp={i.get('footprint_m_hint')} block={i.get('blocking_hint')} "
          f"th={i.get('target_h_px_hint')} | {note}")
