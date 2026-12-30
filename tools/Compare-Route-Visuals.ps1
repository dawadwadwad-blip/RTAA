param(
    [string]$Config = "data\route_compare_church_hill.json",
    [string]$BaselineDir = "godot\station_trial",
    [string]$CandidateDir = "godot\station_trial",
    [string]$BaselineLabel = "baseline",
    [string]$CandidateLabel = "candidate",
    [string]$OutDir = "",
    [string]$Renderer = "",
    [switch]$RepeatabilityCheck,
    [switch]$SkipGisCheck
)

$ErrorActionPreference = "Stop"

$RepoRoot = Resolve-Path (Join-Path $PSScriptRoot "..")
$GameRoot = Resolve-Path (Join-Path $RepoRoot "..")
$GodotExe = Join-Path $GameRoot ".tools\godot-4.7.2\Godot_v4.7.2-stable_win64_console.exe"

if (-not (Test-Path $GodotExe)) {
    Write-Error "Godot 4.7.2 console executable not found at: $GodotExe"
    exit 1
}

$ConfigPath = if ([System.IO.Path]::IsPathRooted($Config)) { $Config } else { Join-Path $RepoRoot $Config }
if (-not (Test-Path $ConfigPath)) {
    Write-Error "Route compare config not found: $ConfigPath"
    exit 2
}
$ConfigPath = (Resolve-Path $ConfigPath).Path
$Cfg = Get-Content $ConfigPath -Raw | ConvertFrom-Json

$BaselinePath = if ([System.IO.Path]::IsPathRooted($BaselineDir)) { $BaselineDir } else { Join-Path $RepoRoot $BaselineDir }
$CandidatePath = if ([System.IO.Path]::IsPathRooted($CandidateDir)) { $CandidateDir } else { Join-Path $RepoRoot $CandidateDir }
if (-not (Test-Path $BaselinePath)) { Write-Error "Baseline Godot project dir not found: $BaselinePath"; exit 2 }
if (-not (Test-Path $CandidatePath)) { Write-Error "Candidate Godot project dir not found: $CandidatePath"; exit 2 }
$BaselinePath = (Resolve-Path $BaselinePath).Path
$CandidatePath = (Resolve-Path $CandidatePath).Path

$CaptureScript = (Resolve-Path (Join-Path $RepoRoot "godot\station_trial\tools\capture_route_compare.gd")).Path
$SheetScript = (Resolve-Path (Join-Path $RepoRoot "godot\station_trial\tools\build_route_compare_sheet.gd")).Path

if ([string]::IsNullOrWhiteSpace($Renderer)) {
    $Renderer = if ($Cfg.renderer) { [string]$Cfg.renderer } else { "gl_compatibility" }
}
$Vw = if ($Cfg.viewport_px) { [int]$Cfg.viewport_px[0] } else { 1280 }
$Vh = if ($Cfg.viewport_px) { [int]$Cfg.viewport_px[1] } else { 720 }
$Resolution = "${Vw}x${Vh}"

if ([string]::IsNullOrWhiteSpace($OutDir)) {
    $Stamp = (Get-Date).ToUniversalTime().ToString("yyyyMMddTHHmmssZ")
    $OutDir = Join-Path $RepoRoot "outputs\route_compare\$($Cfg.route_name)-$Stamp"
} elseif (-not [System.IO.Path]::IsPathRooted($OutDir)) {
    $OutDir = Join-Path $RepoRoot $OutDir
}
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$OutDir = (Resolve-Path $OutDir).Path

