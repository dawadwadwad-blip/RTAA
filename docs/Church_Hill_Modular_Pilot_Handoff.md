# Church Hill Modular Facade Pilot — Handoff

**Branch:** `facade-kit/church-hill-pilot-20261219` (branched from `codex/mapillary-block-20261219`; all pre-existing local edits preserved)
**Engine:** Godot 4.7.2 (`gl_compatibility` / OpenGL 3.3)
**Measured GPU:** Intel(R) Arc(TM) 140V GPU (16GB)
**Scope:** Standalone modular facade library, deterministic building generator, 10-building Church Hill pilot dataset, and validation harness. Main cooked map (`richmond_free_drive.tscn`), terrain, road network, and gameplay systems were **not** modified.

## Phase 1: Audit & Imagery Licensing Matrix

Blender is not installed on this workstation, so Phase 2–3 use pure Godot 4.7.2 procedural geometry (`SurfaceTool` + `ArrayMesh`) reusing existing CC0 textures in `res://assets/shockoe_materials/` (`Bricks097_Color.jpg`, `Bricks097_NormalGL.jpg`, `Concrete025_Color.jpg`, and `kloofendal_48d_partly_cloudy_puresky_1k.hdr`).

| Source | License / Terms | Coverage & Technical Limits | Pilot Usage Policy |
|---|---|---|---|
| **Mapillary** | CC BY-SA 4.0 | 18,968 cached panos (`outputs/whole-neighborhood-facades/mapillary-cache/metadata.json`, `bbox_wsen=[-77.43048655, 37.51681742, -77.3982696, 37.54235569]`). Live API requires `MAPILLARY_ACCESS_TOKEN`. | Structural/proportion reference only; do not bake raw photos into shipped textures without ShareAlike review. |
| **KartaView** | CC BY-SA 4.0 | Public API (`https://kartaview.org/doc/photos`); sparser interior Church Hill coverage than Mapillary. | Secondary cross-check only. |
| **Google Street View MCP / Photorealistic 3D Tiles** | Google Maps Platform ToS | Prohibits bulk downloading, offline redistribution, and extracting textures/geometry. | Excluded from offline asset extraction. |
| **Virginia DHR Historic Registers & NRHP** | Public record | St. John's Church HD (`127-0192`), Shockoe Valley (`127-0344`, `https://www.dhr.virginia.gov/historic-registers/127-0344/`), Masons' Hall (`127-0019`, `https://www.dhr.virginia.gov/historic-registers/127-0019/`). | Authoritative architectural typology and detailing reference. |
| **Municipal GIS / OSM / NOAA 2025 LiDAR** | ODbL / public domain | `outputs/rva_gis_metro_expansion/rva_gis_manifest.json` (`EPSG:26918`, 38,242 buildings, 26,859 roads; NOAA items `80311`, `80312`). | Primary footprint geometry and elevation source. |

## Phase 2: Modular Component Library (20 Components, 8 Shared Materials)

Implemented in `godot/station_trial/tools/church_hill_component_kit.gd`:

- **Openings & Surround (9):** `win_sash_6over6`, `win_sash_2over2`, `win_arched_top`, `win_storefront_bay`, `door_panel_transom`, `door_double_victorian`, `lintel_flat_stone`, `lintel_arched_brick`, `sill_cast_stone`
- **Cornices & Massing (5):** `cornice_bracketed_italianate`, `cornice_simple_molded`, `bay_canted_2story`, `wall_brick_bond`, `wall_clapboard_siding`
- **Porches, Entry & Roof (6):** `porch_full_covered`, `porch_hipped_hood`, `porch_spindle_screen`, `stair_stoop_front`, `railing_wrought_iron`, `roof_standing_seam_chimney`

Shared materials (`create_shared_materials()`): `brick`, `clapboard`, `trim`, `iron`, `glass`, `door`, `roof`, `deck` (8 total; vertex-color tinting avoids per-building material duplication). Estimated uncompressed GPU texture footprint: **12.00 MB** across 3 reused 1K CC0 textures (`Bricks097_Color.jpg`, `Bricks097_NormalGL.jpg`, `Concrete025_Color.jpg`).

## Phase 3: Parameterized Deterministic Generator

Implemented in `godot/station_trial/tools/church_hill_building_generator.gd`:

```gdscript
const Kit := preload("res://tools/church_hill_component_kit.gd")
const Gen := preload("res://tools/church_hill_building_generator.gd")

var shared_mats := Kit.create_shared_materials()
var building_node: Node3D = Gen.generate(spec_dict, shared_mats, lod) # lod in [0, 1, 2]
```

**Input spec fields:** `id`, `label`, `osm_id`, `pts_xz_local` (2D polygon in meters), `height_m`, `arch_class` (`victorian_bay_rowhouse`, `italianate_rowhouse`, `greek_revival_rowhouse`, `frame_clapboard`, `corner_storefront`, `civic_brick`), `porch_type`, `window_style`, `cornice_style`, `roof_style`, `bay_count`, `wall_color`, `trim_color`, `door_color`, and deterministic `seed`.

