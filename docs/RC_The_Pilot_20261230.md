# The Pilot — Integrated Release Candidate (`rc/the-pilot-20261230`)

Corrected Release Candidate worktree `Pilot-RC` on branch `rc/the-pilot-20261230` (base commit `91e0fa2`). **Not merged into `main`.** The active checkout `RTAA-EastMain` was not modified.

## Source Commit Inventory

| Area | Source Branch / Commit | Status |
| --- | --- | --- |
| Base World, Belle Isle, Quarry Spring, Mayo Park, Sound, HUD, Facades, Opening Flow | `checkpoint/the-pilot-20261230` (`a9791d1`, merged in `5cf8e3c`) | Included |
| GPS Navigation & Routing | `feat/gps-navigation` / `audit/gps-routing-hardening` (`949c130`, in `5cf8e3c`) | Included and regenerated for the final map |
| Expanded Ambient Traffic (CH, SB, DT) + LOD/Spawn Hardening | `feat/expanded-ambient-traffic` (`0c7a48e`) | Included and regenerated for the final map |
| Priority-Based Chunk Streaming + Shader Prewarm | `perf/streaming-chunk-priority` (`5477bb1`, `8412c57`) via `perf/multi-district-streaming-fix` (`5cf8e3c`) | Included |
| Whole-circle street completion rebuild | Rebuilt outputs from `codex/street-network-completion` worktree `RTAA-StreetCompletion` (final manifest `825cc3b0…`) | Integrated into RC; the older branch was not checked out |
| Unsuccessful Rendering Pilots | `perf/render-batching-pilot` (`82a017d`), `perf/texture-atlas-pilot` (`472e717`) | **Excluded** |
| Divergent Older Street-Network Branch | `codex/street-network-completion` (`99ef807`) | **Excluded** (only the rebuilt final outputs were copied into this RC) |

## Active Map Generation, GPS and Traffic Fingerprints

- **Scene**: `res://assets/rva_gis/pilot/richmond_free_drive.tscn`
  - **SHA-256**: `5241ff8f3bd0a642e1de8090d61d1c63c513bd165ccfd685ace60e2df79c242f`
  - **Generation**: `free_drive_43432375149e9e72`
  - **Source manifest SHA-256**: `825cc3b012e88920b5641ae3a9e26bb6b584b56b0d528b40d311fdd43b251a7d`
  - **Generation files**: 3,233 files; 3,321 layers, including 970 neighborhood terrain tiles.
  - **Network**: 19,324 edges, 17,631 nodes, 675 street names.
  - **Extent**: `Rect2(-5921.806, -5336.609, 8286, 7246)` = 8,286 × 7,246 m (60.0 km² bounding box).
  - **Requested boundary**: `data/richmond_drive_circle.geojson` (Richmond circle) = 39.29 km² geodesic area (called 39.4 km²), perimeter 24.66 km.
  - **Coverage audit** (`outputs/street-completion/circle/audit.json`, SHA-256 `87ef31e2ee8f79005e3c69e3a148e491350097b2d2519327dd7afe441cb172e3`): street coverage 100.0% (`Richmond circle`, 19,324 edges, 131,133 road probes), terrain coverage 100.0%, missing terrain 0 m², road faces without terrain 0 m², boundary coverage 100.0%. Audit defects: 35, all `road_elevation_discontinuity`.
  - **Edge way-id repair**: The assembled scene had 306 large OSM way IDs rounded to floats. All 19,324 edge `way` values were normalized to integers from the edge IDs; the builder (`tools/build_gps_graph.py`), assembler (`godot/station_trial/tools/assemble_free_drive.gd`) and audience inputs now preserve integer way IDs.
