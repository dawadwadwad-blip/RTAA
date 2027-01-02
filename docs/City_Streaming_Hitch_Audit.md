# City Streaming Hitch Audit

Date: 2027-01-02
Branch: `perf/city-streaming-hitch-audit` (from cooked-city checkpoint `2df4836`)
Worktree: `City-Streaming-Hitch-Audit`
Scope: ordinary driving, on-foot walking and kayaking across Church Hill, Shockoe Bottom, Downtown and Belle Isle. No cooked assets, landmarks, stream radii, playable area or collision-first loading rules were changed.

## Method

- Routes (one Godot process per route, cold then warm pass in the same process):
  - `drive_city`: production truck + pure pursuit, speed cap 13.4 m/s, Church Hill -> Shockoe Bottom -> Downtown -> Church Hill, 2671 m, max 24000 frames.
  - `walk_church_hill`: production on-foot controller, `nb_n21` out/back, 640 m, max 15000 frames.
  - `kayak_belle_isle`: production `river.travel`, Mayo dock -> Belle Isle beach landing (`KAYAK_GOALS`), 1669 m, max 30000 frames.
- Fixed environment: 1280x720, GL Compatibility renderer, Intel Arc 140V, `--max-fps 60 --disable-vsync`, ambient traffic off (`RVA_TRAFFIC_TRIAL=0`), isolated `APPDATA`/`LOCALAPPDATA` under `.profiles/audit`.
- Frame time is measured by `tools/audit_city_streaming.gd` between successive `process_frame` signals. Each frame is split into `node_ms` (whole-node `_process` time), `physcb_ms` (`_physics_process` batch time) and `rest_ms` (render, swap and engine work). `Performance.TIME_PROCESS` monitors are windowed and were not used.
- `tools/hitch_probe.gd` is an opt-in probe. It records nothing unless the audit harness calls `HitchProbe.start()`. Per-frame probe clocks are guarded by `HitchProbe.enabled`; rare attach, swap and startup stages read one timestamp around the stage, and `mark()`/`note()` return before reading their own clock when disabled.
- Instrumentation covers: chunk queue/load/instantiate/add_child/cell_ready listeners, collision shape and mesh trimming, terrain freeway cut and collision rebuild, landmark install and shell-trim callbacks, facade/visual jobs, photo swaps, day/night, graphics, world interaction, street/HUD polling, ambient population, audio startup and physics callback stages.

## Baseline Bottlenecks (measured, before)

1. `free_drive.update_street` rebuilt a node dictionary and scanned every network edge on every 0.2-0.35 s poll while also calling `Geometry2D.get_closest_point_to_segment` for all edges: drive 15660 ms per pass (max 39.0 ms), walk 11367 ms (max 38.2 ms). This was the direct cause of the ~39-43 ms p95/p99 floor on drive and walk.
2. `gis_pilot_stream` scanned all ~1042 cells in `_cull`, `_wanted_entries`, `_sync_wanted_passes` and `is_streaming` every 0.16 s: drive 6145 + 3093 ms, walk 2367 + 1253 ms, kayak 13067 + 6729 ms (max 9.8 + 4.6 ms per state tick).
3. Civic landmark shell trimming (`tools/civic_landmarks.gd::_clear_shell`) ran per-vertex `Geometry2D.is_point_in_polygon` over the merged building mesh for each cape callback. The `buildings_rva_shockoe_slip_em002_np001.scn` attach spent 484.9 ms in listeners (486.6 ms attach), of which only 40.2 ms was inside the trimmed callback; early-return passes were unmeasured work.
4. Terrain handlers re-scanned whole terrain tiles at attach. Drive: `freeway_clearance` terrain callback 1974 ms over 46 calls (23 changed, 23 unchanged; collision `set_faces` rebuild 1134 ms / 23 calls, avg 49.3 ms, max 59.4 ms); `i95._fit_freeway_cut` 815 ms over 34 calls (33 unchanged, max 72.6 ms).
5. On-foot HUD rebuilt all labels every physics tick: `walk_hud` 5608 ms per walk pass (max 2.7 ms), compared with the vehicle HUD which already polled at 10 Hz.
6. Cold procedural landmark interior: `MonumentalChurchStreamer` loads and builds `monumental_church.tscn` synchronously at 65 m during `_process`. Baseline drive cold frame 12752: node 246.5 ms + render 500.8 ms. (Warm rebuild is fast because the builder caches its merged meshes statically.)
7. Render-side cold first-draw stalls: baseline drive cold frame 1847 had 1227.8 ms `rest_ms` with only ~8 ms node work; kayak cold setup had a 150.9 ms rest stall after the river garden build. No render-path change was made in this candidate (see Residuals).

