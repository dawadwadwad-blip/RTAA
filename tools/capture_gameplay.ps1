<#
.SYNOPSIS
  One-command RTAA gameplay capture (Godot Movie Maker -> local FFmpeg MP4 + frame-time JSON).
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File tools\capture_gameplay.ps1 -Prefix r_tr_02_check -Frames 900
#>
[CmdletBinding()]
param(
  [string]$Prefix = "gameplay",
  [int]$Frames = 900,
  [int]$Fps = 20,
  [string]$Resolution = "1280x720",
  [string]$Script = "res://tools/capture_r_tr_02_clip.gd",
  [switch]$KeepAvi
)

$ErrorActionPreference = "Stop"

$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$GameRoot = (Resolve-Path (Join-Path $RepoRoot "..")).Path
$GodotExe = Join-Path $GameRoot ".tools\godot-4.7.2\Godot_v4.7.2-stable_win64_console.exe"
$FfmpegExe = Join-Path $GameRoot ".tools\ffmpeg\bin\ffmpeg.exe"
$ProjectDir = Join-Path $RepoRoot "godot\station_trial"
$CapturesDir = Join-Path $ProjectDir "outputs\captures"

if (-not (Test-Path $GodotExe)) { throw "Godot executable not found: $GodotExe" }
if (-not (Test-Path $FfmpegExe)) { throw "Local FFmpeg not found: $FfmpegExe. Run tools\setup_windows_toolchain.ps1 first." }

New-Item -ItemType Directory -Force -Path $CapturesDir | Out-Null
$aviRel = "outputs/captures/${Prefix}_n21_grace.avi"
$aviAbs = Join-Path $ProjectDir "outputs\captures\${Prefix}_n21_grace.avi"
$mp4Abs = Join-Path $ProjectDir "outputs\captures\${Prefix}_n21_grace.mp4"
$ftAbs  = Join-Path $ProjectDir "outputs\captures\${Prefix}_frametimes.json"

Write-Host "[1/2] Recording $Frames frames @ $Fps FPS ($Resolution) via Godot..."
$env:RVA_CAPTURE_PREFIX = $Prefix
$env:RVA_CAPTURE_FRAMES = "$Frames"
& $GodotExe --path $ProjectDir --resolution $Resolution --fixed-fps $Fps --write-movie $aviRel --script $Script
if ($LASTEXITCODE -ne 0) { throw "Godot capture failed with exit code $LASTEXITCODE" }

Write-Host "[2/2] Transcoding to H.264 MP4 with local FFmpeg..."
& $FfmpegExe -y -hide_banner -loglevel warning -i $aviAbs -c:v libx264 -preset fast -crf 22 -pix_fmt yuv420p -movflags +faststart $mp4Abs
if ($LASTEXITCODE -ne 0) { throw "FFmpeg transcode failed with exit code $LASTEXITCODE" }

if (-not $KeepAvi -and (Test-Path $mp4Abs)) {
  Remove-Item -Force $aviAbs -ErrorAction SilentlyContinue
}

$mp4Size = [Math]::Round((Get-Item $mp4Abs).Length / 1MB, 2)
Write-Host "`nCapture complete:"
Write-Host "  MP4:        $mp4Abs ($mp4Size MB)"
Write-Host "  FrameTimes: $ftAbs"
if ($KeepAvi) { Write-Host "  AVI:        $aviAbs" }
