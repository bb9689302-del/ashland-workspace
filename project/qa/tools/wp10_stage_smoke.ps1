#requires -Version 7
<#
.SYNOPSIS
  WP10 验收实测 A：stage_S0 阶段可玩包（导出 exe）冷启动 ×5 + 进程清理（正常退出 ×3 + 强杀 ×3）。
.DESCRIPTION
  串行、同一时刻仅一个 ashland 实例；每次启动用 `--log-file=<evidence>\bootN_fw.jsonl` 隔离 framework_log。
  指标：
    冷启动：t_launch → 窗口出现且 Responding（t_window_ms）、t_launch → 发送 W 键后 framework_log 出现 evt=input（t_operable_ms）、
            截图（冷启动后约 2 s 与可操作后）cold_start_0N.png、无“未响应”（hang_count=0）、t_llm_ready_ms（若 60 s 内到达）。
    清理：boot1-3 正常退出（CloseMainWindow）；boot4-6 强杀（Stop-Process -Force 等价 taskkill /F）。
          每次退出后核对：ashland 退出耗时、llama-server 残留=0、stage python 监督进程残留=0、runtime/llama.pid 已清理、llama 端口已释放。
  证据输出：<OutDir>\wp10_stage_smoke.json + bootN_fw.jsonl + cold_start_0N.png
.EXAMPLE
  pwsh -File project\qa\tools\wp10_stage_smoke.ps1 -OutDir project\qa\gates\S0_WP10_20261223\G0-2a_cold_start
