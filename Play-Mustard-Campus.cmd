@echo off
set "ROOT=%~dp0"
set "GODOT=%ROOT%..\.tools\godot-4.7.2\Godot_v4.7.2-stable_win64.exe"
"%GODOT%" --path "%ROOT%godot\station_trial" --scene "res://tools/preview_mustard_campus.tscn" -- --play
