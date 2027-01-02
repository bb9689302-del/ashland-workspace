#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""S2.1 步1 · gate 清单：逐文件 sha256 + 证据汇总。"""
import os, json, hashlib, datetime

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
GATE = os.path.join(ROOT, "project", "qa", "gates", "S2.1_step1_20270102")

NEW_FILES = [
    "project/config/s2_world_grid.json",
    "project/config/s2_world_objects.json",
    "project/config/s2_world_hooks.json",
    "project/godot/systems/s2/s2_world_config.gd",
    "project/godot/systems/s2/s2_world_grid.gd",
    "project/godot/systems/s2/s2_world_objects.gd",
    "project/godot/systems/s2/s2_object_pool.gd",
    "project/godot/systems/s2/s2_hooks.gd",
    "project/godot/systems/s2/s2_world_view.gd",
    "project/godot/tests/s2_step1_world_foundation_test.gd",
    "project/qa/tools/s2_step1_capture.gd",
    "project/qa/tools/s2_step1_legacy_scan.py",
    "project/qa/tools/s2_step1_build_objects_config.py",
]
CHANGED_FILES = [
    "project/config/hardcode_whitelist.json",
]
EVIDENCE = [
    "project/qa/gates/S2.1_step1_20270102/s2_step1_world_foundation_test.json",
    "project/qa/gates/S2.1_step1_20270102/s2_step1_capture.json",
    "project/qa/gates/S2.1_step1_20270102/legacy_cleanup.json",
    "project/qa/gates/S2.1_step1_20270102/scan_hardcode.json",
    "project/qa/gates/S2.1_step1_20270102/rescan_step1.json",
    "project/qa/gates/S2.1_step1_20270102/import_log.txt",
    "project/qa/gates/S2.1_step1_20270102/import_log_v2.txt",
    "project/qa/gates/S2.1_step1_20270102/s2_step1_panorama.png",
    "project/qa/gates/S2.1_step1_20270102/s2_step1_closeup.png",
    "project/qa/gates/S2.1_step1_20270102/s2_step1_panorama_v2.png",
    "project/qa/gates/S2.1_step1_20270102/s2_step1_closeup_v2.png",
]

def sha(rel):
    p = os.path.join(ROOT, rel.replace("/", os.sep))
    if not os.path.exists(p):
        return {"exists": False, "sha256": None, "bytes": None}
    h = hashlib.sha256()
    with open(p, "rb") as f:
        h.update(f.read())
    return {"exists": True, "sha256": h.hexdigest(), "bytes": os.path.getsize(p)}

manifest = {
    "schema_version": 1,
    "stage": "S2.1 step1",
    "generated_at": datetime.datetime.now().isoformat(timespec="seconds"),
    "new_files": {f: sha(f) for f in NEW_FILES},
    "changed_files": {f: sha(f) for f in CHANGED_FILES},
    "evidence": {f: sha(f) for f in EVIDENCE},
    "backup": {"project/config/hardcode_whitelist.json": "gate/_backup/hardcode_whitelist.json（改前原件快照）"},
}
os.makedirs(GATE, exist_ok=True)
json.dump(manifest, open(os.path.join(GATE, "manifest.json"), "w", encoding="utf-8"), ensure_ascii=False, indent=1)
missing = [f for f in NEW_FILES + CHANGED_FILES + EVIDENCE if not sha(f)["exists"]]
print(json.dumps({"new": len(NEW_FILES), "changed": len(CHANGED_FILES), "evidence": len(EVIDENCE), "missing": missing}, ensure_ascii=False))
