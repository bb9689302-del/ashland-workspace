# S2.1 桌面快捷方式：仅新建/更新 `%USERPROFILE%\Desktop\烬土 Ashland.lnk`，不碰桌面其它文件。
$ErrorActionPreference = 'Stop'
$root = 'D:\Ashland_Full_20261230'
$lnkPath = Join-Path $env:USERPROFILE 'Desktop\烬土 Ashland.lnk'
$exe = Join-Path $root 'tools\Godot\Godot_v4.8-stable_win64.exe'
$ico = Join-Path $root 'project\launcher\ashland.ico'
$workDir = Join-Path $root 'project\godot'

$shell = New-Object -ComObject WScript.Shell
$lnk = $shell.CreateShortcut($lnkPath)
$lnk.TargetPath = $exe
$lnk.Arguments = '--path "D:\Ashland_Full_20261230\project\godot" -- --tuning'
$lnk.WorkingDirectory = $workDir
if (Test-Path -LiteralPath $ico) {
    $lnk.IconLocation = "$ico,0"
} else {
    $lnk.IconLocation = ''
}
$lnk.Description = '烬土 Ashland · S2.1（全新 UI 框架 / 全局调参 F9 或右下悬浮钮）'
$lnk.WindowStyle = 1
$lnk.Save()

$readback = $shell.CreateShortcut($lnkPath)
$props = [ordered]@{
    LnkPath        = $lnkPath
    TargetPath     = $readback.TargetPath
    Arguments      = $readback.Arguments
    WorkingDirectory = $readback.WorkingDirectory
    IconLocation   = $readback.IconLocation
    Description    = $readback.Description
    WindowStyle    = $readback.WindowStyle
    IconExists     = (Test-Path -LiteralPath $ico)
}
$props | ConvertTo-Json -Depth 3
