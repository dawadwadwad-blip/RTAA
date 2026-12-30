# Re-run against the cached build tools and snapshot. A new folder keeps previous evidence intact.
param([switch]$GeometryOnly)
$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
$poc = Join-Path $repo 'outputs/architecture-review/poc'
$java = (Resolve-Path (Join-Path $poc 'java/jdk-17.0.21.1+2-jre/bin/java.exe')).Path
$python = (Resolve-Path (Join-Path $repo '../.tools/rva-gis-python/Scripts/python.exe')).Path
$godot = (Resolve-Path (Join-Path $repo '../.tools/godot-4.7.2/Godot_v4.7.2-stable_win64_console.exe')).Path
$run = (New-Item -ItemType Directory -Path (Join-Path $poc ('replay-' + [Guid]::NewGuid().ToString('N')))).FullName
& $python (Join-Path $PSScriptRoot 'make_block_fixture.py') --output $run
if ($LASTEXITCODE) { throw 'Fixture failed' }
Push-Location (Join-Path $poc 'converter')
try {
    $times = foreach ($name in 'block.glb','repeat.glb') {
        $clock = [Diagnostics.Stopwatch]::StartNew()
        & $java '-Djava.awt.headless=true' '-Xmx2G' -jar OSM2World.jar -i (Join-Path $run 'block.osm') -o (Join-Path $run $name) --lod 3 --config standard.properties | Out-Host
        if ($LASTEXITCODE) { throw "Conversion failed for $name" }
        $clock.Elapsed.TotalSeconds
    }
} finally { Pop-Location }
ConvertTo-Json -InputObject @($times) | Set-Content -Encoding utf8 (Join-Path $run 'cook-seconds.json')
& $python (Join-Path $PSScriptRoot 'measure_block.py') --work $run --output $run
if ($LASTEXITCODE) { throw 'Measurement failed' }
$observed = Get-Content (Join-Path $run 'comparison.json') -Raw | ConvertFrom-Json
$reference = Get-Content (Join-Path $PSScriptRoot 'comparison.json') -Raw | ConvertFrom-Json
if (!$observed.byte_identical -or $observed.sha256_inputs.'block.osm' -ne $reference.sha256_inputs.'block.osm' -or
    $observed.first.sha256 -ne $reference.first.sha256) { throw "Geometry differs from the reference. See $run" }
if (!$GeometryOnly) {
    $saved = @{}
    foreach ($key in 'APPDATA','RVA_BLOCK_EVIDENCE','RVA_BLOCK_GLB') {
        $saved[$key] = [Environment]::GetEnvironmentVariable($key, 'Process')
    }
    try {
        $env:APPDATA = $run
        $env:RVA_BLOCK_EVIDENCE = $run
        $env:RVA_BLOCK_GLB = Join-Path $run 'block.glb'
        & $godot --path (Join-Path $repo 'godot/station_trial') --log-file (Join-Path $run 'capture.log') --script (Join-Path $PSScriptRoot 'capture_block.gd')
        if ($LASTEXITCODE) { throw 'Godot capture failed' }
        foreach ($name in 'current-driving','current-corner','converter-corner','current-overview','converter-overview') {
            if (!(Test-Path (Join-Path $run ($name + '.png')) -PathType Leaf)) { throw "Missing $name frame" }
        }
    } finally {
        foreach ($key in $saved.Keys) { [Environment]::SetEnvironmentVariable($key, $saved[$key], 'Process') }
    }
}
Write-Output "Verified review fixture in $run"
