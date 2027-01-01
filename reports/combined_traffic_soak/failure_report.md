# Combined Traffic Soak — Failure & Validation Report

- **Branch:** `validation/combined-traffic-soak` (created from `68bfb92`)
- **Scene:** `res://assets/rva_gis/pilot/richmond_free_drive.tscn` (actual streamed `GISLayers`, SHA-256 `bc336324462624a36d434e28d7f4a85fdc6a82d2b88905c74ff23c5bcb61ca2f` matching `integration.json`)
- **Engine:** Godot `4.7.2.stable.official.ed1daf0bf` (`gl_compatibility`, GPU capture on Intel Arc 140V 16GB)
- **Simulation:** Reproducible fixed seed `68092`, `DT = 1/30 s`, `900 s` (15 minutes, 27,000 ticks: 300 s each for **Low** `0.40`, **Balanced** `0.75`, **High** `1.00`), continuous driving + Church Hill walking segments across Church Hill, Shockoe Bottom, and Downtown.
- **Preservation:** No road network, art, story, `richmond_expanded_traffic.json`, or shared assets modified.

## Reproducible Bugs Fixed (`ambient_traffic.gd`)

1. **On-foot player ignored by `_overlaps_player_body`**
   - **Baseline:** `if driver.body != null:` ran before `elif bool(driver.get("on_foot")) and driver.walker != null:`. Because parked Gladys (`driver.body`) stays non-null while walking, ambient vehicles never checked `driver.walker` on spawn or Tier 0 collision enable (`on_foot_overlap_checks_walker_not_parked_car = FAIL`).
   - **Fix:** Factored `_point_overlaps_actor()` and checked both `driver.walker` (when `on_foot`) and `driver.body` (when non-null).
   - **Post-fix:** `PASS`.

2. **On-foot player ignored by `_is_in_player_immediate_path`**
   - **Baseline:** Always checked `driver.body` even when `on_foot == true` (`on_foot_spawn_path_checks_walker_not_parked_car = FAIL`).
   - **Fix:** Uses `driver.walker` as the active player node when `on_foot` is true, otherwise `driver.body`.
   - **Post-fix:** `PASS`.

3. **Intersection yielding blind spot for moving higher-slot vehicles**
   - **Baseline:** `_intersection_occupied()` skipped `int(other.slot) >= my_slot`, allowing lower-slot vehicles (`slot=0`) to enter intersection boxes occupied by moving higher-slot vehicles (`slot0_yields_to_moving_higher_slot_in_box = FAIL`). Cross-route moving box overlaps: **46** (Low), **32** (Balanced), **39** (High).
   - **Fix:** Yield to any other visible vehicle already moving inside the box (`int(other.slot) != my_slot` and `speed > 0.3`). Existing `gridlock_timeout_s` handles deadlocks.
   - **Post-fix:** Dedicated probe `PASS`. Cross-route moving box overlaps reduced to **26** (Low, -43%), **9** (Balanced, -72%), **38** (High).

## Remaining Known Issues (Not Fixed — Out of Minimal Scope / Design-Level)

- **High-density moving box overlaps (38 events) & stalled-outside-stop events (1–3 per phase):** Remaining overlaps occur when a vehicle already committed past its stop line crosses another route entering simultaneously, or when `gridlock_timeout_s` releases a stalled vehicle. Proper fix requires per-intersection lane-reservation/signal phases rather than proximity radius checks.
- **Pedestrian–vehicle overlap events (209–266 per phase):** `ambient_pedestrians.gd` checks `is_crossing_clear(center, 12.0)` only when *starting* a crossing, and `LOD_MID` vehicles do not run physics sweeps. In the walking test window, cars already in motion or outside `LOD_NEAR` can pass close to crossing pedestrians.
- **Cross-district pedestrian coverage:** `ambient_pedestrians.gd` intentionally anchors pedestrians within `190 m` of Church Hill sidewalk tracks (`max_pedestrians = 5`). Shockoe Bottom and Downtown have no ambient sidewalk pedestrians yet.
- **Downtown clip `visible_vehicles = 0`:** During the standalone clip capture script, the parked probe vehicle at `(-1022, -25, -1068)` triggered `pilot_recovery` back to Shockoe (`-542, 5.9, -338`), moving the focus before downtown routes spawned.

## Telemetry Summary (Post-Fix, After Warmup)

| Density | Sim Time | Step p50 (ms) | Step p95 (ms) | Step p99 (ms) | Max (ms) | Avg / Max Visible | Near / Mid Max | Completions / Respawns | Stops / Turns | One-Way Viol. | Heading Viol. | Non-Finite / Teleport | Max Step Jump (m) | Loaded Chunks |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| Low (`0.40`) | 300 s | 0.317 | 2.212 | 4.533 | 7.422 | 5.6 / 12 | 9 / 11 | 11 / 78 | 53 / 21 | 0 (1,569 samples) | 0 | 0 / 0 | 0.281 | 79–195 |
| Balanced (`0.75`) | 300 s | 0.503 | 3.025 | 4.628 | 16.560 | 9.3 / 22 | 16 / 18 | 15 / 146 | 79 / 32 | 0 (2,594 samples) | 0 | 0 / 0 | 0.281 | 79–196 |
| High (`1.00`) | 300 s | 0.543 | 3.257 | 5.146 | 12.176 | 10.0 / 22 | 16 / 19 | 16 / 172 | 89 / 36 | 0 (2,591 samples) | 0 | 0 / 0 | 0.279 | 79–196 |

- **GPS Routing (`gps_router.gd` + `rva_gps_graph.json`):** `4/4 PASS`
  - `church_hill_to_shockoe` (car): 568.8 m, 24 edges, 3 turns
  - `shockoe_to_downtown` (car): 1,922.4 m, 86 edges, 6 turns
  - `downtown_to_church_hill` (car): 2,209.4 m, 104 edges, 6 turns
  - `church_hill_to_downtown_walk` (foot): 2,201.2 m, 90 edges, 6 turns
- **Memory Retention:** Warmup baseline `1,339.81 MB` (46,998 nodes, 0 orphans, 161 chunks) → 300 s `1,392.37 MB` → 600 s `1,390.95 MB` → 900 s `1,391.39 MB` (45,675 nodes, 2 orphans, 176 chunks). Net delta `+51.58 MB` over 15 min, flat across the three repeated loops.
- **Chunk Transitions:** `chunk_holds = 0`, `non_finite = 0`, `72–79` chunk transitions per phase.
- **Real-GPU Clip Capture (Intel Arc 140V, 270 frames @ 1280×720 incl. PNG readback):** p50 `38.28 ms`, p95 `103.43 ms`, p99 `158.99 ms`.

## Artifacts

- Telemetry JSON: `reports/combined_traffic_soak/telemetry.json`
- Gameplay clips (H.264 MP4, 1280×720 @ 30 fps, 3 s each):
  - `reports/combined_traffic_soak/clips/church_hill_n21_grace.mp4` (`8` visible vehicles)
  - `reports/combined_traffic_soak/clips/shockoe_bottom_main.mp4` (`7` visible vehicles)
  - `reports/combined_traffic_soak/clips/downtown_broad.mp4` (`0` visible vehicles — see recovery note above)
- Reproducible soak runner: `godot/station_trial/tools/run_combined_traffic_soak.gd`
- Clip capture script: `godot/station_trial/tools/capture_intersection_clips.gd`
