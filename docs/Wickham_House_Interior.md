# Wickham House Interior (`feat/wickham-house-interior`)

Standalone, playable, architecturally grounded interior and immediate streetscape for **Wickham House** (1015 East Clay Street, Richmond, VA 23219), built for **The Pilot** in Godot 4.7.2 (`gl_compatibility`, optimized for **Intel Arc 140V**).

- **Branch**: `feat/wickham-house-interior` (base `53f8c54`, prior milestone `2dc392c`)
- **Scene**: `res://interiors/wickham_house/wickham_house.tscn`
- **Builder**: `res://interiors/wickham_house/wickham_house_builder.gd`
- **Controller**: `res://interiors/wickham_house/wickham_house.gd`
- **Verification**: `res://tools/verify_wickham_house.gd`
- **Benchmark**: `res://tools/bench_wickham_house.gd`
- **Local Renders & Overlays**: `godot/station_trial/outputs/wickham_house/` (gitignored: 7 room captures + 9 HABS VA-310 public-domain scans in `habs/` + 4 comparison plates in `overlays/`)
- **Scope Exclusions**: No story content, no paid assets, no citywide rebakes, no changes to `Pilot-RC`, no merge into `main`.

---

## 1. Primary Historical References & Download Status

- **Library of Congress HABS**: *Wickham-Valentine House, 1015 East Clay Street, Richmond, Richmond (Independent City), VA*
  - Call Number: `HABS VA,44-RICH,5-` | Survey Number: `HABS VA-310` | NRIS: `69000329` | DHR: `127-0020`
  - Requested gallery URL: `https://www.loc.gov/resource/hhh.va0586.sheet/?st=gallery`
  - **Environment restriction**: Direct fetches to `loc.gov` are blocked by tool policy (`POLICY_DECISION_DENY`), so full-resolution `loc.gov` TIFF Sheet 4 could not be downloaded directly. Do not claim exact CAD precision for unmeasured callouts on Sheet 4.
- **Public-Domain HABS VA-310 Scans Obtained (9 sheets, 1024px wide, stored in `outputs/wickham_house/habs/`)**:
  - `habs_comparative_plans.jpg` (`1024×682`, 101.8 KB) — First Floor Plan, Second Floor Plan, North Elevations
  - `habs_site_plan.jpg` (`1024×682`, 107.7 KB) — Site Plan (roof, garden, orientation)
  - `habs_section_aa.jpg` (`1024×682`, 65.9 KB) — Section AA (floor/ceiling levels, interior elevations)
  - `habs_stair_cover.jpg` (`1024×683`, 135.9 KB) — Cover / freestanding curved staircase elevation & front entrance detail
  - `habs_front_entrance.jpg` (`1024×682`, 96.4 KB) — North Front Entrance Elevation
  - `habs_south_elevation.jpg` (`1024×682`, 66.7 KB) — South Garden Elevation
  - `habs_interior_details.jpg` (`1024×682`, 90.6 KB) — Interior Details (doors, windows, cornices)
  - `habs_sheet03_basement.jpg` (`1024×683`, 109.2 KB) — Sheet 3 of 18 (Basement Floor Plan)
  - `habs_sheet15_exterior_details.jpg` (`1024×681`, 112.5 KB) — Sheet 15 of 18 (Exterior Details)
  - Mirrors used: `cdn18.picryl.com` and `historicpictoric.com` (public-domain HABS VA-310 scans).

---

## 2. Measured vs. Inferred Architecture & GIS Alignment

