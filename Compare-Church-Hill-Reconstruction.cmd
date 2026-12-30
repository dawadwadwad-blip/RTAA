@echo off
setlocal
pushd "%~dp0"
if /I "%~1"=="rebuild" goto build
if exist "outputs\ch-reconstruction\index.html" goto show
:build
"..\.tools\rva-gis-python\Scripts\python.exe" tools\ch_source_viewer.py
if errorlevel 1 (
  echo Unable to refresh cameras. See outputs\ch-reconstruction\camera.log.
  pause
  popd
  exit /b 1
)
:show
start "" "%~dp0outputs\ch-reconstruction\index.html"
popd