- **GPS graph**: `res://assets/rva_gis/pilot/rva_gps_graph.json`
  - **SHA-256**: `e5c3a62b8430632ef7e6b47bb4f10eb36c07fb5ae0dba2c941d0cd1175096198`
  - **Schema**: `rva-gps-graph/1`, composed from `expanded_scene` for generation `free_drive_43432375149e9e72` (manifest matches the scene).
  - **Counts**: 17,630 nodes, 19,324 edges, 675 streets, 12 destinations; generation hash `8eea8412a9ce8523dd6c89b27208e725faa22f4d020b11c31df5f404d0d70067`.
  - **Audit**: `reports/gps_connectivity_report.json` (SHA-256 `e70bc162c4b04d62553a64066cf4fdd45d806ad72ee2be71ded099c3ef842fd7`), defect count 0, `foot_only_edges=0`. Warnings only: 347 entry-stub nodes (56 components) and 319 exit-trap nodes (51 components), plus the isolated node class; all are one-way stubs, dead ends or selection-boundary ends outside the core route network.
- **Expanded traffic config**: `res://data/richmond_expanded_traffic.json`
  - **SHA-256**: `72716a51fa77d4cb209fd2143d1c174e36799e13c43fd8913a6c640898432eb7`
  - **Source**: generation `free_drive_43432375149e9e72`, graph hash `8eea8412a9ce8523dd6c89b27208e725faa22f4d020b11c31df5f404d0d70067`.
  - **Content**: 16 routes, 29 intersections, 34 vehicle slots, 5 one-way routes, covering Church Hill, Shockoe Bottom and Downtown.

## Playable Launcher

`Play-The-Pilot-RC.cmd` is the single RC launcher. It checks that the engine, scene, GPS graph and traffic config exist. It then runs three generation checks:

- Scene metadata line `metadata/free_drive_generation = "free_drive_43432375149e9e72"`;
- `free_drive_43432375149e9e72` in the GPS graph;
- `free_drive_43432375149e9e72` in the traffic config.

It refuses to start when any check fails, including the exact scene SHA-256 (`5241ff8f3bd0a642e1de8090d61d1c63c513bd165ccfd685ace60e2df79c242f`) checked with `certutil`. On success it sets `RVA_TRAFFIC_TRIAL=1`, `RVA_TRAFFIC_CONFIG=res://data/richmond_expanded_traffic.json` and default `RVA_TRAFFIC_DENSITY=1.0`, then starts Godot 4.7.2 with `--rendering-method gl_compatibility` on the scene. The generation `findstr` checks were run with a temporary `.cmd` file and each returned error level 0.

## Verification Results

