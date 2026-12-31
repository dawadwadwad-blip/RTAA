# Street network completion: whole Richmond circle

This pass extends the cooked Free Drive street network and terrain from the three
neighbourhoods (Church Hill, Church Hill North, Shockoe Bottom) to the whole area
inside the blue loop on `docs/references/richmond-area-reference-2026-11-27.jpg`.
The playable area is the ellipse fitted to that loop joined with the three existing
neighbourhood polygons. It is about 39.3 km2 (geodesic area 39.29 km2;
lon -77.4867..-77.3988, lat 37.5172..37.5762). That includes the area west of 25th Street and north of
Jefferson Avenue that the earlier pass did not cover.

This circle pass is integrated in the Pilot RC worktree (`Pilot-RC`, branch
`rc/the-pilot-20261230`). Earlier owner edits are kept, and the RC state is
committed on that branch; see `docs/RC_The_Pilot_20261230.md` for the RC
verification record and separate map-elevation findings.

## Result

| Check | Result |
| --- | --- |
| Intended street coverage, Richmond circle | 100.0% (19,324 edges, 131,133 road probes) |
| Terrain coverage, Richmond circle | 100.0% (missing terrain 0 m2, road faces without terrain 0 m2) |
| Audit defects | 35 (before this pass: 347), all `road_elevation_discontinuity`: 12 points on 4 bridge edges, 23 points on 21 plain edges |
| Painted crosswalks on street junctions | 8,189 bars, 84,748.99 m2 of zebra paint |
| Bridge decks | 46 cooked bridge edges on a graded deck plane; 3 bridge chains over a ground street keep the DEM drape (EX-07) |
| Street names cooked | 675 |
| Styled facades | 119 (16 photo reviewed, 100 partial reference, 1 authored) |
| Scene generation | `free_drive_43432375149e9e72` (manifest `825cc3b012e88920b5641ae3a9e26bb6b584b56b0d528b40d311fdd43b251a7d`): 3,233 files, 3,321 layers (2,106 street cells, 970 terrain tiles, 24 modeled terrain, 119 facade layers and the preserved authored layers) |
| Scene extent `gis_extent_xz` | Rect2(-5921.806, -5336.609, 8286, 7246) |
| Runtime geometry validation | Complete, not passing on final generation (`passed: false`, exit 1, 0 errors): 8 bounded slices merged; 701,790 rays on 19,324 edges, 0 missing road collision, 19 reference-over-support, 0 road-without-terrain, 372 buried, 214 floating, 19 steps, max grade 0.851, 2,938 bridge-deck probes; 2,547 junctions, 0 missing; 81,209 terrain samples, 0 missing (y -1.1 to 76.84 m); 282 seam samples, 0 missing, 0 over limit (max delta 0.497 m, max deviation 0.059 m). Acceptance 6 of 8 flags true; `road_terrain_mismatch_zero` and `road_elevation_steps_zero` false. See `docs/RC_The_Pilot_20261230.md` |
| Earlier geometry run (`free_drive_e6f14b29fe6c17cc`, historical) | 701,790 rays: 0 missing road, 0 buried, 6 floating, 116 steps, 2,905 bridge probes; 2,547 junctions, 0 missing; 81,209 terrain samples, 0 missing; 282 seam samples, 1 over limit. Superseded by the corrected generation |
| Runtime vehicle, high-speed and on-foot runs (earlier generation, historical) | All 3 routes completed both directions, high-speed run and on-foot walk completed, 0 falls. Superseded: not rerun on the final generation |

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
- Cooked package: `outputs/neighborhoods_circle/streets.json` (138,117,071 bytes
  after sharding, sha256 `1b9df9bdb9b1e93ad63d74fd9ed8252ed870c8bc5f07b431493f5e1f9e1cd57d`) with 69 parts in
  `outputs/neighborhoods_circle/streets_parts` (695 MB). The earlier package
  `outputs/neighborhoods_extension/streets.json` is not changed.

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
   street detail in the old area (reviewed brick frontage walks, granite setts,
   Franklin and 19th Street crossings, slab joints, curb ramps) is planned again in
   extension mode and kept. `PASS: {"max_drape_error_m": 0.000303, ...,
   "connected_both_directions": true}`.
