# S0 WP3 · 游戏进程退出 / 强杀后的孤儿清理 harness（PowerShell 7）
# 用法：pwsh -NoProfile -File project/godot/tests/wp3_exit_harness.ps1 [-RunSec 16]
# 内容：用 Godot --headless --script res://tests/wp3_game_run.gd -- --with-llm 启动真实主场景（main.gd → ProcManager.start_async）
#   1) 正常退出 ×3：run-sec 到后 quit(0) → main._exit_tree → shutdown_async（优雅 → 3 s → 强杀）→ 校验无残留
#   2) 强杀游戏进程 ×3：Stop-Process -Force 杀真实 Godot 进程（无 _exit_tree）→ 监督进程 stdin EOF → abort_all / Job Object → 校验无残留
# 每轮记录：GAME READY 行、心跳行、退出方式、退出后 llama-server 进程数、netstat -ano | findstr :<port> 输出、llama.pid 是否存在、监督进程残留数
# 结果：project/qa/gates/S0_WP3_20261221/exit_harness_runs.jsonl + 每轮 godot 日志 exit_harness_<mode>_<i>.log/.stderr.log

param(
    [int]$RunSec = 16,
    [int]$Runs = 3
)

$root = "D:\GameDev\project\ashland"
$gate = "$root\project\qa\gates\S0_WP3_20261221"
$godot = "D:\GameDev\tools\Godot\Godot_v4.8-stable_win64_console.exe"
$projectGodot = "$root\project\godot"
$pidFile = "$root\project\runtime\llama.pid"
New-Item -ItemType Directory -Force -Path $gate | Out-Null
$jsonl = "$gate\exit_harness_runs.jsonl"
if (Test-Path $jsonl) { Remove-Item $jsonl -Force }

function Get-CleanState([int]$port, [int]$llamaPid) {
    $llamaAlive = [bool](Get-Process -Id $llamaPid -ErrorAction SilentlyContinue)
    $all = @(Get-Process llama-server -ErrorAction SilentlyContinue)
    $nsAll = @(& netstat -ano | Select-String -Pattern ":$port\b")
    $nsListen = @($nsAll | Select-String -Pattern "LISTENING")
    $sup = @(Get-CimInstance Win32_Process -Filter "Name='python.exe'" | Where-Object { $_.CommandLine -like '*proc_manager.py*' })
    $supProc = @(Get-CimInstance Win32_Process -Filter "Name='pythonw.exe'" | Where-Object { $_.CommandLine -like '*proc_manager.py*' })
    return [ordered]@{
        llama_pid_alive       = $llamaAlive
        llama_server_total    = $all.Count
        netstat_cmd           = "netstat -ano | findstr :$port"
        netstat_all_lines     = @($nsAll | ForEach-Object { $_.ToString().Trim() })
        netstat_listening_cnt = $nsListen.Count
        pidfile_exists        = (Test-Path $pidFile)
        supervisor_py_cnt     = $sup.Count + $supProc.Count
    }
}

