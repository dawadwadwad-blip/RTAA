<#
.SYNOPSIS
  Reproducible project-local Windows toolchain setup for RTAA (no global PATH or system edits).
.DESCRIPTION
  Installs portable uv, project-local Python 3.12, the GIS virtual environment
  (requirements-gis.txt), and portable FFmpeg inside Game\.tools\.
  Does not touch global system settings, registry, WindowsApps aliases, Pinokio, or GIS data.
#>
[CmdletBinding()]
param(
  [string]$PythonVersion = "3.12",
  [switch]$SkipFfmpeg,
  [switch]$RecreateVenv
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$GameRoot = (Resolve-Path (Join-Path $RepoRoot "..")).Path
$ToolsDir = Join-Path $GameRoot ".tools"
$UvDir = Join-Path $ToolsDir "uv"
$UvExe = Join-Path $UvDir "uv.exe"
$PyDir = Join-Path $ToolsDir "python"
$UvCacheDir = Join-Path $ToolsDir "uv-cache"
$VenvDir = Join-Path $ToolsDir "rva-gis-python"
$VenvPython = Join-Path $VenvDir "Scripts\python.exe"
$FfmpegDir = Join-Path $ToolsDir "ffmpeg"
$FfmpegExe = Join-Path $FfmpegDir "bin\ffmpeg.exe"
$ReqGis = Join-Path $RepoRoot "requirements-gis.txt"

New-Item -ItemType Directory -Force -Path $ToolsDir, $UvDir, $PyDir, $UvCacheDir | Out-Null

# 1. Portable uv
if (-not (Test-Path $UvExe)) {
  $uvZip = Join-Path $ToolsDir "uv-x86_64-pc-windows-msvc.zip"
  if (-not (Test-Path $uvZip)) {
    Write-Host "[1/4] Downloading portable uv..."
    $uvUrl = "https://github.com/astral-sh/uv/releases/latest/download/uv-x86_64-pc-windows-msvc.zip"
    & curl.exe -fSL --retry 3 -o $uvZip $uvUrl
    if ($LASTEXITCODE -ne 0) { throw "Failed to download uv ($LASTEXITCODE)" }
  } else {
    Write-Host "[1/4] Using cached uv archive: $uvZip"
  }
  & tar.exe -xf $uvZip -C $UvDir
  if ($LASTEXITCODE -ne 0) { throw "Failed to extract uv archive ($LASTEXITCODE)" }
  Remove-Item -Force $uvZip -ErrorAction SilentlyContinue
  if (-not (Test-Path $UvExe)) {
    $found = Get-ChildItem -Path $UvDir -Recurse -Filter "uv.exe" | Select-Object -First 1
    if ($null -eq $found) { throw "uv.exe not found after extraction in $UvDir" }
    Copy-Item -Force $found.FullName $UvExe
  }
} else {
  Write-Host "[1/4] Portable uv already present: $UvExe"
}

$env:UV_PYTHON_INSTALL_DIR = $PyDir
$env:UV_CACHE_DIR = $UvCacheDir
$env:UV_PYTHON_PREFERENCE = "only-managed"
$env:UV_LINK_MODE = "copy"

# 2. Project-local Python (locate already-unpacked interpreter to avoid OneDrive symlink errors)
function Find-LocalPython {
  Get-ChildItem -Path $PyDir -Directory -Filter "cpython-${PythonVersion}*" -ErrorAction SilentlyContinue |
    Sort-Object Name -Descending |
    ForEach-Object { Join-Path $_.FullName "python.exe" } |
    Where-Object { Test-Path $_ } |
    Select-Object -First 1
}

$LocalPy = Find-LocalPython
if (-not $LocalPy) {
  Write-Host "[2/4] Downloading managed Python $PythonVersion into $PyDir..."
  & $UvExe python install --no-bin --no-registry $PythonVersion
  $LocalPy = Find-LocalPython
  if (-not $LocalPy) { throw "Managed Python $PythonVersion not found in $PyDir after install." }
} else {
  Write-Host "[2/4] Using managed Python: $LocalPy"
}

# 3. Project-local venv + requirements-gis.txt
$needsVenv = $RecreateVenv -or (-not (Test-Path $VenvPython))
if (-not $needsVenv) {
  $cfg = Join-Path $VenvDir "pyvenv.cfg"
  if ((Test-Path $cfg) -and ((Get-Content $cfg -Raw) -match "pinokio")) {
    Write-Host "  Detected broken Pinokio-linked venv; rebuilding locally..."
    $needsVenv = $true
  }
}
if ($needsVenv) {
  if (Test-Path $VenvDir) {
    $backup = Join-Path $ToolsDir ("rva-gis-python.broken-" + (Get-Date -Format "yyyyMMdd-HHmmss"))
    Write-Host "  Moving broken venv aside to $backup"
    Move-Item -Path $VenvDir -Destination $backup -Force
  }
  Write-Host "[3/4] Creating project-local venv at $VenvDir..."
  & $UvExe venv --python $LocalPy --no-project --link-mode copy $VenvDir
  if ($LASTEXITCODE -ne 0) { throw "uv venv failed ($LASTEXITCODE)" }
} else {
  Write-Host "[3/4] Local venv already present: $VenvDir"
}

Write-Host "  Installing requirements-gis.txt into local venv..."
& $UvExe pip install --python $VenvPython --link-mode copy -r $ReqGis
if ($LASTEXITCODE -ne 0) { throw "uv pip install failed ($LASTEXITCODE)" }

# 4. Portable FFmpeg
if (-not $SkipFfmpeg) {
  if (-not (Test-Path $FfmpegExe)) {
    New-Item -ItemType Directory -Force -Path $FfmpegDir | Out-Null
    $ffZip = Join-Path $ToolsDir "ffmpeg-release-essentials.zip"
    if (-not (Test-Path $ffZip)) {
      Write-Host "[4/4] Downloading portable FFmpeg essentials..."
      $ffUrl = "https://www.gyan.dev/ffmpeg/builds/ffmpeg-release-essentials.zip"
      & curl.exe -fSL --retry 3 -o $ffZip $ffUrl
      if ($LASTEXITCODE -ne 0) { throw "Failed to download FFmpeg ($LASTEXITCODE)" }
    } else {
      Write-Host "[4/4] Using cached FFmpeg archive: $ffZip"
    }
    $tmpExtract = Join-Path $ToolsDir "ffmpeg-extract-tmp"
    if (Test-Path $tmpExtract) { Remove-Item -Recurse -Force $tmpExtract }
    New-Item -ItemType Directory -Force -Path $tmpExtract | Out-Null
    & tar.exe -xf $ffZip -C $tmpExtract
    if ($LASTEXITCODE -ne 0) { throw "Failed to extract FFmpeg ($LASTEXITCODE)" }
    $innerBin = Get-ChildItem -Path $tmpExtract -Recurse -Directory -Filter "bin" | Select-Object -First 1
    if ($null -eq $innerBin) { throw "FFmpeg bin directory not found after extraction" }
    $destBin = Join-Path $FfmpegDir "bin"
    if (Test-Path $destBin) { Remove-Item -Recurse -Force $destBin }
    Move-Item -Path $innerBin.FullName -Destination $destBin -Force
    Remove-Item -Recurse -Force $tmpExtract, $ffZip -ErrorAction SilentlyContinue
  } else {
    Write-Host "[4/4] Portable FFmpeg already present: $FfmpegExe"
  }
}

Write-Host "`n--- Verification ---"
& $VenvPython -c "import sys, pyproj, numpy, laspy, lazrs, scipy, shapely, rasterio; print('Python:', sys.version.split()[0], 'OK:', sys.executable); print('Deps: numpy', numpy.__version__, 'scipy', scipy.__version__, 'shapely', shapely.__version__, 'pyproj', pyproj.__version__, 'rasterio', rasterio.__version__, 'laspy', laspy.__version__)"
if (-not $SkipFfmpeg -and (Test-Path $FfmpegExe)) {
  & $FfmpegExe -version | Select-Object -First 2
}
Write-Host "`nToolchain setup complete. Local binaries:"
Write-Host "  Python: $VenvPython"
Write-Host "  FFmpeg: $FfmpegExe"