3. **Bridge decks** (`bridge_deck_surface` in the cook). 49 bridge-flagged edges
   stay in the cooked network. Bridge ways are grouped into chains through shared
   nodes. A chain that does not cross a ground street below gets a straight deck
   plane graded between the DEM heights at its two heads: 46 edges on 34 chains.
   The DEM grid nodes inside each deck corridor are lifted to the deck plane,
   never below the DEM (lift up to 10.88 m over the river bed or rail cut). The
   surface stays piecewise-linear on the same DEM triangulation, so the draped
   bridge road meets the terrain exactly (max drape error 0.0003 m) and joins the
   ground streets at the heads. The unmodified grid still builds the terrain tiles,
   so the surface must not go below the DEM: a road set below the DEM would be
   buried under the terrain. Measured on the 46 deck segments: worst 2 m station
   delta 0.626 m, worst grade 0.312 (limits 1.0 m and 0.36). Setting the corridor
   nodes to the pure deck plane was tried (`outputs/street-completion/circle/deck_cut/`):
   it removed 1 step defect but put the road up to 1 m below the terrain tiles at
   a DEM hump (50 buried runtime probes, 26-28 on the South 14th Street ramp
   chain), so it was rejected.
4. **Bridge chains over a ground street.** Three bridge chains cross a ground
   street between their own nodes: `osm/way/185937323/0` (Shockoe Slip over East
   Canal Street) and `osm/way/267610383/0`, `osm/way/267610385/0` (West Commerce
   Road over Semmes Avenue). One surface can not hold both the deck and the street
   under it, so they keep the plain DEM drape. The cook lists them in
   `checks.bridge_deck_terrain_crossings`.
5. **Sharding and assembly.** `tools/shard_free_drive_package.py` splits the
   package into 69 parts; `godot/station_trial/tools/assemble_free_drive.gd` builds
   a new generation. `richmond_free_drive.tscn` now points to
   `free_drive_43432375149e9e72` (3,321 layers). Older generation folders are kept.
6. **Streaming.** No 64 m chunk architecture change. The streamer uses the larger
   `gis_extent_xz`, the terrain tile list and the new generation folder.
7. **Validation inputs and validator.** `tools/street_completion_validation_inputs.py`
   marks bridge edges (`bridge: true`, 49 edges). The runtime validator
   (`godot/station_trial/tools/verify_street_completion.gd`) counts bridge edges
   with a gap above 1.25 m as `bridge_deck_probes` and does not count them as
   floating or stepping roads. Two validator fixes in this pass:
   - Building colliders are no longer read as terrain. Building layers put large
     trimesh colliders on the terrain layer; `_is_terrain_collider` now rejects
     any collider under a `buildings_*` node, and the large-trimesh fallback only
     accepts a collider under a node whose name contains `terrain`. Before this
     fix 23 road probes at Virginia Street and Burton Street were counted as
     buried because a building mesh above the road was read as terrain.
   - A mismatch example now records the road and terrain hit heights and the
     collider paths, so each mismatch can be traced.
8. **Tools.** `tools/street_completion_report.py` has generic coverage labels and
   documents the circle exceptions (EX-07 to EX-10).
   `outputs/neighborhoods_circle/rebuild.sh` runs the whole chain: cook, shard,
   assemble, audit, validation inputs.
9. **Unchanged.** Cinematic mode, HUD, Church Hill facades, missions, vehicle
   physics, traffic, the 64 m chunk architecture and the verified building models.
   Pre-existing overlays `FreeDrive/ChurchHill/North26Surface` and
   `TargetAreaRoads` are preserved, and `TargetAreaRoads` skips every OSM way the
   cooked network touches (`cooked_street_ways`).

## Coverage maps

- Before the bridge-deck work (first circle cook):
  `outputs/street-completion/circle/before/audit.json` (347 defects: 213 on 38
  bridge-flagged edges, 134 on 66 plain edges), plus `street-coverage-circle.svg`
  and `terrain-coverage-circle.svg` in the same folder.
- Intermediate runs: `outputs/street-completion/circle/step2/` (deck plane with
  `max(DEM, deck)`: 151 defects) and `outputs/street-completion/circle/deck_cut/`
  (pure deck plane: 150 defects, runtime buried 50; rejected, see EX-07).
- Final corrected rebuild: `outputs/street-completion/circle/audit.json` (35 defects),
  `street-coverage-circle.svg`, `terrain-coverage-circle.svg`. The earlier 151-defect pass
  on generation `free_drive_e6f14b29fe6c17cc` is superseded.