# 1. Verify cooked GIS and required scene files before running Godot (no fixture fallback).
if (-not $SkipGisCheck) {
    $Missing = @()
    foreach ($rel in $Cfg.required_gis_files) {
        $p = Join-Path $RepoRoot $rel
        if (-not (Test-Path $p)) {
            $Missing += $p
        }
    }
    $ManifestPath = Join-Path $RepoRoot "outputs\rva_gis\rva_gis_manifest.json"
    if (Test-Path $ManifestPath) {
        $Manifest = Get-Content $ManifestPath -Raw | ConvertFrom-Json
        foreach ($prop in $Manifest.files_sha256.PSObject.Properties) {
            $fp = Join-Path $RepoRoot ("outputs\rva_gis\" + $prop.Name)
            if (-not (Test-Path $fp)) {
                $Missing += "$fp (missing manifest file)"
            } else {
                $h = (Get-FileHash $fp -Algorithm SHA256).Hash.ToLower()
                if ($h -ne $prop.Value.ToLower()) {
                    $Missing += "$fp (SHA-256 mismatch)"
                }
            }
        }
    }
    foreach ($relScene in $Cfg.required_scene_files) {
        $bp = Join-Path $BaselinePath $relScene
        $cp = Join-Path $CandidatePath $relScene
        if (-not (Test-Path $bp)) { $Missing += "$bp (missing in baseline)" }
        if (-not (Test-Path $cp)) { $Missing += "$cp (missing in candidate)" }
    }
    if ($Missing.Count -gt 0) {
        Write-Host "ROUTE_COMPARE_MISSING_INPUTS:" -ForegroundColor Red
        $Missing | ForEach-Object { Write-Host "  - $_" -ForegroundColor Red }
        Write-Error "Cooked GIS or required real-map scene inputs are missing. Refusing to substitute fixture images."
        exit 3
    }
    Write-Host "GIS check PASS: all required cooked GIS and scene files verified."
}

function Invoke-GodotCapture {
    param(
        [string]$ProjectDir,
        [string]$RunOut,
        [string]$Label
    )
    New-Item -ItemType Directory -Force -Path $RunOut | Out-Null
    $env:RVA_COMPARE_CONFIG = $ConfigPath
    $env:RVA_COMPARE_OUT = $RunOut
    $env:RVA_COMPARE_LABEL = $Label
    $LogFile = Join-Path $RunOut "godot.log"
    Write-Host "Capturing '$Label' from $ProjectDir ($Renderer, $Resolution)..."
    & $GodotExe --path $ProjectDir --rendering-method $Renderer --resolution $Resolution --script $CaptureScript *> $LogFile
    if ($LASTEXITCODE -ne 0) {
        Write-Host "--- godot.log tail ---" -ForegroundColor Yellow
        Get-Content $LogFile -Tail 40
        throw "Godot capture failed for '$Label' (exit $LASTEXITCODE). See $LogFile"
    }
    $Report = Join-Path $RunOut "capture-report.json"
    if (-not (Test-Path $Report)) {
        throw "Godot capture did not produce $Report"
    }
}

function Invoke-SheetBuilder {
    param(
        [string]$BaseOut,
        [string]$CandOut,
        [string]$SheetOut,
        [string]$BaseLbl,
        [string]$CandLbl,
        [string]$MaxChanged = ""
    )
    New-Item -ItemType Directory -Force -Path $SheetOut | Out-Null
    $env:RVA_COMPARE_BASELINE = $BaseOut
    $env:RVA_COMPARE_CANDIDATE = $CandOut
    $env:RVA_COMPARE_OUT = $SheetOut
    $env:RVA_COMPARE_BASELINE_LABEL = $BaseLbl
    $env:RVA_COMPARE_CANDIDATE_LABEL = $CandLbl
    $env:RVA_COMPARE_THRESHOLD = if ($Cfg.pixel_diff_threshold) { [string]$Cfg.pixel_diff_threshold } else { "16" }
    $env:RVA_COMPARE_MAX_CHANGED = $MaxChanged
    $LogFile = Join-Path $SheetOut "sheet.log"
    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    & $GodotExe --path $BaselinePath --rendering-method $Renderer --resolution "1280x720" --script $SheetScript *> $LogFile
    $Code = $LASTEXITCODE
    $ErrorActionPreference = $prevEap
    if (Test-Path (Join-Path $SheetOut "compare-summary.md")) {
        Get-Content (Join-Path $SheetOut "compare-summary.md") | Out-Host
    } else {
        Get-Content $LogFile -Tail 40 | Out-Host
    }
    return [int]$Code
}

$BaselineOut = Join-Path $OutDir "baseline"
$CandidateOut = Join-Path $OutDir "candidate"

if ($RepeatabilityCheck) {
    $RepeatA = Join-Path $OutDir "repeat_a"
    $RepeatB = Join-Path $OutDir "repeat_b"
    $RepeatSheet = Join-Path $OutDir "repeatability"
    Invoke-GodotCapture -ProjectDir $BaselinePath -RunOut $RepeatA -Label "$BaselineLabel (run 1)"
    Invoke-GodotCapture -ProjectDir $BaselinePath -RunOut $RepeatB -Label "$BaselineLabel (run 2)"
    $MaxRepeat = if ($null -ne $Cfg.max_repeatability_changed_fraction) { [string]$Cfg.max_repeatability_changed_fraction } else { "0.005" }
    Write-Host "Building repeatability comparison..."
    $repCode = Invoke-SheetBuilder -BaseOut $RepeatA -CandOut $RepeatB -SheetOut $RepeatSheet -BaseLbl "$BaselineLabel (run 1)" -CandLbl "$BaselineLabel (run 2)" -MaxChanged $MaxRepeat
    if ($repCode -ne 0) {
        Write-Error "Repeatability check failed (exit $repCode). Review: $(Join-Path $RepeatSheet 'compare_sheet.png')"
        exit $repCode
    }
    Write-Host "Repeatability check PASS: $(Join-Path $RepeatSheet 'compare_sheet.png')"
    $BaselineOut = $RepeatA
} else {
    Invoke-GodotCapture -ProjectDir $BaselinePath -RunOut $BaselineOut -Label $BaselineLabel
}

Invoke-GodotCapture -ProjectDir $CandidatePath -RunOut $CandidateOut -Label $CandidateLabel

Write-Host "Building baseline-vs-candidate side-by-side review sheet..."
$sheetCode = Invoke-SheetBuilder -BaseOut $BaselineOut -CandOut $CandidateOut -SheetOut $OutDir -BaseLbl $BaselineLabel -CandLbl $CandidateLabel
Write-Host ""
Write-Host "Review sheet: $(Join-Path $OutDir 'compare_sheet.png')"
Write-Host "Summary JSON: $(Join-Path $OutDir 'compare-summary.json')"
Write-Host "Summary MD:   $(Join-Path $OutDir 'compare-summary.md')"
exit $sheetCode
