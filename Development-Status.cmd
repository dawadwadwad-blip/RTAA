@echo off
setlocal
cd /d "%~dp0"
set "PY=%~dp0..\.tools\rva-gis-python\Scripts\python.exe"
if not exist "%PY%" set "PY=%~dp0outputs\facades\venv\Scripts\python.exe"
if not exist "%PY%" set "PY=python"
"%PY%" "%~dp0.ai\dispatch.py" status %*
exit /b %ERRORLEVEL%
