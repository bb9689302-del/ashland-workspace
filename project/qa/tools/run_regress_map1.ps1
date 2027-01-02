# MAP1 有限地图（2026-12-23）· 串行回归驱动（同一时刻只跑一个 godot；证据只写 S0_MAP1_20261223/）
# 用法：
#   pwsh project/qa/tools/run_regress_map1.ps1                  # 全量：fixture 15 套（含 s0_no_memory_gate_test）+ map1_* 6 套（含 map1_threat_test）= 21 项
#   pwsh project/qa/tools/run_regress_map1.ps1 -FixtureOnly     # 只跑 fixture 15 套（旧 14 套 + H2 记忆层门禁）
#   pwsh project/qa/tools/run_regress_map1.ps1 -MapOnly         # 只跑 map1_* 6 套（含 map1_profile_test / map1_threat_test）
#   pwsh project/qa/tools/run_regress_map1.ps1 -Tests @('map1_camera_test','map1_walk_test')   # 迭代用
# 说明：fixture 14 套 = 不传 map-profile → --script 默认落 fixture_wp9 冻结档；map1_* 套件由脚本内部 set_map_profile("map_v1")
#       或传 `--map-profile=map_v1`（这里统一给 map1_* 追加 `--map-profile=map_v1`）。
param(
    [string[]]$Tests = @(),
    [switch]$FixtureOnly,
    [switch]$MapOnly,
    [string]$Base = "D:\GameDev\project\ashland\project\qa\gates\S0_MAP1_20261223\regress"
)
$ErrorActionPreference = "Continue"
$g = "D:\GameDev\tools\Godot\Godot_v4.8-stable_win64_console.exe"
$gd = "D:\GameDev\project\ashland\project\godot"
$fixtureList = @("wp0_smoke", "wp1_input_test", "wp4_gate_test", "wp5_macro_test", "wp6_fallback_test", "wp6_5_ai_ops_test", "wp7_direct_test", "wp8_aliveness_test", "wp9a_art_test", "data_separation_test", "s0_partner_behavior_test", "wp9_batch1_test", "wp9_batch2_test", "wp9_batch3_test", "s0_no_memory_gate_test")
$mapList = @("map1_profile_test", "map1_camera_test", "map1_click_align_test", "map1_walk_test", "map1_spawn_test", "map1_threat_test")
$full = $false
if ($Tests.Count -eq 0) {
    $full = $true
    if ($FixtureOnly) { $Tests = $fixtureList }
    elseif ($MapOnly) { $Tests = $mapList }
    else { $Tests = $fixtureList + $mapList }
}
New-Item -ItemType Directory -Force -Path $Base | Out-Null
$resPath = Join-Path $Base "_regress_result.txt"
$res = @()
if ((Test-Path $resPath) -and (-not $full)) { $res = @(Get-Content $resPath -Encoding UTF8) }
foreach ($t in $Tests) {
    $ev = Join-Path $Base $t
    New-Item -ItemType Directory -Force -Path $ev | Out-Null
    $logf = Join-Path $ev "framework_log.jsonl"
    if (Test-Path $logf) { Remove-Item $logf -Force }
    $extra = @()
    # map1_profile_test 自检「--script 默认落 fixture_wp9」→ 不传强制档；其余 map1_* 传 --map-profile=map_v1
    if ($t -like "map1_*" -and $t -ne "map1_profile_test") { $extra = @("--map-profile=map_v1") }
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $p = Start-Process -FilePath $g -ArgumentList (@("--headless", "--path", $gd, "--script", "res://tests/$t.gd", "--", "--evidence=$ev", "--log-file=$logf") + $extra) -PassThru -NoNewWindow -RedirectStandardOutput "$ev\out.log" -RedirectStandardError "$ev\err.log"
    $p.WaitForExit()
    $sw.Stop()
    $out = Get-Content "$ev\out.log" -Raw -ErrorAction SilentlyContinue
    $errLen = (Get-Item "$ev\err.log").Length
    $last = ($out -split "`n" | Where-Object { $_ -match "==.*(PASS|FAIL)|PASS \d+\s*/\s*FAIL" } | Select-Object -Last 1)
    if ($null -eq $last) { $last = "NO_SUMMARY_LINE" }
    $line = "$t exit=$($p.ExitCode) ms=$([int]$sw.ElapsedMilliseconds) errB=$errLen :: $($last.Trim())"
    $res = @($res | Where-Object { $_ -notmatch "^$t exit=" })
    $res += $line
    $order = $fixtureList + $mapList
    $sorted = @()
    foreach ($o in $order) { foreach ($r in $res) { if ($r -match "^$o exit=") { $sorted += $r } } }
    $res = $sorted
    Set-Content -Path $resPath -Value $res -Encoding UTF8
    Write-Output $line
}