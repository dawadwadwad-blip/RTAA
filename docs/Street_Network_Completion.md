# Street network completion: whole Richmond circle

This pass extends the cooked Free Drive street network and terrain from the three
neighbourhoods (Church Hill, Church Hill North, Shockoe Bottom) to the whole area
inside the blue loop on `docs/references/richmond-area-reference-2026-11-27.jpg`.
The playable area is the ellipse fitted to that loop joined with the three existing
neighbourhood polygons. It is 39.31 km2 (lon -77.4867..-77.3988, lat
37.5172..37.5762). That includes the area west of 25th Street and north of
Jefferson Avenue that the earlier pass did not cover.

Work is in the git worktree `RTAA-StreetCompletion` on branch
`codex/street-network-completion`, cut from `RTAA-EastMain` (`3b596d5`). Owner edits
that were already in the worktree are kept. Checkpoint `2786996` holds the earlier
expanded build. The defect repair pass described below is in the final review
commit on the same branch. Nothing is merged or pushed.

## Result

| Check | Result |
| --- | --- |
| Intended street coverage, Richmond circle | 100.0% (19,324 edges, 131,133 road probes) |
| Terrain coverage, Richmond circle | 100.0% (missing terrain 0 m2, road faces without terrain 0 m2) |
| Audit defects | 31 (first circle audit: 347): EX-07 12 points on 4 edges, EX-11 10 points on 10 edges, EX-12 6 points on 4 edges, EX-13 3 points on 3 edges (EX-07, EX-11, EX-12, EX-13) |
| Painted crosswalks on street junctions | 8,189 bars, 84,748.99 m2 of zebra paint |
| Bridge decks | 46 cooked bridge edges on a graded deck plane; 3 bridge chains over a ground street keep the DEM drape (EX-07) |
| Street names cooked | 675 |
| Styled facades | 119 (16 photo reviewed, 100 partial reference, 1 authored) |
| Scene generation | `free_drive_f79f3ddfd1a21456`: 3,233 files, 3,321 layers (2,106 street cells, 970 terrain tiles, 24 modeled terrain, 119 facade layers and the preserved authored layers) |
| Scene extent `gis_extent_xz` | Rect2(-5921.806, -5336.609, 8286, 7246) |
| Runtime geometry validation | 701790 street rays: 0 missing road, 0 buried, 0 floating, 16 steps, 2905 bridge deck probes; 2547 junctions, 0 missing; 81209 terrain samples, 0 missing; 282 seam samples, 0 over the limit |
| Runtime vehicle, high-speed and on-foot runs | 3 standard routes and 7 targeted high-speed repair routes run, on-foot walk run; passed=False |

## Scope and data

