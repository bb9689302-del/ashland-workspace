# -*- coding: utf-8 -*-
import os
from PIL import Image
import numpy as np
SRC = r"D:\Ashland_Full_20261230\档案室\06_美术素材\Gemini美术资产_20261229"
for f in sorted(os.listdir(SRC)):
    if not f.lower().endswith((".png", ".jpeg", ".jpg")):
        continue
    fp = os.path.join(SRC, f)
    try:
        im = Image.open(fp)
        a = np.asarray(im)
        info = f"{f[:42]:42} {im.mode} {im.size}"
        if im.mode == "RGBA":
            info += f" alpha0={round(float((a[:,:,3]==0).mean()),2)}"
        print(info)
    except Exception as e:
        print("ERR", f, e)
