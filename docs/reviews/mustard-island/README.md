# Earl's Mustard Innovation Campus — Wired Cooked-City Verification Packet

- **Branch**: `art/mustard-island-innovation-campus`
- **Base Commit**: `69e2710` (previous verified packet: `cca7554`)
- **Branding Status**: **PROVISIONAL — DEFERRED.** The original Earl's Mustard brand kit (`87d0987`) is superseded and **not imported**. `origin/art/earls-mustard-brand-kit` was checked and does not yet contain the revised medieval royal Gothic kit. Existing campus branding remains provisional with **18 named replaceable UV signage mounts** (`SignageMounts` / `get_signage_mounts()` / `apply_signage_texture()`) ready for drop-in Gothic artwork while preserving the ultra-modern glass architecture and yellow runway.
- **Verification Environment**: Independent local copy of the latest wired cooked city (`res://assets/rva_gis/pilot/richmond_free_drive.tscn` + runtime dependencies copied into gitignored directories inside this worktree). Zero shared cooked assets, river geometry, or active playable builds were rebaked or modified.

## Full Cooked-City Verification (`tools/verify_mustard_in_city.gd`)
- **Overall Status**: **PASS** (`0` failed checks)
- **Pedestrian, Access & Collision Checks (17 / 17 PASS, `WALK_MASK`)**:
  - Runway (full 187.5 m length): `runway_west_walkable` (`CampusGround`, `y=9.02`), `runway_center_walkable` (`CampusGround`, `y=9.02`), `runway_campus_east_walkable` (`CampusGround`, `y=9.02`), `runway_mid_island_walkable` (`RunwayEastGrade`, `y=8.65`), `runway_slope_walkable` (`RunwayBridgeUnderpass`, `y=8.13`), `runway_under_bridge_walkable` (`RunwayBridgeUnderpass`, `y=5.20`), `runway_east_threshold_walkable` (`RunwayBridgeUnderpass`, `y=4.62`), `runway_overhead_clear` (`CampusGround`, `y=9.02`).
  - Access: `courtyard_walkable` (`y=9.02`), `takeout_ramp_walkable` (`RunwayEastGrade`, `y=9.04`), `warehouse_approach_walkable` (`y=8.55`).
  - Shoreline & Kayak Access: `DOCKS[0] = (-1000.0, 0.85, 15.0)`, `DOCKS[1] = (-1000.0, 0.85, 128.0)`, `kayak_dock_south_clear` (`y=1.27`).
  - Solid Blockers: `Lab01_Rheology` (`y=18.62`), `Lab02_ViscosityFoundry` (`y=16.61`), `DrightControl` (`y=13.42`), `HeroSculpturePlinth` (`y=10.22`), `TastingBarCounter` (`y=10.44`).
- **Bridge Clearance**: **PASS** (campus footprint `X: [-1069, -1011]`, `Z: [195, 251]` clears North Mayo Bridge end at `(-1092, 9, 137)` and South Mayo Bridge start at `(-1120, 9, 225)`). East rail bridge clear pier span `Z ∈ [195.48, 217.13]` passes cleanly over the `8.5 m` runway (`Z ∈ [201.25, 209.75]`).
- **Duplicate Playground Geometry Audit**: **PASS** (`old_sail_or_pad_meshes_under_park = 0`, `old_stone_run_labels = 0`).
- **Legacy API Compatibility & Mission Isolation**: **PASS**
  - `park_name = "MayoPlayPark"`, `pads` preserved (13 flush brass plaques).
  - `legacy_objectives_enabled = false`, `legacy_label_count = 0`, `legacy_sign_present = false`, `legacy_tick_inert_pass = true`.
- **LOD Transitions**: **PASS** (`99` detail nodes culled past `120 m`, `6` opaque distant LOD proxy shells visible from `112 m`).
- **Nighttime Appearance**: Verified via `day_night.set_preset("night")` with glowing glass lab cores, backlit roof fascia strips, `2` shadow-free warm `OmniLight3D` accents, amber/green runway edge lights, and red hazard beacons flanking both the east train bridge clearance signs and the west-end street warning signs.
- **Note**: Full-city console log shows one pre-existing non-campus warning (`Church Hill bake missing. Run Bake-Church-Hill-Photo.cmd.`).

## Settled Performance Comparison (Matched A/B, 60 Frames, GL Compatibility, Intel Arc 140V)
Camera fixed at `(-988, 46, 172)` looking at `(-1040, 10.5, 222)`, FOV `50°` inside full wired cooked city (`richmond_free_drive.tscn`):

| Metric | Campus Hidden | Campus Visible | Delta |
| --- | ---: | ---: | ---: |
| Avg FPS | 47.5 | 58.7 | +11.2* |
| Avg Frame Time (ms) | 21.07 | 17.04 | -4.03* |
| p95 Frame Time (ms) | 54.86 | 20.40 | -34.46* |
| Draw Calls | 204 | 460 | +256 |
| Objects in Frame | 545 | 801 | +256 |
| Primitives | 2,670,249 | 2,651,806 | -18,443 |
| Video Memory (MB) | 672.2 | 685.9 | +13.7 |

