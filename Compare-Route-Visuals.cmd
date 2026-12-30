@echo off
setlocal
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\Compare-Route-Visuals.ps1" %*
exit /b %ERRORLEVEL%
