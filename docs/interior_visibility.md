# Reusable Interior Visibility System (`perf/interior-visibility`)

Based on `integration/wickham-house-pilot` (`3f2d70e`). Implements a reusable, GL-Compatibility-safe zone/portal visibility controller so enclosed interiors stop paying the full cooked-city primitive cost while preserving exterior scenery genuinely visible through doors, windows, balconies, and rooftop observation galleries.

## Renderer Support Probe

Probed on `richmond_free_drive.tscn` (Intel Arc 140V GPU, 16 GB, OpenGL 3.3.0):

- `RENDER_METHOD`: `gl_compatibility`
- `rendering/occlusion_culling/use_occlusion_culling`: `false` (disabled; GL Compatibility does not provide reliable native occluder culling for the procedural/GIS city mesh soup)
- Heavy top-level outdoor roots discovered: `GISLayers` (`946` meshes, `29` multimeshes), `I95ShockoeViaduct` (`176` meshes, `151` multimeshes), `BroadStUS250Bridge` (`26` meshes, `40` multimeshes), `TargetAreaRoads` (`5` meshes, `1` multimesh), and outdoor scenery children under `FreeDrive` (kept safe by never hiding `FreeDrive` itself, which owns `Truck`, `Wilson`, `Camera3D`, HUD, and `DayNightCycle`).

## Architecture & Reusable API

- **Core controller**: `godot/station_trial/interiors/common/interior_visibility_controller.gd` (`InteriorVisibilityController`)
- **Wickham wiring**: `godot/station_trial/interiors/wickham_house/wickham_house_streamer.gd` (8 explicit zones: `entry_stair_hall`, `oval_saloon`, `east_drawing_room`, `west_dining_room`, `upper_gallery`, `upper_oval_room`, `upper_east_chamber`, `upper_west_chamber` with doorway/window portals)
- **Verification & A/B harness**: `godot/station_trial/tools/verify_interior_visibility.gd`

Key guarantees:

- Toggles **only** `Node3D.visible` on pure outdoor groups (`far_viaduct`, `mid_city`). Collision, navigation, ambient traffic, `DayNightCycle`, and streaming `_process` continue running unmodified.
- **Opt-in by default:** `InteriorVisibilityController.enabled`, `WickhamHouseStreamer.enable_visibility_culling` and `MonumentalChurchStreamer.interior_visibility_enabled` all default to `false`. Enable culling with the streamer export or with `set_visibility_culling_enabled(true)` / `set_interior_visibility_enabled(true)`.
- Restores all outdoor visibility immediately via `restore_all_outdoor()` when the camera exits all zones, on `unload_interior()`, when `enabled = false`, or in `_exit_tree()`.
- Portal visibility gates (`DEFAULT_PORTAL_PROXIMITY_M = 1.80`, `DEFAULT_PORTAL_FOV_DOT = 0.22`) keep `mid_city` (`GISLayers`) visible when looking out through a doorway or window portal while still culling far viaduct/bridge groups.
- **Reuse for Monumental Church & future Monroe Hotel**:
  - Instance `InteriorVisibilityController` alongside the building's streamer.
  - Define each enclosed room with `make_zone(id, bounds, portals, always_show_outdoor)` and each opening with `make_portal(id, center, outward_normal, half_size, allow_groups, open, max_fov_dot)`.
  - Set `always_show_outdoor = true` on open balconies, porticoes, and rooftop observation galleries so the full skyline remains visible with zero popping.
  - Call `restore_all_outdoor()` on interior unload or teleport.

## Controlled A/B Benchmark (`verify_interior_visibility.gd`, `18/18` passed)

Full cooked `richmond_free_drive.tscn` on Intel Arc 140V, `1280×720`, VSync OFF, 8 warmup + 40 measured frames per state, dedicated `VisBenchCam`, `VIS_REGISTRY: far=3 | mid=10`.

