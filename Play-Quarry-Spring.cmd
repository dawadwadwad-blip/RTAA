@echo off
setlocal
"%~dp0..\.tools\godot-4.7.2\Godot_v4.7.2-stable_win64.exe" --path "%~dp0godot\station_trial" --rendering-method gl_compatibility --script res://tools/verify_belle_isle.gd -- --play --spring

