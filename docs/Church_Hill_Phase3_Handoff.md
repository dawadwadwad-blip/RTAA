# Church Hill Modular Facade Pilot — Phase 3 Handoff

**Branch:** `facade-kit/church-hill-pilot-20261219` (Phase 1 & Phase 2 outputs preserved intact; all pre-existing local edits preserved)
**Isolation:** Main cooked map (`richmond_free_drive.tscn`), terrain, road network, and gameplay systems were **not** modified.
**Status:** Paused for human visual approval before any merge or citywide integration.

## 1. LiDAR & Elevation Provenance

- **Verified online dataset:** **2025 City of Richmond Lidar** (`NOAA InPort 80312` point cloud, `80311` 1 ft hydro-flattened DEM) — collected Feb 14, Feb 17, and Mar 1, 2025 (leaf-off, snow-free; Riegl VQ-1560 II sensor), `15.5 pls/m²`, `0.25 m` pulse spacing, `10 cm RMSEz`, NAVD88 (GEOID18).
  - Point cloud: `https://www.fisheries.noaa.gov/inport/item/80312`
  - Bare-earth DEM: `https://www.fisheries.noaa.gov/inport/item/80311`
- **Offline workstation limitation:** `lidar_clip_status = "not_downloaded_offline_runner"`. Outbound downloads were disabled in the command runner, so no 2025 LAZ/DSM tiles were downloaded locally and **no LiDAR roof heights are fabricated**.
- **Measured elevation used:** **USGS 3DEP bare-earth DEM** (`outputs/rva_gis_metro_expansion/rva_heightmap.r16`, `~4.0 m/px`, meters, no vertical datum shift) for `ground_y`, `ground_y_min`, and `ground_y_max` across all 975 Church Hill buildings.
- **OSM height tags found:** **16 of 975** Church Hill buildings (`1.6%`) carry OSM `height` or `building:levels` tags. Remaining buildings use explicitly labeled typological fallbacks (`fallback_church_hill_rowhouse`, `fallback_civic_2_5_story`, `fallback_outbuilding`).

## 2. Generalizable Frontage Algorithm Refinement (975 Buildings)

Implemented in `godot/station_trial/tools/analyze_church_hill_frontage_v3.gd` with **zero hardcoded per-building overrides**:

- **Collinear edge merging:** combines adjacent edges whose outward normals agree within `~12°` (`dot >= 0.978`) into `effective_front_span_m`.
- **Width / notch-edge penalty:** penalizes isolated edges `< 4.2 m` (strongest `< 2.8 m`) and rewards relative span vs. maximum edge length.
- **Contextual weighting:** road class (`primary_street`, `secondary_street`, `residential_street` vs. `alley`/`service`), distance (`<= 45 m`), street alignment, outward normal (`>= 0.25`), address street match (`+0.65`), and party-wall penalty (`-2.0` when gap `<= 1.35 m`, opposite normal).

### `CH-04` (`2716 E Grace St`, `osm=751156528`) Resolution

Edge `5` (`2.95 m`) was verified to be collinear with its adjacent segment, giving **`effective_front_span_m = 5.80 m`** facing East Grace Street (`conf = 0.96`) with party wall edge `[6]` blank.

### 975-Building Confidence Distribution (`data/church_hill_frontage_audit_v3.json`)

- **High (`>= 0.80`):** **899** (`92.2%`)
- **Medium (`0.55–0.79`):** **0** (`0.0%`)
- **Low (`< 0.55`, flagged):** **76** (`7.8%` — 6 rendered in `v3_low_confidence_sample.png`)
- **Local Mapillary metadata matches:** **3,654** CC BY-SA 4.0 pano metadata records inside Church Hill (`outputs/whole-neighborhood-facades/mapillary-cache/metadata.json`).

## 3. Architectural Fidelity Upgrades (`church_hill_building_generator_v3.gd`)

- **True gabled roofs:** horizontal ridge aligned to the building's dominant axis (relative to street-facing frontage), overhanging eaves (`0.28 m`), fascia ridge trim, and **triangular masonry/clapboard gable end walls**.
- **Decorative belt/string courses:** projecting brick/trim band between first and second stories on 2+ story facades.
- **Building-specific bay counts:** derived directly from `effective_front_span_m` (`clampi(round(span / 2.65), 2, 5)`).
- **Retained Phase 2 upgrades:** recessed window/door dark reveal frames, `0.65` brick UV scale, multi-step Italianate cornices, segmental brick arches, double-hung sash windows + transoms, `2.35 m` covered porches with plinths & cheek walls, sloped masonry foundations, blank party walls, secondary corner facades, and simpler rear elevations.

## 4. Real Neighborhood Pilot & Spatial Chunk Batching Benchmarks

Scene: **152 contiguous real Church Hill buildings** (`190,105 tris`, `285 real GIS road segments`, `Asphalt033_Color.jpg` road ribbons, concrete sidewalks, 55 simple street trees) at real world `(world_cx, ground_y, world_cz)` coordinates — **no synthetic grid**.

