@echo off
setlocal
set "GODOT_EXE=%~dp0..\.tools\godot-4.7.2\Godot_v4.7.2-stable_win64.exe"
set "GODOT_CONSOLE=%~dp0..\.tools\godot-4.7.2\Godot_v4.7.2-stable_win64_console.exe"
set "PROJECT_DIR=%~dp0godot\station_trial"
set "OUT_DIR=%~dp0outputs\street-completion"

if not exist "%GODOT_EXE%" (
  echo Godot 4.7.2 was not found at "%GODOT_EXE%".
  pause
  exit /b 1
)
if not exist "%PROJECT_DIR%\assets\rva_gis\pilot\richmond_free_drive.tscn" (
  echo Build the Richmond Free Drive scene first. See docs\Street_Network_Completion.md.
  pause
  exit /b 1
)

if /i "%~1"=="--validate" goto validate
if /i "%~1"=="--verify" goto validate

start "" "%GODOT_EXE%" --path "%PROJECT_DIR%" --disable-vsync --max-fps 60 --scene res://assets/rva_gis/pilot/richmond_free_drive.tscn -- --laptop
exit /b 0

:validate
if not exist "%OUT_DIR%\circle\validation-inputs.json" (
  echo Missing %OUT_DIR%\circle\validation-inputs.json. Run the prep commands in docs\Street_Network_Completion.md.
  pause
  exit /b 1
)
set "RVA_COMPLETION_INPUTS=%OUT_DIR%\circle\validation-inputs.json"
set "RVA_COMPLETION_REPORT=%OUT_DIR%\circle\runtime-validation.json"
"%GODOT_CONSOLE%" --headless --fixed-fps 60 --path "%PROJECT_DIR%" --script res://tools/verify_street_completion.gd
if errorlevel 1 (
  echo Validation failed. See "%OUT_DIR%\circle\runtime-validation.json".
  pause
  exit /b 1
)
echo Validation passed. Report: "%OUT_DIR%\circle\runtime-validation.json".
pause
exit /b 0