- Playable polygon: `data/richmond_drive_circle.geojson` (one polygon, "Richmond
  circle", 39.31 km2).
- Area configuration: `data/richmond_free_drive_circle.json` (the same street and
  facade rules as `data/richmond_free_drive.json`, with `neighborhoods` set to the
  circle file).
- GIS snapshot: `outputs/rva_gis_circle` (2 m DEM and 2 m NAIP 2023 aerial, bbox lon
  -77.487..-77.397, lat 37.516..37.577). Fetched with `tools/fetch_rva_gis.py`:
  43,818 footprints, 28,841 road segments, 6 aerial tiles, 0 rejected features,
  `outputs/rva_gis_circle_fetch.log`, `FETCH_EXIT=0`.
- Cooked package: `outputs/neighborhoods_circle/streets.json` (138117113 bytes,
  sha256 `6535d630be5d17a2...`) with 69 parts in `outputs/neighborhoods_circle/streets_parts`
  (695 MB). The earlier package `outputs/neighborhoods_extension/streets.json` is not changed.

## Root cause of the earlier gap

The previous pass cooked only the three neighbourhood polygons (8,486 edges,
73 street names). Everything else inside the blue loop, including the west side of
the loop and the northern blocks, was terrain only: no road, curb or sidewalk
collision. The circle snapshot also needed a larger 2 m surface grid (4,144 x 3,624
samples, 8,286 x 7,246 m extent) and new terrain tiles. In the new snapshot the
NAIP aerial service moved to GeoPlatform; `tools/fetch_rva_gis.py` now uses the
GeoPlatform NAIP 2023 image service (no NaturalColor rule, RGB bands 0,1,2) and
chunked sha256 hashing. The package's aerial tiles (file, xz placement and span)
were corrected in `tools/prepare_richmond_free_drive.py`.

## What changed

1. **Hybrid terrain surface** (`tools/prepare_richmond_free_drive.py`,
   `--extend-neighborhoods --expanded-data-dir outputs/rva_gis_circle
   --preserve-package outputs/development/cache/streets.json`). The existing
   terrain rectangle (Godot x -1377.806..692.194, z -938.609..503.391) keeps the
   old DEM vertices; the circle DEM is sampled on the same 2 m grid outside it and
   the difference is blended to zero over 24 m at the old boundary, so shared chunk
   edges keep exact elevations. The cook makes 970 new terrain tiles
   (`neighborhood_terrain_*.scn`, 126 m cells).
2. **Circle street cook.** All intended ground streets in the circle are cooked:
   19,324 edges, 17,631 nodes, 675 street names, 2,106 street cells, 9,577,475
   triangles, 131,133 road probes, 8,189 crosswalk bars (84,748.99 m2). Authored
   street detail in the old area is planned again in extension mode and kept.
   `PASS: {"max_drape_error_m": 0.000303, ..., "connected_both_directions": true}`.
3. **Bridge decks** (`bridge_deck_surface` in the cook). 49 bridge-flagged edges
   stay in the cooked network. Bridge ways are grouped into chains through shared
   nodes. A chain that does not cross a ground street below gets a straight deck
   plane graded between the DEM heights at its two heads: 46 edges on 34 chains.
   The DEM grid nodes inside each deck corridor are lifted to the deck plane,
   never below the DEM (lift up to 10.88 m over the river bed or rail cut). The
   surface stays piecewise-linear on the same DEM triangulation, so the draped
   bridge road meets the terrain exactly (max drape error 0.0003 m) and joins the
   ground streets at the heads. The unmodified grid still builds the terrain tiles,
   so the surface must not go below the DEM. Setting the corridor nodes to the pure
   deck plane was tried early (`outputs/street-completion/circle/deck_cut/`): it
   removed 1 step defect but put the road up to 1 m below the terrain tiles at a
   DEM hump (50 buried runtime probes, 26-28 on the South 14th Street ramp chain),
   so it was rejected.
4. **Bridge chains over a ground street.** Three bridge chains cross a ground
   street between their own nodes: `osm/way/185937323/0` (Shockoe Slip over East
   Canal Street) and `osm/way/267610383/0`, `osm/way/267610385/0` (West Commerce
   Road over Semmes Avenue). One surface can not hold both the deck and the street
   under it, so they keep the plain DEM drape. The cook lists them in
   `checks.bridge_deck_terrain_crossings`.
5. **Sharding and assembly.** `tools/shard_free_drive_package.py` splits the
   package into 69 parts; `godot/station_trial/tools/assemble_free_drive.gd` builds
   a new generation. `richmond_free_drive.tscn` points at `free_drive_f79f3ddfd1a21456` (3,321 layers).
6. **Streaming.** No 64 m chunk architecture change. The streamer uses the larger
   `gis_extent_xz`, the terrain tile list and the new generation folder.
7. **Validation inputs and validator.** `tools/street_completion_validation_inputs.py`
   marks bridge edges (`bridge: true`, 49 edges) and adds seven `repair_*` routes
   across the repaired defects. The runtime validator counts bridge edges with a
   gap above 1.25 m as `bridge_deck_probes`. Building colliders under `buildings_*`
   are rejected as terrain by `_is_terrain_collider`. A mismatch example records
   road and terrain heights and collider paths.
8. **Unchanged.** Cinematic mode, HUD, Church Hill facades, missions, vehicle
   physics, traffic, the 64 m chunk architecture and the verified building models.
   Pre-existing overlays `FreeDrive/ChurchHill/North26Surface` and
   `TargetAreaRoads` are preserved, and `TargetAreaRoads` skips every OSM way the
   cooked network touches (`cooked_street_ways`).

## Defect repair pass (Dec 30)

### Six floating probes on North 14th Street

The six probes were on North 14th Street edge bands 3.4 m from the centreline,
beside the East Main Street corner: road 29.012-29.366 m, cached tile
`terrain_252_0` 27.196-27.824 m. Cause: `_fit_freeway_cut` in
`godot/station_trial/tools/i95_shockoe_viaduct.gd` lowered terrain under I-95
ways in `Rect2(-683,-757,48,46)` and reached under North 14th Street, which was
not in `data/metro_drive.json` road cells. Fix: `index_ground_protection` in the
same tool, built in `godot/station_trial/tools/bake_drive_terrain.gd` from the
circle validation edges. It protects 19,275 ground-level street segments
(width/2 + sidewalk + 0.6 m; bridge edges and the 8 freeway ways excluded), so the
cut skips vertices on a ground street. The four cached terrain tiles
(`terrain_252_0`, `terrain_252_126`, `terrain_126_0`, `terrain_756_630`) were
rebaked (`bake_drive_terrain.gd`, exit 0, `FREEWAY_PROTECT 19275`) and the
terrain cache manifest now pins the new script checksum. Floating probes: 6 -> 0;
buried probes: 0. Capitol lawn, Libby Hill lawn and the bridge decks are unchanged.

### Elevation step classification (151 audit defects before this pass)

| Class | Count | Definition |
| --- | ---: | --- |
| Bridge-flagged edges | 17 points on 4 bridge edges | EX-07 bridge deck conflicts and ramp hump |
| Plain, high | 5 | grade absolute delta over 1.5 m |
| Plain, medium | 29 | delta 1.0-1.5 m |
| Plain, steep grade | 1 | delta <= 1.0 m and grade > 0.6 |
| Plain, moderate grade | 99 | delta <= 1.0 m and grade 0.36-0.6 |

Plain defects were on 66 edges on 33 streets; max delta 2.245 m, max grade 1.321.
Largest street counts: South Arthur Ashe Boulevard 13, Unnamed public street 11,
South Belvidere Street 11, West Commerce Road 11, South Meadow Street 8, South
Robinson Street 5, South 5th Street 5, North 7th Street 5, North 5th Street 5,
Sheppard Park Circle 5. Four plain points were inside the old terrain extent
(South 11th Street 1, Mayo Bridge 3) and could not change. The runtime validator
before this pass reported 116 step probes (deliberately stricter than the audit:
step > 1.0 m per 2 m station or grade > 0.36).

### Localized grade smoothing

`grade_smoothing_surface` in `tools/prepare_richmond_free_drive.py` runs after
`bridge_deck_surface`. It samples each ground (non-bridge) street at 2 m stations
and flags every station pair at or above grade 0.32 or delta 0.64 m. For each
flagged edge it selects the whole edge plus 2-hop (four-hop) connected street
chains, builds the road corridor (width/2 + 2 m) with a 3 m tapered shoulder, and
relaxes the grid nodes inside with sequential pairwise slope projection (limit
0.32 grade, 0.32*sqrt(2) on diagonals) until the worst excess is below 0.001 m.
Grid nodes of the old terrain extent plus 6 m and all 6,856 bridge-lifted nodes
are fixed anchors, so true bridge deck heights and the terrain seam are
untouched; a plain street next to a bridge head ramps toward the lifted deck
within the same grade limit. Terrain tiles in the package are rebuilt from the
smoothed ground surface (`base + (smoothed - deck_drape)`) while bridge deck lifts
stay out of the tiles, so the road mesh and terrain collision agree exactly on
every plain street. Cook measurement: 259 flagged stations on 61 edges, 58,064
relax nodes, 2,000 sweeps (limit reached), max grid shift 5.245 m.

Audit result: plain-street defects 134 -> 19
(EX-07 12 points on 4 edges, EX-11 10 points on 10 edges, EX-12 6 points on 4 edges, EX-13 3 points on 3 edges); bridge defect points 17 -> 12.

### Terrain seam

`expanded_neighborhood_scope` used a linear blend `base + (existing - expanded) * w`
that matched the old boundary height but not its slope, giving a triangulation
kink of 0.084 m at one of 282 seam samples. It now continues the old boundary grid
cells linearly with the old boundary slope (west/east and north/south slopes
averaged over the two boundary rows or columns) using weight
`(1 - clip(d/24, 0, 1)^2)^2`, and only for nodes in the 24 m band outside the old
extent; the old terrain and the aligned fallback are unchanged. Simulation gave
0 of 282 samples over the limit, maximum deviation 0.0592 m. Runtime: 282
samples, 0 missing, 0 over the limit (max deviation
0.059 m, max delta 0.497 m).

## Coverage maps

- Before the bridge-deck work (first circle cook):
  `outputs/street-completion/circle/before/audit.json` (347 defects), plus
  `street-coverage-circle.svg` and `terrain-coverage-circle.svg` in the same folder.
- Intermediate runs: `outputs/street-completion/circle/step2/` (deck plane with
  `max(DEM, deck)`: 151 defects) and `outputs/street-completion/circle/deck_cut/`
  (pure deck plane: 150 defects, runtime buried 50; rejected, see EX-07).
- Final: `outputs/street-completion/circle/audit.json` (31 defects),
  `street-coverage-circle.svg`, `terrain-coverage-circle.svg`.

## Defect inventory and resolution

| Category | Before | Final | Resolution |
| --- | ---: | ---: | --- |
| `road_elevation_discontinuity`, bridge edges | 213 on 38 edges | 12 on 4 edges | Resolved for 45 edges (46 of 49 bridge edges sit on a deck plane). Remaining: 3 chains over a ground street and the South 14th ramp hump (EX-07). |
| `road_elevation_discontinuity`, plain edges | 134 on 66 edges | 19 | Resolved by localized grade smoothing except old terrain border (EX-12), bridge-head fill (EX-11) and 3 isolated low-grade points (EX-13). |
| `missing_street_segment` | 0 | 0 | No intended street segment lacks road collision. |
| `missing_terrain` | 0 | 0 | Terrain covers the whole circle. |

Full machine-readable report: `outputs/street-completion/circle/resolution-report.json`
and `resolution-report.md` (`tools/street_completion_report.py`).

## Documented exceptions and classifications

- **EX-01** East Main Street (OSM way 699605461) nominal OSM width is 14.7 m, wider than the preserved legacy East Main corridor road mesh baked into the base scene. A few road-width ray points at the outer edge of the nominal width land on the terrain surface (layer 1) instead of the road layer (layer 2). Support collision exists and the drive corridor is continuous. Handling: Counted as road_reference_over_support in the runtime report, not as missing collision.
- **EX-02** Steep but continuous streets: North 23rd Street and East Clay Street (grades about 25-30%). Elevation changes exceed 0.35 m per 2 m station without any break. Handling: Audit and runtime validator flag only real steps (> 1.0 m over 2 m) or grades above the configured limit (audit max_grade 0.35; runtime step limit grade 0.36 with 2 m stations).
- **EX-03** Pre-existing authored overlays FreeDrive/ChurchHill/North26Surface (Church Hill photo track) and TargetAreaRoads (layer 16) lie above some road samples. Earlier runs reported road samples as buried; vertical column probes show the road sits 0.12-0.13 m above the terrain and the overlays are separate authored meshes. See EX-05 and EX-06 for the measured overlap and the duplicate-overlay removal. Handling: Terrain collision is identified by streamer ancestry; overlays are preserved, not changed.
- **EX-04** Public OSM ways in the circle that are not ground streets: 46 bridge ways (river bridges, viaducts and rail overpasses, for example the Manchester Bridge, Robert E. Lee Memorial Bridge, Leigh Street Viaduct, East Broad Street bridges and Chamberlayne Avenue bridges; Broad Street is built by the authored Broad Street / US 250 corridor and the other river bridges by the runtime metro builders), 12 no-motor-access ways, 2 tunnel ways (North 13th Street 68.1 m, Shockoe Slip 28.0 m) and 1 layer-tagged way (West Main Street 28.0 m). Excluded from the ground street network by the pipeline (not ground streets or no motor access). Ground bridges that connect to the street network stay cooked and get a deck (see EX-07). Handling: Listed with reason and length under excluded_public_ways in the audit report. 24 intended edges are skipped with reason not_connected_to_spawn (disconnected islands).
- **EX-05** Pre-existing authored North 26th Street photo-track surface (FreeDrive/ChurchHill/North26Surface, layer 2 road strip). It follows North 26th Street for about 1.1 km and sits above or below the cooked North 26th Street road. 332 of the cooked road probes lie inside the 6 m photo-track strip: 306 have the strip above the cooked road (0.025-0.487 m above), 13 have it below (0.025-0.184 m below) and 13 agree within 0.025 m. The strip is the top drivable surface there. Handling: The photo track is preserved. The Free Drive regression check accepts the topmost authored layer-2 overlay at a probe only when the cooked streamed road underneath still matches the probe height within the same 0.025 m tolerance.
- **EX-07** Cooked bridge decks and bridge chains over a ground street. 49 bridge-flagged edges are cooked; 46 sit on a graded deck plane between their chain heads (DEM grid nodes lifted to the deck, never below the DEM). Three bridge chains cross a ground street below them and keep the plain DEM drape: osm/way/185937323/0 (Shockoe Slip over East Canal Street), osm/way/267610383/0 and osm/way/267610385/0 (West Commerce Road over Semmes Avenue). The South 14th Street ramp chain (osm/way/76185594/1) keeps the higher DEM at a hump about 1 m above the straight deck line. 12 audit defect points remain on these 4 bridge edges: Shockoe Slip 4 (delta 0.95-1.61 m, grade 0.51-0.87), West Commerce Road 7 (delta 0.82-1.32 m, grade 0.42-0.68), South 14th ramp 1 (delta -1.13 m, grade 0.60). These are the true physical conflict between a bridge deck and the street or terrain under it. Grade smoothing relaxed the nearby plain road approaches, which reduced the 17 earlier points to 12. The runtime validator counts raised bridge probes as bridge_deck_probes, not as floating or buried roads. Handling: Reported as documented exceptions, not hidden. Pure-deck setting was tried and rejected earlier: it buried the South 14th ramp road up to 1 m under the terrain tiles (50 buried runtime probes). Evidence: outputs/street-completion/circle/exception-evidence.json and screenshots ex-07_Shockoe_Slip_185937323_0, ex-07_West_Commerce_Road_267610383_0, ex-07_West_Commerce_Road_267610385_0, ex-07_Unnamed_public_street_76185594_1.
- **EX-08** DEM cliffs and steps on plain (non-bridge) streets: rail cuts, highway ramps and the river bluff. The 2 m DEM surface can jump several metres between two neighbouring grid nodes. Before this repair pass there were 134 audit defect points on 66 plain edges on 33 streets. Localized grade smoothing (tools/prepare_richmond_free_drive.py, grade_smoothing_surface) relaxed 61 flagged edges and their 4-hop street chains with a 0.32 grade limit and a 3 m tapered shoulder, without changing the old terrain extent, lifted bridge nodes or the seam edge. All 134 plain defects away from the old terrain border and bridge heads are resolved. Handling: Resolved in the cook. Remaining plain-street points are only the old terrain border (EX-12), bridge-head fill (EX-11) and 3 isolated low-grade points (EX-13).
- **EX-09** Cached terrain tiles from the base scene. The streamer loads four prepared tiles from assets/rva_gis/terrain_cache (terrain_252_0, terrain_252_126, terrain_126_0, terrain_756_630) that apply authored edits to the DEM: the I-95 freeway cut, the Capitol lawn and the Libby Hill lawn (tools/bake_drive_terrain.gd, tools/i95_shockoe_viaduct.gd). The freeway cut used to lower terrain under North 14th Street beside the East Main corner, giving 6 floating probes (1.5-1.8 m gap). The cut now protects 19,275 ground-level street segments (width/2 + sidewalk + 0.6 m, bridges and the 8 freeway ways excluded) and the four cached tiles were rebaked. The 6 floating probes are gone in the new runtime validation. Handling: Resolved by ground-street protection in _fit_freeway_cut and a windowed rebake of the four cached tiles. The Capitol lawn and Libby Hill lawn edits and the true bridge decks are kept.
- **EX-10** Terrain seam between the old terrain rectangle and the expanded circle terrain. The old terrain vertices are kept exactly; the expanded DEM is blended over 24 m outside the old extent. The old linear blend matched the boundary height but not the old boundary slope, making a kink of 0.084 m on 1 of 282 seam samples (limit 0.08 m). The blend now continues the old boundary grid cells linearly with the same slope and a zero-slope weight ((1 - (d/24)^2)^2). Simulation gave 0 of 282 samples over the limit and maximum deviation 0.0592 m; the runtime validator confirms the result. Handling: Resolved in expanded_neighborhood_scope in tools/prepare_richmond_free_drive.py. The old terrain inside the existing extent is unchanged.
- **EX-11** Bridge-head fill steps on 10 plain edges next to bridge edges: South Harrison Street, South 7th Street, South Meadow Street (3 edges), South 4th Street, South Allen Avenue (2 edges), South 5th Street and South 3rd Street. Each has one audit point (delta 0.50-0.96 m, grade 0.35-0.93) where the ground street meets the raised grid fill or lifted deck node of a bridge head 1-2 m away. The lifted bridge nodes are protected to keep the true bridge deck elevations, so the short approach ramp keeps a step above the 0.35 audit limit. Grade smoothing with lifted bridge nodes as fixed anchors reduced the earlier 14 points to 10; the runtime 0.36 limit flags the subset listed in the runtime report. Handling: Documented individually in exception-evidence.json, with one screenshot per edge (screenshots/ex-11_*.png). No terrain was buried and no bridge deck height was changed.
- **EX-12** Old terrain border: streets that cross or run along the existing terrain rectangle, where the old terrain vertices must stay unchanged to protect the old tiles and the terrain seam: South 11th Street (2 points), Mayo Bridge (3 points on osm/way/1204470639/0 and osm/way/37957184/3) and Pear Street (1 point). 6 audit points (delta 0.57-1.09 m, grade 0.37-0.76) lie inside the existing terrain extent or within 7 m of its border. Grade smoothing protects the existing extent plus a 6 m margin, so these points are unchanged from the base terrain. Handling: Documented as old-terrain constraint exceptions with evidence and screenshots (screenshots/ex-12_*.png). Changing them would modify the existing terrain tiles or the seam boundary.
- **EX-13** Isolated residual low-grade points at 3 plain edges away from bridges and the old terrain border: North 7th Street (delta -0.62 m, grade 0.374), North Lombardy Street (-0.75 m, 0.380) and Chamberlayne Avenue (-0.69 m, 0.356). Each is one audit point slightly above the 0.35 audit grade limit, at the outer boundary of the 4-hop repair street chain where the relaxed profile meets the original DEM. Handling: Reported with evidence and screenshots (screenshots/ex-13_*.png); the streets stay continuous and drivable.
- **EX-06** Pre-existing runtime metro road builders (TargetAreaRoads, BroadStUS250Bridge, I95ShockoeViaduct) build I-95, the Broad Street / US 250 corridor, motorway ramps and all metro ways outside the cooked network. 161 of those overlay ways used to duplicate cooked streets (60.5% of cooked street length, overlay up to 3.7 m above or 0.9 m below the cooked road). Two road meshes at different heights made lips, bumps and z-fighting on 60% of the cooked streets. Handling: The scene records every OSM way the cooked network touches (world meta cooked_street_ways, from network edges and network.covered_ways); TargetAreaRoads skips those ways. In the earlier three-neighbourhood measurement the overlay overlap on cooked length was 91 m of 48,746 m (0.2%), at the North 25th / Fairmount boundary roundabout. In the circle run TargetAreaRoads built 179 overlay ways (26 bridges, 98 piers), I95ShockoeViaduct 117 ways and BroadStUS250Bridge 54 ways; their ways are not cooked streets. Overlay-only bridges, ramps and the authored Broad Street corridor stay in the runtime builders.

### Individual exception locations and evidence

| Exception | Street | Edge | Bridge | Points | Delta m | Grade | Inside old extent | Screenshot |
| --- | --- | --- | --- | ---: | --- | --- | --- | --- |
| EX-11 | South Harrison Street | `osm/way/1298600094/2` | False | 1 | -0.627 | 0.359 | no | `screenshots/ex-11_South_Harrison_Street_1298600094_2.png` |
| EX-11 | South 7th Street | `osm/way/149509961/0` | False | 1 | -0.795 | 0.403 | no | `screenshots/ex-11_South_7th_Street_149509961_0.png` |
| EX-11 | South Meadow Street | `osm/way/253538451/0` | False | 1 | 0.664 | 0.354 | no | `screenshots/ex-11_South_Meadow_Street_253538451_0.png` |
| EX-11 | South 4th Street | `osm/way/37961309/0` | False | 1 | -0.641 | 0.361 | no | `screenshots/ex-11_South_4th_Street_37961309_0.png` |
| EX-11 | South Allen Avenue | `osm/way/37961352/0` | False | 1 | 0.54 | 0.357 | no | `screenshots/ex-11_South_Allen_Avenue_37961352_0.png` |
| EX-11 | South Meadow Street | `osm/way/542530604/1` | False | 1 | -0.504 | 0.363 | no | `screenshots/ex-11_South_Meadow_Street_542530604_1.png` |
| EX-11 | South Meadow Street | `osm/way/542530604/2` | False | 1 | -0.602 | 0.352 | no | `screenshots/ex-11_South_Meadow_Street_542530604_2.png` |
| EX-11 | South Allen Avenue | `osm/way/6032868/7` | False | 1 | -0.956 | 0.933 | no | `screenshots/ex-11_South_Allen_Avenue_6032868_7.png` |
| EX-11 | South 5th Street | `osm/way/692891951/0` | False | 1 | 0.699 | 0.402 | no | `screenshots/ex-11_South_5th_Street_692891951_0.png` |
| EX-11 | South 3rd Street | `osm/way/693428901/1` | False | 1 | -0.819 | 0.419 | no | `screenshots/ex-11_South_3rd_Street_693428901_1.png` |
| EX-12 | South 11th Street | `osm/way/114143964/4` | False | 2 | 0.792, 0.863 | 0.4, 0.435 | no, yes | `screenshots/ex-12_South_11th_Street_114143964_4.png` |
| EX-12 | Mayo Bridge | `osm/way/1204470639/0` | False | 2 | 0.843, 1.094 | 0.587, 0.761 | yes, yes | `screenshots/ex-12_Mayo_Bridge_1204470639_0.png` |
| EX-12 | Pear Street | `osm/way/1367637557/0` | False | 1 | -0.826 | 0.421 | no | `screenshots/ex-12_Pear_Street_1367637557_0.png` |
| EX-12 | Mayo Bridge | `osm/way/37957184/3` | False | 1 | -0.571 | 0.367 | yes | `screenshots/ex-12_Mayo_Bridge_37957184_3.png` |
| EX-13 | North 7th Street | `osm/way/323475612/15` | False | 1 | -0.619 | 0.374 | no | `screenshots/ex-13_North_7th_Street_323475612_15.png` |
| EX-13 | North Lombardy Street | `osm/way/45103269/1` | False | 1 | -0.747 | 0.38 | no | `screenshots/ex-13_North_Lombardy_Street_45103269_1.png` |
| EX-13 | Chamberlayne Avenue | `osm/way/755753936/5` | False | 1 | -0.687 | 0.356 | no | `screenshots/ex-13_Chamberlayne_Avenue_755753936_5.png` |
| EX-07 | Shockoe Slip | `osm/way/185937323/0` | True | 4 | 0.95, 1.606, 1.581, 0.995 | 0.511, 0.865, 0.851, 0.536 | yes, yes, yes, yes | `screenshots/ex-07_Shockoe_Slip_185937323_0.png` |
| EX-07 | West Commerce Road | `osm/way/267610383/0` | True | 3 | -0.88, -1.136, -1.085 | 0.46, 0.594, 0.568 | no, no, no | `screenshots/ex-07_West_Commerce_Road_267610383_0.png` |
| EX-07 | West Commerce Road | `osm/way/267610385/0` | True | 4 | 0.818, 1.026, 1.318, 0.83 | 0.421, 0.528, 0.678, 0.427 | no, no, no, no | `screenshots/ex-07_West_Commerce_Road_267610385_0.png` |
| EX-07 | Unnamed public street | `osm/way/76185594/1` | True | 1 | -1.134 | 0.595 | yes | `screenshots/ex-07_Unnamed_public_street_76185594_1.png` |

Evidence JSON: `outputs/street-completion/circle/exception-evidence.json`. Screenshots:
`outputs/street-completion/circle/screenshots/` (21 PNG images, one per exception
edge, captured in the built scene with `RVA_CAPTURE_SPOTS`).

## Runtime validation

Command (headless, fixed 60 Hz, full run):

```
RVA_COMPLETION_INPUTS=<worktree>/outputs/street-completion/circle/validation-inputs.json \
RVA_COMPLETION_REPORT=<worktree>/outputs/street-completion/circle/runtime-validation.json \
../.tools/godot-4.7.2/Godot_v4.7.2-stable_win64_console.exe --headless --fixed-fps 60 \
  --path godot/station_trial --script res://tools/verify_street_completion.gd
```

`RVA_COMPLETION_ONLY=geometry`, `walk` or `drive` runs only that part.

Full run on generation `free_drive_f79f3ddfd1a21456`: passed=False, errors=0,
exit code 1. Report: `outputs/street-completion/circle/runtime-validation.json`.

| Check | Measured result |
| --- | --- |
| Street rays | 701790 rays on 19324 edges, 701790 stations |
| Road collision missing | 0 |
| Reference over support | 19 (East Main nominal width, EX-01) |
| Road without terrain | 0 |
| Buried road probes | 0 |
| Floating road probes | 0 |
| Road step probes | 16 (step > 1.0 m per 2 m or grade > 0.36; EX-07/EX-11/EX-12/EX-13) |
| Bridge deck probes | 2905 (bridge edges with gap above 1.25 m) |
| Junctions | 2547 junctions, 11179 rays, 0 missing |
| Terrain samples | 81209 samples, 0 missing (y -1.1 to 76.84 m) |
| Terrain seams | 282 samples, 0 missing, 0 over limit (max deviation 0.059 m, max delta 0.497 m) |
| Standard vehicle routes | `broad_east` out 598.46 m, completed=True, max 20.1 m/s, falls=0, support failures=0, terrain missing=0; `broad_east` back 598.56 m, completed=True, max 20.1 m/s, falls=0, support failures=0, terrain missing=0; `church_hill_north` out 1099.32 m, completed=True, max 20.1 m/s, falls=0, support failures=0, terrain missing=0; `church_hill_north` back 1099.6 m, completed=True, max 20.1 m/s, falls=0, support failures=0, terrain missing=0; `shockoe_bottom` out 2165.84 m, completed=True, max 20.1 m/s, falls=0, support failures=0, terrain missing=0; `shockoe_bottom` back 2165.86 m, completed=True, max 20.1 m/s, falls=0, support failures=0, terrain missing=0 |
| High-speed streaming stress | `shockoe_bottom` out full throttle: completed=True, 2159.3 m, max 26.82 m/s, falls=0, terrain missing=0, support failures=0 |
| On foot | completed=True, 18.0 m, exit by door=True, falls=0, blocked=0, sidewalk ticks=425, terrain missing=0 |
| Streaming (headless) | cell attachments {'by_kind': {'building': {'count': 17, 'max_us': 3198, 'sum_us': 21095}, 'buildings': {'count': 344, 'max_us': 45370981, 'sum_us': 156605527}, 'corner': {'count': 9, 'max_us': 4944, 'sum_us': 8961}, 'dressing': {'count': 66, 'max_us': 1588, 'sum_us': 9814}, 'facade': {'count': 1210, 'max_us': 105540, 'sum_us': 340699}, 'landmark': {'count': 29, 'max_us': 542722, 'sum_us': 1729920}, 'paths': {'count': 273, 'max_us': 399347, 'sum_us': 1047620}, 'street': {'count': 18762, 'max_us': 6182132, 'sum_us': 216695584}, 'streetscape': {'count': 13, 'max_us': 2693, 'sum_us': 4225}, 'terrain': {'count': 16073, 'max_us': 6585201, 'sum_us': 772335640}, 'viaducts': {'count': 13, 'max_us': 521, 'sum_us': 3375}}, 'count': 36809, 'max_us': 45370981, 'sum_us': 1148802460, 'terrain_count': 16073, 'terrain_max_us': 6585201, 'terrain_sum_us': 772335640}; headless attach costs, not frame times |

Targeted high-speed driving across the repaired locations (full throttle, out leg):

- `repair_idlewood`: completed=True, 319.0 m, max speed 26.82 m/s, falls=0, terrain missing=0, below terrain=0, support failures=0, center missing=0
- `repair_juniper`: completed=True, 107.32 m, max speed 26.82 m/s, falls=0, terrain missing=0, below terrain=0, support failures=0, center missing=0
- `repair_monteiro`: completed=True, 313.9 m, max speed 26.82 m/s, falls=0, terrain missing=0, below terrain=0, support failures=0, center missing=0
- `repair_north14`: completed=True, 74.83 m, max speed 26.82 m/s, falls=0, terrain missing=0, below terrain=0, support failures=0, center missing=0
- `repair_sheppard`: completed=True, 97.81 m, max speed 26.82 m/s, falls=0, terrain missing=0, below terrain=0, support failures=0, center missing=0
- `repair_south_4th`: completed=True, 343.42 m, max speed 26.82 m/s, falls=0, terrain missing=0, below terrain=0, support failures=0, center missing=0
- `repair_south_randolph`: completed=True, 273.2 m, max speed 26.82 m/s, falls=0, terrain missing=0, below terrain=0, support failures=0, center missing=0

Acceptance flags true: `chunk_seam_gaps_zero`, `high_speed_streaming_pass`, `on_foot_traversal_pass`, `pedestrian_fall_events_zero`, `road_support_failures_zero`, `road_terrain_mismatch_zero`, `road_without_terrain_zero`, `street_coverage_100pct`, `streets_missing_collision_zero`, `targeted_high_speed_repairs_pass`, `unintended_disconnected_junctions_zero`, `unintended_terrain_holes_zero`, `vehicle_fall_events_zero`, `vehicle_routes_completed_both_directions`.

Acceptance flags false: `road_elevation_steps_zero`.

## Performance

No windowed performance measurement was made for the circle pass. Frame-time
statistics from the headless validator are not gameplay timings.

## Deliverables

- `outputs/neighborhoods_circle/streets.json` (138117113 bytes, sha256 `6535d630be5d17a2...`),
  `outputs/neighborhoods_circle/streets_parts/` (69 parts), `cook.log`, `shard.log`,
  `assemble.log`, `rebuild.sh`, `rebuild.log` (REBUILD_EXIT=0).
- Rebuilt `godot/station_trial/assets/rva_gis/pilot/richmond_free_drive.tscn` and
  generation `godot/station_trial/assets/rva_gis/pilot/free_drive_f79f3ddfd1a21456`.
- Rebaked `godot/station_trial/assets/rva_gis/terrain_cache/` (4 tiles and manifest).
- `outputs/street-completion/circle/`: `audit.json`, `audit.log`,
  `street-coverage-circle.svg`, `terrain-coverage-circle.svg`, `validation-inputs.json`,
  `validation-inputs.log`, `runtime-validation.json`, `runtime-validation.log`,
  `resolution-report.json`, `resolution-report.md`, `exception-evidence.json`,
  `exception-shots.json`, `screenshots/` (21 PNG and capture logs); `before/`,
  `step2/`, `deck_cut/`.
- `data/richmond_drive_circle.geojson`, `data/richmond_free_drive_circle.json`,
  `outputs/rva_gis_circle/`, `outputs/rva_gis_circle_fetch.log`.
- `Play-StreetCompletion.cmd --validate` points at the circle inputs and report.

## Reproduce

Run from the worktree root. Python with numpy/shapely/pyproj is at
`../.tools/rva-gis-python/Scripts/python.exe`.

1. Fetch the circle snapshot (network; `outputs/rva_gis_circle_fetch.log`):
   ```
   ../.tools/rva-gis-python/Scripts/python.exe tools/fetch_rva_gis.py \
     --bounds -77.487 37.516 -77.397 37.577 --output outputs/rva_gis_circle
   ```
2. Rebake the cached terrain tiles after a tool change (windowed renderer required):
   ```
   ../.tools/godot-4.7.2/Godot_v4.7.2-stable_win64_console.exe --path godot/station_trial \
     --script res://tools/bake_drive_terrain.gd
   ```
3. Whole chain (cook about 45-70 minutes, shard about 4 minutes, assemble about
   15 minutes, audit about 7 minutes, inputs about 1 minute):
   ```
   bash outputs/neighborhoods_circle/rebuild.sh
   ```
4. Full runtime validation: see the command above.
5. Report:
   ```
   ../.tools/rva-gis-python/Scripts/python.exe tools/street_completion_report.py \
     --before outputs/street-completion/circle/before/audit.json \
     --after outputs/street-completion/circle/audit.json \
     --validation outputs/street-completion/circle/runtime-validation.json \
     --json outputs/street-completion/circle/resolution-report.json \
     --markdown outputs/street-completion/circle/resolution-report.md
   ```
6. Exception screenshots (windowed):
   ```
   RVA_CAPTURE_INPUTS=<worktree>/outputs/street-completion/circle/validation-inputs.json \
   RVA_CAPTURE_DIR=<worktree>/outputs/street-completion/circle/screenshots \
   RVA_CAPTURE_SPOTS=<worktree>/outputs/street-completion/circle/exception-shots.json \
   ../.tools/godot-4.7.2/Godot_v4.7.2-stable_win64_console.exe --path godot/station_trial \
     --script res://tools/capture_street_completion.gd -- --shots
   ```

## Integration into the main project

The reference checkout is `RTAA-EastMain`. To keep the owner's uncommitted work
safe, merge the branch `codex/street-network-completion` from `RTAA-StreetCompletion`
into the main working copy when the owner asks. The required changes are:

1. Changed or new tools: `tools/fetch_rva_gis.py`,
   `tools/prepare_richmond_free_drive.py`, `tools/street_completion_audit.py`,
   `tools/street_completion_validation_inputs.py`,
   `tools/street_completion_report.py`,
   `godot/station_trial/tools/verify_street_completion.gd`,
   `godot/station_trial/tools/capture_street_completion.gd`,
   `godot/station_trial/tools/bake_drive_terrain.gd`,
   `godot/station_trial/tools/i95_shockoe_viaduct.gd`,
   `godot/station_trial/tools/assemble_free_drive.gd`,
   `Play-StreetCompletion.cmd`, this document, `data/richmond_drive_circle.geojson`,
   `data/richmond_free_drive_circle.json`, and the `outputs/neighborhoods_circle/` scripts and logs.
2. Cooked package: `outputs/neighborhoods_circle/streets.json` and
   `outputs/neighborhoods_circle/streets_parts/` (or rerun `rebuild.sh`).
3. Scene assets: the generation folder
   `godot/station_trial/assets/rva_gis/pilot/free_drive_f79f3ddfd1a21456`, the rebuilt
   `richmond_free_drive.tscn` and the rebaked `assets/rva_gis/terrain_cache/`.
4. Do not copy temporary probe scripts or `debug-*`, `step2/`, `before/` or
   `test-inputs.json` files.

## Limits and what was not verified

- No windowed performance measurement and no full driving video were made for the
  circle pass; 21 exception screenshots were captured in the built scene.
- The standard vehicle routes are East Broad Street, Church Hill North and Shockoe
  Bottom (both directions); seven targeted full-throttle high-speed routes cross
  the repaired locations. Every edge was ray-tested on its centreline and road-width
  edges instead.
- 19 plain-street audit points remain: bridge-head fill (EX-11),
  old terrain border (EX-12) and 3 isolated low-grade points (EX-13). 12 bridge-edge points remain (EX-07).
- The cached terrain tiles were rebaked only for the freeway-cut ground-street
  protection; the Capitol lawn and Libby Hill edits are preserved.
- Terrain outside the circle keeps the old/expanded hybrid surface; no new
  full-city bake was done.
- Visual quality of the new terrain texture and building dressing outside the
  old area was not reviewed beyond the exception screenshots.
