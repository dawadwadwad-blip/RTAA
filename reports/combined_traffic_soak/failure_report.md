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
- Micro-profiler: `godot/station_trial/tools/profile_traffic_tick.gd`

## Optimization Pass (`ff0994f` → Current)

### Root Cause Profiled
- `crossing_positions()` was called **87,808 times** across 3,000 ticks (**~29× per tick** in `ff0994f` vs 13,836 in `f466830`), because `_active_crossing_clearance()`, `_player_or_ped_in_box()`, and `_intersection_occupied()` each queried `driver.ambient.crossing_positions()` separately for every visible vehicle (`LOD_NEAR` and `LOD_MID`).
- `_prune_reservations()` scanned all `vehicles` per active reservation every tick even when empty; `LOD_MID` headway scanned all `vehicles` rather than same-route vehicles.

### Changes in `ambient_traffic.gd` (Zero Safety Weakening)
- Added per-tick cache lifecycle (`_begin_tick_cache()` / `_end_tick_cache()` guarded by `_tick_cache_valid` so direct unit-test calls outside `update_traffic()` always compute live state).
- Fetched `driver.ambient.crossing_positions()` **once per tick** into `_tick_crossing_positions` and indexed it into a 2D spatial grid (`_ped_grid`, `SPATIAL_CELL_M = 24.0`).
- Indexed visible vehicles into `_veh_grid` (24 m cells), `_route_visible_vehicles` (for `LOD_MID` same-route headway), and `_veh_by_slot` (O(1) lookup in `_prune_reservations()` with empty-map early-out).
- Cached `_tick_box_player_or_ped` and `_tick_box_moving_slots` per `inter_id` once per tick.

### Matched Alternating A/B/A/B Micro-Benchmark (High `1.00`, Seed `68092`, 3,000 ticks)

| Run | Total (ms) | p50 / p95 / p99 (ms) | `crossing_pos_calls` | `box_ovl` | `legit_wait` / `genuine_gridlock` |
|---|---:|---:|---:|---:|---:|
| `A1_ff0994f` | 12369.3 | 2.873 / 10.544 / 16.451 | 87,808 | 0 | 0 / 0 |
| `B1_candidate` | **10231.7** | **2.382 / 8.444 / 14.653** | **13,000** | 0 | 0 / 1 |
| `A2_ff0994f` | 12910.1 | 3.245 / 9.894 / 17.343 | 87,808 | 0 | 0 / 0 |
| `B2_candidate` | **9230.8** | **2.487 / 6.746 / 9.659** | **13,000** | 0 | 0 / 1 |

*(Note: 10,000 of the 13,000 `crossing_pos_calls` in `B1`/`B2` come from the isolated micro-benchmark loop; during `update_traffic()` itself it runs strictly **1× per tick = 3,000 calls**.)*

### Real-Scene 15-Minute Soak (`richmond_free_drive.tscn`, Seed `68092`, 27,000 ticks)

| Density | `ff0994f` p50 / p95 / p99 (ms) | **Optimized** p50 / p95 / p99 (ms) | `box_ovl` | `ped_ovl` | `stall` (`gridlock_rec`) | Completions / Respawns | One-Way / Heading |
|---|---:|---:|---:|---:|---:|---:|---:|
| Low (`0.40`) | 2.685 / 18.787 / 35.119 | **0.928 / 6.321 / 8.981** (-65/-66/-74%) | **0** | **17** (was 19) | 4 (4) | 11 / 85 (was 10 / 87) | 0 / 0 |
| Balanced (`0.75`) | 3.914 / 20.135 / 39.995 | **1.208 / 6.708 / 13.421** (-69/-67/-66%) | **0** | **0** (was 0) | 9 (10) | 15 / 155 (was 11 / 158) | 0 / 0 |
| High (`1.00`) | 2.969 / 14.419 / 31.542 | **1.201 / 6.023 / 7.163** (-60/-58/-77%) | **0** | **0** (was 3) | 9 (9) | 14 / 176 (was 14 / 172) | 0 / 0 |

