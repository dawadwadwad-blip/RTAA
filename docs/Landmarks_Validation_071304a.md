# Landmarks Validation Report — `integration/day-one-combined-river` (`071304a`)

- **Date:** 2026-12-31
- **Base Commit:** `071304a9318e3bf4128efd8b27675b2535474e9e` (`integration/day-one-combined-river`)
- **Validation Branch:** `validation/landmarks-combined-river-071304a` (continued from `bc83e11`)
- **Worktree:** `.ai/worktrees/landmarks-validation-071304a`
- **Cooked City Generation:** `free_drive_f79f3ddfd1a21456` (read-only staged copy from `Day-One-Alpha/godot/station_trial/`)
- **Hardware / Renderer:** `Intel(R) Arc(TM) 140V GPU (16GB)`, OpenGL `3.3.0 - Build 32.0.101.8626` (Compatibility), `1280x720`, VSync OFF
- **Experimental Interior Culling:** Disabled (`interior_visibility_enabled = false`, `VisibilityController.enabled = false`, `hidden_roots = 0`, `enable_visibility_culling = false`)

## Root Causes Found & Fixes Applied

1. **`VCUHealthCampus` not mounted in production (`free_drive.gd`):**
   - Added idempotent deferred `_mount_vcu_health_campus()` called from `FreeDrive._ready()` (outside `base_map_only`).
   - Checks both `_vcu_campus_queued` and `host.get_node_or_null("VCUHealthCampus") != null`, ensuring `VCUHealthCampus`, `MonumentalChurchStreamer_224530979`, `WickhamHouseStreamer_224601769`, `EgyptianBuilding`, `PatrickHenryBuilding`, `CivicLandmarks`, and `CapitolPassage` each mount exactly once.
2. **Overlapping cooked GIS proxy over Monumental Church (`tools/civic_landmarks.gd`, `tools/vcu_health_campus.gd`):**
   - Probing revealed `buildings_rva_shockoe_slip_em002_np001` retained Monumental Church's GIS shell (`StaticBody3D` at local `y=7.546`, blocking downward rays over the gallery balcony).
   - Added `Civic.connect_monumental(stream, site)` using the existing `_replace_shell()` helper (`low=34, high=58`), removing **121 imported triangles** cleanly at runtime without rebaking. Zero cooked `buildings_*.scn` tiles overlap Wickham House (`-798.4, -1116.9`), so its proxy replacement stays in `vcu_health_campus.gd`.
   - Neighboring replacements remain intact: Monroe garage (`631`), Madison (`90`), Patrick Henry (`123`), Capitol Square (`223`), and `EgyptianBuilding` (`224530980`).
3. **Walkable stairs missing `PAVEMENT_LAYER` (`8`) & Monumental Broad St threshold gap (`monumental_church_builder.gd`, `wickham_house_streamer.gd`, `wickham_house_builder.gd`):**
   - `on_foot.gd`'s `step_up()` only raycasts against `PAVEMENT_LAYER = 8`. Previously Monumental Church (`_col_body.collision_layer = 1`) and Wickham House (`ApronStep_*`, `EntryStep_*`, `PorticoDeck` on layer `1`) prevented Wilson from stepping up without jumping.
   - Set `collision_layer = 1 | 8` on `MonumentalChurchCollision`, Wickham `CitySidewalkApron` step/skirt colliders, and Wickham `EntryStep_*` / `PorticoDeck` / `StairTread*` (in both live and cached collision paths).
   - Monumental's first portico step (`0.15 m`) sat `0.418 m` above the live East Broad St sidewalk (`local y=-0.268 m`, exceeding `STEP_HEIGHT = 0.29 m`). Added 2 grounded threshold apron steps (`y=0.00`, `-0.15`, bottom `-0.45 m`) reducing the final riser to `0.118 m`.