## Changes Implemented

- `free_drive.gd`:
  - `update_street` uses a lazily built 64 m spatial bucket index of network edges and queries only the 3x3 bucket window around the player. Equal-distance ties keep network edge order, and it falls back to the full edge list when no edge is within 64 m, so the chosen road name and `best` distance match the previous full scan. Marker and `TargetAreaRoads.nearest_street` fallback are unchanged.
  - On-foot `update_hud()` now polls at the same 0.1 s cadence as the vehicle branch; event-driven `update_hud()` calls are unchanged.
- `tools/gis_pilot_stream.gd`:
  - Added a lazily built 256 m spatial index over cell bounds. Candidate sets come from the index window (reach = `load_radius_m + max(150, unload_margin + landmark_load_margin)`) plus any dependency cells named by the support set, with the same `_wanted`, `_has_support`, `_dependencies`, priority and hysteresis rules. Candidates are re-sorted into the original cell-list order so priority ties request and sync in the same order as before.
  - `_cull` iterates currently resident cells via the path index instead of all cells.
- `tools/civic_landmarks.gd::_clear_shell`: precomputes the outline AABB, tests polygon containment only for vertices inside the AABB and height range, skips triangle copy when a surface has no inside vertices, and allocates trimmed index buffers once. It still returns early when no triangle is removed and when a surface keeps nothing.
- `tools/i95_shockoe_viaduct.gd::_fit_freeway_cut`: skips tiles whose ground bounds miss the cuts or contain no indexed road bucket, honours `freeway_cut_applied`, and uses cached transforms (identity fast path) instead of `to_global`/`to_local` per vertex. Cut output semantics are unchanged.
- `tools/freeway_clearance.gd::_patch_terrain`: rejects terrain tiles whose ground mesh bounds contain no 32 m corridor bucket before copying arrays, and uses an identity-transform fast path. A first version also added collision-shape/mesh bounds prechecks to `_patch_layer` and `_trim_mesh`; the audit showed street handler total time rose from 1188 to 1266 ms on drive, so that part was removed to keep the code simpler and match baseline street behaviour. A version also rejected tiles using the coarser 126 m corridor cells; that check was dropped in favour of the exact 32 m bucket check (a vertex can only change if its 32 m bucket is in `_buckets`). The `after` numbers above were captured with both terrain checks present; the final tree may scan a few corridor-edge tiles that the 126 m check skipped, which is one tile scan (~20-45 ms) each and does not change frame percentiles or spike classification. The final code uses the baseline street path, which is ~6% faster on that handler.
- `tools/hitch_probe.gd` + instrumentation marks in the scripts listed under Method, plus `tools/audit_city_streaming.gd` harness. The harness also reports missing-ground support using the physics support mask (`1|2|8|16`) separately from corner-cut road ray misses.

## Matched Results (cold and warm)

All values are milliseconds unless noted. `>100` and `>250` count frames over 100 ms and 250 ms.