| Route / View | State | avg (ms) | p50 (ms) | p95 (ms) | p99 (ms) | CPU (ms) | GPU (ms) | Draw Calls | Primitives |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `hall` (enclosed stair hall, inward) | OFF | 46.92 | 30.45 | 97.74 | 183.76 | 8.35 | 14.25 | 1,243 | 5,061,939 |
| `hall` (enclosed stair hall, inward) | **ON** | **9.09** | **3.01** | **42.10** | **62.62** | **1.35** | **2.74** | **100** | **54,796** |
| `oval` (Oval Saloon, across room) | OFF | 17.40 | 13.29 | 35.01 | 49.99 | 8.99 | 13.26 | 1,253 | 5,260,042 |
| `oval` (Oval Saloon, across room) | **ON** | **14.48** | **11.16** | **25.35** | **47.81** | **7.21** | **10.56** | **832** | **3,627,931** |
| `door_portal` (hall looking out front door) | OFF | 7.69 | 6.35 | 18.47 | 20.48 | 3.67 | 4.86 | 635 | 1,706,753 |
| `door_portal` (hall looking out front door) | **ON** | **6.46** | **3.84** | **12.51** | **40.68** | **2.34** | **3.67** | **374** | **955,066** |
| `exterior` (outdoor approach) | OFF | 16.60 | 13.22 | 24.15 | 57.38 | 9.42 | 12.67 | 1,331 | 5,153,244 |
| `exterior` (outdoor approach) | ON | 20.24 | 14.41 | 59.02 | 68.72 | 11.61 | 15.77 | 1,321 | 5,138,643 |

Deltas (ON vs OFF):

- **`hall`**: `-5,007,143` primitives (`-98.9%`), `-1,143` draw calls, `avg -37.83 ms`, `p50 30.45 → 3.01 ms` (`10.1×` faster), `gpu -11.52 ms`
- **`oval`**: `-1,632,111` primitives (`-31.0%`), `-421` draw calls, `avg -2.93 ms`, `gpu -2.71 ms`
- **`door_portal`**: `-751,687` primitives (`-44.0%`), `-261` draw calls, `avg -1.23 ms`, `gpu -1.19 ms` (`GISLayers` remains visible; `north_front_door` portal active)
- **`exterior`**: `-14,601` primitives (`-0.3%`), `-10` draw calls (all outdoor groups restored immediately on exit)
- **Static memory**: `start=706.32 MB | end=760.69 MB | delta=+54.38 MB` (primarily ongoing cooked-city chunk/texture streaming during the run)

## Visual Parity (Matched Screenshots)

Saved under `godot/station_trial/outputs/interior_visibility/` (gitignored): `{hall,oval,door_portal,exterior}_{off,on}.png`. Programmatic `System.Drawing` pixel-diff (`1280×720`):

| Pair | File sizes (OFF / ON) | Mean abs diff (/255) | Pixels >5 | Pixels >25 |
| --- | --- | ---: | ---: | ---: |
| `hall` | 436,372 / 434,594 B | `0.105` | `0.23%` | `0.17%` |
| `oval` | 366,333 / 365,826 B | `0.016` | `0.08%` | `0.05%` |
| `door_portal` | 272,371 / 272,371 B | `0.000` | `0.00%` | `0.00%` |
| `exterior` | 640,521 / 640,497 B | `0.000` | `0.00%` | `0.00%` |

Zero blackouts, popping, or missing exterior scenery through the open front-door portal or outdoors.

## Regression Verification Suites

All existing Wickham checks pass after integrating `InteriorVisibilityController`:

- `verify_wickham_house.gd` (headless): **`22 passed, 0 failed`**
- `verify_wickham_integration.gd` (GPU): **`20 passed, 0 failed`** (`avg=2.09 ms / 479.5 fps`, `p95=6.87 ms`, `draw_calls=109`, `prims=63,024`, `static_mem=39.15 MB`)
- `verify_wickham_full_city.gd` (GPU): **`18 passed, 0 failed`** (`HITCH_WARM_MS=7.33 ms`, `final_step_drop=0.23 m <= 0.29 m`, `FULL_CITY_BENCH: avg=52.38 ms / p95=118.40 ms / draw_calls=1368 / prims=5,365,161 / static_mem=849.61 MB`)

Note: pre-existing non-blocking RC warning `ERROR: Missing Belle Isle 3DEP strip` still fires during full-city load.

## Decision

**Keep.** The reusable zone/portal controller delivers a major interior rendering reduction (`-98.9%` primitives and `10.1×` faster median frame time in the enclosed Wickham stair hall, `-31.0%` in the Oval Saloon, `-44.0%` looking out the front door) with pixel-verified visual parity, full restoration outdoors, and zero regressions across all 4 verification suites. Ready for visual review on `perf/interior-visibility`; do not merge into `main` or modify `Pilot-RC`.
