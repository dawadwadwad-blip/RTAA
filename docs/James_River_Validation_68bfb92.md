# James River Validation Report — `68bfb92`

- **Branch:** `validation/james-river-68bfb92` (isolated worktree at `Pilot-River-Validation`, based on `integration/river-playable-checkpoint` at `68bfb92`)
- **Engine & GPU:** Godot Engine v4.7.2.stable (`ed1daf0bf`), `gl_compatibility` (OpenGL 3.3.0 - Build 32.0.101.8626), `Intel(R) Arc(TM) 140V GPU (16GB)`
- **Baseline & isolation:** Read-only against `Pilot-River\godot\station_trial`; `APPDATA` redirected to a disposable temp folder so real user saves (`pilot_saves`), `main`, `Pilot-River`, and shared cooked assets remained untouched. No code/palette/geometry/boundary changes were required.

## 1. Automated Headless Checks

| Check | Script | Result |
|---|---|---|
| `DayNightCycle` water bridge | `tools/test_river_day_night.gd` | **7/7 PASS** (`RIVER_DAY_NIGHT_CHECK PASS`, exit `0`) |
| River access | `tools/verify_river_access.gd` | **PASS** (`RIVER ACCESS PASS`, exit `0`) |
| Belle Isle paddle | `tools/verify_belle_paddle.gd` | **PASS** (`BELLE PADDLE PASS`, exit `0`) |

Verified `DayNightCycle` bridge `light_scale` values:
- No `DayNightCycle` / disabled / afternoon (13.5 h) / `reset_to_baseline`: `1.0`
- Dusk (18.75 h): `0.610`
- Night (22.5 h): `0.220`
- Curve bounds: `light_scale_for_darkness(0.0) = 1.0`, `light_scale_for_darkness(1.0) = 0.22`

## 2. Uncapped Frame Times — Intel Arc 140V (`1280x720`, `vsync=0`)

| Benchmark | Samples | Mean | p50 | p95 | p99 | Max |
|---|---:|---:|---:|---:|---:|---:|
| Cold streaming sweep (`verify_unified_river_deep.gd`) | 120 | 87.73 ms | 8.56 ms | 321.40 ms | 1225.55 ms | 4173.48 ms |
| Close-up rapids run (`capture_belle_rapids.gd`) | — | 14.83 ms | 8.57 ms | 43.64 ms | 60.33 ms | 121.38 ms |
| **Settled steady-state (`bench_river_settled.gd`)** | **300** | **11.50 ms** | **6.60 ms** | **33.85 ms** | **66.74 ms** | **129.18 ms** |

Settled steady-state breakdown (25 settle frames + 60 timed frames per reach):

| Reach | Mean | p50 | p95 | p99 | Max |
|---|---:|---:|---:|---:|---:|
| `belle_rapids` | 8.64 ms | 6.09 ms | 22.35 ms | 39.44 ms | 41.47 ms |
| `belle_lee_bridge` | 11.84 ms | 7.14 ms | 32.92 ms | 36.41 ms | 43.00 ms |
| `manchester_drop` | 16.50 ms | 9.35 ms | 33.52 ms | 66.74 ms | 129.18 ms |
| `mayo_calm_pool` | 16.79 ms | 7.40 ms | 48.19 ms | 93.74 ms | 111.17 ms |
| `rocketts_z990` | 3.74 ms | 2.57 ms | 9.65 ms | 20.44 ms | 29.09 ms |

The large spikes in the cold sweep (`p99 = 1225.55 ms`, `max = 4173.48 ms`) reflect chunk streaming during rapid camera sweeps without settling. After 25 settle frames per reach, steady-state `p50` is `6.60 ms` (~152 FPS) and overall `mean` is `11.50 ms` (~87 FPS).

## 3. Visual & Shader Checks (Quantitative PNG Inspection, lower 60% ROI)

### Rapids Energy vs. Calm Pools

| Shot | Full Lum | ROI Lum | Foam % | Bright Foam % | Cool Water % | Mean RGB |
|---|---:|---:|---:|---:|---:|---|
| `after_rapids_hollywood_drop.png` | 0.687 | 0.746 | 77.52% | 55.72% | 47.25% | (0.709, 0.757, 0.741) |
| `after_rapids_belle_boulders.png` | 0.631 | 0.660 | 55.48% | 32.12% | 56.02% | (0.608, 0.675, 0.656) |
| `after_rapids_manchester_drop.png` | 0.632 | 0.640 | 34.08% | 27.96% | 87.50% | (0.468, 0.684, 0.704) |
| `after_rapids_lee_bridge.png` | 0.528 | 0.516 | 33.25% | 16.65% | 86.67% | (0.440, 0.536, 0.541) |
| `after_rapids_calm_pool.png` | 0.632 | 0.655 | 25.74% | 17.04% | 37.29% | (0.587, 0.683, 0.580) |
| `after_rapids_north_channel.png` | 0.520 | 0.536 | 24.58% | 9.22% | 56.30% | (0.488, 0.552, 0.521) |
| `after_rapids_eddy_closeup.png` | 0.409 | 0.357 | 8.02% | 4.48% | 21.69% | (0.336, 0.369, 0.302) |
| `after_rapids_mayo_calm.png` | 0.457 | 0.391 | 2.47% | 1.22% | 92.81% | (0.191, 0.445, 0.446) |

