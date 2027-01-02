@echo off
rem 烬土 Ashland S2.1 兜底手工入口（新主场景 s2_app.tscn）；--tuning 打开调试调参抽屉。
set ROOT=D:\Ashland_Full_20261230
start "" "%ROOT%\tools\Godot\Godot_v4.8-stable_win64.exe" --path "%ROOT%\project\godot" -- --tuning
