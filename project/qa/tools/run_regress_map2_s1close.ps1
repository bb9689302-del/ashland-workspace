# MAP2 S1-CLOSE（2026-12-23）· 串行回归驱动（同一时刻只跑一个 godot；证据只写 S1_CLOSE_20261223/map2/regress/）
# 用法：
#   pwsh project/qa/tools/run_regress_map2_s1close.ps1
#   pwsh project/qa/tools/run_regress_map2_s1close.ps1 -Tests @('map1_walk_test')
# 说明：map1_* 五套 + s1_world_test 传 --map-profile=map_v1（历史冻结档语义不变）；
#       map1_profile_test 自检默认 fixture_wp9，不传强制档；s1_base/s1_wire 走默认档。
param(
    [string[]]$Tests = @(),
    [string]$Base = "D:\GameDev\project\ashland\project\qa\gates\S1_CLOSE_20261223\map2\regress"
)
$ErrorActionPreference = "Continue"
$g = "D:\GameDev\tools\Godot\Godot_v4.8-stable_win64_console.exe"
$gd = "D:\GameDev\project\ashland\project\godot"
$mapProfile = @("map1_walk_test", "map1_camera_test", "map1_threat_test", "map1_spawn_test", "map1_click_align_test", "s1_world_test")
$defaultList = @("map1_profile_test", "map1_walk_test", "map1_camera_test", "map1_threat_test", "map1_spawn_test", "map1_click_align_test", "s1_world_test", "s1_base_test", "s1_wire_test")
if ($Tests.Count -eq 0) { $Tests = $defaultList }
New-Item -ItemType Directory -Force -Path $Base | Out-Null
$resPath = Join-Path $Base "_regress_result.txt"
$res = @()
foreach ($t in $Tests) {
    $ev = Join-Path $Base $t
    New-Item -ItemType Directory -Force -Path $ev | Out-Null
    $extra = @()
    if ($mapProfile -contains $t) { $extra = @("--map-profile=map_v1") }
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $p = Start-Process -FilePath $g -ArgumentList (@("--headless", "--path", $gd, "--script", "res://tests/$t.gd", "--", "--evidence=$ev") + $extra) -PassThru -NoNewWindow -RedirectStandardOutput "$ev\out.log" -RedirectStandardError "$ev\err.log"
    $done = $p.WaitForExit(150000)
    if (-not $done) { $p.Kill() }
    $sw.Stop()
    $out = Get-Content "$ev\out.log" -Raw -ErrorAction SilentlyContinue
    $errLen = (Get-Item "$ev\err.log" -ErrorAction SilentlyContinue).Length
    $last = ($out -split "`n" | Where-Object { $_ -match "==.*(PASS|FAIL)|PASS \d+\s*/\s*FAIL" } | Select-Object -Last 1)
    if ($null -eq $last) { $last = "NO_SUMMARY_LINE" }
    $line = "$t exit=$($p.ExitCode) ms=$([int]$sw.ElapsedMilliseconds) errB=$errLen :: $($last.Trim())"
    $res += $line
    Set-Content -Path $resPath -Value $res -Encoding UTF8
    Write-Output $line
}
