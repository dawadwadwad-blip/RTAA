@echo off
setlocal
cd /d "%~dp0"
if not exist "outputs\ch-photo-live" mkdir "outputs\ch-photo-live"
if not exist "godot\station_trial\assets\ch_photo\manifest.json" (
  call "%~dp0Bake-Church-Hill-Photo.cmd"
  if errorlevel 1 exit /b 1
)
set "GODOT=%~dp0..\.tools\godot-4.7.2\Godot_v4.7.2-stable_win64_console.exe"
"%GODOT%" --path "%~dp0godot\station_trial" --resolution 960x540 --disable-vsync --log-file "%~dp0outputs\ch-photo-live\baseline.log" --script res://tools/ch_photo_drive.gd -- --measure --baseline
if errorlevel 1 exit /b 1
"%GODOT%" --path "%~dp0godot\station_trial" --resolution 960x540 --disable-vsync --log-file "%~dp0outputs\ch-photo-live\revised.log" --script res://tools/ch_photo_drive.gd -- --measure
if errorlevel 1 exit /b 1
"%~dp0..\.tools\rva-gis-python\Scripts\python.exe" tools\ch_photo_report.py