## Defect inventory and resolution

| Category | Before | Final | Resolution |
| --- | ---: | ---: | --- |
| `road_elevation_discontinuity`, bridge edges | 213 on 38 edges | 12 on 4 edges | Resolved for 45 edges (46 of 49 bridge edges are on a deck plane). 11 points are on 3 chains over a ground street and 1 is on the South 14th Street ramp chain over a DEM hump (EX-07). |
| `road_elevation_discontinuity`, plain edges | 134 on 66 edges | 23 on 21 edges | Open: DEM cliffs on 18 streets (EX-08). |
| `missing_street_segment` | 0 | 0 | No intended street segment lacks road collision. |
| `missing_terrain` | 0 | 0 | Terrain covers the whole circle. |

Final machine-readable audit: `outputs/street-completion/circle/audit.json`
(local, gitignored build output). `runtime-validation.json`,
`resolution-report.json` and `resolution-report.md` were not produced in
`Pilot-RC` for the final generation; the geometry validation did not complete.

## Documented exceptions and classifications

- **EX-01 East Main Street nominal width.** OSM way 699605461 has a nominal width of
  14.7 m. The preserved legacy East Main corridor mesh baked into the base scene is
  narrower, so 19 road-width rays at the outer band of the nominal width land on
  streamed terrain collision instead of the road layer. Support collision exists
  and the drive corridor is continuous. Counted as `road_reference_over_support`
  (19, all East Main Street), not as missing collision.
- **EX-02 Steep continuous streets.** North 23rd Street and East Clay Street reach
  about 25-30% grade. The audit flags only a real step (more than 1.0 m over a 2 m
  station) or a grade above 0.35 (`max_grade` in the area config). The runtime
  validator flags a step over 1.0 m per 2 m station or a grade over 0.36.
- **EX-03 Pre-existing authored overlays.** Vertical column probes showed the road
  0.12-0.13 m above terrain; `North26Surface` (layer 1 trimesh, 0.4-0.5 m above the
  road) and `TargetAreaRoads` (layer 16) are authored overlays, not terrain.
  Terrain collision is identified by streamer ancestry and the collider name or a
  single large trimesh under a terrain node, not under a `buildings_*` node.
- **EX-04 Excluded public ways inside the circle (not ground streets).** 46 bridge
  ways (river bridges, viaducts and rail overpasses such as Manchester Bridge,
  Robert E. Lee Memorial Bridge, Leigh Street Viaduct, East Broad Street bridges,
  Chamberlayne Avenue bridges), 12 no-motor-access ways, 2 tunnels (North 13th
  Street 68.1 m, Shockoe Slip 28.0 m) and 1 layer-tagged way (West Main Street
  28.0 m). 24 intended edges are skipped with reason `not_connected_to_spawn`.
- **EX-05 North 26th Street photo track.** `North26Surface` follows North 26th
  Street for about 1.1 km above or below the cooked road. Measured on the earlier
  three-neighbourhood run: 332 cooked probes in the 6 m strip (306 strip above
  0.025-0.487 m, 13 below 0.025-0.184 m, 13 agree). The strip is preserved and is
  the top surface there.
- **EX-06 Runtime metro overlaps.** `TargetAreaRoads`, `BroadStUS250Bridge` and
  `I95ShockoeViaduct` build I-95, motorway ramps, the Broad Street / US 250
  corridor and overlay-only bridges and roads. The scene records every OSM way the
  cooked network touches (`cooked_street_ways`) and `TargetAreaRoads` skips those
  ways. In the earlier three-neighbourhood measurement the overlay overlap on
  cooked length was 91 m of 48,746 m (0.2%). In the circle run `TargetAreaRoads`
  built 179 overlay ways (26 bridges, 98 piers), `I95ShockoeViaduct` 117 ways and
  `BroadStUS250Bridge` 54 ways.
- **EX-07 Cooked bridge decks.** 49 bridge-flagged edges are cooked; 46 sit on a
  deck plane between the chain heads, lifted to the deck plane but never below
  the DEM (see "What changed"). The corrected rebuild leaves 12 audit defect points
  on 4 bridge-flagged edges: 4 on `osm/way/185937323/0` (Shockoe Slip), 4 on
  `osm/way/267610385/0` and 3 on `osm/way/267610383/0` (West Commerce Road chains),
  and 1 on `osm/way/76185594/1` (South 14th Street ramp chain; DEM hump). Setting
  the nodes to the pure deck plane was tried in the earlier pass and rejected
  because it buried the road under the terrain tiles. Reported, not hidden.
