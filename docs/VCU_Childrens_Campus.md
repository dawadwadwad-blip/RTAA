# VCU Children's Campus (Children's Tower & Children's Pavilion) — Exterior Reconstruction

- **Branch**: `art/vcu-childrens-campus` (branched cleanly from `68bfb92`; does not import unrelated commits)
- **Address**: 1000 E Broad St & 1001 E Marshall St (E Broad / N 10th / E Marshall / N 11th city block), Richmond, VA
- **GIS Targets Replaced**:
  - `survey_id = 224510149` — *Children's Tower* (`"Children's Hospital of Richmond at VCU Inpatient Pavilion"`, north / E Marshall St)
  - `survey_id = 224510150` — *Children's Pavilion* (`"Children’s Hospital of Richmond at VCU"`, south / E Broad St)
- **Scope**: Publicly visible exteriors only as one coherent city block. Adjacent buildings, terrain, sidewalks, roads, and road/terrain collision preserved untouched. No invented interior layouts.

## Grounding & Measured Heights

| Attribute | Children's Tower (`224510149`) | Children's Pavilion (`224510150`) | Source |
|---|---|---|---|
| GIS Footprint | `71.0 m × 25.4 m` (`area: 1,805.8 m²`), E Marshall St side (`z: -25.4 → 0.0`) | `71.0 m × 59.8 m` (`area: 4,280.8 m²`), E Broad St side (`z: 0.0 → +59.8`) | `data/vcu_health_campus_buildings.json` |
| Combined Block | Seam origin `(-901.60, 0.0, -1030.49)`, `71.0 m × 85.2 m` (~`37.6°` CW from true N) | Same shared seam edge `(-929.71, -1052.11)` ↔ `(-873.49, -1008.86)` | Derived from GIS vertices |
| Measured Height | **`~260 ft (79.25 m)`** above avg grade (`49.95 m` → `129.20 m` world Y penthouse top), 16 stories | **`~49.5 m`** above avg grade (`49.95 m` → `99.50 m` parapet, `102.2 m` mech screen); GIS proxy `44.8 m`, HFM Magazine notes 15 stories incl. parking/mech | VCU Health topping-out release, Wikipedia, GIS/HFM |
| Live Raycasted Grade | `marshall_center: 50.32 m`, `west_10th_seam: 50.62 m`, `east_11th_seam: 49.41 m` | `broad_west_10th: 49.89 m`, `broad_center: 49.47 m`, `broad_east_11th: 49.11 m` | Live Godot raycast (`collision_layer = 17`) |

## Visible vs. Simplified Exterior Details

- **Visible / verified from photos & aerial imagery**:
  - **Shared unified podium**: Open ground-floor concrete colonnade with colorful accent entry portals and recessed storefront glazing; crisp light-gray fascia band (`1000 E. Broad St.`); levels 2–5 parking podium clad continuously in warm bronze/amber vertical louvered rainscreen slats over dark ventilated backing with thin horizontal concrete slab edges; planted green terrace strip along the podium roof edge.
  - **Children's Pavilion (Broad St)**: Bright blue-silver reflective curtain wall with pleated/staggered projecting vertical glass bays, horizontal silver spandrels, and the signature double-height recessed sky-terrace cutout with bright **lime-green** interior walls and single white structural column on the upper west Broad St side.
  - **Children's Tower (Marshall St)**: Stepped two-wing blue-silver reflective glass tower (`west wing` `124.2 m` parapet + gray louvered penthouse reaching `129.20 m`, stepped `east wing` `110.5 m`), dark charcoal mid-upper horizontal mechanical band, dramatic bright **yellow** cantilevered soffit/corner frame accents, scattered colorful vertical fins (**yellow, lime, cyan, red, orange**), upper corner kite/pinwheel color emblem clusters, and red FAA rooftop beacons.
- **Simplified / inferred**:
  - Secondary courtyard/seam detailing between the two wings, exact individual vertical fin coordinates, exact rooftop HVAC layout, and ground planter/bollard/lamp counts are simplified for low draw-call cost.
  - No interior floors, rooms, or layouts were invented.

## Modular Batching, LODs & Collision

Follows the Adult Outpatient Pavilion (`0974610`) pattern cleanly without importing unrelated commits:
- `godot/station_trial/tools/vcu_childrens_campus.gd`: All static geometry batched per material via `SurfaceTool` → `ArrayMesh` across `LOD0` (`0–360 m`) and `LOD1` (`360–2600 m`), reusing `downtown_materials.gd` shaders.
- `MultiMeshInstance3D` for repeated streetscape/terrace props (`PlazaBollards`, `StreetLamps`, `BlockTreeTrunks`, `BlockTreeCrowns` — 4 nodes total).
- Single solid `StaticBody3D` box collider (`ChildrensCampusCollision`) matching only the block podium massing.
- **Hook**: `godot/station_trial/tools/vcu_health_campus.gd` replaces **only** `survey_id in [224510149, 224510150]` while keeping `by_name` populated for campus skybridge references.
- **Node stats**: `18` meshes, `4` multimeshes, `4` `Label3D` signs, `1` collider, `5,220` approximate triangle vertices.

## Live-City Performance & Collision Verification

Tested in `richmond_free_drive.tscn` (read-only baseline from `68bfb92`) on **Intel Arc 140V GPU / OpenGL 3.3.0 Compatibility**.

### Static Benchmark (`03_marshall_tower_34`, 40 frames)

| Metric | Before (`68bfb92`) | After (`art/vcu-childrens-campus`) | Delta |
|---|---:|---:|---:|
| Draw Calls | 1,129 | 1,181 | +52 |
| Objects | 1,383 | 1,435 | +52 |
| Primitives | 5,319,516 | 5,328,308 | +8,792 (+0.17%) |
| Frame Time p50 | 17.82 ms | 16.65 ms | -1.17 ms |
| Frame Time p95 | 33.29 ms | 19.56 ms | -13.73 ms |
| Frame Time p99 | 33.70 ms | 23.43 ms | -10.27 ms |
| Video Memory | 624.4 MB | 641.2 MB | +16.8 MB |
| Static Memory | 798.7 MB | 815.4 MB | +16.7 MB |

### Distant LOD Check (`08_distant_lod`)

| Metric | Before | After | Delta |
|---|---:|---:|---:|
| Draw Calls | 728 | 731 | +3 |
| Primitives | 3,710,995 | 3,711,067 | +72 |

### Continuous Street-Level Walkthrough (E Broad St → N 10th St → E Marshall St, 14 frames)

| Metric | Before | After | Delta |
|---|---:|---:|---:|
| Frame Time p50 | 15.10 ms | 12.69 ms | -2.41 ms |
| Frame Time p95 | 36.09 ms | 34.35 ms | -1.74 ms |
| Draw Calls (median) | 681 | 753 | +72 |
| Draw Calls (max) | 1,026 | 1,106 | +80 |

### Reproducible Capture Command

```powershell
godot --path godot/station_trial --script res://tools/verify_vcu_childrens.gd -- --label=after --walk --out=<output_dir>
```

Matched screenshots (`01_broad_pavilion_elev.png` through `08_distant_lod.png`), 14-frame walkthrough (`walk/walk_00.png`–`walk_13.png`), and `metrics.json` were saved externally under `VCU-Childrens-work/before/` and `VCU-Childrens-work/after/`.
