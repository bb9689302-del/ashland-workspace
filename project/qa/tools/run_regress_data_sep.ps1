# S0 数据分离收口（2026-12-23）· 串行回归驱动
# 用法：
#   pwsh project/qa/tools/run_regress_data_sep.ps1                 # 回归 10 项（9 既有 + data_separation_test）
#   pwsh project/qa/tools/run_regress_data_sep.ps1 -Extra          # 10 项 + wp9_batch1/2/3（WP9 批验收脚本同轮重跑）
#   pwsh project/qa/tools/run_regress_data_sep.ps1 -Tests wp0_smoke  # 只跑单项（迭代时用）
# 证据：--evidence=project/qa/gates/S0_DATA_SEP_20261223/regress/<name>；日志并发隔离：--log-file=<ev>/framework_log.jsonl
param(
    [string[]]$Tests = @(),
    [switch]$Extra,
    [string]$Base = "D:\GameDev\project\ashland\project\qa\gates\S0_DATA_SEP_20261223\regress"
)
$ErrorActionPreference = "Continue"
$g = "D:\GameDev\tools\Godot\Godot_v4.8-stable_win64_console.exe"
$gd = "D:\GameDev\project\ashland\project\godot"
$full = $false
if ($Tests.Count -eq 0) {
    $full = $true
    $Tests = @("wp0_smoke", "wp1_input_test", "wp4_gate_test", "wp5_macro_test", "wp6_fallback_test", "wp6_5_ai_ops_test", "wp7_direct_test", "wp8_aliveness_test", "wp9a_art_test", "data_separation_test")
    if ($Extra) { $Tests += @("wp9_batch1_test", "wp9_batch2_test", "wp9_batch3_test") }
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
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $p = Start-Process -FilePath $g -ArgumentList @("--headless", "--path", $gd, "--script", "res://tests/$t.gd", "--", "--evidence=$ev", "--log-file=$logf") -PassThru -NoNewWindow -RedirectStandardOutput "$ev\out.log" -RedirectStandardError "$ev\err.log"
    $p.WaitForExit()
    $sw.Stop()
    $out = Get-Content "$ev\out.log" -Raw -ErrorAction SilentlyContinue
    $errLen = (Get-Item "$ev\err.log").Length
    $last = ($out -split "`n" | Where-Object { $_ -match "==.*(PASS|FAIL)|PASS \d+\s*/\s*FAIL" } | Select-Object -Last 1)
    if ($null -eq $last) { $last = "NO_SUMMARY_LINE" }
    $line = "$t exit=$($p.ExitCode) ms=$([int]$sw.ElapsedMilliseconds) errB=$errLen :: $($last.Trim())"
    $res = @($res | Where-Object { $_ -notmatch "^$t exit=" })
    $res += $line
    $order = @("wp0_smoke", "wp1_input_test", "wp4_gate_test", "wp5_macro_test", "wp6_fallback_test", "wp6_5_ai_ops_test", "wp7_direct_test", "wp8_aliveness_test", "wp9a_art_test", "data_separation_test", "wp9_batch1_test", "wp9_batch2_test", "wp9_batch3_test")
    $sorted = @()
    foreach ($o in $order) { foreach ($r in $res) { if ($r -match "^$o exit=") { $sorted += $r } } }
    $res = $sorted
    Set-Content -Path $resPath -Value $res -Encoding UTF8
    Write-Output $line
}