4. **Live verifier upgraded to real production-controller walkthroughs (`tools/verify_combined_river_landmarks.gd`):**
   - Removed manual streamer mounting; asserts automatic, idempotent mounting of `VCUHealthCampus` and both streamers (`count=1`).
   - Replaced scripted `step_out()` teleports with continuous walking driven by `Input.action_press(&"gas")` and `fd.walk_yaw` through `FreeDrive._physics_process()` -> `on_foot.gd`'s `walk()`, routing around Monumental's central 1811 memorial urn (`x=2.6`) and using Wickham's actual rotated transform (`WORLD_YAW_DEG = -37.64`).
   - Confirmed the prior `bc83e11` Wickham `fell_through_terrain` recovery event (`[-791.648, 55.505, -1127.228]` → `[-731.031, 38.654, -821.283]`) was a harness artifact caused by teleporting between Monumental and Wickham upper gallery without resetting `last_floor` or driving `walk()`. With continuous production-controller walking and no weakening of recovery checks, **`walk_fall_throughs = 0`** for both buildings.

## Final Live Cooked-City Results (`59 passed, 0 failed`)

`city_load_ms = 21315.4`, `has_day_night_cycle = true`, 14 PNG walkthrough captures saved (gitignored) under `godot/station_trial/outputs/landmarks_validation_071304a/`.

### Continuous Walkthrough Verification

| Landmark | Route | Grounding & Arrival | Fall-throughs / Recoveries |
| --- | --- | --- | ---: |
| Monumental Church (`224530979`) | Broad St sidewalk (`y=38.82`) → portico podium (`y=39.50`) → around urn → sanctuary (`y=39.50`) → Broad St sidewalk (`y=38.84`) | Podium `min_dist=0.70 m, grounded=1.00`; sanctuary `min_dist=0.75 m, grounded=1.00`; exit `min_dist=0.70 m, grounded=0.90` | `0` |
| Wickham House (`224601769`) | East Clay St sidewalk (`y=51.33`) → apron/steps → portico (`y=53.33`) → entry stair hall (`y=53.37`) → Oval Saloon (`y=53.37`) → East Clay St sidewalk (`y=51.77`) | Portico `min_dist=0.69 m, grounded=1.00`; hall `min_dist=0.74 m, grounded=1.00`; Oval Saloon `min_dist=0.74 m, grounded=1.00`; exit `min_dist=0.72 m, grounded=0.84` | `0` |

### Attachment Timing, Lighting, Memory & Settled Performance (Culling OFF, 48 samples)

| Metric | Monumental Church (`224530979`) | Wickham House (`224601769`) |
| --- | ---: | ---: |
| Cold / warm attach (`ms`) | `159.66` / `9.50` (`16.8x`) | `9.73` / `9.50` (auto-loaded warm; `mesh_cached=true, mats_cached=true`) |
| Gallery / seam | `gallery local y=4.650` (`MonumentalChurchCollision`) | `cooked_sw_y=51.33`, `final_step_drop=0.23 m <= 0.29 m` |
| Omni lights (shadowed / total) | `0 / 6` | `0 / 7` |
| Static mem base → after 3× cycle (`MB`) | `891.37` → `845.37` (`-46.00 MB`) | `902.66` → `825.97` (`-76.70 MB`) |
| `avg_ms` (`fps_avg`) | `24.92` (`40.1 fps`) | `18.51` (`54.0 fps`) |
| `p50_ms` / `p95_ms` / `p99_ms` / `max_ms` | `19.50` / `58.86` / `64.57` / `64.57` | `12.42` / `61.42` / `67.44` / `67.44` |
| `avg_draw_calls` / `avg_primitives` | `1012.5` / `4593872` | `724.0` / `2186306` |
| `static_mem_mb` | `846.80` | `828.78` |

## Scope & Preservation Checks

- No merges into `main` or `Day-One-Alpha`.
- No city rebake performed; `on_foot.gd` and recovery thresholds were not weakened.
- Shared cooked city asset verified unchanged:
  - `Day-One-Alpha/godot/station_trial/assets/rva_gis/pilot/richmond_free_drive.tscn`
  - SHA-256: `9B887E09BB38DCC368BA8F887C97059CA118A32FD98C559E7AB21470BA3E6810`