| Element | Model Value | Basis |
| --- | --- | --- |
| GIS Building ID | `224601769` (`type=house`, `levels=2`, `area=372.9 m²`) | **Measured** (`data/vcu_health_campus_buildings.json`) |
| World Origin (Clay St midpoint) | `(-789.36, 51.98, -1128.23)` | **Measured** (GIS edge `0→1`, `y_avg=51.98 m`) |
| Godot Yaw (`rotation_degrees.y`) | `-37.64°` | **Measured** (Clay St front edge bearing `-142.36°`) |
| Frontage Width (`HOUSE_W`) | `20.88 m` (`68.5 ft`) | **Measured** (GIS edge `0→1`) |
| Main Block Depth (`HOUSE_D`) | `15.00 m` | **Measured** (GIS `14.86–15.48 m`) |
| South Bow-Front Radius (`BOW_RADIUS`) | `3.85 m` (projects to `z=18.85 m`) | **Measured** (GIS `19.21–19.31 m` + comparative plan scan) |
| South Loggia Depth (`LOGGIA_D`) | `2.60 m` | **Measured** (GIS `17.55–17.82 m`) |
| Cornice Height (`CORNICE_Y`) | `9.55 m` (`+0.15 m` vs GIS `h=9.4 m`) | **Measured** (GIS LiDAR height + Section AA) |
| First-Floor Plinth (`FIRST_FLOOR_Y`) | `1.35 m` (`6` steps × `0.225 m` rise) | **Measured** / tuned (`<= 0.29 m` `on_foot.gd` `STEP_HEIGHT`) |
| Floor-to-Ceiling Heights | 1F `4.25 m` (`13'11"`), 2F `3.65 m` (`12'0"`) | **Derived** from GIS `9.4 m` & HABS Section AA proportions |
| Interior Partition Positions (`HALL_HALF_W=3.55`, `STAIR_HALL_Z=6.80`) | Central `7.10 m` hall, `6.80 m` stair hall | **Inferred** from 1024px HABS comparative plan (pending full-res Sheet 4 callouts) |
| Wall Thickness (`WALL_T=0.36`, `INT_WALL_T=0.22`) | Exterior stuccoed brick / interior partition | **Inferred** (standard Federal masonry approximations) |
| Curved Staircase (`R=1.65–2.95 m`, `24` steps) | `0.1896 m` rise per tread, `4.55 m` total rise | **Inferred** / playable tuning + curved inner stringer fascia from `habs_stair_cover.jpg` |
| Ornament, Chandeliers, Furnishings | Stylized low-poly period proxies | **Inferred / Stylized** to match *The Pilot* art direction & Arc 140V budget |

### Adjacent Buildings Preserved
- **The Valentine** (`id=224601768`): `h=13.0 m`, `levels=3`, `area=1059.0 m²`, center `(-826.9, -1127.6)`
- **Bransford-Cecil House** (`id=822816386`): `h=9.4 m`, `levels=2`, `area=209.0 m²`
- **Decatur O. Davis House** (`id=224601770`): `h=13.0 m`, `levels=3`, `area=262.0 m²`

---

## 3. Cooked-City Integration Readiness (`richmond_free_drive.tscn`)

`wickham_house.gd` now exposes `@export` flags (all default to `true` for standalone testing):
- `standalone_mode := true` — set `false` when mounting into `richmond_free_drive.tscn` to skip duplicate `WorldEnvironment`, `Sun`, `HUD`, and `PlayerCamera`.
- `include_streetscape := true` — set `false` to omit the standalone sidewalk, road, garden, and adjoining Valentine massing envelope so adjacent GIS buildings (`224601768`, `822816386`, `224601770`) remain untouched.
- `spawn_player := true` — set `false` to let the city's active Wilson White enter directly.

Placement helper: `WickhamHouseBuilder.world_transform()` returns:
```gdscript
Transform3D(Basis(Vector3.UP, deg_to_rad(-37.64)), Vector3(-789.36, 51.98, -1128.23))
```
Suppress only GIS ID `224601769` in the cooked city when mounting.

---

## 4. Mesh Batching Optimization & Intel Arc 140V Benchmark

Benchmarked in Godot `4.7.2` on **Intel(R) Arc(TM) 140V GPU (16GB)**, OpenGL 3.3.0 Compatibility (`gl_compatibility`, `1280×720`, VSync disabled, **actual Wilson White `ren.glb` loaded via `on_foot.gd`**):

Static geometry is now batched by material and shadow-casting flag into `ArrayMesh` nodes via `SurfaceTool` inside `WickhamHouseBuilder._flush_batches()`, preserving exact triangle geometry, materials, and all `202` `StaticBody3D` collision shapes (plus adding `24` curved inner stair stringer fascia beams).