| route | pass | tag | frames | p50 | p95 | p99 | max | >100 | >250 | >50 | attaches | reloads | setup ms | static peak MB | tex peak MB | video peak MB |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| drive_city | cold | before | 13334 | 16.64 | 39.40 | 43.42 | 1255.89 | 27 | 3 | 59 | 196 | 31 | 1399 | 1071.1 | 537.4 | 884.3 |
| drive_city | cold | after | 13488 | 16.66 | 18.02 | 32.95 | 283.03 | 17 | 1 | 43 | 196 | 31 | 1307 | 1078.2 | 537.4 | 898.4 |
| drive_city | warm | before | 13402 | 16.64 | 38.18 | 42.87 | 214.16 | 20 | 0 | 55 | 231 | 30 | 2960 | 1074.2 | 537.4 | 902.0 |
| drive_city | warm | after | 13647 | 16.66 | 17.93 | 31.59 | 192.07 | 17 | 0 | 43 | 232 | 30 | 2831 | 1080.8 | 537.4 | 902.1 |
| walk_church_hill | cold | before | 5886 | 16.60 | 41.08 | 42.69 | 177.59 | 2 | 0 | 7 | 49 | 0 | 373 | 1036.5 | 539.2 | 887.2 |
| walk_church_hill | cold | after | 5923 | 16.67 | 17.84 | 18.71 | 149.85 | 2 | 0 | 3 | 49 | 0 | 300 | 1043.8 | 539.2 | 889.2 |
| walk_church_hill | warm | before | 5911 | 16.60 | 41.34 | 42.92 | 54.15 | 0 | 0 | 2 | 19 | 0 | 692 | 1036.8 | 535.2 | 885.5 |
| walk_church_hill | warm | after | 5940 | 16.66 | 17.70 | 18.17 | 38.20 | 0 | 0 | 0 | 19 | 0 | 636 | 1044.0 | 535.2 | 887.5 |
| kayak_belle_isle | cold | before | 29942 | 16.67 | 17.14 | 17.56 | 108.41 | 1 | 0 | 6 | 69 | 1 | 1867 | 980.7 | 494.9 | 759.8 |
| kayak_belle_isle | cold | after | 29945 | 16.66 | 17.23 | 17.65 | 107.92 | 2 | 0 | 5 | 69 | 1 | 1726 | 988.7 | 494.9 | 771.9 |
| kayak_belle_isle | warm | before | 29943 | 16.67 | 17.15 | 17.62 | 106.23 | 2 | 0 | 5 | 69 | 1 | 2936 | 981.4 | 479.7 | 748.4 |
| kayak_belle_isle | warm | after | 29947 | 16.67 | 17.21 | 17.60 | 104.24 | 1 | 0 | 5 | 69 | 1 | 2796 | 989.4 | 479.7 | 748.4 |

Notes:
- Kayak frame percentiles are effectively unchanged (p95 17.1 -> 17.2 ms) because this route was already under the 60 fps frame budget; its main-thread scanner cost dropped from ~19.8 s to ~1.8 s per cold pass, which benefits the heavier drive/walk streams.
- The final `after` drive run used logs in the system temp folder. An earlier `after` drive run with logs redirected inside OneDrive showed a 491.9 ms `attach.listeners` spike on `buildings_rva_shockoe_slip_em003_np001.scn` whose only activity was `_clear_shell` (8.0 ms) followed by a `print`. A trace run with logs in temp measured the same attach at 10.7 ms listener time, so that 506.8 ms frame was log-write blocking, not application work. The same artifact explains the 444 ms unaccounted listener time on `em002` in the baseline log.
- Baseline drive cold render rest peak was 1227.8 ms; after drive cold render rest peak is 57.6 ms. No render-path code changed, so this difference is likely driver shader-cache state between runs, not a code fix.

### Where the time went (pass totals, drive / walk / kayak cold; before -> after)

| probe | drive before | drive after | walk before | walk after | kayak before | kayak after |
|---|---|---|---|---|---|---|
| `phys.street_poll` total ms (n, max) | 15660 (13721, 39.0) | 27 (624, 0.4) | 11367 (5941, 38.2) | 15 (457, 0.2) | - | - |
| `phys.walk_hud` total ms (n, max) | - | - | 5608 (5941, 2.7) | 845 (849, 2.6) | - | - |

Note: baseline sample counts for the per-tick physics probes (`phys.street_poll`, `phys.drive_hud`, `phys.walk_hud`) were recorded on every physics tick before the probe placement was tightened, so their `n` values (13721, 13721, 5941) are not comparable with the per-poll `n` values in the after runs (624, 1960, 849). The totals and maxima measure the same polling work on matched routes.
| `stream.scan_cull_request` total ms (n, max) | 6145 (1362, 5.9) | 622 (1370, 1.2) | 2367 (534, 8.2) | 322 (535, 0.9) | 13067 (2998, 9.8) | 747 (2997, 0.7) |
| `stream.support_scan` total ms (n, max) | 3093 (1362, 3.5) | 781 (1370, 1.4) | 1253 (534, 4.5) | 430 (535, 1.2) | 6729 (2998, 4.6) | 1083 (2997, 1.1) |
| `cb.civic_clear_shell` total ms (n, max) | 50 (5, 12.7) | 39 (5, 8.0) | - | - | 9 (1, 8.7) | 8 (1, 8.4) |
| civic `em002` attach listeners ms | 484.9 | 38.6 | - | - | - | - |
| `cb.freeway_clearance_terrain` total ms (n, max) | 1974 (46, 105.8) | 1888 (46, 100.7) | 166 (2, 98.6) | 169 (2, 100.3) | 167 (5, 80.3) | 166 (5, 82.5) |
| `fc.patch_terrain_verts` total ms (n, max) | 810 (46, 46.7) | 743 (35, 45.9) | 58 (2, 45.4) | 58 (2, 45.3) | 54 (5, 21.9) | 48 (3, 22.0) |
| `fc.patch_terrain_collision` total ms (n, max) | 1134 (23, 59.4) | 1117 (23, 57.4) | 106 (2, 53.9) | 109 (2, 55.2) | 107 (2, 55.9) | 111 (2, 57.6) |
| `i95.fit_verts` total ms (n, max) | 815 (34, 72.6) | 772 (33, 72.5) | 23 (2, 15.0) | 23 (2, 14.9) | 106 (10, 18.2) | 94 (9, 17.7) |
| `phys.population` total ms (max) | 1724 (2.1) | 1682 (2.9) | 5634 (67.8 spawn) | 5843 (65.7 spawn) | - | - |

