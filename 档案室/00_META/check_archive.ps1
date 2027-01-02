# 档案室自检（2026-12-24 更新；路径无关：以本脚本所在 00_META 的上级为档案室根）
$ErrorActionPreference = 'SilentlyContinue'
$root = Split-Path -Parent $PSScriptRoot

Write-Output "== 0. 根 =="
Write-Output "  $root"

Write-Output "== 1. 撞号（01_定稿规则 顶层 .md 的 id 重复） =="
$ids = @{}
Get-ChildItem (Join-Path $root '01_定稿规则') -File -Filter *.md | ForEach-Object {
  $head = (Get-Content $_.FullName -Encoding UTF8 -TotalCount 12) -join "`n"
  if ($head -match '(?m)^id:\s*(\S+)') { $id = $Matches[1]; if ($ids.ContainsKey($id)) { Write-Output "  DUP $id : $($ids[$id]) / $($_.Name)" } else { $ids[$id] = $_.Name } }
}
Write-Output "  判据层 id 共 $($ids.Count) 个"

Write-Output "== 2. front-matter 检查（01_定稿规则 顶层） =="
$miss = Get-ChildItem (Join-Path $root '01_定稿规则') -File -Filter *.md | Where-Object { -not ((Get-Content $_.FullName -Encoding UTF8 -TotalCount 1) -match '^---\s*$') }
if ($miss) { $miss | ForEach-Object { Write-Output "  MISSING: $($_.Name)" } } else { Write-Output "  全部有 front-matter" }

Write-Output "== 3. 断链检查（superseded_by 指向的 LAW id 是否存在） =="
$allIds = @{}
Get-ChildItem (Join-Path $root '01_定稿规则') -File -Filter *.md | ForEach-Object { $h = (Get-Content $_.FullName -Encoding UTF8 -TotalCount 12) -join "`n"; if ($h -match '(?m)^id:\s*(\S+)') { $allIds[$Matches[1]] = 1 } }
$broken = 0
Get-ChildItem (Join-Path $root '01_定稿规则') -File -Filter *.md | ForEach-Object {
  $h = (Get-Content $_.FullName -Encoding UTF8 -TotalCount 12) -join "`n"
  if ($h -match '(?m)^superseded_by:\s*(LAW-[A-Za-z0-9\-]+)') { if (-not $allIds.ContainsKey($Matches[1])) { $broken++; Write-Output "  BROKEN $($Matches[1]) ($($_.Name))" } }
}
if ($broken -eq 0) { Write-Output "  无断链" }

Write-Output "== 4. 过期检查：00_INDEX vs 最新复核单 =="
$idx = (Get-Item (Join-Path $root '00_INDEX.md')).LastWriteTime
$revs = @()
$revs += Get-ChildItem (Join-Path $root '30_WORK') -Recurse -File -Filter 'R-*.md' -ErrorAction SilentlyContinue
$revs += Get-ChildItem (Join-Path $root '04_审计') -File -Filter '*复核单*' -ErrorAction SilentlyContinue
$latest = $revs | Sort-Object LastWriteTime -Descending | Select-Object -First 1
Write-Output "  00_INDEX 改于 $($idx.ToString('MM-dd HH:mm')); 最新复核单 $($latest.Name) $($latest.LastWriteTime.ToString('MM-dd HH:mm'))"
if ($latest.LastWriteTime -gt $idx) { Write-Output "  (提示) 有复核单比 INDEX 新，记得更新 00_INDEX 当前状态" }

Write-Output "== 5. 容量检查（活跃目录顶层 >30；冻结/归档目录豁免） =="
Get-ChildItem $root -Directory | Where-Object { $_.Name -notin @('04_审计','80_ARCHIVE','90_大肥鱼_独立记忆') } | ForEach-Object {
  $n = (Get-ChildItem $_.FullName -File | Measure-Object).Count
  if ($n -gt 30) { Write-Output "  OVER $n : $($_.Name)" }
}
Write-Output "  done"
Write-Output "== 6. 判据层纯净度（draft 不在判据层） =="
Get-ChildItem (Join-Path $root '01_定稿规则') -File -Filter *.md | ForEach-Object {
  $head = (Get-Content $_.FullName -Encoding UTF8 -TotalCount 14) -join "`n"
  if ($head -match '(?m)^status:\s*draft') { Write-Output "  DRAFT $($_.Name)" }
  if ($head -match '(?m)^status:\s*active' -and $head -match '(?m)^stage:\s*S0\s*$') { Write-Output "  OLD-STAGE S0 ACTIVE $($_.Name)" }
}

Write-Output "== 7. 待审区（旧外部资料不应滞留） =="
$pz = Get-ChildItem (Join-Path $root '10_待审区') -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -notmatch '^(README|_TEMPLATE)' }
if ($pz) { $pz | ForEach-Object { Write-Output "  PENDING $($_.Name)" } } else { Write-Output "  空" }

Write-Output "== 8. 同主题当前 active 文档（人工确认只留最新版） =="
Get-ChildItem (Join-Path $root '01_定稿规则') -File -Filter *.md | ForEach-Object {
  $head = (Get-Content $_.FullName -Encoding UTF8 -TotalCount 14) -join "`n"
  if ($head -match '(?m)^status:\s*active') { Write-Output "  ACTIVE $($_.Name)" }
}

Write-Output "== 9. 临时代码标记（HACK-WORKAROUND，LAW-1702） =="
$proj = Join-Path (Split-Path $root -Parent) 'project\godot'
if (Test-Path $proj) {
  $hits = Get-ChildItem $proj -Recurse -File -Include '*.gd','*.gdshader','*.cfg' -ErrorAction SilentlyContinue | Select-String -Pattern 'HACK-WORKAROUND' -SimpleMatch -ErrorAction SilentlyContinue
  if ($hits) { $hits | ForEach-Object { Write-Output "  HACK $($_.Path.Substring($proj.Length+1)):$($_.LineNumber)" } } else { Write-Output "  0 处（当前代码无临时补丁标记）" }
} else { Write-Output "  (no project/godot)" }