$summary = @()
foreach ($mode in @("normal", "hardkill")) {
    for ($i = 1; $i -le $Runs; $i++) {
        $rec = [ordered]@{ mode = $mode; run = $i; started_at = (Get-Date).ToString("yyyy-MM-ddTHH:mm:ss.fffZ"); run_sec = $RunSec }
        $log = "$gate\exit_harness_${mode}_$i.log"
        $err = "$gate\exit_harness_${mode}_$i.stderr.log"
        foreach ($f in @($log, $err)) { if (Test-Path $f) { Remove-Item $f -Force } }
        $p = Start-Process -FilePath $godot -ArgumentList @("--headless", "--path", $projectGodot, "--script", "res://tests/wp3_game_run.gd", "--", "--with-llm", "--run-sec=$RunSec") -PassThru -NoNewWindow -RedirectStandardOutput $log -RedirectStandardError $err
        $rec.wrapper_pid = $p.Id
        $ready = $null
        $deadline = (Get-Date).AddSeconds(75)
        while ((Get-Date) -lt $deadline) {
            Start-Sleep -Milliseconds 250
            if (Test-Path $log) {
                $m = Select-String -Path $log -Pattern "GAME READY pid=(\d+) port=(\d+) supervisor=(\d+).*godot_pid=(\d+)" -ErrorAction SilentlyContinue | Select-Object -First 1
                if ($m) { $ready = $m; break }
            }
            if ($p.HasExited) { break }
        }
        if (-not $ready) {
            $rec.status = "NO_READY"
            if (-not $p.HasExited) { try { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue } catch {} }
            $rec.log_tail = @(Get-Content $log -ErrorAction SilentlyContinue | Select-Object -Last 12)
            $summary += $rec
            ($rec | ConvertTo-Json -Depth 6 -Compress) | Add-Content -Path $jsonl -Encoding utf8
            continue
        }
        $rec.ready_line = $ready.Line.Trim()
        $llamaPid = [int]$ready.Matches[0].Groups[1].Value
        $port = [int]$ready.Matches[0].Groups[2].Value
        $gamePid = [int]$ready.Matches[0].Groups[4].Value
        $rec.llama_pid = $llamaPid
        $rec.port = $port
        $rec.game_pid = $gamePid
        $rec.before_exit = Get-CleanState $port $llamaPid
        if ($mode -eq "normal") {
            $okWait = $p.WaitForExit(90000)
            $rec.exit_waited = $okWait
            $rec.wrapper_exit_code = if ($okWait) { $p.ExitCode } else { $null }
        } else {
            # 强杀：等 2 s 让心跳/握手稳定 → 直接 TerminateProcess 杀真实 Godot 进程（模拟崩溃/任务管理器结束进程，无 _exit_tree）
            Start-Sleep -Milliseconds 2000
            $aliveMid = [bool](Get-Process -Id $gamePid -ErrorAction SilentlyContinue)
            $rec.game_alive_before_kill = $aliveMid
            try { Stop-Process -Id $gamePid -Force -ErrorAction Stop; $rec.kill_issued = $true } catch { $rec.kill_issued = $false; $rec.kill_error = $_.Exception.Message }
            try { $p.WaitForExit(15000) | Out-Null } catch {}
            $rec.wrapper_exit_code = if ($p.HasExited) { $p.ExitCode } else { $null }
        }
        Start-Sleep -Milliseconds 1500
        $rec.after_exit = Get-CleanState $port $llamaPid
        $rec.game_proc_alive_after = [bool](Get-Process -Id $gamePid -ErrorAction SilentlyContinue)
        $rec.game_log = @(Get-Content $log -ErrorAction SilentlyContinue)
        $rec.stderr_lines = @(Get-Content $err -ErrorAction SilentlyContinue)
        $a = $rec.after_exit
        $rec.clean = (-not $a.llama_pid_alive) -and ($a.llama_server_total -eq 0) -and ($a.netstat_listening_cnt -eq 0) -and (-not $a.pidfile_exists) -and ($a.supervisor_py_cnt -eq 0)
        $summary += $rec
        ($rec | ConvertTo-Json -Depth 6 -Compress) | Add-Content -Path $jsonl -Encoding utf8
        Write-Output ("[{0} #{1}] clean={2} port={3} llama_pid={4} after: alive={5} total={6} listening={7} pidfile={8} sup={9}" -f $mode, $i, $rec.clean, $port, $llamaPid, $a.llama_pid_alive, $a.llama_server_total, $a.netstat_listening_cnt, $a.pidfile_exists, $a.supervisor_py_cnt)
    }
}

$allClean = ($summary | Where-Object { $_.Contains("clean") -and $_.clean -eq $true }).Count
$total = $summary.Count
Write-Output ("== WP3 EXIT HARNESS: {0}（clean {1}/{2}）==" -f $(if ($allClean -eq $total -and $total -eq (2 * $Runs)) { "PASS" } else { "FAIL" }), $allClean, $total)
if ($allClean -ne (2 * $Runs)) { exit 1 } else { exit 0 }