@echo off
setlocal
cd /d "%~dp0"
if not exist ".ai\runtime\dispatch.lock" goto launch
echo Waiting for the current dispatcher to release the queue. Ctrl+C cancels this wait.
for /L %%i in (1,1,240) do (
  if not exist ".ai\runtime\dispatch.lock" goto launch
  if exist ".ai\PAUSED" exit /b 2
  timeout /t 10 /nobreak >nul
  if errorlevel 1 exit /b 2
)
echo Queue still locked after 40 minutes. No changes made.
exit /b 2
:launch
call "%~dp0Start-Development.cmd" --street-pair
exit /b %ERRORLEVEL%
