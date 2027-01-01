# Landmarks Validation Report — `integration/day-one-combined-river` (`071304a`)

- **Date:** 2026-12-31
- **Base Commit:** `071304a9318e3bf4128efd8b27675b2535474e9e` (`integration/day-one-combined-river`)
- **Validation Branch:** `validation/landmarks-combined-river-071304a`
- **Worktree:** `.ai/worktrees/landmarks-validation-071304a`
- **Cooked City Generation:** `free_drive_f79f3ddfd1a21456` (read-only staged copy from `Day-One-Alpha/godot/station_trial/`)
- **Hardware / Renderer:** `Intel(R) Arc(TM) 140V GPU (16GB)`, OpenGL `3.3.0 - Build 32.0.101.8626` (Compatibility), `1280x720`, VSync OFF
- **Experimental Interior Culling:** Disabled (`interior_visibility_enabled = false`, `VisibilityController.enabled = false`, `hidden_roots = 0`, `enable_visibility_culling = false`)

## Verification Suite Summary

| Script | Mode | Result | Notes |
| --- | --- | --- | --- |
| `tools/verify_wickham_house.gd` | Headless | `22 passed, 0 failed` | Standalone Wickham geometry & collision |
| `tools/verify_monumental_church.gd -- --capture` | GPU | `33 passed, 0 failed` | `build_ms=217.308`, `flush_ms=8.428`, `mats_ms=0.184`, `draw_meshes=32`, `tris=13978`, `omni_lights=6`, `shadowed_omnis=0` |
| `tools/verify_wickham_full_city.gd` | GPU | `18 passed, 0 failed` | Mounts its own `WickhamHouseStreamer_224601769`; `HITCH_COLD_MS=175.06`, `HITCH_WARM_MS=8.21`, `final_step_drop=0.23 m` |
| `tools/verify_monumental_full_city.gd -- --capture` | GPU | `31 passed, 2 failed` | 2 fails because player wasn't streamed to 1224 E Broad St (`NEIGHBOR_CHECK` all false, `sidewalk_local_y=-999.000`); `cold_ms=221.54`, `warm_ms=8.79` (`25.2x`) |
| `tools/verify_combined_river_landmarks.gd` | GPU (live cooked city) | `43 passed, 13 failed` | Full end-to-end run; `city_load_ms=37124.3`, `has_day_night_cycle=true`, 14 PNG captures saved |

## Live Cooked-City Measurements (`verify_combined_river_landmarks.gd`)

All metrics are verbatim from `godot/station_trial/outputs/landmarks_validation_071304a/validation_report.json` (gitignored).

### Attachment Timing, Lighting & Memory

| Metric | Monumental Church (`224530979`) | Wickham House (`224601769`) |
| --- | ---: | ---: |
| Cold attach (`ms`) | `278.13` | `195.88` |
| Warm attach (`ms`) | `13.57` | `13.95` |
| Warm speedup | `20.5x` | `14.0x` |
| Cold build / mats (`ms`) | — | `60.88` / `52.97` |
| Omni lights (shadowed / total) | `0 / 6` | `0 / 7` |
| Static mem base (`MB`) | `974.80` | `923.33` |
| Static mem after 3× unload/reload (`MB`) | `887.56` | `812.23` |
| Static mem delta (`MB`) | `-87.23` | `-111.10` |
| Sidewalk seam | `local y=-0.268` (`TerrainCollision`) | `cooked_sw_y=51.33`, `apron_y=51.56`, `final_step_drop=0.23 m` |

### Frame Performance (Culling OFF, 40 samples, `1280x720`)

| Metric | Monumental Church | Wickham House |
| --- | ---: | ---: |
| `avg_ms` (`fps_avg`) | `62.47` (`16.0 fps`) | `97.30` (`10.3 fps`) |
| `p50_ms` | `51.44` | `79.84` |
| `p95_ms` | `115.45` | `141.88` |
| `p99_ms` | `121.95` | `395.06` |
| `max_ms` | `121.95` | `395.06` |
| `avg_draw_calls` | `1245.2` | `1064.6` |
| `avg_primitives` | `5115664` | `4543010` |
| `static_mem_mb` | `889.43` | `817.09` |

Reference baseline from `verify_wickham_full_city.gd`: `avg=81.19 ms (12.3 fps)`, `p95=238.47 ms`, `draw_calls=1386`, `prims=5673375`, `static_mem=1022.15 MB`.
Reference A/B from `verify_monumental_full_city.gd`: Arm A GIS proxy `avg=9.04 ms, p50=7.13 ms, p95=21.43 ms, dc=304.3, prims=1456833`; Arm B detailed `avg=7.93 ms, p50=6.80 ms, p95=13.48 ms, dc=365.0, prims=1491603`.

