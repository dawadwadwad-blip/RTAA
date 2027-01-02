@echo off
setlocal
set "APPDATA=%~dp0profiles"
if not exist "%APPDATA%" mkdir "%APPDATA%"
set "GODOT=%~dp0..\.tools\godot-4.7.2\Godot_v4.7.2-stable_win64.exe"
if not exist "%GODOT%" exit /b 2
"%GODOT%" --path "%~dp0godot\station_trial" --disable-vsync --max-fps 60 --script res://tools/riverside_start.gd -- --laptop --west %*
