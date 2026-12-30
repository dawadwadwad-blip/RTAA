# Church Hill Modular Facade Pilot — Phase 2 Handoff

**Branch:** `facade-kit/church-hill-pilot-20261219` (all pre-existing local edits preserved; Phase 1 pilot files kept intact for before/after comparison)
**Isolation:** Main cooked map (`richmond_free_drive.tscn`), terrain, road network, and gameplay systems were **not** modified.
**Status:** Paused for human visual approval before map integration or Richmond-wide scaling.

## 1. Street-Aware Frontage & Party-Wall Detection

Implemented in `godot/station_trial/tools/analyze_church_hill_frontage.gd` across **975** real Church Hill buildings and **1,479** road segments (`2,476 ms` runtime).

**Scoring & classification factors per footprint edge:**
- **Distance to adjacent roads** (`<= 42 m`, normalized distance weight `0.85`).
- **Road classification:** `primary_street` (`+1.25`), `secondary_street` (`+1.15`), `residential_street` (`+1.05`), `service` (`+0.20`), `alley` (`-0.35`).
- **Alignment & outward normal:** edge tangent alignment with road (`0.45`) and outward-facing normal toward road (`0.35`, edges with dot `< 0.25` ignored).
- **Address matching bonus:** `+0.65` when OSM `addr:street` matches road `name`.
- **Party-wall detection:** parallel opposite-facing neighbor edges (`dot <= -0.88`, gap `<= 1.35 m`) are tagged `party_wall` and penalized (`-1.80`).
- **Corner & secondary frontages:** distinct adjacent street-facing edges (`<= 22 m`, `len >= 3.5 m`, `align >= 0.65`) are tagged `front_secondary` (166 corner candidates identified).
- **Manual override hook:** `MANUAL_FRONT_OVERRIDES` dictionary (`"751156572": 2` verified against `data/facade_specs/examples/2702-east-franklin.json`, `6.405 m` East Franklin Street frontage).

**Key outputs:**
- `data/church_hill_pilot_v2.json` — original 10 buildings + 3 targeted showcases (`CORNER-01`, `ROW-01`, `ALLEY-01`).
- `data/church_hill_bench_500.json` — 500 deterministic real Church Hill buildings anchored around St. John's Church Historic District.

## 2. Building Heights & LiDAR Verification

- **Verified online — 2025 City of Richmond Lidar** (`NOAA InPort 80312` point cloud, `80311` 1 ft hydro-flattened DEM):
  - **Acquisition dates:** February 14, February 17, and March 1, 2025 (snow-free, leaf-off; Riegl VQ-1560 II sensor).
  - **Publication date:** 2026 (NOAA OCM records updated August 21 / December 16, 2026).
  - **Coverage:** `-77.623176° W` to `-77.362033° E`, `37.431096° S` to `37.622098° N` (2,083 tiles of `1250 ft × 1250 ft`).
  - **Resolution / density:** `15.5 pls/m²` aggregate nominal pulse density, `0.25 m` pulse spacing, `1 ft` DEM cell size.
  - **Accuracy & datums:** ASPRS 2014 `10 cm RMSEz`; DEM in VA State Plane South NAD83 (HARN) US ft / NAVD88 (GEOID18) US ft; bulk LAZ in NAD83(2011) UTM Zone 18N / NAVD88 (GEOID18) meters.
- **Locally available on workstation:** Only **USGS 3DEP bare-earth DEM** (`outputs/rva_gis_metro_expansion/rva_heightmap.r16`, `~4.0 m/px`, `1926×1736 px`, meters, no vertical datum shift). No 2025 LAZ/DSM tiles are cached locally; city terrain was not rebaked.
- **Measured gap in OSM heights:** 0 of the 13 pilot/showcase buildings carried OSM `height` or `building:levels` tags. Each record therefore stores exact USGS 3DEP `ground_y` / `ground_y_min` / `ground_y_max` alongside clearly labeled fallbacks (`fallback_church_hill_rowhouse`, `fallback_civic_2_5_story`).

## 3. Side/Rear Dressing & Visual Fidelity Upgrades

Implemented in `godot/station_trial/tools/church_hill_component_kit_v2.gd` and `godot/station_trial/tools/church_hill_building_generator_v2.gd` (keeping the **same 8 shared materials** and **12.00 MB** CC0 texture budget):