| Check | Result |
| --- | --- |
| RC integrated verifier (`tools/verify_pilot_rc.gd`, windowed 1280x720) | **20/20 passed**, exit 0 after the final code/assets; report `reports/pilot_rc_verification_report.json` (SHA-256 `c0513496472dd0d63e5d086860193f2ad6a5835a1ebc291d4a919474f08f11cb`); p50 16.68 ms, p95 36.95 ms, p99 43.81 ms, max 194.54 ms, `>100 ms` = 2, `>250 ms` = 0. Includes real in-scene traffic/pedestrian operation; route and handoff checks are kinematic/handoff smoke checks, not physics-input driving or walking |
| GPS graph Python tests (`tests.test_gps_graph_connectivity`) | 18 passed |
| GPS router test (`tools/test_gps_router.gd`) | 47/47 passed |
| GPS navigation verifier (`tools/verify_gps_navigation.gd`) | 48/48 passed |
| Expanded traffic regression (`tools/test_expanded_traffic.gd`) | 23/23 passed |
| Traffic production soak (`tools/test_traffic_production_soak.gd`) | 15/15 passed; district completions CH 12, DT 4, SB 9 |
| Streaming priority verifier (`tools/verify_streaming_priority.gd`) | passed |
| Vehicle interaction verifier (`tools/verify_vehicle_interaction.gd`) | passed (exit 0); readiness wait and HUD `interaction_hint` check; parked within 3.25 m, walk displacement 22.17 m |
| Church Hill population soak (`tools/verify_church_hill_population.gd`) | passed (exit 0) against the expanded multi-route traffic; 9 completions, 16 spawns, 43 intersection stops, 0 gridlock recoveries, 0 hull/visibility mismatches, 2 pedestrians, 89 crosser crossings, max speed 6.2 m/s |
| Façade verifier (`tools/verify_facades.gd`) | passed (exit 0); baked façade chunks and short-roof shells rebaked for the final generation with runtime cell edits mirrored (`north21_entry`, `jefferson_avenue`), zero added physics, four-mode F6 cycle |
| Movement and audio verifier (`tools/verify_movement_audio.gd`) | passed |
| Belle Isle verifier (`tools/verify_belle_isle.gd`) | passed |
| North 21st mobility verifier (`tools/verify_north21_mobility.gd`) | passed |
| Opening verifier (`tools/verify_pilot_opening.gd`) | passed (exit 0); Church Hill ascent/approach 536.52 m, curb approach 42.89 m, return/descent 339.12 m |
| Session verifier (`tools/verify_pilot_session.gd`, windowed, fresh profile) | passed (exit 0); 8 checkpoint stages, profile isolation, resume input isolation, save retry, debrief. The headless run failed only the menu `has_focus()` check because headless has no focused window |
| Tour verifier (`tools/verify_pilot_tour.gd`) | passed (exit 0); 14 ledger entries, 2 signatures |
| Story verifier (`tools/verify_pilot_story.gd`, fresh profile) | **Failed**: `Parked beyond desk approach` (legacy Franklin permit vehicle fixture does not park within 6.5 m of the desk on the new generation) |
| Freeway crossing verifier (`tools/verify_freeways.gd`) | **Failed**: 2 of 6 routes did not reach their end within the test budget (progress 815.1/2765.4 m and 1116.0/2391.8 m; grounded, not stopped, vertical step 0.095/0.093 m). Legacy route fixture; other 4 crossings passed |
| Saved road-probe verifier (`tools/verify_free_drive.gd`) | **Failed on a saved road probe**: expected y 53.11529 at (1213.228, -1065.604), collision y 53.29100 (0.176 m high). Reported under map-elevation acceptance below |
| Street geometry validation (final generation) | **Incomplete / not passing**; geometry-only run stopped during terrain coverage. Partial street/junction results and failure counts are below |

The RC verifier runs the real assembled scene and checks deferred-init readiness with a bounded 20 s timeout, streaming priority, expanded map geometry (19,324 edges / 17,631 nodes / 970 tiles), exact generation/manifest/scene-SHA agreement, and ambient traffic and pedestrians operating in the integrated scene. It also runs a 1,877.6 m kinematic road-support trace at 13.4 m/s (the vehicle body is placed on road samples along the planned route; this is not input-driven vehicle physics), an on-foot placement and vehicle re-entry handoff smoke check, multi-district GPS routing, cell-load road-height probes at teleport targets (not a physics landing), eight outer-boundary support samples, and route frame times (`>250 ms` count must be 0). Real input-driven driving and walking are covered by the opening and vehicle-interaction verifiers.

## Unresolved Map-Elevation Acceptance Findings (reported separately)

The map-elevation acceptance check is **not** fully passing on the corrected generation. These findings are separate from the integrated RC functional checks and are not hidden:

The full street-completion runtime acceptance check is **not** passing on the corrected generation. The geometry-only run on generation `free_drive_43432375149e9e72` (`outputs/street-completion/circle/geometry-validation.log`) ran for about 34.5 minutes and exited with code 1 during the terrain-coverage phase. The log shows no script error, crash message or missing-collision error. It did not write `geometry-validation.json`. The run was started as a long background command and likely reached the command time limit; it did not complete the terrain and seam phases.

Partial measurements from the log (streets and junctions completed before the exit):