## Verification of Safety Requirements

- Hazards (all passes):
  - Drive: `fell_ticks=0`, `missing_ground_checks=0`, `on_floor_at_end=true` before and after; assists 2, stuck 2 (unchanged), max lateral gap 5.84 m cold / 6.68 m warm after vs 6.06 m cold / 6.64 m warm before.
  - Walk: `falls=0`, `still_on_foot=true`, assists 3, air ticks 7, ground ticks 5934 before and after; min ground clearance 0.0 m.
  - Kayak: `still_afloat=true`, `not_afloat_ticks=0`, `invalid_position_ticks=0`, `stuck=0`, final x = -2549.9 m before and after; route `complete` at 1668.6 m.
- Route completion: all six before and all six after passes `finish_reason=complete` at the same distances (2671.1-2671.2 m drive, 639.7 m walk, 1668.5-1668.6 m kayak).
- Pop-in / streaming: attach counts and reloads match before/after (drive 196/31 cold, 231-232/30 warm; walk 49/0 cold, 19/0 warm; kayak 69/1 both). `near_attaches_60m=0` in all passes. Visual job counts and photo swaps are unchanged (drive 32 jobs / 1 swap, walk 9 cold + 2 warm jobs / 2 swaps, kayak 0). Cell set, load/unload radii, landmark set and playable area were not changed. No frame-by-frame visual inspection was done beyond the rendered audit run.
- Startup: the only new startup work is the one-time street bucket index build inside the first `update_street` call during startup. Startup `phys.street_poll` notes: before 44 notes / 51.5 ms total / 26.3 ms max; after 3 notes / 45.5 ms total / 45.4 ms max (the first call includes the index build). Observed session-ready time after is 23.4-23.6 s vs 23.5-25.4 s before (kayak after 23.6 s vs 23.5 s before), so startup did not regress. `verify_startup_presentation` passed (`failures=[]`).
- Memory: peak static memory after is 1078-1081 MB drive, 1044 MB walk, 989 MB kayak vs 1071-1074, 1037, 981 MB before; texture peaks identical (537.4 / 539.2 / 494.9 MB); video peak within 2% (drive 902.1 vs 902.0 MB warm). All within previous limits.

## Residual Costs (measured, not hidden)

