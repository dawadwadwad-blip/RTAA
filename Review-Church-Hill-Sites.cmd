@echo off
setlocal
"%~dp0..\.tools\godot-4.7.2\Godot_v4.7.2-stable_win64.exe" --path "%~dp0godot\station_trial" --script res://tools/compare_church_hill_cameras.gd -- --all-sites
