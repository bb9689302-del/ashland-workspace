# -*- coding: utf-8 -*-
"""T-095 wl 黄昏营地一屏视觉目标 mock v2（离线，非引擎实机/非最终资产）。

关键修正（相对第一版）：
- 地面不做“透明菱形逐格 alpha 拼”（缩放斜边会混暗底成网格），改为逐像素逆 iso
  投影的不透明连续世界：低频成块 kind 基色 + 跨格连续同源细颗粒，数学上无格缝。
- decal 软边去底破界；脚底 AO；Y-sort。
- 暮色冷 grade 后用柔和 screen 点光（篝火/暖炉），不过曝；暗角+统一细颗粒。
- 角色为 t086 P0 占位（放大到与家具同比例），P2 真 8 向/动作不在本件。
逻辑/walkmask/建造零改动。
"""
import os, json, math, hashlib
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

HERE=os.path.dirname(os.path.abspath(__file__)); PKG=os.path.dirname(HERE)
DECAL_DIR=os.path.join(PKG,"decals"); PROP_DIR=os.path.join(PKG,"props")
TILE_DIR=os.path.join(PKG,"tiles"); ATLAS_DIR=os.path.join(PKG,"atlas")
MOCK_DIR=os.path.join(PKG,"mock"); QA_DIR=os.path.join(PKG,"qa")
for d in (TILE_DIR,ATLAS_DIR,MOCK_DIR,QA_DIR): os.makedirs(d,exist_ok=True)

SRC_JPEG=r"D:\GameDev\project\ashland-s2\art\raw\ref_desktop_20261229_night\gemini_new\Gemini_Generated_Image_d4318d6c40265155.jpeg"
W48,H24=48,24; Z=2; TW,TH=W48*Z,H24*Z
SW,SH=1280,720; CX,CY=640,372

# v2 近色暖沙（强红/焦黑/冷灰移出）；基色差控制在极小范围
KINDS=[
 ("wl01_drift","浅流沙",(0.03,0.04,0.28,0.28),(195,161,115)),
 ("wl02_packed","实沙",(0.30,0.58,0.48,0.80),(189,154,110)),
 ("wl03_gravel","细砾",(0.60,0.34,0.78,0.49),(185,151,111)),
 ("wl04_hardpan","硬土",(0.55,0.045,0.74,0.21),(182,152,117)),
 ("wl05_dust","沙尘",(0.80,0.05,0.975,0.23),(181,154,124)),
 ("wl06_gravel2","暗砾微差",(0.80,0.54,0.98,0.70),(178,150,116)),
 ("wl07_warmsand","暖沙",(0.05,0.55,0.28,0.78),(188,154,113)),
 ("wl08_rustdust","锈尘微差",(0.68,0.82,0.88,0.98),(190,156,114)),
]
BASES=np.array([k[3] for k in KINDS],np.float32)

def sha256(p):
    h=hashlib.sha256()
    with open(p,"rb") as f:
        for b in iter(lambda:f.read(1<<20),b""): h.update(b)
    return h.hexdigest()

def fft_gauss(a,sigma):
    h,w=a.shape[:2]
    fy=np.fft.fftfreq(h)[:,None]; fx=np.fft.rfftfreq(w)[None,:]
    k=np.exp(-2*math.pi**2*sigma**2*(fx**2+fy**2))
    out=np.empty_like(a)
    for c in range(a.shape[2]):
        out[...,c]=np.fft.irfft2(np.fft.rfft2(a[...,c])*k,s=(h,w))
    return out