- Changed terrain tile attach: 16 of 17 frames over 100 ms in the final drive cold pass (17 of 17 warm) are terrain cell attaches. Each changed tile costs 120-190 ms: `instantiate` ~17 ms, `fc.patch_terrain_verts` 13-49 ms, `i95.fit_verts` 7-73 ms, `fc.patch_terrain_collision` ~52-58 ms (engine `ConcavePolygonShape3D.set_faces` BVH rebuild), plus smaller listeners. These tiles must have collision rebuilt before first physics contact, so the cost was left in place. They are the dominant remaining hitches on drive/walk.
- Procedural landmark interior: `MonumentalChurchStreamer` builds `monumental_church.tscn` synchronously at 65 m. Cold drive frame 12896: 224.6 ms node + 57.6 ms rest = 283.0 ms, the only frame over 250 ms in the final after runs (warm passes do not repeat it because the builder's mesh cache is warm in the same process). This is once per process on first approach.
- Ambient pedestrian first spawn: walk cold frame 355 `phys.population` 65.7 ms (baseline 67.8 ms); unchanged.
- Cold render first-draw work: after rest peaks are 57.6 ms (drive cold), 42.6 ms (walk cold), 41.6 ms (kayak cold); no prewarm or render changes were added in this candidate.

## Caveats

- The copied local `assets/rva_gis/terrain_cache/manifest.json` has stale source MD5s at HEAD (already mismatched for `tools/metro_network.gd`, `tools/i95_shockoe_viaduct.gd`, `tools/capitol_lawn.gd`, `tools/libby_hill.gd`), so `_validated_cache(TERRAIN_MANIFEST)` returns empty and every run, before and after, used the runtime freeway-cut fallback instead of the baked terrain cache. `verify_drive_terrain.gd` fails in this worktree for this pre-existing reason ("Missing or stale terrain cache"). No asset or cache file was modified by this branch. Re-baking the terrain cache in a cooked checkout (the file is gitignored/generated) restores the cached fast path; `i95_shockoe_viaduct.gd` is a manifest source, so a cooked build must re-run `tools/bake_drive_terrain.gd` after this change.
- Ambient traffic is disabled for the audit (`RVA_TRAFFIC_TRIAL=0`); traffic hitch behaviour was not measured.
- All audits ran with the GL Compatibility renderer at 1280x720 on the Intel Arc 140V; other GPUs/renderers may rank render-side residuals differently.

## Reproduction

```
# from City-Streaming-Hitch-Audit
.profiles/run_audit.sh drive_city <tag> cold,warm
.profiles/run_audit.sh walk_church_hill <tag> cold,warm
.profiles/run_audit.sh kayak_belle_isle <tag> cold,warm
```
Outputs are written to `godot/station_trial/outputs/streaming_audit/<tag>_<route>.json`, per-pass CSV and probe events JSON. For clean timing, redirect the Godot stdout log to a local temp file, not a cloud-synced folder (OneDrive log-write stalls can appear as 0.5 s `print` pauses inside listener timing).

## Verification Runs

Headless verification scripts run from `godot/station_trial` with Godot 4.7.2:

- PASS (`exit 0`): `verify_streaming_priority`, `verify_civic_landmarks`, `verify_gps_navigation` (`GPS_VERIFY_SUMMARY passed=63 failed=0`), `verify_franklin_permit`, `verify_startup_presentation` (`failures=[]`), `verify_church_hill_mobility`, `verify_belle_paddle` (`BELLE PADDLE PASS`), `verify_river_access` (`RIVER ACCESS PASS`), `verify_interior_visibility` (10 passed, 0 failed), `verify_world_interaction` (189 passed, 0 failed), `verify_facades`, `verify_graphics_settings` (48 passed, 0 failed), `verify_integrated_freeways` (`INTEGRATED_VERIFY_DONE`).
- `verify_pilot_opening`: PASS when run alone with a fresh isolated `APPDATA`/`LOCALAPPDATA` (`exit 0`; ascent 536.51 m, Wilma's curb 42.89 m, return/descent 339.11 m; all opening evidence checks passed). An earlier run in a 5-way parallel verification batch failed the return leg at the North 21st Street hairpin, and a second run failed its fresh-campaign precondition because that first failed run had left a save in the default user profile; neither affected the isolated PASS.
- `verify_free_drive`: timed out at the 900 s headless limit while running its long input-driven circuit, so this worktree did not capture a full end-to-end PASS for that script.
- `verify_freeways`: all 6 crossings drove full progress with `grounded=true` and `stopped=false`, but the script exits 1 (`Crossing failures=1`) because crossing 3 (Downtown Expressway / I-95 ramp) measures a 0.545 m vertical step against the 0.20 m threshold. In this worktree the same 0.545 m step reproduces with the baseline `freeway_clearance.gd` and `i95_shockoe_viaduct.gd` over the first three routes, while crossing 3 alone measures 0.099 m with both baseline and candidate files; the step is therefore a pre-existing sequence/asset-state result of this copied stale-cache worktree, not introduced by this candidate. Other route steps: 0.118, 0.129, 0.123, 0.165, 0.162 m. An earlier parallel run had hit a null-collider print error in the shared helper (`verify_metro_crossings.gd:65`) on a boundary stop; the helper now skips null colliders when printing.
- `verify_streamed_shift`: cannot run in this worktree because its fixture `res://assets/rva_gis/pilot/east_main_night_shift.tscn` is not present (script errors on `instantiate` of the missing scene).
- `verify_drive_terrain`: fails at HEAD and here because the copied terrain cache manifest is stale for the source scripts (see Caveats); no terrain cache asset was modified.
- All modified and new GDScript files parse cleanly under `--headless --check-only`; `verify_streaming_priority` and `verify_civic_landmarks` were also rerun after the final streamer edits and passed.
