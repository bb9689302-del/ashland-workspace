# -*- coding: utf-8 -*-
"""
63 件恢复上传包全量盘点（只读取源、只写清单目录，不切图/不改源/不生图）。
- 唯一源：D:\\GameDev\\project\\ashland\\档案室\\06_美术素材\\Gemini美术资产_20261229
- 客观列：相对路径/字节/sha256/sha12/尺寸/模式/角点alpha/来源分组
- 复用 art/cleanup/batch1_manifest.csv 的既有 verdict/reason（按文件名+sha12 双校验）
输出：inventory63_raw.csv / inventory63_raw.json / 控制台核对摘要
语义列（10类/源类型/处理方式/命名）由 enrich_inventory_63.py 叠加，避免把人工判断混进采集层。
"""
import os, sys, json, csv, hashlib
from PIL import Image

SRC = r"D:\GameDev\project\ashland\档案室\06_美术素材\Gemini美术资产_20261229"
S2 = r"D:\GameDev\project\ashland-s2"
CLEAN_CSV = os.path.join(S2, r"art\cleanup\batch1_manifest.csv")
OUT = os.path.join(S2, r"art\processed\inventory_20261230")
os.makedirs(OUT, exist_ok=True)

GEMINI_FAMILY = {
    "97b958403a913c5b": "gemini_old_97b9_biome_overview",
    "cd3a615c2c4c1cbc": "gemini_old_cd3a_mu_scatter_bridge",
    "d6587deb400829c4": "gemini_old_d658_mu_flora_rock",
    "f07c87d624d37080": "gemini_old_f07c_camp_buildings_props",
    "2637ebed98f3e3d2": "gemini_new_2637_biome_weapon_status",
    "5b3c8db8e855687f": "gemini_new_5b3c",
    "5eecb604cdc78e91": "gemini_new_5eec_wl_buildings",
    "6afe5e94fd824248": "gemini_new_6afe",
    "746d1e4b2e48dcec": "gemini_new_746d",
    "d4318d6c40265155": "gemini_new_d431_ground_decal",
    "d93f18d38f3bcd3f": "gemini_new_d93f_resources_creatures",
}


def sha256(p):
    h = hashlib.sha256()
    with open(p, "rb") as f:
        for b in iter(lambda: f.read(1 << 20), b""):
            h.update(b)
    return h.hexdigest()


def image_meta(p, ext):
    if ext not in (".png", ".jpg", ".jpeg", ".webp"):
        return ("", "", "", "")
    try:
        im = Image.open(p)
        w, h = im.size
        mode = im.mode
        corner = ""
        if mode in ("RGBA", "LA") or "transparency" in im.info:
            r = im.convert("RGBA")
            a = [r.getpixel((2, 2))[3], r.getpixel((w - 3, 2))[3],
                 r.getpixel((2, h - 3))[3], r.getpixel((w - 3, h - 3))[3]]
            corner = "alpha_min=%d" % min(a)
        else:
            corner = "opaque"
        return (w, h, mode, corner)
    except Exception as e:
        return ("ERR", "", "", str(e)[:60])


def group_of(name):
    if name == "_overview_contact.jpg":
        return "overview_contact"
    if name == "assets_manifest.json":
        return "manifest"
    if name.startswith("豆包"):
        return "doubao_board"
    if name.lower().startswith("gemini_generated_image_"):
        for k, v in GEMINI_FAMILY.items():
            if k in name:
                return v
        return "gemini_other"
    if len(os.path.splitext(name)[0]) == 32:
        return "char_or_desktop_hash"
    return "other"


def load_clean():
    by_name, by_sha = {}, {}
    if not os.path.exists(CLEAN_CSV):
        return by_name, by_sha
    with open(CLEAN_CSV, encoding="utf-8-sig", newline="") as f:
        for row in csv.DictReader(f):
            rn = row.get("relpath", "")
            base = os.path.basename(rn)
            by_name.setdefault(base, []).append(row)
            if row.get("sha12"):
                by_sha.setdefault(row["sha12"], []).append(row)
    return by_name, by_sha


def main():
    by_name, by_sha = load_clean()
    rows = []
    idx = 0
    total_bytes = 0
    for root, _, files in os.walk(SRC):
        for name in sorted(files):
            idx += 1
            p = os.path.join(root, name)
            rel = os.path.relpath(p, SRC)
            size = os.path.getsize(p)
            total_bytes += size
            full = sha256(p)
            w, h, mode, corner = image_meta(p, os.path.splitext(name)[1].lower())
            matches = by_name.get(name, [])
            csv_verdict = " | ".join(sorted({m.get("verdict", "") for m in matches}))
            csv_reason = " ␥ ".join(m.get("reason", "") for m in matches)[:1200]
            sha12 = full[:12]
            sha_match = any(m.get("sha12") == sha12 for m in matches)
            if not matches and sha12 in by_sha:
                sm = by_sha[sha12]
                csv_verdict = " | ".join(sorted({m.get("verdict", "") for m in sm})) + "(sha)"
                csv_reason = " ␥ ".join(m.get("reason", "") for m in sm)[:1200]
                sha_match = True
            rows.append({
                "idx": idx,
                "relpath": rel,
                "group": group_of(name),
                "bytes": size,
                "mb": round(size / 1048576, 2),
                "sha256": full,
                "sha12": sha12,
                "ext": os.path.splitext(name)[1].lower(),
                "width": w, "height": h, "mode": mode, "corner": corner,
                "in_batch1_csv": "yes" if matches else ("sha_only" if sha12 in by_sha else "no"),
                "sha12_matches_csv": "yes" if sha_match else ("n/a" if not matches else "NO"),
                "csv_verdict": csv_verdict,
                "csv_reason": csv_reason,
            })
    fields = list(rows[0].keys())
    with open(os.path.join(OUT, "inventory63_raw.csv"), "w", encoding="utf-8-sig", newline="") as f:
        w = csv.DictWriter(f, fieldnames=fields)
        w.writeheader(); w.writerows(rows)
    manifest = {
        "source": SRC, "file_count": len(rows),
        "total_mb": round(total_bytes / 1048576, 1),
        "generated_by": "build_inventory_63.py",
        "groups": {}, "csv_match": {}, "sha_mismatch": [],
    }
    for r in rows:
        manifest["groups"][r["group"]] = manifest["groups"].get(r["group"], 0) + 1
        manifest["csv_match"][r["in_batch1_csv"]] = manifest["csv_match"].get(r["in_batch1_csv"], 0) + 1
        if r["sha12_matches_csv"] == "NO":
            manifest["sha_mismatch"].append(r["relpath"])
    json.dump({"manifest": manifest, "files": rows},
              open(os.path.join(OUT, "inventory63_raw.json"), "w", encoding="utf-8"),
              ensure_ascii=False, indent=2)
    print(json.dumps(manifest, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
