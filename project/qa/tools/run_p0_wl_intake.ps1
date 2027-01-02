#requires -Version 7.0
<#
P0 接入豆包 wl 48x24 8-kinds 地表工艺样 — 一键校验/安装/最小测试/实拍/manifest
用法（在任意目录）：
  pwsh -File project\qa\tools\run_p0_wl_intake.ps1 -Src <wl_8kinds.png> -CheckOnly   # 仅校验（不动仓）
  pwsh -File project\qa\tools\run_p0_wl_intake.ps1 -Src <wl_8kinds.png>              # 校验+安装+回归+实拍+manifest
可选：-OutDir <证据目录，默认 project\qa\gates\T-094_20261230>
说明：
  1) 只替换 res://assets/jintu/tiles/iso/iso_wl_ground.png 并改 s2_tiles.json 的 eco_wl 字段；
     顶层 art_status 保持 temp_pipeline_only（iso_render_test B9 仍绿），oa/mu 不动、逻辑不动。
  2) reimport 仅针对 iso_wl_ground.png 同路径 PNG；--import 会顺带把 t086 5 件补 .import 并激活
     dirs8（当前 E1 实际是旧 sheets 回退），本脚本在 import 后自动清掉未跟踪的 t086/*.import，
     保持角色外观与 E1 一致；如要正式启用 t086 请走 P2 单独验收。
  3) 回滚：git checkout -- project/godot/assets/jintu/tiles/iso/iso_wl_ground.png project/config/s2_tiles.json
#>
param(
  [Parameter(Mandatory = $true)][string]$Src,
  [switch]$CheckOnly,
  [string]$OutDir = "",
  [string]$Godot = "D:\GameDev\tools\Godot\Godot_v4.8-stable_win64_console.exe",
  [string]$Python = "C:\Users\86182\AppData\Local\Programs\Python\Python314\python.exe"
)
$ErrorActionPreference = "Stop"
$root = (Resolve-Path (Join-Path $PSScriptRoot "..\..\..")).Path
$godotDir = Join-Path $root "project\godot"
if ([string]::IsNullOrWhiteSpace($OutDir)) { $OutDir = Join-Path $root "project\qa\gates\T-094_20261230" }
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$srcFull = (Resolve-Path -LiteralPath $Src).Path
$report = Join-Path $OutDir "wl_intake_report.json"
$toolPy = Join-Path $PSScriptRoot "p0_wl_intake.py"

function Fail([string]$msg) { Write-Host "FAIL: $msg"; exit 2 }

# 1) 校验
& $Python $toolPy --src $srcFull --mode check --report $report
if ($LASTEXITCODE -ne 0) { Fail "wl 样校验未通过（见 $report）" }
if ($CheckOnly) { Write-Host "PASS check-only: $srcFull（未改仓）"; exit 0 }

# 2) 安装（备份 s2_tiles 快照 -> 覆盖 PNG -> 补丁 eco_wl）
$snap = Join-Path $OutDir "s2_tiles_before_intake.json"
if (-not (Test-Path $snap)) { Copy-Item (Join-Path $root "project\config\s2_tiles.json") $snap }
& $Python $toolPy --src $srcFull --mode install --report $report
if ($LASTEXITCODE -ne 0) { Fail "wl 样安装失败（已回滚读取 $report）" }

# 3) 仅重导该图（并清理 --import 副作用）
& $Godot --headless --path $godotDir --import 2>&1 | Out-Null
# 3a) 清未跟踪的 t086/*.import（保持 dirs8 仍停用；P2 另行启用）
Get-ChildItem (Join-Path $godotDir "assets\jintu\t086") -Filter *.import -ErrorAction SilentlyContinue | ForEach-Object {
  $rel = $_.FullName.Substring($root.Length + 1)
  $tracked = (git -C $root ls-files -- $rel) 2>$null
  if (-not $tracked) { Remove-Item -LiteralPath $_.FullName -Force }
}
# 3b) 回退被 --import 改写的已跟踪 *.import；删除 --import 新生的未跟踪 *.uid
$porc = git -C $root status --porcelain -- project/godot
foreach ($line in $porc) {
  if ($line.Length -lt 4) { continue }
  $st = $line.Substring(0, 2); $rel = $line.Substring(3).Trim().Trim('"')
  if ($st -match '^\s?M' -and $rel.EndsWith(".import")) { git -C $root checkout -- $rel }
  elseif ($st -eq "??" -and $rel.EndsWith(".uid")) {
    $p = Join-Path $root $rel
    if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Force }
  }
}

# 4) 最小回归：iso_render_test（74/0 基线）
& $Godot --headless --path $godotDir --script res://tests/iso_render_test.gd -- "--evidence=$OutDir"
$evTest = Join-Path $OutDir "iso_render_test.json"
if (-not (Test-Path $evTest)) { Fail "iso_render_test 未产出证据 $evTest" }
$tj = Get-Content $evTest -Raw -Encoding UTF8 | ConvertFrom-Json
if ([int]$tj.fails -ne 0) { Fail "iso_render_test fails=$($tj.fails)（见 $evTest）" }

# 5) 窗口实拍一屏 + 近景（复用 T-093 e1_iso_capture.gd）
$shot = Join-Path $OutDir "p0_wl_spawn_1280x720.png"
$shotJson = Join-Path $OutDir "p0_wl_capture.json"
& $Godot --path $godotDir --rendering-method gl_compatibility --resolution 1280x720 `
  --script (Join-Path $root "project\qa\tools\e1_iso_capture.gd") -- "--out=$shot" "--json=$shotJson" 2>&1 | Out-Null
$close = Join-Path $OutDir "p0_wl_spawn_1280x720_closeup.png"
if (-not (Test-Path $shot)) { Fail "实拍未产出 $shot" }

# 6) manifest
$files = @(
  $report, (Join-Path $root "project\godot\assets\jintu\tiles\iso\iso_wl_ground.png"),
  (Join-Path $root "project\config\s2_tiles.json"), $evTest, $shot, $close, $shotJson
) | Where-Object { Test-Path -LiteralPath $_ }
$entries = @()
foreach ($f in $files) {
  $fi = Get-Item -LiteralPath $f
  $entries += [ordered]@{
    path = $fi.FullName.Substring($root.Length + 1)
    bytes = $fi.Length
    sha256 = (Get-FileHash -LiteralPath $f -Algorithm SHA256).Hash.ToLower()
  }
}
$manifest = [ordered]@{
  task = "T-091 P0 wl 48x24 8-kinds intake (T-094 2026-12-30)"
  created_at = (Get-Date).ToString("yyyy-MM-dd HH:mm:ss")
  src = $srcFull
  intake_passed = $true
  iso_render_test = [ordered]@{ passes = [int]$tj.passes; fails = [int]$tj.fails }
  shot_ok = (Test-Path $shot)
  files = $entries
}
$mf = Join-Path $OutDir "p0_wl_intake_manifest.json"
$manifest | ConvertTo-Json -Depth 6 | Set-Content -Encoding UTF8 $mf
Write-Host "PASS intake: $srcFull"
Write-Host "EVIDENCE: $OutDir"
Write-Host "MANIFEST: $mf"
Write-Host "NEXT: 大肥鱼/大肥鱼合并 public 与重建 stage 后再实机；P1 之前不继续铺 oa/mu。"