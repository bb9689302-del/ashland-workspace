#requires -Version 7
<#
.SYNOPSIS
  S1 收口阶段可玩包打包脚本（R-073 ④）：导出 ashland.exe + pck，并组装 stage_S1 目录（旧 stage_S0 不删）。

.DESCRIPTION
  产物（默认 project/build/stage_S1/）：
    ashland.exe / ashland.pck             Godot 4.8 Windows 导出（主场景 res://scenes/main.tscn；不含 tests/*）
    config/                               project/config 全量（model_providers.json 无任何 key；打包后自动扫 sk- 长串，命中即失败）
    runtime/                              llama-server.exe + 依赖 dll + models/*.gguf（.gitignore 忽略，不入 git）
    bridge/proc_manager.py                监督进程脚本
    python/                               内置 Python 3.14 精简解释器（python.exe + python314.dll + Lib(去重) + DLLs + vcruntime）
    logs/framework_log/                   运行日志目录（空）
    README.md / 操作卡_键位.md / 启动烬土.bat / sha256_manifest.txt / build_info.json / .gitignore
  大二进制不入 git：stage/.gitignore 仅放行 README/操作卡/启动脚本/校验单/.gitignore（.gitkeep 已跟踪保留）。

.PARAMETER Repo
  仓库根（默认由脚本位置推断：project/qa/tools → 上三级）。

.PARAMETER Stage
  输出目录（默认 <Repo>/project/build/stage_S1）。

.PARAMETER Godot
  Godot 4.8 控制台 exe（导出用）。

.PARAMETER PythonSrc
  本机 Python 3.14 安装目录（默认取 config/runtime_manifest.json 的 supervisor.python 所在目录）。

.PARAMETER SkipExport
  跳过 Godot 导出（复用已有 ashland.exe/pck）。

.PARAMETER SkipRuntime
  跳过 runtime/ 复制（复用已有 stage/runtime）。

.PARAMETER SkipPython
  跳过内置 python 复制（复用已有 stage/python）。

.EXAMPLE
  pwsh -File project\qa\tools\build_stage_s1.ps1
#>
param(
  [string]$Repo = "",
  [string]$Stage = "",
  [string]$Godot = "D:\GameDev\tools\Godot\Godot_v4.8-stable_win64_console.exe",
  [string]$PythonSrc = "",
  [switch]$SkipExport,
  [switch]$SkipRuntime,
  [switch]$SkipPython
)

$ErrorActionPreference = "Stop"
if ($Repo -eq "") { $Repo = (Resolve-Path (Join-Path $PSScriptRoot "..\..\..")).Path }
if ($Stage -eq "") { $Stage = Join-Path $Repo "project\build\stage_S1" }
$GodotDir = Join-Path $Repo "project\godot"
$ConfigSrc = Join-Path $Repo "project\config"
$RuntimeSrc = Join-Path $Repo "project\runtime"
$BridgeSrc = Join-Path $Repo "project\bridge\proc_manager.py"

function Say([string]$m) { Write-Host ("[build_stage_s1] " + $m) }
function Die([string]$m) { Write-Host ("[build_stage_s1][FAIL] " + $m); exit 1 }

function Copy-Tree([string]$src, [string]$dst, [string[]]$xd = @(), [string[]]$xf = @(), [string[]]$extra = @()) {
  if (-not (Test-Path -LiteralPath $src)) { Die "源目录不存在：$src" }
  New-Item -ItemType Directory -Force -Path $dst | Out-Null
  $a = @($src, $dst, "/E", "/NFL", "/NDL", "/NJH", "/NJS", "/NP", "/R:2", "/W:1") + $extra
  if ($xd.Count -gt 0) { $a += "/XD"; $a += $xd }
  if ($xf.Count -gt 0) { $a += "/XF"; $a += $xf }
  & robocopy @a | Out-Null
  if ($LASTEXITCODE -ge 8) { Die "robocopy 失败（code=$LASTEXITCODE）：$src → $dst" }
}

function Dir-MB([string]$p) {
  if (-not (Test-Path -LiteralPath $p)) { return 0.0 }
  return [math]::Round(((Get-ChildItem -LiteralPath $p -Recurse -File | Measure-Object Length -Sum).Sum / 1MB), 1)
}

Say "repo=$Repo"
Say "stage=$Stage"
New-Item -ItemType Directory -Force -Path $Stage | Out-Null

# ============================================================ 1. Godot 导出（ashland.exe + ashland.pck）
if (-not $SkipExport) {
  if (-not (Test-Path -LiteralPath $Godot)) { Die "Godot 不存在：$Godot" }
  $preset = Join-Path $GodotDir "export_presets.cfg"
  if (-not (Test-Path -LiteralPath $preset)) { Die "export_presets.cfg 缺失：$preset" }
  Say "导出 Windows Desktop release → $Stage\ashland.exe"
  $sw = [Diagnostics.Stopwatch]::StartNew()
  & $Godot --headless --path $GodotDir --export-release "Windows Desktop" (Join-Path $Stage "ashland.exe") 2>&1 | ForEach-Object { $_ } | Out-Null
  if ($LASTEXITCODE -ne 0) { Die "Godot 导出失败 exit=$LASTEXITCODE" }
  Say ("导出完成 {0}s" -f [int]$sw.Elapsed.TotalSeconds)
} else {
  Say "跳过导出（-SkipExport）"
}
foreach ($f in @("ashland.exe", "ashland.pck")) {
  $p = Join-Path $Stage $f
  if (-not (Test-Path -LiteralPath $p)) { Die "导出产物缺失：$p" }
}
Say ("ashland.exe {0:N1} MB / ashland.pck {1:N1} MB" -f ((Get-Item (Join-Path $Stage "ashland.exe")).Length / 1MB), ((Get-Item (Join-Path $Stage "ashland.pck")).Length / 1MB))

# ============================================================ 2. config/（全量拷贝；无 key 门禁）
Say "拷贝 config/"
Copy-Tree $ConfigSrc (Join-Path $Stage "config") -xd @("__pycache__") -xf @("*.tmp")
# key 门禁：stage/config 内不得出现 sk- 长串（model_providers.json 空表合规；真 key 只存 user://）
$leaks = @()
Get-ChildItem -LiteralPath (Join-Path $Stage "config") -Recurse -File | ForEach-Object {
  $m = Select-String -LiteralPath $_.FullName -Pattern 'sk-[A-Za-z0-9_\-]{12,}' -AllMatches -ErrorAction SilentlyContinue
  if ($m) { $leaks += $_.FullName }
}
if ($leaks.Count -gt 0) { Die ("config 发现疑似 API key 长串（禁止入包）：" + ($leaks -join ", ")) }
if (-not (Test-Path -LiteralPath (Join-Path $Stage "config\model_providers.json"))) { Die "config/model_providers.json 未入包" }
if (-not (Test-Path -LiteralPath (Join-Path $Stage "config\runtime_manifest.json"))) { Die "config/runtime_manifest.json 未入包" }

# ============================================================ 3. runtime/（llama-server + dll + models/*.gguf）
if (-not $SkipRuntime) {
  Say "拷贝 runtime/（含 1.1GB gguf，稍候）"
  $sw = [Diagnostics.Stopwatch]::StartNew()
  Copy-Tree $RuntimeSrc (Join-Path $Stage "runtime") -xf @("llama.pid", ".gitignore", "*.tmp")
  Say ("runtime 拷贝完成 {0}s（{1} MB）" -f [int]$sw.Elapsed.TotalSeconds, (Dir-MB (Join-Path $Stage "runtime")))
} else {
  Say "跳过 runtime 拷贝（-SkipRuntime）"
}
foreach ($f in @("runtime\llama-server.exe", "runtime\models\qwen2.5-1.5b-q4_k_m.gguf")) {
  if (-not (Test-Path -LiteralPath (Join-Path $Stage $f))) { Die "runtime 缺件：$f" }
}
# 旧 pid 不随包带走
if (Test-Path -LiteralPath (Join-Path $Stage "runtime\llama.pid")) { Remove-Item -LiteralPath (Join-Path $Stage "runtime\llama.pid") -Force }

# ============================================================ 4. bridge/proc_manager.py
Say "拷贝 bridge/proc_manager.py"
New-Item -ItemType Directory -Force -Path (Join-Path $Stage "bridge") | Out-Null
if (-not (Test-Path -LiteralPath $BridgeSrc)) { Die "缺件：$BridgeSrc" }
Copy-Item -LiteralPath $BridgeSrc -Destination (Join-Path $Stage "bridge\proc_manager.py") -Force

# ============================================================ 5. 内置 python/（精简解释器）
if (-not $SkipPython) {
  if ($PythonSrc -eq "") {
    $mf = Join-Path $ConfigSrc "runtime_manifest.json"
    if (Test-Path -LiteralPath $mf) {
      $json = Get-Content -LiteralPath $mf -Raw -Encoding utf8 | ConvertFrom-Json
      if ($json.supervisor -and $json.supervisor.python) { $PythonSrc = Split-Path -Parent $json.supervisor.python }
    }
  }
  if ($PythonSrc -eq "" -or -not (Test-Path -LiteralPath (Join-Path $PythonSrc "python.exe"))) {
    $cmd = Get-Command python.exe -ErrorAction SilentlyContinue
    if ($cmd) { $PythonSrc = Split-Path -Parent $cmd.Source }
  }
  if ($PythonSrc -eq "" -or -not (Test-Path -LiteralPath (Join-Path $PythonSrc "python.exe"))) { Die "找不到 Python 源（-PythonSrc 指定含 python.exe 的安装目录）" }
  Say "内置 python 源：$PythonSrc"
  $PyDst = Join-Path $Stage "python"
  New-Item -ItemType Directory -Force -Path $PyDst | Out-Null
  # 根文件：exe + dll + vcruntime + license
  foreach ($f in @("python.exe", "python3.dll", "python314.dll", "vcruntime140.dll", "vcruntime140_1.dll", "LICENSE.txt")) {
    $src = Join-Path $PythonSrc $f
    if (Test-Path -LiteralPath $src) { Copy-Item -LiteralPath $src -Destination (Join-Path $PyDst $f) -Force }
    elseif ($f -in @("python.exe", "python3.dll", "python314.dll")) { Die "Python 源缺关键文件：$f" }
  }
  # Lib：去 site-packages/test/idlelib/... 等非标准库大件与 __pycache__
  Copy-Tree (Join-Path $PythonSrc "Lib") (Join-Path $PyDst "Lib") -xd @("site-packages", "test", "idlelib", "tkinter", "turtledemo", "ensurepip", "venv", "pydoc_data", "lib2to3", "__pycache__", "distutils") -xf @("*.pyc", "*.pyo")
  # DLLs：全量（~19 MB，含 _ctypes.pyd / libffi / _winapi / _socket / _hashlib 等）
  Copy-Tree (Join-Path $PythonSrc "DLLs") (Join-Path $PyDst "DLLs") -xd @("__pycache__") -xf @("*.pdb", "*.lib")
  Say ("python/ 体积 {0} MB" -f (Dir-MB $PyDst))
} else {
  Say "跳过内置 python（-SkipPython）"
}
$PyExe = Join-Path $Stage "python\python.exe"
if (-not (Test-Path -LiteralPath $PyExe)) { Die "内置 python 缺失：$PyExe" }
# 隔离实测（-I：忽略本机 PYTHONPATH/用户 site；只依赖包内解释器）
$probe = "import ctypes, ctypes.wintypes, json, os, re, subprocess, sys, threading, time, collections, datetime; print('PY_OK', sys.version.split()[0], sys.prefix)"
$oldPref = $ErrorActionPreference; $ErrorActionPreference = "Continue"
$pv = & $PyExe -I -c $probe 2>&1
$pyExit = $LASTEXITCODE
$ErrorActionPreference = $oldPref
if ($pyExit -ne 0 -or -not (($pv | Out-String).Contains("PY_OK"))) { Die ("内置 python 隔离 import 自检失败（exit=$pyExit）：" + ($pv | Out-String)) }
Say ("内置 python 自检通过：" + (($pv | Out-String).Trim()))

# ============================================================ 6. logs 目录
New-Item -ItemType Directory -Force -Path (Join-Path $Stage "logs\framework_log") | Out-Null

# ============================================================ 7. README / 操作卡 / 启动脚本 / .gitignore
$readme = @'
# 《烬土 Jintu》S1 阶段可玩包（S1-A/B/C/D 收口）

> 解压即启动：把**整个文件夹**解压到任意目录（路径可含中文，建议 SSD），双击 `ashland.exe`（或 `启动烬土.bat`）。
> 不要只拷 `ashland.exe`——`ashland.pck / config / runtime / python / bridge` 必须与它同目录。

## S1 本阶段内容（相对 S0）
- **MAP2 128×80m 多块世界（S1 默认档 `s0_map.json::active=map2_v1`）**（2×2 块，4096×2560px，32px/m）：核心块 = map_v1 原样 (0,0)；外围 `myco_forest`(NE) / `marsh`(SW) / `scorch_waste`(SE) 三块三件套（地面 2048×1280 + walkmask 512×320 三值 0/128/255 + biome 512×320）；接缝 2m（64px）雾带（α0.82 色 [14,12,18]）；**3 条跨缝 connector**（东渡口 / 南堤道 / marsh↔scorch 桥）叠加合并（connector cell≠0 覆盖块值），营地 flood 全图 100% 连通（579,399/579,399）；新块 4 处锈铁矿 + 3 个夜袭入口 + 精英 marker `elite_scorch_01`(3072,1920)；缺块/缺表按不可走 + 雾面 + `_miss` 回退不崩。
  - **RC2 补丁**：biome 第 9 类 `connector_deck`（id 8，rgb [196,136,72]，撒点/刷怪权重 0，不再复用 path=7）；三渡口矩形 = **禁建红区** `no_build_rects`（rect 内 0 格可建，红格提示「栈桥/渡口上不能建」，优先于 12m 圈/重叠校验）；夜袭入口 = 核心 2 口 + 新块 3 口 = **5 口**，精英从 manifest 精英 marker 出生；`map_v1` 保留为 `--map-profile=map_v1` 回归档。
- **S1-D 玩法主链**：建筑（网格吸附 / 建家引导 7 件 / 拆返 70% / 耐久 / 损毁不清零 / 修补 8s 引导 / 储物箱 / 行军床 / 净化装置 / 拒马反伤）+ 四类遮挡（wall/canopy/roof/cliff，被遮主体 α0.35 保脚环，玩家/搭子同口径）+ 夜袭调度（90s 预警 / 入口生成 / 目标 玩家>建筑）+ 守夜（Q 轮盘第 4 扇区）+ 事件总线 v1 + 搭子 mood 6 图 1:1 贴图（≥2s 冷却/抢占）+ 音效占位（AudioStreamPlayer stream=null，只记计数不出声）。
- **HUD 9-slice Kit v1（A-074，29 张）**：面板/槽位/按钮/横幅/页签/开关九宫格底板 + 四值图标 + 状态条；受损清单可点击修补/上移下移/加入追踪 + 8s 进度条 + 搭子代修进度；夜袭预警屏幕边缘方向扇形（弧宽读 `s1_raid.json::raid.warn_arc_deg=56`，不透视实体）。
- 资产：四向角色 sheet、mood 6 图、HUD Kit 29 张、MAP2 块 9 张 + connector 9 张，均已随 pck 导入并登记 `config/asset_sources.json`。

## 目录说明

| 路径 | 作用 |
|---|---|
| `ashland.exe` + `ashland.pck` | 游戏本体（Godot 4.8 Windows x64 导出；主场景 `main.tscn`，不含测试脚本） |
| `config/` | 全部数值/文本表（`s0_*.json`、`s1_*.json`、`s1_map2.json`、`map2_connectors.json`、`asset_sources.json`、`death_panel.txt`、`action_schema.json` 等）；`model_providers.json` **不含任何 key** |
| `runtime/` | 本地模型运行时：`llama-server.exe` + 依赖 dll + `models/qwen2.5-1.5b-q4_k_m.gguf`（约 1.12 GB） |
| `python/` | 内置 Python 3.14 精简解释器（供监督进程用，**不依赖本机安装的 Python**） |
| `bridge/proc_manager.py` | 子进程监管：拉起/心跳/重拉/退出清理 llama-server（纯标准库+ctypes） |
| `logs/framework_log/` | 运行日志（`YYYY-MM-DD.jsonl`，按天轮转，只追加） |
| `sha256_manifest.txt` | 关键文件 SHA256 校验单 |
| `操作卡_键位.md` | 键位与开局 3 步（含 S1 新增：V 建造 / 1–9 选建筑 / Q 轮盘守夜 / E 交互 / Shift+左键整堆 等） |

## 启动与依赖

1. 解压后双击 `ashland.exe`（Win10/11 x64，需 OpenGL 3.3 显卡驱动兼容；默认 1280×720 窗口）。
2. 启动会自动拉起本地 `llama-server`（首次加载模型约 1–2 分钟，期间游戏可操作，搭子转本地兜底池，属正常）。
3. 运行目录一律相对 `ashland.exe` 同目录：`config/ runtime/ bridge/ python/ logs/`——整个文件夹可任意搬移。
4. 可选环境变量：`ASHLAND_PYTHON`（覆盖监督进程解释器）、`ASHLAND_PROJECT_DIR`（覆盖运行根目录）。
5. 模型供应商：默认 `local`。要用火山方舟（Ark）：Esc 菜单 →「开发工具」→ 模型配置 → Provider 选 `ark` → 填 Base URL / API Key / 模型 id → 保存（Key 只写 `user://model_provider.json`）；「Token 流水」看本会话/本日用量。

## 校验

```powershell
Get-FileHash .\ashland.exe -Algorithm SHA256
# 逐行对照 sha256_manifest.txt（格式：<sha256>  <相对路径>）
```

## 卸载 / 重置
- 卸载：删除整个文件夹即可。存档 / 覆盖配置 / Token 账本 / 模型 Key 在 `%APPDATA%\Godot\app_userdata\`（`user://`）。

## 已知事项（照实）
- 本包为 S1 收口候选包（`stage_S1`，RC2 重打包 2026-12-24：默认档切 `map2_v1` + connector biome id 8 + 渡口禁建红区）；旧 `stage_S0` 保留不删。G0-1 / G0-6 正式门禁（5 名陌生真人）**仍挂起待补，未封门**。
- 键位 `V`（建造模式）/ `1–9`（选建筑）与 `project/config/s1_buildings_runtime.json` 全表已由 GLM 回执 **A-074-GLM 追认**（`status=planner_confirmed`）。
- 音效为占位：`AudioStreamPlayer` stream=null，接口可跑但不出声（hum/alert_tone/cheer/low_tone/yawn/pain/raid_warn 入表只记计数）。
- `macros.json` v3：GLM 六宏 + **A-079-GLM 已补 `M_REPAIR` 代修宏**入表（`status=planner_official`）；游戏内代修仍走 `main.order_partner_repair` → `partner` 代修代码路径（`M_REPAIR` 的 `atoms` 为说明性文本，`MacroRunner` 识别为非 runner 执行的说明性宏，记入 `descriptive_macros` 并 `push_warning`，不注册、不报 `parse_errors`；六条 S0 宏照常载入与执行，代修功能不受影响）。
- MAP2 备用块 `fungal_sea_edge`（col/row=null）与 2× 母版本轮未接；完整程序化区块生成挂 S2 待 host ADR。
- 日志 / 账本不含 API Key 与玩家正文。
'@
Set-Content -LiteralPath (Join-Path $Stage "README.md") -Value $readme -Encoding utf8

$card = @'
# 烬土 S1 · 操作卡（键位）

| 操作 | 键位 |
|---|---|
| 移动 | W A S D |
| 点击移动 / 执行（采集、交互、确认） | 鼠标左键 |
| 强制攻击 / **整堆**（Shift+左键整堆搬运/存入） | Shift + 鼠标左键 |
| 取消（取消移动/取消动作/关面板/退出建造模式） | 鼠标右键 |
| 锁定搭子（Tab 锁） | Tab |
| 拾取（2 m 内） | 空格 |
| 指令轮盘（5 扇区：跟随/待命/回营/**守夜**/停手） | Q |
| 指向（点哪指哪） | F |
| 吹哨召回搭子（M_FOLLOW，软召回） | G |
| 快捷栏 1–8 | 1 2 3 4 5 6 7 8 |
| **建造模式 开/关** | V |
| **建造模式内选建筑 1–9**（右键退出） | 1 2 3 4 5 6 7 8 9 |
| **交互 / 使用**（行军床白天小憩 20s、净化装置状态；无新键，复用 E） | E |
| 背包 / 合成 | B |
| 聊天窗（Enter 开/发送，Esc 取消） | Enter |
| AI 运维窗口（开发向） | F8 |
| 关闭面板 / 退出轮盘 / Esc 菜单（含「开发工具」子页） | Esc |