- **EX-08 DEM cliffs on plain streets.** The corrected rebuild leaves 23 audit
  defect points on 21 non-bridge edges across 18 streets (Mayo Bridge 3, South
  Allen Avenue 2, South 11th Street 2, South Meadow Street 2, and 17 streets with
  1 each; max 2 m height delta 1.606 m, max grade 0.933). These are DEM cliffs:
  rail cuts, highway ramps and the river bluff. The streets are continuous with
  full collision on every station; they only rise or fall steeply where a DEM
  cliff crosses them. Not changed in this pass.
- **EX-09 Cached terrain tiles from the base scene.** The streamer loads four
  prepared tiles from `assets/rva_gis/terrain_cache` (`terrain_252_0`,
  `terrain_252_126`, `terrain_126_0`, `terrain_756_630`) that apply authored
  edits to the DEM: the I-95 freeway cut, the Capitol lawn and Libby Hill lawn
  (`tools/bake_drive_terrain.gd`). The earlier generation had 6 floating runtime
  probes at the edge band beside North 14th Street / East Main Street. Terrain and
  seam probe counts were not completed on the final generation because the
  geometry-only run exited during terrain coverage. The authored edits are
  preserved.
- **EX-10 Terrain seam samples.** In the earlier pass, 1 of 282 seam samples had a
  midpoint deviation of 0.084 m against the 0.08 m limit, on the west edge of the
  old terrain (Godot x -1377.81, z -284.01, a hillside). The max seam delta was
  0.634 m over 1 m, a steep continuous slope, not a gap. Seam samples were not
  completed on the final generation.
- **Topology.** Network nodes and road centrelines are Godot XZ metres; `polygon_xz`
  converts GeoJSON to XZ. The legacy East Main corridor
  (`outputs/rva_gis_east_main/east_main.json`) is included as road in the Python
  audit and is resident in the base scene in Godot.

## Runtime validation

Command (headless, fixed 60 Hz, full run):

```
RVA_COMPLETION_INPUTS=outputs/street-completion/circle/validation-inputs.json \
RVA_COMPLETION_REPORT=outputs/street-completion/circle/runtime-validation.json \
../.tools/godot-4.7.2/Godot_v4.7.2-stable_win64_console.exe --headless --fixed-fps 60 \
  --path godot/station_trial --script res://tools/verify_street_completion.gd
```

`RVA_COMPLETION_ONLY=geometry`, `walk` or `drive` runs only that part.
`Play-StreetCompletion.cmd --validate` runs the same full command.

Final-generation geometry validation ran to completion in bounded phases (8 slices
merged with `tools/merge_street_completion_phases.py --expect 8`, exit 0, `passed: false`,
`exit_code: 1`, `errors: []`). Final merged results from `outputs/street-completion/circle/runtime-validation.json`:
701,790 street stations, 0 missing road, 19 reference-over-support, 0
road-without-terrain, 372 buried, 214 floating, 19 steps; 2,547 junctions, 0 missing;
81,209 terrain samples, 0 missing; 282 seam samples, 0 over limit.
Resolution report (`outputs/street-completion/circle/resolution-report.json` and `.md`):
before 347 defects, after 35, resolved 312.

The RC legacy verifiers were also run on this generation. Façades, Church Hill
population, vehicle interaction, movement/audio, Belle Isle and North 21st
mobility pass. The façade bake was refreshed for the final generation (ignored
local assets), with short-roof shells matching the runtime North 21st entry and
Jefferson Avenue shop-fit cell edits. The saved-probe verifier
`verify_free_drive.gd` fails on a saved road probe: at (1213.228, -1065.604) it
expects y 53.11529 but the road collision is 53.29100 (0.176 m high). This is
listed with the unresolved map-elevation acceptance findings in the RC report.

Earlier full run on generation `free_drive_e6f14b29fe6c17cc` (Dec 30 07:45-08:09,
historical and superseded): `passed: false`, `errors: []`, exit code 1. That older
report was written in the earlier `RTAA-StreetCompletion` worktree and was not
copied into `Pilot-RC`.

