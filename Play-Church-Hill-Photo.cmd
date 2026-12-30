@echo off
setlocal
cd /d "%~dp0"
if not exist "godot\station_trial\assets\ch_photo\manifest.json" (
  call "%~dp0Bake-Church-Hill-Photo.cmd"
  if errorlevel 1 exit /b 1
)
"%~dp0..\.tools\godot-4.7.2\Godot_v4.7.2-stable_win64_console.exe" --path "%~dp0godot\station_trial" --log-file "%~dp0outputs\ch-photo-live\play.log" --script res://tools/ch_photo_drive.gd -- %*
if errorlevel 1 (
  echo Check outputs\ch-photo-live\play.log and run Bake-Church-Hill-Photo.cmd if the GIS map changed.
  pause
  exit /b 1
)
