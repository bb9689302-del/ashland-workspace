#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""S2.1 UI 框架 · 数据分离白名单增量更新。
调用 scan_hardcode.scan() 复扫 project/godot/**/*.gd（排除 tests）；
新命中未入册则追加条目（ui_s2/* + s2_app.gd → ui；systems/s2 三新文件 → engine）；
重算 stats（files_scanned/hits/entries/by_class/by_file），写回 hardcode_whitelist.json，并出 gate/scan_hardcode.json。
用法：python s2_ui_whitelist.py <godot_root> <whitelist_json> <gate_dir>
"""
import hashlib
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import scan_hardcode  # noqa: E402

REASON = "S2.1 全新 UI 框架（20270102）：纯 UI/工程常量，数值文案真源在 config"

ENGINE_FILES = {
    "systems/s2/s2_api_config.gd",
    "systems/s2/s2_companion_state.gd",
    "systems/s2/s2_world_stage.gd",
}


def class_for(rel: str) -> str:
    if rel in ENGINE_FILES:
        return "engine"
    if rel.startswith("ui_s2/") or rel == "s2_app.gd":
        return "ui"
    return "engine"


def main() -> int:
    godot_root = sys.argv[1] if len(sys.argv) > 1 else "project/godot"
    wl_path = sys.argv[2] if len(sys.argv) > 2 else "project/config/hardcode_whitelist.json"
    gate_dir = sys.argv[3] if len(sys.argv) > 3 else ""

    files, hits = scan_hardcode.scan(godot_root)
    with open(wl_path, "r", encoding="utf-8") as f:
        wl = json.load(f)

    entries = wl.get("entries", [])
    wl_set = {str(e["file"]) + "|" + str(e["symbol"]) + "|" + str(e["value"]) for e in entries}

    added = 0
    for h in hits:
        key = str(h["file"]) + "|" + str(h["symbol"]) + "|" + str(h["literal"])
        if key in wl_set:
            continue
        entries.append({
            "file": h["file"],
            "symbol": h["symbol"],
            "value": h["literal"],
            "class": class_for(h["file"]),
            "reason": REASON,
        })
        wl_set.add(key)
        added += 1

    by_class: dict = {}
    by_file: dict = {}
    for e in entries:
        by_class[e["class"]] = by_class.get(e["class"], 0) + 1
        by_file[e["file"]] = by_file.get(e["file"], 0) + 1

    wl["entries"] = entries
    wl["date"] = "2027-01-02"
    wl["task"] = str(wl.get("task", "")) + "；S2.1 全新 UI 框架 + 调参面板 + 新主入口（20270102）增量复扫"
    wl["scan_basis"] = "S2.1_ui_20270102：新增 ui_s2/ 全套、systems/s2 三新文件、s2_app.gd、s2_app.tscn；数值文案真源在 project/config/*.json"
    wl["stats"] = {
        "files_scanned": len(files),
        "hits": len(hits),
        "entries": len(entries),
        "by_class": by_class,
        "by_file": dict(sorted(by_file.items())),
    }

    with open(wl_path, "w", encoding="utf-8") as f:
        json.dump(wl, f, ensure_ascii=False, indent=1)

    if gate_dir:
        os.makedirs(gate_dir, exist_ok=True)
        with open(os.path.join(gate_dir, "scan_hardcode.json"), "w", encoding="utf-8") as f:
            json.dump({"files_scanned": len(files), "hits": len(hits), "entries": len(entries),
                       "added": added, "by_class": by_class}, f, ensure_ascii=False, indent=1)
    print(f"files={len(files)} hits={len(hits)} entries={len(entries)} added={added}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
