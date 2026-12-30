@echo off
setlocal
cd /d "%~dp0"
if not exist "outputs\ch-photo-live" mkdir "outputs\ch-photo-live"
"%~dp0..\.tools\godot-4.7.2\Godot_v4.7.2-stable_win64_console.exe" --headless --path "%~dp0godot\station_trial" --log-file "%~dp0outputs\ch-photo-live\road26.log" --script res://tools/build_26_surface.gd
if errorlevel 1 exit /b 1
"%~dp0..\.tools\godot-4.7.2\Godot_v4.7.2-stable_win64_console.exe" --headless --path "%~dp0godot\station_trial" --log-file "%~dp0outputs\ch-photo-live\bake.log" --script res://tools/bake_ch_photo.gd
if errorlevel 1 (
  echo See outputs\ch-photo-live\bake.log for missing sources, omitted footprints or errors.
  pause
  exit /b 1
)
