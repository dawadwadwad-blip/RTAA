@echo off
setlocal
set "RVA_PYTHON=%~dp0..\.tools\rva-gis-python\Scripts\python.exe"
set "RVA_AUTOMATION_PYTHON=%~dp0outputs\facades\venv\Scripts\python.exe"
if not exist "%RVA_PYTHON%" (
  echo The local Richmond Python environment was not found at "%RVA_PYTHON%".
  if "%~1"=="" pause
  exit /b 1
)
if not "%~1"=="" goto run_args
echo Richmond development
echo.
echo   C  Check scripts and road data
echo   G  Run grouped headless gameplay checks
echo   B  Build and verify a Windows ZIP
echo   W  Refresh the offline world and asset index
echo   Q  Run the development queue
echo.
choice /C CGBWQ /N /M "Choose C, G, B, W, or Q: "
if errorlevel 6 exit /b 1
if errorlevel 5 goto queue
if errorlevel 4 goto world
if errorlevel 3 goto build
if errorlevel 2 goto gameplay
if errorlevel 1 goto check
exit /b 1
:queue
set "RVA_QUEUE_OPTIONS=--limit 12"
goto automation
:world
set "RVA_QUEUE_OPTIONS=--target world-index"
:automation
if not exist "%RVA_AUTOMATION_PYTHON%" (
  echo The local facade Python environment was not found at "%RVA_AUTOMATION_PYTHON%".
  if "%~1"=="" pause
  exit /b 1
)
"%RVA_AUTOMATION_PYTHON%" "%~dp0tools\richmond_controller.py" run %RVA_QUEUE_OPTIONS%
goto done
:build
"%RVA_PYTHON%" "%~dp0tools\richmond_development.py" build
goto done
:gameplay
"%RVA_PYTHON%" "%~dp0tools\richmond_development.py" check --gameplay
goto done
:check
"%RVA_PYTHON%" "%~dp0tools\richmond_development.py" check
:done
set "RVA_RESULT=%ERRORLEVEL%"
if "%~1"=="" pause
exit /b %RVA_RESULT%
:run_args
if /I "%~1"=="world" goto world
if /I "%~1"=="queue" goto queue
"%RVA_PYTHON%" "%~dp0tools\richmond_development.py" %*
exit /b %ERRORLEVEL%
