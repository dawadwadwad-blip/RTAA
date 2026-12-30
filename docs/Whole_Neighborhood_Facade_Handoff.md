# Richmond neighborhood façade batch

Generated a first complete offline façade asset batch for the three locked playable neighborhood polygons: Church Hill, Church Hill North, and Shockoe Bottom. It uses the cached OSM/USGS 3DEP snapshot and the expanded round-trip street graph. It does not add playable geography.

## Coverage and evidence

- 3,345 eligible OSM footprints inside the three polygons: 3,332 receive new procedurally modeled façade profiles; 13 retain existing authored façade assets. The report records 100% combined façade coverage for this footprint set. Roof-only and mapped-ruin structures are outside the eligible count.
- 5,613 wall profiles in 183 streamed, single-material GLB tiles. They include modeled wall panels, openings, sills, frames, doors, and cornices. The small unmatched structures use blank panels rather than invented doors or windows.
- All newly generated details are estimates from footprints, OSM tags, and the 2 m ground DEM. No Mapillary photos were matched or downloaded for this batch. This is not photographic or address-level visual verification.
- 183 tile checksums, imported bounds, surfaces, vertex colors, UVs, collision absence, and all 31,291 opening bounds passed the local asset/Godot check. The source assets total 537,932,872 bytes and 5,479,154 triangles. No in-game frame-time claim has been made.

## Latest verification

- `outputs/whole-neighborhood-facades/coverage-report.json`: 3,345 building footprints covered across the three named areas (3,332 generated and 13 existing authored); 100% combined coverage.
- `godot/station_trial/assets/rva_neighborhood_facades/godot-import-report.json`: Godot 4.7.2 headless imported all 183 packaged tiles.
- `outputs/quality-gates/run-qrwi4ze8/summary.json`: targeted local geographic checks passed, including the previously skipped building-height checks. The run used the bundled Python 3.12 runtime with existing cached QA and roof-evidence dependencies on `PYTHONPATH`.
- The asset QA is geometric/structural. Photo candidates are documented separately below; no rectified photographic textures, rendered gameplay comparison, frame-time measurement, or owner visual approval are claimed.

## Mapillary photo matching follow-up

- The Mapillary Client Token is configured in the Windows user environment as `MAPILLARY_TOKEN`; read access is sufficient. The client secret is not needed for Graph API read/download calls and is not stored in the repository. Codex network settings allow the Graph API plus the exact CDN hostname returned by the current metadata query. The existing Codex worker did not inherit the user token until it was explicitly loaded from the Windows user environment; restart Codex so future command workers inherit both the token and network configuration.
- `tools/acquire_neighborhood_mapillary_metadata.py --refresh --max-bytes 1500000000` created a metadata-only snapshot for the three existing playable neighborhood polygons plus a 45 m imagery buffer. The snapshot contains 18,968 panoramas and downloaded no images. Persisted metadata has the 2048/original signed CDN URL fields stripped; the downloader requests a fresh thumbnail URL just before each download.
- The matcher now queries that metadata snapshot efficiently against all 5,613 generated wall profiles. It records 2,607 geometric candidates (46.45%): Church Hill 1,413/2,363 (59.80%), Church Hill North 666/2,586 (25.75%), Shockoe Bottom 528/664 (79.52%). These are position, orientation, footprint-occlusion, source-resolution and quality candidates, not confirmed image-to-building identities.
- `tools/download_ranked_neighborhood_mapillary.py --limit 25 --max-bytes 1500000000` resumably downloads ranked 2048px thumbnails, verifies SHA-256 sidecars, and does not write signed URLs into reports. The initial ranked sample has 258 new-area images plus the pre-existing 60-image Church Hill cache (318 checksum-verified total). New-area photo bytes are about 61.1 MB; the sanitized metadata snapshot is about 12.5 MB; the whole new cache is about 73.6 MB including sidecars. There are 1,453 further ranked unique photo IDs available in the current uncached plan.
- Current reports/contact sheet: `outputs/whole-neighborhood-facades/mapillary-matches.json`, `mapillary-download-plan.json`, `mapillary-ranked-download-report.json`, and `mapillary-match-contact.jpg`. The contact sheet includes genuine Mapillary views. Review indicates useful frontal façades are present, but trees, cars, side views and neighboring structures remain; geometric ranking alone cannot establish exact building identity.
- No photographic texture has yet been baked into the neighborhood GLBs. Current façades remain procedural. Next: manually/algorithmically confirm a small high-confidence set against wall positions, rectify only those views, inspect artifacts, then integrate photo textures while preserving procedural fallback. Do not mark the 46.45% candidates as photo coverage.

Resume from repository root (after restarting Codex, if needed, so the user-scoped token is inherited):

```powershell
& 'outputs/facades/venv/Scripts/python.exe' tools/acquire_neighborhood_mapillary_metadata.py --refresh --max-bytes 1500000000
& 'outputs/facades/venv/Scripts/python.exe' tools/match_cached_mapillary_neighborhood_facades.py
$env:MAPILLARY_TOKEN = [Environment]::GetEnvironmentVariable('MAPILLARY_TOKEN', 'User')
& 'outputs/facades/venv/Scripts/python.exe' tools/download_ranked_neighborhood_mapillary.py --limit 25 --max-bytes 1500000000
```

The matcher and photo cache are local-only research artifacts. Preserve the Mapillary attribution and share-alike obligations before distributing derived textures or a public build.

## Rebuild

From the repository root, with the already installed façade venv and Blender:

```powershell
& 'outputs/facades/venv/Scripts/python.exe' tools/build_all_playable_neighborhood_facades.py --look cartoon
```

The run writes reproducible profiles, review queue, coverage report, tile manifest, and GLBs under `outputs/whole-neighborhood-facades/`. It also installs the offline GLBs and a Godot-facing manifest at `godot/station_trial/assets/rva_neighborhood_facades/` without overwriting modified tiles.

Validate every project-copied tile with Godot 4.7.2:

```powershell
$env:RVA_FACADE_TILE_OUTPUT = (Resolve-Path 'godot/station_trial/assets/rva_neighborhood_facades').Path
& '..\.tools\godot-4.7.2\Godot_v4.7.2-stable_win64_console.exe' --headless --path godot/station_trial --script res://tools/verify_whole_neighborhood_facades.gd
```

## Integration handoff

The package is keyed to GIS snapshot `122d427fad2988f96e0aaa0f0382d93434b053b5bc6af511e568351582c14032`. The currently saved `richmond_free_drive.tscn` reports snapshot `825cc3b012e88920b5641ae3a9e26bb6b584b56d0b528b40d311fdd43b251a7d`, so these tiles are not attached to that older scene. Integrate them as streamed facade cells only into the corresponding full-neighborhood scene built from snapshot `122d…`; then render and visually inspect street views. The old scene remains unchanged.
