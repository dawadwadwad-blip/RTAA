@echo off
setlocal
set "ENGINE=%~dp0..\.tools\godot-4.7.2\Godot_v4.7.2-stable_win64.exe"
set "PROJECT=%~dp0godot\station_trial"
if not exist "%ENGINE%" (
  echo Missing Godot at "%ENGINE%"
  pause
  exit /b 1
)
if not exist "%PROJECT%\assets\rva_gis\pilot\richmond_free_drive.tscn" (
  echo Missing cooked Richmond Free Drive scene.
  pause
  exit /b 1
)
"%ENGINE%" --path "%PROJECT%" --rendering-method gl_compatibility --script res://tools/jp_walk_check.gd -- --play
