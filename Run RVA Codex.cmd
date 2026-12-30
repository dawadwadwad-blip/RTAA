@echo off
setlocal
set "RVA_CODEX_MODEL=gpt-6-luna"
set "RVA_CODEX_EFFORT=low"

if /i "%~1"=="sol" (
  set "RVA_CODEX_MODEL=gpt-6.2-sol"
  set "RVA_CODEX_EFFORT=medium"
) else if /i "%~1"=="--help" (
  echo Usage: Run RVA Codex.cmd [luna^|sol]
  echo   luna  Routine development and validation ^(default^)
  echo   sol   Visual decisions and production integration
  exit /b 0
) else if not "%~1"=="" if /i not "%~1"=="luna" (
  echo Choose luna or sol.
  exit /b 2
)

where codex.exe >nul 2>&1
if errorlevel 1 (
  echo Codex CLI was not found on PATH.
  exit /b 1
)

pushd "%~dp0"
if errorlevel 1 exit /b 1
codex.exe --model "%RVA_CODEX_MODEL%" -c model_reasoning_effort=%RVA_CODEX_EFFORT%
set "RVA_CODEX_EXIT=%ERRORLEVEL%"
popd
exit /b %RVA_CODEX_EXIT%