- **Edge-role dressing:** `front_primary` (full porch/stoop/door/transom/windows/cornice/canted bay), `front_secondary` (corner cornice + street-facing windows), `exposed_side` (restrained side windows, no porches), `party_wall` (completely blank wall), `rear` (simpler windows + rear service door).
- **Street-level visual upgrades:** recessed window/door dark reveal shadow pockets, brick UV scale adjusted from `0.45` to `0.65`, deeper multi-step cornice silhouettes with frieze band, deeper covered porches (`2.35 m`) with post plinths and stoop cheek walls, sloped masonry foundation skirt anchored to `ground_y_min - 0.70 m`, and varied roof shapes (`parapet`, `shed`, `gabled`, `hipped`).
- **Determinism:** `CH-01` v2 regenerated twice with seed `4100` matched identically (`determinism_pass: true`).

## 4. Uncapped Performance Benchmarks (`gl_compatibility`, VSync OFF)

Measured via `godot/station_trial/tools/validate_church_hill_phase2.gd` (`vsync_mode=0`, `Engine.max_fps=0`, `1280×720`, `Intel(R) Arc(TM) 140V GPU (16GB)`, OpenGL 3.3). **Note:** Benchmarks use a synthetic grid layout with realistic mixed LOD (`20% LOD0 / 35% LOD1 / 45% LOD2` for `n >= 50`) in an isolated scene without terrain, roads, vehicles, or NPCs; real full-neighborhood frame times will include those systems.

| Buildings | Mode | Gen Time (ms) | Draw Calls | Primitives | p50 (ms) | p95 (ms) | p99 (ms) | Static Mem (MB) | VRAM (MB) |
|---:|---|---:|---:|---:|---:|---:|---:|---:|---:|
| 10 | Individual nodes | 47.4 | 118 | 45,277 | 1.36 | 6.61 | 6.88 | 95.3 | 20.7 |
| 10 | Consolidated batch | 99.1 | 16 | 27,692 | 0.89 | 2.94 | 3.31 | 94.9 | 20.7 |
| 50 | Individual nodes | 86.2 | 290 | 45,090 | 1.13 | 4.01 | 4.26 | 96.8 | 22.5 |
| 50 | Consolidated batch | 201.2 | 16 | 48,608 | 0.96 | 4.44 | 4.54 | 95.1 | 22.5 |
| 200 | Individual nodes | 342.7 | 1,148 | 169,756 | 2.66 | 5.53 | 5.64 | 103.7 | 33.9 |
| 200 | Consolidated batch | 721.5 | 11 | 170,020 | 1.49 | 5.04 | 5.90 | 96.4 | 33.9 |
| 500 | Individual nodes | 888.0 | 2,834 | 414,944 | 9.36 | 15.98 | 17.35 | 116.7 | 56.5 |
| 500 | Consolidated batch | 1,841.7 | 9 | 416,324 | 3.03 | 12.34 | 12.47 | 98.4 | 56.5 |

At **500 buildings**, `consolidate_batch()` cuts draw calls by **99.7%** (`2,834 → 9`), lowers median frame time **3.1×** (`9.36 ms → 3.03 ms`), and saves **18.3 MB** static memory (`116.7 → 98.4 MB`). Recommended production strategy: pre-bake consolidated batches per city-block chunk.

## 5. Visual Review Materials (`outputs/church_hill_pilot_v2/renders/`)

- `frontage_orientation_map.png` — top-down diagnostic map (primary fronts green, secondary corner fronts cyan, blank party walls red, rear walls amber, confidence-colored centroids).
- `before_after_pilot_10.png` — matched 2560×720 side-by-side comparison (left: Phase 1, right: Phase 2).
- `v2_street_overview.png` — Phase 2 pilot 10 row overview.
- `v2_corner_property.png` — `CORNER-01` (`osm=266955721`) showing both street-facing facades dressed.
- `v2_narrow_rowhouse.png` — `ROW-01` (`osm=266955724`) showing narrow front dressed and party walls blank.
- `v2_rear_alley.png` — `ALLEY-01` (`osm=266955732`) showing simpler rear service door and windows.
- `v2_walkthrough_strip.png` & `walkthrough_01.png`–`walkthrough_04.png` — 4-frame street-level walkthrough sequence.
- Full metrics JSON: `outputs/church_hill_pilot_v2/validation_report_v2.json`.

## 6. Unresolved Issues to Review Before Scaling

1. **`CH-04` (`2716 E Grace St`, `osm=751156528`) narrow notch edge:** edge `5` (`2.95 m`) won over the adjacent main front segment; candidate for either a stronger minimum-width penalty or a `MANUAL_FRONT_OVERRIDES` entry after visual inspection.
2. **True DSM roof heights:** integrating a small Church Hill clip of the 2025 City of Richmond LiDAR (`inport/item/80312` minus `80311`) will replace fallback eave/ridge heights with measured values.
3. **Rear extensions / ells & gable end-wall triangles:** `gabled` currently uses a hip-style apex approximation; true ridge-line gabled roofs with brick end-wall triangles are a clean Phase 3 upgrade if approved.
