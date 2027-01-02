@echo off
setlocal
set "APPDATA=%~dp0profiles\player"
set "RVA_UA3_TEST="
if "%~1"=="--check-cold" set "RVA_UA3_TEST=cold"
if "%~1"=="--check-warm" set "RVA_UA3_TEST=warm"
if defined RVA_UA3_TEST set "APPDATA=%~dp0profiles\acceptance"
set "LOCALAPPDATA=%APPDATA%\local"
if not exist "%LOCALAPPDATA%" mkdir "%LOCALAPPDATA%" || exit /b 2
set "RVA_FREE_DRIVE_TEST_SCENE="
if not exist "%~dp0data\ring_gps.json" goto missing
if not exist "%~dp0godot\station_trial\assets\rva_gis\pilot\rva_gps_graph.json" goto missing
cd /d "%~dp0"
set "RVA_TRAFFIC_TRIAL=1"
set "RVA_TRAFFIC_CONFIG=res://data/richmond_expanded_traffic.json"
set "RVA_TRAFFIC_DENSITY="
set "RVA_GFX_PRESET="
set "RVA_ALPHA_DEFAULT=balanced"
set "BIN=%~dp0runtime\Godot_v4.7.2-stable_win64.exe"
if not exist "%BIN%" goto missing
if not exist "%~dp0godot\station_trial\assets\rva_gis\pilot\richmond_free_drive.tscn" goto missing
"%BIN%" --path "%~dp0godot\station_trial" --rendering-method gl_compatibility --resolution 1280x720 --max-fps 60 --log-file "%APPDATA%\ua3-%RVA_UA3_TEST%.log"
exit /b %errorlevel%
:missing
echo Missing Godot or cooked city. UA3 cannot start.
pause
exit /b 1

