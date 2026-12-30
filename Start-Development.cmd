@echo off
setlocal
cd /d "%~dp0"
set "PY=%~dp0..\.tools\rva-gis-python\Scripts\python.exe"
if not exist "%PY%" set "PY=%~dp0outputs\facades\venv\Scripts\python.exe"
if not exist "%PY%" set "PY=python"
if "%~1"=="" (
  "%PY%" "%~dp0.ai\dispatch.py" run
) else (
  "%PY%" "%~dp0.ai\dispatch.py" run %*
)
exit /b %ERRORLEVEL%