> 界面右上角另有 `[模型配置]`、`[Token 流水]` 两个按钮（鼠标点）；Esc 菜单内「开发工具」子页同样可进。

## S1 玩法要点
- **建造模式（V）**：1–9 选建筑（工作台/营火/储物箱/行军床/菌木围挡/拒马/石墙/净化装置/…以表为准），左键空地放置（红绿校验：重叠/超距=红不可摆；**渡口/栈桥 rect 内禁建红区**=红格并提示「栈桥/渡口上不能建」，优先于 12m 圈/重叠校验），可连续连摆；右键退出；**拆返 70%**（拆建筑按配方材料 70% 返还）。
- **建家引导 7 件**：工作台、营火、储物箱、菌木围挡、拒马、石墙、行军床（净化装置为长线件不计成型）。
- **受损清单**：建筑受损时 HUD 面板列条目 → 可**点击修补**（每次 8s 引导进度条、扣半料）、**上移/下移**调显示序、**一键加入追踪**；修满回满耐久。**搭子代修（M_REPAIR）**：下单后搭子走到建筑 1.5m 内 → 扣料 ×1 → hp 回满 → 回跟随。
- **夜袭预警**：入夜前 90s 预警 → 搭子播报 + 屏幕边缘**方向指示扇形**（弧宽 56°，只指方向不透视实体）+ HUD 横幅；来袭从入口生成，目标优先玩家 > 建筑。
- **守夜**：Q 轮盘第 4 扇区「守夜」→ 搭子去警戒位（未指向=营地外沿 4m，指向=指向点）。
- **小憩 / 净化**：E 交互行军床（仅白天、夜袭中不可）20s 回体力并回血；E 看净化装置状态（15 格内抑刷、圈内负面累积 ×0.5）。
- **搭子表情**：6 种 mood（平静/警觉/开心/难过/疲惫/受伤）1:1 贴图挂搭子，≥2s 冷却/抢占。
- **MAP2 世界（默认档）**：核心营地块 + 外围菌毯密林/湖沼/焦壳荒地，跨缝渡口/堤道/桥可通行（渡口矩形内不可建建筑）；锈铁矿 ×4 在新块（坐标见 `config/s1_map2.json` + `map2_connectors.json`）；夜袭入口 5 口（核心 2 + 新块 3），精英从 SE 焦壳荒地精英 marker 出生；`--map-profile=map_v1` 可切回 64×40m 回归档。

