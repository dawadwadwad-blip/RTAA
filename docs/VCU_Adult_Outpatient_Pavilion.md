# VCU Health Adult Outpatient Pavilion — Exterior Reconstruction

- **Branch**: `art/vcu-adult-outpatient-pavilion` (branched from `68bfb92`)
- **Address**: 1001 E Leigh St (N 10th St & E Leigh St), Richmond, VA
- **GIS Target**: `survey_id = 783435525` (`data/vcu_health_campus_buildings.json`)
- **Scope**: Publicly visible exterior only. Adjacent buildings, terrain, road geometry, and road/terrain collision preserved untouched. No invented interior layouts.

## Grounding & Data Sources

| Attribute | Value / Finding | Source |
|---|---|---|
| GIS Footprint | `74.59 m × 92.37 m` (`6,888.9 m²`), 4-corner center `(-729.81, 47.60, -1240.86)`, ~`37.6°` CW from true north | `data/vcu_health_campus_buildings.json` (`id: 783435525`) |
| Live Raycasted Grade | E Leigh/10th `46.84 m`, E Leigh center `45.72 m`, E Leigh/11th `44.92 m`, E 11th mid `46.20 m`, E Clay center `48.83 m`, N 10th mid `48.36 m` | Live Godot raycast (`collision_layer = 17`) |
| Building Height | **`278 ft (85.0 m)`** above average grade (`47.60 m` -> `132.60 m` world Y rooftop penthouse top). Replaces stale OSM proxy height `43.2 m` (`levels: 10`). | Wikipedia *List of tallest buildings in Richmond* |
| Story Count Note | Discrepancy across public sources: **17 stories** (VCU Health News, Hourigan, Richmond BizSense, QPH Photo, Wikipedia) vs. **19 stories** (ONE VCU Master Plan). Exterior massing anchored to the `278 ft / 85 m` total height. | Public project sources |
| Curtain Wall | Ventana clear glass curtain wall (`148,000 SF`, `5/16"` outboard lites) | Ventana project sheet |
| Parking Garage Screen | Cascade Architectural Fabricoil coiled wire mesh (`3/8"` weave, `14-ga.` stainless steel, **Satin Gold** powder coat) | Cascade Architectural gallery |

## Visible vs. Inferred Exterior Details

- **Visible / Verified from photos & GIS**:
  - Orientation along E Leigh St (`-Z_local` main front), N 10th St (`-X_local`), N 11th St (`+X_local`), and E Clay St (`+Z_local`).
  - East/11th St parking garage podium bay clad in satin-gold coiled wire mesh over ventilated dark backing with horizontal aluminum deck bands.
  - Cantilevered E Leigh St main entry canopy with glass vestibule, `1001 E. Leigh St.` fascia signage, dark pier with `VCU Health` emblem, and monument sign.
  - West/10th St multi-story glazed corner lobby topped by a dark charcoal/slate mechanical band carrying the gold `VCU` emblem.
  - Stepped two-wing upper glass tower with horizontal silver slab/sunshade bands, `VCU Health` parapet signage on the taller west wing, lower recessed east wing, and dark louvered rooftop penthouse with red FAA obstruction beacons.
- **Inferred / Simplified**:
  - Secondary E Clay St (`+Z_local`) rear facade articulation, exact rooftop penthouse HVAC equipment positions, and exact plaza planter/bollard/lamp counts are simplified to match the public streetscape style at low draw-call cost.
  - No interior floors, rooms, or layouts were invented.

## Architecture, Batching & LODs

- **Files**:
  - `godot/station_trial/tools/vcu_adult_outpatient_pavilion.gd` (new modular exterior builder)
  - `godot/station_trial/tools/vcu_health_campus.gd` (single targeted hook on `survey_id == 783435525`)
  - `godot/station_trial/tools/verify_vcu_aop.gd` (reproducible capture, walkthrough, collision & live-city perf probe)
- **Batching**: All static geometry batched per material via `SurfaceTool` -> `ArrayMesh` inside two LOD containers:
  - `LOD0` (`0–360 m`): full facade, canopy, satin-gold mesh screen, mullions, penthouse, plaza, 5 `Label3D` signs.
  - `LOD1` (`360–2600 m`): low-poly stepped hull matching the exact skyline silhouette.
- **Instancing**: Repeated streetscape props (`EntranceBollards`, `StreetLamps`, `PlazaTreeTrunks`, `PlazaTreeCrowns`) use `MultiMeshInstance3D` (4 nodes total).
- **Collision**: Single `StaticBody3D` solid box collider (`AOPCollision`) matching only the building podium massing; zero road/terrain collision changes.
- **Node Stats**: `18` meshes, `4` multimeshes, `5` labels, `1` collider, `4,932` approximate triangle vertices.

## Live-City Performance & Collision Verification

Tested in `richmond_free_drive.tscn` (read-only baseline scene from `68bfb92`) on **Intel Arc 140V GPU / OpenGL 3.3.0 Compatibility**.

### Static Benchmark (`03_street_10th_leigh`, 40 frames)

| Metric | Before (`68bfb92`) | After (`art/vcu-adult-outpatient-pavilion`) | Delta |
|---|---:|---:|---:|
| Draw Calls | 1,031 | 1,085 | +54 |
| Objects | 1,285 | 1,339 | +54 |
| Primitives | 4,332,114 | 4,341,650 | +9,536 (+0.22%) |
| Frame Time p50 | 16.70 ms | 16.71 ms | +0.01 ms |
| Frame Time p95 | 33.57 ms | 19.80 ms | -13.77 ms |
| Frame Time p99 | 36.56 ms | 20.11 ms | -16.45 ms |
| Video Memory | 610.3 MB | 633.8 MB | +23.5 MB |
| Static Memory | 769.8 MB | 790.6 MB | +20.8 MB |

### Distant LOD Check (`08_distant_lod`)

| Metric | Before | After | Delta |
|---|---:|---:|---:|
| Draw Calls | 956 | 962 | +6 |
| Primitives | 4,217,997 | 4,218,093 | +96 |

### Street-Level Walkthrough (E Leigh St west -> east, 12 frames)

| Metric | Before | After | Delta |
|---|---:|---:|---:|
| Frame Time p50 | 15.85 ms | 17.47 ms | +1.62 ms |
| Frame Time p95 | 27.58 ms | 25.44 ms | -2.14 ms |
| Draw Calls (median) | 728 | 787 | +59 |
| Draw Calls (max) | 997 | 1,057 | +60 |

*Note*: Runtime benchmark injected `vcu_adult_outpatient_pavilion.gd` cleanly over the read-only `68bfb92` live scene (`--aop-script=...`), so the underlying `43.2 m` campus proxy remained hidden inside the taller rebuilt footprint; actual net cost when run through the `vcu_health_campus.gd` hook is slightly lower.

### Reproducible Capture Command

```powershell
godot --path godot/station_trial --script res://tools/verify_vcu_aop.gd -- --label=after --walk --out=<output_dir>
```

Rendered screenshots (`01_north_leigh_elevation.png` through `08_distant_lod.png`), 12-frame walkthrough (`walk/walk_00.png`–`walk_11.png`), and `metrics.json` were captured externally under `VCU-AOP-work/before/` and `VCU-AOP-work/after/`.
