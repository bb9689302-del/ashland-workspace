#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""S2.1 UI gate manifest：收集新/改文件 sha256 + 证据文件，缺失列表。
用法：python s2_ui_manifest.py <project_root> <gate_dir>
"""
import hashlib
import json
import os
import sys

PROJ_GLOB = [
    "project/godot/project.godot",
    "project/config/hardcode_whitelist.json",
    "project/config/s2_ui_theme.json",
    "project/config/s2_ui_text.json",
    "project/config/s2_ui_screens.json",
    "project/config/s2_ui_tuning.json",
    "project/config/s2_app.json",
    "project/godot/s2_app.gd",
    "project/godot/scenes/s2_app.tscn",
    "project/godot/tests/s2_ui_framework_test.gd",
    "project/godot/qa/tools/s2_ui_capture.gd",
    "project/qa/tools/s2_ui_whitelist.py",
    "project/qa/tools/s2_ui_manifest.py",
    "project/qa/tools/s2_ui_shortcut.ps1",
    "project/launcher/启动烬土.cmd",
    "project/launcher/ashland.ico",
    "project/launcher/ashland_icon_256.png",
]


def sha256(path: str) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def walk_gd(root: str, sub: str, out: list) -> None:
    base = os.path.join(root, sub)
    for dirpath, _, names in os.walk(base):
        for n in sorted(names):
            if n.endswith(".gd"):
                rel = os.path.relpath(os.path.join(dirpath, n), root).replace("\\", "/")
                out.append(rel)


def main() -> int:
    root = sys.argv[1] if len(sys.argv) > 1 else "D:/Ashland_Full_20261230"
    gate = sys.argv[2] if len(sys.argv) > 2 else ""
    expected = list(PROJ_GLOB)
    walk_gd(root, "project/godot/ui_s2", expected)
    expected += ["project/godot/systems/s2/s2_api_config.gd",
                 "project/godot/systems/s2/s2_companion_state.gd",
                 "project/godot/systems/s2/s2_world_stage.gd"]

    files = {}
    missing = []
    for rel in expected:
        p = os.path.join(root, rel)
        if os.path.exists(p):
            files[rel] = sha256(p)
        else:
            missing.append(rel)

    evidence = {}
    if gate and os.path.isdir(gate):
        for n in sorted(os.listdir(gate)):
            p = os.path.join(gate, n)
            if os.path.isfile(p) and n != "manifest.json":
                evidence[n] = sha256(p)

    out = {"project_root": root, "files": files, "missing": missing, "evidence": evidence}
    if gate:
        os.makedirs(gate, exist_ok=True)
        with open(os.path.join(gate, "manifest.json"), "w", encoding="utf-8") as f:
            json.dump(out, f, ensure_ascii=False, indent=1)
    print(f"manifest files={len(files)} missing={len(missing)} evidence={len(evidence)}")
    return 0 if not missing else 2


if __name__ == "__main__":
    sys.exit(main())