## 开局 4 步
1. 附近找树 / 石 / 草，左键采集（背包 `B` 看菌材）。
2. 合成面板做火把或营火；按 `V` 进建造模式摆营火/工作台。
3. 天黑前守夜/搭子轮盘指派守夜，盯预警扇形与夜袭横幅；建筑受损看受损清单点击修补或让搭子代修。
4. 死了看死亡面板三行（原因 / 丢失 / 建议），3 秒营地软核复活。
'@
Set-Content -LiteralPath (Join-Path $Stage "操作卡_键位.md") -Value $card -Encoding utf8

$bat = "@echo off`r`nrem Jintu S1 stage package launcher (same as double-click ashland.exe)`r`ncd /d `"%~dp0`"`r`nstart `"`" `"%~dp0ashland.exe`"`r`n"
[System.IO.File]::WriteAllText((Join-Path $Stage "启动烬土.bat"), $bat, [System.Text.Encoding]::ASCII)

$gi = @'
# WP10 阶段可玩包：大二进制（exe/pck/runtime/python/config/bridge/logs）不入 git
# 仅放行说明/脚本/校验单与已跟踪的 .gitkeep
*
!.gitignore
!.gitkeep
!README.md
!操作卡_键位.md
!启动烬土.bat
!sha256_manifest.txt
'@
Set-Content -LiteralPath (Join-Path $Stage ".gitignore") -Value $gi -Encoding utf8