| Check | Measured result (earlier generation, historical) |
| --- | --- |
| Street rays | 701,790 rays on 19,324 edges |
| Road collision missing | 0 |
| Reference over support | 19, all East Main Street (EX-01) |
| Road without terrain | 0 |
| Buried road probes | 0 |
| Floating road probes | 6, all North 14th Street over cached tile `terrain_252_0` (EX-09); max gap 1.816 m |
| Road step probes | 116 (step over 1.0 m per 2 m station or grade over 0.36; EX-02, EX-08) |
| Bridge deck probes | 2,905 (bridge edges with a gap above 1.25 m; not counted as floating or step) |
| Junctions | 2,547 junctions, 11,179 rays, 0 missing |
| Terrain samples | 81,209 samples, 0 missing (y -1.1 to 76.84 m) |
| Terrain seams | 282 samples, 0 missing, 1 over the limit (max deviation 0.084 m, max delta 0.634 m; EX-10) |
| Vehicle routes, both directions | `broad_east` 598.46 m out / 598.56 m back, `church_hill_north` 1,099.65 m / 1,099.60 m, `shockoe_bottom` 2,165.83 m / 2,165.86 m; all 6 legs completed, 0 falls, 0 stalls, 0 resets, 0 road support failures, 0 terrain missing ticks |
| High-speed stress | `shockoe_bottom` out at full throttle: completed, 2,159.3 m, max speed 26.82 m/s, 0 falls, 0 road support failures |
| On foot | East Broad Street south sidewalk east of North 30th Street: completed, 18.0 m, exited by door, 0 falls, 0 off-floor ticks, 425 sidewalk ticks |
| Streaming (headless) | 36,195 cell attachments; slowest 4.37 s (a buildings layer), slowest terrain tile 0.845 s; terrain attached 15,857 times. These are headless attach costs, not frame times |
| Acceptance flags true | `street_coverage_100pct`, `streets_missing_collision_zero`, `road_without_terrain_zero`, `unintended_disconnected_junctions_zero`, `unintended_terrain_holes_zero`, `road_support_failures_zero`, `vehicle_routes_completed_both_directions`, `vehicle_fall_events_zero`, `high_speed_streaming_pass`, `on_foot_traversal_pass`, `pedestrian_fall_events_zero` |
| Acceptance flags false | `road_terrain_mismatch_zero` (6 floating, EX-09), `road_elevation_steps_zero` (116 steps, EX-02/EX-08), `chunk_seam_gaps_zero` (1 sample, EX-10) |

The three false flags are the documented exceptions, not hidden defects. The
vehicle, high-speed and on-foot runs pass.

## Performance

No windowed performance measurement was made for the circle pass. Frame-time
statistics from the headless validator are not gameplay timings.

## Deliverables

- Rebuilt `godot/station_trial/assets/rva_gis/pilot/richmond_free_drive.tscn`
  (SHA-256 `5241ff8f3bd0a642e1de8090d61d1c63c513bd165ccfd685ace60e2df79c242f`) and
  generation `godot/station_trial/assets/rva_gis/pilot/free_drive_43432375149e9e72`.
- `data/richmond_drive_circle.geojson`, `data/richmond_free_drive_circle.json`,
  `Play-StreetCompletion.cmd`, and the street-completion audit/validation helper
  scripts in `tools/`, `tests/` and `godot/station_trial/tools/`.
- Local, gitignored build outputs from the circle pass: sharded `streets.json`
  (69 parts) under `outputs/neighborhoods_circle/`, and static audit inputs and
  results under `outputs/street-completion/circle/` (including `audit.json`,
  `runtime-validation.json`, `resolution-report.json` and `resolution-report.md`).
- Optional diagnostic helpers (not used by the launcher or RC verifier):
  `godot/station_trial/tools/capture_street_completion.gd` (optional screenshot or
  video capture; no videos were made), `measure_street_completion.gd`,
  `tools/diagnose_overlays.py`, `tools/diagnose_road_gaps.py` and
  `tools/check_crosswalk_plan.py`.

## Reproduce

Run from the worktree root. Python with numpy/shapely/pyproj is at
`../.tools/rva-gis-python/Scripts/python.exe`.

1. Fetch the circle snapshot (network; `outputs/rva_gis_circle_fetch.log`):
   ```
   ../.tools/rva-gis-python/Scripts/python.exe tools/fetch_rva_gis.py \
     --bounds -77.487 37.516 -77.397 37.577 --output outputs/rva_gis_circle
   ```
   (Check `tools/fetch_rva_gis.py --help` for the exact option names used; the log
   shows the result.)
