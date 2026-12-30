@echo off
setlocal
cd /d "%~dp0"
"outputs\facades\venv\Scripts\python.exe" tools\refresh_church_hill_sites.py
if errorlevel 1 pause
