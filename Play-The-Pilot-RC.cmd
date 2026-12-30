@echo off
setlocal
REM Single playable Release Candidate launcher for The Pilot (rc/the-pilot-20261230)
REM Verifies the intended expanded Richmond map generation before launching.

set "ENGINE=%~dp0..\.tools\godot-4.7.2\Godot_v4.7.2-stable_win64.exe"
set "PROJECT=%~dp0godot\station_trial"
set "SCENE=%PROJECT%\assets\rva_gis\pilot\richmond_free_drive.tscn"
set "GPS_GRAPH=%PROJECT%\assets\rva_gis\pilot\rva_gps_graph.json"
set "TRAFFIC_CONFIG=%PROJECT%\data\richmond_expanded_traffic.json"
set "EXPECTED_GEN=free_drive_43432375149e9e72"
set "EXPECTED_SCENE_SHA=5241ff8f3bd0a642e1de8090d61d1c63c513bd165ccfd685ace60e2df79c242f"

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
if not exist "%GPS_GRAPH%" (
  echo [ERROR] Missing GPS routing graph at "%GPS_GRAPH%"
  pause
  exit /b 1
)
if not exist "%TRAFFIC_CONFIG%" (
  echo [ERROR] Missing expanded traffic config at "%TRAFFIC_CONFIG%"
  pause
  exit /b 1
)

findstr /R /C:"^metadata/free_drive_generation = .%EXPECTED_GEN%." "%SCENE%" >nul
if errorlevel 1 (
  echo [ERROR] Scene does not match expected expanded generation "%EXPECTED_GEN%".
  echo Refusing to launch an older map generation.
  pause
  exit /b 1
)
certutil -hashfile "%SCENE%" SHA256 | findstr /I /C:"%EXPECTED_SCENE_SHA%" >nul
if errorlevel 1 (
  echo [ERROR] Scene SHA-256 does not match the verified RC scene.
  echo Refusing to launch an unverified map scene.
  pause
  exit /b 1
)
findstr /C:"%EXPECTED_GEN%" "%GPS_GRAPH%" >nul
if errorlevel 1 (
  echo [ERROR] GPS graph is not generated for "%EXPECTED_GEN%".
  pause
  exit /b 1
)
findstr /C:"%EXPECTED_GEN%" "%TRAFFIC_CONFIG%" >nul
if errorlevel 1 (
  echo [ERROR] Traffic config is not generated for "%EXPECTED_GEN%".
  pause
  exit /b 1
)

set "RVA_TRAFFIC_TRIAL=1"
set "RVA_TRAFFIC_CONFIG=res://data/richmond_expanded_traffic.json"
if "%RVA_TRAFFIC_DENSITY%"=="" set "RVA_TRAFFIC_DENSITY=1.0"

echo Launching The Pilot Release Candidate (expanded map: %EXPECTED_GEN%)...
"%ENGINE%" --path "%PROJECT%" --rendering-method gl_compatibility "%SCENE%"
