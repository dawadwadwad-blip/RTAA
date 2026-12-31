@echo off
setlocal
cd /d "%~dp0"
set "RVA_TRAFFIC_TRIAL=1"
set "RVA_TRAFFIC_CONFIG=res://data/richmond_expanded_traffic.json"
set "RVA_TRAFFIC_DENSITY="
set "RVA_GFX_PRESET="
set "RVA_ALPHA_DEFAULT=balanced"
set "BIN=%~dp0..\Pilot-Alpha-Windows\The-Pilot-Alpha.exe"
if not exist "%BIN%" goto missing
if not exist "%~dp0..\Pilot-Alpha-Windows\The-Pilot-Alpha.pck" goto missing
start "" /D "%~dp0..\Pilot-Alpha-Windows" "%BIN%" --rendering-method gl_compatibility --resolution 1280x720 --max-fps 60
exit /b 0
:missing
echo Missing Pilot Alpha package. See ALPHA-GUIDE.md for the rebuild procedure.
pause
exit /b 1
