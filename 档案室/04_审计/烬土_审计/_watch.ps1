$baseline = Get-Date
$end = $baseline.AddMinutes(80)
$repoPaths = @('D:\GameDev\project\ashland\handoff','D:\GameDev\project\ashland\project\config')
$exclude = 'S0_WP4_20261222_d5_reviewer|host_loaded_fix_withload|S0_WP5_20261222|S0_WP6_20261222|S0_WP6_5_20261222|\\\.godot\\|\\\.git\\'
"WATCH3 start " + $baseline.ToString('HH:mm:ss')
while ((Get-Date) -lt $end) {
  $found = @()
  foreach ($p in $repoPaths) {
    $found += Get-ChildItem $p -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -gt $baseline -and $_.FullName -notmatch $exclude }
  }
  $found += Get-ChildItem 'C:\Users\86182\Desktop\档案室\01_定稿规则' -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -gt $baseline }
  $found += Get-ChildItem 'C:\Users\86182\Desktop\档案室\04_审计' -File -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -gt $baseline -and $_.Name -match '回执' }
  if ($found.Count -gt 0) {
    "CHANGED at " + (Get-Date).ToString('HH:mm:ss')
    $found | Sort-Object LastWriteTime -Descending | Select-Object -First 15 | ForEach-Object { "  " + $_.LastWriteTime.ToString('HH:mm:ss') + "  " + $_.FullName }
    exit 0
  }
  Start-Sleep -Seconds 20
}
"NO CHANGE in 80 minutes"




