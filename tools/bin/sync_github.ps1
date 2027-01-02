<#
  烬土 Ashland · 版本保险柜同步脚本（LAW-1801）
  用法：
    .\sync_github.ps1 -Message "验收内容一句话" -Tag "v20270102_s2.1_step1_ui"
    .\sync_github.ps1                      # 自动生成提交信息，不打 tag
  行为：
    add -A → 拦截 >90MB 单文件 → commit（在远端历史之上，绝不 force-push）→ push origin main → 打 tag 并推送
    无改动且未指定 tag 时直接跳过，退出码 0
#>
param(
  [string]$Message = '',
  [string]$Tag = '',
  [string]$RepoRoot = 'D:\Ashland_Full_20261230'
)

$ErrorActionPreference = 'Stop'
$env:GIT_TERMINAL_PROMPT = '0'
Set-Location -LiteralPath $RepoRoot

if (-not (Test-Path -LiteralPath (Join-Path $RepoRoot '.git'))) { throw "不是 git 仓库：$RepoRoot" }

# 1. 暂存
git add -A
$staged = git diff --cached --name-only
if (-not $staged) {
  Write-Host "[skip] 无改动，未提交。$([DateTime]::Now.ToString('yyyy-MM-dd HH:mm'))"
  if ($Tag) { Write-Host "[warn] 指定了 tag 但没有新提交，未打 tag。" }
  exit 0
}

# 2. 大文件拦截（GitHub 单文件 100MB 硬限，留 10MB 余量）
$big = @()
foreach ($f in $staged) {
  $p = Join-Path $RepoRoot $f
  if (Test-Path -LiteralPath $p -PathType Leaf) {
    if ((Get-Item -LiteralPath $p -Force).Length -gt 90MB) { $big += $f }
  }
}
if ($big.Count -gt 0) {
  Write-Host "[abort] 以下文件超过 90MB，禁止入库，请加进 .gitignore 或改走 LFS："
  $big | ForEach-Object { Write-Host "  $_" }
  git reset -q
  exit 2
}

# 3. 提交
if (-not $Message) { $Message = "sync: 工作区同步 $([DateTime]::Now.ToString('yyyy-MM-dd HH:mm'))" }
git commit -q -m $Message
$sha = git rev-parse --short HEAD

# 4. 推送（历史保留，永不 force）
git push origin main
if ($LASTEXITCODE -ne 0) { throw "push 失败，检查网络与凭据（git credential fill）" }

# 5. 版本锚点
if ($Tag) {
  git tag -f $Tag HEAD
  git push -f origin $Tag
}

Write-Host "[done] commit=$sha  files=$($staged.Count)  tag=$($Tag -replace '^$','(none)')"
Write-Host "[rollback] git checkout $sha"