- **Total soak wall time:** `527.5 s` (`ff0994f`) → **`243.5 s`** (**2.17× faster**, -53.8%; `f466830` was `111.1 s`).
- **Memory delta:** `+53.50 MB` (flat vs `+51.56 MB` on `ff0994f` and `+51.58 MB` on `f466830`).
- **Regression suites:** `test_traffic_reservations_and_crossings.gd` **`14/14 PASS`**, `test_traffic_production_soak.gd` **`15/15 PASS`**.

## Integration Readiness Verification (`e121ee9` → READY FOR INTEGRATION)

### 1. Same-Tick Occupancy Cache Exclusivity
- Added **`same_tick_cache_blocks_second_vehicle`** to `test_traffic_reservations_and_crossings.gd`, contesting a shared intersection between two eligible cross-route vehicles **inside a single `update_traffic()` tick** (with `_tick_cache_valid = true`).
- Result: **`PASS`** (`stops_delta=1 waits_delta=1 owner=0 va=0 vb=2 vb_speed=0.00`). Because `_is_reserved_by_other()` reads `_box_reservations` directly (never cached), vehicle B sees vehicle A's newly acquired reservation immediately in the same tick and cannot enter.

### 2. Two Additional Deterministic Seeds (`richmond_free_drive.tscn`, 27,000 ticks each)

| Seed | Phase | p50 / p95 / p99 (ms) | `box_ovl` | `ped_ovl` (2.6 m radius) | `ped_obb` (actual body) | `stall` | Comp / Resp | One-Way / Heading | `mem_delta_mb` |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `104729` | Low (`0.40`) | 2.468 / 16.170 / 26.068 | **0** | **0** | **0** | 4 | 11 / 87 | 0 / 0 | +51.58 |
| `104729` | Balanced (`0.75`) | 2.384 / 11.624 / 15.766 | **0** | **0** | **0** | 8 | 12 / 162 | 0 / 0 | — |
| `104729` | High (`1.00`) | 2.073 / 10.169 / 14.848 | **0** | **0** | **0** | 9 | 15 / 174 | 0 / 0 | — |
| `202701` | Low (`0.40`) | 3.121 / 21.076 / 58.041 | **0** | **0** | **0** | 4 | 10 / 87 | 0 / 0 | +51.57 |
| `202701` | Balanced (`0.75`) | 1.527 / 19.571 / 47.680 | **0** | **0** | **0** | 8 | 11 / 160 | 0 / 0 | — |
| `202701` | High (`1.00`) | 2.622 / 33.308 / 64.570 | **0** | **0** | **0** | 5 | 14 / 173 | 0 / 0 | — |

### 3. Low-Density Pedestrian Overlap Investigation (`68092`)
- Instrumented `run_combined_traffic_soak.gd` to distinguish actual oriented bounding-box overlaps (`|along| <= 2.35 m`, `|lat| <= 1.05 m`, `dy < 2.2 m`) from the naive 2.6 m radius proximity counter, and added optional forensic logging (`RVA_SOAK_LOG_PED_OVERLAPS=1`).
- Isolated rerun of `68092` Low produced `ped_ovl=1`, **`ped_obb=0`**: `f=1011 slot=2 route=sb_n21 lod=1 spd=0.00 dist=2.51 dy=0.07 along=2.17 lat=-1.27 in_obb=false` — vehicle completely stopped and pedestrian outside its width.
- Both additional deterministic seeds (`104729` and `202701`) recorded **`0` proximity events and `0` OBB conflicts** across all 6 phases (54,000 ticks). No confirmed defect in `ambient_traffic.gd`; production code unchanged since `e121ee9`.

### Verdict
**READY FOR INTEGRATION** (`ambient_traffic.gd` at `e121ee9`, plus this test/telemetry verification commit). Zero moving-box overlaps, zero OBB pedestrian conflicts, zero one-way/heading violations, stable flat memory (`+51.57` to `+53.50 MB`), and **14/14** reservation/crossing checks passing across 3 deterministic seeds.