*\*First-pass `campus_hidden` window absorbed initial driver/shader warm-up; GPU structural deltas are +256 draw calls, +256 objects in frame, and +13.7 MB VRAM.*

Campus internal budget: `305` nodes, `215` `MeshInstance3D` nodes, `34` `MultiMeshInstance3D` groups (`479` instances), `18` replaceable signage mounts, `29` `Label3D` nodes, `11` `StaticBody3D` colliders, `2` shadow-free `OmniLight3D` accents, `~18,432` estimated triangles.

## Fictional Runway Game-Space Bounds (*First in Dright* Mission Team)
Flight mechanics and mission scripting remain on their separate branch. Query live via `park.get_runway_bounds()` or use these verified coordinates:
- **Identifier**: `EarlsMustard_FirstInDright_Runway_09_27`
- **Overall Span**: `187.5 m` length (`X: [-1067.5, -880.0]`) × `8.5 m` width (`Z: [201.25, 209.75]`), extending the full length of Mayo Island east away from 14th Street / Mayo Bridge.
- **Profile Segments**:
  - `campus_west_flat`: `X: [-1067.5, -1011.0]`, `Y: 9.075 → 9.075`
  - `island_east_grade`: `X: [-1011.0, -920.0]`, `Y: 9.075 → 8.130` (`RunwayEastGrade` collider)
  - `train_bridge_underpass`: `X: [-920.0, -880.0]`, `Y: 8.130 → 4.430` (`RunwayBridgeUnderpass` collider + concrete embankment skirt)
- **Headings**: Runway `09` (west→east) = `+X` (`90°`); Runway `27` (east→west) = `-X` (`270°`)
- **Thresholds**: RWY `09` (west) `(-1066.2, 9.075, 205.5)`, RWY `27` (east) `(-881.3, 4.550, 205.5)`
- **Safety Shoulders**: `0.96 m` dark slate on north and south edges
- **East Train Bridge Hazard (`east_train_bridge`)**:
  - Center: `X = -888.37, Z = 205.5`
  - Pier clear span: `Z ∈ [195.48, 217.13]` (`21.65 m` clear width, no pier blocks runway)
  - Girder underside: `Y = 11.765 m`; runway surface beneath: `Y = 5.20 m`
  - **Vertical Clearance**: **`6.56 m` (`21.5 ft` / `21' 6"`)**
  - Mounted signage (both outer girder faces): black/yellow hazard stripe bumper, twin glowing red beacons, `CAUTION: TRAIN BRIDGE` pavement stencil, and satirical warning boards:
    - West face: `LOW CLEARANCE  21' 6" (6.56 m)` / `ACTIVE TRAIN BRIDGE — DUCK`
    - East face: `LOW CLEARANCE  21' 6" (6.56 m)` / `HOLD SHORT FOR FREIGHT`
- **West-End Street Warning Sign Cluster (14th St / Mayo Bridge, `X ≈ -1068.6` to `-1056.2`)**:
  - Twin flanking red octagonal-style **`STOP`** signs topped with glowing red beacons
  - **`END OF RUNWAY`** (yellow/black, south shoulder) and **`ENTERING VEHICULAR TRAFFIC`** (yellow/black, north shoulder)
  - Stacked sub-signs: **`YIELD TO 14TH STREET`** and **`CARS DO NOT YIELD TO PLANES`**
  - Mid-edge signs: **`STOP AHEAD 20 FT`** and **`DO NOT TAKE OFF ONTO BRIDGE`**
  - Striped yellow/red end-of-runway curb bumper bar (`X = -1068.6`) + painted **`STOP - 14TH ST`** pavement stencil (`X = -1057.4`, clear of `09` threshold marker)

## Replaceable Signage Mounts (`SignageMounts` — Gothic Kit Ready)
All `18` quad slots remain registered in `earls_mustard_campus.gd` (`get_signage_mounts()`) untouched by the permanent runway hazard/safety signs:
- `lab01_roof_crest`, `monument_east_main` (`campus_primary_sign`)
- `monument_west_banner`, `pavilion_fascia_banner`, `canopy_banner_north`, `canopy_banner_south` (`event_banner`)
- `lab02_entry_decal`, `hero_bottle_label_front`/`back`, `pavilion_bar_decal` (`sponsor_crest_decal`)
- `control_seal_medallion`, `pavilion_bar_seal`, `hero_plinth_seal_north`/`south` (`royal_seal_logo`)
- `kiosk_arrival_front`/`back`, `kiosk_courtyard_front`/`back` (`promotional_poster`)

## Matched Screenshots (1280×720, Full Wired Cooked City, GL Compatibility)
Saved locally under `docs/reviews/mustard-island/city/` (gitignored):
- `city_aerial_day.png` (819.9 KB) / `city_aerial_night.png` (802.9 KB)
- `city_runway_day.png` (384.9 KB)
- `city_west_end_signs_day.png` (350.5 KB) / `city_west_end_signs_night.png` (273.3 KB)
- `city_bridge_hazard_west_day.png` (212.8 KB) / `city_bridge_hazard_west_night.png` (116.2 KB)
- `city_bridge_hazard_east_day.png` (509.2 KB)
- `city_ground_courtyard_day.png` (237.6 KB) / `city_ground_courtyard_night.png` (234.4 KB)
