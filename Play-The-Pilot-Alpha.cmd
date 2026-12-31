@echo off
setlocal
cd /d "%~dp0"
set "RVA_TRAFFIC_TRIAL=1"
set "RVA_TRAFFIC_CONFIG=res://data/richmond_expanded_traffic.json"
set "RVA_TRAFFIC_DENSITY="
set "RVA_GFX_PRESET="
set "RVA_ALPHA_DEFAULT=balanced"
set "BIN=%~dp0..\.tools\godot-4.7.2\Godot_v4.7.2-stable_win64.exe"
if not exist "%BIN%" goto missing
if not exist "%~dp0godot\station_trial\assets\rva_gis\pilot\richmond_free_drive.tscn" goto missing
start "" "%BIN%" --path "%~dp0godot\station_trial" --rendering-method gl_compatibility --resolution 1280x720 --max-fps 60
exit /b 0
:missing
echo Missing Godot or cooked city. See ALPHA-GUIDE.md for the rebuild procedure.
pause
exit /b 1