def global_grain():
    """从最均质流沙源提取的零均值周期细颗粒，所有 kind 共用，保证跨格连续。"""
    src=Image.open(SRC_JPEG).convert("RGB"); W0,H0=src.size
    x0,y0,x1,y1=(0.03,0.04,0.28,0.28)
    crop=src.crop((int(x0*W0),int(y0*H0),int(x1*W0),int(y1*H0)))
    G=128
    a=np.asarray(crop.resize((G,G),Image.LANCZOS),np.float32)
    high=a-fft_gauss(a,1.1)
    g=np.clip(high*0.5,-4.0,4.0)
    # 周期化（FFT 高斯已近似周期；再用周期窗 roll 融合一次）
    wx=0.5-0.5*np.cos(2*math.pi*np.arange(G)/G); wy=wx[:,None]
    g=g*(wx[None,:,None]*wy[:,:,None]) + np.roll(np.roll(g,G//2,0),G//2,1)*(1-wx[None,:,None]*wy[:,:,None])
    return g

def lowfreq_field(nx,ny,seed=11,bw=7,bh=5):
    rng=np.random.default_rng(seed)
    low=rng.integers(0,len(KINDS),size=(math.ceil(ny/bh)+1,math.ceil(nx/bw)+1))
    f=np.zeros((ny,nx),np.int32)
    for j in range(ny):
        for i in range(nx):
            k=low[j//bh,i//bw]
            if rng.random()<0.08: k=rng.integers(0,len(KINDS))
            f[j,i]=k
    return f

def _hash2(ix,iy,seed=17):
    n=(ix.astype(np.int64)*374761393 + iy.astype(np.int64)*668265263 + seed*1442695041) & 0xffffffff
    n=((n^(n>>13))*1274126177) & 0xffffffff
    n=n^(n>>16)
    return n.astype(np.float32)/4294967295.0

def vnoise(x,y):
    """连续平滑值噪声（世界坐标），用于大尺度自然明暗，无格边界。"""
    x0=np.floor(x).astype(np.int64); y0=np.floor(y).astype(np.int64)
    fx=x-x0; fy=y-y0
    sx=fx*fx*(3-2*fx); sy=fy*fy*(3-2*fy)
    a=_hash2(x0,y0); b=_hash2(x0+1,y0); c=_hash2(x0,y0+1); d=_hash2(x0+1,y0+1)
    top=a*(1-sx)+b*sx; bot=c*(1-sx)+d*sx
    return top*(1-sy)+bot*sy

def proj(i,j): return CX+(i-j)*TW/2, CY+(i+j)*TH/2

FIELD_R=20
FIELD=lowfreq_field(2*FIELD_R+1,2*FIELD_R+1)
GRAIN=global_grain()

def sample_grain(iu,iv):
    """世界连续坐标 -> 周期 grain 双线性。iu/iv 为任意浮点数组。"""
    G=GRAIN.shape[0]
    x=(iu%1.0)*G-0.5; y=(iv%1.0)*G-0.5
    x0=np.floor(x).astype(int)%G; x1=(x0+1)%G
    y0=np.floor(y).astype(int)%G; y1=(y0+1)%G
    fx=(x-np.floor(x))[...,None]; fy=(y-np.floor(y))[...,None]
    return (GRAIN[y0,x0]*(1-fx)*(1-fy)+GRAIN[y0,x1]*fx*(1-fy)
            +GRAIN[y1,x0]*(1-fx)*fy+GRAIN[y1,x1]*fx*fy)

def render_ground():
    """逐像素逆 iso：不透明连续地面；阵列外暗底。返回 RGB Image 与世界格坐标缓存。"""
    yy,xx=np.mgrid[0:SH,0:SW].astype(np.float32)
    dx=xx-CX; dy=yy-CY
    p=dx/(TW/2); q=dy/(TH/2)
    ic=(p+q)/2; jc=(q-p)/2
    ci=np.floor(ic).astype(int); cj=np.floor(jc).astype(int)
    ii=ci+FIELD_R; jj=cj+FIELD_R
    inside=(ci>=-FIELD_R)&(ci<=FIELD_R)&(cj>=-FIELD_R)&(cj<=FIELD_R)
    # 连续大尺度明暗（无离散菱形块边界）：亮部微暖、暗部微灰冷
    mean=np.array([187,153,115],np.float32)
    n=vnoise(ic*0.11+3.1,jc*0.11-1.7)
    shade=(n-0.5)*15.0
    rgb=np.broadcast_to(mean,(SH,SW,3)).copy()
    rgb+=shade[...,None]*np.array([1.00,0.92,0.80],np.float32)
    # 世界连续细颗粒（频率 0.9 周期/格）
    rgb+=sample_grain(ic*0.9,jc*0.9)
    # 营地踩实区极轻暖化（世界椭圆，大羽化）
    gx,gy=proj(0.2,0.4)
    d2=((xx-gx)/360)**2+((yy-gy)/200)**2
    stamp=np.clip(1-d2,0,1)**2
    rgb+=stamp[...,None]*np.array([5,2,-2],np.float32)
    rgb=np.clip(rgb,0,255)
    # 阵列外暗底
    bg=np.array([28,24,34],np.float32)
    rgb[~inside]=bg
    return Image.fromarray(rgb.astype(np.uint8),"RGB")

def soft_ellipse(w,h,feather=0.30):
    yy,xx=np.mgrid[0:h,0:w].astype(np.float32)
    r=np.sqrt(((xx-w/2)/(w/2))**2+((yy-h/2)/(h/2))**2)
    return np.clip((1-r)/feather,0,1)

def load_decal(fn,opacity=0.9,white=224,hi=188,lo=112,feather=0.26):
    # 这些 Gemini decal 是“带暖沙底的不透明材质照片”，不是透明贴纸。
    # 用亮度（不是 min 通道：暖沙 B 天然偏低）只提取明显暗于沙底的裂缝/砖/石/锈/车辙，
    # 浅沙照片底强度归零，再叠很大的边缘羽化兜底切边；multiply 到连续地表上无方/圆硬边。
    im=Image.open(os.path.join(DECAL_DIR,fn)).convert("RGB")
    a=np.asarray(im,np.float32)
    a=np.clip(a*(255.0/white),0,255)
    lum=(a*np.array([0.299,0.587,0.114],np.float32)).sum(2)
    t=np.clip((hi-lum)/(hi-lo),0,1)
    dark=t*t*(3-2*t)          # smoothstep：浅沙底干净归零
    h,w=lum.shape
    soft=soft_ellipse(w,h,feather=feather)
    al=soft*dark*opacity
    return Image.fromarray(np.dstack([a.astype(np.uint8),(al*255).astype(np.uint8)]),"RGBA")

def screen_light(arr,lx,ly,rx,ry,color,k,power=2.0):
    H,W=arr.shape[:2]
    yy,xx=np.mgrid[0:H,0:W].astype(np.float32)
    d=np.sqrt(((xx-lx)/rx)**2+((yy-ly)/ry)**2)
    m=np.clip(1-d,0,1)**power
    light=np.zeros_like(arr)
    light+=m[...,None]*np.array(color,np.float32)*k
    light=np.clip(light,0,255)
    return 255-(255-arr)*(255-light)/255

def main():
    # 48x24 atlas（供 DS 接入；mock 用等价连续渲染）
    for k,(kid,cn,box,tmean) in enumerate(KINDS):
        base=BASES[k]
        g=GRAIN  # 周期颗粒直接缩放到格内
        tile=Image.new("RGBA",(W48,H24),(0,0,0,0))
        ta=np.zeros((H24,W48,4),np.uint8)
        yy,xx=np.mgrid[0:H24,0:W48]
        a=(xx+0.5-W48/2)/(W48/2); b=(yy+0.5-H24/2)/(H24/2)
        edge=np.abs(a)+np.abs(b)
        gu=(xx/W48); gv=(yy/H24)
        gi=(gu*GRAIN.shape[0]).astype(int)%GRAIN.shape[0]; gj=(gv*GRAIN.shape[0]).astype(int)%GRAIN.shape[0]
        col=np.clip(base+GRAIN[gj,gi],0,255).astype(np.uint8)
        ta[...,:3]=col; ta[...,3]=np.where(edge<=1,255,0).astype(np.uint8)
        Image.fromarray(ta,"RGBA").save(os.path.join(TILE_DIR,f"{kid}.png"))
    atlas=Image.new("RGBA",(W48*8,H24),(0,0,0,0))
    for k in range(8):
        atlas.alpha_composite(Image.open(os.path.join(TILE_DIR,f"{KINDS[k][0]}.png")),(k*W48,0))
    atlas.save(os.path.join(ATLAS_DIR,"iso_wl_ground_v2_8kinds.png"))

    ground=render_ground().convert("RGBA")

    # 疏点：decal 只做“破界/旧路/残骸”点缀，不铺满；大片连续沙地保留呼吸。
    decals=[
        ("decal_r1c2.png", 2.0,3.6,210, 8,0.60),
        ("decal_r2c3.png",-3.4,2.6,220,-10,0.55),
        ("decal_r3c4.png", 3.4,2.8,180, 10,0.55),
        ("decal_r4c3.png",-3.8,-0.6,185, -8,0.58),
        ("decal_r1c1.png", 0.4,-3.8,195,  4,0.50),
        ("decal_r4c4.png", 4.2,1.4,170, 18,0.48),
        ("decal_r3c1.png",-0.8,4.6,200,  6,0.50),
        ("decal_r4c2.png",-5.2,-1.8,160,-20,0.48),
        ("decal_r3c2.png", 5.0,-1.2,160, 22,0.48),
    ]
    # decal 用“按暗度强度的 multiply”印在连续沙地上：源白底/浅沙几乎不作用，
    # 裂缝/砖/石/锈/车辙压暗并保留暖沙色相，避免整块方图或椭圆雾边。
    garr=np.asarray(ground,np.float32).copy()
    for fn,i,j,w,rot,op in decals:
        d=load_decal(fn,opacity=op)
        h=int(d.height*w/d.width)
        d=d.resize((int(w),h),Image.LANCZOS).rotate(rot,expand=True,resample=Image.BICUBIC)
        da=np.asarray(d,np.float32)
        drgb=da[...,:3]; al=da[...,3:4]/255.0
        sx,sy=proj(i,j)
        x0=int(sx-d.width/2); y0=int(sy-d.height*0.55)
        x1=max(0,x0); y1=max(0,y0)
        x2=min(SW,x0+d.width); y2=min(SH,y0+d.height)
        if x2<=x1 or y2<=y1: continue
        u0=x1-x0; v0=y1-y0; u1=u0+(x2-x1); v1=v0+(y2-y1)
        reg=garr[y1:y2,x1:x2,:3]
        mult=drgb[v0:v1,u0:u1]/255.0
        a=al[v0:v1,u0:u1]
        garr[y1:y2,x1:x2,:3]=reg*(1-a)+reg*mult*a
    ground=Image.fromarray(np.clip(garr,0,255).astype(np.uint8),"RGBA")

    objs=[
        ("stove", "prop_stove_warm.png",      -0.7,-2.3,150,0.50,0.93,118),
        ("crate", "prop_crate_metal.png",      1.9,-1.5, 96,0.50,0.88, 80),
        ("bench", "prop_workbench.png",       -2.5,-0.7,150,0.50,0.90,150),
        ("cart",  "prop_cart_tool.png",        2.9, 0.7,158,0.50,0.93,150),
        ("fire",  "prop_campfire_brazier.png", 0.0, 0.0,158,0.50,0.92,128),
        ("player","player_t086_f0.png",        0.95,1.15,118,0.50,47/48,60),
    ]
    # AO
    for key,fn,i,j,th,ax,ay,aow in objs:
        sx,sy=proj(i,j)
        ao=Image.new("RGBA",(SW,SH),(0,0,0,0)); d=ImageDraw.Draw(ao)
        aoh=aow*0.30
        d.ellipse([sx-aow/2,sy-aoh/2+6,sx+aow/2,sy+aoh/2+6],
                  fill=(18,12,9,110 if key in("fire","cart","bench") else 88))
        ground.alpha_composite(ao.filter(ImageFilter.GaussianBlur(11)))

    items=[]
    for key,fn,i,j,th,ax,ay,aow in objs:
        im=Image.open(os.path.join(PROP_DIR,fn)).convert("RGBA")
        tw=int(im.width*th/im.height); im=im.resize((tw,int(th)),Image.LANCZOS)
        sx,sy=proj(i,j)
        items.append((sy,im,int(sx-tw*ax),int(sy-th*ay),key,sx,sy,th))
    for sy,im,px,py,*_ in sorted(items,key=lambda t:t[0]):
        ground.alpha_composite(im,(px,py))

    raw=ground.convert("RGB")
    raw.save(os.path.join(MOCK_DIR,"wl_camp_dusk_raw_1280x720.png"))
    arr=np.asarray(raw,np.float32)

    # 暮色冷环境：整体压暗，暗部主动染冷蓝紫（不是只压通道），中心留给火光
    arr*=np.array([0.72,0.74,0.90],np.float32)
    arr=(arr-128)*1.10+128-6
    arr[...,2]+=8
    arr=np.clip(arr,0,255)

    # 柔和 screen 火光（冷暖对比，保留材质不过曝）
    fx,fy=proj(0,0); fy-=158*0.50
    arr=screen_light(arr,fx,fy,345,240,(255,158,82),0.85,2.0)
    arr=screen_light(arr,fx,fy,150,108,(255,214,150),0.55,1.7)
    gx,gy=proj(0,0.2)
    arr=screen_light(arr,gx,gy+12,320,160,(255,132,55),0.50,2.1)
    sx2,sy2=proj(-0.7,-2.3); sy2-=150*0.5
    arr=screen_light(arr,sx2,sy2,150,105,(255,140,60),0.45,2.0)

    out=Image.fromarray(np.clip(arr,0,255).astype(np.uint8),"RGB")
    # 径向暗角（multiply，中心不压、边缘最多 -50%）
    oa=np.asarray(out,np.float32)
    yy,xx=np.mgrid[0:SH,0:SW].astype(np.float32)
    rn=np.sqrt(((xx-CX)/720.0)**2+((yy-CY)/450.0)**2)
    vig=1.0-0.55*np.clip((rn-0.45)/0.80,0,1)**1.4
    oa*=vig[...,None]
    out=Image.fromarray(np.clip(oa,0,255).astype(np.uint8),"RGB")
    # 统一细颗粒（后处理）
    oa=np.asarray(out,np.float32)+np.random.default_rng(3).normal(0,1.8,(SH,SW,3))
    out=Image.fromarray(np.clip(oa,0,255).astype(np.uint8),"RGB")
    out.save(os.path.join(MOCK_DIR,"wl_camp_dusk_mock_1280x720.png"),quality=94)

    # 地面-only QA
    render_ground().save(os.path.join(QA_DIR,"base_v2_continuous_1x.png"))

    files=[]
    for dp,dn,fns in os.walk(PKG):
        dn[:]=[d for d in dn if d!="__pycache__"]
        for n in sorted(fns):
            if n=="mock_manifest.json": continue
            p=os.path.join(dp,n)
            files.append({"path":os.path.relpath(p,PKG).replace("\\","/"),
                          "bytes":os.path.getsize(p),"sha256":sha256(p)})
    man={
      "id":"wl_camp_dusk_visual_target_v2",
      "task":"T-095 画面质量门；wl base v2 + decal 破界 + 营地道具/AO + 冷暖光影，离线一屏 mock（非引擎实机）",
      "status":"offline_mock_v2_pending_host_and_DS; 仅证明美术合成方向，未改运行资产/配置，未 commit",
      "resolution":[SW,SH],"zoom":Z,"tile":[W48,H24],
      "ground_method":"逐像素逆 iso 投影的不透明连续地面；8 近色 kind 仅导出供 DS 选种，mock 明暗用跨格连续 value-noise + 细颗粒，已弃用离散低频块/随机单格（iso 下成斜几何斑与小菱形点）",
      "decal_method":"Gemini d431 材质照片按亮度阈值(smoothstep hi188/lo112)只取深色裂缝砖石锈迹，大羽化 + multiply 印地；暖沙照片底不归集为方块/圆晕；疏点 9 件",
      "layers":["continuous_ground","value_noise_shade","fine_grain","trample_warm_stamp","luminance_multiply_decals","contact_AO","feet_Ysort","dusk_cold_grade","screen_warm_lights","radial_vignette","grain"],
      "light_reference":{
        "ambient_multiply":[0.72,0.74,0.90],"contrast":1.10,"brightness":-6,"blue_offset":8,
        "campfire_outer":{"blend":"screen","color":[255,158,82],"rx":345,"ry":240,"k":0.85,"power":2.0},
        "campfire_core":{"blend":"screen","color":[255,214,150],"rx":150,"ry":108,"k":0.55,"power":1.7},
        "ground_pool":{"blend":"screen","color":[255,132,55],"rx":320,"ry":160,"k":0.50,"power":2.1},
        "stove":{"blend":"screen","color":[255,140,60],"rx":150,"ry":105,"k":0.45,"power":2.0},
        "vignette":{"max_darken":0.55,"rn_center":0.45,"span":0.80,"power":1.4},"grain_sigma":1.8},
      "sources":{
        "decals":"art/raw/ref_desktop_20261229_night/gemini_new/Gemini_Generated_Image_d4318d6c40265155.png (4x4)",
        "props":"art/raw/ref_desktop_20261229_night/doubao/豆包 (5).png stove/crate/workbench/brazier/cart (手工紧框+flood 去底)",
        "player":"project/godot/assets/jintu/t086/player_walk_8dir_8x8.png 第一行第0帧；P0 占位，P2 八向/动作未开"},
      "known_gaps_next":[
        "角色为 t086 单帧占位，精度/比例/动作流畅度不足；P2 八向与 6-8 帧动画未启动（host 令不提前开）",
        "缺帐篷/简易掩体、风格岩、枯草等自由精灵与前景层次；wl 是否放发光大菌需 GLM 生态口径（醒目菌属 mu/oa）",
        "道具自带中性灰接触影偏冷，需暖化/统一阴影色；AO 为离线模糊椭圆",
        "连续噪声/decal 边缘 blend/PointLight2D/CanvasModulate/遮挡与法线/AO 需 DS 在 Godot 内复现并出实机截图，离线参数仅参考",
        "oa/mu 地表、iso 16 件过渡×2 对、水岸、南缘 lip、连接器桥精灵未做；未改 s2_tiles.json，未跑引擎回归"],
      "files":files}
    with open(os.path.join(PKG,"mock_manifest.json"),"w",encoding="utf-8") as f:
        json.dump(man,f,ensure_ascii=False,indent=2)
    print("OK mock",out.size,"files",len(files))

if __name__=="__main__":
    main()