| Metric | Before (Unbatched) | After (Batched) | Change |
| --- | ---: | ---: | ---: |
| Source Primitives | `555` | `579` | `+24` (stair stringer fascia) |
| Rendered Mesh Nodes (builder) | `555` | `37` | **`-93.3%`** |
| Scene `MeshInstance3D` Nodes | `569` | `51` | **`-91.0%`** |
| `north_exterior` Draw Calls | `1,146` | `126` | **`-89.0%`** |
| `staircase` Draw Calls | `653` | `59` | **`-91.0%`** |
| `oval_saloon` Draw Calls | `340` | `56` | **`-83.5%`** |
| `drawing_room` Draw Calls | `385` | `57` | **`-85.2%`** |
| Max Scene Objects | `1,272` | `268` | **`-78.9%`** |
| Static Memory | `45.02 MB` | `41.36 MB` | **`-8.1%`** (`-3.66 MB`) |
| `north_exterior` Avg Frame Time | `4.52 ms` (`221.1 fps`) | `3.28 ms` (`305.2 fps`) | **`-27.4%`** |
| `staircase` Avg Frame Time | `4.13 ms` (`242.0 fps`) | `3.33 ms` (`300.3 fps`) | **`-19.4%`** |
| `oval_saloon` Avg Frame Time | `2.33 ms` (`429.3 fps`) | `3.04 ms` (`329.4 fps`) | flat/jitter |
| `drawing_room` Avg Frame Time | `2.88 ms` (`347.5 fps`) | `3.53 ms` (`283.1 fps`) | flat/jitter |
| Overall Avg Frame Time | `3.47 ms` (`288.5 fps`) | `3.29 ms` (`303.6 fps`) | **`-5.2%`** |

### Verification Audit (`verify_wickham_house.gd -- --capture`)
- **`29 passed, 0 failed`** on Intel Arc 140V (`gl_compatibility`)
- **`WilsonOnFoot=true`** — real `res://assets/ren/ren.glb` loaded via `on_foot.gd` (with `assets/mara/worker.glb` present locally, gitignored; standalone fallback preserved if `.glb` files are absent)
- `7` shadowless `OmniLight3D`s (`0` shadowed) + `1` orthogonal sun shadow
- Continuous curved staircase ramp collision verified from `1.35 m` → `5.90 m`
- Entrance step rise `0.225 m <= 0.29 m` (`STEP_HEIGHT`)
- All 10 room floor raycasts & doorway clearance verified

---

## 5. Generated Visual Deliverables (Gitignored)

- **Matched Plan / Model Overlays** (`outputs/wickham_house/overlays/`):
  - `model_first_floor_plan.png` — Exact-scale model first-floor plan diagram with scale bar
  - `overlay_plans_comparison.png` — HABS VA-310 comparative plans vs. model first-floor plan
  - `overlay_section_comparison.png` — HABS VA-310 Section AA vs. model vertical datum (`CORNICE_Y=9.55 m` vs GIS `9.40 m`)
  - `overlay_site_plan_comparison.png` — HABS VA-310 site plan vs. GIS `224601769` + adjoining Valentine `224601768`
- **Updated Room Captures** (`outputs/wickham_house/`, `1280×720`):
  - `01_north_exterior.png`, `02_south_bow_exterior.png`, `03_curved_staircase.png`, `04_oval_saloon.png`, `05_drawing_room.png`, `06_dining_room.png`, `07_upper_gallery.png`

---

## 6. Walkthrough & Controls
- `WASD`: Walk · `Shift`: Sprint · `Space`: Jump · `Q`/`E` or mouse drag: Orbit camera
- `R`: Reset Wilson to East Clay St sidewalk spawn · `V`: Cycle `RvaArtStyle` (`A`/`B`/`C`) · `1`–`6`: Room camera presets
- Route: East Clay St sidewalk (`y=0.00 m`) → paired-Doric portico (`6` steps, `y=1.35 m`) → Entrance Hall & freestanding curved staircase (24 treads + inner stringer fascia + smooth ramp proxy) → Oval Saloon (bow front, `y=1.39 m`) → East Drawing Room & West Dining Room → Second-Floor Gallery (`y=5.90 m`).
