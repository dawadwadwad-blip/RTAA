@echo off
cd /d "%~dp0"
set "PY=C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\.tools\rva-gis-python\Scripts\python.exe"

echo Checking Python dependencies...
"%PY%" -c "import PIL, numpy, pyproj, rasterio, shapely" 2>nul
if %errorlevel% neq 0 (
  "%PY%" -m pip --version >nul 2>nul
  if %errorlevel% neq 0 (
    echo Bootstrapping pip via ensurepip...
    "%PY%" -m ensurepip --upgrade
  )
  echo Installing missing GIS packages ^(pillow, numpy, pyproj, rasterio, shapely^)...
  "%PY%" -m pip install pillow numpy pyproj rasterio shapely
  if %errorlevel% neq 0 (
    echo Falling back to miniconda base Python if available...
    if exist "C:\pinokio\bin\miniconda\python.exe" (
      set "PY=C:\pinokio\bin\miniconda\python.exe"
      "C:\pinokio\bin\miniconda\python.exe" -m pip install pillow numpy pyproj rasterio shapely
    )
  )
)

echo Fetching Richmond GIS expansion for drawn target area ^(Scott's Addition, The Fan, Museum District, Carytown, VCU, Downtown, Shockoe, Church Hill, Manchester^)...
"%PY%" "tools\fetch_rva_gis.py" --output-dir "outputs\rva_gis_metro_expansion" --bbox -77.485 37.516 -77.402 37.575 --dem-step 4.0 --aerial-step 2.0
echo.
if %errorlevel%==0 (
  echo DONE! outputs\rva_gis_metro_expansion is ready.
) else (
  echo FAILED with exit code %errorlevel%.
)
pause