# ============================================================ 8. sha256 校验单 + build_info
$shaTargets = @(
  "ashland.exe", "ashland.pck", "bridge\proc_manager.py", "config\model_providers.json",
  "python\python.exe", "runtime\llama-server.exe", "runtime\models\qwen2.5-1.5b-q4_k_m.gguf"
)
$lines = @()
foreach ($rel in $shaTargets) {
  $p = Join-Path $Stage $rel
  if (-not (Test-Path -LiteralPath $p)) { Die "sha256 目标缺件：$rel" }
  $h = (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash.ToLower()
  $lines += ("{0}  {1}" -f $h, ($rel -replace '\\', '/'))
}
$manifestPath = Join-Path $Stage "sha256_manifest.txt"
[System.IO.File]::WriteAllText($manifestPath, ($lines -join "`n") + "`n", [System.Text.Encoding]::ASCII)
Say "sha256_manifest.txt 已写入（$($lines.Count) 个文件）"

$allFiles = Get-ChildItem -LiteralPath $Stage -Recurse -File
$totalBytes = ($allFiles | Measure-Object Length -Sum).Sum
$info = [ordered]@{
  built_at = (Get-Date).ToString("yyyy-MM-dd HH:mm:ss")
  wp = "S1_CLOSE"
  stage = $Stage
  files = $allFiles.Count
  total_bytes = $totalBytes
  total_mb = [math]::Round($totalBytes / 1MB, 1)
  sizes_mb = [ordered]@{
    ashland_exe = [math]::Round((Get-Item (Join-Path $Stage "ashland.exe")).Length / 1MB, 1)
    ashland_pck = [math]::Round((Get-Item (Join-Path $Stage "ashland.pck")).Length / 1MB, 1)
    config = Dir-MB (Join-Path $Stage "config")
    runtime = Dir-MB (Join-Path $Stage "runtime")
    python = Dir-MB (Join-Path $Stage "python")
    bridge = Dir-MB (Join-Path $Stage "bridge")
  }
  python_probe = (($pv | Out-String).Trim())
  godot = (& $Godot --version 2>&1 | Select-Object -First 1)
  git_head = (& git -C $Repo rev-parse --short HEAD 2>$null)
}
[System.IO.File]::WriteAllText((Join-Path $Stage "build_info.json"), ($info | ConvertTo-Json -Depth 4), [System.Text.Encoding]::UTF8)
Say ("stage 总计：{0} 个文件，{1} MB" -f $allFiles.Count, $info.total_mb)
Say "DONE"
exit 0