- **Street probes**: 701,790 stations on 19,324 edges; 0 missing road collision; 19 reference-over-support probes (the documented East Main Street nominal-width case, EX-01); 0 road-without-terrain; **372 buried** road probes (road more than 0.40 m below terrain); **45 floating** road probes (non-bridge gap above 1.25 m); **19 road-step** probes (step above 1.0 m per 2 m station or grade above 0.36).
- **Junctions**: 2,547 junctions, 0 missing.
- **Terrain coverage and seams**: not measured in this incomplete run.
- **Static street audit** (`outputs/street-completion/circle/audit.json`): 35 `road_elevation_discontinuity` defects, all of category `road_elevation_discontinuity`: 12 points on 4 bridge-flagged edges (`osm/way/185937323/0` Shockoe Slip 4, `osm/way/267610385/0` West Commerce Road 4, `osm/way/267610383/0` West Commerce Road 3, `osm/way/76185594/1` Unnamed public street 1) and 23 points on 21 plain edges across 18 streets (Mayo Bridge 3, South Allen Avenue 2, South 11th Street 2, South Meadow Street 2, and 17 streets with 1 each). Max 2 m height delta 1.606 m; max grade 0.933.

A separate saved road-probe check (`tools/verify_free_drive.gd`) also fails on elevation: probe `(1213.228, -1065.604)` expects y `53.11529` from the saved scene metadata, but the new road collision returns `53.29100` (delta `+0.1757 m`). The verifier stops at this first mismatch, so its remaining legacy checks were not reached.

These failures are in the map-elevation acceptance check (`road_terrain_mismatch_zero`, `road_elevation_steps_zero` and the saved collision probes). They are separate from the integrated RC functional checks. The terrain and seam results from the earlier generation `free_drive_e6f14b29fe6c17cc` are historical and do not apply to this final generation.

## Review Checklist (Manual Inspection)

Visual inspection was not done in this work. No screenshots or driving videos were reviewed.

- [ ] Spawn in Church Hill (N 21st St) — verify road grounding, building façades, HUD, and ambient pedestrians.
- [ ] Drive continuously Church Hill → Shockoe Bottom → Downtown — check chunk transitions, wheel grounding, and turning arcs.
- [ ] Observe ambient traffic — confirm cars yield to pedestrians/player, respect one-way streets, and do not pop in in front of the player.
- [ ] Exit vehicle and walk across a curb/crosswalk, then re-enter vehicle — confirm clean transition and audio.
- [ ] Set a GPS waypoint across districts and follow route guidance.
- [ ] Use DevTeleport to jump between Church Hill and Shockoe Bottom — confirm collision-first landing with no fall-through.
- [ ] Check Belle Isle / Quarry Spring / Mayo Park access if inspecting riverfront areas.

## Main Reproduce Commands

Run from the `Pilot-RC` root with Git Bash:

```
# GPS graph rebuild and audit
../.tools/rva-gis-python/Scripts/python.exe tools/build_gps_graph.py --mode expanded-scene --scene godot/station_trial/assets/rva_gis/pilot/richmond_free_drive.tscn --output godot/station_trial/assets/rva_gis/pilot/rva_gps_graph.json
../.tools/rva-gis-python/Scripts/python.exe tools/audit_gps_connectivity.py --graph godot/station_trial/assets/rva_gis/pilot/rva_gps_graph.json --scene godot/station_trial/assets/rva_gis/pilot/richmond_free_drive.tscn --report reports/gps_connectivity_report.json

# Traffic config and tests
../.tools/godot-4.7.2/Godot_v4.7.2-stable_win64_console.exe --headless --fixed-fps 60 --path godot/station_trial --script res://tools/build_expanded_traffic_config.gd
../.tools/godot-4.7.2/Godot_v4.7.2-stable_win64_console.exe --headless --fixed-fps 60 --path godot/station_trial --script res://tools/test_expanded_traffic.gd
../.tools/godot-4.7.2/Godot_v4.7.2-stable_win64_console.exe --headless --fixed-fps 60 --path godot/station_trial --script res://tools/test_traffic_production_soak.gd

# Windowed RC verifier
../.tools/godot-4.7.2/Godot_v4.7.2-stable_win64.exe --path godot/station_trial --rendering-method gl_compatibility --script res://tools/verify_pilot_rc.gd
```
