# Riverside road candidate

Local source review on branch `fix/ua2-road-drive`, based on Pilot-Unity UA2 acceptance commit `ec8401c`. Do not use Play-Current-Richmond.cmd for this review. That shortcut still opens RTAA-EastMain. The independent Pilot-Roads directory includes a private copy of the ignored UA2 scene, cells and imports. A Git checkout alone lacks those files. The launcher uses the sibling Godot 4.7.2 installation and sets APPDATA for its own process to Pilot-Roads/profiles.

## Play

Double-click Play-Riverside.cmd in Pilot-Roads. It starts on the westbound carriageway about 170 m before the West 30th Street split. Bear right, slow before the bend and follow West 30th to Riverside Drive. From PowerShell inside Pilot-Roads, use these alternatives.

| Command | Start |
|---|---|
| `.\Play-Riverside.cmd --east` | Eastbound approach to the Riverside exit |
| `.\Play-Riverside.cmd --local` | Riverside approaching the access road. Turn left, take the first right for westbound or continue under the ring for eastbound |
| `.\Play-Riverside.cmd --city` | Standard East Main Free Drive start |
| `.\Play-Riverside.cmd --smoke` | Run the launch, camera and driving self-test, then quit |

Use WASD to drive. Right-drag or use the right stick to look around. Roll the mouse wheel to zoom. Press C or click the right stick to restore the chase view and distance. The angle stays put while stopped and recenters when driving after 1.35 seconds without look input. H shows controls. Right drag on foot retains its earlier behavior. No physical gamepad test was performed.

Open reports/roads/Review.html locally to view the map, matched shots and nine clips. The MP4 files are local and Git-ignored. Fixed-step capture plays at simulation speed. Consult the separate live timing run for wall-clock stalls.

## Road design and provenance

The supplied north-up image matches the older local Ring-work map. The UA2 checkpoint had no perimeter. Imported the author's local perimeter plan, street infill and relevant Godot road-building code from RTAA-EastMain into this worktree. Preserved UA2's in-project metro and I-95 sources. The perimeter, its I-64 designation, grades, noise screens and four links are fictional. The city streets come from the local OSM extracts. Used the supplied map and the earlier ring diagram for alignment, plus the original local elevation raster for new ramp bed samples. No claim of a photo-matched real interchange. No new river, terminal or citywide scenery was imported.

The two directions have separate tapered links. Westbound exits directly to the surveyed end of West 30th (561373262). The westbound entrance and both eastbound movements use the new two-way Riverside Access Road at point 22 of Riverside (294874987). This short road passes underneath both decks. The routing graph keeps the decks separate. All 345 new ramp edges are forward-only, all 349 junction and ramp nodes are reachable to and from East Main, and the actual Godot GPS router selected each intended way. The entire graph has 40,998 nodes and 43,768 edges. 572 nodes outside the two-way East Main component still require classification.

The grade model lowers the median profile sample by 20.54 m between x −5200 and −150 on the south bank. Based on original segment midpoints and counting both directions, about 4.93 km of 10.55 km still uses structures, 4.86 km is raised fill and 0.76 km is cut or low fill within 3 m above the original ground or lower. This remains a partially elevated solution. Vertical curves preserve the river approaches, existing I-95 ramps and street clearances. Noise screens run on outer retained sections with gaps around splits and structures. No new global collision floor, reduced recovery checks or disabled walls.

## Prioritized findings

| Priority | Reproduction and diagnosis | Status |
|---|---|---|
| P0 | West 27th / Springhill area, eastbound near (−3593, 44.32, 1162). PedestrianPavement stopped SUAV, followed by parapet contact. See continuous.txt | Regraded crossing. Repeated continuous 6.12 km eastbound traversal without contact |
| P0 | New Kent Avenue at (−3826, 43.01, 1040). Westbound exit struck EastMainRoad after the first grade change | Raised through lanes and ramp above streets, left open spans. New westbound exit and through run passed |
| P0 | Access road at (−4250.6, 33.76, 914.6). First eastbound entry stopped at the turn | Replaced abrupt terminal with curved horizontal ties. Both entries and both exits passed |
| P1 | Near West 30th, x −3988 to −4068. West exit lost contact for 10 ticks and chase view crossed the mainline | Moved the diverging lane farther out and adjusted turn. Final west.txt supersedes trial d501f1 in candidate.txt |
| P1 | North 33rd, (873.82, 46.36, 530.9). Visible sidewalk had no matching body. After streaming, ground below the walkway was 0.21–0.37 m below asphalt | Matched mesh and layer 8 contacts with beveled curb and sloped verge on way 6032732. Eight directional passes. Baseline wheel crossing also completed here |
| P1 | North 22nd, osm/way/6033095/6. Grass return treated ordinary curb as a wall | Applied controller patch and regression harness from 1c5b6af. Limit of 0.36 m applies to walkable contacts for bounce classification. Other contacts retain 0.30 m. All 68 regression runs passed with zero unsupported ticks or bounce. Some cases had up to 16 off-floor ticks |
| P1 open | Terrain and street attachment spikes. Severe terrain cuts under Riverside. Sparse surroundings and incomplete road furniture, some bright sidewalk seams and abrupt wall ends | Bake targeted cut tiles in this worktree, verify old cache invalidation, inspect lighting and grade transitions from street level and measure again |
| P1 open | North 21st osm/way/6034843/8 near (−125.42, −200.18) in XZ. Prior 1c5b6af handoff reports exposed 0.25–0.50 m terrain strip | Probe both mesh edges in the cooked cell before extending sidewalk. Other target-area sidewalk strips outside North 33rd still need similar review |
| P1 open | Citywide unsampled intersections and reverse continuous loop, remaining elevated sections, boundary and one-way stubs | Run both complete directions plus local streets beneath each crossing. Check intentional walls, normal traffic and controller feel by hand before promotion |

