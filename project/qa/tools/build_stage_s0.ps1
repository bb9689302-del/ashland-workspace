#requires -Version 7
<#
.SYNOPSIS
  WP10 阶段可玩包打包脚本（《烬土_阶段施工单_S0》§3/§4/§5）：导出 ashland.exe + pck，并组装 stage_S0 目录。

.DESCRIPTION
  产物（默认 project/build/stage_S0/）：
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
  输出目录（默认 <Repo>/project/build/stage_S0）。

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
  pwsh -File project\qa\tools\build_stage_s0.ps1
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
if ($Stage -eq "") { $Stage = Join-Path $Repo "project\build\stage_S0" }
$GodotDir = Join-Path $Repo "project\godot"
$ConfigSrc = Join-Path $Repo "project\config"
$RuntimeSrc = Join-Path $Repo "project\runtime"
$BridgeSrc = Join-Path $Repo "project\bridge\proc_manager.py"

function Say([string]$m) { Write-Host ("[build_stage_s0] " + $m) }
function Die([string]$m) { Write-Host ("[build_stage_s0][FAIL] " + $m); exit 1 }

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
# 《烬土 Jintu》S0 阶段可玩包（WP10）

> 解压即启动：把**整个文件夹**解压到任意目录（路径可含中文，建议 SSD），双击 `ashland.exe`（或 `启动烬土.bat`）。
> 不要只拷 `ashland.exe`——`ashland.pck / config / runtime / python / bridge` 必须与它同目录。

## 目录说明

| 路径 | 作用 |
|---|---|
| `ashland.exe` + `ashland.pck` | 游戏本体（Godot 4.8 Windows x64 导出；主场景 `main.tscn`，不含测试脚本） |
| `config/` | 全部数值/文本表（`s0_*.json`、`s1_*.json`、`death_panel.txt`、`action_schema.json` 等）；`model_providers.json` **不含任何 key** |
| `runtime/` | 本地模型运行时：`llama-server.exe` + 依赖 dll + `models/qwen2.5-1.5b-q4_k_m.gguf`（约 1.12 GB） |
| `python/` | 内置 Python 3.14 精简解释器（供监督进程用，**不依赖本机安装的 Python**） |
| `bridge/proc_manager.py` | 子进程监管：拉起/心跳/重拉/退出清理 llama-server（纯标准库+ctypes） |
| `logs/framework_log/` | 运行日志（`YYYY-MM-DD.jsonl`，按天轮转，只追加） |
| `sha256_manifest.txt` | 关键文件 SHA256 校验单 |
| `操作卡_键位.md` | 键位与开局 3 步 |

## 启动与依赖

1. 解压后双击 `ashland.exe`（Win10/11 x64，需 OpenGL 3.3 显卡驱动兼容；默认 1280×720 窗口）。
2. 启动会自动拉起本地 `llama-server`（首次加载模型约 1–2 分钟，期间游戏可操作，搭子转本地兜底池，属正常）。
3. 运行目录一律相对 `ashland.exe` 同目录：`config/ runtime/ bridge/ python/ logs/`——整个文件夹可任意搬移。
4. 可选环境变量：
   - `ASHLAND_PYTHON`：覆盖监督进程所用解释器（默认 `<exe同目录>/python/python.exe`）；
   - `ASHLAND_PROJECT_DIR`：覆盖运行根目录（默认 `ashland.exe` 同目录）。
5. 模型供应商：默认 `local`（本地 llama-server）。要用火山方舟（Ark）：游戏内点右上 `[模型配置]` → Provider 选 `ark` → 填 Base URL / API Key / 模型 id → 保存（Key 只写 `user://model_provider.json`，**不会**写回 `config/`、不会进日志/账本）；点 `[测试连接]` 验证。`[Token 流水]` 查看本会话/本日用量（`user://token_ledger.jsonl`）。

## 校验

```powershell
Get-FileHash .\ashland.exe -Algorithm SHA256
# 逐行对照 sha256_manifest.txt（格式：<sha256>  <相对路径>）
```

## 卸载 / 重置

- 卸载：删除整个文件夹即可。
- 存档 / 覆盖配置 / Token 账本 / 模型 Key 在 `%APPDATA%\Godot\app_userdata\` 下（`user://`）；要“全新档”可删该目录中的烬土用户数据（或仅删其 `saves` / `model_provider.json`）。

## 聊天窗（D13a）

- 按 **Enter** 打开底部输入条，输入后 **Enter** 发送、**Esc** 取消；最多 50 字；回复走搭子气泡（≤5 秒，超时走兜底池）。

## 已知事项（照实）

- 本包为 S0 阶段可玩包；G0-1 / G0-6 正式门禁（5 名陌生真人）**仍未封门**，包内只含 dev 自检档（G0-1a / G0-6a）。
- 云端 Ark 的 14 模型下拉表当前为空表（手填 model id 可用）。
- 日志 / 账本不含 API Key 与玩家正文。
'@
Set-Content -LiteralPath (Join-Path $Stage "README.md") -Value $readme -Encoding utf8

$card = @'
# 烬土 S0 · 操作卡（键位）

| 操作 | 键位 |
|---|---|
| 移动 | W A S D |
| 点击移动 / 执行（采集、交互、确认） | 鼠标左键 |
| 强制攻击 | Shift + 鼠标左键 |
| 取消（取消移动/取消动作/关面板） | 鼠标右键 |
| 锁定搭子（Tab 锁） | Tab |
| 拾取（2 m 内） | 空格 |
| 指令轮盘 | Q |
| 指向（点哪指哪） | F |
| 吹哨召回搭子（M_FOLLOW，软召回） | G |
| 快捷栏 1–8 | 1 2 3 4 5 6 7 8 |
| 背包 | B |
| 聊天窗（Enter 开/发送，Esc 取消） | Enter |
| AI 运维窗口（开发向） | F8 |
| 关闭面板 / 退出轮盘 | Esc |

> 界面右上角另有 `[模型配置]`、`[Token 流水]` 两个按钮（鼠标点）。

## 开局 3 步

1. 附近找树 / 石 / 草，左键采集（背包 `B` 看菌材）。
2. 合成面板做火把（木×1 + 菌丝/草×2）或营火（木×2 + 石×2）。
3. 天黑前点营火 / 持火把，搭子会跟着你干活；死了看死亡面板三行（原因 / 丢失 / 建议），3 秒营地软核复活。
'@
Set-Content -LiteralPath (Join-Path $Stage "操作卡_键位.md") -Value $card -Encoding utf8

$bat = "@echo off`r`nrem Jintu S0 stage package launcher (same as double-click ashland.exe)`r`ncd /d `"%~dp0`"`r`nstart `"`" `"%~dp0ashland.exe`"`r`n"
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
  wp = "WP10"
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