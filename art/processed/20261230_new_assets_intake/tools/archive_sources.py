# -*- coding: utf-8 -*-
"""归档 11 个桌面新增源文件到 art/raw/new_gemini_20261230（逐字节复制 + sha256 台账）。
源目录通过 argv[1] 传入（默认桌面路径，见 README_交付说明.md）；本脚本不改动桌面原件。
"""
import os, sys, json, shutil, hashlib

HERE = os.path.dirname(os.path.abspath(__file__))
INTAKE = os.path.dirname(HERE)                 # .../20261230_new_assets_intake
ROOT = os.path.abspath(os.path.join(INTAKE, "..", "..", ".."))
RAW = os.path.join(ROOT, "art", "raw", "new_gemini_20261230")
DEFAULT_SRC = r"C:\Users\86182\Desktop\新增美术资产"


def sha256_bytes(b):
    return hashlib.sha256(b).hexdigest()


def main():
    src_dir = sys.argv[1] if len(sys.argv) > 1 else DEFAULT_SRC
    os.makedirs(RAW, exist_ok=True)
    records = []
    for n in sorted(os.listdir(src_dir)):
        sp = os.path.join(src_dir, n)
        if not os.path.isfile(sp):
            continue
        b = open(sp, "rb").read()
        dp = os.path.join(RAW, n)
        shutil.copyfile(sp, dp)
        rec = {
            "file": n,
            "bytes": len(b),
            "sha256": sha256_bytes(b),
        }
        try:
            from PIL import Image
            import numpy as np
            im = Image.open(dp); im.load()
            rec["size"] = list(im.size)
            rec["mode"] = im.mode
            if im.mode == "RGBA":
                a = np.asarray(im.split()[-1])
                rec["alpha0_frac"] = round(float((a == 0).mean()), 4)
        except Exception as e:  # 台账不阻断归档
            rec["probe_error"] = str(e)
        records.append(rec)
    meta = {
        "raw_dir": "art/raw/new_gemini_20261230",
        "source_dir_arg": src_dir,
        "count": len(records),
        "total_bytes": sum(r["bytes"] for r in records),
        "files": records,
    }
    out = os.path.join(RAW, "source_manifest.json")
    json.dump(meta, open(out, "w", encoding="utf-8"), ensure_ascii=False, indent=2)
    print(f"archived {len(records)} files -> {RAW}")
    print(out)


if __name__ == "__main__":
    main()