Fall-line drops show substantially higher whitewater/foam coverage (`77.52%` at Hollywood Drop, `55.48%` at Belle Boulders, `34.08%` at Manchester Drop) than the calm Mayo pool (`2.47%` foam, `92.81%` cool teal/turquoise water).

### Matched Day / Dusk / Night Screenshots

| Shot | Full Lum | ROI Lum | Foam % | Cool Water % |
|---|---:|---:|---:|---:|
| `tod_mayo_day.png` | 0.604 | 0.533 | 8.55% | 95.61% |
| `tod_mayo_dusk.png` | 0.209 | 0.133 | 0.15% | 53.37% |
| `tod_mayo_night.png` | 0.033 | 0.023 | 0.14% | 0.16% |
| `tod_z990_day.png` | 0.778 | 0.826 | 76.82% | 27.18% |
| `tod_z990_dusk.png` | 0.228 | 0.156 | 0.15% | 0.06% |
| `tod_z990_night.png` | 0.026 | 0.009 | 0.14% | 0.08% |

Luminance drops monotonically from day → dusk → night on both Mayo and `z=990` views with cool water preserved in daylight.

### Seam Stability (Flicker / Z-Fighting Check)

- `seam1_quarry_low`: `avg_diff=0.0052`, `changed=0.58%`
- `seam2_z990_low`: `avg_diff=0.0001`, `changed=0.02%` (note: high daylight glare/sky reflection in ROI: `roi_lum=0.949`)
- `seam2_z990_east_bank`: `avg_diff=0.0000`, `changed=0.00%`

## 4. Kayak, Shoreline, Boundary & Bridge Checks

- **Kayak audit:** `obstacles=489`, `docks=2`; `drop_flow=(2.284304, -0.639605)`, `pool_flow=(0.739463, 0.325364)`
- **Playable boundaries:**
  - `x=-2600, z=-140`: `level=9.92m`, `shore_valid=false`, `flow=(0.87, -0.07)`
  - `x=-1600, z=-80`: `level=6.00m`, `shore_valid=false`, `flow=(2.13, 1.13)`
  - `x=-1000, z=15`: `level=0.85m`, `shore_valid=true`, `flow=(0.53, 0.23)`
  - `x=-550, z=420`: `level=0.85m`, `shore_valid=true`, `flow=(0.59, 0.44)`
  - `x=-500, z=470`: `level=0.85m`, `shore_valid=false`, `flow=(0.64, 0.43)`
  - `x=330, z=1000`: `level=0.85m`, `shore_valid=false`, `flow=(0.30, 0.00)`
- **Bridge collision & clearance:**
  - `mayo_north_hit=true`, `y=9.00`
  - `lee_water=9.82m`, `mayo_deck=9.0m`, `mayo_water=0.85m`, `rocketts_deck_low=36.3m`, `rocketts_water=0.64m`

## 5. Generated Media (Local `outputs/river-validation/`, Not Committed)

- **20s close-up rapids MP4 (200 frames @ 10 fps, H.264 `yuv420p`, `16,366,888` bytes):** `outputs/river-validation/rapids/rapids_20s.mp4`
- **30s Belle Isle–Mayo–Rocketts flyover MP4 (360 frames @ 12 fps, H.264 `yuv420p`, `18,011,515` bytes):** `outputs/river-validation/flyover/flyover_belle_mayo_rocketts.mp4`
- **Matched Day/Dusk/Night PNGs:** `outputs/river-validation/flyover/tod_mayo_{day,dusk,night}.png`, `outputs/river-validation/flyover/tod_z990_{day,dusk,night}.png`
- **Seam Close-up PNGs:** `outputs/river-validation/flyover/verify_seam{1_quarry_low,2_z990_low,2_z990_east_bank}.png`
- **Metrics JSONs:** `outputs/river-validation/flyover/after_uncapped_metrics.json`, `outputs/river-validation/flyover/settled_uncapped_metrics.json`, `outputs/river-validation/rapids/after_rapids_metrics.json`

## 6. Defects Found

- **None requiring code/asset fixes.** All headless checks passed, steady-state frame times are well within budget on the Arc 140V, seams are stable, and day/dusk/night plus rapids/pool separation behave as expected.