Measured uncapped (`vsync_mode=0`, `Engine.max_fps=0`, `1280×720`, `gl_compatibility`, `Intel(R) Arc(TM) 140V GPU (16GB)`):

| Mode | Chunks / Nodes | Gen (ms) | Draw Calls | Primitives | p50 (ms) | p95 (ms) | p99 (ms) | Static Mem (MB) |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| Unbatched individual | 152 | 348.4 | 1,013 | 230,072 | 2.47 | 7.94 | 7.96 | 215.3 |
| `32 m` spatial chunks | 70 | 724.1 | 493 | 221,108 | 3.46 | 10.14 | 11.29 | 212.6 |
| **`64 m` spatial chunks** | **33** | **743.4** | **287** | **222,042** | **3.11** | **8.89** | **9.08** | **211.2** |
| `128 m` spatial chunks | 12 | 766.5 | 166 | 227,661 | 3.26 | 11.39 | 13.18 | 210.3 |

**Recommendation:** Use **`64 m` spatial chunks pre-baked offline** as the production baseline — cuts draw calls **71.7%** (`1,013 → 287`), preserves fine frustum culling and selective per-chunk replacement (`building_ids` & `chunk_key` metadata), keeps `p95 = 8.89 ms`, and moves the `743 ms` mesh consolidation cost out of runtime.

## 5. Verified vs. Inferred Features Matrix

- **Verified from GIS / Reference Metadata:** footprint polygon, 3DEP ground elevation & slope, street-facing front edge & secondary corner frontage, party-wall adjacency, road classification & street name, nearest Mapillary pano ID & compass bearing (15 real buildings cataloged in `validation_report_v3.json`).
- **Inferred Procedurally (pending 2025 LiDAR clip & photo review):** eave/ridge heights (except 16 OSM-tagged buildings), roof shape & pitch, window muntin pattern, porch style, brick/trim color palette.

## 6. Asset & Source Licensing Inventory

| Asset / Source | License | Status / Role |
|---|---|---|
| `Bricks097`, `Concrete025`, `Asphalt033`, `kloofendal_48d_partly_cloudy_puresky_1k.hdr` (`res://assets/shockoe_materials/`) | CC0 (ambientCG / Poly Haven) | Shipped runtime textures (`12.00 MB` building budget) |
| OSM footprints & roads (`rva_buildings.geojson`, `rva_roads.geojson`) | ODbL 1.0 | Primary geometry & road classification |
| USGS 3DEP DEM (`rva_heightmap.r16`) | Public domain | Bare-earth ground elevations |
| Mapillary metadata (`mapillary-cache/metadata.json`) | CC BY-SA 4.0 | Reference pano matching only (no raw photos baked) |
| NOAA 2025 City of Richmond LiDAR (`inport/item/80311`, `80312`) | Public domain | Verified metadata; awaiting online clip download |
| Google Street View MCP / Photorealistic 3D Tiles | Restricted ToS | Excluded from offline asset extraction |

## 7. Visual Review Outputs (`outputs/church_hill_pilot_v3/renders/`)

- `v3_neighborhood_aerial.png` — elevated aerial view of the 152 contiguous real Church Hill buildings & road grid.
- `v3_street_pedestrian.png` — pedestrian eye-level (`1.7 m` AGL) corridor view.
- `v3_street_vehicle.png` — vehicle-height (`1.4 m` AGL) corridor view.
- `v3_before_after_phase2.png` — matched 2560×720 side-by-side Phase 2 vs. Phase 3 comparison.
- `v3_low_confidence_sample.png` — 6 real flagged low-confidence properties (3×2 grid).
- `v3_ref_vs_render_15.png` — 15 real buildings rendered individually (5×3 grid; matched Mapillary pano IDs/bearings and verified-vs-inferred matrix in `validation_report_v3.json`).
- `v3_walkthrough_strip.png` & `v3_walkthrough_01.png`–`v3_walkthrough_04.png` — continuous 4-frame street-level walkthrough.
- `v3_frontage_confidence_map.png` — top-down frontage role & confidence map across all 152 pilot buildings.
- Machine-readable report: `outputs/church_hill_pilot_v3/validation_report_v3.json`.

## 8. Integration Recommendations

1. **Before merging:** pull a bounded Church Hill clip of NOAA 2025 LiDAR (`80312` minus `80311`) on a network-enabled run to replace fallback eave/ridge heights with measured values.
2. **Map integration pattern:** pre-bake `64 m` spatial chunks per neighborhood into `.res` / `.tscn` assets alongside per-building `StaticBody3D` footprints so streaming, frustum culling, selective edits, and vehicle collision all stay decoupled.
3. **Human approval gate:** inspect the Phase 3 renders (especially `v3_street_pedestrian.png`, `v3_before_after_phase2.png`, and `v3_low_confidence_sample.png`) before approving integration into `richmond_free_drive.tscn`.