#>
param(
  [string]$Stage = "",
  [string]$OutDir = "",
  [int]$TotalLaunches = 6,
  [int]$ColdStartN = 5,
  [int[]]$NormalExitBoots = @(1, 2, 3),
  [int]$OperableTimeoutSec = 40,
  [int]$CleanupTimeoutSec = 20
)
$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms
Add-Type @'
using System;
using System.Runtime.InteropServices;
public class Wp10Win {
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
  [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h, uint msg, IntPtr w, IntPtr l);
  [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
  [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr h, ref POINT p);
  [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint flags, uint dx, uint dy, uint data, UIntPtr extra);
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
}
'@
try { [Wp10Win]::SetProcessDPIAware() | Out-Null } catch {}
function Send-RealClick([IntPtr]$hwnd) {
  $cr = New-Object Wp10Win+RECT
  if (-not [Wp10Win]::GetClientRect($hwnd, [ref]$cr)) { return $false }
  $pt = New-Object Wp10Win+POINT
  $pt.X = [int]($cr.R * 0.55); $pt.Y = [int]($cr.B * 0.62)
  [Wp10Win]::ClientToScreen($hwnd, [ref]$pt) | Out-Null
  [Wp10Win]::SetCursorPos($pt.X, $pt.Y) | Out-Null
  Start-Sleep -Milliseconds 60
  [Wp10Win]::mouse_event(0x0002, 0, 0, 0, [UIntPtr]::Zero)
  Start-Sleep -Milliseconds 60
  [Wp10Win]::mouse_event(0x0004, 0, 0, 0, [UIntPtr]::Zero)
  return $true
}
if ($Stage -eq "") { $Stage = (Resolve-Path (Join-Path $PSScriptRoot "..\..\build\stage_S0")).Path }
if ($OutDir -eq "") { $OutDir = (Resolve-Path (Join-Path $PSScriptRoot "..\..\..")).Path + "\project\qa\gates\S0_WP10_20261223\G0-2a_cold_start" }
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$Exe = Join-Path $Stage "ashland.exe"
$PidFile = Join-Path $Stage "runtime\llama.pid"
if (-not (Test-Path -LiteralPath $Exe)) { Write-Host "stage ashland.exe 缺失：$Exe"; exit 1 }

$StageFwd = ($Stage -replace '\\', '/')
function Get-StageProcs {
  Get-CimInstance Win32_Process -Filter "Name='ashland.exe' OR Name='llama-server.exe' OR Name='python.exe'" |
    Where-Object { $_.CommandLine -and ((($_.CommandLine -replace '\\', '/') -match [regex]::Escape($StageFwd)) -or $_.Name -eq 'ashland.exe') }
}
function Read-FwRows([string]$p) {
  $rows = @()
  if (Test-Path -LiteralPath $p) {
    try {
      $lines = Get-Content -LiteralPath $p -ErrorAction SilentlyContinue
      foreach ($ln in $lines) {
        if ($ln -and $ln.StartsWith("{")) { try { $rows += ($ln | ConvertFrom-Json) } catch {} }
      }
    } catch {}
  }
  return $rows
}
function Save-WindowShot([int]$procId, [string]$outPng) {
  $p = Get-Process -Id $procId -ErrorAction SilentlyContinue
  if (-not $p -or $p.MainWindowHandle -eq 0) { return $false }
  [Wp10Win]::ShowWindow($p.MainWindowHandle, 9) | Out-Null
  [Wp10Win]::SetForegroundWindow($p.MainWindowHandle) | Out-Null
  Start-Sleep -Milliseconds 450
  $r = New-Object Wp10Win+RECT
  [Wp10Win]::GetWindowRect($p.MainWindowHandle, [ref]$r) | Out-Null
  $w = $r.R - $r.L; $h = $r.B - $r.T
  if ($w -le 0 -or $h -le 0) { return $false }
  $bmp = New-Object System.Drawing.Bitmap $w, $h
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.CopyFromScreen($r.L, $r.T, 0, 0, (New-Object System.Drawing.Size $w, $h))
  $bmp.Save($outPng, [System.Drawing.Imaging.ImageFormat]::Png)
  $g.Dispose(); $bmp.Dispose()
  return $true
}

# 预清场：不允许残留 stage 进程
$pre = Get-StageProcs
if ($pre) { Write-Host "WARN 启动前发现残留 stage 进程，强杀："; $pre | ForEach-Object { Write-Host ("  PID=" + $_.ProcessId + " " + $_.Name); Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }; Start-Sleep -Seconds 2 }
if (Test-Path -LiteralPath $PidFile) { Remove-Item -LiteralPath $PidFile -Force -ErrorAction SilentlyContinue }

$launches = @()
for ($i = 1; $i -le $TotalLaunches; $i++) {
  $tag = "boot$i"
  $fw = Join-Path $OutDir ("{0}_fw.jsonl" -f $tag)
  $eng = Join-Path $OutDir ("{0}_engine.log" -f $tag)
  foreach ($f in @($fw, $eng)) { if (Test-Path -LiteralPath $f) { Remove-Item -LiteralPath $f -Force } }
  Write-Host "==== 启动 $tag（$(Get-Date -Format HH:mm:ss)）===="
  $t0 = [Diagnostics.Stopwatch]::StartNew()
  $proc = Start-Process -FilePath $Exe -WorkingDirectory $Stage -ArgumentList @('--log-file', $eng, '--', "--log-file=$fw") -PassThru
  $launch = [ordered]@{ launch = $i; pid = $proc.Id; t_launch = (Get-Date).ToString("HH:mm:ss.fff"); mode = $(if ($NormalExitBoots -contains $i) { "normal_exit" } else { "force_kill" }) }

  # 1) 等窗口出现且 Responding
  $tWindowMs = -1; $hangCount = 0; $title = ""
  while ($t0.Elapsed.TotalSeconds -lt $OperableTimeoutSec) {
    $pp = Get-Process -Id $proc.Id -ErrorAction SilentlyContinue
    if (-not $pp) { break }
    if (-not $pp.Responding) { $hangCount++ }
    if ($pp.MainWindowHandle -ne 0 -and $pp.MainWindowTitle -ne "") { $tWindowMs = [int]$t0.ElapsedMilliseconds; $title = $pp.MainWindowTitle; break }
    Start-Sleep -Milliseconds 100
  }
  $launch.t_window_ms = $tWindowMs
  $launch.window_title = $title

  # 2) 发送 W 键（真键鼠）直到 framework_log 出现 evt=input → 记为可操作
  $tOperableMs = -1; $tFirstShotMs = -1
  if ($tWindowMs -ge 0) {
    Start-Sleep -Milliseconds 1200
    $shot1 = Join-Path $OutDir ("cold_start_0{0}.png" -f $i)
    if ($i -le $ColdStartN) { if (Save-WindowShot $proc.Id $shot1) { $tFirstShotMs = [int]$t0.ElapsedMilliseconds } }
    $sent = 0
    while ($t0.Elapsed.TotalSeconds -lt $OperableTimeoutSec) {
      $rows = Read-FwRows $fw
      $inp = $rows | Where-Object { $_.evt -eq "input" } | Select-Object -First 1
      if ($inp) { $tOperableMs = [int]$t0.ElapsedMilliseconds; break }
      $pp = Get-Process -Id $proc.Id -ErrorAction SilentlyContinue
      if (-not $pp) { break }
      if (-not $pp.Responding) { $hangCount++ }
      [Wp10Win]::SetForegroundWindow($pp.MainWindowHandle) | Out-Null
      Start-Sleep -Milliseconds 80
      # 真鼠标左键点地图（可操作判据：framework_log 出现 evt=input 行）
      Send-RealClick $pp.MainWindowHandle | Out-Null
      try { [System.Windows.Forms.SendKeys]::SendWait("w") } catch {}
      $sent++
      Start-Sleep -Milliseconds 400
    }
    $launch.keys_sent = $sent
  }
  $launch.t_operable_ms = $tOperableMs

  # 3) 等 llm_ready（最多 60 s；仅记录，不计冷启动判据）
  $tLlmReadyMs = -1
  while ($t0.Elapsed.TotalSeconds -lt 75) {
    $rows = Read-FwRows $fw
    $rdy = $rows | Where-Object { $_.evt -eq "proc" -and $_.target -eq "llm_ready" } | Select-Object -First 1
    if ($rdy) { $tLlmReadyMs = [int]$t0.ElapsedMilliseconds; break }
    $pp = Get-Process -Id $proc.Id -ErrorAction SilentlyContinue
    if ($pp -and -not $pp.Responding) { $hangCount++ }
    Start-Sleep -Milliseconds 300
  }
  $launch.t_llm_ready_ms = $tLlmReadyMs
  $launch.hang_count = $hangCount

  # 记录子进程（监督 python / llama-server）与端口
  $pp2 = Get-Process -Id $proc.Id -ErrorAction SilentlyContinue
  $launch.responding_at_probe = $(if ($pp2) { [bool]$pp2.Responding } else { $false })
  $kids = Get-CimInstance Win32_Process | Where-Object { $_.CommandLine -and ((($_.CommandLine -replace '\\', '/') -match [regex]::Escape($StageFwd))) -and $_.Name -ne 'ashland.exe' }
  $sup = $kids | Where-Object { $_.Name -eq 'python.exe' } | Select-Object -First 1
  $llama = $kids | Where-Object { $_.Name -eq 'llama-server.exe' } | Select-Object -First 1
  $launch.supervisor_cmd = $(if ($sup) { $sup.CommandLine } else { "" })
  $launch.llama_pid = $(if ($llama) { [int]$llama.ProcessId } else { 0 })
  $launch.llama_cmd = $(if ($llama) { $llama.CommandLine } else { "" })
  $port = 0
  if ($llama) {
    $c = Get-NetTCPConnection -OwningProcess $llama.ProcessId -State Listen -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($c) { $port = [int]$c.LocalPort }
  }
  $launch.llama_port = $port
  $launch.pidfile_exists_before_exit = (Test-Path -LiteralPath $PidFile)

  # 第二张截图（可操作后）
  if ($i -le $ColdStartN -and $tOperableMs -ge 0) {
    $shot2 = Join-Path $OutDir ("cold_start_0{0}_operable.png" -f $i)
    Save-WindowShot $proc.Id $shot2 | Out-Null
  }

  # 4) 退出路径
  $tx = [Diagnostics.Stopwatch]::StartNew()
  if ($NormalExitBoots -contains $i) {
    $cok = $proc.CloseMainWindow()
    $launch.close_main_window_ok = $cok
    $exited = $proc.WaitForExit(15000)
    $launch.exe_exit_ms = [int]$tx.ElapsedMilliseconds
    $launch.exe_exited = $exited
  } else {
    Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue
    $exited = $proc.WaitForExit(8000)
    $launch.exe_exit_ms = [int]$tx.ElapsedMilliseconds
    $launch.force_killed = $true
    $launch.exe_exited = $exited
  }
  # 5) 清理核对：轮询直到 llama-server/监督 python 消失
  $cleanMs = -1
  while ($tx.Elapsed.TotalSeconds -lt $CleanupTimeoutSec) {
    $left = @(Get-StageProcs)
    $llamaLeft = @($left | Where-Object { $_.Name -eq 'llama-server.exe' })
    $supLeft = @($left | Where-Object { $_.Name -eq 'python.exe' })
    if ($llamaLeft.Count -eq 0 -and $supLeft.Count -eq 0) { $cleanMs = [int]$tx.ElapsedMilliseconds; break }
    Start-Sleep -Milliseconds 200
  }
  $leftEnd = @(Get-StageProcs)
  $launch.cleanup_ms = $cleanMs
  $launch.residual_llama = @($leftEnd | Where-Object { $_.Name -eq 'llama-server.exe' }).Count
  $launch.residual_python = @($leftEnd | Where-Object { $_.Name -eq 'python.exe' }).Count
  $launch.residual_ashland = @($leftEnd | Where-Object { $_.Name -eq 'ashland.exe' }).Count
  $launch.pidfile_exists_after_exit = (Test-Path -LiteralPath $PidFile)
  $portStill = $false
  if ($port -gt 0) {
    $conn = Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction SilentlyContinue
    $portStill = ($null -ne $conn)
  }
  $launch.port_released = $(if ($port -gt 0) { -not $portStill } else { $true })
  $rowsEnd = Read-FwRows $fw
  $launch.fw_lines = $rowsEnd.Count
  $launch.fw_evt_counts = (($rowsEnd | Group-Object evt | ForEach-Object { "$($_.Name)=$($_.Count)" }) -join ",")
  $launch.t_total_ms = [int]$t0.ElapsedMilliseconds
  $launches += $launch
  Write-Host ("  $tag => window={0}ms operable={1}ms llm_ready={2}ms hang={3} exit={4}ms cleanup={5}ms residual(llama/python/ashland)={6}/{7}/{8} pidfile_after={9} port_released={10}" -f `
      $launch.t_window_ms, $launch.t_operable_ms, $launch.t_llm_ready_ms, $launch.hang_count, $launch.exe_exit_ms, $launch.cleanup_ms, `
      $launch.residual_llama, $launch.residual_python, $launch.residual_ashland, $launch.pidfile_exists_after_exit, $launch.port_released)
  Start-Sleep -Milliseconds 800
}

# ============================================================ 汇总判定
$cold = @($launches | Where-Object { $_.launch -le $ColdStartN })
$normal = @($launches | Where-Object { $_.mode -eq "normal_exit" })
$force = @($launches | Where-Object { $_.mode -eq "force_kill" })
$summary = [ordered]@{
  test = "wp10_stage_smoke"
  stage = $Stage
  finished_at = (Get-Date).ToString("yyyy-MM-dd HH:mm:ss")
  cold_start_n = $ColdStartN
  normal_exit_n = $normal.Count
  force_kill_n = $force.Count
  checks = [ordered]@{
    cold_all_window = (@($cold | Where-Object { $_.t_window_ms -lt 0 }).Count -eq 0)
    cold_all_operable_le_40000 = (@($cold | Where-Object { $_.t_operable_ms -lt 0 -or $_.t_operable_ms -gt 40000 }).Count -eq 0)
    cold_no_hang = (@($cold | Where-Object { $_.hang_count -gt 0 }).Count -eq 0)
    cold_all_responding = (@($cold | Where-Object { -not $_.responding_at_probe }).Count -eq 0)
    cold_window_title_ok = (@($cold | Where-Object { $_.window_title -notmatch '烬土' }).Count -eq 0)
    cold_subproc_from_stage = (@($cold | Where-Object { $_.supervisor_cmd -notmatch 'stage_S0' -or $_.llama_cmd -notmatch 'stage_S0' }).Count -eq 0)
    normal_all_clean = (@($normal | Where-Object { $_.residual_llama -ne 0 -or $_.residual_python -ne 0 -or $_.pidfile_exists_after_exit -or -not $_.port_released }).Count -eq 0)
    force_all_clean = (@($force | Where-Object { $_.residual_llama -ne 0 -or $_.residual_python -ne 0 -or $_.pidfile_exists_after_exit -or -not $_.port_released }).Count -eq 0)
  }
  cold_start_ms = @($cold | ForEach-Object { $_.t_operable_ms })
  cold_window_ms = @($cold | ForEach-Object { $_.t_window_ms })
  llm_ready_ms = @($launches | ForEach-Object { $_.t_llm_ready_ms })
  launches = $launches
}
$outJson = Join-Path $OutDir "wp10_stage_smoke.json"
[System.IO.File]::WriteAllText($outJson, ($summary | ConvertTo-Json -Depth 6), [System.Text.Encoding]::UTF8)
Write-Host "---- SUMMARY ----"
$summary.checks.GetEnumerator() | ForEach-Object { Write-Host ("  {0} = {1}" -f $_.Key, $_.Value) }
Write-Host ("evidence: " + $outJson)
$allOk = ($summary.checks.Values -notcontains $false)
if ($allOk) { exit 0 } else { exit 1 }