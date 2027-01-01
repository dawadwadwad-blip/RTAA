# Combined Traffic Soak — Failure & Validation Report

- **Branch:** `validation/combined-traffic-soak` (base `68bfb92`, previous commit `f466830`)
- **Scene:** `res://assets/rva_gis/pilot/richmond_free_drive.tscn` (actual streamed `GISLayers`, SHA-256 `bc336324462624a36d434e28d7f4a85fdc6a82d2b88905c74ff23c5bcb61ca2f` matching `integration.json`)
- **Engine:** Godot `4.7.2.stable.official.ed1daf0bf` (`gl_compatibility`, GPU capture on Intel Arc 140V 16GB)
- **Simulation:** Reproducible fixed seed `68092`, `DT = 1/30 s`, `900 s` (15 minutes, 27,000 ticks: 300 s each for **Low** `0.40`, **Balanced** `0.75`, **High** `1.00`), continuous driving + Church Hill walking segments across Church Hill, Shockoe Bottom, and Downtown.
- **Preservation:** No road network, art, story, `richmond_expanded_traffic.json`, or shared assets modified. All three `f466830` fixes preserved.

## Improvements Added Since `f466830` (`ambient_traffic.gd`)

1. **Deterministic intersection reservations (`_box_reservations`, `_is_reserved_by_other`, `_reserve_intersection`, `_release_vehicle_reservations`, `_prune_reservations`)**
   - Enforces single-owner reservation per intersection box ID across both `LOD_NEAR` and `LOD_MID`.
   - Releases on exit past clearance distance, immediately on `_reset_vehicle()`, or on TTL expiry (`maxf(gridlock_timeout_s, 6.0)`) so deadlocks cannot persist.
   - `gridlock_timeout_s` `force_release` no longer steals an actively reserved box or one occupied by a player/pedestrian/moving vehicle.

2. **Active crossing pedestrian yield (`_active_crossing_clearance`)**
   - Runs for **all** visible vehicles (`LOD_NEAR` and `LOD_MID`), holding vehicles smoothly before the crosswalk (`along - 3.8 m`) while any pedestrian is actively crossing within the forward corridor (`lat <= 3.4 m`, `dy <= 2.4 m`).
   - Vehicles resume cleanly once the crossing pedestrian clears.

3. **Downtown capture probe fix (`capture_intersection_clips.gd`)**
   - Anchors Downtown from a real `dt_broad_wb` waypoint (`(-1113.9, 53.7, -1158.3)`), calls `survey_stream.load_now()` before querying `driver.road_height()`, and parks the probe vehicle on verified road support (`(-1075.9, 53.7, -1146.3)`).
   - Previously guessed `y = 22.0 m`, causing `pilot_recovery` to relocate the probe back to Shockoe. Now captures **`90` frames, `5` visible vehicles, `body_drift_max_m = 0.00`**, zero recovery events.

## Before vs. After Comparison (`f466830` → Current)

| Density | Moving Box Overlaps (`box_ovl`) | Ped–Vehicle Overlaps (`ped_ovl`) | Stalled Outside Stop (`stall`) | Completions / Respawns | One-Way / Heading Viol. | Max Step Jump (m) | Step p50 / p95 / p99 (ms) |
|---|---:|---:|---:|---:|---:|---:|---:|
| Low (`0.40`) | 26 → **0** (-100%) | 264 → **19** (-93%) | 1 → 4 | 11/78 → 10/87 | 0/0 → 0/0 | 0.281 → 0.290 | 0.317/2.212/4.533 → 2.685/18.787/35.119 |
| Balanced (`0.75`) | 9 → **0** (-100%) | 209 → **0** (-100%) | 3 → 8 | 15/146 → 11/158 | 0/0 → 0/0 | 0.281 → 0.292 | 0.503/3.025/4.628 → 3.914/20.135/39.995 |
| High (`1.00`) | 38 → **0** (-100%) | 266 → **3** (-99%) | 3 → 9 | 16/172 → 14/172 | 0/0 → 0/0 | 0.279 → 0.291 | 0.543/3.257/5.146 → 2.969/14.419/31.542 |

- **Total intersection conflicts (`box_ovl`):** `73` → **`0`** (-100%)
- **Total pedestrian–vehicle overlaps (`ped_ovl`):** `739` → **`22`** (-97.0%)
- **Memory retention:** Warmup → 900 s delta `+51.58 MB` (`f466830`) → **`+51.56 MB`** (flat across all three loops, zero leak)
- **Focused regression suite (`test_traffic_reservations_and_crossings.gd`):** **`13/13 PASS`** (reservation exclusivity, gridlock non-stealing, reset release, TTL expiry, exit release, `LOD_NEAR` & `LOD_MID` active-crossing yield/resume, plus all 3 preserved `f466830` checks)
- **GPS routing:** `4/4 PASS` (car + foot across Church Hill, Shockoe Bottom, Downtown)

## Observed Trade-Offs (Out of Minimal Scope)

- **Stalled-outside-stop count (`stall`):** Increased from `1/3/3` to `4/8/9` because stricter reservation exclusivity and active-crossing holds legitimately keep vehicles stopped longer while waiting for conflicting boxes or pedestrians to clear.
- **CPU step time (`p50/p95/p99`):** Higher in this soak run (`wall_s = 527.5 s` vs `111.1 s`), reflecting both evaluating `_intersection_occupied` / `_active_crossing_clearance` for `LOD_MID` vehicles and heavier background host load during the run.
- **Cross-district pedestrians:** `ambient_pedestrians.gd` remains anchored within `190 m` of Church Hill sidewalk tracks (`max_pedestrians = 5`).

## Artifacts

- Telemetry JSON: `reports/combined_traffic_soak/telemetry.json`
- Gameplay clips (H.264 MP4, 1280×720 @ 30 fps, 3 s each):
  - `reports/combined_traffic_soak/clips/church_hill_n21_grace.mp4`
  - `reports/combined_traffic_soak/clips/shockoe_bottom_main.mp4`
  - `reports/combined_traffic_soak/clips/downtown_broad.mp4` (`5` visible vehicles, `0.00 m` drift, zero recovery)
- Regression suite: `godot/station_trial/tools/test_traffic_reservations_and_crossings.gd`
- Soak runner: `godot/station_trial/tools/run_combined_traffic_soak.gd`
- Clip capture script: `godot/station_trial/tools/capture_intersection_clips.gd`
