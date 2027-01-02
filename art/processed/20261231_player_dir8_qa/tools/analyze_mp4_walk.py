# -*- coding: utf-8 -*-
"""MP4 walk 预览验收：分区域人物检测、帧间差分求循环周期、抽帧联系表、压缩/清晰度评估。
只读 mp4 解码帧；产物落 20261231_player_dir8_qa/mp4_analysis。
"""
import os, json, glob
import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
QA = os.path.dirname(HERE)
FR = os.path.join(QA, "mp4_frames")
OUT = os.path.join(QA, "mp4_analysis")
os.makedirs(OUT, exist_ok=True)

# 区域（1440 帧内近似格位，连通域实测后聚类）
REGIONS = [
    ("sw", 200, 60, 500, 460),
    ("s",  560, 60, 880, 460),
    ("se", 960, 60, 1280, 460),
    ("w",  200, 520, 500, 920),
    ("e",  960, 520, 1280, 920),
    ("nw", 200, 960, 500, 1360),
    ("n",  560, 960, 880, 1360),
    ("ne", 960, 960, 1280, 1360),
]


def load(path):
    im = Image.open(path).convert("RGB")
    return np.asarray(im).astype(np.int16)


def comps_in_region(arr, box):
    x0, y0, x1, y1 = box
    sub = arr[y0:y1, x0:x1]
    lum = sub.max(2)
    mask = lum > 24
    ys, xs = np.where(mask)
    if len(xs) < 500:
        return None
    return (x0 + int(xs.min()), y0 + int(ys.min()), x0 + int(xs.max()) + 1, y0 + int(ys.max()) + 1)


def main():
    frames = sorted(glob.glob(os.path.join(FR, "f*.png")))
    n = len(frames)
    print("frames:", n)
    data = {d: [] for d, *_ in REGIONS}
    arrs = []
    for p in frames:
        arrs.append(load(p))
    for arr in arrs:
        for d, x0, y0, x1, y1 in REGIONS:
            tb = comps_in_region(arr, (x0, y0, x1, y1))
            if tb is None:
                data[d].append(None)
            else:
                bx0, by0, bx1, by1 = tb
                data[d].append({"bbox": [bx0, by0, bx1 - bx0, by1 - by0],
                                "h": by1 - by0, "w": bx1 - bx0, "foot_y": by1})

    # 帧间差分（整图 + 每向区域），找循环周期
    def region_arr(arr, d):
        for dd, x0, y0, x1, y1 in REGIONS:
            if dd == d:
                return arr[y0:y1, x0:x1]
    diff = {}
    for d, *_ in REGIONS:
        seq = [region_arr(a, d) for a in arrs]
        dseq = []
        for k in range(1, n):
            a = seq[0][::2, ::2]; b = seq[k][::2, ::2]
            dseq.append(float(np.abs(a - b).mean()))
        diff[d] = dseq
    # 整图周期：对延迟 4..40 求首帧与延迟帧差分
    lag_score = {}
    small = [a[::2, ::2] for a in arrs]
    for lag in range(4, 41):
        ds = []
        for i in range(0, n - lag, 2):
            ds.append(float(np.abs(small[i] - small[i + lag]).mean()))
        lag_score[lag] = round(float(np.mean(ds)), 3)
    best_lag = min(lag_score, key=lag_score.get)
    print("best cycle lag:", best_lag, "scores:", {k: lag_score[k] for k in sorted(lag_score)[:8]})

    # 每向高度/宽度/脚底统计
    summary = {}
    for d, *_ in REGIONS:
        hs = [x["h"] for x in data[d] if x]
        ws = [x["w"] for x in data[d] if x]
        fy = [x["foot_y"] for x in data[d] if x]
        summary[d] = {"h_mean": round(float(np.mean(hs)), 1), "h_min": min(hs), "h_max": max(hs),
                      "w_mean": round(float(np.mean(ws)), 1), "foot_y_spread": max(fy) - min(fy),
                      "detected": len(hs)}
    json.dump({"frames": n, "best_lag": best_lag, "lag_score": lag_score,
               "regions": summary, "per_frame": data},
              open(os.path.join(OUT, "mp4_stats.json"), "w", encoding="utf-8"),
              ensure_ascii=False, indent=2)
    for d, v in summary.items():
        print(d, v)

    # 抽帧联系表：s 与 w 向，每 2 帧取一（24→12fps），第 1 循环内
    cyc = best_lag
    cols = 8
    for d in ("s", "w", "ne"):
        idx = [i for i in range(0, min(cyc, n), 1)]
        sheet = Image.new("RGB", (cols * 150, 200), (40, 36, 46))
        dr = ImageDraw.Draw(sheet) if False else None
        from PIL import ImageDraw
        dr = ImageDraw.Draw(sheet)
        x0, y0, x1, y1 = next(b for dd, *b in REGIONS if dd == d)
        for j, fi in enumerate(idx[:cols]):
            im = Image.open(frames[fi]).crop((x0, y0, x1, y1))
            im.thumbnail((140, 170), Image.LANCZOS)
            sheet.paste(im, ((j % cols) * 150 + 5, 20))
            dr.text(((j % cols) * 150 + 5, 4), f"f{fi+1}", fill=(255, 230, 60))
        sheet.save(os.path.join(OUT, f"cycle_{d}.jpg"), quality=88)

    # 首尾帧相似度（无缝循环）
    head = [arrs[0][::2, ::2]] * 1
    tail = arrs[-1][::2, ::2]
    seam = float(np.abs(arrs[0][::2, ::2] - tail).mean())
    print("seam head-tail diff:", round(seam, 3))


if __name__ == "__main__":
    main()