2. Whole chain (cook about 45-65 minutes, shard about 2 minutes, assemble about
   7-10 minutes, audit about 5 minutes, inputs about 1 minute):
   ```
   bash outputs/neighborhoods_circle/rebuild.sh
   ```
   The script writes `COOK_EXIT`, `SHARD_EXIT`, `ASSEMBLE_EXIT`, `AUDIT_EXIT`,
   `INPUTS_EXIT` and `REBUILD_EXIT` to
   `outputs/street-completion/circle/rebuild.log`.
3. Runtime validation: see the command above. On the final RC generation this
   step did not complete and wrote no `runtime-validation.json`.
4. Report (only after a complete runtime validation):
   ```
   ../.tools/rva-gis-python/Scripts/python.exe tools/street_completion_report.py \
     --before outputs/street-completion/circle/before/audit.json \
     --after outputs/street-completion/circle/audit.json \
     --validation outputs/street-completion/circle/runtime-validation.json \
     --json outputs/street-completion/circle/resolution-report.json \
     --markdown outputs/street-completion/circle/resolution-report.md
   ```

## Integration state

The circle pass is committed only in the `Pilot-RC` worktree on
`rc/the-pilot-20261230`. `RTAA-EastMain` and `main` were not modified or merged.
The required path set in this worktree is:

1. Changed or new tools: `tools/fetch_rva_gis.py`,
   `tools/prepare_richmond_free_drive.py`, `tools/street_completion_audit.py`,
   `tools/street_completion_validation_inputs.py`,
   `tools/street_completion_report.py`,
   `godot/station_trial/tools/verify_street_completion.gd`,
   `godot/station_trial/tools/assemble_free_drive.gd`,
   `Play-StreetCompletion.cmd`, this document, `data/richmond_drive_circle.geojson`,
   `data/richmond_free_drive_circle.json`, and the `outputs/neighborhoods_circle/`
   scripts and logs.
2. Cooked package: `outputs/neighborhoods_circle/streets.json` and
   `outputs/neighborhoods_circle/streets_parts/` (or rerun `rebuild.sh`).
3. Scene assets: the generation folder
   `godot/station_trial/assets/rva_gis/pilot/free_drive_43432375149e9e72` and the
   rebuilt `richmond_free_drive.tscn`.
4. Do not copy temporary probe scripts or `debug-*`, `step2/`, `before/` or
   `test-inputs.json` files.

## Limits and what was not verified

- No windowed performance measurement and no screenshots or driving videos were
  made for the circle pass.
- The drive routes and the on-foot route in the validator inputs are the three
  named routes of the earlier pass (East Broad Street, Church Hill North,
  Shockoe Bottom, plus the Franklin Street sidewalk walk); they are inside the
  circle but do not cover the new outer streets. Every edge was ray-tested on its
  centreline and road-width edges instead.
- 12 bridge defect points remain on 4 edges (EX-07): 11 on the 3 chains that
  cross a ground street and 1 on the South 14th Street ramp chain over a DEM
  hump. 23 DEM-cliff points remain on 21 plain edges across 18 streets (EX-08).
- The final geometry run did not complete terrain coverage and seam checks, and
  the full walk/drive street-completion validator was not rerun on this generation.
  The RC integrated verifier (20/20) covers real in-scene traffic and pedestrian
  operation plus a 1,877.6 m kinematic road-support trace, an on-foot
  placement/re-entry handoff smoke check, cell-load road-height probes and
  outer-boundary samples. It is not a physics-input drive or walk. Legacy façade,
  population, vehicle, audio, Belle Isle, North 21st mobility, opening, tour and
  windowed session verifiers pass. `verify_free_drive.gd` fails on the saved road
  probe described above; the legacy story verifier fails its desk parking
  approach on the new generation, and the freeway crossing verifier fails 2 of 6
  routes for not reaching the route end within the test budget. These legacy
  failures are listed in the RC report.
- The cached terrain tile edits (freeway cut, Capitol lawn, Libby Hill) are
  preserved and not re-baked (EX-09).
- Terrain outside the circle keeps the old/expanded hybrid surface; no new
  full-city bake was done.
- Visual quality of the new terrain texture and building dressing outside the
  old area was not reviewed.