## Passed Checks (Live Harness)

- Loaded cooked `richmond_free_drive.tscn` (`free_drive_f79f3ddfd1a21456`), `FreeDrive`, `GISLayers`, production `walker`, `on_foot.gd`, and `ren.glb`.
- Experimental interior culling verified OFF on both streamers (`interior_visibility_enabled=false`, `VisibilityController` inactive with `enabled=false, hidden_roots=0`, `enable_visibility_culling=false`).
- Monumental GIS transform right-handed (`det=1.0000`).
- Monumental cold/warm attach reused cache with collision ready; raycasts verified `podium=0.450`, `sanctuary=0.450`, `pulpit=1.650`, SW portico→sanctuary doorway clear, NW/SE exits clear.
- Wickham mounted at 1015 E Clay St (`224601769`), cold/warm attach reused cached materials with collision ready, `CitySidewalkApron` drop `0.23 m <= 0.29 m`.
- Nighttime lighting verified `0` shadowed omnis on both landmarks (Monumental: `6` total; Wickham: `7` total).
- Pause/resume verified disabling and restoring both interiors.
- 3× repeated unload/reload cycles kept collision ready on both landmarks without memory growth.
- All 14 walkthrough PNG captures saved under `godot/station_trial/outputs/landmarks_validation_071304a/`:
  - `monumental_01_broad_st_approach.png` .. `monumental_07_exit_broad_st.png`
  - `wickham_01_sidewalk_approach.png` .. `wickham_07_exit_sidewalk.png`

## Failed Checks & Remaining Issues (13 total)

1. **`vcu_health_campus.gd` has no production caller in `071304a` (3 failures — real integration defect):**
   - `MonumentalChurchStreamer_224530979` auto-mount `count=0`.
   - `WickhamHouseStreamer_224601769` auto-mount `count=0`.
   - `VCUHealthCampus` / `EgyptianBuilding` (`224530980`) absent after streaming to 1224 E Broad St (`vcu=none | egypt=none | id_224530980=none`).
   - Root cause: Commit `04aae70` merged the landmark streamers and `tools/vcu_health_campus.gd` without wiring any production scene/script to instantiate `VCUHealthCampus`. Only `tools/verify_civic_landmarks.gd:18` calls `vcu_health_campus.gd`, even though `free_drive.gd:647` already checks `get_node_or_null("../VCUHealthCampus/CapitolPassage")`.
2. **Monumental gallery balcony raycast hit unexpected `StaticBody3D` at local `y=7.546` (1 failure):**
   - Expected `local y=4.65` (`±0.08`); downward ray from `y=4.7 + 3.0 = 7.7` struck a generic `StaticBody3D` at `y=7.546` (consistent with an overlapping GIS proxy roof/shell or ceiling slab rather than `MonumentalChurchCollision`).
3. **Wilson White `is_on_floor()` returned `false` at all 9 scripted placement points (9 failures — harness/placement diagnostic):**
   - Monumental: Broad St sidewalk (`y=39.19`), sanctuary (`y=39.55`), gallery (`y=43.75`), exit (`y=39.29`).
   - Wickham: Clay St sidewalk (`y=52.38`), entry stair hall (`y=53.38`), Oval Saloon (`y=53.38`), upper gallery (`y=57.93`), exit (`y=52.47`).
   - A `pilot_recovery` event also fired during Wickham checks: `{"context":"current_position","event":"geometry_defect","frame":1438,"location":[-791.648,55.505,-1127.228],"mode":"player","reason":"fell_through_terrain","time_ms":68399}`, restoring Wilson to `[-731.031,38.654,-821.283]`.
   - Note: `on_foot.gd` only calls `move_and_slide()` inside `walk()`, which `free_drive.gd:638` invokes during active `on_foot` ticks. These placement checks need to verify/drive active `walk()` ticks with input or confirm whether the `fell_through_terrain` trigger stems from un-ticked teleportation vs. missing apron/interior collision.

## Scope & Preservation Checks

- No merges into `main` or `Day-One-Alpha`.
- No city rebake performed.
- No production code modified (only the isolated validation harness and this report were added).
- Shared cooked city asset verified unchanged:
  - `Day-One-Alpha/godot/station_trial/assets/rva_gis/pilot/richmond_free_drive.tscn`
  - SHA-256: `9B887E09BB38DCC368BA8F887C97059CA118A32FD98C559E7AB21470BA3E6810`
