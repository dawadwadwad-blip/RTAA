# Earl's Mustard Innovation Campus — Wired Cooked-City Verification Packet

- **Branch**: `art/mustard-island-innovation-campus`
- **Base Commit**: `d4ef8c6` (previous extended runway + west-end warning signs checkpoint)
- **Branding Status**: **APPLIED — Revised Medieval Royal Gothic Brand Kit**
  - `art/earls-mustard-brand-kit` @ **`07b75be9efeddd5fe8170f4d7451322911921a45`**
  - `art/earls-mustard-signage-prefabs` @ **`027061e7430ab6ac86d7a131c515f1333911e780`** (identical SVGs verified via `git diff 07b75be 027061e -- art/earls-mustard-brand-kit/`)
  - Superseded **`87d0987`** is explicitly **not** used.
  - All 5 Gothic SVG assets are stored locally under `godot/station_trial/assets/earls_mustard_gothic/` (with `SOURCE_MANIFEST.json`) and loaded directly at runtime via `Image.load_svg_from_buffer()` into **5 shared `StandardMaterial3D` instances** (`0.30` self-emissive glow for nighttime legibility). This also sidesteps legacy Godot 3-era property syntax (`flags_unshaded` / missing `[resource]` header) present in the upstream prefab `.tres` files without touching shared assets.
- **Verification Environment**: Independent local copy of the latest wired cooked city (`res://assets/rva_gis/pilot/richmond_free_drive.tscn` + runtime dependencies copied into gitignored directories inside this worktree). Zero shared cooked assets, river geometry, flight physics, or active playable builds were rebaked or modified.

## Full Cooked-City Verification (`tools/verify_mustard_in_city.gd`)
- **Overall Status**: **PASS** (`0` failed checks)
- **Pedestrian, Access & Collision Checks (17 / 17 PASS, `WALK_MASK`)**:
  - Runway (full 187.5 m length): `runway_west_walkable` (`CampusGround`, `y=9.02`), `runway_center_walkable` (`CampusGround`, `y=9.02`), `runway_campus_east_walkable` (`CampusGround`, `y=9.02`), `runway_mid_island_walkable` (`RunwayEastGrade`, `y=8.65`), `runway_slope_walkable` (`RunwayBridgeUnderpass`, `y=8.13`), `runway_under_bridge_walkable` (`RunwayBridgeUnderpass`, `y=5.20`), `runway_east_threshold_walkable` (`RunwayBridgeUnderpass`, `y=4.62`), `runway_overhead_clear` (`CampusGround`, `y=9.02`).
  - Access: `courtyard_walkable` (`y=9.02`), `takeout_ramp_walkable` (`RunwayEastGrade`, `y=9.04`), `warehouse_approach_walkable` (`y=8.55`).
  - Shoreline & Kayak Access: `DOCKS[0] = (-1000.0, 0.85, 15.0)`, `DOCKS[1] = (-1000.0, 0.85, 128.0)`, `kayak_dock_south_clear` (`y=1.27`).
  - Solid Blockers: `Lab01_Rheology` (`y=18.62`), `Lab02_ViscosityFoundry` (`y=16.61`), `DrightControl` (`y=13.42`), `HeroSculpturePlinth` (`y=10.22`), `TastingBarCounter` (`y=10.44`).
- **Bridge Clearance**: **PASS** (campus clears North/South Mayo Bridges; east rail bridge clear pier span `Z ∈ [195.48, 217.13]` clears the `8.5 m` runway with **`6.56 m` / `21' 6"`** vertical clearance).
- **Duplicate Playground Geometry Audit**: **PASS** (`old_sail_or_pad_meshes_under_park = 0`, `old_stone_run_labels = 0`).
- **Legacy API Compatibility & Mission Isolation**: **PASS** (`park_name = "MayoPlayPark"`, `legacy_objectives_enabled = false`, `legacy_label_count = 0`, `legacy_sign_present = false`, `legacy_tick_inert_pass = true`).
- **LOD Transitions**: **PASS** (`99` detail nodes culled past `120 m`, `6` opaque distant LOD proxy shells visible from `112 m`).
- **Note**: Full-city console log shows one pre-existing non-campus warning (`Church Hill bake missing. Run Bake-Church-Hill-Photo.cmd.`).

## Static Mesh & Draw-Call Optimization
Implemented `_batch_static_mesh_parts()` at the end of `build()` to merge static `MeshInstance3D` nodes and duplicate `MultiMeshInstance3D` groups sharing identical `(mesh, material, cast_shadow, visibility_range_begin, visibility_range_end)` tuples into batched `MultiMeshInstance3D` nodes:
- **Source nodes collapsed**: **`202`** → **`39`** batched `MultiMeshInstance3D` groups
- **`MeshInstance3D` nodes**: `215` → **`33`** (**-84.7%**)
- **Total campus scene-tree nodes**: `305` → **`140`** (**-54.1%**)
- **Draw-call delta (aerial A/B benchmark)**: `+256` (pre-optimization `d4ef8c6`) → **`+114` to `+134`** (**~48–55% reduction**)
- **Zero visual or functional regression**: exact transforms, LOD cutoffs, shadows, colliders, all 18 Gothic signage mounts, and all runway/bridge/street comedy signs preserved.