**Output metadata on returned `Node3D`:** `id`, `seed`, `lod`, `triangles`, `vertices`, `materials`. Meshes are batched into one `MeshInstance3D` per non-empty material surface; shadows are disabled on `LOD2`.

## Phase 4: Validation Results

Harness: `godot/station_trial/tools/validate_church_hill_pilot.gd`
Report: `outputs/church_hill_pilot/validation_report.json`
Determinism check (`CH-01` regenerated twice with seed `4100`): **PASS** (`true` — identical triangles, vertices, and materials).

### Per-Building Geometry Budgets (`data/church_hill_pilot_10.json`)

| ID | Label | Class | Area (m²) | LOD0 Tris | LOD1 Tris | LOD2 Tris | LOD0 Mats |
|---|---|---|---:|---:|---:|---:|---:|
| CH-01 | 2702 E Franklin St | `victorian_bay_rowhouse` | 141.9 | 1,224 | 248 | 78 | 7 |
| CH-02 | 2700 E Grace St Area Rowhouse | `italianate_rowhouse` | 75.2 | 882 | 318 | 76 | 7 |
| CH-03 | 2600 E Grace St Portico | `greek_revival_rowhouse` | 98.6 | 1,348 | 328 | 86 | 7 |
| CH-04 | 2716 E Grace St | `victorian_bay_rowhouse` | 89.4 | 1,037 | 265 | 83 | 7 |
| CH-05 | 2804 E Franklin Hipped Hood | `italianate_rowhouse` | 181.2 | 598 | 262 | 92 | 7 |
| CH-06 | 2808 E Franklin Spindle Porch | `victorian_bay_rowhouse` | 87.8 | 1,648 | 300 | 82 | 7 |
| CH-07 | Church Hill Clapboard Cottage | `frame_clapboard` | 270.5 | 1,283 | 323 | 81 | 8 |
| CH-08 | Church Hill Corner Storefront | `corner_storefront` | 58.4 | 735 | 267 | 61 | 6 |
| CH-09 | Church Hill Greek Revival Townhouse | `greek_revival_rowhouse` | 173.4 | 813 | 309 | 91 | 7 |
| CH-10 | Church Hill Civic Brick Hall | `civic_brick` | 287.3 | 1,344 | 540 | 94 | 7 |
| **Total** | **10 buildings** | — | — | **10,912** | **3,160** | **824** | **8 shared** |

LOD1 cuts triangle count by **71.0%** vs. LOD0; LOD2 cuts by **92.4%** vs. LOD0.

### Render & Frame-Time Benchmarks (1280×720, `gl_compatibility`, Intel Arc 140V)

| Render Output | Size | Draw Calls | Primitives | p50 (ms) | p95 (ms) |
|---|---|---:|---:|---:|---:|
| `outputs/church_hill_pilot/renders/pilot_street_overview.png` | 1280×720 | 154 | 22,414 | 16.66 | 17.00 |
| `outputs/church_hill_pilot/renders/pilot_rowhouse_closeup.png` | 1280×720 | 159 | 25,083 | 16.75 | 17.18 |
| `outputs/church_hill_pilot/renders/pilot_porch_bay_detail.png` | 1280×720 | 89 | 14,546 | 16.64 | 17.44 |
| `outputs/church_hill_pilot/renders/pilot_lod_comparison.png` | 1280×720 | 56 | 5,976 | 16.66 | 17.86 |

Frame times are vsync-clamped at ~60 Hz (`16.64–16.75 ms` p50).

## Known Limitations & Integration Instructions

1. **Front-edge selection heuristic:** `church_hill_building_generator.gd` currently dresses the longest footprint edge (`best_edge_idx`). On deep, narrow rowhouse lots (e.g., `CH-01`), that edge can be a party wall rather than the street-facing front. Before scaling across Richmond, pass an explicit `front_edge_idx` determined by nearest road-centerline edge in `extract_church_hill_pilot_10.gd` / the GIS baker.
2. **Height variation:** All 10 pilot footprints defaulted to `8.4 m` (2 stories) from the OSM extract; incorporate NOAA 2025 LiDAR roof-height quantiles per footprint before district-wide baking.
3. **Side/rear facades & pitched roofs:** Only the primary street facade receives windows, doors, porches, and cornices; side/rear walls use plain extruded masonry/clapboard and flat triangulated roofs with parapets.
4. **Future map integration:** Load `data/church_hill_pilot_10.json`, call `Gen.generate(spec, shared_mats, lod)` at each building's `(world_cx, ground_y, world_cz)` (skipping `holder.rotation.y` since `pts_xz_local` is already world-aligned), and swap LOD levels via `VisibilityRange` (`LOD0` near, `LOD1` mid, `LOD2` far) or `MultiMesh`/chunk baking.
5. **Re-run validation:**
   ```powershell
   & 'C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\.tools\godot-4.7.2\Godot_v4.7.2-stable_win64_console.exe' --path 'C:\Users\dan-w\OneDrive\Documents\ChatGPT\Game\RTAA-EastMain\godot\station_trial' --rendering-driver opengl3 --rendering-method gl_compatibility --script res://tools/validate_church_hill_pilot.gd
   ```
