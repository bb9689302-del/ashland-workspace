#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""P0 wl 48x24 8-kinds 地表工艺样接入校验/安装（T-091 / T-094 2026-12-30）

用法（在任意目录执行均可，路径默认相对本仓）：
  python p0_wl_intake.py --src <wl_8kinds.png> --mode check  --report <out.json>
  python p0_wl_intake.py --src <wl_8kinds.png> --mode install --report <out.json>

职责（只动地表图与 s2_tiles.json 的 eco_wl 字段，不动逻辑/walkmask/其他生态）：
  1) 校验：PNG 为 RGBA；宽高为 48×24 整数倍；cols×rows == 8（8 kinds）；每格非空。
  2) install：备份当前 iso_wl_ground.png 到 gate 目录（若不存在备份）→ 覆盖
     project/godot/assets/jintu/tiles/iso/iso_wl_ground.png → 按实测 cols/rows
     更新 project/config/s2_tiles.json 的 ecos.eco_wl（并写 art_status=real_candidate_wl
     与 intake_src/intake_sha256）。顶层 art_status 保持 temp_pipeline_only，直到
     oa/mu 也换成真件（保 iso_render_test B9 绿）。
退出码：0=PASS；2=校验失败；3=IO/参数错误。
"""
from __future__ import annotations

import argparse
import datetime as _dt
import hashlib
import json
import re
import shutil
import sys
from pathlib import Path

TOOLS_DIR = Path(__file__).resolve().parent          # project/qa/tools
PROJECT_DIR = TOOLS_DIR.parents[1]                    # project
REPO_DIR = TOOLS_DIR.parents[2]                       # ashland-s2
GODOT_DIR = PROJECT_DIR / "godot"
TARGET_PNG = GODOT_DIR / "assets/jintu/tiles/iso/iso_wl_ground.png"
S2_TILES = PROJECT_DIR / "config/s2_tiles.json"
DEFAULT_BACKUP_DIR = PROJECT_DIR / "qa/gates/T-094_20261230"


def sha256_file(p: Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def validate(src: Path, tw: int, th: int, kinds: int) -> tuple[dict, list[str]]:
    errs: list[str] = []
    rep: dict = {"src": str(src), "tile_w": tw, "tile_h": th, "kinds_expected": kinds}
    if not src.is_file():
        return rep, [f"源文件不存在: {src}"]
    rep["src_sha256"] = sha256_file(src)
    rep["src_bytes"] = src.stat().st_size
    try:
        from PIL import Image
    except Exception as e:  # pragma: no cover
        return rep, [f"缺少 Pillow/PIL: {e}"]
    try:
        im = Image.open(src)
        im.load()
    except Exception as e:
        return rep, [f"PNG 无法打开: {e}"]
    rep["mode"] = im.mode
    rep["size"] = list(im.size)
    w, h = im.size
    if im.mode != "RGBA":
        errs.append(f"必须 RGBA（当前 {im.mode}）")
    if w <= 0 or h <= 0 or w % tw != 0 or h % th != 0:
        errs.append(f"尺寸 {w}x{h} 非 {tw}x{th} 整数倍")
        return rep, errs
    cols, rows = w // tw, h // th
    rep["cols"], rep["rows"] = cols, rows
    rep["kinds_actual"] = cols * rows
    if cols * rows != kinds:
        errs.append(f"kinds={cols * rows}（{cols}列×{rows}行），要求恰好 {kinds} kinds")
    rgba = im.convert("RGBA")
    # 逐格检查：alpha 非空 + 报告可见 bbox / 覆盖率
    tile_rep = []
    empty = []
    for r in range(rows):
        for c in range(cols):
            t = rgba.crop((c * tw, r * th, (c + 1) * tw, (r + 1) * th))
            a = t.getchannel("A")
            hist = a.histogram()
            nz = tw * th - hist[0]
            bbox = a.getbbox()
            item = {"idx": r * cols + c, "row": r, "col": c, "opaque_px": nz, "bbox": list(bbox) if bbox else None}
            tile_rep.append(item)
            if nz <= 0 or bbox is None:
                empty.append(item["idx"])
    rep["tiles"] = tile_rep
    if empty:
        errs.append(f"存在全透明/空 tile: idx={empty}")
    # 统计（供美术配色核对；不参与硬判）
    try:
        from PIL import ImageStat
        rep["rgb_mean"] = [round(float(x), 2) for x in ImageStat.Stat(rgba.convert("RGB")).mean]
    except Exception:
        pass
    rep["passed"] = len(errs) == 0
    rep["errors"] = errs
    return rep, errs


def patch_s2_tiles(cols: int, rows: int, src: Path, src_sha: str) -> tuple[bool, str]:
    raw = S2_TILES.read_text(encoding="utf-8")
    m = re.search(r'("eco_wl":\s*\{)(.*?)(\n    \})', raw, flags=re.S)
    if not m:
        return False, "s2_tiles.json 未找到 eco_wl 区块"
    body = m.group(2)
    if not re.search(r'"ground_cols"\s*:\s*\d+', body) or not re.search(r'"ground_rows"\s*:\s*\d+', body):
        return False, "eco_wl 区块缺 ground_cols/ground_rows"
    new_body = re.sub(r'("ground_cols"\s*:\s*)\d+', lambda x: x.group(1) + str(cols), body)
    new_body = re.sub(r'("ground_rows"\s*:\s*)\d+', lambda x: x.group(1) + str(rows), new_body)
    # 已有 art_status/intake 字段则替换，否则追加在 ground_rows 行后
    def _set(key: str, val: str) -> None:
        nonlocal new_body
        pat = r'(?m)^(\s*)"' + re.escape(key) + r'"\s*:\s*.*?,?\s*$'
        if re.search(pat, new_body):
            new_body = re.sub(pat, lambda mm: f'{mm.group(1)}"{key}": {val},', new_body, count=1)
        else:
            new_body = re.sub(
                r'(?m)^(\s*)("ground_rows"\s*:\s*\d+)(,?)\s*$',
                lambda mm: f'{mm.group(1)}{mm.group(2)},\n{mm.group(1)}"{key}": {val},',
                new_body, count=1)
    _set("art_status", '"real_candidate_wl"')
    _set("intake_src", json.dumps(src.name, ensure_ascii=False))
    _set("intake_sha256", json.dumps(src_sha))
    new_raw = raw[: m.start(2)] + new_body + raw[m.end(2):]
    # 去尾逗号兜底（若插入到最后一个字段后紧跟 }）
    new_raw = re.sub(r',(\s*\n\s*\})', r'\1', new_raw)
    S2_TILES.write_text(new_raw, encoding="utf-8", newline="\n")
    return True, "patched eco_wl"


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--src", required=True)
    ap.add_argument("--mode", choices=["check", "install"], default="check")
    ap.add_argument("--tile-w", type=int, default=48)
    ap.add_argument("--tile-h", type=int, default=24)
    ap.add_argument("--kinds", type=int, default=8)
    ap.add_argument("--report", default="")
    ap.add_argument("--backup-dir", default=str(DEFAULT_BACKUP_DIR))
    args = ap.parse_args()

    src = Path(args.src).resolve()
    rep, errs = validate(src, args.tile_w, args.tile_h, args.kinds)
    rep["mode"] = args.mode
    rep["target_png"] = str(TARGET_PNG)
    rep["s2_tiles"] = str(S2_TILES)
    rep["checked_at"] = _dt.date.today().isoformat()
    if args.mode == "install":
        if errs:
            rep["installed"] = False
        else:
            backup_dir = Path(args.backup_dir)
            backup_dir.mkdir(parents=True, exist_ok=True)
            if TARGET_PNG.is_file():
                bk = backup_dir / "backup_iso_wl_ground_before_intake.png"
                if not bk.exists():
                    shutil.copy2(TARGET_PNG, bk)
                rep["backup"] = str(bk)
            TARGET_PNG.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(src, TARGET_PNG)
            ok, msg = patch_s2_tiles(rep["cols"], rep["rows"], src, rep["src_sha256"])
            rep["s2_tiles_patch"] = msg
            rep["installed"] = bool(ok)
            if not ok:
                errs.append(msg)
    else:
        rep["installed"] = False
    if args.report:
        rp = Path(args.report)
        rp.parent.mkdir(parents=True, exist_ok=True)
        rp.write_text(json.dumps(rep, ensure_ascii=False, indent=1), encoding="utf-8")
    print(json.dumps({k: rep.get(k) for k in ("passed", "errors", "size", "cols", "rows", "kinds_actual",
                                               "installed", "s2_tiles_patch", "src_sha256")}, ensure_ascii=False))
    return 0 if rep.get("passed") and (args.mode == "check" or rep.get("installed")) else 2


if __name__ == "__main__":
    sys.exit(main())