### Remaining Trade-Offs (Intentional)
- **`27` `Label3D` nodes** remain unbatched (~1 draw call each) to keep crisp distance-readable typography on the runway (`09`, `27`, `FIRST IN DRIGHT`, `EARL'S MUSTARD INTL`, `CAUTION: TRAIN BRIDGE`, `STOP - 14TH ST`), bridge hazard boards, and west-end street signs. (2 provisional monument labels that overlapped the new Gothic SVGs were removed.)
- **`18` replaceable signage mounts** under `SignageMounts` remain individual named nodes (sharing **5** Gothic materials) so mission/art teams can swap individual textures or toggle visibility independently via `apply_signage_texture()`.
- **`bottle_pivot`** (the angled hero squeeze-bottle sculpture) keeps its rotated sub-pivot children unbatched for clean transform hierarchy.

## Repeated Settled A/B Performance Benchmark (3 Alternating Rounds × 60 Frames, Arc 140V)
Camera fixed at `(-988, 46, 172)` looking at `(-1040, 10.5, 222)`, FOV `50°` after a 20-frame warm-up inside full wired cooked city (`richmond_free_drive.tscn`):

| Sample | Hidden FPS / ms | Visible FPS / ms | Δ Frame ms | Hidden DC | Visible DC | Δ Draw Calls |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Round 1 | 74.3 / 13.46 | 71.4 / 14.01 | +0.55 | 203 | 317 | **+114** |
| Round 2 | 57.3 / 17.46 | 74.3 / 13.46 | -4.00 | 167 | 292 | **+125** |
| Round 3 | 85.7 / 11.67 | 92.3 / 10.83 | -0.84 | 156 | 290 | **+134** |
| **Mean** | **72.4 / 14.20** | **79.3 / 12.77** | **-1.43** | **156\*** | **290\*** | **+134\*** |

*\*Summary `mean_hidden`/`mean_visible` draw-call counts reflect settled Round 3 values (`objects_in_frame: 497 → 631`, `primitives: 2,457,130 → 2,492,316`, `Δ VRAM: 0.0 MB` at `679.7 MB`).*

## Gothic Signage Mount Mapping (`18 / 18` Applied, `5` Shared Materials)
- `campus_primary_sign` → `innovation-campus-sign.svg` (`2` mounts: `lab01_roof_crest`, `monument_east_main`)
- `event_banner` → `event-banner.svg` (`4` mounts: `monument_west_banner`, `pavilion_fascia_banner`, `canopy_banner_north`, `canopy_banner_south`)
- `sponsor_crest_decal` → `sponsor-decal.svg` (`4` mounts: `lab02_entry_decal`, `hero_bottle_label_front`, `hero_bottle_label_back`, `pavilion_bar_decal`)
- `royal_seal_logo` → `logo.svg` (`4` mounts: `control_seal_medallion`, `pavilion_bar_seal`, `hero_plinth_seal_north`, `hero_plinth_seal_south`)
- `promotional_poster` → `promotional-poster.svg` (`4` mounts: `kiosk_arrival_front`, `kiosk_arrival_back`, `kiosk_courtyard_front`, `kiosk_courtyard_back`)

## Fictional Runway Game-Space Bounds (*First in Dright* Mission Team)
- **Overall Span**: `187.5 m × 8.5 m` (`X: [-1067.5, -880.0]`, `Z: [201.25, 209.75]`)
- **Segments**: `campus_west_flat` (`-1067.5 → -1011.0`, `Y: 9.075`), `island_east_grade` (`-1011.0 → -920.0`, `Y: 9.075 → 8.130`), `train_bridge_underpass` (`-920.0 → -880.0`, `Y: 8.130 → 4.430`)
- **East Train Bridge Hazard**: `X = -888.37, Z = 205.5`, pier clear span `Z ∈ [195.48, 217.13]`, vertical clearance **`6.56 m` (`21' 6"`)**
- **West-End Street Warning Cluster (14th St)**: Twin red `STOP` signs + beacons, `END OF RUNWAY`, `ENTERING VEHICULAR TRAFFIC`, `YIELD TO 14TH STREET`, `CARS DO NOT YIELD TO PLANES`, `STOP AHEAD 20 FT`, `DO NOT TAKE OFF ONTO BRIDGE`, curb bumper bar, `STOP - 14TH ST` pavement stencil.

## Matched Screenshots (1280×720, Full Wired Cooked City, GL Compatibility)
Saved locally under `docs/reviews/mustard-island/city/` (gitignored):
- `city_gothic_monument_day.png` (193.6 KB) / `city_gothic_monument_night.png` (148.6 KB)
- `city_aerial_day.png` (827.1 KB) / `city_aerial_night.png` (809.5 KB)
- `city_runway_day.png` (387.1 KB)
- `city_west_end_signs_day.png` (354.5 KB) / `city_west_end_signs_night.png` (280.1 KB)
- `city_bridge_hazard_west_day.png` (212.8 KB) / `city_bridge_hazard_west_night.png` (116.2 KB)
- `city_bridge_hazard_east_day.png` (510.4 KB)
- `city_ground_courtyard_day.png` (247.8 KB) / `city_ground_courtyard_night.png` (249.9 KB)
