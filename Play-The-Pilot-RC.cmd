@echo off
setlocal
REM Single playable Release Candidate launcher for The Pilot (rc/the-pilot-20261230)
REM Verifies the intended expanded Richmond map generation before launching.

set "ENGINE=%~dp0..\.tools\godot-4.7.2\Godot_v4.7.2-stable_win64.exe"
set "PROJECT=%~dp0..\RTAA-EastMain\godot\station_trial"
if exist "%~dp0godot\station_trial\assets\rva_gis\pilot\richmond_free_drive.tscn" (
  set "PROJECT=%~dp0godot\station_trial"
)
set "SCENE=%PROJECT%\assets\rva_gis\pilot\richmond_free_drive.tscn"
set "EXPECTED_GEN=free_drive_df2bf7c6e1022e20"

if not exist "%ENGINE%" (
  echo [ERROR] Missing Godot 4.7.2 at "%ENGINE%"
  pause
  exit /b 1
)
if not exist "%SCENE%" (
  echo [ERROR] Missing cooked expanded map scene at "%SCENE%"
  pause
  exit /b 1
)

findstr /C:"%EXPECTED_GEN%" "%SCENE%" >nul
if errorlevel 1 (
  echo [ERROR] Scene does not match expected expanded generation "%EXPECTED_GEN%".
  echo Refusing to launch an older map generation.
  pause
  exit /b 1
)

set "RVA_TRAFFIC_TRIAL=1"
set "RVA_TRAFFIC_CONFIG=res://data/richmond_expanded_traffic.json"
if "%RVA_TRAFFIC_DENSITY%"=="" set "RVA_TRAFFIC_DENSITY=1.0"

echo Launching The Pilot Release Candidate (expanded map: %EXPECTED_GEN%)...
"%ENGINE%" --path "%PROJECT%" --rendering-method gl_compatibility "%SCENE%"