## Verification and continuation

The production driver was placed at each start and steered with normal gas/brake and left/right actions. Road trials fail on air ticks, wall contacts, over 0.12 m vertical movement per physics tick, excessive deviation or a missed end. Early assisted-yaw cap results are retained only as baseline evidence. The GPS and new geometry are paired by data/riverside_manifest.json. The original free_drive_f79f3ddfd1a21456 generation and base GPS remain unchanged. Source launch checks the normalized file hashes and the runtime GPS generation.

Use the sibling .tools/rva-gis-python/Scripts/python.exe for tools/southside.py with the original 7118c6090… TIFF (local copy in reports/runs/RiversideScratch/dem.tif), then run tools/road_overlay.py, tools/pin_riverside.py, tools/riverside_metrics.py and tools/road_review.py in that order. The GPS builder uses the isolated outputs/rva_gis_metro_expansion/rva_roads.geojson. Keep the original ring_source.json as the input. The two .gd road builders create render geometry and collision from the same points at runtime. No city rebake is needed.

Read timing.txt and metrics.json for the uncaptured runs. The full candidate.txt includes the superseded west exit failure. west.txt is its passing replacement. The full eastbound video uses unchanged eastbound lane geometry from before the final west exit offset. Camera orbit and the later integrated drive were tested separately. Source startup and existing campus auto-build were observed. Save round-trip, all landmarks, river activities, autonomous traffic behavior, and a human playthrough were not requalified.

## Arc 140V results

Godot 4.7.2 GL Compatibility, Intel Arc 140V, 800 × 450 window, 60 fps cap and vsync off. No video capture or fixed simulation rate in timing.txt. Each row passed with no wall contacts or airborne physics ticks. Median frame intervals were 16.63–16.66 ms. Each maximum attachment is the longest observed during that route. The frame log does not pair individual attachments with specific frame durations.

| Drive | p95 ms | Worst frame ms | Longest attach ms | Terrain tile |
|---|---:|---:|---:|---|
| West exit | 37.59 | 279.03 | 240.75 | neighborhood_terrain_461.scn |
| West entry | 37.56 | 173.56 | 135.97 | neighborhood_terrain_440.scn |
| East exit | 38.12 | 151.10 | 141.11 | neighborhood_terrain_484.scn |
| East entry | 38.77 | 176.98 | 138.64 | neighborhood_terrain_484.scn |
| VA-195 east | 43.63 | 249.20 | 204.80 | terrain_252_0.scn |
| VA-195 west | 42.60 | 180.21 | 128.81 | neighborhood_terrain_318.scn |
| I-95 under Broad | 42.59 | 185.62 | 171.00 | neighborhood_terrain_689.scn |

First performance follow-up should isolate terrain conversion and collision replacement in _fit_freeway_cut. Compare against the existing terrain cache and precompute only the affected tiles, using separate manifest paths in Pilot-Roads. Preserve the underpass and cross-street protection. Compare three warm runs per route before reporting improvement.

## Replay

From PowerShell in Pilot-Roads, use the following for the four movements and downtown crossings. The waypoint notation is way ID, optional slice start and exclusive end, and an optional reverse flag for two-way streets. Each space-separated argument is one independent drive.

```powershell
$env:APPDATA = "$PWD\profiles"
$godot = (Resolve-Path ..\.tools\godot-4.7.2\*console.exe).Path
$project = "godot/station_trial"
& $godot --headless --path $project --script res://tools/verify_riverside_routes.gd
& $godot --path $project --resolution 800x450 --disable-vsync --max-fps 60 --script res://tools/road_trial.gd -- '-64024:18:29,-65000,561373262:::r' '294874987:17:23,-65004:0:2,-65001,-64026:30:41' '-64062:24:35,-65002,-65004:::r,294874987:16:23:r' '294874987:16:23,-65004,-65003,-64064:9:20' '693393550:22,37961317,185937429,185937427,37961316:0:7' '175298359:12,37961320,185937430,185937434,693393547:0:9' '601103323'
& $godot --path $project --resolution 800x450 --disable-vsync --max-fps 60 --script res://tools/road_trial.gd -- '-64061,-64062,-64063,-64064,-64065,-64066,-64067,-64068,-64069,-64070,-64071,-64072,-64054,-64055,-64056'
& $godot --path $project --resolution 800x450 --fixed-fps 15 --script res://tools/verify_suav_transitions.gd
& $godot --path $project --resolution 800x450 --fixed-fps 60 --script res://tools/drive_33rd.gd
```
